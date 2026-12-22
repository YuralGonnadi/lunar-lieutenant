extends SceneTree

## Unified importer for all 51 Blender-authored Vulcan Ironworks & Solstice Biosphere models.
## Extracts native ArrayMesh .tres files under res://assets/meshes/ bound to shared materials,
## and packs editable .tscn scenes under res://scenes/units/ with exact UnitVisual contracts.
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_faction_rosters.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const MODEL_DIR := "res://assets/models"
const SCENE_DIR := "res://scenes/units"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"
const SHIELD_DOME_MAT := "res://assets/meshes/materials/mat_shield_dome.tres"
const SHIELD_SPHERE_MESH := "res://assets/meshes/shield_field_sphere.tres"

const MAT_NAMES := [
	"mat_hull_titanium",
	"mat_gold_foil",
	"mat_dome_frame",
	"mat_dark_steel",
	"mat_catwalk_gold",
	"mat_dome_glass",
	"mat_accent_team",
	"mat_3_emissive",
	"mat_citadel_armor",
]

# Entry: [glb_stem, scene_name, mesh_stem, unit_role, light_name, light_pos, light_range, light_energy, extras]
const ROSTER := [
	# Batch 1 — Defense & Heavy Artillery (7)
	["antiair_ironworks", "AntiAirIronworks", "flak_ironworks", "antiair", "AntiAirOpticLight", Vector3(0, 0.88, 0), 3.8, 1.25, ""],
	["offense_biosphere", "Offense", "cannon", "offense", "CalibratedGlow", Vector3(0, 0.92, 0.15), 4.4, 1.35, ""],
	["offense_ironworks", "OffenseIronworks", "cannon_ironworks", "offense", "CalibratedGlow", Vector3(0, 0.92, 0.15), 4.4, 1.35, ""],
	["mortar_biosphere", "Mortar", "mortar_hub", "mortar", "CalibratedGlow", Vector3(0, 0.96, 0.0), 4.4, 1.35, ""],
	["mortar_ironworks", "MortarIronworks", "mortar_hub_ironworks", "mortar", "CalibratedGlow", Vector3(0, 0.96, 0.0), 4.4, 1.35, ""],
	# shield_biosphere is imported via tools/import_shield_biosphere.gd (hero generator + coils + geodesic dome)
	# shield_ironworks is imported via tools/import_shield_ironworks.gd (hero pyramid generator + 6 triangular pylons + geodesic dome)

	# Batch 2 — Infrastructure & Economy (12)
	["tower_biosphere", "Tower", "tower", "tower", "", Vector3.ZERO, 0.0, 0.0, "tower_searchlight"],
	["tower_ironworks", "TowerIronworks", "tower_ironworks", "tower", "", Vector3.ZERO, 0.0, 0.0, "tower_searchlight"],
	["collector_biosphere", "Collector", "collector", "collector", "CalibratedGlow", Vector3(0, 0.85, 0.0), 4.8, 1.50, ""],
	["collector_ironworks", "CollectorIronworks", "collector_ironworks", "collector", "CalibratedGlow", Vector3(0, 0.85, 0.0), 4.8, 1.50, ""],
	["collector_geo_biosphere", "CollectorGeothermal", "collector_geothermal", "collector", "CalibratedGlow", Vector3(0, 0.82, 0.0), 5.0, 1.60, ""],
	["collector_geo_ironworks", "CollectorGeothermalIronworks", "collector_geothermal_ironworks", "collector", "CalibratedGlow", Vector3(0, 0.82, 0.0), 5.0, 1.60, ""],
	["pylon_biosphere", "Pylon", "pylon", "pylon", "CalibratedGlow", Vector3(0, 1.52, 0.0), 5.2, 1.85, ""],
	["pylon_ironworks", "PylonIronworks", "pylon_ironworks", "pylon", "CalibratedGlow", Vector3(0, 1.52, 0.0), 5.2, 1.85, ""],
	["capacitor_biosphere", "Capacitor", "capacitor", "capacitor", "CalibratedGlow", Vector3(0, 0.82, 0.0), 4.6, 1.45, ""],
	["capacitor_ironworks", "CapacitorIronworks", "capacitor_ironworks", "capacitor", "CalibratedGlow", Vector3(0, 0.82, 0.0), 4.6, 1.45, ""],
	["drone_bay_biosphere", "DroneBay", "drone_bay", "drone_bay", "CalibratedGlow", Vector3(0, 0.68, 0.0), 4.4, 1.35, ""],
	["drone_bay_ironworks", "DroneBayIronworks", "drone_bay_ironworks", "drone_bay", "CalibratedGlow", Vector3(0, 0.68, 0.0), 4.4, 1.35, ""],

	# Batch 3 — Deployables & Mobile (8)
	["bridge_biosphere", "Bridge", "bridge", "bridge", "CalibratedGlow", Vector3(0, 0.36, 0.0), 3.4, 0.85, ""],
	["bridge_ironworks", "BridgeIronworks", "bridge_ironworks", "bridge", "CalibratedGlow", Vector3(0, 0.36, 0.0), 3.4, 0.85, ""],
	["mine_biosphere", "Mine", "mine", "mine", "CalibratedGlow", Vector3(0, 0.34, 0.0), 2.4, 0.72, ""],
	["mine_ironworks", "MineIronworks", "mine_ironworks", "mine", "CalibratedGlow", Vector3(0, 0.34, 0.0), 2.4, 0.72, ""],
	["balloon_biosphere", "Balloon", "scout", "balloon", "CalibratedGlow", Vector3(0, -0.52, 0.0), 4.8, 1.25, ""],
	["balloon_ironworks", "BalloonIronworks", "scout_ironworks", "balloon", "CalibratedGlow", Vector3(0, -0.52, 0.0), 4.8, 1.25, ""],
	["crawler_biosphere", "Crawler", "crawler", "crawler", "CalibratedGlow", Vector3(0, 0.56, 0.52), 3.2, 0.90, ""],
	["crawler_ironworks", "CrawlerIronworks", "crawler_ironworks", "crawler", "CalibratedGlow", Vector3(0, 0.56, 0.52), 3.2, 0.90, ""],

	# Batch 4 — Biosphere Ordnance (12)
	["bomb_biosphere", "Bomb", "shell", "projectile", "", Vector3.ZERO, 0.0, 0.0, ""],
	["repair_biosphere", "Repair", "repair", "projectile", "CalibratedGlow", Vector3(0, 0.08, 0.0), 2.6, 0.90, ""],
	["spike_biosphere", "Spike", "spike", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 6.2, 2.00, ""],
	["reclaim_biosphere", "Reclaim", "reclaim", "projectile", "CalibratedGlow", Vector3(0, 0.18, 0.0), 2.6, 0.90, ""],
	["cluster_biosphere", "Cluster", "cluster", "projectile", "", Vector3.ZERO, 0.0, 0.0, ""],
	["emp_biosphere", "Emp", "emp", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 3.8, 1.35, ""],
	["missile_biosphere", "Missile", "missile", "projectile", "CalibratedGlow", Vector3(0, -0.40, 0.0), 3.5, 1.25, ""],
	["virus_biosphere", "Virus", "virus", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 3.2, 1.15, ""],
	["flare_biosphere", "Flare", "flare", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 6.8, 2.30, ""],
	["thumper_biosphere", "Thumper", "thumper", "projectile", "", Vector3.ZERO, 0.0, 0.0, ""],
	["tsar_biosphere", "Tsar", "bunker_buster", "projectile", "CalibratedGlow", Vector3(0, -0.44, 0.0), 3.6, 1.35, ""],
	["leech_biosphere", "Leech", "leech", "projectile", "CalibratedGlow", Vector3(0, 0.04, 0.0), 3.0, 1.05, ""],

	# Batch 5 — Ironworks Ordnance (12)
	["bomb_ironworks", "BombIronworks", "shell_ironworks", "projectile", "", Vector3.ZERO, 0.0, 0.0, ""],
	["repair_ironworks", "RepairIronworks", "repair_ironworks", "projectile", "CalibratedGlow", Vector3(0, 0.08, 0.0), 2.6, 0.90, ""],
	["spike_ironworks", "SpikeIronworks", "spike_ironworks", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 6.2, 2.00, ""],
	["reclaim_ironworks", "ReclaimIronworks", "reclaim_ironworks", "projectile", "CalibratedGlow", Vector3(0, 0.18, 0.0), 2.6, 0.90, ""],
	["cluster_ironworks", "ClusterIronworks", "cluster_ironworks", "projectile", "", Vector3.ZERO, 0.0, 0.0, ""],
	["emp_ironworks", "EmpIronworks", "emp_ironworks", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 3.8, 1.35, ""],
	["missile_ironworks", "MissileIronworks", "missile_ironworks", "projectile", "CalibratedGlow", Vector3(0, -0.40, 0.0), 3.5, 1.25, ""],
	["virus_ironworks", "VirusIronworks", "virus_ironworks", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 3.2, 1.15, ""],
	["flare_ironworks", "FlareIronworks", "flare_ironworks", "projectile", "CalibratedGlow", Vector3(0, 0.0, 0.0), 6.8, 2.30, ""],
	["thumper_ironworks", "ThumperIronworks", "thumper_ironworks", "projectile", "", Vector3.ZERO, 0.0, 0.0, ""],
	["tsar_ironworks", "TsarIronworks", "bunker_buster_ironworks", "projectile", "CalibratedGlow", Vector3(0, -0.44, 0.0), 3.6, 1.35, ""],
	["leech_ironworks", "LeechIronworks", "leech_ironworks", "projectile", "CalibratedGlow", Vector3(0, 0.04, 0.0), 3.0, 1.05, ""],
]


