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

const HUB_SCENE_PATHS: Array[String] = [
	"res://scenes/units/HubIronworks.tscn",
	"res://scenes/units/Hub.tscn",
	"res://scenes/units/Hub.tscn",
	"res://scenes/units/Hub.tscn",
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
	27: "res://scenes/units/RedundancyHubBiosphere.tscn",
	28: "res://scenes/units/Pylon.tscn",
}

const IRONWORKS_SCENE_PATHS: Dictionary = {
	1: "res://scenes/units/BombIronworks.tscn",
	2: "res://scenes/units/RepairIronworks.tscn",
	3: "res://scenes/units/BridgeIronworks.tscn",
	4: "res://scenes/units/SpikeIronworks.tscn",
	5: "res://scenes/units/ReclaimIronworks.tscn",
	6: "res://scenes/units/MineIronworks.tscn",
	7: "res://scenes/units/ClusterIronworks.tscn",
	8: "res://scenes/units/AntiAirIronworks.tscn",
	9: "res://scenes/units/TowerIronworks.tscn",
	10: "res://scenes/units/EmpIronworks.tscn",
	11: "res://scenes/units/BalloonIronworks.tscn",
	12: "res://scenes/units/CrawlerIronworks.tscn",
	13: "res://scenes/units/MissileIronworks.tscn",
	14: "res://scenes/units/VirusIronworks.tscn",
	15: "res://scenes/units/CollectorIronworks.tscn",
	16: "res://scenes/units/ShieldIronworks.tscn",
	17: "res://scenes/units/OffenseIronworks.tscn",
	18: "res://scenes/units/HubIronworks.tscn",
	19: "res://scenes/units/FlareIronworks.tscn",
	20: "res://scenes/units/ThumperIronworks.tscn",
	21: "res://scenes/units/PylonIronworks.tscn",
	22: "res://scenes/units/CapacitorIronworks.tscn",
	23: "res://scenes/units/DroneBayIronworks.tscn",
	24: "res://scenes/units/TsarIronworks.tscn",
	25: "res://scenes/units/LeechIronworks.tscn",
	26: "res://scenes/units/MortarIronworks.tscn",
	27: "res://scenes/units/RedundancyHubIronworks.tscn",
	28: "res://scenes/units/PylonIronworks.tscn",
}

const CAPACITOR_UNIT_TYPE: int = 22
const REDUNDANCY_HUB_UNIT_TYPE: int = 27
const CONNECTION_LINE_UNIT_TYPE: int = 28
const COLLECTOR_GEOTHERMAL_SCENE_PATH := "res://scenes/units/CollectorGeothermal.tscn"
const COLLECTOR_GEOTHERMAL_IRONWORKS_SCENE_PATH := "res://scenes/units/CollectorGeothermalIronworks.tscn"
const SIM_HZ: int = 60
const SIM_DT: float = 1.0 / 60.0
const MAX_SIM_SUBSTEPS_PER_FRAME: int = 12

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
var _repair_proj_state: Dictionary = {} # proj_id -> crawl/jetpack tracking + bot-swarm detonation info
var _flare_ejected: Dictionary = {} # proj_id -> {pos: Vector3, hover_t: float}
var _virus_ejected: Dictionary = {} # proj_id -> {pos: Vector3, ejected: bool, jitter_t: float, bug_mesh: Mesh}
var _hacking_bugs: Array = [] # [{node: MeshInstance3D, start_pos: Vector3, target_pos: Vector3, age: float, dur: float}]
var _falling_casings: Array = [] # [{node: MeshInstance3D, vel: Vector3, ang_vel: Vector3, age: float, landed: bool}]
var _flare_burst_lights: Array = [] # [{light: OmniLight3D, age: float, max_age: float, peak_energy: float}]
var _unit_defs_by_type: Dictionary = {}

# Match & aiming state
var _paused: bool = false
var _net_sim_paused: bool = false
var _hotseat_cover_pending: bool = false
var _hotseat_cover_player: int = -1
var _sim_accumulator: float = 0.0
var _bot_think_timer: float = 0.0
var _time_sec: float = 0.0
var _last_turn_player: int = -1
var _last_notice: String = ""
var _last_weather_sig: String = ""
var _last_state_hash: int = 0
var _last_applied_seq: int = 0
var _pending_net_cmds: Array[Dictionary] = []
var _resync_in_flight: bool = false
var _active_match_cfg: Dictionary = {}
var _match_geothermal_vents: bool = false

# Per-version bridge snapshot cache (avoids redundant C++->GDScript array marshalling during idle aim frames)
var _cached_state_version: int = -1
var _cached_players: Array = []
var _cached_entities: Array = []
var _cached_projectiles: Array = []
var _cached_flare_zones: Array = []
var _cached_burning_tethers: Array = []
var _cached_explosions: Array = []
var _cached_beams: Array = []
var _cached_tier_costs: Array[int] = [1, 3, 7]

# Frame-level hot-path caches & reusable scratch containers (zero per-frame allocs on steady frames)
var _cached_valid_launchers: Array = []
var _cached_valid_launchers_ver: int = -2
var _cached_valid_launchers_pid: int = -1
var _aim_block_cache_key: String = ""
var _entity_meta_cache: Dictionary = {} # eid -> {vis, floating, surf_y, balloon_gh}
var _shield_coils_ver: Dictionary = {} # shield_eid -> cached entity-layout key
var _entity_meta_ver: int = -2
var _entity_meta_viewer: int = -1
var _entity_meta_fog: int = -1
var _has_visible_balloon: bool = false
var _seen_entity_ids: Dictionary = {}
var _seen_proj_ids: Dictionary = {}
var _aim_state_dict: Dictionary = {}
var _hud_state_dict: Dictionary = {}
var _cached_armor_bars: Array = []
var _last_armor_ver: int = -2
var _last_armor_viewer: int = -1
var _last_armor_sel_id: int = -2
var _last_armor_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _last_show_health_bars: bool = true
var _last_see_enemy_health: bool = false
var _cached_hud_ver: int = -2
var _cached_hud_pid: int = -1
var _cached_hud_sel_id: int = -2
var _cached_sel_launcher: Dictionary = {}
var _hud_force_sync: bool = true
var _last_hud_clock_sec: int = -1
var _last_hud_launch_mode: bool = false
var _last_hud_sel_launcher: int = -2
var _last_hud_sel_unit: int = -2
var _last_hud_local_pid: int = -2
var _last_hud_is_local_turn: bool = false
var _last_hud_aim_angle: float = -9999.0
var _last_hud_state_hash: int = -1
var _fast_xform_entities: Array = []
var _fast_visual_entities: Array = []
var _fast_entity_lists_valid: bool = false
var _cached_launcher_rank: int = 1
var _cached_est_income: int = 7
var _cached_best_cap: Dictionary = {"id": -1, "stored_energy": 0}
var _radar_textures_bound: bool = false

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
var _cached_extra_tether_links: Array = []

var _cam_saved_active: bool = false
var _cam_saved_xz: Vector2 = Vector2.ZERO
var _cam_tracking_proj: bool = false
var _cam_post_impact_timer: float = 0.0
var _current_biome_id: int = 0
var _enable_5e_units: bool = false
var _enable_redundancy_hub: bool = false
var _see_enemy_health: bool = false
var _cached_geothermal_mode: bool = false

# Replay archive & spectator playback state
var _is_replay_mode: bool = false
var _replay_data: Dictionary = {}
var _replay_cmds: Array = []
var _replay_cursor: int = 0
var _replay_playing: bool = true
var _replay_speed: float = 1.0
var _replay_delay_timer: float = 0.0
var _replay_step_once: bool = false
var _replay_viewer_mode: int = -1 # -1 = ALL VISION (no fog), >=0 = specific player POV
var _replay_autosaved: bool = false
var _replay_hash_checked: bool = false
var _last_replay_fog_sent: int = -1
var _replay_bar_layer: CanvasLayer = null
var _replay_play_btn: Button = null
var _replay_speed_btns: Array[Button] = []
var _replay_vision_btn: Button = null
var _replay_status_label: Label = null

# 90-second Multiplayer Reconnect Grace banner UI
var _reconnect_layer: CanvasLayer = null
var _reconnect_title_lbl: Label = null
var _reconnect_sub_lbl: Label = null
var _reconnect_action_btn: Button = null
var _reconnect_is_host_lost: bool = false


func _ready() -> void:
	GameSession.apply_native_display_resolution()
	_preload_unit_scenes()
	_connect_hud_signals()
	_connect_steam_signals()
	_connect_settings_signals()
	_start_configured_match()


func _is_geothermal_vents() -> bool:
	var sn := _steam_net()
	if sn != null and sn.is_online_match():
		return _match_geothermal_vents
	return _match_geothermal_vents if _active_match_cfg.has("geothermal_vents") else GameSession.geothermal_vents


func _connect_settings_signals() -> void:
	var bus: Object = GameSession.get_settings_bus()
	if bus != null and bus.has_signal("settings_changed") and not bus.is_connected("settings_changed", _on_settings_changed):
		bus.connect("settings_changed", _on_settings_changed)


func _on_settings_changed() -> void:
	var sn := _steam_net()
	if sn == null or not sn.is_online_match():
		_match_geothermal_vents = GameSession.geothermal_vents
	var geo_now: bool = _is_geothermal_vents()
	if geo_now != _cached_geothermal_mode:
		_cached_geothermal_mode = geo_now
		_rebuild_collector_visuals()
	_hud_force_sync = true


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
	if sn.has_signal("resync_requested") and not sn.resync_requested.is_connected(_on_steam_resync_requested):
		sn.resync_requested.connect(_on_steam_resync_requested)
	if sn.has_signal("resync_received") and not sn.resync_received.is_connected(_on_steam_resync_received):
		sn.resync_received.connect(_on_steam_resync_received)
	if sn.has_signal("peer_takeover_received") and not sn.peer_takeover_received.is_connected(_on_steam_peer_takeover_received):
		sn.peer_takeover_received.connect(_on_steam_peer_takeover_received)
	if sn.has_signal("pause_state_received") and not sn.pause_state_received.is_connected(_on_steam_pause_state_received):
		sn.pause_state_received.connect(_on_steam_pause_state_received)
	if sn.has_signal("rematch_received") and not sn.rematch_received.is_connected(_on_steam_rematch_received):
		sn.rematch_received.connect(_on_steam_rematch_received)
	if sn.has_signal("reconnect_state_changed") and not sn.reconnect_state_changed.is_connected(_on_steam_reconnect_state_changed):
		sn.reconnect_state_changed.connect(_on_steam_reconnect_state_changed)
	if sn.has_signal("peer_reconnected") and not sn.peer_reconnected.is_connected(_on_steam_peer_reconnected):
		sn.peer_reconnected.connect(_on_steam_peer_reconnected)
	if sn.has_signal("host_disconnected_timeout") and not sn.host_disconnected_timeout.is_connected(_on_steam_host_disconnected_timeout):
		sn.host_disconnected_timeout.connect(_on_steam_host_disconnected_timeout)


func _exit_tree() -> void:
	var sn := _steam_net()
	if sn == null:
		return
	if sn.has_signal("reconnect_state_changed") and sn.reconnect_state_changed.is_connected(_on_steam_reconnect_state_changed):
		sn.reconnect_state_changed.disconnect(_on_steam_reconnect_state_changed)
	if sn.has_signal("peer_reconnected") and sn.peer_reconnected.is_connected(_on_steam_peer_reconnected):
		sn.peer_reconnected.disconnect(_on_steam_peer_reconnected)
	if sn.has_signal("host_disconnected_timeout") and sn.host_disconnected_timeout.is_connected(_on_steam_host_disconnected_timeout):
		sn.host_disconnected_timeout.disconnect(_on_steam_host_disconnected_timeout)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_hud_rot_speed = 0.0
		_aim_dragging = false


func _preload_unit_scenes() -> void:
	for p in CORE_SCENE_PATHS:
		if ResourceLoader.exists(p):
			_scene_cache[p] = load(p)
	for p in HUB_SCENE_PATHS:
		if not _scene_cache.has(p) and ResourceLoader.exists(p):
			_scene_cache[p] = load(p)
	for ut in UNIT_SCENE_PATHS.keys():
		var p: String = UNIT_SCENE_PATHS[ut]
		if ResourceLoader.exists(p):
			_scene_cache[p] = load(p)
	for ut in IRONWORKS_SCENE_PATHS.keys():
		var ip: String = IRONWORKS_SCENE_PATHS[ut]
		if not _scene_cache.has(ip) and ResourceLoader.exists(ip):
			_scene_cache[ip] = load(ip)
	if ResourceLoader.exists(COLLECTOR_GEOTHERMAL_SCENE_PATH):
		_scene_cache[COLLECTOR_GEOTHERMAL_SCENE_PATH] = load(COLLECTOR_GEOTHERMAL_SCENE_PATH)
	if ResourceLoader.exists(COLLECTOR_GEOTHERMAL_IRONWORKS_SCENE_PATH):
		_scene_cache[COLLECTOR_GEOTHERMAL_IRONWORKS_SCENE_PATH] = load(COLLECTOR_GEOTHERMAL_IRONWORKS_SCENE_PATH)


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
		hud.rematch_requested.connect(_on_rematch_requested)
	if hud.has_signal("return_to_menu_requested"):
		hud.return_to_menu_requested.connect(_on_return_to_menu)
	if hud.has_signal("pause_toggled"):
		hud.pause_toggled.connect(_on_pause_toggled)
	if hud.has_signal("redeem_capacitor_requested"):
		hud.redeem_capacitor_requested.connect(_on_redeem_capacitor_requested)
	if hud.has_signal("hotseat_handoff_confirmed"):
		hud.hotseat_handoff_confirmed.connect(_on_hotseat_handoff_confirmed)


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


func _load_sim_data() -> bool:
	if sim == null:
		return false
	if sim.has_method("load_data_from_json") and FileAccess.file_exists("res://data/factions.json") and FileAccess.file_exists("res://data/units.json"):
		var fj: String = FileAccess.get_file_as_string("res://data/factions.json")
		var uj: String = GameSession.get_effective_units_json()
		if not fj.is_empty() and not uj.is_empty() and bool(sim.load_data_from_json(fj, uj)):
			return true
	var data_dir: String = ProjectSettings.globalize_path("res://data")
	if sim.has_method("load_data"):
		if bool(sim.load_data(data_dir)):
			return true
		return bool(sim.load_data("data"))
	return false


func _rebuild_tier_costs() -> void:
	var cost_set: Dictionary = {}
	for ut in _unit_defs_by_type.keys():
		var d: Dictionary = _unit_defs_by_type[ut]
		if not bool(d.get("buildable", true)):
			continue
		var c: int = int(d.get("cost", 0))
		if c > 0:
			cost_set[c] = true
	var sorted_costs: Array[int] = []
	for c in cost_set.keys():
		sorted_costs.append(int(c))
	sorted_costs.sort()
	if sorted_costs.is_empty():
		sorted_costs = [1, 3, 7]
	_cached_tier_costs = sorted_costs
	_tier_filter = clampi(_tier_filter, 0, maxi(0, _cached_tier_costs.size() - 1))


