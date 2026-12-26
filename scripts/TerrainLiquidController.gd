class_name TerrainLiquidController
extends Node3D

## World-locked 192x192 planetary terrain & finite-volume liquid renderer controller.
## Builds the 192x192 lattice (GRID_STEP = 2.0, 384u span) procedurally on _ready(),
## syncs RGBAF height/scorch/fog and RGF liquid ImageTextures from LLSimBridge,
## snaps the lattice to camera XZ, applies all 6 Solar System biome palettes,
## and toggles High 4K vs Ultra 4K (SDFGI Global Illumination).

const GRID_CELLS: int = 200
const GRID_STEP: float = 1.0
const GRID_SPAN: float = float(GRID_CELLS) * GRID_STEP # 200.0u (1.0u integer grid eliminates diagonal cliff facets)
const NOISE_SIZE: int = 256
const MAX_POOL_BOUNCE_LIGHTS: int = 6
const GEO_STEAM_PER_VENT: int = 10
const GEO_EMBERS_PER_VENT: int = 6
const GEO_PLUMES_PER_VENT: int = GEO_STEAM_PER_VENT + GEO_EMBERS_PER_VENT
const MAX_GEO_PLUME_INSTANCES: int = MAX_POOL_BOUNCE_LIGHTS * GEO_PLUMES_PER_VENT
const GEO_BOUNCE_COLOR: Color = Color(1.0, 0.42, 0.12)

# Palettes centralized in GameConstants.PLANETS (0..14)

@onready var world_environment: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $SunLight
@onready var rim_light: DirectionalLight3D = $RimLight
@onready var terrain_mesh: MeshInstance3D = $TerrainMesh
@onready var liquid_mesh: MeshInstance3D = $LiquidMesh

var _terrain_mat: ShaderMaterial
var _liquid_mat: ShaderMaterial
var _height_fog_tex: ImageTexture
var _liquid_tex: ImageTexture
var _noise_tex: ImageTexture
var _sim_bridge: Node = null

var _world_size: float = 144.0
var _biome_id: int = 0
var _fog_enabled: bool = true
var _ultra_sdfgi: bool = false
var _geothermal_mode: bool = false
var _patch_origin: Vector2 = Vector2.ZERO
var _last_cam_xz: Vector2 = Vector2.ZERO

# Non-shadow-casting upward energy pool / geothermal vent crater bounce lights (4K 120FPS+ friendly)
var _pool_lights_root: Node3D = null
var _pool_bounce_lights: Array[OmniLight3D] = []
var _cached_vents: Array = []
var _pool_bounce_color: Color = Color(0.58, 0.30, 1.0)
var _pool_light_time: float = 0.0

# Single-draw-call rising thermal steam & heat-ember plumes (auto-hidden when geothermal_vents == false)
var _geo_plume_mm: MultiMesh = null
var _geo_plume_inst: MultiMeshInstance3D = null
var _geo_puff_tex: ImageTexture = null
var _geo_vents_root: Node3D = null
var _geo_vent_nodes: Array[Node3D] = []
const MAX_GEO_VENT_NODES: int = 16


func _ready() -> void:
	_terrain_mat = terrain_mesh.material_override as ShaderMaterial
	_liquid_mat = liquid_mesh.material_override as ShaderMaterial

	var lattice_mesh := _build_lattice_mesh()
	terrain_mesh.mesh = lattice_mesh
	liquid_mesh.mesh = lattice_mesh

	var generous_aabb := AABB(
		Vector3(-GRID_SPAN * 0.55, -24.0, -GRID_SPAN * 0.55),
		Vector3(GRID_SPAN * 1.10, 48.0, GRID_SPAN * 1.10)
	)
	terrain_mesh.custom_aabb = generous_aabb
	liquid_mesh.custom_aabb = generous_aabb

	_noise_tex = _build_procedural_noise_texture()
	_init_default_sim_textures()
	_bind_textures_to_materials()
	_init_pool_bounce_lights()
	_init_geothermal_plumes()
	_init_geothermal_vent_nodes()

	GameSession.load_settings()
	var bus := GameSession.get_settings_bus()
	if bus != null and not bus.settings_changed.is_connected(_on_settings_changed):
		bus.settings_changed.connect(_on_settings_changed)

	set_world_size(_world_size)
	set_biome(_biome_id)
	set_fog_enabled(_fog_enabled)
	set_graphics_quality(_ultra_sdfgi)
	_sync_geothermal_mode()
	snap_to_camera(Vector2.ZERO)


