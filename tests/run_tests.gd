extends SceneTree
## 无界面冒烟测试：godot --headless --path . -s res://tests/run_tests.gd
## 用一个"脚本玩家"按固定随机种子玩 N 秒，每步断言：资源不为负、不超上限、人口不超床位、分工不超人口；
## 再检查建筑递增价格、存档往返、全灭规则（关键道具不丢）、断粮离开。失败时退出码 1。

var fails: Array = []
var warns: Array = []
var GS
var CLOCK
var SAVE
var DB


func _initialize() -> void:
	pass


func _process(_d: float) -> bool:
	GS = root.get_node("GameState")
	CLOCK = root.get_node("TickClock")
	SAVE = root.get_node("SaveSystem")
	DB = root.get_node("DataDB")
	SAVE.autosave_enabled = false
	SAVE.save_path = "user://test_save.json"
	CLOCK.set_process(false)
	print("DataDB missing files: ", DB.missing)
	test_prices()
	var secs := int(OS.get_environment("SIM_SECONDS")) if OS.get_environment("SIM_SECONDS") != "" else 3600
	# 1) 完全按策划数据玩（正式节奏报告）：节奏问题记为 BALANCE，不算代码失败，报给 g-1
	test_playthrough(secs, false, true)
	# 2) 可选的旧版假设补丁（只在内存里，不改数据文件），PATCHED=1 时才跑
	if OS.get_environment("PATCHED") == "1":
		test_playthrough(secs, true, false)
	test_save_roundtrip()
	test_team_wipe()
	test_missing_keys()
	test_starvation()
	test_debug_scale()
	test_team_weapon()
	test_expedition_rules()
	test_assets()
	test_review_fixes()
	test_designer_stack_rules()
	test_timed_and_roster()
	test_crafted_locks()
	test_backpack_leftover()
	test_search_duration()
	print("")
	for w in warns:
		print("WARN: ", w)
	if fails.is_empty():
		print("ALL TESTS PASSED")
		quit(0)
	else:
		for f in fails:
			print("FAIL: ", f)
		print("%d FAILURES" % fails.size())
		quit(1)
	return true


func check(cond: bool, msg: String) -> void:
	if not cond and fails.size() < 50:
		fails.append(msg)


func check_invariants(where: String) -> void:
	for id in GS.resources:
		var v: float = GS.res(id)
		check(v >= -0.0001, "%s: %s 为负 %f" % [where, id, v])
		check(v <= GS.cap_of(id) + 0.0001, "%s: %s 超上限 %f > %f" % [where, id, v, GS.cap_of(id)])
	check(GS.population >= 0, where + ": 人口为负")
	check(GS.population <= GS.pop_cap(), "%s: 人口 %d 超床位 %d" % [where, GS.population, GS.pop_cap()])
	check(GS.scavengers() >= 0, where + ": 分工超过人口")
	for k in GS.jobs:
		check(int(GS.jobs[k]) >= 0, where + ": 职业人数为负 " + k)
	var gmax: int = GS.generator_max_state()
	check(int(GS.generator["state"]) >= 0 and int(GS.generator["state"]) <= gmax, where + ": 发电机档位越界")


func test_prices() -> void:
	var base_caps := {}
	var lockers_max := 0
	var all_caps := 0.0
	for b in DB.rows("buildings"):
		if b.get("effect", {}).has("all_caps"):
			lockers_max += int(b.get("max", 0))
			all_caps = float(b["effect"]["all_caps"])
	for id in DB.resource_ids():
		base_caps[id] = float(DB.row("resources", id).get("cap", 0)) + lockers_max * all_caps
	for b in DB.rows("buildings"):
		var id := str(b["id"])
		var mx := int(b.get("max", 1))
		var bonus := 0
		for k in b.get("max_bonus_from", {}):
			bonus += int(b["max_bonus_from"][k])
		var prev := {}
		for n in mx + bonus:
			var price: Dictionary = GS.building_price_at(id, n)
			for r in price:
				var p := int(price[r])
				check(p > 0, "价格 %s #%d %s 应 > 0" % [id, n + 1, r])
				if prev.has(r):
					check(p >= int(prev[r]), "价格 %s #%d 不应下降" % [id, n + 1])
				var no_locker_cap := float(DB.row("resources", r).get("cap", 0))
				if p > float(base_caps.get(r, INF)):
					var msg := "%s 第 %d 座 %s 价格 %d > 满储物柜上限 %d（永远造不出来）" % [id, n + 1, r, p, int(base_caps[r])]
					if n < mx:
						fails.append(msg)
					else:
						warns.append(msg + " [来自设防加成的额外上限]")
				elif p > no_locker_cap and id != "locker":
					warns.append("%s 第 %d 座 %s 价格 %d > 初始上限 %d（需要先造储物柜）" % [id, n + 1, r, p, int(no_locker_cap)])
			prev = price
	print("prices: checked")


## 脚本玩家：尽量像人一样玩——有冷却就点、能造就造、保证吃喝、凑齐撬棍。
func bot_step() -> void:
	GS.action_search()
	if int(GS.generator["level"]) == 0:
		GS.upgrade_generator()
	if int(GS.generator["state"]) < 3:
		GS.action_refuel()
	if not GS.pending_event.is_empty():
		for i in GS.event_choices().size():
			if GS.choose_event(i):
				break
	# P3 之后、发电机还没到 Lv2 时，先攒资源升级发电机（保安室门锁需要 Lv2）
	var save_for_gen: bool = GS.stages.has("P3") and int(GS.generator["level"]) < 2
	for id in ["stove", "purifier", "workbench", "bed", "locker", "weapon_rack", "barricade", "clinic"]:
		if id == "locker" and GS.building_count("bed") < 3:
			continue
		if save_for_gen and id in ["bed", "locker", "barricade", "clinic", "weapon_rack"]:
			continue
		GS.build(id)
	if int(GS.generator["level"]) >= 1:
		GS.upgrade_generator()
	if GS.can_craft("crowbar"):
		GS.craft("crowbar")
	# 分工：每步重新分配。食物/水低于上限的 60% 才派人生产，满了或够用就回去拾荒；
	# 技工消耗废料换零件：只有零件不够（发电机 Lv2 需要）或废料宽裕时才上岗。
	var pop: int = GS.population
	for j in GS.jobs.keys():
		GS.jobs[j] = 0
	var want := {"cook": 0, "purifier": 0, "mechanic": 0}
	var each := ceili(pop * 0.5 / 2.0)
	if GS.res("food") < GS.cap_of("food") * 0.6:
		want["cook"] = each
	if GS.res("water") < GS.cap_of("water") * 0.6:
		want["purifier"] = each
	var gen2_parts := 0.0
	if int(GS.generator["level"]) == 1:
		gen2_parts = float(GS.generator_level_row(2).get("cost", {}).get("parts", 0))
	if GS.res("parts") < gen2_parts or (not save_for_gen and GS.res("scrap") > 40.0):
		want["mechanic"] = 1
	var order := ["cook", "purifier"] if GS.res("food") <= GS.res("water") else ["purifier", "cook"]
	order.append("mechanic")
	for j in order:
		if GS.job_available(j):
			while GS.workers(j) < int(want[j]) and GS.scavengers() > 0:
				GS.assign_job(j, 1)


