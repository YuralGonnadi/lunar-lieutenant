extends SceneTree

## Imports Hero 2-Stage Reconnaissance Flare models for both factions:
##   flare_biosphere.glb -> assets/meshes/flare.tres + flare_core.tres -> scenes/units/Flare.tscn
##   flare_ironworks.glb -> assets/meshes/flare_ironworks.tres + flare_ironworks_core.tres -> scenes/units/FlareIronworks.tscn
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_flare_models.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const MODEL_DIR := "res://assets/models"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"

const MAT_NAMES := [
	"mat_hull_titanium",
	"mat_gold_foil",
	"mat_citadel_armor",
	"mat_dome_frame",
	"mat_dark_steel",
	"mat_accent_team",
	"mat_3_emissive",
]


func _ensure_flare_tip_mat() -> Material:
	var out_path := "%s/mat_flare_tip.tres" % MAT_DIR
	var mat := StandardMaterial3D.new()
	mat.resource_name = "mat_flare_tip"
	mat.albedo_color = Color(1.0, 0.34, 0.08, 1.0)
	mat.roughness = 0.22
	mat.metallic = 0.05
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.28, 0.05, 1.0)
	mat.emission_energy_multiplier = 4.2
	ResourceSaver.save(mat, out_path)
	return ResourceLoader.load(out_path) as Material


func _load_shared_materials() -> Dictionary:
	var mats := {}
	for mname in MAT_NAMES:
		var m := ResourceLoader.load("%s/%s.tres" % [MAT_DIR, mname]) as Material
		if m != null:
			mats[mname] = m
	mats["mat_flare_tip"] = _ensure_flare_tip_mat()
	return mats


func _find_mesh_node(root: Node, target_name: String) -> MeshInstance3D:
	if root is MeshInstance3D and root.name == target_name:
		return root as MeshInstance3D
	for c in root.get_children():
		var found := _find_mesh_node(c, target_name)
		if found != null:
			return found
	return null


func _save_rebound_mesh(src: ArrayMesh, out_res_path: String, mats: Dictionary) -> int:
	var am := ArrayMesh.new()
	var total_tris := 0
	for s in range(src.get_surface_count()):
		var arr := src.surface_get_arrays(s)
		var orig_mat := src.surface_get_material(s)
		var sname := src.surface_get_name(s)
		var mkey := orig_mat.resource_name if (orig_mat != null and not orig_mat.resource_name.is_empty()) else sname
		if mkey.find(".") != -1:
			mkey = mkey.split(".")[0]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_name(s, mkey)
		if mats.has(mkey):
			am.surface_set_material(s, mats[mkey])
		elif orig_mat != null:
			am.surface_set_material(s, orig_mat)
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null and (idx as PackedInt32Array).size() > 0:
			total_tris += (idx as PackedInt32Array).size() / 3
		else:
			total_tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	ResourceSaver.save(am, out_res_path)
	return total_tris