func _exit_tree() -> void:
	var bus := GameSession.get_settings_bus()
	if bus != null and bus.settings_changed.is_connected(_on_settings_changed):
		bus.settings_changed.disconnect(_on_settings_changed)


func _on_settings_changed() -> void:
	_sync_geothermal_mode()


func _process(delta: float) -> void:
	_pool_light_time += minf(delta, 0.05)
	_update_pool_bounce_lights()


var _viewer_id: int = 0
var _viewer_set_externally: bool = false
var _vent_cache_dirty: bool = true
var _visible_vent_cache: Array[Dictionary] = []
var _last_bounce_cam_xz: Vector2 = Vector2(-9999.0, -9999.0)
var _last_bounce_viewer: int = -1
var _last_bounce_geo: bool = false
var _has_vis_method: bool = false
var _has_surf_method: bool = false
var _has_height_method: bool = false


func bind_sim_bridge(sim_bridge: Node) -> void:
	_sim_bridge = sim_bridge
	_has_vis_method = _sim_bridge != null and _sim_bridge.has_method("get_visibility_at")
	_has_surf_method = _sim_bridge != null and _sim_bridge.has_method("get_liquid_surface")
	_has_height_method = _sim_bridge != null and _sim_bridge.has_method("get_terrain_height")
	_vent_cache_dirty = true
	_sync_geothermal_mode()
	if _sim_bridge != null:
		if _sim_bridge.has_method("get_world_size"):
			set_world_size(float(_sim_bridge.call("get_world_size")))
		if _sim_bridge.has_method("get_vents"):
			_cached_vents = _sim_bridge.call("get_vents")
		sync_from_sim(_sim_bridge, true)


func set_viewer_and_dirty(viewer_id: int, terrain_dirty: bool) -> void:
	_viewer_set_externally = true
	if viewer_id != _viewer_id or terrain_dirty:
		_viewer_id = viewer_id
		_vent_cache_dirty = true


func get_height_fog_texture() -> ImageTexture:
	return _height_fog_tex


func get_liquid_texture() -> ImageTexture:
	return _liquid_tex


func sync_from_sim(sim_bridge: Node = null, force: bool = false) -> void:
	var bridge: Node = sim_bridge if sim_bridge != null else _sim_bridge
	if bridge == null:
		return

	if force and bridge.has_method("get_vents"):
		_cached_vents = bridge.call("get_vents")

	var dirty := force
	if not dirty and bridge.has_method("is_terrain_dirty"):
		dirty = bool(bridge.call("is_terrain_dirty"))
	if not dirty:
		return

	if bridge.has_method("get_height_fog_image"):
		var hf_img: Image = bridge.call("get_height_fog_image")
		if hf_img != null and not hf_img.is_empty():
			update_height_fog_image(hf_img)

	if bridge.has_method("get_liquid_image"):
		var liq_img: Image = bridge.call("get_liquid_image")
		if liq_img != null and not liq_img.is_empty():
			update_liquid_image(liq_img)

	if bridge.has_method("clear_terrain_dirty"):
		bridge.call("clear_terrain_dirty")


func update_height_fog_image(img: Image) -> void:
	if img == null or img.is_empty():
		return
	if _height_fog_tex == null or _height_fog_tex.get_width() != img.get_width() or _height_fog_tex.get_height() != img.get_height():
		_height_fog_tex = ImageTexture.create_from_image(img)
		_bind_textures_to_materials()
	else:
		_height_fog_tex.update(img)


func update_liquid_image(img: Image) -> void:
	if img == null or img.is_empty():
		return
	if _liquid_tex == null or _liquid_tex.get_width() != img.get_width() or _liquid_tex.get_height() != img.get_height():
		_liquid_tex = ImageTexture.create_from_image(img)
		_bind_textures_to_materials()
	else:
		_liquid_tex.update(img)


func snap_to_camera(cam_world_xz: Vector2) -> void:
	if cam_world_xz.distance_squared_to(_last_cam_xz) > 0.0001:
		_vent_cache_dirty = true
	_last_cam_xz = cam_world_xz
	var snapped := Vector2(
		floor(cam_world_xz.x / GRID_STEP) * GRID_STEP,
		floor(cam_world_xz.y / GRID_STEP) * GRID_STEP
	)
	if snapped == _patch_origin:
		return
	_patch_origin = snapped
	var pos3 := Vector3(snapped.x, 0.0, snapped.y)
	if terrain_mesh != null:
		terrain_mesh.position = pos3
	if liquid_mesh != null:
		liquid_mesh.position = pos3
	if _terrain_mat != null:
		_terrain_mat.set_shader_parameter("u_patch_origin", snapped)
	if _liquid_mat != null:
		_liquid_mat.set_shader_parameter("u_patch_origin", snapped)


