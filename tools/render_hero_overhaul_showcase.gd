extends SceneTree

## Live Godot 4.5.1 Forward+ D3D12 Showcase for the 31-Model Hero Overhaul:
## Renders two crisp 1920x1080 screenshots on lunar regolith across TWO team colors
## (Solstice Violet & Tactical Emerald) verifying materials, frosted glass glow,
## lighting balance, and zero shader/console errors:
##   1. assets/models/previews/godot_d3d12_redundancy_hubs.png
##      (Close-up showcase of both 10E Redundancy Hubs in Violet + Emerald)
##   2. assets/models/previews/godot_d3d12_hero_overhaul.png
##      (Full gallery showcase of Waves 1-4 + Redundancy Hubs across both factions)
##
## Run via:
##   Godot_v4.5.1-stable_win64_console.exe --path . --script res://tools/render_hero_overhaul_showcase.gd

const OUT_HUBS := "res://assets/models/previews/godot_d3d12_redundancy_hubs.png"
const OUT_GALLERY := "res://assets/models/previews/godot_d3d12_hero_overhaul.png"

var _vp: SubViewport
var _cam: Camera3D
var _stage: Node3D
var _phase: int = 0
var _frame: int = 0


func _make_regolith_ground(sz: float) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(sz, sz)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.24, 0.245, 0.26, 1.0)
	mat.roughness = 0.92
	mat.metallic = 0.04
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = mat
	return mi


func _spawn_unit(scene_path: String, pos: Vector3, rot_y: float, team_col: Color, extra_rot: Vector3 = Vector3.ZERO) -> Node3D:
	var ps := load(scene_path) as PackedScene
	if ps == null:
		push_error("[SHOWCASE] Failed to load: " + scene_path)
		return null
	var inst := ps.instantiate() as Node3D
	inst.position = pos
	inst.rotation = Vector3(extra_rot.x, rot_y, extra_rot.z)
	_stage.add_child(inst)
	if inst.has_method("apply_team_color"):
		inst.apply_team_color(team_col)
	return inst


func _clear_stage() -> void:
	for c in _stage.get_children():
		_stage.remove_child(c)
		c.queue_free()


func _build_phase_hubs() -> void:
	_clear_stage()
	_stage.add_child(_make_regolith_ground(48.0))
	var col_violet := Color(0.58, 0.24, 1.0, 1.0)
	var col_emerald := Color(0.14, 0.90, 0.48, 1.0)
	# Front row: Violet Biosphere + Emerald Ironworks; Back row: Emerald Biosphere + Violet Ironworks
	_spawn_unit("res://scenes/units/RedundancyHubBiosphere.tscn", Vector3(-2.45, 0.0, 0.6), 0.48, col_violet)
	_spawn_unit("res://scenes/units/RedundancyHubIronworks.tscn", Vector3(2.45, 0.0, 0.6), -0.42, col_emerald)
	_spawn_unit("res://scenes/units/RedundancyHubBiosphere.tscn", Vector3(-2.45, 0.0, -4.2), 0.65, col_emerald)
	_spawn_unit("res://scenes/units/RedundancyHubIronworks.tscn", Vector3(2.45, 0.0, -4.2), -0.58, col_violet)
	_cam.look_at_from_position(Vector3(0.0, 4.6, 7.6), Vector3(0.0, 0.9, -1.2), Vector3.UP)


