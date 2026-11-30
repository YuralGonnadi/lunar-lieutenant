class_name CitadelWheelControl
extends Control

signal color_picked(color_idx: int)
signal faction_picked(faction_idx: int)

# Left arc: 8 Color segments from bottom-left (~135 deg) clockwise through top to top-right (~-40 deg)
const COL_START_RAD := deg_to_rad(135.0)
const COL_END_RAD := deg_to_rad(320.0) # 135 -> 320 = 185 deg clockwise span

# Bottom-right arc: 4 Faction segments from ~-18 deg clockwise to ~106 deg
const FAC_START_RAD := deg_to_rad(-18.0)
const FAC_END_RAD := deg_to_rad(106.0)

var selected_color: int = 0:
	set(v):
		selected_color = v
		queue_redraw()

var selected_faction: int = 0:
	set(v):
		selected_faction = v
		queue_redraw()

var taken_colors: Array[bool] = [false, false, false, false, false, false, false, false]:
	set(v):
		taken_colors = v
		queue_redraw()

var _hover_color: int = -1
var _hover_faction: int = -1


func _ready() -> void:
	custom_minimum_size = Vector2(310, 310)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var outer_r: float = minf(size.x, size.y) * 0.47
	if outer_r < 50.0:
		return
	var inner_r: float = outer_r * 0.72

	# Subtle lunar orbital guide rings behind the wheel & 3D Citadel
	draw_arc(c, outer_r + 4.0, 0.0, TAU, 64, Color(0.66, 0.78, 0.94, 0.34), 1.5, true)
	draw_arc(c, (inner_r + outer_r) * 0.5, 0.0, TAU, 64, Color(0.76, 0.86, 0.98, 0.24), 2.0, true)
	draw_arc(c, inner_r - 6.0, 0.0, TAU, 56, Color(0.84, 0.92, 1.0, 0.48), 1.6, true)

	# --- Left Arc: 8 Livery Color Segments ---
	var n_col: int = GameConstants.LIVERIES.size()
	var col_span: float = (COL_END_RAD - COL_START_RAD) / float(n_col)
	for ci in range(n_col):
		var a0: float = COL_START_RAD + float(ci) * col_span + 0.025
		var a1: float = COL_START_RAD + float(ci + 1) * col_span - 0.025
		var liv: Dictionary = GameConstants.LIVERIES[ci]
		var emis: Color = liv["emissive"]
		var prim: Color = liv["primary"]
		var is_sel: bool = (ci == selected_color)
		var is_taken: bool = (ci < taken_colors.size() and taken_colors[ci])
		var is_hov: bool = (ci == _hover_color and not is_taken)

		var fill: Color = Color(0.14, 0.16, 0.22, 0.52) if is_taken else (emis if is_sel else (prim.lerp(emis, 0.65) if is_hov else prim.lerp(emis, 0.35)))
		_draw_annular_sector(c, inner_r, outer_r, a0, a1, fill)
		# Glossy top highlight strip
		if not is_taken:
			_draw_annular_sector(c, lerpf(inner_r, outer_r, 0.62), outer_r - 2.0, a0 + 0.02, a1 - 0.02, Color(1.0, 1.0, 1.0, 0.22 if is_sel else 0.12))

		var brd: Color = Color(0.92, 0.98, 1.0, 0.98) if is_sel else (Color(0.35, 0.38, 0.45, 0.45) if is_taken else Color(0.08, 0.14, 0.24, 0.85))
		_draw_annular_outline(c, inner_r, outer_r, a0, a1, brd, 2.8 if is_sel else 1.4)

		if is_taken:
			var amid: float = (a0 + a1) * 0.5
			var rp: Vector2 = c + Vector2(cos(amid), sin(amid)) * ((inner_r + outer_r) * 0.5)
			draw_line(rp + Vector2(-4, -4), rp + Vector2(4, 4), Color(0.95, 0.35, 0.35, 0.90), 2.0)
			draw_line(rp + Vector2(4, -4), rp + Vector2(-4, 4), Color(0.95, 0.35, 0.35, 0.90), 2.0)

	# --- Bottom-Right Arc: 4 Faction Chassis Segments with Emblems ---
	var sel_liv: Dictionary = GameConstants.LIVERIES[posmod(selected_color, n_col)]
	var active_emis: Color = sel_liv["emissive"]
	var active_prim: Color = sel_liv["primary"]
	var fac_span: float = (FAC_END_RAD - FAC_START_RAD) / 4.0
	for fi in range(4):
		var a0: float = FAC_START_RAD + float(fi) * fac_span + 0.03
		var a1: float = FAC_START_RAD + float(fi + 1) * fac_span - 0.03
		var is_sel: bool = (fi == selected_faction)
		var is_hov: bool = (fi == _hover_faction)
		var fill: Color = active_emis if is_sel else (active_prim.lerp(active_emis, 0.55) if is_hov else active_prim.lerp(active_emis, 0.28))
		_draw_annular_sector(c, inner_r, outer_r, a0, a1, fill)
		_draw_annular_outline(c, inner_r, outer_r, a0, a1, Color(0.92, 0.98, 1.0, 0.98) if is_sel else Color(0.08, 0.14, 0.24, 0.85), 2.8 if is_sel else 1.4)

		var amid: float = (a0 + a1) * 0.5
		var ep: Vector2 = c + Vector2(cos(amid), sin(amid)) * ((inner_r + outer_r) * 0.5)
		_draw_faction_emblem(ep, (outer_r - inner_r) * 0.30, fi, Color(0.04, 0.07, 0.12, 0.92) if is_sel else Color(0.92, 0.96, 1.0, 0.90))


