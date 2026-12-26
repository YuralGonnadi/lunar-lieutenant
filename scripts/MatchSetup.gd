extends Control

## Moonbase Commander-styled Operation Setup:
## - Split 8-Color / 4-Faction Citadel Wheel with live transparent 3D Citadel on cobalt halftone backdrop
## - Transparent electric-violet wireframe Roster (8 slim hardware wire rows: Faction circle -> Colored Bar / ADD BOT pill -> Team square)
## - 15-Planet scrollable carousel with crystal arrows + SegmentedOptionRow hardware rockers (no TERRAIN/SEED clutter)

const SegmentedOptionRowScript := preload("res://scripts/SegmentedOptionRow.gd")
const MatchConfigModalScript := preload("res://scripts/MatchConfigModal.gd")

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"

const VISIBLE_PLANET_CARDS := 6
const FACTIONS := [
	{"code": "IRONWORKS", "name": "Vulcan Ironworks", "commander": "Commander Vance", "tagline": "Cog-wheel foundry citadel with diagonal hazard deck", "accent": Color(0.98, 0.72, 0.16)},
	{"code": "BIOSPHERE", "name": "Solstice Biosphere", "commander": "Chief Botanist Aris", "tagline": "Tri-lobe sculpted orbital pod & recessed iris cockpit", "accent": Color(0.28, 0.94, 0.56)},
	{"code": "AETHERIUM", "name": "Aetherium Directorate", "commander": "Director Nyx", "tagline": "Swept delta-fin stabilizer wings & cryo core", "accent": Color(0.30, 0.84, 1.00)},
	{"code": "RUSTBELT", "name": "Cinder Salvage Guild", "commander": "Foreman Krag", "tagline": "Reinforced ring-barge hull & quad radial sponsons", "accent": Color(0.96, 0.36, 0.24)},
]
const LIVERIES := GameConstants.LIVERIES

var _config: Dictionary = {}
var _slot_controls: Array[Dictionary] = []
var _biome_buttons: Array[Button] = []
var _carousel_offset: int = 0
var _selected_slot_idx: int = 0
var _is_hotseat: bool = false
var _is_online: bool = false
var _is_online_host: bool = false
var _online_launching: bool = false
var _bot_modal: BotRosterModal = null
var _bot_modal_slot: int = 1
var _config_modal: CanvasLayer = null

var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null
var _preview_sim: Node = null
var _preview_sig: String = ""
var _last_p0_color_id: int = -1

const MAP_TYPE_NAMES: Array[String] = ["BASINS", "ISLANDS", "CANYONS", "CALDERA", "MESAS"]

var _opt_clock: Control = null
var _opt_wind: Control = null
var _opt_fog: Control = null
var _opt_size: Control = null
var _opt_treaty: Control = null
var _opt_map_type: Control = null
var _invite_friends_btn: Button = null
var _max_players_opt: OptionButton = null
var _custom_map_opt: OptionButton = null
var _custom_maps_cache: Array[Dictionary] = []

@onready var _slots_vbox: VBoxContainer = %SlotsVBox
@onready var _setup_badge_btn: Button = %SetupBadgeBtn
@onready var _config_btn: Button = %ConfigurationBtn
@onready var _geothermal_toggle_btn: Button = %GeothermalToggleBtn
@onready var _graphics_toggle_btn: Button = %GraphicsToggleBtn
@onready var _biome_card: PanelContainer = %BiomeCard
@onready var _map_title_plate: PanelContainer = %MapTitlePlate
@onready var _carousel_top_groove: PanelContainer = %CarouselTopGroove
@onready var _carousel_count_label: Label = %CarouselCountLabel
@onready var _terrain_preview: SectorRadar = %TerrainPreviewRadar
@onready var _biome_grid: HBoxContainer = %BiomeGrid
@onready var _prev_biome_btn: Button = %PrevBiomeBtn
@onready var _next_biome_btn: Button = %NextBiomeBtn
@onready var _biome_title: Label = %BiomeTitle
@onready var _biome_subtitle: Label = %BiomeSubtitle
@onready var _options_banner: PanelContainer = %OptionsBanner
@onready var _options_columns: GridContainer = %OptionsColumns
@onready var _citadel_info_title: Label = %CitadelInfoTitle
@onready var _citadel_commander: Label = %CitadelCommander
@onready var _citadel_preview_3d: UnitPreview3D = %CitadelPreview3D
@onready var _citadel_wheel: CitadelWheelControl = %CitadelWheel
@onready var _back_btn: Button = %BackButton
@onready var _launch_btn: Button = %LaunchButton


class _FactionGlyphIcon extends Control:
	var faction_id: int = 0:
		set(v):
			faction_id = v
			queue_redraw()
	var fill_color: Color = Color(0.18, 0.88, 0.32):
		set(v):
			fill_color = v
			queue_redraw()
	var active: bool = true:
		set(v):
			active = v
			queue_redraw()

	func _draw() -> void:
		if not active:
			return
		var c := size * 0.5
		var r: float = minf(size.x, size.y) * 0.36
		draw_circle(c, r, fill_color)
		draw_arc(c, r, 0.0, TAU, 20, Color(0.03, 0.06, 0.24, 0.95), 2.0, true)
		var fid: int = posmod(faction_id, 4)
		var hi := Color(1.0, 1.0, 1.0, 0.92)
		if fid == 0:
			# Ironworks gear hub
			draw_arc(c, r * 0.55, 0.0, TAU, 12, hi, 2.2, true)
			draw_circle(c, r * 0.24, hi)
		elif fid == 1:
			# Biosphere tri-lobe pods
			for k in range(3):
				var a: float = -PI * 0.5 + float(k) * (TAU / 3.0)
				draw_circle(c + Vector2(cos(a), sin(a)) * (r * 0.42), r * 0.26, hi)
		elif fid == 2:
			# Aetherium swept delta chevron
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, -r * 0.65),
				c + Vector2(r * 0.58, r * 0.48),
				c + Vector2(0, r * 0.16),
				c + Vector2(-r * 0.58, r * 0.48),
			]), hi)
		else:
			# Rustbelt heavy ring collar
			draw_rect(Rect2(c - Vector2(r * 0.46, r * 0.46), Vector2(r * 0.92, r * 0.92)), hi, false, 2.4)
			draw_circle(c, r * 0.22, hi)


func _ready() -> void:
	GameSession.load_settings()
	_load_prototype_fonts()
	if ClassDB.class_exists(&"LLSimBridge"):
		_preview_sim = ClassDB.instantiate(&"LLSimBridge")
		add_child(_preview_sim)
		if _preview_sim.has_method("load_data"):
			_preview_sim.load_data(ProjectSettings.globalize_path("res://data"))

	_init_default_config()
	_build_player_slot_rows()
	_build_citadel_selectors()
	_build_biome_grid()
	_build_segmented_options()

	_bot_modal = BotRosterModal.new()
	add_child(_bot_modal)
	_bot_modal.bot_selected.connect(_on_bot_roster_selected)

	_config_modal = MatchConfigModalScript.new()
	add_child(_config_modal)
	_config_modal.config_updated.connect(_on_config_modal_updated)

	_apply_fonts_recursive(self)
	UIThemeFX.install_backdrop(self, "setup")
	UIThemeFX.apply_to(self, Color(0.68, 0.80, 0.96, 0.96))

	_setup_badge_btn.text = "HOTSEAT SETUP" if _is_hotseat else "GAME SETUP"
	UIThemeFX.apply_candy_pill_button(_setup_badge_btn, Color(0.20, 0.72, 0.42), Color(1.0, 1.0, 1.0), false)
	_setup_custom_map_dropdown()
	_setup_max_players_dropdown()
	_setup_invite_friends_button()
	AudioController.play_menu_music(get_tree())
	UIThemeFX.apply_candy_pill_button(_graphics_toggle_btn, Color(0.32, 0.42, 0.60))
	UIThemeFX.apply_textured_action_button(_back_btn, Color(0.78, 0.20, 0.22), Color(1.0, 1.0, 1.0))
	UIThemeFX.apply_textured_action_button(_launch_btn, Color(0.20, 0.70, 0.46), Color(1.0, 1.0, 1.0))

	_map_title_plate.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.055, 0.075, 0.145, 0.94), Color(0.56, 0.68, 0.86, 0.95), 4, 8.0, 4.0))
	_map_title_plate.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_map_title_plate.tooltip_text = "Click to cycle Map Terrain Archetype"
	_map_title_plate.gui_input.connect(func(ev: InputEvent):
		if not _can_edit_match_options():
			return
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_clear_custom_map_selection()
			var cur_mt: int = int(_config.get("map_type", 0))
			var next_mt: int = -1 if cur_mt == MAP_TYPE_NAMES.size() - 1 else (0 if cur_mt < 0 else cur_mt + 1)
			_config["map_type"] = next_mt
			_push_online_host_settings({"map_type": next_mt})
			_refresh_sector_controls()
	)
	_map_title_plate.mouse_entered.connect(func():
		if not _can_edit_match_options():
			return
		_map_title_plate.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.10, 0.15, 0.26, 0.96), Color(0.74, 0.88, 1.0, 1.0), 4, 8.0, 4.0))
	)
	_map_title_plate.mouse_exited.connect(func():
		_map_title_plate.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.055, 0.075, 0.145, 0.94), Color(0.56, 0.68, 0.86, 0.95), 4, 8.0, 4.0))
	)
	_carousel_top_groove.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.055, 0.075, 0.145, 0.94), Color(0.46, 0.58, 0.76, 0.90), 4, 10.0, 3.0))
	_options_banner.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.28, 0.36, 0.52, 0.96), Color(0.78, 0.88, 1.0, 0.98), 4, 12.0, 2.0))

	_graphics_toggle_btn.pressed.connect(_on_graphics_toggle)
	_geothermal_toggle_btn.pressed.connect(_on_geothermal_toggle)
	_config_btn.pressed.connect(_on_configuration_pressed)
	_prev_biome_btn.pressed.connect(func():
		if not _can_edit_match_options():
			return
		var count: int = GameConstants.PLANETS.size()
		_select_planet(posmod(int(_config["biome_id"]) - 1, count))
	)
	_next_biome_btn.pressed.connect(func():
		if not _can_edit_match_options():
			return
		var count: int = GameConstants.PLANETS.size()
		_select_planet(posmod(int(_config["biome_id"]) + 1, count))
	)
	_back_btn.pressed.connect(_on_back_pressed)
	_launch_btn.pressed.connect(_on_launch_pressed)

	if _is_online:
		var sn := _sn()
		if sn != null:
			if not sn.lobby_state_updated.is_connected(_on_online_lobby_state_updated):
				sn.lobby_state_updated.connect(_on_online_lobby_state_updated)
			if not sn.match_starting.is_connected(_on_online_match_starting):
				sn.match_starting.connect(_on_online_match_starting)
			if not sn.lobby_error.is_connected(_on_online_lobby_error):
				sn.lobby_error.connect(_on_online_lobby_error)
		_sync_from_online_lobby()

	_refresh_all()


