class_name GameConstants
extends RefCounted

const MAX_PLAYERS := 8

const MAP_ARCHETYPES := [
	"CRATER BASINS",
	"ICE ARCHIPELAGO",
	"DEEP CANYONS",
	"CALDERA RING",
	"STEPPED MESAS",
]

# 15 Solar System Planets — each owns its fixed terrain archetype, palette & lighting
const PLANETS: Array[Dictionary] = [
	{
		"id": 0, "name": "LUNA", "terrain": "BASINS", "map_type": 0,
		"sub": "Basalt mares & steep crater highlands",
		"low": Vector3(0.052, 0.055, 0.060), "high": Vector3(0.155, 0.158, 0.164), "crater": Vector3(0.020, 0.022, 0.026),
		"vent": Color(0.58, 0.36, 0.96), "vent_vec": Vector3(0.38, 0.16, 0.62),
		"sky_top": Vector3(0.005, 0.007, 0.014), "sky_horizon": Vector3(0.016, 0.020, 0.034),
		"sun_color": Color(0.96, 0.96, 1.0), "sun_energy": 2.05, "rim_color": Color(0.55, 0.62, 0.80), "ambient_color": Color(0.12, 0.14, 0.20),
	},
	{
		"id": 1, "name": "MARS", "terrain": "IRON CANYONS", "map_type": 2,
		"sub": "Red iron-oxide canyons & high stratified mesas",
		"low": Vector3(0.088, 0.038, 0.024), "high": Vector3(0.186, 0.094, 0.056), "crater": Vector3(0.032, 0.016, 0.012),
		"vent": Color(0.94, 0.48, 0.32), "vent_vec": Vector3(0.42, 0.18, 0.60),
		"sky_top": Vector3(0.009, 0.006, 0.010), "sky_horizon": Vector3(0.034, 0.018, 0.016),
		"sun_color": Color(1.0, 0.92, 0.84), "sun_energy": 2.15, "rim_color": Color(0.74, 0.56, 0.50), "ambient_color": Color(0.18, 0.12, 0.10),
	},
	{
		"id": 2, "name": "EUROPA", "terrain": "ICE ISLANDS", "map_type": 1,
		"sub": "Fractured ice archipelago & pressure lineae",
		"low": Vector3(0.048, 0.084, 0.128), "high": Vector3(0.162, 0.205, 0.244), "crater": Vector3(0.052, 0.030, 0.028),
		"vent": Color(0.30, 0.78, 1.0), "vent_vec": Vector3(0.36, 0.16, 0.64),
		"sky_top": Vector3(0.005, 0.009, 0.018), "sky_horizon": Vector3(0.016, 0.028, 0.048),
		"sun_color": Color(0.92, 0.96, 1.0), "sun_energy": 1.95, "rim_color": Color(0.50, 0.68, 0.92), "ambient_color": Color(0.11, 0.16, 0.24),
	},
	{
		"id": 3, "name": "TITAN", "terrain": "DUNE ATOLLS", "map_type": 1,
		"sub": "Hydrocarbon dune archipelagos & methane seas",
		"low": Vector3(0.068, 0.048, 0.032), "high": Vector3(0.152, 0.114, 0.074), "crater": Vector3(0.024, 0.018, 0.014),
		"vent": Color(0.96, 0.70, 0.24), "vent_vec": Vector3(0.40, 0.16, 0.62),
		"sky_top": Vector3(0.008, 0.007, 0.010), "sky_horizon": Vector3(0.030, 0.024, 0.018),
		"sun_color": Color(1.0, 0.92, 0.80), "sun_energy": 2.05, "rim_color": Color(0.70, 0.58, 0.48), "ambient_color": Color(0.16, 0.13, 0.10),
	},
	{
		"id": 4, "name": "TRITON", "terrain": "CRYO CALDERAS", "map_type": 3,
		"sub": "Neptunian cryo-calderas & nitrogen frost peaks",
		"low": Vector3(0.040, 0.058, 0.098), "high": Vector3(0.132, 0.156, 0.198), "crater": Vector3(0.018, 0.024, 0.042),
		"vent": Color(0.44, 0.66, 1.0), "vent_vec": Vector3(0.36, 0.16, 0.64),
		"sky_top": Vector3(0.005, 0.008, 0.018), "sky_horizon": Vector3(0.016, 0.024, 0.046),
		"sun_color": Color(0.90, 0.94, 1.0), "sun_energy": 1.95, "rim_color": Color(0.50, 0.62, 0.88), "ambient_color": Color(0.11, 0.14, 0.22),
	},
	{
		"id": 5, "name": "MIRANDA", "terrain": "FAULT MESAS", "map_type": 4,
		"sub": "Giant chevron fault-scarps & stepped ice mesas",
		"low": Vector3(0.042, 0.052, 0.068), "high": Vector3(0.142, 0.158, 0.178), "crater": Vector3(0.016, 0.020, 0.028),
		"vent": Color(0.74, 0.48, 1.0), "vent_vec": Vector3(0.36, 0.16, 0.62),
		"sky_top": Vector3(0.005, 0.007, 0.014), "sky_horizon": Vector3(0.016, 0.022, 0.034),
		"sun_color": Color(0.94, 0.96, 1.0), "sun_energy": 2.0, "rim_color": Color(0.54, 0.64, 0.82), "ambient_color": Color(0.12, 0.14, 0.20),
	},
	{
		"id": 6, "name": "IO", "terrain": "SULFUR SPIRES", "map_type": 3,
		"sub": "Volcanic sulfur calderas & obsidian spire rims",
		"low": Vector3(0.092, 0.064, 0.018), "high": Vector3(0.205, 0.168, 0.042), "crater": Vector3(0.030, 0.014, 0.010),
		"vent": Color(1.0, 0.76, 0.18), "vent_vec": Vector3(0.46, 0.18, 0.60),
		"sky_top": Vector3(0.010, 0.007, 0.008), "sky_horizon": Vector3(0.034, 0.024, 0.012),
		"sun_color": Color(1.0, 0.94, 0.78), "sun_energy": 2.20, "rim_color": Color(0.84, 0.68, 0.42), "ambient_color": Color(0.18, 0.14, 0.08),
	},
	{
		"id": 7, "name": "ENCELADUS", "terrain": "GLACIER RIFTS", "map_type": 2,
		"sub": "Bright sapphire glacier rifts & tiger-stripe walls",
		"low": Vector3(0.064, 0.104, 0.156), "high": Vector3(0.198, 0.228, 0.256), "crater": Vector3(0.022, 0.048, 0.088),
		"vent": Color(0.32, 0.88, 1.0), "vent_vec": Vector3(0.34, 0.18, 0.68),
		"sky_top": Vector3(0.004, 0.009, 0.022), "sky_horizon": Vector3(0.016, 0.032, 0.060),
		"sun_color": Color(0.92, 0.97, 1.0), "sun_energy": 2.05, "rim_color": Color(0.54, 0.76, 0.98), "ambient_color": Color(0.12, 0.18, 0.28),
	},
	{
		"id": 8, "name": "MERCURY", "terrain": "LOBATE SCARPS", "map_type": 0,
		"sub": "Sun-scorched charcoal basins & lobate scarps",
		"low": Vector3(0.038, 0.036, 0.040), "high": Vector3(0.118, 0.112, 0.118), "crater": Vector3(0.016, 0.015, 0.018),
		"vent": Color(0.82, 0.56, 0.34), "vent_vec": Vector3(0.40, 0.16, 0.62),
		"sky_top": Vector3(0.008, 0.007, 0.012), "sky_horizon": Vector3(0.024, 0.020, 0.026),
		"sun_color": Color(1.0, 0.94, 0.86), "sun_energy": 2.25, "rim_color": Color(0.68, 0.62, 0.56), "ambient_color": Color(0.14, 0.13, 0.13),
	},
	{
		"id": 9, "name": "VENUS", "terrain": "COPPER MASSIFS", "map_type": 4,
		"sub": "Maxwell Montes copper plateaus & basalt massifs",
		"low": Vector3(0.078, 0.048, 0.022), "high": Vector3(0.174, 0.120, 0.062), "crater": Vector3(0.028, 0.018, 0.012),
		"vent": Color(0.98, 0.56, 0.22), "vent_vec": Vector3(0.42, 0.18, 0.60),
		"sky_top": Vector3(0.012, 0.008, 0.006), "sky_horizon": Vector3(0.038, 0.026, 0.014),
		"sun_color": Color(1.0, 0.88, 0.72), "sun_energy": 2.15, "rim_color": Color(0.82, 0.62, 0.42), "ambient_color": Color(0.19, 0.14, 0.09),
	},
	{
		"id": 10, "name": "CALLISTO", "terrain": "RING BASINS", "map_type": 3,
		"sub": "Valhalla multi-ringed slate crust & frost rims",
		"low": Vector3(0.036, 0.042, 0.052), "high": Vector3(0.114, 0.126, 0.142), "crater": Vector3(0.062, 0.068, 0.078),
		"vent": Color(0.64, 0.78, 0.96), "vent_vec": Vector3(0.36, 0.16, 0.64),
		"sky_top": Vector3(0.005, 0.007, 0.014), "sky_horizon": Vector3(0.014, 0.020, 0.032),
		"sun_color": Color(0.92, 0.95, 1.0), "sun_energy": 1.98, "rim_color": Color(0.56, 0.64, 0.80), "ambient_color": Color(0.11, 0.13, 0.18),
	},
	{
		"id": 11, "name": "PHOBOS", "terrain": "TRENCH RIDGES", "map_type": 2,
		"sub": "Carbonaceous Stickney grooves & twin ridges",
		"low": Vector3(0.032, 0.030, 0.034), "high": Vector3(0.096, 0.090, 0.096), "crater": Vector3(0.018, 0.014, 0.014),
		"vent": Color(0.84, 0.42, 0.46), "vent_vec": Vector3(0.40, 0.16, 0.62),
		"sky_top": Vector3(0.006, 0.006, 0.010), "sky_horizon": Vector3(0.020, 0.016, 0.022),
		"sun_color": Color(0.96, 0.92, 0.90), "sun_energy": 2.08, "rim_color": Color(0.60, 0.56, 0.58), "ambient_color": Color(0.12, 0.11, 0.12),
	},
	{
		"id": 12, "name": "PLUTO", "terrain": "GLACIER PEAKS", "map_type": 4,
		"sub": "Tholin rust peaks & bright Sputnik glacier plains",
		"low": Vector3(0.096, 0.056, 0.044), "high": Vector3(0.202, 0.188, 0.172), "crater": Vector3(0.042, 0.024, 0.022),
		"vent": Color(0.96, 0.52, 0.42), "vent_vec": Vector3(0.36, 0.16, 0.64),
		"sky_top": Vector3(0.004, 0.007, 0.016), "sky_horizon": Vector3(0.016, 0.022, 0.042),
		"sun_color": Color(0.94, 0.95, 1.0), "sun_energy": 2.00, "rim_color": Color(0.62, 0.66, 0.80), "ambient_color": Color(0.13, 0.13, 0.18),
	},
	{
		"id": 13, "name": "CERES", "terrain": "SALT DOMES", "map_type": 0,
		"sub": "Carbonate basins & towering bright salt cryo-domes",
		"low": Vector3(0.042, 0.044, 0.048), "high": Vector3(0.156, 0.164, 0.176), "crater": Vector3(0.018, 0.020, 0.024),
		"vent": Color(0.66, 0.84, 1.0), "vent_vec": Vector3(0.38, 0.16, 0.64),
		"sky_top": Vector3(0.005, 0.007, 0.014), "sky_horizon": Vector3(0.016, 0.020, 0.032),
		"sun_color": Color(0.95, 0.96, 1.0), "sun_energy": 2.02, "rim_color": Color(0.58, 0.66, 0.80), "ambient_color": Color(0.12, 0.13, 0.18),
	},
	{
		"id": 14, "name": "OBERON", "terrain": "CHASM ATOLLS", "map_type": 1,
		"sub": "Dark Uranian atolls & sharp tectonic chasm walls",
		"low": Vector3(0.036, 0.044, 0.072), "high": Vector3(0.118, 0.132, 0.168), "crater": Vector3(0.016, 0.020, 0.034),
		"vent": Color(0.48, 0.56, 0.98), "vent_vec": Vector3(0.36, 0.16, 0.64),
		"sky_top": Vector3(0.004, 0.006, 0.016), "sky_horizon": Vector3(0.014, 0.018, 0.038),
		"sun_color": Color(0.90, 0.94, 1.0), "sun_energy": 1.96, "rim_color": Color(0.48, 0.58, 0.84), "ambient_color": Color(0.10, 0.12, 0.20),
	},
]

