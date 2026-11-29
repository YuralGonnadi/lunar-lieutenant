class_name SectorRadar
extends Control

signal radar_jump_requested(world_x: float, world_z: float)

const RADAR_SHADER_PATH := "res://shaders/sector_radar.gdshader"

const BIOME_PALETTES := [
	{"low": Vector3(0.052, 0.055, 0.060), "high": Vector3(0.145, 0.146, 0.150), "crater": Vector3(0.020, 0.022, 0.026)},
	{"low": Vector3(0.082, 0.038, 0.026), "high": Vector3(0.172, 0.088, 0.054), "crater": Vector3(0.032, 0.016, 0.012)},
	{"low": Vector3(0.052, 0.082, 0.122), "high": Vector3(0.152, 0.194, 0.232), "crater": Vector3(0.048, 0.032, 0.030)},
	{"low": Vector3(0.062, 0.046, 0.034), "high": Vector3(0.138, 0.106, 0.074), "crater": Vector3(0.022, 0.018, 0.014)},
	{"low": Vector3(0.042, 0.056, 0.092), "high": Vector3(0.126, 0.148, 0.186), "crater": Vector3(0.018, 0.024, 0.042)},
	{"low": Vector3(0.044, 0.052, 0.064), "high": Vector3(0.134, 0.150, 0.166), "crater": Vector3(0.016, 0.020, 0.026)},
]

var _bg_rect: ColorRect = null
var _radar_mat: ShaderMaterial = null
var _hf_tex: ImageTexture = null
var _liq_tex: ImageTexture = null
var _hf_image: Image = null

var _entities: Array = []
var _flare_zones: Array = []
var _vents: Array = []
var _players: Array = []

var _viewer_id: int = 0
var _world_size: float = 144.0
var _biome_id: int = 0
var _cam_focus_xz: Vector2 = Vector2(72.0, 72.0)
var _cam_yaw_rad: float = 0.0
var _cam_distance: float = 36.0
var _fog_enabled: bool = true
var _preview_only: bool = false
var _dragging: bool = false
var _tex_initialized: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

	_bg_rect = ColorRect.new()
	_bg_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_rect.color = Color(0.02, 0.04, 0.08, 0.98)
	_bg_rect.show_behind_parent = true
	if ResourceLoader.exists(RADAR_SHADER_PATH):
		_radar_mat = ShaderMaterial.new()
		_radar_mat.shader = load(RADAR_SHADER_PATH) as Shader
		_bg_rect.material = _radar_mat
	add_child(_bg_rect)


func _ensure_gpu_textures(hf_img: Image, liq_img: Image) -> void:
	if hf_img != null and not hf_img.is_empty():
		if _hf_tex == null or _hf_tex.get_width() != hf_img.get_width() or _hf_tex.get_height() != hf_img.get_height():
			_hf_tex = ImageTexture.create_from_image(hf_img)
		else:
			_hf_tex.update(hf_img)
		if _radar_mat != null:
			_radar_mat.set_shader_parameter("u_height_fog_tex", _hf_tex)
	if liq_img != null and not liq_img.is_empty():
		if _liq_tex == null or _liq_tex.get_width() != liq_img.get_width() or _liq_tex.get_height() != liq_img.get_height():
			_liq_tex = ImageTexture.create_from_image(liq_img)
		else:
			_liq_tex.update(liq_img)
		if _radar_mat != null:
			_radar_mat.set_shader_parameter("u_liquid_tex", _liq_tex)
	_tex_initialized = true


func set_static_preview_images(hf_img: Image, liq_img: Image, vents: Array, world_size: float, biome_id: int) -> void:
	_preview_only = true
	_hf_image = hf_img
	_vents = vents
	_entities = []
	_flare_zones = []
	_players = []
	_world_size = maxf(1.0, world_size)
	_biome_id = clampi(biome_id, 0, BIOME_PALETTES.size() - 1)
	_cam_yaw_rad = 0.0
	_fog_enabled = false
	_ensure_gpu_textures(hf_img, liq_img)
	_sync_shader_uniforms()
	queue_redraw()


