class_name HUDController
extends CanvasLayer

signal unit_selected(unit_type: int)
signal tier_changed(tier_index: int)
signal cycle_hub_requested(dir: int)
signal home_camera_requested()
signal zoom_requested(delta: float)
signal end_turn_requested()
signal launch_charge_started()
signal launch_charge_released()
signal launch_cancelled()
signal aim_rotate_held(dir_speed: float)
signal radar_jump_requested(world_x: float, world_z: float)
signal graphics_quality_toggled(ultra_sdfgi: bool)
signal rematch_requested()
signal return_to_menu_requested()
signal pause_toggled(paused: bool)

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"

# Preferred display order across the 3 active tiers (dynamic cost filter from LLSimBridge.get_unit_defs(); NO 5E Capacitor!)
const PREFERRED_UNIT_ORDER := [
	# 1E Tier (9)
	1, 7, 19, 20, 8, 9, 2, 21, 3,
	# 3E Tier (7, incl. Mine=6 at 3E) — Capacitor (22, cost=5) stowed/excluded
	13, 6, 4, 5, 10, 11, 23,
	# 7E Tier (9)
	18, 15, 17, 16, 12, 14, 24, 25, 26,
]

const TIER_COSTS := [1, 3, 7]

const LIVERY_COLORS := GameConstants.LIVERIES

const FACTION_CODES := ["IRONWORKS", "BIOSPHERE", "AETHERIUM", "RUSTBELT"]

var _unit_defs_by_type: Dictionary = {}
var _active_tier: int = 0
var _hover_unit_type: int = -1
var _ultra_sdfgi: bool = false
var _paused: bool = false
var _toast_timer: float = 0.0
var _last_state: Dictionary = {}
var _deck_signature: String = ""
var _pills_signature: String = ""
var _armor_bars: Array = []
var _unit_icon_cache: Dictionary = {}

var _rot_fast_left_held: bool = false
var _rot_left_held: bool = false
var _rot_right_held: bool = false
var _rot_fast_right_held: bool = false
var _last_emitted_rot_speed: float = 0.0
var _launch_btn_held: bool = false

var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null
var _top_bar_sb: StyleBoxFlat = null
var _console_sb: StyleBoxFlat = null
var _hub_bar_sb: StyleBoxFlat = null

@onready var _armor_bars_canvas: Control = %ArmorBarsCanvas
@onready var _top_bar_panel: PanelContainer = %TopBarPanel
@onready var _menu_btn: Button = %MenuButton
@onready var _next_hub_top_btn: Button = %NextHubTopBtn
@onready var _gen_label: Label = %GenLabel
@onready var _treaty_badge: PanelContainer = %TreatyBadge
@onready var _treaty_label: Label = %TreatyLabel
@onready var _turn_order_hbox: HBoxContainer = %TurnOrderHBox
@onready var _turn_banner_label: Label = %TurnBannerLabel
@onready var _clock_label: Label = %ClockLabel
@onready var _gfx_btn: Button = %InGameGfxButton

@onready var _console_panel: PanelContainer = %RightConsolePanel
@onready var _wind_compass: Control = %WindCompass
@onready var _wind_label: Label = %WindLabel
@onready var _zoom_out_btn: Button = %ZoomOutBtn
@onready var _zoom_in_btn: Button = %ZoomInBtn
@onready var _end_turn_btn: Button = %EndTurnBtn
@onready var _sector_radar: SectorRadar = %SectorRadar
@onready var _home_btn: Button = %HomeBtn

@onready var _hub_prev_btn: Button = %HubPrevBtn
@onready var _hub_info_panel: PanelContainer = %HubInfoPanel
@onready var _hub_title_label: Label = %HubTitleLabel
@onready var _hub_hp_label: Label = %HubHpLabel
@onready var _hub_next_btn: Button = %HubNextBtn

@onready var _hud_preview_3d: UnitPreview3D = %HudPreview3D
@onready var _tele_hdr_label: Label = %TeleHdrLabel
@onready var _tele_stat_label: Label = %TeleStatLabel
@onready var _hub_role_label: Label = %HubRoleLabel

@onready var _energy_label: Label = %EnergyLabel
@onready var _income_label: Label = %IncomeLabel
@onready var _energy_bar_bg: Panel = %EnergyBarBg
@onready var _energy_bar_fill: ColorRect = %EnergyBarFill
@onready var _energy_ticks: Control = %EnergyTicks

@onready var _select_mode_box: VBoxContainer = %SelectModeBox
@onready var _tier_1_btn: Button = %Tier1Btn
@onready var _tier_3_btn: Button = %Tier3Btn
@onready var _tier_7_btn: Button = %Tier7Btn
@onready var _payload_grid: GridContainer = %PayloadGrid
@onready var _spec_title_label: Label = %SpecTitleLabel
@onready var _spec_desc_label: Label = %SpecDescLabel
@onready var _prep_hint_label: Label = %PrepHintLabel

@onready var _launch_mode_box: VBoxContainer = %LaunchModeBox
@onready var _armed_title_label: Label = %ArmedTitleLabel
@onready var _armed_desc_label: Label = %ArmedDescLabel
@onready var _aim_heading_label: Label = %AimHeadingLabel
@onready var _rot_fl_btn: Button = %RotFastLeftBtn
@onready var _rot_l_btn: Button = %RotLeftBtn
@onready var _rot_r_btn: Button = %RotRightBtn
@onready var _rot_fr_btn: Button = %RotFastRightBtn
@onready var _power_pct_label: Label = %PowerPctLabel
@onready var _power_bar_fill: ColorRect = %PowerBarFill
@onready var _power_ticks: Control = %PowerTicks
@onready var _crossing_warn_label: Label = %CrossingWarnLabel
@onready var _hold_launch_btn: Button = %HoldLaunchBtn
@onready var _launch_charge_fill: ColorRect = %LaunchChargeFill
@onready var _cancel_launch_btn: Button = %CancelLaunchBtn

@onready var _toast_panel: PanelContainer = %ToastPanel
@onready var _toast_label: Label = %ToastLabel
@onready var _pause_overlay: PanelContainer = %PauseOverlay
@onready var _resume_btn: Button = %ResumeBtn
@onready var _pause_rematch_btn: Button = %PauseRematchBtn
@onready var _pause_menu_btn: Button = %PauseMenuBtn
@onready var _summary_overlay: Control = %SummaryOverlay
@onready var _summary_header: Label = %SummaryHeaderLabel
@onready var _summary_meta: Label = %SummaryMetaLabel
@onready var _summary_cards_hbox: GridContainer = %SummaryCardsHBox
@onready var _summary_rematch_btn: Button = %SummaryRematchBtn
@onready var _summary_menu_btn: Button = %SummaryMenuBtn


