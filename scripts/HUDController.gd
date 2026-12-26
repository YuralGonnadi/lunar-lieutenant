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
signal redeem_capacitor_requested(entity_id: int)
signal hotseat_handoff_confirmed()

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"
const ICON_RECOLOR_SHADER_PATH := "res://shaders/ui_icon_recolor.gdshader"
const COLLECTOR_GEO_ICON_PATH := "res://assets/icons/units/unit_collector_geo.png"
const HUB_FACTION_ICON_PATHS: Array[String] = [
	"res://assets/icons/units/unit_18_ironworks.png",
	"res://assets/icons/units/unit_18.png",
	"res://assets/icons/units/unit_18.png",
	"res://assets/icons/units/unit_18.png",
]

# Preferred display order across dynamic 1E..10E tiers: Weapons grouped cleanly first, then Utility/Buildings
# (dynamic cost discovery 1..10 from LLSimBridge.get_unit_defs(); 5E gated by enable_5e_units, 10E/Link gated by enable_redundancy_hub)
const PREFERRED_UNIT_ORDER := [
	# 1E Tier (9 + 1E Connection Line when Redundancy Hub selected): Weapons then Utility/Buildings
	1, 7, 19, 20, 2, 3, 8, 9, 21, 28,
	# 3E Tier (7, incl. Mine=6 at 3E): Weapons (Missile, Spike, EMP, Mine) then Utility/Buildings (Reclaim, Balloon, Drone Bay)
	13, 4, 10, 6, 5, 11, 23,
	# 5E Tier (Playtest, gated by enable_5e_units): Leech (weapon), Capacitor (infra)
	25, 22,
	# 7E Tier (8): Weapons (Tsar, Virus, Crawler) then Buildings (Hub, Collector, Offense, Mortar, Shield)
	24, 14, 12, 18, 15, 17, 26, 16,
	# 10E Tier (gated by enable_redundancy_hub): Redundancy Hub
	27,
]

const MIN_TIER_COST := 1
const MAX_TIER_COST := 10
const PAYLOAD_TILE_SIZE := Vector2(97, 94)
const PAYLOAD_ICON_SIZE := Vector2(64, 54)
const PAYLOAD_TILE_SIZE_RAIL := Vector2(97, 102)
const PAYLOAD_ICON_SIZE_RAIL := Vector2(70, 58)

const LIVERY_COLORS := GameConstants.LIVERIES

const FACTION_CODES := ["IRONWORKS", "BIOSPHERE", "AETHERIUM", "RUSTBELT"]

var _unit_defs_by_type: Dictionary = {}
var _available_tiers: Array[int] = [1, 3, 7]
var _active_tier: int = 0
var _active_tier_cost: int = 1
var _tier_tab_buttons: Dictionary = {}
var _tier_tabs_signature: String = ""
var _suppress_tier_sync: bool = false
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
var _preview_frame_sb: StyleBoxFlat = null
var _tele_box_sb: StyleBoxFlat = null
var _energy_bg_sb: StyleBoxFlat = null
var _power_bg_sb: StyleBoxFlat = null
var _armed_panel_sb: StyleBoxFlat = null
var _icon_recolor_mat: ShaderMaterial = null
var _local_color_id: int = -1
var _local_faction_id: int = 0
var _local_primary: Color = Color(0.08, 0.20, 0.48)
var _local_accent: Color = Color(0.36, 0.80, 1.0)
var _hud_layout_mode: int = -1
var _weather_badge_sb: StyleBoxFlat = null
var _weather_banner_sb: StyleBoxFlat = null
var _last_weather_sig: String = ""
var _weather_banner_timer: float = 0.0
var _weather_banner_tween: Tween = null
var _redeem_cap_btn: Button = null
var _redeemable_cap_id: int = -1
var _handoff_overlay: PanelContainer = null
var _handoff_title_lbl: Label = null
var _handoff_sub_lbl: Label = null
var _handoff_btn: Button = null
var _handoff_panel_sb: StyleBoxFlat = null
var _launch_sb_cache: Dictionary = {}
var _launch_sb_state: String = ""

# Per-widget dirty-check caches to eliminate redundant Label/StyleBox/CanvasItem churn on idle frames
var _hud_last_round: int = -1
var _hud_last_treaty_vis: int = -1
var _hud_last_treaty_rem: int = -1
var _hud_last_cur_turn: int = -1
var _hud_last_cur_name: String = ""
var _hud_last_cur_ccid: int = -1
var _hud_last_clock_vis: int = -1
var _hud_last_clock_sec: int = -1
var _hud_last_clock_urgent: int = -1
var _hud_last_wind: Vector2 = Vector2(-9999.0, -9999.0)
var _hud_last_local_turn: int = -1
var _hud_last_hub_title_key: String = ""
var _hud_last_hub_hp_key: String = ""
var _hud_last_hub_nav_dis: int = -1
var _hud_last_hub_border_key: int = -1
var _hud_last_preview_key: String = ""
var _hud_last_tele_key: String = ""
var _hud_last_energy: int = -1
var _hud_last_energy_cid: int = -1
var _replay_spectator_mode: bool = false
var _hud_last_income: int = -1
var _hud_last_launch_mode: int = -1
var _hud_last_cap_vis: int = -1
var _hud_last_cap_e: int = -1
var _hud_last_rematch_locked: int = -1
var _hud_last_pills_ver: int = -2
var _hud_last_launch_panel_key: String = ""
var _hud_last_deck_key: Array = []

@onready var _armor_bars_canvas: Control = %ArmorBarsCanvas
@onready var _top_bar_panel: PanelContainer = %TopBarPanel
@onready var _menu_btn: Button = %MenuButton
@onready var _next_hub_top_btn: Button = %NextHubTopBtn
@onready var _gen_label: Label = %GenLabel
@onready var _treaty_badge: PanelContainer = %TreatyBadge
@onready var _treaty_label: Label = %TreatyLabel
@onready var _weather_badge: PanelContainer = %WeatherBadge
@onready var _weather_badge_label: Label = %WeatherBadgeLabel
@onready var _turn_order_hbox: HBoxContainer = %TurnOrderHBox
@onready var _turn_banner_label: Label = %TurnBannerLabel
@onready var _clock_label: Label = %ClockLabel
@onready var _gfx_btn: Button = %InGameGfxButton

@onready var _console_panel: PanelContainer = %RightConsolePanel
@onready var _console_vbox: VBoxContainer = %ConsoleVBox
@onready var _wind_compass: Control = %WindCompass
@onready var _wind_label: Label = %WindLabel
@onready var _zoom_out_btn: Button = %ZoomOutBtn
@onready var _zoom_in_btn: Button = %ZoomInBtn
@onready var _end_turn_btn: Button = %EndTurnBtn
@onready var _rail_div_1: Control = %RailDiv1
@onready var _sector_radar: SectorRadar = %SectorRadar
@onready var _home_btn: Button = %HomeBtn
@onready var _rail_div_2: Control = %RailDiv2
@onready var _rail_div_3: Control = %RailDiv3
@onready var _rail_div_4: Control = %RailDiv4

@onready var _hub_prev_btn: Button = %HubPrevBtn
@onready var _hub_info_panel: PanelContainer = %HubInfoPanel
@onready var _hub_title_label: Label = %HubTitleLabel
@onready var _hub_hp_label: Label = %HubHpLabel
@onready var _hub_next_btn: Button = %HubNextBtn

@onready var _preview_frame: PanelContainer = %PreviewFrame
@onready var _hud_preview_3d: UnitPreview3D = %HudPreview3D
@onready var _tele_box: PanelContainer = %TeleBox
@onready var _tele_hdr_label: Label = %TeleHdrLabel
@onready var _tele_stat_label: Label = %TeleStatLabel
@onready var _hub_role_label: Label = %HubRoleLabel

@onready var _energy_label: Label = %EnergyLabel
@onready var _income_label: Label = %IncomeLabel
@onready var _energy_bar_bg: Panel = %EnergyBarBg
@onready var _energy_bar_fill: ColorRect = %EnergyBarFill
@onready var _energy_ticks: Control = %EnergyTicks

@onready var _select_mode_box: VBoxContainer = %SelectModeBox
@onready var _tier_tabs_grid: GridContainer = %TierTabsGrid
@onready var _payload_scroll: ScrollContainer = %PayloadScroll
@onready var _payload_grid: GridContainer = %PayloadGrid

@onready var _launch_mode_box: VBoxContainer = %LaunchModeBox
@onready var _armed_panel: PanelContainer = %ArmedPanel
@onready var _armed_title_label: Label = %ArmedTitleLabel
@onready var _aim_heading_label: Label = %AimHeadingLabel
@onready var _rot_fl_btn: Button = %RotFastLeftBtn
@onready var _rot_l_btn: Button = %RotLeftBtn
@onready var _rot_r_btn: Button = %RotRightBtn
@onready var _rot_fr_btn: Button = %RotFastRightBtn
@onready var _power_pct_label: Label = %PowerPctLabel
@onready var _power_bar_bg: Panel = %PowerBarBg
@onready var _power_bar_fill: ColorRect = %PowerBarFill
@onready var _power_ticks: Control = %PowerTicks
@onready var _crossing_warn_label: Label = %CrossingWarnLabel
@onready var _hold_launch_btn: Button = %HoldLaunchBtn
@onready var _launch_charge_fill: ColorRect = %LaunchChargeFill
@onready var _cancel_launch_btn: Button = %CancelLaunchBtn

@onready var _weather_banner: PanelContainer = %WeatherBanner
@onready var _weather_banner_title: Label = %WeatherBannerTitle
@onready var _weather_banner_sub: Label = %WeatherBannerSub
@onready var _toast_panel: PanelContainer = %ToastPanel
@onready var _toast_label: Label = %ToastLabel
@onready var _pause_overlay: PanelContainer = %PauseOverlay
@onready var _resume_btn: Button = %ResumeBtn
@onready var _pause_hud_layout_btn: Button = %PauseHudLayoutBtn
@onready var _pause_voice_mode_btn: Button = %PauseVoiceModeBtn
@onready var _pause_health_bars_btn: Button = %PauseHealthBarsBtn
@onready var _pause_rebind_health_btn: Button = %PauseRebindHealthBtn
@onready var _pause_rematch_btn: Button = %PauseRematchBtn
var _pause_rebinding_health_key: bool = false
@onready var _pause_menu_btn: Button = %PauseMenuBtn
@onready var _summary_overlay: Control = %SummaryOverlay
@onready var _summary_header: Label = %SummaryHeaderLabel
@onready var _summary_meta: Label = %SummaryMetaLabel
@onready var _summary_cards_hbox: GridContainer = %SummaryCardsHBox
@onready var _summary_rematch_btn: Button = %SummaryRematchBtn
@onready var _summary_menu_btn: Button = %SummaryMenuBtn


