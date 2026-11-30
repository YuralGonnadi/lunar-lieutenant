class_name MapArrowButton
extends Button

## Crisp 3D crystal triangle arrow button (Moonbase Commander style: glowing ice-blue crystal without box frame).

@export var direction: int = 1 # -1 = left, +1 = right
var _hovered: bool = false
var _press_kick: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	text = ""
	flat = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func():
		_hovered = true
		queue_redraw()
	)
	mouse_exited.connect(func():
		_hovered = false
		queue_redraw()
	)
	pressed.connect(func():
		_press_kick = 1.0
		queue_redraw()
	)


func _process(delta: float) -> void:
	_t += delta
	if _press_kick > 0.0:
		_press_kick = maxf(0.0, _press_kick - delta * 6.5)
		queue_redraw()
	elif _hovered:
		queue_redraw()


func _draw() -> void:
	var w_box: float = size.x
	var h_box: float = size.y
	if w_box < 12.0 or h_box < 20.0:
		return

	var dir_f := float(direction)
	var bob: float = sin(_t * 7.0) * (2.2 if _hovered else 0.6) * dir_f
	var kick: float = _press_kick * 4.5 * dir_f
	var c := Vector2(w_box * 0.5 + bob + kick, h_box * 0.5)
	var pw: float = minf(w_box * 0.42, 16.0)
	var ph: float = minf(h_box * 0.36, 28.0)

	# Hover glow aura behind crystal
	if _hovered:
		var glow_pts := PackedVector2Array([
			c + Vector2(-dir_f * (pw + 5.0), -(ph + 5.0)),
			c + Vector2(dir_f * (pw + 7.0), 0.0),
			c + Vector2(-dir_f * (pw + 5.0), ph + 5.0),
		])
		draw_colored_polygon(glow_pts, Color(0.55, 0.94, 1.0, 0.45))

	# Drop shadow
	var sh_off := Vector2(2.0, 4.0)
	var shadow_pts := PackedVector2Array([
		c + sh_off + Vector2(-dir_f * pw, -ph),
		c + sh_off + Vector2(dir_f * pw, 0.0),
		c + sh_off + Vector2(-dir_f * pw, ph),
	])
	draw_colored_polygon(shadow_pts, Color(0.01, 0.02, 0.14, 0.85))

	# Main sculpted moonstone-silver crystal body
	var pts := PackedVector2Array([
		c + Vector2(-dir_f * pw, -ph),
		c + Vector2(dir_f * pw, 0.0),
		c + Vector2(-dir_f * pw, ph),
	])
	var bot_col := Color(0.36, 0.48, 0.68, 1.0) if not _hovered else Color(0.48, 0.74, 0.98, 1.0)
	var top_col := Color(0.76, 0.88, 1.0, 1.0) if not _hovered else Color(0.92, 0.98, 1.0, 1.0)
	draw_colored_polygon(pts, bot_col)

	var top_facet := PackedVector2Array([
		c + Vector2(-dir_f * pw, -ph),
		c + Vector2(dir_f * pw, 0.0),
		c + Vector2(-dir_f * pw * 0.72, 0.0),
	])
	draw_colored_polygon(top_facet, top_col)

	# Crisp dark ink outline + inner specular edge
	var closed := PackedVector2Array(pts)
	closed.append(pts[0])
	draw_polyline(closed, Color(0.05, 0.08, 0.14, 0.98), 2.4, true)
	draw_line(pts[0], pts[1], Color(0.94, 0.98, 1.0, 0.98), 2.0, true)
