extends SceneTree

## Imports Hub 2 (Vulcan Ironworks) hero Tower & Crawler packages:
##   - tower_ironworks.glb   -> assets/meshes/tower_ironworks.tres   + tower_ironworks_spinner.tres   -> scenes/units/TowerIronworks.tscn
##   - crawler_ironworks.glb -> assets/meshes/crawler_ironworks.tres + crawler_ironworks_spinner.tres -> scenes/units/CrawlerIronworks.tscn
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_crawler_tower_ironworks.gd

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


func _import_tower(mats: Dictionary) -> bool:
	var src_root := _load_glb("%s/tower_ironworks.glb" % MODEL_DIR)
	if src_root == null:
		return false
	var body_mi := _find_mesh_node(src_root, "Mesh")
	var spin_mi := _find_mesh_node(src_root, "AnimSpinner")
	if body_mi == null or spin_mi == null:
		push_error("tower_ironworks.glb missing Mesh or AnimSpinner")
		src_root.free()
		return false

	var body_path := "%s/tower_ironworks.tres" % MESH_DIR
	var spin_path := "%s/tower_ironworks_spinner.tres" % MESH_DIR
	var body_tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, body_path, mats)
	var spin_pos := spin_mi.position
	var spin_tris := _save_rebound_mesh(spin_mi.mesh as ArrayMesh, spin_path, mats)
	src_root.free()

	var root := Node3D.new()
	root.name = "TowerIronworks"
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "tower")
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

	# Subtle calibrated spire ambient glow (no sweeping searchlight beam)
	var beacon_glow := OmniLight3D.new()
	beacon_glow.name = "TowerCoreLight"
	beacon_glow.position = Vector3(0.0, 1.35, 0.0)
	beacon_glow.light_energy = 1.15
	beacon_glow.light_volumetric_fog_energy = 0.25
	beacon_glow.omni_range = 3.8
	beacon_glow.omni_attenuation = 1.55
	beacon_glow.shadow_enabled = false
	root.add_child(beacon_glow)
	beacon_glow.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, "res://scenes/units/TowerIronworks.tscn")
	root.free()
	if err != OK:
		push_error("Failed saving TowerIronworks.tscn (err=%d)" % int(err))
		return false

	print("[IMPORT_IW_TOWER] Saved TowerIronworks.tscn body=%d radar=%d (pos=%s)" % [body_tris, spin_tris, str(spin_pos)])
	return true


func _import_crawler(mats: Dictionary) -> bool:
	var src_root := _load_glb("%s/crawler_ironworks.glb" % MODEL_DIR)
	if src_root == null:
		return false
	var body_mi := _find_mesh_node(src_root, "Mesh")
	var spin_mi := _find_mesh_node(src_root, "AnimSpinner")
	if body_mi == null or spin_mi == null:
		push_error("crawler_ironworks.glb missing Mesh or AnimSpinner")
		src_root.free()
		return false

	var body_path := "%s/crawler_ironworks.tres" % MESH_DIR
	var spin_path := "%s/crawler_ironworks_spinner.tres" % MESH_DIR
	var body_tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, body_path, mats)
	var spin_pos := spin_mi.position
	var spin_tris := _save_rebound_mesh(spin_mi.mesh as ArrayMesh, spin_path, mats)
	src_root.free()

	var root := Node3D.new()
	root.name = "CrawlerIronworks"
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "crawler")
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
	glow.position = Vector3(0.0, 0.14, 0.16)
	glow.light_energy = 0.72
	glow.light_volumetric_fog_energy = 0.22
	glow.omni_range = 1.85
	glow.omni_attenuation = 1.55
	glow.shadow_enabled = false
	root.add_child(glow)
	glow.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, "res://scenes/units/CrawlerIronworks.tscn")
	root.free()
	if err != OK:
		push_error("Failed saving CrawlerIronworks.tscn (err=%d)" % int(err))
		return false

	print("[IMPORT_IW_CRAWLER] Saved CrawlerIronworks.tscn body=%d turret=%d (pos=%s)" % [body_tris, spin_tris, str(spin_pos)])
	return true


func _init() -> void:
	var mats := _load_shared_materials()
	var ok1 := _import_tower(mats)
	var ok2 := _import_crawler(mats)
	quit(0 if (ok1 and ok2) else 1)
