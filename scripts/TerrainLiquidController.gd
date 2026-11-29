class_name TerrainLiquidController
extends Node3D

## World-locked 192x192 planetary terrain & finite-volume liquid renderer controller.
## Builds the 192x192 lattice (GRID_STEP = 2.0, 384u span) procedurally on _ready(),
## syncs RGBAF height/scorch/fog and RGF liquid ImageTextures from LLSimBridge,
## snaps the lattice to camera XZ, applies all 6 Solar System biome palettes,
## and toggles High 4K vs Ultra 4K (SDFGI Global Illumination).

const GRID_CELLS: int = 156
const GRID_STEP: float = 2.0
const GRID_SPAN: float = float(GRID_CELLS) * GRID_STEP # 312.0u (GRID_STEP=2.0 divides 108, 144, 192 evenly)
const NOISE_SIZE: int = 256

# 6 Authentic Solar System Biomes (0=LUNA, 1=MARS, 2=EUROPA, 3=TITAN, 4=TRITON, 5=MIRANDA)
# Zero sickly green/purple planetary casts.
const BIOME_PALETTES: Array[Dictionary] = [
	{
		"id": 0,
		"name": "LUNA",
		"ground_low": Vector3(0.052, 0.055, 0.060),
		"ground_high": Vector3(0.145, 0.146, 0.150),
		"crater_tint": Vector3(0.020, 0.022, 0.026),
		"vent_color": Vector3(0.38, 0.16, 0.62),
		"sky_top": Vector3(0.005, 0.007, 0.014),
		"sky_horizon": Vector3(0.016, 0.020, 0.034),
		"sun_color": Color(0.96, 0.96, 1.0, 1.0),
		"sun_energy": 2.05,
		"rim_color": Color(0.55, 0.62, 0.80, 1.0),
		"ambient_color": Color(0.12, 0.14, 0.20, 1.0),
	},
	{
		"id": 1,
		"name": "MARS",
		"ground_low": Vector3(0.082, 0.038, 0.026),
		"ground_high": Vector3(0.172, 0.088, 0.054),
		"crater_tint": Vector3(0.032, 0.016, 0.012),
		"vent_color": Vector3(0.42, 0.18, 0.60),
		"sky_top": Vector3(0.009, 0.006, 0.010),
		"sky_horizon": Vector3(0.032, 0.018, 0.018),
		"sun_color": Color(1.0, 0.92, 0.84, 1.0),
		"sun_energy": 2.15,
		"rim_color": Color(0.74, 0.56, 0.50, 1.0),
		"ambient_color": Color(0.18, 0.12, 0.10, 1.0),
	},
	{
		"id": 2,
		"name": "EUROPA",
		"ground_low": Vector3(0.052, 0.082, 0.122),
		"ground_high": Vector3(0.152, 0.194, 0.232),
		"crater_tint": Vector3(0.048, 0.032, 0.030),
		"vent_color": Vector3(0.36, 0.16, 0.64),
		"sky_top": Vector3(0.005, 0.009, 0.018),
		"sky_horizon": Vector3(0.016, 0.028, 0.048),
		"sun_color": Color(0.92, 0.96, 1.0, 1.0),
		"sun_energy": 1.95,
		"rim_color": Color(0.50, 0.68, 0.92, 1.0),
		"ambient_color": Color(0.11, 0.16, 0.24, 1.0),
	},
	{
		"id": 3,
		"name": "TITAN",
		"ground_low": Vector3(0.062, 0.046, 0.034),
		"ground_high": Vector3(0.138, 0.106, 0.074),
		"crater_tint": Vector3(0.022, 0.018, 0.014),
		"vent_color": Vector3(0.40, 0.16, 0.62),
		"sky_top": Vector3(0.008, 0.007, 0.010),
		"sky_horizon": Vector3(0.028, 0.022, 0.018),
		"sun_color": Color(1.0, 0.92, 0.80, 1.0),
		"sun_energy": 2.05,
		"rim_color": Color(0.70, 0.58, 0.48, 1.0),
		"ambient_color": Color(0.16, 0.13, 0.10, 1.0),
	},
	{
		"id": 4,
		"name": "TRITON",
		"ground_low": Vector3(0.042, 0.056, 0.092),
		"ground_high": Vector3(0.126, 0.148, 0.186),
		"crater_tint": Vector3(0.018, 0.024, 0.042),
		"vent_color": Vector3(0.36, 0.16, 0.64),
		"sky_top": Vector3(0.005, 0.008, 0.018),
		"sky_horizon": Vector3(0.016, 0.024, 0.046),
		"sun_color": Color(0.90, 0.94, 1.0, 1.0),
		"sun_energy": 1.95,
		"rim_color": Color(0.50, 0.62, 0.88, 1.0),
		"ambient_color": Color(0.11, 0.14, 0.22, 1.0),
	},
	{
		"id": 5,
		"name": "MIRANDA",
		"ground_low": Vector3(0.044, 0.052, 0.064),
		"ground_high": Vector3(0.134, 0.150, 0.166),
		"crater_tint": Vector3(0.016, 0.020, 0.026),
		"vent_color": Vector3(0.36, 0.16, 0.62),
		"sky_top": Vector3(0.005, 0.007, 0.014),
		"sky_horizon": Vector3(0.016, 0.022, 0.034),
		"sun_color": Color(0.94, 0.96, 1.0, 1.0),
		"sun_energy": 2.0,
		"rim_color": Color(0.54, 0.64, 0.82, 1.0),
		"ambient_color": Color(0.12, 0.14, 0.20, 1.0),
	},
]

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
var _patch_origin: Vector2 = Vector2.ZERO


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

	set_world_size(_world_size)
	set_biome(_biome_id)
	set_fog_enabled(_fog_enabled)
	set_graphics_quality(_ultra_sdfgi)
	snap_to_camera(Vector2.ZERO)