func _exit_tree() -> void:
	var sn := _sn()
	if sn == null:
		return
	if sn.lobby_state_updated.is_connected(_on_online_lobby_state_updated):
		sn.lobby_state_updated.disconnect(_on_online_lobby_state_updated)
	if sn.match_starting.is_connected(_on_online_match_starting):
		sn.match_starting.disconnect(_on_online_match_starting)
	if sn.lobby_error.is_connected(_on_online_lobby_error):
		sn.lobby_error.disconnect(_on_online_lobby_error)


func _sn() -> Node:
	return get_node_or_null("/root/SteamNet")


func _setup_invite_friends_button() -> void:
	if _max_players_opt == null:
		return
	var header := _max_players_opt.get_parent()
	if header == null:
		return
	_invite_friends_btn = Button.new()
	_invite_friends_btn.name = "InviteFriendsBtn"
	_invite_friends_btn.text = "INVITE FRIENDS"
	_invite_friends_btn.custom_minimum_size = Vector2(158, 36)
	_invite_friends_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_invite_friends_btn.focus_mode = Control.FOCUS_NONE
	_invite_friends_btn.add_theme_font_size_override("font_size", 12)
	if _font_bold != null:
		_invite_friends_btn.add_theme_font_override("font", _font_bold)
	UIThemeFX.apply_candy_pill_button(_invite_friends_btn, Color(0.18, 0.62, 0.86), Color(1.0, 1.0, 1.0))
	var sn := _sn()
	_invite_friends_btn.visible = _is_online and sn != null and not sn.lan_mode and sn.steam_available
	_invite_friends_btn.tooltip_text = "Open Steam Overlay to invite friends directly into this lobby"
	_invite_friends_btn.pressed.connect(func() -> void:
		var sn_i := _sn()
		if sn_i != null and sn_i.has_method("open_steam_invite_dialog"):
			sn_i.open_steam_invite_dialog()
	)
	header.add_child(_invite_friends_btn)
	header.move_child(_invite_friends_btn, _max_players_opt.get_index())


func _setup_max_players_dropdown() -> void:
	if _config_btn == null:
		return
	var header := _config_btn.get_parent()
	if header == null:
		return
	_max_players_opt = OptionButton.new()
	_max_players_opt.name = "MaxPlayersOption"
	_max_players_opt.custom_minimum_size = Vector2(168, 36)
	_max_players_opt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_max_players_opt.focus_mode = Control.FOCUS_NONE
	_max_players_opt.add_theme_font_size_override("font_size", 12)
	if _font_bold != null:
		_max_players_opt.add_theme_font_override("font", _font_bold)
	for count in range(2, GameConstants.MAX_PLAYERS + 1):
		_max_players_opt.add_item("MAX PLAYERS: %d" % count, count)
	_max_players_opt.visible = _is_online
	UIThemeFX.apply_candy_pill_button(_max_players_opt, Color(0.24, 0.46, 0.78), Color(1.0, 1.0, 1.0))
	var popup := _max_players_opt.get_popup()
	if popup != null:
		var pop_sb := StyleBoxFlat.new()
		pop_sb.bg_color = Color(0.06, 0.09, 0.17, 0.98)
		pop_sb.border_color = Color(0.54, 0.72, 0.96, 0.95)
		pop_sb.set_border_width_all(2)
		pop_sb.set_corner_radius_all(6)
		pop_sb.content_margin_left = 8
		pop_sb.content_margin_right = 8
		pop_sb.content_margin_top = 6
		pop_sb.content_margin_bottom = 6
		popup.add_theme_stylebox_override("panel", pop_sb)
		popup.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
		popup.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
		if _font_bold != null:
			popup.add_theme_font_override("font", _font_bold)
		popup.add_theme_font_size_override("font_size", 13)
	_max_players_opt.item_selected.connect(_on_max_players_selected)
	header.add_child(_max_players_opt)
	header.move_child(_max_players_opt, _config_btn.get_index())


func _on_max_players_selected(index: int) -> void:
	if not _is_online or not _is_online_host:
		return
	var sn := _sn()
	if sn == null or _max_players_opt == null:
		return
	var chosen: int = _max_players_opt.get_item_id(index)
	sn.set_max_players(chosen)


func _can_edit_match_options() -> bool:
	return (not _is_online) or _is_online_host


func _can_manage_bots() -> bool:
	return (not _is_online) or _is_online_host


func _is_human_peer_slot(slot_idx: int) -> bool:
	if not _is_online:
		return false
	var players: Array = _config.get("players", [])
	if slot_idx < 0 or slot_idx >= players.size():
		return false
	return int(players[slot_idx].get("steam_id", 0)) != 0


func _is_local_online_slot(slot_idx: int) -> bool:
	if not _is_online:
		return false
	var sn := _sn()
	if sn == null:
		return false
	var players: Array = _config.get("players", [])
	if slot_idx < 0 or slot_idx >= players.size():
		return false
	var sid: int = int(players[slot_idx].get("steam_id", 0))
	return sid != 0 and sid == int(sn.local_steam_id)


func _can_edit_slot_identity(slot_idx: int) -> bool:
	var players: Array = _config.get("players", [])
	if slot_idx < 0 or slot_idx >= players.size():
		return false
	if int(players[slot_idx].get("kind", 2)) == 2:
		return false
	if not _is_online:
		return true
	if _is_local_online_slot(slot_idx):
		return true
	if _is_online_host and not _is_human_peer_slot(slot_idx):
		return true
	return false


func _push_online_host_settings(patch: Dictionary) -> void:
	if not _is_online or not _is_online_host:
		return
	var sn := _sn()
	if sn != null:
		sn.update_host_settings(patch)


func _push_online_slot_identity(slot_idx: int) -> void:
	if not _is_online:
		return
	var sn := _sn()
	if sn == null:
		return
	var players: Array = _config.get("players", [])
	if slot_idx < 0 or slot_idx >= players.size():
		return
	var p: Dictionary = players[slot_idx]
	sn.set_slot_config(
		slot_idx,
		int(p.get("faction_id", 0)),
		int(p.get("color_id", 0)),
		int(p.get("team", 0)),
		true
	)