func _start_configured_match() -> void:
	_clear_visual_nodes()
	_paused = false
	_net_sim_paused = false
	_hotseat_cover_pending = false
	_hotseat_cover_player = -1
	_sim_accumulator = 0.0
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
	_last_applied_seq = 0
	_pending_net_cmds.clear()
	_resync_in_flight = false
	_cached_state_version = -1
	_cached_players.clear()
	_cached_entities.clear()
	_cached_projectiles.clear()
	_cached_flare_zones.clear()
	_cached_burning_tethers.clear()
	_cached_explosions.clear()
	_cached_beams.clear()
	_cached_extra_tether_links.clear()
	_cached_valid_launchers.clear()
	_cached_valid_launchers_ver = -2
	_cached_valid_launchers_pid = -1
	_aim_block_cache_key = ""
	_entity_meta_cache.clear()
	_entity_meta_ver = -2
	_entity_meta_viewer = -1
	_entity_meta_fog = -1
	_has_visible_balloon = false
	_last_armor_ver = -2
	_last_armor_viewer = -1
	_last_armor_sel_id = -2
	_cached_hud_ver = -2
	_cached_hud_pid = -1
	_cached_hud_sel_id = -2
	_hud_force_sync = true
	_last_hud_clock_sec = -1
	_last_hud_aim_angle = -9999.0
	_last_replay_fog_sent = -1
	_fast_xform_entities.clear()
	_fast_visual_entities.clear()
	_fast_entity_lists_valid = false
	_radar_textures_bound = false
	if hud != null and hud.has_method("hide_hotseat_handoff"):
		hud.hide_hotseat_handoff()

	if sim == null or not sim.has_method("start_match"):
		push_error("WorldController: LLSimBridge not loaded!")
		return

	_load_sim_data()

	var sn := _steam_net()
	var is_online: bool = (sn != null and sn.is_online_match())

	_is_replay_mode = (not is_online) and GameSession.replay_mode and not GameSession.replay_data.is_empty()
	_replay_autosaved = false
	_replay_hash_checked = false
	_replay_cursor = 0
	_replay_playing = true
	_replay_speed = 1.0
	_replay_delay_timer = 0.65
	_replay_step_once = false
	_replay_viewer_mode = -1
	_replay_cmds = []

	var cfg: Dictionary
	if _is_replay_mode:
		_replay_data = GameSession.replay_data
		_replay_cmds = _replay_data.get("commands", []) as Array
		cfg = (_replay_data.get("config", GameSession.get_default_config()) as Dictionary).duplicate(true)
		# Apply recorded unit_overrides so replay reproduces custom-balance matches bit-identically
		var rec_ov: Variant = cfg.get("unit_overrides", {})
		if rec_ov is Dictionary and not (rec_ov as Dictionary).is_empty() and sim.has_method("load_data_from_json"):
			var saved_ov: Dictionary = GameSession.unit_overrides.duplicate(true)
			GameSession.unit_overrides = (rec_ov as Dictionary).duplicate(true)
			_load_sim_data()
			GameSession.unit_overrides = saved_ov
		var embedded_map: String = str(_replay_data.get("embedded_custom_map", ""))
		if not embedded_map.is_empty():
			var tmp_rp := "user://_replay_active_map.llmap"
			var fa := FileAccess.open(tmp_rp, FileAccess.WRITE)
			if fa != null:
				fa.store_string(embedded_map)
				fa.close()
				cfg["custom_map_path"] = ProjectSettings.globalize_path(tmp_rp)
	else:
		_replay_data = {}
		cfg = _resolve_match_config().duplicate(true)
	if not cfg.has("enable_5e_units"):
		cfg["enable_5e_units"] = GameSession.enable_5e_units
	if not cfg.has("enable_redundancy_hub"):
		cfg["enable_redundancy_hub"] = GameSession.enable_redundancy_hub
	if not cfg.has("see_enemy_health"):
		cfg["see_enemy_health"] = GameSession.see_enemy_health
	if not cfg.has("geothermal_vents"):
		cfg["geothermal_vents"] = GameSession.geothermal_vents
	if not cfg.has("shield_panel_destruction"):
		cfg["shield_panel_destruction"] = GameSession.shield_panel_destruction
	if not cfg.has("destructible_shield_pylons"):
		cfg["destructible_shield_pylons"] = GameSession.destructible_shield_pylons
	var cmp: String = str(cfg.get("custom_map_path", "")).strip_edges()
	if not _is_replay_mode and cmp.is_empty():
		cmp = GameSession.custom_map_path.strip_edges()
	if not cmp.is_empty():
		if cmp.begins_with("user://") or cmp.begins_with("res://"):
			cmp = ProjectSettings.globalize_path(cmp)
		if FileAccess.file_exists(cmp):
			cfg["custom_map_path"] = cmp
		else:
			cfg.erase("custom_map_path")
	_active_match_cfg = cfg.duplicate(true)
	_enable_5e_units = bool(cfg.get("enable_5e_units", false))
	_enable_redundancy_hub = bool(cfg.get("enable_redundancy_hub", false))
	_see_enemy_health = bool(cfg.get("see_enemy_health", false))
	_match_geothermal_vents = bool(cfg.get("geothermal_vents", false))
	_cached_geothermal_mode = _is_geothermal_vents()
	var ultra: bool = _resolve_ultra_sdfgi(cfg)
	sim.start_match(cfg)
	if sim.has_method("set_auto_timeout_enabled"):
		sim.set_auto_timeout_enabled((not is_online) and (not _is_replay_mode))
	if hud != null and hud.has_method("set_replay_spectator_mode"):
		hud.set_replay_spectator_mode(_is_replay_mode)
	_setup_replay_transport_bar()

	var defs: Array = sim.get_unit_defs()
	_unit_defs_by_type.clear()
	for d in defs:
		_unit_defs_by_type[int(d.get("type", 0))] = d
	_rebuild_tier_costs()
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
		if hud != null and hud.has_method("set_radar_shared_textures") and planetary_world.has_method("get_height_fog_texture"):
			hud.set_radar_shared_textures(planetary_world.get_height_fog_texture(), planetary_world.get_liquid_texture())
			_radar_textures_bound = true

	_current_biome_id = biome_id
	_apply_cinematic_lighting(biome_id, ultra)
	var gma: Node = AudioController.ensure_global_menu_audio(get_tree())
	if gma != null and gma.has_method("start_music_context"):
		gma.call("start_music_context", "map", biome_id)
	_update_reconnect_banner(false, "", 0.0, false)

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
	_repair_proj_state.clear()
	_flare_ejected.clear()
	_virus_ejected.clear()
	for hb in _hacking_bugs:
		var hn: Node = hb.get("node")
		if is_instance_valid(hn):
			hn.queue_free()
	_hacking_bugs.clear()
	for fc in _falling_casings:
		var fn: Node = fc.get("node")
		if is_instance_valid(fn):
			fn.queue_free()
	_falling_casings.clear()
	for fl in _flare_burst_lights:
		var ln: Node = fl.get("light")
		if is_instance_valid(ln):
			ln.queue_free()
	_flare_burst_lights.clear()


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
			if _hotseat_cover_pending:
				if ke.keycode == KEY_SPACE or ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER:
					_on_hotseat_handoff_confirmed()
				return
			if _paused:
				return
			if _is_replay_mode:
				if ke.keycode == KEY_SPACE:
					_toggle_replay_play()
				elif ke.keycode == KEY_RIGHT:
					_replay_step_once = true
				elif ke.keycode == KEY_V:
					_cycle_replay_vision()
				elif ke.keycode == KEY_1:
					_set_replay_speed(0.5)
				elif ke.keycode == KEY_2:
					_set_replay_speed(1.0)
				elif ke.keycode == KEY_3:
					_set_replay_speed(2.0)
				elif ke.keycode == KEY_4:
					_set_replay_speed(4.0)
				return
			if ke.keycode == KEY_F9:
				_on_manual_save_replay()
				return
			if ke.keycode == GameSession.hotkey_cycle_launcher:
				cycle_launcher(1)
			elif ke.keycode == KEY_1:
				_on_hud_tier_changed(0)
			elif ke.keycode == KEY_2:
				_on_hud_tier_changed(1)
			elif ke.keycode == KEY_3:
				_on_hud_tier_changed(2)
			elif ke.keycode == KEY_4:
				_on_hud_tier_changed(3)
			elif ke.keycode == GameSession.hotkey_redeem_capacitor:
				_on_redeem_capacitor_requested(-1)
			elif ke.keycode == GameSession.hotkey_home_camera:
				_on_home_camera()
			elif ke.keycode == GameSession.hotkey_toggle_health_bars:
				var now_on: bool = GameSession.toggle_show_health_bars()
				_hud_force_sync = true
				if hud != null and hud.has_method("show_toast"):
					hud.show_toast("HEALTH BARS: %s  [%s]" % ["ON" if now_on else "OFF", GameSession.get_hotkey_label("toggle_health_bars")], 1.6)
			elif ke.keycode == KEY_SPACE:
				_try_start_charge(true)
		elif not ke.pressed and ke.keycode == KEY_SPACE:
			if _charging and _space_charging:
				_fire_charged_shot(false)

	elif event is InputEventMouseButton and not _paused and not _hotseat_cover_pending and not _is_replay_mode:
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
	if (_selected_unit_type == REDUNDANCY_HUB_UNIT_TYPE or _selected_unit_type == CONNECTION_LINE_UNIT_TYPE) and not _enable_redundancy_hub:
		_selected_unit_type = 1
	var ents: Array = entities_cache if not entities_cache.is_empty() else sim.get_entities()
	var launcher_type: int = -1
	for e in ents:
		if int(e.get("id", -1)) == _selected_launcher_id:
			launcher_type = int(e.get("type", 0))
			break
	if launcher_type < 0:
		return
	if _selected_unit_type == CONNECTION_LINE_UNIT_TYPE and launcher_type != REDUNDANCY_HUB_UNIT_TYPE:
		_selected_unit_type = 1
		if _launch_mode:
			_launch_mode = false
			_cancel_charge()
		return
	var l_def: Dictionary = _unit_defs_by_type.get(launcher_type, {})
	var only_weapons: bool = not bool(l_def.get("can_build_structures", true))
	if not only_weapons:
		return
	var u_def: Dictionary = _unit_defs_by_type.get(_selected_unit_type, {})
	if bool(u_def.get("is_weapon", false)):
		return
	# Pick first valid weapon in current tier (dynamically discovered from buildable unit defs)
	var target_cost: int = _cached_tier_costs[clampi(_tier_filter, 0, maxi(0, _cached_tier_costs.size() - 1))]
	var fallback_ut: int = 1
	for ut in _unit_defs_by_type.keys():
		var d: Dictionary = _unit_defs_by_type[ut]
		if bool(d.get("buildable", true)) and int(d.get("cost", 0)) == target_cost and bool(d.get("is_weapon", false)):
			fallback_ut = int(ut)
			break
	_selected_unit_type = fallback_ut
	if _launch_mode:
		_launch_mode = false
		_cancel_charge()


func _refresh_aim_block(force: bool = false) -> void:
	if _launch_mode and _selected_launcher_id > 0:
		var akey: String = "%d|%d|%d|%d|%d" % [
			_cached_state_version, _selected_launcher_id, _selected_unit_type,
			int(round(_aim_angle_rad * 2000.0)), int(round(_power01 * 1000.0))
		]
		if not force and akey == _aim_block_cache_key:
			return
		_aim_block_cache_key = akey
		_aim_block_info = sim.check_aim_block(_selected_launcher_id, _selected_unit_type, _aim_angle_rad, _power01)
	else:
		if _aim_block_cache_key != "none":
			_aim_block_cache_key = "none"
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
	if (_selected_unit_type == REDUNDANCY_HUB_UNIT_TYPE or _selected_unit_type == CONNECTION_LINE_UNIT_TYPE) and not _enable_redundancy_hub:
		_show_toast("REDUNDANCY HUB DISABLED IN CONFIG", 1.8)
		audio.play_sfx("ui_error")
		return

	_launch_mode = true
	_refresh_aim_block(true)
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


func _execute_and_broadcast_local_cmd(cmd: Dictionary) -> bool:
	if sim == null or not sim.has_method("execute_command"):
		return false
	var sn := _steam_net()
	var is_online: bool = (sn != null and sn.is_online_match())
	var seq: int = sn.next_seq() if is_online else 0
	var out_cmd: Dictionary = cmd.duplicate(true)
	if is_online:
		out_cmd["seq"] = seq
	if not bool(sim.execute_command(out_cmd)):
		return false
	_cached_state_version = -1
	var h: int = int(sim.compute_state_hash())
	_last_state_hash = h
	if is_online:
		_last_applied_seq = maxi(_last_applied_seq, seq)
		sn.broadcast_command(seq, out_cmd, h)
	return true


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
	_execute_and_broadcast_local_cmd(cmd)


func _on_hud_unit_selected(unit_type: int) -> void:
	if unit_type == CAPACITOR_UNIT_TYPE and not _enable_5e_units:
		_show_toast("5E PLAYTEST UNITS DISABLED", 1.6)
		audio.play_sfx("ui_error")
		return
	if (unit_type == REDUNDANCY_HUB_UNIT_TYPE or unit_type == CONNECTION_LINE_UNIT_TYPE) and not _enable_redundancy_hub:
		_show_toast("REDUNDANCY HUB DISABLED IN CONFIG", 1.6)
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
	var max_tier: int = maxi(0, _cached_tier_costs.size() - 1)
	if tier_index < 0 or tier_index > max_tier:
		return
	_tier_filter = clampi(tier_index, 0, max_tier)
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
	if _hotseat_cover_pending or _net_sim_paused:
		return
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
	if _execute_and_broadcast_local_cmd(cmd):
		audio.play_sfx("ui_click")


func _find_best_redeemable_capacitor(local_pid: int, entities: Array) -> Dictionary:
	var best_id: int = -1
	var best_stored: int = 0
	for e in entities:
		if not bool(e.get("alive", false)) or int(e.get("owner_id", -1)) != local_pid:
			continue
		if int(e.get("type", -1)) != CAPACITOR_UNIT_TYPE:
			continue
		if int(e.get("emp_turns", 0)) > 0 or int(e.get("virus_turns", 0)) > 0:
			continue
		var stored: int = int(e.get("stored_energy", 0))
		if stored > best_stored:
			best_stored = stored
			best_id = int(e.get("id", -1))
	return {"id": best_id, "stored_energy": best_stored}


func _on_redeem_capacitor_requested(entity_id: int) -> void:
	if _hotseat_cover_pending or _net_sim_paused or not _enable_5e_units:
		return
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var local_pid: int = _get_local_human_id(ms, players)
	if int(ms.get("phase", 0)) != 0 or int(ms.get("current_turn_player", -1)) != local_pid:
		return
	var cap_id: int = entity_id
	if cap_id <= 0:
		var best_cap: Dictionary = _find_best_redeemable_capacitor(local_pid, sim.get_entities())
		cap_id = int(best_cap.get("id", -1))
	if cap_id <= 0:
		_show_toast("NO CHARGED CAPACITOR READY", 1.8)
		audio.play_sfx("ui_error")
		return
	_cancel_charge()
	_launch_mode = false
	var cmd: Dictionary = {
		"player_id": local_pid,
		"kind": 2, # TurnCmd::RedeemCapacitor
		"launcher_id": cap_id,
	}
	if _execute_and_broadcast_local_cmd(cmd):
		audio.play_sfx("ui_click")
	else:
		audio.play_sfx("ui_error")


