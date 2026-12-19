class_name WorldController
extends Node3D

## Main gameplay scene orchestrator:
## - Hosts LLSimBridge, PlanetaryWorld, TacticalCamera, VfxManager, AudioController, and HUD
## - Syncs simulation entities & projectiles to editable scenes/units/*.tscn with toroidal wrapping
## - Drives launcher selection, [<] HUB [>] cycling, aiming arc preview (incl. Tsar X-ray),
##   power charge & launch, End Turn, BotAI stepping, Hotseat handoff, off-turn prep,
##   procedural audio, and deterministic compute_state_hash() logging.

const CORE_SCENE_PATHS: Array[String] = [
	"res://scenes/units/CoreIronworks.tscn",
	"res://scenes/units/CoreBiosphere.tscn",
	"res://scenes/units/CoreAetherium.tscn",
	"res://scenes/units/CoreRustbelt.tscn",
]

const UNIT_SCENE_PATHS: Dictionary = {
	1: "res://scenes/units/Bomb.tscn",
	2: "res://scenes/units/Repair.tscn",
	3: "res://scenes/units/Bridge.tscn",
	4: "res://scenes/units/Spike.tscn",
	5: "res://scenes/units/Reclaim.tscn",
	6: "res://scenes/units/Mine.tscn",
	7: "res://scenes/units/Cluster.tscn",
	8: "res://scenes/units/AntiAir.tscn",
	9: "res://scenes/units/Tower.tscn",
	10: "res://scenes/units/Emp.tscn",
	11: "res://scenes/units/Balloon.tscn",
	12: "res://scenes/units/Crawler.tscn",
	13: "res://scenes/units/Missile.tscn",
	14: "res://scenes/units/Virus.tscn",
	15: "res://scenes/units/Collector.tscn",
	16: "res://scenes/units/Shield.tscn",
	17: "res://scenes/units/Offense.tscn",
	18: "res://scenes/units/Hub.tscn",
	19: "res://scenes/units/Flare.tscn",
	20: "res://scenes/units/Thumper.tscn",
	21: "res://scenes/units/Pylon.tscn",
	22: "res://scenes/units/Capacitor.tscn", # Stowed at 5E (never buildable)
	23: "res://scenes/units/DroneBay.tscn",
	24: "res://scenes/units/Tsar.tscn",
	25: "res://scenes/units/Leech.tscn",
	26: "res://scenes/units/Mortar.tscn",
}

const CAPACITOR_UNIT_TYPE: int = 22
const COLLECTOR_GEOTHERMAL_SCENE_PATH := "res://scenes/units/CollectorGeothermal.tscn"

@onready var sim: Node = $SimBridge
@onready var planetary_world: Node = $PlanetaryWorld
@onready var camera: TacticalCamera = $TacticalCamera
@onready var entities_root: Node3D = $EntitiesRoot
@onready var projectiles_root: Node3D = $ProjectilesRoot
@onready var vfx: VfxManager = $VfxManager
@onready var audio: AudioController = $AudioController
@onready var hud: Node = get_node_or_null("HUDLayer/HUD")

var _scene_cache: Dictionary = {}
var _entity_nodes: Dictionary = {} # entity_id -> Node3D (UnitVisual)
var _entity_types: Dictionary = {} # entity_id -> unit_type (for live Geothermal Collector swaps)
var _proj_nodes: Dictionary = {}   # proj_id -> Node3D (UnitVisual)
var _spike_proj_pos: Dictionary = {} # proj_id -> last world-space Vector3 for Spike impact starburst
var _unit_defs_by_type: Dictionary = {}

# Match & aiming state
var _paused: bool = false
var _bot_think_timer: float = 0.0
var _time_sec: float = 0.0
var _last_turn_player: int = -1
var _last_notice: String = ""
var _last_weather_sig: String = ""
var _last_state_hash: int = 0

var _selected_launcher_id: int = -1
var _last_launcher_by_player: Dictionary = {}
var _selected_unit_type: int = 1 # Bomb (Shell)
var _tier_filter: int = 0
var _launch_mode: bool = false
var _charging: bool = false
var _space_charging: bool = false
var _hud_charging: bool = false
var _aim_dragging: bool = false
var _charge_dir: float = 1.0
var _charge_peaked: bool = false
var _aim_angle_rad: float = 0.0
var _power01: float = 0.50
var _hud_rot_speed: float = 0.0

var _aim_block_info: Dictionary = {
	"blocked": false,
	"has_crossing": false,
	"block_point": Vector2.ZERO,
	"block_entity_id": -1,
	"reason": "",
}

var _cached_hf_img: Image = null
var _cached_liq_img: Image = null
var _cached_vents: Array = []

var _cam_saved_active: bool = false
var _cam_saved_xz: Vector2 = Vector2.ZERO
var _cam_tracking_proj: bool = false
var _cam_post_impact_timer: float = 0.0
var _current_biome_id: int = 0
var _enable_5e_units: bool = false
var _cached_geothermal_mode: bool = false


func _ready() -> void:
	GameSession.apply_native_display_resolution()
	_preload_unit_scenes()
	_connect_hud_signals()
	_connect_steam_signals()
	_connect_settings_signals()
	_start_configured_match()


func _is_geothermal_vents() -> bool:
	return GameSession.geothermal_vents


func _connect_settings_signals() -> void:
	var bus: Object = GameSession.get_settings_bus()
	if bus != null and bus.has_signal("settings_changed") and not bus.is_connected("settings_changed", _on_settings_changed):
		bus.connect("settings_changed", _on_settings_changed)


func _on_settings_changed() -> void:
	var geo_now: bool = _is_geothermal_vents()
	if geo_now != _cached_geothermal_mode:
		_cached_geothermal_mode = geo_now
		_rebuild_collector_visuals()


func _rebuild_collector_visuals() -> void:
	var to_swap: Array = []
	for eid in _entity_nodes.keys():
		if int(_entity_types.get(eid, -1)) == 15:
			to_swap.append(eid)
	for eid in to_swap:
		var n: Node = _entity_nodes[eid]
		if is_instance_valid(n):
			n.queue_free()
		_entity_nodes.erase(eid)
		_entity_types.erase(eid)


func _steam_net() -> Node:
	return get_node_or_null("/root/SteamNet")


func _connect_steam_signals() -> void:
	var sn := _steam_net()
	if sn == null:
		return
	if not sn.net_command_received.is_connected(_on_steam_net_command_received):
		sn.net_command_received.connect(_on_steam_net_command_received)
	if not sn.peer_disconnected.is_connected(_on_steam_peer_disconnected):
		sn.peer_disconnected.connect(_on_steam_peer_disconnected)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_hud_rot_speed = 0.0
		_aim_dragging = false


func _preload_unit_scenes() -> void:
	for p in CORE_SCENE_PATHS:
		if ResourceLoader.exists(p):
			_scene_cache[p] = load(p)
	for ut in UNIT_SCENE_PATHS.keys():
		var p: String = UNIT_SCENE_PATHS[ut]
		if ResourceLoader.exists(p):
			_scene_cache[p] = load(p)
	if ResourceLoader.exists(COLLECTOR_GEOTHERMAL_SCENE_PATH):
		_scene_cache[COLLECTOR_GEOTHERMAL_SCENE_PATH] = load(COLLECTOR_GEOTHERMAL_SCENE_PATH)


