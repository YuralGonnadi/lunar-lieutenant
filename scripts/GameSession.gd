class_name GameSession
extends RefCounted

## Static match configuration and session settings bridge between
## MainMenu, MatchSetup, MainScene, and HUD (no project.godot autoload required).

const BIOME_NAMES: Array[String] = [
	"LUNA", "MARS", "EUROPA", "TITAN", "TRITON", "MIRANDA",
	"IO", "ENCELADUS", "MERCURY", "VENUS", "CALLISTO",
	"PHOBOS", "PLUTO", "CERES", "OBERON"
]

const MAP_ARCHETYPES: Array[String] = [
	"BASINS", "ARCHIPELAGO", "CANYON", "CALDERA", "MESAS"
]

const WORLD_SIZES: Array[float] = [108.0, 144.0, 192.0]
const TREATY_OPTIONS: Array[int] = [0, 3, 5, 10]

const FACTION_NAMES: Array[String] = [
	"IRONWORKS", "BIOSPHERE", "AETHERIUM", "RUSTBELT"
]

const LIVERY_NAMES: Array[String] = [
	"EMERALD", "CRIMSON", "COBALT", "AMBER", "VIOLET", "CYAN", "MAGENTA", "SILVER"
]

const LIVERY_COLORS: Array[Color] = [
	Color(0.05, 0.34, 0.11), # 0: EMERALD (synced with GameConstants.LIVERIES)
	Color(0.42, 0.07, 0.08), # 1: CRIMSON
	Color(0.08, 0.20, 0.48), # 2: COBALT
	Color(0.46, 0.24, 0.05), # 3: AMBER
	Color(0.28, 0.09, 0.44), # 4: VIOLET
	Color(0.05, 0.34, 0.42), # 5: CYAN
	Color(0.44, 0.08, 0.30), # 6: MAGENTA
	Color(0.34, 0.37, 0.42), # 7: SILVER
]

const LIVERY_EMISSIVES: Array[Color] = [
	Color(0.16, 0.72, 0.28), # 0: EMERALD (synced with GameConstants.LIVERIES)
	Color(0.84, 0.22, 0.20), # 1: CRIMSON
	Color(0.24, 0.52, 0.96), # 2: COBALT
	Color(0.92, 0.56, 0.16), # 3: AMBER
	Color(0.64, 0.28, 0.92), # 4: VIOLET
	Color(0.18, 0.82, 0.94), # 5: CYAN
	Color(0.90, 0.28, 0.68), # 6: MAGENTA
	Color(0.76, 0.82, 0.90), # 7: SILVER
]

const AI_SKILL_NAMES: Array[String] = [
	"CADET", "CAPTAIN", "ADMIRAL", "PHANTOM"
]

const HUD_LAYOUT_CENTERED_DOCK: int = 0
const HUD_LAYOUT_FULL_RAIL: int = 1
const HUD_LAYOUT_NAMES: Array[String] = [
	"CENTERED DOCK", "FULL STYLIZED RAIL"
]

const VOICE_MODE_COMMS: int = 0
const VOICE_MODE_CHIMES: int = 1
const VOICE_MODE_NAMES: Array[String] = [
	"COMMS VOICES", "TACTICAL CHIMES"
]

const SETTINGS_PATH: String = "user://ll_settings.cfg"
const CUSTOM_MAPS_DIR: String = "user://custom_maps"
const REPLAYS_DIR: String = "user://replays"

class _SettingsBus extends RefCounted:
	signal settings_changed()

static var _settings_bus: _SettingsBus = _SettingsBus.new()
static var _settings_loaded: bool = false

