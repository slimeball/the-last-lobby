extends Control
## 主界面：左侧页签（大厅 / 幸存者 / 探险），中间物资，右侧日志，顶部事件面板。
## 全部用代码搭，避免 g-3 的主题素材到位前改场景文件；素材到了只需在 _make_theme 里换字体/样式。

const CooldownButton := preload("res://scripts/ui/cooldown_button.gd")
# 配色来自 assets/ui/NINE_SLICE.txt
const C_BG := Color("#0c1416")
const C_PANEL := Color("#101b1d")
const C_BORDER := Color("#3f7f78")
const C_TEXT := Color("#a8f0e0")
const C_DIM := Color("#5a8580")
const C_ACCENT := Color("#6fd38a")
const C_WARN := Color("#e05a4a")
const FS := 12        # 像素字体只用 12 / 24 / 36
const FS_BIG := 24
const ICON := 16

var tab_buttons: Dictionary = {}
var tab_panels: Dictionary = {}
var current_tab := "lobby"

var gen_label: Label
var btn_search
var btn_start_gen: Button
var btn_refuel
var build_header: Label
var build_buttons: Dictionary = {}
var craft_header: Label
var craft_buttons: Dictionary = {}

var pop_label: Label
var job_rows: Dictionary = {}

var res_labels: Dictionary = {}
var key_label: Label
var log_box: VBoxContainer
var event_panel: PanelContainer
var credits_panel: PanelContainer
var event_label: Label
var event_choices: VBoxContainer
var _event_key := ""
var btn_debug: Button
var stage_label: Label
var _refresh_t := 0.0


func _ready() -> void:
	theme = _make_theme()
	_build_layout()
	GameState.log_added.connect(func(_t): _rebuild_log())
	_rebuild_log()
	_refresh()
	AssetDB.play_music("lobby")


func _process(delta: float) -> void:
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.1
		_refresh()


# ---------------- 搭界面 ----------------