func _on_pause_toggled(paused_now: bool) -> void:
	_paused = paused_now
	var sn := _steam_net()
	if sn != null and sn.is_online_match():
		if sn.is_host:
			_net_sim_paused = paused_now
			sn.broadcast_pause_state(paused_now, sn.local_steam_name)
		# Non-host opens menu overlay locally without desync-freezing the simulation


func _on_rematch_requested() -> void:
	var sn := _steam_net()
	if sn != null and sn.is_online_match():
		if not sn.is_host:
			_show_toast("WAITING FOR HOST TO START REMATCH", 2.4)
			audio.play_sfx("ui_error")
			return
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var new_cfg: Dictionary = _active_match_cfg.duplicate(true)
		new_cfg["seed"] = rng.randi_range(1000, 999999)
		GameSession.set_match_config(new_cfg)
		sn.broadcast_rematch(new_cfg)
		_start_configured_match()
		return
	_start_configured_match()


func _is_hotseat_fog_match(ms: Dictionary, players: Array, is_online: bool) -> bool:
	if is_online or not bool(ms.get("fog_enabled", true)):
		return false
	var alive_humans: int = 0
	for p in players:
		if bool(p.get("alive", false)) and int(p.get("kind", 1)) == 0:
			alive_humans += 1
	return alive_humans >= 2


func _on_hotseat_handoff_confirmed() -> void:
	if not _hotseat_cover_pending:
		return
	var target_pid: int = _hotseat_cover_player
	_hotseat_cover_pending = false
	_hotseat_cover_player = -1
	if hud != null and hud.has_method("hide_hotseat_handoff"):
		hud.hide_hotseat_handoff()
	if sim == null or target_pid < 0:
		return
	if sim.has_method("set_viewer_player"):
		sim.set_viewer_player(target_pid)
	var players: Array = sim.get_players()
	if target_pid < players.size():
		var valid_l: Array = sim.get_valid_launchers(target_pid)
		var core_id: int = int(players[target_pid].get("core_entity_id", -1))
		var prev_id: int = int(_last_launcher_by_player.get(target_pid, _selected_launcher_id))
		if prev_id > 0 and valid_l.has(prev_id):
			_selected_launcher_id = prev_id
		else:
			_selected_launcher_id = core_id if valid_l.has(core_id) else (int(valid_l[0]) if not valid_l.is_empty() else core_id)
		_ensure_valid_unit_for_launcher()
		for e in sim.get_entities():
			if int(e.get("id", -1)) == _selected_launcher_id:
				var p_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
				camera.jump_to(p_xz.x, p_xz.y, true)
				break
		_show_toast("COMMAND TURN // %s" % str(players[target_pid].get("name", "COMMANDER")), 2.0)
		audio.play_faction_turn_voice(int(players[target_pid].get("faction_id", 0)), 0.92)
	_cached_state_version = -1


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
	if _is_replay_mode:
		GameSession.clear_replay_mode()
	var sn := _steam_net()
	if sn != null and (sn.is_online_match() or sn.current_lobby_id != 0):
		sn.leave_lobby()
	if ResourceLoader.exists("res://scenes/ui/MainMenu.tscn"):
		get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func _show_toast(msg: String, duration: float = 2.2) -> void:
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(msg, duration)


func _refresh_sim_snapshots(ms: Dictionary, force: bool = false) -> void:
	var ver: int = int(ms.get("state_version", -1))
	if not force and ver >= 0 and ver == _cached_state_version and not _cached_players.is_empty():
		return
	_cached_state_version = ver
	_cached_players = sim.get_players()
	_cached_entities = sim.get_entities()
	_cached_projectiles = sim.get_projectiles()
	_cached_flare_zones = sim.get_flare_zones()
	_cached_burning_tethers = sim.get_burning_tethers()
	_cached_explosions = sim.get_explosions()
	_cached_beams = sim.get_beams()
	_cached_extra_tether_links = sim.get_extra_tether_links() if sim.has_method("get_extra_tether_links") else []


func _drain_pending_net_commands(sn: Node) -> bool:
	if _pending_net_cmds.is_empty() or sim == null:
		return false
	var ms: Dictionary = sim.get_match_state()
	if int(ms.get("phase", 0)) != 0:
		return false
	var item: Dictionary = _pending_net_cmds.pop_front()
	var seq: int = int(item.get("seq", 0))
	var cmd: Dictionary = item.get("cmd", {})
	var expected_hash: int = int(item.get("expected_hash", 0))
	if seq > 0 and seq <= _last_applied_seq:
		return false
	if bool(sim.execute_command(cmd)):
		_cached_state_version = -1
		if seq > 0:
			_last_applied_seq = maxi(_last_applied_seq, seq)
			if sn != null and sn.has_method("sync_seq"):
				sn.sync_seq(seq)
		var actual_hash: int = int(sim.compute_state_hash())
		_last_state_hash = actual_hash
		if expected_hash != 0 and actual_hash != expected_hash:
			push_warning("P2P STATE DESYNC: expected=%d actual=%d (seq=%d)" % [expected_hash, actual_hash, seq])
			_show_toast("P2P DESYNC DETECTED — REQUESTING RESYNC...", 3.5)
			if sn != null and not sn.is_host and not _resync_in_flight and sn.has_method("request_resync"):
				_resync_in_flight = true
				sn.request_resync()
		return true
	else:
		push_warning("P2P queued command rejected by sim (seq=%d, cmd=%s)" % [seq, str(cmd)])
		if sn != null and not sn.is_host and not _resync_in_flight and sn.has_method("request_resync"):
			_resync_in_flight = true
			sn.request_resync()
	return false


func _process(delta: float) -> void:
	if sim == null or not sim.has_method("step_sim"):
		return
	var dt: float = minf(delta, 0.05)
	_time_sec += dt

	var sn := _steam_net()
	var is_online: bool = (sn != null and sn.is_online_match())
	var waiting_reconnect: bool = is_online and sn.has_method("is_waiting_reconnect") and sn.is_waiting_reconnect()
	var sim_paused: bool = (_net_sim_paused if is_online else _paused) or _hotseat_cover_pending or waiting_reconnect
	camera.input_enabled = (not _paused) and (not _hotseat_cover_pending)
	camera.arrows_pan_enabled = not _launch_mode

	var ms: Dictionary = sim.get_match_state()
	var prev_state_ver: int = _cached_state_version
	_refresh_sim_snapshots(ms)
	var players: Array = _cached_players
	var local_pid: int = _get_local_human_id(ms, players)
	var cur_turn: int = int(ms.get("current_turn_player", 0))
	var phase: int = int(ms.get("phase", 0))
	var is_local_turn: bool = (
		not _is_replay_mode and not _hotseat_cover_pending and not sim_paused
		and phase == 0 and cur_turn == local_pid
		and local_pid < players.size() and int(players[local_pid].get("kind", 1)) == 0
	)
	var cmd_executed_this_frame: bool = false

	# Turn handoff detection (hotseat switches viewer with privacy cover; online/LAN locks each peer to local_pid)
	if not _is_replay_mode and cur_turn != _last_turn_player and cur_turn >= 0 and cur_turn < players.size():
		var prev_turn: int = _last_turn_player
		if prev_turn >= 0 and prev_turn < players.size():
			var prev_was_local: bool = (prev_turn == local_pid) if is_online else (int(players[prev_turn].get("kind", 1)) == 0)
			if prev_was_local and _selected_launcher_id > 0:
				_last_launcher_by_player[prev_turn] = _selected_launcher_id
		_last_turn_player = cur_turn
		var show_as_local: bool = (cur_turn == local_pid and bool(players[cur_turn].get("alive", false))) if is_online else (int(players[cur_turn].get("kind", 1)) == 0 and bool(players[cur_turn].get("alive", false)))
		if show_as_local:
			_cancel_charge()
			_launch_mode = false
			if prev_turn >= 0 and _is_hotseat_fog_match(ms, players, is_online) and hud != null and hud.has_method("show_hotseat_handoff"):
				_hotseat_cover_pending = true
				_hotseat_cover_player = cur_turn
				var pname: String = str(players[cur_turn].get("name", "COMMANDER"))
				var pcol: Color = players[cur_turn].get("emissive_color", GameSession.get_livery_emissive(int(players[cur_turn].get("color_id", cur_turn))))
				hud.show_hotseat_handoff(pname, pcol)
			else:
				if sim.has_method("set_viewer_player"):
					sim.set_viewer_player(local_pid if is_online else cur_turn)
				var valid_l: Array = sim.get_valid_launchers(cur_turn)
				var core_id: int = int(players[cur_turn].get("core_entity_id", -1))
				var prev_id: int = int(_last_launcher_by_player.get(cur_turn, _selected_launcher_id))
				if prev_id > 0 and valid_l.has(prev_id):
					_selected_launcher_id = prev_id
				else:
					_selected_launcher_id = core_id if valid_l.has(core_id) else (int(valid_l[0]) if not valid_l.is_empty() else core_id)
					_ensure_valid_unit_for_launcher(_cached_entities)
				_show_toast("COMMAND TURN // %s" % str(players[cur_turn].get("name", "COMMANDER")), 2.0)
				audio.play_faction_turn_voice(int(players[cur_turn].get("faction_id", 0)), 0.92)
		elif bool(players[cur_turn].get("alive", false)):
			if is_online and sim.has_method("set_viewer_player"):
				sim.set_viewer_player(local_pid)
			audio.play_enemy_turn_alert(0.82)

	# Keep selected launcher valid and remember it for the active local human player (cached by state_version + local_pid)
	if _cached_state_version != _cached_valid_launchers_ver or local_pid != _cached_valid_launchers_pid:
		_cached_valid_launchers_ver = _cached_state_version
		_cached_valid_launchers_pid = local_pid
		_cached_valid_launchers = sim.get_valid_launchers(local_pid)
	var valid_launchers: Array = _cached_valid_launchers
	if not valid_launchers.has(_selected_launcher_id):
		_selected_launcher_id = int(valid_launchers[0]) if not valid_launchers.is_empty() else -1
		_ensure_valid_unit_for_launcher(_cached_entities)
	if is_local_turn and _selected_launcher_id > 0:
		_last_launcher_by_player[local_pid] = _selected_launcher_id

	# Never latch aim rotation or battlefield aim drag if LMB is not physically held or launch mode ended
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or not _launch_mode or _charging or _paused or _hotseat_cover_pending:
		_hud_rot_speed = 0.0
		_aim_dragging = false

	var substeps: int = 0
	if not sim_paused:
		# Aim rotation (arrow keys + non-latching HUD hold buttons)
		if not _paused and _launch_mode and not _charging:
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
				cmd_executed_this_frame = true
			else:
				audio.set_charge_loop(true, _power01)
		elif _charging:
			_cancel_charge()

		# Drain any queued remote lockstep commands when sim is ready in PlayerAim
		if is_online and not _pending_net_cmds.is_empty():
			if _drain_pending_net_commands(sn):
				cmd_executed_this_frame = true

		# Fixed-timestep 60 Hz simulation stepping (bit-identical determinism across 60/120/144+ FPS & Replay speeds!)
		var step_mul: float = _replay_speed if (_is_replay_mode and (_replay_playing or _replay_step_once)) else (0.0 if _is_replay_mode else 1.0)
		var max_sub: int = MAX_SIM_SUBSTEPS_PER_FRAME * (4 if _is_replay_mode else 1)
		_sim_accumulator += dt * step_mul
		while _sim_accumulator >= SIM_DT and substeps < max_sub:
			sim.step_sim(SIM_DT)
			_sim_accumulator -= SIM_DT
			substeps += 1
			if is_online and not _pending_net_cmds.is_empty():
				if _drain_pending_net_commands(sn):
					cmd_executed_this_frame = true
					break

		if substeps > 0 or cmd_executed_this_frame:
			ms = sim.get_match_state()
			_refresh_sim_snapshots(ms)
			players = _cached_players
			phase = int(ms.get("phase", 0))
			cur_turn = int(ms.get("current_turn_player", 0))

		if _is_replay_mode:
			if _step_replay_playback(dt, ms, players, phase):
				cmd_executed_this_frame = true
				ms = sim.get_match_state()
				_refresh_sim_snapshots(ms)
				players = _cached_players
				phase = int(ms.get("phase", 0))
				cur_turn = int(ms.get("current_turn_player", 0))
		else:
			# Online host-authoritative turn timeout (clients wait for host's authoritative EndTurn command)
			if is_online and sn.is_host and phase == 0 and int(ms.get("turn_time_sec", 0)) > 0 and float(ms.get("turn_clock", 1.0)) <= 0.0:
				var timeout_cmd: Dictionary = {"player_id": cur_turn, "kind": 1}
				_execute_and_broadcast_local_cmd(timeout_cmd)
				cmd_executed_this_frame = true
				ms = sim.get_match_state()
				_refresh_sim_snapshots(ms)
				players = _cached_players
				phase = int(ms.get("phase", 0))
				cur_turn = int(ms.get("current_turn_player", 0))

			# Step BotAI when active player is a Bot
			if phase == 0 and cur_turn >= 0 and cur_turn < players.size() and int(players[cur_turn].get("kind", 0)) == 1:
				if not is_online or sn.is_host:
					_bot_think_timer += dt
					if _bot_think_timer >= 0.55:
						_bot_think_timer = 0.0
						var bot_cmd: Dictionary = sim.choose_bot_command(cur_turn)
						_execute_and_broadcast_local_cmd(bot_cmd)
						cmd_executed_this_frame = true
						ms = sim.get_match_state()
						_refresh_sim_snapshots(ms)
						players = _cached_players
						phase = int(ms.get("phase", 0))
			else:
				_bot_think_timer = 0.0

			# Auto-save deterministic match replay on GameOver!
			if phase == 3 and not _replay_autosaved:
				_replay_autosaved = true
				_auto_save_completed_replay(ms, players)

	if _cached_state_version != _cached_valid_launchers_ver or local_pid != _cached_valid_launchers_pid:
		_cached_valid_launchers_ver = _cached_state_version
		_cached_valid_launchers_pid = local_pid
		_cached_valid_launchers = sim.get_valid_launchers(local_pid)
		valid_launchers = _cached_valid_launchers

	_refresh_aim_block()

	# Process audio events & notices (skip bridge poll when sim state didn't change)
	var state_advanced: bool = (_cached_state_version != prev_state_ver) or cmd_executed_this_frame or phase != 0
	if state_advanced and sim.has_method("pop_audio_events"):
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

	# Sync PlanetaryWorld & cached terrain/liquid images (skip redundant liquid upload on pure fog ticks!)
	var terrain_dirty: bool = bool(sim.is_terrain_dirty())
	if terrain_dirty:
		var liq_dirty: bool = bool(sim.is_liquid_dirty()) if sim.has_method("is_liquid_dirty") else true
		_cached_hf_img = sim.get_height_fog_image()
		if liq_dirty or _cached_liq_img == null:
			_cached_liq_img = sim.get_liquid_image()
		if planetary_world != null and planetary_world.has_method("update_height_fog_image"):
			planetary_world.update_height_fog_image(_cached_hf_img)
			if liq_dirty or not _radar_textures_bound:
				planetary_world.update_liquid_image(_cached_liq_img)
			if not _radar_textures_bound and hud != null and hud.has_method("set_radar_shared_textures") and planetary_world.has_method("get_height_fog_texture"):
				hud.set_radar_shared_textures(planetary_world.get_height_fog_texture(), planetary_world.get_liquid_texture())
				_radar_textures_bound = true
		sim.clear_terrain_dirty()

	var ws: float = float(ms.get("world_size", 144.0))
	var fog_enabled: bool = bool(ms.get("fog_enabled", true))
	if _is_replay_mode:
		fog_enabled = (_replay_viewer_mode >= 0) and bool(ms.get("fog_enabled", true))
		var fog_sent_i: int = 1 if fog_enabled else 0
		if fog_sent_i != _last_replay_fog_sent:
			_last_replay_fog_sent = fog_sent_i
			if planetary_world != null and planetary_world.has_method("set_fog_enabled"):
				planetary_world.set_fog_enabled(fog_enabled)
	var viewer_id: int = _replay_viewer_mode if (_is_replay_mode and _replay_viewer_mode >= 0) else int(ms.get("viewer_player_id", local_pid))
	var viewer_team: int = int(players[viewer_id].get("team", 0)) if (viewer_id >= 0 and viewer_id < players.size()) else 0
	var state_changed: bool = (_cached_state_version != prev_state_ver) or terrain_dirty or cmd_executed_this_frame

	if planetary_world != null:
		if planetary_world.has_method("set_viewer_and_dirty"):
			planetary_world.set_viewer_and_dirty(viewer_id, terrain_dirty)
		if planetary_world.has_method("snap_to_camera"):
			planetary_world.snap_to_camera(camera.focus_xz)

	# Sync Entities, Projectiles & VFX from per-version cached snapshots
	var entities: Array = _cached_entities
	var projectiles: Array = _cached_projectiles
	var flare_zones: Array = _cached_flare_zones
	var burning_tethers: Array = _cached_burning_tethers
	var explosions: Array = _cached_explosions
	var beams: Array = _cached_beams

	_sync_entities(dt, entities, players, ws, viewer_id, viewer_team, fog_enabled, state_changed, terrain_dirty)
	if not projectiles.is_empty() or not _proj_nodes.is_empty() or not _falling_casings.is_empty() or not _flare_burst_lights.is_empty() or not _hacking_bugs.is_empty():
		_sync_projectiles(dt, projectiles, players, ws, viewer_id, viewer_team, fog_enabled)
	if not projectiles.is_empty() or _cam_saved_active:
		_update_other_turn_camera(dt, projectiles, players, local_pid, viewer_id, viewer_team, fog_enabled)

	# No trajectory preview arc during aiming (matches C++ prototype: aim ring + directional arrow only!)
	var preview_pts: Array = []

	_aim_state_dict["selected_launcher_id"] = _selected_launcher_id
	_aim_state_dict["selected_unit_type"] = _selected_unit_type
	_aim_state_dict["launch_mode"] = _launch_mode
	_aim_state_dict["charging"] = _charging
	_aim_state_dict["power01"] = _power01
	_aim_state_dict["angle_rad"] = _aim_angle_rad
	_aim_state_dict["aim_blocked"] = bool(_aim_block_info.get("blocked", false))
	_aim_state_dict["has_crossing"] = bool(_aim_block_info.get("has_crossing", false))
	_aim_state_dict["block_point"] = _aim_block_info.get("block_point", Vector2.ZERO)
	_aim_state_dict["block_entity_id"] = int(_aim_block_info.get("block_entity_id", -1))
	_aim_state_dict["geothermal_vents"] = _is_geothermal_vents()
	_aim_state_dict["terrain_dirty"] = terrain_dirty
	_aim_state_dict["state_version"] = _cached_state_version
	_aim_state_dict["extra_tether_links"] = _cached_extra_tether_links

	vfx.update_vfx(
		dt, sim, camera.focus_xz, ws, viewer_id, viewer_team, fog_enabled,
		players, entities, projectiles, flare_zones, burning_tethers, explosions, beams,
		_aim_state_dict, preview_pts, _cached_vents
	)

	# Weather events removed for rework.

	# Sync HUD & Sector Radar
	_sync_hud(ms, players, entities, flare_zones, valid_launchers, local_pid, is_local_turn, terrain_dirty, state_changed)


