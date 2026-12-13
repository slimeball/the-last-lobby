extends "res://tests/run_tests.gd"
## g-4 界面检查（需要真实窗口排版，headless 下控件尺寸不会更新）：
## xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 -s res://tests/check_ui_text.gd
## 逐页遍历所有可见的 Button / Label，文字放不下（被截断）即失败。
var ui_frames := 0
var ui_main: Node
var ui_tabs := ["lobby", "survivors", "explore", "lore"]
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
	if ui_wait == 0:
		ui_main.current_tab = tab
		ui_main._refresh()
		ui_wait = 1
		return false
	ui_wait += 1
	if ui_wait < 6:
		return false
	var bad := []
	_walk_controls(ui_main, bad)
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
