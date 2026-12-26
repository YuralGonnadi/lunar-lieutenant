class_name VfxManager
extends Node3D

## Manages all dynamic 3D tactical VFX with toroidal wrapDelta2D safety:
## - 3D armored power tether conduits (tether_conduit.gdshader) with flowing energy pulses
## - BurningTether reverse-to-hub & dual-front cascading fry VFX + electric spark arcs
## - FlareZone 20u raining ash ribbons + ground-resting glowing embers (flare_ember.gdshader)
## - Selection ring, dual aiming ring, aiming arc preview & underground X-ray Tsar inverse arc
## - Projectile trails, unspooling tethers, Balloon plumb beams, laser beams & explosion shockwaves

const TETHER_SHADER_PATH := "res://shaders/tether_conduit.gdshader"
const CONDUIT_TUBE_MESH_PATH := "res://assets/meshes/conduit_tube.tres"
const CONDUIT_CLAMP_MESH_PATH := "res://assets/meshes/conduit_clamp.tres"
const CONDUIT_TUBE_EMISSIVE_SH := "res://shaders/conduit_tube_emissive.gdshader"
const CONDUIT_TUBE_ARMOR_SH := "res://shaders/conduit_tube_armor.gdshader"
const CONDUIT_CLAMP_EMISSIVE_SH := "res://shaders/conduit_clamp_emissive.gdshader"
const FLARE_SHADER_PATH := "res://shaders/flare_ember.gdshader"
const SPIKE_STARBURST_SHADER_PATH := "res://shaders/spike_starburst.gdshader"
const UNIT_SPHERE_PATH := "res://assets/meshes/unit_sphere.tres"
const WEATHER_ADD_COUNT: int = 64
const WEATHER_ALPHA_COUNT: int = 48

var _tether_shader: Shader = null
var _flare_shader: Shader = null
var _spike_starburst_shader: Shader = null
var _sphere_mesh: Mesh = null
var _spike_quad_mesh: QuadMesh = null
var _spike_burst_root: Node3D = null
var _spike_bursts: Array[Dictionary] = []
var _repair_swarm_root: Node3D = null
var _repair_swarms: Array[Dictionary] = []
var _repair_bot_mesh: Mesh = null

# 4K Cataclysmic Weather VFX (2 single-draw-call billboard MultiMeshes + ImmediateMesh + 1 shadowless light)
var _weather_add_mm_inst: MultiMeshInstance3D = null
var _weather_add_mm: MultiMesh = null
var _weather_alpha_mm_inst: MultiMeshInstance3D = null
var _weather_alpha_mm: MultiMesh = null
var _weather_im_inst: MeshInstance3D = null
var _weather_im: ImmediateMesh = null
var _weather_light: OmniLight3D = null
var _weather_seeds: Array[Vector4] = []
var _weather_fade: float = 0.0
var _weather_burst_age: float = 99.0
var _weather_last_kind: String = ""
var _weather_strike_pts: Array[Vector3] = []
var _weather_lines_started: bool = false
var _last_world_size: float = 144.0

# Instanced prototype energy pipes (ConduitTube + ConduitClamp MultiMeshInstance3D — 1:1 with Renderer3D.cpp)
var _tube_mm_inst: MultiMeshInstance3D = null
var _tube_mm: MultiMesh = null
var _clamp_mm_inst: MultiMeshInstance3D = null
var _clamp_mm: MultiMesh = null
var _tube_count: int = 0
var _clamp_count: int = 0

# Dynamic ImmediateMesh layers
var _line_mesh_inst: MeshInstance3D = null
var _line_mesh: ImmediateMesh = null
var _line_mat: StandardMaterial3D = null

var _xray_mesh_inst: MeshInstance3D = null
var _xray_mesh: ImmediateMesh = null
var _xray_mat: StandardMaterial3D = null

var _ash_mesh_inst: MeshInstance3D = null
var _ash_mesh: ImmediateMesh = null
var _ash_mat: ShaderMaterial = null

var _ember_mesh_inst: MeshInstance3D = null
var _ember_mesh: ImmediateMesh = null
var _ember_mat: ShaderMaterial = null

# Pools for explosions and dynamic lights
var _explosion_root: Node3D = null
var _explosion_pool: Array[MeshInstance3D] = []
var _explosion_shader: Shader = null
var _explosion_used: int = 0

var _light_root: Node3D = null
var _light_pool: Array[OmniLight3D] = []
var _light_used: int = 0

var _time_sec: float = 0.0
var _line_started: bool = false
var _xray_started: bool = false
var _ash_started: bool = false
var _ember_started: bool = false
var _geothermal_vents: bool = false
var _conduit_cache: Dictionary = {}
var _conduit_cache_bridge_sig: String = ""
var _conduit_cache_geo: bool = false
var _conduit_cache_world_size: float = -1.0

# Frame-level snapshot & MultiMesh dirty-tracking caches
var _vfx_cached_state_ver: int = -2
var _vfx_cached_geo: bool = false
var _vfx_entity_by_id: Dictionary = {}
var _vfx_trunk_ids: Dictionary = {}
var _vfx_bridges: Array = []
var _vfx_has_balloons: bool = false
var _vfx_has_building_shields: bool = false
var _shield_effect_radius_cached: float = -1.0
var _vfx_player_prim: Array[Color] = []
var _vfx_player_emis: Array[Color] = []
var _vfx_player_flow: Array[Color] = []
var _vfx_player_team: Array[int] = []

var _static_tube_count: int = 0
var _static_clamp_count: int = 0
var _vfx_dynamic_conduits: Array[Dictionary] = []
var _vfx_has_blocking_conduit: bool = false
var _last_dyn_pipe_step: int = -1
var _tmp_conduit_pts: PackedVector3Array = PackedVector3Array()
var _last_static_conduit_ver: int = -2
var _last_static_conduit_viewer: int = -1
var _last_static_conduit_fog: int = -1
var _last_static_conduit_cam: Vector2 = Vector2(-9999.0, -9999.0)
var _last_static_conduit_block_sig: String = ""

var _line_has_geo: bool = false
var _xray_has_geo: bool = false
var _flare_has_geo: bool = false
var _last_line_static_key: String = ""

var _vent_light_cache: Array[Dictionary] = []
var _last_vent_viewer: int = -1
var _last_vent_fog: int = -1
var _last_vent_geo: bool = false
var _last_vent_cam: Vector2 = Vector2(-9999.0, -9999.0)
var _last_vent_count: int = -1


func _ready() -> void:
	if ResourceLoader.exists(TETHER_SHADER_PATH):
		_tether_shader = load(TETHER_SHADER_PATH) as Shader
	if ResourceLoader.exists(FLARE_SHADER_PATH):
		_flare_shader = load(FLARE_SHADER_PATH) as Shader
	if ResourceLoader.exists(SPIKE_STARBURST_SHADER_PATH):
		_spike_starburst_shader = load(SPIKE_STARBURST_SHADER_PATH) as Shader
	if ResourceLoader.exists(UNIT_SPHERE_PATH):
		_sphere_mesh = load(UNIT_SPHERE_PATH) as Mesh
	if _sphere_mesh == null:
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		_sphere_mesh = sm
	_spike_quad_mesh = QuadMesh.new()
	_spike_quad_mesh.size = Vector2(1.0, 1.0)

	_init_prototype_pipe_multimeshes()
	_init_weather_vfx()

	_explosion_root = Node3D.new()
	_explosion_root.name = "Explosions"
	add_child(_explosion_root)

	_explosion_shader = Shader.new()
	_explosion_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;
