class_name MatchConfigModal
extends CanvasLayer

## Pop-out Match Configuration menu with scrollable collapsible building/unit accordion cards:
##   [Icon]  {Building_name}                                    [v / ^]
##   ------------------------------------------------------------------
##   Health                                             {# of Hitpoints}
##   ------------------------------------------------------------------
##   Config setting (e.g. Shield Damage Type)   [Dropdown with options]

signal config_updated
signal closed

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"

# Maps data/units.json "id" -> icon file key in assets/icons/units/unit_<key>.png
const UNIT_ICON_KEYS := {
	"command_core": "18",
	"shell": "1",
	"repair": "2",
	"bridge": "3",
	"spike": "4",
	"reclaim": "5",
	"mine": "6",
	"cluster": "7",
	"flak": "8",
	"tower": "9",
	"emp": "10",
	"scout": "11",
	"crawler": "12",
	"missile": "13",
	"virus": "14",
	"collector": "15",
	"shield": "16",
	"cannon": "17",
	"hub": "18",
	"flare": "19",
	"thumper": "20",
	"pylon": "21",
	"capacitor": "22",
	"drone_bay": "23",
	"bunker_buster": "24",
	"leech": "25",
	"mortar_hub": "26",
	"redundancy_hub": "redundancy_hub",
	"connection_line": "21",
}

# Structures & core buildings listed first, then deployables & ordnance
const DISPLAY_ORDER := [
	"command_core",
	"hub",
	"redundancy_hub",
	"connection_line",
	"collector",
	"shield",
	"flak",
	"cannon",
	"mortar_hub",
	"tower",
	"pylon",
	"drone_bay",
	"capacitor",
	"crawler",
	"scout",
	"bridge",
	"shell",
	"cluster",
	"missile",
	"emp",
	"spike",
	"mine",
	"flare",
	"thumper",
	"repair",
	"reclaim",
	"virus",
	"bunker_buster",
	"leech",
]

var _panel: PanelContainer = null
var _cards_vbox: VBoxContainer = null
var _status_lbl: Label = null
var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null
var _faction_id: int = 0
var _expanded_ids: Dictionary = {"__game_settings_tactical": true, "shield": true}
var _card_refs: Dictionary = {} # unit_id -> {body, chevron, mod_badge, icon_rect}


class _ChevronIcon extends Control:
	var expanded: bool = false:
		set(v):
			expanded = v
			queue_redraw()
	var color: Color = Color(0.82, 0.92, 1.0, 0.95)

	func _draw() -> void:
		var c := size * 0.5
		var w: float = minf(size.x, size.y) * 0.34
		var h: float = w * 0.78
		var pts: PackedVector2Array
		if expanded:
			pts = PackedVector2Array([
				c + Vector2(-w, h * 0.55),
				c + Vector2(w, h * 0.55),
				c + Vector2(0.0, -h * 0.65),
			])
		else:
			pts = PackedVector2Array([
				c + Vector2(-w, -h * 0.55),
				c + Vector2(w, -h * 0.55),
				c + Vector2(0.0, h * 0.65),
			])
		draw_colored_polygon(pts, color)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), Color(0.03, 0.06, 0.14, 0.85), 1.6, true)


func _ready() -> void:
	layer = 32
	visible = false
	if ResourceLoader.exists(FONT_DISPLAY_PATH):
		_font_display = ResourceLoader.load(FONT_DISPLAY_PATH) as Font
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = ResourceLoader.load(FONT_BOLD_PATH) as Font
	if ResourceLoader.exists(FONT_SEMI_PATH):
		_font_semi = ResourceLoader.load(FONT_SEMI_PATH) as Font
	_build_ui()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		close_modal()
		get_viewport().set_input_as_handled()


func open_modal(faction_id: int = 0) -> void:
	_faction_id = faction_id
	_rebuild_cards()
	visible = true


