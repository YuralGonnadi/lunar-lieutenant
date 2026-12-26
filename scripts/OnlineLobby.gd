extends Control

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"

const MAP_SIZES := [108.0, 144.0, 192.0]
const TREATY_VALS := [0, 3, 5, 10]
const FACTION_NAMES := ["IRONWORKS", "BIOSPHERE", "AETHERIUM", "RUSTBELT"]

var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null
var _bot_modal: BotRosterModal = null
var _bot_modal_slot: int = 1

var _host_public: bool = true
var _host_max_players: int = 8
var _host_biome: int = 0
var _host_world_size: float = 144.0
var _host_treaty: int = 0
var _host_fog: bool = true
var _entering_setup: bool = false

@onready var _steam_status_label: Label = %SteamStatusLabel
@onready var _mod_hash_label: Label = %ModHashLabel
@onready var _error_label: Label = %ErrorLabel
@onready var _back_btn: Button = %BackButton

@onready var _browse_host_hbox: HBoxContainer = %BrowseHostHBox
@onready var _lobby_list_vbox: VBoxContainer = %LobbyListVBox
@onready var _lobby_count_label: Label = %LobbyCountLabel
@onready var _refresh_btn: Button = %RefreshButton
@onready var _lan_ip_edit: LineEdit = %LanIpEdit
@onready var _join_lan_btn: Button = %JoinLanButton

@onready var _lobby_name_edit: LineEdit = %LobbyNameEdit
@onready var _vis_btn: Button = %VisibilityButton
@onready var _max_players_btn: Button = %MaxPlayersButton
@onready var _biome_btn: Button = %BiomeButton
@onready var _size_btn: Button = %SizeButton
@onready var _treaty_btn: Button = %TreatyButton
@onready var _fog_btn: Button = %FogButton
@onready var _create_btn: Button = %CreateLobbyButton
@onready var _host_lan_btn: Button = %HostLanButton

@onready var _room_hbox: HBoxContainer = %RoomHBox
@onready var _room_title_label: Label = %RoomTitleLabel
@onready var _room_meta_label: Label = %RoomMetaLabel
@onready var _roster_vbox: VBoxContainer = %RosterVBox
@onready var _room_biome_btn: Button = %RoomBiomeButton
@onready var _room_size_btn: Button = %RoomSizeButton
@onready var _room_treaty_btn: Button = %RoomTreatyButton
@onready var _room_fog_btn: Button = %RoomFogButton
@onready var _leave_lobby_btn: Button = %LeaveLobbyButton
@onready var _launch_match_btn: Button = %LaunchMatchButton


func _sn() -> Node:
	return get_node_or_null("/root/SteamNet")