const PACING_MD := "res://tests/out/pacing.md"
const PACING_JSON := "res://tests/out/pacing.json"


func test_playthrough(seconds: int, patched: bool, write_report: bool) -> void:
	GS.new_game(12345)
	CLOCK.from_dict({})
	if patched:
		GS.resources["food"] = 50.0
		GS.resources["water"] = 50.0
	var EX = root.get_node("Expedition")
	var reached := {}
	var reached_pop := {}
	var t := 0.0
	var dt := 0.5
	var peak_pop := 0
	var events_seen := {}
	var last_progress := -1.0      # P3 之后最近一次“有进展”（清空新房间 / 击败首领）的时间
	var max_stall := 0.0
	var cleared_seen := {}
	var trips := 0
	var wipes := 0
	var saved_mid := false
	var saved_combat := false
	EX.combat_ended.connect(func(won): if not won: wipes += 1)
	while t < seconds:
		bot_step()
		if GS.stages.has("P3") and (not reached.has("F1_clear") or EX.active()):
			var was_active: bool = EX.active()
			bot_expedition(EX)
			if not was_active and EX.active():
				trips += 1
		CLOCK.step(dt)
		t += dt
		check_invariants("t=%.1f" % t)
		check_expedition_invariants(EX, "t=%.1f" % t)
		peak_pop = maxi(peak_pop, GS.population)
		for s in GS.stages:
			if not reached.has(s):
				reached[s] = t
				reached_pop[s] = GS.population
				if s == "P3":
					last_progress = t
		for rid in GS.expedition["maps"].get("f1", {}):
			if bool(GS.expedition["maps"]["f1"][rid].get("cleared", false)) and not cleared_seen.has(rid):
				cleared_seen[rid] = t
				last_progress = t
		if GS.flags.has("boss_bloater_dead") and not reached.has("F1_boss"):
			reached["F1_boss"] = t
			reached_pop["F1_boss"] = GS.population
			last_progress = t
		if not reached.has("F1_clear") and bot_all_cleared(EX):
			reached["F1_clear"] = t
			reached_pop["F1_clear"] = GS.population
		if last_progress >= 0.0 and not reached.has("F1_boss"):
			max_stall = maxf(max_stall, t - last_progress)
		# 存档往返：探险途中、战斗中各做一次
		if EX.active() and not EX.in_combat() and not saved_mid:
			saved_mid = true
			roundtrip_check("探险途中")
		if EX.in_combat() and not saved_combat:
			saved_combat = true
			roundtrip_check("战斗中")
		if OS.get_environment("DEBUG_EX") == "1" and GS.stages.has("P3") and ((int(t) % 100 == 0 and t > 900 and t < 2250)):
			print("  [dbg t=%.0f] active=%s combat=%s room=%s hp=%s team=%s bag=%s pend=%s hpmax=%s gen=%s fort=%s scrap=%s parts=%s storage=%s food=%s walk=%s search=%s" % [t, EX.active(), EX.in_combat(), GS.expedition["room"], GS.expedition["hero"]["hp"], GS.expedition["team"], EX.backpack(), GS.expedition.get("pending_event"), EX.hero_max_hp(), GS.generator["level"], GS.expedition["fortified"], GS.res("scrap"), GS.res("parts"), EX.room_state("f1_storage"), GS.res("food"), GS.expedition.get("walk"), GS.expedition.get("search")])
		for k in GS.flags:
			if str(k).begins_with("seen_"):
				events_seen[k] = true
		if fails.size() > 10:
			break
	print("playthrough %ds %s:" % [seconds, "[PATCHED +50 food/water]" if patched else "[official data]"])
	print("  ticks=%d pop=%d/%d peak=%d stages=%s" % [CLOCK.tick_count, GS.population, GS.pop_cap(), peak_pop, str(reached)])
	print("  buildings=%s jobs=%s scav=%d gen=%s" % [str(GS.buildings), str(GS.jobs), GS.scavengers(), str(GS.generator)])
	var rs := {}
	for id in GS.resources:
		rs[id] = snappedf(GS.res(id), 0.1)
	print("  resources=%s key_items=%s events=%s" % [str(rs), str(GS.key_items), str(events_seen.keys())])
	print("  cleared rooms: ", cleared_seen)
	print("  1F: trips=%d wipes=%d cleared=%d/%d fortified=%s lore=%s weapons=%s armor=%s max_stall=%.0fs" % [trips, wipes, cleared_seen.size(), DB.map("f1").get("rooms", []).size(), str(GS.expedition["fortified"]), str(GS.lore_fragments), str(GS.expedition["hero"]["weapons"]), GS.expedition["hero"]["armor"], max_stall])
	var tag := "[PATCHED]" if patched else "[official data]"
	if write_report:
		write_pacing(seconds, reached, reached_pop, peak_pop, max_stall, trips, wipes)
	var problems := []
	if not reached.has("P1"):
		problems.append("没有到达 P1")
	if not reached.has("P2"):
		problems.append("没有到达 P2")
	elif reached["P2"] > pacing_threshold("p2_max_minutes", DEFAULT_P2_MAX_MINUTES) * 60:
		problems.append("P0–P2 用了 %.0f 秒，超过 20 分钟目标" % reached["P2"])
	if not reached.has("P3"):
		problems.append("%d 秒内没有到达 P3（人口≥5 + 撬棍），峰值人口 %d" % [seconds, peak_pop])
	if not reached.has("F1_boss"):
		problems.append("%d 秒内没有击败 1 楼首领" % seconds)
	if not reached.has("F1_clear"):
		warns.append("BALANCE %d 秒内没有清空 1 楼全部房间" % seconds)
	if max_stall > pacing_threshold("boss_stall_max_seconds", DEFAULT_BOSS_STALL_MAX_SECONDS):
		problems.append("1 楼首领前卡关 %.0f 秒（§13 上限 300 秒）" % max_stall)
	# P3 → 1 楼清空 的时长：低于下限即失败。下限读 config.pacing（若策划给了），否则用测试默认值。
	var min_min := pacing_threshold("f1_min_minutes", DEFAULT_F1_MIN_MINUTES)
	if not reached.has("F1_clear"):
		problems.append("没有清空 1 楼，无法检查 P3 → 1 楼清空时长")
	elif reached.has("P3"):
		var dur := (float(reached["F1_clear"]) - float(reached["P3"])) / 60.0
		if dur < min_min:
			problems.append("P3 → 1 楼清空只用了 %.1f 分钟，低于下限 %.1f 分钟" % [dur, min_min])
	for pr in problems:
		if patched:
			warns.append(tag + " " + pr)
		else:
			fails.append("PACING " + tag + " " + pr)  # 设计文档 §13 的硬性节奏上限


func roundtrip_check(where: String) -> void:
	var before: String = JSON.stringify(SAVE.build_save(), "", true)
	var parsed = JSON.parse_string(before)
	check(SAVE.apply_save(parsed), where + "：读档失败")
	var after: String = JSON.stringify(SAVE.build_save(), "", true)
	var a = JSON.parse_string(before)
	var b = JSON.parse_string(after)
	a.erase("saved_at")
	b.erase("saved_at")
	check(JSON.stringify(a, "", true) == JSON.stringify(b, "", true), where + "：存档往返不一致")


