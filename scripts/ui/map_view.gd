extends Control
## 大地图（design §6.2）：15×11 格，用 g-3 的 tiles/map 图块画。点击格子 → 寻路过去；悬停显示路程和补给消耗。

signal hover_changed(text: String)

const T := 16
var floor_id := "f1"
var hover := Vector2i(-1, -1)
var _blink := 0.0
var _tex := {}


var scale_n := 1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var s: Vector2i = Expedition.map_size()
	custom_minimum_size = Vector2(s.x * T * scale_n, s.y * T * scale_n)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN


func tex(id: String) -> Texture2D:
	if not _tex.has(id):
		var p := "res://assets/tiles/map/%s.png" % id
		var t: Texture2D = null
		if AssetDB.resolve("tile", id) != "":
			t = AssetDB._load("tile", id) as Texture2D
		elif ResourceLoader.exists(p):
			t = load(p)
		_tex[id] = t
	return _tex[id]


func _process(dt: float) -> void:
	_blink += dt
	queue_redraw()


func _put(v: Vector2i, id: String) -> void:
	var t := tex(id)
	if t != null:
		draw_texture_rect(t, Rect2(v.x * T * scale_n, v.y * T * scale_n, T * scale_n, T * scale_n), false)


func _room_tile(f: String, rid: String, v: Vector2i) -> String:
	var r: Dictionary = Expedition.room(rid)
	if not Expedition.is_revealed(f, Expedition.room_center(rid)):
		return "room_unknown"
	if v == Expedition.room_center(rid):
		if bool(r.get("base", false)):
			return "exit_lobby"
		if r.has("exit_to"):
			return "exit_elevator" if "elevator" in rid else "exit_stairs"
		if bool(r.get("safe_room", false)):
			return "safe_room"
	if r.has("lock") and not Expedition.is_open(rid):
		var it := str(r["lock"].get("item", ""))
		return "door_locked_blue" if it == "card_blue" else ("door_locked_red" if it == "card_red" else "blocked")
	return ["room_floor", "room_floor_b", "room_floor_c"][(v.x * 7 + v.y * 3 + rid.length()) % 3]


func _draw() -> void:
	var f := floor_id
	var s: Vector2i = Expedition.map_size()
	var here: bool = Expedition.active() and str(GameState.expedition.get("floor", "")) == f
	for y in s.y:
		for x in s.x:
			var v := Vector2i(x, y)
			if not Expedition.is_revealed(f, v):
				var near := false
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					near = near or Expedition.is_revealed(f, v + d)
				_put(v, "fog_edge" if near else "fog")
				continue
			var k: String = Expedition.tile_kind(f, v)
			if k == "":
				_put(v, "wall")
			elif k == "corridor":
				_put(v, "corridor")
			else:
				_put(v, _room_tile(f, Expedition.tile_room(f, v), v))
	# 房间标记（中心格已被看到）
	for r in DataDB.map(f).get("rooms", []):
		var rid := str(r["id"])
		var c: Vector2i = Expedition.room_center(rid)
		if not Expedition.is_revealed(f, c):
			continue
		var st: Dictionary = Expedition.room_state(rid)
		if not bool(st["cleared"]) and not bool(st.get("defeated", false)) and not r.get("enemies", []).is_empty():
			_put(c, "boss_marker" if bool(r.get("boss", false)) else "enemy_marker")
		elif not st.get("pile", {}).is_empty():
			_put(c, "loot")
		elif bool(st["cleared"]) and not r.has("exit_to") and not bool(r.get("base", false)) and not bool(r.get("safe_room", false)):
			_put(c, "loot_searched")
		elif r.has("event") and not bool(st.get("event_done", false)) and bool(st["visited"]):
			_put(c, "event_marker")
	for cc in Expedition.caches(f):
		var v := Vector2i(int(cc["x"]), int(cc["y"]))
		if Expedition.is_revealed(f, v):
			_put(v, "cache_%s%s" % [cc["kind"], "_opened" if bool(cc["opened"]) else ""])
	var rm: Dictionary = Expedition.remains_on(f)
	if not rm.is_empty() and Expedition.is_revealed(f, Vector2i(int(rm["x"]), int(rm["y"]))):
		_put(Vector2i(int(rm["x"]), int(rm["y"])), "team_remains_looted" if Expedition.remains_looted(rm) else "team_remains")
	if here:
		for p in Expedition.walk_path():
			if str(p[0]) == f:
				_put(Vector2i(int(p[1]), int(p[2])), "path_dot")
		_put(Expedition.pos(), "team_marker" if fmod(_blink, 1.0) < 0.5 else "team_marker_blink")
	if hover.x >= 0:
		draw_rect(Rect2(hover.x * T * scale_n, hover.y * T * scale_n, T * scale_n, T * scale_n), Color(1, 1, 1, 0.5), false, float(scale_n))


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var v := Vector2i(int(e.position.x) / (T * scale_n), int(e.position.y) / (T * scale_n))
		if v != hover:
			hover = v
			hover_changed.emit(describe(v))
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var v := Vector2i(int(e.position.x) / (T * scale_n), int(e.position.y) / (T * scale_n))
		Expedition.walk_to(floor_id, v)
		accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover = Vector2i(-1, -1)
		hover_changed.emit("")


## 悬停说明：去那里要走几格、扣多少补给
func describe(v: Vector2i) -> String:
	var f := floor_id
	if not Expedition.is_revealed(f, v):
		return "迷雾"
	var name := ""
	var rid: String = Expedition.tile_room(f, v)
	if rid != "":
		name = str(Expedition.room(rid).get("name", rid)) if Expedition.is_revealed(f, Expedition.room_center(rid)) else "？"
	elif Expedition.tile_kind(f, v) == "corridor":
		name = "走廊"
	else:
		return "墙"
	if Expedition.cache_at(f, v) >= 0:
		name += "（散点%s）" % ("，已搜" if bool(Expedition.caches(f)[Expedition.cache_at(f, v)]["opened"]) else "")
	var rm: Dictionary = Expedition.remains_at(f, v)
	if not rm.is_empty():
		name += "（遗骸，已取回）" if Expedition.remains_looted(rm) else "（遗骸）"
	if not Expedition.active() or str(GameState.expedition.get("floor", "")) != f:
		return name
	var p: Array = Expedition.path_to_tile(f, v)
	if p.is_empty():
		return name + "：走不过去" if v != Expedition.pos() else name
	var c: Dictionary = Expedition.cost_for_tiles(p.size())
	return "%s：%d 格，约 %s 秒，消耗 %s" % [name, p.size(), snappedf(p.size() * Expedition.tile_seconds(), 0.1), GameState.format_cost(c) if not c.is_empty() and GameState.format_cost(c) != "" else "无"]