func _ready() -> void:
	_load_prototype_fonts()
	_load_fallback_unit_defs()
	_ultra_sdfgi = GameSession.ultra_sdfgi
	set_graphics_quality_display(_ultra_sdfgi)

	_top_bar_sb = UIThemeFX.make_chamfer_panel(Color(0.08, 0.11, 0.20, 0.92), Color(0.68, 0.80, 0.96, 0.96), 8, 12.0, 6.0)
	_top_bar_panel.add_theme_stylebox_override("panel", _top_bar_sb)
	_console_sb = UIThemeFX.make_chamfer_panel(Color(0.08, 0.11, 0.20, 0.94), Color(0.68, 0.80, 0.96, 0.96), 10, 14.0, 12.0)
	_console_panel.add_theme_stylebox_override("panel", _console_sb)
	_hub_bar_sb = UIThemeFX.make_recessed_well(Color(0.055, 0.075, 0.145, 0.95), Color(0.56, 0.68, 0.88, 0.94), 6, 8.0, 5.0)
	_hub_info_panel.add_theme_stylebox_override("panel", _hub_bar_sb)

	_menu_btn.pressed.connect(_toggle_pause)
	_next_hub_top_btn.pressed.connect(func(): cycle_hub_requested.emit(1))
	_gfx_btn.pressed.connect(_on_gfx_toggle_pressed)
	_zoom_out_btn.pressed.connect(func(): zoom_requested.emit(5.0))
	_zoom_in_btn.pressed.connect(func(): zoom_requested.emit(-5.0))
	_end_turn_btn.pressed.connect(func(): end_turn_requested.emit())
	_home_btn.pressed.connect(func(): home_camera_requested.emit())
	_hub_prev_btn.pressed.connect(func(): cycle_hub_requested.emit(-1))
	_hub_next_btn.pressed.connect(func(): cycle_hub_requested.emit(1))

	_tier_1_btn.pressed.connect(func(): _select_tier(0))
	_tier_3_btn.pressed.connect(func(): _select_tier(1))
	_tier_7_btn.pressed.connect(func(): _select_tier(2))

	for btn_cfg in [
		[_rot_fl_btn, 0], [_rot_l_btn, 1], [_rot_r_btn, 2], [_rot_fr_btn, 3]
	]:
		var b: Button = btn_cfg[0]
		var idx: int = btn_cfg[1]
		b.button_down.connect(func():
			_rot_fast_left_held = (idx == 0)
			_rot_left_held = (idx == 1)
			_rot_right_held = (idx == 2)
			_rot_fast_right_held = (idx == 3)
		)
		b.button_up.connect(_clear_aim_rotation)
		b.mouse_exited.connect(_clear_aim_rotation)
		b.focus_exited.connect(_clear_aim_rotation)

	_hold_launch_btn.button_down.connect(_on_hold_launch_down)
	_hold_launch_btn.button_up.connect(_on_hold_launch_up)
	_cancel_launch_btn.pressed.connect(func(): launch_cancelled.emit())

	_resume_btn.pressed.connect(_toggle_pause)
	_pause_rematch_btn.pressed.connect(func():
		_set_paused(false)
		rematch_requested.emit()
	)
	_pause_menu_btn.pressed.connect(_on_return_to_menu)
	_summary_rematch_btn.pressed.connect(func():
		_summary_overlay.visible = false
		rematch_requested.emit()
	)
	_summary_menu_btn.pressed.connect(_on_return_to_menu)

	_sector_radar.radar_jump_requested.connect(func(wx: float, wz: float): radar_jump_requested.emit(wx, wz))
	_wind_compass.draw.connect(_draw_wind_compass)
	_energy_ticks.draw.connect(_draw_energy_ticks)
	_power_ticks.draw.connect(_draw_power_ticks)
	_armor_bars_canvas.draw.connect(_draw_armor_bars)

	_toast_panel.visible = false
	_pause_overlay.visible = false
	_summary_overlay.visible = false
	_launch_mode_box.visible = false
	_select_mode_box.visible = true

	_apply_fonts_recursive(self)
	_rebuild_payload_grid()
	UIThemeFX.apply_to(self, Color(0.68, 0.80, 0.96, 0.96))
	UIThemeFX.apply_candy_pill_button(_menu_btn, Color(0.32, 0.42, 0.60))
	UIThemeFX.apply_candy_pill_button(_next_hub_top_btn, Color(0.36, 0.54, 0.82))
	UIThemeFX.apply_candy_pill_button(_gfx_btn, Color(0.32, 0.42, 0.60))
	UIThemeFX.apply_candy_pill_button(_end_turn_btn, Color(0.86, 0.40, 0.14))
	UIThemeFX.apply_candy_pill_button(_home_btn, Color(0.30, 0.54, 0.82))
	UIThemeFX.apply_candy_pill_button(_hub_prev_btn, Color(0.32, 0.44, 0.64))
	UIThemeFX.apply_candy_pill_button(_hub_next_btn, Color(0.32, 0.44, 0.64))
	UIThemeFX.apply_candy_pill_button(_hold_launch_btn, Color(0.18, 0.76, 0.38))
	UIThemeFX.apply_candy_pill_button(_cancel_launch_btn, Color(0.82, 0.20, 0.24))
	UIThemeFX.apply_candy_pill_button(_resume_btn, Color(0.18, 0.76, 0.38))
	UIThemeFX.apply_candy_pill_button(_pause_rematch_btn, Color(0.30, 0.54, 0.82))
	UIThemeFX.apply_candy_pill_button(_pause_menu_btn, Color(0.82, 0.20, 0.24))
	UIThemeFX.apply_candy_pill_button(_summary_rematch_btn, Color(0.18, 0.76, 0.38))
	UIThemeFX.apply_candy_pill_button(_summary_menu_btn, Color(0.32, 0.44, 0.64))


func _load_prototype_fonts() -> void:
	if ResourceLoader.exists(FONT_DISPLAY_PATH):
		_font_display = load(FONT_DISPLAY_PATH) as Font
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH) as Font
	if ResourceLoader.exists(FONT_SEMI_PATH):
		_font_semi = load(FONT_SEMI_PATH) as Font


func _apply_fonts_recursive(node: Node) -> void:
	if node is Label:
		var lbl := node as Label
		var sz: int = lbl.get_theme_font_size("font_size")
		var f: Font = _font_display if sz >= 19 else (_font_bold if sz >= 13 else _font_semi)
		if f != null:
			lbl.add_theme_font_override("font", f)
	elif node is Button:
		var btn := node as Button
		btn.focus_mode = Control.FOCUS_NONE
		var sz: int = btn.get_theme_font_size("font_size")
		var f: Font = _font_display if sz >= 18 else _font_bold
		if f != null:
			btn.add_theme_font_override("font", f)
	for child in node.get_children():
		_apply_fonts_recursive(child)


func set_active_tier(tier: int) -> void:
	var clamped: int = clampi(tier, 0, 2)
	if clamped != _active_tier:
		_active_tier = clamped
		_deck_signature = ""


