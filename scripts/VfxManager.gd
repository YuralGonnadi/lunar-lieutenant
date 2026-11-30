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
const UNIT_SPHERE_PATH := "res://assets/meshes/unit_sphere.tres"

var _tether_shader: Shader = null
var _flare_shader: Shader = null
var _sphere_mesh: Mesh = null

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
var _explosion_used: int = 0

var _light_root: Node3D = null
var _light_pool: Array[OmniLight3D] = []
var _light_used: int = 0

var _time_sec: float = 0.0
var _line_started: bool = false
var _xray_started: bool = false
var _ash_started: bool = false
var _ember_started: bool = false


func _ready() -> void:
	if ResourceLoader.exists(TETHER_SHADER_PATH):
		_tether_shader = load(TETHER_SHADER_PATH) as Shader
	if ResourceLoader.exists(FLARE_SHADER_PATH):
		_flare_shader = load(FLARE_SHADER_PATH) as Shader
	if ResourceLoader.exists(UNIT_SPHERE_PATH):
		_sphere_mesh = load(UNIT_SPHERE_PATH) as Mesh
	if _sphere_mesh == null:
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		_sphere_mesh = sm

	_init_prototype_pipe_multimeshes()

	_explosion_root = Node3D.new()
	_explosion_root.name = "Explosions"
	add_child(_explosion_root)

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


func _push_clamp_instance(xf: Transform3D, emissive_col: Color) -> void:
	if _clamp_mm == null:
		return
	if _clamp_count >= _clamp_mm.instance_count:
		return
	_clamp_mm.set_instance_transform(_clamp_count, xf)
	_clamp_mm.set_instance_color(_clamp_count, emissive_col)
	_clamp_count += 1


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
	preview_arc_pts: Array
) -> void:
	_time_sec += delta
	_tube_count = 0
	_clamp_count = 0
	_explosion_used = 0
	_light_used = 0

	_line_mesh.clear_surfaces()
	_xray_mesh.clear_surfaces()
	_ash_mesh.clear_surfaces()
	_ember_mesh.clear_surfaces()

	# Build entity lookup by id
	var entity_by_id: Dictionary = {}
	for e in entities:
		entity_by_id[int(e.get("id", -1))] = e

	# Identify Collector trunk chains for boosted conduit flow
	var trunk_ids: Dictionary = {}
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
			trunk_ids[cur_id] = true
			var node_e: Dictionary = entity_by_id.get(cur_id, {})
			cur_id = int(node_e.get("parent_id", -1)) if not node_e.is_empty() else -1

	# 1. Original Prototype 3D Energy Pipes (ConduitTube + ConduitClamp MultiMesh)
	var bridges := _collect_bridges(sim, entities)
	_render_tether_conduits(sim, cam_focus_xz, world_size, viewer_id, viewer_team, fog_enabled, players, entities, entity_by_id, trunk_ids, aim_state, bridges)

	# 2. BurningTether reverse-to-hub & dual-front cascading fry
	_render_burning_tethers(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, burning_tethers, bridges)

	if _tube_mm != null:
		_tube_mm.visible_instance_count = _tube_count
	if _clamp_mm != null:
		_clamp_mm.visible_instance_count = _clamp_count

	# 3. Line/Ribbon VFX pass (selection ring, aim ring, projectile trails, unspooling tethers, beams, sparks, balloon plumb)
	_line_started = false
	_draw_aim_and_selection(sim, cam_focus_xz, world_size, players, entity_by_id, aim_state, preview_arc_pts)
	_draw_projectile_vfx(sim, cam_focus_xz, world_size, viewer_id, viewer_team, fog_enabled, players, entity_by_id, projectiles)
	_draw_balloon_plumbs(sim, cam_focus_xz, world_size, viewer_id, viewer_team, fog_enabled, players, entities)
	_draw_beams(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, beams)
	_draw_burning_tether_sparks(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, burning_tethers)
	if _line_started:
		_line_mesh.surface_end()
		_line_started = false

	# 4. Depth-less X-Ray pass (active subterranean Tsar projectile)
	_xray_started = false
	_draw_tsar_xray(sim, cam_focus_xz, world_size, viewer_id, viewer_team, players, projectiles, aim_state, preview_arc_pts)
	if _xray_started:
		_xray_mesh.surface_end()
		_xray_started = false

	# 5. FlareZone 20u raining ash ribbons + ground-resting glowing embers + amber light
	_render_flare_zones(sim, cam_focus_xz, world_size, flare_zones)

	# 6. Explosion shockwaves & dynamic flash lights
	_render_explosions(sim, cam_focus_xz, world_size, viewer_id, fog_enabled, explosions)

	# Hide unused pooled nodes
	for i in range(_explosion_used, _explosion_pool.size()):
		_explosion_pool[i].visible = false
	for i in range(_light_used, _light_pool.size()):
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
	_light_root.add_child(l)
	_light_pool.append(l)
	_light_used += 1
	return l


