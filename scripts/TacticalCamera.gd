class_name TacticalCamera
extends Camera3D

## Smooth toroidal tactical orbital camera matching Lunar Lieutenant's feel:
## - WASD & MMB/RMB drag panning across wrapped toroidal coordinates
## - Q/E & Shift+RMB orbiting (yaw + pitch)
## - Zoom 16..64u with far-zoom pitch floor >= 38 deg (lerps 25 -> 38 deg from dist 42..64u)
## - jump_to(world_x, world_z) and get_viewport_quad() for Sector Radar

signal camera_moved(focus_xz: Vector2, yaw_rad: float)

@export var world_size: float = 144.0
@export var min_distance: float = 16.0
@export var max_distance: float = 64.0
@export var min_pitch_close_deg: float = 25.0
@export var min_pitch_far_deg: float = 38.0
@export var max_pitch_deg: float = 75.0
@export var orbit_speed_deg: float = 65.0
@export var zoom_step: float = 3.8
@export var smoothing_rate: float = 14.0

var focus_xz: Vector2 = Vector2(72.0, 72.0)
var target_focus_xz: Vector2 = Vector2(72.0, 72.0)
var distance: float = 36.0
var target_distance: float = 36.0
var yaw_deg: float = 0.0
var target_yaw_deg: float = 0.0
var pitch_deg: float = 46.0
var target_pitch_deg: float = 46.0

var shake_intensity: float = 0.0
var input_enabled: bool = true
var arrows_pan_enabled: bool = true
var moved_this_frame: bool = true

var _dragging_pan: bool = false
var _dragging_orbit: bool = false
var _time_sec: float = 0.0
var _dirty: bool = true


func _ready() -> void:
	# Run camera stepping/wrapping BEFORE WorldController._process() (priority 0)
	# so terrain, entities, and VFX never lag 1 frame behind on toroidal wraps.
	process_priority = -10
	fov = 42.0
	near = 0.5
	far = 360.0
	_apply_camera_transform()


func set_world_size(ws: float) -> void:
	world_size = maxf(ws, 16.0)
	focus_xz.x = GameSession.wrap_coord(focus_xz.x, world_size)
	focus_xz.y = GameSession.wrap_coord(focus_xz.y, world_size)
	target_focus_xz = focus_xz
	_dirty = true
	moved_this_frame = true
	_apply_camera_transform()


func jump_to(world_x: float, world_z: float, instant: bool = false) -> void:
	var wx: float = GameSession.wrap_coord(world_x, world_size)
	var wz: float = GameSession.wrap_coord(world_z, world_size)
	target_focus_xz = Vector2(wx, wz)
	_dirty = true
	if instant:
		focus_xz = target_focus_xz
		moved_this_frame = true
		_apply_camera_transform()
		camera_moved.emit(focus_xz, deg_to_rad(yaw_deg))


func reset_view(world_x: float, world_z: float, dist: float = 36.0, pitch: float = 46.0, yaw: float = 0.0) -> void:
	var wx: float = GameSession.wrap_coord(world_x, world_size)
	var wz: float = GameSession.wrap_coord(world_z, world_size)
	focus_xz = Vector2(wx, wz)
	target_focus_xz = focus_xz
	distance = clampf(dist, min_distance, max_distance)
	target_distance = distance
	yaw_deg = yaw
	target_yaw_deg = yaw
	pitch_deg = _clamp_pitch(pitch, distance)
	target_pitch_deg = pitch_deg
	_dirty = false
	moved_this_frame = true
	_apply_camera_transform()
	camera_moved.emit(focus_xz, deg_to_rad(yaw_deg))


func add_shake(amount: float) -> void:
	shake_intensity = maxf(shake_intensity, amount)
	if shake_intensity > 0.001:
		_dirty = true


func get_yaw_rad() -> float:
	return deg_to_rad(yaw_deg)


func _clamp_pitch(p_deg: float, dist: float) -> float:
	var t: float = clampf((dist - 42.0) / 22.0, 0.0, 1.0)
	var floor_deg: float = lerpf(min_pitch_close_deg, min_pitch_far_deg, t)
	return clampf(p_deg, floor_deg, max_pitch_deg)


