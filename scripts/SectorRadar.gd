class_name SectorRadar
extends Control

signal radar_jump_requested(world_x: float, world_z: float)

const RADAR_SHADER_PATH := "res://shaders/sector_radar.gdshader"

const ENHANCED_RADAR_SHADER_CODE := """
shader_type canvas_item;

uniform sampler2D u_height_fog_tex : filter_linear, repeat_enable;
uniform sampler2D u_liquid_tex : filter_linear, repeat_enable;
uniform vec3 u_ground_low = vec3(0.052, 0.055, 0.060);
uniform vec3 u_ground_high = vec3(0.155, 0.158, 0.164);
uniform vec3 u_crater_tint = vec3(0.020, 0.022, 0.026);
uniform float u_cam_yaw = 0.0;
uniform float u_fog_enabled = 1.0;
uniform vec3 u_weather_tint = vec3(0.0, 0.0, 0.0);
uniform float u_weather_strength = 0.0;

void fragment() {
	float du = UV.x - 0.5;
	float dv = UV.y - 0.5;
	float s = sin(u_cam_yaw);
	float c = cos(u_cam_yaw);
	vec2 wuv = fract(vec2(0.5 + c * du + s * dv, 0.5 - s * du + c * dv));

	vec4 hf = texture(u_height_fog_tex, wuv);
	vec2 liq = texture(u_liquid_tex, wuv).rg;

	// Sample 4-neighbor finite differences for crisp topographic hillshade + shoreline detection
	float texel = 1.0 / 128.0;
	float hL = texture(u_height_fog_tex, fract(wuv + vec2(-texel, 0.0))).r;
	float hR = texture(u_height_fog_tex, fract(wuv + vec2(texel, 0.0))).r;
	float hU = texture(u_height_fog_tex, fract(wuv + vec2(0.0, -texel))).r;
	float hD = texture(u_height_fog_tex, fract(wuv + vec2(0.0, texel))).r;

	float wL = texture(u_liquid_tex, fract(wuv + vec2(-texel, 0.0))).r;
	float wR = texture(u_liquid_tex, fract(wuv + vec2(texel, 0.0))).r;
	float wU = texture(u_liquid_tex, fract(wuv + vec2(0.0, -texel))).r;
	float wD = texture(u_liquid_tex, fract(wuv + vec2(0.0, texel))).r;

	float h = hf.r;
	float sc = hf.g;
	float fog = (u_fog_enabled > 0.5) ? clamp(hf.b, 0.0, 1.0) : 1.0;
	float wd = liq.r;
	float pd = liq.g;

	// NW directional hillshade for immediate ridge/basin readability
	vec3 nrm = normalize(vec3((hL - hR) * 1.45, 0.72, (hU - hD) * 1.45));
	float shade = clamp(dot(nrm, normalize(vec3(-0.62, 0.72, -0.42))) * 0.65 + 0.55, 0.42, 1.38);

	vec3 col;
	if (pd > 0.05) {
		float p_glow = smoothstep(0.05, 0.45, pd);
		col = mix(vec3(0.46, 0.14, 0.88), vec3(0.76, 0.36, 1.0), p_glow);
	} else if (wd > 0.05) {
		float depth_t = clamp(wd * 0.55, 0.0, 1.0);
		col = mix(vec3(0.16, 0.52, 0.92), vec3(0.04, 0.18, 0.46), depth_t);
		// Crisp shoreline highlight where water borders dry terrain
		float dry_adj = step(wL, 0.05) + step(wR, 0.05) + step(wU, 0.05) + step(wD, 0.05);
		col = mix(col, vec3(0.56, 0.88, 1.0), clamp(dry_adj * 0.28, 0.0, 0.68));
	} else {
		float t = clamp((h + 2.8) / 8.2, 0.0, 1.0);
		vec3 base_g = mix(u_ground_low * 1.35 + vec3(0.02), u_ground_high * 1.85 + vec3(0.05), t);
		base_g = mix(base_g, u_crater_tint * 1.1, clamp(sc * 0.65, 0.0, 0.75));
		// Subtle crisp topographic elevation contour lines
		float contour_band = abs(fract((h + 4.0) * 0.72) - 0.5);
		float contour_line = 1.0 - smoothstep(0.0, 0.065, contour_band);
		col = base_g * shade + vec3(0.065, 0.085, 0.115) * contour_line;
		// Crisp coastal rim on dry side of shorelines
		float wet_adj = step(0.05, wL) + step(0.05, wR) + step(0.05, wU) + step(0.05, wD);
		col = mix(col, vec3(0.46, 0.76, 0.94), clamp(wet_adj * 0.18, 0.0, 0.42));
	}

	if (u_weather_strength > 0.005) {
		col = mix(col, col * 0.78 + u_weather_tint * 0.34, clamp(u_weather_strength, 0.0, 0.65));
	}

	// Clean unexplored fog (deep legible slate-indigo instead of dead black void) + soft frontier rim
	vec3 fog_col = vec3(0.026, 0.036, 0.064);
	float vis = smoothstep(0.02, 0.42, fog);
	float frontier = smoothstep(0.02, 0.16, fog) * (1.0 - smoothstep(0.16, 0.44, fog));
	vec3 final_rgb = mix(fog_col, clamp(col * 1.28, vec3(0.0), vec3(1.0)), vis);
	final_rgb += vec3(0.14, 0.24, 0.36) * frontier * 0.55;
	COLOR = vec4(clamp(final_rgb, vec3(0.0), vec3(1.0)), 0.98);
}
"""