func _ready() -> void:
	GameSession.load_settings()
	_load_prototype_fonts()
	_load_fallback_unit_defs()
	_ultra_sdfgi = GameSession.ultra_sdfgi
	set_graphics_quality_display(_ultra_sdfgi)

	_top_bar_sb = UIThemeFX.make_chamfer_panel(Color(0.08, 0.11, 0.20, 0.92), Color(0.68, 0.80, 0.96, 0.96), 8, 12.0, 6.0)
	_top_bar_panel.add_theme_stylebox_override("panel", _top_bar_sb)
	_weather_badge_sb = UIThemeFX.make_recessed_well(Color(0.08, 0.06, 0.14, 0.94), Color(1.0, 0.80, 0.24, 0.95), 5, 8.0, 3.0)
	_weather_badge.add_theme_stylebox_override("panel", _weather_badge_sb)
	_weather_banner_sb = UIThemeFX.make_chamfer_panel(Color(0.04, 0.055, 0.10, 0.95), Color(1.0, 0.80, 0.24, 0.98), 10, 20.0, 10.0)
	_weather_banner.add_theme_stylebox_override("panel", _weather_banner_sb)
	_weather_badge.visible = false
	_weather_banner.visible = false

	if ResourceLoader.exists(ICON_RECOLOR_SHADER_PATH):
		var sh := load(ICON_RECOLOR_SHADER_PATH) as Shader
		if sh != null:
			_icon_recolor_mat = ShaderMaterial.new()
			_icon_recolor_mat.shader = sh

	_menu_btn.pressed.connect(_toggle_pause)
	_next_hub_top_btn.pressed.connect(func(): cycle_hub_requested.emit(1))
	_gfx_btn.pressed.connect(_on_gfx_toggle_pressed)
	_zoom_out_btn.pressed.connect(func(): zoom_requested.emit(5.0))
	_zoom_in_btn.pressed.connect(func(): zoom_requested.emit(-5.0))
	_end_turn_btn.pressed.connect(func(): end_turn_requested.emit())
	_home_btn.pressed.connect(func(): home_camera_requested.emit())
	_hub_prev_btn.pressed.connect(func(): cycle_hub_requested.emit(-1))
	_hub_next_btn.pressed.connect(func(): cycle_hub_requested.emit(1))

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
	_pause_hud_layout_btn.pressed.connect(_on_pause_hud_layout_pressed)
	_pause_voice_mode_btn.pressed.connect(_on_pause_voice_mode_pressed)
	_pause_health_bars_btn.pressed.connect(_on_pause_health_bars_pressed)
	_pause_rebind_health_btn.pressed.connect(_on_pause_rebind_health_pressed)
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
	for rdiv in [_rail_div_1, _rail_div_2, _rail_div_3, _rail_div_4]:
		if rdiv != null:
			var d_ctrl: Control = rdiv
			d_ctrl.draw.connect(func(): _draw_rail_divider(d_ctrl))

	_toast_panel.visible = false
	_pause_overlay.visible = false
	_summary_overlay.visible = false
	_launch_mode_box.visible = false
	_select_mode_box.visible = true

	_apply_fonts_recursive(self)
	UIThemeFX.apply_to(self, Color(0.68, 0.80, 0.96, 0.96))
	UIThemeFX.apply_candy_pill_button(_menu_btn, Color(0.32, 0.42, 0.60))
	UIThemeFX.apply_candy_pill_button(_gfx_btn, Color(0.32, 0.42, 0.60))
	UIThemeFX.apply_candy_pill_button(_end_turn_btn, Color(0.86, 0.40, 0.14))
	UIThemeFX.apply_candy_pill_button(_hub_prev_btn, Color(0.32, 0.44, 0.64))
	UIThemeFX.apply_candy_pill_button(_hub_next_btn, Color(0.32, 0.44, 0.64))
	UIThemeFX.apply_candy_pill_button(_cancel_launch_btn, Color(0.82, 0.20, 0.24))
	UIThemeFX.apply_candy_pill_button(_pause_hud_layout_btn, Color(0.22, 0.62, 0.86))
	UIThemeFX.apply_candy_pill_button(_pause_voice_mode_btn, Color(0.54, 0.36, 0.84))
	UIThemeFX.apply_candy_pill_button(_pause_health_bars_btn, Color(0.18, 0.72, 0.56))
	UIThemeFX.apply_candy_pill_button(_pause_rebind_health_btn, Color(0.30, 0.48, 0.76))
	UIThemeFX.apply_candy_pill_button(_pause_rematch_btn, Color(0.30, 0.54, 0.82))
	UIThemeFX.apply_candy_pill_button(_pause_menu_btn, Color(0.82, 0.20, 0.24))
	UIThemeFX.apply_candy_pill_button(_summary_menu_btn, Color(0.32, 0.44, 0.64))

	var sbus := GameSession.get_settings_bus()
	if sbus != null and not sbus.settings_changed.is_connected(_on_global_settings_changed):
		sbus.settings_changed.connect(_on_global_settings_changed)
	_refresh_pause_option_labels()

	# Pre-seed HUD accent & active layout from GameSession so there is zero flash on frame 0
	var init_cid: int = 0
	var cfg_players: Variant = GameSession.match_config.get("players", [])
	if cfg_players is Array and not (cfg_players as Array).is_empty() and (cfg_players as Array)[0] is Dictionary:
		init_cid = posmod(int(((cfg_players as Array)[0] as Dictionary).get("color_id", 0)), LIVERY_COLORS.size())
	_apply_hud_layout_mode(GameSession.hud_layout_mode, true)
	_apply_local_player_theme(init_cid)
	_init_launch_button_styles()
	_build_capacitor_redeem_button()
	_build_hotseat_handoff_overlay()
	_rebuild_payload_grid(false, 1, 11, _local_accent)
	call_deferred("_recenter_dock_panel")


func _build_capacitor_redeem_button() -> void:
	if _select_mode_box == null or _redeem_cap_btn != null:
		return
	_redeem_cap_btn = Button.new()
	_redeem_cap_btn.name = "RedeemCapacitorBtn"
	_redeem_cap_btn.custom_minimum_size = Vector2(0, 34)
	_redeem_cap_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_redeem_cap_btn.focus_mode = Control.FOCUS_NONE
	_redeem_cap_btn.visible = false
	_redeem_cap_btn.text = "REDEEM CAPACITOR (+0E) [R]"
	_redeem_cap_btn.add_theme_font_size_override("font_size", 13)
	if _font_bold != null:
		_redeem_cap_btn.add_theme_font_override("font", _font_bold)
	UIThemeFX.apply_candy_pill_button(_redeem_cap_btn, Color(0.16, 0.72, 0.56))
	_redeem_cap_btn.pressed.connect(func():
		if _redeemable_cap_id >= 0:
			redeem_capacitor_requested.emit(_redeemable_cap_id)
	)
	_select_mode_box.add_child(_redeem_cap_btn)
	_select_mode_box.move_child(_redeem_cap_btn, 0)


func _build_hotseat_handoff_overlay() -> void:
	if _handoff_overlay != null:
		return
	_handoff_overlay = PanelContainer.new()
	_handoff_overlay.name = "HotseatHandoffOverlay"
	_handoff_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_handoff_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_handoff_overlay.visible = false
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.025, 0.035, 0.065, 1.0)
	_handoff_overlay.add_theme_stylebox_override("panel", bg_sb)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_handoff_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(540, 230)
	_handoff_panel_sb = UIThemeFX.make_chamfer_panel(Color(0.06, 0.09, 0.16, 0.98), Color(0.36, 0.80, 1.0, 0.96), 12, 28.0, 24.0)
	card.add_theme_stylebox_override("panel", _handoff_panel_sb)
	center.add_child(card)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 16)
	card.add_child(vb)

	_handoff_title_lbl = Label.new()
	_handoff_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_handoff_title_lbl.text = "HAND CONTROLS TO NEXT COMMANDER"
	_handoff_title_lbl.add_theme_font_size_override("font_size", 26)
	if _font_display != null:
		_handoff_title_lbl.add_theme_font_override("font", _font_display)
	vb.add_child(_handoff_title_lbl)

	_handoff_sub_lbl = Label.new()
	_handoff_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_handoff_sub_lbl.text = "FOG OF WAR PRIVACY SHIELD ACTIVE  //  CONFIRM WHEN READY"
	_handoff_sub_lbl.add_theme_font_size_override("font_size", 14)
	if _font_semi != null:
		_handoff_sub_lbl.add_theme_font_override("font", _font_semi)
	_handoff_sub_lbl.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))
	vb.add_child(_handoff_sub_lbl)

	_handoff_btn = Button.new()
	_handoff_btn.custom_minimum_size = Vector2(320, 52)
	_handoff_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_handoff_btn.focus_mode = Control.FOCUS_NONE
	_handoff_btn.text = "CONTINUE  [SPACE / CLICK]"
	_handoff_btn.add_theme_font_size_override("font_size", 18)
	if _font_display != null:
		_handoff_btn.add_theme_font_override("font", _font_display)
	UIThemeFX.apply_candy_pill_button(_handoff_btn, Color(0.18, 0.62, 0.88))
	_handoff_btn.pressed.connect(func():
		hide_hotseat_handoff()
		hotseat_handoff_confirmed.emit()
	)
	vb.add_child(_handoff_btn)

	add_child(_handoff_overlay)


func _make_launch_sb_pair(bg: Color, border: Color) -> Dictionary:
	var n_sb := StyleBoxFlat.new()
	n_sb.set_border_width_all(2)
	n_sb.set_corner_radius_all(10)
	n_sb.bg_color = bg
	n_sb.border_color = border
	var h_sb := n_sb.duplicate() as StyleBoxFlat
	h_sb.bg_color = bg.lightened(0.08)
	return {"normal": n_sb, "hover": h_sb}


func _init_launch_button_styles() -> void:
	_launch_sb_cache = {
		"blocked": _make_launch_sb_pair(Color(0.34, 0.08, 0.10, 0.96), Color(0.96, 0.28, 0.26, 0.98)),
		"waiting": _make_launch_sb_pair(Color(0.10, 0.14, 0.22, 0.92), Color(0.36, 0.52, 0.74, 0.85)),
		"charging": _make_launch_sb_pair(Color(0.34, 0.14, 0.05, 0.98), Color(1.0, 0.82, 0.22, 1.0)),
		"ready": _make_launch_sb_pair(_local_primary.lerp(Color(0.06, 0.08, 0.14), 0.18), _local_accent.lightened(0.16)),
	}
	_launch_sb_state = ""


func _input(event: InputEvent) -> void:
	if not _pause_rebinding_health_key:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode != KEY_ESCAPE:
				GameSession.set_hotkey("toggle_health_bars", ke.keycode)
			_pause_rebinding_health_key = false
			_refresh_pause_option_labels()
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _handoff_overlay != null and _handoff_overlay.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			var kc: int = (event as InputEventKey).keycode
			if kc == KEY_SPACE or kc == KEY_ENTER or kc == KEY_KP_ENTER:
				hide_hotseat_handoff()
				hotseat_handoff_confirmed.emit()
				get_viewport().set_input_as_handled()


func show_hotseat_handoff(player_name: String, player_color: Color) -> void:
	if _handoff_overlay == null:
		_build_hotseat_handoff_overlay()
	if _handoff_title_lbl != null:
		_handoff_title_lbl.text = "HAND CONTROLS TO %s" % player_name.to_upper()
		_handoff_title_lbl.add_theme_color_override("font_color", player_color.lightened(0.15))
	if _handoff_panel_sb != null:
		_handoff_panel_sb.border_color = player_color
	if _handoff_btn != null:
		UIThemeFX.apply_candy_pill_button(_handoff_btn, player_color)
	if _handoff_overlay != null:
		_handoff_overlay.visible = true


func hide_hotseat_handoff() -> void:
	if _handoff_overlay != null:
		_handoff_overlay.visible = false


func _exit_tree() -> void:
	var sbus := GameSession.get_settings_bus()
	if sbus != null and sbus.settings_changed.is_connected(_on_global_settings_changed):
		sbus.settings_changed.disconnect(_on_global_settings_changed)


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


func get_available_tiers() -> Array[int]:
	_available_tiers = _compute_available_tiers()
	return _available_tiers.duplicate()


func set_active_tier(tier: int) -> void:
	if _suppress_tier_sync:
		return
	_available_tiers = _compute_available_tiers()
	if _available_tiers.is_empty():
		return
	var clamped: int = clampi(tier, 0, _available_tiers.size() - 1)
	var next_cost: int = _available_tiers[clamped]
	if clamped != _active_tier or next_cost != _active_tier_cost:
		_active_tier = clamped
		_active_tier_cost = next_cost
		_deck_signature = ""
		if _payload_scroll != null:
			_payload_scroll.scroll_vertical = 0
		if is_inside_tree():
			_rebuild_payload_grid_from_last_state()


