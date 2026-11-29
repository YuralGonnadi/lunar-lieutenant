extends Node3D
class_name UnitVisual

## Attached to every editable unit scene root under res://scenes/units/*.tscn.
## Handles per-instance team color tinting (livery + emissive optics + real Godot lights)
## and per-frame dynamic state (Tower searchlight rotation, Pylon electric flicker,
## Shield dome visibility, HP/EMP/Virus/disabled visual feedback).

@export var unit_role: String = "generic" # core, hub, tower, pylon, shield, collector, capacitor, drone_bay, offense, mortar, antiair, bridge, projectile
@export var searchlight_speed: float = 1.15
@export var flicker_speed: float = 19.0

var _team_color: Color = Color(0.18, 0.72, 0.48, 1.0)
var _deep_color: Color = Color(0.04, 0.26, 0.12, 1.0)
var _emissive_color: Color = Color(0.14, 0.68, 0.30, 1.0)
var _livery_mat: StandardMaterial3D = null
var _ceramic_mat: StandardMaterial3D = null
var _titanium_mat: StandardMaterial3D = null
var _emissive_mat: StandardMaterial3D = null
var _incision_mat: StandardMaterial3D = null
var _shield_mat: StandardMaterial3D = null

var _mesh_instance: MeshInstance3D = null
var _searchlight_pivot: Node3D = null
var _shield_dome: MeshInstance3D = null
var _lights: Array[Light3D] = []
var _base_light_energies: Array[float] = []

var _time: float = 0.0
var _phase_seed: float = 0.0
var _initialized: bool = false


func _ready() -> void:
	_ensure_initialized()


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

	_lights.clear()
	_base_light_energies.clear()
	if (unit_role == "core" or unit_role == "hub") and get_node_or_null("HubFillLight") == null:
		var fill := OmniLight3D.new()
		fill.name = "HubFillLight"
		fill.position = Vector3(0.0, 1.85, 0.0)
		fill.omni_range = 4.2
		fill.omni_attenuation = 1.65
		fill.light_energy = 2.125
		fill.shadow_enabled = false
		add_child(fill)
	_collect_lights(self)

	_prepare_instance_materials()
	apply_team_color(_team_color)


func _collect_lights(node: Node) -> void:
	for child in node.get_children():
		if child is Light3D:
			var l := child as Light3D
			# Performance optimization: fade distant lights cleanly & avoid 20-40 spotlight shadow passes per frame
			l.distance_fade_enabled = true
			l.distance_fade_begin = 46.0
			l.distance_fade_length = 18.0
			l.distance_fade_shadow = 24.0
			if l is SpotLight3D and (unit_role == "core" or unit_role == "hub"):
				# Hidden tactical bases do not broadcast flashy ground floodlight beams
				l.visible = false
				l.light_energy = 0.0
				l.shadow_enabled = false
				_collect_lights(child)
				continue
			_lights.append(l)
			_base_light_energies.append(l.light_energy)
		_collect_lights(child)


func _prepare_instance_materials() -> void:
	if _mesh_instance == null or _mesh_instance.mesh == null:
		return
	var m := _mesh_instance.mesh
	var surf_count := m.get_surface_count()
	for i in range(surf_count):
		var sname := ""
		if m is ArrayMesh:
			sname = (m as ArrayMesh).surface_get_name(i)
		var base_mat := _mesh_instance.get_active_material(i)
		if sname == "mat_0_livery" or (base_mat != null and base_mat.resource_name == "mat_0_livery"):
			if _livery_mat == null:
				_livery_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
				_livery_mat.metallic = 0.48
				_livery_mat.roughness = 0.26
			_mesh_instance.set_surface_override_material(i, _livery_mat)
		elif sname == "mat_5_ceramic" or (base_mat != null and base_mat.resource_name == "mat_5_ceramic"):
			if _ceramic_mat == null:
				_ceramic_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
			_mesh_instance.set_surface_override_material(i, _ceramic_mat)
		elif sname == "mat_2_titanium" or (base_mat != null and base_mat.resource_name == "mat_2_titanium"):
			if _titanium_mat == null:
				_titanium_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
			_mesh_instance.set_surface_override_material(i, _titanium_mat)
		elif sname == "mat_3_emissive" or (base_mat != null and base_mat.resource_name == "mat_3_emissive"):
			if _emissive_mat == null:
				_emissive_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
				_emissive_mat.emission_enabled = true
				_emissive_mat.metallic = 0.15
				_emissive_mat.roughness = 0.08
			_mesh_instance.set_surface_override_material(i, _emissive_mat)
		elif sname == "mat_incision_glow" or (base_mat != null and base_mat.resource_name == "mat_incision_glow"):
			if _incision_mat == null:
				_incision_mat = (base_mat.duplicate() as StandardMaterial3D) if (base_mat is StandardMaterial3D) else StandardMaterial3D.new()
				_incision_mat.emission_enabled = true
				_incision_mat.metallic = 0.10
				_incision_mat.roughness = 0.28
			_mesh_instance.set_surface_override_material(i, _incision_mat)

	if _shield_dome != null:
		var sm := _shield_dome.get_active_material(0)
		if sm is StandardMaterial3D:
			_shield_mat = sm.duplicate() as StandardMaterial3D
			_shield_dome.set_surface_override_material(0, _shield_mat)
		elif sm is ShaderMaterial:
			var shm := sm.duplicate() as ShaderMaterial
			_shield_dome.set_surface_override_material(0, shm)