func _scene_path_for(unit_type: int, faction_id: int) -> String:
	var fidx: int = posmod(faction_id, CORE_SCENE_PATHS.size())
	if unit_type == 0:
		return CORE_SCENE_PATHS[fidx]
	if unit_type == 18:
		var hp: String = HUB_SCENE_PATHS[fidx]
		if _scene_cache.has(hp) or ResourceLoader.exists(hp):
			return hp
	if unit_type == 15 and _is_geothermal_vents():
		if fidx == 0 and _scene_cache.has(COLLECTOR_GEOTHERMAL_IRONWORKS_SCENE_PATH):
			return COLLECTOR_GEOTHERMAL_IRONWORKS_SCENE_PATH
		if _scene_cache.has(COLLECTOR_GEOTHERMAL_SCENE_PATH):
			return COLLECTOR_GEOTHERMAL_SCENE_PATH
	if fidx == 0 and IRONWORKS_SCENE_PATHS.has(unit_type):
		var ip: String = str(IRONWORKS_SCENE_PATHS[unit_type])
		if _scene_cache.has(ip) or ResourceLoader.exists(ip):
			return ip
	return str(UNIT_SCENE_PATHS.get(unit_type, "res://scenes/units/Bomb.tscn"))


func _sync_entities(
	dt: float,
	entities: Array,
	players: Array,
	ws: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool,
	state_changed: bool = true,
	terrain_dirty: bool = false
) -> void:
	var fog_i: int = 1 if fog_enabled else 0
	var meta_dirty: bool = state_changed or terrain_dirty \
		or _cached_state_version != _entity_meta_ver \
		or viewer_id != _entity_meta_viewer \
		or fog_i != _entity_meta_fog
	if meta_dirty:
		_entity_meta_ver = _cached_state_version
		_entity_meta_viewer = viewer_id
		_entity_meta_fog = fog_i
		_entity_meta_cache.clear()
		_has_visible_balloon = false

	var xform_dirty: bool = camera.moved_this_frame or meta_dirty
	# Ultra-fast steady-state path: when entity set, camera, and sim state are unchanged,
	# tick ONLY floating/balloon transforms and units with active per-frame visual animations (0 dict lookups!)
	if not meta_dirty and not xform_dirty and _fast_entity_lists_valid:
		for item in _fast_xform_entities:
			var n_f: Node3D = item[0]
			if not is_instance_valid(n_f):
				continue
			var eid_f: int = item[1]
			var ut_f: int = item[2]
			var px_f: float = item[3]
			var pz_f: float = item[4]
			var surf_f: float = item[5]
			var yaw_f: float = item[6]
			var rot_x_f: float = 0.0
			var rot_z_f: float = 0.0
			var ry_f: float = surf_f
			if ut_f == 11:
				ry_f = maxf(7.6, surf_f + 4.8) + sin(_time_sec * 1.8 + float(eid_f)) * 0.25
				yaw_f += sin(_time_sec * 0.65 + float(eid_f) * 1.3) * 0.16
			elif ut_f == 15:
				ry_f = surf_f + sin(_time_sec * 2.2 + float(eid_f) * 1.3) * 0.065
				rot_x_f = sin(_time_sec * 1.5 + float(eid_f)) * 0.035
				rot_z_f = cos(_time_sec * 1.3 + float(eid_f) * 0.7) * 0.035
			elif ut_f == 3:
				ry_f = surf_f + sin(_time_sec * 1.85 + float(eid_f) * 1.1) * 0.042
				rot_x_f = sin(_time_sec * 1.25 + float(eid_f)) * 0.02
				rot_z_f = cos(_time_sec * 1.10 + float(eid_f) * 0.9) * 0.02
			n_f.global_position = Vector3(px_f, ry_f, pz_f)
			n_f.rotation = Vector3(rot_x_f, yaw_f, rot_z_f)
		for vitem in _fast_visual_entities:
			var uv_f: UnitVisual = vitem[0]
			if is_instance_valid(uv_f):
				uv_f.update_visual(vitem[1], dt, false)
		if _launch_mode and _selected_launcher_id > 0:
			var sel_ut: int = int(_entity_types.get(_selected_launcher_id, -1))
			if sel_ut == 17 or sel_ut == 26:
				var sel_node: Node3D = _entity_nodes.get(_selected_launcher_id)
				if sel_node is UnitVisual and is_instance_valid(sel_node):
					(sel_node as UnitVisual).aim_turret_world(sel_node.global_position + Vector3(cos(_aim_angle_rad), 0.0, sin(_aim_angle_rad)) * 10.0)
		return

	var is_geo: bool = _is_geothermal_vents()
	_seen_entity_ids.clear()
	_fast_xform_entities.clear()
	_fast_visual_entities.clear()
	_fast_entity_lists_valid = true

	for e in entities:
		if not e.get("alive", false):
			continue
		var eid: int = int(e.get("id", -1))
		var owner_id: int = int(e.get("owner_id", 0))
		var ut: int = int(e.get("type", 0))
		var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)

		var meta: Dictionary
		if meta_dirty or not _entity_meta_cache.has(eid):
			var owner_team: int = int(players[owner_id].get("team", owner_id)) if (owner_id >= 0 and owner_id < players.size()) else owner_id
			var allied: bool = (owner_id >= 0 and owner_id < players.size() and owner_team == viewer_team)
			var is_vis: bool = true
			if bool(e.get("stealth", false)) and not allied:
				is_vis = false
			elif fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos_xz.x, pos_xz.y) < 0.30:
				is_vis = false
			var fl: bool = false
			var surf_y: float = 0.0
			var balloon_gh: float = 0.0
			var seat_y: float = float(e.get("y", 0.0))
			var skirt_depth: float = 0.0
			var foot_r: float = 0.0
			if is_vis:
				if ut == 11:
					balloon_gh = sim.get_liquid_surface(pos_xz.x, pos_xz.y)
					_has_visible_balloon = true
				elif ut == 15 and not is_geo:
					if int(e.get("linked_vent_idx", -1)) >= 0 or sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.10:
						fl = true
						surf_y = sim.get_liquid_surface(pos_xz.x, pos_xz.y)
				elif ut == 3:
					if sim.get_water_depth(pos_xz.x, pos_xz.y) > 0.08 or sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.08:
						fl = true
						surf_y = sim.get_liquid_surface(pos_xz.x, pos_xz.y)
				# Multi-point footprint anti-clipping slope sampling for grounded structures (cached on meta_dirty)
				if not fl and ut in [0, 8, 9, 15, 16, 17, 18, 21, 22, 23, 26, 27]:
					foot_r = 2.05 if (ut == 0 or ut == 27) else (1.52 if ut in [15, 16, 17, 18, 26] else 1.12)
					var h_c: float = sim.get_terrain_height(pos_xz.x, pos_xz.y)
					var h_px: float = sim.get_terrain_height(GameSession.wrap_coord(pos_xz.x + foot_r, ws), pos_xz.y)
					var h_nx: float = sim.get_terrain_height(GameSession.wrap_coord(pos_xz.x - foot_r, ws), pos_xz.y)
					var h_pz: float = sim.get_terrain_height(pos_xz.x, GameSession.wrap_coord(pos_xz.y + foot_r, ws))
					var h_nz: float = sim.get_terrain_height(pos_xz.x, GameSession.wrap_coord(pos_xz.y - foot_r, ws))
					var max_h: float = maxf(h_c, maxf(maxf(h_px, h_nx), maxf(h_pz, h_nz)))
					var min_h: float = minf(h_c, minf(minf(h_px, h_nx), minf(h_pz, h_nz)))
					var base_ent_y: float = float(e.get("y", h_c))
					var slope_seat: float = lerpf(h_c, max_h, 0.62) + 0.04
					seat_y = maxf(base_ent_y, slope_seat)
					skirt_depth = maxf(0.45, (seat_y - min_h) + 0.42)
			meta = {"vis": is_vis, "allied": allied, "owner_id": owner_id, "owner_team": owner_team, "floating": fl, "surf_y": surf_y, "balloon_gh": balloon_gh, "seat_y": seat_y, "skirt_depth": skirt_depth, "foot_r": foot_r}
			_entity_meta_cache[eid] = meta
		else:
			meta = _entity_meta_cache[eid]

		var is_visible: bool = bool(meta["vis"])
		_seen_entity_ids[eid] = true
		var node: Node3D = _entity_nodes.get(eid)
		var spawned_now: bool = false
		if node == null or not is_instance_valid(node):
			spawned_now = true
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

		if node.visible != is_visible:
			node.visible = is_visible
		if node is UnitVisual:
			(node as UnitVisual).set_in_vision(is_visible)
		if not is_visible:
			continue

		var sc: float = clampf(float(e.get("build_anim", 1.0)), 0.05, 1.0)
		var is_floating: bool = bool(meta["floating"])
		var need_xform: bool = xform_dirty or spawned_now or is_floating or ut == 11 or sc < 0.999
		var world_px: float = 0.0
		var world_pz: float = 0.0
		var base_yaw: float = float(e.get("yaw", 0.0))
		if need_xform:
			var rel: Vector2 = GameSession.wrap_delta_2d(camera.focus_xz, pos_xz, ws)
			world_px = camera.focus_xz.x + rel.x
			world_pz = camera.focus_xz.y + rel.y
			var render_y: float = float(meta.get("seat_y", e.get("y", 0.0)))
			var render_yaw: float = base_yaw
			var rot_x: float = 0.0
			var rot_z: float = 0.0

			if ut == 11: # Balloon (Scout): objective world-Y 7.6u glide/hover
				var gh: float = float(meta["balloon_gh"])
				render_y = maxf(7.6, gh + 4.8) + sin(_time_sec * 1.8 + float(eid)) * 0.25
				render_yaw += sin(_time_sec * 0.65 + float(eid) * 1.3) * 0.16
			elif ut == 15 and is_floating:
				render_y = float(meta["surf_y"]) + sin(_time_sec * 2.2 + float(eid) * 1.3) * 0.065
				rot_x = sin(_time_sec * 1.5 + float(eid)) * 0.035
				rot_z = cos(_time_sec * 1.3 + float(eid) * 0.7) * 0.035
			elif ut == 3 and is_floating:
				render_y = float(meta["surf_y"]) + sin(_time_sec * 1.85 + float(eid) * 1.1) * 0.042
				rot_x = sin(_time_sec * 1.25 + float(eid)) * 0.02
				rot_z = cos(_time_sec * 1.10 + float(eid) * 0.9) * 0.02

			node.global_position = Vector3(world_px, render_y, world_pz)
			node.rotation = Vector3(rot_x, render_yaw, rot_z)
			node.scale = Vector3.ONE * sc
		else:
			world_px = node.global_position.x
			world_pz = node.global_position.z

		if sc < 0.999:
			_fast_entity_lists_valid = false
		elif ut == 11 or is_floating:
			var surf_ref: float = float(meta["balloon_gh"]) if ut == 11 else float(meta["surf_y"])
			_fast_xform_entities.append([node, eid, ut, world_px, world_pz, surf_ref, base_yaw])

		if node is UnitVisual:
			var uv := node as UnitVisual
			var foot_r_m: float = float(meta.get("foot_r", 0.0))
			if foot_r_m > 0.1 and (spawned_now or terrain_dirty):
				uv.configure_foundation_anchor(foot_r_m, float(meta.get("skirt_depth", 0.55)), spawned_now and sc < 0.85)
			if ut == 16 and uv.has_perimeter_coils and sc >= 0.98:
				var ko_mask: int = 0
				var emp_mask: int = 0
				var sim_pylons: Array = e.get("shield_pylons", [])
				for pk in range(sim_pylons.size()):
					var pd: Dictionary = sim_pylons[pk] as Dictionary
					if bool(pd.get("knocked_out", false)):
						ko_mask |= (1 << pk)
					if int(pd.get("emp_turns", 0)) > 0:
						emp_mask |= (1 << pk)
				var coil_key: String = "%d|%d|%d|%d|%d" % [_cached_state_version, entities.size(), 1 if terrain_dirty else 0, ko_mask, emp_mask]
				if not _shield_coils_ver.has(eid) or str(_shield_coils_ver[eid]) != coil_key:
					_shield_coils_ver[eid] = coil_key
					_compute_and_apply_shield_coils(eid, e, uv, entities, ws, spawned_now and sc >= 0.999)
			if _launch_mode and eid == _selected_launcher_id and (ut == 17 or ut == 26):
				uv.aim_turret_world(node.global_position + Vector3(cos(_aim_angle_rad), 0.0, sin(_aim_angle_rad)) * 10.0)
			uv.update_visual(e, dt, state_changed or spawned_now)
			if uv.needs_anim_tick:
				_fast_visual_entities.append([uv, e])
		elif node.has_method("update_visual"):
			node.update_visual(e, dt)
			_fast_entity_lists_valid = false

	# Despawn dead entities (only scan if map size differs from live set)
	if _entity_nodes.size() != _seen_entity_ids.size():
		var to_remove: Array = []
		for eid in _entity_nodes.keys():
			if not _seen_entity_ids.has(eid):
				to_remove.append(eid)
		for eid in to_remove:
			var n: Node = _entity_nodes[eid]
			if is_instance_valid(n):
				n.queue_free()
			_entity_nodes.erase(eid)
			_entity_types.erase(eid)
			_entity_meta_cache.erase(eid)
			_shield_coils_ver.erase(eid)