var _bg_rect: ColorRect = null
var _radar_mat: ShaderMaterial = null
var _hf_tex: ImageTexture = null
var _liq_tex: ImageTexture = null
var _hf_image: Image = null

var _entities: Array = []
var _flare_zones: Array = []
var _vents: Array = []
var _players: Array = []
var _editor_spawns: Array = []

var _viewer_id: int = 0
var _world_size: float = 144.0
var _biome_id: int = 0
var _cam_focus_xz: Vector2 = Vector2(72.0, 72.0)
var _cam_yaw_rad: float = 0.0
var _cam_distance: float = 36.0
var _fog_enabled: bool = true
var _preview_only: bool = false
var _dragging: bool = false
@export var show_grid_lines: bool = false
var _tex_initialized: bool = false
var _weather_active: bool = false
var _weather_color: Color = Color(1.0, 0.78, 0.22)
var _weather_pulse_t: float = 0.0
var _using_shared_textures: bool = false
var _last_uniform_biome: int = -1
var _last_uniform_fog: int = -1
var _last_uniform_yaw: float = -9999.0
var _last_draw_state_ver: int = -2
var _last_draw_viewer: int = -1
var _last_draw_biome: int = -1
var _last_draw_fog: int = -1
var _last_draw_cam_xz: Vector2 = Vector2(-9999.0, -9999.0)
var _last_draw_cam_yaw: float = -9999.0
var _last_draw_cam_dist: float = -9999.0
var _last_draw_size: Vector2 = Vector2(-1.0, -1.0)
var _draw_fwd: Vector2 = Vector2(0.0, -1.0)
var _draw_right: Vector2 = Vector2(1.0, 0.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true

	_bg_rect = ColorRect.new()
	_bg_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_rect.color = Color(0.02, 0.04, 0.08, 0.98)
	_bg_rect.show_behind_parent = true
	var sh := Shader.new()
	sh.code = ENHANCED_RADAR_SHADER_CODE
	_radar_mat = ShaderMaterial.new()
	_radar_mat.shader = sh
	_bg_rect.material = _radar_mat
	add_child(_bg_rect)


func _process(delta: float) -> void:
	if _weather_active and not _preview_only:
		_weather_pulse_t += delta
		if _radar_mat != null:
			var pulse: float = 0.26 + 0.14 * sin(_weather_pulse_t * 3.6)
			_radar_mat.set_shader_parameter("u_weather_strength", pulse)
		queue_redraw()


func set_editor_spawns(spawns: Array) -> void:
	_editor_spawns = spawns.duplicate()
	queue_redraw()


func set_weather_state(active: bool, accent: Color = Color(1.0, 0.78, 0.22)) -> void:
	var changed: bool = (_weather_active != active) or (active and not _weather_color.is_equal_approx(accent))
	_weather_active = active
	_weather_color = accent
	if _radar_mat != null:
		_radar_mat.set_shader_parameter("u_weather_tint", Vector3(accent.r, accent.g, accent.b))
		_radar_mat.set_shader_parameter("u_weather_strength", 0.30 if active else 0.0)
	if changed:
		queue_redraw()


func set_shared_textures(hf_tex: ImageTexture, liq_tex: ImageTexture) -> void:
	if hf_tex != null:
		_hf_tex = hf_tex
		if _radar_mat != null:
			_radar_mat.set_shader_parameter("u_height_fog_tex", _hf_tex)
	if liq_tex != null:
		_liq_tex = liq_tex
		if _radar_mat != null:
			_radar_mat.set_shader_parameter("u_liquid_tex", _liq_tex)
	_using_shared_textures = (hf_tex != null and liq_tex != null)
	if _using_shared_textures:
		_tex_initialized = true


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
	_using_shared_textures = false
	_hf_image = hf_img
	_vents = vents
	_entities = []
	_flare_zones = []
	_players = []
	_world_size = maxf(1.0, world_size)
	_biome_id = clampi(biome_id, 0, GameConstants.PLANETS.size() - 1)
	_cam_yaw_rad = 0.0
	_fog_enabled = false
	_ensure_gpu_textures(hf_img, liq_img)
	_sync_shader_uniforms(true)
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
	terrain_dirty: bool = false,
	state_version: int = -1
) -> void:
	_preview_only = false
	_hf_image = terrain_hf_img
	_entities = entities
	_flare_zones = flare_zones
	_vents = vents
	_players = players
	_viewer_id = viewer_id
	_world_size = maxf(1.0, world_size)
	_biome_id = clampi(biome_id, 0, GameConstants.PLANETS.size() - 1)
	_cam_focus_xz = cam_focus_xz
	_cam_yaw_rad = cam_yaw_rad
	_cam_distance = cam_distance
	_fog_enabled = fog_enabled

	if not _using_shared_textures and (terrain_dirty or not _tex_initialized) and terrain_hf_img != null and liquid_img != null:
		_ensure_gpu_textures(terrain_hf_img, liquid_img)

	_sync_shader_uniforms(false)

	var fog_i: int = 1 if _fog_enabled else 0
	var need_redraw: bool = terrain_dirty \
		or state_version < 0 or state_version != _last_draw_state_ver \
		or _viewer_id != _last_draw_viewer \
		or _biome_id != _last_draw_biome \
		or fog_i != _last_draw_fog \
		or _cam_focus_xz.distance_squared_to(_last_draw_cam_xz) > 1e-5 \
		or absf(_cam_yaw_rad - _last_draw_cam_yaw) > 1e-5 \
		or absf(_cam_distance - _last_draw_cam_dist) > 1e-4 \
		or size != _last_draw_size
	if need_redraw:
		_last_draw_state_ver = state_version
		_last_draw_viewer = _viewer_id
		_last_draw_biome = _biome_id
		_last_draw_fog = fog_i
		_last_draw_cam_xz = _cam_focus_xz
		_last_draw_cam_yaw = _cam_yaw_rad
		_last_draw_cam_dist = _cam_distance
		_last_draw_size = size
		queue_redraw()


