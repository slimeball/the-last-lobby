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
var btn_gen_up: Button
var btn_radio: Button
var ending_panel: PanelContainer
var lore_box: VBoxContainer
var _lore_key := -1
var build_header: Label
var build_buttons: Dictionary = {}
var craft_header: Label
var craft_buttons: Dictionary = {}

var pop_label: Label
var job_rows: Dictionary = {}

var res_labels: Dictionary = {}
var key_label: Label
var log_box: VBoxContainer
var mid_panel: Control
var right_panel: Control
var cols_box: HBoxContainer
var event_panel: PanelContainer
var credits_panel: PanelContainer
var event_label: Label
var event_choices: VBoxContainer
var _event_key := ""
var btn_debug: Button
var btn_pause: Button
var objective_label: Label
var _explore_hint_done := false
var _flash_tween: Tween
var stage_label: Label
var _refresh_t := 0.0


## 所有按钮都不接受键盘焦点：点过的按钮不会因为空格 / 回车再次触发（g-4 的 bug）
func _no_focus(n: Node) -> void:
	if n is BaseButton:
		(n as BaseButton).focus_mode = Control.FOCUS_NONE


func _ready() -> void:
	get_tree().node_added.connect(_no_focus)
	_no_focus_tree(self)


func _no_focus_tree(n: Node) -> void:
	_no_focus(n)
	for c in n.get_children():
		_no_focus_tree(c)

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
	var title := _label("The Last Lobby", C_ACCENT, FS_BIG)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_stretch_ratio = 0.9
	top.add_child(title)
	var stage_box := VBoxContainer.new()
	stage_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_box.size_flags_stretch_ratio = 1.1
	stage_box.add_theme_constant_override("separation", 0)
	top.add_child(stage_box)
	stage_label = _label("", C_DIM)
	stage_box.add_child(stage_label)
	objective_label = _label("", C_ACCENT)
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	objective_label = _label("", C_ACCENT)
	btn_pause = Button.new()
	btn_pause.text = "暂停"
	btn_pause.tooltip_text = "暂停 / 继续（空格）"
	btn_pause.pressed.connect(func(): TickClock.toggle_pause())
	btn_pause.visible = TickClock.pause_enabled
	top.add_child(btn_pause)
	btn_debug = Button.new()
	btn_debug.text = "速度 1x"
	btn_debug.tooltip_text = "点击切换速度：1x → 2x → 5x → 10x → 1x"
	btn_debug.pressed.connect(func(): TickClock.cycle_speed(); _update_time_buttons())
	top.add_child(btn_debug)
	TickClock.controls_changed.connect(_update_time_buttons)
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

	ending_panel = PanelContainer.new()
	var en_box := VBoxContainer.new()
	ending_panel.add_child(en_box)
	var ending: Dictionary = DataDB.table("lore", {}).get("ending", {}) if DataDB.table("lore", {}) is Dictionary else {}
	en_box.add_child(_label("—— 本期结局 ——", C_ACCENT))
	en_box.add_child(_label(str(ending.get("text", "")), C_TEXT, FS, true))
	en_box.add_child(_label(str(ending.get("teaser", "")), C_WARN, FS, true))
	var outside := Button.new()
	outside.text = "外部探索（下一章开放）"
	outside.disabled = true   # 仅预告，未实现
	en_box.add_child(outside)
	en_box.add_child(_label("制作名单 / 素材署名（CC-BY 等，详见 assets/CREDITS.md）", C_ACCENT))
	var en_cr := AssetDB.credits_text()
	en_box.add_child(_label(en_cr if en_cr != "" else "（缺少 assets/CREDITS.md）", C_DIM, FS, true))
	var en_row := HBoxContainer.new()
	en_box.add_child(en_row)
	var b_cont := Button.new()
	b_cont.text = "继续（留在研究所）"
	b_cont.pressed.connect(func(): GameState.flags["ending_dismissed"] = true; ending_panel.visible = false; AssetDB.play_music("lobby"))
	en_row.add_child(b_cont)
	var b_new := Button.new()
	b_new.text = "新游戏"
	b_new.pressed.connect(_reset)
	en_row.add_child(b_new)
	ending_panel.visible = false
	outer.add_child(ending_panel)

	# 目标单独一行，整行宽度，换行从左边开始
	outer.add_child(objective_label)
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
	for t in [["lobby", "大厅"], ["survivors", "幸存者"], ["explore", "探险"], ["lore", "档案"]]:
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
	lore_box = tab_panels["lore"]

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
	mid_panel = mid
	right_panel = right
	cols_box = cols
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
	btn_gen_up = _button("升级发电机", func(): GameState.upgrade_generator())
	p.add_child(btn_gen_up)
	btn_radio = _button("修理无线电", func(): GameState.fix_radio())
	p.add_child(btn_radio)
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
		row.add_child(name_l)
		for tipped in [jic, name_l]:
			_attach_tip(tipped, func(): return _job_tip(id))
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