func _ready() -> void:
	_load_fonts()
	_bot_modal = BotRosterModal.new()
	add_child(_bot_modal)
	_bot_modal.bot_selected.connect(func(tier: int, bname: String) -> void:
		var sn_cb := _sn()
		if sn_cb != null:
			sn_cb.set_slot_bot(_bot_modal_slot, tier, bname)
	)
	_apply_fonts_recursive(self)
	UIThemeFX.install_backdrop(self, "lobby")
	UIThemeFX.apply_to(self, Color(0.68, 0.80, 0.96, 0.96))
	UIThemeFX.apply_candy_pill_button(_back_btn, Color(0.32, 0.42, 0.60))
	UIThemeFX.apply_candy_pill_button(_refresh_btn, Color(0.32, 0.56, 0.84))
	UIThemeFX.apply_candy_pill_button(_vis_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_max_players_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_biome_btn, Color(0.28, 0.54, 0.84))
	UIThemeFX.apply_candy_pill_button(_size_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_treaty_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_fog_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_create_btn, Color(0.18, 0.74, 0.38))
	UIThemeFX.apply_candy_pill_button(_host_lan_btn, Color(0.30, 0.56, 0.86))
	UIThemeFX.apply_candy_pill_button(_join_lan_btn, Color(0.30, 0.56, 0.86))
	UIThemeFX.apply_candy_pill_button(_room_biome_btn, Color(0.28, 0.54, 0.84))
	UIThemeFX.apply_candy_pill_button(_room_size_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_room_treaty_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_room_fog_btn, Color(0.34, 0.44, 0.60))
	UIThemeFX.apply_candy_pill_button(_leave_lobby_btn, Color(0.80, 0.20, 0.24))
	UIThemeFX.apply_candy_pill_button(_launch_match_btn, Color(0.18, 0.76, 0.40))

	_back_btn.pressed.connect(_on_back_pressed)
	_refresh_btn.pressed.connect(_on_refresh_pressed)
	_vis_btn.pressed.connect(_on_toggle_visibility)
	_max_players_btn.pressed.connect(_on_cycle_max_players)
	_biome_btn.pressed.connect(_on_cycle_biome)
	_size_btn.pressed.connect(_on_cycle_size)
	_treaty_btn.pressed.connect(_on_cycle_treaty)
	_fog_btn.pressed.connect(_on_toggle_fog)
	_create_btn.pressed.connect(_on_create_lobby_pressed)
	_host_lan_btn.pressed.connect(_on_host_lan_pressed)
	_join_lan_btn.pressed.connect(_on_join_lan_pressed)

	_room_biome_btn.pressed.connect(_on_room_cycle_biome)
	_room_size_btn.pressed.connect(_on_room_cycle_size)
	_room_treaty_btn.pressed.connect(_on_room_cycle_treaty)
	_room_fog_btn.pressed.connect(_on_room_toggle_fog)
	_leave_lobby_btn.pressed.connect(_on_leave_lobby_pressed)
	_launch_match_btn.pressed.connect(_on_launch_match_pressed)

	# Match options (max players, planet, map type, size, clock, wind, treaty, fog, unit config) are now configured live
	# inside the unified Game Setup screen (MatchSetup.tscn) once hosted — hide redundant pre-host buttons cleanly.
	_max_players_btn.visible = false
	_biome_btn.visible = false
	_size_btn.visible = false
	_treaty_btn.visible = false
	_fog_btn.visible = false
	var host_vbox := _vis_btn.get_parent()
	if host_vbox != null:
		var note_lbl := Label.new()
		note_lbl.text = "Max players (2–8), planet, map type, rules, configuration & bot roster are configured live inside Game Setup once hosted."
		note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note_lbl.add_theme_font_size_override("font_size", 14)
		note_lbl.add_theme_color_override("font_color", Color(0.68, 0.80, 0.94))
		host_vbox.add_child(note_lbl)
		host_vbox.move_child(note_lbl, _vis_btn.get_index() + 1)
		_apply_fonts_recursive(note_lbl)

	var sn := _sn()
	if sn != null:
		sn.steam_status_changed.connect(_on_steam_status_changed)
		sn.lobbies_updated.connect(_on_lobbies_updated)
		sn.lobby_joined_ok.connect(_on_lobby_joined_ok)
		sn.lobby_state_updated.connect(_on_lobby_state_updated)
		sn.lobby_error.connect(_on_lobby_error)
		sn.match_starting.connect(_on_match_starting)
		_lobby_name_edit.placeholder_text = "%s's Sector" % sn.local_steam_name
	_refresh_host_form_labels()
	_refresh_header()
	_refresh_view_mode()
	if sn != null and sn.steam_available and sn.current_lobby_id == 0:
		sn.refresh_public_lobbies()


func _exit_tree() -> void:
	var sn := _sn()
	if sn == null:
		return
	if sn.steam_status_changed.is_connected(_on_steam_status_changed):
		sn.steam_status_changed.disconnect(_on_steam_status_changed)
	if sn.lobbies_updated.is_connected(_on_lobbies_updated):
		sn.lobbies_updated.disconnect(_on_lobbies_updated)
	if sn.lobby_joined_ok.is_connected(_on_lobby_joined_ok):
		sn.lobby_joined_ok.disconnect(_on_lobby_joined_ok)
	if sn.lobby_state_updated.is_connected(_on_lobby_state_updated):
		sn.lobby_state_updated.disconnect(_on_lobby_state_updated)
	if sn.lobby_error.is_connected(_on_lobby_error):
		sn.lobby_error.disconnect(_on_lobby_error)
	if sn.match_starting.is_connected(_on_match_starting):
		sn.match_starting.disconnect(_on_match_starting)


func _load_fonts() -> void:
	if ResourceLoader.exists(FONT_DISPLAY_PATH):
		_font_display = load(FONT_DISPLAY_PATH)
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH)
	if ResourceLoader.exists(FONT_SEMI_PATH):
		_font_semi = load(FONT_SEMI_PATH)