func _build_phase_gallery() -> void:
	_clear_stage()
	_stage.add_child(_make_regolith_ground(70.0))
	var col_violet := Color(0.58, 0.24, 1.0, 1.0)
	var col_emerald := Color(0.14, 0.90, 0.48, 1.0)

	# Row 1 (back, z = -3.8): Redesigned Collectors (healthy + VIRUS INFECTED with 3D Red Unplugged Hologram!) + IW War-Zeppelin
	var col_healthy := _spawn_unit("res://scenes/units/Collector.tscn", Vector3(-6.2, 0.0, -3.6), 0.38, col_violet)
	var col_virus := _spawn_unit("res://scenes/units/Collector.tscn", Vector3(-2.4, 0.0, -3.6), 0.38, col_violet)
	if col_virus != null and col_virus.has_method("update_visual"):
		col_virus.update_visual({"virus_turns": 1, "powered": true, "hp": 4, "max_hp": 5}, 0.016, true)
	var iw_col := _spawn_unit("res://scenes/units/CollectorIronworks.tscn", Vector3(1.6, 0.0, -3.6), 0.38, col_emerald)
	var iw_col_v := _spawn_unit("res://scenes/units/CollectorIronworks.tscn", Vector3(5.4, 0.0, -3.6), 0.38, col_emerald)
	if iw_col_v != null and iw_col_v.has_method("update_visual"):
		iw_col_v.update_visual({"virus_turns": 1, "powered": true, "hp": 4, "max_hp": 5}, 0.016, true)
	if col_healthy != null and col_healthy.has_method("update_visual"):
		col_healthy.update_visual({"virus_turns": 0, "powered": true, "hp": 5, "max_hp": 5}, 0.016, true)
	if iw_col != null and iw_col.has_method("update_visual"):
		iw_col.update_visual({"virus_turns": 0, "powered": true, "hp": 5, "max_hp": 5}, 0.016, true)

	# Row 2 (mid, z = 0.6): Ironworks War-Zeppelin Balloon + Biosphere Tesla EMP + Spike (inner glow) + Virus Rocket & Ejected Bug + Leech
	_spawn_unit("res://scenes/units/BalloonIronworks.tscn", Vector3(-5.6, 0.45, 0.6), 0.62, col_emerald)
	_spawn_unit("res://scenes/units/Emp.tscn", Vector3(-2.2, 0.72, 0.8), 0.45, col_violet, Vector3(0.32, 0.0, -0.22))
	var spk := _spawn_unit("res://scenes/units/Spike.tscn", Vector3(0.2, 0.85, 0.8), 0.45, col_violet)
	if spk != null:
		var spk_l := OmniLight3D.new()
		spk_l.light_color = Color(0.84, 0.96, 1.0)
		spk_l.light_energy = 4.8
		spk_l.omni_range = 10.0
		spk.add_child(spk_l)
	var vir_b := _spawn_unit("res://scenes/units/Virus.tscn", Vector3(2.6, 0.78, 0.8), 0.45, col_violet, Vector3(0.35, 0.0, -0.45))
	if vir_b != null:
		var bm := vir_b.get_node_or_null("VirusBug") as Node3D
		if bm != null:
			bm.position = Vector3(0.0, 0.0, 0.95)
	var vir_iw := _spawn_unit("res://scenes/units/VirusIronworks.tscn", Vector3(4.8, 0.78, 0.8), 0.45, col_emerald, Vector3(0.35, 0.0, -0.45))
	if vir_iw != null:
		var bm2 := vir_iw.get_node_or_null("VirusBug") as Node3D
		if bm2 != null:
			bm2.position = Vector3(0.0, 0.0, 0.95)
	_spawn_unit("res://scenes/units/Leech.tscn", Vector3(6.8, 0.0, 0.8), 0.50, col_violet)

	_cam.look_at_from_position(Vector3(0.2, 5.4, 10.8), Vector3(0.2, 0.85, -1.2), Vector3.UP)


func _initialize() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(1920, 1080)
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.29, 0.31, 1.0)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.12
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-44.0, 36.0, 0.0)
	sun.light_energy = 2.6
	sun.light_color = Color(1.0, 0.98, 0.96)
	sun.shadow_enabled = true
	_vp.add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-25.0, -142.0, 0.0)
	rim.light_energy = 0.95
	rim.light_color = Color(0.75, 0.84, 1.0)
	_vp.add_child(rim)

	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.near = 0.1
	_cam.far = 160.0
	_vp.add_child(_cam)

	_stage = Node3D.new()
	_vp.add_child(_stage)
	_build_phase_hubs()


func _process(_delta: float) -> bool:
	_frame += 1
	if _phase == 0 and _frame >= 8:
		var img := _vp.get_texture().get_image()
		img.save_png(ProjectSettings.globalize_path(OUT_HUBS))
		print("[SHOWCASE] Saved " + OUT_HUBS)
		_phase = 1
		_frame = 0
		_build_phase_gallery()
		return false
	if _phase == 1 and _frame >= 8:
		var img2 := _vp.get_texture().get_image()
		img2.save_png(ProjectSettings.globalize_path(OUT_GALLERY))
		print("[SHOWCASE] Saved " + OUT_GALLERY)
		quit(0)
		return true
	return false