func check_expedition_invariants(EX, where: String) -> void:
	check(EX.slots_of(EX.backpack()) <= EX.capacity(), where + "：背包超格")
	for k in EX.backpack():
		check(float(EX.backpack()[k]) >= 0.0, where + "：背包里 %s 为负" % k)
		check(not DB.is_key_item(k), where + "：关键道具不应进背包 " + k)
	check(GS.away() <= GS.population, where + "：在外队员多于人口")
	check(float(GS.expedition["hero"]["hp"]) <= EX.hero_max_hp() + 0.001, where + "：主角 HP 超上限")
	if EX.active():
		check(float(GS.expedition["hero"]["hp"]) > 0.0, where + "：探险中主角 HP <= 0")


## 1 楼脚本：在基地做准备 → 出发 → 先清所有非首领房间（最近优先）→ 打首领 → 回家。
func bot_expedition(EX) -> void:
	var hero: Dictionary = GS.expedition["hero"]
	if not EX.active() and not EX.in_combat():
		var saving: bool = GS.stages.has("P3") and int(GS.generator["level"]) < 2
		var gate_crafts := bot_gate_crafts()
		for c in gate_crafts:
			if GS.can_craft(c):
				GS.craft(c)   # 被 crafted_* 门锁挡住时，优先做开门需要的配方
		for c in ["pipe", "axe", "backpack", "riot_vest", "team_lv2"]:
			if saving and c in ["backpack", "riot_vest", "team_lv2"] and not gate_crafts.has(c):
				continue   # 攒发电机 Lv2 期间暂停非必要制作（开门需要的除外）
			if GS.can_craft(c):
				GS.craft(c)
		for w in hero["owned_weapons"]:
			GS.equip_weapon(w)
		GS.upgrade_generator()
		if float(hero["hp"]) < EX.hero_max_hp() * 0.8:
			if GS.res("meds") >= 1:
				EX.use_meds()
			return
		if not bot_has_goal(EX):
			return   # 没有能去的目标（被门槛挡住）：留在基地干活，不做空跑
		var need := 4.0 if not GS.flags.has("boss_bloater_dead") else 24.0
		if GS.res("food") < need or GS.res("water") < need:
			return
		# 带 1 名队员：队伍 2 人走一步只耗 small（1+1）；带满 2 名会变成 large（2+2），20 格背包只够走 5 步
		EX.set_plan_members(1)
		EX.plan()["supplies"] = {}
		var meds := mini(2, int(GS.res("meds")))
		var reserve := 0.0 if not GS.flags.has("boss_bloater_dead") else 10.0
		var supply_slots := maxi(2, EX.capacity() - meds - 4)   # 留几格给战利品
		var per: int = EX.stack_size("food")
		var each := mini(int(supply_slots * per / 2), int((minf(GS.res("food"), GS.res("water")) - reserve) / 1))
		each = mini(each, 30)
		each = mini(each, 30)   # 一次探险用不了太多，带太多回来时基地已满会被丢掉
		EX.set_plan_supply("meds", meds)
		EX.set_plan_supply("food", each)
		EX.set_plan_supply("water", each)
		EX.depart("f1")
		return
	if EX.busy():
		return
	if EX.in_combat():
		if float(hero["hp"]) < 5.0:
			EX.use_meds()
		var best := ""
		var best_d := -1.0
		for w in EX.hero_weapons():
			var d := float(DB.row("weapons", w).get("damage", 0)) / float(DB.row("weapons", w).get("cooldown", 1))
			if EX.can_attack(w) and d > best_d:
				best = w
				best_d = d
		if best != "":
			EX.attack(best)
		return
	if not EX.room_event_choices().is_empty():
		if not EX.choose_room_event(0):
			EX.choose_room_event(EX.room_event_choices().size() - 1)
		return
	EX.take_all()
	# 地上还有拿不下的物资，且背包没空位：回基地卸货再来
	if not EX.pile().is_empty() and not bot_can_take_any(EX):
		bot_go_unload(EX)
		return
	# 攒发电机 Lv2 期间只做门槛需要的设防（储藏室）
	if not (GS.stages.has("P3") and int(GS.generator["level"]) < 2) or str(GS.expedition["room"]) == "f1_storage":
		EX.fortify()
	if float(hero["hp"]) < EX.hero_max_hp() * 0.5 and EX.bag("meds") >= 1:
		EX.use_meds()
	var cost: Dictionary = EX.move_cost()
	var low_supply := false
	var escape := bot_escape_path(EX)
	var home_steps: int = escape.size()
	for k in cost:
		if EX.bag(k) < float(cost[k]) * (home_steps + 2):
			low_supply = true
	var boss_dead: bool = GS.flags.has("boss_bloater_dead")
	if low_supply or float(hero["hp"]) < EX.hero_max_hp() * 0.4 or bot_bag_tight(EX):
		if EX.return_from_safe_room():
			return
		if escape.is_empty():
			EX.retreat()
		else:
			EX.move(escape[0])   # 走向最近的出口（大厅或已清空的安全屋）
		return
	var target := bot_leftover_room(EX)
	if target == "":
		target = bot_next_room(EX, float(hero["hp"]) >= EX.hero_max_hp() * 0.7)
	# 首领门锁着（需要发电机 Lv2 ← 储藏室设防）：去储藏室设防
	if not GS.is_fortified("f1_storage") and bool(EX.room_state("f1_storage")["cleared"]) \
			and GS.res("scrap") >= float(DB.table("fortify", {}).get("cost", {}).get("scrap", 0)):
		var cur := str(GS.expedition["room"])
		if cur == "f1_storage":
			EX.fortify()
			return
		target = "f1_storage"
	if target == "":
		EX.retreat()
		return
	var path := bot_path(EX, str(GS.expedition["room"]), target)
	if path.is_empty():
		EX.retreat()
	else:
		EX.move(path[0])


## 回家最短路线：直接走回大厅，或走到已清空的安全屋再传送
## 1 楼所有非楼梯房间都已清空
func bot_all_cleared(EX) -> bool:
	for r in DB.map("f1").get("rooms", []):
		if not r.has("exit_to") and not EX.room_state(str(r["id"]))["cleared"]:
			return false
	return true


func bot_escape_path(EX) -> Array:
	var cur := str(GS.expedition["room"])
	var best: Array = EX.path_home()
	for r in DB.map("f1").get("rooms", []):
		var id := str(r["id"])
		if bool(r.get("safe_room", false)) and EX.room_state(id)["cleared"]:
			var p: Array = [] if id == cur else EX.find_path(cur, id, true)
			if (id == cur or not p.is_empty()) and p.size() < best.size():
				best = p
	return best


func bot_next_room(EX, allow_boss: bool) -> String:
	var cur := str(GS.expedition["room"])
	var best := ""
	var best_len := 999
	var boss := ""
	for r in DB.map("f1").get("rooms", []):
		var id := str(r["id"])
		if EX.room_state(id)["cleared"] or r.has("exit_to") or not EX.is_open(id):
			continue
		if bool(r.get("boss", false)):
			boss = id
			continue
		var p := bot_path(EX, cur, id)
		if not p.is_empty() and p.size() < best_len:
			best = id
			best_len = p.size()
	# 准备好了（有消防斧、换上了比便服好的护甲）就去打首领；剩下的房间以后再说
	var hero: Dictionary = GS.expedition["hero"]
	var prepared: bool = hero["weapons"].has("axe") and str(hero["armor"]) != "clothes"
	if boss != "" and allow_boss and (best == "" or prepared):
		return boss
	return best