func set_world_size(world_size: float) -> void:
	_world_size = max(world_size, 32.0)
	if _terrain_mat != null:
		_terrain_mat.set_shader_parameter("u_world_size", _world_size)
	if _liquid_mat != null:
		_liquid_mat.set_shader_parameter("u_world_size", _world_size)


func set_biome(biome_id: int) -> void:
	_biome_id = clampi(biome_id, 0, GameConstants.PLANETS.size() - 1)
	var pal: Dictionary = GameConstants.PLANETS[_biome_id]

	if _terrain_mat != null:
		_terrain_mat.set_shader_parameter("u_biome_id", _biome_id)
		_terrain_mat.set_shader_parameter("u_ground_low", pal["low"])
		_terrain_mat.set_shader_parameter("u_ground_high", pal["high"])
		_terrain_mat.set_shader_parameter("u_crater_tint", pal["crater"])
		_terrain_mat.set_shader_parameter("u_vent_color", pal["vent_vec"])

	_apply_pool_palette(pal)

	if sun_light != null:
		sun_light.light_color = pal["sun_color"]
		sun_light.light_energy = float(pal["sun_energy"]) * 0.68
	if rim_light != null:
		rim_light.light_color = pal["rim_color"]
		rim_light.light_energy = 0.30

	if world_environment != null and world_environment.environment != null:
		var env: Environment = world_environment.environment
		env.ambient_light_color = pal["ambient_color"]
		_update_sky_params(pal)


func set_fog_enabled(enabled: bool) -> void:
	_fog_enabled = enabled
	var fval: float = 1.0 if enabled else 0.0
	if _terrain_mat != null:
		_terrain_mat.set_shader_parameter("u_fog_enabled", fval)
	if _liquid_mat != null:
		_liquid_mat.set_shader_parameter("u_fog_enabled", fval)
	_update_sky_params(GameConstants.PLANETS[clampi(_biome_id, 0, GameConstants.PLANETS.size() - 1)])


func set_graphics_quality(ultra_sdfgi: bool) -> void:
	_ultra_sdfgi = ultra_sdfgi
	if world_environment == null or world_environment.environment == null:
		return
	var env: Environment = world_environment.environment
	env.sdfgi_enabled = false
	if ultra_sdfgi:
		# Ultra RTX 4K (SSIL Ray-Marched Indirect Bounce + SSR Reflections + SSAO + Volumetric Fog)
		env.ssao_enabled = true
		env.ssil_enabled = true
		env.ssr_enabled = true
		env.ssao_intensity = 1.75
		env.ssil_intensity = 1.35
		env.glow_intensity = 0.55
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.0038
	else:
		# High 4K (60 FPS native feel: Ray-marched terrain shadows + PSSM unit shadows + cavity AO + ACES)
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.ssr_enabled = false
		env.ssao_intensity = 1.35
		env.glow_intensity = 0.52
		env.volumetric_fog_enabled = false
		env.volumetric_fog_density = 0.0025


func is_ultra_sdfgi() -> bool:
	return _ultra_sdfgi


func get_biome_id() -> int:
	return _biome_id


func get_world_size() -> float:
	return _world_size


func get_patch_origin() -> Vector2:
	return _patch_origin


func _update_sky_params(pal: Dictionary) -> void:
	if world_environment == null or world_environment.environment == null:
		return
	var env: Environment = world_environment.environment
	if env.sky == null or env.sky.sky_material == null:
		return
	var sky_mat := env.sky.sky_material as ShaderMaterial
	if sky_mat == null:
		return
	if _fog_enabled:
		# Strictly pure black space sky when Fog-of-War is active so corners never leak stars
		sky_mat.set_shader_parameter("u_sky_top", Vector3.ZERO)
		sky_mat.set_shader_parameter("u_sky_horizon", Vector3.ZERO)
		sky_mat.set_shader_parameter("u_show_stars", 0.0)
	else:
		sky_mat.set_shader_parameter("u_sky_top", pal["sky_top"])
		sky_mat.set_shader_parameter("u_sky_horizon", pal["sky_horizon"])
		sky_mat.set_shader_parameter("u_show_stars", 1.0)


