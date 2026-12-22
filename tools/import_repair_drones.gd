extends SceneTree

## Imports Hero Repair Drone packages for both Hub 1 (Biosphere) & Hub 2 (Ironworks):
##   - repair_biosphere.glb -> assets/meshes/repair*.tres           -> scenes/units/Repair.tscn
##   - repair_ironworks.glb -> assets/meshes/repair_ironworks*.tres -> scenes/units/RepairIronworks.tscn
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_repair_drones.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const MODEL_DIR := "res://assets/models"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"

const MAT_NAMES := [
	"mat_citadel_armor",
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


func _import_repair_drone(glb_stem: String, mesh_prefix: String, scene_name: String, scene_path: String, armor_style: String, mats: Dictionary) -> bool:
	var src_root := _load_glb("%s/%s.glb" % [MODEL_DIR, glb_stem])
	if src_root == null:
		return false
	var body_mi := _find_mesh_node(src_root, "Mesh")
	var leg_a_mi := _find_mesh_node(src_root, "LegSetA")
	var leg_b_mi := _find_mesh_node(src_root, "LegSetB")
	var jet_mi := _find_mesh_node(src_root, "JetpackFlames")
	if body_mi == null or leg_a_mi == null or leg_b_mi == null or jet_mi == null:
		push_error("%s.glb missing expected sub-meshes (Mesh/LegSetA/LegSetB/JetpackFlames)" % glb_stem)
		src_root.free()
		return false

	var body_path := "%s/%s.tres" % [MESH_DIR, mesh_prefix]
	var leg_a_path := "%s/%s_leg_a.tres" % [MESH_DIR, mesh_prefix]
	var leg_b_path := "%s/%s_leg_b.tres" % [MESH_DIR, mesh_prefix]
	var jet_path := "%s/%s_jets.tres" % [MESH_DIR, mesh_prefix]

	var body_tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, body_path, mats)
	var la_tris := _save_rebound_mesh(leg_a_mi.mesh as ArrayMesh, leg_a_path, mats)
	var lb_tris := _save_rebound_mesh(leg_b_mi.mesh as ArrayMesh, leg_b_path, mats)
	var jet_tris := _save_rebound_mesh(jet_mi.mesh as ArrayMesh, jet_path, mats)
	src_root.free()

	var root := Node3D.new()
	root.name = scene_name
	root.set_script(ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script)
	root.set("unit_role", "repair_drone")
	root.set("armor_style", armor_style)

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load(body_path) as Mesh
	root.add_child(body)
	body.owner = root

	var leg_a := MeshInstance3D.new()
	leg_a.name = "LegSetA"
	leg_a.mesh = ResourceLoader.load(leg_a_path) as Mesh
	root.add_child(leg_a)
	leg_a.owner = root

	var leg_b := MeshInstance3D.new()
	leg_b.name = "LegSetB"
	leg_b.mesh = ResourceLoader.load(leg_b_path) as Mesh
	root.add_child(leg_b)
	leg_b.owner = root

	var jets := MeshInstance3D.new()
	jets.name = "JetpackFlames"
	jets.mesh = ResourceLoader.load(jet_path) as Mesh
	jets.visible = false
	jets.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(jets)
	jets.owner = root

	var glow := OmniLight3D.new()
	glow.name = "CalibratedGlow"
	glow.position = Vector3(0.0, 0.24, 0.0)
	glow.light_energy = 1.05
	glow.light_volumetric_fog_energy = 0.35
	glow.omni_range = 2.6
	glow.omni_attenuation = 1.5
	glow.shadow_enabled = false
	root.add_child(glow)
	glow.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var err := ResourceSaver.save(packed, scene_path)
	root.free()
	if err != OK:
		push_error("Failed saving %s (err=%d)" % [scene_path, int(err)])
		return false

	print("[IMPORT_REPAIR_DRONE] Saved %s body=%d legs=%d+%d jets=%d" % [scene_path, body_tris, la_tris, lb_tris, jet_tris])
	return true


func _init() -> void:
	var mats := _load_shared_materials()
	var ok1 := _import_repair_drone("repair_biosphere", "repair", "Repair", "res://scenes/units/Repair.tscn", "biosphere", mats)
	var ok2 := _import_repair_drone("repair_ironworks", "repair_ironworks", "RepairIronworks", "res://scenes/units/RepairIronworks.tscn", "ironworks", mats)
	quit(0 if (ok1 and ok2) else 1)
