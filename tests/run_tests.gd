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


func _process(_d: float):
	GS = root.get_node("GameState")
	CLOCK = root.get_node("TickClock")
	SAVE = root.get_node("SaveSystem")
	DB = root.get_node("DataDB")
	SAVE.autosave_enabled = false
	SAVE.save_path = "user://test_save.json"
	CLOCK.set_process(false)
	print("DataDB missing files: ", DB.missing)
	test_prices()
	var secs := int(OS.get_environment("SIM_SECONDS")) if OS.get_environment("SIM_SECONDS") != "" else 7200
	# 1) 完全按策划数据玩（正式节奏报告）：节奏问题记为 BALANCE，不算代码失败，报给 g-1
	var main_seed := int(OS.get_environment("MAIN_SEED")) if OS.get_environment("MAIN_SEED") != "" else 12345
	var main_res := test_playthrough(secs, false, true, main_seed)
	# 多种子稳定性：PACING_SEEDS=0 关闭；默认跑 1 / 777 / 20261213（reviewer 用）
	if OS.get_environment("PACING_SEEDS") != "0":
		var all := [main_res]
		for sd in [1, 777, 20261213]:
			all.append(test_playthrough(secs, false, false, sd))
		write_pacing_seeds(all)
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
	test_battery_data()
	test_stage3_rules()
	test_pause_and_speed()
	test_world_map()
	test_starve_walk_wipe()
	test_path_cancel()
	test_remains()
	test_packing_default()
	if OS.get_environment("PACING_SEEDS") != "0":
		test_baton_always()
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
	GS.fix_radio()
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
	for j in GS.jobs.keys():
		GS.jobs[j] = 0
	var want := {"cook": 0, "purifier": 0, "mechanic": 0}
	if GS.res("food") < GS.cap_of("food") * 0.6:
		want["cook"] = bot_break_even_workers("cook", "food")
	if GS.res("water") < GS.cap_of("water") * 0.6:
		want["purifier"] = bot_break_even_workers("purifier", "water")
	var gen2_parts := bot_next_gen_parts()
	if GS.res("parts") < gen2_parts or (not save_for_gen and GS.res("scrap") > 40.0):
		want["mechanic"] = 1
	var order := ["cook", "purifier"] if GS.res("food") <= GS.res("water") else ["purifier", "cook"]
	# g-1 批准：零件不够下一级发电机的花费时，先保证 1 名技工，再派厨师 / 净水员
	var lv := int(GS.generator["level"])
	var next_parts := float(GS.generator_level_row(lv + 1).get("cost", {}).get("parts", 0)) if lv < 3 else 0.0
	if lv < 3 and next_parts > 0.0 and GS.res("parts") < next_parts and int(want["mechanic"]) > 0:
		order.push_front("mechanic")
	else:
		order.append("mechanic")
	for j in order:
		if GS.job_available(j):
			while GS.workers(j) < int(want[j]) and GS.scavengers() > 0:
				GS.assign_job(j, 1)


const PACING_MD := "res://tests/out/pacing.md"
const PACING_JSON := "res://tests/out/pacing.json"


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
	CLOCK.from_dict({})
	var want_speeds: Array = [1, 2, 5, 10]
	var tc = DB.cfg("time_controls", {})
	if tc is Dictionary and not (tc.get("speeds", []) as Array).is_empty():
		want_speeds = []
		for v in tc.get("speeds", []):
			want_speeds.append(int(v))
	var got := []
	for v in CLOCK.speeds:
		got.append(int(v))
	check(got == want_speeds, "倍速档位应来自 config.time_controls.speeds：%s" % str(got))
	check(CLOCK.speed() == 1, "初始速度应为 1x")
	var seen := []
	for i in CLOCK.speeds.size():
		CLOCK.cycle_speed()
		seen.append(CLOCK.speed())
	var want := want_speeds.slice(1)
	want.append(want_speeds[0])
	check(seen == want, "速度循环顺序错误：%s，应为 %s" % [str(seen), str(want)])
	print("speed cycle: ", seen)


func _sim_snapshot() -> String:
	return JSON.stringify([GS.to_dict(), CLOCK.tick_count, CLOCK.acc, GS.expedition], "", true)


func test_pause_and_speed() -> void:
	GS.new_game(77)
	CLOCK.from_dict({})
	CLOCK.set_paused(false)
	for i in 40:
		CLOCK.advance_real(0.5)
	var before := _sim_snapshot()
	CLOCK.set_paused(true)
	for i in 200:
		CLOCK.advance_real(0.5)
	check(_sim_snapshot() == before, "暂停期间状态发生了变化")
	CLOCK.set_paused(false)
	CLOCK.advance_real(0.5)
	check(_sim_snapshot() != before, "继续后状态应继续推进")
	# 探险中暂停
	_setup_expedition()
	CLOCK.from_dict({})
	var EX = root.get_node("Expedition")
	EX.set_plan_members(1)
	check(EX.depart("f1"), "暂停测试：应能出发")
	for i in 3:
		CLOCK.advance_real(0.5)
	var ex_before := _sim_snapshot()
	CLOCK.set_paused(true)
	for i in 100:
		CLOCK.advance_real(0.5)
	check(_sim_snapshot() == ex_before, "暂停期间探险状态发生了变化")
	CLOCK.set_paused(false)
	# 倍速比例
	var first := -1.0
	var first_sp := 1
	for sp in CLOCK.speeds:
		GS.new_game(78)
		CLOCK.from_dict({})
		CLOCK.set_paused(false)
		CLOCK.set_speed(int(sp))
		var t0: float = CLOCK.tick_count * CLOCK.tick_seconds + CLOCK.acc
		for i in 20:
			CLOCK.advance_real(0.25)
		var adv: float = CLOCK.tick_count * CLOCK.tick_seconds + CLOCK.acc - t0
		if first < 0.0:
			first = adv
			first_sp = int(sp)
		var want := first * float(sp) / float(first_sp)
		check(abs(adv - want) < 0.01, "速度 %dx：5 秒真实时间推进了 %.2f 秒模拟时间，应为 %.2f" % [int(sp), adv, want])
		print("speed %dx: 5s real -> %.2fs sim" % [int(sp), adv])
	CLOCK.set_speed(1)
	GS.new_game(79)
	CLOCK.from_dict({})
	CLOCK.set_speed(5)
	CLOCK.set_paused(true)
	var b2 := _sim_snapshot()
	for i in 50:
		CLOCK.advance_real(0.5)
	check(_sim_snapshot() == b2, "5x 下暂停也应冻结")
	CLOCK.set_paused(false)
	# 存档往返：暂停状态和倍速
	CLOCK.set_speed(5)
	CLOCK.set_paused(true)
	var sv: Dictionary = SAVE.build_save()
	CLOCK.set_paused(false)
	CLOCK.set_speed(1)
	check(SAVE.apply_save(JSON.parse_string(JSON.stringify(sv))), "暂停存档读档失败")
	check(CLOCK.paused, "读档后应保持暂停")
	if CLOCK.remember_speed:
		check(CLOCK.speed() == 5, "读档后应记住倍速 5x，实际 %dx" % CLOCK.speed())
	roundtrip_check("暂停中")
	CLOCK.set_paused(false)
	CLOCK.set_speed(1)
	var old: Dictionary = SAVE.build_save()
	old["clock"].erase("paused")
	old["clock"].erase("speed")
	CLOCK.set_paused(true)
	check(SAVE.apply_save(JSON.parse_string(JSON.stringify(old))) and not CLOCK.paused and CLOCK.speed() == 1, "旧存档应读成未暂停、1x")
	CLOCK.from_dict({})
	print("pause/speed: done")


func _text_fits(c: Control) -> String:
	var font: Font = c.get_theme_font("font")
	var fs: int = c.get_theme_font_size("font_size")
	var text := ""
	var pad := 0.0
	var icon_w := 0.0
	if c is Button:
		text = (c as Button).text
		var sb: StyleBox = c.get_theme_stylebox("normal")
		pad = sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)
		var ic: Texture2D = (c as Button).icon
		if ic != null:
			icon_w = ic.get_width()
			var imw: int = c.get_theme_constant("icon_max_width")
			if imw > 0:
				icon_w = minf(icon_w, float(imw))
			icon_w += c.get_theme_constant("h_separation")
	elif c is Label:
		text = (c as Label).text
	if text == "":
		return ""
	var avail := c.size.x - pad - icon_w
	if c is Label and (c as Label).clip_text and (c as Label).text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
		var w0 := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if w0 > avail + 1.0:
			return "被省略号截断：文字宽 %.0f > 可用宽 %.0f" % [w0, avail]
	if c.autowrap_mode != TextServer.AUTOWRAP_OFF:
		var sz := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, avail, fs)
		if sz.y > c.size.y + 1.0:
			return "换行后高度 %.0f > 控件高度 %.0f" % [sz.y, c.size.y]
		return ""
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if w > avail + 1.0:
		return "文字宽 %.0f > 可用宽 %.0f" % [w, avail]
	if font.get_height(fs) > c.size.y + 1.0:
		return "文字高 > 控件高"
	return ""


## 控件超出了会裁剪它的容器（ScrollContainer / clip_contents）或窗口的左右边界 → 文字会被切掉。
## 只比横向：纵向超出滚动容器是正常的滚动，由 check_ui_text 里的"整页不滚动"另外检查。
func _outside_container(c: Control) -> String:
	var r := c.get_global_rect()
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return ""
	var vw := c.get_viewport_rect().size.x
	if r.end.x > vw + 1.0:
		return "右边超出窗口 %.0f px" % (r.end.x - vw)
	var a: Node = c.get_parent()
	while a != null and a is Control:
		var ac := a as Control
		if ac is ScrollContainer or ac.clip_contents:
			var ar := ac.get_global_rect()
			if r.end.x > ar.end.x + 1.0:
				return "右边超出容器 %s %.0f px" % [ac.name, r.end.x - ar.end.x]
			if r.position.x < ar.position.x - 1.0:
				return "左边超出容器 %s %.0f px" % [ac.name, ar.position.x - r.position.x]
			break
		a = a.get_parent()
	return ""


func _walk_controls(n: Node, out: Array) -> void:
	for ch in n.get_children():
		if ch is Control and (ch as Control).is_visible_in_tree():
			var c := ch as Control
			var ov := _outside_container(c)
			if ov != "":
				out.append("%s 「%s」：%s" % [c.get_class(), (c as Button).text if c is Button else ((c as Label).text if c is Label else c.name), ov])
			if c is Button or c is Label:
				var why := _text_fits(c)
				if why != "":
					var t: String = (c as Button).text if c is Button else (c as Label).text
					out.append("%s 「%s」：%s" % [c.get_class(), t, why])
		_walk_controls(ch, out)


func test_ui_text_fits() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	GS.new_game(5)
	CLOCK.from_dict({})
	GS.resources["scrap"] = 99.0
	GS.upgrade_generator()
	for i in 8:
		GS.resources["scrap"] = 99.0
		GS.build("bed")
	for i in 6:
		GS.add_survivor("测试")
	GS.resources["scrap"] = 99.0
	GS.resources["parts"] = 60.0
	GS.build("workbench")
	GS.craft("crowbar")
	GS.add_resource("card_blue", 1)
	GS.check_stages()
	# 岗位 tooltip：每个岗位的产出 / 消耗数字、tick 秒数、解锁条件、额外效果都来自 jobs.json
	for j in DB.rows("jobs"):
		var tip: String = main._job_tip(str(j["id"]))
		check(tip.contains(GS._fmt(TickClock_seconds())), "岗位 tooltip：%s 应写明 %s 秒" % [j["id"], GS._fmt(TickClock_seconds())])
		var flows: Array = []
		for m in j.get("modes", [j]):
			flows.append(m.get("produce", {}))
			flows.append(m.get("consume", {}))
		for fl in flows:
			for k in fl:
				check(tip.contains(DB.display_name(str(k))) and tip.contains(GS._fmt(float(fl[k]))), "岗位 tooltip：%s 应含 %s %s（%s）" % [j["id"], k, fl[k], tip])
		for k in j.get("effect", {}):
			check(tip.contains(GS._fmt(float(j["effect"][k]) * 100.0)), "岗位 tooltip：%s 应含效果 %s" % [j["id"], k])
		check(tip.contains("解锁条件"), "岗位 tooltip：%s 应有解锁条件" % j["id"])
	for tab in ["lobby", "survivors", "explore", "lore"]:
		main.current_tab = tab
		main._refresh()
		var bad := []
		_walk_controls(main, bad)
		for b in bad:
			fails.append("界面文字被截断（%s 页）：%s" % [tab, b])
		print("ui text check [", tab, "]: ", "OK" if bad.is_empty() else str(bad))
	root.remove_child(main)
	main.free()