func _connect_hud_signals() -> void:
	if hud == null:
		return
	if hud.has_signal("unit_selected"):
		hud.unit_selected.connect(_on_hud_unit_selected)
	if hud.has_signal("tier_changed"):
		hud.tier_changed.connect(_on_hud_tier_changed)
	if hud.has_signal("cycle_hub_requested"):
		hud.cycle_hub_requested.connect(cycle_launcher)
	if hud.has_signal("home_camera_requested"):
		hud.home_camera_requested.connect(_on_home_camera)
	if hud.has_signal("zoom_requested"):
		hud.zoom_requested.connect(_on_zoom_requested)
	if hud.has_signal("end_turn_requested"):
		hud.end_turn_requested.connect(_on_end_turn_requested)
	if hud.has_signal("launch_charge_started"):
		hud.launch_charge_started.connect(_on_hud_charge_started)
	if hud.has_signal("launch_charge_released"):
		hud.launch_charge_released.connect(_on_hud_charge_released)
	if hud.has_signal("launch_cancelled"):
		hud.launch_cancelled.connect(_on_launch_cancelled)
	if hud.has_signal("aim_rotate_held"):
		hud.aim_rotate_held.connect(func(spd: float) -> void: _hud_rot_speed = spd)
	if hud.has_signal("radar_jump_requested"):
		hud.radar_jump_requested.connect(func(wx: float, wz: float) -> void: camera.jump_to(wx, wz, false))
	if hud.has_signal("graphics_quality_toggled"):
		hud.graphics_quality_toggled.connect(_on_graphics_quality_toggled)
	if hud.has_signal("rematch_requested"):
		hud.rematch_requested.connect(_start_configured_match)
	if hud.has_signal("return_to_menu_requested"):
		hud.return_to_menu_requested.connect(_on_return_to_menu)
	if hud.has_signal("pause_toggled"):
		hud.pause_toggled.connect(func(p: bool) -> void: _paused = p)


func _resolve_match_config() -> Dictionary:
	var cfg: Dictionary = GameSession.match_config
	if cfg.is_empty() and get_tree().root.has_meta("match_config"):
		var meta_cfg: Variant = get_tree().root.get_meta("match_config")
		if meta_cfg is Dictionary and not (meta_cfg as Dictionary).is_empty():
			cfg = (meta_cfg as Dictionary).duplicate(true)
			GameSession.set_match_config(cfg)
	if cfg.is_empty():
		cfg = GameSession.ensure_config()
	return cfg


func _resolve_ultra_sdfgi(cfg: Dictionary) -> bool:
	if cfg.has("ultra_sdfgi"):
		GameSession.ultra_sdfgi = bool(cfg["ultra_sdfgi"])
	elif get_tree().root.has_meta("ultra_sdfgi"):
		GameSession.ultra_sdfgi = bool(get_tree().root.get_meta("ultra_sdfgi"))
	return GameSession.ultra_sdfgi


func _start_configured_match() -> void:
	_clear_visual_nodes()
	_paused = false
	_bot_think_timer = 0.0
	_launch_mode = false
	_charging = false
	_space_charging = false
	_hud_charging = false
	_aim_dragging = false
	_charge_peaked = false
	_hud_rot_speed = 0.0
	_selected_unit_type = 1
	_tier_filter = 0
	_power01 = 0.50
	_last_turn_player = -1
	_last_launcher_by_player.clear()
	_last_notice = ""
	_last_weather_sig = ""

	if sim == null or not sim.has_method("start_match"):
		push_error("WorldController: LLSimBridge not loaded!")
		return

	var data_dir: String = ProjectSettings.globalize_path("res://data")
	if sim.has_method("load_data"):
		if not sim.load_data(data_dir):
			sim.load_data("data")

	var cfg: Dictionary = _resolve_match_config()
	if not cfg.has("enable_5e_units"):
		cfg["enable_5e_units"] = GameSession.enable_5e_units
	_enable_5e_units = bool(cfg.get("enable_5e_units", false))
	_cached_geothermal_mode = _is_geothermal_vents()
	var ultra: bool = _resolve_ultra_sdfgi(cfg)
	sim.start_match(cfg)

	var defs: Array = sim.get_unit_defs()
	_unit_defs_by_type.clear()
	for d in defs:
		_unit_defs_by_type[int(d.get("type", 0))] = d
	if hud != null and hud.has_method("set_unit_defs"):
		hud.set_unit_defs(defs)

	var ms: Dictionary = sim.get_match_state()
	var ws: float = float(ms.get("world_size", 144.0))
	var biome_id: int = int(ms.get("biome_id", 0))
	var fog_enabled: bool = bool(ms.get("fog_enabled", true))

	if planetary_world != null:
		if planetary_world.has_method("bind_sim_bridge"):
			planetary_world.bind_sim_bridge(sim)
		if planetary_world.has_method("set_biome"):
			planetary_world.set_biome(biome_id)
		if planetary_world.has_method("set_world_size"):
			planetary_world.set_world_size(ws)
		if planetary_world.has_method("set_fog_enabled"):
			planetary_world.set_fog_enabled(fog_enabled)
		if planetary_world.has_method("set_graphics_quality"):
			planetary_world.set_graphics_quality(ultra)
		if planetary_world.has_method("sync_from_sim"):
			planetary_world.sync_from_sim(sim, true)

	_current_biome_id = biome_id
	_apply_cinematic_lighting(biome_id, ultra)

	if hud != null and hud.has_method("set_graphics_quality_display"):
		hud.set_graphics_quality_display(ultra)

	_cached_hf_img = sim.get_height_fog_image()
	_cached_liq_img = sim.get_liquid_image()
	_cached_vents = sim.get_vents() if sim.has_method("get_vents") else []

	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	if sim.has_method("set_viewer_player"):
		sim.set_viewer_player(local_pid)

	camera.set_world_size(ws)
	if local_pid >= 0 and local_pid < players.size():
		_selected_launcher_id = int(players[local_pid].get("core_entity_id", -1))
	else:
		_selected_launcher_id = -1

	var entities: Array = sim.get_entities()
	var focused := false
	for e in entities:
		if int(e.get("id", -1)) == _selected_launcher_id:
			var pos_xz: Vector2 = e.get("pos_xz", Vector2(ws * 0.5, ws * 0.5))
			camera.reset_view(pos_xz.x, pos_xz.y, 36.0, 46.0, 0.0)
			focused = true
			break
	if not focused:
		camera.reset_view(ws * 0.5, ws * 0.5, 36.0, 46.0, 0.0)

	_last_state_hash = int(sim.compute_state_hash())
	print("[LunarLieutenant] Match started | biome=%d world=%.0fu seed=%d hash=%d" % [
		biome_id, ws, int(ms.get("seed", 0)), _last_state_hash
	])


func _clear_visual_nodes() -> void:
	for id in _entity_nodes.keys():
		var n: Node = _entity_nodes[id]
		if is_instance_valid(n):
			n.queue_free()
	_entity_nodes.clear()
	_entity_types.clear()
	for id in _proj_nodes.keys():
		var n: Node = _proj_nodes[id]
		if is_instance_valid(n):
			n.queue_free()
	_proj_nodes.clear()
	_spike_proj_pos.clear()


func _get_local_human_id(ms: Dictionary, players: Array) -> int:
	var sn := _steam_net()
	if sn != null and sn.is_online_match():
		return clampi(sn.get_local_player_slot(), 0, maxi(0, players.size() - 1))
	if players.is_empty():
		return 0
	var cur: int = clampi(int(ms.get("current_turn_player", 0)), 0, players.size() - 1)
	if int(players[cur].get("kind", 1)) == 0 and bool(players[cur].get("alive", false)):
		return cur
	for p in players:
		if int(p.get("kind", 1)) == 0 and bool(p.get("alive", false)):
			return int(p.get("id", 0))
	for p in players:
		if int(p.get("kind", 1)) == 0:
			return int(p.get("id", 0))
	return 0


func _is_pointer_over_ui(pos: Vector2) -> bool:
	if hud != null and hud.has_method("is_pointer_over_ui"):
		return bool(hud.is_pointer_over_ui(pos))
	return false