func _sync_shader_uniforms(force: bool = false) -> void:
	if _radar_mat == null:
		return
	var fog_i: int = 1 if _fog_enabled else 0
	if force or _biome_id != _last_uniform_biome:
		_last_uniform_biome = _biome_id
		var pal: Dictionary = GameConstants.PLANETS[clampi(_biome_id, 0, GameConstants.PLANETS.size() - 1)]
		_radar_mat.set_shader_parameter("u_ground_low", pal["low"])
		_radar_mat.set_shader_parameter("u_ground_high", pal["high"])
		_radar_mat.set_shader_parameter("u_crater_tint", pal["crater"])
	if force or absf(_cam_yaw_rad - _last_uniform_yaw) > 1e-5:
		_last_uniform_yaw = _cam_yaw_rad
		_radar_mat.set_shader_parameter("u_cam_yaw", _cam_yaw_rad)
	if force or fog_i != _last_uniform_fog:
		_last_uniform_fog = fog_i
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
	var inv_ws: float = 1.0 / ws
	var half: float = ws * 0.5
	var base_dx: float = wp.x - half
	var base_dy: float = wp.y - half
	if base_dx > half:
		base_dx -= ws
	elif base_dx < -half:
		base_dx += ws
	if base_dy > half:
		base_dy -= ws
	elif base_dy < -half:
		base_dy += ws
	var fx: float = _draw_fwd.x
	var fy: float = _draw_fwd.y
	var rx: float = _draw_right.x
	var ry: float = _draw_right.y
	var sx: float = size.x
	var sy: float = size.y
	for ix in range(-1, 2):
		var dx: float = base_dx + float(ix) * ws
		for iy in range(-1, 2):
			var dy: float = base_dy + float(iy) * ws
			var du: float = (dx * rx + dy * ry) * inv_ws
			var dv: float = -(dx * fx + dy * fy) * inv_ws
			if absf(du) <= margin and absf(dv) <= margin:
				pts.append(Vector2((0.5 + du) * sx, (0.5 + dv) * sy))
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
	var s_yaw: float = sin(_cam_yaw_rad)
	var c_yaw: float = cos(_cam_yaw_rad)
	_draw_fwd = Vector2(-s_yaw, -c_yaw)
	_draw_right = Vector2(c_yaw, -s_yaw)

	# 0. Subtle tactical 4x4 grid hairlines for immediate spatial orientation
	if not _preview_only:
		var grid_col := Color(0.72, 0.86, 1.0, 0.09)
		var tick_col := Color(0.78, 0.90, 1.0, 0.22)
		for gi in range(1, 4):
			var t: float = float(gi) * 0.25
			var gx: float = size.x * t
			var gy: float = size.y * t
			draw_line(Vector2(gx, 0.0), Vector2(gx, size.y), grid_col, 1.0)
			draw_line(Vector2(0.0, gy), Vector2(size.x, gy), grid_col, 1.0)
		for gx_i in range(1, 4):
			for gy_i in range(1, 4):
				var ix := Vector2(size.x * float(gx_i) * 0.25, size.y * float(gy_i) * 0.25)
				draw_line(ix + Vector2(-3.0, 0.0), ix + Vector2(3.0, 0.0), tick_col, 1.0)
				draw_line(ix + Vector2(0.0, -3.0), ix + Vector2(0.0, 3.0), tick_col, 1.0)

	# 1. Revealed Energy Pools — vivid glowing concentric violet rings scaled to pool size
	for v in _vents:
		var vpos: Vector2 = _extract_xz(v)
		if _fog_enabled and _sample_fog_at(vpos) < 0.18:
			continue
		var r_scale: float = clampf((float(v.get("radius", 3.0)) / 3.0) if (v is Dictionary) else 1.0, 0.55, 1.80)
		if _preview_only:
			var u: float = _wrap_coord(vpos.x, _world_size) / _world_size
			var w: float = _wrap_coord(vpos.y, _world_size) / _world_size
			var mp := Vector2(u * size.x, w * size.y)
			draw_circle(mp, 3.8 * r_scale, Color(0.58, 0.22, 0.96, 0.34))
			draw_arc(mp, 3.0 * r_scale, 0.0, TAU, 16, Color(0.92, 0.70, 1.00, 0.95), 1.3, true)
			draw_circle(mp, maxf(1.2, 1.5 * r_scale), Color(0.98, 0.88, 1.00, 1.0))
		else:
			for mp in _get_wrapped_radar_points(vpos, 0.485):
				draw_circle(mp, 5.8 * r_scale, Color(0.62, 0.20, 1.00, 0.26))
				draw_circle(mp, 4.0 * r_scale, Color(0.10, 0.03, 0.18, 0.88))
				draw_arc(mp, 4.0 * r_scale, 0.0, TAU, 20, Color(0.88, 0.56, 1.00, 0.98), 1.6, true)
				draw_circle(mp, maxf(1.4, 1.8 * r_scale), Color(0.98, 0.88, 1.00, 1.00))

	if _preview_only:
		if show_grid_lines:
			var g_col := Color(0.85, 0.94, 1.0, 0.22)
			for gi in range(1, 4):
				var t: float = float(gi) * 0.25
				draw_line(Vector2(size.x * t, 0.0), Vector2(size.x * t, size.y), g_col, 1.0)
				draw_line(Vector2(0.0, size.y * t), Vector2(size.x, size.y * t), g_col, 1.0)
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1.0, 1.0)), Color(0.45, 0.36, 0.96, 0.92), false, 2.0)
		return

	# 2. Active shared FlareZones (warm ember glow + clean ring)
	for fz in _flare_zones:
		if not (fz is Dictionary):
			continue
		var fpos: Vector2 = _extract_xz(fz)
		for mp in _get_wrapped_radar_points(fpos, 0.485):
			draw_circle(mp, 6.0, Color(1.00, 0.62, 0.16, 0.28))
			draw_arc(mp, 4.5, 0.0, TAU, 16, Color(1.00, 0.82, 0.32, 0.72), 1.1, true)
			draw_circle(mp, 2.0, Color(1.00, 0.92, 0.56, 0.96))

	var dark_outline := Color(0.015, 0.025, 0.05, 0.98)

	# 2b. Optional Map Editor Spawn Pins (P1..P8 livery stars)
	if not _editor_spawns.is_empty():
		var fnt: Font = ThemeDB.fallback_font
		for si in range(_editor_spawns.size()):
			var sp_v: Vector2 = _extract_xz(_editor_spawns[si])
			var col_s: Color = GameConstants.LIVERIES[si % GameConstants.LIVERIES.size()]["emissive"]
			for mp in _get_wrapped_radar_points(sp_v, 0.485):
				_draw_tactical_unit_marker(mp, 0, col_s, true, dark_outline)
				if fnt != null:
					draw_string(fnt, mp + Vector2(-4.0, -7.0), str(si + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 1.0, 1.0, 0.96))

	# 3. Resolve viewer color + build entity lookup for friendly power-grid tether lines
	var viewer_team: int = 0
	var viewer_accent := Color(0.32, 0.68, 0.96, 1.0)
	if _viewer_id >= 0 and _viewer_id < _players.size() and _players[_viewer_id] is Dictionary:
		var vp: Dictionary = _players[_viewer_id]
		viewer_team = int(vp.get("team", 0))
		var vcid: int = posmod(int(vp.get("color_id", vp.get("colorId", _viewer_id))), GameConstants.LIVERIES.size())
		viewer_accent = GameConstants.LIVERIES[vcid]["emissive"]

	var entity_by_id: Dictionary = {}
	for e in _entities:
		if e is Dictionary and bool(e.get("alive", true)):
			entity_by_id[int(e.get("id", -1))] = e

	# 3a. Friendly Power-Grid Tether Lines (connects allied structures to parent hubs!)
	var max_seg_px: float = minf(size.x, size.y) * 0.44
	for e in _entities:
		if not (e is Dictionary) or not bool(e.get("alive", true)):
			continue
		var parent_id: int = int(e.get("parent_id", e.get("parentId", -1)))
		if parent_id < 0 or not entity_by_id.has(parent_id):
			continue
		var owner_id: int = int(e.get("owner_id", e.get("ownerId", 0)))
		var owner_team: int = owner_id
		var owner_col: Color = GameConstants.LIVERIES[posmod(owner_id, GameConstants.LIVERIES.size())]["emissive"]
		if owner_id >= 0 and owner_id < _players.size() and _players[owner_id] is Dictionary:
			var op: Dictionary = _players[owner_id]
			owner_team = int(op.get("team", owner_id))
			var ocid: int = posmod(int(op.get("color_id", op.get("colorId", owner_id))), GameConstants.LIVERIES.size())
			owner_col = GameConstants.LIVERIES[ocid]["emissive"]
		if owner_team != viewer_team:
			continue
		var pe: Dictionary = entity_by_id[parent_id]
		var pos_a: Vector2 = _extract_xz(e)
		var pos_b: Vector2 = _extract_xz(pe)
		var pts_a: Array[Vector2] = _get_wrapped_radar_points(pos_a, 0.49)
		var pts_b: Array[Vector2] = _get_wrapped_radar_points(pos_b, 0.49)
		for pa in pts_a:
			var best_pb := Vector2.ZERO
			var best_d2: float = max_seg_px * max_seg_px
			var found := false
			for pb in pts_b:
				var d2: float = pa.distance_squared_to(pb)
				if d2 < best_d2:
					best_d2 = d2
					best_pb = pb
					found = true
			if found:
				draw_line(pa, best_pb, Color(0.01, 0.02, 0.05, 0.85), 3.0, true)
				draw_line(pa, best_pb, Color(owner_col.r, owner_col.g, owner_col.b, 0.68), 1.4, true)

	# 3b. Ultra-Crisp Tactical Unit Icons (distinct dark-outlined shapes by role!)
	for e in _entities:
		if not (e is Dictionary) or not bool(e.get("alive", true)):
			continue
		var utype: int = int(e.get("type", 0))
		if utype == 19: # Flare
			continue
		var owner_id: int = int(e.get("owner_id", e.get("ownerId", 0)))
		var owner_team: int = owner_id
		var owner_col: Color = GameConstants.LIVERIES[posmod(owner_id, GameConstants.LIVERIES.size())]["emissive"]
		if owner_id >= 0 and owner_id < _players.size() and _players[owner_id] is Dictionary:
			var op: Dictionary = _players[owner_id]
			owner_team = int(op.get("team", owner_id))
			var ocid: int = posmod(int(op.get("color_id", op.get("colorId", owner_id))), GameConstants.LIVERIES.size())
			owner_col = GameConstants.LIVERIES[ocid]["emissive"]
		var allied: bool = (owner_team == viewer_team)
		if bool(e.get("stealth", false)) and not allied:
			continue
		var epos: Vector2 = _extract_xz(e)
		if not allied and _fog_enabled and _sample_fog_at(epos) < 0.22:
			continue

		for mp in _get_wrapped_radar_points(epos, 0.485):
			_draw_tactical_unit_marker(mp, utype, owner_col, allied, dark_outline)

	# 4. Sharp Glowing Camera Viewport Rectangle with bright corner L-brackets
	var rw: float = clampf(_cam_distance * 0.95 / _world_size * size.x, 26.0, size.x * 0.60)
	var rh: float = clampf(rw * (9.0 / 16.0), 16.0, size.y * 0.55)
	var ret_line := Color(0.92, 0.97, 1.00, 0.62)
	var ret_corner := Color(1.00, 1.00, 1.00, 0.98)
	var tick_len: float = 6.5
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
				draw_line(Vector2(cx0, sy0), Vector2(cx1, sy0), ret_line, 1.2, true)
			if sy1 >= 0.0 and sy1 <= size.y:
				draw_line(Vector2(cx0, sy1), Vector2(cx1, sy1), ret_line, 1.2, true)
		if cy1 - cy0 > 0.5:
			if sx0 >= 0.0 and sx0 <= size.x:
				draw_line(Vector2(sx0, cy0), Vector2(sx0, cy1), ret_line, 1.2, true)
			if sx1 >= 0.0 and sx1 <= size.x:
				draw_line(Vector2(sx1, cy0), Vector2(sx1, cy1), ret_line, 1.2, true)
		# Crisp corner L-brackets when corners fall inside radar bounds
		if sx0 >= 0.0 and sx0 <= size.x and sy0 >= 0.0 and sy0 <= size.y:
			draw_line(Vector2(sx0, sy0), Vector2(minf(sx0 + tick_len, size.x), sy0), ret_corner, 2.2)
			draw_line(Vector2(sx0, sy0), Vector2(sx0, minf(sy0 + tick_len, size.y)), ret_corner, 2.2)
		if sx1 >= 0.0 and sx1 <= size.x and sy0 >= 0.0 and sy0 <= size.y:
			draw_line(Vector2(sx1, sy0), Vector2(maxf(sx1 - tick_len, 0.0), sy0), ret_corner, 2.2)
			draw_line(Vector2(sx1, sy0), Vector2(sx1, minf(sy0 + tick_len, size.y)), ret_corner, 2.2)
		if sx0 >= 0.0 and sx0 <= size.x and sy1 >= 0.0 and sy1 <= size.y:
			draw_line(Vector2(sx0, sy1), Vector2(minf(sx0 + tick_len, size.x), sy1), ret_corner, 2.2)
			draw_line(Vector2(sx0, sy1), Vector2(sx0, maxf(sy1 - tick_len, 0.0)), ret_corner, 2.2)
		if sx1 >= 0.0 and sx1 <= size.x and sy1 >= 0.0 and sy1 <= size.y:
			draw_line(Vector2(sx1, sy1), Vector2(maxf(sx1 - tick_len, 0.0), sy1), ret_corner, 2.2)
			draw_line(Vector2(sx1, sy1), Vector2(sx1, maxf(sy1 - tick_len, 0.0)), ret_corner, 2.2)

	# Outer radar frame (pulses subtly with weather accent when a cataclysmic weather event is active)
	var border_col := Color(viewer_accent.r, viewer_accent.g, viewer_accent.b, 0.88)
	if _weather_active:
		var pulse_w: float = 0.55 + 0.45 * sin(_weather_pulse_t * 4.5)
		border_col = _weather_color.lerp(Color(1.0, 1.0, 1.0), pulse_w * 0.25)
		draw_rect(Rect2(Vector2(2.0, 2.0), size - Vector2(4.0, 4.0)), Color(_weather_color.r, _weather_color.g, _weather_color.b, 0.30 * pulse_w), false, 2.5)
	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1.0, 1.0)), border_col, false, 1.8)