func set_active_tier_cost(cost: int) -> void:
	_available_tiers = _compute_available_tiers()
	var idx: int = _available_tiers.find(cost)
	if idx < 0:
		return
	_select_tier_cost(cost)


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
	if _weather_banner_timer > 0.0:
		_weather_banner_timer = maxf(0.0, _weather_banner_timer - delta)
		if _weather_banner_timer <= 0.0 and _weather_banner != null and _weather_banner.visible:
			if _weather_banner_tween != null and _weather_banner_tween.is_valid():
				_weather_banner_tween.kill()
			_weather_banner_tween = create_tween()
			_weather_banner_tween.tween_property(_weather_banner, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_weather_banner_tween.finished.connect(func():
				if _weather_banner != null:
					_weather_banner.visible = false
				_sync_banner_toast_stack()
			)
	if _toast_panel != null and _toast_panel.visible:
		_sync_banner_toast_stack()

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
		"redundancy_hub": 27, "connection_line": 28,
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


func set_replay_spectator_mode(enabled: bool) -> void:
	_replay_spectator_mode = enabled
	_hud_last_launch_mode = -1
	if _select_mode_box != null:
		_select_mode_box.visible = not enabled
	if _launch_mode_box != null:
		_launch_mode_box.visible = false
	if _end_turn_btn != null:
		_end_turn_btn.visible = not enabled
	if _summary_rematch_btn != null:
		_summary_rematch_btn.visible = not enabled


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
		var is_spike: bool = (utype == 4 or uid == "spike")
		var is_wpn: bool = true if is_spike else bool(d.get("is_weapon", d.get("isWeapon", false)))
		var cat_str: String = "ORDNANCE" if is_spike else String(d.get("category", "ORDNANCE" if is_wpn else "INFRA")).to_upper()
		var desc_str: String = String(d.get("description", ""))
		if is_spike:
			desc_str = "Blinding starburst orb (2x in-flight LoS): 3 DMG on hit + 2 DMG 1-hop chain, or 3 DMG to both ends on power-line hit."
		_unit_defs_by_type[utype] = {
			"type": utype,
			"id": uid,
			"name": String(d.get("name", uid)),
			"short_name": String(d.get("short_name", d.get("shortName", uid.to_upper()))),
			"category": cat_str,
			"cost": cost,
			"max_hp": int(d.get("max_hp", d.get("maxHp", 1))),
			"damage": int(d.get("damage", 0)),
			"launch_range": float(d.get("launch_range", d.get("launchRange", 0.0))),
			"blast_radius": float(d.get("blast_radius", d.get("blastRadius", 0.0))),
			"vision_radius": float(d.get("vision_radius", d.get("visionRadius", 0.0))),
			"weight": float(d.get("weight", 1.0)),
			"is_weapon": is_wpn,
			"is_launcher": false if is_spike else bool(d.get("is_launcher", d.get("isLauncher", false))),
			"requires_tether": false if is_spike else bool(d.get("requires_tether", d.get("requiresTether", false))),
			"can_build_structures": false if is_spike else bool(d.get("can_build_structures", d.get("canBuildStructures", false))),
			"buildable": bool(d.get("buildable", utype != 0)),
			"enabled": bool(d.get("enabled", true)),
			"description": desc_str,
		}
	_available_tiers = _compute_available_tiers()
	if _available_tiers.find(_active_tier_cost) < 0 and not _available_tiers.is_empty():
		_active_tier_cost = _available_tiers[0]
		_active_tier = 0
	_tier_tabs_signature = ""
	_deck_signature = ""
	if is_inside_tree():
		_rebuild_payload_grid_from_last_state()


func get_sector_radar() -> SectorRadar:
	return _sector_radar


func set_graphics_quality_display(ultra_sdfgi: bool) -> void:
	_ultra_sdfgi = ultra_sdfgi
	if _gfx_btn != null:
		_gfx_btn.text = "ULTRA" if _ultra_sdfgi else "HIGH"


func _sync_banner_toast_stack() -> void:
	if _toast_panel == null:
		return
	var toast_h: float = maxf(42.0, _toast_panel.get_combined_minimum_size().y)
	var top_y: float = 84.0
	if _weather_banner != null and _weather_banner.visible:
		var wb_h: float = maxf(68.0, maxf(_weather_banner.size.y, _weather_banner.get_combined_minimum_size().y))
		top_y = _weather_banner.offset_top + wb_h + 8.0
	_toast_panel.offset_top = top_y
	_toast_panel.offset_bottom = top_y + toast_h


func show_toast(message: String, duration: float = 2.4) -> void:
	if message.is_empty():
		return
	_toast_label.text = message
	_toast_panel.visible = true
	_toast_timer = duration
	_sync_banner_toast_stack()


func is_pointer_over_ui(screen_pos: Vector2) -> bool:
	if _handoff_overlay != null and _handoff_overlay.visible:
		return true
	if _pause_overlay.visible or _summary_overlay.visible:
		return true
	if _top_bar_panel.get_global_rect().has_point(screen_pos):
		return true
	if _console_panel.get_global_rect().has_point(screen_pos):
		return true
	return false


func set_radar_shared_textures(hf_tex: ImageTexture, liq_tex: ImageTexture) -> void:
	if _sector_radar != null and _sector_radar.has_method("set_shared_textures"):
		_sector_radar.set_shared_textures(hf_tex, liq_tex)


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
	terrain_dirty: bool = false,
	state_version: int = -1
) -> void:
	if _sector_radar != null:
		_sector_radar.update_radar_data(
			terrain_hf_img, liquid_img, entities, flare_zones, vents,
			players, viewer_id, world_size, biome_id, cam_focus_xz,
			cam_yaw_rad, cam_distance, fog_enabled, terrain_dirty, state_version
		)


