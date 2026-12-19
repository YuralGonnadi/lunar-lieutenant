extends SceneTree

## Generates editable per-unit .tscn scenes under res://scenes/units/
## using the native ArrayMesh .tres files in res://assets/meshes/,
## res://scripts/UnitVisual.gd, and exact role-based Godot lights.

const MESH_DIR := "res://assets/meshes"
const SCENE_DIR := "res://scenes/units"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"
const SHIELD_DOME_MAT := "res://assets/meshes/materials/mat_shield_dome.tres"

var _unit_script: Script = null
var _shield_dome_mat: Material = null

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCENE_DIR))
	_unit_script = ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script
	_shield_dome_mat = ResourceLoader.load(SHIELD_DOME_MAT) as Material
	if _unit_script == null:
		push_error("Failed to load " + UNIT_VISUAL_SCRIPT)
		quit(1)
		return

	var built := 0

	# 1. Four Faction Command Cores (SpotLight3D at exact physical floodlamp pods)
	built += _save_scene("CoreIronworks", _build_core_ironworks())
	built += _save_scene("CoreBiosphere", _build_core_biosphere())
	built += _save_scene("CoreAetherium", _build_core_aetherium())
	built += _save_scene("CoreRustbelt", _build_core_rustbelt())

	# 2. Auxiliary Hub (4 diagonal floodlamp SpotLight3Ds)
	built += _save_scene("Hub", _build_hub())

	# 3. Relay Tower (1 rotating top SpotLight3D searchlight)
	built += _save_scene("Tower", _build_tower())

	# 4. Soft OmniLight3D core glow buildings
	built += _save_scene("Collector", _build_collector())
	built += _save_scene("CollectorGeothermal", _build_collector_geothermal())
	built += _save_scene("Shield", _build_shield())
	built += _save_scene("Capacitor", _build_omni_unit("Capacitor", "capacitor", "capacitor", Vector3(0, 0.72, 0), 5.0, 1.6))
	built += _save_scene("DroneBay", _build_omni_unit("DroneBay", "drone_bay", "drone_bay", Vector3(0, 0.56, 0), 4.5, 1.4))

	# 5. Compact rim OmniLight3D work-glow structures (with articulated slewing turrets)
	built += _save_scene("Offense", _build_turret_unit("Offense", "cannon", "cannon_turret", "offense", Vector3(0, 0.48, 0), Vector3(0, 0.85, 0.15), 4.2, 1.2))
	built += _save_scene("Mortar", _build_turret_unit("Mortar", "mortar_hub", "mortar_hub_turret", "mortar", Vector3(0, 0.54, 0), Vector3(0, 0.90, 0.0), 4.2, 1.2))
	built += _save_scene("AntiAir", _build_turret_unit("AntiAir", "flak", "flak_turret", "antiair", Vector3(0, 0.36, 0), Vector3(0, 0.78, 0.0), 3.6, 1.1))
	built += _save_scene("Bridge", _build_omni_unit("Bridge", "bridge", "bridge", Vector3(0, 0.34, 0.0), 3.4, 0.85))

	# 6. Tesla Pylon (flickering electric OmniLight3D + rotating upper capacitor crown)
	built += _save_scene("Pylon", _build_pylon())

	# 7. Remaining structures, deployables & key projectiles
	built += _save_scene("Balloon", _build_omni_unit("Balloon", "scout", "generic", Vector3(0, -0.52, 0.02), 5.0, 1.3))
	built += _save_scene("Crawler", _build_omni_unit("Crawler", "crawler", "generic", Vector3(0, 0.54, 0.54), 3.2, 0.9))
	built += _save_scene("Spike", _build_omni_unit("Spike", "spike", "projectile", Vector3(0, 0.0, 0.0), 6.5, 2.2))
	built += _save_scene("Mine", _build_omni_unit("Mine", "mine", "generic", Vector3(0, 0.32, 0.0), 2.4, 0.7))

	built += _save_scene("Bomb", _build_simple_unit("Bomb", "shell", "projectile"))
	built += _save_scene("Cluster", _build_simple_unit("Cluster", "cluster", "projectile"))
	built += _save_scene("Repair", _build_repair())
	built += _save_scene("Reclaim", _build_omni_unit("Reclaim", "reclaim", "projectile", Vector3(0, 0.18, 0), 2.6, 0.9))
	built += _save_scene("Emp", _build_omni_unit("Emp", "emp", "projectile", Vector3(0, 0.0, 0), 3.8, 1.4))
	built += _save_scene("Missile", _build_omni_unit("Missile", "missile", "projectile", Vector3(0, -0.40, 0), 3.5, 1.3))
	built += _save_scene("Virus", _build_omni_unit("Virus", "virus", "projectile", Vector3(0, 0.0, 0), 3.2, 1.2))
	built += _save_scene("Flare", _build_omni_unit("Flare", "flare", "projectile", Vector3(0, 0.0, 0), 7.0, 2.5))
	built += _save_scene("Thumper", _build_thumper())
	built += _save_scene("Tsar", _build_omni_unit("Tsar", "bunker_buster", "projectile", Vector3(0, -0.44, 0), 3.6, 1.4))
	built += _save_scene("Leech", _build_omni_unit("Leech", "leech", "projectile", Vector3(0, 0.04, 0), 3.0, 1.1))

	print("Generated %d editable unit .tscn scenes in %s" % [built, SCENE_DIR])
	quit(0)


