extends Node3D
class_name UnitVisual

## Attached to every editable unit scene root under res://scenes/units/*.tscn.
## Handles per-instance team color tinting (livery + emissive optics + real Godot lights)
## and per-frame dynamic state (Tower searchlight rotation, Pylon electric flicker,
## Shield dome visibility, HP/EMP/Virus/disabled visual feedback).

@export var unit_role: String = "generic" # core, hub, tower, pylon, shield, collector, capacitor, drone_bay, offense, mortar, antiair, bridge, projectile
@export var searchlight_speed: float = 1.15
@export var flicker_speed: float = 19.0
@export var armor_style: String = "" # optional override: ironworks, biosphere, aetherium, rustbelt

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
var _shield_mat: StandardMaterial3D = null

var _mesh_instance: MeshInstance3D = null
var _searchlight_pivot: Node3D = null
var _shield_dome: MeshInstance3D = null
var _anim_spinner: Node3D = null
var _anim_turret: Node3D = null
var _anim_piston: Node3D = null
var _piston_base_y: float = 0.0
var _turret_base_yaw: float = 0.0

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

var _time: float = 0.0
var _phase_seed: float = 0.0
var _initialized: bool = false
var _driven_by_update_visual: bool = false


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
	if _anim_piston != null:
		_piston_base_y = _anim_piston.position.y
	if _anim_turret != null:
		_turret_base_yaw = _anim_turret.rotation.y

	_lights.clear()
	_base_light_energies.clear()
	if unit_role == "core" or unit_role == "hub":
		var is_core: bool = (unit_role == "core")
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

	_resolved_style = _detect_armor_style()
	_prepare_instance_materials()
	_apply_pbr_style_textures(_resolved_style)
	_build_role_fx()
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
			if l is SpotLight3D and (unit_role == "core" or unit_role == "hub"):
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
				if omni.name != "HubCoreLight" and omni.name != "HubGroundBounce" and omni.name != "TowerCoreLight":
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
		_collect_lights(child)


func _prepare_instance_materials() -> void:
	_prepare_materials_recursive(self)

	if _shield_dome != null:
		var sm := _shield_dome.get_active_material(0)
		if sm is StandardMaterial3D:
			_shield_mat = sm.duplicate() as StandardMaterial3D
			_shield_dome.set_surface_override_material(0, _shield_mat)
		elif sm is ShaderMaterial:
			var shm := sm.duplicate() as ShaderMaterial
			_shield_dome.set_surface_override_material(0, shm)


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
	if unit_role == "core" and _fx_core_ring == null:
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
	elif unit_role == "tower" and _fx_radar_cone == null:
		var cone_parent: Node3D = _anim_spinner if _anim_spinner != null else _searchlight_pivot
		if cone_parent != null:
			var rcm := CylinderMesh.new()
			rcm.top_radius = 0.68
			rcm.bottom_radius = 0.04
			rcm.height = 2.4
			rcm.radial_segments = 12
			rcm.rings = 1
			rcm.cap_top = false
			rcm.cap_bottom = false
			_fx_radar_cone_mat = _make_additive_fx_mat(_emissive_color, 0.075)
			_fx_radar_cone = MeshInstance3D.new()
			_fx_radar_cone.name = "RoleFx_RadarScanCone"
			_fx_radar_cone.mesh = rcm
			_fx_radar_cone.material_override = _fx_radar_cone_mat
			_fx_radar_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Narrow 0.04 tip starts at radar dish (0,0,0.05) and fans forward (+Z) & downward (-Y)
			_fx_radar_cone.position = Vector3(0.0, -0.41, 1.18)
			_fx_radar_cone.rotation_degrees = Vector3(110.0, 0.0, 0.0)
			cone_parent.add_child(_fx_radar_cone)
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
	if unit_role == "core":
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
		else:
			var ov := _shield_dome.get_surface_override_material(0)
			if ov is ShaderMaterial:
				(ov as ShaderMaterial).set_shader_parameter("team_color", _emissive_color)

	if _fx_core_ring_mat != null:
		_fx_core_ring_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.42)
	if _fx_siphon_mat != null:
		var sc := _emissive_color.lerp(Color(0.70, 0.34, 1.0, 1.0), 0.58)
		_fx_siphon_mat.albedo_color = Color(sc.r, sc.g, sc.b, 0.36)
	if _fx_radar_cone_mat != null:
		_fx_radar_cone_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.075)
	if _fx_shield_halo_mat != null:
		_fx_shield_halo_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.45)