func close_modal() -> void:
	visible = false
	config_updated.emit()
	closed.emit()


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.01, 0.02, 0.07, 0.74)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			close_modal()
	)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(880, 620)
	_panel.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(
		Color(0.06, 0.09, 0.17, 0.98),
		Color(0.46, 0.72, 0.98, 0.95),
		6, 18.0, 14.0
	))
	center.add_child(_panel)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(main_vbox)

	# --- HEADER ---
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	main_vbox.add_child(hdr)

	var title_lbl := Label.new()
	title_lbl.text = "MATCH CONFIGURATION"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 22)
	title_lbl.add_theme_color_override("font_color", Color(0.98, 0.92, 0.36))
	if _font_display != null:
		title_lbl.add_theme_font_override("font", _font_display)
	hdr.add_child(title_lbl)

	_status_lbl = Label.new()
	_status_lbl.text = "ALL DEFAULTS"
	_status_lbl.add_theme_font_size_override("font_size", 13)
	_status_lbl.add_theme_color_override("font_color", Color(0.68, 0.86, 1.0, 0.95))
	if _font_bold != null:
		_status_lbl.add_theme_font_override("font", _font_bold)
	hdr.add_child(_status_lbl)

	var close_x := Button.new()
	close_x.text = "X"
	close_x.custom_minimum_size = Vector2(38, 34)
	UIThemeFX.apply_candy_pill_button(close_x, Color(0.68, 0.22, 0.26))
	close_x.pressed.connect(close_modal)
	hdr.add_child(close_x)

	# --- SCROLL AREA (Matches sketch: vertical scrollbar cleanly on right) ---
	var scroll_well := PanelContainer.new()
	scroll_well.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll_well.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(
		Color(0.035, 0.052, 0.105, 0.96),
		Color(0.32, 0.48, 0.72, 0.88),
		5, 10.0, 10.0
	))
	main_vbox.add_child(scroll_well)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	scroll_well.add_child(scroll)

	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", 10)
	pad.add_theme_constant_override("margin_top", 2)
	pad.add_theme_constant_override("margin_bottom", 2)
	scroll.add_child(pad)

	_cards_vbox = VBoxContainer.new()
	_cards_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards_vbox.add_theme_constant_override("separation", 10)
	pad.add_child(_cards_vbox)

	# --- FOOTER ---
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	main_vbox.add_child(foot)

	var reset_btn := Button.new()
	reset_btn.text = "RESET ALL DEFAULTS"
	reset_btn.custom_minimum_size = Vector2(210, 42)
	UIThemeFX.apply_candy_pill_button(reset_btn, Color(0.66, 0.26, 0.20))
	if _font_bold != null:
		reset_btn.add_theme_font_override("font", _font_bold)
	reset_btn.pressed.connect(func():
		GameSession.reset_unit_overrides()
		_rebuild_cards()
		config_updated.emit()
	)
	foot.add_child(reset_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(spacer)

	var done_btn := Button.new()
	done_btn.text = "DONE"
	done_btn.custom_minimum_size = Vector2(180, 44)
	UIThemeFX.apply_candy_pill_button(done_btn, Color(0.20, 0.68, 0.46))
	if _font_display != null:
		done_btn.add_theme_font_override("font", _font_display)
	done_btn.pressed.connect(close_modal)
	foot.add_child(done_btn)


func _load_unit_icon(unit_id: String) -> Texture2D:
	var key: String = str(UNIT_ICON_KEYS.get(unit_id, "1"))
	var use_iw: bool = (_faction_id == 0)
	if unit_id == "redundancy_hub":
		var rh_path := "res://assets/icons/units/unit_redundancy_hub_%s.png" % ("ironworks" if use_iw else "biosphere")
		if ResourceLoader.exists(rh_path):
			return ResourceLoader.load(rh_path) as Texture2D
	if unit_id == "collector" and GameSession.geothermal_vents:
		key = "collector_geo"
	var path := "res://assets/icons/units/unit_%s%s.png" % [key, "_ironworks" if use_iw else ""]
	if not ResourceLoader.exists(path):
		path = "res://assets/icons/units/unit_%s.png" % key
	if ResourceLoader.exists(path):
		return ResourceLoader.load(path) as Texture2D
	return null


func _is_unit_modified(unit_id: String) -> bool:
	if GameSession.unit_overrides.has(unit_id) and not (GameSession.unit_overrides[unit_id] as Dictionary).is_empty():
		return true
	if unit_id == "shield" and (GameSession.shield_panel_destruction or GameSession.destructible_shield_pylons):
		return true
	if unit_id == "collector" and GameSession.geothermal_vents:
		return true
	if (unit_id == "capacitor" or unit_id == "leech") and GameSession.enable_5e_units:
		return true
	if (unit_id == "redundancy_hub" or unit_id == "connection_line") and GameSession.enable_redundancy_hub:
		return true
	if unit_id == "__game_settings_tactical" and GameSession.see_enemy_health:
		return true
	return false


func _update_status_badge() -> void:
	var n: int = GameSession.get_unit_override_count()
	if GameSession.shield_panel_destruction:
		n += 1
	if GameSession.destructible_shield_pylons:
		n += 1
	if GameSession.geothermal_vents:
		n += 1
	if GameSession.enable_5e_units:
		n += 1
	if GameSession.enable_redundancy_hub:
		n += 1
	if GameSession.see_enemy_health:
		n += 1
	if _status_lbl != null:
		_status_lbl.text = "%d CUSTOM SETTING%s" % [n, "" if n == 1 else "S"] if n > 0 else "ALL DEFAULTS"
		_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28) if n > 0 else Color(0.68, 0.86, 1.0, 0.90))
	for uid in _card_refs.keys():
		var ref: Dictionary = _card_refs[uid]
		var badge: Label = ref.get("mod_badge")
		if badge != null:
			badge.visible = _is_unit_modified(uid)
		if uid == "collector":
			var ir: TextureRect = ref.get("icon_rect")
			if ir != null:
				ir.texture = _load_unit_icon("collector")


