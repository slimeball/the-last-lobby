extends SceneTree
## 阶段 3 截图（需要 xvfb-run）：user://shot_f2.png / shot_b1.png / shot_lore.png / shot_ending.png
var frames := 0
var main: Node
var gs
var ex

func _process(_d: float) -> bool:
	frames += 1
	if frames == 1:
		gs = root.get_node("GameState")
		ex = root.get_node("Expedition")
		root.get_node("SaveSystem").autosave_enabled = false
		gs.new_game(5)
		gs.resources["scrap"] = 90.0
		gs.resources["food"] = 80.0
		gs.resources["water"] = 80.0
		gs.resources["parts"] = 20.0
		gs.upgrade_generator()
		for i in 6:
			gs.add_survivor("一个外卖员推开门，头盔上全是划痕。")
		gs.resources["scrap"] = 99.0
		gs.resources["parts"] = 40.0
		gs.craft("crowbar")
		gs.craft("pipe")
		for i in 8:
			gs.resources["scrap"] = 99.0
			gs.build("bed")
		for i in 6:
			gs.add_survivor("一个外卖员推开门，头盔上全是划痕。")
		gs.generator["level"] = 2
		gs.add_resource("crowbar", 1)
		gs.check_stages()
		gs.add_resource("card_blue", 1)
		gs.add_resource("card_red", 1)
		gs.check_stages()
		for n in [1, 2, 3, 4, 5, 6, 7, 8, 9]:
			gs.lore_fragments.append(n)
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		main.current_tab = "explore"
		ex.set_plan_floor("f2")
		ex.set_plan_members(2)
		ex.set_plan_supply("food", 20)
		ex.set_plan_supply("water", 20)
		ex.depart("f1")
		for id in ["f1_lobby", "f1_reception", "f1_corridor", "f1_stairs", "f2_stairs", "f2_hall", "f2_admin", "f2_lab_a", "f2_greenhouse"]:
			if ex.room(id).is_empty():
				continue
			ex.room_state(id)["visited"] = true
			ex.room_state(id)["cleared"] = true
		gs.expedition["room"] = "f2_hall"
		gs.expedition["floor"] = "f2"
	if frames == 10:
		main.current_tab = "explore"
	if frames == 20:
		_shot("f2")
		for id in ["b1_elevator", "b1_armory", "b1_parking", "b1_generator"]:
			ex.room_state(id)["visited"] = true
			ex.room_state(id)["cleared"] = true
		gs.expedition["room"] = "b1_parking"
		gs.expedition["floor"] = "b1"
	if frames == 30:
		_shot("b1")
		main.current_tab = "lore"
	if frames == 40:
		_shot("lore")
		ex.go_home("截图")
		gs.flags["boss_subject_zero_dead"] = true
		gs.flags["radio_repaired"] = true
		gs.add_resource("card_red", 0)
		for s in ["P4", "P5", "P6"]:
			if not gs.stages.has(s):
				gs.stages.append(s)
		main.current_tab = "lobby"
	if frames == 50:
		_shot("ending")
		quit()
	return false


func _shot(n: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("user://shot_%s.png" % n)
