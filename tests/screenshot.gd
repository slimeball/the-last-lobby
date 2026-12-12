extends SceneTree
## 需要显示环境（xvfb-run）：把主界面推进到 P2 左右后截图到 user://shot_<tab>.png
var frames := 0
var main: Node

func _process(_d: float) -> bool:
	frames += 1
	if frames == 1:
		var gs = root.get_node("GameState")
		root.get_node("SaveSystem").autosave_enabled = false
		gs.new_game(5)
		gs.flags["search_count"] = 3
		gs.resources["scrap"] = 90.0
		gs.resources["food"] = 40.0
		gs.resources["water"] = 30.0
		gs.resources["parts"] = 4.0
		gs.upgrade_generator()
		gs.action_refuel()
		for i in 4:
			gs.build("bed")
		for i in 4:
			gs.add_survivor("一个外卖员推开门，头盔上全是划痕。")
		gs.build("stove")
		gs.assign_job("cook", 1)
		root.get_node("TickClock").step(30.0)
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
	if frames == 20:
		root.get_viewport().get_texture().get_image().save_png("user://shot_lobby.png")
		main.current_tab = "survivors"
	if frames == 30:
		root.get_viewport().get_texture().get_image().save_png("user://shot_survivors.png")
		quit()
	return false