func _make_divider() -> ColorRect:
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sep.color = Color(0.36, 0.54, 0.78, 0.42)
	return sep


func _add_spin_row(body: VBoxContainer, unit_id: String, field: String, label_text: String, default_val: float, min_v: float, max_v: float, step_v: float, suffix_str: String = "") -> void:
	body.add_child(_make_divider())
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 38)
	row.add_theme_constant_override("separation", 12)
	body.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color(0.88, 0.94, 1.0, 0.96))
	if _font_semi != null:
		lbl.add_theme_font_override("font", _font_semi)
	row.add_child(lbl)

	var sb := SpinBox.new()
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = step_v
	sb.suffix = suffix_str
	sb.custom_minimum_size = Vector2(150, 32)
	sb.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var cur_val: float = float(GameSession.get_unit_override(unit_id, field, default_val))
	sb.value = cur_val
	var is_int: bool = is_equal_approx(step_v, 1.0)
	sb.value_changed.connect(func(v: float):
		var store_v: Variant = int(roundf(v)) if is_int else snappedf(v, step_v)
		var def_store: Variant = int(roundf(default_val)) if is_int else default_val
		GameSession.set_unit_override(unit_id, field, store_v, def_store)
		_update_status_badge()
		config_updated.emit()
	)
	row.add_child(sb)


func _add_dropdown_row(body: VBoxContainer, label_text: String, options: Array[String], selected_idx: int, on_selected: Callable) -> void:
	body.add_child(_make_divider())
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 40)
	row.add_theme_constant_override("separation", 12)
	body.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color(0.88, 0.94, 1.0, 0.96))
	if _font_semi != null:
		lbl.add_theme_font_override("font", _font_semi)
	row.add_child(lbl)

	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(260, 34)
	if _font_bold != null:
		opt.add_theme_font_override("font", _font_bold)
	opt.add_theme_font_size_override("font_size", 13)
	for o_txt in options:
		opt.add_item(o_txt)
	opt.selected = clampi(selected_idx, 0, maxi(0, options.size() - 1))
	opt.item_selected.connect(func(idx: int):
		on_selected.call(idx)
		_update_status_badge()
		config_updated.emit()
	)
	row.add_child(opt)


func _rebuild_cards() -> void:
	if _cards_vbox == null:
		return
	for c in _cards_vbox.get_children():
		c.queue_free()
	_card_refs.clear()

	_build_game_settings_tactical_card()

	var raw_units: Array = GameSession.get_base_units_list()
	var by_id: Dictionary = {}
	for u in raw_units:
		if u is Dictionary:
			by_id[str((u as Dictionary).get("id", ""))] = u

	var ordered_ids: Array[String] = []
	for oid in DISPLAY_ORDER:
		if by_id.has(oid):
			ordered_ids.append(oid)
	for k in by_id.keys():
		if not (k in ordered_ids):
			ordered_ids.append(str(k))

	for uid in ordered_ids:
		var u: Dictionary = by_id[uid]
		_build_unit_card(uid, u)

	_update_status_badge()