uniform vec4 u_color = vec4(1.0, 0.55, 0.16, 0.72);
void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float soft_core = pow(ndv, 2.35);
	float hot_pin = pow(ndv, 6.0) * 0.85;
	ALBEDO = u_color.rgb * (soft_core * 1.15 + hot_pin);
	ALPHA = clamp((soft_core + hot_pin * 0.5) * u_color.a, 0.0, 1.0);
}
"""

	_spike_burst_root = Node3D.new()
	_spike_burst_root.name = "SpikeBursts"
	add_child(_spike_burst_root)

	_repair_swarm_root = Node3D.new()
	_repair_swarm_root.name = "RepairSwarms"
	add_child(_repair_swarm_root)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.11, 0.065, 0.14)
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.vertex_color_use_as_albedo = true
	bmat.cull_mode = BaseMaterial3D.CULL_BACK
	bm.material = bmat
	_repair_bot_mesh = bm

	_light_root = Node3D.new()
	_light_root.name = "DynamicLights"
	add_child(_light_root)

	# Standard depth-tested emissive line/ribbon layer (rings, trails, arcs, beams, plumb lines)
	_line_mesh = ImmediateMesh.new()
	_line_mat = StandardMaterial3D.new()
	_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_line_mat.vertex_color_use_as_albedo = true
	_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_line_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_line_mat.no_depth_test = false
	_line_mesh_inst = MeshInstance3D.new()
	_line_mesh_inst.name = "LineLayer"
	_line_mesh_inst.mesh = _line_mesh
	_line_mesh_inst.material_override = _line_mat
	_line_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_line_mesh_inst)

	# Depth-less X-ray layer (Tsar underground inverse arc preview + subterranean Tsar missile trail)
	_xray_mesh = ImmediateMesh.new()
	_xray_mat = StandardMaterial3D.new()
	_xray_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_xray_mat.vertex_color_use_as_albedo = true
	_xray_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_xray_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_xray_mat.no_depth_test = true
	_xray_mat.render_priority = 6
	_xray_mesh_inst = MeshInstance3D.new()
	_xray_mesh_inst.name = "XRayLayer"
	_xray_mesh_inst.mesh = _xray_mesh
	_xray_mesh_inst.material_override = _xray_mat
	_xray_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_xray_mesh_inst)

	# FlareZone falling ash ribbons (mode 0)
	_ash_mesh = ImmediateMesh.new()
	_ash_mesh_inst = MeshInstance3D.new()
	_ash_mesh_inst.name = "FlareAshLayer"
	_ash_mesh_inst.mesh = _ash_mesh
	_ash_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _flare_shader != null:
		_ash_mat = ShaderMaterial.new()
		_ash_mat.shader = _flare_shader
		_ash_mat.set_shader_parameter("u_mode", 0)
		_ash_mat.set_shader_parameter("u_glow_intensity", 2.6)
		_ash_mesh_inst.material_override = _ash_mat
	else:
		_ash_mesh_inst.material_override = _line_mat
	add_child(_ash_mesh_inst)

	# FlareZone ground-resting smoldering embers (mode 1)
	_ember_mesh = ImmediateMesh.new()
	_ember_mesh_inst = MeshInstance3D.new()
	_ember_mesh_inst.name = "FlareEmberLayer"
	_ember_mesh_inst.mesh = _ember_mesh
	_ember_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _flare_shader != null:
		_ember_mat = ShaderMaterial.new()
		_ember_mat.shader = _flare_shader
		_ember_mat.set_shader_parameter("u_mode", 1)
		_ember_mat.set_shader_parameter("u_glow_intensity", 2.9)
		_ember_mesh_inst.material_override = _ember_mat
	else:
		_ember_mesh_inst.material_override = _line_mat
	add_child(_ember_mesh_inst)


func _init_prototype_pipe_multimeshes() -> void:
	var tube_base: ArrayMesh = load(CONDUIT_TUBE_MESH_PATH) as ArrayMesh if ResourceLoader.exists(CONDUIT_TUBE_MESH_PATH) else null
	var clamp_base: ArrayMesh = load(CONDUIT_CLAMP_MESH_PATH) as ArrayMesh if ResourceLoader.exists(CONDUIT_CLAMP_MESH_PATH) else null

	if tube_base != null:
		var tube_mesh := tube_base.duplicate() as ArrayMesh
		var armor_sh: Shader = load(CONDUIT_TUBE_ARMOR_SH) as Shader if ResourceLoader.exists(CONDUIT_TUBE_ARMOR_SH) else null
		var emis_sh: Shader = load(CONDUIT_TUBE_EMISSIVE_SH) as Shader if ResourceLoader.exists(CONDUIT_TUBE_EMISSIVE_SH) else null
		if armor_sh != null and tube_mesh.get_surface_count() >= 2:
			var m0 := ShaderMaterial.new()
			m0.shader = armor_sh
			m0.set_shader_parameter("u_sheath_albedo", Vector3(0.07, 0.09, 0.13))
			m0.set_shader_parameter("u_metallic", 0.72)
			m0.set_shader_parameter("u_roughness", 0.36)
			tube_mesh.surface_set_material(0, m0)

			var m1 := ShaderMaterial.new()
			m1.shader = armor_sh
			m1.set_shader_parameter("u_sheath_albedo", Vector3(0.38, 0.42, 0.48))
			m1.set_shader_parameter("u_metallic", 0.82)
			m1.set_shader_parameter("u_roughness", 0.28)
			tube_mesh.surface_set_material(1, m1)
		if emis_sh != null and tube_mesh.get_surface_count() >= 3:
			var m2 := ShaderMaterial.new()
			m2.shader = emis_sh
			tube_mesh.surface_set_material(2, m2)

		_tube_mm = MultiMesh.new()
		_tube_mm.transform_format = MultiMesh.TRANSFORM_3D
		_tube_mm.use_colors = true
		_tube_mm.use_custom_data = true
		_tube_mm.mesh = tube_mesh
		_tube_mm.instance_count = 6144
		_tube_mm.visible_instance_count = 0

		_tube_mm_inst = MultiMeshInstance3D.new()
		_tube_mm_inst.name = "ConduitTubesMM"
		_tube_mm_inst.multimesh = _tube_mm
		_tube_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tube_mm_inst.custom_aabb = AABB(Vector3(-400.0, -32.0, -400.0), Vector3(800.0, 96.0, 800.0))
		add_child(_tube_mm_inst)

	if clamp_base != null:
		var clamp_mesh := clamp_base.duplicate() as ArrayMesh
		var c_emis_sh: Shader = load(CONDUIT_CLAMP_EMISSIVE_SH) as Shader if ResourceLoader.exists(CONDUIT_CLAMP_EMISSIVE_SH) else null
		if c_emis_sh != null and clamp_mesh.get_surface_count() >= 3:
			var cm2 := ShaderMaterial.new()
			cm2.shader = c_emis_sh
			clamp_mesh.surface_set_material(2, cm2)

		_clamp_mm = MultiMesh.new()
		_clamp_mm.transform_format = MultiMesh.TRANSFORM_3D
		_clamp_mm.use_colors = true
		_clamp_mm.use_custom_data = true
		_clamp_mm.mesh = clamp_mesh
		_clamp_mm.instance_count = 512
		_clamp_mm.visible_instance_count = 0

		_clamp_mm_inst = MultiMeshInstance3D.new()
		_clamp_mm_inst.name = "ConduitClampsMM"
		_clamp_mm_inst.multimesh = _clamp_mm
		_clamp_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_clamp_mm_inst.custom_aabb = AABB(Vector3(-400.0, -32.0, -400.0), Vector3(800.0, 96.0, 800.0))
		add_child(_clamp_mm_inst)


func _push_tube_segment(xf: Transform3D, flow_col: Color, flow_boost: float, d0: float, d1: float, flow_speed: float, flags_mode: float) -> void:
	if _tube_mm == null:
		return
	if _tube_count >= _tube_mm.instance_count:
		return
	_tube_mm.set_instance_transform(_tube_count, xf)
	_tube_mm.set_instance_color(_tube_count, Color(flow_col.r, flow_col.g, flow_col.b, flow_boost))
	_tube_mm.set_instance_custom_data(_tube_count, Color(d0, d1, flow_speed, flags_mode))
	_tube_count += 1


func _push_clamp_instance(xf: Transform3D, flow_col: Color, flow_boost: float, dist_along: float, flow_speed: float, emped_f: float) -> void:
	if _clamp_mm == null:
		return
	if _clamp_count >= _clamp_mm.instance_count:
		return
	_clamp_mm.set_instance_transform(_clamp_count, xf)
	_clamp_mm.set_instance_color(_clamp_count, Color(flow_col.r, flow_col.g, flow_col.b, flow_boost))
	_clamp_mm.set_instance_custom_data(_clamp_count, Color(dist_along, flow_speed, emped_f, 0.0))
	_clamp_count += 1


func _rebuild_vfx_snapshot_caches(sim: Node, players: Array, entities: Array, world_size: float, terrain_dirty: bool) -> void:
	_vfx_entity_by_id.clear()
	_vfx_trunk_ids.clear()
	_vfx_has_balloons = false
	_vfx_has_building_shields = false

	_vfx_player_prim.resize(players.size())
	_vfx_player_emis.resize(players.size())
	_vfx_player_flow.resize(players.size())
	_vfx_player_team.resize(players.size())
	for pi in range(players.size()):
		var p: Dictionary = players[pi]
		var cid: int = int(p.get("color_id", pi))
		var prim: Color = p.get("primary_color", GameSession.get_livery_primary(cid))
		var emis: Color = p.get("emissive_color", GameSession.get_livery_emissive(cid))
		_vfx_player_prim[pi] = prim
		_vfx_player_emis[pi] = emis
		_vfx_player_flow[pi] = Color.from_hsv(emis.h, clampf(maxf(emis.s, 0.80) * 1.20, 0.0, 1.0), clampf(emis.v * 0.72, 0.25, 0.65), 1.0)
		_vfx_player_team[pi] = int(p.get("team", pi))

	for e in entities:
		var eid: int = int(e.get("id", -1))
		_vfx_entity_by_id[eid] = e
		if bool(e.get("alive", false)):
			var et: int = int(e.get("type", 0))
			if et == 11:
				_vfx_has_balloons = true
			elif et == 16 and float(e.get("build_anim", 1.0)) < 0.98:
				_vfx_has_building_shields = true

	for e in entities:
		if not e.get("alive", false):
			continue
		if int(e.get("type", 0)) != 15: # Collector
			continue
		if int(e.get("emp_turns", 0)) > 0 or int(e.get("virus_turns", 0)) > 0:
			continue
		var cur_id: int = int(e.get("id", -1))
		for _hop in range(32):
			if cur_id < 0:
				break
			_vfx_trunk_ids[cur_id] = true
			var node_e: Dictionary = _vfx_entity_by_id.get(cur_id, {})
			cur_id = int(node_e.get("parent_id", -1)) if not node_e.is_empty() else -1

	_vfx_bridges = _collect_bridges(sim, entities)
	var bridge_sig_parts := PackedStringArray()
	for br in _vfx_bridges:
		bridge_sig_parts.append(str(int(br.get("id", -1))))
	var bridge_sig: String = ",".join(bridge_sig_parts)
	if terrain_dirty or _conduit_cache_geo != _geothermal_vents or absf(_conduit_cache_world_size - world_size) > 0.01 or bridge_sig != _conduit_cache_bridge_sig:
		_conduit_cache.clear()
		_conduit_cache_geo = _geothermal_vents
		_conduit_cache_world_size = world_size
		_conduit_cache_bridge_sig = bridge_sig


func update_vfx(
	delta: float,
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool,
	players: Array,
	entities: Array,
	projectiles: Array,
	flare_zones: Array,
	burning_tethers: Array,
	explosions: Array,
	beams: Array,
	aim_state: Dictionary,
	preview_arc_pts: Array,
	vents: Array = []
) -> void:
	_time_sec += delta
	_last_world_size = world_size
	_geothermal_vents = bool(aim_state.get("geothermal_vents", GameSession.geothermal_vents))
	var terrain_dirty: bool = bool(aim_state.get("terrain_dirty", false))
	var state_ver: int = int(aim_state.get("state_version", -1))
	_explosion_used = 0
	_light_used = 0

	var snapshot_changed: bool = (state_ver < 0) or (state_ver != _vfx_cached_state_ver) or terrain_dirty or (_vfx_cached_geo != _geothermal_vents)
	if snapshot_changed:
		_vfx_cached_state_ver = state_ver
		_vfx_cached_geo = _geothermal_vents
		_rebuild_vfx_snapshot_caches(sim, players, entities, world_size, terrain_dirty)

	var entity_by_id: Dictionary = _vfx_entity_by_id
	var trunk_ids: Dictionary = _vfx_trunk_ids
	var bridges: Array = _vfx_bridges

	# 1. Original Prototype 3D Energy Pipes (ConduitTube + ConduitClamp MultiMesh)
	var launch_mode: bool = bool(aim_state.get("launch_mode", false))
	var has_crossing: bool = bool(aim_state.get("has_crossing", false))
	var block_eid: int = int(aim_state.get("block_entity_id", -1))
	var fog_i: int = 1 if fog_enabled else 0
	var block_sig: String = "%d|%d|%d" % [1 if launch_mode else 0, 1 if has_crossing else 0, block_eid]
	var static_conduits_dirty: bool = snapshot_changed \
		or viewer_id != _last_static_conduit_viewer \
		or fog_i != _last_static_conduit_fog \
		or cam_focus_xz.distance_squared_to(_last_static_conduit_cam) > 1e-4 \
		or block_sig != _last_static_conduit_block_sig

	if static_conduits_dirty:
		_last_static_conduit_ver = state_ver
		_last_static_conduit_viewer = viewer_id
		_last_static_conduit_fog = fog_i
		_last_static_conduit_cam = cam_focus_xz
		_last_static_conduit_block_sig = block_sig
		_tube_count = 0
		_clamp_count = 0
		_render_tether_conduits_static(sim, cam_focus_xz, world_size, viewer_id, viewer_team, fog_enabled, players, entities, entity_by_id, trunk_ids, aim_state, bridges)
		_static_tube_count = _tube_count
		_static_clamp_count = _clamp_count

	var has_dynamic_pipes: bool = (not _vfx_dynamic_conduits.is_empty()) or (not burning_tethers.is_empty())
	var dyn_step: int = int(floor(_time_sec * 20.0))
	var need_dyn_pipes: bool = static_conduits_dirty \
		or (not burning_tethers.is_empty()) \
		or _vfx_has_blocking_conduit \
		or (has_dynamic_pipes and dyn_step != _last_dyn_pipe_step)
	if need_dyn_pipes:
		_last_dyn_pipe_step = dyn_step
		_tube_count = _static_tube_count
		_clamp_count = _static_clamp_count
		if not _vfx_dynamic_conduits.is_empty():
			_render_tether_conduits_dynamic(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, aim_state)
		if not burning_tethers.is_empty():
			_render_burning_tethers(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, burning_tethers, bridges)
		if _tube_mm != null:
			_tube_mm.visible_instance_count = _tube_count
		if _clamp_mm != null:
			_clamp_mm.visible_instance_count = _clamp_count

	# 3. Line/Ribbon VFX pass (skip clearing & rebuilding when only static selection/aim rings exist and nothing changed!)
	var line_static_only: bool = projectiles.is_empty() and beams.is_empty() and burning_tethers.is_empty() and _spike_bursts.is_empty() and _repair_swarms.is_empty() and not _vfx_has_balloons and not _vfx_has_building_shields and not (launch_mode and has_crossing)
	var line_key: String = ""
	if line_static_only:
		var l_id: int = int(aim_state.get("selected_launcher_id", -1))
		var chg: bool = bool(aim_state.get("charging", false))
		var ablk: bool = bool(aim_state.get("aim_blocked", false))
		var ang_i: int = int(round(float(aim_state.get("angle_rad", 0.0)) * 2000.0))
		var pwr_i: int = int(round(float(aim_state.get("power01", 0.5)) * 1000.0)) if chg else 0
		line_key = "%d|%d|%d|%d|%d|%d|%d|%d|%.3f|%.3f" % [
			state_ver, l_id, 1 if launch_mode else 0, 1 if chg else 0, 1 if ablk else 0,
			ang_i, pwr_i, 1 if terrain_dirty else 0, cam_focus_xz.x, cam_focus_xz.y
		]

	if not line_static_only or terrain_dirty or line_key != _last_line_static_key:
		_last_line_static_key = line_key if line_static_only else ""
		if _line_has_geo:
			_line_mesh.clear_surfaces()
		_line_started = false
		_draw_aim_and_selection(sim, cam_focus_xz, world_size, players, entity_by_id, aim_state, preview_arc_pts)
		if not projectiles.is_empty():
			_draw_projectile_vfx(sim, cam_focus_xz, world_size, viewer_id, viewer_team, fog_enabled, players, entity_by_id, projectiles)
		if _vfx_has_balloons:
			_draw_balloon_plumbs(sim, cam_focus_xz, world_size, viewer_id, viewer_team, fog_enabled, players, entities)
		if _vfx_has_building_shields:
			_draw_building_shield_rings(sim, cam_focus_xz, world_size, viewer_id, viewer_team, fog_enabled, players, entities)
		if not beams.is_empty():
			_draw_beams(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, beams)
		if not burning_tethers.is_empty():
			_draw_burning_tether_sparks(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, burning_tethers)
		if not _spike_bursts.is_empty():
			_update_spike_bursts(delta, world_size)
		if not _repair_swarms.is_empty():
			_update_repair_swarms(delta, world_size)
		if _line_started:
			_line_mesh.surface_end()
			_line_started = false
			_line_has_geo = true
		else:
			_line_has_geo = false
	elif not _spike_bursts.is_empty() or not _repair_swarms.is_empty():
		if not _spike_bursts.is_empty():
			_update_spike_bursts(delta, world_size)
		if not _repair_swarms.is_empty():
			_update_repair_swarms(delta, world_size)

	# 4. Depth-less X-Ray pass (active subterranean Tsar projectile)
	if not projectiles.is_empty() or _xray_has_geo:
		if _xray_has_geo:
			_xray_mesh.clear_surfaces()
		_xray_started = false
		if not projectiles.is_empty():
			_draw_tsar_xray(sim, cam_focus_xz, world_size, viewer_id, viewer_team, players, projectiles, aim_state, preview_arc_pts)
		if _xray_started:
			_xray_mesh.surface_end()
			_xray_started = false
			_xray_has_geo = true
		else:
			_xray_has_geo = false

	# 5. FlareZone 20u raining ash ribbons + ground-resting glowing embers + amber light
	if not flare_zones.is_empty() or _flare_has_geo:
		if _flare_has_geo:
			_ash_mesh.clear_surfaces()
			_ember_mesh.clear_surfaces()
		if not flare_zones.is_empty():
			_render_flare_zones(sim, cam_focus_xz, world_size, flare_zones)
			_flare_has_geo = true
		else:
			_flare_has_geo = false

	# 6. Exposed Energy Pool / Geothermal Vent bioluminescent lights (feeds SSIL/SSR)
	_render_vent_lights(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, vents, terrain_dirty)

	# 7. Explosion shockwaves & dynamic flash lights
	if not explosions.is_empty():
		_render_explosions(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, explosions)

	# Hide unused pooled nodes
	for i in range(_explosion_used, _explosion_pool.size()):
		if _explosion_pool[i].visible:
			_explosion_pool[i].visible = false
	for i in range(_light_used, _light_pool.size()):
		if _light_pool[i].visible:
			_light_pool[i].visible = false


func _get_player_colors(players: Array, owner_id: int) -> Array[Color]:
	if owner_id >= 0 and owner_id < players.size():
		var p: Dictionary = players[owner_id]
		var prim: Color = p.get("primary_color", GameSession.get_livery_primary(int(p.get("color_id", owner_id))))
		var emis: Color = p.get("emissive_color", GameSession.get_livery_emissive(int(p.get("color_id", owner_id))))
		return [prim, emis]
	return [GameSession.get_livery_primary(owner_id), GameSession.get_livery_emissive(owner_id)]


func _is_player_allied(players: Array, owner_id: int, viewer_team: int) -> bool:
	if owner_id >= 0 and owner_id < players.size():
		return int(players[owner_id].get("team", owner_id)) == viewer_team
	return false


func _acquire_explosion_mesh() -> MeshInstance3D:
	if _explosion_used < _explosion_pool.size():
		var mi := _explosion_pool[_explosion_used]
		_explosion_used += 1
		mi.visible = true
		return mi
	var mi := MeshInstance3D.new()
	mi.mesh = _sphere_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _explosion_shader != null:
		var smat := ShaderMaterial.new()
		smat.shader = _explosion_shader
		mi.material_override = smat
	else:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_BACK
		mi.material_override = mat
	_explosion_root.add_child(mi)
	_explosion_pool.append(mi)
	_explosion_used += 1
	return mi


func _acquire_light() -> OmniLight3D:
	if _light_used < _light_pool.size():
		var l := _light_pool[_light_used]
		_light_used += 1
		l.visible = true
		return l
	var l := OmniLight3D.new()
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = 42.0
	l.distance_fade_length = 16.0
	l.light_volumetric_fog_energy = 0.75
	_light_root.add_child(l)
	_light_pool.append(l)
	_light_used += 1
	return l


func _is_geothermal_vents() -> bool:
	return _geothermal_vents


func _render_vent_lights(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	fog_enabled: bool,
	vents: Array,
	terrain_dirty: bool = false
) -> void:
	if vents.is_empty():
		return
	var is_geo: bool = _is_geothermal_vents()
	var fog_i: int = 1 if fog_enabled else 0
	var need_rebuild: bool = terrain_dirty \
		or viewer_id != _last_vent_viewer \
		or fog_i != _last_vent_fog \
		or is_geo != _last_vent_geo \
		or vents.size() != _last_vent_count \
		or cam_focus_xz.distance_squared_to(_last_vent_cam) > 1e-4

	if need_rebuild:
		_last_vent_viewer = viewer_id
		_last_vent_fog = fog_i
		_last_vent_geo = is_geo
		_last_vent_count = vents.size()
		_last_vent_cam = cam_focus_xz
		_vent_light_cache.clear()
		var placed: int = 0
		for vi in range(vents.size()):
			if placed >= 8:
				break
			var v: Dictionary = vents[vi]
			var vp: Vector2 = v.get("pos", Vector2.ZERO)
			var vx: float = vp.x
			var vz: float = vp.y
			if fog_enabled and sim.get_visibility_at(viewer_id, vx, vz) < 0.35:
				continue
			var rel: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(vx, vz), world_size)
			if absf(rel.x) > 54.0 or absf(rel.y) > 54.0:
				continue
			var surf_y: float = sim.get_liquid_surface(vx, vz)
			var v_rad: float = float(v.get("radius", 3.0))
			_vent_light_cache.append({
				"vi": vi,
				"pos": Vector3(cam_focus_xz.x + rel.x, surf_y + 1.35, cam_focus_xz.y + rel.y),
				"range": 9.5 if is_geo else clampf(9.5 * (v_rad / 3.0), 5.5, 16.0),
			})
			placed += 1

	var light_col := Color(1.0, 0.44, 0.14) if is_geo else Color(0.62, 0.24, 1.0)
	var base_e: float = 2.4 if is_geo else 2.1
	for item in _vent_light_cache:
		var vi: int = int(item["vi"])
		var pulse: float = 0.84 + 0.16 * sin(_time_sec * 1.9 + float(vi) * 1.7)
		var l := _acquire_light()
		l.global_position = item["pos"]
		l.light_color = light_col
		l.light_energy = base_e * pulse
		l.omni_range = float(item.get("range", 9.5))
		l.omni_attenuation = 1.35


func _collect_bridges(sim: Node, entities: Array) -> Array:
	var out: Array = []
	var is_geo: bool = _is_geothermal_vents()
	for e in entities:
		if not e.get("alive", false) or int(e.get("type", 0)) != 3:
			continue
		var eid: int = int(e.get("id", -1))
		var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
		var base_y: float = float(e.get("y", 0.0))
		var floating: bool = sim.get_water_depth(pos_xz.x, pos_xz.y) > 0.08 or (not is_geo and sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.08)
		var bob: float = sin(_time_sec * 1.85 + float(eid) * 1.1) * 0.042 if floating else 0.0
		var surface_y: float = (sim.get_liquid_surface(pos_xz.x, pos_xz.y) if floating else base_y) + bob
		var static_surface_y: float = sim.get_liquid_surface(pos_xz.x, pos_xz.y) if floating else base_y
		out.append({"id": eid, "pos_xz": pos_xz, "deck_y": surface_y + 0.30, "static_deck_y": static_surface_y + 0.30})
	return out


func _entity_bob_info(sim: Node, ent: Dictionary) -> Dictionary:
	var ut: int = int(ent.get("type", 0))
	var eid: int = int(ent.get("id", -1))
	var pos_xz: Vector2 = ent.get("pos_xz", Vector2.ZERO)
	var is_geo: bool = _is_geothermal_vents()
	if ut == 15: # Collector: floats on Energy Pool, or stays firmly anchored on rock in Geothermal Vents mode
		if not is_geo and (int(ent.get("linked_vent_idx", -1)) >= 0 or sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.10):
			return {
				"floating": true,
				"bob_y": sin(_time_sec * 2.2 + float(eid) * 1.3) * 0.065,
				"rot_x": sin(_time_sec * 1.5 + float(eid)) * 0.035,
				"rot_z": cos(_time_sec * 1.3 + float(eid) * 0.7) * 0.035,
				"port_rad": 0.90,
			}
	elif ut == 3: # Bridge floating on blue water (or Energy Pool when not in Geothermal mode)
		if sim.get_water_depth(pos_xz.x, pos_xz.y) > 0.08 or (not is_geo and sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.08):
			return {
				"floating": true,
				"bob_y": sin(_time_sec * 1.85 + float(eid) * 1.1) * 0.042,
				"rot_x": sin(_time_sec * 1.25 + float(eid)) * 0.02,
				"rot_z": cos(_time_sec * 1.10 + float(eid) * 0.9) * 0.02,
				"port_rad": 1.10,
			}
	return {"floating": false, "bob_y": 0.0, "rot_x": 0.0, "rot_z": 0.0, "port_rad": 0.0}


func _port_bob_offset(bob: Dictionary, dir_from_center_xz: Vector2) -> float:
	if not bool(bob.get("floating", false)):
		return 0.0
	var r: float = float(bob.get("port_rad", 0.0))
	var ox: float = dir_from_center_xz.x * r
	var oz: float = dir_from_center_xz.y * r
	var rx: float = float(bob.get("rot_x", 0.0))
	var rz: float = float(bob.get("rot_z", 0.0))
	# Small-angle Y displacement from Collector/Bridge pitch (rot_x) & roll (rot_z) at pipe dock port
	return float(bob.get("bob_y", 0.0)) + oz * rx - ox * rz


func _liquid_buoyancy_at(sim: Node, wx: float, wz: float) -> Vector2:
	# Returns Vector2(float_mask [0..1], buoyant_y_offset); in Geothermal mode only blue water floats pipes
	var liq_d: float = sim.get_water_depth(wx, wz) if _is_geothermal_vents() else maxf(sim.get_pool_depth(wx, wz), sim.get_water_depth(wx, wz))
	var float_mask: float = smoothstep(0.04, 0.24, liq_d)
	if float_mask <= 0.001:
		return Vector2.ZERO
	var wave1: float = sin(_time_sec * 2.1 + wx * 0.65 + wz * 0.45) * 0.048
	var wave2: float = cos(_time_sec * 1.55 - wx * 0.38 + wz * 0.72) * 0.024
	var buoy_y: float = (0.03 + wave1 + wave2) * float_mask
	return Vector2(float_mask, buoy_y)


func _tether_surface_y(sim: Node, wx: float, wz: float, bridges: Array, world_size: float, base_offset: float) -> float:
	# Sample center + small cross-slope halo so tubes never clip into side-hills or 2u terrain grid chords
	var h0: float = sim.get_liquid_surface(wx, wz)
	var liq_d: float = sim.get_water_depth(wx, wz) if _is_geothermal_vents() else maxf(sim.get_pool_depth(wx, wz), sim.get_water_depth(wx, wz))
	var open_liq: float = smoothstep(0.10, 0.30, liq_d)
	var wy: float = h0 + base_offset
	if open_liq < 0.99:
		var r_pad: float = 0.42
		var h1: float = sim.get_liquid_surface(wx + r_pad, wz)
		var h2: float = sim.get_liquid_surface(wx - r_pad, wz)
		var h3: float = sim.get_liquid_surface(wx, wz + r_pad)
		var h4: float = sim.get_liquid_surface(wx, wz - r_pad)
		var land_y: float = maxf(h0, maxf(maxf(h1, h2), maxf(h3, h4)) - 0.08) + base_offset
		wy = lerpf(land_y, wy, open_liq)
	var on_bridge: float = 0.0
	if not bridges.is_empty():
		var pt := Vector2(wx, wz)
		for br in bridges:
			var d: float = GameSession.wrap_delta_2d(br["pos_xz"], pt, world_size).length()
			if d < 3.45:
				var w: float = smoothstep(3.45, 2.35, d)
				on_bridge = maxf(on_bridge, w)
				wy = maxf(wy, lerpf(wy, float(br["deck_y"]), w))
	# Add gentle buoyant wave when spanning open energy/water (suppressed over rigid bridge decks)
	var buoy: Vector2 = _liquid_buoyancy_at(sim, wx, wz)
	wy += buoy.y * (1.0 - on_bridge)
	return wy


func _tether_static_sample(sim: Node, wx: float, wz: float, bridges: Array, world_size: float, base_offset: float) -> Vector3:
	# Returns Vector3(static_base_y, on_bridge [0..1], float_mask [0..1]) — called only on cache miss / terrain dirty
	var h0: float = sim.get_liquid_surface(wx, wz)
	var liq_d: float = sim.get_water_depth(wx, wz) if _is_geothermal_vents() else maxf(sim.get_pool_depth(wx, wz), sim.get_water_depth(wx, wz))
	var open_liq: float = smoothstep(0.10, 0.30, liq_d)
	var wy: float = h0 + base_offset
	if open_liq < 0.99:
		var r_pad: float = 0.42
		var h1: float = sim.get_liquid_surface(wx + r_pad, wz)
		var h2: float = sim.get_liquid_surface(wx - r_pad, wz)
		var h3: float = sim.get_liquid_surface(wx, wz + r_pad)
		var h4: float = sim.get_liquid_surface(wx, wz - r_pad)
		var land_y: float = maxf(h0, maxf(maxf(h1, h2), maxf(h3, h4)) - 0.08) + base_offset
		wy = lerpf(land_y, wy, open_liq)
	var on_bridge: float = 0.0
	if not bridges.is_empty():
		var pt := Vector2(wx, wz)
		for br in bridges:
			var d: float = GameSession.wrap_delta_2d(br["pos_xz"], pt, world_size).length()
			if d < 3.45:
				var w: float = smoothstep(3.45, 2.35, d)
				on_bridge = maxf(on_bridge, w)
				wy = maxf(wy, lerpf(wy, float(br.get("static_deck_y", br["deck_y"])), w))
	var float_mask: float = smoothstep(0.04, 0.24, liq_d)
	return Vector3(wy, on_bridge, float_mask)


func _entity_bob_info_cached(ent: Dictionary, is_floating: bool) -> Dictionary:
	if not is_floating:
		return {"floating": false, "bob_y": 0.0, "rot_x": 0.0, "rot_z": 0.0, "port_rad": 0.0}
	var ut: int = int(ent.get("type", 0))
	var eid: int = int(ent.get("id", -1))
	if ut == 15:
		return {
			"floating": true,
			"bob_y": sin(_time_sec * 2.2 + float(eid) * 1.3) * 0.065,
			"rot_x": sin(_time_sec * 1.5 + float(eid)) * 0.035,
			"rot_z": cos(_time_sec * 1.3 + float(eid) * 0.7) * 0.035,
			"port_rad": 0.90,
		}
	return {
		"floating": true,
		"bob_y": sin(_time_sec * 1.85 + float(eid) * 1.1) * 0.042,
		"rot_x": sin(_time_sec * 1.25 + float(eid)) * 0.02,
		"rot_z": cos(_time_sec * 1.10 + float(eid) * 0.9) * 0.02,
		"port_rad": 1.10,
	}


func _emit_conduit_geometry(
	sim: Node,
	cam_focus_xz: Vector2,
	rel_p: Vector2,
	p_pos: Vector2,
	delta_pe: Vector2,
	cable_len: float,
	allied: bool,
	fog_enabled: bool,
	viewer_id: int,
	cached: Dictionary,
	par: Dictionary,
	e: Dictionary,
	flow_col: Color,
	flow_speed: float,
	flow_boost: float,
	flags_mode: float,
	emped: bool,
	seg_vis_cached: PackedByteArray = PackedByteArray(),
	clamp_vis_cached: PackedByteArray = PackedByteArray()
) -> void:
	const CABLE_RAD: float = 0.165
	var segs: int = int(cached["segs"])
	var base_ys: PackedFloat32Array = cached["base_y"]
	var on_bridges: PackedFloat32Array = cached["on_bridge"]
	var float_masks: PackedFloat32Array = cached["float_mask"]
	var par_floating: bool = bool(cached["par_floating"])
	var child_floating: bool = bool(cached["child_floating"])
	var any_water_float: bool = bool(cached["any_water_float"])
	var dir_pe_n: Vector2 = delta_pe / cable_len
	var par_port_y: float = float(cached["par_surf_y"]) + _port_bob_offset(_entity_bob_info_cached(par, par_floating), dir_pe_n) if par_floating else 0.0
	var child_port_y: float = float(cached["child_surf_y"]) + _port_bob_offset(_entity_bob_info_cached(e, child_floating), -dir_pe_n) if child_floating else 0.0
	var flex_frac: float = clampf(3.2 / maxf(cable_len, 1.0), 0.14, 0.55)

	if _tmp_conduit_pts.size() < segs + 1:
		_tmp_conduit_pts.resize(segs + 1)
	var ox_base: float = cam_focus_xz.x + rel_p.x
	var oz_base: float = cam_focus_xz.y + rel_p.y
	var inv_segs: float = 1.0 / float(segs)
	for i in range(segs + 1):
		var t: float = float(i) * inv_segs
		var wy: float = base_ys[i]
		if any_water_float:
			var fmask: float = float_masks[i]
			if fmask > 0.001:
				var ob: float = on_bridges[i]
				if ob < 0.999:
					var wx: float = p_pos.x + delta_pe.x * t
					var wz: float = p_pos.y + delta_pe.y * t
					var wave1: float = sin(_time_sec * 2.1 + wx * 0.65 + wz * 0.45) * 0.048
					var wave2: float = cos(_time_sec * 1.55 - wx * 0.38 + wz * 0.72) * 0.024
					wy += (0.03 + wave1 + wave2) * fmask * (1.0 - ob)
		if par_floating and t < flex_frac:
			wy = lerpf(wy, par_port_y, smoothstep(flex_frac, 0.0, t))
		if child_floating and t > (1.0 - flex_frac):
			wy = lerpf(wy, child_port_y, smoothstep(1.0 - flex_frac, 1.0, t))
		_tmp_conduit_pts[i] = Vector3(ox_base + delta_pe.x * t, wy, oz_base + delta_pe.y * t)

	var use_cached_seg_vis: bool = (seg_vis_cached.size() == segs)
	var check_fog: bool = fog_enabled and not allied
	# Pass A: Armored ConduitTube segments
	for i in range(segs):
		if check_fog:
			if use_cached_seg_vis:
				if seg_vis_cached[i] == 0:
					continue
			else:
				var tm: float = (float(i) + 0.5) * inv_segs
				if sim.get_visibility_at(viewer_id, p_pos.x + delta_pe.x * tm, p_pos.y + delta_pe.y * tm) < 0.28:
					continue
		var a: Vector3 = _tmp_conduit_pts[i]
		var b: Vector3 = _tmp_conduit_pts[i + 1]
		var d: Vector3 = b - a
		var seg_len: float = d.length()
		if seg_len < 0.0001:
			continue
		var up: Vector3 = d / seg_len
		var side: Vector3 = up.cross(Vector3.UP)
		if side.length_squared() < 0.000001:
			side = Vector3.RIGHT
		else:
			side = side.normalized()
		var top: Vector3 = side.cross(up).normalized()
		var basis := Basis(side * CABLE_RAD, up * (seg_len + 0.02), top * CABLE_RAD)
		var d0: float = float(i) * inv_segs * cable_len
		var d1: float = float(i + 1) * inv_segs * cable_len
		_push_tube_segment(Transform3D(basis, a), flow_col, flow_boost, d0, d1, flow_speed, flags_mode)

	# Pass B: Armored ConduitClamp junction collars & anchor docks (GPU-animated pulse!)
	var seg_yaw: float = atan2(delta_pe.x, delta_pe.y)
	var fallback_clamp_basis := Basis.from_euler(Vector3(0.0, seg_yaw, 0.0))
	var clamp_step: int = maxi(3, segs / 4)
	var emped_f: float = 1.0 if emped else 0.0
	var use_cached_clamp_vis: bool = (clamp_vis_cached.size() == segs)
	for i in range(1, segs):
		var is_dock: bool = (i == 1 or i == segs - 1)
		if not is_dock and (i % clamp_step != 0):
			continue
		var t: float = float(i) * inv_segs
		if check_fog:
			if use_cached_clamp_vis:
				if clamp_vis_cached[i] == 0:
					continue
			elif sim.get_visibility_at(viewer_id, p_pos.x + delta_pe.x * t, p_pos.y + delta_pe.y * t) < 0.28:
				continue
		var tang: Vector3 = _tmp_conduit_pts[i + 1] - _tmp_conduit_pts[i - 1]
		var clamp_basis: Basis = fallback_clamp_basis
		if tang.length_squared() > 0.0001:
			var fwd: Vector3 = tang.normalized()
			var right_c: Vector3 = Vector3.UP.cross(fwd)
			if right_c.length_squared() > 0.0001:
				right_c = right_c.normalized()
				var up_c: Vector3 = fwd.cross(right_c).normalized()
				clamp_basis = Basis(right_c, up_c, fwd)
		_push_clamp_instance(Transform3D(clamp_basis, _tmp_conduit_pts[i]), flow_col, flow_boost, t * cable_len, flow_speed, emped_f)


func _render_tether_conduits_static(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool,
	players: Array,
	entities: Array,
	entity_by_id: Dictionary,
	trunk_ids: Dictionary,
	aim_state: Dictionary,
	bridges: Array
) -> void:
	# 1:1 port of C++ Renderer3D.cpp Pass A (ConduitTube) + Pass B (ConduitClamp)
	# Dry-land static conduits are baked once per state/camera/fog change; floating or blocking-pulse conduits are deferred to dynamic tail!
	var launch_mode: bool = bool(aim_state.get("launch_mode", false))
	var has_crossing: bool = bool(aim_state.get("has_crossing", false))
	var block_eid: int = int(aim_state.get("block_entity_id", -1))
	_vfx_dynamic_conduits.clear()
	_vfx_has_blocking_conduit = false
	var live_cache_keys: Dictionary = {}

	for e in entities:
		if not e.get("alive", false):
			continue
		var parent_id: int = int(e.get("parent_id", -1))
		if parent_id < 0:
			continue
		var par: Dictionary = entity_by_id.get(parent_id, {})
		if par.is_empty() or not par.get("alive", false):
			continue

		var eid: int = int(e.get("id", -1))
		var ckey: int = (eid << 20) | parent_id
		live_cache_keys[ckey] = true

		var owner_id: int = int(e.get("owner_id", 0))
		var allied: bool = (owner_id >= 0 and owner_id < _vfx_player_team.size() and _vfx_player_team[owner_id] == viewer_team)
		var p_pos: Vector2 = par.get("pos_xz", Vector2.ZERO)
		var e_pos: Vector2 = e.get("pos_xz", Vector2.ZERO)
		var rel_p: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, p_pos, world_size)
		if absf(rel_p.x) > 92.0 or absf(rel_p.y) > 92.0:
			continue
		var delta_pe: Vector2 = GameSession.wrap_delta_2d(p_pos, e_pos, world_size)
		var cable_len: float = delta_pe.length()
		if cable_len < 0.1 or cable_len > world_size * 0.45:
			continue

		if fog_enabled and not allied:
			var mid_xz: Vector2 = p_pos + delta_pe * 0.5
			if sim.get_visibility_at(viewer_id, e_pos.x, e_pos.y) < 0.28 and \
			   sim.get_visibility_at(viewer_id, p_pos.x, p_pos.y) < 0.28 and \
			   sim.get_visibility_at(viewer_id, mid_xz.x, mid_xz.y) < 0.28:
				continue

		var cached: Dictionary = _conduit_cache.get(ckey, {})
		if cached.is_empty() or (cached["p_pos"] as Vector2).distance_squared_to(p_pos) > 0.0004 or (cached["e_pos"] as Vector2).distance_squared_to(e_pos) > 0.0004:
			var segs_c: int = clampi(int(ceil(cable_len * 2.2)), 18, 60)
			var base_ys := PackedFloat32Array()
			var on_bridges := PackedFloat32Array()
			var float_masks := PackedFloat32Array()
			base_ys.resize(segs_c + 1)
			on_bridges.resize(segs_c + 1)
			float_masks.resize(segs_c + 1)
			var any_wf: bool = false
			for i in range(segs_c + 1):
				var tc: float = float(i) / float(segs_c)
				var s_vec: Vector3 = _tether_static_sample(sim, p_pos.x + delta_pe.x * tc, p_pos.y + delta_pe.y * tc, bridges, world_size, 0.22)
				base_ys[i] = s_vec.x
				on_bridges[i] = s_vec.y
				float_masks[i] = s_vec.z
				if s_vec.z > 0.001 and s_vec.y < 0.999:
					any_wf = true
			var par_fl: bool = bool(_entity_bob_info(sim, par).get("floating", false))
			var child_fl: bool = bool(_entity_bob_info(sim, e).get("floating", false))
			var par_sy: float = sim.get_liquid_surface(p_pos.x, p_pos.y) + 0.22 if par_fl else 0.0
			var child_sy: float = sim.get_liquid_surface(e_pos.x, e_pos.y) + 0.22 if child_fl else 0.0
			cached = {
				"p_pos": p_pos,
				"e_pos": e_pos,
				"segs": segs_c,
				"base_y": base_ys,
				"on_bridge": on_bridges,
				"float_mask": float_masks,
				"any_water_float": any_wf,
				"par_floating": par_fl,
				"child_floating": child_fl,
				"par_surf_y": par_sy,
				"child_surf_y": child_sy,
			}
			_conduit_cache[ckey] = cached

		var is_trunk: bool = trunk_ids.has(eid)
		var is_blocking: bool = launch_mode and has_crossing and eid == block_eid
		var flow_speed: float = 6.2 if is_trunk else 4.4
		var flow_boost: float = 1.85 if is_trunk else 1.30
		var flow_col: Color = _vfx_player_flow[owner_id] if (owner_id >= 0 and owner_id < _vfx_player_flow.size()) else _get_player_colors(players, owner_id)[1]
		var emped: bool = int(e.get("emp_turns", 0)) > 0 or int(par.get("emp_turns", 0)) > 0
		var virus: bool = int(e.get("virus_turns", 0)) > 0 or int(par.get("virus_turns", 0)) > 0
		var flags_mode: float = 0.0
		if is_blocking:
			flow_speed = 9.2
			flow_boost = 2.00
			emped = false
			virus = false
		elif emped:
			flags_mode = 1.0
		elif virus:
			flags_mode = 2.0

		var is_dynamic: bool = is_blocking or bool(cached["par_floating"]) or bool(cached["child_floating"]) or bool(cached["any_water_float"])
		if is_dynamic:
			if is_blocking:
				_vfx_has_blocking_conduit = true
			var seg_vis := PackedByteArray()
			var clamp_vis := PackedByteArray()
			if fog_enabled and not allied:
				var segs_d: int = int(cached["segs"])
				var inv_segs_d: float = 1.0 / float(segs_d)
				seg_vis.resize(segs_d)
				clamp_vis.resize(segs_d)
				var clamp_step_d: int = maxi(3, segs_d / 4)
				for si in range(segs_d):
					var tm: float = (float(si) + 0.5) * inv_segs_d
					seg_vis[si] = 1 if sim.get_visibility_at(viewer_id, p_pos.x + delta_pe.x * tm, p_pos.y + delta_pe.y * tm) >= 0.28 else 0
					if si > 0 and (si == 1 or si == segs_d - 1 or si % clamp_step_d == 0):
						var tc2: float = float(si) * inv_segs_d
						clamp_vis[si] = 1 if sim.get_visibility_at(viewer_id, p_pos.x + delta_pe.x * tc2, p_pos.y + delta_pe.y * tc2) >= 0.28 else 0
					else:
						clamp_vis[si] = 0
			_vfx_dynamic_conduits.append({
				"rel_p": rel_p,
				"p_pos": p_pos,
				"delta_pe": delta_pe,
				"cable_len": cable_len,
				"allied": allied,
				"cached": cached,
				"par": par,
				"e": e,
				"flow_col": flow_col,
				"flow_speed": flow_speed,
				"flow_boost": flow_boost,
				"flags_mode": flags_mode,
				"emped": emped,
				"is_blocking": is_blocking,
				"seg_vis": seg_vis,
				"clamp_vis": clamp_vis,
			})
			continue

		_emit_conduit_geometry(
			sim, cam_focus_xz, rel_p, p_pos, delta_pe, cable_len, allied,
			fog_enabled, viewer_id, cached, par, e, flow_col, flow_speed, flow_boost, flags_mode, emped
		)

	# Extra redundant Connection Line conduits from Redundancy Hubs!
	var extra_links: Array = aim_state.get("extra_tether_links", [])
	for lk in extra_links:
		var from_id: int = int(lk.get("from_id", -1))
		var to_id: int = int(lk.get("to_id", -1))
		var src_e: Dictionary = entity_by_id.get(from_id, {})
		var dst_e: Dictionary = entity_by_id.get(to_id, {})
		if src_e.is_empty() or dst_e.is_empty() or not bool(src_e.get("alive", false)) or not bool(dst_e.get("alive", false)):
			continue
		var ckey_ex: int = (1 << 40) | (from_id << 20) | to_id
		live_cache_keys[ckey_ex] = true
		var owner_id_ex: int = int(lk.get("owner_id", int(src_e.get("owner_id", 0))))
		var allied_ex: bool = (owner_id_ex >= 0 and owner_id_ex < _vfx_player_team.size() and _vfx_player_team[owner_id_ex] == viewer_team)
		var p_pos_ex: Vector2 = src_e.get("pos_xz", Vector2.ZERO)
		var e_pos_ex: Vector2 = dst_e.get("pos_xz", Vector2.ZERO)
		var rel_p_ex: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, p_pos_ex, world_size)
		if absf(rel_p_ex.x) > 92.0 or absf(rel_p_ex.y) > 92.0:
			continue
		var delta_ex: Vector2 = GameSession.wrap_delta_2d(p_pos_ex, e_pos_ex, world_size)
		var cable_len_ex: float = delta_ex.length()
		if cable_len_ex < 0.1 or cable_len_ex > world_size * 0.45:
			continue
		if fog_enabled and not allied_ex:
			var mid_ex: Vector2 = p_pos_ex + delta_ex * 0.5
			if sim.get_visibility_at(viewer_id, e_pos_ex.x, e_pos_ex.y) < 0.28 and \
			   sim.get_visibility_at(viewer_id, p_pos_ex.x, p_pos_ex.y) < 0.28 and \
			   sim.get_visibility_at(viewer_id, mid_ex.x, mid_ex.y) < 0.28:
				continue
		var cached_ex: Dictionary = _conduit_cache.get(ckey_ex, {})
		if cached_ex.is_empty() or (cached_ex["p_pos"] as Vector2).distance_squared_to(p_pos_ex) > 0.0004 or (cached_ex["e_pos"] as Vector2).distance_squared_to(e_pos_ex) > 0.0004:
			var segs_ex: int = clampi(int(ceil(cable_len_ex * 1.15)), 8, 32)
			var base_ys_ex := PackedFloat32Array()
			var on_bridges_ex := PackedFloat32Array()
			var float_masks_ex := PackedFloat32Array()
			base_ys_ex.resize(segs_ex + 1)
			on_bridges_ex.resize(segs_ex + 1)
			float_masks_ex.resize(segs_ex + 1)
			var any_wf_ex: bool = false
			for i in range(segs_ex + 1):
				var tc: float = float(i) / float(segs_ex)
				var s_vec: Vector3 = _tether_static_sample(sim, p_pos_ex.x + delta_ex.x * tc, p_pos_ex.y + delta_ex.y * tc, bridges, world_size, 0.28)
				base_ys_ex[i] = s_vec.x
				on_bridges_ex[i] = s_vec.y
				float_masks_ex[i] = s_vec.z
				if s_vec.z > 0.001 and s_vec.y < 0.999:
					any_wf_ex = true
			var par_fl_ex: bool = bool(_entity_bob_info(sim, src_e).get("floating", false))
			var child_fl_ex: bool = bool(_entity_bob_info(sim, dst_e).get("floating", false))
			cached_ex = {
				"p_pos": p_pos_ex,
				"e_pos": e_pos_ex,
				"segs": segs_ex,
				"base_y": base_ys_ex,
				"on_bridge": on_bridges_ex,
				"float_mask": float_masks_ex,
				"any_water_float": any_wf_ex,
				"par_floating": par_fl_ex,
				"child_floating": child_fl_ex,
				"par_surf_y": sim.get_liquid_surface(p_pos_ex.x, p_pos_ex.y) + 0.28 if par_fl_ex else 0.0,
				"child_surf_y": sim.get_liquid_surface(e_pos_ex.x, e_pos_ex.y) + 0.28 if child_fl_ex else 0.0,
			}
			_conduit_cache[ckey_ex] = cached_ex
		var base_col_ex: Color = _vfx_player_flow[owner_id_ex] if (owner_id_ex >= 0 and owner_id_ex < _vfx_player_flow.size()) else _get_player_colors(players, owner_id_ex)[1]
		var flow_col_ex: Color = base_col_ex.lerp(Color(0.45, 0.96, 1.0), 0.35)
		var emped_ex: bool = int(src_e.get("emp_turns", 0)) > 0 or int(dst_e.get("emp_turns", 0)) > 0
		var virus_ex: bool = int(src_e.get("virus_turns", 0)) > 0 or int(dst_e.get("virus_turns", 0)) > 0
		var flags_ex: float = 1.0 if emped_ex else (2.0 if virus_ex else 0.0)
		_emit_conduit_geometry(
			sim, cam_focus_xz, rel_p_ex, p_pos_ex, delta_ex, cable_len_ex, allied_ex,
			fog_enabled, viewer_id, cached_ex, src_e, dst_e, flow_col_ex, 7.2, 2.05, flags_ex, emped_ex
		)

	if _conduit_cache.size() > live_cache_keys.size() + 16:
		for k in _conduit_cache.keys():
			if not live_cache_keys.has(k):
				_conduit_cache.erase(k)


func _render_tether_conduits_dynamic(
	sim: Node,
	cam_focus_xz: Vector2,
	_world_size: float,
	viewer_id: int,
	fog_enabled: bool,
	_aim_state: Dictionary
) -> void:
	for item in _vfx_dynamic_conduits:
		var flow_col: Color = item["flow_col"]
		if bool(item["is_blocking"]):
			var warn_pulse: float = 0.82 + 0.18 * sin(_time_sec * 10.0)
			flow_col = Color(1.0 * 1.25 * warn_pulse, 0.12 * 1.25 * warn_pulse, 0.08 * 1.25 * warn_pulse)
		_emit_conduit_geometry(
			sim, cam_focus_xz, item["rel_p"], item["p_pos"], item["delta_pe"],
			float(item["cable_len"]), bool(item["allied"]), fog_enabled, viewer_id,
			item["cached"], item["par"], item["e"], flow_col,
			float(item["flow_speed"]), float(item["flow_boost"]), float(item["flags_mode"]), bool(item["emped"]),
			item["seg_vis"], item["clamp_vis"]
		)


func _render_burning_tethers(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	fog_enabled: bool,
	burning_tethers: Array,
	bridges: Array
) -> void:
	const CABLE_RAD: float = 0.165
	for bt in burning_tethers:
		var a_xz: Vector2 = bt.get("a", Vector2.ZERO)
		var b_xz: Vector2 = bt.get("b", Vector2.ZERO)
		var rel_a: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, a_xz, world_size)
		var delta_ab: Vector2 = GameSession.wrap_delta_2d(a_xz, b_xz, world_size)
		var seg_len_total: float = delta_ab.length()
		if absf(rel_a.x) > 92.0 or absf(rel_a.y) > 92.0 or seg_len_total < 0.1 or seg_len_total > world_size * 0.45:
			continue
		if fog_enabled:
			var mid: Vector2 = a_xz + delta_ab * 0.5
			if sim.get_visibility_at(viewer_id, a_xz.x, a_xz.y) < 0.25 and \
			   sim.get_visibility_at(viewer_id, b_xz.x, b_xz.y) < 0.25 and \
			   sim.get_visibility_at(viewer_id, mid.x, mid.y) < 0.25:
				continue

		var age: float = float(bt.get("age", 0.0))
		var dur: float = maxf(0.01, float(bt.get("duration", 1.0)))
		var prog: float = clampf(age / dur, 0.0, 1.0)
		var rev: bool = bool(bt.get("reverse_to_hub", false))
		var break_t: float = float(bt.get("break_t", 0.5))

		var segs: int = clampi(int(ceil(seg_len_total * 2.2)), 16, 52)
		var pts: Array[Vector3] = []
		pts.resize(segs + 1)
		for i in range(segs + 1):
			var t: float = float(i) / float(segs)
			var wx: float = a_xz.x + delta_ab.x * t
			var wz: float = a_xz.y + delta_ab.y * t
			var wy: float = _tether_surface_y(sim, wx, wz, bridges, world_size, 0.24)
			pts[i] = Vector3(cam_focus_xz.x + rel_a.x + delta_ab.x * t, wy, cam_focus_xz.y + rel_a.y + delta_ab.y * t)

		for i in range(segs):
			var tm: float = (float(i) + 0.5) / float(segs)
			var alive_seg := false
			var near_front := false
			if rev:
				var tip_t: float = maxf(0.0, 1.0 - prog)
				alive_seg = tm <= tip_t
				near_front = absf(tm - tip_t) < 0.12
			else:
				var tl: float = break_t * (1.0 - prog)
				var tr: float = break_t + (1.0 - break_t) * prog
				alive_seg = (tm <= tl) or (tm >= tr)
				near_front = (absf(tm - tl) < 0.12) or (absf(tm - tr) < 0.12)
			if not alive_seg:
				continue
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var d: Vector3 = b - a
			var sl: float = d.length()
			if sl < 0.0001:
				continue
			var up: Vector3 = d / sl
			var side: Vector3 = up.cross(Vector3.UP)
			side = Vector3.RIGHT if side.length_squared() < 0.000001 else side.normalized()
			var top: Vector3 = side.cross(up).normalized()
			var burn_col := Color(1.0, 0.78, 0.30) if near_front else Color(1.0, 0.34, 0.08)
			var d0: float = (float(i) / float(segs)) * seg_len_total
			var d1: float = (float(i + 1) / float(segs)) * seg_len_total
			_push_tube_segment(Transform3D(Basis(side * CABLE_RAD, up * (sl + 0.02), top * CABLE_RAD), a), burn_col, 2.4 if near_front else 1.35, d0, d1, 8.5, 0.0)


func _draw_line_seg(im: ImmediateMesh, a: Vector3, b: Vector3, col_a: Color, col_b: Color) -> void:
	if im == _line_mesh and not _line_started:
		_line_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		_line_started = true
	elif im == _xray_mesh and not _xray_started:
		_xray_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		_xray_started = true
	im.surface_set_color(col_a)
	im.surface_add_vertex(a)
	im.surface_set_color(col_b)
	im.surface_add_vertex(b)


func _draw_electric_arc(im: ImmediateMesh, a: Vector3, b: Vector3, col: Color, seed_val: float, world_size: float) -> void:
	var d: Vector3 = b - a
	var dlen: float = d.length()
	if dlen < 0.05 or dlen > world_size * 0.45:
		return
	var dir: Vector3 = d / dlen
	var ref: Vector3 = Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
	var u_ax: Vector3 = dir.cross(ref).normalized()
	var v_ax: Vector3 = u_ax.cross(dir).normalized()
	var amp: float = minf(0.42, dlen * 0.12)
	var prev: Vector3 = a
	for i in range(1, 8):
		var t: float = float(i) / 7.0
		var env: float = sin(t * PI)
		var j1: float = sin(_time_sec * 44.0 + float(i) * 7.3 + seed_val) * amp * env
		var j2: float = cos(_time_sec * 37.0 + float(i) * 11.1 - seed_val * 1.7) * amp * env
		var cur: Vector3 = a.lerp(b, t) + u_ax * j1 + v_ax * j2
		_draw_line_seg(im, prev, cur, col, col)
		prev = cur


func _draw_burning_tether_sparks(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	fog_enabled: bool,
	burning_tethers: Array
) -> void:
	var bt_idx: int = 0
	for bt in burning_tethers:
		bt_idx += 1
		var a_xz: Vector2 = bt.get("a", Vector2.ZERO)
		var b_xz: Vector2 = bt.get("b", Vector2.ZERO)
		var rel_a: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, a_xz, world_size)
		var delta_ab: Vector2 = GameSession.wrap_delta_2d(a_xz, b_xz, world_size)
		if absf(rel_a.x) > 96.0 or absf(rel_a.y) > 96.0 or delta_ab.length() > world_size * 0.45:
			continue
		if fog_enabled:
			var mid: Vector2 = a_xz + delta_ab * 0.5
			if sim.get_visibility_at(viewer_id, a_xz.x, a_xz.y) < 0.25 and \
			   sim.get_visibility_at(viewer_id, b_xz.x, b_xz.y) < 0.25 and \
			   sim.get_visibility_at(viewer_id, mid.x, mid.y) < 0.25:
				continue

		var age: float = float(bt.get("age", 0.0))
		var dur: float = maxf(0.01, float(bt.get("duration", 1.0)))
		var prog: float = clampf(age / dur, 0.0, 1.0)
		var rev: bool = bool(bt.get("reverse_to_hub", false))
		var break_t: float = float(bt.get("break_t", 0.5))

		var fronts: Array[float] = []
		if rev:
			var tip_t: float = maxf(0.0, 1.0 - prog)
			if tip_t > 0.02:
				fronts.append(tip_t)
		else:
			var tl: float = break_t * (1.0 - prog)
			var tr: float = break_t + (1.0 - break_t) * prog
			if tl > 0.02:
				fronts.append(tl)
			if tr < 0.98:
				fronts.append(tr)

		var spark_col := Color(1.0, 0.72, 0.24, 0.95)
		for f_idx in range(fronts.size()):
			var ft: float = fronts[f_idx]
			var wx: float = a_xz.x + delta_ab.x * ft
			var wz: float = a_xz.y + delta_ab.y * ft
			var wy: float = sim.get_liquid_surface(wx, wz) + 0.22
			var tip := Vector3(cam_focus_xz.x + rel_a.x + delta_ab.x * ft, wy, cam_focus_xz.y + rel_a.y + delta_ab.y * ft)
			for k in range(3):
				var ang: float = _time_sec * 14.0 + float(bt_idx * 7 + f_idx * 11 + k) * 2.094
				var sp_end := tip + Vector3(cos(ang) * 0.78, 0.48 + 0.35 * absf(sin(ang * 1.7)), sin(ang) * 0.78)
				_draw_electric_arc(_line_mesh, tip, sp_end, spark_col, float(bt_idx * 5 + k * 3), world_size)


func _sample_ring_pt(sim: Node, l_xz: Vector2, l_y: float, base_x: float, base_z: float, rad: float, a: float, lift: float) -> Vector3:
	var ox: float = cos(a) * rad
	var oz: float = sin(a) * rad
	var gh: float = sim.get_liquid_surface(l_xz.x + ox, l_xz.y + oz)
	return Vector3(base_x + ox, maxf(l_y + lift, gh + 0.24), base_z + oz)


func _draw_aim_and_selection(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	players: Array,
	entity_by_id: Dictionary,
	aim_state: Dictionary,
	_preview_arc_pts: Array
) -> void:
	var launcher_id: int = int(aim_state.get("selected_launcher_id", -1))
	if launcher_id <= 0 or not entity_by_id.has(launcher_id):
		return
	var l: Dictionary = entity_by_id[launcher_id]
	if not l.get("alive", false):
		return

	var l_xz: Vector2 = l.get("pos_xz", Vector2.ZERO)
	var l_y: float = float(l.get("y", 0.0))
	var rel_l: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, l_xz, world_size)
	var base_x: float = cam_focus_xz.x + rel_l.x
	var base_z: float = cam_focus_xz.y + rel_l.y
	var owner_id: int = int(l.get("owner_id", 0))
	var emis_c: Color = _vfx_player_emis[owner_id] if (owner_id >= 0 and owner_id < _vfx_player_emis.size()) else _get_player_colors(players, owner_id)[1]
	var launch_mode: bool = bool(aim_state.get("launch_mode", false))
	var charging: bool = bool(aim_state.get("charging", false))
	var aim_blocked: bool = bool(aim_state.get("aim_blocked", false))
	var has_crossing: bool = bool(aim_state.get("has_crossing", false))
	var angle_rad: float = float(aim_state.get("angle_rad", 0.0))
	var power01: float = float(aim_state.get("power01", 0.5))

	if not launch_mode:
		var sel_c := Color(emis_c.r, emis_c.g, emis_c.b, 0.92)
		var n_seg: int = 36
		var inv_n: float = TAU / float(n_seg)
		var first_pt: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, 2.35, 0.0, 0.36)
		var prev_pt: Vector3 = first_pt
		for i in range(1, n_seg):
			var cur_pt: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, 2.35, float(i) * inv_n, 0.36)
			_draw_line_seg(_line_mesh, prev_pt, cur_pt, sel_c, sel_c)
			prev_pt = cur_pt
		_draw_line_seg(_line_mesh, prev_pt, first_pt, sel_c, sel_c)
		for k in range(4):
			var ka: float = float(k) * PI * 0.5
			_draw_line_seg(_line_mesh, _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, 2.18, ka, 0.36), _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, 2.62, ka, 0.36), sel_c, sel_c)
		return

	# Launch Mode: Dual Concentric Aiming Ring (reuse endpoints to cut terrain queries in half!)
	var ring_col: Color = Color(1.0, 0.14, 0.08, 0.96) if aim_blocked else Color(0.24, 0.72, 0.96, 0.92)
	var r_in: float = 3.30
	var r_out: float = 3.72
	var r_mid: float = 3.51
	var n_ring: int = 44
	var inv_r: float = TAU / float(n_ring)
	var first_in: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_in, 0.0, 0.42)
	var first_out: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_out, 0.0, 0.42)
	var prev_in: Vector3 = first_in
	var prev_out: Vector3 = first_out
	for i in range(1, n_ring):
		var a: float = float(i) * inv_r
		var cur_in: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_in, a, 0.42)
		var cur_out: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_out, a, 0.42)
		_draw_line_seg(_line_mesh, prev_in, cur_in, ring_col, ring_col)
		_draw_line_seg(_line_mesh, prev_out, cur_out, ring_col, ring_col)
		prev_in = cur_in
		prev_out = cur_out
	_draw_line_seg(_line_mesh, prev_in, first_in, ring_col, ring_col)
	_draw_line_seg(_line_mesh, prev_out, first_out, ring_col, ring_col)
	for t in range(12):
		var ta: float = float(t) * (TAU / 12.0)
		_draw_line_seg(_line_mesh, _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_in, ta, 0.42), _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_out, ta, 0.42), ring_col, ring_col)

	# Clockwise radial power charge sweep inside dual ring
	if charging and not aim_blocked:
		var fill_segs: int = maxi(1, int(round(clampf(power01, 0.02, 1.0) * 44.0)))
		var sweep: float = clampf(power01, 0.02, 1.0) * TAU
		var prev_chg: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_mid, angle_rad, 0.48)
		for i in range(fill_segs):
			var u0: float = float(i) / float(fill_segs)
			var u1: float = float(i + 1) / float(fill_segs)
			var cur_chg: Vector3 = _sample_ring_pt(sim, l_xz, l_y, base_x, base_z, r_mid, angle_rad + u1 * sweep, 0.48)
			var g_col: Color = Color(1.0, 0.88, 0.22, 1.0).lerp(Color(1.0, 0.30, 0.06, 1.0), u0)
			_draw_line_seg(_line_mesh, prev_chg, cur_chg, g_col, g_col)
			prev_chg = cur_chg

	# Sighting arrow pointer
	var fwd := Vector2(cos(angle_rad), sin(angle_rad))
	var right := Vector2(-fwd.y, fwd.x)
	var ptr_col: Color = Color(1.0, 0.14, 0.08, 1.0) if aim_blocked else (
		Color(1.0, 0.88, 0.24, 1.0) if charging else (
			Color(1.0, 0.56, 0.14, 1.0) if has_crossing else Color(0.96, 0.98, 1.0, 1.0)
		)
	)
	var p_stem_xz: Vector2 = fwd * r_in
	var p_tip_xz: Vector2 = fwd * (r_out + 1.25)
	var p_wl_xz: Vector2 = fwd * (r_out + 0.20) - right * 0.48
	var p_wr_xz: Vector2 = fwd * (r_out + 0.20) + right * 0.48
	var stem_s := Vector3(base_x + p_stem_xz.x, maxf(l_y + 0.48, sim.get_liquid_surface(l_xz.x + p_stem_xz.x, l_xz.y + p_stem_xz.y) + 0.28), base_z + p_stem_xz.y)
	var tip_pt := Vector3(base_x + p_tip_xz.x, maxf(l_y + 0.48, sim.get_liquid_surface(l_xz.x + p_tip_xz.x, l_xz.y + p_tip_xz.y) + 0.28), base_z + p_tip_xz.y)
	var wing_l := Vector3(base_x + p_wl_xz.x, maxf(l_y + 0.48, sim.get_liquid_surface(l_xz.x + p_wl_xz.x, l_xz.y + p_wl_xz.y) + 0.28), base_z + p_wl_xz.y)
	var wing_r := Vector3(base_x + p_wr_xz.x, maxf(l_y + 0.48, sim.get_liquid_surface(l_xz.x + p_wr_xz.x, l_xz.y + p_wr_xz.y) + 0.28), base_z + p_wr_xz.y)
	_draw_line_seg(_line_mesh, stem_s, tip_pt, ptr_col, ptr_col)
	_draw_line_seg(_line_mesh, wing_l, tip_pt, ptr_col, ptr_col)
	_draw_line_seg(_line_mesh, wing_r, tip_pt, ptr_col, ptr_col)

	# Narrowing crimson warning circle on blocking conduit
	if has_crossing:
		var blk_xz: Vector2 = aim_state.get("block_point", Vector2.ZERO)
		var rel_b: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, blk_xz, world_size)
		var bx: float = cam_focus_xz.x + rel_b.x
		var bz: float = cam_focus_xz.y + rel_b.y
		var cyc1: float = fposmod(_time_sec * 1.6, 1.0)
		var r_w1: float = lerpf(2.20, 0.45, cyc1)
		var w_col := Color(1.0, 0.14, 0.08, 0.96)
		var w_first := Vector3(bx + r_w1, sim.get_liquid_surface(blk_xz.x + r_w1, blk_xz.y) + 0.40, bz)
		var w_prev: Vector3 = w_first
		for i in range(1, 28):
			var a1: float = (float(i) / 28.0) * TAU
			var ox1: float = cos(a1) * r_w1
			var oz1: float = sin(a1) * r_w1
			var w_cur := Vector3(bx + ox1, sim.get_liquid_surface(blk_xz.x + ox1, blk_xz.y + oz1) + 0.40, bz + oz1)
			_draw_line_seg(_line_mesh, w_prev, w_cur, w_col, w_col)
			w_prev = w_cur
		_draw_line_seg(_line_mesh, w_prev, w_first, w_col, w_col)


func _draw_tsar_xray(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	viewer_team: int,
	players: Array,
	projectiles: Array,
	_aim_state: Dictionary,
	_preview_arc_pts: Array
) -> void:
	var max_seg_sq: float = pow(world_size * 0.45, 2.0)

	# Active subterranean Tsar projectile X-ray trail & breach marker (NO aiming trajectory arc!)
	for p in projectiles:
		if not p.get("alive", false) or not p.get("underground", false):
			continue
		var owner_id: int = int(p.get("owner_id", 0))
		var allied: bool = _is_player_allied(players, owner_id, viewer_team)
		var pos: Vector3 = p.get("pos", Vector3.ZERO)
		if not allied and sim.get_visibility_at(viewer_id, pos.x, pos.z) < 0.28:
			continue
		var trail: Array = p.get("trail", [])
		for i in range(trail.size() - 1):
			var t0: Vector3 = trail[i]
			var t1: Vector3 = trail[i + 1]
			if not allied and sim.get_visibility_at(viewer_id, t0.x, t0.z) < 0.28:
				continue
			var r0: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(t0.x, t0.z), world_size)
			var r1: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(t1.x, t1.z), world_size)
			var w0 := Vector3(cam_focus_xz.x + r0.x, t0.y, cam_focus_xz.y + r0.y)
			var w1 := Vector3(cam_focus_xz.x + r1.x, t1.y, cam_focus_xz.y + r1.y)
			if w0.distance_squared_to(w1) > max_seg_sq:
				continue
			var u: float = float(i) / float(maxi(1, trail.size() - 1))
			var col := Color(0.88, 0.22, 0.06, u * 0.85).lerp(Color(1.0, 0.78, 0.24, u * 0.95), u)
			_draw_line_seg(_xray_mesh, w0, w1, col, col)

		# Pulsing crimson surface pulse ring directly above underground Tsar
		var rel_p: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(pos.x, pos.z), world_size)
		var cyc: float = fposmod(_time_sec * 2.2, 1.0)
		var r_pulse: float = lerpf(0.65, 2.55, cyc)
		var ring_c := Color(1.0, 0.36, 0.10, 0.95)
		for i in range(24):
			var a0: float = (float(i) / 24.0) * TAU
			var a1: float = (float(i + 1) / 24.0) * TAU
			var c0: float = cos(a0) * r_pulse
			var s0: float = sin(a0) * r_pulse
			var c1: float = cos(a1) * r_pulse
			var s1: float = sin(a1) * r_pulse
			var y0: float = sim.get_liquid_surface(pos.x + c0, pos.z + s0) + 0.18
			var y1: float = sim.get_liquid_surface(pos.x + c1, pos.z + s1) + 0.18
			_draw_line_seg(_xray_mesh, Vector3(cam_focus_xz.x + rel_p.x + c0, y0, cam_focus_xz.y + rel_p.y + s0),
				Vector3(cam_focus_xz.x + rel_p.x + c1, y1, cam_focus_xz.y + rel_p.y + s1), ring_c, ring_c)


func _draw_projectile_vfx(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool,
	players: Array,
	entity_by_id: Dictionary,
	projectiles: Array
) -> void:
	var max_seg_sq: float = pow(world_size * 0.45, 2.0)
	for p in projectiles:
		if not p.get("alive", false) or p.get("underground", false):
			continue
		var owner_id: int = int(p.get("owner_id", 0))
		var allied: bool = _is_player_allied(players, owner_id, viewer_team)
		var pos: Vector3 = p.get("pos", Vector3.ZERO)
		if fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos.x, pos.z) < 0.28:
			continue

		var cols := _get_player_colors(players, owner_id)
		var emis: Color = cols[1]
		var ut: int = int(p.get("type", 1))
		var is_aa: bool = bool(p.get("is_aa_interceptor", false))
		if is_aa:
			emis = Color(1.0, 0.82, 0.36, 1.0)
		elif ut == 19: # Flare
			emis = Color(1.0, 0.68, 0.20, 1.0)
		elif ut == 2: # Repair Drone ground-hugging nanite track
			emis = emis.lerp(Color(0.30, 1.0, 0.62, 1.0), 0.45)

		# Glowing trail (toroidal-safe)
		var is_repair_drone: bool = (ut == 2 and not is_aa)
		var trail: Array = p.get("trail", [])
		for i in range(trail.size() - 1):
			var t0: Vector3 = trail[i]
			var t1: Vector3 = trail[i + 1]
			if fog_enabled and not allied and sim.get_visibility_at(viewer_id, t0.x, t0.z) < 0.28:
				continue
			var r0: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(t0.x, t0.z), world_size)
			var r1: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(t1.x, t1.z), world_size)
			var y0: float = (sim.get_liquid_surface(t0.x, t0.z) + 0.16) if is_repair_drone else t0.y
			var y1: float = (sim.get_liquid_surface(t1.x, t1.z) + 0.16) if is_repair_drone else t1.y
			var w0 := Vector3(cam_focus_xz.x + r0.x, y0, cam_focus_xz.y + r0.y)
			var w1 := Vector3(cam_focus_xz.x + r1.x, y1, cam_focus_xz.y + r1.y)
			if w0.distance_squared_to(w1) > max_seg_sq:
				continue
			var a0: float = float(i) / float(maxi(1, trail.size()))
			var a1: float = float(i + 1) / float(maxi(1, trail.size()))
			_draw_line_seg(_line_mesh, w0, w1, Color(emis.r, emis.g, emis.b, a0 * 0.9), Color(emis.r, emis.g, emis.b, a1 * 0.9))

		# Unspooling energy tether arc from launcher to flying structure pod (skip untethered Bridge/Balloon/Crawler)
		if p.get("creates_structure", false) and ut != 3 and ut != 11 and ut != 12:
			var lid: int = int(p.get("launcher_id", -1))
			if entity_by_id.has(lid):
				var launcher: Dictionary = entity_by_id[lid]
				if launcher.get("alive", false):
					var l_xz: Vector2 = launcher.get("pos_xz", Vector2.ZERO)
					var l_y: float = float(launcher.get("y", 0.0))
					var rel_l: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, l_xz, world_size)
					var d_lp: Vector2 = GameSession.wrap_delta_2d(l_xz, Vector2(pos.x, pos.z), world_size)
					if d_lp.length() < world_size * 0.45:
						var p_start := Vector3(cam_focus_xz.x + rel_l.x, l_y + 0.42, cam_focus_xz.y + rel_l.y)
						var p_end := Vector3(p_start.x + d_lp.x, pos.y - 0.12, p_start.z + d_lp.y)
						var span: float = p_start.distance_to(p_end)
						var prev_pt: Vector3 = p_start
						var t_col := Color(emis.r, emis.g, emis.b, 0.92)
						for s in range(1, 13):
							var u: float = float(s) / 12.0
							var sag: float = sin(u * PI) * minf(2.2, span * 0.15)
							var cur_pt: Vector3 = p_start.lerp(p_end, u)
							cur_pt.y = maxf(cur_pt.y - sag, sim.get_liquid_surface(l_xz.x + d_lp.x * u, l_xz.y + d_lp.y * u) + 0.14)
							_draw_line_seg(_line_mesh, prev_pt, cur_pt, t_col, t_col)
							prev_pt = cur_pt

		# Terrain-conforming coverage radius ring beneath flying Shield Generator pods
		if ut == 16 and bool(p.get("creates_structure", false)) and not is_aa:
			_draw_shield_radius_ring(sim, cam_focus_xz, world_size, Vector2(pos.x, pos.z), _get_shield_effect_radius(sim), emis, pos.y, 1.0)


func _get_shield_effect_radius(sim: Node) -> float:
	if _shield_effect_radius_cached > 0.0:
		return _shield_effect_radius_cached
	var rad: float = 10.5
	if sim != null and sim.has_method("get_unit_defs"):
		for u in sim.get_unit_defs():
			if int(u.get("type", -1)) == 16 or str(u.get("id", "")) == "shield":
				var r: float = float(u.get("effect_radius", 10.5))
				if r > 0.5:
					rad = r
				break
	_shield_effect_radius_cached = rad
	return rad


func _draw_shield_radius_ring(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	center_xz: Vector2,
	radius: float,
	col: Color,
	pod_y: float = -9999.0,
	alpha_scale: float = 1.0
) -> void:
	var rel_c: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, center_xz, world_size)
	if absf(rel_c.x) > 108.0 or absf(rel_c.y) > 108.0:
		return
	var base_x: float = cam_focus_xz.x + rel_c.x
	var base_z: float = cam_focus_xz.y + rel_c.y
	var r_out: float = maxf(1.0, radius)
	var r_in: float = maxf(0.5, r_out - 0.30)
	var segs: int = 56
	var inv_s: float = TAU / float(segs)
	var c_out := Color(col.r, col.g, col.b, 0.92 * alpha_scale)
	var c_in := Color(col.r, col.g, col.b, 0.34 * alpha_scale)

	var first_out := Vector3(base_x + r_out, sim.get_liquid_surface(center_xz.x + r_out, center_xz.y) + 0.26, base_z)
	var first_in := Vector3(base_x + r_in, sim.get_liquid_surface(center_xz.x + r_in, center_xz.y) + 0.26, base_z)
	var prev_out: Vector3 = first_out
	var prev_in: Vector3 = first_in
	for i in range(1, segs):
		var a: float = float(i) * inv_s
		var ca: float = cos(a)
		var sa: float = sin(a)
		var ox: float = ca * r_out
		var oz: float = sa * r_out
		var ix: float = ca * r_in
		var iz: float = sa * r_in
		var cur_out := Vector3(base_x + ox, sim.get_liquid_surface(center_xz.x + ox, center_xz.y + oz) + 0.26, base_z + oz)
		var cur_in := Vector3(base_x + ix, sim.get_liquid_surface(center_xz.x + ix, center_xz.y + iz) + 0.26, base_z + iz)
		_draw_line_seg(_line_mesh, prev_out, cur_out, c_out, c_out)
		_draw_line_seg(_line_mesh, prev_in, cur_in, c_in, c_in)
		prev_out = cur_out
		prev_in = cur_in
	_draw_line_seg(_line_mesh, prev_out, first_out, c_out, c_out)
	_draw_line_seg(_line_mesh, prev_in, first_in, c_in, c_in)

	# 8 perimeter ticks matching the emitter coil positions
	var r_t0: float = maxf(0.5, r_out - 0.85)
	var r_t1: float = r_out + 0.12
	for k in range(8):
		var ka: float = float(k) * (PI * 0.25)
		var kca: float = cos(ka)
		var ksa: float = sin(ka)
		var tx0: float = kca * r_t0
		var tz0: float = ksa * r_t0
		var tx1: float = kca * r_t1
		var tz1: float = ksa * r_t1
		var p0 := Vector3(base_x + tx0, sim.get_liquid_surface(center_xz.x + tx0, center_xz.y + tz0) + 0.27, base_z + tz0)
		var p1 := Vector3(base_x + tx1, sim.get_liquid_surface(center_xz.x + tx1, center_xz.y + tz1) + 0.27, base_z + tz1)
		_draw_line_seg(_line_mesh, p0, p1, c_out, c_out)

	# Flying pod vertical drop-plumb & compact ground center reticle
	if pod_y > -9000.0:
		var gh_c: float = sim.get_liquid_surface(center_xz.x, center_xz.y)
		if pod_y > gh_c + 0.6:
			_draw_line_seg(
				_line_mesh,
				Vector3(base_x, pod_y - 0.35, base_z),
				Vector3(base_x, gh_c + 0.16, base_z),
				Color(col.r, col.g, col.b, 0.52 * alpha_scale),
				Color(col.r, col.g, col.b, 0.22 * alpha_scale)
			)
		var c_ret := Color(col.r, col.g, col.b, 0.68 * alpha_scale)
		var r_ret: float = 0.72
		var ret_segs: int = 12
		var inv_ret: float = TAU / float(ret_segs)
		var r_first := Vector3(base_x + r_ret, sim.get_liquid_surface(center_xz.x + r_ret, center_xz.y) + 0.28, base_z)
		var r_prev: Vector3 = r_first
		for j in range(1, ret_segs):
			var ra: float = float(j) * inv_ret
			var rx: float = cos(ra) * r_ret
			var rz: float = sin(ra) * r_ret
			var r_cur := Vector3(base_x + rx, sim.get_liquid_surface(center_xz.x + rx, center_xz.y + rz) + 0.28, base_z + rz)
			_draw_line_seg(_line_mesh, r_prev, r_cur, c_ret, c_ret)
			r_prev = r_cur
		_draw_line_seg(_line_mesh, r_prev, r_first, c_ret, c_ret)


func _draw_building_shield_rings(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool,
	players: Array,
	entities: Array
) -> void:
	var default_rad: float = _get_shield_effect_radius(sim)
	for e in entities:
		if not e.get("alive", false) or int(e.get("type", 0)) != 16:
			continue
		var b_anim: float = float(e.get("build_anim", 1.0))
		if b_anim >= 0.98:
			continue
		var owner_id: int = int(e.get("owner_id", 0))
		var allied: bool = _is_player_allied(players, owner_id, viewer_team)
		var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
		if fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos_xz.x, pos_xz.y) < 0.28:
			continue
		var cols := _get_player_colors(players, owner_id)
		var emis: Color = cols[1]
		var fade: float = clampf((0.98 - b_anim) / 0.18, 0.25, 1.0)
		var rad: float = float(e.get("effect_radius", default_rad))
		_draw_shield_radius_ring(sim, cam_focus_xz, world_size, pos_xz, rad, emis, -9999.0, fade)


func _draw_balloon_plumbs(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	viewer_team: int,
	fog_enabled: bool,
	players: Array,
	entities: Array
) -> void:
	for e in entities:
		if not e.get("alive", false) or int(e.get("type", 0)) != 11: # Scout / Balloon
			continue
		var owner_id: int = int(e.get("owner_id", 0))
		var allied: bool = _is_player_allied(players, owner_id, viewer_team)
		var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
		if fog_enabled and not allied and sim.get_visibility_at(viewer_id, pos_xz.x, pos_xz.y) < 0.32:
			continue
		var rel: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, pos_xz, world_size)
		if absf(rel.x) > 96.0 or absf(rel.y) > 96.0:
			continue
		var cols := _get_player_colors(players, owner_id)
		var beam_c: Color = cols[1].lerp(Color(0.45, 0.90, 1.0), 0.45)
		var gh: float = sim.get_liquid_surface(pos_xz.x, pos_xz.y)
		var sky_y: float = maxf(7.6, gh + 4.8) + sin(_time_sec * 1.8 + float(int(e.get("id", 0)))) * 0.25
		var top_pt := Vector3(cam_focus_xz.x + rel.x, sky_y - 0.55, cam_focus_xz.y + rel.y)
		var bot_pt := Vector3(cam_focus_xz.x + rel.x, gh + 0.08, cam_focus_xz.y + rel.y)
		_draw_line_seg(_line_mesh, top_pt, bot_pt, Color(beam_c.r, beam_c.g, beam_c.b, 0.45), Color(beam_c.r, beam_c.g, beam_c.b, 0.14))


func _draw_beams(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	fog_enabled: bool,
	beams: Array
) -> void:
	var max_seg_sq: float = pow(world_size * 0.45, 2.0)
	for b in beams:
		var a: Vector3 = b.get("a", Vector3.ZERO)
		var bp: Vector3 = b.get("b", Vector3.ZERO)
		if fog_enabled and sim.get_visibility_at(viewer_id, a.x, a.z) < 0.25 and sim.get_visibility_at(viewer_id, bp.x, bp.z) < 0.25:
			continue
		var rel_a: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(a.x, a.z), world_size)
		if absf(rel_a.x) > 96.0 or absf(rel_a.y) > 96.0:
			continue
		var d_ab: Vector2 = GameSession.wrap_delta_2d(Vector2(a.x, a.z), Vector2(bp.x, bp.z), world_size)
		if d_ab.length_squared() > max_seg_sq:
			continue
		var p_a := Vector3(cam_focus_xz.x + rel_a.x, a.y, cam_focus_xz.y + rel_a.y)
		var p_b := Vector3(p_a.x + d_ab.x, bp.y, p_a.z + d_ab.y)
		var fade: float = clampf(1.0 - float(b.get("age", 0.0)) / maxf(0.01, float(b.get("duration", 0.2))), 0.0, 1.0)
		var col: Color = b.get("color", Color(0.4, 0.9, 1.0))
		col.a = fade
		var is_electric: bool = (col.r > 0.85 and col.g > 0.78) or (col.b > 0.72 and absf(p_a.y - p_b.y) > 4.0)
		if is_electric and fade > 0.05:
			var arc_c := Color(0.94, 0.99, 1.0, fade)
			var cyan_c := Color(col.r * 0.75 + 0.15, col.g * 0.85 + 0.12, 1.0, fade * 0.92)
			_draw_electric_arc(_line_mesh, p_a, p_b, arc_c, p_a.x * 3.1 + p_b.z * 2.7, world_size)
			_draw_electric_arc(_line_mesh, p_a, p_b, cyan_c, p_a.z * 4.3 - p_b.x * 1.9 + 5.0, world_size)
			if absf(p_a.y - p_b.y) > 4.0:
				# Forked branch on sky-to-ground lightning bolts
				var mid_pt: Vector3 = p_a.lerp(p_b, 0.48)
				var fork_end: Vector3 = p_b + Vector3(2.4, 1.5, -1.8)
				_draw_electric_arc(_line_mesh, mid_pt, fork_end, cyan_c, p_a.x * 5.7 + 9.0, world_size)
		else:
			_draw_line_seg(_line_mesh, p_a, p_b, col, col)


func _render_flare_zones(sim: Node, cam_focus_xz: Vector2, world_size: float, flare_zones: Array) -> void:
	if flare_zones.is_empty():
		return

	_ash_started = false
	_ember_started = false

	var z_idx: int = 0
	for fz in flare_zones:
		z_idx += 1
		var fz_xz: Vector2 = fz.get("pos_xz", Vector2.ZERO)
		var fz_y: float = float(fz.get("y", 0.0))
		var radius: float = float(fz.get("radius", 20.0))
		var rel: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, fz_xz, world_size)
		if absf(rel.x) > 96.0 or absf(rel.y) > 96.0:
			continue

		if not _ash_started:
			_ash_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			_ash_started = true
		if not _ember_started:
			_ember_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			_ember_started = true

		# Warm flickering amber OmniLight3D illuminating the 20u FlareZone
		var light := _acquire_light()
		var flicker: float = 0.86 + 0.14 * sin(_time_sec * 9.5 + float(z_idx) * 2.7)
		light.global_position = Vector3(cam_focus_xz.x + rel.x, fz_y + 2.6, cam_focus_xz.y + rel.y)
		light.light_color = Color(1.0, 0.56, 0.16)
		light.light_energy = 2.6 * flicker
		light.omni_range = radius * 0.95

		# 1. Raining charred ash ribbons (36 per zone)
		for k in range(36):
			var seed_v: float = float(z_idx * 97 + k * 29)
			var ang: float = fmod(seed_v * 2.39996, TAU)
			var r_frac: float = sqrt((float(k) + 0.4) / 36.0)
			var rad: float = radius * 0.90 * r_frac
			var fall_speed: float = 0.14 + 0.09 * fmod(seed_v * 0.37, 1.0)
			var fall_t: float = fposmod(_time_sec * fall_speed + fmod(seed_v * 0.19, 1.0), 1.0)
			var ox: float = cos(ang) * rad + sin(_time_sec * 1.15 + seed_v) * 0.65
			var oz: float = sin(ang) * rad + cos(_time_sec * 0.95 + seed_v * 1.3) * 0.65
			var gy: float = sim.get_liquid_surface(fz_xz.x + ox, fz_xz.y + oz)
			var py: float = gy + 0.14 + (1.0 - fall_t) * 10.2
			var env_a: float = smoothstep(0.0, 0.12, fall_t) * (1.0 - smoothstep(0.86, 1.0, fall_t))

			var yaw: float = _time_sec * (1.4 + fmod(seed_v, 1.2)) + seed_v
			var pit: float = _time_sec * (1.9 + fmod(seed_v * 0.7, 1.5)) + seed_v * 2.1
			var long_ax := Vector3(cos(yaw) * cos(pit), sin(pit), sin(yaw) * cos(pit))
			var ref := Vector3.UP if absf(long_ax.y) < 0.9 else Vector3.RIGHT
			var wide_ax := long_ax.cross(ref).normalized()

			var half_len: float = 0.22 + 0.10 * fmod(seed_v * 0.53, 1.0)
			var half_wid: float = half_len * 0.30
			var ctr := Vector3(cam_focus_xz.x + rel.x + ox, py, cam_focus_xz.y + rel.y + oz)
			var p0 := ctr - long_ax * half_len - wide_ax * half_wid
			var p1 := ctr + long_ax * half_len - wide_ax * (half_wid * 0.55)
			var p2 := ctr + long_ax * half_len + wide_ax * (half_wid * 0.55)
			var p3 := ctr - long_ax * half_len + wide_ax * half_wid
			var vc := Color(1.0, 1.0, 1.0, env_a)

			_ash_mesh.surface_set_color(vc); _ash_mesh.surface_set_uv(Vector2(0.0, 0.0)); _ash_mesh.surface_add_vertex(p0)
			_ash_mesh.surface_set_color(vc); _ash_mesh.surface_set_uv(Vector2(0.0, 1.0)); _ash_mesh.surface_add_vertex(p1)
			_ash_mesh.surface_set_color(vc); _ash_mesh.surface_set_uv(Vector2(1.0, 1.0)); _ash_mesh.surface_add_vertex(p2)
			_ash_mesh.surface_set_color(vc); _ash_mesh.surface_set_uv(Vector2(0.0, 0.0)); _ash_mesh.surface_add_vertex(p0)
			_ash_mesh.surface_set_color(vc); _ash_mesh.surface_set_uv(Vector2(1.0, 1.0)); _ash_mesh.surface_add_vertex(p2)
			_ash_mesh.surface_set_color(vc); _ash_mesh.surface_set_uv(Vector2(1.0, 0.0)); _ash_mesh.surface_add_vertex(p3)

		# 2. Ground-resting smoldering coal embers (36 per zone)
		for k in range(36):
			var seed_v: float = float(z_idx * 131 + k * 23)
			var ang: float = fmod(seed_v * 2.39996 + 0.8, TAU)
			var r_frac: float = sqrt((float(k) + 0.5) / 36.0)
			var rad: float = radius * 0.86 * r_frac
			var ox: float = cos(ang) * rad
			var oz: float = sin(ang) * rad
			var gy: float = sim.get_liquid_surface(fz_xz.x + ox, fz_xz.y + oz)
			var shard_yaw: float = fmod(seed_v * 1.618, TAU)
			var t1 := Vector3(cos(shard_yaw), 0.0, sin(shard_yaw))
			var t2 := Vector3(-t1.z, 0.0, t1.x)
			var half_len: float = 0.22 + 0.14 * fmod(seed_v * 0.41, 1.0)
			var half_wid: float = half_len * 0.42
			var ctr := Vector3(cam_focus_xz.x + rel.x + ox, gy + 0.08, cam_focus_xz.y + rel.y + oz)
			var p0 := ctr - t1 * half_len - t2 * half_wid
			var p1 := ctr + t1 * half_len - t2 * half_wid
			var p2 := ctr + t1 * half_len + t2 * half_wid
			var p3 := ctr - t1 * half_len + t2 * half_wid
			var vc := Color(1.0, 1.0, 1.0, 0.95)

			_ember_mesh.surface_set_color(vc); _ember_mesh.surface_set_uv(Vector2(0.0, 0.0)); _ember_mesh.surface_add_vertex(p0)
			_ember_mesh.surface_set_color(vc); _ember_mesh.surface_set_uv(Vector2(1.0, 0.0)); _ember_mesh.surface_add_vertex(p1)
			_ember_mesh.surface_set_color(vc); _ember_mesh.surface_set_uv(Vector2(1.0, 1.0)); _ember_mesh.surface_add_vertex(p2)
			_ember_mesh.surface_set_color(vc); _ember_mesh.surface_set_uv(Vector2(0.0, 0.0)); _ember_mesh.surface_add_vertex(p0)
			_ember_mesh.surface_set_color(vc); _ember_mesh.surface_set_uv(Vector2(1.0, 1.0)); _ember_mesh.surface_add_vertex(p2)
			_ember_mesh.surface_set_color(vc); _ember_mesh.surface_set_uv(Vector2(0.0, 1.0)); _ember_mesh.surface_add_vertex(p3)

	if _ash_started:
		_ash_mesh.surface_end()
		_ash_started = false
	if _ember_started:
		_ember_mesh.surface_end()
		_ember_started = false


func _render_explosions(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	viewer_id: int,
	fog_enabled: bool,
	explosions: Array
) -> void:
	for ex in explosions:
		var pos: Vector3 = ex.get("pos", Vector3.ZERO)
		if fog_enabled and sim.get_visibility_at(viewer_id, pos.x, pos.z) < 0.25:
			continue
		var rel: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(pos.x, pos.z), world_size)
		if absf(rel.x) > 96.0 or absf(rel.y) > 96.0:
			continue
		var age: float = float(ex.get("age", 0.0))
		var dur: float = maxf(0.01, float(ex.get("duration", 0.5)))
		var t: float = clampf(age / dur, 0.0, 1.0)
		var rad: float = maxf(0.25, float(ex.get("radius", 2.0)) * pow(t, 0.45))
		var col: Color = ex.get("color", Color(1.0, 0.55, 0.16))
		var fade: float = 1.0 - t

		var mi := _acquire_explosion_mesh()
		mi.global_position = Vector3(cam_focus_xz.x + rel.x, pos.y, cam_focus_xz.y + rel.y)
		mi.scale = Vector3.ONE * rad
		if mi.material_override is ShaderMaterial:
			(mi.material_override as ShaderMaterial).set_shader_parameter("u_color", Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, fade * 0.72))
		elif mi.material_override is StandardMaterial3D:
			(mi.material_override as StandardMaterial3D).albedo_color = Color(col.r * 1.8, col.g * 1.8, col.b * 1.8, fade * 0.72)

		var light := _acquire_light()
		light.global_position = Vector3(cam_focus_xz.x + rel.x, pos.y + 1.5, cam_focus_xz.y + rel.y)
		light.light_color = col
		light.light_energy = fade * 5.2
		light.omni_range = maxf(6.0, float(ex.get("radius", 2.0)) * 3.2)


## Attaches a smooth, steady bright-from-within solar glow inside a real 3D Spike.tscn / SpikeIronworks.tscn
## model (no outward electricity arcs, no harsh flash quad) so the gimbal & lenses stay crisp and readable.
func attach_spike_inner_glow(root_n: Node3D) -> void:
	if root_n == null or not is_instance_valid(root_n):
		return
	# 1. Smooth incandescent solar nucleus nested strictly inside the containment cage (R=0.215 < gimbal R=0.38)
	var core := MeshInstance3D.new()
	core.name = "CoreOrb"
	core.mesh = _sphere_mesh
	core.scale = Vector3.ONE * 0.215
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(2.3, 2.6, 3.0, 1.0)
	core.material_override = cmat
	root_n.add_child(core)

	# 2. Soft translucent additive inner glow aura tucked inside the gimbal ribs (radiates cleanly through lenses)
	var corona := MeshInstance3D.new()
	corona.name = "InnerCorona"
	corona.mesh = _sphere_mesh
	corona.scale = Vector3.ONE * 0.285
	corona.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var gmat := StandardMaterial3D.new()
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	gmat.albedo_color = Color(0.78, 0.92, 1.0, 0.42)
	corona.material_override = gmat
	root_n.add_child(corona)

	# 3. Smooth bright internal OmniLight3D radiating solar light onto the gimbal & lunar regolith below
	var light := OmniLight3D.new()
	light.name = "SolarLight"
	light.light_color = Color(0.86, 0.96, 1.0)
	light.light_energy = 5.4
	light.omni_range = 19.0
	light.omni_attenuation = 1.20
	light.light_volumetric_fog_energy = 1.65
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 72.0
	light.distance_fade_length = 24.0
	root_n.add_child(light)

	root_n.set_meta("_orb_core", core)
	root_n.set_meta("_orb_corona", corona)
	root_n.set_meta("_orb_light", light)
	root_n.set_meta("_orb_has_model", true)


## Creates a Precision 4K Sci-Fi Solar Flare orb for in-flight Spike projectiles.
func create_spike_orb_visual() -> Node3D:
	var root_n := Node3D.new()
	root_n.name = "SpikeOrbVisual"

	# 1. Camera-facing additive 4K solar flare (tight white-cyan core + razor anamorphic streak + prism rings)
	var flare := MeshInstance3D.new()
	flare.name = "StarburstFlare"
	flare.mesh = _spike_quad_mesh if _spike_quad_mesh != null else QuadMesh.new()
	flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare.scale = Vector3(6.2, 4.2, 1.0)
	if _spike_starburst_shader != null:
		var smat := ShaderMaterial.new()
		smat.shader = _spike_starburst_shader
		smat.set_shader_parameter("u_intensity", 2.85)
		smat.set_shader_parameter("u_flash_alpha", 1.0)
		smat.set_shader_parameter("u_spin_speed", 0.95)
		smat.set_shader_parameter("u_burst_expand", 0.0)
		smat.set_shader_parameter("u_seed", fmod(absf(float(root_n.get_instance_id()) * 0.317), 10.0))
		flare.material_override = smat
	root_n.add_child(flare)

	# 2. Tight incandescent electric white-cyan star nucleus
	var core := MeshInstance3D.new()
	core.name = "CoreOrb"
	core.mesh = _sphere_mesh
	core.scale = Vector3.ONE * 0.26
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(2.8, 3.6, 4.0, 1.0)
	core.material_override = cmat
	root_n.add_child(core)

	# 3. Crackling high-voltage blue-white plasma tendrils whipping off the orb in flight
	var arcs_im := ImmediateMesh.new()
	var arcs := MeshInstance3D.new()
	arcs.name = "CrackleArcs"
	arcs.mesh = arcs_im
	arcs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var amat := StandardMaterial3D.new()
	amat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	amat.vertex_color_use_as_albedo = true
	amat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	amat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	amat.cull_mode = BaseMaterial3D.CULL_DISABLED
	arcs.material_override = amat
	root_n.add_child(arcs)

	# 4. Crisp electric white-cyan OmniLight3D illuminating terrain below (shadowless for 4K 120FPS+)
	var light := OmniLight3D.new()
	light.name = "SolarLight"
	light.light_color = Color(0.76, 0.95, 1.0)
	light.light_energy = 7.2
	light.omni_range = 24.0
	light.omni_attenuation = 1.15
	light.light_volumetric_fog_energy = 1.65
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 72.0
	light.distance_fade_length = 24.0
	root_n.add_child(light)
	root_n.set_meta("_orb_flare", flare)
	root_n.set_meta("_orb_core", core)
	root_n.set_meta("_orb_light", light)
	root_n.set_meta("_orb_arcs_im", arcs_im)
	root_n.set_meta("_orb_arc_step", -1)

	return root_n


## Animates an in-flight Spike orb created by create_spike_orb_visual().
func update_spike_orb_visual(node: Node3D, _dt: float, time_sec: float = -1.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	var t: float = time_sec if time_sec >= 0.0 else _time_sec
	var strobe: float = 0.85 + 0.15 * sin(t * 26.0) * cos(t * 14.3)
	var pulse: float = 0.92 + 0.12 * sin(t * 12.5)

	var has_model: bool = bool(node.get_meta("_orb_has_model", false))
	if has_model:
		var m_node := node.get_node_or_null("Mesh") as Node3D
		if m_node != null:
			m_node.rotate_y(_dt * 3.2)
			m_node.rotate_x(_dt * 1.8)
		var smooth_breathe: float = 0.5 + 0.5 * sin(t * 4.2)
		var core_m := (node.get_meta("_orb_core") if node.has_meta("_orb_core") else node.get_node_or_null("CoreOrb")) as MeshInstance3D
		if core_m != null:
			core_m.scale = Vector3.ONE * (0.208 + 0.014 * smooth_breathe)
		var corona_m := (node.get_meta("_orb_corona") if node.has_meta("_orb_corona") else node.get_node_or_null("InnerCorona")) as MeshInstance3D
		if corona_m != null:
			corona_m.scale = Vector3.ONE * (0.275 + 0.025 * smooth_breathe)
		var light_m := (node.get_meta("_orb_light") if node.has_meta("_orb_light") else node.get_node_or_null("SolarLight")) as OmniLight3D
		if light_m != null:
			light_m.light_energy = 5.0 + 0.65 * smooth_breathe
		return

	var flare := (node.get_meta("_orb_flare") if node.has_meta("_orb_flare") else node.get_node_or_null("StarburstFlare")) as MeshInstance3D
	if flare != null:
		var sx: float = 6.0 * pulse + 0.85 * strobe
		var sy: float = 4.0 * pulse + 0.45 * strobe
		flare.scale = Vector3(sx, sy, 1.0)

	var core := (node.get_meta("_orb_core") if node.has_meta("_orb_core") else node.get_node_or_null("CoreOrb")) as MeshInstance3D
	if core != null:
		core.scale = Vector3.ONE * (0.24 + 0.05 * strobe)

	var light := (node.get_meta("_orb_light") if node.has_meta("_orb_light") else node.get_node_or_null("SolarLight")) as OmniLight3D
	if light != null:
		light.light_energy = 6.2 + 2.6 * strobe

	var im := (node.get_meta("_orb_arcs_im") if node.has_meta("_orb_arcs_im") else null) as ImmediateMesh
	if im != null:
		var arc_step: int = int(floor(t * 24.0))
		if arc_step == int(node.get_meta("_orb_arc_step", -1)):
			return
		node.set_meta("_orb_arc_step", arc_step)
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		var col_mid := Color(0.92, 0.99, 1.0, 1.0)
		var col_tip := Color(0.28, 0.78, 1.0, 0.95)
		for k in range(6):
			var seed_k: float = float(k) * 1.93 + float(arc_step) * 0.71
			var az: float = fmod(seed_k * 2.39996 + t * 4.2, TAU)
			var el: float = sin(seed_k * 3.17 + t * 5.6) * 0.90
			var reach: float = 1.05 + 0.65 * absf(sin(seed_k * 4.1 + t * 9.5))
			var dir := Vector3(cos(az) * cos(el), sin(el), sin(az) * cos(el)).normalized()
			var ref := Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT
			var u_ax := dir.cross(ref).normalized()
			var v_ax := u_ax.cross(dir).normalized()
			var prev := Vector3.ZERO
			for s in range(1, 6):
				var frac: float = float(s) / 5.0
				var jit: float = sin(frac * PI) * 0.28
				var j1: float = sin(seed_k * 13.7 + float(s) * 5.3 + t * 42.0) * jit
				var j2: float = cos(seed_k * 17.1 - float(s) * 7.1 + t * 35.0) * jit
				var cur := dir * (reach * frac) + u_ax * j1 + v_ax * j2
				var c0 := col_mid.lerp(col_tip, float(s - 1) / 5.0)
				var c1 := col_mid.lerp(col_tip, frac)
				im.surface_set_color(c0); im.surface_add_vertex(prev)
				im.surface_set_color(c1); im.surface_add_vertex(cur)
				prev = cur
		im.surface_end()


## Spawns a Precision 4K blinding white-cyan solar flash detonation + expanding optical shock-ring + chain bolts.
func spawn_spike_impact_burst(world_pos: Vector3, chain_targets: Array = []) -> void:
	if _spike_burst_root == null:
		return
	var flare := MeshInstance3D.new()
	flare.mesh = _spike_quad_mesh if _spike_quad_mesh != null else QuadMesh.new()
	flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare.scale = Vector3(3.2, 2.4, 1.0)
	var smat: ShaderMaterial = null
	if _spike_starburst_shader != null:
		smat = ShaderMaterial.new()
		smat.shader = _spike_starburst_shader
		smat.set_shader_parameter("u_intensity", 4.2)
		smat.set_shader_parameter("u_flash_alpha", 1.0)
		smat.set_shader_parameter("u_spin_speed", 2.2)
		smat.set_shader_parameter("u_burst_expand", 0.10)
		smat.set_shader_parameter("u_seed", fmod(_time_sec * 3.7, 10.0))
		flare.material_override = smat
	_spike_burst_root.add_child(flare)
	flare.global_position = world_pos + Vector3(0.0, 0.55, 0.0)

	_spike_bursts.append({
		"node": flare,
		"mat": smat,
		"pos": world_pos + Vector3(0.0, 0.55, 0.0),
		"targets": chain_targets.duplicate(),
		"age": 0.0,
		"duration": 0.55,
	})


func _update_spike_bursts(delta: float, world_size: float) -> void:
	if _spike_bursts.is_empty():
		return
	var keep: Array[Dictionary] = []
	for b in _spike_bursts:
		var age: float = float(b["age"]) + delta
		var dur: float = float(b["duration"])
		var node := b["node"] as MeshInstance3D
		if age >= dur or node == null or not is_instance_valid(node):
			if node != null and is_instance_valid(node):
				node.queue_free()
			continue
		b["age"] = age
		var t: float = clampf(age / dur, 0.0, 1.0)
		var env: float = sin(minf(t * 2.8, 1.0) * PI * 0.5) * pow(1.0 - t, 1.35)
		var sc: float = lerpf(2.8, 12.2, pow(t, 0.42)) * (1.0 - t * 0.22)
		node.scale = Vector3(maxf(0.2, sc * 1.25), maxf(0.2, sc), 1.0)
		var smat := b["mat"] as ShaderMaterial
		if smat != null:
			smat.set_shader_parameter("u_flash_alpha", clampf(env * 1.45, 0.0, 1.0))
			smat.set_shader_parameter("u_burst_expand", clampf(0.10 + t * 0.82, 0.10, 0.90))

		var origin: Vector3 = b["pos"]
		var light := _acquire_light()
		light.global_position = origin + Vector3(0.0, 1.4, 0.0)
		light.light_color = Color(0.76, 0.95, 1.0)
		light.light_energy = 13.5 * env
		light.omni_range = 28.0
		light.omni_attenuation = 1.10

		var targets: Array = b["targets"]
		if t < 0.72 and not targets.is_empty():
			var arc_col := Color(0.92, 0.99, 1.0, clampf((1.0 - t / 0.72) * 1.2, 0.0, 1.0))
			var cyan_col := Color(0.32, 0.84, 1.0, arc_col.a * 0.90)
			for idx in range(targets.size()):
				var tgt := targets[idx] as Vector3
				_draw_electric_arc(_line_mesh, origin, tgt, arc_col, float(idx) * 3.7 + age * 8.0, world_size)
				_draw_electric_arc(_line_mesh, origin, tgt, cyan_col, float(idx) * 5.1 - age * 6.0, world_size)
		keep.append(b)
	_spike_bursts = keep


## Spawns a burst of 32 tiny glowing micro-repair spider bots that explode outward and swarm nearby buildings.
func spawn_repair_bot_swarm(world_pos: Vector3, team_color: Color, target_positions: Array = []) -> void:
	if _repair_swarm_root == null or _repair_bot_mesh == null:
		return
	const BOT_COUNT: int = 32
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _repair_bot_mesh
	mm.instance_count = BOT_COUNT

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "RepairBotSwarm"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(world_pos - Vector3(8.0, 4.0, 8.0), Vector3(16.0, 10.0, 16.0))
	_repair_swarm_root.add_child(mmi)

	var bots: Array[Dictionary] = []
	var tgt_count: int = target_positions.size()
	for i in range(BOT_COUNT):
		var ang: float = (float(i) / float(BOT_COUNT)) * TAU + sin(float(i) * 3.17 + _time_sec) * 0.24
		var spd: float = 2.2 + fmod(float(i) * 0.6180339, 1.0) * 2.8
		var up_v: float = 1.6 + fmod(float(i) * 0.381966, 1.0) * 2.4
		var has_tgt: bool = tgt_count > 0
		var tgt_p: Vector3 = (target_positions[i % tgt_count] as Vector3) if has_tgt else (world_pos + Vector3(cos(ang) * (1.2 + spd * 0.42), 0.14, sin(ang) * (1.2 + spd * 0.42)))
		bots.append({
			"vel": Vector3(cos(ang) * spd, up_v, sin(ang) * spd),
			"target": tgt_p,
			"has_tgt": has_tgt,
			"orbit_ang": ang,
			"orbit_r": 0.42 + fmod(float(i) * 0.291, 1.0) * 0.68,
			"orbit_h": -0.20 + fmod(float(i) * 0.473, 1.0) * 0.92,
			"orbit_spd": (3.2 + fmod(float(i) * 0.71, 1.0) * 4.0) * (1.0 if (i % 2 == 0) else -1.0),
			"phase": float(i) * 0.91,
		})

	_repair_swarms.append({
		"node": mmi,
		"mm": mm,
		"origin": world_pos + Vector3(0.0, 0.24, 0.0),
		"color": team_color.lerp(Color(0.32, 1.0, 0.64, 1.0), 0.48),
		"targets": target_positions.duplicate(),
		"bots": bots,
		"age": 0.0,
		"duration": 1.95,
	})


func _update_repair_swarms(delta: float, _world_size: float) -> void:
	if _repair_swarms.is_empty():
		return
	var keep: Array[Dictionary] = []
	for s in _repair_swarms:
		var age: float = float(s["age"]) + delta
		var dur: float = float(s["duration"])
		var mmi := s["node"] as MultiMeshInstance3D
		var mm := s["mm"] as MultiMesh
		if age >= dur or mmi == null or not is_instance_valid(mmi) or mm == null:
			if mmi != null and is_instance_valid(mmi):
				mmi.queue_free()
			continue
		s["age"] = age
		var t: float = clampf(age / dur, 0.0, 1.0)
		var origin: Vector3 = s["origin"]
		var col: Color = s["color"]
		var bots: Array = s["bots"]

		# Dynamic emerald-team burst glow at arrival point
		var burst_env: float = pow(maxf(0.0, 1.0 - t * 2.2), 1.4)
		if burst_env > 0.02:
			var light := _acquire_light()
			light.global_position = origin + Vector3(0.0, 0.65, 0.0)
			light.light_color = col
			light.light_energy = 5.5 * burst_env
			light.omni_range = 7.5
			light.omni_attenuation = 1.25

		var fade_sc: float = 1.0 if t < 0.78 else clampf((1.0 - t) / 0.22, 0.0, 1.0)
		for i in range(bots.size()):
			var bd: Dictionary = bots[i]
			var v0: Vector3 = bd["vel"]
			var tgt: Vector3 = bd["target"]
			var has_tgt: bool = bool(bd["has_tgt"])
			var phase: float = float(bd["phase"])

			# Phase 1: explosive outward ballistic scatter; Phase 2: swarm & weld onto building (or skitter on ground)
			var burst_t: float = minf(age, 0.42)
			var burst_p: Vector3 = origin + v0 * burst_t + Vector3(0.0, -4.8 * burst_t * burst_t, 0.0)
			burst_p.y = maxf(burst_p.y, origin.y - 0.14)

			var pos: Vector3 = burst_p
			var yaw: float = atan2(v0.x, v0.z)
			if age > 0.24:
				var swarm_u: float = clampf((age - 0.24) / 0.36, 0.0, 1.0)
				swarm_u = swarm_u * swarm_u * (3.0 - 2.0 * swarm_u)
				var ang: float = float(bd["orbit_ang"]) + age * float(bd["orbit_spd"])
				var rad: float = float(bd["orbit_r"])
				var hop: float = absf(sin(age * 16.0 + phase)) * (0.14 if has_tgt else 0.18)
				var dest: Vector3
				if has_tgt:
					dest = tgt + Vector3(cos(ang) * rad, float(bd["orbit_h"]) + hop, sin(ang) * rad)
				else:
					dest = tgt + Vector3(cos(ang) * (rad * 0.55), hop, sin(ang) * (rad * 0.55))
				pos = burst_p.lerp(dest, swarm_u)
				yaw = ang + PI * 0.5

			var sc_val: float = (0.75 + 0.35 * sin(age * 22.0 + phase)) * fade_sc
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * maxf(0.001, sc_val))
			mm.set_instance_transform(i, Transform3D(basis, pos))

			var spark: float = 1.0 if sin(age * 38.0 + phase * 2.1) > 0.65 else 0.0
			var bcol: Color = col.lerp(Color(0.88, 1.0, 0.96, 1.0), 0.30 + 0.65 * spark)
			mm.set_instance_color(i, bcol)

			# Crisp micro-welding spark flashes when swarming a building
			if has_tgt and age > 0.38 and t < 0.85 and spark > 0.5 and (i % 3 == 0):
				var sp_dir := Vector3(cos(phase + age * 29.0), 0.75, sin(phase - age * 23.0)) * 0.28
				_draw_line_seg(_line_mesh, pos, pos + sp_dir, Color(0.82, 1.0, 0.92, 0.92 * fade_sc), Color(col.r, col.g, col.b, 0.0))

		# Expanding subtle nanobot deployment ring on the ground
		if t < 0.65:
			var ring_t: float = t / 0.65
			var ring_r: float = lerpf(0.35, 2.75, pow(ring_t, 0.55))
			var ring_a: float = (1.0 - ring_t) * 0.72
			var rcol := Color(col.r, col.g, col.b, ring_a)
			var segs: int = 24
			for k in range(segs):
				var a0: float = (float(k) / float(segs)) * TAU
				var a1: float = (float(k + 1) / float(segs)) * TAU
				var p0 := Vector3(origin.x + cos(a0) * ring_r, origin.y + 0.08, origin.z + sin(a0) * ring_r)
				var p1 := Vector3(origin.x + cos(a1) * ring_r, origin.y + 0.08, origin.z + sin(a1) * ring_r)
				_draw_line_seg(_line_mesh, p0, p1, rcol, rcol)

		keep.append(s)
	_repair_swarms = keep


func _make_soft_puff_texture() -> ImageTexture:
	const SZ: int = 64
	var img := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	var half: float = float(SZ) * 0.5
	for y in range(SZ):
		var dy: float = (float(y) + 0.5 - half) / half
		for x in range(SZ):
			var dx: float = (float(x) + 0.5 - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			var a: float = clampf(pow(maxf(0.0, 1.0 - r), 2.15), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


func _init_weather_vfx() -> void:
	var puff_tex := _make_soft_puff_texture()

	# 1. Additive soft billboard pool (solar embers, meteor heads, cryo-geyser vapor, lightning coronas)
	var add_quad := QuadMesh.new()
	add_quad.size = Vector2(1.0, 1.0)
	var add_mat := StandardMaterial3D.new()
	add_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	add_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	add_mat.billboard_keep_scale = true
	add_mat.vertex_color_use_as_albedo = true
	add_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	add_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	add_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	add_mat.albedo_texture = puff_tex
	add_quad.material = add_mat

	_weather_add_mm = MultiMesh.new()
	_weather_add_mm.transform_format = MultiMesh.TRANSFORM_3D
	_weather_add_mm.use_colors = true
	_weather_add_mm.mesh = add_quad
	_weather_add_mm.instance_count = WEATHER_ADD_COUNT
	_weather_add_mm.visible_instance_count = 0

	_weather_add_mm_inst = MultiMeshInstance3D.new()
	_weather_add_mm_inst.name = "WeatherAddMM"
	_weather_add_mm_inst.multimesh = _weather_add_mm
	_weather_add_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_weather_add_mm_inst.custom_aabb = AABB(Vector3(-400.0, -32.0, -400.0), Vector3(800.0, 96.0, 800.0))
	add_child(_weather_add_mm_inst)

	# 2. Alpha-blended soft volumetric cloud/dust pool (storm_squall clouds, seismic dust puffs)
	var alpha_quad := QuadMesh.new()
	alpha_quad.size = Vector2(1.0, 1.0)
	var alpha_mat := StandardMaterial3D.new()
	alpha_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	alpha_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	alpha_mat.billboard_keep_scale = true
	alpha_mat.vertex_color_use_as_albedo = true
	alpha_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	alpha_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	alpha_mat.albedo_texture = puff_tex
	alpha_quad.material = alpha_mat

	_weather_alpha_mm = MultiMesh.new()
	_weather_alpha_mm.transform_format = MultiMesh.TRANSFORM_3D
	_weather_alpha_mm.use_colors = true
	_weather_alpha_mm.mesh = alpha_quad
	_weather_alpha_mm.instance_count = WEATHER_ALPHA_COUNT
	_weather_alpha_mm.visible_instance_count = 0

	_weather_alpha_mm_inst = MultiMeshInstance3D.new()
	_weather_alpha_mm_inst.name = "WeatherAlphaMM"
	_weather_alpha_mm_inst.multimesh = _weather_alpha_mm
	_weather_alpha_mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_weather_alpha_mm_inst.custom_aabb = AABB(Vector3(-400.0, -32.0, -400.0), Vector3(800.0, 96.0, 800.0))
	add_child(_weather_alpha_mm_inst)

	# 3. Additive line layer for meteor trails, sky-to-ground lightning bolts, quake rings & geyser filaments
	_weather_im = ImmediateMesh.new()
	var w_lmat := StandardMaterial3D.new()
	w_lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	w_lmat.vertex_color_use_as_albedo = true
	w_lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	w_lmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	w_lmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_weather_im_inst = MeshInstance3D.new()
	_weather_im_inst.name = "WeatherLines"
	_weather_im_inst.mesh = _weather_im
	_weather_im_inst.material_override = w_lmat
	_weather_im_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_weather_im_inst)

	# 4. Shadowless atmospheric flash/wash light (1 light total for 4K 120FPS+)
	_weather_light = OmniLight3D.new()
	_weather_light.name = "WeatherSkyLight"
	_weather_light.shadow_enabled = false
	_weather_light.omni_range = 68.0
	_weather_light.omni_attenuation = 0.78
	_weather_light.light_energy = 0.0
	_weather_light.visible = false
	add_child(_weather_light)

	_weather_seeds.clear()
	for i in range(WEATHER_ADD_COUNT):
		var fi: float = float(i)
		_weather_seeds.append(Vector4(
			fmod(fi * 0.6180339887, 1.0),
			fmod(fi * 0.7548776662, 1.0),
			fmod(fi * 0.3819660113 + 0.23, 1.0),
			0.65 + fmod(fi * 0.4321, 1.0) * 0.75
		))


func _parse_strike_points(raw_pts: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p in raw_pts:
		if p is Vector3:
			out.append(p as Vector3)
		elif p is Vector2:
			var v2 := p as Vector2
			out.append(Vector3(v2.x, 0.5, v2.y))
	return out


func _wrap_weather_pos(world_pt: Vector3, focus_world: Vector3) -> Vector3:
	var rel: Vector2 = GameSession.wrap_delta_2d(Vector2(focus_world.x, focus_world.z), Vector2(world_pt.x, world_pt.z), _last_world_size)
	return Vector3(focus_world.x + rel.x, world_pt.y, focus_world.z + rel.y)


func _weather_line(a: Vector3, b: Vector3, ca: Color, cb: Color) -> void:
	if not _weather_lines_started:
		_weather_im.surface_begin(Mesh.PRIMITIVE_LINES)
		_weather_lines_started = true
	_weather_im.surface_set_color(ca); _weather_im.surface_add_vertex(a)
	_weather_im.surface_set_color(cb); _weather_im.surface_add_vertex(b)


func _weather_ring(center: Vector3, radius: float, col: Color, segs: int = 24) -> void:
	for s in range(segs):
		var a0: float = (float(s) / float(segs)) * TAU
		var a1: float = (float(s + 1) / float(segs)) * TAU
		var p0 := center + Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1 := center + Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		_weather_line(p0, p1, col, col)


func _weather_bolt(a: Vector3, b: Vector3, col: Color, seed_v: float, t: float, amp: float = 1.35) -> void:
	var d: Vector3 = b - a
	var dlen: float = d.length()
	if dlen < 0.1:
		return
	var dir: Vector3 = d / dlen
	var ref: Vector3 = Vector3.RIGHT if absf(dir.y) > 0.9 else Vector3.UP
	var u_ax: Vector3 = dir.cross(ref).normalized()
	var v_ax: Vector3 = u_ax.cross(dir).normalized()
	var prev: Vector3 = a
	var steps: int = 10
	for s in range(1, steps + 1):
		var frac: float = float(s) / float(steps)
		var env: float = sin(frac * PI)
		var j1: float = sin(t * 42.0 + float(s) * 6.7 + seed_v) * amp * env
		var j2: float = cos(t * 35.0 - float(s) * 9.3 + seed_v * 1.4) * amp * env
		var cur: Vector3 = a.lerp(b, frac) + u_ax * j1 + v_ax * j2
		_weather_line(prev, cur, col, col)
		prev = cur


## Called once when a new cataclysmic weather event activates on a generation boundary.
func trigger_weather_event(weather: Dictionary) -> void:
	if weather.is_empty() or not bool(weather.get("active", false)):
		return
	_weather_last_kind = str(weather.get("fx_kind", "solar_flare"))
	_weather_strike_pts = _parse_strike_points(weather.get("strike_points", []))
	_weather_burst_age = 0.0
	_weather_fade = maxf(_weather_fade, 0.35)


## Called every frame to animate active 4K cataclysmic weather VFX (cleanly fades out when inactive).
func update_cataclysmic_weather(weather: Dictionary, focus_world: Vector3, dt: float, time_sec: float = -1.0, biome_id: int = 0) -> void:
	if _weather_add_mm == null or _weather_alpha_mm == null or _weather_im == null:
		return
	var is_active: bool = not weather.is_empty() and bool(weather.get("active", false))
	var t: float = time_sec if time_sec >= 0.0 else _time_sec
	if is_active:
		var incoming_kind: String = str(weather.get("fx_kind", _weather_last_kind))
		if not incoming_kind.is_empty():
			_weather_last_kind = incoming_kind
		var raw_pts: Array = weather.get("strike_points", [])
		if not raw_pts.is_empty():
			_weather_strike_pts = _parse_strike_points(raw_pts)
		_weather_fade = minf(1.0, _weather_fade + dt * 1.8)
	else:
		_weather_fade = maxf(0.0, _weather_fade - dt * 1.4)

	_weather_burst_age += dt
	_weather_im.clear_surfaces()

	if _weather_fade <= 0.005 or _weather_last_kind.is_empty():
		_weather_add_mm.visible_instance_count = 0
		_weather_alpha_mm.visible_instance_count = 0
		if _weather_light != null:
			_weather_light.visible = false
		return

	var add_used: int = 0
	var alpha_used: int = 0
	_weather_lines_started = false
	var span: float = 52.0
	var half_span: float = span * 0.5
	var burst_env: float = clampf(1.0 - _weather_burst_age / 2.6, 0.0, 1.0)
	var kind: String = _weather_last_kind

	# Prepare local wrapped strike positions (fallback to scenic offsets around focus if empty)
	var strikes: Array[Vector3] = []
	for sp in _weather_strike_pts:
		strikes.append(_wrap_weather_pos(sp, focus_world))
	if strikes.is_empty():
		strikes.append(focus_world + Vector3(-7.0, 0.6, -5.0))
		strikes.append(focus_world + Vector3(8.5, 0.6, 4.5))
		strikes.append(focus_world + Vector3(-3.0, 0.6, 9.0))

	if kind == "solar_flare":
		# Golden-white coronal sky wash + shimmering floating golden solar plasma embers
		var pulse: float = 0.78 + 0.22 * sin(t * 2.6) + 0.55 * burst_env
		if _weather_light != null:
			_weather_light.visible = true
			_weather_light.global_position = focus_world + Vector3(10.0, 22.0, -8.0)
			_weather_light.light_color = Color(1.0, 0.80, 0.36)
			_weather_light.light_energy = 3.2 * pulse * _weather_fade
		for i in range(48):
			var sd: Vector4 = _weather_seeds[i]
			var px: float = focus_world.x + (sd.x - 0.5) * span + sin(t * 0.9 * sd.w + float(i)) * 2.2
			var pz: float = focus_world.z + (sd.z - 0.5) * span + cos(t * 0.75 * sd.w + float(i) * 1.3) * 2.2
			var py: float = focus_world.y + 0.8 + fposmod(sd.y * 11.0 + t * (0.9 * sd.w), 11.0)
			var tw: float = 0.55 + 0.45 * sin(t * 4.2 + float(i) * 2.1)
			var sc: float = (0.38 + 0.52 * sd.w) * (0.8 + 0.4 * burst_env)
			var col := Color(1.0, 0.84, 0.38).lerp(Color(1.0, 0.97, 0.82), tw * 0.6)
			_weather_add_mm.set_instance_transform(add_used, Transform3D(Basis().scaled(Vector3.ONE * sc), Vector3(px, py, pz)))
			_weather_add_mm.set_instance_color(add_used, Color(col.r, col.g, col.b, (0.34 + 0.36 * tw) * _weather_fade))
			add_used += 1
		if burst_env > 0.05:
			var r_flare: float = lerpf(4.0, 26.0, 1.0 - burst_env)
			_weather_ring(focus_world + Vector3(0.0, 3.5, 0.0), r_flare, Color(1.0, 0.86, 0.42, burst_env * 0.65), 32)

	elif kind == "meteor_shower":
		# Fiery diagonal incandescent meteor streaks onto strike_points + glowing impact ember rings
		var flash_e: float = 0.0
		var flash_pos: Vector3 = focus_world + Vector3(0.0, 12.0, 0.0)
		var meteor_cnt: int = mini(strikes.size(), 5)
		for m in range(meteor_cnt):
			var tgt: Vector3 = strikes[m]
			var cyc: float = fposmod(t * 0.52 + float(m) * 0.23, 1.0)
			var start_p: Vector3 = tgt + Vector3(-16.0, 26.0, -11.0)
			if cyc < 0.52:
				var fall_u: float = cyc / 0.52
				var head: Vector3 = start_p.lerp(tgt, fall_u)
				var tail: Vector3 = start_p.lerp(tgt, maxf(0.0, fall_u - 0.24))
				var c_head := Color(1.0, 0.94, 0.72, _weather_fade)
				var c_tail := Color(1.0, 0.36, 0.06, 0.0)
				_weather_line(head, tail, c_head, c_tail)
				_weather_line(head + Vector3(0.14, 0.0, 0.0), tail + Vector3(0.05, 0.15, 0.0), Color(1.0, 0.62, 0.16, _weather_fade * 0.8), c_tail)
				if add_used < WEATHER_ADD_COUNT:
					_weather_add_mm.set_instance_transform(add_used, Transform3D(Basis().scaled(Vector3.ONE * 2.1), head))
					_weather_add_mm.set_instance_color(add_used, Color(1.0, 0.76, 0.28, 0.92 * _weather_fade))
					add_used += 1
			else:
				var imp_u: float = (cyc - 0.52) / 0.48
				var imp_fade: float = (1.0 - imp_u) * _weather_fade
				var r_imp: float = lerpf(0.6, 5.2, pow(imp_u, 0.55))
				_weather_ring(tgt + Vector3(0.0, 0.35, 0.0), r_imp, Color(1.0, 0.56, 0.14, imp_fade * 0.85), 20)
				if add_used < WEATHER_ADD_COUNT:
					var sc_b: float = lerpf(3.4, 0.6, imp_u)
					_weather_add_mm.set_instance_transform(add_used, Transform3D(Basis().scaled(Vector3.ONE * sc_b), tgt + Vector3(0.0, 0.8, 0.0)))
					_weather_add_mm.set_instance_color(add_used, Color(1.0, 0.64, 0.20, imp_fade * 0.85))
					add_used += 1
				if imp_fade * 5.5 > flash_e:
					flash_e = imp_fade * 5.5
					flash_pos = tgt + Vector3(0.0, 3.5, 0.0)
		if _weather_light != null:
			_weather_light.visible = flash_e > 0.05
			_weather_light.global_position = flash_pos
			_weather_light.light_color = Color(1.0, 0.58, 0.18)
			_weather_light.light_energy = flash_e

	elif kind == "storm_squall":
		# Soft billowing volumetric dust/frost/mist clouds (biome-tinted, ZERO rigid sticks)
		var cloud_col := Color(0.76, 0.82, 0.90) # Luna/rocky mist
		if biome_id == 1: # Mars rust dust
			cloud_col = Color(0.86, 0.48, 0.30)
		elif biome_id == 3 or biome_id == 6 or biome_id == 9: # Titan/Io/Venus amber-copper mist
			cloud_col = Color(0.88, 0.66, 0.36)
		elif biome_id == 2 or biome_id == 4 or biome_id == 7 or biome_id == 12: # Europa/Triton/Enceladus/Pluto cryo frost
			cloud_col = Color(0.66, 0.88, 1.0)
		for i in range(44):
			var sd: Vector4 = _weather_seeds[i]
			var drift_x: float = fposmod(sd.x * span + t * (4.6 * sd.w) - focus_world.x + half_span, span) - half_span
			var drift_z: float = fposmod(sd.z * span + t * (2.4 * sd.w) - focus_world.z + half_span, span) - half_span
			var py: float = focus_world.y + 1.8 + sd.y * 6.5 + sin(t * 1.1 + float(i)) * 0.55
			var edge: float = (1.0 - smoothstep(half_span * 0.68, half_span, absf(drift_x))) * (1.0 - smoothstep(half_span * 0.68, half_span, absf(drift_z)))
			var sc: float = lerpf(5.8, 11.5, sd.w - 0.65)
			var a: float = (0.11 + 0.09 * sin(t * 1.6 + float(i))) * edge * _weather_fade
			_weather_alpha_mm.set_instance_transform(alpha_used, Transform3D(Basis().scaled(Vector3.ONE * sc), Vector3(focus_world.x + drift_x, py, focus_world.z + drift_z)))
			_weather_alpha_mm.set_instance_color(alpha_used, Color(cloud_col.r, cloud_col.g, cloud_col.b, a))
			alpha_used += 1
		if _weather_light != null:
			_weather_light.visible = true
			_weather_light.global_position = focus_world + Vector3(0.0, 18.0, 0.0)
			_weather_light.light_color = cloud_col
			_weather_light.light_energy = 1.25 * _weather_fade

	elif kind == "lightning_storm":
		# Dramatic high-voltage jagged forked sky-to-ground lightning bolts onto strike_points + sky flash
		var flash_e: float = 0.0
		var flash_pos: Vector3 = focus_world + Vector3(0.0, 16.0, 0.0)
		var bolt_cnt: int = mini(strikes.size(), 4)
		for b in range(bolt_cnt):
			var tgt: Vector3 = strikes[b]
			var cyc: float = fposmod(t * 0.78 + float(b) * 0.27, 1.0)
			if cyc < 0.42:
				var snap: float = (1.0 - cyc / 0.42) * _weather_fade
				var sky_top: Vector3 = tgt + Vector3(sin(float(b) * 2.1) * 3.5, 26.0, cos(float(b) * 1.7) * 3.5)
				_weather_bolt(sky_top, tgt, Color(0.95, 0.98, 1.0, snap), float(b) * 7.3 + floor(t * 16.0), t, 1.65)
				_weather_bolt(sky_top + Vector3(0.18, 0.0, 0.12), tgt, Color(0.54, 0.78, 1.0, snap * 0.90), float(b) * 11.1 + floor(t * 16.0) + 3.0, t, 2.25)
				# Dual forked side branches
				var mid_p1: Vector3 = sky_top.lerp(tgt, 0.42)
				var mid_p2: Vector3 = sky_top.lerp(tgt, 0.64)
				_weather_bolt(mid_p1, tgt + Vector3(3.4, 2.2, -2.6), Color(0.56, 0.78, 1.0, snap * 0.72), float(b) * 5.5, t, 1.35)
				_weather_bolt(mid_p2, tgt + Vector3(-2.8, 1.6, 2.4), Color(0.68, 0.56, 1.0, snap * 0.65), float(b) * 8.9, t, 1.15)
				_weather_ring(tgt + Vector3(0.0, 0.35, 0.0), lerpf(0.8, 4.2, cyc / 0.42), Color(0.65, 0.88, 1.0, snap * 0.8), 18)
				if add_used < WEATHER_ADD_COUNT:
					_weather_add_mm.set_instance_transform(add_used, Transform3D(Basis().scaled(Vector3.ONE * 3.8 * snap), tgt + Vector3(0.0, 0.9, 0.0)))
					_weather_add_mm.set_instance_color(add_used, Color(0.70, 0.88, 1.0, snap * 0.95))
					add_used += 1
				if snap * 8.5 > flash_e:
					flash_e = snap * 8.5
					flash_pos = tgt + Vector3(0.0, 12.0, 0.0)
		if _weather_light != null:
			_weather_light.visible = flash_e > 0.05
			_weather_light.global_position = flash_pos
			_weather_light.light_color = Color(0.68, 0.84, 1.0)
			_weather_light.light_energy = flash_e

	elif kind == "seismic_quake":
		# Expanding dusty ground-fracture shockwave rings + rising regolith dust puffs
		var quake_cnt: int = mini(strikes.size(), 4)
		for q in range(quake_cnt):
			var ctr: Vector3 = strikes[q]
			var cyc: float = fposmod(t * 0.65 + float(q) * 0.27, 1.0)
			var r_q: float = lerpf(1.2, 9.5, cyc)
			var q_a: float = (1.0 - cyc) * 0.75 * _weather_fade
			_weather_ring(ctr + Vector3(0.0, 0.28, 0.0), r_q, Color(1.0, 0.72, 0.42, q_a), 24)
			_weather_ring(ctr + Vector3(0.0, 0.28, 0.0), r_q * 0.62, Color(0.88, 0.56, 0.30, q_a * 0.6), 18)
			for p in range(8):
				if alpha_used >= WEATHER_ALPHA_COUNT:
					break
				var ang: float = (float(p) / 8.0) * TAU + float(q) * 1.1
				var px: float = ctr.x + cos(ang) * r_q * 0.75
				var pz: float = ctr.z + sin(ang) * r_q * 0.75
				var py: float = ctr.y + 0.4 + cyc * 3.4
				var sc_d: float = lerpf(1.8, 4.8, cyc)
				_weather_alpha_mm.set_instance_transform(alpha_used, Transform3D(Basis().scaled(Vector3.ONE * sc_d), Vector3(px, py, pz)))
				_weather_alpha_mm.set_instance_color(alpha_used, Color(0.58, 0.54, 0.50, (1.0 - cyc) * 0.24 * _weather_fade))
				alpha_used += 1
		if _weather_light != null:
			_weather_light.visible = true
			_weather_light.global_position = focus_world + Vector3(0.0, 8.0, 0.0)
			_weather_light.light_color = Color(1.0, 0.64, 0.34)
			_weather_light.light_energy = (1.1 + 0.5 * absf(sin(t * 14.0))) * _weather_fade

	elif kind == "cryo_geyser":
		# Tall luminous icy-cyan / violet plasma-vapor geyser columns erupting skyward from strike_points
		var gey_cnt: int = mini(strikes.size(), 3)
		for g in range(gey_cnt):
			var base_p: Vector3 = strikes[g]
			var pulse_g: float = 0.85 + 0.15 * sin(t * 3.4 + float(g) * 1.9)
			var col_h: float = 13.5 * pulse_g
			# Luminous vertical core filaments
			for f in range(3):
				var fa: float = t * 2.4 + float(f) * (TAU / 3.0) + float(g)
				var off_b := Vector3(cos(fa) * 0.45, 0.2, sin(fa) * 0.45)
				var off_t := Vector3(cos(fa + 1.2) * 1.15, col_h, sin(fa + 1.2) * 1.15)
				_weather_line(base_p + off_b, base_p + off_t, Color(0.52, 0.94, 1.0, 0.82 * _weather_fade), Color(0.62, 0.44, 1.0, 0.0))
			# Shimmering concentric mist rings rising up the column
			for r_idx in range(3):
				var ru: float = fposmod(t * 0.55 + float(r_idx) / 3.0 + float(g) * 0.19, 1.0)
				var ry: float = base_p.y + 0.5 + ru * col_h * 0.85
				var rad_r: float = lerpf(0.95, 2.85, ru)
				_weather_ring(Vector3(base_p.x, ry, base_p.z), rad_r, Color(0.44, 0.92, 1.0, sin(ru * PI) * 0.72 * _weather_fade), 20)
			# Rising glowing vapor plumes stacked along the geyser column
			for k in range(16):
				if add_used >= WEATHER_ADD_COUNT:
					break
				var ku: float = fposmod(t * 0.72 + float(k) / 16.0 + float(g) * 0.31, 1.0)
				var ang_k: float = float(k) * 2.39996 + t * 1.8
				var spread: float = lerpf(0.28, 2.2, pow(ku, 1.4))
				var p_pos := Vector3(base_p.x + cos(ang_k) * spread, base_p.y + 0.4 + ku * col_h, base_p.z + sin(ang_k) * spread)
				var sc_p: float = lerpf(1.3, 4.2, ku)
				var p_col := Color(0.38, 0.94, 1.0).lerp(Color(0.64, 0.36, 1.0), ku * 0.7)
				_weather_add_mm.set_instance_transform(add_used, Transform3D(Basis().scaled(Vector3.ONE * sc_p), p_pos))
				_weather_add_mm.set_instance_color(add_used, Color(p_col.r, p_col.g, p_col.b, sin(ku * PI) * 0.52 * _weather_fade))
				add_used += 1
		if _weather_light != null:
			_weather_light.visible = true
			_weather_light.global_position = strikes[0] + Vector3(0.0, 7.5, 0.0)
			_weather_light.light_color = Color(0.42, 0.88, 1.0)
			_weather_light.light_energy = (3.4 + 0.8 * sin(t * 3.8)) * _weather_fade

	if _weather_lines_started:
		_weather_im.surface_end()
		_weather_lines_started = false
	_weather_add_mm.visible_instance_count = add_used
	_weather_alpha_mm.visible_instance_count = alpha_used