func update_hud_state(state: Dictionary) -> void:
	_last_state = state
	if not is_node_ready():
		return

	# 0. Floating 3D Armor/HP Bars (only redraw when camera/entities/selection changed)
	var bars_dirty: bool = bool(state.get("armor_bars_dirty", true))
	if bars_dirty:
		_armor_bars = state.get("armor_bars", [])
		_armor_bars_canvas.queue_redraw()

	var players: Array = state.get("players", [])
	var cur_turn: int = int(state.get("current_turn_player", 0))
	var local_id: int = int(state.get("local_player_id", 0))
	var is_local_turn: bool = bool(state.get("is_local_turn", false))
	var round_num: int = int(state.get("round_number", 1))
	var phase: int = int(state.get("phase", 0))
	var state_ver: int = int(state.get("state_version", -1))

	# Dynamic team-color borders & full HUD theming matching chosen player livery
	var cur_ccid: int = 0
	var cur_accent := Color(0.36, 0.80, 1.0)
	var cur_name: String = "COMMANDER"
	if cur_turn >= 0 and cur_turn < players.size() and players[cur_turn] is Dictionary:
		var cp: Dictionary = players[cur_turn]
		cur_name = String(cp.get("name", "COMMANDER"))
		cur_ccid = posmod(int(cp.get("color_id", 0)), LIVERY_COLORS.size())
		cur_accent = LIVERY_COLORS[cur_ccid]["emissive"]
	var lcid: int = 0
	var local_fac_id: int = 0
	var local_energy: int = 0
	if local_id >= 0 and local_id < players.size() and players[local_id] is Dictionary:
		var lp: Dictionary = players[local_id]
		lcid = posmod(int(lp.get("color_id", 0)), LIVERY_COLORS.size())
		local_fac_id = int(lp.get("faction_id", 0))
		local_energy = int(lp.get("energy", 0))
	_local_faction_id = local_fac_id
	_apply_local_player_theme(lcid)
	var local_prim: Color = _local_primary
	var local_accent: Color = _local_accent

	# 1. Top Bar
	if cur_ccid != _hud_last_cur_ccid:
		_hud_last_cur_ccid = cur_ccid
		if _top_bar_sb != null:
			_top_bar_sb.border_color = cur_accent
		_turn_banner_label.add_theme_color_override("font_color", cur_accent)

	if round_num != _hud_last_round:
		_hud_last_round = round_num
		_gen_label.text = "GEN %d" % round_num

	var treaty_active: bool = bool(state.get("treaty_active", false))
	var treaty_rem: int = int(state.get("treaty_remaining", 0))
	var treaty_vis: bool = treaty_active and treaty_rem > 0
	var treaty_vis_i: int = 1 if treaty_vis else 0
	if treaty_vis_i != _hud_last_treaty_vis:
		_hud_last_treaty_vis = treaty_vis_i
		_treaty_badge.visible = treaty_vis
	if treaty_vis and treaty_rem != _hud_last_treaty_rem:
		_hud_last_treaty_rem = treaty_rem
		_treaty_label.text = "TREATY: %d GEN" % treaty_rem

	if state_ver < 0 or state_ver != _hud_last_pills_ver or cur_turn != _hud_last_cur_turn:
		_hud_last_pills_ver = state_ver
		_hud_last_cur_turn = cur_turn
		_refresh_turn_order_pills(state.get("generation_turn_order", []), players, cur_turn)

	if cur_name != _hud_last_cur_name:
		_hud_last_cur_name = cur_name
		_turn_banner_label.text = "%s'S TURN" % cur_name

	var turn_time_sec: int = int(state.get("turn_time_sec", 0))
	var turn_clock: float = float(state.get("turn_clock", 0.0))
	var clock_vis: bool = (turn_time_sec > 0)
	var clock_vis_i: int = 1 if clock_vis else 0
	if clock_vis_i != _hud_last_clock_vis:
		_hud_last_clock_vis = clock_vis_i
		_clock_label.visible = clock_vis
	if clock_vis:
		var clk_sec: int = maxi(0, int(ceil(turn_clock)))
		if clk_sec != _hud_last_clock_sec:
			_hud_last_clock_sec = clk_sec
			_clock_label.text = "%02ds" % clk_sec
		var clk_urg: int = 1 if turn_clock < 10.0 else 0
		if clk_urg != _hud_last_clock_urgent:
			_hud_last_clock_urgent = clk_urg
			_clock_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.30) if clk_urg == 1 else Color(0.92, 0.96, 1.0))

	var weather_var: Variant = state.get("weather", null)
	if weather_var is Dictionary and not (weather_var as Dictionary).is_empty():
		_refresh_weather_hud(weather_var)
	elif not _last_weather_sig.is_empty():
		_refresh_weather_hud({})

	# 2. Right Console Header — Clean Compact Wind Compass
	var wind: Vector2 = state.get("solar_wind", Vector2.ZERO)
	if wind.distance_squared_to(_hud_last_wind) > 1e-6:
		_hud_last_wind = wind
		_wind_label.text = "WIND %.1f" % wind.length()
		_wind_compass.queue_redraw()
	var local_turn_i: int = 1 if is_local_turn else 0
	if local_turn_i != _hud_last_local_turn:
		_hud_last_local_turn = local_turn_i
		_end_turn_btn.disabled = not is_local_turn

	# 3. Compact Inline Hub Switcher + Slim 72px Live 3D Preview & Telemetry Strip
	var sel_l: Dictionary = state.get("selected_launcher", {})
	var l_rank: int = maxi(1, int(state.get("launcher_rank", 1)))
	var l_total: int = maxi(1, int(state.get("launcher_total", 1)))
	var launch_mode: bool = bool(state.get("launch_mode", false))
	var sel_unit: int = int(state.get("selected_unit_type", 1))
	var l_type: int = int(sel_l.get("type", 0))
	var short_name: String = String(sel_l.get("short_name", "CORE HUB"))
	var full_name: String = String(sel_l.get("name", "Command Hub"))
	var hp: int = int(sel_l.get("hp", 5))
	var max_hp: int = int(sel_l.get("max_hp", 5))
	var can_build: bool = bool(sel_l.get("can_build_structures", true))
	var l_range: float = float(sel_l.get("launch_range", 26.0))

	var hub_title_key: String = "%s|%d|%d" % [short_name, l_rank, l_total]
	if hub_title_key != _hud_last_hub_title_key:
		_hud_last_hub_title_key = hub_title_key
		_hub_title_label.text = "%s (%d/%d)" % [short_name, l_rank, l_total]

	var hub_hp_key: String = "%d|%d|%d" % [hp, max_hp, _local_color_id]
	if hub_hp_key != _hud_last_hub_hp_key:
		_hud_last_hub_hp_key = hub_hp_key
		_hub_hp_label.text = "HP %d/%d" % [hp, max_hp]
		var hp_frac: float = float(hp) / float(maxi(1, max_hp))
		var hp_col: Color = local_accent.lightened(0.24) if hp_frac > 0.50 else (Color(1.0, 0.76, 0.24) if hp_frac > 0.25 else Color(1.0, 0.32, 0.28))
		_hub_hp_label.add_theme_color_override("font_color", hp_col)

	var hub_nav_dis: int = 1 if (launch_mode or l_total <= 1) else 0
	if hub_nav_dis != _hud_last_hub_nav_dis:
		_hud_last_hub_nav_dis = hub_nav_dis
		_hub_prev_btn.disabled = (hub_nav_dis == 1)
		_hub_next_btn.disabled = (hub_nav_dis == 1)

	var hub_border_key: int = (100 if launch_mode else 0) + _local_color_id
	if hub_border_key != _hud_last_hub_border_key:
		_hud_last_hub_border_key = hub_border_key
		if _hub_bar_sb != null:
			_hub_bar_sb.border_color = Color(1.0, 0.82, 0.28, 0.94) if launch_mode else local_accent.lerp(Color(0.55, 0.66, 0.82), 0.18)

	var show_idx: int = sel_unit if launch_mode else (_hover_unit_type if _hover_unit_type >= 1 else l_type)
	var prev_key: String = "%d|%d|%d" % [show_idx, local_fac_id, _local_color_id]
	if prev_key != _hud_last_preview_key:
		_hud_last_preview_key = prev_key
		if _hud_preview_3d != null:
			_hud_preview_3d.set_preview_unit(show_idx, local_fac_id, local_prim)

	var tele_key: String = "%d|%d|%d|%s|%d|%d|%d" % [1 if launch_mode else 0, show_idx, _hover_unit_type, full_name, int(round(l_range)), 1 if can_build else 0, _local_color_id]
	if tele_key != _hud_last_tele_key:
		_hud_last_tele_key = tele_key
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
			var tstat: String = "%dE" % int(show_def.get("cost", 1))
			if int(show_def.get("damage", 0)) > 0:
				tstat += "  |  DMG %d" % int(show_def.get("damage", 0))
			if not bool(show_def.get("is_weapon", false)) and int(show_def.get("max_hp", 1)) > 1:
				tstat += "  |  HP %d" % int(show_def.get("max_hp", 1))
			_tele_stat_label.text = tstat
			_tele_stat_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.34) if bool(show_def.get("is_weapon", false)) else local_accent.lightened(0.28))
			_hub_role_label.text = " "
		else:
			_tele_stat_label.text = "RANGE %du" % int(round(l_range))
			_tele_stat_label.add_theme_color_override("font_color", local_accent.lightened(0.28))
			_hub_role_label.text = "BUILD & WEAPONS HUB" if can_build else "WEAPONS ONLY LAUNCHER"
			_hub_role_label.add_theme_color_override("font_color", local_accent.lightened(0.20) if can_build else Color(1.0, 0.72, 0.30))

	# 4. Unlimited Energy Pool Meter (local player ONLY, dynamically themed to chosen color)
	var local_income: int = int(state.get("local_income", 7))
	if local_energy != _hud_last_energy or _local_color_id != _hud_last_energy_cid:
		_hud_last_energy = local_energy
		_hud_last_energy_cid = _local_color_id
		var over35: bool = (local_energy > 35)
		_energy_label.text = "ENERGY POOL: %d E" % local_energy
		_energy_label.add_theme_color_override("font_color", local_accent.lightened(0.36) if over35 else Color(1.0, 0.86, 0.34))
		_energy_bar_fill.anchor_right = clampf(float(local_energy) / 35.0, 0.0, 1.0)
		_energy_bar_fill.color = local_accent.lightened(0.26) if over35 else local_accent
		_income_label.add_theme_color_override("font_color", local_accent.lightened(0.24))
	if local_income != _hud_last_income:
		_hud_last_income = local_income
		_income_label.text = "+%dE/GEN" % local_income

	# 5. Select Mode vs Launch Mode + Capacitor Redeem & Online Rematch Gating
	var lm_i: int = 1 if launch_mode else 0
	if _replay_spectator_mode:
		_select_mode_box.visible = false
		_launch_mode_box.visible = false
	elif lm_i != _hud_last_launch_mode:
		_hud_last_launch_mode = lm_i
		_select_mode_box.visible = not launch_mode
		_launch_mode_box.visible = launch_mode

	var cap_id: int = int(state.get("redeemable_capacitor_id", -1))
	var cap_e: int = int(state.get("redeemable_capacitor_energy", 0))
	var show_cap: bool = is_local_turn and not launch_mode and phase == 0 and _is_5e_enabled() and cap_id >= 0 and cap_e > 0
	_redeemable_cap_id = cap_id if show_cap else -1
	if _redeem_cap_btn != null:
		var cap_vis_i: int = 1 if show_cap else 0
		if cap_vis_i != _hud_last_cap_vis:
			_hud_last_cap_vis = cap_vis_i
			_redeem_cap_btn.visible = show_cap
		if show_cap and cap_e != _hud_last_cap_e:
			_hud_last_cap_e = cap_e
			_redeem_cap_btn.text = "REDEEM CAPACITOR (+%dE) [R]" % cap_e

	var is_online: bool = bool(state.get("is_online", false))
	var is_host: bool = bool(state.get("is_host", true))
	var rematch_locked: int = 1 if (is_online and not is_host) else 0
	if _pause_rematch_btn != null and rematch_locked != _hud_last_rematch_locked:
		_hud_last_rematch_locked = rematch_locked
		_pause_rematch_btn.disabled = (rematch_locked == 1)
		_pause_rematch_btn.text = "HOST CONTROLS REMATCH" if rematch_locked == 1 else "REMATCH"

	if not launch_mode:
		var only_weapons: bool = not can_build
		var geo_i: int = 1 if GameSession.geothermal_vents else 0
		var e5_i: int = 1 if _is_5e_enabled() else 0
		var rh_i: int = 1 if _is_redundancy_hub_enabled() else 0
		var sel_l_type: int = int(sel_l.get("type", 0))
		var ow_i: int = 1 if only_weapons else 0
		if _deck_signature.is_empty() or _hud_last_deck_key.size() != 11 \
			or _hud_last_deck_key[0] != _hud_layout_mode \
			or _hud_last_deck_key[1] != _active_tier_cost \
			or _hud_last_deck_key[2] != ow_i \
			or _hud_last_deck_key[3] != sel_unit \
			or _hud_last_deck_key[4] != local_energy \
			or _hud_last_deck_key[5] != _local_color_id \
			or _hud_last_deck_key[6] != geo_i \
			or _hud_last_deck_key[7] != e5_i \
			or _hud_last_deck_key[8] != _local_faction_id \
			or _hud_last_deck_key[9] != rh_i \
			or _hud_last_deck_key[10] != sel_l_type:
			_hud_last_deck_key = [_hud_layout_mode, _active_tier_cost, ow_i, sel_unit, local_energy, _local_color_id, geo_i, e5_i, _local_faction_id, rh_i, sel_l_type]
			_deck_signature = "valid"
			_rebuild_payload_grid(only_weapons, sel_unit, local_energy, local_accent, sel_l_type)
	else:
		_refresh_launch_mode(state, sel_unit, is_local_turn)

	# 6. Game Over Summary Overlay
	if phase == 3 and not _summary_overlay.visible:
		_populate_summary_overlay(state)
		_summary_overlay.visible = true
	elif phase != 3 and _summary_overlay.visible:
		_summary_overlay.visible = false


func _apply_local_player_theme(color_id: int) -> void:
	var cid: int = posmod(color_id, LIVERY_COLORS.size())
	if cid == _local_color_id:
		return
	_local_color_id = cid
	var liv: Dictionary = LIVERY_COLORS[cid]
	_local_primary = liv["primary"]
	_local_accent = liv["emissive"]

	if _icon_recolor_mat != null:
		var livery_mid: Color = _local_primary.lerp(_local_accent, 0.62)
		_icon_recolor_mat.set_shader_parameter("u_livery_color", livery_mid)
		_icon_recolor_mat.set_shader_parameter("u_emissive_color", _local_accent)
		_icon_recolor_mat.set_shader_parameter("u_enabled", 1.0)

	_sync_console_panel_colors()
	if _aim_heading_label != null:
		_aim_heading_label.add_theme_color_override("font_color", _local_accent.lightened(0.24))
	if _income_label != null:
		_income_label.add_theme_color_override("font_color", _local_accent.lightened(0.24))

	var btn_col: Color = _local_primary.lerp(_local_accent, 0.72)
	UIThemeFX.apply_candy_pill_button(_next_hub_top_btn, btn_col)
	UIThemeFX.apply_candy_pill_button(_home_btn, btn_col)
	UIThemeFX.apply_candy_pill_button(_hold_launch_btn, btn_col)
	UIThemeFX.apply_candy_pill_button(_resume_btn, btn_col)
	UIThemeFX.apply_candy_pill_button(_summary_rematch_btn, btn_col)

	if _launch_sb_cache.has("ready"):
		var ready_pair: Dictionary = _launch_sb_cache["ready"]
		var r_bg: Color = _local_primary.lerp(Color(0.06, 0.08, 0.14), 0.18)
		var r_brd: Color = _local_accent.lightened(0.16)
		(ready_pair["normal"] as StyleBoxFlat).bg_color = r_bg
		(ready_pair["normal"] as StyleBoxFlat).border_color = r_brd
		(ready_pair["hover"] as StyleBoxFlat).bg_color = r_bg.lightened(0.08)
		(ready_pair["hover"] as StyleBoxFlat).border_color = r_brd
		_launch_sb_state = ""

	_deck_signature = ""
	for rdiv in [_rail_div_1, _rail_div_2, _rail_div_3, _rail_div_4]:
		if rdiv != null:
			rdiv.queue_redraw()
	if _wind_compass != null:
		_wind_compass.queue_redraw()


func _sync_console_panel_colors() -> void:
	var is_rail: bool = (_hud_layout_mode == GameSession.HUD_LAYOUT_FULL_RAIL)
	var sub_border: Color = _local_accent.lerp(Color(0.36, 0.44, 0.58), 0.34)
	if _console_sb != null:
		_console_sb.border_color = _local_accent
		if is_rail:
			_console_sb.bg_color = Color(0.032, 0.044, 0.082, 0.84).lerp(_local_primary.darkened(0.66), 0.24)
			_console_sb.shadow_color = Color(_local_accent.r * 0.4, _local_accent.g * 0.4, _local_accent.b * 0.4, 0.24)
		else:
			_console_sb.bg_color = Color(0.06, 0.08, 0.14, 0.94).lerp(_local_primary.darkened(0.56), 0.30)
	if _preview_frame_sb != null:
		_preview_frame_sb.border_color = Color(_local_accent.r, _local_accent.g, _local_accent.b, 0.62) if is_rail else sub_border
	if _tele_box_sb != null:
		_tele_box_sb.border_color = Color(_local_accent.r, _local_accent.g, _local_accent.b, 0.58) if is_rail else sub_border
	if _energy_bg_sb != null:
		_energy_bg_sb.border_color = Color(_local_accent.r, _local_accent.g, _local_accent.b, 0.52) if is_rail else sub_border
	if _power_bg_sb != null:
		_power_bg_sb.border_color = Color(_local_accent.r, _local_accent.g, _local_accent.b, 0.52) if is_rail else sub_border
	if _armed_panel_sb != null:
		_armed_panel_sb.border_color = _local_accent.lightened(0.18)