const TEAM_SHAPES := [
	{"id": 0, "name": "CIRCLE"},
	{"id": 1, "name": "SQUARE"},
	{"id": 2, "name": "TRIANGLE"},
	{"id": 3, "name": "STAR"},
	{"id": 4, "name": "HEXAGON"},
	{"id": 5, "name": "OCTAGON"},
	{"id": 6, "name": "DIAMOND"},
	{"id": 7, "name": "CROSS"},
]

const LIVERIES := [
	{"name": "EMERALD", "primary": Color(0.05, 0.34, 0.11), "emissive": Color(0.16, 0.72, 0.28)},
	{"name": "CRIMSON", "primary": Color(0.42, 0.07, 0.08), "emissive": Color(0.84, 0.22, 0.20)},
	{"name": "COBALT",  "primary": Color(0.08, 0.20, 0.48), "emissive": Color(0.24, 0.52, 0.96)},
	{"name": "AMBER",   "primary": Color(0.46, 0.24, 0.05), "emissive": Color(0.92, 0.56, 0.16)},
	{"name": "VIOLET",  "primary": Color(0.28, 0.09, 0.44), "emissive": Color(0.64, 0.28, 0.92)},
	{"name": "CYAN",    "primary": Color(0.05, 0.34, 0.42), "emissive": Color(0.18, 0.82, 0.94)},
	{"name": "MAGENTA", "primary": Color(0.44, 0.08, 0.30), "emissive": Color(0.90, 0.28, 0.68)},
	{"name": "SILVER",  "primary": Color(0.34, 0.37, 0.42), "emissive": Color(0.76, 0.82, 0.90)},
]