func _collect_bridges(sim: Node, entities: Array) -> Array:
	var out: Array = []
	for e in entities:
		if not e.get("alive", false) or int(e.get("type", 0)) != 3:
			continue
		var eid: int = int(e.get("id", -1))
		var pos_xz: Vector2 = e.get("pos_xz", Vector2.ZERO)
		var base_y: float = float(e.get("y", 0.0))
		var floating: bool = (sim.get_water_depth(pos_xz.x, pos_xz.y) > 0.08 or sim.get_pool_depth(pos_xz.x, pos_xz.y) > 0.08)
		var bob: float = sin(_time_sec * 1.85 + float(eid) * 1.1) * 0.042 if floating else 0.0
		var surface_y: float = (sim.get_liquid_surface(pos_xz.x, pos_xz.y) if floating else base_y) + bob
		out.append({"pos_xz": pos_xz, "deck_y": surface_y + 0.30})
	return out


func _tether_surface_y(sim: Node, wx: float, wz: float, bridges: Array, world_size: float, base_offset: float) -> float:
	# Sample center + small cross-slope halo so tubes never clip into side-hills or 2u terrain grid chords
	var h0: float = sim.get_liquid_surface(wx, wz)
	var r_pad: float = 0.42
	var h1: float = sim.get_liquid_surface(wx + r_pad, wz)
	var h2: float = sim.get_liquid_surface(wx - r_pad, wz)
	var h3: float = sim.get_liquid_surface(wx, wz + r_pad)
	var h4: float = sim.get_liquid_surface(wx, wz - r_pad)
	var wy: float = maxf(h0, maxf(maxf(h1, h2), maxf(h3, h4)) - 0.08) + base_offset
	if bridges.is_empty():
		return wy
	var pt := Vector2(wx, wz)
	for br in bridges:
		var d: float = GameSession.wrap_delta_2d(br["pos_xz"], pt, world_size).length()
		if d < 3.45:
			var w: float = smoothstep(3.45, 2.35, d)
			wy = maxf(wy, lerpf(wy, float(br["deck_y"]), w))
	return wy