func _bind_textures_to_materials() -> void:
	if _terrain_mat != null:
		if _height_fog_tex != null:
			_terrain_mat.set_shader_parameter("u_height_fog_tex", _height_fog_tex)
		if _liquid_tex != null:
			_terrain_mat.set_shader_parameter("u_liquid_tex", _liquid_tex)
		if _noise_tex != null:
			_terrain_mat.set_shader_parameter("u_noise_tex", _noise_tex)
	if _liquid_mat != null:
		if _height_fog_tex != null:
			_liquid_mat.set_shader_parameter("u_height_fog_tex", _height_fog_tex)
		if _liquid_tex != null:
			_liquid_mat.set_shader_parameter("u_liquid_tex", _liquid_tex)
		if _noise_tex != null:
			_liquid_mat.set_shader_parameter("u_noise_tex", _noise_tex)


func _init_default_sim_textures() -> void:
	var hf_img := Image.create(128, 128, false, Image.FORMAT_RGBAF)
	hf_img.fill(Color(0.0, 0.0, 1.0, 1.0)) # height=0, scorch=0, fog=1.0 (visible)
	_height_fog_tex = ImageTexture.create_from_image(hf_img)

	var liq_img := Image.create(128, 128, false, Image.FORMAT_RGBAF)
	liq_img.fill(Color(0.0, 0.0, -999.0, 0.0))
	_liquid_tex = ImageTexture.create_from_image(liq_img)


func _build_lattice_mesh() -> ArrayMesh:
	var stride: int = GRID_CELLS + 1
	var vert_count: int = stride * stride
	var idx_count: int = GRID_CELLS * GRID_CELLS * 6

	var verts := PackedVector3Array()
	verts.resize(vert_count)
	var norms := PackedVector3Array()
	norms.resize(vert_count)
	var uvs := PackedVector2Array()
	uvs.resize(vert_count)
	var indices := PackedInt32Array()
	indices.resize(idx_count)

	var half_span: float = GRID_SPAN * 0.5
	var inv_n: float = 1.0 / float(GRID_CELLS)

	var vi: int = 0
	for z in range(stride):
		var fz: float = float(z) * inv_n
		var gz: float = -half_span + fz * GRID_SPAN
		for x in range(stride):
			var fx: float = float(x) * inv_n
			var gx: float = -half_span + fx * GRID_SPAN
			verts[vi] = Vector3(gx, 0.0, gz)
			norms[vi] = Vector3.UP
			uvs[vi] = Vector2(fx, fz)
			vi += 1

	# Godot 4 front-face winding is clockwise (CW) when viewed from +Y
	var ii: int = 0
	for z in range(GRID_CELLS):
		var row: int = z * stride
		for x in range(GRID_CELLS):
			var a: int = row + x
			var b: int = a + stride
			indices[ii] = a
			indices[ii + 1] = a + 1
			indices[ii + 2] = b
			indices[ii + 3] = a + 1
			indices[ii + 4] = b + 1
			indices[ii + 5] = b
			ii += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_procedural_noise_texture() -> ImageTexture:
	# Fast C++ FastNoiseLite seamless channel packing:
	# R = macro 4-octave fBM, G = high-freq fine grit, B = Voronoi F2-F1 ridges, A = phase-shifted fBM
	var n_r := FastNoiseLite.new()
	n_r.seed = 101
	n_r.noise_type = FastNoiseLite.TYPE_VALUE
	n_r.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_r.fractal_octaves = 4
	n_r.frequency = 0.032

	var n_g := FastNoiseLite.new()
	n_g.seed = 202
	n_g.noise_type = FastNoiseLite.TYPE_VALUE
	n_g.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_g.fractal_octaves = 3
	n_g.frequency = 0.22

	var n_b := FastNoiseLite.new()
	n_b.seed = 505
	n_b.noise_type = FastNoiseLite.TYPE_CELLULAR
	n_b.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	n_b.fractal_type = FastNoiseLite.FRACTAL_NONE
	n_b.frequency = 0.062

	var n_a := FastNoiseLite.new()
	n_a.seed = 606
	n_a.noise_type = FastNoiseLite.TYPE_VALUE
	n_a.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_a.fractal_octaves = 4
	n_a.frequency = 0.048

	var img_r: Image = n_r.get_seamless_image(NOISE_SIZE, NOISE_SIZE, false, false)
	var img_g: Image = n_g.get_seamless_image(NOISE_SIZE, NOISE_SIZE, false, false)
	var img_b: Image = n_b.get_seamless_image(NOISE_SIZE, NOISE_SIZE, false, false)
	var img_a: Image = n_a.get_seamless_image(NOISE_SIZE, NOISE_SIZE, false, false)

	var data_r: PackedByteArray = img_r.get_data()
	var data_g: PackedByteArray = img_g.get_data()
	var data_b: PackedByteArray = img_b.get_data()
	var data_a: PackedByteArray = img_a.get_data()

	var px_count: int = NOISE_SIZE * NOISE_SIZE
	var packed := PackedByteArray()
	packed.resize(px_count * 4)

	for i in range(px_count):
		var o: int = i * 4
		packed[o] = data_r[i]
		packed[o + 1] = data_g[i]
		packed[o + 2] = data_b[i]
		packed[o + 3] = data_a[i]

	var combined := Image.create_from_data(NOISE_SIZE, NOISE_SIZE, false, Image.FORMAT_RGBA8, packed)
	combined.generate_mipmaps()
	return ImageTexture.create_from_image(combined)