# 10-tier Bot Roster: Green (0 = easiest) -> Yellow -> Orange -> Red (9 = hardest)
const BOT_ROSTER := [
	{"tier": 0, "name": "ROOKIE SPARK",     "color": Color(0.18, 0.92, 0.42)},
	{"tier": 1, "name": "CADET ORBIT",      "color": Color(0.36, 0.92, 0.34)},
	{"tier": 2, "name": "ENSIGN CRATER",    "color": Color(0.56, 0.92, 0.28)},
	{"tier": 3, "name": "SCOUT VANCE",      "color": Color(0.76, 0.90, 0.24)},
	{"tier": 4, "name": "CAPTAIN ARIS",     "color": Color(0.94, 0.84, 0.22)},
	{"tier": 5, "name": "MAJOR BASALT",     "color": Color(0.96, 0.68, 0.18)},
	{"tier": 6, "name": "COMMANDER NYX",    "color": Color(0.98, 0.50, 0.16)},
	{"tier": 7, "name": "COLONEL KRAG",     "color": Color(0.98, 0.34, 0.16)},
	{"tier": 8, "name": "ADMIRAL VEX",      "color": Color(0.96, 0.22, 0.20)},
	{"tier": 9, "name": "PHANTOM OVERLORD", "color": Color(0.94, 0.12, 0.24)},
]