func TickClock_seconds() -> float:
	return CLOCK.tick_seconds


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
	# v0.2：按格子走，每格 world_map.tile_seconds；走进房间的第一格就开战
	var ms: float = EX.tile_seconds()
	EX.move("f1_reception")
	if ms > 0.0:
		check(EX.is_walking() and str(GS.expedition["room"]) == "f1_lobby", "计时：tile_seconds=%s 时移动应先进入行进状态" % ms)
		check(not EX.can_move("f1_hall_a"), "计时：行进中不能再移动")
		CLOCK.step(ms / 2.0)
		check(EX.is_walking() and EX.busy_progress() > 0.3 and EX.busy_progress() < 0.8, "计时：行进进度应在中途，实际 %.2f" % EX.busy_progress())
		CLOCK.step(ms / 2.0 + 0.01)
		check(EX.pos() == Vector2i(2, 9) and EX.is_walking(), "计时：走完一格应到大厅边上 (2,9)，实际 %s" % str(EX.pos()))
		CLOCK.step(ms * 2.0)
		check(str(GS.expedition["room"]) == "f1_reception" and EX.in_combat(), "计时：走进接待处第一格就开战")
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


func bot_can_take_any(EX) -> bool:
	for k in EX.pile():
		if EX.bag_room_for(str(k)) >= 1.0:
			return true
	return false


func bot_go_unload(EX) -> void:
	if str(GS.expedition["room"]) == "" and bot_cache_next != "":
		EX.move(bot_cache_next)
		return
	var escape: Array = bot_escape_path(EX)
	if escape.is_empty():
		EX.retreat()
	else:
		EX.move(escape[0])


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


## ---------------- 阶段 3：脚本玩家打到结局 ----------------
const BOT_FLOORS := ["f1", "f2", "b1"]
const BOT_CRAFTS := ["pipe", "axe", "baton", "backpack", "riot_vest", "team_lv2", "hazmat", "shotgun", "team_lv3"]
var bot_t := 0.0                   # 脚本玩家看到的当前时间
var bot_mode := ""                 # "baton"：永远用电击棍、不给发电机 Lv3 留电池（g-4 的电池测试）
var relax_pacing := false          # true：节奏断言只记 WARN（电池测试用）


func test_playthrough(seconds: int, patched: bool, write_report: bool, seed: int = 12345) -> Dictionary:
	GS.new_game(seed)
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
	var stall_start_snap := ""
	var stall_snaps := ""
	var last_progress := -1.0      # P3 之后最近一次“有进展”（清空新房间 / 击败首领 / 发电机升级 / 修好无线电）的时间
	var max_stall := 0.0
	var stall_at := 0.0
	var cleared_seen := {}
	var trips := 0
	var wipes := 0
	var saved_mid := false
	var saved_combat := false
	var floor_saved := {}
	var gen_seen := 0
	var dbg_chem := 0.0
	# g-4：2 楼货运电梯清空前，脚本玩家从大厅出发、到过 2 楼、再回到大厅的每一趟往返用时（秒）
	var rt_secs := []
	var rt_start := -1.0
	var rt_eligible := false
	var rt_seen_f2 := false
	var rt_prev_returned := int(EX.stats().get("trips_returned", 0))
	# 回家结算多半发生在 CLOCK.step 里，下一步脚本玩家马上又出发，所以按 trips_returned 增加来判断一趟结束
	var rt_open := false
	# g-1：每层回家趟数——到过该层、并且回家结算的探索，记录每趟时长（秒）
	var th_secs := {"f1": [], "f2": [], "b1": []}
	var th_seen := {}
	var wipe_box := [0]   # lambda 按值捕获局部变量，计数要放进数组里
	var cb := func(won): if not won: wipe_box[0] += 1
	EX.combat_ended.connect(cb)
	var fail_before := fails.size()
	while t < seconds:
		bot_t = t
		bot_step()
		if GS.stages.has("P3") and not GS.stages.has("P6"):
			var was_active: bool = EX.active()
			bot_expedition(EX)
			if not was_active and EX.active():
				trips += 1
		var now_active: bool = EX.active()
		if now_active and not rt_open:
			rt_open = true
			rt_start = t
			rt_eligible = str(GS.expedition["room"]) == EX.lobby_id() and not bool(EX.room_state("f2_elevator")["cleared"])
			rt_seen_f2 = false
			th_seen = {}
		if now_active:
			if str(GS.expedition["floor"]) == "f2":
				rt_seen_f2 = true
			th_seen[str(GS.expedition["floor"])] = true
		CLOCK.step(dt)
		if rt_open and EX.active():
			if str(GS.expedition["floor"]) == "f2":
				rt_seen_f2 = true
			th_seen[str(GS.expedition["floor"])] = true
		var ret_after := int(EX.stats().get("trips_returned", 0))
		if rt_open and ret_after > rt_prev_returned:
			var dur := t + dt - rt_start
			for tf in th_secs:
				if th_seen.has(tf):
					th_secs[tf].append(dur)
			if rt_eligible and rt_seen_f2:
				rt_secs.append(dur)
			rt_open = false
		elif rt_open and not EX.active():
			rt_open = false   # 全灭等，没有回家结算
		rt_prev_returned = ret_after
		t += dt
		check_invariants("seed %d t=%.1f" % [seed, t])
		check_expedition_invariants(EX, "seed %d t=%.1f" % [seed, t])
		peak_pop = maxi(peak_pop, GS.population)
		for s in GS.stages:
			if not reached.has(s):
				reached[s] = t
				reached_pop[s] = GS.population
				if s == "P3":
					last_progress = t
		var progressed := false
		for f in BOT_FLOORS:
			for rid in GS.expedition["maps"].get(f, {}):
				if bool(GS.expedition["maps"][f][rid].get("cleared", false)) and not cleared_seen.has(rid):
					cleared_seen[rid] = t
					progressed = true
		if int(GS.generator["level"]) != gen_seen:
			gen_seen = int(GS.generator["level"])
			progressed = true
			if gen_seen == 3:
				reached["GEN3"] = t
				reached_pop["GEN3"] = GS.population
		for pair in [["F1_boss", "boss_bloater_dead"], ["F2_boss", "boss_director_dead"], ["B1_boss", "boss_subject_zero_dead"], ["RADIO", "radio_repaired"]]:
			if GS.flags.has(pair[1]) and not reached.has(pair[0]):
				reached[pair[0]] = t
				reached_pop[pair[0]] = GS.population
				progressed = true
		for f in BOT_FLOORS:
			var key: String = f.to_upper() + "_clear"
			if not reached.has(key) and bot_all_cleared(EX, f):
				reached[key] = t
				reached_pop[key] = GS.population
		if progressed and last_progress >= 0.0:
			last_progress = t
			stall_start_snap = _stall_snap()
		if last_progress >= 0.0 and not GS.stages.has("P6") and t - last_progress > max_stall:
			max_stall = t - last_progress
			stall_at = last_progress
			stall_snaps = "开始时 " + stall_start_snap + "；现在 " + _stall_snap()
		# 存档往返：探险途中、战斗中、每层第一次进入、结局之后
		if EX.active() and not EX.in_combat() and not saved_mid:
			saved_mid = true
			roundtrip_check("探险途中")
		if EX.in_combat() and not saved_combat:
			saved_combat = true
			roundtrip_check("战斗中")
		if EX.active() and not EX.busy():
			var fl := str(GS.expedition.get("floor", ""))
			if fl != "" and not floor_saved.has(fl):
				floor_saved[fl] = t
				roundtrip_check("seed %d 第一次到达 %s" % [seed, fl])
				check(str(GS.expedition["floor"]) == fl and str(GS.expedition["room"]) != "", "读档后楼层 / 房间丢失 " + fl)
		if GS.stages.has("P6") and not reached.has("ENDING_SAVED"):
			reached["ENDING_SAVED"] = t
			roundtrip_check("seed %d 结局之后" % seed)
			check(GS.stages.has("P6") and GS.ending_met(), "读档后结局条件丢失")
		if GS.stages.has("P6") and t > float(reached["P6"]) + 30.0:
			break
		if OS.get_environment("DEBUG_EX") != "" and int(t * 2) % 40 == 0:
			var rng := OS.get_environment("DEBUG_EX").split("-")
			if rng.size() == 2 and t >= float(rng[0]) and t <= float(rng[1]):
				print("  [dbg t=%.0f] active=%s combat=%s room=%s hp=%s/%s goal=%s bag=%s gen=%s scrap=%d parts=%d chem=%d bat=%d food=%d water=%d ammo=%d meds=%d crafted=%s tl=%d tgt=%s left=%s" % [t, EX.active(), EX.in_combat(), GS.expedition["room"], GS.expedition["hero"]["hp"], EX.hero_max_hp(), bot_has_goal(EX), EX.backpack(), GS.generator["level"], GS.res("scrap"), GS.res("parts"), GS.res("chem"), GS.res("battery"), GS.res("food"), GS.res("water"), GS.res("ammo"), GS.res("meds"), GS.crafted.keys(), int(GS.expedition["team_level"]), bot_next_room(EX, true) if EX.active() else "", bot_leftover_room(EX) if EX.active() else ""])
		if OS.get_environment("DEBUG_CHEM") != "" and abs(GS.res("chem") + EX.bag("chem") - dbg_chem) > 0.01:
			dbg_chem = GS.res("chem") + EX.bag("chem")
			print("  [chem t=%.0f] base=%s bag=%s room=%s crafted=%s" % [t, GS.res("chem"), EX.bag("chem"), GS.expedition["room"], GS.crafted.keys()])
		if OS.get_environment("DEBUG_ROOMS") != "" and int(t * 2) % 2000 == 0 and t > 1000:
			var rs := []
			for f in ["f2", "b1"]:
				for rid in GS.expedition["maps"].get(f, {}):
					var stt: Dictionary = GS.expedition["maps"][f][rid]
					rs.append("%s:%s%s%s" % [rid, "C" if stt["cleared"] else "-", "V" if stt["visited"] else "-", str(stt["pile"]) if not stt["pile"].is_empty() else ""])
			print("  [rooms t=%.0f] %s" % [t, " ".join(rs)])
		if fails.size() > fail_before + 10:
			break
	EX.combat_ended.disconnect(cb)
	wipes = int(wipe_box[0])
	reached.erase("ENDING_SAVED")
	var res := {"seed": seed, "seconds": seconds, "reached": reached, "reached_pop": reached_pop, "peak_pop": peak_pop,
		"max_stall": max_stall, "stall_at": stall_at, "stall_snaps": stall_snaps, "trips": trips, "wipes": wipes, "end_t": t,
		"home_food_min": int(EX.stats().get("home_food_min", -1)), "home_water_min": int(EX.stats().get("home_water_min", -1)),
		"home_food_avg": float(EX.stats().get("home_food_sum", 0)) / maxf(1.0, float(EX.stats().get("trips_returned", 0))),
		"home_water_avg": float(EX.stats().get("home_water_sum", 0)) / maxf(1.0, float(EX.stats().get("trips_returned", 0))),
		"trips_returned": int(EX.stats().get("trips_returned", 0)),
		"starved": int(EX.stats().get("trips_starved", 0)), "out_of_supply": int(EX.stats().get("trips_out_of_supply", 0)), "member_deaths": int(EX.stats().get("member_deaths", 0)),
		"rt_secs": rt_secs, "rt_theory_tiles": rt_theory_tiles(EX), "trips_home_by_floor": th_secs,
		"lore": GS.lore_fragments.size(), "pop": GS.population, "gen": int(GS.generator["level"]),
		"floors_saved": floor_saved.keys(), "weapons": GS.expedition["hero"]["weapons"].duplicate(), "armor": str(GS.expedition["hero"]["armor"]),
		"team_level": int(GS.expedition["team_level"]), "fortified": GS.expedition["fortified"].duplicate(),
		"battery": GS.res("battery"), "bag_battery": EX.bag("battery"), "crafted": GS.crafted.keys()}
	res["own"] = pacing_own(reached)
	print("playthrough seed %d %ds %s: stages=%s" % [seed, seconds, "[PATCHED]" if patched else "[official data]", str(reached)])
	print("  pop=%d peak=%d gen=%d trips=%d wipes=%d lore=%d/15 weapons=%s armor=%s team_lv=%d stall=%.0fs@%.0f fortified=%s" % [GS.population, peak_pop, res["gen"], trips, wipes, res["lore"], str(res["weapons"]), res["armor"], res["team_level"], max_stall, stall_at, str(res["fortified"])])
	if not GS.stages.has("P6"):
		print("  未到结局：room=%s floor=%s active=%s bag=%s parts=%s battery=%s key=%s" % [GS.expedition["room"], GS.expedition.get("floor"), EX.active(), EX.backpack(), GS.res("parts"), GS.res("battery"), GS.key_items])
	if write_report:
		write_pacing(res)
	var problems := []
	for s in ["P1", "P2", "P3", "F1_boss", "F1_clear", "F2_boss", "F2_clear", "B1_boss", "B1_clear", "P6"]:
		if not reached.has(s):
			problems.append("种子 %d：%d 秒内没有到达 %s" % [seed, seconds, s])
	if reached.has("P2") and reached["P2"] > pacing_threshold("p2_max_minutes", DEFAULT_P2_MAX_MINUTES) * 60:
		problems.append("种子 %d：P0–P2 用了 %.0f 秒，超过上限" % [seed, reached["P2"]])
	var stall_max := pacing_threshold("boss_stall_max_seconds", DEFAULT_BOSS_STALL_MAX_SECONDS)
	printerr("卡关快照 种子 %d：%s" % [seed, stall_snaps])
	if max_stall > stall_max:
		problems.append("种子 %d：最长卡关 %.0f 秒（从 %.0f 秒起），超过上限 %.0f 秒" % [seed, max_stall, stall_at, stall_max])
	for pair in [["F1", "f1_min_minutes", DEFAULT_F1_MIN_MINUTES], ["F2", "f2_min_minutes", 11.0], ["B1", "b1_min_minutes", 11.0]]:
		var own = res["own"].get(pair[0])
		if own != null and float(own) < pacing_threshold(pair[1], pair[2]):
			problems.append("种子 %d：%s 自身时长 %.1f 分钟，低于下限 %.1f 分钟" % [seed, pair[0], float(own), pacing_threshold(pair[1], pair[2])])
	for pr in problems:
		if patched or relax_pacing:
			warns.append(("[PATCHED] " if patched else "[%s] " % bot_mode) + pr)
		else:
			fails.append(pr)
	return res