func _clear_aim_rotation() -> void:
	_rot_fast_left_held = false
	_rot_left_held = false
	_rot_right_held = false
	_rot_fast_right_held = false
	if absf(_last_emitted_rot_speed) > 0.0001:
		_last_emitted_rot_speed = 0.0
		aim_rotate_held.emit(0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_clear_aim_rotation()


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_timer <= 0.0:
			_toast_panel.visible = false

	var launch_mode: bool = bool(_last_state.get("launch_mode", false))
	var charging: bool = bool(_last_state.get("charging", false))
	var lmb_down: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var rot_speed: float = 0.0
	if launch_mode and not charging and not _paused and lmb_down:
		if _rot_fast_left_held:
			rot_speed = -1.65
		elif _rot_left_held:
			rot_speed = -0.45
		elif _rot_right_held:
			rot_speed = 0.45
		elif _rot_fast_right_held:
			rot_speed = 1.65
	else:
		_rot_fast_left_held = false
		_rot_left_held = false
		_rot_right_held = false
		_rot_fast_right_held = false

	if absf(rot_speed) > 0.0001:
		_last_emitted_rot_speed = rot_speed
		aim_rotate_held.emit(rot_speed)
	elif absf(_last_emitted_rot_speed) > 0.0001:
		_last_emitted_rot_speed = 0.0
		aim_rotate_held.emit(0.0)


func _load_fallback_unit_defs() -> void:
	var path := "res://data/units.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary) or not parsed.has("units"):
		return
	var id_to_type := {
		"command_core": 0, "shell": 1, "repair": 2, "bridge": 3, "spike": 4,
		"reclaim": 5, "mine": 6, "cluster": 7, "flak": 8, "tower": 9,
		"emp": 10, "scout": 11, "crawler": 12, "missile": 13, "virus": 14,
		"collector": 15, "shield": 16, "cannon": 17, "hub": 18, "flare": 19,
		"thumper": 20, "pylon": 21, "capacitor": 22, "drone_bay": 23,
		"bunker_buster": 24, "leech": 25, "mortar_hub": 26,
	}
	var arr: Array = []
	for u in parsed["units"]:
		if not (u is Dictionary):
			continue
		var d: Dictionary = u.duplicate()
		var uid: String = String(d.get("id", ""))
		if id_to_type.has(uid):
			d["type"] = int(id_to_type[uid])
			arr.append(d)
	set_unit_defs(arr)


func set_unit_defs(defs: Array) -> void:
	_unit_defs_by_type.clear()
	for idx in range(defs.size()):
		var raw: Variant = defs[idx]
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var utype: int = int(d.get("type", idx))
		var cost: int = int(d.get("cost", 1))
		var uid: String = String(d.get("id", ""))
		if cost == 5 or uid == "capacitor" or utype == 22:
			continue
		_unit_defs_by_type[utype] = {
			"type": utype,
			"id": uid,
			"name": String(d.get("name", uid)),
			"short_name": String(d.get("short_name", d.get("shortName", uid.to_upper()))),
			"cost": cost,
			"max_hp": int(d.get("max_hp", d.get("maxHp", 1))),
			"damage": int(d.get("damage", 0)),
			"launch_range": float(d.get("launch_range", d.get("launchRange", 0.0))),
			"blast_radius": float(d.get("blast_radius", d.get("blastRadius", 0.0))),
			"vision_radius": float(d.get("vision_radius", d.get("visionRadius", 0.0))),
			"weight": float(d.get("weight", 1.0)),
			"is_weapon": bool(d.get("is_weapon", d.get("isWeapon", false))),
			"can_build_structures": bool(d.get("can_build_structures", d.get("canBuildStructures", false))),
			"buildable": bool(d.get("buildable", utype != 0 and utype != 22)),
			"description": String(d.get("description", "")),
		}
	_deck_signature = ""
	if is_inside_tree():
		_rebuild_payload_grid()


func get_sector_radar() -> SectorRadar:
	return _sector_radar


func set_graphics_quality_display(ultra_sdfgi: bool) -> void:
	_ultra_sdfgi = ultra_sdfgi
	if _gfx_btn != null:
		_gfx_btn.text = "ULTRA" if _ultra_sdfgi else "HIGH 4K"


func show_toast(message: String, duration: float = 2.4) -> void:
	if message.is_empty():
		return
	_toast_label.text = message
	_toast_panel.visible = true
	_toast_timer = duration


func is_pointer_over_ui(screen_pos: Vector2) -> bool:
	if _pause_overlay.visible or _summary_overlay.visible:
		return true
	if _top_bar_panel.get_global_rect().has_point(screen_pos):
		return true
	if _console_panel.get_global_rect().has_point(screen_pos):
		return true
	return false


func update_radar(
	terrain_hf_img: Image,
	liquid_img: Image,
	entities: Array,
	flare_zones: Array,
	vents: Array,
	players: Array,
	viewer_id: int,
	world_size: float,
	biome_id: int,
	cam_focus_xz: Vector2,
	cam_yaw_rad: float,
	cam_distance: float,
	fog_enabled: bool = true,
	terrain_dirty: bool = false
) -> void:
	if _sector_radar != null:
		_sector_radar.update_radar_data(
			terrain_hf_img, liquid_img, entities, flare_zones, vents,
			players, viewer_id, world_size, biome_id, cam_focus_xz,
			cam_yaw_rad, cam_distance, fog_enabled, terrain_dirty
		)


func update_hud_state(state: Dictionary) -> void:
	_last_state = state
	if not is_node_ready():
		return

	# 0. Floating 3D Armor/HP Bars
	_armor_bars = state.get("armor_bars", [])
	_armor_bars_canvas.queue_redraw()

	var players: Array = state.get("players", [])
	var cur_turn: int = int(state.get("current_turn_player", 0))
	var local_id: int = int(state.get("local_player_id", 0))
	var is_local_turn: bool = bool(state.get("is_local_turn", false))
	var round_num: int = int(state.get("round_number", 1))
	var phase: int = int(state.get("phase", 0))

	# Dynamic team-color borders matching App.cpp topAccent & hudAccent
	var cur_accent := Color(0.36, 0.80, 1.0)
	var cur_name: String = "COMMANDER"
	if cur_turn >= 0 and cur_turn < players.size() and players[cur_turn] is Dictionary:
		var cp: Dictionary = players[cur_turn]
		cur_name = String(cp.get("name", "COMMANDER"))
		var ccid: int = int(cp.get("color_id", cp.get("colorId", 0))) % LIVERY_COLORS.size()
		cur_accent = LIVERY_COLORS[ccid]["emissive"]
	var local_prim := Color(0.05, 0.34, 0.11)
	var local_accent := Color(0.36, 0.80, 1.0)
	var local_fac_id: int = 0
	var local_energy: int = 0
	if local_id >= 0 and local_id < players.size() and players[local_id] is Dictionary:
		var lp: Dictionary = players[local_id]
		var lcid: int = int(lp.get("color_id", lp.get("colorId", 0))) % LIVERY_COLORS.size()
		local_prim = LIVERY_COLORS[lcid]["primary"]
		local_accent = LIVERY_COLORS[lcid]["emissive"]
		local_fac_id = int(lp.get("faction_id", lp.get("factionId", 0)))
		local_energy = int(lp.get("energy", 0))

	if _top_bar_sb != null:
		_top_bar_sb.border_color = cur_accent
	if _console_sb != null:
		_console_sb.border_color = local_accent

	# 1. Top Bar
	_gen_label.text = "GEN %d" % round_num
	var treaty_active: bool = bool(state.get("treaty_active", false))
	var treaty_rem: int = int(state.get("treaty_remaining", 0))
	_treaty_badge.visible = treaty_active and treaty_rem > 0
	if _treaty_badge.visible:
		_treaty_label.text = "TREATY: %d GEN" % treaty_rem

	_refresh_turn_order_pills(state.get("generation_turn_order", []), players, cur_turn)

	_turn_banner_label.text = "%s'S TURN" % cur_name
	_turn_banner_label.add_theme_color_override("font_color", cur_accent)

	var turn_time_sec: int = int(state.get("turn_time_sec", 0))
	var turn_clock: float = float(state.get("turn_clock", 0.0))
	_clock_label.visible = (turn_time_sec > 0)
	if _clock_label.visible:
		_clock_label.text = "%02ds" % maxi(0, int(ceil(turn_clock)))
		_clock_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.30) if turn_clock < 10.0 else Color(0.92, 0.96, 1.0))

	# 2. Right Console Header
	var wind: Vector2 = state.get("solar_wind", Vector2.ZERO)
	_wind_label.text = "WIND %.1f" % wind.length()
	_wind_compass.queue_redraw()
	_end_turn_btn.disabled = not is_local_turn

	# 3. Compact Inline Hub Switcher + Slim 72px Live 3D Preview & Telemetry Strip
	var sel_l: Dictionary = state.get("selected_launcher", {})
	var l_rank: int = maxi(1, int(state.get("launcher_rank", 1)))
	var l_total: int = maxi(1, int(state.get("launcher_total", 1)))
	var launch_mode: bool = bool(state.get("launch_mode", false))
	var sel_unit: int = int(state.get("selected_unit_type", 1))
	var l_type: int = int(sel_l.get("type", 0))
	var short_name: String = String(sel_l.get("short_name", sel_l.get("shortName", "CORE HUB")))
	var full_name: String = String(sel_l.get("name", "Command Hub"))
	var hp: int = int(sel_l.get("hp", 5))
	var max_hp: int = int(sel_l.get("max_hp", sel_l.get("maxHp", 5)))
	var can_build: bool = bool(sel_l.get("can_build_structures", sel_l.get("canBuildStructures", true)))
	var l_range: float = float(sel_l.get("launch_range", sel_l.get("launchRange", 26.0)))

	_hub_title_label.text = "%s (%d/%d)" % [short_name, l_rank, l_total]
	_hub_hp_label.text = "HP %d/%d" % [hp, max_hp]
	_hub_prev_btn.disabled = launch_mode or l_total <= 1
	_hub_next_btn.disabled = launch_mode or l_total <= 1
	if _hub_bar_sb != null:
		_hub_bar_sb.border_color = Color(1.0, 0.82, 0.28, 0.92) if launch_mode else Color(0.34, 0.68, 0.94, 0.85)

	var show_idx: int = sel_unit if launch_mode else (_hover_unit_type if _hover_unit_type >= 1 else l_type)
	if _hud_preview_3d != null:
		_hud_preview_3d.set_preview_unit(show_idx, local_fac_id, local_prim)

	var show_def: Dictionary = _unit_defs_by_type.get(show_idx, {})
	if launch_mode:
		_tele_hdr_label.text = "ARMED: %s" % String(show_def.get("short_name", "BOMB"))
		_tele_hdr_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28))
	elif _hover_unit_type >= 1 and not show_def.is_empty():
		_tele_hdr_label.text = String(show_def.get("name", full_name))
		_tele_hdr_label.add_theme_color_override("font_color", Color(0.94, 0.98, 1.0))
	else:
		_tele_hdr_label.text = full_name
		_tele_hdr_label.add_theme_color_override("font_color", Color(0.94, 0.98, 1.0))

	if (launch_mode or _hover_unit_type >= 1) and not show_def.is_empty():
		var tstat: String = "COST %dE" % int(show_def.get("cost", 1))
		if int(show_def.get("damage", 0)) > 0:
			tstat += "  |  DMG %d" % int(show_def.get("damage", 0))
		elif int(show_def.get("max_hp", 1)) > 1:
			tstat += "  |  HP %d" % int(show_def.get("max_hp", 1))
		_tele_stat_label.text = tstat
	else:
		_tele_stat_label.text = "RANGE %du" % int(round(l_range))

	_hub_role_label.text = "BUILD & WEAPONS HUB" if can_build else "WEAPONS ONLY LAUNCHER"
	_hub_role_label.add_theme_color_override("font_color", Color(0.38, 0.94, 0.66) if can_build else Color(1.0, 0.72, 0.30))

	# 4. Unlimited Energy Pool Meter (local player ONLY)
	var local_income: int = int(state.get("local_income", 7))
	var over35: bool = (local_energy > 35)
	_energy_label.text = "ENERGY POOL: %d E" % local_energy
	_energy_label.add_theme_color_override("font_color", Color(0.42, 1.0, 0.88) if over35 else Color(1.0, 0.84, 0.30))
	_income_label.text = "+%dE/GEN" % local_income
	_energy_bar_fill.anchor_right = clampf(float(local_energy) / 35.0, 0.0, 1.0)
	_energy_bar_fill.color = Color(0.28, 0.96, 0.92, 0.98) if over35 else Color(0.22, 0.92, 0.60, 0.98)

	# 5. Select Mode vs Launch Mode
	_select_mode_box.visible = not launch_mode
	_launch_mode_box.visible = launch_mode

	if not launch_mode:
		var only_weapons: bool = not can_build
		var sig: String = "%d|%s|%d|%d|%s" % [_active_tier, str(only_weapons), sel_unit, local_energy, local_accent.to_html()]
		if sig != _deck_signature:
			_deck_signature = sig
			_rebuild_payload_grid(only_weapons, sel_unit, local_energy, local_accent)
		_refresh_spec_box(_hover_unit_type if _hover_unit_type >= 1 else sel_unit, is_local_turn)
	else:
		_refresh_launch_mode(state, sel_unit, is_local_turn)

	# 6. Game Over Summary Overlay
	if phase == 3 and not _summary_overlay.visible:
		_populate_summary_overlay(state)
		_summary_overlay.visible = true
	elif phase != 3 and _summary_overlay.visible:
		_summary_overlay.visible = false