static func regular_polygon(center: Vector2, radius: float, sides: int, angle_offset: float = -PI * 0.5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(sides):
		var a: float = angle_offset + (TAU * float(i)) / float(sides)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts


static func draw_team_shape(ci: CanvasItem, center: Vector2, radius: float, shape_idx: int, fill: Color, outline: Color = Color(0.95, 0.98, 1.0, 0.95)) -> void:
	var s: int = posmod(shape_idx, TEAM_SHAPES.size())
	var pts := PackedVector2Array()
	match s:
		0: # CIRCLE
			ci.draw_circle(center, radius, fill)
			ci.draw_arc(center, radius, 0.0, TAU, 24, outline, 1.6, true)
			return
		1: # SQUARE
			pts = PackedVector2Array([
				center + Vector2(-radius * 0.85, -radius * 0.85),
				center + Vector2(radius * 0.85, -radius * 0.85),
				center + Vector2(radius * 0.85, radius * 0.85),
				center + Vector2(-radius * 0.85, radius * 0.85),
			])
		2: # TRIANGLE
			pts = regular_polygon(center + Vector2(0.0, radius * 0.12), radius * 1.04, 3, -PI * 0.5)
		3: # STAR (5-point)
			for i in range(10):
				var r: float = radius * 1.08 if (i % 2 == 0) else radius * 0.46
				var a: float = -PI * 0.5 + (TAU * float(i)) / 10.0
				pts.append(center + Vector2(cos(a), sin(a)) * r)
		4: # HEXAGON
			pts = regular_polygon(center, radius, 6, -PI * 0.5)
		5: # OCTAGON
			pts = regular_polygon(center, radius, 8, -PI / 8.0)
		6: # DIAMOND
			pts = PackedVector2Array([
				center + Vector2(0.0, -radius * 1.05),
				center + Vector2(radius * 0.85, 0.0),
				center + Vector2(0.0, radius * 1.05),
				center + Vector2(-radius * 0.85, 0.0),
			])
		7: # CROSS
			var w: float = radius * 0.34
			var l: float = radius * 0.96
			pts = PackedVector2Array([
				center + Vector2(-w, -l), center + Vector2(w, -l),
				center + Vector2(w, -w), center + Vector2(l, -w),
				center + Vector2(l, w), center + Vector2(w, w),
				center + Vector2(w, l), center + Vector2(-w, l),
				center + Vector2(-w, w), center + Vector2(-l, w),
				center + Vector2(-l, -w), center + Vector2(-w, -w),
			])
	if pts.size() >= 3:
		ci.draw_colored_polygon(pts, fill)
		var closed := PackedVector2Array(pts)
		closed.append(pts[0])
		ci.draw_polyline(closed, outline, 1.5, true)