func _draw_tactical_unit_marker(mp: Vector2, utype: int, col: Color, allied: bool, outline: Color) -> void:
	var hi := Color(0.98, 0.99, 1.0, 0.96) if allied else Color(col.r, col.g, col.b, 0.95).lightened(0.35)
	if utype == 0:
		# Command Core Hub: bold bordered 4-point star / diamond
		var r_out: float = 6.8
		var r_in: float = 2.8
		var outer_pts := PackedVector2Array()
		var inner_pts := PackedVector2Array()
		for k in range(8):
			var a: float = -PI * 0.5 + float(k) * (TAU / 8.0)
			var ro: float = (r_out + 1.5) if (k % 2 == 0) else (r_in + 1.2)
			var ri: float = r_out if (k % 2 == 0) else r_in
			outer_pts.append(mp + Vector2(cos(a), sin(a)) * ro)
			inner_pts.append(mp + Vector2(cos(a), sin(a)) * ri)
		draw_colored_polygon(outer_pts, outline)
		draw_colored_polygon(inner_pts, col)
		draw_circle(mp, 2.0, hi)
	elif utype in [18, 15]:
		# Auxiliary Hub / Energy Collector: crisp bordered square
		var sr: float = 4.6
		draw_rect(Rect2(mp - Vector2(sr + 1.3, sr + 1.3), Vector2((sr + 1.3) * 2.0, (sr + 1.3) * 2.0)), outline, true)
		draw_rect(Rect2(mp - Vector2(sr, sr), Vector2(sr * 2.0, sr * 2.0)), col, true)
		draw_rect(Rect2(mp - Vector2(sr, sr), Vector2(sr * 2.0, sr * 2.0)), hi, false, 1.1)
	elif utype in [17, 26, 8, 9]:
		# Offense / Mortar / Anti-Air / Relay Tower: crisp bordered triangle
		var tr: float = 5.2
		var tri_out := GameConstants.regular_polygon(mp + Vector2(0.0, 0.7), tr + 1.5, 3, -PI * 0.5)
		var tri_in := GameConstants.regular_polygon(mp + Vector2(0.0, 0.7), tr, 3, -PI * 0.5)
		draw_colored_polygon(tri_out, outline)
		draw_colored_polygon(tri_in, col)
		var closed := PackedVector2Array(tri_in)
		closed.append(tri_in[0])
		draw_polyline(closed, hi, 1.0, true)
	elif allied:
		# Other allied structures: crisp outlined circle
		var cr: float = 4.0
		draw_circle(mp, cr + 1.3, outline)
		draw_circle(mp, cr, col)
		draw_arc(mp, cr, 0.0, TAU, 16, hi, 1.0, true)
	else:
		# Other enemy units: crisp outlined diamond
		var dr: float = 4.5
		draw_colored_polygon(PackedVector2Array([
			mp + Vector2(0, -(dr + 1.4)), mp + Vector2(dr + 1.4, 0),
			mp + Vector2(0, dr + 1.4), mp + Vector2(-(dr + 1.4), 0),
		]), outline)
		draw_colored_polygon(PackedVector2Array([
			mp + Vector2(0, -dr), mp + Vector2(dr, 0),
			mp + Vector2(0, dr), mp + Vector2(-dr, 0),
		]), col)