func _apply_hud_layout_mode(mode: int, force: bool = false) -> void:
	var clamped: int = clampi(mode, 0, GameSession.HUD_LAYOUT_NAMES.size() - 1)
	if not force and clamped == _hud_layout_mode:
		return
	_hud_layout_mode = clamped
	var is_rail: bool = (_hud_layout_mode == GameSession.HUD_LAYOUT_FULL_RAIL)

	for rdiv in [_rail_div_1, _rail_div_2, _rail_div_3, _rail_div_4]:
		if rdiv != null:
			rdiv.visible = is_rail
			rdiv.queue_redraw()

	if is_rail:
		_console_sb = UIThemeFX.make_rail_panel(Color(0.032, 0.044, 0.082, 0.84), _local_accent, 14, 14.0, 14.0)
		_hub_bar_sb = UIThemeFX.make_rail_well(Color(0.04, 0.055, 0.10, 0.72), _local_accent, 8.0, 5.0)
		_preview_frame_sb = UIThemeFX.make_rail_well(Color(0.02, 0.03, 0.06, 0.76), _local_accent, 3.0, 3.0)
		_tele_box_sb = UIThemeFX.make_rail_well(Color(0.03, 0.045, 0.09, 0.64), _local_accent, 8.0, 5.0)
		_energy_bg_sb = UIThemeFX.make_rail_well(Color(0.03, 0.045, 0.09, 0.80), _local_accent, 0.0, 0.0)
		_power_bg_sb = UIThemeFX.make_rail_well(Color(0.03, 0.045, 0.09, 0.80), _local_accent, 0.0, 0.0)
		_armed_panel_sb = UIThemeFX.make_rail_well(Color(0.05, 0.075, 0.13, 0.82), _local_accent.lightened(0.18), 10.0, 8.0)

		_console_vbox.add_theme_constant_override("separation", 13)
		_sector_radar.custom_minimum_size = Vector2(0, 224)
		_select_mode_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_payload_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_payload_scroll.custom_minimum_size = Vector2(310, 338)
		_payload_grid.add_theme_constant_override("h_separation", 8)
		_payload_grid.add_theme_constant_override("v_separation", 16)
		_launch_mode_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_launch_mode_box.custom_minimum_size = Vector2(0, 340)

		_console_panel.anchor_left = 1.0
		_console_panel.anchor_right = 1.0
		_console_panel.anchor_top = 0.0
		_console_panel.anchor_bottom = 1.0
		_console_panel.offset_left = -356.0
		_console_panel.offset_right = -14.0
		_console_panel.offset_top = 16.0
		_console_panel.offset_bottom = -16.0
		_console_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_console_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	else:
		_console_sb = UIThemeFX.make_chamfer_panel(Color(0.08, 0.11, 0.20, 0.94), _local_accent, 10, 14.0, 12.0)
		_hub_bar_sb = UIThemeFX.make_recessed_well(Color(0.055, 0.075, 0.145, 0.95), Color(0.56, 0.68, 0.88, 0.94), 6, 8.0, 5.0)
		_preview_frame_sb = UIThemeFX.make_recessed_well(Color(0.025, 0.04, 0.08, 0.96), Color(0.42, 0.54, 0.72, 0.88), 6, 3.0, 3.0)
		_tele_box_sb = UIThemeFX.make_recessed_well(Color(0.035, 0.05, 0.10, 0.94), Color(0.42, 0.54, 0.72, 0.85), 6, 8.0, 5.0)
		_energy_bg_sb = UIThemeFX.make_recessed_well(Color(0.05, 0.07, 0.13, 0.96), Color(0.42, 0.54, 0.72, 0.85), 4, 0.0, 0.0)
		_power_bg_sb = UIThemeFX.make_recessed_well(Color(0.05, 0.07, 0.13, 0.96), Color(0.42, 0.54, 0.72, 0.85), 4, 0.0, 0.0)
		_armed_panel_sb = UIThemeFX.make_recessed_well(Color(0.06, 0.09, 0.16, 0.96), Color(1.0, 0.82, 0.28, 0.88), 8, 12.0, 8.0)

		_console_vbox.add_theme_constant_override("separation", 7)
		_sector_radar.custom_minimum_size = Vector2(0, 168)
		_select_mode_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_payload_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_payload_scroll.custom_minimum_size = Vector2(304, 298)
		_payload_grid.add_theme_constant_override("h_separation", 6)
		_payload_grid.add_theme_constant_override("v_separation", 6)
		_launch_mode_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_launch_mode_box.custom_minimum_size = Vector2(0, 339)

		_console_panel.anchor_left = 1.0
		_console_panel.anchor_right = 1.0
		_console_panel.anchor_top = 0.5
		_console_panel.anchor_bottom = 0.5
		_console_panel.offset_left = -352.0
		_console_panel.offset_right = -18.0
		_console_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_console_panel.grow_vertical = Control.GROW_DIRECTION_BOTH

	_console_panel.add_theme_stylebox_override("panel", _console_sb)
	_hub_info_panel.add_theme_stylebox_override("panel", _hub_bar_sb)
	_preview_frame.add_theme_stylebox_override("panel", _preview_frame_sb)
	_tele_box.add_theme_stylebox_override("panel", _tele_box_sb)
	_energy_bar_bg.add_theme_stylebox_override("panel", _energy_bg_sb)
	_power_bar_bg.add_theme_stylebox_override("panel", _power_bg_sb)
	_armed_panel.add_theme_stylebox_override("panel", _armed_panel_sb)
	_sync_console_panel_colors()

	_deck_signature = ""
	if not _last_state.is_empty():
		var sel_l: Dictionary = _last_state.get("selected_launcher", {})
		var can_build: bool = bool(sel_l.get("can_build_structures", sel_l.get("canBuildStructures", true)))
		var sel_l_type: int = int(sel_l.get("type", 0))
		var sel_unit: int = int(_last_state.get("selected_unit_type", 1))
		var local_id: int = int(_last_state.get("local_player_id", 0))
		var players: Array = _last_state.get("players", [])
		var local_energy: int = int(players[local_id].get("energy", 11)) if (local_id >= 0 and local_id < players.size() and players[local_id] is Dictionary) else 11
		_rebuild_payload_grid(not can_build, sel_unit, local_energy, _local_accent, sel_l_type)
	if not is_rail:
		call_deferred("_recenter_dock_panel")


func _recenter_dock_panel() -> void:
	if _hud_layout_mode != GameSession.HUD_LAYOUT_CENTERED_DOCK or _console_panel == null:
		return
	var h: float = maxf(640.0, _console_panel.get_combined_minimum_size().y)
	var half_h: float = round(h * 0.5)
	_console_panel.anchor_top = 0.5
	_console_panel.anchor_bottom = 0.5
	_console_panel.offset_top = -half_h
	_console_panel.offset_bottom = half_h


func _draw_rail_divider(div: Control) -> void:
	var w: float = div.size.x
	var cy: float = div.size.y * 0.5
	if w < 16.0:
		return
	var neon := Color(_local_accent.r, _local_accent.g, _local_accent.b, 0.92)
	var mid := Color(_local_accent.r, _local_accent.g, _local_accent.b, 0.36)
	var tail := Color(0.55, 0.66, 0.82, 0.22)
	# Angular chamfered neon left tick -> stepped hairline
	div.draw_line(Vector2(0.0, cy - 1.5), Vector2(34.0, cy - 1.5), neon, 2.2, true)
	div.draw_line(Vector2(34.0, cy - 1.5), Vector2(42.0, cy + 1.0), neon, 1.8, true)
	div.draw_line(Vector2(42.0, cy + 1.0), Vector2(w * 0.72, cy + 1.0), mid, 1.2, true)
	div.draw_line(Vector2(w * 0.72, cy + 1.0), Vector2(w, cy + 1.0), tail, 1.0, true)
	div.draw_rect(Rect2(w - 10.0, cy - 1.0, 10.0, 2.5), Color(neon.r, neon.g, neon.b, 0.58), true)


func _refresh_pause_option_labels() -> void:
	if _pause_hud_layout_btn != null:
		_pause_hud_layout_btn.text = "HUD LAYOUT: %s" % GameSession.get_hud_layout_name()
	if _pause_voice_mode_btn != null:
		_pause_voice_mode_btn.text = "ANNOUNCER AUDIO: %s" % GameSession.get_voice_mode_name()
	if _pause_health_bars_btn != null:
		_pause_health_bars_btn.text = "HEALTH BARS: %s [%s]" % [GameSession.get_show_health_bars_label(), GameSession.get_hotkey_label("toggle_health_bars")]
		UIThemeFX.apply_candy_pill_button(_pause_health_bars_btn, Color(0.18, 0.72, 0.56) if GameSession.show_health_bars else Color(0.36, 0.42, 0.56))
	if _pause_rebind_health_btn != null:
		if _pause_rebinding_health_key:
			_pause_rebind_health_btn.text = "PRESS ANY KEY... (ESC CANCEL)"
			UIThemeFX.apply_candy_pill_button(_pause_rebind_health_btn, Color(0.92, 0.62, 0.14))
		else:
			_pause_rebind_health_btn.text = "HEALTH BARS HOTKEY: [%s]" % GameSession.get_hotkey_label("toggle_health_bars")
			UIThemeFX.apply_candy_pill_button(_pause_rebind_health_btn, Color(0.30, 0.48, 0.76))


func _on_pause_health_bars_pressed() -> void:
	GameSession.toggle_show_health_bars()
	_refresh_pause_option_labels()


func _on_pause_rebind_health_pressed() -> void:
	_pause_rebinding_health_key = true
	_refresh_pause_option_labels()


func _on_pause_hud_layout_pressed() -> void:
	GameSession.cycle_hud_layout_mode()


func _on_pause_voice_mode_pressed() -> void:
	GameSession.cycle_voice_mode()


func _on_global_settings_changed() -> void:
	_refresh_pause_option_labels()
	if _armor_bars_canvas != null:
		_armor_bars_canvas.queue_redraw()
	_unit_icon_cache.erase("15_geo")
	_unit_icon_cache.erase("15_pool")
	_tier_tabs_signature = ""
	_deck_signature = ""
	_apply_hud_layout_mode(GameSession.hud_layout_mode)
	if is_inside_tree():
		_rebuild_payload_grid_from_last_state()


func _get_weather_accent(fx_kind: String) -> Color:
	match fx_kind.to_lower():
		"solar_flare":
			return Color(1.00, 0.80, 0.22)
		"meteor_shower":
			return Color(1.00, 0.36, 0.22)
		"cryo_geyser":
			return Color(0.32, 0.92, 1.00)
		"lightning_storm":
			return Color(0.76, 0.44, 1.00)
		"storm_squall":
			return Color(0.98, 0.66, 0.22)
		"seismic_quake":
			return Color(0.96, 0.54, 0.24)
		_:
			return Color(1.00, 0.78, 0.28)


