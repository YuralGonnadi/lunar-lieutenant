extends SceneTree

## Imports Blender-exported geodesic lunar hub .glb files into native Godot ArrayMesh .tres
## and PBR StandardMaterial3D .tres resources, then updates CoreBiosphere.tscn & Hub.tscn.
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_lunar_hubs.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const SCENE_DIR := "res://scenes/units"
const TEX_DIR := "res://assets/textures/lunar_hub"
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


func _save_mat(mname: String, mat: StandardMaterial3D) -> StandardMaterial3D:
	mat.resource_name = mname
	var path := "%s/%s.tres" % [MAT_DIR, mname]
	var err := ResourceSaver.save(mat, path)
	if err != OK:
		push_error("Failed to save material %s (err=%d)" % [path, int(err)])
	var loaded := ResourceLoader.load(path) as StandardMaterial3D
	return loaded if loaded != null else mat


func _build_lunar_materials() -> Dictionary:
	var mats := {}
	var hull_alb := _load_tex("hull_albedo.png")
	var hull_nrm := _load_tex("hull_normal.png")
	var hull_rgh := _load_tex("hull_roughness.png")
	var gold_alb := _load_tex("gold_foil_albedo.png")
	var gold_nrm := _load_tex("gold_foil_normal.png")
	var gold_rgh := _load_tex("gold_foil_roughness.png")

	# 1. Weathered NASA titanium-white spacecraft hull plating (stays neutral & realistic!)
	var m_hull := StandardMaterial3D.new()
	m_hull.albedo_color = Color(0.93, 0.94, 0.96, 1.0)
	m_hull.metallic = 0.36
	m_hull.roughness = 1.0 if hull_rgh != null else 0.42
	m_hull.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if hull_alb != null:
		m_hull.albedo_texture = hull_alb
	if hull_nrm != null:
		m_hull.normal_enabled = true
		m_hull.normal_texture = hull_nrm
		m_hull.normal_scale = 0.95
	if hull_rgh != null:
		m_hull.roughness_texture = hull_rgh
		m_hull.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mats["mat_hull_titanium"] = _save_mat("mat_hull_titanium", m_hull)

	# 2. Crinkled Gold Kapton MLI thermal foil insulation blankets
	var m_gold := StandardMaterial3D.new()
	m_gold.albedo_color = Color(1.0, 0.96, 0.88, 1.0)
	m_gold.metallic = 0.90
	m_gold.roughness = 1.0 if gold_rgh != null else 0.28
	m_gold.clearcoat_enabled = true
	m_gold.clearcoat = 0.35
	m_gold.clearcoat_roughness = 0.18
	m_gold.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if gold_alb != null:
		m_gold.albedo_texture = gold_alb
	if gold_nrm != null:
		m_gold.normal_enabled = true
		m_gold.normal_texture = gold_nrm
		m_gold.normal_scale = 1.50
	if gold_rgh != null:
		m_gold.roughness_texture = gold_rgh
		m_gold.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mats["mat_gold_foil"] = _save_mat("mat_gold_foil", m_gold)

	# 3. Geodesic lattice struts & structural clamping rings
	var m_frame := StandardMaterial3D.new()
	m_frame.albedo_color = Color(0.58, 0.61, 0.66, 1.0)
	m_frame.metallic = 0.82
	m_frame.roughness = 0.28
	m_frame.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if hull_nrm != null:
		m_frame.normal_enabled = true
		m_frame.normal_texture = hull_nrm
		m_frame.normal_scale = 0.32
	mats["mat_dome_frame"] = _save_mat("mat_dome_frame", m_frame)

	# 4. Heavy dark steel foundation, docking bellows, airlock hatches & interior deck
	var m_dark := StandardMaterial3D.new()
	m_dark.albedo_color = Color(0.16, 0.17, 0.20, 1.0)
	m_dark.metallic = 0.74
	m_dark.roughness = 0.44
	m_dark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if hull_nrm != null:
		m_dark.normal_enabled = true
		m_dark.normal_texture = hull_nrm
		m_dark.normal_scale = 0.48
	mats["mat_dark_steel"] = _save_mat("mat_dark_steel", m_dark)

	# 5. Industrial ochre-gold catwalks, safety railings & crane markings
	var m_cat := StandardMaterial3D.new()
	m_cat.albedo_color = Color(0.76, 0.56, 0.16, 1.0)
	m_cat.metallic = 0.48
	m_cat.roughness = 0.36
	mats["mat_catwalk_gold"] = _save_mat("mat_catwalk_gold", m_cat)

	# 6. Opaque frosted geodesic canopy glass with soft vague pulsing interior glow
	var glass_sh := ResourceLoader.load("res://shaders/geodesic_frosted_glass.gdshader") as Shader
	if glass_sh != null:
		var m_glass := ShaderMaterial.new()
		m_glass.resource_name = "mat_dome_glass"
		m_glass.shader = glass_sh
		m_glass.set_shader_parameter("u_team_color", Color(0.58, 0.24, 1.0, 1.0))
		m_glass.set_shader_parameter("u_energy_mult", 1.0)
		m_glass.set_shader_parameter("u_surge", 0.0)
		m_glass.set_shader_parameter("u_phase_seed", 0.0)
		m_glass.set_shader_parameter("u_status_mode", 0)
		var gpath := "%s/mat_dome_glass.tres" % MAT_DIR
		ResourceSaver.save(m_glass, gpath)
		var gloaded := ResourceLoader.load(gpath) as Material
		mats["mat_dome_glass"] = gloaded if gloaded != null else m_glass
	else:
		var m_glass_fb := StandardMaterial3D.new()
		m_glass_fb.albedo_color = Color(0.06, 0.06, 0.12, 1.0)
		m_glass_fb.metallic = 0.22
		m_glass_fb.roughness = 0.18
		mats["mat_dome_glass"] = _save_mat("mat_dome_glass", m_glass_fb)

	# 7. Subtle team-colored accent stripes (dynamically tinted by UnitVisual.gd)
	var m_acc := StandardMaterial3D.new()
	m_acc.albedo_color = Color(0.56, 0.24, 0.94, 1.0)
	m_acc.metallic = 0.46
	m_acc.roughness = 0.26
	mats["mat_accent_team"] = _save_mat("mat_accent_team", m_acc)

	# 8. Shared emissive interior core & beacons (dynamically tinted by UnitVisual.gd)
	var m_emis := ResourceLoader.load("%s/mat_3_emissive.tres" % MAT_DIR) as StandardMaterial3D
	if m_emis == null:
		m_emis = StandardMaterial3D.new()
		m_emis.resource_name = "mat_3_emissive"
		m_emis.emission_enabled = true
	mats["mat_3_emissive"] = m_emis
	return mats