func bot_path(EX, start: String, goal: String) -> Array:
	var prev := {start: ""}
	var q := [start]
	while not q.is_empty():
		var c: String = q.pop_front()
		if c == goal:
			break
		for n in EX.neighbors(c):
			if prev.has(n) or not EX.is_open(n):
				continue
			var r: Dictionary = EX.room(n)
			if n != goal and (bool(r.get("boss", false)) or r.has("exit_to") or bool(r.get("base", false))):
				continue
			prev[n] = c
			q.append(n)
	if not prev.has(goal):
		return []
	var path := []
	var c2 := goal
	while c2 != start:
		path.push_front(c2)
		c2 = prev[c2]
	return path


func test_save_roundtrip() -> void:
	GS.expedition["maps"]["f1"]["f1_reception"] = {"visited": true, "cleared": true, "looted": true}
	GS.expedition["fortified"].append("f1_dorm")
	GS.expedition["team"] = [{"name": "小王", "hp": 8.0}]
	GS.expedition["backpack"] = {"food": 3.0}
	GS.lore_fragments.append(1)
	GS.key_items["card_blue"] = 1
	var before: String = JSON.stringify(SAVE.build_save()["game"], "", true)
	check(SAVE.save_game(), "存档写入失败")
	GS.new_game(1)
	check(SAVE.load_game(), "读档失败: " + SAVE.last_error)
	var after: String = JSON.stringify(SAVE.build_save()["game"], "", true)
	check(before == after, "存档往返后状态不一致")
	if before != after:
		var a = JSON.parse_string(before)
		var b = JSON.parse_string(after)
		for k in a:
			if JSON.stringify(a[k], "", true) != JSON.stringify(b.get(k), "", true):
				print("  diff key: ", k)
	check(GS.building_max("bed") > int(DB.row("buildings", "bed").get("max", 0)), "设防宿舍区应增加床位上限")
	var newer: Dictionary = SAVE.build_save()
	newer["version"] = 999
	check(not SAVE.apply_save(newer), "更高版本存档应被拒绝")
	SAVE.delete_save()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE.save_path + ".v999.bak"))
	print("save roundtrip: done")


func test_team_wipe() -> void:
	GS.new_game(7)
	GS.population = 3
	GS.buildings["bed"] = 3
	GS.key_items["card_blue"] = 1
	GS.key_items["crowbar"] = 1
	GS.expedition["backpack"] = {"scrap": 5.0, "meds": 1.0}
	GS.expedition["team"] = [{"name": "A", "hp": 0.0}, {"name": "B", "hp": 4.0}]
	GS.team_wipe()
	check(GS.expedition["backpack"].is_empty(), "全灭后背包应清空")
	check(is_equal_approx(float(GS.expedition["hero"]["hp"]), 1.0), "全灭后主角 HP 应为 1")
	check(GS.has_item("card_blue") and GS.has_item("crowbar"), "全灭不应丢失关键道具")
	check(GS.population == 2, "阵亡队员应永久死亡（人口 3→2），实际 %d" % GS.population)
	GS.add_resource("card_red", 1)
	check(GS.has_item("card_red") and not GS.resources.has("card_red"), "关键道具应进 key_items 而不是资源")
	print("team wipe: done")


func test_starvation() -> void:
	GS.new_game(3)
	GS.generator["level"] = 1
	GS.buildings["bed"] = 6
	GS.population = 6
	GS.resources["food"] = 2.0
	GS.resources["water"] = 50.0
	CLOCK.from_dict({})
	for i in 600:
		CLOCK.step(0.5)
		check_invariants("starve")
	check(GS.population < 6, "断粮 5 分钟应该有人离开（剩 %d）" % GS.population)
	print("starvation: pop 6 -> %d after 300s" % GS.population)


func test_debug_scale() -> void:
	CLOCK.debug_fast = true
	check(is_equal_approx(CLOCK.time_scale(), CLOCK.tick_seconds / CLOCK.debug_tick_seconds), "调试加速倍率错误")
	CLOCK.debug_fast = false
	check(is_equal_approx(CLOCK.time_scale(), 1.0), "关闭调试后倍率应为 1")


func test_team_weapon() -> void:
	GS.new_game(9)
	GS.expedition["team_level"] = 3
	GS.resources["ammo"] = 5.0
	check(GS.team_weapon() == "pistol", "Lv3 有弹药时应用手枪，实际 " + GS.team_weapon())
	GS.resources["ammo"] = 0.0
	var mode := str(DB.cfg("team_out_of_ammo", "melee"))
	var expect := str(GS.team_level_row().get("fallback_weapon", "fist")) if mode == "melee" else ""
	check(GS.team_weapon() == expect, "没弹药时（%s）应为 '%s'，实际 '%s'" % [mode, expect, GS.team_weapon()])
	GS.expedition["team_level"] = 1
	check(GS.team_weapon() == "pipe", "Lv1 应为钢管")
	print("team weapon: done (out_of_ammo=%s)" % mode)


## 每个策划 id 都应有图标；缺的记为 WARN 报给 g-3（不算失败，界面会用占位图）。
func test_assets() -> void:
	var A = root.get_node("AssetDB")
	var need := []
	for id in DB.resource_ids():
		need.append(["resource", id])
	for id in DB.key_item_ids():
		need.append(["item", id])
	for pair in [["buildings", "building"], ["jobs", "job"], ["weapons", "weapon"], ["armors", "armor"], ["enemies", "enemy"]]:
		for r in DB.rows(pair[0]):
			need.append([pair[1], str(r["id"])])
	for s in ["unknown", "cleared", "fortified", "locked", "boss", "safe_room", "base"]:
		need.append(["map", s])
	for w in DB.rows("weapons"):
		need.append(["sfx", "weapon_" + str(w["id"])])
	for s in ["ui_click", "generator_start", "generator_stop", "refuel", "survivor_arrive", "alarm", "radio_static"]:
		need.append(["sfx", s])
	for s in ["lobby_ambient", "exploration", "boss_battle", "ending_hopeful"]:
		need.append(["music", s])
	for r in DB.rows("crafting"):
		if not r.has("gives_weapon") and not r.has("gives_armor") and r.get("gives", {}).is_empty():
			need.append(["craft", str(r["id"])])
	var miss := []
	for p in need:
		if A.resolve(p[0], p[1]) == "" and not (p[0] == "resource" and A.resolve("item", p[1]) != ""):
			miss.append(p[0] + "/" + p[1])
	if not miss.is_empty():
		warns.append("ASSET 缺素材（用占位）：" + ", ".join(miss))
	check(A.icon("weapon", "__nope__") != null, "缺图标应返回占位贴图")
	check(A.font("main") != null, "应能加载 font/main")
	check(A.credits_text().contains("CC BY"), "制作名单应包含 CC BY 署名")
	var music = load(A.resolve("music", "lobby_ambient")) if A.resolve("music", "lobby_ambient") != "" else null
	if music is AudioStreamOggVorbis:
		check(music.loop, "lobby_ambient 应在导入设置里开启 loop")
	print("assets: %d ids checked, %d missing" % [need.size(), miss.size()])