## 悬停（鼠标）显示 tooltip；触屏长按 0.5 秒弹出同样内容的小面板，再点一下收起。
func _attach_tip(c: Control, text_of: Callable) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.tooltip_text = str(text_of.call())
	c.mouse_entered.connect(func(): c.tooltip_text = str(text_of.call()))
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = LONG_PRESS_SECONDS
	c.add_child(timer)
	timer.timeout.connect(func(): show_tip(c, str(text_of.call())))
	c.gui_input.connect(func(e):
		if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			if (e as InputEventMouseButton).pressed:
				timer.start()
			else:
				timer.stop()
		elif e is InputEventScreenTouch:
			if (e as InputEventScreenTouch).pressed:
				timer.start()
			else:
				timer.stop())


const LONG_PRESS_SECONDS := 0.5
var _tip_panel: PanelContainer


func show_tip(anchor: Control, text: String) -> void:
	hide_tip()
	_tip_panel = PanelContainer.new()
	_tip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_panel.z_index = 100
	var l := _label(text, C_TEXT, FS, false)
	_tip_panel.add_child(l)
	add_child(_tip_panel)
	var r := anchor.get_global_rect()
	var vs := get_viewport_rect().size
	_tip_panel.reset_size()
	var sz := _tip_panel.get_combined_minimum_size()
	_tip_panel.position = Vector2(clampf(r.position.x, 2.0, maxf(2.0, vs.x - sz.x - 2.0)), clampf(r.end.y + 2.0, 2.0, maxf(2.0, vs.y - sz.y - 2.0)))


func hide_tip() -> void:
	if _tip_panel != null and is_instance_valid(_tip_panel):
		_tip_panel.queue_free()
	_tip_panel = null


## 岗位说明：每人每个结算周期（tick_seconds）的产出 / 消耗、额外效果、解锁条件。数值全部来自 jobs.json。
func _job_tip(id: String) -> String:
	var j := DataDB.row("jobs", id)
	var per := "每人每 %s 秒" % GameState._fmt(TickClock.tick_seconds)
	var lines := [DataDB.display_name(id)]
	var modes: Array = j.get("modes", [])
	if modes.is_empty():
		lines.append("%s：%s" % [per, _flow_text(j.get("produce", {}), j.get("consume", {}))])
	else:
		for m in modes:
			var req := ""
			if m.has("requires_fortified"):
				req = "（需要设防 %s）" % DataDB.display_name(str(m["requires_fortified"]))
			lines.append("%s 模式 %s%s：%s" % [per, str(m.get("id", "")), req, _flow_text(m.get("produce", {}), m.get("consume", {}))])
	var mf: Dictionary = j.get("multiplier_from", {})
	for rid in mf:
		lines.append("设防 %s 后产出 ×%s%s" % [DataDB.display_name(str(rid)), GameState._fmt(float(mf[rid])), "（已生效）" if GameState.is_fortified(str(rid)) else ""])
	var eff: Dictionary = j.get("effect", {})
	for k in eff:
		lines.append(("" if j.get("effect_text") is String else "额外效果：") + _effect_text(j, str(k), float(eff[k])))
	var need := []
	if j.has("requires"):
		need.append("建造 %s" % DataDB.display_name(str(j["requires"])))
	if j.has("requires_fortified"):
		need.append("设防 %s" % DataDB.display_name(str(j["requires_fortified"])))
	lines.append("解锁条件：%s%s" % ["、".join(need) if not need.is_empty() else "无", "（已满足）" if GameState.job_available(id) and not need.is_empty() else ""])
	return "\n".join(lines)


func _flow_text(produce: Dictionary, consume: Dictionary) -> String:
	var parts := []
	if not produce.is_empty():
		parts.append("产出 " + GameState.format_cost(produce))
	if not consume.is_empty():
		parts.append("消耗 " + GameState.format_cost(consume))
	return "，".join(parts) if not parts.is_empty() else "无产出、无消耗"


## jobs.json 的 effect 里每个键的显示名：优先用该岗位的 effect_text[键]；没有时按键名显示（并在报告里提醒策划补文字）。
func _effect_text(j: Dictionary, key: String, v: float) -> String:
	var et = j.get("effect_text", {})
	if et is String:
		return str(et)   # 策划给的一整句（已含数值）
	var names: Dictionary = et if et is Dictionary else {}
	var label := str(names.get(key, key))
	return "%s %s" % [label, "%s%%" % GameState._fmt(v * 100.0) if absf(v) < 1.0 else GameState._fmt(v)]


func _build_explore(p: VBoxContainer) -> void:
	explore_root = p
	Expedition.combat_started.connect(func(): current_tab = "explore")


# ---------------- 探险页（结构变化时重建，其余每 0.1 秒用 updaters 刷新） ----------------

var explore_root: VBoxContainer
var _ex_key := ""
var _ex_updaters: Array = []


func _ex_structure_key() -> String:
	var ex: Dictionary = GameState.expedition
	var c: Dictionary = ex.get("combat", {})
	return JSON.stringify([ex.get("active"), ex.get("room"), Expedition.in_combat(), c.get("enemies", []).size(),
		ex.get("pending_event"), Expedition.pile().keys(), ex.get("team", []).size(), ex["hero"]["owned_weapons"],
		ex["hero"]["weapons"], ex["hero"]["owned_armors"], GameState.lore_fragments.size(), GameState.stages.has("P3"),
		ex.get("fortified", []), GameState.population, ex.get("floor"), Expedition.deepest_reachable_floor(), Expedition.plan_floor(), Expedition.remains_map(), Expedition.start_options(), Expedition.plan_start(), Expedition.current_cache().get("opened", null), Expedition.room_state(str(ex.get("room", ""))).get("cleared", false)])