func _refresh_turn_order_pills(order: Array, players: Array, cur_turn: int) -> void:
	# Cache signature so we NEVER destroy/create UI nodes every frame!
	var sig_parts: PackedStringArray = [str(cur_turn)]
	for pid_v in order:
		var pid: int = int(pid_v)
		if pid >= 0 and pid < players.size() and players[pid] is Dictionary:
			var p: Dictionary = players[pid]
			sig_parts.append("%d:%s:%s" % [pid, str(p.get("alive", true)), str(p.get("passed_round", false))])
	var sig: String = "|".join(sig_parts)
	if sig == _pills_signature:
		return
	_pills_signature = sig

	for child in _turn_order_hbox.get_children():
		_turn_order_hbox.remove_child(child)
		child.queue_free()

	for oi in range(order.size()):
		var pid: int = int(order[oi])
		if pid < 0 or pid >= players.size() or not (players[pid] is Dictionary):
			continue
		var p: Dictionary = players[pid]
		var cid: int = int(p.get("color_id", p.get("colorId", 0))) % LIVERY_COLORS.size()
		var liv: Dictionary = LIVERY_COLORS[cid]
		var is_act: bool = (pid == cur_turn)
		var is_dim: bool = (not bool(p.get("alive", true))) or bool(p.get("passed_round", p.get("passedRound", false)))

		var sq := Panel.new()
		sq.custom_minimum_size = Vector2(22, 22)
		sq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var pname: String = String(p.get("name", "P%d" % (pid + 1)))
		sq.tooltip_text = "%d. %s" % [oi + 1, pname]
		var sb := StyleBoxFlat.new()
		var emis: Color = liv["emissive"]
		sb.bg_color = emis if is_act else (Color(emis.r * 0.28, emis.g * 0.28, emis.b * 0.28, 0.45) if is_dim else Color(emis.r * 0.72, emis.g * 0.72, emis.b * 0.72, 0.90))
		sb.border_color = Color(0.98, 0.99, 1.0, 1.0) if is_act else (Color(0.28, 0.32, 0.38, 0.40) if is_dim else Color(emis.r * 0.95, emis.g * 0.95, emis.b * 0.95, 0.85))
		sb.set_border_width_all(2 if is_act else 1)
		sb.set_corner_radius_all(4)
		sq.add_theme_stylebox_override("panel", sb)
		_turn_order_hbox.add_child(sq)


func _select_tier(tier: int) -> void:
	_active_tier = clampi(tier, 0, 2)
	_deck_signature = ""
	tier_changed.emit(_active_tier)
	var sel_l: Dictionary = _last_state.get("selected_launcher", {})
	var can_build: bool = bool(sel_l.get("can_build_structures", sel_l.get("canBuildStructures", true)))
	var sel_unit: int = int(_last_state.get("selected_unit_type", 1))
	var local_id: int = int(_last_state.get("local_player_id", 0))
	var players: Array = _last_state.get("players", [])
	var local_energy: int = 0
	var local_accent := Color(0.36, 0.88, 1.0)
	if local_id >= 0 and local_id < players.size() and players[local_id] is Dictionary:
		local_energy = int(players[local_id].get("energy", 0))
		var cid: int = int(players[local_id].get("color_id", 0)) % LIVERY_COLORS.size()
		local_accent = LIVERY_COLORS[cid]["emissive"]
	_rebuild_payload_grid(not can_build, sel_unit, local_energy, local_accent)


func _style_tier_tab(btn: Button, active: bool) -> void:
	btn.add_theme_stylebox_override("normal", UIThemeFX.make_rocker_segment(active, false))
	btn.add_theme_stylebox_override("hover", UIThemeFX.make_rocker_segment(active, true))
	btn.add_theme_stylebox_override("pressed", UIThemeFX.make_rocker_segment(true, true))
	btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0) if active else Color(0.68, 0.82, 1.0))
	btn.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.20, 0.96))
	btn.add_theme_constant_override("outline_size", 3)