func _make_theme() -> Theme:
	var t := Theme.new()
	var f := AssetDB.font("main")
	if f != null:
		t.default_font = f
	t.default_font_size = FS
	var normal := _skin("button_normal", _box(Color(0.13, 0.16, 0.17), C_BORDER))
	var hover := _skin("button_hover", _box(Color(0.17, 0.21, 0.22), C_ACCENT))
	var pressed := _skin("button_pressed", _box(Color(0.09, 0.11, 0.12), C_ACCENT))
	var disabled := _skin("button_disabled", _box(Color(0.09, 0.1, 0.1), Color(0.18, 0.2, 0.2)))
	for s in [["normal", normal], ["hover", hover], ["pressed", pressed], ["disabled", disabled], ["focus", StyleBoxEmpty.new()]]:
		t.set_stylebox(s[0], "Button", s[1])
		t.set_stylebox(s[0], "OptionButton", s[1])
	t.set_constant("icon_max_width", "Button", ICON)
	t.set_constant("h_separation", "Button", 4)
	t.set_color("font_color", "Button", C_TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", C_DIM)
	t.set_color("font_color", "Label", C_TEXT)
	t.set_stylebox("panel", "PanelContainer", _skin("panel", _box(C_PANEL, C_BORDER)))
	return t


## 9-slice 贴图（边距 6px）；素材缺失时退回纯色样式
func _skin(id: String, fallback: StyleBox, margin: int = 6) -> StyleBox:
	var tex := AssetDB.ui_texture(id)
	if tex == null:
		return fallback
	var s := StyleBoxTexture.new()
	s.texture = tex
	s.texture_margin_left = margin
	s.texture_margin_right = margin
	s.texture_margin_top = margin
	s.texture_margin_bottom = margin
	s.set_content_margin_all(margin)
	return s


func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_content_margin_all(4)
	return s


func _label(text: String, color: Color = C_TEXT, size: int = FS, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _button(text: String, cb: Callable) -> Button:
	var b: Button = CooldownButton.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.color = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	add_child(margin)
	var outer := VBoxContainer.new()
	margin.add_child(outer)

	var top := HBoxContainer.new()
	outer.add_child(top)
	top.add_child(_label("逃离研究所", C_ACCENT, FS_BIG))
	stage_label = _label("", C_DIM)
	stage_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(stage_label)
	btn_debug = Button.new()
	btn_debug.text = "调试加速 关"
	btn_debug.pressed.connect(_toggle_debug)
	top.add_child(btn_debug)
	var btn_save := Button.new()
	btn_save.text = "存档"
	btn_save.pressed.connect(func(): SaveSystem.save_game(); GameState.add_log("已存档。"))
	top.add_child(btn_save)
	var btn_credits := Button.new()
	btn_credits.text = "制作名单"
	btn_credits.pressed.connect(func(): credits_panel.visible = not credits_panel.visible)
	top.add_child(btn_credits)
	var btn_reset := Button.new()
	btn_reset.text = "重新开始"
	btn_reset.pressed.connect(_reset)
	top.add_child(btn_reset)

	event_panel = PanelContainer.new()
	var ev_box := VBoxContainer.new()
	event_panel.add_child(ev_box)
	event_label = _label("", C_WARN, FS, true)
	ev_box.add_child(event_label)
	event_choices = VBoxContainer.new()
	ev_box.add_child(event_choices)
	event_panel.visible = false
	outer.add_child(event_panel)

	credits_panel = PanelContainer.new()
	var cr_box := VBoxContainer.new()
	credits_panel.add_child(cr_box)
	cr_box.add_child(_label("制作名单 / 素材署名", C_ACCENT))
	var cr_text := AssetDB.credits_text()
	cr_box.add_child(_label(cr_text if cr_text != "" else "（缺少 assets/CREDITS.md）", C_TEXT, FS, true))
	cr_box.add_child(_label("完整授权见 assets/CREDITS.md 与 assets/licenses/。", C_DIM, FS, true))
	var cr_close := Button.new()
	cr_close.text = "关闭"
	cr_close.pressed.connect(func(): credits_panel.visible = false)
	cr_box.add_child(cr_close)
	credits_panel.visible = false
	outer.add_child(credits_panel)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 6)
	outer.add_child(cols)

	# 左：页签
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 2.2
	cols.add_child(left)
	var tabs := HBoxContainer.new()
	left.add_child(tabs)
	for t in [["lobby", "大厅"], ["survivors", "幸存者"], ["explore", "探险"]]:
		var b := Button.new()
		b.text = t[1]
		b.toggle_mode = true
		var id: String = t[0]
		b.pressed.connect(func(): current_tab = id; _refresh())
		tabs.add_child(b)
		tab_buttons[id] = b
		var sc := ScrollContainer.new()
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var vb := VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(vb)
		left.add_child(sc)
		tab_panels[id] = vb
	_build_lobby(tab_panels["lobby"])
	_build_survivors(tab_panels["survivors"])
	_build_explore(tab_panels["explore"])

	# 中：物资
	var mid := PanelContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_stretch_ratio = 1.0
	cols.add_child(mid)
	var mv := VBoxContainer.new()
	mid.add_child(mv)
	mv.add_child(_label("物资", C_ACCENT))
	for id in DataDB.resource_ids():
		var row := HBoxContainer.new()
		var ic := TextureRect.new()
		ic.custom_minimum_size = Vector2(ICON, ICON)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture = AssetDB.icon("resource", id)
		row.add_child(ic)
		var l := _label("")
		row.add_child(l)
		mv.add_child(row)
		res_labels[id] = l
	key_label = _label("", C_ACCENT, FS, true)
	mv.add_child(key_label)

	# 右：日志
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.8
	cols.add_child(right)
	var rs := ScrollContainer.new()
	rs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(rs)
	log_box = VBoxContainer.new()
	log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.add_child(log_box)


func _build_lobby(p: VBoxContainer) -> void:
	gen_label = _label("", C_ACCENT)
	p.add_child(gen_label)
	btn_search = _button("搜索大厅", func(): GameState.action_search())
	p.add_child(btn_search)
	btn_start_gen = _button("启动应急发电机", func(): GameState.upgrade_generator())
	p.add_child(btn_start_gen)
	btn_refuel = _button("补充燃料", func(): GameState.action_refuel())
	p.add_child(btn_refuel)
	build_header = _label("建造", C_DIM)
	p.add_child(build_header)
	var grid := GridContainer.new()
	grid.columns = 2
	p.add_child(grid)
	for b in DataDB.rows("buildings"):
		var id := str(b["id"])
		var btn := _button(str(b.get("name", id)), func(): GameState.build(id))
		btn.custom_minimum_size = Vector2(150, 22)
		btn.icon = AssetDB.icon("building", id)
		grid.add_child(btn)
		build_buttons[id] = btn
	craft_header = _label("工作台", C_DIM)
	p.add_child(craft_header)
	var cg := GridContainer.new()
	cg.columns = 2
	p.add_child(cg)
	for r in DataDB.rows("crafting"):
		var id := str(r["id"])
		var btn := _button(str(r.get("name", id)), func(): GameState.craft(id))
		btn.custom_minimum_size = Vector2(150, 22)
		var gives: Dictionary = r.get("gives", {})
		var ic_kind := "weapon" if r.has("gives_weapon") else ("armor" if r.has("gives_armor") else ("item" if not gives.is_empty() else "craft"))
		var ic_id := str(r.get("gives_weapon", r.get("gives_armor", gives.keys()[0] if not gives.is_empty() else id)))
		btn.icon = AssetDB.icon(ic_kind, ic_id)
		cg.add_child(btn)
		craft_buttons[id] = btn


func _build_survivors(p: VBoxContainer) -> void:
	pop_label = _label("", C_ACCENT)
	p.add_child(pop_label)
	for j in DataDB.rows("jobs"):
		var id := str(j["id"])
		var row := HBoxContainer.new()
		var jic := TextureRect.new()
		jic.custom_minimum_size = Vector2(ICON, ICON)
		jic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		jic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		jic.texture = AssetDB.icon("job", id)
		row.add_child(jic)
		var name_l := _label("")
		name_l.custom_minimum_size = Vector2(170, 0)
		row.add_child(name_l)
		var minus := Button.new()
		minus.text = " - "
		minus.pressed.connect(func(): GameState.assign_job(id, -1))
		var plus := Button.new()
		plus.text = " + "
		plus.pressed.connect(func(): GameState.assign_job(id, 1))
		row.add_child(minus)
		row.add_child(plus)
		var mode := OptionButton.new()
		var modes: Array = j.get("modes", [])
		for m in modes:
			mode.add_item(str(m.get("id", "")))
		mode.visible = false
		mode.item_selected.connect(func(i): GameState.set_job_mode(id, mode.get_item_text(i)))
		row.add_child(mode)
		p.add_child(row)
		job_rows[id] = {"row": row, "label": name_l, "minus": minus, "plus": plus, "mode": mode}


func _build_explore(p: VBoxContainer) -> void:
	p.add_child(_label("一楼的封条已经可以撕开了。探险与战斗将在第 2 阶段开放。", C_DIM, FS, true))
	var m := DataDB.map("f1")
	var grid_size: Array = m.get("grid", [4, 3])
	var g := GridContainer.new()
	g.columns = int(grid_size[0])
	var cells := {}
	for r in m.get("rooms", []):
		cells[Vector2i(int(r["pos"][0]), int(r["pos"][1]))] = r
	for y in int(grid_size[1]):
		for x in int(grid_size[0]):
			var cell := PanelContainer.new()
			cell.custom_minimum_size = Vector2(68, 30)
			var r = cells.get(Vector2i(x, y))
			var hb := HBoxContainer.new()
			cell.add_child(hb)
			var txt := ""
			var state := ""
			if r != null:
				var is_base := bool(r.get("base", false))
				txt = str(r["name"]) if is_base else "？"
				state = "base" if is_base else ("locked" if r.has("lock") else "unknown")
			else:
				cell.modulate = Color(1, 1, 1, 0.15)
			var sic := TextureRect.new()
			sic.custom_minimum_size = Vector2(ICON, ICON)
			sic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			sic.texture = AssetDB.icon("map", state) if state != "" else null
			hb.add_child(sic)
			hb.add_child(_label(txt, C_ACCENT if state == "base" else C_DIM))
			g.add_child(cell)
	p.add_child(g)


# ---------------- 刷新 ----------------

func _refresh() -> void:
	var gs := GameState
	var stage_names := {"P0": "惊魂", "P1": "灯火", "P2": "据点", "P3": "出击", "P4": "上楼", "P5": "深入", "P6": "预告"}
	stage_label.text = "   阶段 %s %s" % [gs.stages[-1], stage_names.get(gs.stages[-1], "")]
	tab_buttons["survivors"].visible = gs.stages.has("P1")
	tab_buttons["explore"].visible = gs.stages.has("P3")
	tab_buttons["lobby"].visible = tab_buttons["survivors"].visible
	if not tab_buttons[current_tab].visible:
		current_tab = "lobby"
	for id in tab_panels:
		tab_panels[id].get_parent().visible = id == current_tab
		tab_buttons[id].button_pressed = id == current_tab

	# 大厅
	var lvl := int(gs.generator["level"])
	gen_label.visible = lvl >= 1
	gen_label.text = "应急发电机 Lv%d：%s%s" % [lvl, gs.generator_name(), "（技工维持中）" if bool(gs.generator["maintained"]) else ""]
	var sc := gs.search_cfg()
	btn_search.disabled = not gs.can_search()
	btn_search.set_ratio(gs.cooldown_left("search") / maxf(0.01, float(sc.get("cooldown", 10))))
	var lv1 := gs.generator_level_row(1)
	btn_start_gen.visible = lvl == 0 and gs.flags.has("searched")
	btn_start_gen.text = "启动应急发电机（%s）" % gs.format_cost(lv1.get("cost", {}))
	btn_start_gen.disabled = not gs.can_upgrade_generator()
	btn_refuel.visible = lvl >= 1
	var rf := gs.generator_refuel_cfg()
	btn_refuel.text = "补充燃料（%s）" % gs.format_cost(rf.get("cost", {}))
	btn_refuel.disabled = not gs.can_refuel()
	btn_refuel.set_ratio(gs.cooldown_left("refuel") / maxf(0.01, float(rf.get("cooldown", 5))))
	var any_build := false
	for id in build_buttons:
		var b: Button = build_buttons[id]
		b.visible = gs.building_unlocked(id)
		any_build = any_build or b.visible
		var n := gs.building_count(id)
		var mx := gs.building_max(id)
		b.text = "%s %d/%d  %s" % [DataDB.display_name(id), n, mx, "已满" if n >= mx else gs.format_cost(gs.building_price(id))]
		b.disabled = not gs.can_build(id)
	build_header.visible = any_build
	var any_craft := false
	for id in craft_buttons:
		var b: Button = craft_buttons[id]
		b.visible = gs.recipe_visible(id)
		any_craft = any_craft or b.visible
		b.text = "%s  %s" % [DataDB.row("crafting", id).get("name", id), gs.format_cost(DataDB.row("crafting", id).get("cost", {}))]
		b.disabled = not gs.can_craft(id)
	craft_header.visible = any_craft

	# 幸存者
	pop_label.text = "幸存者 %d / %d 床位%s" % [gs.population, gs.pop_cap(), "   断粮/断水！有人会离开" if bool(gs.flags.get("starving", false)) else ""]
	for id in job_rows:
		var r: Dictionary = job_rows[id]
		var avail := gs.job_available(id)
		r["row"].visible = avail
		if not avail:
			continue
		var spec := gs.job_spec(id)
		var desc := []
		for k in spec.get("produce", {}):
			desc.append("+%s %s" % [gs._fmt(float(spec["produce"][k]) * gs.job_multiplier(id)), DataDB.display_name(k)])
		for k in spec.get("consume", {}):
			desc.append("-%s %s" % [gs._fmt(float(spec["consume"][k])), DataDB.display_name(k)])
		r["label"].text = "%s ×%d   %s" % [DataDB.display_name(id), gs.workers(id), " ".join(desc)]
		var is_default: bool = id == GameState.DEFAULT_JOB
		r["minus"].visible = not is_default
		r["plus"].visible = not is_default
		r["minus"].disabled = gs.workers(id) <= 0
		r["plus"].disabled = gs.scavengers() <= 0
		r["mode"].visible = gs.job_mode_options(id).size() > 1

	# 物资
	for id in res_labels:
		var l: Label = res_labels[id]
		var v := gs.res(id)
		l.get_parent().visible = gs.ever_had.has(id) or v > 0.0
		var full := gs.is_full(id)
		l.text = "%s  %s / %s%s" % [DataDB.display_name(id), gs._fmt(floorf(v * 10) / 10), gs._fmt(gs.cap_of(id)), "  仓库已满" if full else ""]
		l.add_theme_color_override("font_color", C_DIM if full else C_TEXT)
	var keys := []
	for id in gs.key_items:
		if int(gs.key_items[id]) > 0:
			keys.append(DataDB.display_name(id))
	key_label.text = ("关键道具：" + "、".join(keys)) if not keys.is_empty() else ""

	_refresh_event()


func _refresh_event() -> void:
	var pe: Dictionary = GameState.pending_event
	event_panel.visible = not pe.is_empty()
	if pe.is_empty():
		_event_key = ""
		return
	var id := str(pe["id"])
	var e := DataDB.row("events", id)
	var t_left := float(pe.get("t_left", -1))
	event_label.text = str(e.get("text", "")) + ("（剩 %d 秒）" % ceili(t_left) if t_left > 0 else "")
	if _event_key != id:
		_event_key = id
		for c in event_choices.get_children():
			c.queue_free()
		var choices: Array = e.get("choices", [])
		for i in choices.size():
			var b := Button.new()
			b.text = str(choices[i].get("text", "…"))
			var idx := i
			b.pressed.connect(func(): GameState.choose_event(idx))
			event_choices.add_child(b)
	var k := 0
	for c in event_choices.get_children():
		if c is Button and not c.is_queued_for_deletion():
			c.disabled = not GameState.can_choose(k)
			k += 1


func _rebuild_log() -> void:
	for c in log_box.get_children():
		c.queue_free()
	var i := 0
	for line in GameState.log_lines:
		var a := clampf(1.0 - i * 0.06, 0.25, 1.0)
		log_box.add_child(_label(str(line), Color(C_TEXT, a), FS, true))
		i += 1
		if i >= 30:
			break


func _toggle_debug() -> void:
	TickClock.debug_fast = not TickClock.debug_fast
	btn_debug.text = "调试加速 ×%d" % int(TickClock.time_scale()) if TickClock.debug_fast else "调试加速 关"


func _reset() -> void:
	SaveSystem.delete_save()
	TickClock.from_dict({})
	GameState.new_game()
	_rebuild_log()