func _refresh_weather_hud(weather_var: Variant) -> void:
	var w: Dictionary = weather_var if (weather_var is Dictionary) else {}
	var active: bool = bool(w.get("active", false))
	if not active:
		_last_weather_sig = ""
		if _weather_badge != null:
			_weather_badge.visible = false
		if _sector_radar != null:
			_sector_radar.set_weather_state(false)
		return

	var w_name: String = String(w.get("name", "CATACLYSM")).to_upper()
	var w_sub: String = String(w.get("subtitle", "")).to_upper()
	var fx_kind: String = String(w.get("fx_kind", w.get("fxKind", "solar_flare")))
	var w_gen: int = int(w.get("generation", 0))
	var accent: Color = _get_weather_accent(fx_kind)

	if _sector_radar != null:
		_sector_radar.set_weather_state(true, accent)

	# Sleek top-bar weather status pill (hidden when weather is calm)
	if _weather_badge != null:
		_weather_badge.visible = true
		if _weather_badge_sb != null:
			_weather_badge_sb.border_color = accent
			_weather_badge_sb.bg_color = Color(0.05, 0.06, 0.12, 0.94).lerp(accent.darkened(0.68), 0.32)
		if _weather_badge_label != null:
			_weather_badge_label.text = "! %s" % w_name
			_weather_badge_label.add_theme_color_override("font_color", accent.lightened(0.16))

	# Dramatic stylized top-center banner shown for ~3.5s on each newly triggered event
	var sig: String = "%d|%s|%s" % [w_gen, w_name, fx_kind]
	if sig != _last_weather_sig:
		_last_weather_sig = sig
		if _weather_banner != null:
			if _weather_banner_sb != null:
				_weather_banner_sb.border_color = accent
				_weather_banner_sb.bg_color = Color(0.035, 0.05, 0.095, 0.95).lerp(accent.darkened(0.74), 0.28)
			if _weather_banner_title != null:
				_weather_banner_title.text = "CATACLYSM // %s" % w_name
				_weather_banner_title.add_theme_color_override("font_color", accent.lightened(0.14))
			if _weather_banner_sub != null:
				_weather_banner_sub.text = w_sub if not w_sub.is_empty() else "PLANETARY ANOMALY ACTIVE THIS GENERATION"
			if _weather_banner_tween != null and _weather_banner_tween.is_valid():
				_weather_banner_tween.kill()
			_weather_banner.visible = true
			_weather_banner.modulate.a = 0.0
			_weather_banner_timer = 3.5
			_weather_banner_tween = create_tween()
			_weather_banner_tween.tween_property(_weather_banner, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_sync_banner_toast_stack()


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
		var cid: int = posmod(int(p.get("color_id", p.get("colorId", 0))), LIVERY_COLORS.size())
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


func _is_5e_enabled() -> bool:
	if _last_state.has("enable_5e_units"):
		return bool(_last_state["enable_5e_units"])
	if _last_state.has("enable5eUnits"):
		return bool(_last_state["enable5eUnits"])
	if GameSession.match_config.has("enable_5e_units"):
		return bool(GameSession.match_config["enable_5e_units"])
	return GameSession.enable_5e_units


func _is_redundancy_hub_enabled() -> bool:
	if _last_state.has("enable_redundancy_hub"):
		return bool(_last_state["enable_redundancy_hub"])
	if GameSession.match_config.has("enable_redundancy_hub"):
		return bool(GameSession.match_config["enable_redundancy_hub"])
	return GameSession.enable_redundancy_hub


func _is_see_enemy_health_enabled() -> bool:
	if _last_state.has("see_enemy_health"):
		return bool(_last_state["see_enemy_health"])
	if GameSession.match_config.has("see_enemy_health"):
		return bool(GameSession.match_config["see_enemy_health"])
	return GameSession.see_enemy_health


func _is_unit_enabled_for_match(u: Dictionary) -> bool:
	var utype: int = int(u.get("type", 0))
	if utype == 0 or not bool(u.get("buildable", true)):
		return false
	if u.has("enabled") and not bool(u["enabled"]):
		return false
	var cost: int = int(u.get("cost", 1))
	if cost < MIN_TIER_COST or cost > MAX_TIER_COST:
		return false
	if (cost == 5 or utype == 22 or utype == 25) and not _is_5e_enabled():
		return false
	if (utype == 27 or utype == 28) and not _is_redundancy_hub_enabled():
		return false
	return true


func _compute_available_tiers() -> Array[int]:
	var seen_costs: Dictionary = {}
	for utype in _unit_defs_by_type.keys():
		var u: Dictionary = _unit_defs_by_type[utype]
		if not _is_unit_enabled_for_match(u):
			continue
		var c: int = int(u.get("cost", 1))
		seen_costs[c] = true
	var tiers: Array[int] = []
	for c in range(MIN_TIER_COST, MAX_TIER_COST + 1):
		if seen_costs.has(c):
			tiers.append(c)
	if tiers.is_empty():
		tiers = [1, 3, 7]
	return tiers


func _rebuild_payload_grid_from_last_state() -> void:
	var sel_l: Dictionary = _last_state.get("selected_launcher", {})
	var can_build: bool = bool(sel_l.get("can_build_structures", sel_l.get("canBuildStructures", true)))
	var sel_l_type: int = int(sel_l.get("type", 0))
	var sel_unit: int = int(_last_state.get("selected_unit_type", 1))
	var local_id: int = int(_last_state.get("local_player_id", 0))
	var players: Array = _last_state.get("players", [])
	var local_energy: int = 11
	var local_accent: Color = _local_accent
	if local_id >= 0 and local_id < players.size() and players[local_id] is Dictionary:
		local_energy = int(players[local_id].get("energy", 0))
		var cid: int = posmod(int(players[local_id].get("color_id", players[local_id].get("colorId", 0))), LIVERY_COLORS.size())
		local_accent = LIVERY_COLORS[cid]["emissive"]
	_rebuild_payload_grid(not can_build, sel_unit, local_energy, local_accent, sel_l_type)


func _select_tier_cost(cost: int) -> void:
	_available_tiers = _compute_available_tiers()
	var idx: int = _available_tiers.find(cost)
	if idx < 0:
		if _available_tiers.is_empty():
			return
		idx = 0
		cost = _available_tiers[0]
	_active_tier = idx
	_active_tier_cost = cost
	_deck_signature = ""
	if _payload_scroll != null:
		_payload_scroll.scroll_vertical = 0
	# Guard against WorldController's legacy 0..2 tier clamp overwriting index 3+ (e.g. 7E when 5E is enabled, or 1..9 tiers)
	_suppress_tier_sync = true
	tier_changed.emit(_active_tier)
	_suppress_tier_sync = false
	_rebuild_payload_grid_from_last_state()


func _style_tier_tab(btn: Button, active: bool, accent: Color = Color(0.28, 0.68, 0.92, 1.0), pad_x: float = 6.0) -> void:
	if _hud_layout_mode == GameSession.HUD_LAYOUT_FULL_RAIL:
		btn.add_theme_stylebox_override("normal", UIThemeFX.make_rail_tab(active, false, accent, pad_x))
		btn.add_theme_stylebox_override("hover", UIThemeFX.make_rail_tab(active, true, accent, pad_x))
		btn.add_theme_stylebox_override("pressed", UIThemeFX.make_rail_tab(true, true, accent, pad_x))
		btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0) if active else accent.lightened(0.32))
		btn.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.08, 0.92))
		btn.add_theme_constant_override("outline_size", 2)
	else:
		btn.add_theme_stylebox_override("normal", UIThemeFX.make_rocker_segment(active, false, accent, pad_x))
		btn.add_theme_stylebox_override("hover", UIThemeFX.make_rocker_segment(active, true, accent, pad_x))
		btn.add_theme_stylebox_override("pressed", UIThemeFX.make_rocker_segment(true, true, accent, pad_x))
		btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0) if active else accent.lightened(0.42))
		btn.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.20, 0.96))
		btn.add_theme_constant_override("outline_size", 3)


func _rebuild_tier_tabs(team_accent: Color) -> void:
	_available_tiers = _compute_available_tiers()
	var idx: int = _available_tiers.find(_active_tier_cost)
	if idx < 0:
		_active_tier = clampi(_active_tier, 0, maxi(0, _available_tiers.size() - 1))
		_active_tier_cost = _available_tiers[_active_tier]
	else:
		_active_tier = idx

	var count: int = _available_tiers.size()
	var cols: int = maxi(1, count) if count <= 5 else ceili(float(count) / 2.0)
	var btn_h: float = 34.0 if count <= 4 else (32.0 if count == 5 else 26.0)
	var font_sz: int = 13 if count <= 4 else 12
	var pad_x: float = 6.0 if cols <= 4 else 3.0
	var compact_lbl: bool = (count >= 4)

	var tiers_key := PackedStringArray()
	for c in _available_tiers:
		tiers_key.append(str(c))
	var tabs_sig: String = "%d|%s" % [_hud_layout_mode, ",".join(tiers_key)]
	if tabs_sig != _tier_tabs_signature:
		_tier_tabs_signature = tabs_sig
		_tier_tabs_grid.columns = cols
		_tier_tabs_grid.add_theme_constant_override("h_separation", 5 if cols <= 4 else 4)
		_tier_tabs_grid.add_theme_constant_override("v_separation", 4)
		for child in _tier_tabs_grid.get_children():
			_tier_tabs_grid.remove_child(child)
			child.queue_free()
		_tier_tab_buttons.clear()

		for c in _available_tiers:
			var cost_val: int = c
			var btn := Button.new()
			btn.name = "Tier%dBtn" % cost_val
			btn.focus_mode = Control.FOCUS_NONE
			btn.clip_text = true
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.custom_minimum_size = Vector2(0.0, btn_h)
			btn.text = ("%dE" % cost_val) if compact_lbl else ("%dE TIER" % cost_val)
			btn.tooltip_text = "%d Energy Tier" % cost_val
			btn.add_theme_font_size_override("font_size", font_sz)
			if _font_bold != null:
				btn.add_theme_font_override("font", _font_bold)
			btn.set_meta("tier_cost", cost_val)
			btn.pressed.connect(func(): _select_tier_cost(cost_val))
			_tier_tabs_grid.add_child(btn)
			_tier_tab_buttons[cost_val] = btn

		if _hud_layout_mode == GameSession.HUD_LAYOUT_CENTERED_DOCK:
			call_deferred("_recenter_dock_panel")

	for c in _available_tiers:
		var btn: Button = _tier_tab_buttons.get(c, null)
		if btn != null:
			_style_tier_tab(btn, c == _active_tier_cost, team_accent, pad_x)