func _get_pan_basis(y_deg: float) -> Array[Vector2]:
	var yr: float = deg_to_rad(y_deg)
	var fwd := Vector2(-sin(yr), -cos(yr))
	var right := Vector2(cos(yr), -sin(yr))
	return [fwd, right]


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			target_distance = clampf(target_distance - zoom_step, min_distance, max_distance)
			target_pitch_deg = _clamp_pitch(target_pitch_deg, target_distance)
			_dirty = true
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			target_distance = clampf(target_distance + zoom_step, min_distance, max_distance)
			target_pitch_deg = _clamp_pitch(target_pitch_deg, target_distance)
			_dirty = true
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if Input.is_key_pressed(KEY_SHIFT):
					_dragging_orbit = true
					_dragging_pan = false
				else:
					_dragging_pan = true
					_dragging_orbit = false
			else:
				_dragging_pan = false
				_dragging_orbit = false
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				if Input.is_key_pressed(KEY_SHIFT):
					_dragging_orbit = true
					_dragging_pan = false
				else:
					_dragging_pan = true
					_dragging_orbit = false
			else:
				_dragging_pan = false
				_dragging_orbit = false

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit or (_dragging_pan and Input.is_key_pressed(KEY_SHIFT)):
			target_yaw_deg -= mm.relative.x * 0.25
			target_pitch_deg = _clamp_pitch(target_pitch_deg + mm.relative.y * 0.20, target_distance)
			_dirty = true
		elif _dragging_pan:
			var yr: float = deg_to_rad(target_yaw_deg)
			var sy: float = sin(yr)
			var cy: float = cos(yr)
			var drag_scale: float = target_distance * 0.00145
			var dx_m: float = mm.relative.x * drag_scale
			var dy_m: float = mm.relative.y * drag_scale
			target_focus_xz.x = GameSession.wrap_coord(target_focus_xz.x - cy * dx_m - sy * dy_m, world_size)
			target_focus_xz.y = GameSession.wrap_coord(target_focus_xz.y + sy * dx_m - cy * dy_m, world_size)
			_dirty = true


func _process(delta: float) -> void:
	_time_sec += delta
	var had_shake: bool = shake_intensity > 0.001
	if shake_intensity > 0.0:
		shake_intensity = maxf(0.0, shake_intensity - delta * 1.45)

	if input_enabled:
		var pan_fwd: float = 0.0
		var pan_right: float = 0.0
		if Input.is_key_pressed(KEY_W) or (arrows_pan_enabled and Input.is_key_pressed(KEY_UP)):
			pan_fwd += 1.0
		if Input.is_key_pressed(KEY_S) or (arrows_pan_enabled and Input.is_key_pressed(KEY_DOWN)):
			pan_fwd -= 1.0
		if Input.is_key_pressed(KEY_A) or (arrows_pan_enabled and Input.is_key_pressed(KEY_LEFT)):
			pan_right -= 1.0
		if Input.is_key_pressed(KEY_D) or (arrows_pan_enabled and Input.is_key_pressed(KEY_RIGHT)):
			pan_right += 1.0

		if pan_fwd != 0.0 or pan_right != 0.0:
			var pan_speed: float = target_distance * 0.95 * delta
			var yr: float = deg_to_rad(target_yaw_deg)
			var sy: float = sin(yr)
			var cy: float = cos(yr)
			target_focus_xz.x = GameSession.wrap_coord(target_focus_xz.x + (-sy * pan_fwd + cy * pan_right) * pan_speed, world_size)
			target_focus_xz.y = GameSession.wrap_coord(target_focus_xz.y + (-cy * pan_fwd - sy * pan_right) * pan_speed, world_size)
			_dirty = true

		if Input.is_key_pressed(KEY_Q):
			target_yaw_deg -= orbit_speed_deg * delta
			_dirty = true
		if Input.is_key_pressed(KEY_E):
			target_yaw_deg += orbit_speed_deg * delta
			_dirty = true

	if not _dirty and not had_shake:
		moved_this_frame = false
		return

	target_distance = clampf(target_distance, min_distance, max_distance)
	target_pitch_deg = _clamp_pitch(target_pitch_deg, target_distance)

	var alpha: float = 1.0 - exp(-smoothing_rate * delta)
	var delta_xz: Vector2 = GameSession.wrap_delta_2d(focus_xz, target_focus_xz, world_size)
	focus_xz.x = GameSession.wrap_coord(focus_xz.x + delta_xz.x * alpha, world_size)
	focus_xz.y = GameSession.wrap_coord(focus_xz.y + delta_xz.y * alpha, world_size)
	distance = lerpf(distance, target_distance, alpha)
	yaw_deg = lerpf(yaw_deg, target_yaw_deg, alpha)
	pitch_deg = _clamp_pitch(lerpf(pitch_deg, target_pitch_deg, alpha), distance)

	var rem_xz: Vector2 = GameSession.wrap_delta_2d(focus_xz, target_focus_xz, world_size)
	if rem_xz.length_squared() < 1e-6 and absf(distance - target_distance) < 1e-4 and absf(yaw_deg - target_yaw_deg) < 1e-4 and absf(pitch_deg - target_pitch_deg) < 1e-4 and shake_intensity <= 0.001:
		focus_xz = target_focus_xz
		distance = target_distance
		yaw_deg = target_yaw_deg
		pitch_deg = target_pitch_deg
		_dirty = false

	moved_this_frame = true
	_apply_camera_transform()
	camera_moved.emit(focus_xz, deg_to_rad(yaw_deg))