func _apply_pool_palette(pal: Dictionary) -> void:
	var vent_c: Color = pal.get("vent", Color(0.58, 0.36, 0.96))
	var vent_v := Vector3(vent_c.r, vent_c.g, vent_c.b)

	# Deep translucent royal-violet fluid palette (rich dark troughs, softly glowing center, crisp wet highlights)
	var deep_col := Vector3(0.018, 0.005, 0.062).lerp(vent_v * 0.06, 0.18)
	var mid_col := Vector3(0.068, 0.022, 0.210).lerp(vent_v * 0.22, 0.20)
	var vein_col := Vector3(0.195, 0.075, 0.480).lerp(vent_v * 0.52, 0.22)
	var hot_col := Vector3(0.720, 0.560, 0.980).lerp(vent_v.lerp(Vector3.ONE, 0.55), 0.18)

	_pool_bounce_color = Color(
		clampf(lerpf(mid_col.x * 2.2, vein_col.x * 1.35, 0.55), 0.0, 1.0),
		clampf(lerpf(mid_col.y * 2.2, vein_col.y * 1.35, 0.55), 0.0, 1.0),
		clampf(lerpf(mid_col.z * 2.2, vein_col.z * 1.35, 0.55), 0.0, 1.0)
	)

	if _liquid_mat != null:
		_liquid_mat.set_shader_parameter("u_pool_deep_col", deep_col)
		_liquid_mat.set_shader_parameter("u_pool_mid_col", mid_col)
		_liquid_mat.set_shader_parameter("u_pool_vein_col", vein_col)
		_liquid_mat.set_shader_parameter("u_pool_hot_col", hot_col)
		_liquid_mat.set_shader_parameter("u_pool_emission_scale", 1.0)
		_liquid_mat.set_shader_parameter("u_geothermal_mode", 1.0 if _geothermal_mode else 0.0)


func _read_geothermal_setting() -> bool:
	return GameSession.geothermal_vents


func _sync_geothermal_mode() -> void:
	set_geothermal_mode(_read_geothermal_setting())


func set_geothermal_mode(enabled: bool) -> void:
	_geothermal_mode = enabled
	if _liquid_mat != null:
		_liquid_mat.set_shader_parameter("u_geothermal_mode", 1.0 if _geothermal_mode else 0.0)
	if _geo_plume_inst != null:
		_geo_plume_inst.visible = _geothermal_mode
		if not _geothermal_mode and _geo_plume_mm != null:
			_geo_plume_mm.visible_instance_count = 0
	if _geo_vents_root != null:
		_geo_vents_root.visible = _geothermal_mode
		if not _geothermal_mode:
			for vn in _geo_vent_nodes:
				vn.visible = false


func is_geothermal_mode() -> bool:
	return _geothermal_mode


func _build_geothermal_puff_texture() -> ImageTexture:
	var sz: int = 64
	var data := PackedByteArray()
	data.resize(sz * sz * 4)
	var half: float = float(sz - 1) * 0.5
	var idx: int = 0
	for y in range(sz):
		var dy: float = (float(y) - half) / half
		for x in range(sz):
			var dx: float = (float(x) - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			var falloff: float = pow(clampf(1.0 - r, 0.0, 1.0), 2.15)
			var a: int = clampi(int(round(falloff * 255.0)), 0, 255)
			data[idx] = 255
			data[idx + 1] = 255
			data[idx + 2] = 255
			data[idx + 3] = a
			idx += 4
	var img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, data)
	return ImageTexture.create_from_image(img)


