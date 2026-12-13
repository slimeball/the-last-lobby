extends Button
## 带冷却进度条的按钮（仿 A Dark Room）。ratio=剩余冷却比例，0 表示可用。

var bar: ProgressBar


func _init() -> void:
	custom_minimum_size = Vector2(150, 22)
	# 文字放不下时换行，按钮高度跟着长，不再截断；完整文字同时放进 tooltip
	clip_text = false
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bar = ProgressBar.new()
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -3
	bar.offset_bottom = 0
	bar.max_value = 1.0
	bar.step = 0.0
	var fill: StyleBox = StyleBoxFlat.new()
	(fill as StyleBoxFlat).bg_color = Color("#a8f0e0")
	var tex := AssetDB.ui_texture("bar_fill_cyan")
	if tex != null:
		var st := StyleBoxTexture.new()
		st.texture = tex
		st.texture_margin_left = 1
		st.texture_margin_right = 1
		fill = st
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	add_child(bar)


func set_ratio(r: float) -> void:
	bar.value = clampf(r, 0.0, 1.0)
	bar.visible = r > 0.0


func _ready() -> void:
	_fit_height()


func _process(_d: float) -> void:
	_fit_height()


## 换行后按钮高度跟着文字长：按当前宽度算多行文字高度，不够就抬高最小高度
func _fit_height() -> void:
	if autowrap_mode == TextServer.AUTOWRAP_OFF or text == "" or size.x <= 0.0:
		return
	var font := get_theme_font("font")
	var fs := get_theme_font_size("font_size")
	var sb := get_theme_stylebox("normal")
	var avail := size.x - sb.get_margin(SIDE_LEFT) - sb.get_margin(SIDE_RIGHT)
	if icon != null:
		avail -= icon.get_width() + get_theme_constant("h_separation")
	var lines := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, avail, fs).y
	var one := font.get_height(fs)
	var want := 22.0 if lines <= one + 0.5 else ceilf(lines + sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM))
	if absf(custom_minimum_size.y - want) > 0.5:
		custom_minimum_size.y = want


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED or what == NOTIFICATION_THEME_CHANGED:
		_fit_height()