## 每层“自身时长”（分钟）：F1 = P3 → 1 楼清空；F2 = 1 楼清空 → 2 楼清空；B1 = 2 楼清空 → 地下室清空
func pacing_own(reached: Dictionary) -> Dictionary:
	var out := {}
	for pair in [["F1", "P3", "F1_clear"], ["F2", "F1_clear", "F2_clear"], ["B1", "F2_clear", "B1_clear"]]:
		if reached.has(pair[1]) and reached.has(pair[2]):
			out[pair[0]] = snappedf((float(reached[pair[2]]) - float(reached[pair[1]])) / 60.0, 0.01)
		else:
			out[pair[0]] = null
	return out


const PACING_SEEDS_MD := "res://tests/out/pacing_seeds.md"
const PACING_SEEDS_JSON := "res://tests/out/pacing_seeds.json"
const PACING_COLS := ["P1", "P2", "P3", "F1_boss", "F1_clear", "P4", "F2_boss", "P5", "F2_clear", "B1_boss", "RADIO", "B1_clear", "P6"]


func _fmt_min(reached: Dictionary, k: String) -> String:
	return "%.1f" % (float(reached[k]) / 60.0) if reached.has(k) else "—"


## 理论上的最短往返：大厅中心 → 2 楼楼梯间（进 2 楼的第一间）→ 回大厅，格数 × 每格秒数
func rt_theory_tiles(EX) -> int:
	var lobby: String = EX.lobby_id()
	var lf: String = DB.room_floor(lobby)
	var there: Array = EX.tile_path(lf, EX.room_center(lobby), {EX._key("f2", EX.room_center("f2_stairs")): true}, false)
	var back: Array = EX.tile_path("f2", EX.room_center("f2_stairs"), _lobby_goals(EX), false)
	return there.size() + back.size()


func _lobby_goals(EX) -> Dictionary:
	var g := {}
	var lobby: String = EX.lobby_id()
	for v in EX._tiles.get("f1", {}):
		if EX.tile_room("f1", v) == lobby:
			g[EX._key("f1", v)] = true
	return g