static func _shield_coil_clearance_for_type(ut: int) -> float:
	if ut == 0:
		return 2.25
	if ut in [8, 9, 15, 16, 17, 18, 21, 22, 23, 26]:
		return 1.65
	if ut in [3, 6, 12]:
		return 1.20
	return 0.0


static func pick_shield_coil_angles(shield_eid: int, shield_xz: Vector2, rad: float, entities: Array, ws: float, coil_count: int = 8) -> Array[float]:
	var n_coils: int = maxi(1, coil_count)
	var half_sector_deg: float = 180.0 / float(n_coils)
	# Test 16 candidate rotation offsets across +/- half-sector so coils clear nearby buildings (power lines ignored)
	var offsets_deg: Array[float] = [0.0]
	var steps: int = 7
	for s in range(1, steps + 1):
		var d_deg: float = half_sector_deg * (float(s) / float(steps + 1))
		offsets_deg.append(d_deg)
		offsets_deg.append(-d_deg)
	offsets_deg.append(half_sector_deg)
	var best_angles: Array[float] = []
	for deg in offsets_deg:
		var off_rad: float = deg_to_rad(deg)
		var clear_angles: Array[float] = []
		for k in range(n_coils):
			var ang: float = float(k) * (TAU / float(n_coils)) + off_rad
			var pt_xz := Vector2(shield_xz.x + cos(ang) * rad, shield_xz.y + sin(ang) * rad)
			var blocked: bool = false
			for other in entities:
				if not bool(other.get("alive", false)):
					continue
				if int(other.get("id", -1)) == shield_eid:
					continue
				var out: int = int(other.get("type", -1))
				var clr: float = _shield_coil_clearance_for_type(out)
				if clr <= 0.0:
					continue
				var oxz: Vector2 = other.get("pos_xz", Vector2.ZERO)
				var d: Vector2 = GameSession.wrap_delta_2d(pt_xz, oxz, ws)
				if d.length_squared() < clr * clr:
					blocked = true
					break
			if not blocked:
				clear_angles.append(ang)
		if clear_angles.size() == n_coils:
			return clear_angles
		if clear_angles.size() > best_angles.size():
			best_angles = clear_angles
	return best_angles