func _draw_faction_emblem(center: Vector2, r: float, fac_id: int, col: Color) -> void:
	match fac_id % 4:
		0: # IRONWORKS: Cog gear
			draw_circle(center, r * 0.65, col)
			for i in range(6):
				var a: float = TAU * float(i) / 6.0
				draw_circle(center + Vector2(cos(a), sin(a)) * (r * 0.82), r * 0.22, col)
			draw_circle(center, r * 0.28, Color(0.05, 0.08, 0.14, 0.95))
		1: # BIOSPHERE: Tri-lobe pod
			for i in range(3):
				var a: float = -PI * 0.5 + TAU * float(i) / 3.0
				draw_circle(center + Vector2(cos(a), sin(a)) * (r * 0.52), r * 0.38, col)
			draw_circle(center, r * 0.28, Color(0.05, 0.08, 0.14, 0.95))
		2: # AETHERIUM: Delta wing triangle
			var pts := PackedVector2Array([
				center + Vector2(0.0, -r * 0.95),
				center + Vector2(r * 0.85, r * 0.72),
				center + Vector2(0.0, r * 0.35),
				center + Vector2(-r * 0.85, r * 0.72),
			])
			draw_colored_polygon(pts, col)
		3: # RUSTBELT: Armored ring + 4 radial bolts
			draw_arc(center, r * 0.68, 0.0, TAU, 20, col, 2.4, true)
			for i in range(4):
				var a: float = PI * 0.25 + TAU * float(i) / 4.0
				draw_circle(center + Vector2(cos(a), sin(a)) * (r * 0.80), r * 0.20, col)


func _draw_annular_sector(center: Vector2, r0: float, r1: float, a0: float, a1: float, col: Color) -> void:
	var pts := PackedVector2Array()
	var segs: int = 10
	for i in range(segs + 1):
		var a: float = lerpf(a0, a1, float(i) / float(segs))
		pts.append(center + Vector2(cos(a), sin(a)) * r1)
	for i in range(segs, -1, -1):
		var a: float = lerpf(a0, a1, float(i) / float(segs))
		pts.append(center + Vector2(cos(a), sin(a)) * r0)
	draw_colored_polygon(pts, col)


func _draw_annular_outline(center: Vector2, r0: float, r1: float, a0: float, a1: float, col: Color, width: float) -> void:
	var pts := PackedVector2Array()
	var segs: int = 10
	for i in range(segs + 1):
		var a: float = lerpf(a0, a1, float(i) / float(segs))
		pts.append(center + Vector2(cos(a), sin(a)) * r1)
	for i in range(segs, -1, -1):
		var a: float = lerpf(a0, a1, float(i) / float(segs))
		pts.append(center + Vector2(cos(a), sin(a)) * r0)
	pts.append(pts[0])
	draw_polyline(pts, col, width, true)


func _hit_test(pos: Vector2) -> Array:
	var c: Vector2 = size * 0.5
	var v: Vector2 = pos - c
	var d: float = v.length()
	var outer_r: float = minf(size.x, size.y) * 0.47
	var inner_r: float = outer_r * 0.72
	if d < inner_r - 4.0 or d > outer_r + 6.0:
		return ["none", -1]
	var ang: float = fposmod(atan2(v.y, v.x), TAU) # 0..TAU
	# Check Color arc (135 deg .. 320 deg)
	if ang >= COL_START_RAD and ang <= COL_END_RAD:
		var idx: int = clampi(int((ang - COL_START_RAD) / ((COL_END_RAD - COL_START_RAD) / float(GameConstants.LIVERIES.size()))), 0, GameConstants.LIVERIES.size() - 1)
		return ["color", idx]
	# Check Faction arc (-18 deg .. 106 deg, wrapping across 0)
	var fang: float = ang - TAU if ang > PI else ang
	if fang >= FAC_START_RAD and fang <= FAC_END_RAD:
		var fidx: int = clampi(int((fang - FAC_START_RAD) / ((FAC_END_RAD - FAC_START_RAD) / 4.0)), 0, 3)
		return ["faction", fidx]
	return ["none", -1]


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var hit: Array = _hit_test((event as InputEventMouseMotion).position)
		_hover_color = int(hit[1]) if hit[0] == "color" else -1
		_hover_faction = int(hit[1]) if hit[0] == "faction" else -1
		queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var hit: Array = _hit_test(mb.position)
			if hit[0] == "color":
				var ci: int = int(hit[1])
				if ci >= 0 and ci < taken_colors.size() and not taken_colors[ci]:
					color_picked.emit(ci)
			elif hit[0] == "faction":
				faction_picked.emit(int(hit[1]))
