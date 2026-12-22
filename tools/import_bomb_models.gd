extends SceneTree

## Imports Hero Artillery Bomb models for both factions:
##   bomb_biosphere.glb -> assets/meshes/shell.tres -> scenes/units/Bomb.tscn
##   bomb_ironworks.glb -> assets/meshes/shell_ironworks.tres -> scenes/units/BombIronworks.tscn
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_bomb_models.gd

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
	"mat_catwalk_gold",
	"mat_accent_team",
	"mat_3_emissive",
	"mat_clear_dome_glass",
]


func _load_shared_materials() -> Dictionary:
	var mats := {}
	for mname in MAT_NAMES:
		var m := ResourceLoader.load("%s/%s.tres" % [MAT_DIR, mname]) as Material
		if m != null:
			mats[mname] = m
	if mats.has("mat_clear_dome_glass"):
		mats["mat_dome_glass"] = mats["mat_clear_dome_glass"]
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


func _import_bomb(glb_name: String, mesh_name: String, scene_name: String, armor_style: String, mats: Dictionary) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(ProjectSettings.globalize_path("%s/%s.glb" % [MODEL_DIR, glb_name]), state)
	if err != OK:
		push_error("GLTF failed: %s (err=%d)" % [glb_name, int(err)])
		return false
	var src_root := doc.generate_scene(state)
	var body_mi := _find_mesh_node(src_root, "Mesh")
	if body_mi == null:
		push_error("%s.glb missing Mesh" % glb_name)
		src_root.free()
		return false

	var mesh_path := "%s/%s.tres" % [MESH_DIR, mesh_name]
	var tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, mesh_path, mats)
	src_root.free()

	var root := Node3D.new()
	root.name = scene_name
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "projectile")
	root.set("armor_style", armor_style)

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load(mesh_path) as Mesh
	root.add_child(body)
	body.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var save_err := ResourceSaver.save(packed, "res://scenes/units/%s.tscn" % scene_name)
	root.free()
	if save_err != OK:
		push_error("Failed saving %s.tscn (err=%d)" % [scene_name, int(save_err)])
		return false

	print("[IMPORT_BOMB] Saved %s.tscn (%s, tris=%d)" % [scene_name, armor_style, tris])
	return true


func _init() -> void:
	var mats := _load_shared_materials()
	var ok1 := _import_bomb("bomb_biosphere", "shell", "Bomb", "biosphere", mats)
	var ok2 := _import_bomb("bomb_ironworks", "shell_ironworks", "BombIronworks", "ironworks", mats)
	quit(0 if (ok1 and ok2) else 1)
