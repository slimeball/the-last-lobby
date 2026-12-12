extends SceneTree
## 需要显示环境（xvfb-run）：主界面截图到 user://shot_<tab>.png（大厅 / 幸存者 / 探险准备 / 探险中 / 战斗）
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
		gs.flags["search_count"] = 3
		gs.resources["scrap"] = 90.0
		gs.resources["food"] = 60.0
		gs.resources["water"] = 60.0
		gs.resources["parts"] = 20.0
		gs.upgrade_generator()
		gs.action_refuel()
		for b in ["bed", "bed", "bed", "bed", "bed", "bed"]:
			gs.resources["scrap"] = 99.0
			gs.build(b)
		for i in 6:
			gs.add_survivor("一个外卖员推开门，头盔上全是划痕。")
		for b in ["stove", "workbench", "locker"]:
			gs.resources["scrap"] = 99.0
			gs.resources["parts"] = 40.0
			gs.build(b)
		gs.assign_job("cook", 1)
		for c in ["crowbar", "pipe"]:
			gs.resources["scrap"] = 99.0
			gs.resources["parts"] = 40.0
			gs.craft(c)
		gs.resources["scrap"] = 90.0
		root.get_node("TickClock").step(30.0)
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
	if frames == 20:
		_shot("lobby")
		main.current_tab = "survivors"
	if frames == 30:
		_shot("survivors")
		main.current_tab = "explore"
		print("stage=", gs.stages, " pop=", gs.population, " weapons=", gs.expedition["hero"]["owned_weapons"])
		ex.set_plan_members(1)
		ex.set_plan_supply("food", 6)
		ex.set_plan_supply("water", 6)
	if frames == 40:
		_shot("explore_prepare")
		ex.depart("f1")
		ex.move("f1_reception")
	if frames == 50:
		_shot("combat")
		while ex.in_combat():
			for w in ex.hero_weapons():
				ex.attack(w)
			root.get_node("TickClock").step(0.5)
	if frames == 60:
		_shot("explore_room")
		quit()
	return false


func _shot(n: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("user://shot_%s.png" % n)