func _apply_fonts_recursive(node: Node) -> void:
	if node is Label or node is Button or node is LineEdit:
		var f: Font = _font_semi if _font_semi != null else _font_bold
		if node == _room_title_label or node.name == "TitleLabel":
			f = _font_display if _font_display != null else _font_bold
		elif node is Button:
			f = _font_bold if _font_bold != null else _font_semi
		if f != null:
			node.add_theme_font_override("font", f)
	for c in node.get_children():
		_apply_fonts_recursive(c)


func _refresh_header() -> void:
	var sn := _sn()
	var avail: bool = sn != null and sn.steam_available
	_steam_status_label.text = sn.steam_status_text if sn != null else "STEAMNET UNAVAILABLE"
	_steam_status_label.add_theme_color_override(
		"font_color",
		Color(0.38, 0.96, 0.58) if avail else Color(0.98, 0.52, 0.36)
	)
	_mod_hash_label.text = "MOD HASH: %s (v%s)" % [sn.local_mod_hash if sn != null else "--------", sn.GAME_VERSION if sn != null else "0.2.0"]
	_create_btn.disabled = not avail
	_refresh_btn.disabled = not avail


func _refresh_view_mode() -> void:
	var sn := _sn()
	var in_lobby: bool = sn != null and sn.current_lobby_id != 0
	if in_lobby and not _entering_setup:
		_enter_unified_match_setup()
		return
	_browse_host_hbox.visible = not in_lobby
	_room_hbox.visible = false


func _enter_unified_match_setup() -> void:
	if _entering_setup:
		return
	_entering_setup = true
	get_tree().root.set_meta("setup_preset_hotseat", false)
	get_tree().root.set_meta("setup_preset_online", true)
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MatchSetup.tscn", 0.22, 0.22)


func _refresh_host_form_labels() -> void:
	_vis_btn.text = "VISIBILITY: %s" % ("PUBLIC" if _host_public else "FRIENDS ONLY")
	_max_players_btn.text = "MAX PLAYERS: %d" % _host_max_players
	var pdef: Dictionary = GameConstants.PLANETS[clampi(_host_biome, 0, GameConstants.PLANETS.size() - 1)]
	_biome_btn.text = "PLANET: %s" % String(pdef["name"])
	_size_btn.text = "SECTOR SIZE: %dm" % int(_host_world_size)
	_treaty_btn.text = "TREATY: %s" % ("NONE" if _host_treaty == 0 else ("%d ROUNDS" % _host_treaty))
	_fog_btn.text = "FOG: %s" % ("FOG OF WAR" if _host_fog else "REVEALED")


func _on_steam_status_changed(_avail: bool, _txt: String) -> void:
	_refresh_header()


func _on_lobby_error(msg: String) -> void:
	_error_label.text = "ERROR: %s" % msg
	_error_label.visible = true


func _clear_error() -> void:
	_error_label.text = ""
	_error_label.visible = false


func _on_back_pressed() -> void:
	if GameSession.is_transitioning(get_tree()):
		return
	var sn := _sn()
	if sn != null:
		sn.leave_lobby()
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MainMenu.tscn", 0.24, 0.24)


func _on_refresh_pressed() -> void:
	_clear_error()
	_lobby_count_label.text = "SCANNING STEAM LOBBIES..."
	var sn := _sn()
	if sn != null:
		sn.refresh_public_lobbies()


func _on_toggle_visibility() -> void:
	_host_public = not _host_public
	_refresh_host_form_labels()


func _on_cycle_max_players() -> void:
	_host_max_players = 2 if _host_max_players >= 8 else (_host_max_players + 1)
	_refresh_host_form_labels()


func _on_cycle_biome() -> void:
	_host_biome = (_host_biome + 1) % GameConstants.PLANETS.size()
	_refresh_host_form_labels()


func _on_cycle_size() -> void:
	var idx: int = MAP_SIZES.find(_host_world_size)
	_host_world_size = MAP_SIZES[(idx + 1) % MAP_SIZES.size()]
	_refresh_host_form_labels()


func _on_cycle_treaty() -> void:
	var idx: int = TREATY_VALS.find(_host_treaty)
	_host_treaty = TREATY_VALS[(idx + 1) % TREATY_VALS.size()]
	_refresh_host_form_labels()


func _on_toggle_fog() -> void:
	_host_fog = not _host_fog
	_refresh_host_form_labels()