func _upd(node: Control, f: Callable) -> void:
	_ex_updaters.append([node, f])


func _refresh_explore() -> void:
	if explore_root == null:
		return
	var key := _ex_structure_key()
	if key != _ex_key:
		_ex_key = key
		_rebuild_explore()
	for u in _ex_updaters:
		if is_instance_valid(u[0]):
			u[1].call(u[0])


func _small_btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _rebuild_explore() -> void:
	for c in explore_root.get_children():
		c.queue_free()
	_ex_updaters = []
	var p := explore_root
	if Expedition.in_combat():
		_build_combat(p)
		return
	var hp_l := _label("", C_ACCENT, FS, true)
	_upd(hp_l, func(l): l.text = _team_status())
	# 出发准备：左右两栏（没有地图），整页不滚动。
	if not Expedition.active():
		var cols := HBoxContainer.new()
		cols.add_theme_constant_override("separation", 12)
		p.add_child(cols)
		var lc := VBoxContainer.new()
		lc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lc.size_flags_stretch_ratio = 1.0
		lc.add_theme_constant_override("separation", 2)
		var rc2 := VBoxContainer.new()
		rc2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rc2.size_flags_stretch_ratio = 1.0
		rc2.add_theme_constant_override("separation", 2)
		cols.add_child(lc)
		cols.add_child(rc2)
		lc.add_child(hp_l)
		map_log_box = null
		_build_prepare(lc, rc2)
		if not GameState.lore_fragments.is_empty():
			lc.add_child(_label("剧情碎片 %d / %d（见“档案”页）" % [GameState.lore_fragments.size(), DataDB.lore_count()], C_DIM))
		return
	# 探险中：左：地图；右：状态 + 操作 + 图例 + 日志。整页不滚动。
	var holder := _build_map_grid()
	p.add_child(holder)
	var side := map_side
	side.add_child(hp_l)
	if bool(Expedition.wm_cfg().get("show_return_cost", true)):
		var rc := _label("", C_ACCENT, FS, true)
		_upd(rc, func(l):
			var c: Dictionary = Expedition.return_cost()
			var cost: Dictionary = c["cost"]
			l.text = "回程预计：%d 格，食物 %s，净水 %s（%s）" % [int(c["tiles"]), GameState._fmt(float(cost.get("food", 0))), GameState._fmt(float(cost.get("water", 0))),
				"补给够" if bool(c["ok"]) else "补给不够！"]
			l.add_theme_color_override("font_color", C_ACCENT if bool(c["ok"]) else C_WARN))
		side.add_child(rc)
	_build_room(side)
	side.add_child(_legend(map_view))
	var lb := VBoxContainer.new()
	lb.add_theme_constant_override("separation", 0)
	side.add_child(lb)
	map_log_box = lb
	_fill_map_log()



func _rebuild_lore() -> void:
	for c in lore_box.get_children():
		c.queue_free()
	var total := DataDB.lore_count()
	lore_box.add_child(_label("剧情碎片 %d / %d" % [GameState.lore_fragments.size(), total], C_ACCENT))
	for n in range(1, total + 1):
		if GameState.lore_fragments.has(n):
			lore_box.add_child(_label("#%d %s" % [n, DataDB.lore_fragment(n)], C_TEXT, FS, true))
		else:
			lore_box.add_child(_label("#%d ？？？" % n, C_DIM))


func _team_status() -> String:
	var ex: Dictionary = GameState.expedition
	var hero: Dictionary = ex["hero"]
	var s := "你 %s/%s HP" % [GameState._fmt(ceilf(float(hero["hp"]))), GameState._fmt(Expedition.hero_max_hp())]
	for m in ex.get("team", []):
		s += "   %s %s/%s" % [m["name"], GameState._fmt(ceilf(float(m["hp"]))), GameState._fmt(float(m["max_hp"]))]
	if Expedition.active():
		s += "\n背包 %d/%d：%s" % [Expedition.slots_of(Expedition.backpack()), Expedition.capacity(), GameState.format_cost(Expedition.backpack()) if not Expedition.backpack().is_empty() else "空"]
	return s


