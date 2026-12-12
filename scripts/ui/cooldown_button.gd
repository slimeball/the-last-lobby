extends Button
## 带冷却进度条的按钮（仿 A Dark Room）。ratio=剩余冷却比例，0 表示可用。

var bar: ProgressBar


func _init() -> void:
	custom_minimum_size = Vector2(150, 22)
	clip_text = true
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