static var match_config: Dictionary = {}
static var custom_map_path: String = ""
static var replay_mode: bool = false
static var replay_data: Dictionary = {}
static var ultra_sdfgi: bool = false
static var master_volume: float = 0.85
static var sfx_volume: float = 0.85
static var music_volume: float = 0.72
static var hud_layout_mode: int = HUD_LAYOUT_CENTERED_DOCK
static var voice_mode: int = VOICE_MODE_COMMS
static var geothermal_vents: bool = false
static var enable_5e_units: bool = false
static var shield_panel_destruction: bool = false
static var destructible_shield_pylons: bool = false
static var enable_redundancy_hub: bool = false
static var see_enemy_health: bool = false
static var unit_overrides: Dictionary = {} # unit_id (String) -> {field: value}
static var _base_units_cache: Array = []
static var show_health_bars: bool = true
static var hotkey_toggle_health_bars: int = KEY_B
static var hotkey_home_camera: int = KEY_H
static var hotkey_cycle_launcher: int = KEY_TAB
static var hotkey_redeem_capacitor: int = KEY_R
static var _native_res_applied: bool = false


static func get_settings_bus() -> _SettingsBus:
	return _settings_bus


static func load_settings() -> void:
	if _settings_loaded:
		return
	_settings_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	hud_layout_mode = clampi(int(cfg.get_value("ui", "hud_layout_mode", HUD_LAYOUT_CENTERED_DOCK)), 0, HUD_LAYOUT_NAMES.size() - 1)
	voice_mode = clampi(int(cfg.get_value("audio", "voice_mode", VOICE_MODE_COMMS)), 0, VOICE_MODE_NAMES.size() - 1)
	ultra_sdfgi = bool(cfg.get_value("graphics", "ultra_sdfgi", ultra_sdfgi))
	master_volume = clampf(float(cfg.get_value("audio", "master_volume", master_volume)), 0.0, 1.5)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", sfx_volume)), 0.0, 1.5)
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", music_volume)), 0.0, 1.5)
	geothermal_vents = bool(cfg.get_value("gameplay", "geothermal_vents", false))
	enable_5e_units = bool(cfg.get_value("gameplay", "enable_5e_units", false))
	shield_panel_destruction = bool(cfg.get_value("gameplay", "shield_panel_destruction", false))
	destructible_shield_pylons = bool(cfg.get_value("gameplay", "destructible_shield_pylons", false))
	enable_redundancy_hub = bool(cfg.get_value("gameplay", "enable_redundancy_hub", false))
	see_enemy_health = bool(cfg.get_value("tactical", "see_enemy_health", false))
	var ov_raw: String = str(cfg.get_value("unit_config", "overrides_json", ""))
	if not ov_raw.is_empty():
		var parsed: Variant = JSON.parse_string(ov_raw)
		if parsed is Dictionary:
			unit_overrides = (parsed as Dictionary).duplicate(true)
	show_health_bars = bool(cfg.get_value("ui", "show_health_bars", true))
	hotkey_toggle_health_bars = int(cfg.get_value("hotkeys", "toggle_health_bars", KEY_B))
	hotkey_home_camera = int(cfg.get_value("hotkeys", "home_camera", KEY_H))
	hotkey_cycle_launcher = int(cfg.get_value("hotkeys", "cycle_launcher", KEY_TAB))
	hotkey_redeem_capacitor = int(cfg.get_value("hotkeys", "redeem_capacitor", KEY_R))


static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "hud_layout_mode", hud_layout_mode)
	cfg.set_value("audio", "voice_mode", voice_mode)
	cfg.set_value("graphics", "ultra_sdfgi", ultra_sdfgi)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("gameplay", "geothermal_vents", geothermal_vents)
	cfg.set_value("gameplay", "enable_5e_units", enable_5e_units)
	cfg.set_value("gameplay", "shield_panel_destruction", shield_panel_destruction)
	cfg.set_value("gameplay", "destructible_shield_pylons", destructible_shield_pylons)
	cfg.set_value("gameplay", "enable_redundancy_hub", enable_redundancy_hub)
	cfg.set_value("tactical", "see_enemy_health", see_enemy_health)
	cfg.set_value("unit_config", "overrides_json", JSON.stringify(unit_overrides))
	cfg.set_value("ui", "show_health_bars", show_health_bars)
	cfg.set_value("hotkeys", "toggle_health_bars", hotkey_toggle_health_bars)
	cfg.set_value("hotkeys", "home_camera", hotkey_home_camera)
	cfg.set_value("hotkeys", "cycle_launcher", hotkey_cycle_launcher)
	cfg.set_value("hotkeys", "redeem_capacitor", hotkey_redeem_capacitor)
	cfg.save(SETTINGS_PATH)