func _rebuild_payload_grid(only_weapons: bool = false, selected_unit: int = 1, local_energy: int = 11, team_accent: Color = Color(0.36, 0.88, 1.0)) -> void:
	_style_tier_tab(_tier_1_btn, _active_tier == 0)
	_style_tier_tab(_tier_3_btn, _active_tier == 1)
	_style_tier_tab(_tier_7_btn, _active_tier == 2)

	for child in _payload_grid.get_children():
		_payload_grid.remove_child(child)
		child.queue_free()

	var target_cost: int = TIER_COSTS[_active_tier]
	var shown: Array[Dictionary] = []
	var seen: Dictionary = {}
	for utype in PREFERRED_UNIT_ORDER:
		if not _unit_defs_by_type.has(utype):
			continue
		seen[utype] = true
		var u: Dictionary = _unit_defs_by_type[utype]
		if not bool(u.get("buildable", true)):
			continue
		if int(u["cost"]) != target_cost:
			continue
		if only_weapons and not bool(u["is_weapon"]):
			continue
		shown.append(u)
	for utype in _unit_defs_by_type.keys():
		if seen.has(utype) or int(utype) == 0:
			continue
		var u: Dictionary = _unit_defs_by_type[utype]
		if not bool(u.get("buildable", true)):
			continue
		if int(u["cost"]) != target_cost:
			continue
		if only_weapons and not bool(u["is_weapon"]):
			continue
		shown.append(u)

	var four_rows: bool = shown.size() > 9
	var card_h: float = 84.0 if four_rows else 98.0

	for u in shown:
		var utype: int = int(u["type"])
		var cost: int = int(u["cost"])
		var afford: bool = (local_energy >= cost)
		var sel: bool = (utype == selected_unit)

		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, card_h)
		btn.tooltip_text = "%s (%dE | HP %d | DMG %d | WT %.2f)\n%s" % [
			String(u["name"]), cost, int(u["max_hp"]), int(u["damage"]), float(u["weight"]), String(u["description"])
		]

		var frame_col: Color = Color(1.0, 0.86, 0.24) if sel else (team_accent if afford else Color(0.60, 0.24, 0.28))
		var sb := UIThemeFX.make_tile_frame(frame_col, sel, false)
		var sb_hov := UIThemeFX.make_tile_frame(frame_col, sel, true)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb_hov)
		btn.add_theme_stylebox_override("pressed", sb_hov)

		var vbox := VBoxContainer.new()
		vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_theme_constant_override("separation", 0)
		btn.add_child(vbox)

		var icon_tex: Texture2D = _get_unit_icon_texture(utype)
		if icon_tex != null:
			var tex_rect := TextureRect.new()
			tex_rect.custom_minimum_size = Vector2(68, 52 if four_rows else 64)
			tex_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tex_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
			tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tex_rect.texture = icon_tex
			tex_rect.modulate = Color(1.0, 1.0, 1.0, 1.0) if afford else Color(0.45, 0.48, 0.55, 0.72)
			vbox.add_child(tex_rect)
		else:
			var icon := Control.new()
			icon.custom_minimum_size = Vector2(36, 32 if four_rows else 38)
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var accent_col := team_accent if afford else Color(0.42, 0.44, 0.48)
			icon.draw.connect(func(): _draw_unit_icon(icon, utype, accent_col))
			vbox.add_child(icon)

		var name_lbl := Label.new()
		name_lbl.text = String(u["short_name"])
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 11)
		if _font_bold != null:
			name_lbl.add_theme_font_override("font", _font_bold)
		name_lbl.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0) if afford else Color(0.55, 0.58, 0.64))
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(name_lbl)

		var cost_lbl := Label.new()
		cost_lbl.text = "%dE" % cost
		cost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cost_lbl.add_theme_font_size_override("font_size", 11)
		if _font_bold != null:
			cost_lbl.add_theme_font_override("font", _font_bold)
		cost_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.28) if afford else Color(0.92, 0.36, 0.32))
		cost_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(cost_lbl)

		var picked_type := utype
		btn.pressed.connect(func(): unit_selected.emit(picked_type))
		btn.mouse_entered.connect(func():
			_hover_unit_type = picked_type
			_refresh_spec_box(picked_type, bool(_last_state.get("is_local_turn", false)))
		)
		btn.mouse_exited.connect(func():
			if _hover_unit_type == picked_type:
				_hover_unit_type = -1
		)
		_payload_grid.add_child(btn)


func _refresh_spec_box(utype: int, is_local_turn: bool) -> void:
	if not _unit_defs_by_type.has(utype):
		return
	var u: Dictionary = _unit_defs_by_type[utype]
	var spec: String = "%s  [%dE" % [String(u["name"]), int(u["cost"])]
	if int(u["damage"]) > 0:
		spec += " / DMG %d" % int(u["damage"])
	if int(u["max_hp"]) > 1:
		spec += " / HP %d" % int(u["max_hp"])
	spec += "]"
	_spec_title_label.text = spec
	_spec_desc_label.text = String(u["description"])
	_prep_hint_label.text = "CLICK A PAYLOAD TO ENTER LAUNCH MODE" if is_local_turn else "OFF-TURN PREP: CLICK TO PRE-AIM ANGLE"
	_prep_hint_label.add_theme_color_override("font_color", Color(0.38, 0.94, 0.68) if is_local_turn else Color(0.52, 0.82, 1.0))


func _refresh_launch_mode(state: Dictionary, sel_unit: int, is_local_turn: bool) -> void:
	if _unit_defs_by_type.has(sel_unit):
		var u: Dictionary = _unit_defs_by_type[sel_unit]
		var t_str: String = "%s  [%dE" % [String(u["name"]), int(u["cost"])]
		if int(u["damage"]) > 0:
			t_str += " / DMG %d" % int(u["damage"])
		if int(u["max_hp"]) > 1:
			t_str += " / HP %d" % int(u["max_hp"])
		t_str += "]"
		_armed_title_label.text = t_str
		_armed_desc_label.text = String(u["description"])

	var angle_rad: float = float(state.get("aim_angle_rad", 0.0))
	var deg: int = (int(round(rad_to_deg(atan2(cos(angle_rad), -sin(angle_rad))))) % 360 + 360) % 360
	_aim_heading_label.text = "AIM HEADING: %d DEG" % deg

	var pwr: float = clampf(float(state.get("power01", 0.0)), 0.0, 1.0)
	var charging: bool = bool(state.get("charging", false))
	var pwr_pct: int = int(round(pwr * 100.0))
	_power_pct_label.text = "%d%%" % pwr_pct
	_power_pct_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28) if charging else Color(0.68, 0.82, 0.96))
	_power_bar_fill.anchor_right = pwr
	_power_bar_fill.color = Color(0.22, 0.92, 0.56).lerp(Color(1.0, 0.42, 0.14), pwr)

	var blocked: bool = bool(state.get("aim_blocked", false))
	var crossing: bool = bool(state.get("has_crossing_warn", false))
	_crossing_warn_label.visible = crossing and not blocked

	var l_sb := StyleBoxFlat.new()
	l_sb.set_border_width_all(2)
	l_sb.set_corner_radius_all(10)
	if blocked:
		_hold_launch_btn.disabled = true
		_launch_charge_fill.visible = false
		l_sb.bg_color = Color(0.34, 0.08, 0.10, 0.96)
		l_sb.border_color = Color(0.96, 0.28, 0.26, 0.98)
		_hold_launch_btn.text = "PATH BLOCKED\nADJUST AIM AWAY FROM CONDUIT"
	elif not is_local_turn:
		_hold_launch_btn.disabled = true
		_launch_charge_fill.visible = false
		l_sb.bg_color = Color(0.10, 0.14, 0.22, 0.92)
		l_sb.border_color = Color(0.36, 0.52, 0.74, 0.85)
		_hold_launch_btn.text = "WAITING FOR TURN\nAIM LOCKED - READY WHEN TURN BEGINS"
	elif charging:
		_hold_launch_btn.disabled = false
		_launch_charge_fill.visible = true
		_launch_charge_fill.anchor_right = pwr
		l_sb.bg_color = Color(0.34, 0.14, 0.05, 0.98)
		l_sb.border_color = Color(1.0, 0.82, 0.22, 1.0)
		_hold_launch_btn.text = "CHARGING: %d%%\nRELEASE TO FIRE AT TARGET" % pwr_pct
	else:
		_hold_launch_btn.disabled = false
		_launch_charge_fill.visible = false
		l_sb.bg_color = Color(0.10, 0.34, 0.22, 0.96)
		l_sb.border_color = Color(0.36, 0.98, 0.58, 0.95)
		_hold_launch_btn.text = "HOLD TO LAUNCH\nHOLD BUTTON OR [SPACE], RELEASE TO FIRE"

	_hold_launch_btn.add_theme_stylebox_override("normal", l_sb)
	var l_hov := l_sb.duplicate()
	l_hov.bg_color = l_sb.bg_color.lightened(0.08)
	_hold_launch_btn.add_theme_stylebox_override("hover", l_hov)
	_hold_launch_btn.add_theme_stylebox_override("pressed", l_hov)
	_hold_launch_btn.add_theme_stylebox_override("disabled", l_sb)


func _on_hold_launch_down() -> void:
	if _hold_launch_btn.disabled:
		return
	_launch_btn_held = true
	launch_charge_started.emit()


func _on_hold_launch_up() -> void:
	if _launch_btn_held:
		_launch_btn_held = false
		launch_charge_released.emit()


func _on_gfx_toggle_pressed() -> void:
	_ultra_sdfgi = not _ultra_sdfgi
	set_graphics_quality_display(_ultra_sdfgi)
	GameSession.ultra_sdfgi = _ultra_sdfgi
	get_tree().root.set_meta("ultra_sdfgi", _ultra_sdfgi)
	graphics_quality_toggled.emit(_ultra_sdfgi)


func set_paused(p: bool) -> void:
	_set_paused(p)


func _toggle_pause() -> void:
	_set_paused(not _paused)