func _sync_from_online_lobby() -> void:
	if not _is_online:
		return
	var sn := _sn()
	if sn == null or sn.current_lobby_id == 0:
		return
	_is_online_host = bool(sn.is_host)
	var s: Dictionary = sn.lobby_settings
	if not s.is_empty():
		_config["biome_id"] = clampi(int(s.get("biome_id", _config.get("biome_id", 0))), 0, GameConstants.PLANETS.size() - 1)
		_config["map_type"] = int(s.get("map_type", _config.get("map_type", 0)))
		_config["world_size"] = float(s.get("world_size", _config.get("world_size", 144.0)))
		_config["wind_mode"] = int(s.get("wind_mode", _config.get("wind_mode", 1)))
		_config["turn_time_sec"] = int(s.get("turn_time_sec", _config.get("turn_time_sec", 60)))
		_config["fog_enabled"] = bool(s.get("fog_enabled", _config.get("fog_enabled", true)))
		_config["treaty_rounds"] = int(s.get("treaty_rounds", _config.get("treaty_rounds", 0)))
		_config["enable_5e_units"] = bool(s.get("enable_5e_units", false))
		_config["geothermal_vents"] = bool(s.get("geothermal_vents", false))
		_config["shield_panel_destruction"] = bool(s.get("shield_panel_destruction", false))
		_config["destructible_shield_pylons"] = bool(s.get("destructible_shield_pylons", false))
		_config["enable_redundancy_hub"] = bool(s.get("enable_redundancy_hub", false))
		_config["see_enemy_health"] = bool(s.get("see_enemy_health", false))
		var ov_raw: Variant = s.get("unit_overrides", {})
		_config["unit_overrides"] = (ov_raw as Dictionary).duplicate(true) if ov_raw is Dictionary else {}
		var bid: int = int(_config["biome_id"])
		var count: int = GameConstants.PLANETS.size()
		if bid < _carousel_offset:
			_carousel_offset = bid
		elif bid >= _carousel_offset + VISIBLE_PLANET_CARDS:
			_carousel_offset = bid - VISIBLE_PLANET_CARDS + 1
		_carousel_offset = clampi(_carousel_offset, 0, maxi(0, count - VISIBLE_PLANET_CARDS))

	var rlist: Array = sn.lobby_roster
	if not rlist.is_empty():
		var plist: Array = []
		for i in range(GameConstants.MAX_PLAYERS):
			if i < rlist.size():
				var r: Dictionary = rlist[i]
				var sid: int = int(r.get("steam_id", 0))
				var k: int = 0 if sid != 0 else int(r.get("kind", 2))
				plist.append({
					"name": str(r.get("name", "OPEN SLOT %d" % (i + 1))),
					"kind": k,
					"steam_id": sid,
					"faction_id": int(r.get("faction_id", i % 4)),
					"color_id": int(r.get("color_id", i % LIVERIES.size())),
					"team": int(r.get("team", i % GameConstants.TEAM_SHAPES.size())),
					"bot_skill": int(r.get("bot_skill", 1)),
				})
			else:
				plist.append({
					"name": "OPEN SLOT %d" % (i + 1),
					"kind": 2,
					"steam_id": 0,
					"faction_id": i % 4,
					"color_id": i % LIVERIES.size(),
					"team": i % GameConstants.TEAM_SHAPES.size(),
					"bot_skill": 1,
				})
		_config["players"] = plist

	var my_slot: int = sn.get_local_roster_slot()
	if not _is_online_host:
		if my_slot >= 0:
			_selected_slot_idx = my_slot
	else:
		if not _can_edit_slot_identity(_selected_slot_idx):
			_selected_slot_idx = my_slot if my_slot >= 0 else 0


func _on_online_lobby_state_updated(_settings: Dictionary, _roster: Array) -> void:
	if not _is_online:
		return
	_sync_from_online_lobby()
	_refresh_all()


func _on_online_lobby_error(msg: String) -> void:
	if not _is_online:
		return
	push_warning("[MatchSetup] Online lobby error: %s" % msg)
	var sn := _sn()
	if sn == null or sn.current_lobby_id == 0:
		GameSession.transition_to_scene(get_tree(), "res://scenes/ui/OnlineLobby.tscn", 0.24, 0.24)


func _on_online_match_starting(match_config: Dictionary) -> void:
	if _online_launching or GameSession.is_transitioning(get_tree()):
		return
	_online_launching = true
	_launch_btn.disabled = true
	var voice_path := "res://assets/audio/voice/launching_game.wav"
	if not ResourceLoader.exists(voice_path) and ResourceLoader.exists("res://assets/audio/voice/launching_game.mp3"):
		voice_path = "res://assets/audio/voice/launching_game.mp3"
	AudioController.play_global_voice_cue(get_tree(), voice_path, "launch_confirm", 0.92)
	GameSession.set_match_config(match_config)
	get_tree().root.set_meta("match_config", match_config.duplicate(true))
	GameSession.ultra_sdfgi = bool(_config.get("ultra_sdfgi", GameSession.ultra_sdfgi))
	GameSession.transition_to_scene(get_tree(), "res://scenes/MainScene.tscn", 0.28, 0.28)


func _set_option_row_locked(row: Control, locked: bool) -> void:
	if row == null:
		return
	var seg_btns_var: Variant = row.get("_seg_buttons")
	if seg_btns_var is Array:
		for b_var in (seg_btns_var as Array):
			if b_var is Button:
				var btn := b_var as Button
				btn.disabled = locked
				btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if locked else Control.CURSOR_POINTING_HAND
	row.modulate = Color(0.76, 0.80, 0.88, 0.86) if locked else Color(1.0, 1.0, 1.0, 1.0)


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
		var f: Font = _font_display if sz >= 16 else (_font_bold if sz >= 12 else _font_semi)
		if f != null:
			lbl.add_theme_font_override("font", f)
	elif node is Button:
		var btn := node as Button
		btn.focus_mode = Control.FOCUS_NONE
		var sz: int = btn.get_theme_font_size("font_size")
		var f: Font = _font_display if sz >= 14 else _font_bold
		if f != null:
			btn.add_theme_font_override("font", f)
	for child in node.get_children():
		_apply_fonts_recursive(child)


func _init_default_config() -> void:
	var ultra: bool = GameSession.ultra_sdfgi
	var sn := _sn()
	_is_online = (sn != null and sn.current_lobby_id != 0)
	_is_online_host = (_is_online and bool(sn.is_host))
	var hotseat: bool = false if _is_online else bool(get_tree().root.get_meta("setup_preset_hotseat", false))
	_is_hotseat = hotseat
	var feat_fac: int = int(get_tree().root.get_meta("featured_faction", 0)) % 4
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var init_seed: int = rng.randi_range(100000, 999999)

	var plist: Array = []
	for i in range(GameConstants.MAX_PLAYERS):
		var k: int = 0 if i == 0 else (0 if (hotseat and i == 1) else (1 if i == 1 else 2))
		var b_tier: int = clampi(i * 2, 0, 9)
		var pname: String = "COMMANDER" if i == 0 else ("COMMANDER 2" if (hotseat and i == 1) else String(GameConstants.BOT_ROSTER[b_tier]["name"]))
		plist.append({
			"name": pname,
			"kind": k,
			"steam_id": 0,
			"faction_id": (feat_fac + i) % 4,
			"color_id": i % LIVERIES.size(),
			"team": i % GameConstants.TEAM_SHAPES.size(),
			"bot_skill": b_tier,
		})

	var init_custom: String = ""
	if not _is_online and not GameSession.custom_map_path.is_empty() and FileAccess.file_exists(GameSession.custom_map_path):
		init_custom = GameSession.custom_map_path

	_config = {
		"seed": init_seed,
		"biome_id": 0,
		"map_type": int(GameConstants.PLANETS[0]["map_type"]),
		"world_size": 144.0,
		"custom_map_path": init_custom,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"fog_enabled": true,
		"treaty_rounds": 0,
		"enable_5e_units": GameSession.enable_5e_units,
		"geothermal_vents": GameSession.geothermal_vents,
		"shield_panel_destruction": GameSession.shield_panel_destruction,
		"destructible_shield_pylons": GameSession.destructible_shield_pylons,
		"enable_redundancy_hub": GameSession.enable_redundancy_hub,
		"see_enemy_health": GameSession.see_enemy_health,
		"unit_overrides": GameSession.unit_overrides.duplicate(true),
		"ultra_sdfgi": ultra,
		"players": plist,
	}
	if _is_online:
		_sync_from_online_lobby()