func _init_geothermal_plumes() -> void:
	_geo_puff_tex = _build_geothermal_puff_texture()

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _geo_puff_tex
	mat.no_depth_test = false
	quad.material = mat

	_geo_plume_mm = MultiMesh.new()
	_geo_plume_mm.transform_format = MultiMesh.TRANSFORM_3D
	_geo_plume_mm.use_colors = true
	_geo_plume_mm.mesh = quad
	_geo_plume_mm.instance_count = MAX_GEO_PLUME_INSTANCES
	_geo_plume_mm.visible_instance_count = 0

	_geo_plume_inst = MultiMeshInstance3D.new()
	_geo_plume_inst.name = "GeothermalPlumesMM"
	_geo_plume_inst.multimesh = _geo_plume_mm
	_geo_plume_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _init_geothermal_vent_nodes() -> void:
	# Offworld Trading Company–style raised volcanic fumarole mounds with charred basalt collars
	# and recessed glowing thermal cores (zero flat pasted liquid pancake).
	_geo_vents_root = Node3D.new()
	_geo_vents_root.name = "GeothermalVentNodes"
	_geo_vents_root.visible = _geothermal_mode
	add_child(_geo_vents_root)

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.11, 0.10, 0.10, 1.0)
	rock_mat.roughness = 0.92
	rock_mat.metallic = 0.04

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.16, 0.13, 0.11, 1.0)
	rim_mat.roughness = 0.86
	rim_mat.metallic = 0.08

	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(1.0, 0.42, 0.08, 1.0)
	core_mat.emission_enabled = true
	core_mat.emission = Color(1.0, 0.46, 0.10, 1.0)
	core_mat.emission_energy_multiplier = 3.2
	core_mat.roughness = 0.35

	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 1.48
	cone_mesh.bottom_radius = 2.85
	cone_mesh.height = 0.72
	cone_mesh.radial_segments = 14
	cone_mesh.rings = 1

	var rim_mesh := TorusMesh.new()
	rim_mesh.inner_radius = 1.10
	rim_mesh.outer_radius = 1.68
	rim_mesh.rings = 14
	rim_mesh.ring_segments = 6

	var core_mesh := CylinderMesh.new()
	core_mesh.top_radius = 1.06
	core_mesh.bottom_radius = 0.85
	core_mesh.height = 0.16
	core_mesh.radial_segments = 12
	core_mesh.rings = 1

	for i in range(MAX_GEO_VENT_NODES):
		var root_n := Node3D.new()
		root_n.name = "GeoVent_%d" % i
		root_n.visible = false

		var cone := MeshInstance3D.new()
		cone.mesh = cone_mesh
		cone.material_override = rock_mat
		cone.position = Vector3(0.0, 0.24, 0.0)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_n.add_child(cone)

		var rim := MeshInstance3D.new()
		rim.mesh = rim_mesh
		rim.material_override = rim_mat
		rim.position = Vector3(0.0, 0.56, 0.0)
		rim.scale = Vector3(1.0, 0.65, 1.0)
		rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_n.add_child(rim)

		var core := MeshInstance3D.new()
		core.name = "VentCore"
		core.mesh = core_mesh
		core.material_override = core_mat
		core.position = Vector3(0.0, 0.48, 0.0)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root_n.add_child(core)

		_geo_vents_root.add_child(root_n)
		_geo_vent_nodes.append(root_n)
	_geo_plume_inst.custom_aabb = AABB(Vector3(-400.0, -32.0, -400.0), Vector3(800.0, 96.0, 800.0))
	_geo_plume_inst.visible = _geothermal_mode
	add_child(_geo_plume_inst)


func _init_pool_bounce_lights() -> void:
	_pool_lights_root = Node3D.new()
	_pool_lights_root.name = "PoolBounceLights"
	add_child(_pool_lights_root)

	_pool_bounce_lights.clear()
	for i in range(MAX_POOL_BOUNCE_LIGHTS):
		var l := OmniLight3D.new()
		l.name = "PoolBounceLight_%d" % i
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 46.0
		l.distance_fade_length = 18.0
		l.omni_range = 8.5
		l.omni_attenuation = 2.00
		l.light_volumetric_fog_energy = 0.65
		l.visible = false
		_pool_lights_root.add_child(l)
		_pool_bounce_lights.append(l)


static func _wrap_delta_1d(a: float, b: float, span: float) -> float:
	var d: float = fposmod(b - a + span * 0.5, span) - span * 0.5
	return d