func _import_flare(glb_name: String, casing_mesh: String, core_mesh: String, scene_name: String, armor_style: String, mats: Dictionary) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path("%s/%s.glb" % [MODEL_DIR, glb_name]), state)
	if err != OK:
		push_error("GLTF failed: %s (err=%d)" % [glb_name, int(err)])
		return false
	var src_root := doc.generate_scene(state)
	var casing_mi := _find_mesh_node(src_root, "Mesh")
	var core_mi := _find_mesh_node(src_root, "FlareCore")
	if casing_mi == null or core_mi == null:
		push_error("%s.glb missing Mesh or FlareCore" % glb_name)
		src_root.free()
		return false

	var casing_path := "%s/%s.tres" % [MESH_DIR, casing_mesh]
	var core_path := "%s/%s.tres" % [MESH_DIR, core_mesh]
	var c_tris := _save_rebound_mesh(casing_mi.mesh as ArrayMesh, casing_path, mats)
	var k_tris := _save_rebound_mesh(core_mi.mesh as ArrayMesh, core_path, mats)
	src_root.free()

	var root := Node3D.new()
	root.name = scene_name
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "projectile")
	root.set("armor_style", armor_style)

	var casing := MeshInstance3D.new()
	casing.name = "Mesh"
	casing.mesh = ResourceLoader.load(casing_path) as Mesh
	root.add_child(casing)
	casing.owner = root

	var core := MeshInstance3D.new()
	core.name = "FlareCore"
	core.mesh = ResourceLoader.load(core_path) as Mesh
	root.add_child(core)
	core.owner = root

	var plume_shader := ResourceLoader.load("res://shaders/thruster_plume.gdshader") as Shader

	# -------------------------------------------------------------------------
	# 3D COLD-GAS RCS THRUSTER PLUMES (Pitch-Plane Torque: Top-Belly +Z, Bot-Dorsal -Z)
	# Mounted flush at exact machined RCS nozzle exits (y_top=+0.35 z=+0.178, y_bot z=-0.162)
	# -------------------------------------------------------------------------
	var rcs_y_bot: float = -0.05 if armor_style == "ironworks" else -0.01
	var bell_y: float = -0.185 if armor_style == "ironworks" else -0.145

	var rcs_root := Node3D.new()
	rcs_root.name = "RcsJets"
	rcs_root.visible = false
	root.add_child(rcs_root)
	rcs_root.owner = root

	var rcs_mat := ShaderMaterial.new()
	rcs_mat.shader = plume_shader
	rcs_mat.set_shader_parameter("core_color", Color(0.92, 0.98, 1.0, 0.90))
	rcs_mat.set_shader_parameter("tip_color", Color(0.56, 0.80, 0.96, 0.0))
	rcs_mat.set_shader_parameter("plume_height", 0.58)
	rcs_mat.set_shader_parameter("intensity", 1.85)
	rcs_mat.set_shader_parameter("flow_speed", 11.0)
	rcs_mat.set_shader_parameter("edge_power", 1.55)
	rcs_mat.set_shader_parameter("tip_falloff", 1.85)
	rcs_mat.set_shader_parameter("mach_strength", 0.0)
	rcs_mat.set_shader_parameter("noise_scale", 6.5)

	# Open-ended tapered cone (no ugly circular end caps!); +Y = narrow nozzle exit, -Y = expanding gas tip
	var rcs_cone := CylinderMesh.new()
	rcs_cone.top_radius = 0.014
	rcs_cone.bottom_radius = 0.105
	rcs_cone.height = 0.58
	rcs_cone.radial_segments = 16
	rcs_cone.rings = 6
	rcs_cone.cap_top = false
	rcs_cone.cap_bottom = false
	rcs_cone.material = rcs_mat

	# Upper Belly Nozzle at (0, +0.35, +0.178): Rx(-90) maps local -Y strictly along +Z (outward from belly nozzle!)
	var rcs_piv_top := Node3D.new()
	rcs_piv_top.name = "RcsPivotTop"
	rcs_piv_top.position = Vector3(0.0, 0.35, 0.178)
	rcs_piv_top.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	rcs_root.add_child(rcs_piv_top)
	rcs_piv_top.owner = root

	var rcs_a := MeshInstance3D.new()
	rcs_a.name = "RcsJetTop"
	rcs_a.mesh = rcs_cone
	rcs_a.position = Vector3(0.0, -0.29, 0.0)
	rcs_piv_top.add_child(rcs_a)
	rcs_a.owner = root

	# Lower Dorsal Nozzle at (0, rcs_y_bot, -0.162): Rx(+90) maps local -Y strictly along -Z (outward from dorsal nozzle!)
	var rcs_piv_bot := Node3D.new()
	rcs_piv_bot.name = "RcsPivotBot"
	rcs_piv_bot.position = Vector3(0.0, rcs_y_bot, -0.162)
	rcs_piv_bot.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	rcs_root.add_child(rcs_piv_bot)
	rcs_piv_bot.owner = root

	var rcs_b := MeshInstance3D.new()
	rcs_b.name = "RcsJetBot"
	rcs_b.mesh = rcs_cone
	rcs_b.position = Vector3(0.0, -0.29, 0.0)
	rcs_piv_bot.add_child(rcs_b)
	rcs_b.owner = root

	# -------------------------------------------------------------------------
	# 3D BOTTOM ROCKET BOOSTER EXHAUST PLUME (Mounted flush inside rocket bell lip!)
	# -------------------------------------------------------------------------
	var boost_root := Node3D.new()
	boost_root.name = "BoosterFlame"
	boost_root.position = Vector3(0.0, bell_y, 0.0)
	boost_root.visible = false
	root.add_child(boost_root)
	boost_root.owner = root

	var outer_mat := ShaderMaterial.new()
	outer_mat.shader = plume_shader
	outer_mat.set_shader_parameter("core_color", Color(1.0, 0.72, 0.22, 0.95))
	outer_mat.set_shader_parameter("tip_color", Color(1.0, 0.24, 0.03, 0.0))
	outer_mat.set_shader_parameter("plume_height", 1.25)
	outer_mat.set_shader_parameter("intensity", 2.6)
	outer_mat.set_shader_parameter("flow_speed", 16.0)
	outer_mat.set_shader_parameter("edge_power", 1.45)
	outer_mat.set_shader_parameter("tip_falloff", 1.65)
	outer_mat.set_shader_parameter("mach_strength", 0.50)
	outer_mat.set_shader_parameter("noise_scale", 5.2)

	var outer_cone := CylinderMesh.new()
	outer_cone.top_radius = 0.098
	outer_cone.bottom_radius = 0.032
	outer_cone.height = 1.25
	outer_cone.radial_segments = 16
	outer_cone.rings = 8
	outer_cone.cap_top = false
	outer_cone.cap_bottom = false
	outer_cone.material = outer_mat

	var boost_outer := MeshInstance3D.new()
	boost_outer.name = "FlameOuter"
	boost_outer.mesh = outer_cone
	boost_outer.position = Vector3(0.0, -0.625, 0.0)
	boost_root.add_child(boost_outer)
	boost_outer.owner = root

	var inner_mat := ShaderMaterial.new()
	inner_mat.shader = plume_shader
	inner_mat.set_shader_parameter("core_color", Color(1.0, 0.98, 0.85, 1.0))
	inner_mat.set_shader_parameter("tip_color", Color(1.0, 0.62, 0.16, 0.0))
	inner_mat.set_shader_parameter("plume_height", 0.72)
	inner_mat.set_shader_parameter("intensity", 3.4)
	inner_mat.set_shader_parameter("flow_speed", 20.0)
	inner_mat.set_shader_parameter("edge_power", 1.25)
	inner_mat.set_shader_parameter("tip_falloff", 1.45)
	inner_mat.set_shader_parameter("mach_strength", 0.75)
	inner_mat.set_shader_parameter("noise_scale", 6.0)

	var inner_cone := CylinderMesh.new()
	inner_cone.top_radius = 0.056
	inner_cone.bottom_radius = 0.012
	inner_cone.height = 0.72
	inner_cone.radial_segments = 14
	inner_cone.rings = 6
	inner_cone.cap_top = false
	inner_cone.cap_bottom = false
	inner_cone.material = inner_mat

	var boost_inner := MeshInstance3D.new()
	boost_inner.name = "FlameInner"
	boost_inner.mesh = inner_cone
	boost_inner.position = Vector3(0.0, -0.36, 0.0)
	boost_root.add_child(boost_inner)
	boost_inner.owner = root

	var glow := OmniLight3D.new()
	glow.name = "FlareBurnLight"
	glow.position = Vector3(0.0, 0.45, 0.0)
	glow.light_color = Color(1.0, 0.40, 0.14)
	glow.light_energy = 0.85
	glow.omni_range = 3.0
	glow.omni_attenuation = 1.50
	glow.shadow_enabled = false
	root.add_child(glow)
	glow.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var save_err := ResourceSaver.save(packed, "res://scenes/units/%s.tscn" % scene_name)
	root.free()
	if save_err != OK:
		push_error("Failed saving %s.tscn (err=%d)" % [scene_name, int(save_err)])
		return false

	print("[IMPORT_FLARE] Saved %s.tscn (%s, casing=%d core=%d)" % [scene_name, armor_style, c_tris, k_tris])
	return true


func _init() -> void:
	var mats := _load_shared_materials()
	var ok1 := _import_flare("flare_biosphere", "flare", "flare_core", "Flare", "biosphere", mats)
	var ok2 := _import_flare("flare_ironworks", "flare_ironworks", "flare_ironworks_core", "FlareIronworks", "ironworks", mats)
	quit(0 if (ok1 and ok2) else 1)