func update_radar_data(
	terrain_hf_img: Image,
	liquid_img: Image,
	entities: Array,
	flare_zones: Array,
	vents: Array,
	players: Array,
	viewer_id: int,
	world_size: float,
	biome_id: int,
	cam_focus_xz: Vector2,
	cam_yaw_rad: float,
	cam_distance: float,
	fog_enabled: bool = true,
	terrain_dirty: bool = false
) -> void:
	_preview_only = false
	_hf_image = terrain_hf_img
	_entities = entities
	_flare_zones = flare_zones
	_vents = vents
	_players = players
	_viewer_id = viewer_id
	_world_size = maxf(1.0, world_size)
	_biome_id = clampi(biome_id, 0, BIOME_PALETTES.size() - 1)
	_cam_focus_xz = cam_focus_xz
	_cam_yaw_rad = cam_yaw_rad
	_cam_distance = cam_distance
	_fog_enabled = fog_enabled

	if (terrain_dirty or not _tex_initialized) and terrain_hf_img != null and liquid_img != null:
		_ensure_gpu_textures(terrain_hf_img, liquid_img)

	_sync_shader_uniforms()
	queue_redraw()


func _sync_shader_uniforms() -> void:
	if _radar_mat == null:
		return
	var pal: Dictionary = BIOME_PALETTES[_biome_id]
	_radar_mat.set_shader_parameter("u_ground_low", pal["low"])
	_radar_mat.set_shader_parameter("u_ground_high", pal["high"])
	_radar_mat.set_shader_parameter("u_crater_tint", pal["crater"])
	_radar_mat.set_shader_parameter("u_cam_yaw", _cam_yaw_rad)
	_radar_mat.set_shader_parameter("u_fog_enabled", 1.0 if _fog_enabled else 0.0)


func _wrap_coord(v: float, ws: float) -> float:
	var r: float = fmod(v, ws)
	return r + ws if r < 0.0 else r


func _wrap_delta_2d(from_pt: Vector2, to_pt: Vector2, ws: float) -> Vector2:
	var dx: float = to_pt.x - from_pt.x
	var dy: float = to_pt.y - from_pt.y
	var half: float = ws * 0.5
	if dx > half:
		dx -= ws
	elif dx < -half:
		dx += ws
	if dy > half:
		dy -= ws
	elif dy < -half:
		dy += ws
	return Vector2(dx, dy)


func _basis_vectors() -> Array[Vector2]:
	var fwd := Vector2(-sin(_cam_yaw_rad), -cos(_cam_yaw_rad))
	var right := Vector2(cos(_cam_yaw_rad), -sin(_cam_yaw_rad))
	return [fwd, right]


func _sample_fog_at(wp: Vector2) -> float:
	if not _fog_enabled or _hf_image == null:
		return 1.0
	var hf_w: int = _hf_image.get_width()
	var hf_h: int = _hf_image.get_height()
	if hf_w <= 0 or hf_h <= 0:
		return 1.0
	var wx: float = _wrap_coord(wp.x, _world_size)
	var wz: float = _wrap_coord(wp.y, _world_size)
	var gx: int = clampi(int(wx / _world_size * float(hf_w)) % hf_w, 0, hf_w - 1)
	var gz: int = clampi(int(wz / _world_size * float(hf_h)) % hf_h, 0, hf_h - 1)
	return _hf_image.get_pixel(gx, gz).b


func _get_wrapped_radar_points(wp: Vector2, margin: float) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	var ws: float = _world_size
	var map_center := Vector2(ws * 0.5, ws * 0.5)
	var basis: Array[Vector2] = _basis_vectors()
	var fwd: Vector2 = basis[0]
	var right: Vector2 = basis[1]
	var base_d: Vector2 = _wrap_delta_2d(map_center, wp, ws)
	var sz: Vector2 = size
	for ox in [-ws, 0.0, ws]:
		for oy in [-ws, 0.0, ws]:
			var d := Vector2(base_d.x + ox, base_d.y + oy)
			var du: float = (d.x * right.x + d.y * right.y) / ws
			var dv: float = -(d.x * fwd.x + d.y * fwd.y) / ws
			if absf(du) <= margin and absf(dv) <= margin:
				pts.append(Vector2((0.5 + du) * sz.x, (0.5 + dv) * sz.y))
	return pts