static func set_hud_layout_mode(mode: int) -> void:
	load_settings()
	var clamped: int = clampi(mode, 0, HUD_LAYOUT_NAMES.size() - 1)
	if clamped == hud_layout_mode:
		return
	hud_layout_mode = clamped
	save_settings()
	_settings_bus.settings_changed.emit()


static func cycle_hud_layout_mode() -> int:
	load_settings()
	set_hud_layout_mode((hud_layout_mode + 1) % HUD_LAYOUT_NAMES.size())
	return hud_layout_mode


static func set_voice_mode(mode: int) -> void:
	load_settings()
	var clamped: int = clampi(mode, 0, VOICE_MODE_NAMES.size() - 1)
	if clamped == voice_mode:
		return
	voice_mode = clamped
	save_settings()
	_settings_bus.settings_changed.emit()


static func cycle_voice_mode() -> int:
	load_settings()
	set_voice_mode((voice_mode + 1) % VOICE_MODE_NAMES.size())
	return voice_mode


static func get_hud_layout_name() -> String:
	load_settings()
	return HUD_LAYOUT_NAMES[clampi(hud_layout_mode, 0, HUD_LAYOUT_NAMES.size() - 1)]


static func get_voice_mode_name() -> String:
	load_settings()
	return VOICE_MODE_NAMES[clampi(voice_mode, 0, VOICE_MODE_NAMES.size() - 1)]


static func set_geothermal_vents(enabled: bool) -> void:
	load_settings()
	if enabled == geothermal_vents:
		return
	geothermal_vents = enabled
	if not match_config.is_empty():
		match_config["geothermal_vents"] = geothermal_vents
	save_settings()
	_settings_bus.settings_changed.emit()


static func toggle_geothermal_vents() -> bool:
	load_settings()
	set_geothermal_vents(not geothermal_vents)
	return geothermal_vents


static func get_energy_source_name() -> String:
	load_settings()
	return "GEOTHERMAL" if geothermal_vents else "POOLS"


static func set_enable_5e_units(enabled: bool) -> void:
	load_settings()
	if enabled == enable_5e_units:
		return
	enable_5e_units = enabled
	if not match_config.is_empty():
		match_config["enable_5e_units"] = enable_5e_units
	save_settings()
	_settings_bus.settings_changed.emit()


static func toggle_enable_5e_units() -> bool:
	load_settings()
	set_enable_5e_units(not enable_5e_units)
	return enable_5e_units


static func get_5e_units_label() -> String:
	load_settings()
	return "ON" if enable_5e_units else "OFF"


static func set_shield_panel_destruction(enabled: bool) -> void:
	load_settings()
	if enabled == shield_panel_destruction:
		return
	shield_panel_destruction = enabled
	if not match_config.is_empty():
		match_config["shield_panel_destruction"] = shield_panel_destruction
	save_settings()
	_settings_bus.settings_changed.emit()


static func toggle_shield_panel_destruction() -> bool:
	load_settings()
	set_shield_panel_destruction(not shield_panel_destruction)
	return shield_panel_destruction


static func get_shield_panel_destruction_label() -> String:
	load_settings()
	return "ON" if shield_panel_destruction else "OFF"


static func set_show_health_bars(enabled: bool) -> void:
	load_settings()
	if enabled == show_health_bars:
		return
	show_health_bars = enabled
	save_settings()
	_settings_bus.settings_changed.emit()


static func toggle_show_health_bars() -> bool:
	load_settings()
	set_show_health_bars(not show_health_bars)
	return show_health_bars


static func get_show_health_bars_label() -> String:
	load_settings()
	return "ON" if show_health_bars else "OFF"


static func get_base_units_list() -> Array:
	if _base_units_cache.is_empty() and FileAccess.file_exists("res://data/units.json"):
		var raw: String = FileAccess.get_file_as_string("res://data/units.json")
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and (parsed as Dictionary).has("units") and (parsed as Dictionary)["units"] is Array:
			_base_units_cache = ((parsed as Dictionary)["units"] as Array).duplicate(true)
	return _base_units_cache


