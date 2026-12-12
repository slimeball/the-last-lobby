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
	test_assets()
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
	for id in ["stove", "purifier", "workbench", "bed", "locker", "weapon_rack", "barricade", "clinic"]:
		if id == "locker" and GS.building_count("bed") < 3:
			continue
		GS.build(id)
	if GS.can_craft("crowbar"):
		GS.craft("crowbar")
	# 分工：每步重新分配。按缺口优先：净水员、厨师各够全员消耗，再 1 名技工（维持发电机 + 零件），其余拾荒
	var pop: int = GS.population
	var each := ceili(pop * 0.5 / 2.0)
	var plan := [["purifier", each], ["cook", each], ["mechanic", 1]]
	if GS.res("water") > GS.res("food"):
		plan = [["cook", each], ["purifier", each], ["mechanic", 1]]
	for j in GS.jobs.keys():
		GS.jobs[j] = 0
	for pl in plan:
		if GS.job_available(pl[0]):
			while GS.workers(pl[0]) < pl[1] and GS.scavengers() > 0:
				GS.assign_job(pl[0], 1)


const PACING_MD := "res://tests/out/pacing.md"
const PACING_JSON := "res://tests/out/pacing.json"


func test_playthrough(seconds: int, patched: bool, write_report: bool) -> void:
	GS.new_game(12345)
	CLOCK.from_dict({})
	if patched:
		GS.resources["food"] = 50.0
		GS.resources["water"] = 50.0
	var reached := {}
	var reached_pop := {}
	var t := 0.0
	var dt := 0.5
	var peak_pop := 0
	var events_seen := {}
	while t < seconds:
		bot_step()
		CLOCK.step(dt)
		t += dt
		check_invariants("t=%.1f" % t)
		peak_pop = maxi(peak_pop, GS.population)
		for s in GS.stages:
			if not reached.has(s):
				reached[s] = t
				reached_pop[s] = GS.population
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
	var tag := "[PATCHED]" if patched else "[official data]"
	if write_report:
		write_pacing(seconds, reached, reached_pop, peak_pop)
	var problems := []
	if not reached.has("P1"):
		problems.append("没有到达 P1")
	if not reached.has("P2"):
		problems.append("没有到达 P2")
	elif reached["P2"] > 20 * 60:
		problems.append("P0–P2 用了 %.0f 秒，超过 20 分钟目标" % reached["P2"])
	if not reached.has("P3"):
		problems.append("%d 秒内没有到达 P3（人口≥5 + 撬棍），峰值人口 %d" % [seconds, peak_pop])
	for pr in problems:
		if patched:
			warns.append(tag + " " + pr)
		else:
			fails.append("PACING " + tag + " " + pr)  # 设计文档 §13 的硬性节奏上限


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


func write_pacing(seconds: int, reached: Dictionary, reached_pop: Dictionary, peak_pop: int) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	var names := {"P1": "灯火", "P2": "据点", "P3": "出击"}
	var md := "# 节奏记录（脚本玩家，%d 分钟，种子 12345，策划正式数据，未打补丁）\n\n" % (seconds / 60)
	md += "生成：tests/run_tests.gd（tests/run_all.sh 会重新生成）\n\n"
	md += "| 阶段 | 到达时间（秒） | 到达时间（分钟） | 当时人口 | g-1 目标 |\n|---|---|---|---|---|\n"
	var targets := {"P1": "累计约 2 分钟", "P2": "累计约 10 分钟", "P3": "累计约 20 分钟"}
	var data := {"sim_seconds": seconds, "seed": 12345, "data": "official", "stages": {}}
	var summary := []
	for s in ["P1", "P2", "P3"]:
		if reached.has(s):
			var sec := float(reached[s])
			md += "| %s %s | %.1f | %.2f | %d | %s |\n" % [s, names[s], sec, sec / 60.0, int(reached_pop[s]), targets[s]]
			data["stages"][s] = {"seconds": sec, "minutes": snappedf(sec / 60.0, 0.01), "population": int(reached_pop[s])}
			summary.append("%s %.1f min / 人口 %d" % [s, sec / 60.0, int(reached_pop[s])])
		else:
			md += "| %s %s | 未到达 | 未到达 | - | %s |\n" % [s, names[s], targets[s]]
			data["stages"][s] = null
			summary.append("%s 未到达" % s)
	md += "\n峰值人口：%d\n" % peak_pop
	data["peak_population"] = peak_pop
	var f := FileAccess.open(PACING_MD, FileAccess.WRITE)
	if f != null:
		f.store_string(md)
		f.close()
	var fj := FileAccess.open(PACING_JSON, FileAccess.WRITE)
	if fj != null:
		fj.store_string(JSON.stringify(data, "  "))
		fj.close()
	print("PACING ", " | ".join(summary), "  -> ", PACING_MD)


func test_missing_keys() -> void:
	check(not FileAccess.file_exists("res://data/dev_fallback.json"), "dev_fallback.json 应该已删除")
	var mk: Array = DB.get("missing_keys")
	check(mk.is_empty(), "策划文件缺键：" + str(mk))
	print("missing keys: files=%s keys=%s" % [str(DB.missing), str(mk)])
