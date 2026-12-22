extends SceneTree

## Imports Blender-exported Vulcan Ironworks Citadel .glb into native Godot ArrayMesh .tres
## and PBR StandardMaterial3D .tres resources, then updates scenes/units/CoreIronworks.tscn.
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_core_ironworks.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const SCENE_DIR := "res://scenes/units"
const TEX_DIR := "res://assets/textures/lunar_citadel"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"


func _load_tex(fname: String) -> Texture2D:
	var res_path := "%s/%s" % [TEX_DIR, fname]
	if ResourceLoader.exists(res_path):
		var t := ResourceLoader.load(res_path) as Texture2D
		if t != null:
			return t
	var abs_path := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	push_warning("Texture missing: " + res_path)
	return null


func _save_mat(mname: String, mat: Material) -> Material:
	mat.resource_name = mname
	var path := "%s/%s.tres" % [MAT_DIR, mname]
	var err := ResourceSaver.save(mat, path)
	if err != OK:
		push_error("Failed to save material %s (err=%d)" % [path, int(err)])
	var loaded := ResourceLoader.load(path) as Material
	return loaded if loaded != null else mat


func _build_citadel_materials() -> Dictionary:
	var mats := {}
	var alb := _load_tex("citadel_albedo.png")
	var nrm := _load_tex("citadel_normal.png")
	var rgh := _load_tex("citadel_roughness.png")

	# 1. Heavy weathered dark charcoal-gunmetal citadel armor (stays realistic & untinted!)
	var m_armor := StandardMaterial3D.new()
	m_armor.albedo_color = Color(0.94, 0.96, 1.0, 1.0)
	m_armor.metallic = 0.62
	m_armor.roughness = 1.0 if rgh != null else 0.44
	m_armor.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if alb != null:
		m_armor.albedo_texture = alb
	if nrm != null:
		m_armor.normal_enabled = true
		m_armor.normal_texture = nrm
		m_armor.normal_scale = 1.05
	if rgh != null:
		m_armor.roughness_texture = rgh
		m_armor.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mats["mat_citadel_armor"] = _save_mat("mat_citadel_armor", m_armor)

	# Reuse existing calibrated aerospace materials from assets/meshes/materials/
	for shared_name in ["mat_dark_steel", "mat_dome_frame", "mat_accent_team", "mat_3_emissive"]:
		var m := ResourceLoader.load("%s/%s.tres" % [MAT_DIR, shared_name]) as Material
		if m != null:
			mats[shared_name] = m
		else:
			push_warning("Shared material missing: " + shared_name)
	return mats


func _find_mesh_node(root: Node, target_name: String) -> MeshInstance3D:
	if root is MeshInstance3D and root.name == target_name:
		return root as MeshInstance3D
	for c in root.get_children():
		var found := _find_mesh_node(c, target_name)
		if found != null:
			return found
	return null


func _save_rebound_mesh(src: ArrayMesh, out_res_path: String, mats: Dictionary) -> void:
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
	print("[IMPORT_IRONWORKS] Saved %-44s tris=%6d surfaces=%d" % [out_res_path, total_tris, am.get_surface_count()])


func _import_ironworks_unit(glb_res_path: String, body_out: String, spin_out: String,
		scene_name: String, role: String, well_y: float, well_range: float, well_energy: float,
		mats: Dictionary) -> bool:
	var abs_glb := ProjectSettings.globalize_path(glb_res_path)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_glb, state)
	if err != OK:
		push_error("GLTFDocument failed loading %s (err=%d)" % [abs_glb, int(err)])
		return false
	var scene_root := doc.generate_scene(state)
	if scene_root == null:
		push_error("GLTFDocument.generate_scene returned null for " + abs_glb)
		return false

	var body_mi := _find_mesh_node(scene_root, "Mesh")
	var spin_mi := _find_mesh_node(scene_root, "AnimSpinner")
	if body_mi == null or body_mi.mesh == null:
		push_error("Missing Mesh node in " + glb_res_path)
		scene_root.free()
		return false

	_save_rebound_mesh(body_mi.mesh as ArrayMesh, body_out, mats)
	var spin_pos := Vector3(0.0, well_y - 0.20, 0.0)
	if spin_mi != null and spin_mi.mesh != null:
		spin_pos = spin_mi.position
		_save_rebound_mesh(spin_mi.mesh as ArrayMesh, spin_out, mats)
	scene_root.free()

	var unit_script := ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script
	var root := Node3D.new()
	root.name = scene_name
	root.set_script(unit_script)
	root.set("unit_role", role)

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load(body_out) as Mesh
	root.add_child(body)
	body.owner = root

	var spin := MeshInstance3D.new()
	spin.name = "AnimSpinner"
	spin.position = spin_pos
	spin.mesh = ResourceLoader.load(spin_out) as Mesh
	root.add_child(spin)
	spin.owner = root

	var well_l := OmniLight3D.new()
	well_l.name = "ReactorWellLight"
	well_l.position = Vector3(0.0, well_y, 0.0)
	well_l.omni_range = well_range
	well_l.omni_attenuation = 1.40
	well_l.light_energy = well_energy
	well_l.light_volumetric_fog_energy = 0.72
	well_l.shadow_enabled = false
	root.add_child(well_l)
	well_l.owner = root

	var packed := PackedScene.new()
	err = packed.pack(root)
	if err != OK:
		push_error("Failed packing %s.tscn (err=%d)" % [scene_name, int(err)])
		root.free()
		return false
	var out_path := "%s/%s.tscn" % [SCENE_DIR, scene_name]
	err = ResourceSaver.save(packed, out_path)
	root.free()
	if err != OK:
		push_error("Failed saving %s (err=%d)" % [out_path, int(err)])
		return false
	print("[IMPORT_IRONWORKS] Updated %s (AnimSpinner y=%.4f)" % [out_path, spin_pos.y])
	return true


func _init() -> void:
	var mats := _build_citadel_materials()

	if not _import_ironworks_unit(
		"res://assets/models/core_ironworks_citadel.glb",
		"%s/core_ironworks.tres" % MESH_DIR,
		"%s/core_ironworks_spinner.tres" % MESH_DIR,
		"CoreIronworks", "core", 0.94, 4.6, 1.9, mats
	):
		quit(1)
		return

	if not _import_ironworks_unit(
		"res://assets/models/hub_ironworks_citadel.glb",
		"%s/hub_ironworks.tres" % MESH_DIR,
		"%s/hub_ironworks_spinner.tres" % MESH_DIR,
		"HubIronworks", "hub", 0.72, 3.6, 1.45, mats
	):
		quit(1)
		return

	quit(0)