static func get_unit_override(unit_id: String, field: String, default_val: Variant) -> Variant:
	load_settings()
	if unit_overrides.has(unit_id):
		var u_ov: Variant = unit_overrides[unit_id]
		if u_ov is Dictionary and (u_ov as Dictionary).has(field):
			return (u_ov as Dictionary)[field]
	return default_val


static func set_unit_override(unit_id: String, field: String, value: Variant, default_val: Variant) -> void:
	load_settings()
	var is_default: bool = false
	if (value is float or value is int) and (default_val is float or default_val is int):
		is_default = is_equal_approx(float(value), float(default_val))
	else:
		is_default = (value == default_val)
	if is_default:
		if unit_overrides.has(unit_id) and unit_overrides[unit_id] is Dictionary:
			(unit_overrides[unit_id] as Dictionary).erase(field)
			if (unit_overrides[unit_id] as Dictionary).is_empty():
				unit_overrides.erase(unit_id)
	else:
		if not unit_overrides.has(unit_id) or not (unit_overrides[unit_id] is Dictionary):
			unit_overrides[unit_id] = {}
		(unit_overrides[unit_id] as Dictionary)[field] = value
	save_settings()
	_settings_bus.settings_changed.emit()


static func get_unit_override_count() -> int:
	load_settings()
	var total: int = 0
	for uid in unit_overrides.keys():
		var d: Variant = unit_overrides[uid]
		if d is Dictionary:
			total += (d as Dictionary).size()
	return total


static func reset_unit_overrides() -> void:
	load_settings()
	unit_overrides.clear()
	geothermal_vents = false
	enable_5e_units = false
	shield_panel_destruction = false
	destructible_shield_pylons = false
	enable_redundancy_hub = false
	see_enemy_health = false
	save_settings()
	_settings_bus.settings_changed.emit()


static func get_effective_units_json() -> String:
	load_settings()
	if not FileAccess.file_exists("res://data/units.json"):
		return ""
	var raw: String = FileAccess.get_file_as_string("res://data/units.json")
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary) or not (parsed as Dictionary).has("units"):
		return raw
	var flag_5e: bool = bool(match_config.get("allow_5e_units", match_config.get("enable_5e_units", enable_5e_units)))
	var flag_red: bool = bool(match_config.get("enable_redundancy_hub", enable_redundancy_hub))
	var units_arr: Array = (parsed as Dictionary)["units"]
	for i in range(units_arr.size()):
		if not (units_arr[i] is Dictionary):
			continue
		var u: Dictionary = units_arr[i]
		var uid: String = str(u.get("id", ""))
		if unit_overrides.has(uid) and unit_overrides[uid] is Dictionary:
			var ov: Dictionary = unit_overrides[uid]
			for k in ov.keys():
				u[k] = ov[k]
		if uid == "capacitor" or uid == "leech":
			u["enabled"] = flag_5e
		elif uid == "redundancy_hub" or uid == "connection_line":
			u["enabled"] = flag_red
	return JSON.stringify(parsed)


static func get_hotkey(action_id: String) -> int:
	load_settings()
	match action_id:
		"toggle_health_bars":
			return hotkey_toggle_health_bars
		"home_camera":
			return hotkey_home_camera
		"cycle_launcher":
			return hotkey_cycle_launcher
		"redeem_capacitor":
			return hotkey_redeem_capacitor
		_:
			return KEY_NONE


static func set_hotkey(action_id: String, keycode: int) -> void:
	load_settings()
	if keycode == KEY_NONE or keycode == KEY_ESCAPE:
		return
	match action_id:
		"toggle_health_bars":
			hotkey_toggle_health_bars = keycode
		"home_camera":
			hotkey_home_camera = keycode
		"cycle_launcher":
			hotkey_cycle_launcher = keycode
		"redeem_capacitor":
			hotkey_redeem_capacitor = keycode
		_:
			return
	save_settings()
	_settings_bus.settings_changed.emit()


static func reset_hotkeys() -> void:
	load_settings()
	hotkey_toggle_health_bars = KEY_B
	hotkey_home_camera = KEY_H
	hotkey_cycle_launcher = KEY_TAB
	hotkey_redeem_capacitor = KEY_R
	save_settings()
	_settings_bus.settings_changed.emit()


