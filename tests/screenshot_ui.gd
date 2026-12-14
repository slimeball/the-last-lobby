extends SceneTree
## 界面版面截图（需要 xvfb-run）：出发准备页、探险中页、岗位 tooltip。
## user://shot_ui_prepare.png / shot_ui_active.png / shot_ui_job_tip.png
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
		root.get_node("TickClock").set_process(false)
		gs.new_game(5)
		gs.resources["scrap"] = 99.0
		gs.upgrade_generator()
		for i in 8:
			gs.resources["scrap"] = 99.0
			gs.build("bed")
		for i in 6:
			gs.add_survivor("一个外卖员推开门，头盔上全是划痕。")
		gs.resources["scrap"] = 99.0
		gs.resources["parts"] = 60.0
		gs.build("workbench")
		gs.build("stove")
		gs.craft("crowbar")
		gs.resources["food"] = 80.0
		gs.resources["water"] = 80.0
		gs.add_resource("card_blue", 1)
		gs.check_stages()
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
		main.current_tab = "explore"
	if frames == 20:
		root.get_viewport().get_texture().get_image().save_png("user://shot_ui_prepare.png")
		ex.set_plan_members(1)
		ex.depart("f1")
		for k in ["scrap", "parts", "meds", "ammo"]:
			ex.bag_add(k, 2.0)
		gs.add_log("你们进入了厨房。")
		gs.add_log("地上一道拖拽的血迹，一直通向保安室。")
	if frames == 40:
		root.get_viewport().get_texture().get_image().save_png("user://shot_ui_active.png")
		main.current_tab = "survivors"
		main._refresh()
	if frames == 50:
		var row: Dictionary = main.job_rows["cook"]
		main.show_tip(row["label"], main._job_tip("cook"))
	if frames == 60:
		root.get_viewport().get_texture().get_image().save_png("user://shot_ui_job_tip.png")
		quit()
	return false