func _set_paused(p: bool) -> void:
	_paused = p
	_pause_overlay.visible = _paused
	pause_toggled.emit(_paused)


func _on_return_to_menu() -> void:
	_set_paused(false)
	_summary_overlay.visible = false
	return_to_menu_requested.emit()


func _populate_summary_overlay(state: Dictionary) -> void:
	var players: Array = state.get("players", [])
	var winner_id: int = int(state.get("winner_id", -1))
	var round_num: int = int(state.get("round_number", 1))
	var biome_id: int = clampi(int(state.get("biome_id", 0)), 0, GameConstants.PLANETS.size() - 1)
	var ws: int = int(round(float(state.get("world_size", 144.0))))

	var winner_name: String = "OPERATION CONCLUDED"
	if winner_id >= 0 and winner_id < players.size() and players[winner_id] is Dictionary:
		winner_name = "%s VICTORIOUS" % String(players[winner_id].get("name", "COMMANDER"))
	_summary_header.text = "SECTOR DEBRIEF // " + winner_name
	_summary_meta.text = "SECTOR: %s  |  ROUNDS: %d  |  GRID SIZE: %du" % [String(GameConstants.PLANETS[biome_id]["name"]), round_num, ws]

	for child in _summary_cards_hbox.get_children():
		child.queue_free()

	_summary_cards_hbox.columns = 1

	var entries: Array[Dictionary] = []
	for i in range(players.size()):
		if players[i] is Dictionary:
			var p_copy: Dictionary = (players[i] as Dictionary).duplicate()
			p_copy["_orig_idx"] = i
			entries.append(p_copy)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_win: bool = (int(a.get("_orig_idx", -1)) == winner_id)
		var b_win: bool = (int(b.get("_orig_idx", -1)) == winner_id)
		if a_win != b_win:
			return a_win
		return int(a.get("total_score", 0)) > int(b.get("total_score", 0))
	)

	var col_specs := [
		["#", 48, HORIZONTAL_ALIGNMENT_CENTER],
		["COMMANDER", 240, HORIZONTAL_ALIGNMENT_LEFT],
		["FACTION", 130, HORIZONTAL_ALIGNMENT_LEFT],
		["BUILT", 86, HORIZONTAL_ALIGNMENT_RIGHT],
		["ENERGY", 98, HORIZONTAL_ALIGNMENT_RIGHT],
		["SHOTS / HITS", 128, HORIZONTAL_ALIGNMENT_RIGHT],
		["WRECKED", 98, HORIZONTAL_ALIGNMENT_RIGHT],
		["ACC", 80, HORIZONTAL_ALIGNMENT_RIGHT],
		["RATING", 104, HORIZONTAL_ALIGNMENT_RIGHT],
	]

	var hdr_panel := PanelContainer.new()
	hdr_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hdr_sb := StyleBoxFlat.new()
	hdr_sb.bg_color = Color(0.08, 0.12, 0.20, 0.92)
	hdr_sb.border_color = Color(0.32, 0.72, 0.98, 0.65)
	hdr_sb.border_width_bottom = 2
	hdr_sb.content_margin_left = 14
	hdr_sb.content_margin_right = 14
	hdr_sb.content_margin_top = 8
	hdr_sb.content_margin_bottom = 8
	hdr_panel.add_theme_stylebox_override("panel", hdr_sb)
	var hdr_hb := HBoxContainer.new()
	hdr_hb.add_theme_constant_override("separation", 10)
	hdr_panel.add_child(hdr_hb)
	for cs in col_specs:
		var hl := Label.new()
		hl.text = String(cs[0])
		hl.custom_minimum_size = Vector2(float(cs[1]), 0)
		hl.horizontal_alignment = int(cs[2])
		if String(cs[0]) == "COMMANDER":
			hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hl.add_theme_font_size_override("font_size", 14)
		if _font_bold != null:
			hl.add_theme_font_override("font", _font_bold)
		hl.add_theme_color_override("font_color", Color(0.56, 0.84, 1.0))
		hdr_hb.add_child(hl)
	_summary_cards_hbox.add_child(hdr_panel)

	for rank_idx in range(entries.size()):
		var p: Dictionary = entries[rank_idx]
		var orig_i: int = int(p.get("_orig_idx", rank_idx))
		var cid: int = int(p.get("color_id", p.get("colorId", orig_i))) % LIVERY_COLORS.size()
		var fid: int = int(p.get("faction_id", p.get("factionId", orig_i))) % FACTION_CODES.size()
		var team_id: int = int(p.get("team", orig_i))
		var emis: Color = LIVERY_COLORS[cid]["emissive"]
		var is_victor: bool = (orig_i == winner_id)

		var row_panel := PanelContainer.new()
		row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.09, 0.15, 0.96) if not is_victor else Color(0.09, 0.13, 0.21, 0.98)
		sb.border_color = emis
		sb.border_width_left = 6
		sb.border_width_top = 2 if is_victor else 1
		sb.border_width_right = 2 if is_victor else 1
		sb.border_width_bottom = 2 if is_victor else 1
		sb.set_corner_radius_all(6)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		row_panel.add_theme_stylebox_override("panel", sb)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		row_panel.add_child(hb)

		var rank_wrap := HBoxContainer.new()
		rank_wrap.custom_minimum_size = Vector2(float(col_specs[0][1]), 0)
		rank_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
		rank_wrap.add_theme_constant_override("separation", 6)
		var t_icon := TeamShapeIcon.new()
		t_icon.custom_minimum_size = Vector2(18, 18)
		t_icon.shape_id = team_id
		t_icon.fill_color = emis
		rank_wrap.add_child(t_icon)
		var r_lbl := Label.new()
		r_lbl.text = "%d" % (rank_idx + 1)
		r_lbl.add_theme_font_size_override("font_size", 16)
		if _font_bold != null:
			r_lbl.add_theme_font_override("font", _font_bold)
		r_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.32) if is_victor else Color(0.86, 0.92, 0.98))
		rank_wrap.add_child(r_lbl)
		hb.add_child(rank_wrap)

		var name_str: String = String(p.get("name", "P%d" % (orig_i + 1)))
		if is_victor:
			name_str += "  [VICTOR]"
		var vals := [
			[name_str, col_specs[1][1], HORIZONTAL_ALIGNMENT_LEFT, emis, true, 18],
			[FACTION_CODES[fid], col_specs[2][1], HORIZONTAL_ALIGNMENT_LEFT, Color(0.78, 0.86, 0.94), false, 15],
			[str(int(p.get("structures_built", 0))), col_specs[3][1], HORIZONTAL_ALIGNMENT_RIGHT, Color(0.92, 0.96, 1.0), false, 17],
			["%d E" % int(p.get("energy_harvested", 0)), col_specs[4][1], HORIZONTAL_ALIGNMENT_RIGHT, Color(0.92, 0.96, 1.0), false, 17],
			["%d / %d" % [int(p.get("shots_fired", 0)), int(p.get("direct_hits", 0))], col_specs[5][1], HORIZONTAL_ALIGNMENT_RIGHT, Color(0.92, 0.96, 1.0), false, 17],
			[str(int(p.get("targets_wrecked", 0))), col_specs[6][1], HORIZONTAL_ALIGNMENT_RIGHT, Color(0.92, 0.96, 1.0), false, 17],
			["%d%%" % int(p.get("accuracy_pct", 0)), col_specs[7][1], HORIZONTAL_ALIGNMENT_RIGHT, Color(0.92, 0.96, 1.0), false, 17],
			[str(int(p.get("total_score", 0))), col_specs[8][1], HORIZONTAL_ALIGNMENT_RIGHT, Color(1.0, 0.86, 0.34) if is_victor else Color(0.96, 0.98, 1.0), false, 18],
		]
		for v in vals:
			var vl := Label.new()
			vl.text = String(v[0])
			vl.custom_minimum_size = Vector2(float(v[1]), 0)
			vl.horizontal_alignment = int(v[2])
			if bool(v[4]):
				vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			vl.add_theme_font_size_override("font_size", int(v[5]))
			var f_use: Font = _font_display if (int(v[5]) >= 18 and _font_display != null) else (_font_bold if _font_bold != null else _font_semi)
			if f_use != null:
				vl.add_theme_font_override("font", f_use)
			vl.add_theme_color_override("font_color", v[3])
			hb.add_child(vl)

		_summary_cards_hbox.add_child(row_panel)