func _unhandled_input(event: InputEvent) -> void:
	if sim == null or not sim.has_method("get_match_state"):
		return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_ESCAPE:
				if _charging:
					_cancel_charge()
				elif _launch_mode:
					_on_launch_cancelled()
				else:
					if hud != null and hud.has_method("set_paused"):
						hud.set_paused(not _paused)
					else:
						_paused = not _paused
				return
			if _paused:
				return
			if ke.keycode == KEY_TAB:
				cycle_launcher(1)
			elif ke.keycode == KEY_1:
				_on_hud_tier_changed(0)
			elif ke.keycode == KEY_2:
				_on_hud_tier_changed(1)
			elif ke.keycode == KEY_3:
				_on_hud_tier_changed(2)
			elif ke.keycode == KEY_H:
				_on_home_camera()
			elif ke.keycode == KEY_SPACE:
				_try_start_charge(true)
		elif not ke.pressed and ke.keycode == KEY_SPACE:
			if _charging and _space_charging:
				_fire_charged_shot(false)

	elif event is InputEventMouseButton and not _paused:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if not _is_pointer_over_ui(mb.position):
					_handle_battlefield_click(mb.position)
			else:
				_aim_dragging = false
				if _charging and _hud_charging:
					_fire_charged_shot(false)

	elif event is InputEventMouseMotion and not _paused:
		if _aim_dragging and _launch_mode and not _charging:
			_dial_aim_to_screen_pos((event as InputEventMouseMotion).position)


func _handle_battlefield_click(screen_pos: Vector2) -> void:
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	var ws: float = float(ms.get("world_size", 144.0))
	var hit := camera.screen_to_world_plane(screen_pos, 0.0)
	if not hit.get("hit", false):
		return
	var click_xz: Vector2 = hit["world_xz"]

	# Check if user clicked a friendly valid launcher
	var entities: Array = sim.get_entities()
	var best_id: int = -1
	var best_score: float = 1e9
	for e in entities:
		if not e.get("alive", false) or int(e.get("owner_id", -1)) != local_pid:
			continue
		if int(e.get("emp_turns", 0)) > 0 or int(e.get("virus_turns", 0)) > 0:
			continue
		var ut: int = int(e.get("type", 0))
		var udef: Dictionary = _unit_defs_by_type.get(ut, {})
		if not bool(udef.get("is_launcher", false)):
			continue
		var e_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
		var rel: Vector2 = GameSession.wrap_delta_2d(camera.focus_xz, e_xz, ws)
		var world_p := Vector3(camera.focus_xz.x + rel.x, float(e.get("y", 0.0)) + 0.65, camera.focus_xz.y + rel.y)
		var scr_d: float = 9999.0
		if not camera.is_position_behind(world_p):
			scr_d = camera.unproject_position(world_p).distance_to(screen_pos)
		var wrl_d: float = GameSession.wrap_delta_2d(e_xz, click_xz, ws).length()
		if scr_d <= 48.0 or wrl_d <= 2.6:
			var sc: float = minf(scr_d * 0.04, wrl_d)
			if sc < best_score:
				best_score = sc
				best_id = int(e.get("id", -1))

	if best_id > 0 and best_id != _selected_launcher_id:
		_selected_launcher_id = best_id
		_ensure_valid_unit_for_launcher()
		_refresh_aim_block()
		audio.play_sfx("ui_click")
	elif _launch_mode:
		_aim_dragging = true
		_dial_aim_to_screen_pos(screen_pos)


func _dial_aim_to_screen_pos(screen_pos: Vector2) -> void:
	var hit := camera.screen_to_world_plane(screen_pos, 0.0)
	if not hit.get("hit", false):
		return
	var click_xz: Vector2 = hit["world_xz"]
	var ws: float = sim.get_world_size()
	for e in sim.get_entities():
		if int(e.get("id", -1)) == _selected_launcher_id:
			var d: Vector2 = GameSession.wrap_delta_2d(e.get("pos_xz", Vector2.ZERO), click_xz, ws)
			if d.length_squared() > 0.16:
				_aim_angle_rad = atan2(d.y, d.x)
			break


func cycle_launcher(dir: int) -> void:
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	var valid: Array = sim.get_valid_launchers(local_pid)
	if valid.is_empty():
		return
	var idx: int = 0
	for i in range(valid.size()):
		if int(valid[i]) == _selected_launcher_id:
			idx = i
			break
	var next_idx: int = posmod(idx + dir, valid.size())
	_selected_launcher_id = int(valid[next_idx])
	_ensure_valid_unit_for_launcher()
	_refresh_aim_block()
	for e in sim.get_entities():
		if int(e.get("id", -1)) == _selected_launcher_id:
			var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
			camera.jump_to(pos_xz.x, pos_xz.y, false)
			break
	audio.play_sfx("ui_click")


func _ensure_valid_unit_for_launcher(entities_cache: Array = []) -> void:
	if _selected_unit_type == CAPACITOR_UNIT_TYPE and not _enable_5e_units:
		_selected_unit_type = 1
	var ents: Array = entities_cache if not entities_cache.is_empty() else sim.get_entities()
	var launcher_type: int = -1
	for e in ents:
		if int(e.get("id", -1)) == _selected_launcher_id:
			launcher_type = int(e.get("type", 0))
			break
	if launcher_type < 0:
		return
	var l_def: Dictionary = _unit_defs_by_type.get(launcher_type, {})
	var only_weapons: bool = not bool(l_def.get("can_build_structures", true))
	if not only_weapons:
		return
	var u_def: Dictionary = _unit_defs_by_type.get(_selected_unit_type, {})
	if bool(u_def.get("is_weapon", false)):
		return
	# Pick first valid weapon in current tier (matches App.cpp::ensureValidUnitForLauncher)
	var tier_costs: Array[int] = [1, 3, 7]
	var target_cost: int = tier_costs[clampi(_tier_filter, 0, 2)]
	var fallback_ut: int = 1
	for ut in _unit_defs_by_type.keys():
		var d: Dictionary = _unit_defs_by_type[ut]
		if int(d.get("cost", 0)) == target_cost and bool(d.get("is_weapon", false)):
			fallback_ut = int(ut)
			break
	_selected_unit_type = fallback_ut
	if _launch_mode:
		_launch_mode = false
		_cancel_charge()


func _refresh_aim_block() -> void:
	if _launch_mode and _selected_launcher_id > 0:
		_aim_block_info = sim.check_aim_block(_selected_launcher_id, _selected_unit_type, _aim_angle_rad, _power01)
	else:
		_aim_block_info = {
			"blocked": false,
			"has_crossing": false,
			"block_point": Vector2.ZERO,
			"block_entity_id": -1,
			"reason": "",
		}


func _try_start_charge(from_space: bool) -> void:
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	var is_local_turn: bool = (int(ms.get("phase", 0)) == 0 and int(ms.get("current_turn_player", -1)) == local_pid)
	if not is_local_turn:
		_show_toast("WAIT FOR YOUR TURN", 1.8)
		audio.play_sfx("ui_error")
		return
	if _selected_unit_type == CAPACITOR_UNIT_TYPE and not _enable_5e_units:
		_show_toast("5E PLAYTEST UNITS DISABLED", 1.8)
		audio.play_sfx("ui_error")
		return

	_launch_mode = true
	_refresh_aim_block()
	if bool(_aim_block_info.get("blocked", false)):
		var r: String = str(_aim_block_info.get("reason", "BLOCKED BY ENERGY CONDUIT"))
		_show_toast(r if not r.is_empty() else "BLOCKED BY ENERGY CONDUIT", 2.2)
		audio.play_sfx("ui_error")
		return

	var chk: Dictionary = sim.can_launch_unit(local_pid, _selected_launcher_id, _selected_unit_type)
	if not bool(chk.get("ok", false)):
		_show_toast(str(chk.get("reason", "CANNOT LAUNCH")), 2.0)
		audio.play_sfx("ui_error")
		return

	_charging = true
	_space_charging = from_space
	_hud_charging = not from_space
	_power01 = 0.04
	_charge_dir = 1.0
	_charge_peaked = false


func _cancel_charge() -> void:
	_charging = false
	_space_charging = false
	_hud_charging = false
	_charge_peaked = false
	_hud_rot_speed = 0.0
	audio.set_charge_loop(false, 0.0)