static func get_hotkey_label(action_id: String) -> String:
	var kc: int = get_hotkey(action_id)
	if kc == KEY_NONE:
		return "UNBOUND"
	var s: String = OS.get_keycode_string(kc)
	return s.to_upper() if not s.is_empty() else ("KEY %d" % kc)


static func set_destructible_shield_pylons(enabled: bool) -> void:
	load_settings()
	if enabled == destructible_shield_pylons:
		return
	destructible_shield_pylons = enabled
	if not match_config.is_empty():
		match_config["destructible_shield_pylons"] = destructible_shield_pylons
	save_settings()
	_settings_bus.settings_changed.emit()


static func toggle_destructible_shield_pylons() -> bool:
	load_settings()
	set_destructible_shield_pylons(not destructible_shield_pylons)
	return destructible_shield_pylons


static func get_destructible_shield_pylons_label() -> String:
	load_settings()
	return "ON" if destructible_shield_pylons else "OFF"


static func set_enable_redundancy_hub(enabled: bool) -> void:
	load_settings()
	if enabled == enable_redundancy_hub:
		return
	enable_redundancy_hub = enabled
	if not match_config.is_empty():
		match_config["enable_redundancy_hub"] = enable_redundancy_hub
	save_settings()
	_settings_bus.settings_changed.emit()


static func toggle_enable_redundancy_hub() -> bool:
	load_settings()
	set_enable_redundancy_hub(not enable_redundancy_hub)
	return enable_redundancy_hub


static func get_redundancy_hub_label() -> String:
	load_settings()
	return "ON" if enable_redundancy_hub else "OFF"


static func set_see_enemy_health(enabled: bool) -> void:
	load_settings()
	if enabled == see_enemy_health:
		return
	see_enemy_health = enabled
	if not match_config.is_empty():
		match_config["see_enemy_health"] = see_enemy_health
	save_settings()
	_settings_bus.settings_changed.emit()


static func toggle_see_enemy_health() -> bool:
	load_settings()
	set_see_enemy_health(not see_enemy_health)
	return see_enemy_health


static func get_see_enemy_health_label() -> String:
	load_settings()
	return "ON" if see_enemy_health else "OFF"


static func set_music_volume(val: float) -> void:
	load_settings()
	var clamped: float = clampf(val, 0.0, 1.5)
	if is_equal_approx(clamped, music_volume):
		return
	music_volume = clamped
	save_settings()
	_settings_bus.settings_changed.emit()


class _SceneFadeCurtain extends CanvasLayer:
	var fade_rect: ColorRect = null
	var transitioning: bool = false

	func _init() -> void:
		name = "GlobalFadeCurtain"
		layer = 128
		visible = false
		fade_rect = ColorRect.new()
		fade_rect.name = "FadeRect"
		fade_rect.color = Color(0.0, 0.0, 0.0, 0.0)
		fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(fade_rect)

	func run_transition(scene_path: String, fade_out_sec: float = 0.28, fade_in_sec: float = 0.28) -> void:
		if transitioning:
			return
		var tree := get_tree()
		if tree == null:
			return
		transitioning = true
		visible = true
		fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
		fade_rect.color = Color(0.0, 0.0, 0.0, fade_rect.color.a)

		if fade_out_sec > 0.0 and fade_rect.color.a < 0.999:
			var tw_out := create_tween()
			tw_out.tween_property(fade_rect, "color:a", 1.0, fade_out_sec).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
			await tw_out.finished

		# Guarantee at least 2 fully rendered opaque solid-black frames before synchronous scene load
		fade_rect.color = Color(0.0, 0.0, 0.0, 1.0)
		await tree.process_frame
		await tree.process_frame

		var err: Error = tree.change_scene_to_file(scene_path)
		if err == OK:
			# Let the newly loaded scene run _ready() and render its initial frame behind the curtain
			await tree.process_frame
			await tree.process_frame

		if fade_in_sec > 0.0:
			var tw_in := create_tween()
			tw_in.tween_property(fade_rect, "color:a", 0.0, fade_in_sec).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			await tw_in.finished

		fade_rect.color = Color(0.0, 0.0, 0.0, 0.0)
		fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false
		transitioning = false