func _compute_and_apply_shield_coils(shield_eid: int, shield_entity: Dictionary, shield_node: UnitVisual,
		entities: Array, ws: float, instant: bool) -> void:
	var shield_xz: Vector2 = shield_entity.get("pos_xz", Vector2.ZERO)
	var rad: float = maxf(2.0, float(shield_entity.get("effect_radius", 10.5)))
	var local_pts: Array[Vector3] = []
	var local_yaws: Array[float] = []
	var ko_flags: Array[bool] = []
	var emp_flags: Array[bool] = []
	var base_y: float = shield_node.global_position.y
	var base_yaw: float = float(shield_entity.get("yaw", 0.0))
	var cos_y: float = cos(-base_yaw)
	var sin_y: float = sin(-base_yaw)
	var sim_pylons: Array = shield_entity.get("shield_pylons", [])
	if not sim_pylons.is_empty():
		for item in sim_pylons:
			var pd: Dictionary = item as Dictionary
			var ang: float = float(pd.get("angle", 0.0))
			var rel_x: float = cos(ang) * rad
			var rel_z: float = sin(ang) * rad
			var wy: float = float(pd.get("y", base_y))
			var lx: float = rel_x * cos_y + rel_z * sin_y
			var lz: float = -rel_x * sin_y + rel_z * cos_y
			local_pts.append(Vector3(lx, wy - base_y, lz))
			local_yaws.append(atan2(-lx, -lz))
			ko_flags.append(bool(pd.get("knocked_out", false)))
			emp_flags.append(int(pd.get("emp_turns", 0)) > 0)
	else:
		var angles: Array[float] = pick_shield_coil_angles(shield_eid, shield_xz, rad, entities, ws, maxi(1, shield_node.perimeter_coil_count))
		for ang in angles:
			var rel_x: float = cos(ang) * rad
			var rel_z: float = sin(ang) * rad
			var wx: float = fposmod(shield_xz.x + rel_x, ws)
			var wz: float = fposmod(shield_xz.y + rel_z, ws)
			var wy: float = sim.get_terrain_height(wx, wz) if (sim != null and sim.has_method("get_terrain_height")) else base_y
			var lx: float = rel_x * cos_y + rel_z * sin_y
			var lz: float = -rel_x * sin_y + rel_z * cos_y
			local_pts.append(Vector3(lx, wy - base_y, lz))
			# Coil local +Z faces inward toward shield center (0, 0, 0)
			local_yaws.append(atan2(-lx, -lz))
			ko_flags.append(false)
			emp_flags.append(false)
	shield_node.configure_shield_coils(local_pts, local_yaws, instant, ko_flags, emp_flags)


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
	var threat_pos: Array[Vector3] = []
	var threat_team: Array[int] = []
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
			var fac_id: int = int(players[owner_id].get("faction_id", 0)) if (owner_id >= 0 and owner_id < players.size()) else 0
			# AA interceptor uses small Missile visual (NOT a flying Anti-Air turret!)
			var visual_ut: int = 13 if is_aa else ut
			var spath: String = _scene_path_for(visual_ut, fac_id)
			var packed: PackedScene = _scene_cache.get(spath) as PackedScene
			if packed != null:
				node = packed.instantiate() as Node3D
			else:
				node = Node3D.new()
			if ut == 4 and not is_aa and vfx != null and vfx.has_method("attach_spike_inner_glow"):
				vfx.attach_spike_inner_glow(node)
			node.name = "Proj_%d" % pid
			projectiles_root.add_child(node)
			_proj_nodes[pid] = node
			if node.has_method("set_in_flight"):
				node.set_in_flight(true)
			if node.has_method("apply_team_color"):
				var prim: Color = Color(1.0, 0.62, 0.16) if is_aa else (players[owner_id].get("primary_color", GameSession.get_livery_primary(owner_id)) if (owner_id >= 0 and owner_id < players.size()) else GameSession.get_livery_primary(owner_id))
				node.apply_team_color(prim)

		node.visible = is_visible
		if not is_visible:
			continue

		var rel: Vector2 = GameSession.wrap_delta_2d(camera.focus_xz, Vector2(pos.x, pos.z), ws)
		var world_px: float = camera.focus_xz.x + rel.x
		var world_pz: float = camera.focus_xz.y + rel.y
		node.global_position = Vector3(world_px, pos.y, world_pz)
		if not is_aa and not underground and is_visible and ut != 2:
			var p_team: int = int(players[owner_id].get("team", owner_id)) if (owner_id >= 0 and owner_id < players.size()) else owner_id
			threat_pos.append(node.global_position)
			threat_team.append(p_team)

		if ut == 4 and not is_aa:
			_spike_proj_pos[pid] = node.global_position
			if vfx != null and vfx.has_method("update_spike_orb_visual"):
				vfx.update_spike_orb_visual(node, dt, _time_sec)
		elif ut == 2 and not is_aa:
			# Repair Drone: crawls on lunar ground across launch distance & fires jetpacks over liquid/valleys/gaps!
			var h_now: float = sim.get_terrain_height(pos.x, pos.z)
			var liq_y: float = sim.get_liquid_surface(pos.x, pos.z)
			var horiz_v := Vector2(vel.x, vel.z)
			var horiz_spd: float = horiz_v.length()
			var fwd_xz: Vector2 = (horiz_v / horiz_spd) if horiz_spd > 0.05 else Vector2(0.0, 1.0)
			var h_ahead: float = sim.get_terrain_height(pos.x + fwd_xz.x * 1.25, pos.z + fwd_xz.y * 1.25)
			var h_back: float = sim.get_terrain_height(pos.x - fwd_xz.x * 1.25, pos.z - fwd_xz.y * 1.25)
			var chord_y: float = maxf(h_back, h_ahead)
			var slope_pitch: float = atan2(h_ahead - h_back, 2.5)
			var over_liquid: bool = (liq_y > h_now + 0.04)

			var rstate: Dictionary = _repair_proj_state.get(pid, {})
			var smooth_y: float = float(rstate.get("smooth_y", maxf(h_now, liq_y)))
			var is_flying: bool = false
			var target_y: float = h_now
			if over_liquid:
				is_flying = true
				target_y = maxf(liq_y + 0.56, smooth_y - 2.0 * dt)
			elif h_now < chord_y - 0.16 or h_now < smooth_y - 0.24 or absf(slope_pitch) > 0.54:
				is_flying = true
				target_y = maxf(maxf(h_now, chord_y) + 0.34, smooth_y - 2.2 * dt)
			else:
				is_flying = false
				target_y = h_now
			smooth_y = lerpf(smooth_y, target_y, clampf(dt * (9.5 if is_flying else 14.0), 0.0, 1.0))
			if not is_flying and absf(smooth_y - h_now) < 0.04:
				smooth_y = h_now

			var drone_world := Vector3(world_px, smooth_y, world_pz)
			node.global_position = drone_world
			var drone_yaw: float = atan2(fwd_xz.x, fwd_xz.y)
			var drone_pitch: float = 0.20 if is_flying else clampf(-slope_pitch, -0.42, 0.42)
			node.rotation = Vector3(drone_pitch, drone_yaw, 0.0)
			node.scale = Vector3.ONE
			if node.has_method("set_repair_drone_state"):
				node.set_repair_drone_state(is_flying, horiz_spd, dt)

			var p_col: Color = players[owner_id].get("primary_color", GameSession.get_livery_primary(owner_id)) if (owner_id >= 0 and owner_id < players.size()) else GameSession.get_livery_primary(owner_id)
			_repair_proj_state[pid] = {
				"smooth_y": smooth_y,
				"world_pos": drone_world,
				"sim_xz": Vector2(pos.x, pos.z),
				"owner_id": owner_id,
				"team_color": p_col,
			}
		elif ut == 14 and not is_aa:
			# Virus Delivery Rocket: flies nose-first, then jettisons outer fairing casing to release infecting cyber-bug along same trajectory!
			var v_age: float = float(p.get("age", 0.0))
			var v_fwd: Vector3 = vel.normalized() if vel.length_squared() > 0.0001 else Vector3.UP
			var v_ref: Vector3 = Vector3.UP if absf(v_fwd.y) < 0.94 else Vector3.RIGHT
			var v_right: Vector3 = v_ref.cross(v_fwd).normalized()
			var v_z: Vector3 = v_right.cross(v_fwd).normalized()
			if not _virus_ejected.has(pid):
				var b_mi0 := node.get_node_or_null("VirusBug") as MeshInstance3D
				var c_mi0 := node.get_node_or_null("Mesh") as MeshInstance3D
				_virus_ejected[pid] = {
					"pos": node.global_position,
					"ejected": false,
					"jitter_t": 0.0,
					"bug_mesh": b_mi0.mesh if b_mi0 != null else null,
					"bug_mi": b_mi0,
					"casing_mi": c_mi0,
				}
			var ve: Dictionary = _virus_ejected[pid]
			ve["pos"] = node.global_position
			var bug_mi := ve.get("bug_mi") as MeshInstance3D
			var casing_v := ve.get("casing_mi") as MeshInstance3D
			if not bool(ve.get("ejected", false)) and v_age >= 0.22 and bug_mi != null:
				ve["ejected"] = true
				if casing_v != null and casing_v.mesh != null:
					var drop_v := MeshInstance3D.new()
					drop_v.mesh = casing_v.mesh
					projectiles_root.add_child(drop_v)
					drop_v.global_transform = casing_v.global_transform
					casing_v.visible = false
					var back_vv := -v_fwd * 2.4
					_falling_casings.append({
						"node": drop_v,
						"vel": Vector3(back_vv.x + vel.x * 0.30, maxf(-0.8, vel.y * 0.30 + 1.2), back_vv.z + vel.z * 0.30),
						"ang_vel": Vector3(5.2, -3.8, 4.4),
						"age": 0.0,
						"landed": false,
					})
			if bool(ve.get("ejected", false)):
				ve["jitter_t"] = float(ve.get("jitter_t", 0.0)) + dt
				var jt: float = float(ve["jitter_t"])
				var v_yaw: float = atan2(vel.x, vel.z)
				var v_pitch: float = clampf(-vel.y * 0.025, -0.36, 0.36)
				# Unfold & animate frantic crawling-bug skitter motion mid-flight as it homes toward building!
				if bug_mi != null:
					bug_mi.visible = true
					var unfold: float = clampf(jt / 0.16, 0.0, 1.0)
					bug_mi.scale = Vector3.ONE * lerpf(0.60, 1.18, unfold)
				node.rotation = Vector3(v_pitch + sin(jt * 38.0) * 0.06, v_yaw + cos(jt * 31.0) * 0.05, sin(jt * 44.0) * 0.08)
				node.scale = Vector3.ONE
			else:
				if bug_mi != null:
					bug_mi.visible = false
				node.basis = Basis(v_right, v_fwd, v_z).scaled(Vector3.ONE * 1.18)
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
			if ut == 19:
				var f_age: float = float(p.get("age", 0.0))
				# Track pure flight-plane right axis so pitch-up flip has ZERO corkscrew twist!
				if not _flare_ejected.has(pid) and f_age >= 0.20:
					_flare_ejected[pid] = {
						"pos": node.global_position,
						"hover_t": 0.0,
						"ejected": true,
						"flight_right": right_ax,
						"flip_start_basis": Basis(right_ax, fwd, z_ax),
						"flip_captured": false,
					}
					var casing_mi := node.get_node_or_null("Mesh") as MeshInstance3D
					if casing_mi != null and casing_mi.mesh != null:
						var drop := MeshInstance3D.new()
						drop.mesh = casing_mi.mesh
						projectiles_root.add_child(drop)
						drop.global_transform = casing_mi.global_transform
						casing_mi.visible = false
						var back_v := -vel.normalized() * 2.2 if vel.length_squared() > 0.01 else Vector3(1.2, 0.0, 0.8)
						_falling_casings.append({
							"node": drop,
							"vel": Vector3(back_v.x + vel.x * 0.25, maxf(-1.0, vel.y * 0.25), back_v.z + vel.z * 0.25),
							"ang_vel": Vector3(4.8, 3.2, -3.9),
							"age": 0.0,
							"landed": false,
						})
				if flare_hover:
					if not _flare_ejected.has(pid):
						_flare_ejected[pid] = {
							"pos": node.global_position,
							"hover_t": 0.0,
							"ejected": false,
							"flight_right": right_ax,
							"flip_start_basis": node.basis.orthonormalized(),
							"flip_captured": true,
						}
					var fe: Dictionary = _flare_ejected[pid]
					fe["pos"] = node.global_position
					if not bool(fe.get("flip_captured", false)):
						var cur_b: Basis = node.basis.orthonormalized()
						fe["flip_start_basis"] = cur_b
						fe["flight_right"] = cur_b.x.normalized()
						fe["flip_captured"] = true
					var ht: float = float(fe.get("hover_t", 0.0)) + dt
					fe["hover_t"] = ht
					# Pure pitch-plane upright basis preserving exact flight_right (+X) -> zero roll/yaw twist!
					var fr: Vector3 = (fe.get("flight_right", Vector3.RIGHT) as Vector3).normalized()
					var up_z: Vector3 = fr.cross(Vector3.UP).normalized()
					var up_basis := Basis(fr, Vector3.UP, up_z)
					var start_b: Basis = fe.get("flip_start_basis", up_basis)
					# Smooth eased pitch-up over 0.65s (matches RCS jet firing!)
					var flip_u: float = clampf(ht / 0.65, 0.0, 1.0)
					var ease_u: float = flip_u * flip_u * (3.0 - 2.0 * flip_u)
					var q0: Quaternion = start_b.orthonormalized().get_rotation_quaternion()
					var q1: Quaternion = up_basis.orthonormalized().get_rotation_quaternion()
					node.basis = Basis(q0.slerp(q1, ease_u)).scaled(Vector3.ONE * sc_mult)

					# Animate welded RCS cold-gas pitch-plane jets (fade in smoothly, taper cleanly as upright completes)
					var rcs_n := node.get_node_or_null("RcsJets") as Node3D
					if rcs_n != null:
						var rcs_env: float = sin(clampf(flip_u, 0.0, 1.0) * PI)
						rcs_n.visible = (flip_u < 0.98 and rcs_env > 0.05)
						if rcs_n.visible:
							var rcs_len: float = clampf(0.35 + 0.85 * rcs_env, 0.25, 1.15)
							var rcs_rad: float = 0.72 + 0.35 * rcs_env
							for piv_name in ["RcsPivotTop", "RcsPivotBot"]:
								var piv := rcs_n.get_node_or_null(piv_name) as Node3D
								if piv != null:
									piv.scale = Vector3(rcs_rad, rcs_len, rcs_rad)

					# Animate bottom rocket booster flame inside machined engine bell:
					# gentle ignition for retro-braking (0.22s..0.90s), then full roaring burn for zip-up (0.90s..1.38s)!
					var boost_n := node.get_node_or_null("BoosterFlame") as Node3D
					if boost_n != null:
						boost_n.visible = (ht >= 0.22)
						if boost_n.visible:
							var ign_ramp: float = clampf((ht - 0.22) / 0.22, 0.0, 1.0)
							var zip_ramp: float = clampf((ht - 0.88) / 0.14, 0.0, 1.0)
							var len_sc: float = lerpf(0.75 * ign_ramp, 1.85, zip_ramp)
							var rad_sc: float = lerpf(0.82 * ign_ramp, 1.22, zip_ramp)
							boost_n.scale = Vector3(maxf(0.25, rad_sc), maxf(0.25, len_sc), maxf(0.25, rad_sc))

					var f_light := node.get_node_or_null("FlareBurnLight") as OmniLight3D
					if f_light != null:
						var zip_k: float = clampf((ht - 0.88) / 0.14, 0.0, 1.0)
						f_light.light_energy = lerpf(1.4, 3.4, zip_k)
						f_light.omni_range = lerpf(6.0, 13.0, zip_k)
				else:
					node.basis = Basis(right_ax, fwd, z_ax).scaled(Vector3.ONE * sc_mult)
					if _flare_ejected.has(pid):
						var fe_fly: Dictionary = _flare_ejected[pid]
						fe_fly["pos"] = node.global_position
						fe_fly["flight_right"] = right_ax
			else:
				node.basis = Basis(right_ax, fwd, z_ax).scaled(Vector3.ONE * sc_mult)

		if node.has_method("update_visual"):
			node.update_visual(p, dt)

	if not threat_pos.is_empty():
		var max_r2: float = 28.0 * 28.0
		for eid in _entity_types.keys():
			if int(_entity_types[eid]) != 8:
				continue
			var aa_node: Node3D = _entity_nodes.get(eid)
			if aa_node == null or not is_instance_valid(aa_node) or not aa_node.visible:
				continue
			if not (aa_node is UnitVisual):
				continue
			var aa_meta: Dictionary = _entity_meta_cache.get(eid, {})
			var aa_team: int = int(aa_meta.get("owner_team", -1))
			var aa_pos: Vector3 = aa_node.global_position
			var best_d2: float = max_r2
			var best_p := Vector3.ZERO
			var found_threat: bool = false
			for ti in range(threat_pos.size()):
				if threat_team[ti] == aa_team:
					continue
				var tp: Vector3 = threat_pos[ti]
				var dx: float = tp.x - aa_pos.x
				var dz: float = tp.z - aa_pos.z
				var d2: float = dx * dx + dz * dz
				if d2 < best_d2:
					best_d2 = d2
					best_p = tp
					found_threat = true
			if found_threat:
				(aa_node as UnitVisual).track_air_target(best_p)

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
		if _repair_proj_state.has(pid):
			var rinfo: Dictionary = _repair_proj_state[pid]
			_repair_proj_state.erase(pid)
			if vfx != null and vfx.has_method("spawn_repair_bot_swarm"):
				var imp_w: Vector3 = rinfo.get("world_pos", Vector3.ZERO)
				var imp_xz: Vector2 = rinfo.get("sim_xz", Vector2.ZERO)
				var r_owner: int = int(rinfo.get("owner_id", 0))
				var r_col: Color = rinfo.get("team_color", Color(0.24, 0.94, 0.56))
				var targets: Array = []
				for eid in _entity_nodes.keys():
					var enode: Node3D = _entity_nodes[eid]
					if enode == null or not is_instance_valid(enode) or not enode.visible:
						continue
					var emeta: Dictionary = _entity_meta_cache.get(eid, {})
					if int(emeta.get("owner_id", -1)) != r_owner:
						continue
					var d_xz: Vector2 = Vector2(enode.global_position.x - imp_w.x, enode.global_position.z - imp_w.z)
					if d_xz.length() <= 4.4:
						targets.append(enode.global_position + Vector3(0.0, 0.52, 0.0))
				vfx.spawn_repair_bot_swarm(imp_w, r_col, targets)
		if _virus_ejected.has(pid):
			var ve_end: Dictionary = _virus_ejected[pid]
			var v_pos: Vector3 = ve_end.get("pos", Vector3.ZERO)
			var b_mesh: Mesh = ve_end.get("bug_mesh") as Mesh
			_virus_ejected.erase(pid)
			if vfx != null and vfx.has_method("spawn_explosion"):
				vfx.spawn_explosion(v_pos, 2.2, Color(1.0, 0.16, 0.18))
			# If the infecting bug landed near a building, animate it latching & burrowing into the building!
			if b_mesh != null:
				var best_e_pos := Vector3.ZERO
				var best_d2: float = 16.0
				for eid in _entity_nodes.keys():
					var enode: Node3D = _entity_nodes[eid]
					if enode == null or not is_instance_valid(enode) or not enode.visible:
						continue
					var d2: float = Vector2(enode.global_position.x - v_pos.x, enode.global_position.z - v_pos.z).length_squared()
					if d2 < best_d2:
						best_d2 = d2
						best_e_pos = enode.global_position + Vector3(0.0, 0.62, 0.0)
				if best_d2 < 16.0:
					var hbug := MeshInstance3D.new()
					hbug.mesh = b_mesh
					projectiles_root.add_child(hbug)
					var dir_in: Vector3 = (best_e_pos - v_pos)
					var start_p: Vector3 = best_e_pos - (dir_in.normalized() * 0.95 if dir_in.length_squared() > 0.01 else Vector3(0.85, -0.2, 0.0))
					hbug.global_position = start_p
					hbug.look_at(best_e_pos, Vector3.UP)
					_hacking_bugs.append({
						"node": hbug,
						"start_pos": start_p,
						"target_pos": best_e_pos,
						"age": 0.0,
						"dur": 0.85,
					})
		if _flare_ejected.has(pid):
			var fe_end: Dictionary = _flare_ejected[pid]
			var f_pos: Vector3 = fe_end.get("pos", Vector3.ZERO)
			_flare_ejected.erase(pid)
			if vfx != null and vfx.has_method("spawn_explosion"):
				vfx.spawn_explosion(f_pos, 4.6, Color(1.0, 0.42, 0.10))
			# High-altitude warm orange illumination flash casting clear orange light onto the lunar ground
			var burst_l := OmniLight3D.new()
			burst_l.light_color = Color(1.0, 0.46, 0.12)
			burst_l.light_energy = 9.5
			burst_l.omni_range = 38.0
			burst_l.omni_attenuation = 0.78
			burst_l.shadow_enabled = false
			projectiles_root.add_child(burst_l)
			burst_l.global_position = f_pos
			_flare_burst_lights.append({
				"light": burst_l,
				"age": 0.0,
				"max_age": 3.5,
				"peak_energy": 9.5,
			})
		var n: Node = _proj_nodes[pid]
		if is_instance_valid(n):
			n.queue_free()
		_proj_nodes.erase(pid)

	# Fade high-altitude flare burst ground-illumination lights
	for i in range(_flare_burst_lights.size() - 1, -1, -1):
		var fl: Dictionary = _flare_burst_lights[i]
		var ln := fl.get("light") as OmniLight3D
		var age: float = float(fl.get("age", 0.0)) + dt
		var max_age: float = float(fl.get("max_age", 3.5))
		fl["age"] = age
		if ln == null or not is_instance_valid(ln) or age >= max_age:
			if is_instance_valid(ln):
				ln.queue_free()
			_flare_burst_lights.remove_at(i)
			continue
		var k: float = 1.0 - clampf(age / max_age, 0.0, 1.0)
		ln.light_energy = float(fl.get("peak_energy", 9.5)) * (k * k)

	# Step ejected falling flare casings down to the lunar surface
	for i in range(_falling_casings.size() - 1, -1, -1):
		var fc: Dictionary = _falling_casings[i]
		var fn := fc.get("node") as MeshInstance3D
		var age: float = float(fc.get("age", 0.0)) + dt
		fc["age"] = age
		if fn == null or not is_instance_valid(fn) or age > 4.0:
			if is_instance_valid(fn):
				fn.queue_free()
			_falling_casings.remove_at(i)
			continue
		if not bool(fc.get("landed", false)):
			var fvel: Vector3 = fc["vel"]
			fvel.y -= 14.0 * dt
			fc["vel"] = fvel
			fn.global_position += fvel * dt
			var av: Vector3 = fc["ang_vel"]
			fn.rotate_x(av.x * dt)
			fn.rotate_y(av.y * dt)
			fn.rotate_z(av.z * dt)
			var ground_y: float = sim.get_terrain_height(fn.global_position.x, fn.global_position.z) + 0.14
			if fn.global_position.y <= ground_y:
				fn.global_position.y = ground_y
				fc["landed"] = true

	# Step Virus infecting bugs latching & burrowing into struck buildings
	for i in range(_hacking_bugs.size() - 1, -1, -1):
		var hb: Dictionary = _hacking_bugs[i]
		var hn := hb.get("node") as MeshInstance3D
		var age: float = float(hb.get("age", 0.0)) + dt
		var dur: float = maxf(0.1, float(hb.get("dur", 0.85)))
		hb["age"] = age
		if hn == null or not is_instance_valid(hn) or age >= dur:
			if is_instance_valid(hn):
				hn.queue_free()
			_hacking_bugs.remove_at(i)
			continue
		var u: float = clampf(age / dur, 0.0, 1.0)
		var sp: Vector3 = hb["start_pos"]
		var tp: Vector3 = hb["target_pos"]
		# Crawl inward for first 55%, then burrow inside the building hull while rapidly vibrating!
		var crawl_u: float = clampf(u / 0.55, 0.0, 1.0)
		var burrow_u: float = clampf((u - 0.55) / 0.45, 0.0, 1.0)
		var jitter := Vector3(sin(age * 62.0), cos(age * 54.0), sin(age * 71.0)) * (0.045 * (1.0 - burrow_u * 0.4))
		hn.global_position = sp.lerp(tp, crawl_u * 0.65 + burrow_u * 0.35) + jitter
		hn.scale = Vector3.ONE * lerpf(1.18, 0.12, burrow_u * burrow_u)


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
	terrain_dirty: bool,
	state_changed: bool = true
) -> void:
	if hud == null:
		return

	# Cache launcher metadata, income, and best capacitor per (state_version, local_pid, selected_launcher_id)
	if state_changed or _cached_state_version != _cached_hud_ver or local_pid != _cached_hud_pid or _selected_launcher_id != _cached_hud_sel_id:
		_cached_hud_ver = _cached_state_version
		_cached_hud_pid = local_pid
		_cached_hud_sel_id = _selected_launcher_id

		_cached_sel_launcher = {}
		_cached_est_income = 7
		for e in entities:
			if not e.get("alive", false):
				continue
			var eid: int = int(e.get("id", -1))
			if eid == _selected_launcher_id:
				var l_ut: int = int(e.get("type", 0))
				var l_def: Dictionary = _unit_defs_by_type.get(l_ut, {})
				_cached_sel_launcher = {
					"id": eid,
					"type": l_ut,
					"hp": int(e.get("hp", 5)),
					"max_hp": int(e.get("max_hp", 5)),
					"short_name": str(l_def.get("short_name", "CORE HUB")),
					"name": str(l_def.get("name", "Command Hub")),
					"can_build_structures": bool(l_def.get("can_build_structures", true)),
					"launch_range": float(l_def.get("launch_range", 26.0)),
				}
			if int(e.get("owner_id", -1)) == local_pid and int(e.get("type", 0)) == 15:
				if int(e.get("emp_turns", 0)) == 0 and int(e.get("virus_turns", 0)) == 0:
					_cached_est_income += 3 if int(e.get("linked_vent_idx", -1)) >= 0 else 1

		_cached_launcher_rank = 1
		for i in range(valid_launchers.size()):
			if int(valid_launchers[i]) == _selected_launcher_id:
				_cached_launcher_rank = i + 1
				break

		_cached_best_cap = _find_best_redeemable_capacitor(local_pid, entities) if _enable_5e_units else {"id": -1, "stored_energy": 0}

	# Compute projected floating Armor/HP bars ONLY when camera moved, state/fog/selection changed, viewport resized, or a balloon is bobbing
	var ws: float = float(ms.get("world_size", 144.0))
	var fog_enabled: bool = bool(ms.get("fog_enabled", true))
	if _is_replay_mode:
		fog_enabled = (_replay_viewer_mode >= 0) and bool(ms.get("fog_enabled", true))
	var viewer_id: int = _replay_viewer_mode if (_is_replay_mode and _replay_viewer_mode >= 0) else int(ms.get("viewer_player_id", local_pid))
	var vp_rect: Rect2 = get_viewport().get_visible_rect()
	var show_bars: bool = GameSession.show_health_bars
	var armor_bars_dirty: bool = camera.moved_this_frame \
		or state_changed or terrain_dirty \
		or _has_visible_balloon \
		or show_bars != _last_show_health_bars \
		or _see_enemy_health != _last_see_enemy_health \
		or _cached_state_version != _last_armor_ver \
		or viewer_id != _last_armor_viewer \
		or _selected_launcher_id != _last_armor_sel_id \
		or vp_rect.size != _last_armor_vp_size

	if armor_bars_dirty:
		_last_show_health_bars = show_bars
		_last_see_enemy_health = _see_enemy_health
		_last_armor_ver = _cached_state_version
		_last_armor_viewer = viewer_id
		_last_armor_sel_id = _selected_launcher_id
		_last_armor_vp_size = vp_rect.size
		_cached_armor_bars.clear()
		if show_bars:
			var viewer_team_hp: int = int(players[viewer_id].get("team", viewer_id)) if (viewer_id >= 0 and viewer_id < players.size()) else viewer_id
			for e in entities:
				if not e.get("alive", false):
					continue
				var eid: int = int(e.get("id", -1))
				var meta: Dictionary = _entity_meta_cache.get(eid, {})
				if not meta.is_empty() and not bool(meta["vis"]):
					continue
				var owner_id: int = int(e.get("owner_id", 0))
				var e_team_hp: int = int(players[owner_id].get("team", owner_id)) if (owner_id >= 0 and owner_id < players.size()) else owner_id
				var is_allied_hp: bool = bool(meta.get("allied", e_team_hp == viewer_team_hp))
				# Tactical Intel rule: when "See Enemy Health" is OFF (default), enemies show ONLY damage-scaled smoke!
				if not _see_enemy_health and not is_allied_hp:
					continue
				var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
				var rel: Vector2 = GameSession.wrap_delta_2d(camera.focus_xz, pos_xz, ws)
				if absf(rel.x) > 88.0 or absf(rel.y) > 88.0:
					continue
				var ut: int = int(e.get("type", 0))
				var top_y: float = 2.40
				if ut == 9 or ut == 21: # Tall spires: Tower & Pylon
					top_y = 3.25
				elif ut == 0 or ut == 27: # Command Core & Redundancy Hub
					top_y = 3.15
				elif ut == 26: # Relay Hub
					top_y = 2.75
				elif ut == 11: # Scout Balloon
					top_y = 2.55
				elif ut == 12: # Compact 0.25x Crawler
					top_y = 1.15
				elif ut == 3 or ut == 10 or ut == 14: # Bridge, Mine, Decoy
					top_y = 1.65
				var base_y: float = float(meta.get("seat_y", e.get("y", 0.0)))
				if ut == 11:
					var gh: float = float(meta["balloon_gh"]) if not meta.is_empty() else sim.get_liquid_surface(pos_xz.x, pos_xz.y)
					base_y = maxf(7.6, gh + 4.8) + sin(_time_sec * 1.8 + float(eid)) * 0.25
				var wp3 := Vector3(camera.focus_xz.x + rel.x, base_y + top_y, camera.focus_xz.y + rel.y)
				if camera.is_position_behind(wp3):
					continue
				var scr: Vector2 = camera.unproject_position(wp3)
				if scr.x > 36.0 and scr.x < vp_rect.size.x - 360.0 and scr.y > 48.0 and scr.y < vp_rect.size.y - 18.0:
					var col_id: int = int(players[owner_id].get("color_id", owner_id)) if (owner_id >= 0 and owner_id < players.size()) else owner_id
					var emis_col: Color = players[owner_id].get("emissive_color", GameSession.get_livery_emissive(col_id)) if (owner_id >= 0 and owner_id < players.size()) else GameSession.get_livery_emissive(col_id)
					var team_id: int = int(players[owner_id].get("team", owner_id)) if (owner_id >= 0 and owner_id < players.size()) else owner_id
					_cached_armor_bars.append({
						"screen_pos": scr,
						"hp": int(e.get("hp", 1)),
						"max_hp": int(e.get("max_hp", 1)),
						"color": emis_col,
						"team": team_id,
						"selected": eid == _selected_launcher_id,
						"emp_turns": int(e.get("emp_turns", 0)),
						"virus_turns": int(e.get("virus_turns", 0)),
					})

	var clock_sec: int = maxi(0, int(ceil(float(ms.get("turn_clock", 0.0)))))
	var hud_dirty: bool = _hud_force_sync or state_changed or terrain_dirty or armor_bars_dirty \
		or _charging \
		or _launch_mode != _last_hud_launch_mode \
		or _selected_launcher_id != _last_hud_sel_launcher \
		or _selected_unit_type != _last_hud_sel_unit \
		or local_pid != _last_hud_local_pid \
		or is_local_turn != _last_hud_is_local_turn \
		or clock_sec != _last_hud_clock_sec \
		or absf(_aim_angle_rad - _last_hud_aim_angle) > 0.0002 \
		or _last_state_hash != _last_hud_state_hash

	if hud_dirty and hud.has_method("update_hud_state"):
		_last_hud_launch_mode = _launch_mode
		_last_hud_sel_launcher = _selected_launcher_id
		_last_hud_sel_unit = _selected_unit_type
		_last_hud_local_pid = local_pid
		_last_hud_is_local_turn = is_local_turn
		_last_hud_clock_sec = clock_sec
		_last_hud_aim_angle = _aim_angle_rad
		_last_hud_state_hash = _last_state_hash

		var treaty_rounds: int = int(ms.get("treaty_rounds", 0))
		var round_num: int = int(ms.get("round_number", 1))
		var treaty_remaining: int = maxi(0, treaty_rounds - round_num + 1) if bool(ms.get("treaty_active", false)) else 0

		var sn_hud := _steam_net()
		var is_online_hud: bool = (sn_hud != null and sn_hud.is_online_match())
		var is_host_hud: bool = (not is_online_hud) or (sn_hud != null and sn_hud.is_host)

		_hud_state_dict["state_version"] = _cached_state_version
		_hud_state_dict["round_number"] = round_num
		_hud_state_dict["phase"] = int(ms.get("phase", 0))
		_hud_state_dict["current_turn_player"] = int(ms.get("current_turn_player", 0))
		_hud_state_dict["local_player_id"] = local_pid
		_hud_state_dict["is_local_turn"] = is_local_turn
		_hud_state_dict["treaty_active"] = bool(ms.get("treaty_active", false))
		_hud_state_dict["treaty_remaining"] = treaty_remaining
		_hud_state_dict["turn_clock"] = float(ms.get("turn_clock", 0.0))
		_hud_state_dict["turn_time_sec"] = int(ms.get("turn_time_sec", 60))
		_hud_state_dict["solar_wind"] = ms.get("solar_wind", Vector2.ZERO)
		_hud_state_dict["weather"] = {}
		_hud_state_dict["generation_turn_order"] = ms.get("turn_order", [])
		_hud_state_dict["players"] = players
		_hud_state_dict["local_income"] = _cached_est_income
		_hud_state_dict["selected_launcher"] = _cached_sel_launcher
		_hud_state_dict["launcher_rank"] = _cached_launcher_rank
		_hud_state_dict["launcher_total"] = maxi(1, valid_launchers.size())
		_hud_state_dict["selected_unit_type"] = _selected_unit_type
		_hud_state_dict["launch_mode"] = _launch_mode
		_hud_state_dict["charging"] = _charging
		_hud_state_dict["power01"] = _power01
		_hud_state_dict["aim_angle_rad"] = _aim_angle_rad
		_hud_state_dict["aim_blocked"] = bool(_aim_block_info.get("blocked", false))
		_hud_state_dict["aim_block_reason"] = str(_aim_block_info.get("reason", ""))
		_hud_state_dict["has_crossing_warn"] = bool(_aim_block_info.get("has_crossing", false))
		_hud_state_dict["winner_id"] = int(ms.get("winner_id", -1))
		_hud_state_dict["winner_team"] = int(ms.get("winner_team", -1))
		_hud_state_dict["enable_5e_units"] = _enable_5e_units
		_hud_state_dict["enable_redundancy_hub"] = _enable_redundancy_hub
		_hud_state_dict["redeemable_capacitor_id"] = int(_cached_best_cap.get("id", -1))
		_hud_state_dict["redeemable_capacitor_energy"] = int(_cached_best_cap.get("stored_energy", 0))
		_hud_state_dict["is_online"] = is_online_hud
		_hud_state_dict["is_host"] = is_host_hud
		_hud_state_dict["world_size"] = ws
		_hud_state_dict["biome_id"] = int(ms.get("biome_id", 0))
		_hud_state_dict["state_hash"] = _last_state_hash
		_hud_state_dict["armor_bars"] = _cached_armor_bars
		_hud_state_dict["armor_bars_dirty"] = armor_bars_dirty
		hud.update_hud_state(_hud_state_dict)

	var radar_dirty: bool = _hud_force_sync or state_changed or terrain_dirty or camera.moved_this_frame
	if radar_dirty and hud.has_method("update_radar"):
		hud.update_radar(
			_cached_hf_img,
			_cached_liq_img,
			entities,
			flare_zones,
			_cached_vents,
			players,
			viewer_id,
			ws,
			int(ms.get("biome_id", 0)),
			camera.focus_xz,
			camera.get_yaw_rad(),
			camera.distance,
			fog_enabled,
			terrain_dirty,
			_cached_state_version
		)
	_hud_force_sync = false