func _fire_charged_shot(auto_min: bool) -> void:
	var fire_pow: float = 0.12 if auto_min else clampf(_power01, 0.12, 1.0)
	_cancel_charge()
	_launch_mode = false
	_aim_dragging = false
	_refresh_aim_block()

	var ms: Dictionary = sim.get_match_state()
	var cmd: Dictionary = {
		"player_id": int(ms.get("current_turn_player", 0)),
		"kind": 0, # TurnCmd::Launch
		"launcher_id": _selected_launcher_id,
		"unit_type": _selected_unit_type,
		"angle_rad": _aim_angle_rad,
		"power01": fire_pow,
	}
	if sim.execute_command(cmd):
		var h: int = int(sim.compute_state_hash())
		_last_state_hash = h
		var sn := _steam_net()
		if sn != null and sn.is_online_match():
			sn.broadcast_command(sn.next_seq(), cmd, h)


func _on_hud_unit_selected(unit_type: int) -> void:
	if unit_type == CAPACITOR_UNIT_TYPE and not _enable_5e_units:
		_show_toast("5E PLAYTEST UNITS DISABLED", 1.6)
		audio.play_sfx("ui_error")
		return

	# Match C++ App.cpp lines 1437-1456: validate against selected launcher WITHOUT silently overwriting to 1E Bomb!
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	var is_local_turn: bool = (int(ms.get("phase", 0)) == 0 and int(ms.get("current_turn_player", -1)) == local_pid)

	var sel_launcher_type: int = -1
	for e in sim.get_entities():
		if int(e.get("id", -1)) == _selected_launcher_id and bool(e.get("alive", false)):
			sel_launcher_type = int(e.get("type", 0))
			break
	if sel_launcher_type < 0:
		_show_toast("SELECT A VALID LAUNCHER", 2.0)
		audio.play_sfx("ui_error")
		return

	var l_def: Dictionary = _unit_defs_by_type.get(sel_launcher_type, {})
	var u_def: Dictionary = _unit_defs_by_type.get(unit_type, {})
	var only_weapons: bool = not bool(l_def.get("can_build_structures", true))
	if only_weapons and not bool(u_def.get("is_weapon", false)):
		_show_toast("%s CAN ONLY LAUNCH WEAPONS" % str(l_def.get("name", "LAUNCHER")).to_upper(), 2.0)
		audio.play_sfx("ui_error")
		return

	if is_local_turn:
		var chk: Dictionary = sim.can_launch_unit(local_pid, _selected_launcher_id, unit_type)
		if not bool(chk.get("ok", false)):
			_show_toast(str(chk.get("reason", "CANNOT LAUNCH")), 2.0)
			audio.play_sfx("ui_error")
			return

	_selected_unit_type = unit_type
	_launch_mode = true
	_power01 = 0.0
	_cancel_charge()
	_refresh_aim_block()
	audio.play_sfx("ui_click")


func _on_hud_tier_changed(tier_index: int) -> void:
	_tier_filter = clampi(tier_index, 0, 2)
	_launch_mode = false
	_cancel_charge()
	_refresh_aim_block()
	if hud != null and hud.has_method("set_active_tier"):
		hud.set_active_tier(_tier_filter)
	audio.play_sfx("ui_click")


func _on_home_camera() -> void:
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	if local_pid >= 0 and local_pid < players.size():
		var core_id: int = int(players[local_pid].get("core_entity_id", -1))
		for e in sim.get_entities():
			if int(e.get("id", -1)) == core_id:
				var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
				camera.jump_to(pos_xz.x, pos_xz.y, false)
				audio.play_sfx("ui_click")
				return


func _on_zoom_requested(delta_zoom: float) -> void:
	camera.target_distance = clampf(camera.target_distance + delta_zoom, camera.min_distance, camera.max_distance)


func _on_end_turn_requested() -> void:
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	if int(ms.get("phase", 0)) != 0 or int(ms.get("current_turn_player", -1)) != local_pid:
		return
	_cancel_charge()
	_launch_mode = false
	var cmd: Dictionary = {
		"player_id": local_pid,
		"kind": 1, # TurnCmd::Pass
	}
	if sim.execute_command(cmd):
		audio.play_sfx("ui_click")
		var h: int = int(sim.compute_state_hash())
		_last_state_hash = h
		var sn := _steam_net()
		if sn != null and sn.is_online_match():
			sn.broadcast_command(sn.next_seq(), cmd, h)


func _on_hud_charge_started() -> void:
	_try_start_charge(false)


func _on_hud_charge_released() -> void:
	if _charging and _hud_charging:
		_fire_charged_shot(false)


func _on_launch_cancelled() -> void:
	_cancel_charge()
	_launch_mode = false
	_aim_dragging = false
	_hud_rot_speed = 0.0
	_refresh_aim_block()
	audio.play_sfx("ui_click")


func _on_graphics_quality_toggled(ultra_sdfgi: bool) -> void:
	GameSession.ultra_sdfgi = ultra_sdfgi
	if get_tree().root != null:
		get_tree().root.set_meta("ultra_sdfgi", ultra_sdfgi)
	if planetary_world != null and planetary_world.has_method("set_graphics_quality"):
		planetary_world.set_graphics_quality(ultra_sdfgi)
	_apply_cinematic_lighting(_current_biome_id, ultra_sdfgi)
	if hud != null and hud.has_method("set_graphics_quality_display"):
		hud.set_graphics_quality_display(ultra_sdfgi)
	audio.play_sfx("ui_click")


func _apply_cinematic_lighting(biome_id: int, ultra_sdfgi: bool) -> void:
	if planetary_world == null:
		return
	var idx: int = clampi(biome_id, 0, GameConstants.PLANETS.size() - 1)
	var pal: Dictionary = GameConstants.PLANETS[idx]

	var sun_light := planetary_world.get_node_or_null("SunLight") as DirectionalLight3D
	var rim_light := planetary_world.get_node_or_null("RimLight") as DirectionalLight3D
	var fill_light := planetary_world.get_node_or_null("SpaceFillLight") as DirectionalLight3D
	var world_env := planetary_world.get_node_or_null("WorldEnvironment") as WorldEnvironment

	# Biome-specific cool/warm temperature separation for high-contrast sci-fi lighting
	var sun_base: Color = pal.get("sun_color", Color(0.98, 0.97, 0.94))
	var sun_energy_base: float = float(pal.get("sun_energy", 2.05))
	var rim_base: Color = pal.get("rim_color", Color(0.42, 0.66, 0.98))
	var amb_base: Color = pal.get("ambient_color", Color(0.14, 0.20, 0.34))

	# Shift key light slightly crisp warm-white & rim light cool electric sapphire/cyan/indigo
	var key_col: Color = sun_base.lerp(Color(1.0, 0.97, 0.91), 0.22)
	var cool_rim: Color = rim_base.lerp(Color(0.24, 0.60, 1.0), 0.55)
	var fill_col: Color = Color(0.20, 0.36, 0.84)
	var rim_energy: float = 0.54
	var fill_energy: float = 0.14

	if idx == 2 or idx == 4 or idx == 7 or idx == 14: # Europa, Triton, Enceladus, Oberon (icy worlds)
		key_col = sun_base.lerp(Color(0.95, 0.98, 1.0), 0.30)
		cool_rim = Color(0.20, 0.74, 1.0)
		fill_col = Color(0.16, 0.42, 0.84)
		rim_energy = 0.62
		fill_energy = 0.16
	elif idx == 1 or idx == 3 or idx == 6 or idx == 9: # Mars, Titan, Io, Venus (warm rocky/volcanic worlds)
		cool_rim = Color(0.40, 0.54, 0.98)
		fill_col = Color(0.28, 0.34, 0.76)
		rim_energy = 0.50
		fill_energy = 0.14

	if sun_light != null:
		sun_light.light_color = key_col
		sun_light.light_energy = sun_energy_base * 0.92
		sun_light.light_volumetric_fog_energy = 0.40
	if rim_light != null:
		rim_light.light_color = cool_rim
		rim_light.light_energy = rim_energy
		rim_light.light_volumetric_fog_energy = 0.14
	if fill_light != null:
		fill_light.light_color = fill_col
		fill_light.light_energy = fill_energy
		fill_light.light_volumetric_fog_energy = 0.04

	if world_env != null and world_env.environment != null:
		var env: Environment = world_env.environment
		env.ambient_light_color = amb_base.lerp(Color(0.11, 0.19, 0.36), 0.48)
		env.ambient_light_energy = 0.07
		env.ambient_light_sky_contribution = 0.28
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = 1.04
		env.tonemap_white = 7.5
		env.glow_enabled = true
		env.glow_normalized = false
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
		env.glow_hdr_threshold = 1.30
		env.glow_hdr_scale = 2.0
		env.glow_strength = 0.85
		env.glow_bloom = 0.02
		env.glow_intensity = 0.36 if ultra_sdfgi else 0.32
		env.set_glow_level(0, 0.22)
		env.set_glow_level(1, 0.65)
		env.set_glow_level(2, 0.78)
		env.set_glow_level(3, 0.16)
		env.set_glow_level(4, 0.04)
		env.set_glow_level(5, 0.0)
		env.set_glow_level(6, 0.0)
		env.adjustment_enabled = true
		env.adjustment_brightness = 1.0
		env.adjustment_contrast = 1.10
		env.adjustment_saturation = 1.14
		if ultra_sdfgi:
			env.ssao_intensity = 1.60
			env.ssil_intensity = 1.40
			env.volumetric_fog_density = 0.0030
			env.volumetric_fog_albedo = cool_rim.lerp(Color(0.55, 0.72, 0.98), 0.5)