func _on_create_lobby_pressed() -> void:
	_clear_error()
	var lname: String = _lobby_name_edit.text.strip_edges()
	var mtype: int = int(GameConstants.PLANETS[clampi(_host_biome, 0, GameConstants.PLANETS.size() - 1)]["map_type"])
	var settings := {
		"biome_id": _host_biome,
		"map_type": mtype,
		"world_size": _host_world_size,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"treaty_rounds": _host_treaty,
		"fog_enabled": _host_fog,
		"bot_skill": 1,
		"enable_5e_units": GameSession.enable_5e_units,
		"geothermal_vents": GameSession.geothermal_vents,
		"shield_panel_destruction": GameSession.shield_panel_destruction,
		"destructible_shield_pylons": GameSession.destructible_shield_pylons,
		"enable_redundancy_hub": GameSession.enable_redundancy_hub,
		"see_enemy_health": GameSession.see_enemy_health,
		"unit_overrides": GameSession.unit_overrides.duplicate(true),
	}
	var sn := _sn()
	if sn != null:
		sn.create_lobby(lname, _host_max_players, _host_public, settings)


func _on_host_lan_pressed() -> void:
	_clear_error()
	var lname: String = _lobby_name_edit.text.strip_edges()
	var mtype: int = int(GameConstants.PLANETS[clampi(_host_biome, 0, GameConstants.PLANETS.size() - 1)]["map_type"])
	var settings := {
		"biome_id": _host_biome,
		"map_type": mtype,
		"world_size": _host_world_size,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"treaty_rounds": _host_treaty,
		"fog_enabled": _host_fog,
		"bot_skill": 1,
		"enable_5e_units": GameSession.enable_5e_units,
		"geothermal_vents": GameSession.geothermal_vents,
		"shield_panel_destruction": GameSession.shield_panel_destruction,
		"destructible_shield_pylons": GameSession.destructible_shield_pylons,
		"enable_redundancy_hub": GameSession.enable_redundancy_hub,
		"see_enemy_health": GameSession.see_enemy_health,
		"unit_overrides": GameSession.unit_overrides.duplicate(true),
	}
	var sn := _sn()
	if sn != null:
		sn.host_lan_lobby(lname, _host_max_players, settings)


func _on_join_lan_pressed() -> void:
	_clear_error()
	var sn := _sn()
	if sn != null:
		sn.join_lan_lobby(_lan_ip_edit.text.strip_edges())


func _on_lobbies_updated(lobbies: Array) -> void:
	for c in _lobby_list_vbox.get_children():
		c.queue_free()
	_lobby_count_label.text = "%d PUBLIC SECTOR(S) FOUND" % lobbies.size()
	if lobbies.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No open Lunar Lieutenant lobbies found. Host a public lobby on the right!"
		empty_lbl.add_theme_color_override("font_color", Color(0.68, 0.76, 0.88))
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lobby_list_vbox.add_child(empty_lbl)
		_apply_fonts_recursive(empty_lbl)
		return

	for item in lobbies:
		var lid: int = int(item.get("lobby_id", 0))
		var lname: String = str(item.get("name", "Lunar Sector"))
		var host_name: String = str(item.get("host_name", "Host"))
		var members: int = int(item.get("member_count", 1))
		var max_m: int = int(item.get("max_members", 4))
		var biome_id: int = clampi(int(item.get("biome_id", 0)), 0, GameConstants.PLANETS.size() - 1)
		var pname: String = String(GameConstants.PLANETS[biome_id]["name"])
		var wsize: int = int(item.get("world_size", 144))
		var state_str: String = str(item.get("state", "WAITING"))
		var hash_ok: bool = bool(item.get("hash_match", false))
		var rhash: String = str(item.get("mod_hash", "????"))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)

		var info_lbl := Label.new()
		info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_lbl.text = "%s  |  Host: %s  |  %d/%d  |  %s (%dm)" % [
			lname, host_name, members, max_m, pname, wsize
		]
		info_lbl.add_theme_font_size_override("font_size", 16)
		row.add_child(info_lbl)

		var badge := Label.new()
		badge.text = ("MOD MATCH" if hash_ok else ("MISMATCH:%s" % rhash)) if state_str != "IN_GAME" else "IN GAME"
		badge.add_theme_font_size_override("font_size", 14)
		badge.add_theme_color_override("font_color", Color(0.36, 0.96, 0.58) if (hash_ok and state_str != "IN_GAME") else Color(0.96, 0.42, 0.36))
		row.add_child(badge)

		var join_btn := Button.new()
		join_btn.text = "JOIN"
		join_btn.custom_minimum_size = Vector2(96, 36)
		join_btn.disabled = (not hash_ok) or (state_str == "IN_GAME")
		join_btn.pressed.connect(func():
			_clear_error()
			var sn := _sn()
			if sn != null:
				sn.join_lobby(lid)
		)
		row.add_child(join_btn)

		_lobby_list_vbox.add_child(row)
		_apply_fonts_recursive(row)