func _rebuild_payload_grid(only_weapons: bool = false, selected_unit: int = 1, local_energy: int = 11, team_accent: Color = Color(0.36, 0.88, 1.0), launcher_type: int = 0) -> void:
	var is_rail: bool = (_hud_layout_mode == GameSession.HUD_LAYOUT_FULL_RAIL)
	var tile_sz: Vector2 = PAYLOAD_TILE_SIZE_RAIL if is_rail else PAYLOAD_TILE_SIZE
	var icon_sz: Vector2 = PAYLOAD_ICON_SIZE_RAIL if is_rail else PAYLOAD_ICON_SIZE
	_rebuild_tier_tabs(team_accent)

	for child in _payload_grid.get_children():
		_payload_grid.remove_child(child)
		child.queue_free()

	var target_cost: int = _active_tier_cost
	var shown: Array[Dictionary] = []
	var seen: Dictionary = {}
	for utype in PREFERRED_UNIT_ORDER:
		if not _unit_defs_by_type.has(utype):
			continue
		seen[utype] = true
		var u: Dictionary = _unit_defs_by_type[utype]
		if not _is_unit_enabled_for_match(u):
			continue
		if int(utype) == 28 and launcher_type != 27:
			continue
		if int(u["cost"]) != target_cost:
			continue
		if only_weapons and not bool(u["is_weapon"]):
			continue
		shown.append(u)
	var extra_keys: Array = _unit_defs_by_type.keys()
	extra_keys.sort()
	for utype in extra_keys:
		if seen.has(utype) or int(utype) == 0:
			continue
		var u: Dictionary = _unit_defs_by_type[utype]
		if not _is_unit_enabled_for_match(u):
			continue
		if int(utype) == 28 and launcher_type != 27:
			continue
		if int(u["cost"]) != target_cost:
			continue
		if only_weapons and not bool(u["is_weapon"]):
			continue
		shown.append(u)

	if shown.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "NO WEAPONS IN %dE TIER" % target_cost if only_weapons else "NO PAYLOADS IN %dE TIER" % target_cost
		empty_lbl.custom_minimum_size = Vector2(294.0, 56.0)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 12)
		if _font_bold != null:
			empty_lbl.add_theme_font_override("font", _font_bold)
		empty_lbl.add_theme_color_override("font_color", Color(0.62, 0.72, 0.86, 0.85))
		_payload_grid.add_child(empty_lbl)
		return

	for u in shown:
		var utype: int = int(u["type"])
		var cost: int = int(u["cost"])
		var afford: bool = (local_energy >= cost)
		var sel: bool = (utype == selected_unit)
		var is_wpn: bool = bool(u.get("is_weapon", false))

		var btn := Button.new()
		btn.focus_mode = Control.FOCUS_NONE
		btn.clip_contents = true
		btn.scale = Vector2.ONE
		btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		btn.custom_minimum_size = tile_sz
		var tip_parts: PackedStringArray = ["%dE" % cost]
		if int(u["damage"]) > 0:
			tip_parts.append("DMG %d" % int(u["damage"]))
		if not is_wpn and int(u["max_hp"]) > 1:
			tip_parts.append("HP %d" % int(u["max_hp"]))
		btn.tooltip_text = "%s (%s)" % [String(u["name"]), " | ".join(tip_parts)]

		var frame_col: Color = team_accent if afford else Color(0.60, 0.24, 0.28)
		var sb: StyleBoxFlat = UIThemeFX.make_rail_tile_frame(frame_col, sel, false) if is_rail else UIThemeFX.make_tile_frame(frame_col, sel, false)
		var sb_hov: StyleBoxFlat = UIThemeFX.make_rail_tile_frame(frame_col, sel, true) if is_rail else UIThemeFX.make_tile_frame(frame_col, sel, true)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb_hov)
		btn.add_theme_stylebox_override("pressed", sb_hov)
		btn.add_theme_stylebox_override("disabled", sb)

		var vbox := VBoxContainer.new()
		vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_theme_constant_override("separation", 1 if is_rail else 0)
		btn.add_child(vbox)

		var icon_tex: Texture2D = _get_unit_icon_texture(utype)
		if icon_tex != null:
			var tex_rect := TextureRect.new()
			tex_rect.custom_minimum_size = icon_sz
			tex_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			tex_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tex_rect.texture = icon_tex
			if _icon_recolor_mat != null:
				tex_rect.material = _icon_recolor_mat
			tex_rect.modulate = Color(1.0, 1.0, 1.0, 1.0) if afford else Color(0.45, 0.48, 0.55, 0.72)
			vbox.add_child(tex_rect)
		else:
			var icon := Control.new()
			icon.custom_minimum_size = Vector2(36, 36)
			icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var accent_col := team_accent if afford else Color(0.42, 0.44, 0.48)
			icon.draw.connect(func(): _draw_unit_icon(icon, utype, accent_col))
			vbox.add_child(icon)

		var name_lbl := Label.new()
		name_lbl.text = String(u["short_name"])
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.clip_text = true
		name_lbl.add_theme_font_size_override("font_size", 11)
		if _font_bold != null:
			name_lbl.add_theme_font_override("font", _font_bold)
		name_lbl.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0) if afford else Color(0.55, 0.58, 0.64))
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(name_lbl)

		var cost_lbl := Label.new()
		cost_lbl.text = "%dE" % cost
		cost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cost_lbl.clip_text = true
		cost_lbl.add_theme_font_size_override("font_size", 11)
		if _font_bold != null:
			cost_lbl.add_theme_font_override("font", _font_bold)
		cost_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.28) if afford else Color(0.92, 0.36, 0.32))
		cost_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(cost_lbl)

		var bracket_ctrl: Control = null
		if is_rail:
			bracket_ctrl = Control.new()
			bracket_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			bracket_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bracket_ctrl.set_meta("hovered", false)
			var b_sel: bool = sel
			var b_col: Color = frame_col.lightened(0.35) if sel else frame_col.lightened(0.18)
			var b_ref: Control = bracket_ctrl
			b_ref.draw.connect(func():
				var is_h: bool = bool(b_ref.get_meta("hovered", false))
				if not b_sel and not is_h:
					return
				var sz: Vector2 = b_ref.size
				var arm: float = 11.0 if b_sel else 9.0
				var p: float = 2.0
				var c_draw: Color = b_col if b_sel else Color(b_col.r, b_col.g, b_col.b, 0.85)
				var lw: float = 2.2 if b_sel else 1.7
				# Four minimalist angular sci-fi corner brackets (zero closed box!)
				b_ref.draw_line(Vector2(p, p + arm), Vector2(p, p), c_draw, lw)
				b_ref.draw_line(Vector2(p, p), Vector2(p + arm, p), c_draw, lw)
				b_ref.draw_line(Vector2(sz.x - p - arm, p), Vector2(sz.x - p, p), c_draw, lw)
				b_ref.draw_line(Vector2(sz.x - p, p), Vector2(sz.x - p, p + arm), c_draw, lw)
				b_ref.draw_line(Vector2(p, sz.y - p - arm), Vector2(p, sz.y - p), c_draw, lw)
				b_ref.draw_line(Vector2(p, sz.y - p), Vector2(p + arm, sz.y - p), c_draw, lw)
				b_ref.draw_line(Vector2(sz.x - p - arm, sz.y - p), Vector2(sz.x - p, sz.y - p), c_draw, lw)
				b_ref.draw_line(Vector2(sz.x - p, sz.y - p - arm), Vector2(sz.x - p, sz.y - p), c_draw, lw)
				if b_sel:
					# Slim centered neon bottom accent bar for unmistakable selected state without a closed box
					var bar_w: float = sz.x * 0.44
					var bx: float = (sz.x - bar_w) * 0.5
					b_ref.draw_rect(Rect2(bx, sz.y - 4.0, bar_w, 2.5), Color(c_draw.r, c_draw.g, c_draw.b, 0.96), true)
			)
			btn.add_child(bracket_ctrl)

		var picked_type := utype
		var b_ov: Control = bracket_ctrl
		btn.pressed.connect(func(): unit_selected.emit(picked_type))
		btn.mouse_entered.connect(func():
			_hover_unit_type = picked_type
			if b_ov != null:
				b_ov.set_meta("hovered", true)
				b_ov.queue_redraw()
		)
		btn.mouse_exited.connect(func():
			if _hover_unit_type == picked_type:
				_hover_unit_type = -1
			if b_ov != null:
				b_ov.set_meta("hovered", false)
				b_ov.queue_redraw()
		)
		_payload_grid.add_child(btn)


