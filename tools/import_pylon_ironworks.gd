extends SceneTree

## Imports Hub 2 (Vulcan Ironworks) Hero Pylon package:
##   pylon_ironworks.glb -> assets/meshes/pylon_ironworks.tres + pylon_ironworks_spinner.tres -> scenes/units/PylonIronworks.tscn
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_pylon_ironworks.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const MODEL_DIR := "res://assets/models"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"

const MAT_NAMES := [
	"mat_citadel_armor",
	"mat_hull_titanium",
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
	var src_root := _load_glb("%s/pylon_ironworks.glb" % MODEL_DIR)
	if src_root == null:
		quit(1)
		return
	var body_mi := _find_mesh_node(src_root, "Mesh")
	var spin_mi := _find_mesh_node(src_root, "AnimSpinner")
	if body_mi == null or spin_mi == null:
		push_error("pylon_ironworks.glb missing Mesh or AnimSpinner")
		src_root.free()
		quit(1)
		return

	var body_path := "%s/pylon_ironworks.tres" % MESH_DIR
	var spin_path := "%s/pylon_ironworks_spinner.tres" % MESH_DIR
	var body_tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, body_path, mats)
	var spin_pos := spin_mi.position
	var spin_tris := _save_rebound_mesh(spin_mi.mesh as ArrayMesh, spin_path, mats)
	src_root.free()

	var root := Node3D.new()
	root.name = "PylonIronworks"
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "pylon")
	root.set("armor_style", "ironworks")

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load(body_path) as Mesh
	root.add_child(body)
	body.owner = root

	var spin := MeshInstance3D.new()
	spin.name = "AnimSpinner"
	spin.position = spin_pos
	spin.mesh = ResourceLoader.load(spin_path) as Mesh
	root.add_child(spin)
	spin.owner = root

	var glow := OmniLight3D.new()
	glow.name = "CalibratedGlow"
	glow.position = Vector3(0.0, spin_pos.y, 0.0)
	glow.light_energy = 2.05
	glow.light_volumetric_fog_energy = 0.55
	glow.omni_range = 5.4
	glow.omni_attenuation = 1.45
	glow.shadow_enabled = false
	root.add_child(glow)
	glow.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, "res://scenes/units/PylonIronworks.tscn")
	root.free()
	if err != OK:
		push_error("Failed saving PylonIronworks.tscn (err=%d)" % int(err))
		quit(1)
		return

	print("[IMPORT_IW_PYLON] Saved PylonIronworks.tscn body=%d orb=%d (pos=%s)" % [body_tris, spin_tris, str(spin_pos)])
	quit(0)