func _make_root(scene_name: String, mesh_name: String, role: String) -> Node3D:
	var root := Node3D.new()
	root.name = scene_name
	root.set_script(_unit_script)
	root.set("unit_role", role)

	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	var mesh_res := ResourceLoader.load("%s/%s.tres" % [MESH_DIR, mesh_name]) as Mesh
	if mesh_res == null:
		push_error("Missing mesh resource: " + mesh_name)
	mi.mesh = mesh_res
	root.add_child(mi)
	mi.owner = root
	return root


func _add_floodlamp(root: Node3D, lamp_name: String, pos: Vector3, yaw_rad: float, pitch_down_rad: float,
		spot_range: float, spot_angle: float, energy: float, vol_fog: float) -> void:
	# Offset slightly forward outside the floodlamp lens hood so shadow_enabled never self-occludes
	var dir_xz := Vector3(sin(yaw_rad), 0.0, cos(yaw_rad))
	var sl := SpotLight3D.new()
	sl.name = lamp_name
	sl.position = pos + dir_xz * 0.12 - Vector3(0.0, 0.02, 0.0)
	# Godot SpotLight3D shines along local -Z; yaw_rad + PI aligns -Z with (+sin(yaw), 0, +cos(yaw))
	sl.rotation = Vector3(-pitch_down_rad, yaw_rad + PI, 0.0)
	sl.light_energy = energy
	sl.light_volumetric_fog_energy = vol_fog
	sl.shadow_enabled = true
	sl.shadow_bias = 0.06
	sl.spot_range = spot_range
	sl.spot_attenuation = 1.4
	sl.spot_angle = spot_angle
	sl.spot_angle_attenuation = 0.7
	root.add_child(sl)
	sl.owner = root