func _on_return_to_menu() -> void:
	_cancel_charge()
	var sn := _steam_net()
	if sn != null and (sn.is_online_match() or sn.current_lobby_id != 0):
		sn.leave_lobby()
	if ResourceLoader.exists("res://scenes/ui/MainMenu.tscn"):
		get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func _show_toast(msg: String, duration: float = 2.2) -> void:
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(msg, duration)


func _process(delta: float) -> void:
	if sim == null or not sim.has_method("step_sim"):
		return
	var dt: float = minf(delta, 0.05)
	_time_sec += dt
	camera.input_enabled = not _paused
	camera.arrows_pan_enabled = not _launch_mode

	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	var cur_turn: int = int(ms.get("current_turn_player", 0))
	var phase: int = int(ms.get("phase", 0))
	var is_local_turn: bool = (phase == 0 and cur_turn == local_pid and local_pid < players.size() and int(players[local_pid].get("kind", 1)) == 0)

	var sn := _steam_net()
	var is_online: bool = (sn != null and sn.is_online_match())

	# Turn handoff detection (hotseat switches viewer; online/LAN keeps each peer locked to local_pid)
	if cur_turn != _last_turn_player and cur_turn >= 0 and cur_turn < players.size():
		if _last_turn_player >= 0 and _last_turn_player < players.size():
			var prev_was_local: bool = (_last_turn_player == local_pid) if is_online else (int(players[_last_turn_player].get("kind", 1)) == 0)
			if prev_was_local and _selected_launcher_id > 0:
				_last_launcher_by_player[_last_turn_player] = _selected_launcher_id
		_last_turn_player = cur_turn
		var show_as_local: bool = (cur_turn == local_pid and bool(players[cur_turn].get("alive", false))) if is_online else (int(players[cur_turn].get("kind", 1)) == 0 and bool(players[cur_turn].get("alive", false)))
		if show_as_local:
			if sim.has_method("set_viewer_player"):
				sim.set_viewer_player(local_pid if is_online else cur_turn)
			var valid_l: Array = sim.get_valid_launchers(cur_turn)
			var core_id: int = int(players[cur_turn].get("core_entity_id", -1))
			var prev_id: int = int(_last_launcher_by_player.get(cur_turn, _selected_launcher_id))
			if prev_id > 0 and valid_l.has(prev_id):
				_selected_launcher_id = prev_id
			else:
				_selected_launcher_id = core_id if valid_l.has(core_id) else (int(valid_l[0]) if not valid_l.is_empty() else core_id)
				_ensure_valid_unit_for_launcher()
			_cancel_charge()
			_launch_mode = false
			_show_toast("COMMAND TURN // %s" % str(players[cur_turn].get("name", "COMMANDER")), 2.0)
			audio.play_faction_turn_voice(int(players[cur_turn].get("faction_id", 0)), 0.92)
		elif bool(players[cur_turn].get("alive", false)):
			if is_online and sim.has_method("set_viewer_player"):
				sim.set_viewer_player(local_pid)
			audio.play_enemy_turn_alert(0.82)

	# Keep selected launcher valid and remember it for the active local human player
	var valid_launchers: Array = sim.get_valid_launchers(local_pid)
	if not valid_launchers.has(_selected_launcher_id):
		_selected_launcher_id = int(valid_launchers[0]) if not valid_launchers.is_empty() else -1
		_ensure_valid_unit_for_launcher()
	if is_local_turn and _selected_launcher_id > 0:
		_last_launcher_by_player[local_pid] = _selected_launcher_id

	# Never latch aim rotation or battlefield aim drag if LMB is not physically held or launch mode ended
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or not _launch_mode or _charging or _paused:
		_hud_rot_speed = 0.0
		_aim_dragging = false

	if not _paused:
		# Aim rotation (arrow keys + non-latching HUD hold buttons)
		if _launch_mode and not _charging:
			if Input.is_key_pressed(KEY_LEFT):
				_aim_angle_rad -= 1.35 * dt
			if Input.is_key_pressed(KEY_RIGHT):
				_aim_angle_rad += 1.35 * dt
			if absf(_hud_rot_speed) > 0.001:
				_aim_angle_rad += _hud_rot_speed * dt

		# Power charge oscillation
		if is_local_turn and _charging:
			_power01 += _charge_dir * 0.68 * dt
			if _power01 >= 1.0:
				_power01 = 1.0
				_charge_dir = -0.82
				_charge_peaked = true
			if _charge_peaked and _power01 <= 0.05:
				_fire_charged_shot(true)
			else:
				audio.set_charge_loop(true, _power01)
		elif _charging:
			_cancel_charge()

		# Step simulation
		sim.step_sim(dt)

		# Step BotAI when active player is a Bot
		ms = sim.get_match_state()
		players = sim.get_players()
		phase = int(ms.get("phase", 0))
		cur_turn = int(ms.get("current_turn_player", 0))
		if phase == 0 and cur_turn >= 0 and cur_turn < players.size() and int(players[cur_turn].get("kind", 0)) == 1:
			if not is_online or sn.is_host:
				_bot_think_timer += dt
				if _bot_think_timer >= 0.55:
					_bot_think_timer = 0.0
					var bot_cmd: Dictionary = sim.choose_bot_command(cur_turn)
					if sim.execute_command(bot_cmd):
						var h: int = int(sim.compute_state_hash())
						_last_state_hash = h
						if sn != null and sn.is_online_match():
							sn.broadcast_command(sn.next_seq(), bot_cmd, h)
		else:
			_bot_think_timer = 0.0

	_refresh_aim_block()

	# Process audio events & notices
	if sim.has_method("pop_audio_events"):
		var a_events: Array = sim.pop_audio_events()
		for ev in a_events:
			var eid: String = str(ev.get("id", ""))
			if eid.is_empty():
				continue
			audio.play_sfx(eid, 0.85)
			if eid == "explosion_core":
				camera.add_shake(0.75)
			elif eid == "explosion_large":
				camera.add_shake(0.38)

	var notice: String = str(ms.get("last_event_notice", ""))
	if not notice.is_empty() and notice != _last_notice:
		_last_notice = notice
		if not notice.begins_with("CATACLYSM //"):
			_show_toast(notice, 2.6)

	# Sync PlanetaryWorld & cached terrain/liquid images
	var terrain_dirty: bool = bool(sim.is_terrain_dirty())
	if terrain_dirty:
		_cached_hf_img = sim.get_height_fog_image()
		_cached_liq_img = sim.get_liquid_image()
		if planetary_world != null and planetary_world.has_method("update_height_fog_image"):
			planetary_world.update_height_fog_image(_cached_hf_img)
			planetary_world.update_liquid_image(_cached_liq_img)
		sim.clear_terrain_dirty()

	if planetary_world != null and planetary_world.has_method("snap_to_camera"):
		planetary_world.snap_to_camera(camera.focus_xz)

	# Sync Entities, Projectiles & VFX
	var ws: float = float(ms.get("world_size", 144.0))
	var fog_enabled: bool = bool(ms.get("fog_enabled", true))
	var viewer_id: int = int(ms.get("viewer_player_id", local_pid))
	var viewer_team: int = int(players[viewer_id].get("team", 0)) if (viewer_id >= 0 and viewer_id < players.size()) else 0
	var entities: Array = sim.get_entities()
	var projectiles: Array = sim.get_projectiles()
	var flare_zones: Array = sim.get_flare_zones()
	var burning_tethers: Array = sim.get_burning_tethers()
	var explosions: Array = sim.get_explosions()
	var beams: Array = sim.get_beams()

	_sync_entities(dt, entities, players, ws, viewer_id, viewer_team, fog_enabled)
	_sync_projectiles(dt, projectiles, players, ws, viewer_id, viewer_team, fog_enabled)
	_update_other_turn_camera(dt, projectiles, players, local_pid, viewer_id, viewer_team, fog_enabled)

	# No trajectory preview arc during aiming (matches C++ prototype: aim ring + directional arrow only!)
	var preview_pts: Array = []

	var aim_state: Dictionary = {
		"selected_launcher_id": _selected_launcher_id,
		"selected_unit_type": _selected_unit_type,
		"launch_mode": _launch_mode,
		"charging": _charging,
		"power01": _power01,
		"angle_rad": _aim_angle_rad,
		"aim_blocked": bool(_aim_block_info.get("blocked", false)),
		"has_crossing": bool(_aim_block_info.get("has_crossing", false)),
		"block_point": _aim_block_info.get("block_point", Vector2.ZERO),
		"block_entity_id": int(_aim_block_info.get("block_entity_id", -1)),
	}
	vfx.update_vfx(
		dt, sim, camera.focus_xz, ws, viewer_id, viewer_team, fog_enabled,
		players, entities, projectiles, flare_zones, burning_tethers, explosions, beams,
		aim_state, preview_pts, _cached_vents
	)

	# Cataclysmic Weather VFX, camera tremor & bridge audio cues
	var weather: Dictionary = ms.get("weather", {})
	var biome_id: int = int(ms.get("biome_id", _current_biome_id))
	var focus_y: float = sim.get_liquid_surface(camera.focus_xz.x, camera.focus_xz.y)
	var focus_world := Vector3(camera.focus_xz.x, focus_y, camera.focus_xz.y)
	if bool(weather.get("active", false)):
		var w_sig: String = "%d|%d" % [int(weather.get("generation", 0)), int(weather.get("id", -1))]
		if w_sig != _last_weather_sig:
			_last_weather_sig = w_sig
			var fx_kind: String = str(weather.get("fx_kind", ""))
			if vfx != null and vfx.has_method("trigger_weather_event"):
				vfx.trigger_weather_event(weather)
			if fx_kind == "seismic_quake":
				camera.add_shake(0.68)
			elif fx_kind == "meteor_shower":
				camera.add_shake(0.55)
			elif fx_kind == "lightning_storm" or fx_kind == "cryo_geyser":
				camera.add_shake(0.32)
			if audio != null and audio.has_method("play_weather_event"):
				audio.play_weather_event(fx_kind)
	if vfx != null and vfx.has_method("update_cataclysmic_weather"):
		vfx.update_cataclysmic_weather(weather, focus_world, dt, _time_sec, biome_id)

	# Sync HUD & Sector Radar
	_sync_hud(ms, players, entities, flare_zones, valid_launchers, local_pid, is_local_turn, terrain_dirty)


