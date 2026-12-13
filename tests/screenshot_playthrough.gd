extends "res://tests/run_tests.gd"
## 真实通关截图（需要 xvfb-run）：用 tests/run_tests.gd 里的脚本玩家在种子 12345 上真实游玩，
## 在对应时刻用真实界面截图到 user://shot_<name>.png，再复制到 docs/。不改玩法、不改数据。
##   shot_lobby / shot_survivors           阶段 1 的大厅 / 幸存者页（P2 到达后）
##   shot_explore_prepare                  探险准备页（P3 到达后、出发前）
##   shot_combat                           第一次进入战斗
##   shot_explore_room                     探险中的房间（第一次战斗结束后）
##   shot_start                            出发点选择（楼梯间已清空之后，准备页）
##   shot_map_f1_early                     第一次出发走了两格：一楼地图大部分还是迷雾
##   shot_f2 / shot_b1                     第一次进入 2 楼 / 地下室
##   shot_lore                             档案页（后期：b1 清空之后）
##   shot_ending                           结局面板

var gs
var clock
var ex
var main: Node
var t := 0.0
var dt := 0.5
var started := false
var phase := "sim"
var phase_frames := 0
var pending := ""          # 等渲染几帧后要截的图
var queue := []            # 同一时刻排队的截图 [[name, tab, setup]]
var done := {}
var was_combat := false
var combat_done := false
var log := []


func _process(_d: float) -> bool:
	if not started:
		started = true
		gs = root.get_node("GameState")
		clock = root.get_node("TickClock")
		ex = root.get_node("Expedition")
		root.get_node("SaveSystem").autosave_enabled = false
		clock.set_process(false)
		GS = gs
		CLOCK = clock
		SAVE = root.get_node("SaveSystem")
		DB = root.get_node("DataDB")
		gs.new_game(12345)
		clock.from_dict({})
		return false
	if phase == "sim":
		_simulate()
	else:
		phase_frames += 1
		if phase_frames >= 4:
			_shot(pending)   # 队列里还有就继续拍下一张（phase 仍是 shot），否则回到 sim
	return false


func _simulate() -> void:
	if t >= 7200.0 or (gs.stages.has("P6") and done.has("ending")):
		_finish()
		return
	bot_t = t
	bot_step()
	if gs.stages.has("P3") and not gs.stages.has("P6"):
		bot_expedition(ex)
	clock.step(dt)
	t += dt
	# 触发条件
	if not done.has("lobby") and gs.stages.has("P2") and not ex.active():
		_begin([["lobby", "lobby"], ["survivors", "survivors"]])
	elif not done.has("explore_prepare") and gs.stages.has("P3") and not ex.active():
		_begin([["explore_prepare", "explore"]])
	elif not done.has("combat") and ex.in_combat():
		_begin([["combat", "explore"]])
	elif not done.has("map_f1_early") and ex.active() and str(gs.expedition.get("floor", "")) == "f1" and int(gs.expedition.get("tiles", 0)) >= 2 and not ex.in_combat():
		_begin([["map_f1_early", "explore"]])
	elif not done.has("map_f1_mid") and ex.active() and str(gs.expedition.get("floor", "")) == "f1" and ex.revealed_count("f1") >= 70 and not ex.in_combat() and not ex.busy():
		_begin([["map_f1_mid", "explore"]])
	elif not done.has("explore_room") and combat_done and ex.active() and not ex.in_combat() and not ex.busy():
		_begin([["explore_room", "explore"]])
	elif not done.has("start") and not ex.active() and ex.start_options().size() > 1:
		_begin([["start", "explore"]])
	elif not done.has("f2") and ex.active() and str(gs.expedition.get("floor", "")) == "f2" and not ex.busy() and not ex.in_combat():
		_begin([["f2", "explore"]])
	elif not done.has("b1") and ex.active() and str(gs.expedition.get("floor", "")) == "b1" and not ex.busy() and not ex.in_combat():
		_begin([["b1", "explore"]])
	elif not done.has("lore") and bot_all_cleared(ex, "b1") and gs.stages.has("P6") == false:
		_begin([["lore", "lore"]])
	elif not done.has("lore") and gs.stages.has("P6"):
		_begin([["lore", "lore"]])
	elif not done.has("ending") and gs.stages.has("P6"):
		_begin([["ending", "lobby"]])
	if was_combat and not ex.in_combat():
		combat_done = true
	was_combat = ex.in_combat()


func _begin(shots: Array) -> void:
	queue = shots.duplicate()
	_next()


func _next() -> void:
	var s: Array = queue.pop_front()
	pending = s[0]
	if main == null:
		main = load("res://scenes/main.tscn").instantiate()
		root.add_child(main)
	main.current_tab = s[1]
	if pending == "ending":
		gs.flags.erase("ending_dismissed")
	main._refresh()
	phase = "shot"
	phase_frames = 0


func _after_shot() -> void:
	if main != null and pending == "ending":
		pass


func _shot(n: String) -> void:
	root.get_viewport().get_texture().get_image().save_png("user://shot_%s.png" % n)
	done[n] = true
	log.append("%s @ %.1fs floor=%s room=%s lore=%d stages=%s" % [n, t, str(gs.expedition.get("floor", "")), str(gs.expedition.get("room", "")), gs.lore_fragments.size(), str(gs.stages)])
	print("SHOT ", log[-1])
	if not queue.is_empty():
		_next()
		return
	phase = "sim"
	if main != null:
		root.remove_child(main)
		main.free()
		main = null
	if n == "ending":
		_finish()


func _finish() -> void:
	for n in ["lobby", "survivors", "explore_prepare", "map_f1_early", "map_f1_mid", "combat", "explore_room", "start", "f2", "b1", "lore", "ending"]:
		if not done.has(n):
			print("MISSING ", n)
	print("PLAYTHROUGH SHOTS DONE t=%.1f" % t)
	quit()
