extends SceneTree

## Imports Hub 1 (Solstice Biosphere) hero Shield Generator package:
##   - shield_biosphere.glb       -> assets/meshes/shield.tres + shield_spinner.tres
##   - shield_coil_biosphere.glb  -> assets/meshes/shield_coil_biosphere.tres
##   - shield_geodesic_dome.glb   -> assets/meshes/shield_geodesic_dome.tres
## Creates assets/meshes/materials/mat_shield_dome_biosphere.tres and packs scenes/units/Shield.tscn.
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_shield_biosphere.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const MODEL_DIR := "res://assets/models"
const SCENE_OUT := "res://scenes/units/Shield.tscn"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"
const DOME_SHADER_PATH := "res://shaders/shield_geodesic_dome.gdshader"
const DOME_MAT_OUT := "res://assets/meshes/materials/mat_shield_dome_biosphere.tres"

const MAT_NAMES := [
	"mat_hull_titanium",
	"mat_gold_foil",
	"mat_dome_frame",
	"mat_dark_steel",
	"mat_catwalk_gold",
	"mat_dome_glass",
	"mat_accent_team",
	"mat_3_emissive",
]


func _load_shared_materials() -> Dictionary:
	var mats := {}
	for mname in MAT_NAMES:
		var m := ResourceLoader.load("%s/%s.tres" % [MAT_DIR, mname]) as Material
		if m != null:
			mats[mname] = m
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


func _load_glb(glb_res_path: String) -> Node:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path(glb_res_path), state)
	if err != OK:
		push_error("GLTF failed: %s (err=%d)" % [glb_res_path, int(err)])
		return null
	return doc.generate_scene(state)


func _init() -> void:
	var mats := _load_shared_materials()

	# 1. Central generator pad + rotating emitter spire
	var gen_root := _load_glb("%s/shield_biosphere.glb" % MODEL_DIR)
	if gen_root == null:
		quit(1); return
	var body_mi := _find_mesh_node(gen_root, "Mesh")
	var spin_mi := _find_mesh_node(gen_root, "AnimSpinner")
	var body_tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, "%s/shield.tres" % MESH_DIR, mats)
	var spin_pos := spin_mi.position
	var spin_tris := _save_rebound_mesh(spin_mi.mesh as ArrayMesh, "%s/shield_spinner.tres" % MESH_DIR, mats)
	gen_root.free()

	# 2. Standalone perimeter emitter coil tower
	var coil_root := _load_glb("%s/shield_coil_biosphere.glb" % MODEL_DIR)
	if coil_root == null:
		quit(1); return
	var coil_mi := _find_mesh_node(coil_root, "Mesh")
	var coil_tris := _save_rebound_mesh(coil_mi.mesh as ArrayMesh, "%s/shield_coil_biosphere.tres" % MESH_DIR, mats)
	coil_root.free()

	# 3. Geodesic triangulated dome mesh (keep single surface with exact barycentric UVs)
	var dome_root := _load_glb("%s/shield_geodesic_dome.glb" % MODEL_DIR)
	if dome_root == null:
		quit(1); return
	var dome_mi := _find_mesh_node(dome_root, "ShieldDome")
	var dome_tris := _save_rebound_mesh(dome_mi.mesh as ArrayMesh, "%s/shield_geodesic_dome.tres" % MESH_DIR, {})
	dome_root.free()

	# 4. Biosphere geodesic dome ShaderMaterial
	var sh := ResourceLoader.load(DOME_SHADER_PATH) as Shader
	if sh == null:
		push_error("Missing shader: " + DOME_SHADER_PATH)
		quit(1); return
	var dome_mat := ShaderMaterial.new()
	dome_mat.resource_name = "mat_shield_dome_biosphere"
	dome_mat.shader = sh
	dome_mat.set_shader_parameter("u_color", Color(0.58, 0.26, 1.0, 1.0))
	dome_mat.set_shader_parameter("u_pulse_speed", 1.35)
	dome_mat.set_shader_parameter("u_opacity", 1.0)
	dome_mat.set_shader_parameter("u_hit_flash", 0.0)
	dome_mat.set_shader_parameter("u_deploy_progress", 1.0)
	ResourceSaver.save(dome_mat, DOME_MAT_OUT)
	var saved_dome_mat := ResourceLoader.load(DOME_MAT_OUT) as Material

	# 5. Pack Shield.tscn with has_perimeter_coils = true
	var root := Node3D.new()
	root.name = "Shield"
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "shield")
	root.set("has_perimeter_coils", true)

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load("%s/shield.tres" % MESH_DIR) as Mesh
	root.add_child(body)
	body.owner = root

	var spin := MeshInstance3D.new()
	spin.name = "AnimSpinner"
	spin.position = spin_pos
	spin.mesh = ResourceLoader.load("%s/shield_spinner.tres" % MESH_DIR) as Mesh
	root.add_child(spin)
	spin.owner = root

	var glow := OmniLight3D.new()
	glow.name = "CalibratedGlow"
	glow.position = Vector3(0.0, 0.72, 0.0)
	glow.light_energy = 1.55
	glow.light_volumetric_fog_energy = 0.50
	glow.omni_range = 4.8
	glow.omni_attenuation = 1.45
	glow.shadow_enabled = false
	root.add_child(glow)
	glow.owner = root

	var dome := MeshInstance3D.new()
	dome.name = "ShieldDome"
	dome.mesh = ResourceLoader.load("%s/shield_geodesic_dome.tres" % MESH_DIR) as Mesh
	dome.scale = Vector3(10.5, 7.56, 10.5)
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.material_override = saved_dome_mat
	root.add_child(dome)
	dome.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, SCENE_OUT)
	root.free()
	if err != OK:
		push_error("Failed saving %s (err=%d)" % [SCENE_OUT, int(err)])
		quit(1); return

	print("[IMPORT_SHIELD_V2] Saved Shield.tscn body=%d spin=%d (pos=%s) coil=%d dome=%d" % [
		body_tris, spin_tris, str(spin_pos), coil_tris, dome_tris,
	])
	quit(0)
