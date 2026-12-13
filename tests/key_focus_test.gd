extends "res://tests/run_tests.gd"
## g-4 bug：点过按钮后再按空格，应暂停而不是再次触发按钮；回车也不应再次触发按钮。
## 用法：godot --headless --path . -s res://tests/key_focus_test.gd
var kf_frames := 0
var kf_main: Node
var kf_phase := 0
var kf_res_before := ""
var kf_count_before := 0


func _click(c: Control) -> void:
	var pos := c.get_global_rect().get_center()
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	root.push_input(mv, true)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = pos
		e.global_position = pos
		root.push_input(e, true)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		root.push_input(e, true)


func _process(_d: float):
	kf_frames += 1
	if kf_frames == 1:
		GS = root.get_node("GameState")
		CLOCK = root.get_node("TickClock")
		SAVE = root.get_node("SaveSystem")
		DB = root.get_node("DataDB")
		SAVE.autosave_enabled = false
		CLOCK.set_process(false)
		kf_main = load("res://scenes/main.tscn").instantiate()
		root.add_child(kf_main)
		GS.new_game(5)
		CLOCK.from_dict({})
		GS.resources["scrap"] = 99.0
		GS.upgrade_generator()
		GS.resources["scrap"] = 99.0
		kf_main._refresh()
		CLOCK.set_paused(false)
		return false
	if kf_frames < 8:
		return false
	var b: Button = kf_main.build_buttons["bed"]
	match kf_phase:
		0:
			kf_count_before = int(GS.buildings.get("bed", 0))
			kf_res_before = JSON.stringify(GS.resources, "", true)
			_click(b)
			kf_phase = 1
		1:
			check(int(GS.buildings.get("bed", 0)) == 1, "点击应建出 1 张床位，实际 %s" % str(GS.buildings.get("bed", 0)))
			var owner_ = root.gui_get_focus_owner()
			print("focus owner after click: ", owner_)
			check(b.focus_mode == Control.FOCUS_NONE, "动作按钮应为 FOCUS_NONE")
			check(owner_ == null or not (owner_ is BaseButton), "点击后按钮不应持有焦点")
			var after_click := int(GS.buildings.get("bed", 0))
			kf_count_before = after_click
			kf_res_before = JSON.stringify([GS.resources, GS.buildings], "", true)
			_key(KEY_SPACE)
			kf_phase = 2
		2:
			check(CLOCK.paused, "点过按钮后按空格应暂停")
			var now := JSON.stringify([GS.resources, GS.buildings], "", true)
			check(now == kf_res_before, "空格不应再次触发按钮：%s -> %s" % [kf_res_before, now])
			_key(KEY_ENTER)
			kf_phase = 3
		3:
			var now := JSON.stringify([GS.resources, GS.buildings], "", true)
			check(now == kf_res_before, "回车不应再次触发按钮")
			check(CLOCK.paused, "回车不应改变暂停状态")
			# 再按一次空格继续
			_key(KEY_SPACE)
			kf_phase = 4
		4:
			check(not CLOCK.paused, "再按空格应继续")
			if fails.is_empty():
				print("KEY FOCUS TEST PASSED")
				quit(0)
			else:
				for f in fails:
					print("FAIL: ", f)
				print("KEY FOCUS TEST FAILED")
				quit(1)
			kf_phase = 5
	return false