func _refresh_launch_mode(state: Dictionary, sel_unit: int, is_local_turn: bool) -> void:
	var angle_rad: float = float(state.get("aim_angle_rad", 0.0))
	var deg: int = (int(round(rad_to_deg(atan2(cos(angle_rad), -sin(angle_rad))))) % 360 + 360) % 360
	var pwr: float = clampf(float(state.get("power01", 0.0)), 0.0, 1.0)
	var charging: bool = bool(state.get("charging", false))
	var pwr_pct: int = int(round(pwr * 100.0))
	var blocked: bool = bool(state.get("aim_blocked", false))
	var crossing: bool = bool(state.get("has_crossing_warn", false))

	var lp_key: String = "%d|%d|%d|%d|%d|%d|%d|%d" % [
		sel_unit, deg, pwr_pct, 1 if charging else 0, 1 if blocked else 0,
		1 if crossing else 0, 1 if is_local_turn else 0, _local_color_id
	]
	if lp_key == _hud_last_launch_panel_key:
		return
	_hud_last_launch_panel_key = lp_key

	if _unit_defs_by_type.has(sel_unit):
		var u: Dictionary = _unit_defs_by_type[sel_unit]
		var is_wpn: bool = bool(u.get("is_weapon", false))
		var t_str: String = "%s  [%dE" % [String(u["name"]), int(u["cost"])]
		if int(u["damage"]) > 0:
			t_str += " / DMG %d" % int(u["damage"])
		if not is_wpn and int(u["max_hp"]) > 1:
			t_str += " / HP %d" % int(u["max_hp"])
		t_str += "]"
		_armed_title_label.text = t_str
		_armed_title_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.34) if is_wpn else _local_accent.lightened(0.32))

	_aim_heading_label.text = "AIM HEADING: %d DEG" % deg

	_power_pct_label.text = "%d%%" % pwr_pct
	_power_pct_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28) if charging else _local_accent.lightened(0.30))
	_power_bar_fill.anchor_right = pwr
	_power_bar_fill.color = _local_accent.lerp(Color(1.0, 0.42, 0.14), pwr)

	_crossing_warn_label.visible = crossing and not blocked

	var state_key: String = "ready"
	if blocked:
		state_key = "blocked"
		_hold_launch_btn.disabled = true
		_launch_charge_fill.visible = false
		_hold_launch_btn.text = "PATH BLOCKED\nADJUST AIM AWAY FROM CONDUIT"
	elif not is_local_turn:
		state_key = "waiting"
		_hold_launch_btn.disabled = true
		_launch_charge_fill.visible = false
		_hold_launch_btn.text = "WAITING FOR TURN\nAIM LOCKED - READY WHEN TURN BEGINS"
	elif charging:
		state_key = "charging"
		_hold_launch_btn.disabled = false
		_launch_charge_fill.visible = true
		_launch_charge_fill.anchor_right = pwr
		_hold_launch_btn.text = "CHARGING: %d%%\nRELEASE TO FIRE AT TARGET" % pwr_pct
	else:
		state_key = "ready"
		_hold_launch_btn.disabled = false
		_launch_charge_fill.visible = false
		_hold_launch_btn.text = "HOLD TO LAUNCH\nHOLD BUTTON OR [SPACE], RELEASE TO FIRE"

	if _launch_sb_cache.is_empty():
		_init_launch_button_styles()
	if state_key != _launch_sb_state and _launch_sb_cache.has(state_key):
		_launch_sb_state = state_key
		var pair: Dictionary = _launch_sb_cache[state_key]
		var l_sb: StyleBoxFlat = pair["normal"]
		var l_hov: StyleBoxFlat = pair["hover"]
		_hold_launch_btn.add_theme_stylebox_override("normal", l_sb)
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
	var winner_team: int = int(state.get("winner_team", -1))
	if winner_team < 0 and winner_id >= 0 and winner_id < players.size() and players[winner_id] is Dictionary:
		winner_team = int((players[winner_id] as Dictionary).get("team", -1))
	var round_num: int = int(state.get("round_number", 1))
	var biome_id: int = clampi(int(state.get("biome_id", 0)), 0, GameConstants.PLANETS.size() - 1)
	var ws: int = int(round(float(state.get("world_size", 144.0))))
	var is_online: bool = bool(state.get("is_online", false))
	var is_host: bool = bool(state.get("is_host", true))

	if _summary_rematch_btn != null:
		_summary_rematch_btn.disabled = is_online and not is_host
		_summary_rematch_btn.text = "HOST CONTROLS REMATCH" if (is_online and not is_host) else "REMATCH"

	var team_winners: Array[String] = []
	for i in range(players.size()):
		if players[i] is Dictionary:
			var pd: Dictionary = players[i]
			var p_team: int = int(pd.get("team", i))
			if (winner_team >= 0 and p_team == winner_team) or (winner_team < 0 and i == winner_id):
				team_winners.append(String(pd.get("name", "COMMANDER")))

	var winner_name: String = "OPERATION CONCLUDED"
	if team_winners.size() > 1:
		var shape_name: String = String(GameConstants.TEAM_SHAPES[posmod(winner_team, GameConstants.TEAM_SHAPES.size())]["name"])
		winner_name = "TEAM %s VICTORIOUS (%s)" % [shape_name, " & ".join(team_winners)]
	elif team_winners.size() == 1:
		winner_name = "%s VICTORIOUS" % team_winners[0]
	_summary_header.text = "SECTOR DEBRIEF // " + winner_name
	_summary_meta.text = "SECTOR: %s  |  ROUNDS: %d  |  GRID SIZE: %du" % [String(GameConstants.PLANETS[biome_id]["name"]), round_num, ws]

	for child in _summary_cards_hbox.get_children():
		child.queue_free()

	_summary_cards_hbox.columns = 1

	var entries: Array[Dictionary] = []
	var top_score: int = 0
	for i in range(players.size()):
		if players[i] is Dictionary:
			var p_copy: Dictionary = (players[i] as Dictionary).duplicate()
			p_copy["_orig_idx"] = i
			top_score = maxi(top_score, int(p_copy.get("total_score", 0)))
			entries.append(p_copy)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_idx: int = int(a.get("_orig_idx", -1))
		var b_idx: int = int(b.get("_orig_idx", -1))
		var a_win: bool = (winner_team >= 0 and int(a.get("team", a_idx)) == winner_team) or (winner_team < 0 and a_idx == winner_id)
		var b_win: bool = (winner_team >= 0 and int(b.get("team", b_idx)) == winner_team) or (winner_team < 0 and b_idx == winner_id)
		if a_win != b_win:
			return a_win
		var a_alive: bool = bool(a.get("alive", false))
		var b_alive: bool = bool(b.get("alive", false))
		if a_alive != b_alive:
			return a_alive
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
		var is_victor: bool = (winner_team >= 0 and team_id == winner_team) or (winner_team < 0 and orig_i == winner_id)
		var is_alive: bool = bool(p.get("alive", false))
		var is_mvp: bool = (top_score > 0 and int(p.get("total_score", 0)) == top_score)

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
			name_str += "  [VICTOR]" if is_alive else "  [VICTOR / FALLEN]"
		elif not is_alive:
			name_str += "  [ELIMINATED]"
		if is_mvp:
			name_str += "  [TOP SCORE]"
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
	if not GameSession.show_health_bars:
		return
	var see_enemy: bool = _replay_spectator_mode or _is_see_enemy_health_enabled()
	var local_team: int = -1
	if not see_enemy:
		var players_arr: Array = _last_state.get("players", [])
		var local_pid: int = int(_last_state.get("local_player_id", 0))
		if local_pid >= 0 and local_pid < players_arr.size() and players_arr[local_pid] is Dictionary:
			local_team = int((players_arr[local_pid] as Dictionary).get("team", local_pid))
	# 1:1 port of UI4K::drawArmorBar — floating HP pips + EMP / VIRUS tags above every visible unit
	var font_use: Font = _font_bold if _font_bold != null else ThemeDB.fallback_font
	for b in _armor_bars:
		if not see_enemy and (bool(b.get("is_enemy", false)) or (local_team >= 0 and int(b.get("team", local_team)) != local_team)):
			continue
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
	var fidx: int = posmod(_local_faction_id, FACTION_CODES.size())
	var is_iron: bool = (fidx == 0)
	if utype == 27:
		var rh_key: String = "27_iron" if is_iron else "27_bio"
		if _unit_icon_cache.has(rh_key):
			return _unit_icon_cache[rh_key] as Texture2D
		var rh_path: String = "res://assets/icons/units/unit_redundancy_hub_%s.png" % ("ironworks" if is_iron else "biosphere")
		var rh_tex: Texture2D = load(rh_path) as Texture2D if ResourceLoader.exists(rh_path) else null
		if rh_tex != null:
			_unit_icon_cache[rh_key] = rh_tex
			return rh_tex
	if utype == 28:
		return null
	if utype == 15 and GameSession.geothermal_vents:
		var geo_key: String = "15_geo_iron" if is_iron else "15_geo"
		if _unit_icon_cache.has(geo_key):
			return _unit_icon_cache[geo_key] as Texture2D
		var geo_path: String = "res://assets/icons/units/unit_collector_geo_ironworks.png" if is_iron else COLLECTOR_GEO_ICON_PATH
		if not ResourceLoader.exists(geo_path):
			geo_path = COLLECTOR_GEO_ICON_PATH
		var geo_tex: Texture2D = load(geo_path) as Texture2D if ResourceLoader.exists(geo_path) else null
		if geo_tex != null:
			_unit_icon_cache[geo_key] = geo_tex
			return geo_tex
	if is_iron:
		var ikey: String = "%d_iron" % utype
		if _unit_icon_cache.has(ikey):
			return _unit_icon_cache[ikey] as Texture2D
		var ipath := "res://assets/icons/units/unit_%d_ironworks.png" % utype
		if ResourceLoader.exists(ipath):
			var itex: Texture2D = load(ipath) as Texture2D
			_unit_icon_cache[ikey] = itex
			return itex
	if utype == 18:
		var hub_key: String = "18_f%d" % fidx
		if _unit_icon_cache.has(hub_key):
			return _unit_icon_cache[hub_key] as Texture2D
		var hub_path: String = HUB_FACTION_ICON_PATHS[fidx]
		var hub_tex: Texture2D = load(hub_path) as Texture2D if ResourceLoader.exists(hub_path) else null
		_unit_icon_cache[hub_key] = hub_tex
		return hub_tex
	var cache_key: Variant = "15_pool" if utype == 15 else utype
	if _unit_icon_cache.has(cache_key):
		return _unit_icon_cache[cache_key] as Texture2D
	var path := "res://assets/icons/units/unit_%d.png" % utype
	var tex: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_unit_icon_cache[cache_key] = tex
	return tex


func _draw_wind_compass() -> void:
	var c: Vector2 = _wind_compass.size * 0.5
	var r: float = minf(c.x, c.y) - 2.0
	if r < 6.0:
		return
	_wind_compass.draw_circle(c, r, Color(0.045, 0.075, 0.14, 0.95))
	_wind_compass.draw_arc(c, r, 0.0, TAU, 32, Color(_local_accent.r, _local_accent.g, _local_accent.b, 0.90), 1.6, true)
	_wind_compass.draw_line(c + Vector2(0, -r), c + Vector2(0, -r + 4.5), Color(0.90, 0.95, 1.0, 0.92), 1.5)
	var wind: Vector2 = _last_state.get("solar_wind", Vector2.ZERO)
	if wind.length() > 0.15:
		var wn: Vector2 = wind.normalized()
		var perp := Vector2(-wn.y, wn.x)
		var tail: Vector2 = c - wn * (r * 0.44)
		var tip: Vector2 = c + wn * (r * 0.76)
		var head_l: Vector2 = c + wn * (r * 0.24) + perp * (r * 0.28)
		var head_r: Vector2 = c + wn * (r * 0.24) - perp * (r * 0.28)
		_wind_compass.draw_line(tail, c + wn * (r * 0.36), Color(1.0, 0.80, 0.30, 1.0), 2.4, true)
		_wind_compass.draw_colored_polygon(PackedVector2Array([tip, head_l, c + wn * (r * 0.34), head_r]), Color(1.0, 0.88, 0.44, 1.0))
	else:
		_wind_compass.draw_circle(c, 2.2, Color(0.62, 0.76, 0.92, 0.72))


func _draw_unit_icon(canvas: Control, utype: int, accent: Color) -> void:
	var c: Vector2 = canvas.size * 0.5
	var s: float = minf(canvas.size.x, canvas.size.y) * 0.38
	var st := Color(0.82, 0.88, 0.95, 1.0)
	var glow := Color(1.0, 0.86, 0.35, 1.0)
	match utype:
		1:
			canvas.draw_line(c + Vector2(-s * 0.6, s * 0.6), c + Vector2(s * 0.6, -s * 0.6), st, 4.2, true)
			canvas.draw_circle(c + Vector2(s * 0.55, -s * 0.55), s * 0.26, glow)
		28:
			# 1E Connection Line: dual power nodes linked by glowing redundant conduit
			var p_a: Vector2 = c + Vector2(-s * 0.72, s * 0.42)
			var p_b: Vector2 = c + Vector2(s * 0.72, -s * 0.42)
			canvas.draw_line(p_a, p_b, Color(0.32, 0.94, 1.0, 0.95), 4.0, true)
			canvas.draw_line(p_a, p_b, glow, 1.8, true)
			canvas.draw_circle(p_a, s * 0.34, st)
			canvas.draw_circle(p_a, s * 0.18, accent)
			canvas.draw_circle(p_b, s * 0.34, st)
			canvas.draw_circle(p_b, s * 0.18, glow)
		2:
			canvas.draw_line(c + Vector2(-s * 0.55, 0), c + Vector2(s * 0.55, 0), Color(0.32, 0.98, 0.58), 4.0, true)
			canvas.draw_line(c + Vector2(0, -s * 0.55), c + Vector2(0, s * 0.55), Color(0.32, 0.98, 0.58), 4.0, true)
			canvas.draw_arc(c, s * 0.85, 0.0, TAU, 20, st, 1.6, true)
		3:
			canvas.draw_line(c + Vector2(-s * 0.7, s * 0.8), c + Vector2(0, -s * 0.6), st, 2.4, true)
			canvas.draw_line(c + Vector2(s * 0.7, s * 0.8), c + Vector2(0, -s * 0.6), st, 2.4, true)
			canvas.draw_circle(c + Vector2(0, -s * 0.65), s * 0.32, accent)
		4:
			canvas.draw_arc(c, s * 0.88, 0.0, TAU, 24, Color(1.0, 0.90, 0.45, 0.78), 1.5, true)
			canvas.draw_line(c + Vector2(-s * 1.05, 0), c + Vector2(s * 1.05, 0), Color(1.0, 0.96, 0.72), 2.4, true)
			canvas.draw_line(c + Vector2(0, -s * 1.05), c + Vector2(0, s * 1.05), Color(1.0, 0.96, 0.72), 2.4, true)
			canvas.draw_line(c + Vector2(-s * 0.72, -s * 0.72), c + Vector2(s * 0.72, s * 0.72), glow, 1.8, true)
			canvas.draw_line(c + Vector2(s * 0.72, -s * 0.72), c + Vector2(-s * 0.72, s * 0.72), glow, 1.8, true)
			canvas.draw_circle(c, s * 0.40, Color(1.0, 0.99, 0.90, 1.0))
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
		22:
			canvas.draw_rect(Rect2(c + Vector2(-s * 0.62, -s * 0.55), Vector2(s * 1.24, s * 1.10)), st, false, 2.4)
			canvas.draw_rect(Rect2(c + Vector2(-s * 0.40, -s * 0.30), Vector2(s * 0.80, s * 0.60)), accent, true)
			canvas.draw_line(c + Vector2(0, -s * 0.85), c + Vector2(0, -s * 0.55), glow, 3.0, true)
			canvas.draw_line(c + Vector2(0, s * 0.55), c + Vector2(0, s * 0.85), glow, 3.0, true)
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