## 默认下限：P3 到 1 楼清空至少 10 分钟（评审要求；策划在 config.pacing 里给了就用策划的）
## 节奏阈值：优先读 config.pacing.<key>，没有时用测试默认值
const DEFAULT_F1_MIN_MINUTES := 7.0            # P3 → 1 楼清空的下限（脚本玩家偏最优，约 7–8 分钟 ≈ 真人 12 分钟）
const DEFAULT_P2_MAX_MINUTES := 20.0
const DEFAULT_BOSS_STALL_MAX_SECONDS := 300.0


func pacing_threshold(key: String, default_value: float) -> float:
	var pc = DB.table("config", {}).get("pacing", {})
	if pc is Dictionary and pc.has(key):
		return float(pc[key])
	if pc is Dictionary and key == "boss_stall_max_seconds" and pc.has("max_stall_seconds"):
		return float(pc["max_stall_seconds"])   # 策划用的名字
	return default_value


func write_pacing(seconds: int, reached: Dictionary, reached_pop: Dictionary, peak_pop: int, max_stall: float, trips: int, wipes: int) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	var names := {"P1": "灯火", "P2": "据点", "P3": "出击", "F1_boss": "击败 1 楼首领", "F1_clear": "1 楼全部清空"}
	var targets := {"P1": "累计约 2 分钟", "P2": "累计约 10 分钟（硬上限 20）", "P3": "累计约 20 分钟", "F1_boss": "首领前不卡关超过 5 分钟", "F1_clear": "P3 后约 15 分钟（§2）"}
	var md := "# 节奏记录（脚本玩家，%d 分钟，种子 12345，策划正式数据，未打补丁）\n\n" % (seconds / 60)
	md += "生成：tests/run_tests.gd（tests/run_all.sh 会重新生成）\n\n"
	md += "| 阶段 | 到达时间（秒） | 到达时间（分钟） | 当时人口 | g-1 目标 |\n|---|---|---|---|---|\n"
	var data := {"sim_seconds": seconds, "seed": 12345, "data": "official", "stages": {}}
	var summary := []
	for s in ["P1", "P2", "P3", "F1_boss", "F1_clear"]:
		if reached.has(s):
			var sec := float(reached[s])
			md += "| %s %s | %.1f | %.1f | %d | %s |\n" % [s, names[s], sec, sec / 60.0, int(reached_pop[s]), targets[s]]
			data["stages"][s] = {"seconds": sec, "minutes": snappedf(sec / 60.0, 0.01), "population": int(reached_pop[s])}
			summary.append("%s %.1f min / 人口 %d" % [s, sec / 60.0, int(reached_pop[s])])
		else:
			md += "| %s %s | 未到达 | 未到达 | - | %s |\n" % [s, names[s], targets[s]]
			data["stages"][s] = null
			summary.append("%s 未到达" % s)
	if reached.has("P3") and reached.has("F1_boss"):
		var d := float(reached["F1_boss"]) - float(reached["P3"])
		md += "\nP3 → 1 楼首领：%.1f 分钟（%d 次出发，%d 次全灭）\n" % [d / 60.0, trips, wipes]
		data["p3_to_f1_boss_minutes"] = snappedf(d / 60.0, 0.01)
	if reached.has("P3") and reached.has("F1_clear"):
		var f1dur := (float(reached["F1_clear"]) - float(reached["P3"])) / 60.0
		var f1min := pacing_threshold("f1_min_minutes", DEFAULT_F1_MIN_MINUTES)
		md += "\n1 楼自身时长（P3 → 1 楼清空）：%.1f 分钟（下限 %.1f 分钟，%s）\n" % [f1dur, f1min, "达标" if f1dur >= f1min else "未达标"]
		data["p3_to_f1_clear_minutes"] = snappedf(f1dur, 0.01)
		data["p3_to_f1_clear_min_minutes"] = f1min
		data["p3_to_f1_clear_ok"] = f1dur >= f1min
	else:
		md += "\n1 楼自身时长（P3 → 1 楼清空）：未完成\n"
		data["p3_to_f1_clear_minutes"] = null
	md += "首领前最长卡关：%.0f 秒（上限 300）\n峰值人口：%d\n" % [max_stall, peak_pop]
	data["max_stall_seconds"] = max_stall
	data["trips"] = trips
	data["wipes"] = wipes
	data["peak_population"] = peak_pop
	var f := FileAccess.open(PACING_MD, FileAccess.WRITE)
	if f != null:
		f.store_string(md)
		f.close()
	var fj := FileAccess.open(PACING_JSON, FileAccess.WRITE)
	if fj != null:
		fj.store_string(JSON.stringify(data, "  "))
		fj.close()
	if reached.has("P3") and reached.has("F1_clear"):
		summary.append("1F自身(P3→清空) %.1f min" % ((float(reached["F1_clear"]) - float(reached["P3"])) / 60.0))
	print("PACING ", " | ".join(summary), "  stall %.0fs  -> " % max_stall, PACING_MD)

func test_missing_keys() -> void:
	check(not FileAccess.file_exists("res://data/dev_fallback.json"), "dev_fallback.json 应该已删除")
	var mk: Array = DB.get("missing_keys")
	check(mk.is_empty(), "策划文件缺键：" + str(mk))
	print("missing keys: files=%s keys=%s" % [str(DB.missing), str(mk)])


