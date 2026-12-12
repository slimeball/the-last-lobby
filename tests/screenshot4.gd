extends SceneTree
## 出发点选择截图（需要 xvfb-run）：user://shot_start.png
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
		gs.resources["scrap"] = 99.0
		gs.resources["food"] = 80.0
		gs.resources["water"] = 80.0
		gs.upgrade_generator()
		for i in 8:
			gs.resources["scrap"] = 99.0
			gs.build("bed")
		for i in 6:
			gs.add_survivor("一个外卖员推开门，头盔上全是划痕。")
		gs.add_resource("crowbar", 1)
		gs.add_resource("card_blue", 1)
		gs.check_stages()
		for id in ["f1_stairs", "f2_stairs"]:
			ex.room_state(id)["visited"] = true
			ex.room_state(id)["cleared"] = true
		ex.set_plan_start("f2_stairs")
		ex.set_plan_members(2)
		ex.set_plan_supply("food", 10)
		ex.set_plan_supply("water", 10)
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		main.current_tab = "explore"
	if frames == 25:
		root.get_viewport().get_texture().get_image().save_png("user://shot_start.png")
		quit()
	return false