func _gui_input(event: InputEvent) -> void:
	if _preview_only:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_emit_jump_from_local(mb.position)
				accept_event()
			else:
				_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		var mm: InputEventMouseMotion = event
		_emit_jump_from_local(mm.position)
		accept_event()


func _emit_jump_from_local(local_pos: Vector2) -> void:
	var sz: Vector2 = size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return
	var du: float = clampf(local_pos.x / sz.x, 0.0, 1.0) - 0.5
	var dv: float = clampf(local_pos.y / sz.y, 0.0, 1.0) - 0.5
	var ws: float = _world_size
	var basis: Array[Vector2] = _basis_vectors()
	var fwd: Vector2 = basis[0]
	var right: Vector2 = basis[1]
	var wx: float = _wrap_coord(ws * 0.5 + right.x * (du * ws) - fwd.x * (dv * ws), ws)
	var wz: float = _wrap_coord(ws * 0.5 + right.y * (du * ws) - fwd.y * (dv * ws), ws)
	radar_jump_requested.emit(wx, wz)


func _extract_xz(item: Variant) -> Vector2:
	if item is Vector2:
		return item
	if item is Vector3:
		return Vector2(item.x, item.z)
	if item is Dictionary:
		if item.has("pos_xz") and item["pos_xz"] is Vector2:
			return item["pos_xz"]
		if item.has("pos"):
			var p: Variant = item["pos"]
			if p is Vector2:
				return p
			if p is Vector3:
				return Vector2(p.x, p.z)
		return Vector2(float(item.get("x", 0.0)), float(item.get("z", item.get("y", 0.0))))
	return Vector2.ZERO