func _load_shared_materials() -> Dictionary:
	var mats := {}
	for mname in MAT_NAMES:
		var path := "%s/%s.tres" % [MAT_DIR, mname]
		var mat := ResourceLoader.load(path) as Material
		if mat == null:
			push_warning("Missing shared material: " + path)
		else:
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
	return total_tris


func _init() -> void:
	var mats := _load_shared_materials()
	var unit_script := ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script
	var shield_mat := ResourceLoader.load(SHIELD_DOME_MAT) as Material
	var shield_mesh := ResourceLoader.load(SHIELD_SPHERE_MESH) as Mesh

	var ok_count := 0
	var fail_count := 0

	for entry in ROSTER:
		var glb_stem: String = entry[0]
		var scene_name: String = entry[1]
		var mesh_stem: String = entry[2]
		var role: String = entry[3]
		var light_name: String = entry[4]
		var light_pos: Vector3 = entry[5]
		var light_range: float = entry[6]
		var light_energy: float = entry[7]
		var extras: String = entry[8]

		var glb_path := "%s/%s.glb" % [MODEL_DIR, glb_stem]
		var abs_glb := ProjectSettings.globalize_path(glb_path)
		if not FileAccess.file_exists(abs_glb):
			push_error("GLB missing: " + glb_path)
			fail_count += 1
			continue

		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var err := doc.append_from_file(abs_glb, state)
		if err != OK:
			push_error("GLTFDocument failed %s (err=%d)" % [glb_path, int(err)])
			fail_count += 1
			continue
		var glb_root := doc.generate_scene(state)
		if glb_root == null:
			push_error("generate_scene null for " + glb_path)
			fail_count += 1
			continue

		var body_mi := _find_mesh_node(glb_root, "Mesh")
		if body_mi == null or body_mi.mesh == null:
			push_error("Missing Mesh node in " + glb_path)
			glb_root.free()
			fail_count += 1
			continue

		var root := Node3D.new()
		root.name = scene_name
		root.set_script(unit_script)
		root.set("unit_role", role)

		var body_out := "%s/%s.tres" % [MESH_DIR, mesh_stem]
		var total_tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, body_out, mats)
		var mesh_node := MeshInstance3D.new()
		mesh_node.name = "Mesh"
		mesh_node.mesh = ResourceLoader.load(body_out) as Mesh
		root.add_child(mesh_node)
		mesh_node.owner = root

		for part_pair in [["AnimTurret", "_turret"], ["AnimSpinner", "_spinner"], ["AnimPiston", "_piston"]]:
			var pnode_name: String = part_pair[0]
			var psuffix: String = part_pair[1]
			var pmi := _find_mesh_node(glb_root, pnode_name)
			if pmi != null and pmi.mesh != null:
				var pout := "%s/%s%s.tres" % [MESH_DIR, mesh_stem, psuffix]
				total_tris += _save_rebound_mesh(pmi.mesh as ArrayMesh, pout, mats)
				var pnode := MeshInstance3D.new()
				pnode.name = pnode_name
				pnode.position = pmi.position
				pnode.mesh = ResourceLoader.load(pout) as Mesh
				root.add_child(pnode)
				pnode.owner = root

		glb_root.free()

		if not light_name.is_empty():
			var ol := OmniLight3D.new()
			ol.name = light_name
			ol.position = light_pos
			ol.omni_range = light_range
			ol.omni_attenuation = 1.45
			ol.light_energy = light_energy
			ol.light_volumetric_fog_energy = 0.50
			ol.shadow_enabled = false
			root.add_child(ol)
			ol.owner = root

		if extras == "shield_dome" and shield_mesh != null:
			var dome := MeshInstance3D.new()
			dome.name = "ShieldDome"
			dome.mesh = shield_mesh
			dome.scale = Vector3(10.5, 7.56, 10.5)
			dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if shield_mat != null:
				dome.material_override = shield_mat
			root.add_child(dome)
			dome.owner = root
		elif extras == "tower_searchlight":
			var pivot := Node3D.new()
			pivot.name = "SearchlightPivot"
			pivot.position = Vector3(0.0, 1.65, 0.0)
			root.add_child(pivot)
			pivot.owner = root
			var sl := SpotLight3D.new()
			sl.name = "Searchlight"
			sl.position = Vector3(0.0, 0.0, 0.40)
			sl.rotation = Vector3(-0.24, PI, 0.0)
			sl.light_energy = 3.2
			sl.light_volumetric_fog_energy = 1.65
			sl.shadow_enabled = true
			sl.shadow_bias = 0.06
			sl.spot_range = 16.0
			sl.spot_attenuation = 1.2
			sl.spot_angle = 26.0
			sl.spot_angle_attenuation = 0.65
			pivot.add_child(sl)
			sl.owner = root

		var packed := PackedScene.new()
		if packed.pack(root) != OK:
			push_error("pack failed: " + scene_name)
			root.free()
			fail_count += 1
			continue
		var out_scene := "%s/%s.tscn" % [SCENE_DIR, scene_name]
		var serr := ResourceSaver.save(packed, out_scene)
		root.free()
		if serr != OK:
			push_error("save failed: " + out_scene)
			fail_count += 1
			continue
		ok_count += 1
		print("[ROSTER_IMPORT] %-30s tris=%5d role=%s" % [scene_name + ".tscn", total_tris, role])

	print("[ROSTER_IMPORT] COMPLETE: ok=%d fail=%d (total=%d)" % [ok_count, fail_count, ROSTER.size()])
	quit(0 if fail_count == 0 else 1)