func _build_equipment(p: VBoxContainer) -> void:
	var hero: Dictionary = GameState.expedition["hero"]
	p.add_child(_label("装备（武器 %d/%d 格%s）" % [hero["weapons"].size(), GameState.weapon_slots(), "，拳头不占格" if not GameState.fist_uses_slot() else ""], C_DIM))
	var g := GridContainer.new()
	g.columns = 2
	p.add_child(g)
	for w in hero["owned_weapons"]:
		if w == "fist" and not GameState.fist_uses_slot():
			continue
		var wr := DataDB.row("weapons", w)
		var on: bool = hero["weapons"].has(w)
		var b := _small_btn("%s %s  %s伤/%ss" % ["[卸下]" if on else "[装备]", wr.get("name", w), GameState._fmt(float(wr.get("damage", 0))), str(wr.get("cooldown", 0))],
			(func(): GameState.unequip_weapon(w)) if on else (func(): GameState.equip_weapon(w)))
		b.icon = AssetDB.icon("weapon", w)
		b.disabled = not on and not GameState.can_equip_weapon(w)
		g.add_child(b)
	if hero["owned_armors"].size() > 1:
		var row := HBoxContainer.new()
		row.add_child(_label("护甲 "))
		var ob := OptionButton.new()
		var i := 0
		for a in hero["owned_armors"]:
			ob.add_item("%s（%s HP）" % [DataDB.display_name(a), GameState._fmt(GameState.armor_max_hp(a))])
			if a == hero["armor"]:
				ob.select(i)
			i += 1
		ob.item_selected.connect(func(idx): GameState.equip_armor(hero["owned_armors"][idx]))
		row.add_child(ob)
		p.add_child(row)