func _apply_camera_transform() -> void:
	var p: float = deg_to_rad(pitch_deg)
	var y: float = deg_to_rad(yaw_deg)
	var h_dist: float = distance * cos(p)
	var y_off: float = distance * sin(p)

	var eye := Vector3(
		focus_xz.x + sin(y) * h_dist,
		y_off + 1.0,
		focus_xz.y + cos(y) * h_dist
	)
	var tgt := Vector3(focus_xz.x, 0.5, focus_xz.y)

	if shake_intensity > 0.001:
		var s := Vector3(
			sin(_time_sec * 57.0) * shake_intensity,
			cos(_time_sec * 49.0) * shake_intensity * 0.6,
			sin(_time_sec * 63.0) * shake_intensity
		)
		eye += s
		tgt += s * 0.5

	global_position = eye
	look_at(tgt, Vector3.UP)


## Unproject a viewport screen position onto a horizontal world plane y = plane_y.
## Returns Dictionary {"hit": bool, "world_xz": Vector2, "rel_xz": Vector2, "point": Vector3}.
func screen_to_world_plane(screen_pos: Vector2, plane_y: float = 0.0) -> Dictionary:
	var origin: Vector3 = project_ray_origin(screen_pos)
	var dir: Vector3 = project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return {"hit": false}
	var t: float = (plane_y - origin.y) / dir.y
	if t <= 0.0 or t > 420.0:
		return {"hit": false}
	var pt: Vector3 = origin + dir * t
	var rel := Vector2(pt.x - focus_xz.x, pt.z - focus_xz.y)
	var wx: float = GameSession.wrap_coord(focus_xz.x + rel.x, world_size)
	var wz: float = GameSession.wrap_coord(focus_xz.y + rel.y, world_size)
	return {
		"hit": true,
		"world_xz": Vector2(wx, wz),
		"rel_xz": rel,
		"point": pt,
	}


## Returns the 4 viewport corner ground intersections as relative offsets (or wrapped world XZ)
## for SectorRadar to draw the moving/wrapping camera viewport box.
## Order: [top_left, top_right, bottom_right, bottom_left] as Vector2 in world XZ (unwrapped around focus_xz).
func get_viewport_quad() -> PackedVector2Array:
	var quad := PackedVector2Array()
	var vp := get_viewport()
	if vp == null:
		return quad
	var sz: Vector2 = vp.get_visible_rect().size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return quad

	var corners: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(sz.x, 0.0),
		Vector2(sz.x, sz.y),
		Vector2(0.0, sz.y),
	]
	var max_reach: float = world_size * 0.45
	for c in corners:
		var res := screen_to_world_plane(c, 0.0)
		if res.get("hit", false):
			var rel: Vector2 = res["rel_xz"]
			if rel.length() > max_reach:
				rel = rel.normalized() * max_reach
			quad.append(focus_xz + rel)
		else:
			quad.append(focus_xz)
	return quad