func _find_mesh_node(root: Node, target_name: String) -> MeshInstance3D:
	if root is MeshInstance3D and root.name == target_name:
		return root as MeshInstance3D
	for c in root.get_children():
		var found := _find_mesh_node(c, target_name)
		if found != null:
			return found
	return null


func _extract_glb_to_arraymeshes(glb_res_path: String, body_out: String, spin_out: String, mats: Dictionary) -> Dictionary:
	var abs_glb := ProjectSettings.globalize_path(glb_res_path)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_glb, state)
	if err != OK:
		push_error("GLTFDocument failed loading %s (err=%d)" % [abs_glb, int(err)])
		return {}
	var scene_root := doc.generate_scene(state)
	if scene_root == null:
		push_error("GLTFDocument.generate_scene returned null for " + abs_glb)
		return {}

	var body_mi := _find_mesh_node(scene_root, "Mesh")
	var spin_mi := _find_mesh_node(scene_root, "AnimSpinner")
	if body_mi == null or body_mi.mesh == null:
		push_error("Missing Mesh node in " + glb_res_path)
		scene_root.free()
		return {}

	var out_info := {"spin_pos": Vector3.ZERO}
	_save_rebound_mesh(body_mi.mesh as ArrayMesh, body_out, mats)
	if spin_mi != null and spin_mi.mesh != null:
		out_info["spin_pos"] = spin_mi.position
		_save_rebound_mesh(spin_mi.mesh as ArrayMesh, spin_out, mats)

	scene_root.free()
	return out_info


