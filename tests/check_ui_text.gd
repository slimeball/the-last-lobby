extends "res://tests/run_tests.gd"
## g-4 界面检查（需要真实窗口排版，headless 下控件尺寸不会更新）：
## xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 -s res://tests/check_ui_text.gd
## 逐页遍历所有可见的 Button / Label，文字放不下（被截断）即失败。
var ui_frames := 0
var ui_main: Node
var ui_tabs := ["lobby", "survivors", "explore", "explore_active", "lore"]   # explore = 出发准备页，explore_active = 探险中
var ui_step := 0
var ui_wait := 0


func _process(_d: float):
	ui_frames += 1
	if ui_frames == 1:
		GS = root.get_node("GameState")
		CLOCK = root.get_node("TickClock")
		SAVE = root.get_node("SaveSystem")
		DB = root.get_node("DataDB")
		SAVE.autosave_enabled = false
		CLOCK.set_process(false)
		ui_main = load("res://scenes/main.tscn").instantiate()
		root.add_child(ui_main)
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
		for n in range(1, 6):
			if not GS.lore_fragments.has(n):
				GS.lore_fragments.append(n)
		GS.check_stages()
		return false
	if ui_frames < 10:
		return false
	if ui_step >= ui_tabs.size():
		return false
	var tab: String = ui_tabs[ui_step]
	var real_tab: String = "explore" if tab == "explore_active" else tab
	if ui_wait == 0:
		if tab == "explore_active" and not root.get_node("Expedition").active():
			var ex = root.get_node("Expedition")
			GS.resources["food"] = 99.0
			GS.resources["water"] = 99.0
			ex.set_plan_members(1)
			ex.set_plan_supply("food", 10)
			ex.set_plan_supply("water", 10)
			if not ex.depart("f1"):
				fails.append("界面文字检查：探险中页面没能出发")
			# 背包塞满各种东西、日志里有长句，测最坏情况的版面
			for k in ["scrap", "parts", "chem", "meds", "ammo", "battery"]:
				ex.bag_add(k, 1.0)
			GS.add_log("你在碎玻璃和翻倒的桌椅间翻找，捡到一些废料，还听到走廊尽头有东西在拖着脚走。")
		ui_main.current_tab = real_tab
		ui_main._refresh()
		ui_wait = 1
		return false
	ui_wait += 1
	if ui_wait < 6:
		return false
	var bad := []
	_walk_controls(ui_main, bad)
	if tab.begins_with("explore"):   # 探险页（准备 / 探险中）必须一屏放下，不能要滚动
		var sc: ScrollContainer = ui_main.tab_panels["explore"].get_parent()
		var vb := sc.get_v_scroll_bar()
		if vb.max_value > vb.page + 1.0:
			bad.append("整页需要纵向滚动：内容高 %.0f > 可见高 %.0f" % [vb.max_value, vb.page])
	for b in bad:
		fails.append("界面文字被截断（%s 页）：%s" % [tab, b])
	print("ui text check [", tab, "] current=", ui_main.current_tab, ": ", "OK" if bad.is_empty() else str(bad))
	ui_step += 1
	ui_wait = 0
	if ui_step >= ui_tabs.size():
		if fails.is_empty():
			print("UI TEXT CHECK PASSED")
			quit(0)
		else:
			for f in fails:
				print("FAIL: ", f)
			print("UI TEXT CHECK FAILED: %d" % fails.size())
			quit(1)
	return false
