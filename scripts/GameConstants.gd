class_name GameConstants
extends RefCounted

const MAX_PLAYERS := 8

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
	{"tier": 0, "name": "ROOKIE SPARK",     "rank": "LVL 1 // NOVICE",     "color": Color(0.20, 0.90, 0.42)},
	{"tier": 1, "name": "CADET ORBIT",      "rank": "LVL 2 // TRAINEE",    "color": Color(0.36, 0.92, 0.34)},
	{"tier": 2, "name": "ENSIGN CRATER",    "rank": "LVL 3 // RANGER",     "color": Color(0.56, 0.92, 0.28)},
	{"tier": 3, "name": "SCOUT VANCE",      "rank": "LVL 4 // SKIRMISHER", "color": Color(0.76, 0.90, 0.24)},
	{"tier": 4, "name": "CAPTAIN ARIS",     "rank": "LVL 5 // TACTICIAN",  "color": Color(0.94, 0.84, 0.22)},
	{"tier": 5, "name": "MAJOR BASALT",     "rank": "LVL 6 // VETERAN",    "color": Color(0.96, 0.68, 0.18)},
	{"tier": 6, "name": "COMMANDER NYX",    "rank": "LVL 7 // ELITE",      "color": Color(0.98, 0.50, 0.16)},
	{"tier": 7, "name": "COLONEL KRAG",     "rank": "LVL 8 // WARLORD",    "color": Color(0.98, 0.34, 0.16)},
	{"tier": 8, "name": "ADMIRAL VEX",      "rank": "LVL 9 // MASTERMIND", "color": Color(0.96, 0.22, 0.20)},
	{"tier": 9, "name": "PHANTOM OVERLORD", "rank": "LVL 10 // APEX",      "color": Color(0.94, 0.12, 0.24)},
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