func _build_prepare(p: VBoxContainer, q: VBoxContainer) -> void:
	_build_equipment(p)
	if not GameState.expedition_unlocked():
		p.add_child(_label("需要 %d 名幸存者和撬棍才能出发。" % int(Expedition.team_cfg().get("unlock", {}).get("population", 5)), C_DIM))
		return
	Expedition.plan_apply_default()
	var heal := _small_btn("用药（1 药品，回 %s HP）" % GameState._fmt(float(Expedition.team_cfg().get("meds_heal", 10))), func(): Expedition.use_meds())
	heal.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_upd(heal, func(b): b.disabled = GameState.res("meds") < 1 or float(GameState.expedition["hero"]["hp"]) >= Expedition.hero_max_hp())
	p.add_child(heal)
	# 目标楼层 / 出发点：只有一个可选项时只显示文字；多个时「标题 + 一排选项按钮」，当前项按钮置灰，值只出现一次
	var floors := []
	for fl in Expedition.STAGE_FLOORS:
		if Expedition.floor_reachable(fl):
			floors.append([fl, str(DataDB.map(fl).get("name", fl))])
	_selector(p, "目标楼层", floors, func(): return Expedition.plan_floor(), func(id): Expedition.set_plan_floor(id))
	var starts := []
	for sid in Expedition.start_options():
		var rid: String = sid
		starts.append([rid, "大厅" if rid == Expedition.lobby_id() else "%s·%s" % [str(DataDB.map(DataDB.room_floor(rid)).get("name", "")), str(Expedition.room(rid).get("name", rid))]])
	_selector(p, "出发点", starts, func(): return Expedition.plan_start(), func(id): Expedition.set_plan_start(id))
	var mrow := HBoxContainer.new()
	var ml := _label("")
	_upd(ml, func(l): l.text = "队员 %d（最多 %d，基地可用 %d）" % [int(Expedition.plan()["members"]), Expedition.plan_max_members(), Expedition.available_members()])
	mrow.add_child(ml)
	mrow.add_child(_small_btn(" - ", func(): Expedition.set_plan_members(int(Expedition.plan()["members"]) - 1)))
	mrow.add_child(_small_btn(" + ", func(): Expedition.set_plan_members(int(Expedition.plan()["members"]) + 1)))
	p.add_child(mrow)
	for rid in ["food", "water", "meds", "ammo", "battery"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var l := _label("")
		var id: String = rid
		_upd(l, func(x): x.text = "带 %s %d（仓库 %s）" % [DataDB.display_name(id), int(Expedition.plan()["supplies"].get(id, 0)), GameState._fmt(floorf(GameState.res(id)))])
		row.add_child(l)
		for d in [-5, -1, 1, 5]:
			var dd: int = d
			row.add_child(_small_btn("%+d" % dd, func(): Expedition.set_plan_supply(id, int(Expedition.plan()["supplies"].get(id, 0)) + dd)))
		q.add_child(row)
	var warn := _label("", C_WARN, FS, true)
	_upd(warn, func(l):
		var w := Expedition.packing_warnings()
		l.visible = not w.is_empty()
		l.text = "！" + "；".join(w))
	q.add_child(warn)
	var go := _small_btn("出发", func(): Expedition.depart())
	go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_upd(go, func(b):
		b.disabled = not Expedition.can_depart()
		b.text = "出发（%s）  背包 %d/%d 格" % [str(DataDB.map(Expedition.plan_floor()).get("name", "")), Expedition.slots_of(Expedition.plan()["supplies"]), Expedition.capacity()])
	q.add_child(go)
	var cost := _label("", C_DIM, FS, true)
	_upd(cost, func(l): l.text = "每走 %d 格消耗 %s" % [Expedition.tiles_per_step(), GameState.format_cost(Expedition.move_cost_for(1 + int(Expedition.plan()["members"])))])
	q.add_child(cost)


## 选项行：只有 1 个选项 → 纯文字「标题：值」；多个 → 「标题」+ 一排按钮（当前项置灰）。
func _selector(p: VBoxContainer, title: String, opts: Array, current: Callable, pick: Callable) -> void:
	var row := HBoxContainer.new()
	p.add_child(row)
	if opts.size() <= 1:
		row.add_child(_label("%s：%s" % [title, str(opts[0][1]) if opts.size() == 1 else "—"]))
		return
	row.add_child(_label(title + " "))
	for o in opts:
		var id: String = str(o[0])
		var b := _small_btn(str(o[1]), func(): pick.call(id))
		# 选中的项用高亮（按下样式 + 强调色文字），不禁用、不灰掉
		b.toggle_mode = true
		b.add_theme_stylebox_override("pressed", _skin("button_hover", _box(Color(0.17, 0.26, 0.2), C_ACCENT)))
		b.add_theme_stylebox_override("hover_pressed", _skin("button_hover", _box(Color(0.2, 0.3, 0.23), C_ACCENT)))
		b.add_theme_color_override("font_pressed_color", C_ACCENT)
		b.add_theme_color_override("font_hover_pressed_color", C_ACCENT)
		_upd(b, func(x): x.set_pressed_no_signal(str(current.call()) == id))
		row.add_child(b)



func _build_room(p: VBoxContainer) -> void:
	var rid := str(GameState.expedition["room"])
	var r := Expedition.room(rid)
	# 行进 / 搜索进度条（行进 world_map.tile_seconds；搜索 team.room_search_seconds 等）
	var busy_lbl := _label("", C_DIM)
	p.add_child(busy_lbl)
	var busy_bar := ProgressBar.new()
	busy_bar.show_percentage = false
	busy_bar.custom_minimum_size = Vector2(0, 6)
	busy_bar.max_value = 1.0
	busy_bar.step = 0.0
	p.add_child(busy_bar)
	_upd(busy_bar, func(x):
		x.visible = Expedition.busy()
		x.value = Expedition.busy_progress())
	_upd(busy_lbl, func(x):
		x.visible = Expedition.busy()
		if Expedition.is_walking():
			x.text = "行进中…还剩 %d 格" % Expedition.walk_path().size()
		elif Expedition.is_searching():
			x.text = "正在搜索…"
		else:
			x.text = "")
	var ch := Expedition.room_event_choices()
	if not ch.is_empty():
		p.add_child(_label(str(DataDB.row("events", str(GameState.expedition["pending_event"])).get("text", "")), C_WARN, FS, true))
		var chf := HFlowContainer.new()
		chf.add_theme_constant_override("h_separation", 4)
		chf.add_theme_constant_override("v_separation", 2)
		p.add_child(chf)
		for i in ch.size():
			var idx: int = i
			var b := _small_btn(str(ch[i].get("text", "…")), func(): Expedition.choose_room_event(idx))
			_upd(b, func(x): x.disabled = not Expedition.can_choose_room(idx))
			chf.add_child(b)
	var pile := Expedition.pile()
	if not pile.is_empty():
		var g := HFlowContainer.new()
		g.add_theme_constant_override("h_separation", 4)
		g.add_theme_constant_override("v_separation", 2)
		g.add_child(_label("地上：", C_DIM))
		for k in pile:
			var id: String = k
			var b := _small_btn("拿 %s ×%s" % [DataDB.display_name(id), GameState._fmt(float(pile[id]))], func(): Expedition.take(id))
			b.icon = AssetDB.icon("resource", id)
			_upd(b, func(x): x.disabled = Expedition.bag_room_for(id) < 1.0)
			g.add_child(b)
		g.add_child(_small_btn("全部拿走", func(): Expedition.take_all()))
		p.add_child(g)
	var acts := HFlowContainer.new()
	acts.add_theme_constant_override("h_separation", 4)
	acts.add_theme_constant_override("v_separation", 2)
	p.add_child(acts)
	if bool(r.get("fortify", false)) and not GameState.is_fortified(rid):
		var f := _small_btn("设防（%s）" % GameState.format_cost(DataDB.table("fortify", {}).get("cost", {})), func(): Expedition.fortify())
		_upd(f, func(x): x.disabled = not Expedition.can_fortify())
		acts.add_child(f)
	var srch := _small_btn("搜索", func(): Expedition.search_room())
	_upd(srch, func(x):
		x.visible = Expedition.room_needs_search(str(GameState.expedition.get("room", "")))
		x.disabled = not Expedition.can_walk())
	acts.add_child(srch)
	var csr := _small_btn("搜索散点", func(): Expedition.search_cache())
	_upd(csr, func(x): x.visible = Expedition.can_search_cache())
	acts.add_child(csr)
	var rmb := _small_btn("取回遗骸", func(): Expedition.search_remains())
	_upd(rmb, func(x): x.visible = Expedition.can_search_remains())
	acts.add_child(rmb)
	var bk := _small_btn("在这里结算", func(): Expedition.bank())
	_upd(bk, func(x): x.visible = Expedition.can_bank())
	acts.add_child(bk)
	var back := _small_btn("返回", func(): Expedition.retreat())
	_upd(back, func(x):
		x.disabled = not Expedition.can_walk()
		x.tooltip_text = "沿最短路走回结算点（大厅或已清空的楼梯 / 电梯），没有一键回城")
	acts.add_child(back)
	var cancel := _small_btn("停下", func(): Expedition.cancel_walk())
	_upd(cancel, func(x): x.visible = Expedition.is_walking())
	acts.add_child(cancel)
	var med := _small_btn("用药", func(): Expedition.use_meds())
	_upd(med, func(x): x.disabled = Expedition.bag("meds") < 1)
	acts.add_child(med)
	if not Expedition.backpack().is_empty():
		# 放下东西腾格子：一个下拉菜单，选哪样放下 1 个
		var mb := MenuButton.new()
		mb.text = "放下…"
		mb.flat = false
		var keys: Array = Expedition.backpack().keys()
		for i in keys.size():
			mb.get_popup().add_item(DataDB.display_name(str(keys[i])), i)
		mb.get_popup().id_pressed.connect(func(i): Expedition.drop(str(keys[i]), 1))
		acts.add_child(mb)
	acts.add_child(_legend_toggle())


const MapView := preload("res://scripts/ui/map_view.gd")


## 大地图（design §6.2）：格子地图 + 悬停说明；右侧由调用方填（状态 / 出发准备 / 图例 / 日志）
func _build_map_grid() -> Control:
	var f := str(GameState.expedition.get("floor", "")) if Expedition.active() else Expedition.plan_floor()
	if f == "" or not Expedition.floor_reachable(f):
		f = "f1"
	var mp := DataDB.map(f)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var floor_l := _label("", C_ACCENT if Expedition.active() else C_DIM)
	# 探险中：楼层 · 当前所在房间（放在地图上方，省出一行）
	_upd(floor_l, func(l):
		var rid := str(GameState.expedition.get("room", ""))
		var r := Expedition.room(rid)
		l.text = str(mp.get("name", f)) if not Expedition.active() else "%s · %s%s" % [mp.get("name", f), r.get("name", rid) if rid != "" else "走廊", "（安全屋）" if bool(r.get("safe_room", false)) else ""])
	box.add_child(floor_l)
	var mv = MapView.new()
	mv.floor_id = f
	map_view = mv
	var mcol := VBoxContainer.new()
	mcol.add_theme_constant_override("separation", 2)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	row.add_child(mcol)
	mcol.add_child(mv)
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 2)
	row.add_child(side)
	map_side = side
	var hov := _label("", C_DIM, FS, true)
	hov.text = MAP_HINT
	hov.custom_minimum_size = Vector2(mv.custom_minimum_size.x, 0)
	mv.hover_changed.connect(func(t): hov.text = t if t != "" else MAP_HINT)
	mcol.add_child(hov)
	return box