static func ensure_fade_curtain(tree: SceneTree) -> CanvasLayer:
	if tree == null or tree.root == null:
		return null
	var existing := tree.root.get_node_or_null("GlobalFadeCurtain") as _SceneFadeCurtain
	if existing != null and is_instance_valid(existing):
		return existing
	var curtain := _SceneFadeCurtain.new()
	tree.root.add_child(curtain)
	return curtain


static func is_transitioning(tree: SceneTree) -> bool:
	if tree == null or tree.root == null:
		return false
	var existing := tree.root.get_node_or_null("GlobalFadeCurtain") as _SceneFadeCurtain
	return existing != null and is_instance_valid(existing) and existing.transitioning


static func transition_to_scene(tree: SceneTree, scene_path: String, fade_out_sec: float = 0.28, fade_in_sec: float = 0.28) -> void:
	if tree == null:
		return
	var curtain := ensure_fade_curtain(tree) as _SceneFadeCurtain
	if curtain == null:
		tree.change_scene_to_file(scene_path)
		return
	curtain.run_transition(scene_path, fade_out_sec, fade_in_sec)


static func apply_native_display_resolution() -> void:
	if _native_res_applied:
		return
	_native_res_applied = true
	if DisplayServer.get_name() == "headless":
		return
	for arg in OS.get_cmdline_args():
		if arg == "--windowed" or arg == "-w" or arg.begins_with("--resolution"):
			return
	var screen_id: int = DisplayServer.window_get_current_screen()
	var native_size: Vector2i = DisplayServer.screen_get_size(screen_id)
	if native_size.x >= 800 and native_size.y >= 600:
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN and \
		   DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		print("[LunarLieutenant] Native display resolution detected: %dx%d (screen %d)" % [
			native_size.x, native_size.y, screen_id
		])


static func ensure_config() -> Dictionary:
	load_settings()
	if match_config.is_empty():
		match_config = get_default_config()
	else:
		if not match_config.has("enable_5e_units"):
			match_config["enable_5e_units"] = enable_5e_units
		if not match_config.has("geothermal_vents"):
			match_config["geothermal_vents"] = geothermal_vents
		if not match_config.has("shield_panel_destruction"):
			match_config["shield_panel_destruction"] = shield_panel_destruction
		if not match_config.has("destructible_shield_pylons"):
			match_config["destructible_shield_pylons"] = destructible_shield_pylons
		if not match_config.has("enable_redundancy_hub"):
			match_config["enable_redundancy_hub"] = enable_redundancy_hub
		if not match_config.has("see_enemy_health"):
			match_config["see_enemy_health"] = see_enemy_health
		if not match_config.has("custom_map_path"):
			match_config["custom_map_path"] = custom_map_path
	return match_config


static func set_custom_map_path(path: String) -> void:
	custom_map_path = path.strip_edges()
	if not match_config.is_empty():
		match_config["custom_map_path"] = custom_map_path


static func clear_custom_map_path() -> void:
	set_custom_map_path("")


static func ensure_custom_maps_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CUSTOM_MAPS_DIR))


static func list_custom_maps() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var da := DirAccess.open(CUSTOM_MAPS_DIR)
	if da == null:
		return out
	da.list_dir_begin()
	var fname: String = da.get_next()
	while not fname.is_empty():
		if not da.current_is_dir() and fname.to_lower().ends_with(".llmap"):
			var vpath: String = "%s/%s" % [CUSTOM_MAPS_DIR, fname]
			var fa := FileAccess.open(vpath, FileAccess.READ)
			if fa != null:
				var raw: String = fa.get_as_text()
				fa.close()
				var mname: String = fname.get_basename().replace("_", " ").to_upper()
				var bid: int = 0
				var ws: float = 144.0
				var mtype: int = 0
				var parsed: Variant = JSON.parse_string(raw)
				if parsed is Dictionary:
					var d := parsed as Dictionary
					var n_str: String = str(d.get("name", "")).strip_edges()
					if not n_str.is_empty():
						mname = n_str
					bid = clampi(int(d.get("biome", 0)), 0, GameConstants.PLANETS.size() - 1)
					ws = float(d.get("worldSize", 144.0))
					mtype = int(d.get("mapType", 0))
				out.append({
					"path": vpath,
					"file": fname,
					"name": mname,
					"biome_id": bid,
					"world_size": ws,
					"map_type": mtype,
				})
		fname = da.get_next()
	da.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["name"]).naturalnocasecmp_to(String(b["name"])) < 0
	)
	return out


