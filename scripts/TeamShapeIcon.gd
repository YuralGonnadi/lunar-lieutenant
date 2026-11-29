class_name TeamShapeIcon
extends Control

var shape_id: int = 0:
	set(v):
		shape_id = v
		queue_redraw()

var fill_color: Color = Color(0.85, 0.92, 1.0):
	set(v):
		fill_color = v
		queue_redraw()

var outline_color: Color = Color(0.06, 0.09, 0.14):
	set(v):
		outline_color = v
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(22, 22)


func _draw() -> void:
	var r: float = minf(size.x, size.y) * 0.42
	if r < 3.0:
		r = 8.0
	GameConstants.draw_team_shape(self, size * 0.5, r, shape_id, fill_color, outline_color)