func _scene_path_for(unit_type: int, faction_id: int) -> String:
	if unit_type == 0:
		return CORE_SCENE_PATHS[posmod(faction_id, CORE_SCENE_PATHS.size())]
	if unit_type == 15 and _is_geothermal_vents() and _scene_cache.has(COLLECTOR_GEOTHERMAL_SCENE_PATH):
		return COLLECTOR_GEOTHERMAL_SCENE_PATH
	return str(UNIT_SCENE_PATHS.get(unit_type, "res://scenes/units/Bomb.tscn"))


func _sync_entities(
	dt: float,
	entities: Array,
	players: Array,
	ws: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool
) -> void:
	var seen_ids: Dictionary = {}
	for e in entities:
		if not e.get("alive", false):
			continue
		var eid: int = int(e.get("id", -1))
		var owner_id: int = int(e.get("owner_id", 0))
		var ut: int = int(e.get("type", 0))
		var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)

		var allied: bool = (owner_id >= 0 and owner_id < players.size() and int(players[owner_id].get("team", owner_id)) == viewer_team)
		var is_visible: bool = true
		if bool(e.get("stealth", false)) and not allied:
			is_visible = false
		elif fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos_xz.x, pos_xz.y) < 0.30:
			is_visible = false

		seen_ids[eid] = true
		var node: Node3D = _entity_nodes.get(eid)
		if node == null or not is_instance_valid(node):
			var fac_id: int = int(players[owner_id].get("faction_id", 0)) if (owner_id >= 0 and owner_id < players.size()) else 0
			var spath: String = _scene_path_for(ut, fac_id)
			var packed: PackedScene = _scene_cache.get(spath) as PackedScene
			if packed != null:
				node = packed.instantiate() as Node3D
			else:
				node = Node3D.new()
			node.name = "Entity_%d" % eid
			entities_root.add_child(node)
			_entity_nodes[eid] = node
			_entity_types[eid] = ut
			if node.has_method("apply_faction_style"):
				node.apply_faction_style(fac_id)
			if node.has_method("apply_team_color"):
				var prim: Color = players[owner_id].get("primary_color", GameSession.get_livery_primary(owner_id)) if (owner_id >= 0 and owner_id < players.size()) else GameSession.get_livery_primary(owner_id)
				node.apply_team_color(prim)

		node.visible = is_visible
		if not is_visible:
			continue

		var rel: Vector2 = GameSession.wrap_delta_2d(camera.focus_xz, pos_xz, ws)
		var render_y: float = float(e.get("y", 0.0))
		var render_yaw: float = float(e.get("yaw", 0.0))
		var rot_x: float = 0.0
		var rot_z: float = 0.0

		if ut == 11: # Balloon (Scout): objective world-Y 7.6u glide/hover
			var gh: float = sim.get_liquid_surface(pos_xz.x, pos_xz.y)
			render_y = maxf(7.6, gh + 4.8) + sin(_time_sec * 1.8 + float(eid)) * 0.25
			render_yaw += sin(_time_sec * 0.65 + float(eid) * 1.3) * 0.16
		elif ut == 15: # Collector: floats on Energy Pool, OR sits solidly anchored over Geothermal fissure!
			if not _is_geothermal_vents():
				if int(e.get("linked_vent_idx", -1)) >= 0 or sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.10:
					render_y = sim.get_liquid_surface(pos_xz.x, pos_xz.y) + sin(_time_sec * 2.2 + float(eid) * 1.3) * 0.065
					rot_x = sin(_time_sec * 1.5 + float(eid)) * 0.035
					rot_z = cos(_time_sec * 1.3 + float(eid) * 0.7) * 0.035
		elif ut == 3: # Bridge floating on blue water
			if sim.get_water_depth(pos_xz.x, pos_xz.y) > 0.08 or sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.08:
				render_y = sim.get_liquid_surface(pos_xz.x, pos_xz.y) + sin(_time_sec * 1.85 + float(eid) * 1.1) * 0.042
				rot_x = sin(_time_sec * 1.25 + float(eid)) * 0.02
				rot_z = cos(_time_sec * 1.10 + float(eid) * 0.9) * 0.02

		var sc: float = clampf(float(e.get("build_anim", 1.0)), 0.05, 1.0)

		node.global_position = Vector3(camera.focus_xz.x + rel.x, render_y, camera.focus_xz.y + rel.y)
		node.rotation = Vector3(rot_x, render_yaw, rot_z)
		node.scale = Vector3.ONE * sc
		if node.has_method("update_visual"):
			node.update_visual(e, dt)

	# Despawn dead entities
	var to_remove: Array = []
	for eid in _entity_nodes.keys():
		if not seen_ids.has(eid):
			to_remove.append(eid)
	for eid in to_remove:
		var n: Node = _entity_nodes[eid]
		if is_instance_valid(n):
			n.queue_free()
		_entity_nodes.erase(eid)