const MAP_HINT := "点亮的格子可点击；方向键 / WASD 走一格"
var map_log_box: VBoxContainer
var map_side: VBoxContainer
var map_view
const MAP_LOG_LINES := 3
var _legend_open := true


func _fill_map_log() -> void:
	if map_log_box == null or not is_instance_valid(map_log_box):
		return
	for c in map_log_box.get_children():
		c.queue_free()
	var lines: Array = GameState.log_lines   # 最新的在最前面（push_front）
	for i in range(mini(MAP_LOG_LINES, lines.size()) - 1, -1, -1):
		map_log_box.add_child(_label(str(lines[i]), C_TEXT if i == 0 else C_DIM, FS, true))


## 图例：用真实图块；可折叠（_legend_open）
func _legend(mv) -> Control:
	var g := GridContainer.new()
	g.columns = 8   # 每项 = 图标 + 文字，4 项一行
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 0)
	_legend_grid = g
	g.visible = _legend_open
	var items := [["room_unknown", "未知房间"], ["enemy_marker", "敌人"], ["boss_marker", "首领"], ["loot", "地上物资"],
		["loot_searched", "已搜索"],
		["cache_box", "散点：箱子"], ["cache_body", "散点：尸体"], ["cache_cabinet", "散点：柜子"], ["team_remains", "遗骸"],
		["exit_lobby", "大厅（结算点）"], ["exit_elevator", "电梯"], ["exit_stairs", "楼梯"], ["safe_room", "安全屋"], ["team_marker", "队伍"]]
	for it in items:
		var tr := TextureRect.new()
		tr.texture = mv.tex(str(it[0]))
		tr.custom_minimum_size = Vector2(16, 16)
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		g.add_child(tr)
		g.add_child(_label(str(it[1]), C_DIM))
	return g


var _legend_grid: Control
## 图例开关按钮：放在操作按钮那一行里（省一行高度）
func _legend_toggle() -> Button:
	var tg := _small_btn("", func(): pass)
	var sync := func():
		if _legend_grid != null and is_instance_valid(_legend_grid):
			_legend_grid.visible = _legend_open
		tg.text = "图例 ▲" if _legend_open else "图例 ▼"
	tg.pressed.connect(func(): _legend_open = not _legend_open; sync.call())
	sync.call()
	return tg