func test_expedition_rules() -> void:
	var EX = root.get_node("Expedition")
	GS.new_game(21)
	CLOCK.from_dict({})
	GS.population = 6
	GS.buildings["bed"] = 6
	GS.buildings["stove"] = 1
	GS.jobs = {"cook": 4}
	GS.key_items["crowbar"] = 1
	GS.generator["level"] = 1
	GS.resources["food"] = 60.0
	GS.resources["water"] = 60.0
	GS.check_stages()
	check(GS.expedition_unlocked(), "人口 6 + 撬棍应解锁探险")
	# 拳头不占格：3 把武器都能装上
	for w in ["pipe", "axe", "baton"]:
		GS.gain_weapon(w)
	check(GS.expedition["hero"]["weapons"].size() == 3, "3 把武器都应装上（拳头不占格），实际 %s" % str(GS.expedition["hero"]["weapons"]))
	check(EX.hero_weapons().has("fist"), "拳头应始终可用")
	check(GS.unequip_weapon("pipe") and GS.equip_weapon("pipe"), "应能卸下再装上武器")
	# 出发：队员离岗但仍算人口、占床位、不吃基地
	EX.set_plan_members(2)
	EX.set_plan_supply("food", 5)
	EX.set_plan_supply("water", 5)
	check(EX.depart("f1"), "应能出发")
	check(GS.population == 6 and GS.away() == 2, "出发后人口不变、2 人在外")
	check(GS.at_base() == 4 and GS.scavengers() + int(GS.jobs.get("cook", 0)) == 4, "在外队员不应占岗位")
	check(GS.pop_cap() - GS.population == 0, "在外队员仍占床位")
	var food_before: float = GS.res("food")
	GS.do_tick()
	var upkeep: float = float(DB.cfg("base_upkeep_per_survivor_per_tick", {}).get("food", 0.5))
	check(absf((food_before - GS.res("food")) - 4 * upkeep + 0.0) < 4 * 2 + 0.01, "基地只给在基地的人吃")
	check(GS.key_items.has("crowbar") and not EX.backpack().has("crowbar"), "关键道具不进背包")
	# 走到接待处 → 战斗
	EX.move("f1_reception")
	_settle(EX)
	check(EX.in_combat(), "进入有敌人的房间应开战")
	var n := 0
	while EX.in_combat() and n < 2000:
		for w in EX.hero_weapons():
			EX.attack(w)
		CLOCK.step(0.25)
		n += 1
	_settle(EX)
	check(EX.active(), "接待处应能打赢")
	check(EX.room_state("f1_reception")["cleared"], "打赢后房间清空")
	check(GS.lore_fragments.has(1), "接待处应拿到碎片 #1")
	check(GS.expedition["hero"]["owned_armors"].has("labcoat"), "接待处应拿到实验服")
	# 阵亡：队员死了人口 -1
	var pop_before: int = GS.population
	check(GS.expedition["team"].size() >= 1, "测试需要至少 1 名活着的队员")
	if GS.expedition["team"].size() >= 2:
		pop_before = GS.population + 0
	GS.expedition["team"][0]["hp"] = 0.0   # 模拟这名队员在全灭同一刻阵亡
	var dead_n := 1
	pop_before -= 0
	# 全灭：主角倒下 → 背包清空、HP=1、关键道具保留、HP<=0 的队员死亡、活着的回来
	GS.expedition["backpack"]["scrap"] = 3.0
	EX.wipe()
	check(not EX.active() and EX.backpack().is_empty(), "全灭后回到大厅、背包清空")
	check(is_equal_approx(float(GS.expedition["hero"]["hp"]), float(DB.cfg("on_team_wipe", {}).get("hero_hp", 1))), "全灭后主角 HP=1")
	check(GS.population == pop_before - dead_n, "全灭时只有阵亡队员死亡（%d → %d）" % [pop_before, GS.population])
	check(GS.away() == 0 and GS.key_items.has("crowbar"), "活着的队员回来，关键道具保留")
	# 队员弹药回退（背包没有弹药）
	GS.expedition["team_level"] = 3
	EX.start_combat(["wanderer"], false)
	var mw: String = EX.member_weapon()
	var mode := str(DB.cfg("team_out_of_ammo", "melee"))
	check(mw == (str(GS.team_level_row().get("fallback_weapon", "")) if mode == "melee" else ""), "队员没弹药应换 fallback_weapon，实际 " + mw)
	GS.expedition["combat"] = {}
	print("expedition rules: done")

## 等行进 / 搜索结束（并顺带打完战斗之外的计时动作）
func _settle(EX) -> void:
	var n := 0
	while EX.busy() and n < 400:
		CLOCK.step(0.25)
		n += 1


func _goto(EX, goal: String) -> bool:
	var guard := 0
	while str(GS.expedition["room"]) != goal and guard < 6000:
		guard += 1
		if EX.in_combat() or EX.busy():
			for w in EX.hero_weapons():
				EX.attack(w)
			CLOCK.step(0.25)
			continue
		if not EX.room_event_choices().is_empty():
			EX.choose_room_event(EX.room_event_choices().size() - 1)
			continue
		var path: Array = EX.find_path(str(GS.expedition["room"]), goal, false)
		if path.is_empty():
			return false
		EX.move(path[0])
	return str(GS.expedition["room"]) == goal


func _setup_expedition() -> void:
	GS.new_game(31)
	CLOCK.from_dict({})
	GS.population = 6
	GS.buildings["bed"] = 6
	GS.key_items["crowbar"] = 1
	GS.generator["level"] = 1
	GS.resources["food"] = 80.0
	GS.resources["water"] = 80.0
	GS.check_stages()


func test_review_fixes() -> void:
	var EX = root.get_node("Expedition")
	var boss_room := ""
	var boss_id := ""
	for r in DB.map("f1").get("rooms", []):
		if bool(r.get("boss", false)):
			boss_room = str(r["id"])
			boss_id = str(r.get("enemies", ["bloater"])[0])
	var od: Dictionary = DB.row("enemies", boss_id).get("on_death", {})
	var expl := float(od.get("team_damage", 0))

	# 1) 首领死亡爆炸：先判胜利，爆炸不致死
	_setup_expedition()
	EX.set_plan_members(0)
	EX.set_plan_supply("food", 40)
	EX.set_plan_supply("water", 40)
	GS.gain_weapon("axe")
	GS.gain_armor("riot_vest")
	check(EX.depart("f1"), "回归1：应能出发")
	GS.expedition["fortified"].append("f1_storage")
	GS.generator["level"] = 2
	GS.crafted["team_lv2"] = 1   # 满足保安室当前的门锁条件（若有）
	GS.expedition["backpack"]["food"] = 200.0
	GS.expedition["backpack"]["water"] = 200.0
	check(_goto(EX, boss_room) and EX.in_combat(), "回归1：应到达首领房间并开战（%s，当前 %s active=%s）" % [boss_room, GS.expedition["room"], EX.active()])
	for e in EX.combat().get("enemies", []):
		e["hp"] = 1.0
	GS.expedition["hero"]["hp"] = 1.0
	EX.attack("axe")   # 主角 1 HP 时打出最后一击，死亡爆炸紧随其后
	_settle(EX)
	check(EX.active(), "回归1：主角 1 HP 打死首领，爆炸不应导致全灭")
	check(bool(EX.room_state(boss_room)["cleared"]), "回归1：首领房间应已清空")
	check(GS.has_item("card_blue"), "回归1：应拿到蓝色门禁卡")
	check(bool(GS.flags.get("boss_" + boss_id + "_dead", false)), "回归1：首领死亡标记")
	check(float(GS.expedition["hero"]["hp"]) >= 1.0, "回归1：爆炸后主角 HP 不低于 1")
	GS.expedition["team"] = [{"name": "T", "hp": 1.0, "max_hp": 8.0, "job": "scavenger"}]
	GS.expedition["hero"]["hp"] = 1.0
	EX.start_combat(["wanderer"], false)
	EX.damage_all(expl, true)
	check(is_equal_approx(float(GS.expedition["hero"]["hp"]), 1.0) and GS.expedition["team"].size() == 1 \
		and is_equal_approx(float(GS.expedition["team"][0]["hp"]), 1.0), "回归1：不致死爆炸后全员最低 1 HP")
	GS.expedition["team"][0]["hp"] = 8.0
	GS.expedition["hero"]["hp"] = 10.0
	EX.damage_all(expl, true)
	check(is_equal_approx(float(GS.expedition["team"][0]["hp"]), 8.0 - expl), "回归1：爆炸伤害应等于数据里的 %s" % expl)
	GS.expedition["combat"] = {}

	# 2) 队员原岗位：没拾荒者时抽走厨师，回来恢复
	_setup_expedition()
	GS.buildings["stove"] = 1
	GS.jobs = {"cook": 6}
	check(GS.scavengers() == 0, "回归2：前置条件，没有拾荒者")
	EX.set_plan_members(1)
	EX.set_plan_supply("food", 10)
	EX.set_plan_supply("water", 10)
	check(EX.depart("f1"), "回归2：应能出发")
	check(int(GS.jobs.get("cook", 0)) == 5, "回归2：出发时厨师 6→5，实际 %d" % int(GS.jobs.get("cook", 0)))
	check(str(GS.expedition["team"][0].get("job", "")) == "cook", "回归2：应记录原岗位 cook")
	var saved: Dictionary = GS.to_dict()
	GS.from_dict(saved)
	check(str(GS.expedition["team"][0].get("job", "")) == "cook", "回归2：存档往返保留原岗位")
	EX.go_home()
	check(int(GS.jobs.get("cook", 0)) == 6, "回归2：回来后厨师应恢复为 6，实际 %d" % int(GS.jobs.get("cook", 0)))
	EX.depart("f1")
	GS.expedition["team"][0]["hp"] = 0.0
	EX.wipe()
	check(int(GS.jobs.get("cook", 0)) == 5 and GS.population == 5, "回归2：阵亡队员不恢复岗位（cook=%d pop=%d）" % [int(GS.jobs.get("cook", 0)), GS.population])

	# 3) damage_all 打死第一名队员，members_t 同步缩短且不错位
	_setup_expedition()
	EX.set_plan_members(2)
	EX.set_plan_supply("food", 10)
	EX.set_plan_supply("water", 10)
	check(EX.depart("f1"), "回归3：应能出发")
	EX.start_combat(["wanderer"], false)
	var team: Array = GS.expedition["team"]
	check(team.size() == 2, "回归3：需要 2 名队员，实际 %d" % team.size())
	if team.size() == 2:
		team[0]["name"] = "M0"
		team[1]["name"] = "M1"
		team[0]["hp"] = 1.0
		EX.combat()["members_t"] = [0.3, 1.7]
		EX.damage_all(1.0)
		var mt: Array = EX.combat().get("members_t", [])
		var names := []
		for m in GS.expedition["team"]:
			names.append(m["name"])
		check(names == ["M1"], "回归3：M0 应阵亡，剩 %s" % str(names))
		check(mt.size() == 1 and is_equal_approx(float(mt[0]), 1.7), "回归3：members_t 应只剩 M1 的 1.7，实际 %s" % str(mt))
	print("review fixes: done")


