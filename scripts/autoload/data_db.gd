extends Node
## DataDB：读取 res://data 下策划的全部 JSON 表。缺文件不报错，只记录到 missing。
## 规则：数值和文案只来自策划 JSON；代码不写死数值（缺键时用保守默认值并记入 missing_keys）。

const DATA_DIR := "res://data/"
const FILES := {
	"config": "config.json",
	"resources": "resources.json",
	"buildings": "buildings.json",
	"jobs": "jobs.json",
	"generator": "generator.json",
	"events": "events.json",
	"lore": "lore.json",
	"crafting": "crafting.json",
	"fortify": "fortify.json",
	"team": "team.json",
	"weapons": "weapons.json",
	"armors": "armors.json",
	"enemies": "enemies.json",
	"map_f1": "maps/f1.json",
	"map_f2": "maps/f2.json",
	"map_b1": "maps/b1.json",
}
const ARRAY_TABLES := ["resources", "buildings", "jobs", "events", "crafting", "weapons", "armors", "enemies"]
const MAP_IDS := ["f1", "f2", "b1"]

var tables: Dictionary = {}
var missing: Array = []
var missing_keys: Array = []  # "config.xxx" / "lore.xxx"：策划文件里找不到、代码用了默认值的键
var _index: Dictionary = {}
var _room_floor: Dictionary = {}


func _init() -> void:
	load_all()


func load_all() -> void:
	tables.clear()
	missing.clear()
	_index.clear()
	_room_floor.clear()
	for key in FILES:
		var path: String = DATA_DIR + str(FILES[key])
		if not FileAccess.file_exists(path):
			missing.append(str(FILES[key]))
			continue
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed == null:
			push_error("DataDB: JSON 解析失败 %s" % path)
			missing.append(str(FILES[key]))
			continue
		tables[key] = parsed
	for key in ARRAY_TABLES:
		var idx := {}
		var arr = tables.get(key, [])
		if arr is Array:
			for row in arr:
				if row is Dictionary and row.has("id"):
					idx[str(row["id"])] = row
		_index[key] = idx
	var rooms := {}
	for m in MAP_IDS:
		var mp = tables.get("map_" + m, {})
		if mp is Dictionary:
			for r in mp.get("rooms", []):
				if r is Dictionary and r.has("id"):
					rooms[str(r["id"])] = r
					_room_floor[str(r["id"])] = m
	_index["rooms"] = rooms


func table(key: String, default_value = null):
	return tables.get(key, default_value)


func rows(key: String) -> Array:
	var t = tables.get(key, [])
	return t if t is Array else []


func row(key: String, id: String) -> Dictionary:
	var idx: Dictionary = _index.get(key, {})
	var r = idx.get(id, {})
	return r if r is Dictionary else {}


## config.json 的键 → default
func cfg(key: String, default_value = null):
	var c = tables.get("config", {})
	if c is Dictionary and c.has(key):
		return c[key]
	_note_missing("config." + key, default_value)
	return default_value


## lore.json 顶层键 → key 本身（界面上会直接显示键名，方便发现缺文案）
func text(key: String) -> String:
	var v = _text_raw(key)
	if v is Array:
		return str(v[0]) if v.size() > 0 else key
	return str(v) if v != null else key


func text_list(key: String) -> Array:
	var v = _text_raw(key)
	if v is Array:
		return v
	return [] if v == null else [str(v)]


## 可选文案（不存在也不算缺键）
func has_text(key: String) -> bool:
	var lore = tables.get("lore", {})
	return lore is Dictionary and lore.has(key)


func _text_raw(key: String):
	var lore = tables.get("lore", {})
	if lore is Dictionary and lore.has(key):
		return lore[key]
	_note_missing("lore." + key, null)
	return null


func _note_missing(key: String, default_value) -> void:
	if not missing_keys.has(key):
		missing_keys.append(key)
		push_warning("DataDB: 缺键 %s（默认值 %s）" % [key, str(default_value)])


func resource_ids() -> Array:
	var out := []
	for r in rows("resources"):
		if not bool(r.get("key_item", false)):
			out.append(str(r["id"]))
	return out


func key_item_ids() -> Array:
	var out := []
	for r in rows("resources"):
		if bool(r.get("key_item", false)):
			out.append(str(r["id"]))
	return out


func is_key_item(id: String) -> bool:
	return bool(row("resources", id).get("key_item", false))


func display_name(id: String) -> String:
	for key in ["resources", "buildings", "jobs", "crafting", "weapons", "armors", "enemies", "rooms"]:
		var r := row(key, id)
		if r.has("name"):
			return str(r["name"])
	return id


func generator_table() -> Dictionary:
	var g = tables.get("generator", {})
	return g if g is Dictionary else {}


func generator_state_name(i: int) -> String:
	var states: Array = generator_table().get("states", [])
	if i >= 0 and i < states.size():
		return str(states[i])
	return str(i)


func fortify_effects() -> Dictionary:
	var f = tables.get("fortify", {})
	return f.get("effects", {}) if f is Dictionary else {}


func map(floor_id: String) -> Dictionary:
	var m = tables.get("map_" + floor_id, {})
	return m if m is Dictionary else {}


func room_floor(room_id: String) -> String:
	return str(_room_floor.get(room_id, ""))


## 剧情碎片总数（lore.json fragments 的条数）
func lore_count() -> int:
	var lore = tables.get("lore", {})
	return lore.get("fragments", []).size() if lore is Dictionary else 0


func lore_fragment(id: int) -> String:
	var lore = tables.get("lore", {})
	if lore is Dictionary:
		for f in lore.get("fragments", []):
			if int(f.get("id", -1)) == id:
				return str(f.get("text", ""))
	return ""
