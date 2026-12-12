extends Node
## SaveSystem：JSON 存档到 user://。每 tick 自动存档，退出时存档，启动时读档。
## 存档带 version，读取时逐版本迁移（_migrate）。比当前版本新的存档不覆盖，直接新开局并备份。

const SAVE_VERSION := 1

var save_path := "user://save.json"
var autosave_enabled := true
var last_error := ""


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	TickClock.ticked.connect(_on_tick)
	load_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if autosave_enabled:
			save_game()
		get_tree().quit()


func _on_tick(_n: int) -> void:
	if autosave_enabled:
		save_game()


func build_save() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(true),
		"clock": TickClock.to_dict(),
		"game": GameState.to_dict(),
	}


func save_game() -> bool:
	var tmp := save_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_error = "无法写入 %s" % tmp
		push_warning(last_error)
		return false
	f.store_string(JSON.stringify(build_save(), "\t"))
	f.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(save_path))
	if err != OK:
		last_error = "重命名存档失败 %d" % err
		return false
	return true


func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func load_game() -> bool:
	if not has_save():
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not (parsed is Dictionary):
		last_error = "存档损坏"
		_backup("corrupt")
		return false
	return apply_save(parsed)


func apply_save(data: Dictionary) -> bool:
	var v := int(data.get("version", 0))
	if v > SAVE_VERSION:
		last_error = "存档版本 %d 比游戏新" % v
		_backup("v%d" % v)
		return false
	data = _migrate(data)
	TickClock.from_dict(data.get("clock", {}))
	GameState.from_dict(data.get("game", {}))
	return true


func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


func _backup(tag: String) -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(save_path), ProjectSettings.globalize_path(save_path + "." + tag + ".bak"))


## 版本迁移：每加一个版本在这里补一步。v0（无 version 字段）视为 v1 的子集。
func _migrate(data: Dictionary) -> Dictionary:
	var v := int(data.get("version", 0))
	if v < 1:
		data = {"version": 1, "clock": data.get("clock", {}), "game": data.get("game", data)}
	return data