func bind_sim_bridge(sim_bridge: Node) -> void:
	_sim_bridge = sim_bridge
	if _sim_bridge != null:
		if _sim_bridge.has_method("get_world_size"):
			set_world_size(float(_sim_bridge.call("get_world_size")))
		sync_from_sim(_sim_bridge, true)


func sync_from_sim(sim_bridge: Node = null, force: bool = false) -> void:
	var bridge: Node = sim_bridge if sim_bridge != null else _sim_bridge
	if bridge == null:
		return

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
	var snapped := Vector2(
		floor(cam_world_xz.x / GRID_STEP) * GRID_STEP,
		floor(cam_world_xz.y / GRID_STEP) * GRID_STEP
	)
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
	_biome_id = clampi(biome_id, 0, BIOME_PALETTES.size() - 1)
	var pal: Dictionary = BIOME_PALETTES[_biome_id]

	if _terrain_mat != null:
		_terrain_mat.set_shader_parameter("u_biome_id", _biome_id)
		_terrain_mat.set_shader_parameter("u_ground_low", pal["ground_low"])
		_terrain_mat.set_shader_parameter("u_ground_high", pal["ground_high"])
		_terrain_mat.set_shader_parameter("u_crater_tint", pal["crater_tint"])
		_terrain_mat.set_shader_parameter("u_vent_color", pal["vent_color"])

	if sun_light != null:
		sun_light.light_color = pal["sun_color"]
		sun_light.light_energy = float(pal["sun_energy"]) * 0.14
	if rim_light != null:
		rim_light.light_color = pal["rim_color"]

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
	_update_sky_params(BIOME_PALETTES[_biome_id])


func set_graphics_quality(ultra_sdfgi: bool) -> void:
	_ultra_sdfgi = ultra_sdfgi
	if world_environment == null or world_environment.environment == null:
		return
	var env: Environment = world_environment.environment
	env.sdfgi_enabled = ultra_sdfgi
	if ultra_sdfgi:
		# Ultra 4K (SDFGI Global Illumination + SSAO + Volumetric Fog)
		env.ssao_enabled = true
		env.ssao_intensity = 1.85
		env.glow_intensity = 0.72
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.010
	else:
		# High 4K (smooth native framerate: ACES Filmic, HDR Glow/Bloom, real Spot/Omni lights, PSSM shadows)
		env.ssao_enabled = false
		env.ssao_intensity = 1.35
		env.glow_intensity = 0.65
		env.volumetric_fog_enabled = false
		env.volumetric_fog_density = 0.006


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

	var liq_img := Image.create(128, 128, false, Image.FORMAT_RGF)
	liq_img.fill(Color(0.0, 0.0, 0.0, 0.0))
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