func _on_steam_net_command_received(sender_steam_id: int, seq: int, cmd: Dictionary, expected_hash: int) -> void:
	var sn := _steam_net()
	if sn == null or not sn.is_online_match() or sim == null or not sim.has_method("execute_command"):
		return
	if seq > 0 and seq <= _last_applied_seq:
		return
	for existing in _pending_net_cmds:
		if seq > 0 and int(existing.get("seq", -1)) == seq:
			return
	var cmd_pid: int = int(cmd.get("player_id", -1))
	var players: Array = sim.get_players()
	if cmd_pid < 0 or cmd_pid >= players.size():
		return
	var pkind: int = int(players[cmd_pid].get("kind", 0))
	var host_sid: int = sn._get_host_steam_id() if sn.has_method("_get_host_steam_id") else 0
	var expected_sender: int = 0
	if pkind == 1:
		# BotAI commands are authoritative from the Host
		expected_sender = host_sid
	else:
		expected_sender = sn.get_steam_id_for_sim_pid(cmd_pid) if sn.has_method("get_steam_id_for_sim_pid") else 0
	# Authoritative host timeout EndTurn (kind == 1) is also valid when sent by Host
	var is_host_timeout: bool = (int(cmd.get("kind", -1)) == 1 and host_sid != 0 and sender_steam_id == host_sid)
	if expected_sender != 0 and sender_steam_id != expected_sender and not is_host_timeout:
		push_warning("Ignored P2P command from unexpected SteamID %d for sim player %d (expected %d)" % [sender_steam_id, cmd_pid, expected_sender])
		return

	_pending_net_cmds.append({
		"sender": sender_steam_id,
		"seq": seq,
		"cmd": cmd.duplicate(true),
		"expected_hash": expected_hash,
	})
	_pending_net_cmds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("seq", 0)) < int(b.get("seq", 0))
	)
	if int(sim.get_match_state().get("phase", 0)) == 0:
		_drain_pending_net_commands(sn)


func _on_steam_peer_disconnected(steam_id: int, player_name: String) -> void:
	var sn := _steam_net()
	if sn != null and sn.is_online_match() and sn.is_host and sim != null:
		var spid: int = sn.get_sim_pid_for_steam_id(steam_id) if sn.has_method("get_sim_pid_for_steam_id") else -1
		if spid >= 0 and sim.has_method("set_player_kind"):
			sim.set_player_kind(spid, 1) # Bot assumes command so match never softlocks!
			_cached_state_version = -1
			sn.broadcast_peer_takeover(spid, player_name)
			_show_toast("%s DISCONNECTED — BOT ASSUMED COMMAND" % player_name.to_upper(), 3.8)
			return
	_show_toast("%s DISCONNECTED" % player_name.to_upper(), 3.5)


func _on_steam_peer_takeover_received(sim_player_id: int, player_name: String) -> void:
	if sim != null and sim_player_id >= 0 and sim.has_method("set_player_kind"):
		sim.set_player_kind(sim_player_id, 1)
		_cached_state_version = -1
	_show_toast("%s DISCONNECTED — BOT ASSUMED COMMAND" % player_name.to_upper(), 3.8)


func _on_steam_resync_requested(requester_steam_id: int) -> void:
	var sn := _steam_net()
	if sn == null or not sn.is_online_match() or not sn.is_host or sim == null:
		return
	var cmds: Array = sim.get_replay_commands() if sim.has_method("get_replay_commands") else []
	var h: int = int(sim.compute_state_hash())
	sn.send_resync(requester_steam_id, _active_match_cfg, cmds, h)


func _on_steam_resync_received(match_cfg: Dictionary, commands: Array, host_hash: int) -> void:
	_resync_in_flight = false
	if sim == null or match_cfg.is_empty():
		return
	var sn := _steam_net()
	_active_match_cfg = match_cfg.duplicate(true)
	_enable_5e_units = bool(match_cfg.get("enable_5e_units", false))
	_enable_redundancy_hub = bool(match_cfg.get("enable_redundancy_hub", false))
	_see_enemy_health = bool(match_cfg.get("see_enemy_health", false))
	_match_geothermal_vents = bool(match_cfg.get("geothermal_vents", false))
	_pending_net_cmds.clear()
	_sim_accumulator = 0.0
	_clear_visual_nodes()
	sim.start_match(match_cfg)
	if sim.has_method("set_auto_timeout_enabled"):
		sim.set_auto_timeout_enabled(false)

	var max_seq: int = 0
	for c in commands:
		var cd: Dictionary = c as Dictionary
		var cseq: int = int(cd.get("seq", 0))
		if cseq > max_seq:
			max_seq = cseq
		# Step sim at fixed SIM_DT until PlayerAim before applying next command
		var guard: int = 0
		while int(sim.get_match_state().get("phase", 0)) != 0 and int(sim.get_match_state().get("phase", 0)) != 3 and guard < 2400:
			sim.step_sim(SIM_DT)
			guard += 1
		sim.execute_command(cd)
		guard = 0
		while int(sim.get_match_state().get("phase", 0)) != 0 and int(sim.get_match_state().get("phase", 0)) != 3 and guard < 2400:
			sim.step_sim(SIM_DT)
			guard += 1

	_last_applied_seq = max_seq
	if sn != null and sn.has_method("sync_seq"):
		sn.sync_seq(max_seq)
	_cached_state_version = -1
	_last_state_hash = int(sim.compute_state_hash())
	if host_hash != 0 and _last_state_hash == host_hash:
		_show_toast("RESYNC COMPLETE // LOCKSTEP RESTORED", 2.8)
	else:
		_show_toast("RESYNC APPLIED (HASH=%d)" % _last_state_hash, 3.0)


