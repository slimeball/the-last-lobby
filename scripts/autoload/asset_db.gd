extends Node
## AssetDB：图标 / 音效 / 音乐 / 字体 / UI 贴图统一按 "分类/id" 查找。
## id 就是策划 JSON 的键（axe、card_blue、researcher_z…）。数据源 res://assets/mapping.json（g-3 维护，对应 MAPPING.md），
## 键形如 resource/meds、building/purifier、job/purifier、weapon/axe、item/card_blue、map/unknown、sfx/weapon_axe、music/lobby_ambient、ui/panel、font/main。
## 找不到时：图标返回占位贴图（暗色方块），音效/音乐静默，字体返回 null（用引擎默认字体）。缺失只打印一次 verbose。

const MAPPING_PATH := "res://assets/mapping.json"
## 循环播放的音乐（文件没做 loop 裁剪；.import 里已开 loop，这里双保险）
const LOOP_MUSIC := ["lobby_ambient", "exploration", "boss_battle", "boss_battle_alt"]
## 代码里的语义名 → mapping 的 id
const SFX_SEMANTIC := {"click": "ui_click", "build": "ui_click", "error": "ui_error", "generator_off": "generator_stop", "event": "radio_static"}
const MUSIC_SEMANTIC := {"lobby": "lobby_ambient", "explore": "exploration", "boss": "boss_battle", "ending": "ending_hopeful"}

var index: Dictionary = {}       # "分类/id" -> res:// 路径
var missing: Dictionary = {}     # 查过但没找到的 "分类/id"
var _cache: Dictionary = {}
var _placeholder: Texture2D
var _sfx: AudioStreamPlayer
var _music: AudioStreamPlayer
var _music_id := ""


func _ready() -> void:
	reload()
	_sfx = AudioStreamPlayer.new()
	_music = AudioStreamPlayer.new()
	_music.volume_db = -8.0
	add_child(_sfx)
	add_child(_music)


func reload() -> void:
	index.clear()
	_cache.clear()
	missing.clear()
	if not FileAccess.file_exists(MAPPING_PATH):
		return
	var m = JSON.parse_string(FileAccess.get_file_as_string(MAPPING_PATH))
	if not (m is Dictionary):
		return
	for key in m:
		var e = m[key]
		var path := str(e.get("path", "")) if e is Dictionary else str(e)
		if path != "":
			index[str(key)] = path


func resolve(kind: String, id: String) -> String:
	var p: String = index.get(kind + "/" + id, "")
	return p if p != "" and ResourceLoader.exists(p) else ""


func _load(kind: String, id: String) -> Resource:
	var key := kind + "/" + id
	if _cache.has(key):
		return _cache[key]
	var path := resolve(kind, id)
	var res: Resource = load(path) if path != "" else null
	if res == null and not missing.has(key):
		missing[key] = true
		print_verbose("AssetDB: 缺素材 %s，使用占位" % key)
	_cache[key] = res
	return res


## 图标：kind 为 resource/building/job/weapon/armor/enemy/item/map。关键道具虽在 resources.json，图标在 item/。
func icon(kind: String, id: String) -> Texture2D:
	var t := _load(kind, id) as Texture2D
	if t == null and kind == "resource":
		t = _load("item", id) as Texture2D
	return t if t != null else placeholder()


func has_icon(kind: String, id: String) -> bool:
	return resolve(kind, id) != "" or (kind == "resource" and resolve("item", id) != "")


func placeholder() -> Texture2D:
	if _placeholder == null:
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.25, 0.5, 0.47, 0.35))
		for i in 16:
			img.set_pixel(i, 0, Color("#3f7f78"))
			img.set_pixel(i, 15, Color("#3f7f78"))
			img.set_pixel(0, i, Color("#3f7f78"))
			img.set_pixel(15, i, Color("#3f7f78"))
		_placeholder = ImageTexture.create_from_image(img)
	return _placeholder


func ui_texture(id: String) -> Texture2D:
	return _load("ui", id) as Texture2D


func font(id: String = "main") -> Font:
	return _load("font", id) as Font


func play_sfx(id: String) -> void:
	var s := _load("sfx", str(SFX_SEMANTIC.get(id, id))) as AudioStream
	if s != null and _sfx != null:
		_sfx.stream = s
		_sfx.play()


func play_music(id: String) -> void:
	var real := str(MUSIC_SEMANTIC.get(id, id))
	if _music == null or real == _music_id:
		return
	_music_id = real
	var s := _load("music", real) as AudioStream
	if s == null:
		_music.stop()
		return
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = LOOP_MUSIC.has(real)
	_music.stream = s
	_music.play()


## CREDITS.md 里 “Required in-game attribution text” 一节（去掉引用符号），给制作名单面板用。
func credits_text() -> String:
	var path := "res://assets/CREDITS.md"
	if not FileAccess.file_exists(path):
		return ""
	var out := []
	var inside := false
	for l in FileAccess.get_file_as_string(path).split("\n"):
		if l.begins_with("## "):
			if inside:
				break
			inside = l.to_lower().contains("attribution")
			continue
		if inside and l.strip_edges() != "":
			out.append(l.trim_prefix("> ").strip_edges())
	return "\n".join(out)