func _on_lobby_joined_ok(_lobby_id: int, _is_host_flag: bool) -> void:
	_clear_error()
	_enter_unified_match_setup()


func _on_lobby_state_updated(_settings: Dictionary, _roster: Array) -> void:
	if not _entering_setup:
		_refresh_view_mode()


func _render_room_state() -> void:
	var sn := _sn()
	if sn == null:
		return
	var s: Dictionary = sn.lobby_settings
	var lname: String = str(s.get("lobby_name", "STEAM SECTOR"))
	_room_title_label.text = "%s  [ID: %d]" % [lname.to_upper(), sn.current_lobby_id]
	var biome_id: int = clampi(int(s.get("biome_id", 0)), 0, GameConstants.PLANETS.size() - 1)
	var planet_name: String = String(GameConstants.PLANETS[biome_id]["name"])
	var wsize: int = int(s.get("world_size", 144))
	var treaty: int = int(s.get("treaty_rounds", 0))
	var fog: bool = bool(s.get("fog_enabled", true))
	_room_meta_label.text = "ROLE: %s  |  MOD HASH: %s  |  %s %dm" % [
		"HOST" if sn.is_host else "CLIENT",
		sn.local_mod_hash,
		planet_name,
		wsize,
	]

	_room_biome_btn.text = "PLANET: %s" % planet_name
	_room_size_btn.text = "SECTOR SIZE: %dm" % wsize
	_room_treaty_btn.text = "TREATY: %s" % ("NONE" if treaty == 0 else ("%d ROUNDS" % treaty))
	_room_fog_btn.text = "FOG: %s" % ("FOG OF WAR" if fog else "REVEALED")

	_room_biome_btn.disabled = not sn.is_host
	_room_size_btn.disabled = not sn.is_host
	_room_treaty_btn.disabled = not sn.is_host
	_room_fog_btn.disabled = not sn.is_host
	_launch_match_btn.visible = sn.is_host

	for c in _roster_vbox.get_children():
		c.queue_free()

	for i in range(sn.lobby_roster.size()):
		var r: Dictionary = sn.lobby_roster[i]
		var sid: int = int(r.get("steam_id", 0))
		var kind: int = int(r.get("kind", 2))
		var pname: String = str(r.get("name", "OPEN"))
		var fac_idx: int = clampi(int(r.get("faction_id", i % 4)), 0, FACTION_NAMES.size() - 1)
		var col_idx: int = posmod(int(r.get("color_id", i % 8)), GameConstants.LIVERIES.size())
		var col_dict: Dictionary = GameConstants.LIVERIES[col_idx]
		var col_name: String = String(col_dict["name"])
		var col_em: Color = col_dict["emissive"]
		var team: int = posmod(int(r.get("team", i)), GameConstants.TEAM_SHAPES.size())
		var team_name: String = String(GameConstants.TEAM_SHAPES[team]["name"])
		var is_local: bool = (sid != 0 and sid == sn.local_steam_id)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)

		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(14, 34)
		swatch.color = col_em if kind != 2 else Color(0.2, 0.24, 0.30)
		row.add_child(swatch)

		var t_icon := TeamShapeIcon.new()
		t_icon.custom_minimum_size = Vector2(24, 24)
		t_icon.shape_id = team
		t_icon.fill_color = col_em if kind != 2 else Color(0.3, 0.34, 0.40)
		row.add_child(t_icon)

		var role_tag: String = "HOST" if (i == 0 and sid != 0) else ("HUMAN" if sid != 0 else ("BOT" if kind == 1 else "CLOSED"))
		var name_lbl := Label.new()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text = "SLOT %d [%s]: %s" % [i + 1, role_tag, pname]
		name_lbl.add_theme_font_size_override("font_size", 15)
		row.add_child(name_lbl)

		if is_local:
			var fac_btn := Button.new()
			fac_btn.text = FACTION_NAMES[fac_idx]
			fac_btn.custom_minimum_size = Vector2(124, 34)
			fac_btn.pressed.connect(func():
				sn.set_slot_config(i, (fac_idx + 1) % FACTION_NAMES.size(), col_idx, team, true)
			)
			row.add_child(fac_btn)

			var col_btn := Button.new()
			col_btn.text = col_name
			col_btn.custom_minimum_size = Vector2(102, 34)
			col_btn.pressed.connect(func():
				var next_col: int = col_idx
				for step in range(1, GameConstants.LIVERIES.size() + 1):
					var cand: int = (col_idx + step) % GameConstants.LIVERIES.size()
					if not sn.is_color_taken(cand, i):
						next_col = cand
						break
				sn.set_slot_config(i, fac_idx, next_col, team, true)
			)
			row.add_child(col_btn)

			var team_btn := Button.new()
			team_btn.text = team_name
			team_btn.custom_minimum_size = Vector2(106, 34)
			team_btn.pressed.connect(func():
				sn.set_slot_config(i, fac_idx, col_idx, (team + 1) % GameConstants.TEAM_SHAPES.size(), true)
			)
			row.add_child(team_btn)
		else:
			var info_lbl := Label.new()
			info_lbl.text = "%s / %s / %s" % [FACTION_NAMES[fac_idx], col_name, team_name] if kind != 2 else "EMPTY"
			info_lbl.add_theme_color_override("font_color", Color(0.72, 0.80, 0.90))
			row.add_child(info_lbl)

			if sn.is_host and i > 0 and sid == 0:
				if kind == 1:
					var pick_bot_btn := Button.new()
					pick_bot_btn.text = "PICK BOT"
					pick_bot_btn.custom_minimum_size = Vector2(96, 34)
					pick_bot_btn.pressed.connect(func():
						_bot_modal_slot = i
						_bot_modal.open_for_slot(i)
					)
					row.add_child(pick_bot_btn)

				var bot_btn := Button.new()
				bot_btn.text = "SET OPEN" if kind == 1 else "ADD BOT"
				bot_btn.custom_minimum_size = Vector2(98, 34)
				bot_btn.pressed.connect(func():
					if kind != 1:
						_bot_modal_slot = i
						_bot_modal.open_for_slot(i)
					else:
						sn.toggle_slot_bot(i)
				)
				row.add_child(bot_btn)

		_roster_vbox.add_child(row)
		_apply_fonts_recursive(row)
		UIThemeFX.apply_to(row, Color(0.30, 0.80, 1.0, 0.72))