func _update_pool_bounce_lights() -> void:
	if _pool_bounce_lights.is_empty():
		return
	if _sim_bridge == null or _cached_vents.is_empty():
		if not _visible_vent_cache.is_empty():
			_visible_vent_cache.clear()
			for l in _pool_bounce_lights:
				l.visible = false
			for vn in _geo_vent_nodes:
				vn.visible = false
			if _geo_plume_mm != null:
				_geo_plume_mm.visible_instance_count = 0
		return

	var viewer_id: int = _viewer_id
	if not _viewer_set_externally and _sim_bridge.has_method("get_match_state"):
		var ms: Dictionary = _sim_bridge.call("get_match_state")
		viewer_id = int(ms.get("viewer_player_id", 0))

	var need_rebuild: bool = _vent_cache_dirty \
		or viewer_id != _last_bounce_viewer \
		or _geothermal_mode != _last_bounce_geo \
		or _last_cam_xz.distance_squared_to(_last_bounce_cam_xz) > 0.0001

	if need_rebuild:
		_vent_cache_dirty = false
		_last_bounce_viewer = viewer_id
		_last_bounce_geo = _geothermal_mode
		_last_bounce_cam_xz = _last_cam_xz
		_visible_vent_cache.clear()

		var placed: int = 0
		for vi in range(_cached_vents.size()):
			if placed >= MAX_POOL_BOUNCE_LIGHTS:
				break
			var v: Dictionary = _cached_vents[vi]
			var vp: Vector2 = v.get("pos", Vector2.ZERO)
			if _fog_enabled and _has_vis_method and float(_sim_bridge.get_visibility_at(viewer_id, vp.x, vp.y)) < 0.30:
				continue
			var rx: float = _wrap_delta_1d(_last_cam_xz.x, vp.x, _world_size)
			var rz: float = _wrap_delta_1d(_last_cam_xz.y, vp.y, _world_size)
			if absf(rx) > 58.0 or absf(rz) > 58.0:
				continue
			var surf_y: float = float(_sim_bridge.get_liquid_surface(vp.x, vp.y)) if _has_surf_method else 0.0
			var wx: float = _last_cam_xz.x + rx
			var wz: float = _last_cam_xz.y + rz
			var vent_y: float = float(_sim_bridge.get_terrain_height(vp.x, vp.y)) if (_geothermal_mode and _has_height_method) else surf_y
			var v_rad: float = float(v.get("radius", 3.0))
			var v_scale: float = clampf(v_rad / 3.0, 0.5, 2.0)
			var l: OmniLight3D = _pool_bounce_lights[placed]
			l.global_position = Vector3(wx, surf_y + (2.75 if _geothermal_mode else lerpf(1.45, 2.35, (v_scale - 0.5) / 1.5)), wz)
			l.omni_range = 11.0 if _geothermal_mode else clampf(8.5 * v_scale, 5.2, 15.0)
			l.light_color = GEO_BOUNCE_COLOR if _geothermal_mode else _pool_bounce_color
			l.visible = true
			if _geothermal_mode and placed < _geo_vent_nodes.size():
				var vn: Node3D = _geo_vent_nodes[placed]
				vn.global_position = Vector3(wx, vent_y - 0.10, wz)
				vn.visible = true
			_visible_vent_cache.append({"vi": vi, "wx": wx, "wz": wz, "surf_y": surf_y, "scale": v_scale})
			placed += 1

		for i in range(placed, _pool_bounce_lights.size()):
			_pool_bounce_lights[i].visible = false
		var hide_geo_from: int = placed if _geothermal_mode else 0
		for i in range(hide_geo_from, _geo_vent_nodes.size()):
			_geo_vent_nodes[i].visible = false

	var count: int = _visible_vent_cache.size()
	if count == 0:
		if _geo_plume_mm != null and _geo_plume_mm.visible_instance_count != 0:
			_geo_plume_mm.visible_instance_count = 0
		if _geo_plume_inst != null and _geo_plume_inst.visible:
			_geo_plume_inst.visible = false
		return

	var plume_idx: int = 0
	if _geothermal_mode:
		for i in range(count):
			var item: Dictionary = _visible_vent_cache[i]
			var vi: int = int(item["vi"])
			var flicker: float = 0.86 + 0.14 * sin(_pool_light_time * 2.8 + float(vi) * 2.1) * cos(_pool_light_time * 1.3 + float(vi))
			_pool_bounce_lights[i].light_energy = 2.45 * flicker
			if _geo_plume_mm != null:
				plume_idx = _push_geothermal_plumes(plume_idx, float(item["wx"]), float(item["surf_y"]) + 0.48, float(item["wz"]), vi)
		if _geo_plume_mm != null:
			_geo_plume_mm.visible_instance_count = plume_idx
		if _geo_plume_inst != null:
			_geo_plume_inst.visible = plume_idx > 0
	else:
		for i in range(count):
			var vi: int = int(_visible_vent_cache[i]["vi"])
			var v_scale: float = float(_visible_vent_cache[i].get("scale", 1.0))
			var pulse: float = 0.93 + 0.07 * sin(_pool_light_time * 1.15 + float(vi) * 2.1)
			_pool_bounce_lights[i].light_energy = 0.45 * lerpf(0.85, 1.20, clampf((v_scale - 0.5) / 1.5, 0.0, 1.0)) * pulse
		if _geo_plume_mm != null and _geo_plume_mm.visible_instance_count != 0:
			_geo_plume_mm.visible_instance_count = 0
		if _geo_plume_inst != null and _geo_plume_inst.visible:
			_geo_plume_inst.visible = false


