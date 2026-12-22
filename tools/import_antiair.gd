extends SceneTree

## Imports Blender-exported Solstice Biosphere Anti-Air .glb into native Godot
## ArrayMesh .tres files (flak.tres & flak_turret.tres) bound to shared materials,
## then updates res://scenes/units/AntiAir.tscn.
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_antiair.gd

const GLB_PATH := "res://assets/models/antiair_biosphere.glb"
const MAT_DIR := "res://assets/meshes/materials"
const MESH_BASE_OUT := "res://assets/meshes/flak.tres"
const MESH_TURRET_OUT := "res://assets/meshes/flak_turret.tres"
const SCENE_OUT := "res://scenes/units/AntiAir.tscn"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"

const MAT_NAMES := [
	"mat_hull_titanium",
	"mat_dark_steel",
	"mat_dome_frame",
	"mat_accent_team",
	"mat_3_emissive",
]


func _load_shared_materials() -> Dictionary:
	var mats := {}
	for mname in MAT_NAMES:
		var path := "%s/%s.tres" % [MAT_DIR, mname]
		var mat := ResourceLoader.load(path) as Material
		if mat == null:
			push_error("Missing shared material: " + path)
			return {}
		mats[mname] = mat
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

	var err := ResourceSaver.save(am, out_res_path)
	if err != OK:
		push_error("Failed saving ArrayMesh %s (err=%d)" % [out_res_path, int(err)])
	print("[IMPORT_AA] Saved %-42s tris=%6d surfaces=%d" % [out_res_path, total_tris, am.get_surface_count()])
	return total_tris


func _init() -> void:
	var mats := _load_shared_materials()
	if mats.is_empty():
		quit(1)
		return

	var abs_glb := ProjectSettings.globalize_path(GLB_PATH)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_glb, state)
	if err != OK:
		push_error("GLTFDocument failed loading %s (err=%d)" % [abs_glb, int(err)])
		quit(1)
		return

	var glb_root := doc.generate_scene(state)
	if glb_root == null:
		push_error("GLTFDocument.generate_scene returned null for " + abs_glb)
		quit(1)
		return

	var base_mi := _find_mesh_node(glb_root, "Mesh")
	var turret_mi := _find_mesh_node(glb_root, "AnimTurret")
	if base_mi == null or base_mi.mesh == null:
		push_error("Missing Mesh node in " + GLB_PATH)
		glb_root.free()
		quit(1)
		return
	if turret_mi == null or turret_mi.mesh == null:
		push_error("Missing AnimTurret node in " + GLB_PATH)
		glb_root.free()
		quit(1)
		return

	var turret_pos: Vector3 = turret_mi.position
	_save_rebound_mesh(base_mi.mesh as ArrayMesh, MESH_BASE_OUT, mats)
	_save_rebound_mesh(turret_mi.mesh as ArrayMesh, MESH_TURRET_OUT, mats)
	glb_root.free()

	var unit_script := ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script
	var root := Node3D.new()
	root.name = "AntiAir"
	root.set_script(unit_script)
	root.set("unit_role", "antiair")

	var mesh_node := MeshInstance3D.new()
	mesh_node.name = "Mesh"
	mesh_node.mesh = ResourceLoader.load(MESH_BASE_OUT) as Mesh
	root.add_child(mesh_node)
	mesh_node.owner = root

	var turret_node := MeshInstance3D.new()
	turret_node.name = "AnimTurret"
	turret_node.position = turret_pos
	turret_node.mesh = ResourceLoader.load(MESH_TURRET_OUT) as Mesh
	root.add_child(turret_node)
	turret_node.owner = root

	var optic_light := OmniLight3D.new()
	optic_light.name = "AntiAirOpticLight"
	optic_light.position = Vector3(0.0, 0.88, 0.0)
	optic_light.light_energy = 1.25
	optic_light.light_volumetric_fog_energy = 0.50
	optic_light.omni_range = 3.8
	optic_light.omni_attenuation = 1.45
	optic_light.shadow_enabled = false
	root.add_child(optic_light)
	optic_light.owner = root

	var packed := PackedScene.new()
	var pack_err := packed.pack(root)
	if pack_err != OK:
		push_error("PackedScene.pack failed for AntiAir (err=%d)" % int(pack_err))
		root.free()
		quit(1)
		return
	var save_err := ResourceSaver.save(packed, SCENE_OUT)
	root.free()
	if save_err != OK:
		push_error("ResourceSaver.save failed for %s (err=%d)" % [SCENE_OUT, int(save_err)])
		quit(1)
		return
	print("[IMPORT_AA] Saved %s (AnimTurret pos=%s)" % [SCENE_OUT, str(turret_pos)])
	quit(0)