## Tints team livery armor, emissive optics/coils, real Godot SpotLight3D/OmniLight3D nodes,
## and ShieldDome (if present).
func apply_team_color(color: Color) -> void:
	_ensure_initialized()
	_team_color = color
	# Derive a deep, highly saturated team color (forest green at rest) + lighter surge color in HSV
	var sat_deep: float = clampf(maxf(color.s, 0.84) * 1.25, 0.0, 1.0)
	var val_deep: float = clampf(color.v * 0.62, 0.22, 0.55)
	_deep_color = Color.from_hsv(color.h, sat_deep, val_deep, 1.0)
	var sat_pulse: float = clampf(maxf(color.s, 0.74) * 1.10, 0.0, 1.0)
	var val_pulse: float = clampf(color.v * 0.94, 0.42, 0.92)
	_emissive_color = Color.from_hsv(color.h, sat_pulse, val_pulse, 1.0)

	if _livery_mat != null:
		_livery_mat.albedo_color = _deep_color.darkened(0.20)
		_livery_mat.metallic = 0.52
		_livery_mat.roughness = 0.24
	if _ceramic_mat != null:
		# Replace white ceramic hull with rich team color so units are predominantly team-colored
		_ceramic_mat.albedo_color = _deep_color.lerp(color, 0.35)
		_ceramic_mat.metallic = 0.28
		_ceramic_mat.roughness = 0.36
	if _titanium_mat != null:
		_titanium_mat.albedo_color = _deep_color.lerp(Color(0.20, 0.24, 0.30, 1.0), 0.45)
		_titanium_mat.metallic = 0.78
		_titanium_mat.roughness = 0.28
	if _emissive_mat != null:
		_emissive_mat.albedo_color = _deep_color
		_emissive_mat.emission = _deep_color
		_emissive_mat.emission_energy_multiplier = 5.125
	if _incision_mat != null:
		var seam_col := _deep_color.lerp(_emissive_color, 0.35)
		_incision_mat.albedo_color = seam_col
		_incision_mat.emission = seam_col
		_incision_mat.emission_energy_multiplier = 4.2

	var light_tint := _deep_color.lerp(_emissive_color, 0.35)
	for l in _lights:
		if l.name == "HubFillLight":
			l.light_color = _deep_color.lerp(Color(0.55, 0.62, 0.70, 1.0), 0.45)
		else:
			l.light_color = light_tint

	if _shield_dome != null:
		if _shield_mat != null:
			_shield_mat.albedo_color = Color(_emissive_color.r, _emissive_color.g, _emissive_color.b, 0.16)
			_shield_mat.emission = _emissive_color
		else:
			var ov := _shield_dome.get_surface_override_material(0)
			if ov is ShaderMaterial:
				(ov as ShaderMaterial).set_shader_parameter("team_color", _emissive_color)


## Updates per-frame dynamic unit visuals from simulation entity dictionary.
func update_visual(entity: Dictionary, dt: float) -> void:
	_ensure_initialized()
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

	# 1. Tower rotating top searchlight & spinning projectile orbs/capsules
	if _searchlight_pivot != null and active:
		_searchlight_pivot.rotate_y(searchlight_speed * dt)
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
	elif unit_role == "core" or unit_role == "hub":
		# Resting forest-green glow with 1.5x faster occasional energy surge
		var surge := pow(maxf(0.0, sin(_time * 2.025 + _phase_seed) * cos(_time * 0.675 + _phase_seed * 0.7)), 4.0)
		energy_mult = 0.95 + 0.45 * surge

	var light_tint := _deep_color.lerp(_emissive_color, 0.35)
	if is_virus:
		light_tint = Color(0.58, 0.95, 0.22, 1.0)
	elif is_emped:
		light_tint = Color(0.32, 0.58, 0.92, 1.0)

	for i in range(_lights.size()):
		var l := _lights[i]
		l.light_energy = _base_light_energies[i] * energy_mult
		if l.name == "HubFillLight" and not is_virus and not is_emped:
			l.light_color = _deep_color.lerp(Color(0.55, 0.62, 0.70, 1.0), 0.45)
		else:
			l.light_color = light_tint

	# 4. Emissive material & livery damage / hit-flash feedback
	if _emissive_mat != null:
		if is_virus:
			_emissive_mat.albedo_color = Color(0.55, 0.98, 0.22, 1.0)
			_emissive_mat.emission = Color(0.55, 0.98, 0.22, 1.0)
			_emissive_mat.emission_energy_multiplier = 1.25 * energy_mult
		elif is_emped:
			_emissive_mat.albedo_color = Color(0.22, 0.28, 0.36, 1.0)
			_emissive_mat.emission = Color(0.32, 0.62, 1.0, 1.0)
			_emissive_mat.emission_energy_multiplier = 0.45 * energy_mult
		else:
			var surge := pow(maxf(0.0, sin(_time * 2.025 + _phase_seed) * cos(_time * 0.675 + _phase_seed * 0.7)), 4.0) if (unit_role == "core" or unit_role == "hub") else 0.0
			var glow_col := _deep_color.lerp(_emissive_color, surge) if (unit_role == "core" or unit_role == "hub") else _emissive_color
			var base_e: float = (5.125 + 3.0 * surge) if (unit_role == "core" or unit_role == "hub") else 4.625
			_emissive_mat.albedo_color = glow_col
			_emissive_mat.emission = glow_col
			_emissive_mat.emission_energy_multiplier = base_e * energy_mult

	if _livery_mat != null:
		var base_col := _deep_color.darkened(0.35)
		if hp_ratio < 0.5:
			# Subtle darkened scorched tint when below half armor
			base_col = base_col.lerp(Color(0.18, 0.14, 0.12, 1.0), (0.5 - hp_ratio) * 0.7)
		if hit_flash > 0.01:
			base_col = base_col.lerp(Color(1.0, 0.92, 0.78, 1.0), hit_flash * 0.85)
		_livery_mat.albedo_color = base_col