func _base_emissive_energy() -> float:
	if unit_role == "core":
		return 1.42
	if unit_role == "hub":
		return 1.35
	if unit_role == "pylon" or unit_role == "collector" or unit_role == "capacitor" or unit_role == "shield" or unit_role == "drone_bay":
		return 1.38
	return 1.25


## Updates per-frame dynamic unit visuals from simulation entity dictionary.
func update_visual(entity: Dictionary, dt: float) -> void:
	_ensure_initialized()
	_driven_by_update_visual = true
	_time += dt

	var emp_turns: int = int(entity.get("emp_turns", entity.get("empTurns", 0)))
	var virus_turns: int = int(entity.get("virus_turns", entity.get("virusTurns", 0)))
	var cooldown: int = int(entity.get("cooldown", entity.get("intercept_cooldown", 0)))
	var is_emped: bool = bool(entity.get("emped", false)) or emp_turns > 0
	var is_virus: bool = bool(entity.get("infected", false)) or bool(entity.get("virus", false)) or virus_turns > 0
	var is_disabled: bool = bool(entity.get("disabled", false)) or is_emped or is_virus
	var is_powered: bool = bool(entity.get("powered", entity.get("is_powered", true)))
	var hp: float = float(entity.get("hp", 1.0))
	var max_hp: float = maxf(1.0, float(entity.get("max_hp", entity.get("maxHp", hp))))
	var hp_ratio: float = clampf(hp / max_hp, 0.0, 1.0)
	var hit_flash: float = clampf(float(entity.get("hit_flash", entity.get("hitFlash", 0.0))), 0.0, 1.0)

	var active: bool = is_powered and not is_disabled

	# 1. Tower rotating top searchlight, articulated functional parts & spinning projectiles
	if _searchlight_pivot != null and active:
		_searchlight_pivot.rotate_y(searchlight_speed * dt)
	_animate_functional_parts(dt, active)
	if unit_role == "projectile" and _mesh_instance != null:
		var proj_ut: int = int(entity.get("type", 0))
		if proj_ut == 1: # Bomb & Cluster mini-bomb orbs tumble/spin cleanly in flight
			_mesh_instance.rotate_y(11.0 * dt)
			_mesh_instance.rotate_x(6.8 * dt)
		elif proj_ut == 7: # Cluster triangular capsule spins around its axis before splitting
			_mesh_instance.rotate_y(9.0 * dt)

	# 2. Shield dome visibility, radius scaling & hit-fry ripple flash
	if _shield_dome != null:
		var shield_on: bool = active and bool(entity.get("shield_active", true))
		_shield_dome.visible = shield_on
		if shield_on:
			var rad: float = float(entity.get("effect_radius", entity.get("effectRadius", 10.5)))
			if rad > 0.5:
				var pulse_sc: float = 1.0 + hit_flash * 0.075 * sin(_time * 42.0)
				_shield_dome.scale = Vector3(rad * pulse_sc, rad * 0.72 * pulse_sc, rad * pulse_sc)
			var ov := _shield_dome.get_surface_override_material(0)
			if ov is ShaderMaterial:
				(ov as ShaderMaterial).set_shader_parameter("u_hit_flash", hit_flash)

	# 3. Light energy modulation (EMP/disabled dimming, Pylon electric flicker, Virus pulse)
	var energy_mult: float = 1.0
	if not is_powered:
		energy_mult = 0.08
	elif is_emped:
		# Sputtering short-circuit arcs while EMPed
		var spark := 0.10 + 0.14 * maxf(0.0, sin(_time * 27.0 + _phase_seed) * cos(_time * 13.0))
		energy_mult = spark
	elif is_virus:
		energy_mult = 0.35 + 0.25 * sin(_time * 6.5 + _phase_seed)
	elif unit_role == "antiair" and cooldown > 0:
		energy_mult = 0.35
	elif unit_role == "pylon":
		# Crisp high-voltage Tesla coil flicker
		var f1 := sin(_time * flicker_speed + _phase_seed)
		var f2 := sin(_time * (flicker_speed * 2.37) + _phase_seed * 1.7)
		var f3 := cos(_time * (flicker_speed * 0.61) - _phase_seed)
		energy_mult = 0.78 + 0.34 * clampf(0.5 + 0.35 * f1 + 0.25 * f2 + 0.15 * f3, 0.0, 1.4)
	elif unit_role == "collector" or unit_role == "capacitor" or unit_role == "drone_bay":
		# Gentle breathing core glow
		energy_mult = 0.90 + 0.14 * sin(_time * 2.6 + _phase_seed)
	var surge: float = 0.0
	if active and (unit_role == "core" or unit_role == "hub"):
		# Calm saturated idle glow with punchy reactor pulse surge
		var breathe := 0.5 + 0.5 * sin(_time * 2.4 + _phase_seed)
		surge = pow(maxf(0.0, sin(_time * 2.025 + _phase_seed) * cos(_time * 0.675 + _phase_seed * 0.7)), 3.0)
		energy_mult = 0.88 + 0.08 * breathe + 0.34 * surge

	var light_tint := _light_color
	var bounce_tint := _light_color.lerp(_emissive_color, 0.12 + 0.18 * surge)
	if is_virus:
		light_tint = Color(0.58, 0.98, 0.22, 1.0)
		bounce_tint = light_tint
	elif is_emped:
		light_tint = Color(0.32, 0.62, 0.98, 1.0)
		bounce_tint = light_tint

	for i in range(_lights.size()):
		var l := _lights[i]
		l.light_energy = _base_light_energies[i] * energy_mult
		if l.name == "HubGroundBounce":
			l.light_color = bounce_tint
		else:
			l.light_color = light_tint

	# 4. Emissive material, incision conduits & livery damage / hit-flash feedback
	if _emissive_mat != null:
		if is_virus:
			_emissive_mat.albedo_color = Color(0.58, 1.0, 0.24, 1.0)
			_emissive_mat.emission = Color(0.58, 1.0, 0.24, 1.0)
			_emissive_mat.emission_energy_multiplier = 1.6 * energy_mult
		elif is_emped:
			_emissive_mat.albedo_color = Color(0.26, 0.38, 0.52, 1.0)
			_emissive_mat.emission = Color(0.34, 0.68, 1.0, 1.0)
			_emissive_mat.emission_energy_multiplier = 0.75 * energy_mult
		else:
			var glow_col := _emissive_color.lerp(_core_hot_color, 0.04 + 0.46 * surge)
			var base_e: float = _base_emissive_energy() + (2.25 * surge if (unit_role == "core" or unit_role == "hub") else 0.0)
			_emissive_mat.albedo_color = _emissive_color
			_emissive_mat.emission = glow_col
			_emissive_mat.emission_energy_multiplier = base_e * energy_mult

	if _incision_mat != null:
		if is_virus:
			_incision_mat.emission = Color(0.58, 1.0, 0.24, 1.0)
			_incision_mat.emission_energy_multiplier = 1.4 * energy_mult
		elif is_emped:
			_incision_mat.emission = Color(0.34, 0.68, 1.0, 1.0)
			_incision_mat.emission_energy_multiplier = 0.65 * energy_mult
		else:
			var seam_col := _emissive_color.lerp(_core_hot_color, 0.06 + 0.38 * surge)
			_incision_mat.albedo_color = seam_col
			_incision_mat.emission = seam_col
			_incision_mat.emission_energy_multiplier = (1.35 + 1.55 * surge) * energy_mult

	if _livery_mat != null:
		var base_col := _deep_color
		if hp_ratio < 0.5:
			# Subtle darkened scorched tint when below half armor
			base_col = base_col.lerp(Color(0.18, 0.14, 0.12, 1.0), (0.5 - hp_ratio) * 0.7)
		if hit_flash > 0.01:
			base_col = base_col.lerp(Color(1.0, 0.92, 0.78, 1.0), hit_flash * 0.85)
		_livery_mat.albedo_color = base_col