func _draw_armor_bars() -> void:
	# 1:1 port of UI4K::drawArmorBar — floating HP pips + EMP / VIRUS tags above every visible unit
	var font_use: Font = _font_bold if _font_bold != null else ThemeDB.fallback_font
	for b in _armor_bars:
		var max_hp: int = int(b.get("max_hp", 0))
		if max_hp <= 0:
			continue
		var hp: int = int(b.get("hp", 0))
		var center: Vector2 = b.get("screen_pos", Vector2.ZERO)
		var fcol: Color = b.get("color", Color(0.36, 0.90, 1.0))
		var sel: bool = bool(b.get("selected", false))
		var emp_t: int = int(b.get("emp_turns", 0))
		var vir_t: int = int(b.get("virus_turns", 0))

		var pips: int = clampi(max_hp, 1, 8)
		var pip_w: float = 8.0 if pips > 4 else 9.5
		var gap: float = 2.5
		var bar_w: float = float(pips) * pip_w + float(pips - 1) * gap + 8.0
		var bar_h: float = 13.0
		var frame := Rect2(center.x - bar_w * 0.5, center.y - bar_h * 0.5, bar_w, bar_h)

		var brd_col: Color = Color(fcol.r * 0.55 + 0.24, fcol.g * 0.55 + 0.24, fcol.b * 0.55 + 0.24, 0.88) if sel else Color(fcol.r * 0.35 + 0.14, fcol.g * 0.35 + 0.14, fcol.b * 0.35 + 0.14, 0.72)
		_armor_bars_canvas.draw_rect(frame, Color(0.02, 0.03, 0.06, 0.94), true)
		_armor_bars_canvas.draw_rect(frame, brd_col, false, 1.8 if sel else 1.1)

		var team_id: int = int(b.get("team", 0))
		GameConstants.draw_team_shape(_armor_bars_canvas, Vector2(frame.position.x - 9.5, center.y), 6.2, team_id, fcol, Color(0.04, 0.06, 0.10, 0.95))

		var lit_col := Color.from_hsv(fcol.h, clampf(maxf(fcol.s, 0.75) * 1.15, 0.0, 1.0), clampf(fcol.v * 0.58, 0.18, 0.48), 0.96)
		for i in range(pips):
			var pr := Rect2(frame.position.x + 4.0 + float(i) * (pip_w + gap), frame.position.y + 3.0, pip_w, 7.0)
			_armor_bars_canvas.draw_rect(pr, lit_col if i < hp else Color(0.12, 0.14, 0.18, 0.92), true)

		if emp_t > 0:
			_armor_bars_canvas.draw_string(font_use, Vector2(center.x - 14.0, frame.position.y - 4.0), "EMP", HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color(0.32, 0.92, 1.0))
		elif vir_t > 0:
			_armor_bars_canvas.draw_string(font_use, Vector2(center.x - 20.0, frame.position.y - 4.0), "VIRUS", HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color(0.98, 0.34, 0.90))


func _draw_energy_ticks() -> void:
	var w: float = _energy_ticks.size.x
	var h: float = _energy_ticks.size.y
	for mark in range(5, 35, 5):
		var mx: float = w * (float(mark) / 35.0)
		_energy_ticks.draw_line(Vector2(mx, 1.0), Vector2(mx, h - 1.0), Color(0.02, 0.04, 0.08, 0.65), 1.0)


func _draw_power_ticks() -> void:
	var w: float = _power_ticks.size.x
	var h: float = _power_ticks.size.y
	for q in range(1, 4):
		var tx: float = w * (0.25 * float(q))
		_power_ticks.draw_line(Vector2(tx, 2.0), Vector2(tx, h - 2.0), Color(0.02, 0.04, 0.07, 0.75), 1.2)


func _get_unit_icon_texture(utype: int) -> Texture2D:
	if _unit_icon_cache.has(utype):
		return _unit_icon_cache[utype] as Texture2D
	var path := "res://assets/icons/units/unit_%d.png" % utype
	var tex: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_unit_icon_cache[utype] = tex
	return tex


func _draw_wind_compass() -> void:
	var c: Vector2 = _wind_compass.size * 0.5
	var r: float = minf(c.x, c.y) - 2.0
	_wind_compass.draw_circle(c, r, Color(0.06, 0.10, 0.18, 0.95))
	_wind_compass.draw_arc(c, r, 0.0, TAU, 32, Color(0.36, 0.78, 1.0, 0.88), 1.5, true)
	_wind_compass.draw_line(c + Vector2(0, -r), c + Vector2(0, -r + 5.0), Color(0.82, 0.94, 1.0, 0.9), 1.5)
	var wind: Vector2 = _last_state.get("solar_wind", Vector2.ZERO)
	if wind.length() > 0.15:
		var wn: Vector2 = wind.normalized()
		var tip: Vector2 = c + wn * (r * 0.72)
		_wind_compass.draw_line(c - wn * (r * 0.32), tip, Color(1.0, 0.78, 0.28, 1.0), 2.4, true)
		_wind_compass.draw_circle(tip, 2.8, Color(1.0, 0.88, 0.40, 1.0))


