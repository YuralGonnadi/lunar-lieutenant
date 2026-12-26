extends Node3D
class_name UnitVisual

## Attached to every editable unit scene root under res://scenes/units/*.tscn.
## Handles per-instance team color tinting (livery + emissive optics + real Godot lights)
## and per-frame dynamic state (Tower searchlight rotation, Pylon electric flicker,
## Shield dome visibility, HP/EMP/Virus/disabled visual feedback).

@export var unit_role: String = "generic" # core, hub, redundancy_hub, tower, pylon, shield, collector, capacitor, drone_bay, offense, mortar, antiair, bridge, projectile
@export var searchlight_speed: float = 1.15
@export var flicker_speed: float = 19.0
@export var armor_style: String = "" # optional override: ironworks, biosphere, aetherium, rustbelt
@export var has_perimeter_coils: bool = false
@export var perimeter_coil_mesh_path: String = SHIELD_COIL_MESH_PATH
@export var perimeter_coil_count: int = 8

const SHIELD_COIL_MESH_PATH := "res://assets/meshes/shield_coil_biosphere.tres"
static var _shield_coil_mesh_cache: Dictionary = {}

const FACTION_STYLES: Array[String] = ["ironworks", "biosphere", "aetherium", "rustbelt"]
const STYLE_TEX_CONFIG: Dictionary = {
	"ironworks": {"uv_scale": 1.40, "normal_scale": 0.35},
	"biosphere": {"uv_scale": 1.60, "normal_scale": 0.28},
	"aetherium": {"uv_scale": 1.50, "normal_scale": 0.25},
	"rustbelt":  {"uv_scale": 1.50, "normal_scale": 0.45},
}
static var _tex_cache: Dictionary = {}

var _team_color: Color = Color(0.18, 0.72, 0.48, 1.0)
var _deep_color: Color = Color(0.06, 0.34, 0.16, 1.0)
var _emissive_color: Color = Color(0.24, 1.0, 0.54, 1.0)
var _light_color: Color = Color(0.10, 1.0, 0.42, 1.0)
var _core_hot_color: Color = Color(0.76, 1.0, 0.86, 1.0)
var _resolved_style: String = "ironworks"
var _livery_mat: StandardMaterial3D = null
var _gunmetal_mat: StandardMaterial3D = null
var _ceramic_mat: StandardMaterial3D = null
var _titanium_mat: StandardMaterial3D = null
var _emissive_mat: StandardMaterial3D = null
var _incision_mat: StandardMaterial3D = null
var _accent_team_mat: StandardMaterial3D = null
var _dome_glass_mat: StandardMaterial3D = null
var _dome_glass_shader_mat: ShaderMaterial = null
var _hull_titanium_mat: StandardMaterial3D = null
var _citadel_armor_mat: StandardMaterial3D = null
var _shield_mat: StandardMaterial3D = null

var _mesh_instance: MeshInstance3D = null
var _searchlight_pivot: Node3D = null
var _shield_dome: MeshInstance3D = null
var _perimeter_coils_root: Node3D = null
var _coil_nodes: Array[MeshInstance3D] = []
var _coil_smoke_nodes: Array[GPUParticles3D] = []
var _coil_target_pos: Array[Vector3] = []
var _coil_knocked_out: Array[bool] = []
var _coil_emissive_mat: StandardMaterial3D = null
var _coil_dead_emissive_mat: StandardMaterial3D = null
var _coil_emp_emissive_mat: StandardMaterial3D = null
var _coil_accent_mat: StandardMaterial3D = null
static var _pylon_smoke_tex: Texture2D = null
static var _dmg_smoke_tex: Texture2D = null
static var _dmg_ember_tex: Texture2D = null
static var _static_dmg_smoke_quad: QuadMesh = null
static var _static_dmg_ember_quad: QuadMesh = null
static var _static_dmg_smoke_pms: Dictionary = {} # tier (1..3) -> ParticleProcessMaterial
static var _static_dmg_ember_pm: ParticleProcessMaterial = null
static var _skirt_mat_cache: StandardMaterial3D = null
static var _static_foundation_cyl: CylinderMesh = null
static var _static_drill_orb_mesh: SphereMesh = null
static var _static_drill_dust_quad: QuadMesh = null
static var _static_drill_dust_pms: Dictionary = {}
static var _static_virus_holo_mat: StandardMaterial3D = null
static var _static_virus_spark_mat: StandardMaterial3D = null
static var _static_virus_frame_mesh: ArrayMesh = null
static var _static_virus_left_mesh: ArrayMesh = null
static var _static_virus_right_mesh: ArrayMesh = null
static var _static_virus_spark_mesh: ArrayMesh = null
static var cached_camera_pos: Vector3 = Vector3.ZERO
var _shield_deploy_t: float = 1.60
var _shield_was_building: bool = false
var _shield_coils_configured: bool = false
var _last_deploy_prog: float = -1.0
var _anim_spinner: Node3D = null
var _anim_turret: Node3D = null
var _anim_piston: Node3D = null
var _repair_leg_a: MeshInstance3D = null
var _repair_leg_b: MeshInstance3D = null
var _repair_jets: MeshInstance3D = null
var _repair_walk_phase: float = 0.0
var _repair_is_flying: bool = false
var _piston_base_y: float = 0.0
var _turret_base_yaw: float = 0.0
var _turret_swivel_angle: float = 0.0
var _turret_aim_timer: float = 0.0
var _turret_target_local_yaw: float = 0.0
var _spinner_base_y: float = 0.0
var _aa_swivel_angle: float = 0.0
var _aa_track_timer: float = 0.0
var _aa_target_local_yaw: float = 0.0

var _fx_core_ring: MeshInstance3D = null
var _fx_core_ring_mat: StandardMaterial3D = null
var _fx_siphon: MeshInstance3D = null
var _fx_siphon_mat: StandardMaterial3D = null
var _fx_geo_steam: MeshInstance3D = null
var _fx_geo_steam_mat: ShaderMaterial = null
var _fx_radar_cone: MeshInstance3D = null
var _fx_radar_cone_mat: StandardMaterial3D = null
var _fx_shield_halo: MeshInstance3D = null
var _fx_shield_halo_mat: StandardMaterial3D = null
var _fx_pylon_arcs: MeshInstance3D = null
var _fx_pylon_im: ImmediateMesh = null

var _lights: Array[Light3D] = []
var _base_light_energies: Array[float] = []
var _light_is_hub_bounce: Array[bool] = []
var _shield_shader_mat: ShaderMaterial = null
var _is_geo_collector_cached: bool = false
var _base_emissive_e: float = 1.25
var _is_hub_or_core: bool = false
var _is_breathing_role: bool = false

var _time: float = 0.0
var _phase_seed: float = 0.0
var _initialized: bool = false
var _driven_by_update_visual: bool = false
var _in_flight: bool = false

# Dirty-tracking caches to avoid redundant GPU material/light updates on static units
var _last_status_mode: int = -1
var _last_energy_mult: float = -1.0
var _last_surge: float = -1.0
var _last_livery_hp_key: int = -1
var _last_livery_flash_key: int = -1
var _last_shield_on: int = -1
var _last_shield_rad: float = -1.0
var _last_shield_flash: float = -1.0
var _shield_panel_img: Image = null
var _shield_panel_tex: ImageTexture = null
var _last_shield_panels_str: String = ""
var _last_shield_panel_mode: int = -1
var _last_pylon_step: int = -1

# Cached parsed entity state (avoids 11 Dictionary.get() lookups per unit per idle frame)
var _has_cached_entity: bool = false
var _c_is_emped: bool = false
var _c_is_virus: bool = false
var _c_is_powered: bool = true
var _c_cooldown: int = 0
var _c_hp_ratio: float = 1.0
var _c_hit_flash: float = 0.0
var _c_dome_hit_flash: float = 0.0
var _c_active: bool = true
var _c_shield_on: bool = false
var _c_effect_rad: float = 10.5
var _c_proj_ut: int = 0
var _c_has_light_pulse: bool = false
var _c_has_part_anim: bool = false
var needs_anim_tick: bool = true

# Vision-gated damage-scaled smoke & critical embers
var _c_hp: int = 1
var _c_max_hp: int = 1
var _c_unit_type: int = 0
var _in_vision: bool = true
var _last_dmg_tier: int = -1
var _dmg_smoke: GPUParticles3D = null
var _dmg_embers: GPUParticles3D = null

# Anti-clipping foundation skirt & 3-stage "Fabricate & Anchor" drill animation
var _foundation_skirt: MeshInstance3D = null
var _foundation_r_cached: float = -1.0
var _foundation_depth_cached: float = -1.0
var _drill_root: Node3D = null
var _drill_orbs: Array[MeshInstance3D] = []
var _drill_orb_mat: StandardMaterial3D = null
var _drill_dust: GPUParticles3D = null
var _drill_active: bool = false
var _drill_cleanup_pending: bool = false
var _drill_played: bool = false
var _drill_t: float = 0.0
var _drill_radius: float = 1.4
var _drill_dust_fired: bool = false

# Lazy 3D red holographic "unplugged" disconnected symbol shown in front of Virus-infected buildings
var _virus_holo_root: Node3D = null
var _virus_holo_left: Node3D = null
var _virus_holo_right: Node3D = null
var _virus_holo_spark: Node3D = null
var _virus_holo_mat: StandardMaterial3D = null
var _virus_holo_spark_mat: StandardMaterial3D = null


func _ready() -> void:
	_ensure_initialized()


func _process(delta: float) -> void:
	if not _initialized or _driven_by_update_visual:
		return
	var dt: float = minf(delta, 0.05)
	_time += dt
	if _searchlight_pivot != null:
		_searchlight_pivot.rotate_y(searchlight_speed * dt)
	_animate_functional_parts(dt, true)


func _ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_phase_seed = fmod(absf(float(get_instance_id()) * 0.6180339887), 6.2831853)

	_mesh_instance = get_node_or_null("Mesh") as MeshInstance3D
	if _mesh_instance == null:
		for child in get_children():
			if child is MeshInstance3D and child.name != "ShieldDome":
				_mesh_instance = child as MeshInstance3D
				break

	_searchlight_pivot = get_node_or_null("SearchlightPivot") as Node3D
	_shield_dome = get_node_or_null("ShieldDome") as MeshInstance3D
	_anim_spinner = get_node_or_null("AnimSpinner") as Node3D
	_anim_turret = get_node_or_null("AnimTurret") as Node3D
	_anim_piston = get_node_or_null("AnimPiston") as Node3D
	_repair_leg_a = get_node_or_null("LegSetA") as MeshInstance3D
	_repair_leg_b = get_node_or_null("LegSetB") as MeshInstance3D
	_repair_jets = get_node_or_null("JetpackFlames") as MeshInstance3D
	if _anim_piston != null:
		_piston_base_y = _anim_piston.position.y
	if _anim_turret != null:
		_turret_base_yaw = _anim_turret.rotation.y
	if _anim_spinner != null:
		_spinner_base_y = _anim_spinner.position.y

	_lights.clear()
	_base_light_energies.clear()
	_light_is_hub_bounce.clear()
	_is_hub_or_core = (unit_role == "core" or unit_role == "hub" or unit_role == "redundancy_hub")
	_is_breathing_role = (unit_role == "collector" or unit_role == "capacitor" or unit_role == "drone_bay")
	_base_emissive_e = _base_emissive_energy()
	if unit_role == "core" or unit_role == "hub" or unit_role == "redundancy_hub":
		var is_core: bool = (unit_role == "core" or unit_role == "redundancy_hub")
		if get_node_or_null("HubCoreLight") == null:
			var core_l := OmniLight3D.new()
			core_l.name = "HubCoreLight"
			core_l.position = Vector3(0.0, 2.30 if is_core else 1.80, 0.0)
			core_l.omni_range = 14.8 if is_core else 11.8
			core_l.omni_attenuation = 1.18 if is_core else 1.22
			core_l.light_energy = 3.7 if is_core else 3.0
			core_l.light_volumetric_fog_energy = 0.85 if is_core else 0.72
			core_l.shadow_enabled = false
			add_child(core_l)
		if get_node_or_null("HubGroundBounce") == null:
			var ground_l := OmniLight3D.new()
			ground_l.name = "HubGroundBounce"
			ground_l.position = Vector3(0.0, 0.58 if is_core else 0.48, 0.0)
			ground_l.omni_range = 10.6 if is_core else 8.5
			ground_l.omni_attenuation = 1.20 if is_core else 1.24
			ground_l.light_energy = 3.5 if is_core else 2.7
			ground_l.light_volumetric_fog_energy = 0.65 if is_core else 0.55
			ground_l.shadow_enabled = false
			add_child(ground_l)
	elif unit_role == "tower" and get_node_or_null("TowerCoreLight") == null:
		var tower_l := OmniLight3D.new()
		tower_l.name = "TowerCoreLight"
		tower_l.position = Vector3(0.0, 1.90, 0.0)
		tower_l.omni_range = 9.2
		tower_l.omni_attenuation = 1.22
		tower_l.light_energy = 2.8
		tower_l.light_volumetric_fog_energy = 0.65
		tower_l.shadow_enabled = false
		add_child(tower_l)
	_collect_lights(self)
	# Ensure every non-projectile tactical structure casts crisp team-colored ground bounce light
	if unit_role != "projectile" and unit_role != "generic" and _lights.is_empty():
		var bounce := OmniLight3D.new()
		bounce.name = "UnitGroundBounce"
		bounce.position = Vector3(0.0, 0.78, 0.0)
		bounce.omni_range = 7.6
		bounce.omni_attenuation = 1.24
		bounce.light_energy = 2.6
		bounce.light_volumetric_fog_energy = 0.50
		bounce.shadow_enabled = false
		bounce.distance_fade_enabled = true
		bounce.distance_fade_begin = 54.0
		bounce.distance_fade_length = 20.0
		add_child(bounce)
		_lights.append(bounce)
		_base_light_energies.append(bounce.light_energy)
		_light_is_hub_bounce.append(false)

	_resolved_style = _detect_armor_style()
	_prepare_instance_materials()
	_apply_pbr_style_textures(_resolved_style)
	_build_role_fx()
	_is_geo_collector_cached = _compute_is_geothermal_collector()
	apply_team_color(_team_color)