func _build_player_slot_rows() -> void:
	for child in _slots_vbox.get_children():
		child.queue_free()
	_slot_controls.clear()

	for i in range(GameConstants.MAX_PLAYERS):
		var row_wrap := Control.new()
		row_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_wrap.custom_minimum_size = Vector2(0, 42)

		var hbox := HBoxContainer.new()
		hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hbox.add_theme_constant_override("separation", 0)
		row_wrap.add_child(hbox)

		# 1. Left circular FACTION socket
		var fac_socket := PanelContainer.new()
		fac_socket.custom_minimum_size = Vector2(44, 42)
		var fac_circle_sb := StyleBoxFlat.new()
		fac_circle_sb.bg_color = Color(0.06, 0.08, 0.15, 0.96)
		fac_circle_sb.border_color = Color(0.50, 0.62, 0.80, 0.95)
		fac_circle_sb.set_border_width_all(2)
		fac_circle_sb.set_corner_radius_all(22)
		fac_circle_sb.content_margin_left = 2
		fac_circle_sb.content_margin_right = 2
		fac_circle_sb.content_margin_top = 2
		fac_circle_sb.content_margin_bottom = 2
		fac_socket.add_theme_stylebox_override("panel", fac_circle_sb)
		hbox.add_child(fac_socket)

		var fac_btn := Button.new()
		fac_btn.flat = true
		fac_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fac_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		fac_btn.focus_mode = Control.FOCUS_NONE
		fac_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		fac_socket.add_child(fac_btn)

		var fac_glyph := _FactionGlyphIcon.new()
		fac_glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fac_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fac_btn.add_child(fac_glyph)

		# Horizontal wire 1
		var wire1 := Control.new()
		wire1.custom_minimum_size = Vector2(18, 42)
		wire1.draw.connect(func():
			var cy: float = wire1.size.y * 0.5
			var col: Color = fac_btn.get_meta("wire_color", Color(0.52, 0.64, 0.82, 0.92))
			wire1.draw_line(Vector2(0, cy), Vector2(wire1.size.x, cy), col, 3.0)
		)
		hbox.add_child(wire1)

		# 2. Center PLAYER NAME bar / ADD BOT pill / Empty capsule
		var name_btn := Button.new()
		name_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_btn.custom_minimum_size = Vector2(0, 36)
		name_btn.add_theme_font_size_override("font_size", 15)
		hbox.add_child(name_btn)

		# Small optional Bot-Tier & Remove pills inside active Bot/extra rows cleanly on right end
		var bot_cfg_btn := Button.new()
		bot_cfg_btn.custom_minimum_size = Vector2(64, 30)
		bot_cfg_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bot_cfg_btn.add_theme_font_size_override("font_size", 11)
		bot_cfg_btn.text = "ROSTER"
		hbox.add_child(bot_cfg_btn)

		var remove_btn := Button.new()
		remove_btn.custom_minimum_size = Vector2(32, 30)
		remove_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		remove_btn.add_theme_font_size_override("font_size", 12)
		remove_btn.text = "X"
		hbox.add_child(remove_btn)

		# Horizontal wire 2
		var wire2 := Control.new()
		wire2.custom_minimum_size = Vector2(18, 42)
		wire2.draw.connect(func():
			var cy: float = wire2.size.y * 0.5
			var col: Color = fac_btn.get_meta("wire_color", Color(0.52, 0.64, 0.82, 0.92))
			wire2.draw_line(Vector2(0, cy), Vector2(wire2.size.x, cy), col, 3.0)
		)
		hbox.add_child(wire2)

		# 3. Right square TEAM shape socket
		var team_socket := PanelContainer.new()
		team_socket.custom_minimum_size = Vector2(44, 42)
		hbox.add_child(team_socket)

		var team_btn := Button.new()
		team_btn.flat = true
		team_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		team_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		team_btn.focus_mode = Control.FOCUS_NONE
		team_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		team_socket.add_child(team_btn)

		var team_icon := TeamShapeIcon.new()
		team_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		team_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		team_btn.add_child(team_icon)

		var idx := i
		fac_btn.pressed.connect(func():
			if _can_edit_slot_identity(idx):
				_selected_slot_idx = idx
				_cycle_player_faction(idx)
		)
		name_btn.pressed.connect(func():
			var k: int = int(_config["players"][idx]["kind"])
			if k == 2:
				if not _can_manage_bots():
					return
				_selected_slot_idx = idx
				_cycle_player_kind(idx)
			elif _can_edit_slot_identity(idx):
				_selected_slot_idx = idx
				_refresh_slots()
		)
		bot_cfg_btn.pressed.connect(func():
			if not _can_manage_bots() or _is_human_peer_slot(idx):
				return
			_selected_slot_idx = idx
			_open_bot_roster_for_slot(idx)
		)
		remove_btn.pressed.connect(func():
			if not _can_manage_bots() or _is_human_peer_slot(idx):
				return
			if idx > 0 and (_is_online or _active_player_count() > 2):
				if _is_online:
					var sn_r := _sn()
					if sn_r != null:
						sn_r.set_slot_open(idx)
				else:
					_config["players"][idx]["kind"] = 2
					if _selected_slot_idx == idx:
						_selected_slot_idx = 0
					_refresh_slots()
		)
		team_btn.pressed.connect(func():
			if _can_edit_slot_identity(idx):
				_selected_slot_idx = idx
				_cycle_player_team(idx)
		)

		_slots_vbox.add_child(row_wrap)
		_slot_controls.append({
			"row": row_wrap,
			"fac_btn": fac_btn,
			"fac_glyph": fac_glyph,
			"wire1": wire1,
			"wire2": wire2,
			"name_btn": name_btn,
			"bot_cfg_btn": bot_cfg_btn,
			"remove_btn": remove_btn,
			"team_socket": team_socket,
			"team_btn": team_btn,
			"team_icon": team_icon,
		})


func _build_citadel_selectors() -> void:
	if _citadel_wheel != null:
		_citadel_wheel.color_picked.connect(func(c_idx: int):
			if not _can_edit_slot_identity(_selected_slot_idx):
				return
			if not _is_color_taken(c_idx, _selected_slot_idx):
				_config["players"][_selected_slot_idx]["color_id"] = c_idx
				if _is_online:
					_push_online_slot_identity(_selected_slot_idx)
				else:
					_refresh_slots()
		)
		_citadel_wheel.faction_picked.connect(func(f_idx: int):
			if not _can_edit_slot_identity(_selected_slot_idx):
				return
			_config["players"][_selected_slot_idx]["faction_id"] = f_idx
			if _is_online:
				_push_online_slot_identity(_selected_slot_idx)
			else:
				_refresh_slots()
		)


func _select_planet(bid: int) -> void:
	if not _can_edit_match_options():
		return
	_clear_custom_map_selection()
	var count: int = GameConstants.PLANETS.size()
	var safe_bid: int = clampi(bid, 0, count - 1)
	_config["biome_id"] = safe_bid
	if safe_bid < _carousel_offset:
		_carousel_offset = safe_bid
	elif safe_bid >= _carousel_offset + VISIBLE_PLANET_CARDS:
		_carousel_offset = safe_bid - VISIBLE_PLANET_CARDS + 1
	_carousel_offset = clampi(_carousel_offset, 0, maxi(0, count - VISIBLE_PLANET_CARDS))
	_push_online_host_settings({"biome_id": safe_bid})
	_refresh_sector_controls()


func _setup_custom_map_dropdown() -> void:
	if _config_btn == null:
		return
	var header := _config_btn.get_parent()
	if header == null:
		return
	_custom_map_opt = OptionButton.new()
	_custom_map_opt.name = "CustomMapOption"
	_custom_map_opt.custom_minimum_size = Vector2(188, 36)
	_custom_map_opt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_custom_map_opt.focus_mode = Control.FOCUS_NONE
	_custom_map_opt.add_theme_font_size_override("font_size", 12)
	if _font_bold != null:
		_custom_map_opt.add_theme_font_override("font", _font_bold)
	UIThemeFX.apply_candy_pill_button(_custom_map_opt, Color(0.28, 0.44, 0.74), Color(1.0, 1.0, 1.0))
	var pop := _custom_map_opt.get_popup()
	if pop != null:
		var pop_sb := StyleBoxFlat.new()
		pop_sb.bg_color = Color(0.06, 0.09, 0.17, 0.98)
		pop_sb.border_color = Color(0.54, 0.72, 0.96, 0.95)
		pop_sb.set_border_width_all(2)
		pop_sb.set_corner_radius_all(6)
		pop.add_theme_stylebox_override("panel", pop_sb)
		pop.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
		if _font_bold != null:
			pop.add_theme_font_override("font", _font_bold)
		pop.add_theme_font_size_override("font_size", 12)
	_custom_map_opt.item_selected.connect(_on_custom_map_selected)
	header.add_child(_custom_map_opt)
	header.move_child(_custom_map_opt, _config_btn.get_index())
	_populate_custom_map_dropdown()


func _populate_custom_map_dropdown() -> void:
	if _custom_map_opt == null:
		return
	_custom_map_opt.clear()
	_custom_maps_cache = GameSession.list_custom_maps()
	_custom_map_opt.add_item("MAP: PROCEDURAL", 0)
	var cur_path: String = str(_config.get("custom_map_path", ""))
	var sel_idx: int = 0
	for i in range(_custom_maps_cache.size()):
		var entry: Dictionary = _custom_maps_cache[i]
		var nm: String = String(entry["name"]).substr(0, 18)
		var ws_i: int = int(round(float(entry.get("world_size", 144.0))))
		_custom_map_opt.add_item("CUSTOM: %s (%du)" % [nm, ws_i], i + 1)
		if String(entry["path"]) == cur_path:
			sel_idx = i + 1
	_custom_map_opt.select(sel_idx)
	_custom_map_opt.visible = not _is_online
	_custom_map_opt.tooltip_text = "Choose a procedural sector or a custom map forged in Map Editor"


func _clear_custom_map_selection() -> void:
	if not str(_config.get("custom_map_path", "")).is_empty() or not GameSession.custom_map_path.is_empty():
		_config["custom_map_path"] = ""
		GameSession.clear_custom_map_path()
		if _custom_map_opt != null and _custom_map_opt.item_count > 0:
			_custom_map_opt.select(0)
		_preview_sig = ""


func _on_custom_map_selected(idx: int) -> void:
	if not _can_edit_match_options():
		return
	if idx <= 0 or (idx - 1) >= _custom_maps_cache.size():
		_config["custom_map_path"] = ""
		GameSession.clear_custom_map_path()
	else:
		var entry: Dictionary = _custom_maps_cache[idx - 1]
		var map_path: String = String(entry["path"])
		_config["custom_map_path"] = map_path
		_config["biome_id"] = int(entry.get("biome_id", 0))
		_config["world_size"] = float(entry.get("world_size", 144.0))
		GameSession.set_custom_map_path(map_path)
	_preview_sig = ""
	_refresh_sector_controls()


func _build_biome_grid() -> void:
	for child in _biome_grid.get_children():
		child.queue_free()
	_biome_buttons.clear()
	for b in GameConstants.PLANETS:
		var bid: int = int(b["id"])
		var mtype: int = int(b["map_type"])
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.custom_minimum_size = Vector2(106, 106)
		btn.tooltip_text = "%s (%s) — %s" % [String(b["name"]), String(b["terrain"]), String(b["sub"])]

		var thumb := SectorRadar.new()
		thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		thumb.offset_left = 4
		thumb.offset_top = 4
		thumb.offset_right = -4
		thumb.offset_bottom = -4
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(thumb)

		var lbl := Label.new()
		lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		lbl.offset_top = -18
		lbl.offset_bottom = -2
		lbl.text = String(b["name"])
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.96))
		lbl.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.14, 0.98))
		lbl.add_theme_constant_override("outline_size", 4)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(lbl)

		btn.pressed.connect(func():
			_select_planet(bid)
		)
		_biome_grid.add_child(btn)
		_biome_buttons.append(btn)

		_pending_thumbs.append([thumb, bid, mtype])

	_fill_thumbs_deferred()


