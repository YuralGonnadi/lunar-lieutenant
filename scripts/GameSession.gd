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
	Color(0.10, 0.56, 0.34), # 0: EMERALD
	Color(0.68, 0.14, 0.18), # 1: CRIMSON
	Color(0.14, 0.38, 0.78), # 2: COBALT
	Color(0.76, 0.48, 0.08), # 3: AMBER
	Color(0.46, 0.18, 0.72), # 4: VIOLET
	Color(0.10, 0.56, 0.68), # 5: CYAN
	Color(0.72, 0.16, 0.50), # 6: MAGENTA
	Color(0.56, 0.62, 0.70), # 7: SILVER
]

const LIVERY_EMISSIVES: Array[Color] = [
	Color(0.24, 0.96, 0.56), # 0: EMERALD
	Color(1.00, 0.30, 0.32), # 1: CRIMSON
	Color(0.32, 0.68, 1.00), # 2: COBALT
	Color(1.00, 0.74, 0.20), # 3: AMBER
	Color(0.78, 0.42, 1.00), # 4: VIOLET
	Color(0.22, 0.88, 0.98), # 5: CYAN
	Color(0.96, 0.32, 0.72), # 6: MAGENTA
	Color(0.84, 0.90, 0.98), # 7: SILVER
]

const AI_SKILL_NAMES: Array[String] = [
	"CADET", "CAPTAIN", "ADMIRAL", "PHANTOM"
]

static var match_config: Dictionary = {}
static var ultra_sdfgi: bool = false
static var master_volume: float = 0.85
static var sfx_volume: float = 0.85
static var _native_res_applied: bool = false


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
	if match_config.is_empty():
		match_config = get_default_config()
	return match_config


static func get_default_config() -> Dictionary:
	return {
		"seed": 40812,
		"biome_id": 0,
		"map_type": 0,
		"world_size": 144.0,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"fog_enabled": true,
		"treaty_rounds": 0,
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
	var idx: int = posmod(color_id, LIVERY_COLORS.size())
	return LIVERY_COLORS[idx]


static func get_livery_emissive(color_id: int) -> Color:
	var idx: int = posmod(color_id, LIVERY_EMISSIVES.size())
	return LIVERY_EMISSIVES[idx]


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