static func set_replay_mode(data: Dictionary) -> void:
	replay_mode = not data.is_empty()
	replay_data = data.duplicate(true) if replay_mode else {}


static func clear_replay_mode() -> void:
	replay_mode = false
	replay_data = {}


static func ensure_replays_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REPLAYS_DIR))


static func save_replay_archive(
	match_cfg: Dictionary,
	commands: Array,
	match_state: Dictionary,
	players: Array,
	final_hash: int,
	label_override: String = ""
) -> String:
	ensure_replays_dir()
	var biome_id: int = clampi(int(match_state.get("biome_id", match_cfg.get("biome_id", 0))), 0, GameConstants.PLANETS.size() - 1)
	var world_size: float = float(match_state.get("world_size", match_cfg.get("world_size", 144.0)))
	var map_name: String = str(match_state.get("map_name", "")).strip_edges()
	if map_name.is_empty():
		map_name = String(GameConstants.PLANETS[biome_id]["name"])
	var rounds: int = maxi(1, int(match_state.get("round_number", 1)))
	var winner_team: int = int(match_state.get("winner_team", -1))
	var winner_id: int = int(match_state.get("winner_id", -1))
	var winner_name: String = "IN PROGRESS"
	var p_summary: Array = []
	for i in range(players.size()):
		var p: Dictionary = players[i] as Dictionary
		var pname: String = str(p.get("name", "P%d" % (i + 1)))
		var pteam: int = int(p.get("team", i))
		var palive: bool = bool(p.get("alive", false))
		p_summary.append({
			"name": pname,
			"faction_id": int(p.get("faction_id", 0)),
			"color_id": int(p.get("color_id", i)),
			"team": pteam,
			"kind": int(p.get("kind", 0)),
			"alive": palive,
		})
		if (winner_team >= 0 and pteam == winner_team) or (winner_team < 0 and i == winner_id):
			winner_name = pname

	var dt_str: String = Time.get_datetime_string_from_system(false, true)
	var slug_dt: String = dt_str.replace("-", "").replace(":", "").replace(" ", "_")
	var title: String = label_override.strip_edges()
	if title.is_empty():
		title = "%s (%du)" % [map_name.to_upper(), int(round(world_size))]

	var cfg_copy: Dictionary = match_cfg.duplicate(true)
	if not cfg_copy.has("unit_overrides"):
		cfg_copy["unit_overrides"] = unit_overrides.duplicate(true)
	var embedded_map: String = ""
	var cmp: String = str(cfg_copy.get("custom_map_path", "")).strip_edges()
	if not cmp.is_empty() and FileAccess.file_exists(cmp):
		embedded_map = FileAccess.get_file_as_string(cmp)

	var payload := {
		"version": 1,
		"timestamp": dt_str,
		"title": title,
		"map_name": map_name,
		"biome_id": biome_id,
		"world_size": world_size,
		"rounds": rounds,
		"command_count": commands.size(),
		"winner_team": winner_team,
		"winner_name": winner_name,
		"final_hash": str(final_hash),
		"players_summary": p_summary,
		"config": cfg_copy,
		"embedded_custom_map": embedded_map,
		"commands": commands,
	}
	var vpath: String = "%s/rep_%s_%d.llrep" % [REPLAYS_DIR, slug_dt, abs(final_hash) % 10000]
	var fa := FileAccess.open(vpath, FileAccess.WRITE)
	if fa == null:
		return ""
	fa.store_string(JSON.stringify(payload))
	fa.close()
	return vpath