var _pending_thumbs: Array = []


func _fill_thumbs_deferred() -> void:
	# One thumbnail per frame so the setup screen opens instantly (no multi-second stall).
	var jobs: Array = _pending_thumbs.duplicate()
	_pending_thumbs.clear()
	for job in jobs:
		await get_tree().process_frame
		var thumb: SectorRadar = job[0]
		if not is_instance_valid(thumb):
			continue
		var bid: int = int(job[1])
		var mtype: int = int(job[2])
		var cached: Dictionary = _load_thumb_cache(bid)
		if not cached.is_empty():
			thumb.set_static_preview_images(cached["h"], cached["l"], cached["v"], 144.0, bid)
		elif _preview_sim != null and _preview_sim.has_method("start_match"):
			_preview_sim.start_match({
				"seed": 71000 + bid * 137, "biome_id": bid, "map_type": mtype,
				"world_size": 144.0, "wind_mode": 1, "turn_time_sec": 60, "fog_enabled": false, "treaty_rounds": 0,
				"players": [
					{"name": "P1", "kind": 0, "faction_id": 0, "color_id": 0, "team": 0},
					{"name": "P2", "kind": 1, "faction_id": 1, "color_id": 1, "team": 1},
				],
			})
			var h_img: Image = _preview_sim.get_height_fog_image().duplicate()
			var l_img: Image = _preview_sim.get_liquid_image().duplicate()
			var vents: Variant = _preview_sim.get_vents()
			thumb.set_static_preview_images(h_img, l_img, vents, 144.0, bid)
			_save_thumb_cache(bid, h_img, l_img, vents)


const THUMB_CACHE_VERSION := 1


func _thumb_cache_path(bid: int) -> String:
	var dll_t: int = FileAccess.get_modified_time("res://bin/libll_sim.windows.release.x86_64.dll")
	return "user://thumb_cache_v%d_%d_p%d.bin" % [THUMB_CACHE_VERSION, dll_t, bid]


func _pack_img(img: Image) -> Dictionary:
	return {"w": img.get_width(), "h": img.get_height(), "f": int(img.get_format()), "d": img.get_data()}


func _unpack_img(d: Dictionary) -> Image:
	return Image.create_from_data(int(d["w"]), int(d["h"]), false, int(d["f"]) as Image.Format, d["d"])


func _load_thumb_cache(bid: int) -> Dictionary:
	var path: String = _thumb_cache_path(bid)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var data: Variant = f.get_var()
	if typeof(data) != TYPE_DICTIONARY or not data.has("h") or not data.has("l") or not data.has("v"):
		return {}
	return {"h": _unpack_img(data["h"]), "l": _unpack_img(data["l"]), "v": data["v"]}


func _save_thumb_cache(bid: int, h_img: Image, l_img: Image, vents: Variant) -> void:
	var f := FileAccess.open(_thumb_cache_path(bid), FileAccess.WRITE)
	if f == null:
		return
	f.store_var({"h": _pack_img(h_img), "l": _pack_img(l_img), "v": vents})


func _build_segmented_options() -> void:
	for c in _options_columns.get_children():
		c.queue_free()

	_opt_clock = SegmentedOptionRowScript.new()
	_opt_clock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_clock.setup("CLOCK", [
		{"text": "OFF", "value": 0},
		{"text": "30s", "value": 30},
		{"text": "60s", "value": 60},
	], 2, _font_display, _font_bold)
	_opt_clock.option_selected.connect(func(_i: int, val: Variant):
		if not _can_edit_match_options():
			return
		_config["turn_time_sec"] = int(val)
		_push_online_host_settings({"turn_time_sec": int(val)})
	)
	_options_columns.add_child(_opt_clock)

	_opt_size = SegmentedOptionRowScript.new()
	_opt_size.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_size.setup("SIZE", [
		{"text": "84u", "value": 84.0},
		{"text": "108u", "value": 108.0},
		{"text": "144u", "value": 144.0},
		{"text": "192u", "value": 192.0},
		{"text": "240u", "value": 240.0},
	], 2, _font_display, _font_bold)
	_opt_size.option_selected.connect(func(_i: int, val: Variant):
		if not _can_edit_match_options():
			return
		_clear_custom_map_selection()
		_config["world_size"] = float(val)
		_push_online_host_settings({"world_size": float(val)})
		_refresh_sector_controls()
	)
	_options_columns.add_child(_opt_size)

	_opt_wind = SegmentedOptionRowScript.new()
	_opt_wind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_wind.setup("WIND", [
		{"text": "CALM", "value": 0},
		{"text": "LIGHT", "value": 1},
		{"text": "GALE", "value": 2},
	], 1, _font_display, _font_bold)
	_opt_wind.option_selected.connect(func(_i: int, val: Variant):
		if not _can_edit_match_options():
			return
		_config["wind_mode"] = int(val)
		_push_online_host_settings({"wind_mode": int(val)})
	)
	_options_columns.add_child(_opt_wind)

	_opt_treaty = SegmentedOptionRowScript.new()
	_opt_treaty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_treaty.setup("TREATY", [
		{"text": "OFF", "value": 0},
		{"text": "3G", "value": 3},
		{"text": "5G", "value": 5},
		{"text": "10G", "value": 10},
	], 0, _font_display, _font_bold)
	_opt_treaty.option_selected.connect(func(_i: int, val: Variant):
		if not _can_edit_match_options():
			return
		_config["treaty_rounds"] = int(val)
		_push_online_host_settings({"treaty_rounds": int(val)})
	)
	_options_columns.add_child(_opt_treaty)

	_opt_fog = SegmentedOptionRowScript.new()
	_opt_fog.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_fog.setup("FOG", [
		{"text": "REVEALED", "value": false},
		{"text": "FOG OF WAR", "value": true},
	], 1, _font_display, _font_bold)
	_opt_fog.option_selected.connect(func(_i: int, val: Variant):
		if not _can_edit_match_options():
			return
		_config["fog_enabled"] = bool(val)
		_push_online_host_settings({"fog_enabled": bool(val)})
	)
	_options_columns.add_child(_opt_fog)

	_opt_map_type = SegmentedOptionRowScript.new()
	_opt_map_type.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_map_type.setup("MAP TYPE", [
		{"text": "BASINS", "value": 0},
		{"text": "ISLANDS", "value": 1},
		{"text": "CANYONS", "value": 2},
		{"text": "CALDERA", "value": 3},
		{"text": "MESAS", "value": 4},
		{"text": "RANDOM", "value": -1},
	], 0, _font_display, _font_bold)
	_opt_map_type.option_selected.connect(func(_i: int, val: Variant):
		if not _can_edit_match_options():
			return
		_clear_custom_map_selection()
		_config["map_type"] = int(val)
		_push_online_host_settings({"map_type": int(val)})
		_refresh_sector_controls()
	)
	_options_columns.add_child(_opt_map_type)


func _active_player_count() -> int:
	var c: int = 0
	for p in _config["players"]:
		if int(p["kind"]) != 2:
			c += 1
	return c


func _is_color_taken(color_idx: int, exclude_slot: int) -> bool:
	var players: Array = _config["players"]
	for i in range(players.size()):
		if i == exclude_slot:
			continue
		if int(players[i]["kind"]) != 2 and int(players[i]["color_id"]) == color_idx:
			return true
	return false


func _first_free_color(exclude_slot: int) -> int:
	for ci in range(LIVERIES.size()):
		if not _is_color_taken(ci, exclude_slot):
			return ci
	return exclude_slot % LIVERIES.size()


func _cycle_player_kind(idx: int) -> void:
	if not _can_manage_bots():
		return
	var p: Dictionary = _config["players"][idx]
	var cur: int = int(p["kind"])
	if cur == 2:
		if _is_online:
			_open_bot_roster_for_slot(idx)
			return
		if _is_hotseat:
			p["kind"] = 0
			p["name"] = "COMMANDER %d" % (idx + 1)
			if _is_color_taken(int(p["color_id"]), idx):
				p["color_id"] = _first_free_color(idx)
			_refresh_slots()
		else:
			p["kind"] = 1
			var tier: int = clampi(int(p.get("bot_skill", 2)), 0, GameConstants.BOT_ROSTER.size() - 1)
			p["name"] = String(GameConstants.BOT_ROSTER[tier]["name"])
			if _is_color_taken(int(p["color_id"]), idx):
				p["color_id"] = _first_free_color(idx)
			_refresh_slots()
			_open_bot_roster_for_slot(idx)
		return
	if _is_online:
		return
	var nxt: int = 2
	if _active_player_count() <= 2:
		nxt = 1 if cur == 0 else 0
	p["kind"] = nxt
	if nxt == 0:
		p["name"] = "COMMANDER %d" % (idx + 1)
	elif nxt == 1:
		var tier: int = clampi(int(p.get("bot_skill", 2)), 0, GameConstants.BOT_ROSTER.size() - 1)
		p["name"] = String(GameConstants.BOT_ROSTER[tier]["name"])
	_refresh_slots()