func _on_room_cycle_biome() -> void:
	var sn := _sn()
	if sn != null:
		var b: int = (int(sn.lobby_settings.get("biome_id", 0)) + 1) % GameConstants.PLANETS.size()
		var mtype: int = int(GameConstants.PLANETS[b]["map_type"])
		sn.update_host_settings({"biome_id": b, "map_type": mtype})


func _on_room_cycle_size() -> void:
	var sn := _sn()
	if sn != null:
		var cur: float = float(sn.lobby_settings.get("world_size", 144.0))
		var idx: int = MAP_SIZES.find(cur)
		sn.update_host_settings({"world_size": MAP_SIZES[(idx + 1) % MAP_SIZES.size()]})


func _on_room_cycle_treaty() -> void:
	var sn := _sn()
	if sn != null:
		var cur: int = int(sn.lobby_settings.get("treaty_rounds", 0))
		var idx: int = TREATY_VALS.find(cur)
		sn.update_host_settings({"treaty_rounds": TREATY_VALS[(idx + 1) % TREATY_VALS.size()]})


func _on_room_toggle_fog() -> void:
	var sn := _sn()
	if sn != null:
		var cur: bool = bool(sn.lobby_settings.get("fog_enabled", true))
		sn.update_host_settings({"fog_enabled": not cur})


func _on_leave_lobby_pressed() -> void:
	_clear_error()
	var sn := _sn()
	if sn != null:
		sn.leave_lobby()
		_refresh_view_mode()
		if sn.steam_available:
			sn.refresh_public_lobbies()


func _on_launch_match_pressed() -> void:
	_clear_error()
	var sn := _sn()
	if sn != null:
		sn.launch_online_match()


func _on_match_starting(match_config: Dictionary) -> void:
	GameSession.set_match_config(match_config)
	get_tree().root.set_meta("match_config", match_config.duplicate(true))
	GameSession.transition_to_scene(get_tree(), "res://scenes/MainScene.tscn", 0.28, 0.28)