func _render_tether_conduits(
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
	var launch_mode: bool = aim_state.get("launch_mode", false)
	var has_crossing: bool = aim_state.get("has_crossing", false)
	var block_eid: int = int(aim_state.get("block_entity_id", -1))
	const CABLE_RAD: float = 0.165

	for e in entities:
		if not e.get("alive", false):
			continue
		var parent_id: int = int(e.get("parent_id", -1))
		if parent_id < 0:
			continue
		var par: Dictionary = entity_by_id.get(parent_id, {})
		if par.is_empty() or not par.get("alive", false):
			continue

		var owner_id: int = int(e.get("owner_id", 0))
		var allied: bool = _is_player_allied(players, owner_id, viewer_team)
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

		var segs: int = clampi(int(ceil(cable_len * 2.2)), 18, 60)
		var pts: Array[Vector3] = []
		pts.resize(segs + 1)
		for i in range(segs + 1):
			var t: float = float(i) / float(segs)
			var wx: float = p_pos.x + delta_pe.x * t
			var wz: float = p_pos.y + delta_pe.y * t
			var wy: float = _tether_surface_y(sim, wx, wz, bridges, world_size, 0.22)
			pts[i] = Vector3(cam_focus_xz.x + rel_p.x + delta_pe.x * t, wy, cam_focus_xz.y + rel_p.y + delta_pe.y * t)

		var cols := _get_player_colors(players, owner_id)
		var is_trunk: bool = trunk_ids.has(int(e.get("id", -1)))
		var is_blocking: bool = launch_mode and has_crossing and int(e.get("id", -1)) == block_eid
		var flow_speed: float = 6.2 if is_trunk else 4.4
		var flow_boost: float = 1.85 if is_trunk else 1.30
		var fc := cols[1]
		var flow_col: Color = Color.from_hsv(fc.h, clampf(maxf(fc.s, 0.80) * 1.20, 0.0, 1.0), clampf(fc.v * 0.72, 0.25, 0.65), 1.0)
		var emped: bool = int(e.get("emp_turns", 0)) > 0 or int(par.get("emp_turns", 0)) > 0
		var virus: bool = int(e.get("virus_turns", 0)) > 0 or int(par.get("virus_turns", 0)) > 0
		var flags_mode: float = 0.0

		if is_blocking:
			var warn_pulse: float = 0.82 + 0.18 * sin(_time_sec * 10.0)
			flow_col = Color(1.0 * 1.25 * warn_pulse, 0.12 * 1.25 * warn_pulse, 0.08 * 1.25 * warn_pulse)
			flow_speed = 9.2
			flow_boost = 2.00
			emped = false
			virus = false
		elif emped:
			flags_mode = 1.0
		elif virus:
			flags_mode = 2.0

		# Pass A: Armored ConduitTube segments
		for i in range(segs):
			if fog_enabled and not allied:
				var tm: float = (float(i) + 0.5) / float(segs)
				if sim.get_visibility_at(viewer_id, p_pos.x + delta_pe.x * tm, p_pos.y + delta_pe.y * tm) < 0.28:
					continue
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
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
			var d0: float = (float(i) / float(segs)) * cable_len
			var d1: float = (float(i + 1) / float(segs)) * cable_len
			_push_tube_segment(Transform3D(basis, a), flow_col, flow_boost, d0, d1, flow_speed, flags_mode)

		# Pass B: Armored ConduitClamp junction collars & anchor docks
		var seg_yaw: float = atan2(delta_pe.x, delta_pe.y)
		var clamp_basis := Basis.from_euler(Vector3(0.0, seg_yaw, 0.0))
		var clamp_step: int = maxi(3, segs / 4)
		var emped_f: float = 1.0 if emped else 0.0
		for i in range(1, segs):
			var is_dock: bool = (i == 1 or i == segs - 1)
			if not is_dock and (i % clamp_step != 0):
				continue
			var t: float = float(i) / float(segs)
			if fog_enabled and not allied:
				if sim.get_visibility_at(viewer_id, p_pos.x + delta_pe.x * t, p_pos.y + delta_pe.y * t) < 0.28:
					continue
			var dist_along: float = t * cable_len
			var cyc: float = fposmod((dist_along + _time_sec * flow_speed) / 3.8, 1.0)
			var p_wave: float = smoothstep(0.02, 0.12, cyc) * exp(-maxf(cyc - 0.12, 0.0) * 5.0)
			var lum: float = (1.0 - emped_f * 0.82) * (0.45 + p_wave * 1.45) * flow_boost
			var clamp_em := Color(flow_col.r * lum, flow_col.g * lum, flow_col.b * lum, 1.0)
			_push_clamp_instance(Transform3D(clamp_basis, pts[i]), clamp_em)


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


func _draw_aim_and_selection(
	sim: Node,
	cam_focus_xz: Vector2,
	world_size: float,
	players: Array,
	entity_by_id: Dictionary,
	aim_state: Dictionary,
	preview_arc_pts: Array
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
	var cols := _get_player_colors(players, int(l.get("owner_id", 0)))
	var launch_mode: bool = aim_state.get("launch_mode", false)
	var charging: bool = aim_state.get("charging", false)
	var aim_blocked: bool = aim_state.get("aim_blocked", false)
	var has_crossing: bool = aim_state.get("has_crossing", false)
	var angle_rad: float = float(aim_state.get("angle_rad", 0.0))
	var power01: float = float(aim_state.get("power01", 0.5))
	var unit_type: int = int(aim_state.get("selected_unit_type", 1))

	var ring_pt := func(rad: float, a: float, lift: float) -> Vector3:
		var ox: float = cos(a) * rad
		var oz: float = sin(a) * rad
		var gh: float = sim.get_liquid_surface(l_xz.x + ox, l_xz.y + oz)
		var ry: float = maxf(l_y + lift, gh + 0.24)
		return Vector3(cam_focus_xz.x + rel_l.x + ox, ry, cam_focus_xz.y + rel_l.y + oz)

	if not launch_mode:
		var sel_c := Color(cols[1].r, cols[1].g, cols[1].b, 0.92)
		var n_seg: int = 36
		for i in range(n_seg):
			var a0: float = (float(i) / float(n_seg)) * TAU
			var a1: float = (float(i + 1) / float(n_seg)) * TAU
			_draw_line_seg(_line_mesh, ring_pt.call(2.35, a0, 0.36), ring_pt.call(2.35, a1, 0.36), sel_c, sel_c)
		for k in range(4):
			var ka: float = float(k) * PI * 0.5
			_draw_line_seg(_line_mesh, ring_pt.call(2.18, ka, 0.36), ring_pt.call(2.62, ka, 0.36), sel_c, sel_c)
		return

	# Launch Mode: Dual Concentric Aiming Ring
	var ring_col: Color = Color(1.0, 0.14, 0.08, 0.96) if aim_blocked else Color(0.24, 0.72, 0.96, 0.92)
	var r_in: float = 3.30
	var r_out: float = 3.72
	var r_mid: float = 3.51
	var n_ring: int = 44
	for i in range(n_ring):
		var a0: float = (float(i) / float(n_ring)) * TAU
		var a1: float = (float(i + 1) / float(n_ring)) * TAU
		_draw_line_seg(_line_mesh, ring_pt.call(r_in, a0, 0.42), ring_pt.call(r_in, a1, 0.42), ring_col, ring_col)
		_draw_line_seg(_line_mesh, ring_pt.call(r_out, a0, 0.42), ring_pt.call(r_out, a1, 0.42), ring_col, ring_col)
	for t in range(12):
		var ta: float = float(t) * (TAU / 12.0)
		_draw_line_seg(_line_mesh, ring_pt.call(r_in, ta, 0.42), ring_pt.call(r_out, ta, 0.42), ring_col, ring_col)

	# Clockwise radial power charge sweep inside dual ring
	if charging and not aim_blocked:
		var fill_segs: int = maxi(1, int(round(clampf(power01, 0.02, 1.0) * 44.0)))
		var sweep: float = clampf(power01, 0.02, 1.0) * TAU
		for i in range(fill_segs):
			var u0: float = float(i) / float(fill_segs)
			var u1: float = float(i + 1) / float(fill_segs)
			var g_col: Color = Color(1.0, 0.88, 0.22, 1.0).lerp(Color(1.0, 0.30, 0.06, 1.0), u0)
			_draw_line_seg(_line_mesh, ring_pt.call(r_mid, angle_rad + u0 * sweep, 0.48), ring_pt.call(r_mid, angle_rad + u1 * sweep, 0.48), g_col, g_col)

	# Sighting arrow pointer
	var fwd := Vector2(cos(angle_rad), sin(angle_rad))
	var right := Vector2(-fwd.y, fwd.x)
	var to_ring_w := func(oxz: Vector2, lift: float) -> Vector3:
		var gh: float = sim.get_liquid_surface(l_xz.x + oxz.x, l_xz.y + oxz.y)
		return Vector3(cam_focus_xz.x + rel_l.x + oxz.x, maxf(l_y + lift, gh + 0.28), cam_focus_xz.y + rel_l.y + oxz.y)

	var ptr_col: Color = Color(1.0, 0.14, 0.08, 1.0) if aim_blocked else (
		Color(1.0, 0.88, 0.24, 1.0) if charging else (
			Color(1.0, 0.56, 0.14, 1.0) if has_crossing else Color(0.96, 0.98, 1.0, 1.0)
		)
	)
	var stem_s: Vector3 = to_ring_w.call(fwd * r_in, 0.48)
	var tip_pt: Vector3 = to_ring_w.call(fwd * (r_out + 1.25), 0.48)
	var wing_l: Vector3 = to_ring_w.call(fwd * (r_out + 0.20) - right * 0.48, 0.48)
	var wing_r: Vector3 = to_ring_w.call(fwd * (r_out + 0.20) + right * 0.48, 0.48)
	_draw_line_seg(_line_mesh, stem_s, tip_pt, ptr_col, ptr_col)
	_draw_line_seg(_line_mesh, wing_l, tip_pt, ptr_col, ptr_col)
	_draw_line_seg(_line_mesh, wing_r, tip_pt, ptr_col, ptr_col)

	# Narrowing crimson warning circle on blocking conduit
	if has_crossing:
		var blk_xz: Vector2 = aim_state.get("block_point", Vector2.ZERO)
		var rel_b: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, blk_xz, world_size)
		var cyc1: float = fposmod(_time_sec * 1.6, 1.0)
		var r_w1: float = lerpf(2.20, 0.45, cyc1)
		var w_col := Color(1.0, 0.14, 0.08, 0.96)
		for i in range(28):
			var a0: float = (float(i) / 28.0) * TAU
			var a1: float = (float(i + 1) / 28.0) * TAU
			var ox0: float = cos(a0) * r_w1
			var oz0: float = sin(a0) * r_w1
			var ox1: float = cos(a1) * r_w1
			var oz1: float = sin(a1) * r_w1
			var y0: float = sim.get_liquid_surface(blk_xz.x + ox0, blk_xz.y + oz0) + 0.40
			var y1: float = sim.get_liquid_surface(blk_xz.x + ox1, blk_xz.y + oz1) + 0.40
			_draw_line_seg(_line_mesh, Vector3(cam_focus_xz.x + rel_b.x + ox0, y0, cam_focus_xz.y + rel_b.y + oz0),
				Vector3(cam_focus_xz.x + rel_b.x + ox1, y1, cam_focus_xz.y + rel_b.y + oz1), w_col, w_col)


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

		# Glowing trail (toroidal-safe)
		var trail: Array = p.get("trail", [])
		for i in range(trail.size() - 1):
			var t0: Vector3 = trail[i]
			var t1: Vector3 = trail[i + 1]
			if fog_enabled and not allied and sim.get_visibility_at(viewer_id, t0.x, t0.z) < 0.28:
				continue
			var r0: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(t0.x, t0.z), world_size)
			var r1: Vector2 = GameSession.wrap_delta_2d(cam_focus_xz, Vector2(t1.x, t1.z), world_size)
			var w0 := Vector3(cam_focus_xz.x + r0.x, t0.y, cam_focus_xz.y + r0.y)
			var w1 := Vector3(cam_focus_xz.x + r1.x, t1.y, cam_focus_xz.y + r1.y)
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
		var mat := mi.material_override as StandardMaterial3D
		if mat != null:
			mat.albedo_color = Color(col.r * 1.8, col.g * 1.8, col.b * 1.8, fade * 0.72)

		var light := _acquire_light()
		light.global_position = Vector3(cam_focus_xz.x + rel.x, pos.y + 1.5, cam_focus_xz.y + rel.y)
		light.light_color = col
		light.light_energy = fade * 5.2
		light.omni_range = maxf(6.0, float(ex.get("radius", 2.0)) * 3.2)