func _sync_projectiles(
	dt: float,
	projectiles: Array,
	players: Array,
	ws: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool
) -> void:
	var seen_ids: Dictionary = {}
	for p in projectiles:
		if not p.get("alive", false):
			continue
		var pid: int = int(p.get("id", -1))
		var owner_id: int = int(p.get("owner_id", 0))
		var ut: int = int(p.get("type", 1))
		var is_aa: bool = bool(p.get("is_aa_interceptor", false))
		var pos: Vector3 = p.get("pos", Vector3.ZERO)
		var vel: Vector3 = p.get("vel", Vector3.UP)
		var underground: bool = bool(p.get("underground", false))

		var allied: bool = (owner_id >= 0 and owner_id < players.size() and int(players[owner_id].get("team", owner_id)) == viewer_team)
		var is_visible: bool = not underground
		if is_visible and fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos.x, pos.z) < 0.28:
			is_visible = false

		seen_ids[pid] = true
		var node: Node3D = _proj_nodes.get(pid)
		if node == null or not is_instance_valid(node):
			if ut == 4 and not is_aa:
				node = vfx.create_spike_orb_visual() if (vfx != null and vfx.has_method("create_spike_orb_visual")) else Node3D.new()
			else:
				var fac_id: int = int(players[owner_id].get("faction_id", 0)) if (owner_id >= 0 and owner_id < players.size()) else 0
				# AA interceptor uses small Missile visual (NOT a flying Anti-Air turret!)
				var visual_ut: int = 13 if is_aa else ut
				var spath: String = _scene_path_for(visual_ut, fac_id)
				var packed: PackedScene = _scene_cache.get(spath) as PackedScene
				if packed != null:
					node = packed.instantiate() as Node3D
				else:
					node = Node3D.new()
			node.name = "Proj_%d" % pid
			projectiles_root.add_child(node)
			_proj_nodes[pid] = node
			if node.has_method("apply_team_color"):
				var prim: Color = Color(1.0, 0.62, 0.16) if is_aa else (players[owner_id].get("primary_color", GameSession.get_livery_primary(owner_id)) if (owner_id >= 0 and owner_id < players.size()) else GameSession.get_livery_primary(owner_id))
				node.apply_team_color(prim)

		node.visible = is_visible
		if not is_visible:
			continue

		var rel: Vector2 = GameSession.wrap_delta_2d(camera.focus_xz, Vector2(pos.x, pos.z), ws)
		node.global_position = Vector3(camera.focus_xz.x + rel.x, pos.y, camera.focus_xz.y + rel.y)

		if ut == 4 and not is_aa:
			_spike_proj_pos[pid] = node.global_position
			if vfx != null and vfx.has_method("update_spike_orb_visual"):
				vfx.update_spike_orb_visual(node, dt, _time_sec)
		elif bool(p.get("creates_structure", false)) and not is_aa:
			var yaw: float = atan2(vel.x, vel.z)
			var bank_x: float = clampf(vel.z * 0.015, -0.22, 0.22)
			var bank_z: float = clampf(-vel.x * 0.015, -0.22, 0.22)
			node.rotation = Vector3(bank_x, yaw, bank_z)
			node.scale = Vector3.ONE * 1.02
		else:
			var flare_hover: bool = (ut == 19 and bool(p.get("flare_hovering", false)))
			var fwd: Vector3 = Vector3.UP if flare_hover else (vel.normalized() if vel.length_squared() > 0.0001 else Vector3.UP)
			var ref: Vector3 = Vector3.UP if absf(fwd.y) < 0.94 else Vector3.RIGHT
			var right_ax: Vector3 = ref.cross(fwd).normalized()
			var z_ax: Vector3 = right_ax.cross(fwd).normalized()
			var is_pellet: bool = bool(p.get("is_cluster_pellet", false))
			var sc_mult: float = 0.56 if is_aa else (0.68 if is_pellet else 1.18)
			node.basis = Basis(right_ax, fwd, z_ax).scaled(Vector3.ONE * sc_mult)

		if node.has_method("update_visual"):
			node.update_visual(p, dt)

	var to_remove: Array = []
	for pid in _proj_nodes.keys():
		if not seen_ids.has(pid):
			to_remove.append(pid)
	for pid in to_remove:
		if _spike_proj_pos.has(pid):
			var impact_world: Vector3 = _spike_proj_pos[pid]
			_spike_proj_pos.erase(pid)
			if vfx != null and vfx.has_method("spawn_spike_impact_burst"):
				vfx.spawn_spike_impact_burst(impact_world, [])
			camera.add_shake(0.28)
		var n: Node = _proj_nodes[pid]
		if is_instance_valid(n):
			n.queue_free()
		_proj_nodes.erase(pid)


func _update_other_turn_camera(
	dt: float,
	projectiles: Array,
	players: Array,
	local_pid: int,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool
) -> void:
	var tracked_pos := Vector3.ZERO
	var found_visible := false
	for p in projectiles:
		var owner_id: int = int(p.get("owner_id", -1))
		if owner_id == local_pid:
			continue
		if bool(p.get("underground", false)):
			continue
		var pos: Vector3 = p.get("pos", Vector3.ZERO)
		var owner_team: int = int(players[owner_id].get("team", -1)) if (owner_id >= 0 and owner_id < players.size()) else -1
		var allied: bool = (owner_team == viewer_team)
		if fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos.x, pos.z) < 0.28:
			continue
		tracked_pos = pos
		found_visible = true
		if not bool(p.get("is_aa_interceptor", false)):
			break

	if found_visible:
		if not _cam_saved_active:
			_cam_saved_xz = camera.target_focus_xz
			_cam_saved_active = true
		_cam_tracking_proj = true
		_cam_post_impact_timer = 1.5
		camera.jump_to(tracked_pos.x, tracked_pos.z, false)
	elif _cam_saved_active:
		_cam_tracking_proj = false
		_cam_post_impact_timer -= dt
		if _cam_post_impact_timer <= 0.0:
			camera.jump_to(_cam_saved_xz.x, _cam_saved_xz.y, false)
			_cam_saved_active = false