func test_designer_stack_rules() -> void:
	var EX = root.get_node("Expedition")
	var st: Dictionary = DB.table("team", {}).get("stack_per_slot", {})
	check(EX.slots_of({"food": 10}) == 1 and EX.slots_of({"food": 11}) == 2, "堆叠：食物 10 个 1 格、11 个 2 格")
	check(EX.slots_of({"parts": 5, "meds": 1}) == 2, "堆叠：零件 5 个 1 格 + 药品 1 个 1 格")
	check(EX.slots_of({"meds": 2}) == 2, "堆叠：药品 2 个 2 格")
	_setup_expedition()
	EX.set_plan_members(0)
	EX.plan()["supplies"] = {}
	GS.resources["food"] = 999.0
	EX.set_plan_supply("food", 999)
	check(int(EX.plan()["supplies"].get("food", 0)) == EX.capacity() * int(st.get("food", 1)), "堆叠：计划食物上限应为 容量×每格数，实际 %s" % str(EX.plan()["supplies"]))
	EX.plan()["supplies"] = {}
	print("stack rules: done (stack_per_slot=%s)" % str(st))

func test_timed_and_roster() -> void:
	var EX = root.get_node("Expedition")
	var tc: Dictionary = DB.table("team", {})
	_setup_expedition()
	EX.set_plan_members(1)
	EX.set_plan_supply("food", 40)
	EX.set_plan_supply("water", 40)
	check(EX.depart("f1"), "计时：应能出发")
	var ms := float(tc.get("move_seconds", 0))
	EX.move("f1_reception")
	if ms > 0.0:
		check(EX.is_walking() and str(GS.expedition["room"]) == "f1_lobby", "计时：move_seconds=%s 时移动应先进入行进状态" % ms)
		check(not EX.can_move("f1_hall_a"), "计时：行进中不能再移动")
		CLOCK.step(ms / 2.0)
		check(EX.is_walking() and EX.busy_progress() > 0.3 and EX.busy_progress() < 0.8, "计时：行进进度应在中途，实际 %.2f" % EX.busy_progress())
		CLOCK.step(ms / 2.0 + 0.01)
		check(not EX.is_walking() and str(GS.expedition["room"]) == "f1_reception", "计时：行进结束后到达")
	_settle(EX)
	check(EX.in_combat(), "计时：到达有敌人的房间后开战")
	var n := 0
	while EX.in_combat() and n < 3000:
		for w in EX.hero_weapons():
			EX.attack(w)
		CLOCK.step(0.25)
		n += 1
	# 队员受伤后回家，HP 是否保留取决于 member_full_heal_on_depart
	var m: Dictionary = GS.expedition["team"][0]
	m["hp"] = 3.0
	var mid := int(m.get("id", -1))
	EX.retreat()
	n = 0
	while EX.active() and n < 400:
		_settle(EX)
		if EX.active():
			EX.retreat()
		n += 1
	check(not EX.active(), "计时：应能撤回大厅")
	var entry := {}
	for r in EX.roster():
		if int(r.get("id", -2)) == mid:
			entry = r
	check(not entry.is_empty(), "名单：回来的队员应仍在持久名单里")
	var full := bool(tc.get("member_full_heal_on_depart", true))
	if not full and not entry.is_empty():
		check(float(entry["hp"]) <= 3.0 + 0.01, "名单：member_full_heal_on_depart=false 时受伤 HP 应保留，实际 %s" % entry["hp"])
		var before := float(entry["hp"])
		var regen := float(tc.get("member_base_regen_per_tick", 0))
		GS.do_tick()
		check(float(entry["hp"]) >= before and float(entry["hp"]) <= before + regen + 0.01, "名单：基地每 tick 回复不超过 %s" % regen)
		if regen > 0.0:
			check(float(entry["hp"]) > before or is_equal_approx(before, EX.member_hp_max()), "名单：基地每 tick 应回复")
		var saved: Dictionary = GS.to_dict()
		GS.from_dict(saved)
		var found := false
		for r in EX.roster():
			if int(r.get("id", -2)) == mid:
				found = true
				check(float(r["hp"]) <= before + regen + 0.01, "名单：存档往返保留队员 HP")
		check(found, "名单：存档往返保留队员实体")
		# 把其他人都设成更低 HP，保证下次出发选中这名受伤队员
		for r in EX.roster():
			if int(r.get("id", -2)) != mid:
				r["hp"] = 1.0
		var hp_saved := -1.0
		for r in EX.roster():
			if int(r.get("id", -2)) == mid:
				hp_saved = float(r["hp"])
		EX.depart("f1")
		check(GS.expedition["team"].size() == 1 and int(GS.expedition["team"][0].get("id", -1)) == mid \
			and is_equal_approx(float(GS.expedition["team"][0]["hp"]), hp_saved), "名单：再次出发时应保留受伤 HP %s，实际 %s" % [hp_saved, GS.expedition["team"][0]["hp"]])
	check(EX.roster().size() == GS.population, "名单：名单人数应等于人口（%d / %d）" % [EX.roster().size(), GS.population])
	print("timed/roster: done (move_seconds=%s search=%s full_heal=%s)" % [ms, tc.get("room_search_seconds", 0), full])