func _build_combat(p: VBoxContainer) -> void:
	p.add_child(_label("战斗！", C_WARN, FS_BIG))
	var c: Dictionary = Expedition.combat()
	var eg := GridContainer.new()
	eg.columns = 2
	p.add_child(eg)
	for i in c.get("enemies", []).size():
		var idx: int = i
		var e: Dictionary = c["enemies"][i]
		var b := _small_btn("", func(): Expedition.set_target(idx))
		b.icon = AssetDB.icon("enemy", str(e["id"]))
		b.custom_minimum_size = Vector2(150, 22)
		_upd(b, func(x):
			var en: Dictionary = Expedition.combat().get("enemies", [{}])[idx] if Expedition.in_combat() else {}
			if en.is_empty():
				return
			x.text = "%s%s %s/%s" % ["> " if int(Expedition.combat().get("target", 0)) == idx else "", DataDB.display_name(str(en["id"])), GameState._fmt(ceilf(float(en["hp"]))), GameState._fmt(float(en["max_hp"]))]
			x.disabled = float(en["hp"]) <= 0.0)
		eg.add_child(b)
	var hp_l := _label("", C_ACCENT)
	_upd(hp_l, func(l): l.text = _team_status())
	p.add_child(hp_l)
	var wg := GridContainer.new()
	wg.columns = 2
	p.add_child(wg)
	for w in Expedition.hero_weapons():
		var wid: String = w
		var wr := DataDB.row("weapons", wid)
		var b = CooldownButton.new()
		b.text = "%s（%s 伤）" % [wr.get("name", wid), GameState._fmt(float(wr.get("damage", 1)))]
		b.icon = AssetDB.icon("weapon", wid)
		b.pressed.connect(func(): Expedition.attack(wid))
		_upd(b, func(x):
			x.disabled = not Expedition.can_attack(wid)
			x.set_ratio(Expedition.weapon_cd(wid) / maxf(0.1, float(wr.get("cooldown", 2.0)))))
		wg.add_child(b)
	var med = CooldownButton.new()
	med.text = "使用药品（+%s HP）" % GameState._fmt(float(Expedition.team_cfg().get("meds_heal", 10)))
	med.pressed.connect(func(): Expedition.use_meds())
	_upd(med, func(x):
		var have := GameState.res("meds") if bool(Expedition.combat().get("at_base", false)) else Expedition.bag("meds")
		x.disabled = have < 1 or float(Expedition.combat().get("meds_cd", 0)) > 0.0
		x.set_ratio(float(Expedition.combat().get("meds_cd", 0)) / maxf(0.1, float(Expedition.team_cfg().get("meds_cooldown", 5)))))
	wg.add_child(med)


# ---------------- 刷新 ----------------

func _refresh() -> void:
	var gs := GameState
	var stage_names := {"P0": "惊魂", "P1": "灯火", "P2": "据点", "P3": "出击", "P4": "上楼", "P5": "深入", "P6": "结局"}
	stage_label.text = "   阶段 %s %s" % [gs.stages[-1], stage_names.get(gs.stages[-1], "")]
	var obj := current_objective()
	objective_label.text = ("   目标：" + obj) if obj != "" else ""
	objective_label.tooltip_text = obj
	objective_label.visible = obj != ""
	_update_time_buttons()
	_update_explore_hint()
	tab_buttons["survivors"].visible = gs.stages.has("P1")
	tab_buttons["explore"].visible = gs.stages.has("P3") or Expedition.in_combat()
	tab_buttons["lobby"].visible = tab_buttons["survivors"].visible
	tab_buttons["lore"].visible = not gs.lore_fragments.is_empty()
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
	btn_start_gen.visible = lvl == 0 and gs.generator_revealed()
	btn_start_gen.text = "启动应急发电机（%s）" % gs.format_cost(lv1.get("cost", {}))
	btn_start_gen.disabled = not gs.can_upgrade_generator()
	btn_refuel.visible = lvl >= 1
	var rf := gs.generator_refuel_cfg()
	btn_refuel.text = "补充燃料（%s）" % gs.format_cost(rf.get("cost", {}))
	btn_refuel.disabled = not gs.can_refuel()
	btn_refuel.set_ratio(gs.cooldown_left("refuel") / maxf(0.01, float(rf.get("cooldown", 5))))
	var nxt := gs.generator_level_row(lvl + 1)
	btn_gen_up.visible = lvl >= 1 and not nxt.is_empty() and gs.cond_met(nxt.get("requires", {}))
	btn_gen_up.text = "升级发电机到 Lv%d（%s）" % [lvl + 1, gs.format_cost(nxt.get("cost", {}))]
	btn_gen_up.disabled = not gs.can_upgrade_generator()
	var rr := gs.radio_repair_cfg()
	btn_radio.visible = int(gs.generator["level"]) >= 3 and not bool(gs.flags.get("radio_repaired", false))
	btn_radio.text = "修理无线电（%s）" % gs.format_cost(rr.get("cost", {}))
	btn_radio.disabled = not gs.can_fix_radio()
	btn_radio.tooltip_text = "" if gs.has_item("radio_part") else "需要无线电零件（地下室焚化间）"
	# 结局：P6 到达且还没点“继续”
	var show_end := gs.stages.has("P6") and not bool(gs.flags.get("ending_dismissed", false))
	if show_end and not ending_panel.visible:
		AssetDB.play_music("ending")
	ending_panel.visible = show_end
	if lore_box != null and gs.lore_fragments.size() != _lore_key:
		_lore_key = gs.lore_fragments.size()
		_rebuild_lore()
	var any_build := false
	for id in build_buttons:
		var b: Button = build_buttons[id]
		b.visible = gs.building_unlocked(id)
		any_build = any_build or b.visible
		var n := gs.building_count(id)
		var mx := gs.building_max(id)
		b.text = "%s %d/%d  %s" % [DataDB.display_name(id), n, mx, "已满" if n >= mx else gs.format_cost(gs.building_price(id))]
		b.disabled = not gs.can_build(id)
		b.tooltip_text = b.text
	build_header.visible = any_build
	var any_craft := false
	for id in craft_buttons:
		var b: Button = craft_buttons[id]
		b.visible = gs.recipe_visible(id)
		any_craft = any_craft or b.visible
		b.text = "%s  %s" % [DataDB.row("crafting", id).get("name", id), gs.format_cost(DataDB.row("crafting", id).get("cost", {}))]
		b.disabled = not gs.can_craft(id)
		b.tooltip_text = b.text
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
	_refresh_explore()
	_update_map_layout()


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
			var idx: int = i
			b.pressed.connect(func(): GameState.choose_event(idx))
			event_choices.add_child(b)
	var k := 0
	for c in event_choices.get_children():
		if c is Button and not c.is_queued_for_deletion():
			c.disabled = not GameState.can_choose(k)
			k += 1