func _sync_hud(
	ms: Dictionary,
	players: Array,
	entities: Array,
	flare_zones: Array,
	valid_launchers: Array,
	local_pid: int,
	is_local_turn: bool,
	terrain_dirty: bool
) -> void:
	if hud == null:
		return
	var sel_launcher: Dictionary = {}
	for e in entities:
		if int(e.get("id", -1)) == _selected_launcher_id:
			sel_launcher = e.duplicate()
			var l_ut: int = int(e.get("type", 0))
			var l_def: Dictionary = _unit_defs_by_type.get(l_ut, {})
			sel_launcher["short_name"] = str(l_def.get("short_name", "CORE HUB"))
			sel_launcher["name"] = str(l_def.get("name", "Command Hub"))
			sel_launcher["can_build_structures"] = bool(l_def.get("can_build_structures", true))
			sel_launcher["launch_range"] = float(l_def.get("launch_range", 26.0))
			break
	var launcher_rank: int = 1
	for i in range(valid_launchers.size()):
		if int(valid_launchers[i]) == _selected_launcher_id:
			launcher_rank = i + 1
			break

	# Compute projected floating Armor/HP bars above visible units (matches App.cpp lines 1155-1182)
	var ws: float = float(ms.get("world_size", 144.0))
	var fog_enabled: bool = bool(ms.get("fog_enabled", true))
	var viewer_id: int = int(ms.get("viewer_player_id", local_pid))
	var viewer_team: int = int(players[viewer_id].get("team", 0)) if (viewer_id >= 0 and viewer_id < players.size()) else 0
	var armor_bars: Array = []
	var vp_rect: Rect2 = get_viewport().get_visible_rect()
	for e in entities:
		if not e.get("alive", false):
			continue
		var owner_id: int = int(e.get("owner_id", 0))
		var allied: bool = (owner_id >= 0 and owner_id < players.size() and int(players[owner_id].get("team", owner_id)) == viewer_team)
		if bool(e.get("stealth", false)) and not allied:
			continue
		var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
		if fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos_xz.x, pos_xz.y) < 0.32:
			continue
		var rel: Vector2 = GameSession.wrap_delta_2d(camera.focus_xz, pos_xz, ws)
		if absf(rel.x) > 88.0 or absf(rel.y) > 88.0:
			continue
		var ut: int = int(e.get("type", 0))
		var top_y: float = 2.15 if (ut == 0 or ut == 9 or ut == 17 or ut == 26) else (2.05 if (ut == 11 or ut == 21) else 1.72)
		var base_y: float = float(e.get("y", 0.0))
		if ut == 11:
			base_y = maxf(7.6, sim.get_liquid_surface(pos_xz.x, pos_xz.y) + 4.8) + sin(_time_sec * 1.8 + float(int(e.get("id", 0)))) * 0.25
		var wp3 := Vector3(camera.focus_xz.x + rel.x, base_y + top_y, camera.focus_xz.y + rel.y)
		if camera.is_position_behind(wp3):
			continue
		var scr: Vector2 = camera.unproject_position(wp3)
		if scr.x > 36.0 and scr.x < vp_rect.size.x - 360.0 and scr.y > 76.0 and scr.y < vp_rect.size.y - 18.0:
			var col_id: int = int(players[owner_id].get("color_id", owner_id)) if (owner_id >= 0 and owner_id < players.size()) else owner_id
			var emis_col: Color = players[owner_id].get("emissive_color", GameSession.get_livery_emissive(col_id)) if (owner_id >= 0 and owner_id < players.size()) else GameSession.get_livery_emissive(col_id)
			var team_id: int = int(players[owner_id].get("team", owner_id)) if (owner_id >= 0 and owner_id < players.size()) else owner_id
			armor_bars.append({
				"screen_pos": scr,
				"hp": int(e.get("hp", 1)),
				"max_hp": int(e.get("max_hp", 1)),
				"color": emis_col,
				"team": team_id,
				"selected": int(e.get("id", -1)) == _selected_launcher_id,
				"emp_turns": int(e.get("emp_turns", 0)),
				"virus_turns": int(e.get("virus_turns", 0)),
			})

	# Compute local player's estimated income (+7E base + Collectors)
	var est_income: int = 7
	for e in entities:
		if not e.get("alive", false) or int(e.get("owner_id", -1)) != local_pid:
			continue
		if int(e.get("emp_turns", 0)) > 0 or int(e.get("virus_turns", 0)) > 0:
			continue
		if int(e.get("type", 0)) == 15:
			est_income += 3 if int(e.get("linked_vent_idx", -1)) >= 0 else 1

	var treaty_rounds: int = int(ms.get("treaty_rounds", 0))
	var round_num: int = int(ms.get("round_number", 1))
	var treaty_remaining: int = maxi(0, treaty_rounds - round_num + 1) if bool(ms.get("treaty_active", false)) else 0

	if hud.has_method("update_hud_state"):
		hud.update_hud_state({
			"round_number": round_num,
			"phase": int(ms.get("phase", 0)),
			"current_turn_player": int(ms.get("current_turn_player", 0)),
			"local_player_id": local_pid,
			"is_local_turn": is_local_turn,
			"treaty_active": bool(ms.get("treaty_active", false)),
			"treaty_remaining": treaty_remaining,
			"turn_clock": float(ms.get("turn_clock", 0.0)),
			"turn_time_sec": int(ms.get("turn_time_sec", 60)),
			"solar_wind": ms.get("solar_wind", Vector2.ZERO),
			"weather": ms.get("weather", {}),
			"generation_turn_order": ms.get("turn_order", []),
			"players": players,
			"local_income": est_income,
			"selected_launcher": sel_launcher,
			"launcher_rank": launcher_rank,
			"launcher_total": maxi(1, valid_launchers.size()),
			"selected_unit_type": _selected_unit_type,
			"launch_mode": _launch_mode,
			"charging": _charging,
			"power01": _power01,
			"aim_angle_rad": _aim_angle_rad,
			"aim_blocked": bool(_aim_block_info.get("blocked", false)),
			"aim_block_reason": str(_aim_block_info.get("reason", "")),
			"has_crossing_warn": bool(_aim_block_info.get("has_crossing", false)),
			"winner_id": int(ms.get("winner_id", -1)),
			"world_size": ws,
			"biome_id": int(ms.get("biome_id", 0)),
			"state_hash": _last_state_hash,
			"armor_bars": armor_bars,
		})

	if hud.has_method("update_radar"):
		hud.update_radar(
			_cached_hf_img,
			_cached_liq_img,
			entities,
			flare_zones,
			_cached_vents,
			players,
			int(ms.get("viewer_player_id", local_pid)),
			float(ms.get("world_size", 144.0)),
			int(ms.get("biome_id", 0)),
			camera.focus_xz,
			camera.get_yaw_rad(),
			camera.distance,
			bool(ms.get("fog_enabled", true)),
			terrain_dirty
		)


func _on_steam_net_command_received(sender_steam_id: int, _seq: int, cmd: Dictionary, expected_hash: int) -> void:
	var sn := _steam_net()
	if sn == null or not sn.is_online_match() or sim == null or not sim.has_method("execute_command"):
		return
	var cmd_pid: int = int(cmd.get("player_id", -1))
	var players: Array = sim.get_players_state()
	if cmd_pid < 0 or cmd_pid >= players.size():
		return
	var pkind: int = int(players[cmd_pid].get("kind", 0))
	var expected_sender: int = 0
	if pkind == 1:
		# BotAI commands are authoritative from the Host (slot 0)
		if not sn.lobby_roster.is_empty():
			expected_sender = int(sn.lobby_roster[0].get("steam_id", 0))
	elif cmd_pid < sn.lobby_roster.size():
		expected_sender = int(sn.lobby_roster[cmd_pid].get("steam_id", 0))
	if expected_sender != 0 and sender_steam_id != expected_sender:
		push_warning("Ignored P2P command from unexpected SteamID %d for slot %d" % [sender_steam_id, cmd_pid])
		return
	if sim.execute_command(cmd):
		var actual_hash: int = int(sim.compute_state_hash())
		_last_state_hash = actual_hash
		if expected_hash != 0 and actual_hash != expected_hash:
			push_warning("P2P STATE DESYNC: expected=%d actual=%d" % [expected_hash, actual_hash])
			_show_toast("P2P STATE DESYNC DETECTED!", 4.0)


func _on_steam_peer_disconnected(_steam_id: int, player_name: String) -> void:
	_show_toast("%s DISCONNECTED" % player_name.to_upper(), 3.5)