func _collect_lights(node: Node) -> void:
	for child in node.get_children():
		if child is Light3D:
			var l := child as Light3D
			# Performance optimization: fade distant lights cleanly & keep shadow count lean for 4K 120FPS+
			l.distance_fade_enabled = true
			l.distance_fade_begin = 54.0
			l.distance_fade_length = 20.0
			l.distance_fade_shadow = 24.0
			if l is SpotLight3D and (unit_role == "core" or unit_role == "hub" or unit_role == "redundancy_hub"):
				# Hidden tactical bases do not fire internal chassis floodlamps (prevents white fin clipping slivers)
				l.visible = false
				l.light_energy = 0.0
				l.shadow_enabled = false
				_collect_lights(child)
				continue
			if l is OmniLight3D:
				var omni := l as OmniLight3D
				# Per-unit OmniLights never cast shadows so 4K stays >= 120FPS
				omni.shadow_enabled = false
				if omni.name != "HubCoreLight" and omni.name != "HubGroundBounce" and omni.name != "TowerCoreLight" and omni.name != "DomeInteriorLight" and omni.name != "ReactorWellLight" and omni.name != "AntiAirOpticLight" and omni.name != "CalibratedGlow" and omni.name != "FlareBurnLight":
					if unit_role == "pylon":
						omni.light_energy = maxf(omni.light_energy * 1.75, 4.0)
						omni.omni_range = maxf(omni.omni_range * 1.55, 10.2)
						omni.omni_attenuation = 1.20
					elif unit_role == "collector" or unit_role == "capacitor" or unit_role == "shield" or unit_role == "drone_bay":
						omni.light_energy = maxf(omni.light_energy * 1.85, 3.5)
						omni.omni_range = maxf(omni.omni_range * 1.50, 9.2)
						omni.omni_attenuation = 1.20
					elif unit_role == "offense" or unit_role == "mortar" or unit_role == "antiair" or unit_role == "repair" or unit_role == "thumper":
						omni.light_energy = maxf(omni.light_energy * 1.75, 2.8)
						omni.omni_range = maxf(omni.omni_range * 1.50, 7.6)
						omni.omni_attenuation = 1.24
			elif l is SpotLight3D and unit_role == "tower":
				var spot := l as SpotLight3D
				spot.light_energy = maxf(spot.light_energy * 1.25, 4.0)
				spot.spot_range = maxf(spot.spot_range, 19.0)
				spot.spot_attenuation = 1.10
				spot.light_volumetric_fog_energy = 1.65
			_lights.append(l)
			_base_light_energies.append(l.light_energy)
			_light_is_hub_bounce.append(l.name == "HubGroundBounce")
		_collect_lights(child)


func _prepare_instance_materials() -> void:
	_prepare_materials_recursive(self)

	if _shield_dome != null:
		var sm := _shield_dome.material_override if _shield_dome.material_override != null else _shield_dome.get_active_material(0)
		if sm is StandardMaterial3D:
			_shield_mat = sm.duplicate() as StandardMaterial3D
			_shield_dome.material_override = _shield_mat
		elif sm is ShaderMaterial:
			var shm := sm.duplicate() as ShaderMaterial
			_shield_shader_mat = shm
			_shield_dome.material_override = shm