func _rebuild_log() -> void:
	_fill_map_log()
	for c in log_box.get_children():
		c.queue_free()
	var i := 0
	for line in GameState.log_lines:
		var a := clampf(1.0 - i * 0.06, 0.25, 1.0)
		log_box.add_child(_label(str(line), Color(C_TEXT, a), FS, true))
		i += 1
		if i >= 30:
			break


func _update_time_buttons() -> void:
	btn_pause.text = "继续" if TickClock.paused else "暂停"
	btn_pause.icon = _control_icon("play" if TickClock.paused else "pause")
	btn_debug.text = "速度 %dx" % TickClock.speed()
	btn_debug.icon = _control_icon("speed_%dx" % TickClock.speed())


## g-3 的控制图标（assets/icons/ui_controls，16px）；mapping.json 里没有登记时按路径直接加载，再没有就只用文字
func _control_icon(id: String) -> Texture2D:
	if AssetDB.resolve("ui", id + "_16") != "":
		return AssetDB.icon("ui", id + "_16")
	var p := "res://assets/icons/ui_controls/%s_16.png" % id
	return load(p) if ResourceLoader.exists(p) else null


## 当前目标：config.objectives，按当前阶段取；没有对应项时为空
func current_objective() -> String:
	var o = DataDB.cfg("objectives", {})
	if not (o is Dictionary):
		return ""
	return str(o.get(str(GameState.stages[-1]), ""))


## 探险页签第一次可用时闪烁提示一次（只是提示，不写日志：g-1 的 objectives 已给出当前目标）
func _update_explore_hint() -> void:
	var b: Button = tab_buttons.get("explore")
	if b == null or not b.visible:
		return
	if _explore_hint_done:
		return
	_explore_hint_done = true
	if current_tab == "explore":
		return
	_flash_tween = create_tween().set_loops(6)
	_flash_tween.tween_property(b, "modulate", Color(1.6, 1.6, 0.6), 0.35)
	_flash_tween.tween_property(b, "modulate", Color.WHITE, 0.35)


func _input(event: InputEvent) -> void:
	if _tip_panel != null and ((event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed) or (event is InputEventKey and event.pressed)):
		hide_tip()
	# 暂停快捷键来自 config.time_controls.pause_key（缺省 space）
	if not TickClock.pause_enabled or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := str(DataDB.cfg("time_controls", {}).get("pause_key", "space")) if DataDB.cfg("time_controls", {}) is Dictionary else "space"
	# 大地图：方向键 / WASD 走一格（design §6.2）
	if current_tab == "explore" and Expedition.active() and not Expedition.in_combat():
		var dirs := {KEY_UP: Vector2i(0, -1), KEY_W: Vector2i(0, -1), KEY_DOWN: Vector2i(0, 1), KEY_S: Vector2i(0, 1),
			KEY_LEFT: Vector2i(-1, 0), KEY_A: Vector2i(-1, 0), KEY_RIGHT: Vector2i(1, 0), KEY_D: Vector2i(1, 0)}
		var kc: Key = (event as InputEventKey).keycode
		if dirs.has(kc):
			Expedition.step_dir(dirs[kc])
			get_viewport().set_input_as_handled()
			return
	if key == "space" and (event as InputEventKey).keycode == KEY_SPACE:
		TickClock.toggle_pause()
		get_viewport().set_input_as_handled()


func _reset() -> void:
	SaveSystem.delete_save()
	TickClock.from_dict({})
	GameState.new_game()
	_rebuild_log()


## 探险页显示地图时：左右两栏（物资、日志）收起，探险页占满宽度；物资和日志放到地图右边
func map_mode() -> bool:
	return current_tab == "explore" and not Expedition.in_combat()


func _update_map_layout() -> void:
	if mid_panel == null:
		return
	var m := map_mode()
	mid_panel.visible = not m
	right_panel.visible = not m