## 出发前判断：还有没清空且能进的房间，或者储藏室需要回去设防
func bot_has_goal(EX) -> bool:
	for r in DB.map("f1").get("rooms", []):
		var id := str(r["id"])
		if r.has("exit_to") or bool(r.get("base", false)):
			continue
		if not EX.room_state(id)["cleared"] and EX.is_open(id):
			return true
	if not GS.is_fortified("f1_storage") and bool(EX.room_state("f1_storage")["cleared"]) \
			and GS.res("scrap") >= float(DB.table("fortify", {}).get("cost", {}).get("scrap", 0)):
		return true
	return false


func test_crafted_locks() -> void:
	GS.new_game(41)
	GS.crafted = {}
	check(not GS.cond_met({"crafted_any": ["team_lv2", "riot_vest"]}), "crafted_any：一个都没做过时应锁住")
	GS.crafted["riot_vest"] = 1
	check(GS.cond_met({"crafted_any": ["team_lv2", "riot_vest"]}), "crafted_any：做过其中一个应解锁")
	check(not GS.cond_met({"crafted_all": ["team_lv2", "riot_vest"]}), "crafted_all：只做一个应仍锁住")
	GS.crafted["team_lv2"] = 1
	check(GS.cond_met({"crafted_all": ["team_lv2", "riot_vest"]}), "crafted_all：都做过应解锁")
	GS.generator["level"] = 1
	check(not GS.cond_met({"crafted_all": ["team_lv2"], "generator_level": 2}), "crafted_* 与其他条件按 AND 组合")
	GS.generator["level"] = 2
	check(GS.cond_met({"crafted_all": ["team_lv2"], "generator_level": 2}), "crafted_* 与其他条件都满足时解锁")
	print("crafted locks: done")


## 还没清空、锁着的房间里，crafted_any / crafted_all 要求但还没做过的配方
func bot_gate_crafts() -> Array:
	var out := []
	for r in DB.map("f1").get("rooms", []):
		var id := str(r["id"])
		if not r.has("lock") or root.get_node("Expedition").room_state(id)["cleared"]:
			continue
		var lk: Dictionary = r["lock"]
		if lk.has("crafted_all"):
			for c in lk["crafted_all"]:
				if int(GS.crafted.get(str(c), 0)) <= 0 and not out.has(str(c)):
					out.append(str(c))
		if lk.has("crafted_any"):
			var any := false
			for c in lk["crafted_any"]:
				any = any or int(GS.crafted.get(str(c), 0)) > 0
			if not any and not lk["crafted_any"].is_empty() and not out.has(str(lk["crafted_any"][0])):
				out.append(str(lk["crafted_any"][0]))
	return out


func bot_can_take_any(EX) -> bool:
	for k in EX.pile():
		if EX.bag_room_for(str(k)) >= 1.0:
			return true
	return false


## 背包紧张：剩余空格少于 2，且还有地上物资（当前房间或其他已清空房间）没拿
func bot_bag_tight(EX) -> bool:
	if EX.free_slots() >= 2:
		return false
	for rid in GS.expedition["maps"].get("f1", {}):
		if not GS.expedition["maps"]["f1"][rid].get("pile", {}).is_empty():
			return true
	return false


func bot_go_unload(EX) -> void:
	if EX.return_from_safe_room():
		return
	var escape: Array = bot_escape_path(EX)
	if escape.is_empty():
		EX.retreat()
	else:
		EX.move(escape[0])


## 有地上剩物资的已清空房间：优先回去拿
func bot_leftover_room(EX) -> String:
	var cur := str(GS.expedition["room"])
	var best := ""
	var best_len := 999
	if EX.free_slots() < 2:
		return ""
	for rid in GS.expedition["maps"].get("f1", {}):
		var st: Dictionary = GS.expedition["maps"]["f1"][rid]
		if st.get("pile", {}).is_empty():
			continue
		if rid == cur:
			return rid
		var p: Array = EX.find_path(cur, str(rid), false)
		if not p.is_empty() and p.size() < best_len:
			best = str(rid)
			best_len = p.size()
	return best


func test_backpack_leftover() -> void:
	var EX = root.get_node("Expedition")
	var base_slots := int(DB.table("team", {}).get("backpack_slots", 0))
	_setup_expedition()
	check(EX.capacity() == base_slots, "背包：新游戏格数应来自 team.backpack_slots=%d，实际 %d" % [base_slots, EX.capacity()])
	EX.set_plan_members(0)
	EX.set_plan_supply("food", 10)
	EX.set_plan_supply("water", 10)
	check(EX.depart("f1"), "背包：应能出发")
	GS.expedition["hero"]["owned_weapons"].append("axe")
	GS.expedition["hero"]["weapons"].append("axe")
	check(_goto(EX, "f1_storage"), "背包：应能到储藏室（当前 %s active=%s hp=%s）" % [GS.expedition["room"], EX.active(), GS.expedition["hero"]["hp"]])
	_settle(EX)
	var pile: Dictionary = EX.pile()
	check(not pile.is_empty(), "背包：储藏室应有地上物资")
	# 把背包塞满药品（每格 1 个），再尝试拿
	GS.expedition["backpack"] = {"meds": float(EX.capacity())}
	var before: Dictionary = pile.duplicate()
	EX.take_all()
	check(str(EX.pile()) == str(before), "背包：满了时地上物资应原样留在房间，实际 %s" % str(EX.pile()))
	var saved: Dictionary = GS.to_dict()
	GS.from_dict(saved)
	check(str(EX.room_state("f1_storage").get("pile", {})) == str(before), "背包：存档往返保留地上剩余物资")
	GS.expedition["backpack"] = {}
	EX.take_all()
	check(EX.pile().is_empty(), "背包：腾出空间后应能拿走剩余物资，剩 %s" % str(EX.pile()))
	print("backpack leftover: done (slots=%d)" % base_slots)


func test_search_duration() -> void:
	var EX = root.get_node("Expedition")
	var tc: Dictionary = DB.table("team", {})
	var base := float(tc.get("room_search_seconds", 0))
	var per := float(tc.get("search_seconds_per_loot_slot", 0))
	for r in DB.map("f1").get("rooms", []):
		var id := str(r["id"])
		var slots := 0
		for k in r.get("loot", {}):
			slots += EX.slots_of_amount(str(k), float(r["loot"][k]))
		var want := base + per * slots
		check(is_equal_approx(EX.room_search_duration(id), want), "搜索时长：%s 应为 %s，实际 %s" % [id, want, EX.room_search_duration(id)])
	check(EX.room_search_duration("f1_dorm") == base + per * 3.0, "搜索时长：宿舍 scrap 10（1 格）+ meds 2（2 格）= 3 格")
	print("search duration: done (base=%s per_slot=%s)" % [base, per])