func _prepare_materials_recursive(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and child != _shield_dome and not child.name.begins_with("RoleFx_"):
			var mi := child as MeshInstance3D
			var m := mi.mesh
			if m != null:
				var surf_count := m.get_surface_count()
				for i in range(surf_count):
					var sname := ""
					if m is ArrayMesh:
						sname = (m as ArrayMesh).surface_get_name(i)
					var base_mat := mi.get_active_material(i)
					if sname == "mat_0_livery" or (base_mat != null and base_mat.resource_name == "mat_0_livery"):
						if _livery_mat == null:
							_livery_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
							_livery_mat.metallic = 0.48
							_livery_mat.roughness = 0.26
						mi.set_surface_override_material(i, _livery_mat)
					elif sname == "mat_1_gunmetal" or (base_mat != null and base_mat.resource_name == "mat_1_gunmetal"):
						if _gunmetal_mat == null:
							_gunmetal_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
							_gunmetal_mat.metallic = 0.78
							_gunmetal_mat.roughness = 0.34
						mi.set_surface_override_material(i, _gunmetal_mat)
					elif sname == "mat_5_ceramic" or (base_mat != null and base_mat.resource_name == "mat_5_ceramic"):
						if _ceramic_mat == null:
							_ceramic_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
						mi.set_surface_override_material(i, _ceramic_mat)
					elif sname == "mat_2_titanium" or (base_mat != null and base_mat.resource_name == "mat_2_titanium"):
						if _titanium_mat == null:
							_titanium_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
						mi.set_surface_override_material(i, _titanium_mat)
					elif sname == "mat_3_emissive" or (base_mat != null and base_mat.resource_name == "mat_3_emissive"):
						if _emissive_mat == null:
							_emissive_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
							_emissive_mat.emission_enabled = true
							_emissive_mat.metallic = 0.15
							_emissive_mat.roughness = 0.08
						mi.set_surface_override_material(i, _emissive_mat)
					elif sname == "mat_incision_glow" or (base_mat != null and base_mat.resource_name == "mat_incision_glow"):
						if _incision_mat == null:
							_incision_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
							_incision_mat.emission_enabled = true
							_incision_mat.metallic = 0.10
							_incision_mat.roughness = 0.28
						mi.set_surface_override_material(i, _incision_mat)
					elif sname == "mat_accent_team" or (base_mat != null and base_mat.resource_name == "mat_accent_team"):
						if _accent_team_mat == null:
							_accent_team_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
						mi.set_surface_override_material(i, _accent_team_mat)
					elif sname == "mat_dome_glass" or (base_mat != null and base_mat.resource_name == "mat_dome_glass"):
						if base_mat is ShaderMaterial:
							if _dome_glass_shader_mat == null:
								_dome_glass_shader_mat = base_mat.duplicate() as ShaderMaterial
								_dome_glass_shader_mat.set_shader_parameter("u_phase_seed", _phase_seed)
							mi.set_surface_override_material(i, _dome_glass_shader_mat)
						else:
							if _dome_glass_mat == null:
								_dome_glass_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
							mi.set_surface_override_material(i, _dome_glass_mat)
					elif sname == "mat_hull_titanium" or (base_mat != null and base_mat.resource_name == "mat_hull_titanium"):
						if _hull_titanium_mat == null:
							_hull_titanium_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
						mi.set_surface_override_material(i, _hull_titanium_mat)
					elif sname == "mat_citadel_armor" or (base_mat != null and base_mat.resource_name == "mat_citadel_armor"):
						if _citadel_armor_mat == null:
							_citadel_armor_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
						mi.set_surface_override_material(i, _citadel_armor_mat)
		_prepare_materials_recursive(child)


func _make_additive_fx_mat(col: Color, alpha: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(col.r, col.g, col.b, alpha)
	return mat


func _build_role_fx() -> void:
	if unit_role == "core" and _fx_core_ring == null and _dome_glass_mat == null and _dome_glass_shader_mat == null and _citadel_armor_mat == null:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.90
		tm.outer_radius = 0.99
		tm.rings = 18
		tm.ring_segments = 6
		_fx_core_ring_mat = _make_additive_fx_mat(_emissive_color, 0.42)
		_fx_core_ring = MeshInstance3D.new()
		_fx_core_ring.name = "RoleFx_CoreEnergyRing"
		_fx_core_ring.mesh = tm
		_fx_core_ring.material_override = _fx_core_ring_mat
		_fx_core_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fx_core_ring.position = Vector3(0.0, 0.72, 0.0)
		add_child(_fx_core_ring)
	elif unit_role == "collector" and _fx_siphon == null:
		var cm := CylinderMesh.new()
		cm.top_radius = 0.20
		cm.bottom_radius = 0.54
		cm.height = 1.05
		cm.radial_segments = 12
		cm.rings = 1
		cm.cap_top = false
		cm.cap_bottom = false
		_fx_siphon_mat = _make_additive_fx_mat(Color(0.68, 0.36, 1.0), 0.36)
		_fx_siphon = MeshInstance3D.new()
		_fx_siphon.name = "RoleFx_CollectorSiphon"
		_fx_siphon.mesh = cm
		_fx_siphon.material_override = _fx_siphon_mat
		_fx_siphon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fx_siphon.position = Vector3(0.0, 0.30, 0.0)
		add_child(_fx_siphon)
		var stm := CylinderMesh.new()
		stm.top_radius = 0.62
		stm.bottom_radius = 0.24
		stm.height = 1.15
		stm.radial_segments = 16
		stm.rings = 1
		stm.cap_top = false
		stm.cap_bottom = false
		var st_sh := Shader.new()
		st_sh.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;
uniform float u_alpha = 0.18;
uniform vec3 u_bot_col = vec3(1.0, 0.56, 0.24);
uniform vec3 u_top_col = vec3(0.84, 0.88, 0.94);
void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float edge_soft = pow(ndv, 2.2);
	float v_fade = sin(clamp(UV.y, 0.0, 1.0) * 3.1415926);
	float wisp = 0.62 + 0.38 * sin(UV.y * 10.0 + TIME * 4.2 + sin(UV.x * 18.8495 - TIME * 1.8));
	vec3 col = mix(u_top_col, u_bot_col, clamp(UV.y, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(edge_soft * v_fade * wisp * u_alpha, 0.0, 0.24);
}
"""
		_fx_geo_steam_mat = ShaderMaterial.new()
		_fx_geo_steam_mat.shader = st_sh
		_fx_geo_steam = MeshInstance3D.new()
		_fx_geo_steam.name = "RoleFx_GeoSteamPlume"
		_fx_geo_steam.mesh = stm
		_fx_geo_steam.material_override = _fx_geo_steam_mat
		_fx_geo_steam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fx_geo_steam.position = Vector3(0.0, 1.82, 0.0)
		_fx_geo_steam.visible = false
		add_child(_fx_geo_steam)
	elif unit_role == "shield" and _fx_shield_halo == null:
		var shm := TorusMesh.new()
		shm.inner_radius = 0.56
		shm.outer_radius = 0.64
		shm.rings = 18
		shm.ring_segments = 6
		_fx_shield_halo_mat = _make_additive_fx_mat(_emissive_color, 0.45)
		_fx_shield_halo = MeshInstance3D.new()
		_fx_shield_halo.name = "RoleFx_ShieldEmitterHalo"
		_fx_shield_halo.mesh = shm
		_fx_shield_halo.material_override = _fx_shield_halo_mat
		_fx_shield_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fx_shield_halo.position = Vector3(0.0, 0.70, 0.0)
		add_child(_fx_shield_halo)
	elif unit_role == "pylon" and _fx_pylon_arcs == null:
		_fx_pylon_im = ImmediateMesh.new()
		var pmat := StandardMaterial3D.new()
		pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pmat.vertex_color_use_as_albedo = true
		pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		pmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_fx_pylon_arcs = MeshInstance3D.new()
		_fx_pylon_arcs.name = "RoleFx_PylonArcs"
		_fx_pylon_arcs.mesh = _fx_pylon_im
		_fx_pylon_arcs.material_override = pmat
		_fx_pylon_arcs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_fx_pylon_arcs)


func _detect_armor_style() -> String:
	if not armor_style.is_empty() and STYLE_TEX_CONFIG.has(armor_style):
		return armor_style
	var hint := name.to_lower()
	if _mesh_instance != null and _mesh_instance.mesh != null:
		hint += " " + _mesh_instance.mesh.resource_path.to_lower()
	for style_key in FACTION_STYLES:
		if hint.find(style_key) != -1:
			return style_key
	return "ironworks"


static func _load_unit_tex(res_path: String) -> Texture2D:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = ResourceLoader.load(res_path) as Texture2D
	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
	if tex != null:
		_tex_cache[res_path] = tex
	return tex


func _apply_pbr_style_textures(style_name: String) -> void:
	if unit_role == "projectile":
		return
	var style := style_name if STYLE_TEX_CONFIG.has(style_name) else "ironworks"
	var cfg: Dictionary = STYLE_TEX_CONFIG[style]
	var uv_sc: float = float(cfg.get("uv_scale", 1.0))
	var n_sc: float = float(cfg.get("normal_scale", 1.0))

	var base_path := "res://assets/textures/units/%s_" % style
	var albedo_tex := _load_unit_tex(base_path + "albedo.png")
	var normal_tex := _load_unit_tex(base_path + "normal.png")
	var rough_tex := _load_unit_tex(base_path + "roughness.png")
	if albedo_tex == null and normal_tex == null and rough_tex == null:
		return

	var armor_mats: Array = [_livery_mat, _gunmetal_mat, _ceramic_mat, _titanium_mat]
	var norm_mults: Array[float] = [1.0, 0.90, 0.85, 0.95]
	for idx in range(armor_mats.size()):
		var mat := armor_mats[idx] as StandardMaterial3D
		if mat == null:
			continue
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = false
		mat.uv1_triplanar_sharpness = 4.0
		mat.uv1_scale = Vector3(uv_sc, uv_sc, uv_sc)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if albedo_tex != null:
			mat.albedo_texture = albedo_tex
		if normal_tex != null:
			mat.normal_enabled = true
			mat.normal_texture = normal_tex
			mat.normal_scale = n_sc * norm_mults[idx]
		if rough_tex != null:
			mat.roughness_texture = rough_tex
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			mat.roughness = 1.0


## Assigns a faction PBR surface style (0=ironworks, 1=biosphere, 2=aetherium, 3=rustbelt).
## Core Hubs always keep their own architecture-matched style when detected from mesh path.
func apply_faction_style(faction_id: int) -> void:
	_ensure_initialized()
	if unit_role == "core" or unit_role == "redundancy_hub":
		return
	var target_style := FACTION_STYLES[posmod(faction_id, FACTION_STYLES.size())]
	if target_style != _resolved_style:
		_resolved_style = target_style
		_apply_pbr_style_textures(_resolved_style)


## Tints team livery armor, emissive optics/coils, real Godot SpotLight3D/OmniLight3D nodes,
## and ShieldDome (if present).
func apply_team_color(color: Color) -> void:
	_ensure_initialized()
	_team_color = color
	# Derive 3 calibrated tiers: readable metallic armor, richly saturated neon energy, and bright surge tint.
	# Preserve neutral gray/silver liveries (low saturation) so they never get forced into blue.
	var is_neutral: bool = color.s < 0.25
	var sat_deep: float = (color.s * 0.35) if is_neutral else clampf(maxf(color.s, 0.72) * 1.12, 0.0, 0.96)
	var val_deep: float = clampf(maxf(color.v, 0.42), 0.38, 0.62) if is_neutral else clampf(maxf(color.v, 0.34) * 0.92, 0.28, 0.58)
	_deep_color = Color.from_hsv(color.h, sat_deep, val_deep, 1.0)

	var sat_energy: float = (color.s * 0.25) if is_neutral else clampf(maxf(color.s, 0.88), 0.86, 1.0)
	var val_energy: float = 0.92 if is_neutral else clampf(maxf(color.v, 0.94), 0.94, 1.0)
	_emissive_color = Color.from_hsv(color.h, sat_energy, val_energy, 1.0)
	var sat_light: float = (color.s * 0.20) if is_neutral else clampf(maxf(color.s, 0.95), 0.94, 1.0)
	_light_color = Color.from_hsv(color.h, sat_light, 1.0, 1.0)
	_core_hot_color = _emissive_color.lightened(0.18)

	if _livery_mat != null:
		_livery_mat.albedo_color = _deep_color
		_livery_mat.metallic = 0.52
		if _livery_mat.roughness_texture == null:
			_livery_mat.roughness = 0.28
		_livery_mat.clearcoat_enabled = false
	if _ceramic_mat != null:
		_ceramic_mat.albedo_color = _deep_color.lerp(Color(0.56, 0.62, 0.72, 1.0), 0.32)
		_ceramic_mat.metallic = 0.26
		if _ceramic_mat.roughness_texture == null:
			_ceramic_mat.roughness = 0.30
		_ceramic_mat.clearcoat_enabled = false
	if _titanium_mat != null:
		_titanium_mat.albedo_color = _deep_color.lerp(Color(0.36, 0.42, 0.52, 1.0), 0.56)
		_titanium_mat.metallic = 0.82
		if _titanium_mat.roughness_texture == null:
			_titanium_mat.roughness = 0.22
	if _emissive_mat != null:
		var init_e: float = _base_emissive_energy()
		_emissive_mat.albedo_color = _emissive_color
		_emissive_mat.emission = _emissive_color
		_emissive_mat.emission_energy_multiplier = init_e
	if _incision_mat != null:
		_incision_mat.albedo_color = _emissive_color
		_incision_mat.emission = _emissive_color
		_incision_mat.emission_energy_multiplier = 1.35
	if _accent_team_mat != null:
		_accent_team_mat.albedo_color = _emissive_color.lerp(_deep_color, 0.35)
		_accent_team_mat.metallic = 0.45
		_accent_team_mat.roughness = 0.26
	if _dome_glass_shader_mat != null:
		_dome_glass_shader_mat.set_shader_parameter("u_team_color", _emissive_color)
		_dome_glass_shader_mat.set_shader_parameter("u_phase_seed", _phase_seed)
	if _dome_glass_mat != null:
		# Subtle dark-tinted reflective glass with a whisper of team color so interior glow shines cleanly
		var glass_tint := Color(0.04, 0.045, 0.08, 1.0).lerp(_emissive_color, 0.08)
		_dome_glass_mat.albedo_color = Color(glass_tint.r, glass_tint.g, glass_tint.b, 0.42)
	if _hull_titanium_mat != null:
		# Keep white-grey NASA titanium hull realistic & untinted!
		_hull_titanium_mat.albedo_color = Color(0.93, 0.94, 0.96, 1.0)
	if _citadel_armor_mat != null:
		# Keep dark charcoal/gunmetal fortress armor realistic & untinted!
		_citadel_armor_mat.albedo_color = Color(0.94, 0.96, 1.0, 1.0)

	var bounce_tint := _light_color
	for l in _lights:
		if l.name == "HubGroundBounce":
			l.light_color = bounce_tint
		else:
			l.light_color = _light_color

	if _shield_dome != null:
		if _shield_mat != null:
			_shield_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.16)
			_shield_mat.emission = _emissive_color
		elif _shield_shader_mat != null:
			_shield_shader_mat.set_shader_parameter("u_color", _emissive_color)
		else:
			var ov := _shield_dome.get_surface_override_material(0)
			if ov is ShaderMaterial:
				(ov as ShaderMaterial).set_shader_parameter("u_color", _emissive_color)
	if _coil_emissive_mat != null:
		_coil_emissive_mat.albedo_color = _emissive_color
		_coil_emissive_mat.emission = _emissive_color
	if _coil_accent_mat != null:
		_coil_accent_mat.albedo_color = _emissive_color.lerp(_deep_color, 0.35)

	if _fx_core_ring_mat != null:
		_fx_core_ring_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.42)
	if _fx_siphon_mat != null:
		var sc := _emissive_color.lerp(Color(0.70, 0.34, 1.0, 1.0), 0.58)
		_fx_siphon_mat.albedo_color = Color(sc.r, sc.g, sc.b, 0.36)
	if _fx_radar_cone_mat != null:
		_fx_radar_cone_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.075)
	if _fx_shield_halo_mat != null:
		_fx_shield_halo_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.45)

	# Invalidate cached material/light state so next update_visual refreshes with new livery colors
	_last_status_mode = -1
	_last_energy_mult = -1.0
	_last_surge = -1.0
	_last_livery_hp_key = -1
	_last_livery_flash_key = -1


func _base_emissive_energy() -> float:
	if unit_role == "core" or unit_role == "redundancy_hub":
		return 1.42
	if unit_role == "hub":
		return 1.35
	if unit_role == "pylon" or unit_role == "collector" or unit_role == "capacitor" or unit_role == "shield" or unit_role == "drone_bay":
		return 1.38
	return 1.25


func set_in_flight(v: bool) -> void:
	if not _initialized:
		_ensure_initialized()
	_in_flight = v
	if v:
		_c_shield_on = false
		_last_shield_on = 0
		_shield_deploy_t = 0.0
		_last_deploy_prog = -1.0
		if _shield_dome != null:
			_shield_dome.visible = false
		if _fx_shield_halo != null:
			_fx_shield_halo.visible = false
		if has_perimeter_coils:
			_update_perimeter_coils(0.0, 0.0)


## Updates per-frame dynamic unit visuals from simulation entity dictionary.
func update_visual(entity: Dictionary, dt: float, state_changed: bool = true) -> void:
	if not _initialized:
		_ensure_initialized()
	if not _driven_by_update_visual:
		_driven_by_update_visual = true
		set_process(false)
	_time += dt

	var is_proj: bool = _in_flight or entity.has("vel") or bool(entity.get("creates_structure", false))
	var parse_state: bool = state_changed or not _has_cached_entity
	if parse_state:
		_has_cached_entity = true
		var emp_turns: int = int(entity.get("emp_turns", 0))
		var virus_turns: int = int(entity.get("virus_turns", 0))
		_c_cooldown = int(entity.get("aa_cooldown_cycles", 0))
		_c_is_emped = emp_turns > 0 or bool(entity.get("emped", false))
		_c_is_virus = virus_turns > 0 or bool(entity.get("infected", false))
		var is_disabled: bool = _c_is_emped or _c_is_virus or bool(entity.get("disabled", false))
		_c_is_powered = bool(entity.get("powered", true))
		var hp: float = float(entity.get("hp", 1.0))
		var max_hp: float = maxf(1.0, float(entity.get("max_hp", hp)))
		_c_hp = int(round(hp))
		_c_max_hp = int(round(max_hp))
		_c_unit_type = int(entity.get("type", 0))
		_c_hp_ratio = clampf(hp / max_hp, 0.0, 1.0)
		_c_hit_flash = clampf(float(entity.get("hit_flash", 0.0)), 0.0, 1.0)
		_c_dome_hit_flash = clampf(float(entity.get("dome_hit_flash", 0.0)), 0.0, 1.0)
		_c_active = _c_is_powered and not is_disabled
		_c_proj_ut = int(entity.get("type", 0)) if unit_role == "projectile" else 0
		if _shield_dome != null:
			_c_shield_on = false if is_proj else (_c_active and bool(entity.get("shield_active", true)))
			_c_effect_rad = float(entity.get("effect_radius", 10.5))
			if _shield_shader_mat != null:
				var panel_str: String = str(entity.get("shield_panels", ""))
				if panel_str.is_empty():
					if _last_shield_panel_mode != 0:
						_last_shield_panel_mode = 0
						_shield_shader_mat.set_shader_parameter("u_panel_mode", 0.0)
				else:
					if _last_shield_panel_mode != 1:
						_last_shield_panel_mode = 1
						_shield_shader_mat.set_shader_parameter("u_panel_mode", 1.0)
					if panel_str != _last_shield_panels_str:
						_last_shield_panels_str = panel_str
						var buf := PackedByteArray()
						buf.resize(256)
						buf.fill(255)
						var plen: int = mini(panel_str.length(), 256)
						for pi in range(plen):
							var ch: int = panel_str.unicode_at(pi)
							if ch <= 48:
								buf[pi] = 0
							elif ch == 49:
								buf[pi] = 85
							elif ch == 50:
								buf[pi] = 170
							else:
								buf[pi] = 255
						if _shield_panel_img == null:
							_shield_panel_img = Image.create_from_data(256, 1, false, Image.FORMAT_R8, buf)
							_shield_panel_tex = ImageTexture.create_from_image(_shield_panel_img)
						else:
							_shield_panel_img.set_data(256, 1, false, Image.FORMAT_R8, buf)
							_shield_panel_tex.update(_shield_panel_img)
						_shield_shader_mat.set_shader_parameter("u_panel_state", _shield_panel_tex)
		_c_has_light_pulse = _c_is_emped or _c_is_virus or unit_role == "pylon" or unit_role == "mine" or _is_breathing_role or (_c_active and _is_hub_or_core)
		_c_has_part_anim = (_c_active and (
			_searchlight_pivot != null or _anim_spinner != null or _anim_turret != null or _anim_piston != null
			or _fx_core_ring != null or _fx_siphon != null or _fx_geo_steam != null
			or _fx_shield_halo != null or _fx_pylon_arcs != null
		)) or (unit_role == "projectile" and (_c_proj_ut == 1 or _c_proj_ut == 7))
		needs_anim_tick = _c_has_light_pulse or _c_has_part_anim or _drill_active or _drill_cleanup_pending or (_c_is_virus and not is_proj) or (_shield_dome != null and _c_shield_on and (_c_hit_flash > 0.001 or _c_dome_hit_flash > 0.001 or (has_perimeter_coils and _shield_deploy_t < 1.55)))

	var active: bool = _c_active
	var is_emped: bool = _c_is_emped
	var is_virus: bool = _c_is_virus
	var is_powered: bool = _c_is_powered
	var cooldown: int = _c_cooldown
	var hp_ratio: float = _c_hp_ratio
	var hit_flash: float = _c_hit_flash
	var dome_flash: float = maxf(hit_flash, _c_dome_hit_flash)

	# 1. Tower rotating top searchlight, articulated functional parts & spinning projectiles
	if _c_has_part_anim or parse_state:
		if _searchlight_pivot != null and active:
			_searchlight_pivot.rotate_y(searchlight_speed * dt)
		_animate_functional_parts(dt, active)
		if unit_role == "projectile" and _mesh_instance != null:
			if _c_proj_ut == 1: # Fin-stabilized artillery warhead: clean axial rifling spin along flight axis (no end-over-end tumble)
				_mesh_instance.rotate_y(5.5 * dt)
			elif _c_proj_ut == 7: # Cluster triangular capsule spins around its axis before splitting
				_mesh_instance.rotate_y(9.0 * dt)

	# 2. Shield dome visibility, radius scaling, perimeter coil deploy sweep & hit-fry ripple flash
	var b_anim_val: float = float(entity.get("build_anim", 1.0))
	if _shield_dome != null and (is_proj or b_anim_val < 0.98):
		if not is_proj:
			_shield_was_building = true
		_shield_deploy_t = 0.0
		_last_deploy_prog = -1.0
		if _last_shield_on != 0:
			_last_shield_on = 0
			_shield_dome.visible = false
		if has_perimeter_coils:
			_update_perimeter_coils(0.0, 0.0)
	elif _shield_dome != null:
		var shield_on: bool = _c_shield_on
		if has_perimeter_coils:
			if shield_on:
				_shield_deploy_t = minf(_shield_deploy_t + dt, 1.60)
				if _shield_deploy_t < 1.55:
					needs_anim_tick = true
				var coil_t: float = clampf(_shield_deploy_t / 0.85, 0.0, 1.0)
				var dome_prog: float = clampf((_shield_deploy_t - 0.68) / 0.77, 0.0, 1.0)
				dome_prog = 1.0 - pow(1.0 - dome_prog, 2.2)
				_update_perimeter_coils(coil_t, clampf((_shield_deploy_t - 0.20) / 0.60, 0.0, 1.0))
				if _shield_shader_mat != null and absf(dome_prog - _last_deploy_prog) > 0.002:
					_last_deploy_prog = dome_prog
					_shield_shader_mat.set_shader_parameter("u_deploy_progress", dome_prog)
				if dome_prog <= 0.01:
					shield_on = false
			else:
				# Keep already-built coils seated, dip deploy timer so power restore sweeps dome back up
				if _shield_coils_configured:
					_update_perimeter_coils(1.0, 0.08 if not _c_is_powered else 0.25)
				_shield_deploy_t = minf(_shield_deploy_t, 0.65)
				_last_deploy_prog = -1.0

		if parse_state or (_c_shield_on and dome_flash > 0.001) or (has_perimeter_coils and _shield_deploy_t < 1.60):
			var shield_on_i: int = 1 if shield_on else 0
			if shield_on_i != _last_shield_on:
				_last_shield_on = shield_on_i
				_shield_dome.visible = shield_on
			if shield_on:
				var rad: float = _c_effect_rad
				if rad > 0.5 and (absf(rad - _last_shield_rad) > 0.001 or dome_flash > 0.001 or _last_shield_flash > 0.001):
					_last_shield_rad = rad
					var pulse_sc: float = 1.0 + dome_flash * 0.075 * sin(_time * 42.0)
					_shield_dome.scale = Vector3(rad * pulse_sc, rad * 0.72 * pulse_sc, rad * pulse_sc)
				if _shield_shader_mat != null and absf(dome_flash - _last_shield_flash) > 0.001:
					_last_shield_flash = dome_flash
					_shield_shader_mat.set_shader_parameter("u_hit_flash", dome_flash)

	# 3. Light energy modulation (EMP/disabled dimming, Pylon electric flicker, Virus pulse)
	if parse_state or _c_has_light_pulse:
		var energy_mult: float = 1.0
		var status_mode: int = 0 # 0=normal, 1=emped, 2=virus
		if not is_powered:
			energy_mult = 0.08
		elif is_emped:
			status_mode = 1
			var spark := 0.10 + 0.14 * maxf(0.0, sin(_time * 27.0 + _phase_seed) * cos(_time * 13.0))
			energy_mult = spark
		elif is_virus:
			# Active Virus infection: cut building glow/color completely to dead/unpowered neutral (no green tint!)
			status_mode = 2
			energy_mult = 0.0
		elif unit_role == "antiair" and cooldown > 0:
			energy_mult = 0.35
		elif unit_role == "pylon":
			var f1 := sin(_time * flicker_speed + _phase_seed)
			var f2 := sin(_time * (flicker_speed * 2.37) + _phase_seed * 1.7)
			var f3 := cos(_time * (flicker_speed * 0.61) - _phase_seed)
			energy_mult = 0.78 + 0.34 * clampf(0.5 + 0.35 * f1 + 0.25 * f2 + 0.15 * f3, 0.0, 1.4)
		elif _is_breathing_role:
			energy_mult = 0.90 + 0.14 * sin(_time * 2.6 + _phase_seed)
		elif unit_role == "mine":
			energy_mult = 0.50 + 0.45 * (0.5 + 0.5 * sin(_time * 2.2 + _phase_seed))
		var surge: float = 0.0
		if active and _is_hub_or_core:
			var breathe := 0.5 + 0.5 * sin(_time * 2.4 + _phase_seed)
			surge = pow(maxf(0.0, sin(_time * 2.025 + _phase_seed) * cos(_time * 0.675 + _phase_seed * 0.7)), 3.0)
			energy_mult = 0.88 + 0.08 * breathe + 0.34 * surge

		var mode_changed: bool = (status_mode != _last_status_mode)
		var energy_changed: bool = mode_changed or absf(energy_mult - _last_energy_mult) > 0.004 or absf(surge - _last_surge) > 0.004

		if energy_changed:
			_last_status_mode = status_mode
			_last_energy_mult = energy_mult
			_last_surge = surge

			var light_tint := _light_color
			var bounce_tint := _light_color.lerp(_emissive_color, 0.12 + 0.18 * surge)
			if status_mode == 2:
				# Dead/unpowered neutral when infected by Virus (no green tint)
				light_tint = Color(0.10, 0.11, 0.13, 1.0)
				bounce_tint = light_tint
			elif status_mode == 1:
				light_tint = Color(0.32, 0.62, 0.98, 1.0)
				bounce_tint = light_tint

			for i in range(_lights.size()):
				var l := _lights[i]
				if l.name == "FlareBurnLight":
					continue
				l.light_energy = _base_light_energies[i] * energy_mult
				if mode_changed or (_light_is_hub_bounce[i] and _is_hub_or_core):
					l.light_color = bounce_tint if _light_is_hub_bounce[i] else light_tint

			# 4. Emissive material & incision conduits
			if _emissive_mat != null:
				if status_mode == 2:
					if mode_changed:
						_emissive_mat.albedo_color = Color(0.08, 0.09, 0.11, 1.0)
						_emissive_mat.emission = Color(0.0, 0.0, 0.0, 1.0)
					_emissive_mat.emission_energy_multiplier = 0.0
				elif status_mode == 1:
					if mode_changed:
						_emissive_mat.albedo_color = Color(0.26, 0.38, 0.52, 1.0)
						_emissive_mat.emission = Color(0.34, 0.68, 1.0, 1.0)
					_emissive_mat.emission_energy_multiplier = 0.75 * energy_mult
				else:
					if mode_changed:
						_emissive_mat.albedo_color = _emissive_color
					if mode_changed or _is_hub_or_core:
						_emissive_mat.emission = _emissive_color.lerp(_core_hot_color, 0.04 + 0.46 * surge)
					var base_e: float = _base_emissive_e + (2.25 * surge if _is_hub_or_core else 0.0)
					_emissive_mat.emission_energy_multiplier = base_e * energy_mult

			if _coil_emissive_mat != null:
				if status_mode == 2:
					_coil_emissive_mat.albedo_color = Color(0.08, 0.09, 0.11, 1.0)
					_coil_emissive_mat.emission = Color(0.0, 0.0, 0.0, 1.0)
					_coil_emissive_mat.emission_energy_multiplier = 0.0
				elif status_mode == 1:
					_coil_emissive_mat.albedo_color = Color(0.26, 0.38, 0.52, 1.0)
					_coil_emissive_mat.emission = Color(0.34, 0.68, 1.0, 1.0)
					_coil_emissive_mat.emission_energy_multiplier = 0.75 * energy_mult
				else:
					_coil_emissive_mat.albedo_color = _emissive_color
					_coil_emissive_mat.emission = _emissive_color
					_coil_emissive_mat.emission_energy_multiplier = 1.45 * energy_mult

			if _incision_mat != null:
				if status_mode == 2:
					if mode_changed:
						_incision_mat.albedo_color = Color(0.08, 0.09, 0.11, 1.0)
						_incision_mat.emission = Color(0.0, 0.0, 0.0, 1.0)
					_incision_mat.emission_energy_multiplier = 0.0
				elif status_mode == 1:
					if mode_changed:
						_incision_mat.emission = Color(0.34, 0.68, 1.0, 1.0)
					_incision_mat.emission_energy_multiplier = 0.65 * energy_mult
				else:
					if mode_changed or _is_hub_or_core:
						var seam_col := _emissive_color.lerp(_core_hot_color, 0.06 + 0.38 * surge)
						_incision_mat.albedo_color = seam_col
						_incision_mat.emission = seam_col
					_incision_mat.emission_energy_multiplier = (1.35 + 1.55 * surge) * energy_mult

			if _dome_glass_shader_mat != null:
				if mode_changed:
					_dome_glass_shader_mat.set_shader_parameter("u_status_mode", status_mode)
				_dome_glass_shader_mat.set_shader_parameter("u_energy_mult", energy_mult)
				_dome_glass_shader_mat.set_shader_parameter("u_surge", surge)

	# 4. Floating Red Holographic "UNPLUGGED" Symbol in front of actively Virus-infected buildings
	if is_virus and not is_proj:
		_update_virus_hologram(true)
	elif _virus_holo_root != null and _virus_holo_root.visible:
		_update_virus_hologram(false)

	# 5. Vision-gated damage-scaled building smoke & critical embers
	if parse_state:
		_update_damage_smoke(is_proj)

	# 6. Strictly visual 3-stage "Fabricate & Anchor" landing drill animation
	if _drill_active or _drill_cleanup_pending:
		_tick_anchor_drill_anim(dt)
		if _drill_active or _drill_cleanup_pending:
			needs_anim_tick = true

	if parse_state and (_livery_mat != null or _hull_titanium_mat != null or _citadel_armor_mat != null):
		var hp_key: int = int(round(minf(hp_ratio, 0.5) * 200.0))
		var flash_key: int = int(round(hit_flash * 200.0))
		if hp_key != _last_livery_hp_key or flash_key != _last_livery_flash_key:
			_last_livery_hp_key = hp_key
			_last_livery_flash_key = flash_key
			if _livery_mat != null:
				var base_col := _deep_color
				if hp_ratio < 0.5:
					base_col = base_col.lerp(Color(0.18, 0.14, 0.12, 1.0), (0.5 - hp_ratio) * 0.7)
				if hit_flash > 0.01:
					base_col = base_col.lerp(Color(1.0, 0.92, 0.78, 1.0), hit_flash * 0.85)
				_livery_mat.albedo_color = base_col
			if _hull_titanium_mat != null:
				var hull_col := Color(0.93, 0.94, 0.96, 1.0)
				if hp_ratio < 0.5:
					hull_col = hull_col.lerp(Color(0.32, 0.28, 0.25, 1.0), (0.5 - hp_ratio) * 0.75)
				if hit_flash > 0.01:
					hull_col = hull_col.lerp(Color(1.0, 0.92, 0.78, 1.0), hit_flash * 0.85)
				_hull_titanium_mat.albedo_color = hull_col
			if _citadel_armor_mat != null:
				var cit_col := Color(0.94, 0.96, 1.0, 1.0)
				if hp_ratio < 0.5:
					cit_col = cit_col.lerp(Color(0.36, 0.30, 0.26, 1.0), (0.5 - hp_ratio) * 0.75)
				if hit_flash > 0.01:
					cit_col = cit_col.lerp(Color(1.0, 0.92, 0.78, 1.0), hit_flash * 0.85)
				_citadel_armor_mat.albedo_color = cit_col


func _compute_is_geothermal_collector() -> bool:
	if name.to_lower().find("geothermal") != -1:
		return true
	if _mesh_instance != null and _mesh_instance.mesh != null and _mesh_instance.mesh.resource_path.to_lower().find("geothermal") != -1:
		return true
	return bool(GameSession.match_config.get("geothermal_vents", GameSession.geothermal_vents))


func _is_geothermal_collector() -> bool:
	return _is_geo_collector_cached


static func _get_pylon_smoke_texture() -> Texture2D:
	if _pylon_smoke_tex != null:
		return _pylon_smoke_tex
	var sz: int = 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx: float = (float(x) - half) / half
			var dy: float = (float(y) - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			var a: float = clampf(1.0 - r, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			img.set_pixel(x, y, Color(0.22, 0.22, 0.25, a))
	_pylon_smoke_tex = ImageTexture.create_from_image(img)
	return _pylon_smoke_tex


func _create_pylon_smoke_particles() -> GPUParticles3D:
	var gp := GPUParticles3D.new()
	gp.name = "PylonSmoke"
	gp.position = Vector3(0.0, 0.92, 0.0)
	gp.amount = 14
	gp.lifetime = 1.85
	gp.preprocess = 0.4
	gp.emitting = false
	gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.20
	pm.direction = Vector3(0.10, 1.0, 0.06)
	pm.spread = 22.0
	pm.gravity = Vector3(0.0, 0.35, 0.0)
	pm.initial_velocity_min = 0.75
	pm.initial_velocity_max = 1.35
	pm.scale_min = 0.65
	pm.scale_max = 1.45
	var grad := Gradient.new()
	grad.set_color(0, Color(0.32, 0.24, 0.18, 0.78))
	grad.add_point(0.25, Color(0.16, 0.16, 0.18, 0.72))
	grad.set_color(grad.get_point_count() - 1, Color(0.10, 0.10, 0.12, 0.0))
	var gtex := GradientTexture1D.new()
	gtex.gradient = grad
	pm.color_ramp = gtex
	gp.process_material = pm

	var qm := QuadMesh.new()
	qm.size = Vector2(0.72, 0.72)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.vertex_color_use_as_albedo = true
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.albedo_texture = _get_pylon_smoke_texture()
	sm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	qm.material = sm
	gp.draw_pass_1 = qm
	return gp


func configure_shield_coils(local_positions: Array[Vector3], local_yaws: Array[float], instant: bool = false, knocked_out: Array[bool] = [], emp_disabled: Array[bool] = []) -> void:
	_ensure_initialized()
	if not has_perimeter_coils:
		return
	var mpath: String = perimeter_coil_mesh_path if not perimeter_coil_mesh_path.is_empty() else SHIELD_COIL_MESH_PATH
	var coil_mesh: Mesh = _shield_coil_mesh_cache.get(mpath) as Mesh
	if coil_mesh == null and ResourceLoader.exists(mpath):
		coil_mesh = ResourceLoader.load(mpath) as Mesh
		if coil_mesh != null:
			_shield_coil_mesh_cache[mpath] = coil_mesh
	if coil_mesh == null:
		return
	if _perimeter_coils_root == null:
		_perimeter_coils_root = Node3D.new()
		_perimeter_coils_root.name = "PerimeterCoils"
		add_child(_perimeter_coils_root)
	if _coil_emissive_mat == null:
		_coil_emissive_mat = StandardMaterial3D.new()
		_coil_emissive_mat.emission_enabled = true
		_coil_emissive_mat.metallic = 0.15
		_coil_emissive_mat.roughness = 0.10
		_coil_emissive_mat.albedo_color = _emissive_color
		_coil_emissive_mat.emission = _emissive_color
		_coil_emissive_mat.emission_energy_multiplier = 1.45
	if _coil_dead_emissive_mat == null:
		_coil_dead_emissive_mat = StandardMaterial3D.new()
		_coil_dead_emissive_mat.emission_enabled = true
		_coil_dead_emissive_mat.metallic = 0.35
		_coil_dead_emissive_mat.roughness = 0.72
		_coil_dead_emissive_mat.albedo_color = Color(0.09, 0.09, 0.10, 1.0)
		_coil_dead_emissive_mat.emission = Color(0.45, 0.14, 0.04, 1.0)
		_coil_dead_emissive_mat.emission_energy_multiplier = 0.28
	if _coil_emp_emissive_mat == null:
		_coil_emp_emissive_mat = StandardMaterial3D.new()
		_coil_emp_emissive_mat.emission_enabled = true
		_coil_emp_emissive_mat.metallic = 0.25
		_coil_emp_emissive_mat.roughness = 0.40
		_coil_emp_emissive_mat.albedo_color = Color(0.22, 0.34, 0.48, 1.0)
		_coil_emp_emissive_mat.emission = Color(0.34, 0.72, 1.0, 1.0)
		_coil_emp_emissive_mat.emission_energy_multiplier = 0.42
	if _coil_accent_mat == null:
		_coil_accent_mat = StandardMaterial3D.new()
		_coil_accent_mat.metallic = 0.45
		_coil_accent_mat.roughness = 0.26
		_coil_accent_mat.albedo_color = _emissive_color.lerp(_deep_color, 0.35)

	var count: int = mini(local_positions.size(), local_yaws.size())
	# Reuse existing MeshInstance3D nodes when possible
	while _coil_nodes.size() > count:
		var old: MeshInstance3D = _coil_nodes.pop_back()
		if is_instance_valid(old):
			old.queue_free()
	while _coil_smoke_nodes.size() > count:
		_coil_smoke_nodes.pop_back()
	_coil_target_pos.resize(count)
	_coil_knocked_out.resize(count)

	for i in range(count):
		var is_ko: bool = (i < knocked_out.size() and knocked_out[i])
		var is_emp: bool = (not is_ko) and (i < emp_disabled.size() and emp_disabled[i])
		_coil_knocked_out[i] = is_ko
		var mi: MeshInstance3D
		var smoke: GPUParticles3D
		if i < _coil_nodes.size() and is_instance_valid(_coil_nodes[i]):
			mi = _coil_nodes[i]
			smoke = _coil_smoke_nodes[i] if i < _coil_smoke_nodes.size() else null
		else:
			mi = MeshInstance3D.new()
			mi.name = "ShieldCoil_%d" % i
			mi.mesh = coil_mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			smoke = _create_pylon_smoke_particles()
			mi.add_child(smoke)
			_perimeter_coils_root.add_child(mi)
			_coil_nodes.append(mi)
			_coil_smoke_nodes.append(smoke)
		var em_mat: StandardMaterial3D = _coil_dead_emissive_mat if is_ko else (_coil_emp_emissive_mat if is_emp else _coil_emissive_mat)
		var ac_mat: StandardMaterial3D = _coil_dead_emissive_mat if is_ko else (_coil_emp_emissive_mat if is_emp else _coil_accent_mat)
		if coil_mesh is ArrayMesh:
			var am := coil_mesh as ArrayMesh
			for s in range(am.get_surface_count()):
				var sn := am.surface_get_name(s)
				if sn == "mat_3_emissive":
					mi.set_surface_override_material(s, em_mat)
				elif sn == "mat_accent_team":
					mi.set_surface_override_material(s, ac_mat)
		_coil_target_pos[i] = local_positions[i]
		mi.rotation = Vector3(0.16, local_yaws[i], 0.12) if is_ko else Vector3(0.0, local_yaws[i], 0.0)
		if smoke != null and is_instance_valid(smoke):
			smoke.emitting = is_ko

	var first_deploy: bool = not _shield_coils_configured
	_shield_coils_configured = true
	if instant and not _shield_was_building:
		_shield_deploy_t = 1.60
		_update_perimeter_coils(1.0, 1.0)
	elif first_deploy or _shield_was_building:
		_shield_was_building = false
		_shield_deploy_t = 0.0
		_last_deploy_prog = -1.0
		_update_perimeter_coils(0.0, 0.0)
		needs_anim_tick = true
	else:
		_update_perimeter_coils(clampf(_shield_deploy_t / 0.85, 0.0, 1.0), 1.0)


func _update_perimeter_coils(coil_progress: float, glow_mult: float) -> void:
	var n: int = _coil_nodes.size()
	if n == 0:
		return
	var vis: bool = coil_progress > 0.005
	for i in range(n):
		var mi: MeshInstance3D = _coil_nodes[i]
		if not is_instance_valid(mi):
			continue
		mi.visible = vis
		if not vis:
			continue
		# Stagger each coil slightly around the ring for a smooth mechanical wave emergence
		var stagger: float = float(i) * 0.055
		var local_t: float = clampf((coil_progress - stagger) / maxf(0.25, 1.0 - float(n - 1) * 0.055), 0.0, 1.0)
		var eased: float = 1.0 - pow(1.0 - local_t, 3.0)
		var tp: Vector3 = _coil_target_pos[i]
		mi.position = Vector3(tp.x, tp.y - (1.0 - eased) * 1.05, tp.z)
	if _coil_emissive_mat != null and _c_is_powered and not _c_is_emped and not _c_is_virus:
		_coil_emissive_mat.emission_energy_multiplier = 1.45 * clampf(glow_mult, 0.08, 1.2)


func aim_turret_world(world_pos: Vector3) -> void:
	if not _initialized or _anim_turret == null:
		return
	if unit_role != "offense" and unit_role != "mortar":
		return
	var lp: Vector3 = to_local(world_pos)
	if lp.x * lp.x + lp.z * lp.z < 0.01:
		return
	_turret_target_local_yaw = wrapf(atan2(lp.x, lp.z) - _turret_base_yaw, 0.0, TAU)
	_turret_aim_timer = 0.25


func track_air_target(world_pos: Vector3) -> void:
	if not _initialized or _anim_turret == null or unit_role != "antiair":
		return
	var lp: Vector3 = to_local(world_pos)
	if lp.x * lp.x + lp.z * lp.z < 0.01:
		return
	_aa_target_local_yaw = wrapf(atan2(lp.x, lp.z) - _turret_base_yaw, 0.0, TAU)
	_aa_track_timer = 0.28


func _animate_functional_parts(dt: float, active: bool) -> void:
	if _anim_spinner != null and active:
		if unit_role == "core" or unit_role == "redundancy_hub":
			if _dome_glass_mat != null or _dome_glass_shader_mat != null:
				# Geodesic Lunar Base: slow deliberate interior biolab/reactor core rotation
				_anim_spinner.rotate_y(0.55 * dt)
			elif _citadel_armor_mat != null:
				# Fortified Bastion: steady recessed reactor turbine rotation
				_anim_spinner.rotate_y(0.85 * dt)
			elif _resolved_style == "aetherium":
				_anim_spinner.rotate_y(1.45 * dt)
				_anim_spinner.rotation.x = sin(_time * 1.35 + _phase_seed) * 0.16
				_anim_spinner.rotation.z = cos(_time * 1.10 + _phase_seed) * 0.12
			elif _resolved_style == "biosphere":
				_anim_spinner.rotate_y(1.15 * dt)
				_anim_spinner.rotation.x = sin(_time * 0.95 + _phase_seed) * 0.08
			elif _resolved_style == "rustbelt":
				_anim_spinner.rotate_y(1.85 * dt)
			else:
				_anim_spinner.rotate_y(1.30 * dt)
		elif unit_role == "hub":
			_anim_spinner.rotate_y((0.68 if (_dome_glass_mat != null or _dome_glass_shader_mat != null) else (0.95 if _citadel_armor_mat != null else 1.65)) * dt)
		elif unit_role == "collector":
			_anim_spinner.rotate_y(2.85 * dt)
		elif unit_role == "tower":
			# Exact lockstep with SearchlightPivot so radar dish, scan cone, and spotlight never drift
			_anim_spinner.rotate_y(searchlight_speed * dt)
		elif unit_role == "shield":
			_anim_spinner.rotate_y(1.85 * dt)
			_anim_spinner.rotation.x = sin(_time * 1.4 + _phase_seed) * 0.10
			_anim_spinner.rotation.z = cos(_time * 1.2 + _phase_seed) * 0.10
		elif unit_role == "capacitor":
			_anim_spinner.rotate_y(1.35 * dt)
		elif unit_role == "drone_bay":
			_anim_spinner.rotate_y(1.45 * dt)
			_anim_spinner.position.y = _spinner_base_y + sin(_time * 2.8 + _phase_seed) * 0.055
		elif unit_role == "balloon":
			_anim_spinner.rotate_y(2.40 * dt)
		elif unit_role == "crawler":
			_anim_spinner.rotation.y = sin(_time * 1.9 + _phase_seed) * 0.55
		elif unit_role == "mine":
			_anim_spinner.rotate_y(0.85 * dt)
		elif unit_role == "repair":
			_anim_spinner.rotate_y(2.45 * dt)
		elif unit_role == "pylon":
			_anim_spinner.rotate_y(3.20 * dt)
		elif unit_role == "projectile":
			_anim_spinner.rotate_y(2.65 * dt)
		else:
			_anim_spinner.rotate_y(1.50 * dt)

	if _anim_turret != null and active:
		if unit_role == "antiair":
			if _aa_track_timer > 0.0:
				_aa_track_timer = maxf(0.0, _aa_track_timer - dt)
				var diff: float = wrapf(_aa_target_local_yaw - _aa_swivel_angle, -PI, PI)
				var max_step: float = 6.5 * dt
				_aa_swivel_angle = wrapf(_aa_swivel_angle + clampf(diff, -max_step, max_step), 0.0, TAU)
			else:
				# Full 360-degree tactical sky-sweep with smooth 120-degree radar-sector scan cadences
				var cd_mult: float = 0.35 if _c_cooldown > 0 else 1.0
				var sweep_rate: float = (0.78 * cd_mult) * (1.0 + 0.72 * cos(_aa_swivel_angle * 3.0 + _phase_seed))
				_aa_swivel_angle = wrapf(_aa_swivel_angle + sweep_rate * dt, 0.0, TAU)
			_anim_turret.rotation.y = _turret_base_yaw + _aa_swivel_angle
		else:
			# Full 360-degree live aiming slew + weighted idle surveillance sweep (Offense / Mortar)
			if _turret_aim_timer > 0.0:
				_turret_aim_timer = maxf(0.0, _turret_aim_timer - dt)
				var t_diff: float = wrapf(_turret_target_local_yaw - _turret_swivel_angle, -PI, PI)
				var t_max: float = (4.2 if unit_role == "offense" else 3.4) * dt
				_turret_swivel_angle = wrapf(_turret_swivel_angle + clampf(t_diff, -t_max, t_max), 0.0, TAU)
			else:
				var base_spd: float = 0.42 if unit_role == "offense" else 0.34
				var idle_rate: float = base_spd * (1.0 + 0.65 * cos(_turret_swivel_angle * 2.0 + _phase_seed))
				_turret_swivel_angle = wrapf(_turret_swivel_angle + idle_rate * dt, 0.0, TAU)
			_anim_turret.rotation.y = _turret_base_yaw + _turret_swivel_angle

	if _anim_piston != null and active:
		if unit_role == "thumper" or (unit_role == "projectile" and _c_proj_ut == 20):
			# Rhythmic hydraulic seismic pound: slow lift -> apex hold -> sharp slam down
			var u: float = fposmod(_time * 0.85 + _phase_seed * 0.15915, 1.0)
			var y_off: float = -0.14
			if u < 0.70:
				y_off = lerpf(-0.14, 0.14, smoothstep(0.0, 0.70, u))
			elif u < 0.80:
				y_off = 0.14
			elif u < 0.90:
				y_off = lerpf(0.14, -0.14, pow((u - 0.80) / 0.10, 2.0))
			_anim_piston.position.y = _piston_base_y + y_off
		elif unit_role == "collector":
			# Rhythmic energy extractor pump
			var raw_p: float = sin(_time * 3.8 + _phase_seed)
			var pump: float = raw_p - 0.18 * sin(2.0 * (_time * 3.8 + _phase_seed))
			_anim_piston.position.y = _piston_base_y + clampf(pump, -1.0, 1.0) * 0.14
		elif unit_role == "core":
			var stroke: float = 0.09
			if _resolved_style == "biosphere":
				stroke = 0.07
			elif _resolved_style == "aetherium":
				stroke = 0.08
			elif _resolved_style == "rustbelt":
				stroke = 0.11
			var spd: float = 3.6 if _resolved_style == "rustbelt" else 2.6
			_anim_piston.position.y = _piston_base_y + sin(_time * spd + _phase_seed) * stroke
		else:
			_anim_piston.position.y = _piston_base_y + sin(_time * 3.0 + _phase_seed) * 0.08

	# Role-specific lightweight procedural FX
	if _fx_core_ring != null:
		_fx_core_ring.visible = active
		if active:
			var cyc: float = fposmod(_time * 0.52 + _phase_seed * 0.15915, 1.0)
			_fx_core_ring.position.y = lerpf(0.55, 1.62, cyc)
			var sc: float = lerpf(1.06, 0.52, cyc)
			_fx_core_ring.scale = Vector3(sc, 1.0, sc)
			if _fx_core_ring_mat != null:
				var a: float = sin(cyc * PI) * 0.44
				_fx_core_ring_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, a)

	if _fx_siphon != null:
		_fx_siphon.visible = active
		if active:
			var is_geo: bool = _is_geothermal_collector()
			_fx_siphon.rotate_y((3.2 if is_geo else 4.5) * dt)
			var pulse: float = 0.88 + 0.18 * sin(_time * 3.8 + _phase_seed)
			_fx_siphon.scale = Vector3(pulse, 1.0, pulse)
			if _fx_siphon_mat != null:
				var sc_col: Color = Color(1.0, 0.46, 0.14, 1.0).lerp(_emissive_color, 0.34) if is_geo else _emissive_color.lerp(Color(0.70, 0.34, 1.0, 1.0), 0.58)
				_fx_siphon_mat.albedo_color = Color(sc_col.r, sc_col.g, sc_col.b, (0.34 if is_geo else 0.28) + 0.14 * pulse)

	if _fx_geo_steam != null:
		var show_steam: bool = active and _is_geothermal_collector()
		_fx_geo_steam.visible = show_steam
		if show_steam:
			var pulse_s: float = 0.90 + 0.14 * sin(_time * 2.8 + _phase_seed)
			_fx_geo_steam.position.y = 1.80
			_fx_geo_steam.scale = Vector3(pulse_s, 0.94 + 0.12 * sin(_time * 2.1 + _phase_seed), pulse_s)
			_fx_geo_steam.rotate_y(0.85 * dt)
			if _fx_geo_steam_mat != null:
				_fx_geo_steam_mat.set_shader_parameter("u_alpha", 0.16 + 0.05 * pulse_s)

	if _fx_radar_cone != null:
		_fx_radar_cone.visible = active

	if _fx_shield_halo != null:
		var show_halo: bool = active and not _in_flight
		_fx_shield_halo.visible = show_halo
		if show_halo:
			_fx_shield_halo.rotate_y(-2.1 * dt)
			_fx_shield_halo.rotation.x = sin(_time * 2.2 + _phase_seed) * 0.22
			_fx_shield_halo.rotation.z = cos(_time * 1.9 + _phase_seed) * 0.22

	if _fx_pylon_arcs != null and _fx_pylon_im != null:
		if _fx_pylon_arcs.visible != active:
			_fx_pylon_arcs.visible = active
			if not active:
				_fx_pylon_im.clear_surfaces()
				_last_pylon_step = -1
		if active:
			var p_step: int = int(floor(_time * 24.0))
			if p_step != _last_pylon_step:
				_last_pylon_step = p_step
				_fx_pylon_im.clear_surfaces()
				_fx_pylon_im.surface_begin(Mesh.PRIMITIVE_LINES)
				var col_a := _emissive_color.lerp(Color(0.82, 0.96, 1.0, 1.0), 0.55)
				col_a.a = 0.92
				var arc_y: float = _anim_spinner.position.y if _anim_spinner != null else 1.56
				var arc_r: float = 0.28 if _resolved_style == "ironworks" else 0.42
				for k in range(3):
					var a0: float = _time * 3.2 + float(k) * (TAU / 3.0) + _phase_seed
					var a1: float = a0 + TAU / 3.0
					var p0 := Vector3(cos(a0) * arc_r, arc_y, sin(a0) * arc_r)
					var p1 := Vector3(cos(a1) * arc_r, arc_y, sin(a1) * arc_r)
					var prev := p0
					for s in range(1, 5):
						var f: float = float(s) / 4.0
						var env: float = sin(f * PI)
						var jit_y: float = sin(_time * 34.0 + float(k * 7 + s * 5) + _phase_seed) * 0.16 * env
						var jit_r: float = cos(_time * 29.0 - float(k * 11 + s * 3)) * 0.12 * env
						var cur := p0.lerp(p1, f) + Vector3(cos(a0 + f) * jit_r, jit_y + 0.08 * env, sin(a0 + f) * jit_r)
						_fx_pylon_im.surface_set_color(col_a); _fx_pylon_im.surface_add_vertex(prev)
						_fx_pylon_im.surface_set_color(col_a); _fx_pylon_im.surface_add_vertex(cur)
						prev = cur
				_fx_pylon_im.surface_end()


## Animates Repair Drone spider-leg crawling gait vs. jetpack gap-flight mode.
func set_repair_drone_state(is_flying: bool, horiz_speed: float, dt: float) -> void:
	if not _initialized:
		_ensure_initialized()
	_repair_is_flying = is_flying
	if is_flying:
		_repair_walk_phase += dt * 10.0
		var hover_sway: float = sin(_repair_walk_phase) * 0.05
		if _repair_leg_a != null:
			_repair_leg_a.rotation = Vector3(0.24 + hover_sway, 0.0, 0.0)
			_repair_leg_a.position = Vector3(0.0, -0.025, 0.0)
		if _repair_leg_b != null:
			_repair_leg_b.rotation = Vector3(0.24 - hover_sway, 0.0, 0.0)
			_repair_leg_b.position = Vector3(0.0, -0.025, 0.0)
		if _mesh_instance != null:
			_mesh_instance.position.y = sin(_repair_walk_phase * 1.4) * 0.018
		if _repair_jets != null:
			_repair_jets.visible = true
			var flicker: float = 0.90 + 0.34 * sin(_time * 48.0 + _phase_seed) + 0.14 * cos(_time * 73.0)
			var width_f: float = 0.92 + 0.14 * cos(_time * 41.0 + _phase_seed)
			_repair_jets.scale = Vector3(width_f, width_f, clampf(flicker, 0.65, 1.42))
	else:
		var spd: float = clampf(horiz_speed, 5.0, 26.0)
		_repair_walk_phase += spd * 2.25 * dt
		var s: float = sin(_repair_walk_phase)
		var c: float = cos(_repair_walk_phase)
		if _repair_leg_a != null:
			_repair_leg_a.rotation = Vector3(s * 0.18, s * 0.14, c * 0.06)
			_repair_leg_a.position = Vector3(0.0, maxf(0.0, c) * 0.045, 0.0)
		if _repair_leg_b != null:
			_repair_leg_b.rotation = Vector3(-s * 0.18, -s * 0.14, -c * 0.06)
			_repair_leg_b.position = Vector3(0.0, maxf(0.0, -c) * 0.045, 0.0)
		if _mesh_instance != null:
			_mesh_instance.position.y = absf(s) * 0.022
		if _repair_jets != null:
			_repair_jets.visible = false


# ==============================================================================
# 3D RED HOLOGRAPHIC "UNPLUGGED" DISCONNECTED SYMBOL (ACTIVE VIRUS INFECTION)
# ==============================================================================
static func _build_merged_boxes_mesh(boxes: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for entry in boxes:
		var pos: Vector3 = entry[0]
		var sz: Vector3 = entry[1]
		var rot_z: float = float(entry[2])
		var bm := BoxMesh.new()
		bm.size = sz
		st.append_from(bm, 0, Transform3D(Basis(Vector3.BACK, rot_z), pos))
	return st.commit()


func _ensure_virus_hologram() -> void:
	if _virus_holo_root != null:
		return
	_virus_holo_root = Node3D.new()
	_virus_holo_root.name = "VirusUnpluggedHolo"
	_virus_holo_root.visible = false
	add_child(_virus_holo_root)

	if _static_virus_holo_mat == null:
		_static_virus_holo_mat = StandardMaterial3D.new()
		_static_virus_holo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_static_virus_holo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_static_virus_holo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_static_virus_holo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_static_virus_holo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_static_virus_holo_mat.albedo_color = Color(1.0, 0.16, 0.16, 0.88)
	if _static_virus_spark_mat == null:
		_static_virus_spark_mat = StandardMaterial3D.new()
		_static_virus_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_static_virus_spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_static_virus_spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_static_virus_spark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_static_virus_spark_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_static_virus_spark_mat.albedo_color = Color(1.0, 0.52, 0.42, 0.96)
	_virus_holo_mat = _static_virus_holo_mat
	_virus_holo_spark_mat = _static_virus_spark_mat

	if _static_virus_frame_mesh == null:
		var f_boxes: Array = []
		for sy in [-0.40, 0.40]:
			for sx in [-0.62, 0.62]:
				f_boxes.append([Vector3(sx, sy, 0.0), Vector3(0.18, 0.032, 0.02), 0.0])
				f_boxes.append([Vector3(sx + (0.075 if sx > 0.0 else -0.075), sy + (-0.06 if sy > 0.0 else 0.06), 0.0), Vector3(0.032, 0.15, 0.02), 0.0])
		_static_virus_frame_mesh = _build_merged_boxes_mesh(f_boxes)
		_static_virus_left_mesh = _build_merged_boxes_mesh([
			[Vector3(-0.34, 0.0, 0.0), Vector3(0.24, 0.065, 0.03), 0.0],
			[Vector3(-0.14, 0.0, 0.0), Vector3(0.22, 0.28, 0.045), 0.0],
			[Vector3(-0.02, 0.0, 0.0), Vector3(0.06, 0.34, 0.05), 0.0],
			[Vector3(0.11, 0.085, 0.0), Vector3(0.20, 0.052, 0.035), 0.0],
			[Vector3(0.11, -0.085, 0.0), Vector3(0.20, 0.052, 0.035), 0.0],
		])
		_static_virus_right_mesh = _build_merged_boxes_mesh([
			[Vector3(0.34, 0.0, 0.0), Vector3(0.24, 0.065, 0.03), 0.0],
			[Vector3(0.14, 0.0, 0.0), Vector3(0.22, 0.28, 0.045), 0.0],
			[Vector3(0.01, 0.135, 0.0), Vector3(0.10, 0.055, 0.05), 0.0],
			[Vector3(0.01, -0.135, 0.0), Vector3(0.10, 0.055, 0.05), 0.0],
			[Vector3(0.01, 0.0, 0.0), Vector3(0.08, 0.055, 0.05), 0.0],
		])
		_static_virus_spark_mesh = _build_merged_boxes_mesh([
			[Vector3(0.0, 0.16, 0.02), Vector3(0.045, 0.16, 0.03), 0.42],
			[Vector3(0.0, -0.16, 0.02), Vector3(0.045, 0.16, 0.03), 0.42],
			[Vector3(0.0, 0.0, 0.025), Vector3(0.042, 0.24, 0.03), -0.52],
		])

	var frame_mi := MeshInstance3D.new()
	frame_mi.mesh = _static_virus_frame_mesh
	frame_mi.material_override = _static_virus_holo_mat
	frame_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_virus_holo_root.add_child(frame_mi)

	_virus_holo_left = MeshInstance3D.new()
	(_virus_holo_left as MeshInstance3D).mesh = _static_virus_left_mesh
	(_virus_holo_left as MeshInstance3D).material_override = _static_virus_holo_mat
	(_virus_holo_left as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_virus_holo_root.add_child(_virus_holo_left)

	_virus_holo_right = MeshInstance3D.new()
	(_virus_holo_right as MeshInstance3D).mesh = _static_virus_right_mesh
	(_virus_holo_right as MeshInstance3D).material_override = _static_virus_holo_mat
	(_virus_holo_right as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_virus_holo_root.add_child(_virus_holo_right)

	_virus_holo_spark = MeshInstance3D.new()
	(_virus_holo_spark as MeshInstance3D).mesh = _static_virus_spark_mesh
	(_virus_holo_spark as MeshInstance3D).material_override = _static_virus_spark_mat
	(_virus_holo_spark as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_virus_holo_root.add_child(_virus_holo_spark)


func _update_virus_hologram(show_holo: bool) -> void:
	if not show_holo:
		if _virus_holo_root != null:
			_virus_holo_root.visible = false
		return
	_ensure_virus_hologram()
	_virus_holo_root.visible = true

	var front_r: float = 2.05 if (unit_role == "core" or unit_role == "redundancy_hub") else (1.72 if unit_role in ["hub", "collector", "shield", "offense", "mortar"] else 1.25)
	var holo_y: float = 1.80 if (unit_role == "core" or unit_role == "redundancy_hub") else (1.58 if unit_role in ["hub", "collector", "shield", "offense", "mortar"] else 1.15)
	var bob_y: float = sin(_time * 3.4 + _phase_seed) * 0.08
	var cam_pos: Vector3 = cached_camera_pos
	var has_cam_pos: bool = (cam_pos != Vector3.ZERO)
	if not has_cam_pos:
		var vp := get_viewport()
		var cam := vp.get_camera_3d() if vp != null else null
		if cam != null:
			cam_pos = cam.global_position
			has_cam_pos = true
	if has_cam_pos:
		var to_cam := cam_pos - global_position
		var horiz := Vector3(to_cam.x, 0.0, to_cam.z)
		var fwd_dir := horiz.normalized() if horiz.length_squared() > 0.001 else Vector3(0.0, 0.0, 1.0)
		var world_pos := global_position + fwd_dir * front_r + Vector3(0.0, holo_y + bob_y, 0.0)
		_virus_holo_root.global_position = world_pos
		_virus_holo_root.look_at(cam_pos, Vector3.UP)
	else:
		_virus_holo_root.position = Vector3(0.0, holo_y + bob_y, front_r)

	var pull: float = 0.16 + 0.11 * (0.5 + 0.5 * sin(_time * 3.8 + _phase_seed))
	if _virus_holo_left != null:
		_virus_holo_left.position.x = -pull
	if _virus_holo_right != null:
		_virus_holo_right.position.x = pull
	var glitch: float = 0.72 + 0.28 * sin(_time * 21.0 + _phase_seed) * cos(_time * 13.7)
	var spark_vis: bool = sin(_time * 18.0 + _phase_seed) > -0.25
	if _virus_holo_spark != null:
		_virus_holo_spark.visible = spark_vis
		_virus_holo_spark.scale = Vector3.ONE * (0.85 + 0.30 * absf(sin(_time * 14.0)))
	if _virus_holo_mat != null:
		_virus_holo_mat.albedo_color = Color(1.0, 0.12, 0.14, clampf(0.72 * glitch + 0.20, 0.45, 0.96))
	if _virus_holo_spark_mat != null:
		_virus_holo_spark_mat.albedo_color = Color(1.0, 0.58, 0.48, clampf(0.85 * glitch + 0.15, 0.55, 1.0))


# ==============================================================================
# VISION-GATED DAMAGE-SCALED SMOKE & CRITICAL EMBERS
# ==============================================================================
static func _get_damage_smoke_texture() -> Texture2D:
	if _dmg_smoke_tex != null:
		return _dmg_smoke_tex
	var sz: int = 48
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx: float = (float(x) - half) / half
			var dy: float = (float(y) - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			var billow: float = 1.0 + 0.12 * sin(atan2(dy, dx) * 3.0 + r * 4.0)
			var a: float = clampf(1.0 - r * billow, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_dmg_smoke_tex = ImageTexture.create_from_image(img)
	return _dmg_smoke_tex


static func _get_damage_ember_texture() -> Texture2D:
	if _dmg_ember_tex != null:
		return _dmg_ember_tex
	var sz: int = 16
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = float(sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx: float = (float(x) - half) / half
			var dy: float = (float(y) - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			var a: float = pow(clampf(1.0 - r, 0.0, 1.0), 2.2)
			img.set_pixel(x, y, Color(1.0, 0.88, 0.45, a))
	_dmg_ember_tex = ImageTexture.create_from_image(img)
	return _dmg_ember_tex


func _smoke_origin_height() -> float:
	if _c_unit_type == 0 or _c_unit_type == 27: # Command Core / Redundancy Hub
		return 1.55
	if _c_unit_type in [15, 16, 17, 18, 26]: # Hub, Collector, Shield, Offense, Mortar
		return 1.25
	if _c_unit_type in [9, 21]: # Tower, Pylon
		return 1.85
	if _c_unit_type == 12: # Crawler
		return 0.45
	return 0.95


static func _get_damage_smoke_pm_for_tier(tier: int) -> ParticleProcessMaterial:
	if _static_dmg_smoke_pms.has(tier):
		return _static_dmg_smoke_pms[tier] as ParticleProcessMaterial
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.48
	pm.direction = Vector3(0.14, 1.0, 0.08)
	pm.spread = 22.0
	pm.gravity = Vector3(0.06, 0.42, 0.04)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -28.0
	pm.angular_velocity_max = 28.0
	var grad := Gradient.new()
	if tier == 1:
		pm.initial_velocity_min = 0.65
		pm.initial_velocity_max = 1.05
		pm.scale_min = 0.45
		pm.scale_max = 0.80
		grad.set_color(0, Color(0.66, 0.68, 0.72, 0.42))
		grad.add_point(0.45, Color(0.50, 0.52, 0.56, 0.28))
		grad.set_color(grad.get_point_count() - 1, Color(0.38, 0.40, 0.44, 0.0))
	elif tier == 2:
		pm.initial_velocity_min = 1.05
		pm.initial_velocity_max = 1.65
		pm.scale_min = 0.78
		pm.scale_max = 1.32
		grad.set_color(0, Color(0.40, 0.34, 0.28, 0.72))
		grad.add_point(0.35, Color(0.24, 0.24, 0.27, 0.64))
		grad.set_color(grad.get_point_count() - 1, Color(0.14, 0.14, 0.16, 0.0))
	else:
		pm.initial_velocity_min = 1.45
		pm.initial_velocity_max = 2.25
		pm.scale_min = 1.05
		pm.scale_max = 1.85
		grad.set_color(0, Color(0.88, 0.38, 0.10, 0.86))
		grad.add_point(0.18, Color(0.18, 0.16, 0.17, 0.90))
		grad.add_point(0.55, Color(0.10, 0.10, 0.12, 0.76))
		grad.set_color(grad.get_point_count() - 1, Color(0.06, 0.06, 0.08, 0.0))
	var gtex := GradientTexture1D.new()
	gtex.gradient = grad
	pm.color_ramp = gtex
	_static_dmg_smoke_pms[tier] = pm
	return pm


func _ensure_damage_smoke_nodes() -> void:
	if _static_dmg_smoke_quad == null:
		_static_dmg_smoke_quad = QuadMesh.new()
		_static_dmg_smoke_quad.size = Vector2(0.95, 0.95)
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.vertex_color_use_as_albedo = true
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		sm.albedo_texture = _get_damage_smoke_texture()
		sm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_static_dmg_smoke_quad.material = sm

	if _static_dmg_ember_quad == null:
		_static_dmg_ember_quad = QuadMesh.new()
		_static_dmg_ember_quad.size = Vector2(0.24, 0.24)
		var esm := StandardMaterial3D.new()
		esm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		esm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		esm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		esm.vertex_color_use_as_albedo = true
		esm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		esm.albedo_texture = _get_damage_ember_texture()
		esm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_static_dmg_ember_quad.material = esm

	if _static_dmg_ember_pm == null:
		_static_dmg_ember_pm = ParticleProcessMaterial.new()
		_static_dmg_ember_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		_static_dmg_ember_pm.emission_sphere_radius = 0.55
		_static_dmg_ember_pm.direction = Vector3(0.10, 1.0, 0.06)
		_static_dmg_ember_pm.spread = 34.0
		_static_dmg_ember_pm.gravity = Vector3(0.0, 0.55, 0.0)
		_static_dmg_ember_pm.initial_velocity_min = 1.4
		_static_dmg_ember_pm.initial_velocity_max = 2.8
		_static_dmg_ember_pm.scale_min = 0.45
		_static_dmg_ember_pm.scale_max = 1.05
		var egrad := Gradient.new()
		egrad.set_color(0, Color(1.0, 0.92, 0.52, 1.0))
		egrad.add_point(0.45, Color(1.0, 0.42, 0.08, 0.92))
		egrad.set_color(egrad.get_point_count() - 1, Color(0.65, 0.14, 0.02, 0.0))
		var egtex := GradientTexture1D.new()
		egtex.gradient = egrad
		_static_dmg_ember_pm.color_ramp = egtex

	if _dmg_smoke == null:
		_dmg_smoke = GPUParticles3D.new()
		_dmg_smoke.name = "DamageSmoke"
		_dmg_smoke.position = Vector3(0.0, _smoke_origin_height(), 0.0)
		_dmg_smoke.amount = 26
		_dmg_smoke.lifetime = 2.4
		_dmg_smoke.preprocess = 0.0
		_dmg_smoke.emitting = false
		_dmg_smoke.visible = false
		_dmg_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_dmg_smoke.process_material = _get_damage_smoke_pm_for_tier(1)
		_dmg_smoke.draw_pass_1 = _static_dmg_smoke_quad
		add_child(_dmg_smoke)

	if _dmg_embers == null:
		_dmg_embers = GPUParticles3D.new()
		_dmg_embers.name = "DamageEmbers"
		_dmg_embers.position = Vector3(0.0, _smoke_origin_height() * 0.82, 0.0)
		_dmg_embers.amount = 20
		_dmg_embers.lifetime = 1.35
		_dmg_embers.preprocess = 0.0
		_dmg_embers.emitting = false
		_dmg_embers.visible = false
		_dmg_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_dmg_embers.process_material = _static_dmg_ember_pm
		_dmg_embers.draw_pass_1 = _static_dmg_ember_quad
		add_child(_dmg_embers)


func set_in_vision(in_vis: bool) -> void:
	if _in_vision == in_vis:
		return
	_in_vision = in_vis
	if not _in_vision:
		# Strict fog-of-war rule: if area is black/shrouded, zero smoke or embers may appear
		if _dmg_smoke != null and is_instance_valid(_dmg_smoke):
			_dmg_smoke.emitting = false
			_dmg_smoke.visible = false
		if _dmg_embers != null and is_instance_valid(_dmg_embers):
			_dmg_embers.emitting = false
			_dmg_embers.visible = false
		for i in range(_coil_smoke_nodes.size()):
			var cs: GPUParticles3D = _coil_smoke_nodes[i]
			if cs != null and is_instance_valid(cs):
				cs.emitting = false
				cs.visible = false
	else:
		_last_dmg_tier = -1
		_update_damage_smoke(_in_flight)
		for i in range(_coil_smoke_nodes.size()):
			var cs: GPUParticles3D = _coil_smoke_nodes[i]
			var is_ko: bool = (i < _coil_knocked_out.size() and _coil_knocked_out[i])
			if cs != null and is_instance_valid(cs):
				cs.visible = is_ko
				cs.emitting = is_ko


func _update_damage_smoke(is_proj: bool) -> void:
	var eligible: bool = _in_vision and (not is_proj) and unit_role != "projectile" \
		and _c_max_hp > 1 and _c_unit_type != 11 and _c_unit_type != 6
	var tier: int = 0
	if eligible and _c_hp < _c_max_hp and _c_hp > 0:
		var dmg_frac: float = clampf(1.0 - float(_c_hp) / float(_c_max_hp), 0.0, 1.0)
		if dmg_frac >= 0.65 or (_c_hp == 1 and _c_max_hp >= 3):
			tier = 3 # Critical / Heavy damage: dense charcoal-black smoke + glowing embers
		elif dmg_frac >= 0.34:
			tier = 2 # Moderate damage: darker billowing smoke + occasional sparks
		else:
			tier = 1 # Light damage: thin wispy pale-grey smoke

	if tier == _last_dmg_tier:
		return
	_last_dmg_tier = tier

	if tier == 0:
		if _dmg_smoke != null and is_instance_valid(_dmg_smoke):
			_dmg_smoke.emitting = false
			_dmg_smoke.visible = false
		if _dmg_embers != null and is_instance_valid(_dmg_embers):
			_dmg_embers.emitting = false
			_dmg_embers.visible = false
		return

	_ensure_damage_smoke_nodes()
	_dmg_smoke.position.y = _smoke_origin_height()
	_dmg_embers.position.y = _smoke_origin_height() * 0.80
	_dmg_smoke.process_material = _get_damage_smoke_pm_for_tier(tier)

	if tier == 1:
		_dmg_smoke.amount_ratio = 0.28
		_dmg_smoke.lifetime = 1.9
	elif tier == 2:
		_dmg_smoke.amount_ratio = 0.62
		_dmg_smoke.lifetime = 2.35
	else:
		_dmg_smoke.amount_ratio = 1.0
		_dmg_smoke.lifetime = 2.75

	_dmg_smoke.visible = true
	_dmg_smoke.emitting = true

	if tier == 3:
		_dmg_embers.amount_ratio = 1.0
		_dmg_embers.visible = true
		_dmg_embers.emitting = true
	elif tier == 2:
		_dmg_embers.amount_ratio = 0.22
		_dmg_embers.visible = true
		_dmg_embers.emitting = true
	else:
		_dmg_embers.emitting = false
		_dmg_embers.visible = false


# ==============================================================================
# ANTI-CLIPPING FOUNDATION SKIRT & 3-STAGE "FABRICATE & ANCHOR" DRILL ANIMATION
# ==============================================================================
static func _get_foundation_skirt_material() -> StandardMaterial3D:
	if _skirt_mat_cache != null:
		return _skirt_mat_cache
	_skirt_mat_cache = StandardMaterial3D.new()
	_skirt_mat_cache.albedo_color = Color(0.14, 0.16, 0.19, 1.0)
	_skirt_mat_cache.metallic = 0.72
	_skirt_mat_cache.roughness = 0.44
	return _skirt_mat_cache


func configure_foundation_anchor(footprint_r: float, skirt_depth: float, play_drill_anim: bool = false) -> void:
	_ensure_initialized()
	if _in_flight or unit_role == "projectile":
		return
	var r: float = clampf(footprint_r, 0.65, 2.8)
	var d: float = clampf(skirt_depth, 0.35, 3.2)
	_drill_radius = r

	if _foundation_skirt == null or absf(r - _foundation_r_cached) > 0.05 or absf(d - _foundation_depth_cached) > 0.08:
		_foundation_r_cached = r
		_foundation_depth_cached = d
		if _static_foundation_cyl == null:
			_static_foundation_cyl = CylinderMesh.new()
			_static_foundation_cyl.radial_segments = 8
			_static_foundation_cyl.rings = 1
			_static_foundation_cyl.top_radius = 0.90
			_static_foundation_cyl.bottom_radius = 1.06
			_static_foundation_cyl.height = 1.0
		if _foundation_skirt == null:
			_foundation_skirt = MeshInstance3D.new()
			_foundation_skirt.name = "FoundationSkirt"
			_foundation_skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_foundation_skirt.mesh = _static_foundation_cyl
			_foundation_skirt.material_override = _get_foundation_skirt_material()
			add_child(_foundation_skirt)
		_foundation_skirt.scale = Vector3(r, d, r)
		_foundation_skirt.position = Vector3(0.0, -d * 0.5 + 0.04, 0.0)

	if play_drill_anim and not _drill_played:
		_drill_played = true
		_start_anchor_drill_anim()
	elif not _drill_active:
		_foundation_skirt.scale = Vector3(r, d, r)
		_foundation_skirt.position = Vector3(0.0, -d * 0.5 + 0.04, 0.0)


static func _get_drill_dust_pm(radius: float) -> ParticleProcessMaterial:
	var bucket: int = int(round(radius * 20.0))
	var cached: ParticleProcessMaterial = _static_drill_dust_pms.get(bucket) as ParticleProcessMaterial
	if cached != null:
		return cached
	var r: float = float(bucket) * 0.05
	var dpm := ParticleProcessMaterial.new()
	dpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	dpm.emission_ring_axis = Vector3.UP
	dpm.emission_ring_height = 0.08
	dpm.emission_ring_radius = r * 0.92
	dpm.emission_ring_inner_radius = r * 0.65
	dpm.direction = Vector3(0.0, 1.0, 0.0)
	dpm.spread = 58.0
	dpm.gravity = Vector3(0.0, -3.2, 0.0)
	dpm.initial_velocity_min = 1.4
	dpm.initial_velocity_max = 2.8
	dpm.scale_min = 0.35
	dpm.scale_max = 0.82
	var dgrad := Gradient.new()
	dgrad.set_color(0, Color(0.68, 0.66, 0.62, 0.78))
	dgrad.set_color(1, Color(0.36, 0.35, 0.34, 0.0))
	var dgtex := GradientTexture1D.new()
	dgtex.gradient = dgrad
	dpm.color_ramp = dgtex
	_static_drill_dust_pms[bucket] = dpm
	return dpm


func _free_drill_root() -> void:
	_drill_active = false
	_drill_cleanup_pending = false
	_drill_orbs.clear()
	_drill_orb_mat = null
	_drill_dust = null
	if _drill_root != null and is_instance_valid(_drill_root):
		_drill_root.queue_free()
	_drill_root = null


func _start_anchor_drill_anim() -> void:
	_drill_active = true
	_drill_cleanup_pending = false
	_drill_t = 0.0
	_drill_dust_fired = false
	needs_anim_tick = true

	if _foundation_skirt != null:
		_foundation_skirt.scale = Vector3(_foundation_r_cached, _foundation_depth_cached * 0.05, _foundation_r_cached)
		_foundation_skirt.position = Vector3(0.0, -_foundation_depth_cached * 0.025 + 0.04, 0.0)

	if _drill_root == null:
		_drill_root = Node3D.new()
		_drill_root.name = "AnchorDrillFX"
		add_child(_drill_root)

		_drill_orb_mat = StandardMaterial3D.new()
		_drill_orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_drill_orb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_drill_orb_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_drill_orb_mat.albedo_color = _emissive_color.lightened(0.35)

		if _static_drill_orb_mesh == null:
			_static_drill_orb_mesh = SphereMesh.new()
			_static_drill_orb_mesh.radius = 0.20
			_static_drill_orb_mesh.height = 0.40
			_static_drill_orb_mesh.radial_segments = 10
			_static_drill_orb_mesh.rings = 6
		_drill_orbs.clear()
		for k in range(2):
			var orb := MeshInstance3D.new()
			orb.mesh = _static_drill_orb_mesh
			orb.material_override = _drill_orb_mat
			orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_drill_root.add_child(orb)
			_drill_orbs.append(orb)

		if _static_drill_dust_quad == null:
			_static_drill_dust_quad = QuadMesh.new()
			_static_drill_dust_quad.size = Vector2(0.55, 0.55)
			var dsm := StandardMaterial3D.new()
			dsm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			dsm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dsm.vertex_color_use_as_albedo = true
			dsm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			dsm.albedo_texture = _get_damage_smoke_texture()
			dsm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			_static_drill_dust_quad.material = dsm

		_drill_dust = GPUParticles3D.new()
		_drill_dust.name = "DrillDust"
		_drill_dust.position = Vector3(0.0, 0.08, 0.0)
		_drill_dust.amount = 18
		_drill_dust.lifetime = 0.55
		_drill_dust.one_shot = true
		_drill_dust.explosiveness = 0.85
		_drill_dust.emitting = false
		_drill_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_drill_dust.process_material = _get_drill_dust_pm(_drill_radius)
		_drill_dust.draw_pass_1 = _static_drill_dust_quad
		_drill_root.add_child(_drill_dust)

	_drill_root.visible = true
	if _drill_orb_mat != null:
		_drill_orb_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.95).lightened(0.28)


func _tick_anchor_drill_anim(dt: float) -> void:
	_drill_t += dt
	const TOTAL_DUR: float = 0.85
	const DUST_DONE_DUR: float = 1.45

	if _drill_cleanup_pending:
		if _drill_dust == null or not is_instance_valid(_drill_dust) or not _drill_dust.emitting or _drill_t >= DUST_DONE_DUR:
			_free_drill_root()
		return

	# Stage 1 (0.00-0.25s): Two opposing orbs orbit & accelerate around footprint
	# Stage 2 (0.25-0.55s): Orbs tighten radius & spiral downward into terrain, kicking up dust ring
	# Stage 3 (0.50-0.85s): Foundation skirt scales smoothly downward to anchor into slope, orbs fade out
	var orbit_ang: float = _drill_t * (9.5 + _drill_t * 18.0)
	var orb_r: float = _drill_radius * 1.15
	var orb_y: float = 0.62
	var orb_alpha: float = 0.96

	if _drill_t < 0.25:
		var u1: float = _drill_t / 0.25
		orb_r = lerpf(_drill_radius * 1.25, _drill_radius * 1.05, u1)
		orb_y = lerpf(0.75, 0.45, u1)
	elif _drill_t < 0.55:
		var u2: float = (_drill_t - 0.25) / 0.30
		orb_r = lerpf(_drill_radius * 1.05, _drill_radius * 0.42, u2 * u2)
		orb_y = lerpf(0.45, -0.32, u2)
		if not _drill_dust_fired and _drill_t >= 0.30:
			_drill_dust_fired = true
			if _drill_dust != null and is_instance_valid(_drill_dust) and _in_vision:
				_drill_dust.restart()
				_drill_dust.emitting = true
	else:
		var u3: float = clampf((_drill_t - 0.55) / 0.30, 0.0, 1.0)
		orb_r = lerpf(_drill_radius * 0.42, _drill_radius * 0.25, u3)
		orb_y = lerpf(-0.32, -0.50, u3)
		orb_alpha = 1.0 - u3

	for k in range(_drill_orbs.size()):
		var orb: MeshInstance3D = _drill_orbs[k]
		if orb != null and is_instance_valid(orb):
			var a: float = orbit_ang + float(k) * PI
			orb.position = Vector3(cos(a) * orb_r, orb_y, sin(a) * orb_r)
			orb.visible = orb_alpha > 0.02
	if _drill_orb_mat != null:
		var c: Color = _emissive_color.lightened(0.28)
		_drill_orb_mat.albedo_color = Color(c.r, c.g, c.b, orb_alpha)

	if _foundation_skirt != null and _drill_t >= 0.50:
		var u_sk: float = clampf((_drill_t - 0.50) / 0.35, 0.0, 1.0)
		var ease_sk: float = 1.0 - pow(1.0 - u_sk, 3.0)
		var sy: float = lerpf(0.05, 1.0, ease_sk)
		_foundation_skirt.scale = Vector3(_foundation_r_cached, _foundation_depth_cached * sy, _foundation_r_cached)
		_foundation_skirt.position = Vector3(0.0, -_foundation_depth_cached * 0.5 * sy + 0.04, 0.0)

	if _drill_t >= TOTAL_DUR:
		_drill_active = false
		if _foundation_skirt != null:
			_foundation_skirt.scale = Vector3(_foundation_r_cached, _foundation_depth_cached, _foundation_r_cached)
			_foundation_skirt.position = Vector3(0.0, -_foundation_depth_cached * 0.5 + 0.04, 0.0)
		for orb in _drill_orbs:
			if orb != null and is_instance_valid(orb):
				orb.visible = false
		if _drill_dust != null and is_instance_valid(_drill_dust) and _drill_dust.emitting and _drill_t < DUST_DONE_DUR:
			_drill_cleanup_pending = true
		else:
			_free_drill_root()