func _draw() -> void:
	# 1. Revealed Energy Pools (purple dots)
	for v in _vents:
		var vpos: Vector2 = _extract_xz(v)
		if _fog_enabled and _sample_fog_at(vpos) < 0.18:
			continue
		if _preview_only:
			var u: float = _wrap_coord(vpos.x, _world_size) / _world_size
			var w: float = _wrap_coord(vpos.y, _world_size) / _world_size
			var mp := Vector2(u * size.x, w * size.y)
			draw_circle(mp, 3.0, Color(0.90, 0.66, 1.00, 0.92))
			draw_circle(mp, 2.2, Color(0.66, 0.24, 1.00, 1.00))
		else:
			for mp in _get_wrapped_radar_points(vpos, 0.485):
				draw_circle(mp, 3.6, Color(0.90, 0.66, 1.00, 0.90))
				draw_circle(mp, 2.6, Color(0.66, 0.24, 1.00, 0.96))

	if _preview_only:
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1.0, 1.0)), Color(0.45, 0.32, 0.72, 0.85), false, 1.5)
		return

	# 2. Active shared FlareZones (warm ember glow)
	for fz in _flare_zones:
		if not (fz is Dictionary):
			continue
		var fpos: Vector2 = _extract_xz(fz)
		for mp in _get_wrapped_radar_points(fpos, 0.485):
			draw_circle(mp, 5.2, Color(1.00, 0.62, 0.16, 0.34))
			draw_circle(mp, 2.3, Color(1.00, 0.86, 0.36, 0.88))

	# 3. Uniform-size building markers (NO Command Core circle giveaway!)
	var viewer_team: int = 0
	if _viewer_id >= 0 and _viewer_id < _players.size() and _players[_viewer_id] is Dictionary:
		viewer_team = int(_players[_viewer_id].get("team", 0))

	var dark_outline := Color(0.02, 0.03, 0.06, 0.98)
	var marker_r: float = 4.2

	for e in _entities:
		if not (e is Dictionary) or not bool(e.get("alive", true)):
			continue
		var utype: int = int(e.get("type", 0))
		if utype == 19: # Flare
			continue
		var owner_id: int = int(e.get("owner_id", e.get("ownerId", 0)))
		var owner_team: int = owner_id
		if owner_id >= 0 and owner_id < _players.size() and _players[owner_id] is Dictionary:
			owner_team = int(_players[owner_id].get("team", owner_id))
		var allied: bool = (owner_team == viewer_team)
		if bool(e.get("stealth", false)) and not allied:
			continue
		var epos: Vector2 = _extract_xz(e)
		if not allied and _fog_enabled and _sample_fog_at(epos) < 0.22:
			continue

		var enemy_slot: int = 1 if owner_id == 0 else ((owner_id - 1) % 3 + 1)
		for mp in _get_wrapped_radar_points(epos, 0.485):
			if allied:
				draw_circle(mp, marker_r + 1.4, dark_outline)
				draw_circle(mp, marker_r, Color(0.35, 0.96, 1.00, 1.0))
				draw_arc(mp, marker_r, 0.0, TAU, 16, Color(0.95, 0.99, 1.00, 0.95), 1.1, true)
			elif enemy_slot == 1:
				var dr: float = marker_r + 0.9
				draw_colored_polygon(PackedVector2Array([
					mp + Vector2(0, -(dr + 1.2)), mp + Vector2(dr + 1.2, 0),
					mp + Vector2(0, dr + 1.2), mp + Vector2(-(dr + 1.2), 0),
				]), dark_outline)
				draw_colored_polygon(PackedVector2Array([
					mp + Vector2(0, -dr), mp + Vector2(dr, 0),
					mp + Vector2(0, dr), mp + Vector2(-dr, 0),
				]), Color(1.00, 0.24, 0.16, 1.0))
			elif enemy_slot == 2:
				var sr: float = marker_r * 0.95
				draw_rect(Rect2(mp - Vector2(sr + 1.0, sr + 1.0), Vector2((sr + 1.0) * 2.0, (sr + 1.0) * 2.0)), dark_outline, true)
				draw_rect(Rect2(mp - Vector2(sr, sr), Vector2(sr * 2.0, sr * 2.0)), Color(1.00, 0.88, 0.14, 1.0), true)
			else:
				var xr: float = marker_r + 0.8
				draw_line(mp + Vector2(-xr, -xr), mp + Vector2(xr, xr), dark_outline, 4.4, true)
				draw_line(mp + Vector2(xr, -xr), mp + Vector2(-xr, xr), dark_outline, 4.4, true)
				draw_line(mp + Vector2(-xr, -xr), mp + Vector2(xr, xr), Color(1.00, 0.28, 0.94, 1.0), 2.4, true)
				draw_line(mp + Vector2(xr, -xr), mp + Vector2(-xr, xr), Color(1.00, 0.28, 0.94, 1.0), 2.4, true)
				draw_circle(mp, marker_r * 0.55, Color(1.00, 0.28, 0.94, 1.0))

	# 4. Moving & toroidally wrapping camera viewport box (NO grid lines!)
	var rw: float = clampf(_cam_distance * 0.95 / _world_size * size.x, 24.0, size.x * 0.60)
	var rh: float = clampf(rw * (9.0 / 16.0), 14.0, size.y * 0.55)
	var ret_col := Color(0.92, 0.97, 1.00, 0.88)
	for cp in _get_wrapped_radar_points(_cam_focus_xz, 0.95):
		var sx0: float = cp.x - rw * 0.5
		var sx1: float = cp.x + rw * 0.5
		var sy0: float = cp.y - rh * 0.5
		var sy1: float = cp.y + rh * 0.5
		var cx0: float = maxf(sx0, 0.0)
		var cx1: float = minf(sx1, size.x)
		var cy0: float = maxf(sy0, 0.0)
		var cy1: float = minf(sy1, size.y)
		if cx1 - cx0 > 0.5:
			if sy0 >= 0.0 and sy0 <= size.y:
				draw_line(Vector2(cx0, sy0), Vector2(cx1, sy0), ret_col, 1.5, true)
			if sy1 >= 0.0 and sy1 <= size.y:
				draw_line(Vector2(cx0, sy1), Vector2(cx1, sy1), ret_col, 1.5, true)
		if cy1 - cy0 > 0.5:
			if sx0 >= 0.0 and sx0 <= size.x:
				draw_line(Vector2(sx0, cy0), Vector2(sx0, cy1), ret_col, 1.5, true)
			if sx1 >= 0.0 and sx1 <= size.x:
				draw_line(Vector2(sx1, cy0), Vector2(sx1, cy1), ret_col, 1.5, true)

	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1.0, 1.0)), Color(0.32, 0.68, 0.96, 0.80), false, 1.5)