func _add_part(root: Node3D, node_name: String, mesh_name: String, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.position = pos
	var mesh_res := ResourceLoader.load("%s/%s.tres" % [MESH_DIR, mesh_name]) as Mesh
	if mesh_res == null:
		push_error("Missing articulated mesh resource: " + mesh_name)
	mi.mesh = mesh_res
	root.add_child(mi)
	mi.owner = root
	return mi


func _build_core_ironworks() -> Node3D:
	var root := _make_root("CoreIronworks", "core_ironworks", "core")
	_add_part(root, "AnimSpinner", "core_ironworks_spinner", Vector3(0.0, 1.18, 0.0))
	_add_part(root, "AnimPiston", "core_ironworks_piston", Vector3(0.0, 0.56, 0.0))
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var pos := Vector3(sin(ang) * 1.56, 0.64, cos(ang) * 1.56)
		_add_floodlamp(root, "Floodlamp%d" % k, pos, ang, 0.34, 11.0, 44.0, 2.4, 1.25)
	return root


func _build_core_biosphere() -> Node3D:
	var root := _make_root("CoreBiosphere", "core_biosphere", "core")
	_add_part(root, "AnimSpinner", "core_biosphere_spinner", Vector3(0.0, 1.06, 0.0))
	_add_part(root, "AnimPiston", "core_biosphere_piston", Vector3(0.0, 0.72, 0.0))
	var idx := 0
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var pos := Vector3(sin(ang) * 1.60, 0.44, cos(ang) * 1.60)
		_add_floodlamp(root, "Floodlamp%d" % idx, pos, ang, 0.34, 10.5, 42.0, 2.0, 1.15)
		idx += 1
		var mid_ang := ang + (TAU / 6.0)
		var mid_pos := Vector3(sin(mid_ang) * 1.38, 0.34, cos(mid_ang) * 1.38)
		_add_floodlamp(root, "Floodlamp%d" % idx, mid_pos, mid_ang, 0.32, 9.5, 42.0, 1.8, 1.10)
		idx += 1
	return root


func _build_core_aetherium() -> Node3D:
	var root := _make_root("CoreAetherium", "core_aetherium", "core")
	_add_part(root, "AnimSpinner", "core_aetherium_spinner", Vector3(0.0, 1.10, 0.0))
	_add_part(root, "AnimPiston", "core_aetherium_piston", Vector3(0.0, 0.82, 0.0))
	var idx := 0
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var pos := Vector3(sin(ang) * 1.56, 0.38, cos(ang) * 1.56)
		_add_floodlamp(root, "Floodlamp%d" % idx, pos, ang, 0.32, 10.5, 42.0, 2.0, 1.15)
		idx += 1
		var mid_ang := ang + (TAU / 6.0)
		var mid_pos := Vector3(sin(mid_ang) * 1.06, 0.44, cos(mid_ang) * 1.06)
		_add_floodlamp(root, "Floodlamp%d" % idx, mid_pos, mid_ang, 0.34, 9.5, 42.0, 1.8, 1.10)
		idx += 1
	return root


func _build_core_rustbelt() -> Node3D:
	var root := _make_root("CoreRustbelt", "core_rustbelt", "core")
	_add_part(root, "AnimSpinner", "core_rustbelt_spinner", Vector3(0.0, 1.02, 0.0))
	_add_part(root, "AnimPiston", "core_rustbelt_piston", Vector3(0.0, 0.86, 0.0))
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var pos := Vector3(sin(ang) * 1.46, 0.48, cos(ang) * 1.46)
		_add_floodlamp(root, "Floodlamp%d" % k, pos, ang, 0.34, 11.0, 44.0, 2.4, 1.25)
	return root


func _build_hub() -> Node3D:
	var root := _make_root("Hub", "hub", "hub")
	_add_part(root, "AnimSpinner", "hub_spinner", Vector3(0.0, 1.08, 0.0))
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + (PI * 0.25)
		var pos := Vector3(sin(ang) * 1.04, 0.44, cos(ang) * 1.04)
		_add_floodlamp(root, "Floodlamp%d" % k, pos, ang, 0.34, 9.5, 42.0, 2.1, 1.15)
	return root


func _build_tower() -> Node3D:
	var root := _make_root("Tower", "tower", "tower")
	_add_part(root, "AnimSpinner", "tower_spinner", Vector3(0.0, 1.94, 0.0))
	var pivot := Node3D.new()
	pivot.name = "SearchlightPivot"
	pivot.position = Vector3(0.0, 1.65, 0.0)
	root.add_child(pivot)
	pivot.owner = root

	var sl := SpotLight3D.new()
	sl.name = "Searchlight"
	sl.position = Vector3(0.0, 0.0, 0.40)
	sl.rotation = Vector3(-0.24, PI, 0.0)
	sl.light_energy = 3.2
	sl.light_volumetric_fog_energy = 1.65
	sl.shadow_enabled = true
	sl.shadow_bias = 0.06
	sl.spot_range = 16.0
	sl.spot_attenuation = 1.2
	sl.spot_angle = 26.0
	sl.spot_angle_attenuation = 0.65
	pivot.add_child(sl)
	sl.owner = root
	return root


func _build_collector() -> Node3D:
	var root := _build_omni_unit("Collector", "collector", "collector", Vector3(0.0, 0.85, 0.0), 5.5, 1.6)
	_add_part(root, "AnimPiston", "collector_piston", Vector3(0.0, 0.45, 0.0))
	_add_part(root, "AnimSpinner", "collector_spinner", Vector3(0.0, 1.26, 0.0))
	return root


func _build_collector_geothermal() -> Node3D:
	var root := _build_omni_unit("CollectorGeothermal", "collector_geothermal", "collector", Vector3(0.0, 0.82, 0.0), 5.8, 1.8)
	_add_part(root, "AnimPiston", "collector_geothermal_piston", Vector3(0.0, 0.56, 0.0))
	_add_part(root, "AnimSpinner", "collector_geothermal_spinner", Vector3(0.0, 1.18, 0.0))
	return root


func _build_pylon() -> Node3D:
	var root := _build_omni_unit("Pylon", "pylon", "pylon", Vector3(0.0, 1.50, 0.0), 6.0, 2.4)
	_add_part(root, "AnimSpinner", "pylon_spinner", Vector3(0.0, 1.54, 0.0))
	return root


func _build_repair() -> Node3D:
	var root := _build_omni_unit("Repair", "repair", "projectile", Vector3(0.0, 0.05, 0.0), 2.6, 0.9)
	_add_part(root, "AnimSpinner", "repair_spinner", Vector3(0.0, 0.06, 0.0))
	return root


func _build_thumper() -> Node3D:
	var root := _make_root("Thumper", "thumper", "projectile")
	_add_part(root, "AnimPiston", "thumper_piston", Vector3(0.0, 0.0, 0.0))
	return root


func _build_turret_unit(scene_name: String, base_mesh: String, turret_mesh: String, role: String,
		turret_pos: Vector3, light_pos: Vector3, omni_range: float, energy: float) -> Node3D:
	var root := _build_omni_unit(scene_name, base_mesh, role, light_pos, omni_range, energy)
	_add_part(root, "AnimTurret", turret_mesh, turret_pos)
	return root


func _build_shield() -> Node3D:
	var root := _build_omni_unit("Shield", "shield", "shield", Vector3(0.0, 0.62, 0.0), 5.5, 1.8)
	_add_part(root, "AnimSpinner", "shield_spinner", Vector3(0.0, 0.64, 0.0))
	var dome := MeshInstance3D.new()
	dome.name = "ShieldDome"
	dome.mesh = ResourceLoader.load("%s/shield_field_sphere.tres" % MESH_DIR) as Mesh
	dome.scale = Vector3(10.5, 7.56, 10.5)
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _shield_dome_mat != null:
		dome.material_override = _shield_dome_mat
	root.add_child(dome)
	dome.owner = root
	return root


func _build_omni_unit(scene_name: String, mesh_name: String, role: String,
		light_pos: Vector3, omni_range: float, energy: float) -> Node3D:
	var root := _make_root(scene_name, mesh_name, role)
	var ol := OmniLight3D.new()
	if role == "pylon":
		ol.name = "ElectricGlow"
	elif role == "offense" or role == "mortar" or role == "antiair" or role == "bridge":
		ol.name = "WorkGlow"
	else:
		ol.name = "CoreGlow"
	ol.position = light_pos
	ol.omni_range = omni_range
	ol.omni_attenuation = 1.5
	ol.light_energy = energy
	ol.light_volumetric_fog_energy = 0.55
	ol.shadow_enabled = false
	root.add_child(ol)
	ol.owner = root
	return root


func _build_simple_unit(scene_name: String, mesh_name: String, role: String) -> Node3D:
	return _make_root(scene_name, mesh_name, role)


func _save_scene(scene_name: String, root: Node3D) -> int:
	var ps := PackedScene.new()
	var err := ps.pack(root)
	if err != OK:
		push_error("Failed packing %s (err=%d)" % [scene_name, err])
		root.free()
		return 0
	var out_path := "%s/%s.tscn" % [SCENE_DIR, scene_name]
	err = ResourceSaver.save(ps, out_path)
	root.free()
	if err != OK:
		push_error("Failed saving %s (err=%d)" % [out_path, err])
		return 0
	return 1
