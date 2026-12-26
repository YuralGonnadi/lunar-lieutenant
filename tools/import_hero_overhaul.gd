extends SceneTree

## Imports ALL 31 hero-overhaul Blender .glb models (29 legacy faction models across
## Solstice Biosphere + Vulcan Ironworks, plus 2 brand-new 10E Redundancy Hub Citadels)
## into native Godot ArrayMesh .tres files bound to shared PBR materials, and packs
## clean editable scenes under res://scenes/units/*.tscn.
##
## SAFETY: Touches ONLY these 31 models. Never overwrites already-hero models
## (CoreBiosphere, Hub, CoreIronworks, HubIronworks, AntiAir, Offense, Mortar, Shield,
## DroneBayIronworks, Crawler, Tower, Pylon, Repair, Thumper, Bomb, Flare).
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --headless --path . --script res://tools/import_hero_overhaul.gd

const MAT_DIR := "res://assets/meshes/materials"
const MESH_DIR := "res://assets/meshes"
const SCENE_DIR := "res://scenes/units"
const UNIT_VISUAL_SCRIPT := "res://scripts/UnitVisual.gd"


func _load_shared_materials() -> Dictionary:
	var mats := {}
	var names := [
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
	for n in names:
		var path := "%s/%s.tres" % [MAT_DIR, n]
		if ResourceLoader.exists(path):
			var m := ResourceLoader.load(path) as Material
			if m != null:
				mats[n] = m
				continue
		push_warning("[IMPORT_OVERHAUL] Missing shared material: %s" % path)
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
		push_error("[IMPORT_OVERHAUL] Failed saving ArrayMesh %s (err=%d)" % [out_res_path, int(err)])
	return total_tris


func _import_entry(spec: Dictionary, mats: Dictionary, unit_script: Script) -> bool:
	var glb_path := "res://assets/models/%s.glb" % String(spec["glb"])
	var abs_glb := ProjectSettings.globalize_path(glb_path)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_glb, state)
	if err != OK:
		push_error("[IMPORT_OVERHAUL] GLTFDocument failed %s (err=%d)" % [abs_glb, int(err)])
		return false
	var scene_root := doc.generate_scene(state)
	if scene_root == null:
		push_error("[IMPORT_OVERHAUL] generate_scene returned null for %s" % abs_glb)
		return false

	var body_mi := _find_mesh_node(scene_root, "Mesh")
	if body_mi == null or body_mi.mesh == null:
		push_error("[IMPORT_OVERHAUL] Missing Mesh node in %s" % glb_path)
		scene_root.free()
		return false

	var mesh_stem := String(spec["mesh"])
	var body_path := "%s/%s.tres" % [MESH_DIR, mesh_stem]
	var tris := _save_rebound_mesh(body_mi.mesh as ArrayMesh, body_path, mats)

	var root := Node3D.new()
	root.name = String(spec["scene"])
	root.set_script(unit_script)
	root.set("unit_role", String(spec["role"]))
	root.set("armor_style", String(spec["style"]))

	var body := MeshInstance3D.new()
	body.name = "Mesh"
	body.mesh = ResourceLoader.load(body_path) as Mesh
	root.add_child(body)
	body.owner = root

	var extra_parts := []
	for pair in [["AnimSpinner", "spinner"], ["AnimPiston", "piston"], ["AnimTurret", "turret"], ["VirusBug", "bug"]]:
		var node_name := String(pair[0])
		var suf := String(pair[1])
		var part_mi := _find_mesh_node(scene_root, node_name)
		if part_mi != null and part_mi.mesh != null:
			var part_path := "%s/%s_%s.tres" % [MESH_DIR, mesh_stem, suf]
			var ptris := _save_rebound_mesh(part_mi.mesh as ArrayMesh, part_path, mats)
			tris += ptris
			var inst := MeshInstance3D.new()
			inst.name = node_name
			inst.position = part_mi.position
			inst.mesh = ResourceLoader.load(part_path) as Mesh
			root.add_child(inst)
			inst.owner = root
			extra_parts.append(node_name)

	if spec.has("light_name"):
		var l := OmniLight3D.new()
		l.name = String(spec["light_name"])
		l.position = Vector3(0.0, float(spec["light_y"]), 0.0)
		l.omni_range = float(spec["light_range"])
		l.omni_attenuation = 1.45
		l.light_energy = float(spec["light_energy"])
		l.light_volumetric_fog_energy = 0.55
		l.shadow_enabled = false
		root.add_child(l)
		l.owner = root

	var packed := PackedScene.new()
	err = packed.pack(root)
	var out_scene := "%s/%s.tscn" % [SCENE_DIR, String(spec["scene"])]
	if err == OK:
		err = ResourceSaver.save(packed, out_scene)
	root.free()
	scene_root.free()
	if err != OK:
		push_error("[IMPORT_OVERHAUL] Failed saving scene %s (err=%d)" % [out_scene, int(err)])
		return false

	print("[IMPORT_OVERHAUL] %-30s tris=%6d parts=%s" % [String(spec["scene"]) + ".tscn", tris, str(extra_parts)])
	return true