func _open_bot_roster_for_slot(idx: int) -> void:
	if not _can_manage_bots():
		return
	_bot_modal_slot = idx
	if _bot_modal != null:
		_bot_modal.open_for_slot(idx)


func _on_bot_roster_selected(tier: int, bot_name: String) -> void:
	if not _can_manage_bots():
		return
	if _is_online:
		var sn := _sn()
		if sn != null and _bot_modal_slot > 0:
			sn.set_slot_bot(_bot_modal_slot, tier, bot_name)
			_selected_slot_idx = _bot_modal_slot
		return
	if _bot_modal_slot >= 0 and _bot_modal_slot < _config["players"].size():
		_config["players"][_bot_modal_slot]["kind"] = 1
		_config["players"][_bot_modal_slot]["bot_skill"] = tier
		_config["players"][_bot_modal_slot]["name"] = bot_name
		if _is_color_taken(int(_config["players"][_bot_modal_slot]["color_id"]), _bot_modal_slot):
			_config["players"][_bot_modal_slot]["color_id"] = _first_free_color(_bot_modal_slot)
		_selected_slot_idx = _bot_modal_slot
		_refresh_slots()


func _cycle_player_faction(idx: int) -> void:
	if not _can_edit_slot_identity(idx):
		return
	_config["players"][idx]["faction_id"] = (int(_config["players"][idx]["faction_id"]) + 1) % FACTIONS.size()
	if _is_online:
		_push_online_slot_identity(idx)
	else:
		_refresh_slots()


func _cycle_player_team(idx: int) -> void:
	if not _can_edit_slot_identity(idx):
		return
	_config["players"][idx]["team"] = (int(_config["players"][idx]["team"]) + 1) % GameConstants.TEAM_SHAPES.size()
	if _is_online:
		_push_online_slot_identity(idx)
	else:
		_refresh_slots()


func _on_graphics_toggle() -> void:
	_config["ultra_sdfgi"] = not bool(_config["ultra_sdfgi"])
	var ultra: bool = bool(_config["ultra_sdfgi"])
	GameSession.ultra_sdfgi = ultra
	GameSession.save_settings()
	get_tree().root.set_meta("ultra_sdfgi", ultra)
	_refresh_sector_controls()


func _on_geothermal_toggle() -> void:
	if not _can_edit_match_options():
		return
	var geo: bool = GameSession.toggle_geothermal_vents()
	_config["geothermal_vents"] = geo
	_push_online_host_settings({"geothermal_vents": geo})
	_refresh_sector_controls()


func _on_configuration_pressed() -> void:
	if not _can_edit_match_options() or _config_modal == null:
		return
	var players: Array = _config.get("players", [])
	var fid: int = 0
	if _selected_slot_idx >= 0 and _selected_slot_idx < players.size():
		fid = int(players[_selected_slot_idx].get("faction_id", 0)) % FACTIONS.size()
	_config_modal.open_modal(fid)


func _on_config_modal_updated() -> void:
	if not _can_edit_match_options():
		return
	_config["geothermal_vents"] = GameSession.geothermal_vents
	_config["enable_5e_units"] = GameSession.enable_5e_units
	_config["shield_panel_destruction"] = GameSession.shield_panel_destruction
	_config["destructible_shield_pylons"] = GameSession.destructible_shield_pylons
	_config["enable_redundancy_hub"] = GameSession.enable_redundancy_hub
	_config["see_enemy_health"] = GameSession.see_enemy_health
	_config["unit_overrides"] = GameSession.unit_overrides.duplicate(true)
	_push_online_host_settings({
		"geothermal_vents": GameSession.geothermal_vents,
		"enable_5e_units": GameSession.enable_5e_units,
		"shield_panel_destruction": GameSession.shield_panel_destruction,
		"destructible_shield_pylons": GameSession.destructible_shield_pylons,
		"enable_redundancy_hub": GameSession.enable_redundancy_hub,
		"see_enemy_health": GameSession.see_enemy_health,
		"unit_overrides": GameSession.unit_overrides.duplicate(true),
	})
	_refresh_sector_controls()


func _refresh_all() -> void:
	_refresh_slots()
	_refresh_sector_controls()