func _is_geothermal_collector() -> bool:
	if name.to_lower().find("geothermal") != -1:
		return true
	if _mesh_instance != null and _mesh_instance.mesh != null and _mesh_instance.mesh.resource_path.to_lower().find("geothermal") != -1:
		return true
	var gs := get_node_or_null("/root/GameSession")
	return gs != null and bool(gs.get("geothermal_vents"))


func _animate_functional_parts(dt: float, active: bool) -> void:
	if _anim_spinner != null and active:
		if unit_role == "core":
			if _resolved_style == "aetherium":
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
			_anim_spinner.rotate_y(1.65 * dt)
		elif unit_role == "collector":
			_anim_spinner.rotate_y(2.85 * dt)
		elif unit_role == "tower":
			_anim_spinner.rotate_y(1.25 * dt)
		elif unit_role == "shield":
			_anim_spinner.rotate_y(1.85 * dt)
		elif unit_role == "repair":
			_anim_spinner.rotate_y(2.45 * dt)
		elif unit_role == "pylon":
			_anim_spinner.rotate_y(3.20 * dt)
		else:
			_anim_spinner.rotate_y(1.50 * dt)

	if _anim_turret != null and active:
		if unit_role == "antiair":
			# Active sky-tracking sweep with crisp brief target-lock pauses
			var s_aa: float = sin(_time * 1.15 + _phase_seed)
			var shaped: float = clampf(s_aa * 1.35, -1.0, 1.0)
			var micro: float = sin(_time * 4.8 + _phase_seed * 2.1) * 0.06
			_anim_turret.rotation.y = _turret_base_yaw + shaped * 0.95 + micro
		else:
			# Deliberate heavy tactical turret sweep (Offense / Mortar)
			var s_t: float = sin(_time * 0.58 + _phase_seed)
			_anim_turret.rotation.y = _turret_base_yaw + s_t * 0.68

	if _anim_piston != null and active:
		if unit_role == "thumper":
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
		_fx_shield_halo.visible = active
		if active:
			_fx_shield_halo.rotate_y(-2.1 * dt)
			_fx_shield_halo.rotation.x = sin(_time * 2.2 + _phase_seed) * 0.22
			_fx_shield_halo.rotation.z = cos(_time * 1.9 + _phase_seed) * 0.22

	if _fx_pylon_arcs != null and _fx_pylon_im != null:
		_fx_pylon_arcs.visible = active
		_fx_pylon_im.clear_surfaces()
		if active:
			_fx_pylon_im.surface_begin(Mesh.PRIMITIVE_LINES)
			var col_a := _emissive_color.lerp(Color(0.82, 0.96, 1.0, 1.0), 0.55)
			col_a.a = 0.92
			for k in range(3):
				var a0: float = _time * 3.2 + float(k) * (TAU / 3.0) + _phase_seed
				var a1: float = a0 + TAU / 3.0
				var p0 := Vector3(cos(a0) * 0.42, 1.56, sin(a0) * 0.42)
				var p1 := Vector3(cos(a1) * 0.42, 1.56, sin(a1) * 0.42)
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