func _on_steam_pause_state_received(paused_now: bool, by_name: String) -> void:
	_net_sim_paused = paused_now
	_show_toast(("%s PAUSED MATCH" % by_name.to_upper()) if paused_now else ("%s RESUMED MATCH" % by_name.to_upper()), 2.4)


func _on_steam_rematch_received(_match_cfg: Dictionary) -> void:
	_start_configured_match()


# ==============================================================================
# REPLAY ARCHIVE SAVE & SPECTATOR PLAYBACK SYSTEM
# ==============================================================================

func _auto_save_completed_replay(ms: Dictionary, players: Array) -> void:
	if _is_replay_mode or sim == null or not sim.has_method("get_replay_commands"):
		return
	var cmds: Array = sim.get_replay_commands()
	if cmds.is_empty():
		return
	var fhash: int = int(sim.compute_state_hash())
	var saved_p: String = GameSession.save_replay_archive(_active_match_cfg, cmds, ms, players, fhash)
	if not saved_p.is_empty():
		_show_toast("MATCH REPLAY SAVED TO REPLAY THEATRE", 3.0)


func _on_manual_save_replay() -> void:
	if _is_replay_mode or sim == null or not sim.has_method("get_replay_commands"):
		return
	var cmds: Array = sim.get_replay_commands()
	var ms: Dictionary = sim.get_match_state()
	var players: Array = sim.get_players()
	var fhash: int = int(sim.compute_state_hash())
	var saved_p: String = GameSession.save_replay_archive(_active_match_cfg, cmds, ms, players, fhash)
	if not saved_p.is_empty():
		_show_toast("REPLAY ARCHIVED (%d CMDS) // %s" % [cmds.size(), saved_p.get_file()], 2.8)
	else:
		_show_toast("FAILED TO SAVE REPLAY ARCHIVE", 2.4)


func _setup_replay_transport_bar() -> void:
	if _replay_bar_layer != null and is_instance_valid(_replay_bar_layer):
		_replay_bar_layer.queue_free()
		_replay_bar_layer = null
	_replay_speed_btns.clear()
	if not _is_replay_mode:
		return

	_replay_bar_layer = CanvasLayer.new()
	_replay_bar_layer.name = "ReplayTransportLayer"
	_replay_bar_layer.layer = 20
	add_child(_replay_bar_layer)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -450.0
	panel.offset_right = 450.0
	panel.offset_top = -78.0
	panel.offset_bottom = -14.0
	panel.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.055, 0.08, 0.15, 0.94), Color(0.56, 0.76, 0.98, 0.96), 10, 14.0, 8.0))
	_replay_bar_layer.add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	panel.add_child(hbox)

	_replay_play_btn = Button.new()
	_replay_play_btn.text = "PAUSE"
	_replay_play_btn.custom_minimum_size = Vector2(86, 36)
	_replay_play_btn.focus_mode = Control.FOCUS_NONE
	_replay_play_btn.pressed.connect(_toggle_replay_play)
	hbox.add_child(_replay_play_btn)

	var step_btn := Button.new()
	step_btn.text = "STEP >"
	step_btn.custom_minimum_size = Vector2(78, 36)
	step_btn.focus_mode = Control.FOCUS_NONE
	UIThemeFX.apply_candy_pill_button(step_btn, Color(0.28, 0.50, 0.80), Color(1.0, 1.0, 1.0))
	step_btn.pressed.connect(func(): _replay_step_once = true)
	hbox.add_child(step_btn)

	for spd in [0.5, 1.0, 2.0, 4.0]:
		var sb := Button.new()
		sb.text = "%gx" % spd
		sb.custom_minimum_size = Vector2(46, 36)
		sb.focus_mode = Control.FOCUS_NONE
		var s_cap: float = spd
		sb.pressed.connect(func(): _set_replay_speed(s_cap))
		hbox.add_child(sb)
		_replay_speed_btns.append(sb)

	_replay_status_label = Label.new()
	_replay_status_label.text = "REPLAY // CMD 0 / %d" % _replay_cmds.size()
	_replay_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_replay_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_replay_status_label.add_theme_font_size_override("font_size", 12)
	_replay_status_label.add_theme_color_override("font_color", Color(0.96, 0.90, 0.42))
	hbox.add_child(_replay_status_label)

	_replay_vision_btn = Button.new()
	_replay_vision_btn.text = "VISION: ALL"
	_replay_vision_btn.custom_minimum_size = Vector2(114, 36)
	_replay_vision_btn.focus_mode = Control.FOCUS_NONE
	_replay_vision_btn.pressed.connect(_cycle_replay_vision)
	hbox.add_child(_replay_vision_btn)

	var restart_btn := Button.new()
	restart_btn.text = "RESTART"
	restart_btn.custom_minimum_size = Vector2(84, 36)
	restart_btn.focus_mode = Control.FOCUS_NONE
	UIThemeFX.apply_candy_pill_button(restart_btn, Color(0.38, 0.48, 0.68), Color(1.0, 1.0, 1.0))
	restart_btn.pressed.connect(func(): _start_configured_match())
	hbox.add_child(restart_btn)

	var exit_btn := Button.new()
	exit_btn.text = "THEATRE"
	exit_btn.custom_minimum_size = Vector2(92, 36)
	exit_btn.focus_mode = Control.FOCUS_NONE
	UIThemeFX.apply_candy_pill_button(exit_btn, Color(0.78, 0.22, 0.24), Color(1.0, 1.0, 1.0))
	exit_btn.pressed.connect(func():
		GameSession.clear_replay_mode()
		GameSession.transition_to_scene(get_tree(), "res://scenes/ui/ReplayTheatre.tscn", 0.24, 0.24)
	)
	hbox.add_child(exit_btn)

	_refresh_replay_bar_ui()


func _toggle_replay_play() -> void:
	_replay_playing = not _replay_playing
	_refresh_replay_bar_ui()


func _set_replay_speed(spd: float) -> void:
	_replay_speed = spd
	_refresh_replay_bar_ui()


func _cycle_replay_vision() -> void:
	var pcnt: int = _cached_players.size()
	if pcnt <= 0:
		_replay_viewer_mode = -1
	else:
		_replay_viewer_mode += 1
		if _replay_viewer_mode >= pcnt:
			_replay_viewer_mode = -1
	if _replay_viewer_mode >= 0 and sim != null and sim.has_method("set_viewer_player"):
		sim.set_viewer_player(_replay_viewer_mode)
	_entity_meta_ver = -2
	_last_armor_ver = -2
	_hud_force_sync = true
	_refresh_replay_bar_ui()


func _refresh_replay_bar_ui() -> void:
	if not _is_replay_mode:
		return
	if _replay_play_btn != null:
		_replay_play_btn.text = "PAUSE" if _replay_playing else "PLAY"
		UIThemeFX.apply_candy_pill_button(_replay_play_btn, Color(0.84, 0.52, 0.16) if _replay_playing else Color(0.18, 0.72, 0.42), Color(1.0, 1.0, 1.0))
	var spds: Array[float] = [0.5, 1.0, 2.0, 4.0]
	for i in range(_replay_speed_btns.size()):
		var active_s: bool = is_equal_approx(_replay_speed, spds[i])
		UIThemeFX.apply_candy_pill_button(_replay_speed_btns[i], Color(0.22, 0.66, 0.90) if active_s else Color(0.20, 0.26, 0.40), Color(1.0, 1.0, 1.0))
	if _replay_vision_btn != null:
		if _replay_viewer_mode < 0:
			_replay_vision_btn.text = "VISION: ALL"
			UIThemeFX.apply_candy_pill_button(_replay_vision_btn, Color(0.52, 0.34, 0.84), Color(1.0, 1.0, 1.0))
		else:
			_replay_vision_btn.text = "POV: P%d" % (_replay_viewer_mode + 1)
			var col_v: Color = GameConstants.LIVERIES[_replay_viewer_mode % GameConstants.LIVERIES.size()]["emissive"]
			UIThemeFX.apply_candy_pill_button(_replay_vision_btn, col_v * 0.82, Color(1.0, 1.0, 1.0))


func _step_replay_playback(dt: float, ms: Dictionary, players: Array, phase: int) -> bool:
	var gen_num: int = int(ms.get("round_number", 1))
	var cur_pid: int = int(ms.get("current_turn_player", 0))
	var cur_name: String = str((players[cur_pid] as Dictionary).get("name", "P%d" % (cur_pid + 1))) if (cur_pid >= 0 and cur_pid < players.size()) else ""

	if _replay_cursor >= _replay_cmds.size():
		if not _replay_hash_checked and (phase == 0 or phase == 3):
			_replay_hash_checked = true
			var expected_h: int = str(_replay_data.get("final_hash", "0")).to_int()
			var actual_h: int = int(sim.compute_state_hash())
			var badge: String = "HASH VERIFIED" if (expected_h == 0 or actual_h == expected_h) else "HASH MISMATCH (%d)" % actual_h
			if _replay_status_label != null:
				_replay_status_label.text = "REPLAY %s • %d/%d CMDS • GEN %d" % [badge, _replay_cmds.size(), _replay_cmds.size(), gen_num]
			_show_toast("REPLAY PLAYBACK FINISHED (%s)" % badge, 3.0)
		return false

	if _replay_status_label != null:
		_replay_status_label.text = "CMD %d / %d  •  GEN %d  •  %s" % [_replay_cursor, _replay_cmds.size(), gen_num, cur_name.to_upper()]

	if phase != 0:
		return false
	if not _replay_playing and not _replay_step_once:
		return false

	if not _replay_step_once:
		_replay_delay_timer -= dt * _replay_speed
		if _replay_delay_timer > 0.0:
			return false

	_replay_step_once = false
	var next_cmd: Dictionary = (_replay_cmds[_replay_cursor] as Dictionary).duplicate(true)
	_replay_cursor += 1
	_replay_delay_timer = 0.55

	# Focus camera smoothly on launching structure so spectators always see the action
	var lid: int = int(next_cmd.get("launcher_id", -1))
	if lid > 0:
		for e in _cached_entities:
			if int(e.get("id", -1)) == lid:
				var p_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
				camera.jump_to(p_xz.x, p_xz.y, false)
				break

	if bool(sim.execute_command(next_cmd)):
		_cached_state_version = -1
		return true
	return false


# ==============================================================================
# 90-SECOND MULTIPLAYER RECONNECT GRACE BANNER UI
# ==============================================================================

func _ensure_reconnect_banner() -> void:
	if _reconnect_layer != null and is_instance_valid(_reconnect_layer):
		return
	_reconnect_layer = CanvasLayer.new()
	_reconnect_layer.name = "ReconnectBannerLayer"
	_reconnect_layer.layer = 32
	var anchor := Control.new()
	anchor.set_anchors_preset(Control.PRESET_TOP_WIDE)
	anchor.offset_top = 66.0
	anchor.offset_bottom = 176.0
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reconnect_layer.add_child(anchor)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(540, 82)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.085, 0.165, 0.94)
	sb.border_color = Color(0.98, 0.72, 0.24, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 18)
	panel.add_child(hbox)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 3)
	hbox.add_child(vbox)

	_reconnect_title_lbl = Label.new()
	_reconnect_title_lbl.add_theme_font_size_override("font_size", 18)
	_reconnect_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36))
	vbox.add_child(_reconnect_title_lbl)

	_reconnect_sub_lbl = Label.new()
	_reconnect_sub_lbl.add_theme_font_size_override("font_size", 13)
	_reconnect_sub_lbl.add_theme_color_override("font_color", Color(0.80, 0.88, 0.98))
	vbox.add_child(_reconnect_sub_lbl)

	_reconnect_action_btn = Button.new()
	_reconnect_action_btn.custom_minimum_size = Vector2(168, 38)
	_reconnect_action_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_reconnect_action_btn.pressed.connect(_on_reconnect_banner_action)
	hbox.add_child(_reconnect_action_btn)

	add_child(_reconnect_layer)


func _update_reconnect_banner(active: bool, player_name: String, remaining_sec: float, is_host_lost: bool) -> void:
	_reconnect_is_host_lost = is_host_lost
	if not active:
		if _reconnect_layer != null and is_instance_valid(_reconnect_layer):
			_reconnect_layer.visible = false
		return
	_ensure_reconnect_banner()
	_reconnect_layer.visible = true
	var sec_i: int = maxi(0, int(ceil(remaining_sec)))
	var sn := _steam_net()
	var am_host: bool = sn != null and sn.is_host
	if is_host_lost:
		_reconnect_title_lbl.text = "RECONNECTING TO HOST — %ds" % sec_i
		_reconnect_sub_lbl.text = "Match paused. Returning to Main Menu automatically if Host does not recover."
		_reconnect_action_btn.text = "LEAVE MATCH"
		_reconnect_action_btn.visible = true
	elif am_host:
		_reconnect_title_lbl.text = "RECONNECTING // %s — %ds" % [player_name.to_upper(), sec_i]
		_reconnect_sub_lbl.text = "Match paused while awaiting reconnect. Bot assumes command when timer expires."
		_reconnect_action_btn.text = "SKIP -> BOT"
		_reconnect_action_btn.visible = true
	else:
		_reconnect_title_lbl.text = "RECONNECTING // %s — %ds" % [player_name.to_upper(), sec_i]
		_reconnect_sub_lbl.text = "Match paused by Host while awaiting player reconnect."
		_reconnect_action_btn.visible = false


func _on_reconnect_banner_action() -> void:
	if _reconnect_is_host_lost:
		_on_return_to_menu()
		return
	var sn := _steam_net()
	if sn != null and sn.is_host and sn.has_method("force_skip_reconnect"):
		sn.force_skip_reconnect()


func _on_steam_reconnect_state_changed(active: bool, player_name: String, remaining_sec: float, is_host_lost: bool) -> void:
	_update_reconnect_banner(active, player_name, remaining_sec, is_host_lost)


func _on_steam_peer_reconnected(steam_id: int, sim_player_id: int, player_name: String) -> void:
	# Keep active match config's steam_id synced (essential for ENet LAN reconnects where peer ID changes!)
	if _active_match_cfg.has("players") and _active_match_cfg["players"] is Array:
		var plist: Array = _active_match_cfg["players"]
		var sn := _steam_net()
		var rslot: int = sn.get_roster_slot_for_sim_pid(sim_player_id) if (sn != null and sn.has_method("get_roster_slot_for_sim_pid")) else -1
		if rslot >= 0 and rslot < plist.size():
			plist[rslot]["steam_id"] = steam_id
			plist[rslot]["kind"] = 0
	if sim != null and sim_player_id >= 0 and sim.has_method("set_player_kind"):
		sim.set_player_kind(sim_player_id, 0)
		_cached_state_version = -1
	_on_steam_resync_requested(steam_id)
	_show_toast("%s RECONNECTED — SYNCING LOCKSTEP..." % player_name.to_upper(), 3.2)


func _on_steam_host_disconnected_timeout() -> void:
	_update_reconnect_banner(false, "", 0.0, false)
	_show_toast("HOST TIMED OUT AFTER 90s — RETURNING TO MENU", 3.5)
	_on_return_to_menu()