func _make_commander_bar_style(bg: Color, is_selected: bool, is_hover: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lightened(0.16) if is_hover else bg
	sb.border_color = Color(0.92, 0.99, 1.0, 1.0) if is_selected else Color(0.02, 0.05, 0.20, 0.92)
	sb.set_border_width_all(3 if is_selected else 2)
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_right = 4
	sb.corner_radius_bottom_left = 4
	sb.shadow_color = Color(0.75, 0.95, 1.0, 0.65) if is_selected else Color(0.01, 0.02, 0.14, 0.55)
	sb.shadow_size = 6 if is_selected else 2
	return sb


func _refresh_slots() -> void:
	var players: Array = _config["players"]
	var shown_add_pill: bool = false
	var active_total: int = _active_player_count()
	var sn := _sn()
	var can_bots: bool = _can_manage_bots()
	var max_online_p: int = int(sn.lobby_settings.get("max_players", GameConstants.MAX_PLAYERS)) if (_is_online and sn != null) else GameConstants.MAX_PLAYERS

	for i in range(GameConstants.MAX_PLAYERS):
		var p: Dictionary = players[i]
		var ui: Dictionary = _slot_controls[i]
		var kind: int = int(p["kind"])
		var liv: Dictionary = LIVERIES[int(p["color_id"]) % LIVERIES.size()]
		var f_id: int = int(p["faction_id"]) % FACTIONS.size()
		var t_id: int = posmod(int(p["team"]), GameConstants.TEAM_SHAPES.size())
		var is_sel: bool = (i == _selected_slot_idx)
		var wire_col: Color = liv["emissive"] if kind != 2 else Color(0.50, 0.62, 0.80, 0.92)
		var can_edit_row: bool = _can_edit_slot_identity(i)
		var is_human_peer: bool = _is_human_peer_slot(i)
		var is_local_me: bool = _is_local_online_slot(i)

		var fac_btn: Button = ui["fac_btn"]
		fac_btn.set_meta("wire_color", wire_col)
		fac_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_edit_row else Control.CURSOR_ARROW
		ui["wire1"].queue_redraw()
		ui["wire2"].queue_redraw()

		var fg: _FactionGlyphIcon = ui["fac_glyph"]
		fg.faction_id = f_id
		fg.fill_color = liv["emissive"]
		fg.active = (kind != 2)

		var name_btn: Button = ui["name_btn"]
		var bot_cfg_btn: Button = ui["bot_cfg_btn"]
		var remove_btn: Button = ui["remove_btn"]
		var team_socket: PanelContainer = ui["team_socket"]
		var team_btn: Button = ui["team_btn"]
		var team_icon: TeamShapeIcon = ui["team_icon"]
		team_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_edit_row else Control.CURSOR_ARROW

		if kind != 2:
			var bar_col: Color = liv["emissive"] * 0.82
			if _is_online:
				var base_name: String = String(p["name"])
				if is_human_peer:
					if is_local_me and not base_name.contains("(YOU)") and not base_name.contains("(HOST)"):
						name_btn.text = "%s (YOU)" % base_name
					else:
						name_btn.text = base_name
				else:
					name_btn.text = "BOT: %s" % base_name
			else:
				name_btn.text = String(p["name"]) if kind == 0 else ("BOT: %s" % String(p["name"]))
			name_btn.disabled = false
			name_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_edit_row else Control.CURSOR_ARROW
			name_btn.add_theme_stylebox_override("normal", _make_commander_bar_style(bar_col, is_sel, false))
			name_btn.add_theme_stylebox_override("hover", _make_commander_bar_style(bar_col, is_sel, can_edit_row))
			name_btn.add_theme_stylebox_override("pressed", _make_commander_bar_style(bar_col, is_sel or can_edit_row, false))
			name_btn.add_theme_color_override("font_color", Color(1, 1, 1))
			name_btn.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.18, 0.96))
			name_btn.add_theme_constant_override("outline_size", 4)

			bot_cfg_btn.visible = (kind == 1 and can_bots and not is_human_peer)
			if bot_cfg_btn.visible:
				var b_tier: int = clampi(int(p["bot_skill"]), 0, GameConstants.BOT_ROSTER.size() - 1)
				var tier_col: Color = GameConstants.BOT_ROSTER[b_tier]["color"]
				UIThemeFX.apply_candy_pill_button(bot_cfg_btn, tier_col * 0.85)
				bot_cfg_btn.text = "T%d" % (b_tier + 1)

			remove_btn.visible = (can_bots and i > 0 and not is_human_peer and (_is_online or active_total > 2))
			if remove_btn.visible:
				UIThemeFX.apply_candy_pill_button(remove_btn, Color(0.84, 0.16, 0.22))

			team_socket.add_theme_stylebox_override("panel", UIThemeFX.make_tile_frame(liv["emissive"], is_sel, false))
			team_icon.visible = true
			team_icon.shape_id = t_id
			team_icon.fill_color = liv["emissive"]
		else:
			bot_cfg_btn.visible = false
			remove_btn.visible = false
			team_socket.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.06, 0.08, 0.15, 0.94), Color(0.50, 0.62, 0.80, 0.94), 4, 2.0, 2.0))
			team_icon.visible = false
			var empty_sb := UIThemeFX.make_recessed_well(Color(0.06, 0.08, 0.15, 0.92), Color(0.42, 0.54, 0.72, 0.88), 14, 8.0, 2.0)
			if can_bots and not shown_add_pill and (not _is_online or i < max_online_p):
				shown_add_pill = true
				name_btn.disabled = false
				name_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				name_btn.text = "ADD COMMANDER" if _is_hotseat else "ADD BOT"
				UIThemeFX.apply_candy_pill_button(name_btn, Color(0.32, 0.58, 0.88), Color(1.0, 1.0, 1.0))
			elif _is_online and i < max_online_p:
				name_btn.disabled = not can_bots
				name_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_bots else Control.CURSOR_ARROW
				name_btn.text = "OPEN FOR PLAYER..."
				name_btn.add_theme_stylebox_override("normal", empty_sb)
				name_btn.add_theme_stylebox_override("disabled", empty_sb)
				name_btn.add_theme_stylebox_override("hover", UIThemeFX.make_candy_pill_style(Color(0.32, 0.52, 0.80), true) if can_bots else empty_sb)
				name_btn.add_theme_stylebox_override("pressed", UIThemeFX.make_candy_pill_style(Color(0.24, 0.42, 0.68), false, true) if can_bots else empty_sb)
				name_btn.add_theme_color_override("font_color", Color(0.58, 0.70, 0.86, 0.82))
				name_btn.add_theme_color_override("font_disabled_color", Color(0.52, 0.64, 0.80, 0.72))
			else:
				name_btn.disabled = not can_bots
				name_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_bots else Control.CURSOR_ARROW
				name_btn.text = ""
				name_btn.add_theme_stylebox_override("normal", empty_sb)
				name_btn.add_theme_stylebox_override("disabled", empty_sb)
				name_btn.add_theme_stylebox_override("hover", UIThemeFX.make_candy_pill_style(Color(0.32, 0.52, 0.80), true) if can_bots else empty_sb)
				name_btn.add_theme_stylebox_override("pressed", UIThemeFX.make_candy_pill_style(Color(0.24, 0.42, 0.68), false, true) if can_bots else empty_sb)

	if _is_online and sn != null and not _is_online_host:
		var my_slot: int = sn.get_local_roster_slot()
		if my_slot >= 0 and my_slot < players.size():
			_selected_slot_idx = my_slot
	elif int(players[_selected_slot_idx]["kind"]) == 2:
		_selected_slot_idx = 0
	var p_sel: Dictionary = players[_selected_slot_idx]
	var f0_id: int = int(p_sel["faction_id"]) % FACTIONS.size()
	var f0: Dictionary = FACTIONS[f0_id]
	var c0_id: int = int(p_sel["color_id"]) % LIVERIES.size()
	var l0: Dictionary = LIVERIES[c0_id]
	_citadel_info_title.text = "SLOT %d // %s" % [_selected_slot_idx + 1, f0["code"]]
	_citadel_info_title.add_theme_color_override("font_color", l0["emissive"])
	_citadel_commander.text = String(f0["commander"])
	if _citadel_wheel != null:
		var taken_arr: Array[bool] = []
		for ci in range(LIVERIES.size()):
			taken_arr.append(_is_color_taken(ci, _selected_slot_idx))
		_citadel_wheel.taken_colors = taken_arr
		_citadel_wheel.selected_color = c0_id
		_citadel_wheel.selected_faction = f0_id
	if _citadel_preview_3d != null:
		_citadel_preview_3d.set_preview_unit(0, f0_id, l0["primary"])

	# Dynamically theme Setup header badge & Launch button to active commander's chosen livery color
	var theme_slot: int = _selected_slot_idx if (_is_online and not _is_online_host) else 0
	var p0_cid: int = posmod(int(players[theme_slot]["color_id"]), LIVERIES.size())
	if p0_cid != _last_p0_color_id:
		_last_p0_color_id = p0_cid
		var p0_liv: Dictionary = LIVERIES[p0_cid]
		var p0_btn_col: Color = (p0_liv["primary"] as Color).lerp(p0_liv["emissive"] as Color, 0.72)
		UIThemeFX.apply_candy_pill_button(_setup_badge_btn, p0_btn_col, Color(1.0, 1.0, 1.0), false)
		if _can_edit_match_options():
			UIThemeFX.apply_textured_action_button(_launch_btn, p0_btn_col, Color(1.0, 1.0, 1.0))
		else:
			UIThemeFX.apply_textured_action_button(_launch_btn, Color(0.28, 0.36, 0.48), Color(0.84, 0.90, 0.98))

	# Online lobby header badge & Start/Leave labels
	if _is_online and sn != null:
		var lname: String = str(sn.lobby_settings.get("lobby_name", "SECTOR LOBBY")).strip_edges()
		if lname.length() > 16:
			lname = lname.substr(0, 15) + "…"
		var mode_tag: String = "LAN" if sn.lan_mode else "STEAM"
		if _is_online_host:
			_setup_badge_btn.text = "HOSTING // %s" % lname.to_upper()
			_setup_badge_btn.tooltip_text = "HOSTING %s LOBBY #%d | MOD HASH: %s | Players can join — only Host can change options" % [mode_tag, sn.current_lobby_id, sn.local_mod_hash]
			_launch_btn.text = "START"
			_launch_btn.disabled = _online_launching
			_launch_btn.tooltip_text = "Launch online match for all connected players"
		else:
			_setup_badge_btn.text = "ONLINE // %s" % lname.to_upper()
			_setup_badge_btn.tooltip_text = "JOINED %s LOBBY #%d | MOD HASH: %s | Only Host can change match options" % [mode_tag, sn.current_lobby_id, sn.local_mod_hash]
			_launch_btn.text = "WAIT HOST"
			_launch_btn.disabled = true
			_launch_btn.tooltip_text = "Waiting for Host to launch match"
		_back_btn.text = "LEAVE"
		_back_btn.tooltip_text = "Leave online lobby and return to lobby browser"
	else:
		_setup_badge_btn.text = "HOTSEAT SETUP" if _is_hotseat else "GAME SETUP"
		_setup_badge_btn.tooltip_text = ""
		_launch_btn.text = "START"
		_launch_btn.disabled = false
		_launch_btn.tooltip_text = ""
		_back_btn.text = "CANCEL"
		_back_btn.tooltip_text = ""