func _draw_unit_icon(canvas: Control, utype: int, accent: Color) -> void:
	var c: Vector2 = canvas.size * 0.5
	var s: float = minf(canvas.size.x, canvas.size.y) * 0.38
	var st := Color(0.82, 0.88, 0.95, 1.0)
	var glow := Color(1.0, 0.86, 0.35, 1.0)
	match utype:
		1:
			canvas.draw_line(c + Vector2(-s * 0.6, s * 0.6), c + Vector2(s * 0.6, -s * 0.6), st, 4.2, true)
			canvas.draw_circle(c + Vector2(s * 0.55, -s * 0.55), s * 0.26, glow)
		2:
			canvas.draw_line(c + Vector2(-s * 0.55, 0), c + Vector2(s * 0.55, 0), Color(0.32, 0.98, 0.58), 4.0, true)
			canvas.draw_line(c + Vector2(0, -s * 0.55), c + Vector2(0, s * 0.55), Color(0.32, 0.98, 0.58), 4.0, true)
			canvas.draw_arc(c, s * 0.85, 0.0, TAU, 20, st, 1.6, true)
		3:
			canvas.draw_line(c + Vector2(-s * 0.7, s * 0.8), c + Vector2(0, -s * 0.6), st, 2.4, true)
			canvas.draw_line(c + Vector2(s * 0.7, s * 0.8), c + Vector2(0, -s * 0.6), st, 2.4, true)
			canvas.draw_circle(c + Vector2(0, -s * 0.65), s * 0.32, accent)
		4:
			canvas.draw_line(c + Vector2(0, -s * 0.95), c + Vector2(0, s * 0.85), st, 3.4, true)
			canvas.draw_line(c + Vector2(-s * 0.45, s * 0.85), c + Vector2(s * 0.45, s * 0.85), accent, 2.4, true)
			canvas.draw_circle(c + Vector2(0, -s * 0.2), s * 0.24, glow)
		5:
			canvas.draw_arc(c, s * 0.78, 0.0, TAU, 20, Color(0.35, 0.95, 0.75), 2.0, true)
			canvas.draw_line(c + Vector2(0, s * 0.5), c + Vector2(0, -s * 0.55), glow, 2.8, true)
			canvas.draw_line(c + Vector2(-s * 0.35, -s * 0.2), c + Vector2(0, -s * 0.55), glow, 2.4, true)
			canvas.draw_line(c + Vector2(s * 0.35, -s * 0.2), c + Vector2(0, -s * 0.55), glow, 2.4, true)
		6:
			canvas.draw_circle(c, s * 0.44, Color(0.90, 0.35, 0.25))
			canvas.draw_line(c + Vector2(-s * 0.8, 0), c + Vector2(s * 0.8, 0), st, 2.0, true)
			canvas.draw_line(c + Vector2(0, -s * 0.8), c + Vector2(0, s * 0.8), st, 2.0, true)
		7:
			canvas.draw_circle(c + Vector2(0, -s * 0.48), s * 0.24, glow)
			canvas.draw_circle(c + Vector2(-s * 0.45, s * 0.25), s * 0.24, accent)
			canvas.draw_circle(c + Vector2(s * 0.45, s * 0.25), s * 0.24, accent)
			canvas.draw_circle(c + Vector2(0, s * 0.55), s * 0.24, glow)
		8:
			canvas.draw_circle(c + Vector2(0, s * 0.25), s * 0.50, st)
			canvas.draw_line(c + Vector2(-s * 0.25, s * 0.1), c + Vector2(s * 0.55, -s * 0.65), accent, 2.6, true)
			canvas.draw_line(c + Vector2(s * 0.05, s * 0.3), c + Vector2(s * 0.80, -s * 0.40), accent, 2.6, true)
		9:
			canvas.draw_line(c + Vector2(-s * 0.48, s * 0.85), c + Vector2(0, -s * 0.8), st, 2.4, true)
			canvas.draw_line(c + Vector2(s * 0.48, s * 0.85), c + Vector2(0, -s * 0.8), st, 2.4, true)
			canvas.draw_arc(c + Vector2(0, -s * 0.72), s * 0.36, 0.0, TAU, 16, glow, 2.0, true)
		10:
			var bolt := PackedVector2Array([
				c + Vector2(s * 0.2, -s * 0.85), c + Vector2(-s * 0.25, s * 0.05),
				c + Vector2(s * 0.22, s * 0.05), c + Vector2(-s * 0.2, s * 0.85),
			])
			canvas.draw_polyline(bolt, Color(0.35, 0.92, 1.0), 2.8, true)
			canvas.draw_arc(c, s * 0.88, 0.0, TAU, 20, Color(0.35, 0.92, 1.0, 0.65), 1.5, true)
		11:
			canvas.draw_line(c + Vector2(-s * 0.6, -s * 0.7), c + Vector2(s * 0.6, s * 0.5), st, 3.0, true)
			canvas.draw_arc(c + Vector2(s * 0.25, -s * 0.25), s * 0.48, 0.0, TAU, 20, accent, 1.6, true)
			canvas.draw_arc(c + Vector2(s * 0.25, -s * 0.25), s * 0.82, 0.0, TAU, 20, Color(accent.r, accent.g, accent.b, 0.55), 1.3, true)
		12:
			canvas.draw_circle(c, s * 0.42, accent)
			for k in [-1, 0, 1]:
				canvas.draw_line(c + Vector2(-s * 0.3, k * s * 0.35), c + Vector2(-s * 0.85, k * s * 0.55), st, 2.0, true)
				canvas.draw_line(c + Vector2(s * 0.3, k * s * 0.35), c + Vector2(s * 0.85, k * s * 0.55), st, 2.0, true)
		13:
			canvas.draw_line(c + Vector2(-s * 0.72, s * 0.72), c + Vector2(s * 0.72, -s * 0.72), Color(1.0, 0.42, 0.16), 4.6, true)
			canvas.draw_circle(c + Vector2(s * 0.66, -s * 0.66), s * 0.26, glow)
			canvas.draw_arc(c, s * 0.92, 0.0, TAU, 20, Color(1.0, 0.72, 0.22, 0.75), 1.6, true)
		14:
			canvas.draw_line(c + Vector2(-s * 0.7, -s * 0.7), c + Vector2(s * 0.7, s * 0.7), Color(0.96, 0.28, 0.86), 3.0, true)
			canvas.draw_line(c + Vector2(s * 0.7, -s * 0.7), c + Vector2(-s * 0.7, s * 0.7), glow, 3.0, true)
			canvas.draw_circle(c, s * 0.28, Color(0.96, 0.28, 0.86))
		15:
			canvas.draw_rect(Rect2(c + Vector2(-s * 0.7, -s * 0.2), Vector2(s * 0.55, s * 1.0)), accent, true)
			canvas.draw_rect(Rect2(c + Vector2(s * 0.15, -s * 0.2), Vector2(s * 0.55, s * 1.0)), accent, true)
			canvas.draw_line(c + Vector2(0, -s * 0.85), c + Vector2(0, s * 0.85), glow, 2.6, true)
		16:
			canvas.draw_arc(c, s * 0.85, 0.0, TAU, 24, Color(0.30, 0.90, 1.0), 2.4, true)
			canvas.draw_circle(c, s * 0.42, accent)
		17:
			canvas.draw_circle(c + Vector2(-s * 0.22, s * 0.28), s * 0.46, st)
			canvas.draw_line(c + Vector2(-s * 0.1, s * 0.15), c + Vector2(s * 0.82, -s * 0.75), Color(1.0, 0.48, 0.20), 4.8, true)
		18:
			canvas.draw_circle(c, s * 0.72, accent)
			canvas.draw_arc(c, s * 1.02, 0.0, TAU, 24, st, 1.8, true)
			canvas.draw_circle(c, s * 0.28, glow)
		19:
			canvas.draw_circle(c, s * 0.42, Color(1.0, 0.94, 0.55))
			canvas.draw_line(c + Vector2(-s * 0.85, 0), c + Vector2(s * 0.85, 0), glow, 2.2, true)
			canvas.draw_line(c + Vector2(0, -s * 0.85), c + Vector2(0, s * 0.85), glow, 2.2, true)
			canvas.draw_arc(c, s * 0.82, 0.0, TAU, 20, Color(1.0, 0.88, 0.42, 0.75), 1.4, true)
		20:
			canvas.draw_rect(Rect2(c + Vector2(-s * 0.45, -s * 0.65), Vector2(s * 0.90, s * 0.62)), st, true)
			canvas.draw_line(c + Vector2(0, -s * 0.05), c + Vector2(0, s * 0.62), accent, 4.0, true)
			canvas.draw_line(c + Vector2(-s * 0.78, s * 0.72), c + Vector2(s * 0.78, s * 0.72), glow, 2.6, true)
		21:
			canvas.draw_line(c + Vector2(0, -s * 0.72), c + Vector2(0, s * 0.82), st, 3.0, true)
			canvas.draw_line(c + Vector2(-s * 0.55, -s * 0.18), c + Vector2(s * 0.55, -s * 0.18), accent, 2.4, true)
			canvas.draw_line(c + Vector2(-s * 0.42, s * 0.24), c + Vector2(s * 0.42, s * 0.24), accent, 2.4, true)
			canvas.draw_circle(c + Vector2(0, -s * 0.72), s * 0.30, glow)
		23:
			canvas.draw_arc(c, s * 0.82, 0.0, TAU, 20, Color(0.30, 0.96, 0.60), 1.8, true)
			canvas.draw_line(c + Vector2(-s * 0.42, s * 0.12), c + Vector2(s * 0.42, s * 0.12), Color(0.30, 0.96, 0.60), 3.2, true)
			canvas.draw_line(c + Vector2(0, -s * 0.30), c + Vector2(0, s * 0.54), Color(0.30, 0.96, 0.60), 3.2, true)
			canvas.draw_circle(c + Vector2(0, -s * 0.66), s * 0.20, glow)
		24:
			canvas.draw_line(c + Vector2(0, -s * 0.85), c + Vector2(0, s * 0.72), Color(1.0, 0.34, 0.18), 4.8, true)
			canvas.draw_line(c + Vector2(-s * 0.48, s * 0.22), c + Vector2(0, s * 0.88), glow, 2.8, true)
			canvas.draw_line(c + Vector2(s * 0.48, s * 0.22), c + Vector2(0, s * 0.88), glow, 2.8, true)
		25:
			canvas.draw_circle(c, s * 0.36, Color(0.88, 0.26, 0.96))
			canvas.draw_line(c + Vector2(0, -s * 0.36), c + Vector2(0, -s * 0.90), st, 2.4, true)
			canvas.draw_line(c + Vector2(-s * 0.32, s * 0.24), c + Vector2(-s * 0.78, s * 0.72), st, 2.4, true)
			canvas.draw_line(c + Vector2(s * 0.32, s * 0.24), c + Vector2(s * 0.78, s * 0.72), st, 2.4, true)
		26:
			canvas.draw_circle(c + Vector2(0, s * 0.42), s * 0.52, accent)
			canvas.draw_line(c + Vector2(-s * 0.12, s * 0.30), c + Vector2(s * 0.36, -s * 0.82), Color(1.0, 0.62, 0.20), 5.2, true)
			canvas.draw_circle(c + Vector2(s * 0.38, -s * 0.86), s * 0.22, glow)
		_:
			canvas.draw_circle(c, s * 0.58, accent)