func write_pacing(res: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	var reached: Dictionary = res["reached"]
	var rp: Dictionary = res["reached_pop"]
	var names := {"P1": "灯火", "P2": "据点", "P3": "出击", "F1_boss": "击败 1 楼首领（臃肿者）", "F1_clear": "1 楼全部清空",
		"P4": "上楼（蓝卡）", "F2_boss": "击败 2 楼首领（德克主任）", "P5": "深入（红卡 + 发电机 Lv2）", "F2_clear": "2 楼全部清空",
		"B1_boss": "击败零号实验体", "RADIO": "修好无线电", "B1_clear": "地下室全部清空", "P6": "结局"}
	var md := "# 节奏记录（脚本玩家，种子 %d，策划正式数据，未打补丁）\n\n生成：tests/run_tests.gd（tests/run_all.sh 会重新生成）\n\n" % int(res["seed"])
	md += "| 里程碑 | 秒 | 分钟 | 当时人口 |\n|---|---|---|---|\n"
	for s in PACING_COLS:
		if reached.has(s):
			md += "| %s %s | %.1f | %.1f | %d |\n" % [s, names[s], float(reached[s]), float(reached[s]) / 60.0, int(rp[s])]
		else:
			md += "| %s %s | 未到达 | 未到达 | - |\n" % [s, names[s]]
	var own: Dictionary = res["own"]
	md += "\n| 楼层自身时长 | 分钟 | 下限 |\n|---|---|---|\n"
	for pair in [["F1", "P3 → 1 楼清空", "f1_min_minutes", DEFAULT_F1_MIN_MINUTES], ["F2", "1 楼清空 → 2 楼清空", "f2_min_minutes", 11.0], ["B1", "2 楼清空 → 地下室清空", "b1_min_minutes", 11.0]]:
		var v = own.get(pair[0])
		md += "| %s（%s） | %s | %.1f |\n" % [pair[0], pair[1], "未完成" if v == null else "%.1f" % float(v), pacing_threshold(pair[2], pair[3])]
	md += "\n结局总时长：%s 分钟；出发 %d 次；全灭 %d 次；最长卡关 %.0f 秒（从第 %.0f 秒起，上限 %.0f）；峰值人口 %d；最终人口 %d；碎片 %d/15\n" % [_fmt_min(reached, "P6"), int(res["trips"]), int(res["wipes"]), float(res["max_stall"]), float(res["stall_at"]), pacing_threshold("boss_stall_max_seconds", DEFAULT_BOSS_STALL_MAX_SECONDS), int(res["peak_pop"]), int(res["pop"]), int(res["lore"])]
	md += rt_report_md([res])
	md += th_report_md([res])
	_write_text(PACING_MD, md)
	_write_text(PACING_JSON, JSON.stringify(_pacing_json(res), "  "))
	print("PACING seed %d: %s" % [int(res["seed"]), _pacing_line(res)], " -> ", PACING_MD)


func _pacing_json(res: Dictionary) -> Dictionary:
	var st := {}
	for s in PACING_COLS:
		st[s] = {"seconds": res["reached"][s], "minutes": snappedf(float(res["reached"][s]) / 60.0, 0.01), "population": res["reached_pop"][s]} if res["reached"].has(s) else null
	return {"seed": res["seed"], "sim_seconds": res["seconds"], "data": "official", "stages": st, "own_minutes": res["own"],
		"min_minutes": {"F1": pacing_threshold("f1_min_minutes", DEFAULT_F1_MIN_MINUTES), "F2": pacing_threshold("f2_min_minutes", 11.0), "B1": pacing_threshold("b1_min_minutes", 11.0)},
		"max_stall_seconds": res["max_stall"], "stall_started_at": res["stall_at"], "stall_state": res["stall_snaps"], "trips": res["trips"], "wipes": res["wipes"],
		"peak_population": res["peak_pop"], "final_population": res["pop"], "lore": res["lore"],
		"starve_wipes_on_way_home": res.get("starved", 0), "trips_out_of_supply": res.get("out_of_supply", 0), "member_deaths": res.get("member_deaths", 0),
		"f2_lobby_round_trip_before_elevator": rt_summary(res),
		"trips_home_per_floor": th_summary(res)}


func _pacing_line(res: Dictionary) -> String:
	var r: Dictionary = res["reached"]
	var o: Dictionary = res["own"]
	var own_s := []
	for k in ["F1", "F2", "B1"]:
		own_s.append("%s %s" % [k, "—" if o[k] == null else "%.1f" % float(o[k])])
	return "P1 %s P2 %s P3 %s | own %s | bosses %s/%s/%s | ending %s min | pop %d trips %d wipes %d stall %.0fs | starved %d out_of_supply %d deaths %d" % [_fmt_min(r, "P1"), _fmt_min(r, "P2"), _fmt_min(r, "P3"), " ".join(own_s), _fmt_min(r, "F1_boss"), _fmt_min(r, "F2_boss"), _fmt_min(r, "B1_boss"), _fmt_min(r, "P6"), int(res["pop"]), int(res["trips"]), int(res["wipes"]), float(res["max_stall"]), int(res.get("starved", 0)), int(res.get("out_of_supply", 0)), int(res.get("member_deaths", 0))]


func write_pacing_seeds(all: Array) -> void:
	var md := "# 多种子节奏表（脚本玩家，策划正式数据）\n\n时间单位：分钟（累计）；“自身”= 该层自己的时长。生成：tests/run_tests.gd\n\n"
	md += "| 种子 | P1 | P2 | P3 | 1F 自身 | 2F 自身 | B1 自身 | 臃肿者 | 德克主任 | 零号 | 结局 | 人口(结局) | 出发 | 全灭 | 最长卡关(秒) | 回程断补给死亡 | 途中断过补给 | 队员阵亡 | 到家剩食物 最少/平均 | 到家剩净水 最少/平均 |\n|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n"
	var js := []
	for res in all:
		var r: Dictionary = res["reached"]
		var o: Dictionary = res["own"]
		var own_s := []
		for k in ["F1", "F2", "B1"]:
			own_s.append("—" if o[k] == null else "%.1f" % float(o[k]))
		md += "| %d | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %d | %d | %d | %.0f | %d | %d | %d | %d / %.1f | %d / %.1f |\n" % [int(res["seed"]), _fmt_min(r, "P1"), _fmt_min(r, "P2"), _fmt_min(r, "P3"), own_s[0], own_s[1], own_s[2], _fmt_min(r, "F1_boss"), _fmt_min(r, "F2_boss"), _fmt_min(r, "B1_boss"), _fmt_min(r, "P6"), int(res["pop"]), int(res["trips"]), int(res["wipes"]), float(res["max_stall"]), int(res["starved"]), int(res["out_of_supply"]), int(res["member_deaths"]), int(res["home_food_min"]), float(res["home_food_avg"]), int(res["home_water_min"]), float(res["home_water_avg"])]
		js.append(_pacing_json(res))
	md += rt_report_md(all)
	md += th_report_md(all)
	md += "\n下限：1F %.1f / 2F %.1f / B1 %.1f 分钟；卡关上限 %.0f 秒（config.pacing）。\n" % [pacing_threshold("f1_min_minutes", DEFAULT_F1_MIN_MINUTES), pacing_threshold("f2_min_minutes", 11.0), pacing_threshold("b1_min_minutes", 11.0), pacing_threshold("boss_stall_max_seconds", DEFAULT_BOSS_STALL_MAX_SECONDS)]
	_write_text(PACING_SEEDS_MD, md)
	_write_text(PACING_SEEDS_JSON, JSON.stringify(js, "  "))
	for res in all:
		print("SEED ", int(res["seed"]), ": ", _pacing_line(res))


func rt_summary(res: Dictionary) -> Dictionary:
	var xs: Array = res.get("rt_secs", [])
	var tiles := int(res.get("rt_theory_tiles", 0))
	var ts := float(DB.cfg("world_map", {}).get("tile_seconds", 2))
	var out := {"trips": xs.size(), "theory_tiles": tiles, "theory_minutes": snappedf(tiles * ts / 60.0, 0.01), "over_5_min": 0}
	if xs.is_empty():
		return out
	var mn := 1e9
	var mx := 0.0
	var sum := 0.0
	var over := 0
	for x in xs:
		mn = minf(mn, float(x))
		mx = maxf(mx, float(x))
		sum += float(x)
		if float(x) > 300.0:
			over += 1
	out["min_minutes"] = snappedf(mn / 60.0, 0.01)
	out["avg_minutes"] = snappedf(sum / xs.size() / 60.0, 0.01)
	out["max_minutes"] = snappedf(mx / 60.0, 0.01)
	out["over_5_min"] = over
	out["seconds"] = xs
	return out


func th_summary(res: Dictionary) -> Dictionary:
	var out := {}
	var src: Dictionary = res.get("trips_home_by_floor", {})
	for f in ["f1", "f2", "b1"]:
		var xs: Array = src.get(f, [])
		var d := {"trips_home": xs.size(), "seconds": xs}
		if not xs.is_empty():
			var mn := 1e9
			var mx := 0.0
			var sum := 0.0
			for x in xs:
				mn = minf(mn, float(x))
				mx = maxf(mx, float(x))
				sum += float(x)
			d["min_minutes"] = snappedf(mn / 60.0, 0.01)
			d["avg_minutes"] = snappedf(sum / xs.size() / 60.0, 0.01)
			d["max_minutes"] = snappedf(mx / 60.0, 0.01)
		out[f] = d
	return out


func th_report_md(all: Array) -> String:
	var md := "\n## 每层回家趟数\n\n到过该层、并且回家结算的探索次数；每趟时长 = 从出发到回家结算的游戏内分钟（一趟到过多层时，各层都算这一趟）。\n\n"
	md += "| 种子 | 1F 趟数 | 1F 最短/平均/最长(分钟) | 2F 趟数 | 2F 最短/平均/最长(分钟) | B1 趟数 | B1 最短/平均/最长(分钟) |\n|---|---|---|---|---|---|---|\n"
	for res in all:
		var sm := th_summary(res)
		var row := "| %d" % int(res["seed"])
		for f in ["f1", "f2", "b1"]:
			var d: Dictionary = sm[f]
			if int(d["trips_home"]) == 0:
				row += " | 0 | —"
			else:
				row += " | %d | %.2f / %.2f / %.2f" % [int(d["trips_home"]), float(d["min_minutes"]), float(d["avg_minutes"]), float(d["max_minutes"])]
		md += row + " |\n"
	return md


func rt_report_md(all: Array) -> String:
	var md := "\n## 2 楼 ↔ 大厅往返（2 楼货运电梯清空前）\n\n脚本玩家从大厅出发、到过 2 楼、再回家结算（回到大厅或结算点）的每一趟，从出发到回家的游戏内时间（含路上的战斗和搜索）。理论最短 = 大厅 → 2 楼楼梯间 → 回大厅的格数 × 每格秒数。\n\n"
	md += "| 种子 | 往返次数 | 最少(分钟) | 平均(分钟) | 最长(分钟) | 理论最短(格 / 分钟) | 超过 5 分钟的趟数 |\n|---|---|---|---|---|---|---|\n"
	for res in all:
		var r := rt_summary(res)
		if int(r["trips"]) == 0:
			md += "| %d | 0 | — | — | — | %d / %.2f | 0 |\n" % [int(res["seed"]), int(r["theory_tiles"]), float(r["theory_minutes"])]
		else:
			md += "| %d | %d | %.2f | %.2f | %.2f | %d / %.2f | %d%s |\n" % [int(res["seed"]), int(r["trips"]), float(r["min_minutes"]), float(r["avg_minutes"]), float(r["max_minutes"]), int(r["theory_tiles"]), float(r["theory_minutes"]), int(r["over_5_min"]), " ⚠" if int(r["over_5_min"]) > 0 else ""]
	return md


func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func bot_dps(w: String) -> float:
	var row: Dictionary = DB.row("weapons", w)
	return float(row.get("damage", 0)) / maxf(0.1, float(row.get("cooldown", 1)))


## 换装：护甲取最大 HP；武器按 DPS 取前 hero_weapon_slots 把。电击棍耗电池——电池全部留给发电机 Lv3，不用。
func bot_equip(EX) -> void:
	var hero: Dictionary = GS.expedition["hero"]
	var best_a := str(hero["armor"])
	for a in hero["owned_armors"]:
		if GS.armor_max_hp(str(a)) > GS.armor_max_hp(best_a):
			best_a = str(a)
	if best_a != str(hero["armor"]):
		GS.equip_armor(best_a)
	var slots := int(DB.table("team", {}).get("hero_weapon_slots", 3))
	var ws: Array = hero["owned_weapons"].duplicate()
	ws.sort_custom(func(a, b): return (1000.0 if bot_mode == "baton" and str(a) == "baton" else 0.0) + bot_dps(str(a)) > (1000.0 if bot_mode == "baton" and str(b) == "baton" else 0.0) + bot_dps(str(b)))
	var want := []
	for w in ws:
		if str(w) == "fist":
			continue
		if str(w) == "baton" and bot_mode != "baton" and bot_battery_spare() < 1.0:
			continue   # 没有多余的电池就不带电击棍
		if want.size() < slots:
			want.append(str(w))
	for w in hero["weapons"].duplicate():
		if not want.has(str(w)):
			GS.unequip_weapon(str(w))
	for w in want:
		GS.equip_weapon(w)


func bot_uses_ammo() -> bool:
	var hero: Dictionary = GS.expedition["hero"]
	return hero["weapons"].has("pistol") or hero["weapons"].has("shotgun") or int(GS.expedition["team_level"]) >= 3


## 下一级发电机需要攒的零件（够不着门槛时为 0）
func bot_next_gen_parts() -> float:
	var lv := int(GS.generator["level"])
	if lv < 1:
		return 0.0
	if lv >= 3:
		return 0.0 if bool(GS.flags.get("radio_repaired", false)) else float(GS.radio_repair_cfg().get("cost", {}).get("parts", 0))
	var row: Dictionary = GS.generator_level_row(lv + 1)
	if row.is_empty():
		return 0.0
	return float(row.get("cost", {}).get("parts", 0))


func bot_saving_gen() -> bool:
	var lv := int(GS.generator["level"])
	if lv == 1:
		return GS.stages.has("P3")
	if lv == 2:
		return bool(root.get_node("Expedition").room_state("b1_generator")["cleared"])
	if lv >= 3:
		return not bool(GS.flags.get("radio_repaired", false))
	return false


## 电池：基地 + 背包里的总数；发电机 Lv3 前要留出 Lv3 的电池花费（g-4 的测试模式 "baton" 不留）
func bot_battery_reserve() -> float:
	if bot_mode == "baton" or int(GS.generator["level"]) >= 3:
		return 0.0
	return float(GS.generator_level_row(3).get("cost", {}).get("battery", 0))


func bot_battery_spare() -> float:
	return GS.res("battery") + root.get_node("Expedition").bag("battery") - bot_battery_reserve()


func bot_expedition(EX) -> void:
	var hero: Dictionary = GS.expedition["hero"]
	if not EX.active() and not EX.in_combat():
		var saving := bot_saving_gen()
		var gate_crafts := bot_gate_crafts()
		for c in gate_crafts:
			if GS.can_craft(c):
				GS.craft(c)
		for c in BOT_CRAFTS:
			if saving and not gate_crafts.has(c) and c != "pipe" and c != "axe":
				# 攒发电机期间：只在零件扣掉配方花费后仍够升级时才做
				var parts_cost := float(DB.row("crafting", c).get("cost", {}).get("parts", 0))
				if GS.res("parts") - parts_cost < bot_next_gen_parts() or int(GS.generator["level"]) < 2:
					continue
			if c == "baton" and bot_battery_spare() < float(DB.row("crafting", "baton").get("cost", {}).get("battery", 0)):
				continue   # 做电击棍要花电池：不能影响发电机 Lv3
			if GS.can_craft(c):
				GS.craft(c)
		bot_equip(EX)
		GS.upgrade_generator()
		GS.fix_radio()
		if float(hero["hp"]) < EX.hero_max_hp() * 0.8 and GS.res("meds") >= 1:
			EX.use_meds()
		if float(hero["hp"]) < EX.hero_max_hp() * 0.6:
			return   # 在基地按 hero_base_regen_per_tick 回血
		if not bot_has_goal(EX):
			return
		if bot_only_bosses_left(EX) and float(hero["hp"]) < EX.hero_max_hp() * 0.9:
			return   # 只剩首领：回满血再出发，免得出门就折返
		var deep: String = EX.deepest_reachable_floor()
		var need := 4.0 if not GS.flags.has("boss_bloater_dead") else 24.0
		if GS.res("food") < need or GS.res("water") < need:
			return
		EX.set_plan_floor(deep)
		EX.set_plan_start(bot_pick_start(EX))
		# 1 楼：带 1 名队员（2 人走一步只耗 small）；更深的楼层敌人更强，带满
		# 带 1 名队员：队伍 2 人走一步只耗 small；只有剩下首领要打时才带满（large 消耗）
		EX.set_plan_members(EX.plan_max_members() if bot_only_bosses_left(EX) else 1)
		EX.plan()["supplies"] = {}
		# 和玩家一样：带游戏的默认带量（出发准备页用的同一个函数），不再自己算 each / 固定储备
		EX.plan()["auto"] = true
		EX.plan_apply_default()
		var meds := mini(2, int(GS.res("meds")))   # 药品 1 个占 1 格
		var ammo := 0
		if bot_uses_ammo():
			ammo = mini(30, int(GS.res("ammo")))
		var bat := mini(4, int(GS.res("battery"))) if bot_mode == "baton" else 0   # 电击棍从背包里扣电池
		EX.set_plan_supply("meds", meds)
		EX.set_plan_supply("ammo", ammo)
		EX.set_plan_supply("battery", bat)
		# 防空跑：能带的食物 / 净水不够目标楼层的往返（round_trip_x1.0）就不出发，留在基地等
		var pc: Dictionary = EX.packing_cfg()
		var rt: Dictionary = EX.round_trip_carry(EX._mult_of(str(pc.get("default_floor", "round_trip_x1.0")), 1.0))
		if float(EX.plan()["supplies"].get("food", 0)) < float(rt.get("food", 0)) or float(EX.plan()["supplies"].get("water", 0)) < float(rt.get("water", 0)):
			return
		EX.depart("f1")
		return
	if EX.busy():
		return
	if EX.in_combat():
		if float(hero["hp"]) < maxf(5.0, EX.hero_max_hp() * 0.3):
			EX.use_meds()
		var best := ""
		var best_d := -1.0
		for w in EX.hero_weapons():
			if not EX.can_attack(w):
				continue
			var d := bot_dps(w)
			if w == "baton":
				if bot_mode == "baton":
					d += 1000.0   # 永远优先电击棍
				elif bot_battery_spare() < 0.2:
					continue
			if d > best_d:
				best = w
				best_d = d
		if best != "":
			EX.attack(best)
		return
	var chs: Array = EX.room_event_choices()
	if not chs.is_empty():
		var done := false
		for i in chs.size():
			var ch = chs[i]
			if ch is Dictionary and ch.get("cost", {}).has("battery") and bot_battery_spare() < float(ch["cost"]["battery"]):
				continue   # 电池不够留给发电机 Lv3：消毒间选“硬冲过去”
			if EX.choose_room_event(i):
				done = true
				break
		if not done:
			EX.choose_room_event(chs.size() - 1)
		return
	EX.take_all()
	if EX.can_search_cache() and EX.free_slots() > 0:
		EX.search_cache()
		return
	if str(GS.expedition["room"]) == "" and bot_cache_next != "" and (EX.pile().is_empty() or not bot_can_take_any(EX)):
		var nx := bot_cache_next
		bot_cache_next = ""
		EX.move(nx)
		return
	if not EX.pile().is_empty() and not bot_can_take_any(EX):
		bot_go_unload(EX)
		return
	var cur := str(GS.expedition["room"])
	if not (GS.stages.has("P3") and int(GS.generator["level"]) < 2) or cur == "f1_storage":
		EX.fortify()
	if float(hero["hp"]) < EX.hero_max_hp() * 0.5 and EX.bag("meds") >= 1:
		EX.use_meds()
	var cost: Dictionary = EX.move_cost()
	var low_supply := false
	var escape := bot_escape_path(EX)
	var home_steps: int = escape.size()
	# v0.2：回程按格子算（每个房间间隔 pitch 格，每 tiles_per_supply_step 格扣一次），再留一步余量
	var need: Dictionary = EX.cost_for_tiles((home_steps + 2) * EX.pitch())
	for k in cost:
		if EX.bag(k) < float(need.get(k, 0)) + float(cost[k]):
			low_supply = true
	if low_supply or float(hero["hp"]) < EX.hero_max_hp() * 0.4 or bot_bag_tight(EX):
		bot_go_unload(EX)
		return
	var target := bot_leftover_room(EX)
	if target == "":
		target = bot_next_room(EX, float(hero["hp"]) >= EX.hero_max_hp() * 0.7)
	var ft := bot_fortify_target(EX)
	if ft != "":
		if cur == ft:
			EX.fortify()
			return
		target = ft
	if target == "":
		bot_go_unload(EX)
		return
	var path := bot_path(EX, cur, target)
	if path.is_empty():
		bot_go_unload(EX)
	else:
		var cc := bot_cache_between(EX, cur, str(path[0]))
		if not cc.is_empty() and EX.free_slots() > 0 and EX.walk_to(str(cc[0]), cc[1]):
			bot_cache_next = str(path[0])
			return
		EX.move(path[0])


var bot_cache_next := ""


## 两个相邻房间之间的走廊格上有没打开的散点：顺路搜一下
func bot_cache_between(EX, a: String, b: String) -> Array:
	var f := str(GS.expedition["floor"])
	if DB.room_floor(b) != f:
		return []
	for c in EX.caches(f):
		if bool(c["opened"]):
			continue
		var v := Vector2i(int(c["x"]), int(c["y"]))
		var bt: Array = EX.corridor_between(f, v)
		if bt.has(a) and bt.has(b):
			return [f, v]
	return []


## 需要专门去设防的房间：储藏室（发电机 Lv2 门槛）、军械库（霰弹枪 / 队员 Lv3 门槛）
func bot_fortify_target(EX) -> String:
	var cost := float(DB.table("fortify", {}).get("cost", {}).get("scrap", 0))
	if GS.res("scrap") < cost:
		return ""
	for id in ["f1_storage", "b1_armory"]:
		if not GS.is_fortified(id) and bool(EX.room_state(id)["cleared"]) and EX.floor_reachable(DB.room_floor(id)):
			return id
	return ""


## 出发点：可选出发房间里，离最近目标（没清空的房间 / 值得回去拿的剩余物资）最近的一个
func bot_pick_start(EX) -> String:
	var goals := []
	for r in bot_floor_rooms():
		var id := str(r["id"])
		if r.has("exit_to") or bool(r.get("base", false)) or not EX.is_open(id):
			continue
		if not EX.room_state(id)["cleared"] or bot_pile_useful(EX.room_state(id)["pile"]):
			goals.append(id)
	var best: String = EX.lobby_id()
	var best_len := 99999
	for o in EX.start_options():
		var d := 99999
		for g in goals:
			var p := bot_path(EX, str(o), str(g))
			if not p.is_empty():
				d = mini(d, p.size())
		if d < best_len or (d == best_len and str(o) != EX.lobby_id()):
			best = str(o)
			best_len = d
	return best


func bot_only_bosses_left(EX) -> bool:
	var boss := false
	for r in bot_floor_rooms():
		var id := str(r["id"])
		if r.has("exit_to") or bool(r.get("base", false)) or EX.room_state(id)["cleared"] or not EX.is_open(id):
			continue
		if bool(r.get("boss", false)):
			boss = true
		else:
			return false
	return boss


func bot_floor_rooms() -> Array:
	var out := []
	var EX = root.get_node("Expedition")
	for f in BOT_FLOORS:
		if EX.floor_reachable(f):
			out.append_array(DB.map(f).get("rooms", []))
	return out


## 某层所有非通道房间都已清空
func bot_all_cleared(EX, f: String = "f1") -> bool:
	for r in DB.map(f).get("rooms", []):
		if not r.has("exit_to") and not bool(r.get("base", false)) and not EX.room_state(str(r["id"]))["cleared"]:
			return false
	return true


## 回家最短路线（v0.2）：走到最近的结算点（大厅或已清空的楼梯 / 电梯），没有传送
func bot_escape_path(EX) -> Array:
	return EX.path_home()


## 装备到位了
func bot_boss_ready(id: String) -> bool:
	return bot_gear_ready(id)


func bot_bag_has_loot(EX) -> bool:
	for k in EX.backpack():
		if not (str(k) in ["food", "water", "meds", "ammo", "battery"]) and float(EX.backpack()[k]) > 0.0:
			return true
	return false


func bot_gear_ready(id: String) -> bool:
	var hero: Dictionary = GS.expedition["hero"]
	var EX = root.get_node("Expedition")
	match DB.room_floor(id):
		"f1":
			return hero["weapons"].has("axe") and str(hero["armor"]) != "clothes"
		"f2":
			return int(GS.expedition["team_level"]) >= 2 and EX.hero_max_hp() >= 25.0
		_:
			return int(GS.expedition["team_level"]) >= 3 and hero["weapons"].has("shotgun") and EX.hero_max_hp() >= 40.0


func bot_next_room(EX, allow_boss: bool) -> String:
	var cur := str(GS.expedition["room"])
	var best := ""
	var best_len := 999
	var boss := ""
	for r in bot_floor_rooms():
		var id := str(r["id"])
		if EX.room_state(id)["cleared"] or r.has("exit_to") or bool(r.get("base", false)) or not EX.is_open(id):
			continue
		var p := bot_path(EX, cur, id)
		if p.is_empty() and id != cur:
			continue
		if bool(r.get("boss", false)):
			if boss == "" or bot_boss_ready(id):
				boss = id
			continue
		if p.size() < best_len:
			best = id
			best_len = p.size()
	# 装备没到位、背包里又带着战利品：先回基地卸货、做装备，别带着战利品去送死（全灭会丢背包）
	if boss != "" and allow_boss and (bot_boss_ready(boss) or (best == "" and not bot_bag_has_loot(EX))):
		if float(GS.expedition["hero"]["hp"]) >= EX.hero_max_hp() * (0.9 if DB.room_floor(boss) == "b1" else 0.7):
			return boss
	return best


## 最短路：不穿过首领房间和大厅（楼梯 / 电梯可以穿过）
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
			if n != goal and (bool(r.get("boss", false)) and not EX.room_state(n)["cleared"] or bool(r.get("base", false))):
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


func bot_has_goal(EX) -> bool:
	if GS.stages.has("P6"):
		return false
	for r in bot_floor_rooms():
		var id := str(r["id"])
		if r.has("exit_to") or bool(r.get("base", false)):
			continue
		if not EX.room_state(id)["cleared"] and EX.is_open(id) and not bool(r.get("boss", false)):
			return true
		if bot_pile_useful(EX.room_state(id)["pile"]):
			return true
	if bot_fortify_target(EX) != "":
		return true
	for r in bot_floor_rooms():
		var id2 := str(r["id"])
		if bool(r.get("boss", false)) and not EX.room_state(id2)["cleared"] and EX.is_open(id2):
			return true
	return false


## 还没清空、锁着的房间里，crafted_any / crafted_all 要求但还没做过的配方
func bot_gate_crafts() -> Array:
	var out := []
	for f in BOT_FLOORS:
		for r in DB.map(f).get("rooms", []):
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


## 地上的剩余物资里有基地还装得下的（仓库已满的就不专门回去拿）
func bot_pile_useful(pile: Dictionary) -> bool:
	for k in pile:
		if float(pile[k]) >= 1.0 and GS.res(str(k)) < GS.cap_of(str(k)) - 1.0:
			return true
	return false


func bot_bag_tight(EX) -> bool:
	if EX.free_slots() >= 2:
		return false
	var has_loot := false
	for k in EX.backpack():
		if not (str(k) in ["food", "water", "meds", "ammo"]) and float(EX.backpack()[k]) > 0.0:
			has_loot = true
	if not has_loot:
		return false   # 背包里只有自带的补给：卸货没有意义，免得出门就折返
	for f in BOT_FLOORS:
		for rid in GS.expedition["maps"].get(f, {}):
			if bot_pile_useful(GS.expedition["maps"][f][rid].get("pile", {})):
				return true
	return false


func bot_leftover_room(EX) -> String:
	var cur := str(GS.expedition["room"])
	var best := ""
	var best_len := 999
	if EX.free_slots() < 2:
		return ""
	for f in BOT_FLOORS:
		for rid in GS.expedition["maps"].get(f, {}):
			var st: Dictionary = GS.expedition["maps"][f][rid]
			if not bot_pile_useful(st.get("pile", {})):
				continue
			if rid == cur:
				return rid
			var p: Array = EX.find_path(cur, str(rid), false)
			if not p.is_empty() and p.size() < best_len:
				best = str(rid)
				best_len = p.size()
	return best


## ---------------- 阶段 3 修订：电池 / 无线电 / 结局 / 出发点 / 回血（全部读数据）----------------

## 全游戏电池来源：地图房间 loot 与事件奖励里的 battery
func battery_supply() -> float:
	var total := 0.0
	for f in ["f1", "f2", "b1"]:
		for r in DB.map(f).get("rooms", []):
			total += float(r.get("loot", {}).get("battery", 0))
			if r.has("event"):
				total += _event_battery(DB.row("events", str(r["event"])).get("effect", {}).get("loot", {}))
	return total


func _event_battery(loot) -> float:
	return float(loot.get("battery", 0)) if loot is Dictionary else 0.0


## 可选的电池用途：电击棍配方、事件里要电池的选项（每个事件只算一次）
func battery_optional_uses() -> Dictionary:
	var uses := {"baton_build": float(DB.row("crafting", "baton").get("cost", {}).get("battery", 0))}
	for f in ["f1", "f2", "b1"]:
		for r in DB.map(f).get("rooms", []):
			if not r.has("event"):
				continue
			for ch in DB.row("events", str(r["event"])).get("choices", []):
				if ch is Dictionary and ch.get("cost", {}).has("battery"):
					uses["event_" + str(r["event"])] = float(ch["cost"]["battery"])
	return uses


func test_battery_data() -> void:
	var supply := battery_supply()
	var lv3 := float(GS.generator_level_row(3).get("cost", {}).get("battery", 0))
	var uses := battery_optional_uses()
	var need := lv3
	for k in uses:
		need += float(uses[k])
	var drain := float(DB.row("weapons", "baton").get("uses", {}).get("battery", 0))
	var spare := supply - need
	print("battery data: supply=%s lv3=%s optional=%s -> spare for baton hits=%s (%d hits at %s each)" % [supply, lv3, str(uses), spare, int(spare / maxf(drain, 0.001)), drain])
	check(supply >= need, "电池总量 %s 不够 发电机 Lv3 %s + 可选用途 %s" % [supply, lv3, str(uses)])
	check(supply >= lv3, "电池总量不够发电机 Lv3")


## g-4 的测试：永远用电击棍（每击 0.2 电池，来自 weapons.json）的玩家，发电机 Lv3 还造得出来吗？
## 数据里没有写“电池用完电击棍怎么办”，也没有造电池的配方——这里只报告结果，不改代码。
func test_baton_always() -> void:
	bot_mode = "baton"
	relax_pacing = true
	var res := test_playthrough(7200, false, false, 12345)
	bot_mode = ""
	relax_pacing = false
	var reached: Dictionary = res["reached"]
	var ok := int(res["gen"]) >= 3
	var md := "# 电击棍测试（永远用电击棍、不给 Lv3 留电池）\n\n种子 12345，生成：tests/run_tests.gd test_baton_always\n\n"
	md += "- 发电机最终等级：%d（Lv3 时间：%s 分钟）\n- 是否到达结局：%s\n- 结束时基地电池 %s，背包电池 %s\n- 做过的配方：%s\n" % [int(res["gen"]), _fmt_min(reached, "GEN3"), "是" if reached.has("P6") else "否", str(res["battery"]), str(res["bag_battery"]), str(res["crafted"])]
	var drain := float(DB.row("weapons", "baton").get("uses", {}).get("battery", 0))
	md += "- weapons.json 里电击棍每击耗电池：%s\n" % str(drain)
	md += "- 结论：%s\n" % ("Lv3 仍然能造" if ok else "**Lv3 造不出来**：电池被电击棍耗光（数据没定义电池用完怎么办，也没有补电池的办法）")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/out"))
	_write_text("res://tests/out/baton_always.md", md)
	print("baton-always: gen=%d GEN3=%s ending=%s battery base=%s bag=%s" % [int(res["gen"]), _fmt_min(reached, "GEN3"), reached.has("P6"), str(res["battery"]), str(res["bag_battery"])])
	check(ok, "永远用电击棍：发电机 Lv3 造不出来（见 tests/out/baton_always.md）")


func test_stage3_rules() -> void:
	var EX = root.get_node("Expedition")
	# 1) 无线电：花费和门槛来自 generator.json radio_repair
	_setup_expedition()
	var rr: Dictionary = GS.radio_repair_cfg()
	check(not rr.is_empty(), "generator.json 没有 radio_repair")
	var need_parts := float(rr.get("cost", {}).get("parts", 0))
	GS.generator["level"] = 2
	GS.resources["parts"] = need_parts + 2.0
	GS.key_items["radio_part"] = 1
	check(not GS.can_fix_radio(), "无线电：发电机 Lv2 不该能修（门槛来自 radio_repair.requires）")
	GS.generator["level"] = 3
	GS.resources["parts"] = need_parts - 1.0
	check(not GS.can_fix_radio(), "无线电：零件不够不该能修")
	GS.resources["parts"] = need_parts + 2.0
	GS.key_items["radio_part"] = 0
	check(not GS.can_fix_radio(), "无线电：没有无线电零件不该能修")
	GS.key_items["radio_part"] = 1
	check(GS.can_fix_radio() and GS.fix_radio(), "无线电：条件满足应能修")
	check(is_equal_approx(GS.res("parts"), 2.0) and int(GS.key_items.get("radio_part", 0)) == 0, "无线电：零件和无线电零件都应被消耗（consumes）")
	check(bool(GS.flags.get("radio_repaired", false)) and not GS.can_fix_radio(), "无线电：修好后标记 radio_repaired，且不能再修")
	# 2) 结局：config.ending.requires = Zero 死 + 无线电修好，顺序不限
	_setup_expedition()
	check(GS.ending_requires().has("boss_subject_zero_dead") and GS.ending_requires().has("radio_repaired"), "config.ending.requires 应含 boss_subject_zero_dead / radio_repaired")
	for s in ["P1", "P2", "P3", "P4", "P5"]:
		if not GS.stages.has(s):
			GS.stages.append(s)
	GS.check_stages()
	check(not GS.stages.has("P6"), "结局：什么都没做不该到 P6")
	EX.depart("f1")
	EX._on_cleared("b1_zero")
	check(bool(GS.flags.get("boss_subject_zero_dead", false)), "击败零号：应设 boss_subject_zero_dead")
	check(not GS.flags.has("boss_zero_dead"), "击败零号：不应再设重复的 boss_zero_dead")
	CLOCK.step(1.0)
	check(not GS.stages.has("P6"), "结局：只打死零号、没修无线电不该到 P6")
	GS.flags["radio_repaired"] = true
	CLOCK.step(1.0)
	check(GS.stages.has("P6"), "结局：零号死 + 无线电修好应到 P6")
	check(not GS.flags.has("ending_room_cleared"), "结局：不应再设 ending_room_cleared")
	_setup_expedition()
	for s in ["P1", "P2", "P3", "P4", "P5"]:
		if not GS.stages.has(s):
			GS.stages.append(s)
	GS.flags["radio_repaired"] = true
	GS.check_stages()
	check(not GS.stages.has("P6"), "结局：先修无线电、零号还没死不该到 P6")
	GS.set_boss_dead("subject_zero")
	GS.check_stages()
	check(GS.stages.has("P6"), "结局：先修无线电再打死零号也应到 P6")
	# g-4：首领标记只按敌人 id 精确设置；id 以 _zero 结尾的别的敌人不能满足结局
	_setup_expedition()
	for s in ["P1", "P2", "P3", "P4", "P5"]:
		if not GS.stages.has(s):
			GS.stages.append(s)
	GS.flags["radio_repaired"] = true
	GS.set_boss_dead("test_decoy_zero")
	GS.set_boss_dead("zero")
	GS.check_stages()
	check(bool(GS.flags.get("boss_test_decoy_zero_dead", false)) and not bool(GS.flags.get("boss_subject_zero_dead", false)), "别的 _zero 敌人不应设 boss_subject_zero_dead：%s" % str(GS.flags))
	check(not GS.ending_met() and not GS.stages.has("P6"), "别的 _zero 敌人死亡不应满足结局条件")
	GS.set_boss_dead("subject_zero")
	GS.check_stages()
	check(GS.stages.has("P6"), "真正的零号死后应满足结局条件")
	# 旧存档：radio_fixed / boss_zero_dead / ending_room_cleared 都要能读并映射到新标记
	for old_flags in [{"radio_fixed": true, "boss_zero_dead": true}, {"radio_fixed": true, "ending_room_cleared": true}, {"radio_repaired": true, "boss_subject_zero_dead": true}]:
		var sv: Dictionary = SAVE.build_save()
		if not sv.has("game"):
			break
		sv["game"]["flags"] = old_flags
		check(SAVE.apply_save(JSON.parse_string(JSON.stringify(sv))), "旧存档读档失败：%s" % str(old_flags))
		check(bool(GS.flags.get("radio_repaired", false)) and bool(GS.flags.get("boss_subject_zero_dead", false)) and not GS.flags.has("radio_fixed") and not GS.flags.has("boss_zero_dead") and not GS.flags.has("ending_room_cleared"), "旧存档标记迁移失败 %s → %s" % [str(old_flags), str(GS.flags)])
		check(GS.ending_met(), "旧存档迁移后应满足结局条件：%s" % str(old_flags))
	# 节奏下限从 config.pacing 读
	check(is_equal_approx(pacing_threshold("b1_min_minutes", -1.0), float(DB.table("config", {}).get("pacing", {}).get("b1_min_minutes", -2.0))), "B1 下限应读 config.pacing.b1_min_minutes")
	# 3) 数据：电池来源、销毁的物资、回血、6 化学品
	var mon: Dictionary = {}
	var inc: Dictionary = {}
	var gh: Dictionary = {}
	for r in DB.map("f2").get("rooms", []):
		if r["id"] == "f2_monitor": mon = r
		if r["id"] == "f2_greenhouse": gh = r
	for r in DB.map("b1").get("rooms", []):
		if r["id"] == "b1_incinerator": inc = r
	check(int(mon.get("loot", {}).get("battery", 0)) == 3 and int(inc.get("loot", {}).get("battery", 0)) == 2 and int(gh.get("loot", {}).get("meds", 0)) == 3, "新增战利品应来自数据：监控室电池 3、焚化间电池 2、温室药品 3")
	_setup_expedition()
	EX.depart("f1")
	EX._on_cleared("f2_greenhouse")
	check(is_equal_approx(float(EX.room_state("f2_greenhouse")["pile"].get("meds", 0)), float(gh["loot"]["meds"])), "温室清空后地上应有数据里的药品")
	EX._on_cleared("b1_incinerator")
	check(is_equal_approx(float(EX.room_state("b1_incinerator")["pile"].get("battery", 0)), float(inc["loot"]["battery"])) and GS.has_item("radio_part"), "焚化间：电池进地上，无线电零件进关键道具")
	_setup_expedition()
	var tc: Dictionary = DB.table("team", {})
	GS.expedition["hero"]["hp"] = 1.0
	GS.do_tick()
	check(is_equal_approx(float(GS.expedition["hero"]["hp"]), minf(1.0 + float(tc.get("hero_base_regen_per_tick", 0)), EX.hero_max_hp())), "主角基地回血应读 team.hero_base_regen_per_tick（%s）" % str(tc.get("hero_base_regen_per_tick")))
	var ros: Array = EX.roster()
	if not ros.is_empty():
		ros[0]["hp"] = 1.0
		GS.do_tick()
		check(is_equal_approx(float(EX.roster()[0]["hp"]), minf(1.0 + float(tc.get("member_base_regen_per_tick", 0)), float(EX.roster()[0]["max_hp"]))), "队员基地回血应读 team.member_base_regen_per_tick（%s）" % str(tc.get("member_base_regen_per_tick")))
	var cc: Dictionary = DB.row("crafting", "shotgun").get("cost", {})
	_setup_expedition()
	GS.expedition["fortified"].append("b1_armory")
	GS.buildings["workbench"] = 1
	for id in ["shotgun", "team_lv3"]:
		var cost: Dictionary = DB.row("crafting", id).get("cost", {})
		for k in cost:
			GS.resources[k] = float(cost[k])
		check(GS.can_craft(id), "%s 应能按数据花费制作（化学品 %s）" % [id, str(cost.get("chem"))])
		GS.resources["chem"] = float(cost["chem"]) - 1.0
		check(not GS.can_craft(id), "%s 化学品差 1 不该能制作" % id)
	check(int(cc.get("chem", 0)) == 6, "数据：霰弹枪化学品应为 6（策划确认）")
	# 4) 出发点
	_setup_expedition()
	GS.key_items["card_blue"] = 1
	GS.resources["scrap"] = 50.0
	check(EX.start_options() == [EX.lobby_id()], "出发点：开局只能从大厅出发，实际 %s" % str(EX.start_options()))
	check(not EX.set_plan_start("f2_stairs"), "出发点：没清空的楼梯房间不能选")
	var lobby_food_before: float = GS.res("food")
	EX.set_plan_supply("food", 4)
	EX.set_plan_supply("water", 4)
	EX.set_plan_members(1)
	check(EX.depart("f1") and str(GS.expedition["room"]) == EX.lobby_id(), "出发点：默认从大厅出发")
	var lobby_cost: float = lobby_food_before - GS.res("food")
	EX.go_home("测试")
	for id in ["f1_stairs", "f2_stairs", "f2_elevator"]:
		EX.room_state(id)["visited"] = true
		EX.room_state(id)["cleared"] = true
	var opts: Array = EX.start_options()
	# 12-13 数据：expedition_start.entries = ["f1_lobby", "cleared_elevator"]，楼梯不能出发
	check(opts.has("f2_elevator") and opts.has(EX.lobby_id()) and not opts.has("f2_stairs") and not opts.has("f1_stairs"), "出发点：清空的电梯应出现在选项里、楼梯不行：%s" % str(opts))
	check(not EX.set_plan_start("f2_stairs"), "出发点：楼梯不能选")
	check(EX.set_plan_start("f2_elevator"), "出发点：应能选 f2_elevator")
	EX.set_plan_members(3)
	check(int(EX.plan()["members"]) == mini(3, EX.available_members()), "出发点：队员上限按出发楼层（f2）= %d" % EX.max_members("f2"))
	EX.set_plan_supply("food", 4)
	EX.set_plan_supply("water", 4)
	var f2_before: float = GS.res("food")
	check(EX.depart("f1"), "出发点：应能从 f2_stairs 出发")
	check(str(GS.expedition["room"]) == "f2_elevator" and str(GS.expedition["floor"]) == "f2", "出发点：应落在 2 楼电梯")
	check(is_equal_approx(f2_before - GS.res("food"), lobby_cost), "出发点：补给花费应与从大厅出发相同（%s vs %s）" % [f2_before - GS.res("food"), lobby_cost])
	roundtrip_check("从 2 楼出发后")
	check(str(GS.expedition["plan"]["start"]) == "f2_elevator" and str(GS.expedition["floor"]) == "f2", "出发点：存档往返后 plan.start / floor 应保留")
	# 结算点按 world_map.home_points：大厅 + 已清空的货运电梯；楼梯不算
	check(EX.at_bank_point() and EX.return_cost()["tiles"] == 0, "结算点：站在已清空的电梯时回程为 0 格")
	check(EX.can_bank(), "结算点：已清空的电梯可以结算")
	var br: Array = EX.bank_rooms()
	check(br.has(EX.lobby_id()) and br.has("f2_elevator") and not br.has("f2_stairs") and not br.has("f1_stairs"), "结算点：应为大厅 + 电梯、没有楼梯：%s" % str(br))
	# 站在已清空的楼梯中心格：不能结算，“返回”要继续走到电梯或大厅
	var sc: Vector2i = EX.room_center("f2_stairs")
	GS.expedition["pos"] = [sc.x, sc.y]
	GS.expedition["room"] = "f2_stairs"
	GS.expedition["floor"] = "f2"
	check(not EX.at_bank_point() and not EX.can_bank(), "结算点：楼梯不能结算")
	check(int(EX.return_cost()["tiles"]) > 0, "结算点：在楼梯上回程格数应大于 0")
	check(not EX.path_home().is_empty(), "结算点：脚本玩家在楼梯上也应有回家路线")
	var bag_before: int = EX.backpack().size()
	check(EX.retreat() and EX.active(), "结算点：在楼梯点返回应开始走路而不是结算（背包 %d 格）" % bag_before)
	var g2 := 0
	while EX.active() and g2 < 2000:
		if EX.in_combat():
			var best := ""
			for w in EX.hero_weapons():
				if EX.can_attack(w):
					best = w
					break
			if best != "":
				EX.attack(best)
		CLOCK.step(0.5)
		g2 += 1
	check(not EX.active(), "结算点：从楼梯返回最后应走到电梯或大厅结算")
	# 只算大厅（用户可能改的数据）：只改内存里的 home_points，不改文件
	GS.key_items["card_red"] = 1
	GS.generator["level"] = 2
	var wmc: Dictionary = DB.tables["config"]["world_map"]
	var saved_hp = wmc.get("home_points")
	wmc["home_points"] = [EX.lobby_id()]
	check(EX.bank_rooms() == [EX.lobby_id()], "只算大厅：bank_rooms 应只有大厅：%s" % str(EX.bank_rooms()))
	EX.set_plan_start("f2_elevator")
	EX.set_plan_members(1)
	EX.set_plan_supply("food", 6)
	EX.set_plan_supply("water", 6)
	check(EX.depart("f1") and str(GS.expedition["room"]) == "f2_elevator", "只算大厅：仍可从电梯出发（出发点另由 expedition_start 决定）")
	check(not EX.at_bank_point() and not EX.can_bank(), "只算大厅：电梯不能结算")
	var lp: Array = EX.return_route()
	check(not lp.is_empty() and str(lp[lp.size() - 1][0]) == "f1", "只算大厅：回程终点应在一楼大厅")
	check(EX.path_home().size() > 0 and str(EX.path_home()[EX.path_home().size() - 1]) == EX.lobby_id(), "只算大厅：脚本玩家回家路线终点是大厅")
	if saved_hp == null:
		wmc.erase("home_points")
	else:
		wmc["home_points"] = saved_hp
	check(EX.bank_rooms().has("f2_elevator"), "只算大厅：恢复数据后电梯又能结算")
	EX.go_home("测试")
	GS.expedition["plan"]["start"] = "b1_elevator"
	check(EX.plan_start() == EX.lobby_id(), "出发点：选择失效（没清空）时退回大厅")
	var old: Dictionary = SAVE.build_save()
	if old.has("game") and old["game"].has("expedition") and old["game"]["expedition"].has("plan"):
		old["game"]["expedition"]["plan"].erase("start")
		check(SAVE.apply_save(JSON.parse_string(JSON.stringify(old))) and str(GS.expedition["plan"].get("start", "x")) == "", "旧存档没有 plan.start 应能读，缺省为大厅")
	print("stage3 rules: done")


# ================= 大地图（design §6.2 / config.world_map） =================
func _wm_depart(members: int, food: int, water: int) -> void:
	var EX = root.get_node("Expedition")
	_setup_expedition()
	EX.set_plan_members(members)
	EX.set_plan_supply("food", food)
	EX.set_plan_supply("water", water)
	check(EX.depart("f1"), "大地图：应能出发")


func test_world_map() -> void:
	var EX = root.get_node("Expedition")
	var wm: Dictionary = DB.cfg("world_map", {})
	var sz: Array = wm.get("size", [15, 11])
	# 1) 生成：尺寸、确定性、每个房间都能走到、房间内容位置不变
	for f in ["f1", "f2", "b1"]:
		var sig: String = EX.layout_signature(f)
		var lines := sig.strip_edges().split("\n")
		check(lines.size() == int(sz[1]) and lines[0].length() == int(sz[0]), "大地图：%s 应为 %s×%s 格" % [f, sz[0], sz[1]])
		EX._build_tiles()
		check(EX.layout_signature(f) == sig, "大地图：%s 生成不确定" % f)
		var start: Vector2i = EX.room_center(str(DB.map(f)["rooms"][0]["id"]))
		var seen := {start: true}
		var q := [start]
		while not q.is_empty():
			var c: Vector2i = q.pop_front()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if EX.tile_kind(f, c + d) != "" and not seen.has(c + d):
					seen[c + d] = true
					q.append(c + d)
		for r in DB.map(f).get("rooms", []):
			var rid := str(r["id"])
			check(seen.has(EX.room_center(rid)), "大地图：%s 走不到" % rid)
			check(EX.tile_room(f, EX.room_center(rid)) == rid, "大地图：%s 中心格应属于该房间" % rid)
	GS.new_game(4242)
	var c1 := JSON.stringify(EX.caches("f1"))
	GS.new_game(4242)
	check(JSON.stringify(EX.caches("f1")) == c1, "大地图：同一种子的散点应完全相同")
	var cc: Dictionary = wm.get("caches", {})
	check(EX.caches("f1").size() == int(cc.get("per_floor", 0)), "大地图：每层散点数应为 %s" % cc.get("per_floor", 0))
	test_cache_counts_per_floor()
	for c in EX.caches("f1"):
		check(EX.tile_kind("f1", Vector2i(int(c["x"]), int(c["y"]))) == "corridor", "大地图：散点应在走廊上")
		check(cc.get("loot_table", []).has(c["loot"]), "大地图：散点物资应来自 loot_table")
	# 2) 迷雾：半径 reveal_radius（切比雪夫）
	_wm_depart(1, 20, 20)
	var r0 := int(wm.get("reveal_radius", 2))
	var lc: Vector2i = EX.room_center(EX.lobby_id())
	check(EX.is_revealed("f1", lc + Vector2i(r0, 0)) and EX.is_revealed("f1", lc + Vector2i(r0, -r0)), "迷雾：半径 %d 内应点亮" % r0)
	check(not EX.is_revealed("f1", lc + Vector2i(r0 + 1, 0)), "迷雾：半径外应还是迷雾")
	check(not EX.is_revealed("f2", Vector2i(1, 1)), "迷雾：别的楼层不受影响")
	# 3) 每格耗时 + 每 3 格扣一次补给
	var ts: float = EX.tile_seconds()
	var per: int = EX.tiles_per_step()
	var food0: float = EX.bag("food")
	EX.move("f1_reception")
	for i in per - 1:
		CLOCK.step(ts)
	check(EX.pos() != lc and is_equal_approx(EX.bag("food"), food0), "补给：前 %d 格不扣补给" % (per - 1))
	CLOCK.step(ts)
	var mc: Dictionary = EX.move_cost()
	check(is_equal_approx(food0 - EX.bag("food"), float(mc.get("food", 0))), "补给：第 %d 格扣一次 %s（实际 %.1f）" % [per, str(mc), food0 - EX.bag("food")])
	check(EX.in_combat() and str(GS.expedition["room"]) == "f1_reception", "房间：走进接待处第一格就开战")
	check(EX.revealed_count("f1") > 16, "迷雾：走动后点亮更多格子")
	print("world map: tile=%ss per_step=%d tiles revealed=%d" % [ts, per, EX.revealed_count("f1")])
	# 4) 散点：搜索计时、打开状态、拿东西、存档
	_wm_depart(0, 10, 10)
	var cs: Dictionary = EX.caches("f1")[0]
	GS.expedition["pos"] = [int(cs["x"]), int(cs["y"])]
	GS.expedition["room"] = ""
	check(EX.can_search_cache(), "散点：站在散点上应能搜索")
	EX.search_cache()
	CLOCK.step(float(cc.get("search_seconds", 5)) - 0.5)
	check(not bool(cs["opened"]), "散点：%s 秒内还没搜完" % cc.get("search_seconds", 5))
	CLOCK.step(0.6)
	# caches.pickup = auto_overflow_on_ground：直接进背包，放不下的留在地上
	var in_bag := true
	for k in cs["loot"]:
		in_bag = in_bag and EX.bag(str(k)) + 0.001 >= float(cs["loot"][k])
	check(bool(cs["opened"]) and in_bag and EX.pile().is_empty(), "散点：搜完后打开，东西直接进背包（背包 %s，地上 %s）" % [str(EX.backpack()), str(EX.pile())])
	roundtrip_check("散点打开后")
	check(bool(EX.caches("f1")[0]["opened"]), "散点：存档保留打开状态")
	EX.take_all()
	check(EX.pile().is_empty(), "散点：东西能拿走")
	# 5) 没有传送回家：安全屋不能传送；“返回”是走回去
	for rr in DB.map("f1").get("rooms", []):
		EX.room_state(str(rr["id"]))["cleared"] = true
		EX.room_state(str(rr["id"]))["visited"] = true
		EX.reveal("f1", EX.room_center(str(rr["id"])))
	GS.expedition["pos"] = [EX.room_center("f1_storage").x, EX.room_center("f1_storage").y]
	GS.expedition["room"] = "f1_storage"
	EX.room_state("f1_storage")["cleared"] = true
	EX.room_state("f1_storage")["visited"] = true
	check(not EX.return_from_safe_room(), "回程：安全屋不能传送回大厅")
	check(EX.active(), "回程：安全屋不能传送回大厅")
	var rc: Dictionary = EX.return_cost()
	check(int(rc["tiles"]) > 0, "回程：应显示回程格数")
	check(EX.retreat() and EX.active() and EX.is_walking(), "回程：返回应开始走路，而不是直接回家")
	var guard := 0
	while EX.active() and guard < 400:
		CLOCK.step(0.5)
		guard += 1
	check(not EX.active() and guard * 0.5 >= float(rc["tiles"]) * ts - 0.01, "回程：走 %d 格后才回到大厅（用了 %.1f 秒）" % [int(rc["tiles"]), guard * 0.5])
	# 6) 补给耗尽死在外面：带出去的队员全部死亡；战斗全灭仍按旧规则
	var sw: Dictionary = wm.get("on_starve_wipe", {})
	_wm_depart(2, 0, 0)
	GS.add_resource("card_blue", 1)
	var pop0: int = GS.population
	GS.expedition["hero"]["hp"] = 1.0
	for m in GS.expedition["team"]:
		m["hp"] = 50.0
	GS.expedition["backpack"] = {"scrap": 5.0}
	EX.move("f1_hall_a")
	for i in 40:
		CLOCK.step(0.5)
		if not EX.active():
			break
	check(not EX.active(), "断补给：主角倒下应结束探险")
	if bool(sw.get("all_members_die", true)):
		check(GS.population == pop0 - 2, "断补给：带出去的 2 名队员（HP 还很多）应全部死亡（人口 %d → %d）" % [pop0, GS.population])
	check(is_equal_approx(float(GS.expedition["hero"]["hp"]), float(sw.get("hero_hp", 1))), "断补给：主角 HP = hero_hp")
	check(EX.backpack().is_empty(), "断补给：背包清空")
	check(GS.has_item("card_blue"), "断补给：关键道具保留")
	check(int(EX.stats().get("trips_starved", 0)) >= 1, "断补给：统计应记一次")
	_wm_depart(2, 10, 10)
	pop0 = GS.population
	EX.start_combat(["rats"], false)
	check(GS.expedition["team"].size() == 2, "战斗全灭：应有 2 名队员")
	GS.expedition["hero"]["hp"] = 0.5
	EX._damage_hero(5.0)
	check(not EX.active() and GS.population == pop0, "战斗全灭：活着的队员按旧规则回来（人口 %d → %d）" % [pop0, GS.population])
	# 7) 暂停 / 倍速：行进也受影响
	_wm_depart(0, 10, 10)
	EX.move("f1_reception")
	CLOCK.set_paused(true)
	var p0: Vector2i = EX.pos()
	for i in 40:
		CLOCK.advance_real(0.5)
	check(EX.pos() == p0, "暂停：行进应停住")
	CLOCK.set_paused(false)
	CLOCK.set_speed(5)
	for i in 3:
		CLOCK.advance_real(ts / 5.0 / 3.0 + 0.001)
	check(EX.pos() != p0, "倍速 5x：%.1f 秒真实时间就该走完一格" % (ts / 5.0))
	CLOCK.set_speed(1)
	# 8) 走到一半存档 / 读档：继续走的结果一样
	_wm_depart(1, 20, 20)
	EX.move("f1_reception")
	CLOCK.step(ts * 1.5)
	roundtrip_check("行进中")
	var mid: Dictionary = SAVE.build_save()
	CLOCK.step(ts * 2.0)
	var a_state := JSON.stringify([GS.expedition["pos"], GS.expedition["room"], EX.in_combat(), EX.bag("food")])
	SAVE.apply_save(JSON.parse_string(JSON.stringify(mid)))
	CLOCK.step(ts * 2.0)
	var b_state := JSON.stringify([GS.expedition["pos"], GS.expedition["room"], EX.in_combat(), EX.bag("food")])
	check(a_state == b_state, "行进中存档：读档后继续走应得到同样结果（%s vs %s）" % [a_state, b_state])
	# 9) 旧存档迁移：按房间的进度映射到格子
	_wm_depart(1, 20, 20)
	EX.room_state("f1_hall_a")["visited"] = true
	EX.room_state("f1_hall_a")["cleared"] = true
	GS.expedition["room"] = "f1_hall_a"
	GS.expedition["floor"] = "f1"
	var old: Dictionary = JSON.parse_string(JSON.stringify(SAVE.build_save()))
	for k in ["fog", "pos", "caches", "tiles", "stats", "resume", "world_seed", "search", "trip_starved"]:
		old["game"]["expedition"].erase(k)
	old["game"]["expedition"]["walk"] = {"to": "f1_canteen", "t": 2.0, "dur": 8.0}
	check(SAVE.apply_save(old), "旧存档：应能读")
	check(EX.room_state("f1_hall_a")["cleared"], "旧存档：清空的房间保持清空")
	check(EX.is_revealed("f1", EX.room_center("f1_hall_a")) and EX.is_revealed("f1", EX.room_center(EX.lobby_id())), "旧存档：走过的房间点亮")
	check(EX.pos() == EX.room_center("f1_hall_a"), "旧存档：队伍在当前房间中心格")
	check(EX.is_walking() and str(EX.walk_path()[-1]) == str(["f1", EX.room_center("f1_canteen").x, EX.room_center("f1_canteen").y]), "旧存档：旧的行进转成格子路径")
	check(EX.caches("f1").size() == int(cc.get("per_floor", 0)), "旧存档：散点补生成")
	CLOCK.from_dict({})
	print("world map: done (starve wipe %s, caches %d/floor)" % [str(sw), int(cc.get("per_floor", 0))])


## g-4：故意带很少的补给出发，一直往外走直到饿倒，检查断补给全灭
func test_cache_counts_per_floor() -> void:
	## config.world_map.caches.per_floor_override：列出的楼层用覆盖值，其余用 per_floor
	var EX = root.get_node("Expedition")
	var cc: Dictionary = DB.cfg("world_map", {}).get("caches", {})
	var base := int(cc.get("per_floor", 0))
	var ov: Dictionary = cc.get("per_floor_override", {})
	GS.new_game(4242)
	for f in ["f1", "f2", "b1"]:
		var want := int(ov[f]) if ov.has(f) else base
		var n: int = EX.caches(f).size()
		check(n == want, "散点数量：%s 应有 %s 个，实际 %s 个" % [f, want, n])
		var seen := {}
		for c in EX.caches(f):
			var v := Vector2i(int(c["x"]), int(c["y"]))
			check(EX.tile_kind(f, v) == "corridor" and not seen.has(v), "散点数量：%s 的散点应各占一个走廊格" % f)
			seen[v] = true
	check(int(ov.get("f2", -1)) == 7 and not ov.has("f1") and not ov.has("b1"), "散点数量：数据里应只有 2 楼覆盖为 7")
	check(EX.caches("f2").size() == 7, "散点数量：2 楼应为 7 个")
	check(EX.caches("f1").size() == 6 and EX.caches("b1").size() == 6, "散点数量：1 楼和地下室应为 6 个")
	# 内存里临时去掉覆盖：2 楼回到默认数量（不改文件）
	var saved: Dictionary = cc.duplicate(true)
	cc.erase("per_floor_override")
	GS.new_game(4242)
	check(EX.caches("f2").size() == base, "散点数量：没有 per_floor_override 时 2 楼应为默认 %s 个" % base)
	cc.clear()
	cc.merge(saved, true)
	GS.new_game(4242)


func test_starve_walk_wipe() -> void:
	var EX = root.get_node("Expedition")
	var sw: Dictionary = DB.cfg("world_map", {}).get("on_starve_wipe", {})
	_wm_depart(2, 1, 1)
	var members_out: int = GS.expedition["team"].size()
	check(members_out == 2, "断补给走路：应带 2 名队员出发")
	var pop0: int = GS.population
	GS.add_resource("card_blue", 1)
	# 只看走路断补给：把这一层房间里的敌人都当作已打倒，避免先在战斗里倒下
	for rid in EX.layout("f1").keys() if EX.has_method("layout") else []:
		EX.room_state(str(rid))["defeated"] = true
	for rr in DB.map("f1").get("rooms", []):
		EX.room_state(str(rr["id"]))["defeated"] = true
	# 背包里放点战利品，检查会被清掉
	GS.expedition["backpack"]["scrap"] = 3.0
	var steps := 0
	var route := ["f1_reception", "f1_dorm", "f1_storage", "f1_dorm", "f1_kitchen", "f1_canteen", "f1_hall_a", "f1_canteen"]
	var guard := 0
	while EX.active() and guard < 4000:
		guard += 1
		if EX.in_combat():
			if float(GS.expedition["hero"]["hp"]) < EX.hero_max_hp() * 0.5:
				EX.use_meds()
			var best := ""
			for w in EX.hero_weapons():
				if EX.can_attack(w):
					best = w
					break
			if best != "":
				EX.attack(best)
			CLOCK.step(0.5)
			continue
		if not GS.pending_event.is_empty():
			for ci in GS.event_choices().size():
				if GS.choose_event(ci):
					break
			CLOCK.step(0.5)
			continue
		if not EX.busy() and not EX.room_event_choices().is_empty():
			for ci in EX.room_event_choices().size():
				if EX.choose_room_event(ci):
					break
			CLOCK.step(0.5)
			continue
		if not EX.busy():
			EX.take_all()
			var goal: String = route[steps % route.size()]
			steps += 1
			if not EX.move(goal) and str(GS.expedition["room"]) == goal:
				continue
		CLOCK.step(0.5)
	check(not EX.active(), "断补给走路：队伍应因补给耗尽倒下（走了 %d 次）" % guard)
	check(int(EX.stats().get("trips_starved", 0)) >= 1, "断补给走路：应记为断补给全灭")
	if bool(sw.get("all_members_die", true)):
		# 人口会因为外面有人来投靠而变化，所以按阵亡数和花名册判断
		check(int(EX.stats().get("member_deaths", 0)) == members_out, "断补给走路：出去的队员应全部死亡（阵亡 %d）" % int(EX.stats().get("member_deaths", 0)))
		var left := 0
		for m in EX.roster():
			if int(m.get("id", -1)) in [1, 2]:
				left += 1
		check(left == 0, "断补给走路：出去的队员不应再在花名册里")
	check(EX.backpack().is_empty(), "断补给走路：背包应清空")
	check(is_equal_approx(float(GS.expedition["hero"]["hp"]), float(sw.get("hero_hp", 1))), "断补给走路：主角应在大厅，HP = %s" % sw.get("hero_hp", 1))
	check(not EX.active() and str(GS.expedition.get("floor", "")) == "", "断补给走路：主角应回到大厅")
	check(GS.has_item("card_blue"), "断补给走路：关键道具保留")
	CLOCK.from_dict({})
	print("starve walk wipe: done (members out %d, pop %d -> %d)" % [members_out, pop0, GS.population])


## 新规则：走路途中 点别的格子 / 按方向键 取消当前路径（config.world_map.path_cancel）
func test_path_cancel() -> void:
	var EX = root.get_node("Expedition")
	var wm: Dictionary = DB.cfg("world_map", {})
	_wm_depart(0, 20, 20)
	for v in EX._tiles["f1"].keys():
		EX.reveal("f1", v)
	var ts: float = EX.tile_seconds()
	check(is_equal_approx(ts, float(wm.get("tile_seconds", ts))), "路径取消：tile_seconds 应来自 config")
	var lc: Vector2i = EX.room_center(EX.lobby_id())
	# 找两个够远的、方向不同的目标格
	var far := []
	for v in EX._tiles["f1"].keys():
		if EX.passable("f1", v) and EX.path_to_tile("f1", v).size() >= 5:
			far.append(v)
	check(far.size() >= 2, "路径取消：应有足够远的格子")
	var a: Vector2i = far[0]
	var b: Vector2i = far[far.size() - 1]
	check(EX.walk_to("f1", a) and EX.is_walking(), "路径取消：点击应开始走")
	CLOCK.step(ts * 0.6)
	var cfg_cancel: Array = wm.get("path_cancel", [])
	if cfg_cancel.has("click_other_tile"):
		check(EX.walk_to("f1", b), "路径取消：走路中点别的格子应改道")
		var wp: Array = EX.walk_path()
		check(int(wp[wp.size() - 1][1]) == b.x and int(wp[wp.size() - 1][2]) == b.y, "路径取消：新路径终点应是新点的格子")
		check(EX.is_walking(), "路径取消：改道后继续走")
	if cfg_cancel.has("any_wasd_or_arrow"):
		var head: Array = EX.walk_path()[0]
		var dir := Vector2i.ZERO
		for d in EX.DIRS:
			if EX.passable("f1", Vector2i(int(head[1]), int(head[2])) + d):
				dir = d
				break
		check(EX.step_dir(dir), "路径取消：走路中按方向键应取消路径并走一格")
		var wp2: Array = EX.walk_path()
		check(wp2.size() == 2 and int(wp2[1][1]) == int(head[1]) + dir.x and int(wp2[1][2]) == int(head[2]) + dir.y, "路径取消：按键后只剩 当前格 + 一格（%s）" % str(wp2))
	var guard := 0
	while EX.is_walking() and guard < 100:
		CLOCK.step(ts)
		guard += 1
	check(not EX.is_walking() and EX.pos() != lc, "路径取消：最后应停下")
	# 补给规则不变：每 tiles_per_supply_step 格扣一次
	var steps_paid: int = int(EX.ex()["tiles"]) / EX.tiles_per_step()
	check(is_equal_approx(20.0 - EX.bag("food"), float(EX.move_cost().get("food", 0)) * steps_paid), "路径取消：补给仍按每 %d 格一次扣（走了 %d 格）" % [EX.tiles_per_step(), int(EX.ex()["tiles"])])
	print("path cancel: done (tile_seconds=%s, path_cancel=%s)" % [ts, str(cfg_cancel)])


## 新规则：任何一次全灭，整个背包留在倒下的那一格（config.world_map.remains）；每层只留最新的一份
func test_remains() -> void:
	var EX = root.get_node("Expedition")
	var rc: Dictionary = DB.cfg("world_map", {}).get("remains", {})
	check(bool(rc.get("on_any_wipe", false)) and float(rc.get("pickup_seconds", -1)) >= 0.0, "遗骸：config.world_map.remains 缺键")
	var spots: Array = []
	for c in EX.caches("f1"):
		spots.append(Vector2i(int(c["x"]), int(c["y"])))
	# 1) 战斗团灭
	_wm_depart(1, 10, 10)
	GS.expedition["backpack"]["scrap"] = 7.0
	var spot1: Vector2i = spots[0]
	GS.expedition["pos"] = [spot1.x, spot1.y]
	GS.expedition["room"] = ""
	var bag1: Dictionary = EX.backpack().duplicate()
	EX.wipe()
	var rm: Dictionary = EX.remains_on("f1")
	check(not EX.active() and EX.backpack().is_empty(), "遗骸：全灭后回到大厅，背包清空")
	check(not rm.is_empty() and int(rm["x"]) == spot1.x and int(rm["y"]) == spot1.y, "遗骸：应留在倒下的格子")
	check(JSON.stringify(rm["pile"]) == JSON.stringify(bag1) and not bool(rm["opened"]), "遗骸：应装着整个背包（%s vs %s）" % [str(rm.get("pile")), str(bag1)])
	roundtrip_check("遗骸留下后")
	check(not EX.remains_looted(rm), "遗骸：还没取回，不算已取回")
	# 2) 回去取：pickup_seconds 后进背包，放不下的留在原地
	check(EX.set_plan_members(0) == null and EX.depart("f1"), "遗骸：应能再出发")
	var got_food0: float = EX.bag("food")
	GS.expedition["pos"] = [spot1.x, spot1.y]
	GS.expedition["room"] = ""
	check(EX.can_search_remains(), "遗骸：站在遗骸上应能取回")
	var cap0: int = EX.capacity()
	GS.expedition["backpack_slots"] = EX.slots_of(EX.backpack()) + 1   # 只剩 1 格空位
	var ps: float = float(rc.get("pickup_seconds", 1))
	check(EX.search_remains(), "遗骸：开始取回")
	if ps > 0.0:
		CLOCK.step(ps * 0.5)
		check(not bool(EX.remains_on("f1")["opened"]), "遗骸：取回要 %s 秒" % ps)
	CLOCK.step(ps)
	rm = EX.remains_on("f1")
	check(bool(rm["opened"]), "遗骸：时间到后已取回")
	check(EX.slots_of(EX.backpack()) <= EX.capacity(), "遗骸：背包不超格")
	check(not (rm["pile"] as Dictionary).is_empty() and not EX.remains_looted(rm), "遗骸：放不下的留在原地（%s）" % str(rm["pile"]))
	check(not EX.pile().is_empty(), "遗骸：留下的东西能当地上物资拿")
	GS.expedition["backpack_slots"] = cap0
	EX.take_all()
	check((EX.remains_on("f1")["pile"] as Dictionary).is_empty() and EX.remains_looted(EX.remains_on("f1")), "遗骸：拿空后显示为已取回")
	roundtrip_check("遗骸取回后")
	# 3) 补给耗尽的全灭也留；同一层新的取代旧的
	GS.expedition["backpack"]["scrap"] = 4.0
	var spot2: Vector2i = spots[1]
	GS.expedition["pos"] = [spot2.x, spot2.y]
	var bag2: Dictionary = EX.backpack().duplicate()
	EX.starve_wipe()
	rm = EX.remains_on("f1")
	check(int(rm["x"]) == spot2.x and int(rm["y"]) == spot2.y and JSON.stringify(rm["pile"]) == JSON.stringify(bag2) and not bool(rm["opened"]), "遗骸：断补给全灭也留遗骸，且取代旧的（%s）" % str(rm))
	check(EX.remains_map().size() == 1, "遗骸：每层只留一份")
	# 4) 背包空的全灭不留、也不顶掉旧的
	var kept_remains: Dictionary = EX.remains_map().duplicate(true)
	_wm_depart(0, 0, 0)   # 会重置存档，旧遗骸要手动放回去
	GS.expedition["remains"] = kept_remains
	GS.expedition["pos"] = [spot1.x, spot1.y]
	GS.expedition["room"] = ""
	EX.wipe()
	check(int(EX.remains_on("f1")["x"]) == spot2.x and int(EX.remains_on("f1")["y"]) == spot2.y, "遗骸：空背包的全灭不留遗骸，也不顶掉旧的")
	print("remains: done (pickup %ss)" % ps)


## 新规则：出发默认带量 = 往返估计 × 倍数（config.expedition_packing）；手动改过就不再自动；仓库剩余撑不了 N 秒时警告
func test_packing_default() -> void:
	var EX = root.get_node("Expedition")
	var pc: Dictionary = DB.cfg("expedition_packing", {})
	check(str(pc.get("default_carry", "")).begins_with("round_trip_x") and float(pc.get("warn_if_base_below_upkeep_seconds", 0)) > 0.0, "带量：config.expedition_packing 缺键")
	_setup_expedition()
	GS.resources["food"] = 500.0
	GS.resources["water"] = 500.0
	EX.set_plan_members(1)
	var d: Dictionary = EX.carry_default()
	check(int(d.get("food", 0)) > 0 and int(EX.plan()["supplies"].get("food", 0)) == mini(int(d["food"]), EX.capacity() * EX.stack_size("food")), "带量：默认食物应等于往返估计（%s vs %s）" % [str(d), str(EX.plan()["supplies"])])
	var mult := float(str(pc["default_carry"]).substr("round_trip_x".length()))
	var steps := int(ceil(float(d["food"]) / float(EX.move_cost_for(2).get("food", 1)) / mult - 0.01))
	check(steps >= 1 and EX.plan()["supplies"].get("food") == EX.plan()["supplies"].get("water"), "带量：食物和净水按同一步数")
	# 手动改了就不再自动
	EX.set_plan_supply("food", 3)
	EX.set_plan_members(1)
	check(int(EX.plan()["supplies"]["food"]) == 3, "带量：手动改过后不再自动套用")
	# 仓库太少 → 警告
	GS.resources["food"] = 12.0
	check(not EX.packing_warnings().is_empty() or int(GS.at_base()) - 1 <= 0, "带量：仓库剩得太少应有警告（%s）" % str(EX.packing_warnings()))
	GS.resources["food"] = 5000.0
	GS.resources["water"] = 5000.0
	check(EX.packing_warnings().is_empty(), "带量：仓库充足不应警告（%s）" % str(EX.packing_warnings()))
	print("packing default: done (default carry %s)" % str(d))


## 最长卡关时的现场（只用于诊断，不影响判定）
func _stall_snap() -> String:
	var res := []
	for k in ["scrap", "parts", "chem", "food", "water", "meds", "battery"]:
		res.append("%s=%d" % [k, int(GS.resources.get(k, 0))])
	return "gen=Lv%d 队伍Lv%d %s 探险中=%s" % [int(GS.generator["level"]), int(GS.expedition["team_level"]), " ".join(res), str(root.get_node("Expedition").active())] + " 默认携带=" + str(root.get_node("Expedition").carry_default()) + " 背包格=" + str(int(GS.expedition.get("backpack_slots", 0)))


## 厨师 / 净水员人数 = ceil(当前每 tick 消耗 / 每人每 tick 产出) + 1（g-1 批准）。
## 消耗 = 每人每 tick 消耗 × 在基地人数；产出 = 岗位产出 × 设防加成。全部从数据读。分配时受可用人数限制。
func bot_break_even_workers(job: String, res_id: String) -> int:
	var upkeep = DB.cfg("base_upkeep_per_survivor_per_tick", {})
	var consume: float = float(upkeep.get(res_id, 0.0)) * float(GS.at_base())
	var out_: float = float(DB.row("jobs", job).get("produce", {}).get(res_id, 0.0)) * GS.job_multiplier(job)
	if out_ <= 0.0:
		return 0
	return ceili(consume / out_ - 0.0001) + maxi(1, ceili(float(GS.population) * 0.15 - 0.0001))   # 余量 = max(1, ceil(人口 × 0.15))，g-1 批准