static func list_replays() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var da := DirAccess.open(REPLAYS_DIR)
	if da == null:
		return out
	da.list_dir_begin()
	var fname: String = da.get_next()
	while not fname.is_empty():
		if not da.current_is_dir() and fname.to_lower().ends_with(".llrep"):
			var vpath: String = "%s/%s" % [REPLAYS_DIR, fname]
			var fa := FileAccess.open(vpath, FileAccess.READ)
			if fa != null:
				var raw: String = fa.get_as_text()
				fa.close()
				var parsed: Variant = JSON.parse_string(raw)
				if parsed is Dictionary:
					var d := parsed as Dictionary
					out.append({
						"path": vpath,
						"file": fname,
						"title": str(d.get("title", fname.get_basename())),
						"timestamp": str(d.get("timestamp", "")),
						"map_name": str(d.get("map_name", "LUNA")),
						"biome_id": clampi(int(d.get("biome_id", 0)), 0, GameConstants.PLANETS.size() - 1),
						"world_size": float(d.get("world_size", 144.0)),
						"rounds": int(d.get("rounds", 1)),
						"command_count": int(d.get("command_count", (d.get("commands", []) as Array).size())),
						"winner_name": str(d.get("winner_name", "UNKNOWN")),
						"players_summary": d.get("players_summary", []),
					})
		fname = da.get_next()
	da.list_dir_end()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["timestamp"]) > String(b["timestamp"])
	)
	return out


static func load_replay_archive(vpath: String) -> Dictionary:
	if vpath.is_empty() or not FileAccess.file_exists(vpath):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(vpath))
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


static func delete_replay_archive(vpath: String) -> bool:
	if vpath.is_empty():
		return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(vpath)) == OK


static func get_default_config() -> Dictionary:
	load_settings()
	return {
		"seed": 40812,
		"biome_id": 0,
		"map_type": 0,
		"world_size": 144.0,
		"custom_map_path": custom_map_path,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"fog_enabled": true,
		"treaty_rounds": 0,
		"enable_5e_units": enable_5e_units,
		"geothermal_vents": geothermal_vents,
		"shield_panel_destruction": shield_panel_destruction,
		"destructible_shield_pylons": destructible_shield_pylons,
		"enable_redundancy_hub": enable_redundancy_hub,
		"see_enemy_health": see_enemy_health,
		"players": [
			{
				"name": "LIEUTENANT",
				"kind": 0, # 0 = Human, 1 = Bot, 2 = Off
				"faction_id": 0,
				"color_id": 0,
				"team": 0,
				"bot_skill": 1,
			},
			{
				"name": "BOT ARIS",
				"kind": 1,
				"faction_id": 1,
				"color_id": 1,
				"team": 1,
				"bot_skill": 1,
			},
			{
				"name": "BOT NYX",
				"kind": 2,
				"faction_id": 2,
				"color_id": 2,
				"team": 2,
				"bot_skill": 1,
			},
			{
				"name": "BOT KRAG",
				"kind": 2,
				"faction_id": 3,
				"color_id": 3,
				"team": 3,
				"bot_skill": 2,
			},
		]
	}


static func set_match_config(cfg: Dictionary) -> void:
	match_config = cfg.duplicate(true)


static func get_livery_primary(color_id: int) -> Color:
	var idx: int = posmod(color_id, GameConstants.LIVERIES.size())
	return GameConstants.LIVERIES[idx]["primary"]


static func get_livery_emissive(color_id: int) -> Color:
	var idx: int = posmod(color_id, GameConstants.LIVERIES.size())
	return GameConstants.LIVERIES[idx]["emissive"]


static func wrap_coord(v: float, world_size: float) -> float:
	if world_size <= 0.0:
		return v
	var r: float = fmod(v, world_size)
	if r < 0.0:
		r += world_size
	return r


static func wrap_delta_1d(from_v: float, to_v: float, world_size: float) -> float:
	var d: float = to_v - from_v
	var half_w: float = world_size * 0.5
	if d > half_w:
		d -= world_size
	elif d < -half_w:
		d += world_size
	return d


static func wrap_delta_2d(from_xz: Vector2, to_xz: Vector2, world_size: float) -> Vector2:
	return Vector2(
		wrap_delta_1d(from_xz.x, to_xz.x, world_size),
		wrap_delta_1d(from_xz.y, to_xz.y, world_size)
	)