func _init() -> void:
	var mats := _load_shared_materials()
	var unit_script := ResourceLoader.load(UNIT_VISUAL_SCRIPT) as Script
	if unit_script == null:
		push_error("[IMPORT_OVERHAUL] Cannot load UnitVisual.gd")
		quit(1)
		return

	var specs := [
		# --- WAVE 1: Collectors & Biosphere Drone Bay (5) ---
		{"glb": "collector_biosphere",     "mesh": "collector",                      "scene": "Collector",                    "role": "collector",  "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.90, "light_range": 4.8, "light_energy": 1.45},
		{"glb": "collector_ironworks",     "mesh": "collector_ironworks",            "scene": "CollectorIronworks",           "role": "collector",  "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.68, "light_range": 4.8, "light_energy": 1.45},
		{"glb": "collector_geo_biosphere", "mesh": "collector_geothermal",           "scene": "CollectorGeothermal",          "role": "collector",  "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.45, "light_range": 4.8, "light_energy": 1.50},
		{"glb": "collector_geo_ironworks", "mesh": "collector_geothermal_ironworks", "scene": "CollectorGeothermalIronworks", "role": "collector",  "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.45, "light_range": 4.8, "light_energy": 1.50},
		{"glb": "drone_bay_biosphere",     "mesh": "drone_bay",                      "scene": "DroneBay",                     "role": "support",    "style": "biosphere", "light_name": "DomeInteriorLight", "light_y": 0.48, "light_range": 3.8, "light_energy": 1.30},

		# --- WAVE 2: Capacitors, Bridges, Balloons, Mines (8) ---
		{"glb": "capacitor_biosphere",     "mesh": "capacitor",                      "scene": "Capacitor",                    "role": "support",    "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.80, "light_range": 4.4, "light_energy": 1.50},
		{"glb": "capacitor_ironworks",     "mesh": "capacitor_ironworks",            "scene": "CapacitorIronworks",           "role": "support",    "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.80, "light_range": 4.4, "light_energy": 1.50},
		{"glb": "bridge_biosphere",        "mesh": "bridge",                         "scene": "Bridge",                       "role": "support",    "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.40, "light_range": 3.0, "light_energy": 0.85},
		{"glb": "bridge_ironworks",        "mesh": "bridge_ironworks",               "scene": "BridgeIronworks",              "role": "support",    "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.40, "light_range": 3.0, "light_energy": 0.85},
		{"glb": "balloon_biosphere",       "mesh": "scout",                          "scene": "Balloon",                      "role": "balloon",    "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.42, "light_range": 4.2, "light_energy": 1.15},
		{"glb": "balloon_ironworks",       "mesh": "scout_ironworks",                "scene": "BalloonIronworks",             "role": "balloon",    "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.42, "light_range": 4.2, "light_energy": 1.15},
		{"glb": "mine_biosphere",          "mesh": "mine",                           "scene": "Mine",                         "role": "mine",       "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.34, "light_range": 2.6, "light_energy": 0.95},
		{"glb": "mine_ironworks",          "mesh": "mine_ironworks",                 "scene": "MineIronworks",                "role": "mine",       "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.34, "light_range": 2.6, "light_energy": 0.95},

		# --- WAVE 3: Cluster, Missile, Spike, EMP (8) ---
		{"glb": "cluster_biosphere",       "mesh": "cluster",                        "scene": "Cluster",                      "role": "projectile", "style": "biosphere"},
		{"glb": "cluster_ironworks",       "mesh": "cluster_ironworks",              "scene": "ClusterIronworks",             "role": "projectile", "style": "ironworks"},
		{"glb": "missile_biosphere",       "mesh": "missile",                        "scene": "Missile",                      "role": "projectile", "style": "biosphere", "light_name": "CalibratedGlow", "light_y": -0.52, "light_range": 3.5, "light_energy": 1.25},
		{"glb": "missile_ironworks",       "mesh": "missile_ironworks",              "scene": "MissileIronworks",             "role": "projectile", "style": "ironworks", "light_name": "CalibratedGlow", "light_y": -0.52, "light_range": 3.5, "light_energy": 1.25},
		{"glb": "spike_biosphere",         "mesh": "spike",                          "scene": "Spike",                        "role": "projectile", "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.0,  "light_range": 4.2, "light_energy": 1.55},
		{"glb": "spike_ironworks",         "mesh": "spike_ironworks",                "scene": "SpikeIronworks",               "role": "projectile", "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.0,  "light_range": 4.2, "light_energy": 1.55},
		{"glb": "emp_biosphere",           "mesh": "emp",                            "scene": "Emp",                          "role": "projectile", "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.0,  "light_range": 3.8, "light_energy": 1.35},
		{"glb": "emp_ironworks",           "mesh": "emp_ironworks",                  "scene": "EmpIronworks",                 "role": "projectile", "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.0,  "light_range": 3.8, "light_energy": 1.35},

		# --- WAVE 4: Tsar, Virus, Leech, Reclaim (8) ---
		{"glb": "tsar_biosphere",          "mesh": "bunker_buster",                  "scene": "Tsar",                         "role": "projectile", "style": "biosphere", "light_name": "CalibratedGlow", "light_y": -0.55, "light_range": 4.4, "light_energy": 1.45},
		{"glb": "tsar_ironworks",          "mesh": "bunker_buster_ironworks",        "scene": "TsarIronworks",                "role": "projectile", "style": "ironworks", "light_name": "CalibratedGlow", "light_y": -0.55, "light_range": 4.4, "light_energy": 1.45},
		{"glb": "virus_biosphere",         "mesh": "virus",                          "scene": "Virus",                        "role": "projectile", "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.0,  "light_range": 3.4, "light_energy": 1.20},
		{"glb": "virus_ironworks",         "mesh": "virus_ironworks",                "scene": "VirusIronworks",               "role": "projectile", "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.0,  "light_range": 3.4, "light_energy": 1.20},
		{"glb": "leech_biosphere",         "mesh": "leech",                          "scene": "Leech",                        "role": "projectile", "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.45, "light_range": 3.2, "light_energy": 1.15},
		{"glb": "leech_ironworks",         "mesh": "leech_ironworks",                "scene": "LeechIronworks",               "role": "projectile", "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.45, "light_range": 3.2, "light_energy": 1.15},
		{"glb": "reclaim_biosphere",       "mesh": "reclaim",                        "scene": "Reclaim",                      "role": "projectile", "style": "biosphere", "light_name": "CalibratedGlow", "light_y": 0.26, "light_range": 3.0, "light_energy": 1.05},
		{"glb": "reclaim_ironworks",       "mesh": "reclaim_ironworks",              "scene": "ReclaimIronworks",             "role": "projectile", "style": "ironworks", "light_name": "CalibratedGlow", "light_y": 0.26, "light_range": 3.0, "light_energy": 1.05},

		# --- WAVE 5: Brand-New 10E Redundancy Hub Citadels (2) ---
		{"glb": "redundancy_hub_biosphere", "mesh": "redundancy_hub_biosphere",      "scene": "RedundancyHubBiosphere",       "role": "core",       "style": "biosphere", "light_name": "DomeInteriorLight", "light_y": 1.55, "light_range": 4.4, "light_energy": 1.65},
		{"glb": "redundancy_hub_ironworks", "mesh": "redundancy_hub_ironworks",      "scene": "RedundancyHubIronworks",       "role": "core",       "style": "ironworks", "light_name": "ReactorWellLight",  "light_y": 0.98, "light_range": 4.6, "light_energy": 1.85},
	]

	var only_set: Dictionary = {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			for tok in arg.substr(7).split(","):
				var t := tok.strip_edges()
				if not t.is_empty():
					only_set[t] = true

	var ok_count := 0
	var target_count := 0
	for s in specs:
		if not only_set.is_empty() and not only_set.has(String(s["glb"])):
			continue
		target_count += 1
		if _import_entry(s, mats, unit_script):
			ok_count += 1
		else:
			quit(1)
			return

	print("[IMPORT_OVERHAUL] SUCCESS: Imported all %d/%d hero models into Godot .tres & .tscn!" % [ok_count, target_count])
	quit(0)