func _refresh_sector_controls() -> void:
	var can_edit: bool = _can_edit_match_options()
	if _max_players_opt != null:
		_max_players_opt.visible = _is_online
		if _is_online:
			var sn_mp := _sn()
			var mp_val: int = clampi(int(sn_mp.lobby_settings.get("max_players", 8)) if sn_mp != null else 8, 2, GameConstants.MAX_PLAYERS)
			var mp_idx: int = _max_players_opt.get_item_index(mp_val)
			if mp_idx >= 0 and _max_players_opt.selected != mp_idx:
				_max_players_opt.select(mp_idx)
			_max_players_opt.disabled = not can_edit
			_max_players_opt.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_edit else Control.CURSOR_ARROW
			_max_players_opt.tooltip_text = "Set maximum players allowed in this lobby (2–8)" if can_edit else "Maximum players (Host Only)"
	var count: int = GameConstants.PLANETS.size()
	var bid: int = clampi(int(_config["biome_id"]), 0, count - 1)
	var biome: Dictionary = GameConstants.PLANETS[bid]
	var raw_mt: int = int(_config.get("map_type", 0))
	var mtype: int = -1 if raw_mt < 0 else clampi(raw_mt, 0, MAP_TYPE_NAMES.size() - 1)
	_config["map_type"] = mtype
	var mtype_label: String = "RANDOM" if mtype < 0 else MAP_TYPE_NAMES[mtype]
	var ws: float = float(_config["world_size"])
	var custom_path: String = str(_config.get("custom_map_path", ""))
	if not custom_path.is_empty() and FileAccess.file_exists(custom_path):
		var cname: String = custom_path.get_file().get_basename().replace("_", " ").to_upper()
		for entry in _custom_maps_cache:
			if String(entry["path"]) == custom_path:
				cname = String(entry["name"])
				bid = clampi(int(entry.get("biome_id", bid)), 0, count - 1)
				ws = float(entry.get("world_size", ws))
				_config["biome_id"] = bid
				_config["world_size"] = ws
				break
		_biome_title.text = "CUSTOM // %s" % cname
		_biome_subtitle.text = "%du CUSTOM MAP" % int(round(ws))
	else:
		_biome_title.text = "%s // %s" % [String(biome["name"]), mtype_label]
		_biome_subtitle.text = "%du SECTOR" % int(round(ws))
	if _custom_map_opt != null:
		_custom_map_opt.visible = not _is_online
		UIThemeFX.apply_candy_pill_button(_custom_map_opt, Color(0.18, 0.68, 0.46) if not custom_path.is_empty() else Color(0.28, 0.44, 0.74), Color(1.0, 1.0, 1.0))

	_map_title_plate.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_edit else Control.CURSOR_ARROW
	_map_title_plate.tooltip_text = "Click to cycle Map Terrain Archetype" if can_edit else "Map Terrain Archetype (Host Only)"
	_prev_biome_btn.disabled = not can_edit
	_next_biome_btn.disabled = not can_edit

	var win_end: int = mini(count, _carousel_offset + VISIBLE_PLANET_CARDS)
	_carousel_count_label.text = "WORLDS %d-%d / %d" % [_carousel_offset + 1, win_end, count]
	for i in range(_biome_buttons.size()):
		var btn: Button = _biome_buttons[i]
		btn.visible = (i >= _carousel_offset and i < win_end)
		btn.disabled = not can_edit
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_edit else Control.CURSOR_ARROW
		var is_sel: bool = (i == bid)
		var vent_c: Color = GameConstants.PLANETS[i]["vent"]
		var norm_tile := UIThemeFX.make_tile_frame(vent_c, is_sel, false)
		btn.add_theme_stylebox_override("normal", norm_tile)
		btn.add_theme_stylebox_override("disabled", norm_tile)
		btn.add_theme_stylebox_override("hover", UIThemeFX.make_tile_frame(vent_c, is_sel, true) if can_edit else norm_tile)
		btn.add_theme_stylebox_override("pressed", UIThemeFX.make_tile_frame(vent_c, true, true) if can_edit else norm_tile)

	if _opt_clock != null:
		_opt_clock.set_selected_value(int(_config["turn_time_sec"]))
		_set_option_row_locked(_opt_clock, not can_edit)
	if _opt_wind != null:
		_opt_wind.set_selected_value(int(_config["wind_mode"]))
		_set_option_row_locked(_opt_wind, not can_edit)
	if _opt_fog != null:
		_opt_fog.set_selected_value(bool(_config["fog_enabled"]))
		_set_option_row_locked(_opt_fog, not can_edit)
	if _opt_size != null:
		_opt_size.set_selected_value(ws)
		_set_option_row_locked(_opt_size, not can_edit)
	if _opt_treaty != null:
		_opt_treaty.set_selected_value(int(_config["treaty_rounds"]))
		_set_option_row_locked(_opt_treaty, not can_edit)
	if _opt_map_type != null:
		_opt_map_type.set_selected_value(mtype)
		_set_option_row_locked(_opt_map_type, not can_edit)

	var geo: bool = bool(_config.get("geothermal_vents", GameSession.geothermal_vents))
	_geothermal_toggle_btn.disabled = not can_edit
	_geothermal_toggle_btn.text = "ENERGY SOURCE: %s" % ("GEOTHERMAL" if geo else "POOLS")
	UIThemeFX.apply_candy_pill_button(_geothermal_toggle_btn, Color(0.86, 0.42, 0.14) if geo else Color(0.50, 0.28, 0.78))

	var ov_count: int = 0
	if _is_online and not _is_online_host:
		var ov_d: Variant = _config.get("unit_overrides", {})
		if ov_d is Dictionary:
			for u_id in (ov_d as Dictionary).keys():
				var fields: Variant = (ov_d as Dictionary)[u_id]
				if fields is Dictionary:
					ov_count += (fields as Dictionary).size()
		if bool(_config.get("shield_panel_destruction", false)):
			ov_count += 1
		if bool(_config.get("destructible_shield_pylons", false)):
			ov_count += 1
		if bool(_config.get("geothermal_vents", false)):
			ov_count += 1
		if bool(_config.get("enable_5e_units", false)):
			ov_count += 1
		if bool(_config.get("enable_redundancy_hub", false)):
			ov_count += 1
		if bool(_config.get("see_enemy_health", false)):
			ov_count += 1
	else:
		ov_count = GameSession.get_unit_override_count()
		if GameSession.shield_panel_destruction:
			ov_count += 1
		if GameSession.destructible_shield_pylons:
			ov_count += 1
		if GameSession.geothermal_vents:
			ov_count += 1
		if GameSession.enable_5e_units:
			ov_count += 1
		if GameSession.enable_redundancy_hub:
			ov_count += 1
		if GameSession.see_enemy_health:
			ov_count += 1
	_config_btn.disabled = not can_edit
	if can_edit:
		_config_btn.text = "CONFIGURATION (%d)" % ov_count if ov_count > 0 else "CONFIGURATION"
		_config_btn.tooltip_text = "Configure unit stats, rules, and match options"
	else:
		_config_btn.text = "CONFIG (%d) [HOST]" % ov_count if ov_count > 0 else "CONFIG [HOST ONLY]"
		_config_btn.tooltip_text = "Only the Host can modify match configuration"
	UIThemeFX.apply_candy_pill_button(_config_btn, Color(0.86, 0.54, 0.14) if ov_count > 0 else Color(0.22, 0.54, 0.84))

	var ultra: bool = bool(_config["ultra_sdfgi"])
	_graphics_toggle_btn.text = "GRAPHICS: ULTRA" if ultra else "GRAPHICS: HIGH"
	UIThemeFX.apply_candy_pill_button(_graphics_toggle_btn, Color(0.18, 0.72, 0.44) if ultra else Color(0.32, 0.42, 0.60))

	_refresh_live_terrain_preview()


func _refresh_live_terrain_preview() -> void:
	if _preview_sim == null or _terrain_preview == null:
		return
	var custom_path: String = str(_config.get("custom_map_path", ""))
	var bid: int = clampi(int(_config["biome_id"]), 0, GameConstants.PLANETS.size() - 1)
	var raw_mt: int = int(_config.get("map_type", int(GameConstants.PLANETS[bid]["map_type"])))
	var ws: float = float(_config.get("world_size", 144.0))
	var geo_val: bool = bool(_config.get("geothermal_vents", GameSession.geothermal_vents))
	var sig: String = "theme_%d_mt_%d_ws_%d_geo_%d_cmp_%s" % [bid, raw_mt, int(round(ws)), 1 if geo_val else 0, custom_path]
	if sig == _preview_sig:
		return
	_preview_sig = sig
	var preview_mt: int = posmod(bid * 3 + 1, MAP_TYPE_NAMES.size()) if raw_mt < 0 else clampi(raw_mt, 0, MAP_TYPE_NAMES.size() - 1)
	var pcfg := {
		"seed": 71000 + bid * 137 + (555 if raw_mt < 0 else 0),
		"biome_id": bid,
		"map_type": preview_mt,
		"world_size": ws,
		"fog_enabled": false,
		"geothermal_vents": geo_val,
	}
	if not custom_path.is_empty() and FileAccess.file_exists(custom_path):
		pcfg["custom_map_path"] = ProjectSettings.globalize_path(custom_path)
	_preview_sim.start_match(pcfg)
	var ms_p: Dictionary = _preview_sim.get_match_state()
	_terrain_preview.set_static_preview_images(
		_preview_sim.get_height_fog_image(),
		_preview_sim.get_liquid_image(),
		_preview_sim.get_vents(),
		float(ms_p.get("world_size", ws)),
		int(ms_p.get("biome_id", bid))
	)


func _on_back_pressed() -> void:
	if GameSession.is_transitioning(get_tree()):
		return
	if _is_online:
		var sn := _sn()
		if sn != null:
			sn.leave_lobby()
		get_tree().root.set_meta("setup_preset_online", false)
		GameSession.transition_to_scene(get_tree(), "res://scenes/ui/OnlineLobby.tscn", 0.24, 0.24)
		return
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MainMenu.tscn", 0.24, 0.24)


func _on_launch_pressed() -> void:
	if GameSession.is_transitioning(get_tree()):
		return
	if _is_online:
		if not _is_online_host or _online_launching:
			return
		var sn := _sn()
		if sn == null:
			return
		sn.update_host_settings({
			"biome_id": int(_config.get("biome_id", 0)),
			"map_type": int(_config.get("map_type", 0)),
			"world_size": float(_config.get("world_size", 144.0)),
			"wind_mode": int(_config.get("wind_mode", 1)),
			"turn_time_sec": int(_config.get("turn_time_sec", 60)),
			"fog_enabled": bool(_config.get("fog_enabled", true)),
			"treaty_rounds": int(_config.get("treaty_rounds", 0)),
			"enable_5e_units": GameSession.enable_5e_units,
			"geothermal_vents": GameSession.geothermal_vents,
			"shield_panel_destruction": GameSession.shield_panel_destruction,
			"destructible_shield_pylons": GameSession.destructible_shield_pylons,
			"enable_redundancy_hub": GameSession.enable_redundancy_hub,
			"see_enemy_health": GameSession.see_enemy_health,
			"unit_overrides": GameSession.unit_overrides.duplicate(true),
		})
		sn.launch_online_match()
		return
	_launch_btn.disabled = true
	var voice_path := "res://assets/audio/voice/launching_game.wav"
	if not ResourceLoader.exists(voice_path) and ResourceLoader.exists("res://assets/audio/voice/launching_game.mp3"):
		voice_path = "res://assets/audio/voice/launching_game.mp3"
	AudioController.play_global_voice_cue(get_tree(), voice_path, "launch_confirm", 0.92)
	_config["enable_5e_units"] = GameSession.enable_5e_units
	_config["geothermal_vents"] = GameSession.geothermal_vents
	_config["shield_panel_destruction"] = GameSession.shield_panel_destruction
	_config["destructible_shield_pylons"] = GameSession.destructible_shield_pylons
	_config["enable_redundancy_hub"] = GameSession.enable_redundancy_hub
	_config["see_enemy_health"] = GameSession.see_enemy_health
	var launch_cfg: Dictionary = _config.duplicate(true)
	if int(launch_cfg.get("map_type", 0)) < 0:
		launch_cfg["map_type"] = randi() % MAP_TYPE_NAMES.size()
	GameSession.match_config = launch_cfg
	GameSession.ultra_sdfgi = bool(_config.get("ultra_sdfgi", false))
	GameSession.transition_to_scene(get_tree(), "res://scenes/MainScene.tscn", 0.30, 0.30)