func _build_game_settings_tactical_card() -> void:
	const UID := "__game_settings_tactical"
	var is_exp: bool = bool(_expanded_ids.get(UID, true))

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.075, 0.135, 0.235, 0.98)
	card_style.border_color = Color(0.32, 0.82, 0.96, 0.92)
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(6)
	card_style.content_margin_left = 14.0
	card_style.content_margin_right = 14.0
	card_style.content_margin_top = 8.0
	card_style.content_margin_bottom = 8.0
	card.add_theme_stylebox_override("panel", card_style)
	_cards_vbox.add_child(card)

	var card_vbox := VBoxContainer.new()
	card_vbox.add_theme_constant_override("separation", 6)
	card.add_child(card_vbox)

	var hdr_btn := Button.new()
	hdr_btn.flat = true
	hdr_btn.custom_minimum_size = Vector2(0, 50)
	hdr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_btn.focus_mode = Control.FOCUS_NONE
	card_vbox.add_child(hdr_btn)

	var hdr_row := HBoxContainer.new()
	hdr_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	hdr_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_theme_constant_override("separation", 14)
	hdr_btn.add_child(hdr_row)

	var icon_well := PanelContainer.new()
	icon_well.custom_minimum_size = Vector2(46, 46)
	icon_well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var iw_sb := StyleBoxFlat.new()
	iw_sb.bg_color = Color(0.04, 0.08, 0.16, 0.96)
	iw_sb.border_color = Color(0.36, 0.84, 0.98, 0.82)
	iw_sb.set_border_width_all(1)
	iw_sb.set_corner_radius_all(4)
	icon_well.add_theme_stylebox_override("panel", iw_sb)
	hdr_row.add_child(icon_well)

	var tac_icon := Control.new()
	tac_icon.custom_minimum_size = Vector2(40, 40)
	tac_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tac_icon.draw.connect(func():
		var c: Vector2 = tac_icon.size * 0.5
		var r: float = 12.0
		var col := Color(0.36, 0.90, 1.0, 0.96)
		tac_icon.draw_arc(c, r, 0.0, TAU, 24, col, 2.0, true)
		tac_icon.draw_line(c + Vector2(-r - 4.0, 0.0), c + Vector2(-r + 4.0, 0.0), col, 2.0, true)
		tac_icon.draw_line(c + Vector2(r - 4.0, 0.0), c + Vector2(r + 4.0, 0.0), col, 2.0, true)
		tac_icon.draw_line(c + Vector2(0.0, -r - 4.0), c + Vector2(0.0, -r + 4.0), col, 2.0, true)
		tac_icon.draw_line(c + Vector2(0.0, r - 4.0), c + Vector2(0.0, r + 4.0), col, 2.0, true)
		tac_icon.draw_circle(c, 2.5, Color(1.0, 0.84, 0.28))
	)
	icon_well.add_child(tac_icon)

	var name_vbox := VBoxContainer.new()
	name_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	name_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_vbox.add_theme_constant_override("separation", 1)
	hdr_row.add_child(name_vbox)

	var name_lbl := Label.new()
	name_lbl.text = "GAME SETTINGS  //  TACTICAL"
	name_lbl.add_theme_font_size_override("font_size", 17)
	name_lbl.add_theme_color_override("font_color", Color(0.98, 0.92, 0.42))
	if _font_display != null:
		name_lbl.add_theme_font_override("font", _font_display)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_vbox.add_child(name_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "TACTICAL INTEL & BATTLEFIELD READABILITY"
	sub_lbl.add_theme_font_size_override("font_size", 11)
	sub_lbl.add_theme_color_override("font_color", Color(0.66, 0.86, 1.0, 0.88))
	if _font_semi != null:
		sub_lbl.add_theme_font_override("font", _font_semi)
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_vbox.add_child(sub_lbl)

	var mod_badge := Label.new()
	mod_badge.text = "CUSTOM"
	mod_badge.visible = _is_unit_modified(UID)
	mod_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mod_badge.add_theme_font_size_override("font_size", 12)
	mod_badge.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24))
	if _font_bold != null:
		mod_badge.add_theme_font_override("font", _font_bold)
	mod_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_child(mod_badge)

	var chevron := _ChevronIcon.new()
	chevron.custom_minimum_size = Vector2(28, 28)
	chevron.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chevron.expanded = is_exp
	chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_child(chevron)

	var body_pad := MarginContainer.new()
	body_pad.visible = is_exp
	body_pad.add_theme_constant_override("margin_left", 16)
	body_pad.add_theme_constant_override("margin_right", 10)
	body_pad.add_theme_constant_override("margin_bottom", 6)
	card_vbox.add_child(body_pad)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body_pad.add_child(body)

	_add_dropdown_row(
		body,
		"See Enemy Health",
		["Off — Estimate via Smoke (Default)", "On — Show Enemy Health Bars"],
		1 if GameSession.see_enemy_health else 0,
		func(idx: int): GameSession.set_see_enemy_health(idx == 1)
	)

	_card_refs[UID] = {
		"body": body_pad,
		"chevron": chevron,
		"mod_badge": mod_badge,
		"icon_rect": null,
	}

	hdr_btn.pressed.connect(func():
		var now_exp: bool = not body_pad.visible
		body_pad.visible = now_exp
		chevron.expanded = now_exp
		_expanded_ids[UID] = now_exp
	)