func _push_geothermal_plumes(start_idx: int, wx: float, surf_y: float, wz: float, vent_idx: int) -> int:
	var idx: int = start_idx
	# 1. Soft rising thermal steam wisps (10 per vent)
	for k in range(GEO_STEAM_PER_VENT):
		if idx >= MAX_GEO_PLUME_INSTANCES:
			return idx
		var seed_v: float = float(vent_idx * 47 + k * 19 + 3)
		var speed: float = 0.22 + 0.09 * fposmod(seed_v * 0.31, 1.0)
		var phase: float = fposmod(seed_v * 0.173, 1.0)
		var t: float = fposmod(_pool_light_time * speed + phase, 1.0)
		var ang: float = fposmod(seed_v * 2.39996, TAU) + t * 0.85
		var rad: float = 0.25 + 1.15 * fposmod(seed_v * 0.53, 1.0) + t * 0.72
		var px: float = wx + cos(ang) * rad
		var pz: float = wz + sin(ang) * rad
		var py: float = surf_y + 0.22 + t * 4.45
		var scl: float = lerpf(0.75, 2.35, t)
		var env_a: float = smoothstep(0.0, 0.16, t) * (1.0 - smoothstep(0.62, 1.0, t))
		var warm_c := Color(0.92, 0.46, 0.20, env_a * 0.24)
		var cool_c := Color(0.56, 0.52, 0.54, env_a * 0.14)
		var col: Color = warm_c.lerp(cool_c, smoothstep(0.08, 0.72, t))
		var xf := Transform3D(Basis.from_scale(Vector3(scl, scl, scl)), Vector3(px, py, pz))
		_geo_plume_mm.set_instance_transform(idx, xf)
		_geo_plume_mm.set_instance_color(idx, col)
		idx += 1

	# 2. Rising incandescent volcanic heat-embers (6 per vent)
	for k in range(GEO_EMBERS_PER_VENT):
		if idx >= MAX_GEO_PLUME_INSTANCES:
			return idx
		var seed_v: float = float(vent_idx * 83 + k * 29 + 11)
		var speed: float = 0.34 + 0.16 * fposmod(seed_v * 0.41, 1.0)
		var phase: float = fposmod(seed_v * 0.271, 1.0)
		var t: float = fposmod(_pool_light_time * speed + phase, 1.0)
		var ang: float = fposmod(seed_v * 2.39996 + 1.2, TAU) + sin(_pool_light_time * 1.9 + seed_v) * 0.45
		var rad: float = 0.18 + 1.05 * fposmod(seed_v * 0.67, 1.0) + t * 0.38
		var px: float = wx + cos(ang) * rad
		var pz: float = wz + sin(ang) * rad
		var py: float = surf_y + 0.18 + t * 3.55
		var scl: float = lerpf(0.18, 0.08, t)
		var env_a: float = smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.68, 1.0, t))
		var hot_c := Color(2.20, 0.92, 0.20, env_a * 0.95)
		var fade_c := Color(1.45, 0.32, 0.05, env_a * 0.80)
		var col: Color = hot_c.lerp(fade_c, t)
		var xf := Transform3D(Basis.from_scale(Vector3(scl, scl, scl)), Vector3(px, py, pz))
		_geo_plume_mm.set_instance_transform(idx, xf)
		_geo_plume_mm.set_instance_color(idx, col)
		idx += 1

	return idx
