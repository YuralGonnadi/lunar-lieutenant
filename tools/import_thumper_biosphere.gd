extends SceneTree

## Imports Hub 1 (Solstice Biosphere) Hero Seismic Thumper package:
##   thumper_biosphere.glb -> assets/meshes/thumper.tres + thumper_piston.tres -> scenes/units/Thumper.tscn
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_thumper_biosphere.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const MODEL_DIR := "res://assets/models"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"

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


func _ensure_clear_dome_glass_mat() -> Material:
	var out_path := "%s/mat_clear_dome_glass.tres" % MAT_DIR
	var mat := StandardMaterial3D.new()
	mat.resource_name = "mat_clear_dome_glass"
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.82, 0.88, 0.98, 0.22)
	mat.metallic = 0.08
	mat.roughness = 0.06
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.04
	mat.rim_enabled = true
	mat.rim = 0.65
	mat.rim_tint = 0.35
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ResourceSaver.save(mat, out_path)
	return ResourceLoader.load(out_path) as Material


func _load_shared_materials() -> Dictionary:
	var mats := {}
	for mname in MAT_NAMES:
		var m := ResourceLoader.load("%s/%s.tres" % [MAT_DIR, mname]) as Material
		if m != null:
			mats[mname] = m
	mats["mat_dome_glass"] = _ensure_clear_dome_glass_mat()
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
		if mkey == "mat_dome_glass":
			am.surface_set_name(s, "mat_clear_dome_glass")
		else:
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
	var src_root := _load_glb("%s/thumper_biosphere.glb" % MODEL_DIR)
	if src_root == null:
		quit(1)
		return
	var body_mi := _find_mesh_node(src_root, "Mesh")
	var pist_mi := _find_mesh_node(src_root, "AnimPiston")
	if body_mi == null or pist_mi == null:
		push_error("thumper_biosphere.glb missing Mesh or AnimPiston")
		src_root.free()
		quit(1)
		return

	var body_path := "%s/thumper.tres" % MESH_DIR
	var pist_path := "%s/thumper_piston.tres" % MESH_DIR
	var body_tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, body_path, mats)
	var pist_pos := pist_mi.position
	var pist_tris := _save_rebound_mesh(pist_mi.mesh as ArrayMesh, pist_path, mats)
	src_root.free()

	var root := Node3D.new()
	root.name = "Thumper"
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "projectile")
	root.set("armor_style", "biosphere")

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load(body_path) as Mesh
	root.add_child(body)
	body.owner = root

	var pist := MeshInstance3D.new()
	pist.name = "AnimPiston"
	pist.position = pist_pos
	pist.mesh = ResourceLoader.load(pist_path) as Mesh
	root.add_child(pist)
	pist.owner = root

	var glow := OmniLight3D.new()
	glow.name = "DomeInteriorLight"
	glow.position = Vector3(0.0, 0.54, 0.0)
	glow.light_energy = 1.15
	glow.light_volumetric_fog_energy = 0.35
	glow.omni_range = 3.0
	glow.omni_attenuation = 1.45
	glow.shadow_enabled = false
	root.add_child(glow)
	glow.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, "res://scenes/units/Thumper.tscn")
	root.free()
	if err != OK:
		push_error("Failed saving Thumper.tscn (err=%d)" % int(err))
		quit(1)
		return

	print("[IMPORT_BIO_THUMPER] Saved Thumper.tscn body=%d piston=%d (pos=%s)" % [body_tris, pist_tris, str(pist_pos)])
	quit(0)