func _build_unit_card(uid: String, u: Dictionary) -> void:
	var is_exp: bool = bool(_expanded_ids.get(uid, false))

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.085, 0.125, 0.225, 0.96)
	card_style.border_color = Color(0.42, 0.64, 0.92, 0.85)
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(6)
	card_style.content_margin_left = 14.0
	card_style.content_margin_right = 14.0
	card_style.content_margin_top = 8.0
	card_style.content_margin_bottom = 8.0
	card.add_theme_stylebox_override("panel", card_style)
	_cards_vbox.add_child(card)

	var card_vbox := VBoxContainer.new()
	card_vbox.add_theme_constant_override("separation", 6)
	card.add_child(card_vbox)

	# --- CLICKABLE ACCORDION HEADER ROW: [Icon]  {Building_name}  [MODIFIED]   [v/^] ---
	var hdr_btn := Button.new()
	hdr_btn.flat = true
	hdr_btn.custom_minimum_size = Vector2(0, 50)
	hdr_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_btn.focus_mode = Control.FOCUS_NONE
	card_vbox.add_child(hdr_btn)

	var hdr_row := HBoxContainer.new()
	hdr_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	hdr_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_theme_constant_override("separation", 14)
	hdr_btn.add_child(hdr_row)

	var icon_well := PanelContainer.new()
	icon_well.custom_minimum_size = Vector2(46, 46)
	icon_well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var iw_sb := StyleBoxFlat.new()
	iw_sb.bg_color = Color(0.04, 0.06, 0.13, 0.95)
	iw_sb.border_color = Color(0.46, 0.68, 0.94, 0.72)
	iw_sb.set_border_width_all(1)
	iw_sb.set_corner_radius_all(4)
	icon_well.add_theme_stylebox_override("panel", iw_sb)
	hdr_row.add_child(icon_well)

	var icon_rect := TextureRect.new()
	icon_rect.texture = _load_unit_icon(uid)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.custom_minimum_size = Vector2(40, 40)
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_well.add_child(icon_rect)

	var name_vbox := VBoxContainer.new()
	name_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	name_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_vbox.add_theme_constant_override("separation", 1)
	hdr_row.add_child(name_vbox)

	var name_lbl := Label.new()
	name_lbl.text = str(u.get("name", uid)).to_upper()
	name_lbl.add_theme_font_size_override("font_size", 17)
	name_lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	if _font_display != null:
		name_lbl.add_theme_font_override("font", _font_display)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_vbox.add_child(name_lbl)

	var cat_lbl := Label.new()
	var base_cost: int = int(u.get("cost", 0))
	var cost_txt: String = "STARTING CORE" if base_cost == 0 else ("%dE TIER" % base_cost)
	cat_lbl.text = "%s  //  %s" % [str(u.get("category", "UNIT")), cost_txt]
	cat_lbl.add_theme_font_size_override("font_size", 11)
	cat_lbl.add_theme_color_override("font_color", Color(0.62, 0.78, 0.96, 0.85))
	if _font_semi != null:
		cat_lbl.add_theme_font_override("font", _font_semi)
	cat_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_vbox.add_child(cat_lbl)

	var mod_badge := Label.new()
	mod_badge.text = "CUSTOM"
	mod_badge.visible = _is_unit_modified(uid)
	mod_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mod_badge.add_theme_font_size_override("font_size", 12)
	mod_badge.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24))
	if _font_bold != null:
		mod_badge.add_theme_font_override("font", _font_bold)
	mod_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_child(mod_badge)

	var chevron := _ChevronIcon.new()
	chevron.custom_minimum_size = Vector2(28, 28)
	chevron.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chevron.expanded = is_exp
	chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_child(chevron)

	# --- EXPANDABLE BODY (Exact horizontal-divider rows matching user sketch) ---
	var body_pad := MarginContainer.new()
	body_pad.visible = is_exp
	body_pad.add_theme_constant_override("margin_left", 16)
	body_pad.add_theme_constant_override("margin_right", 10)
	body_pad.add_theme_constant_override("margin_bottom", 6)
	card_vbox.add_child(body_pad)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body_pad.add_child(body)

	# 1. Health row (for all buildings/structures & multi-HP units; also editable for deployables)
	var base_hp: int = int(u.get("maxHp", 1))
	if base_hp > 1 or not bool(u.get("isWeapon", false)):
		_add_spin_row(body, uid, "maxHp", "Health", float(base_hp), 1.0, 25.0, 1.0, " HP")

	# 2. Unit-specific config setting dropdowns (matching sketch: "config setting (ie. shield damage type) -> dropdown")
	if uid == "shield":
		_add_dropdown_row(
			body,
			"Shield Damage Type",
			["Classic Solid Dome", "Panel Destruction (3 HP / Panel)"],
			1 if GameSession.shield_panel_destruction else 0,
			func(idx: int): GameSession.set_shield_panel_destruction(idx == 1)
		)
		_add_dropdown_row(
			body,
			"Destructible Shield Pylons",
			["Protected (Solid Pylons)", "Destructible Pylons"],
			1 if GameSession.destructible_shield_pylons else 0,
			func(idx: int): GameSession.set_destructible_shield_pylons(idx == 1)
		)
	elif uid == "collector":
		_add_dropdown_row(
			body,
			"Energy Source Mode",
			["Energy Pools", "Geothermal Vents"],
			1 if GameSession.geothermal_vents else 0,
			func(idx: int): GameSession.set_geothermal_vents(idx == 1)
		)
	elif uid == "capacitor" or uid == "leech":
		_add_dropdown_row(
			body,
			"5E Tier Availability",
			["Stowed (Disabled)", "Enabled in Match"],
			1 if GameSession.enable_5e_units else 0,
			func(idx: int): GameSession.set_enable_5e_units(idx == 1)
		)
	elif uid == "redundancy_hub" or uid == "connection_line":
		_add_dropdown_row(
			body,
			"Redundancy Hub & Link Lines",
			["Disabled (Default)", "Enabled in Match"],
			1 if GameSession.enable_redundancy_hub else 0,
			func(idx: int): GameSession.set_enable_redundancy_hub(idx == 1)
		)

	# 3. Core numeric balance settings (Energy Cost, Income, Damage, Blast Radius, Launch Range, Vision)
	if base_cost > 0:
		_add_spin_row(body, uid, "cost", "Energy Cost", float(base_cost), 1.0, 20.0, 1.0, " E")

	var base_income: int = int(u.get("energyIncome", 0))
	if base_income > 0:
		_add_spin_row(body, uid, "energyIncome", "Energy Income / Round", float(base_income), 1.0, 20.0, 1.0, " E")

	var base_dmg: int = int(u.get("damage", 0))
	if base_dmg > 0 and (bool(u.get("isWeapon", false)) or uid == "command_core"):
		_add_spin_row(body, uid, "damage", "Damage", float(base_dmg), 1.0, 20.0, 1.0, " DMG")

	var base_blast: float = float(u.get("blastRadius", 0.0))
	if base_blast > 0.0 and bool(u.get("isWeapon", false)):
		_add_spin_row(body, uid, "blastRadius", "Blast Radius", base_blast, 0.5, 25.0, 0.5, " u")

	var base_range: float = float(u.get("launchRange", 0.0))
	if base_range > 0.0:
		_add_spin_row(body, uid, "launchRange", "Launch Range", base_range, 10.0, 60.0, 1.0, " u")

	var base_vis: float = float(u.get("visionRadius", 0.0))
	if base_vis > 0.0:
		_add_spin_row(body, uid, "visionRadius", "Vision Radius", base_vis, 4.0, 60.0, 1.0, " u")

	_card_refs[uid] = {
		"body": body_pad,
		"chevron": chevron,
		"mod_badge": mod_badge,
		"icon_rect": icon_rect,
	}

	hdr_btn.pressed.connect(func():
		var now_exp: bool = not body_pad.visible
		body_pad.visible = now_exp
		chevron.expanded = now_exp
		_expanded_ids[uid] = now_exp
	)