func _save_rebound_mesh(src: ArrayMesh, out_res_path: String, mats: Dictionary) -> void:
	var am := ArrayMesh.new()
	var total_tris := 0
	for s in range(src.get_surface_count()):
		var arr := src.surface_get_arrays(s)
		var orig_mat := src.surface_get_material(s)
		var sname := src.surface_get_name(s)
		var mkey := orig_mat.resource_name if (orig_mat != null and not orig_mat.resource_name.is_empty()) else sname
		# Strip Blender .001 suffixes if any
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
	print("[IMPORT_HUB] Saved %-42s tris=%6d surfaces=%d" % [out_res_path, total_tris, am.get_surface_count()])


func _build_unit_scene(scene_name: String, role: String, body_mesh_path: String, spin_mesh_path: String,
		spin_pos: Vector3, dome_light_y: float, dome_light_range: float, dome_light_energy: float) -> void:
	var unit_script := ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script
	var root := Node3D.new()
	root.name = scene_name
	root.set_script(unit_script)
	root.set("unit_role", role)

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load(body_mesh_path) as Mesh
	root.add_child(body)
	body.owner = root

	var spin := MeshInstance3D.new()
	spin.name = "AnimSpinner"
	spin.position = spin_pos
	spin.mesh = ResourceLoader.load(spin_mesh_path) as Mesh
	root.add_child(spin)
	spin.owner = root

	# Soft team-colored OmniLight inside the geodesic dome casting authentic interior glow onto the hull & regolith
	var dome_l := OmniLight3D.new()
	dome_l.name = "DomeInteriorLight"
	dome_l.position = Vector3(0.0, dome_light_y, 0.0)
	dome_l.omni_range = dome_light_range
	dome_l.omni_attenuation = 1.45
	dome_l.light_energy = dome_light_energy
	dome_l.light_volumetric_fog_energy = 0.60
	dome_l.shadow_enabled = false
	root.add_child(dome_l)
	dome_l.owner = root

	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err != OK:
		push_error("Failed packing scene %s (err=%d)" % [scene_name, int(err)])
		root.free()
		return
	var out_path := "%s/%s.tscn" % [SCENE_DIR, scene_name]
	err = ResourceSaver.save(packed, out_path)
	root.free()
	if err != OK:
		push_error("Failed saving scene %s (err=%d)" % [out_path, int(err)])
		return
	print("[IMPORT_HUB] Updated scene %s (AnimSpinner y=%.4f)" % [out_path, spin_pos.y])


func _init() -> void:
	var mats := _build_lunar_materials()

	# 1. Solstice Biosphere Command Core (7-module geodesic lunar base)
	var core_info := _extract_glb_to_arraymeshes(
		"res://assets/models/core_biosphere_geodesic.glb",
		"%s/core_biosphere.tres" % MESH_DIR,
		"%s/core_biosphere_spinner.tres" % MESH_DIR,
		mats
	)
	if core_info.is_empty():
		quit(1)
		return
	_build_unit_scene(
		"CoreBiosphere", "core",
		"%s/core_biosphere.tres" % MESH_DIR,
		"%s/core_biosphere_spinner.tres" % MESH_DIR,
		core_info["spin_pos"],
		0.72, 4.2, 1.6
	)

	# 2. Auxiliary Outpost Hub (4-module simpler geodesic outpost)
	var hub_info := _extract_glb_to_arraymeshes(
		"res://assets/models/hub_outpost_geodesic.glb",
		"%s/hub.tres" % MESH_DIR,
		"%s/hub_spinner.tres" % MESH_DIR,
		mats
	)
	if hub_info.is_empty():
		quit(1)
		return
	_build_unit_scene(
		"Hub", "hub",
		"%s/hub.tres" % MESH_DIR,
		"%s/hub_spinner.tres" % MESH_DIR,
		hub_info["spin_pos"],
		0.52, 3.2, 1.2
	)

	print("[IMPORT_HUB] Geodesic Command Core & Auxiliary Hub imported cleanly!")
	quit(0)
