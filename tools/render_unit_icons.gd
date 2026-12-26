extends SceneTree

const UNIT_PATHS := {
	1: "res://scenes/units/Bomb.tscn",
	2: "res://scenes/units/Repair.tscn",
	3: "res://scenes/units/Bridge.tscn",
	4: "res://scenes/units/Spike.tscn",
	5: "res://scenes/units/Reclaim.tscn",
	6: "res://scenes/units/Mine.tscn",
	7: "res://scenes/units/Cluster.tscn",
	8: "res://scenes/units/AntiAir.tscn",
	9: "res://scenes/units/Tower.tscn",
	10: "res://scenes/units/Emp.tscn",
	11: "res://scenes/units/Balloon.tscn",
	12: "res://scenes/units/Crawler.tscn",
	13: "res://scenes/units/Missile.tscn",
	14: "res://scenes/units/Virus.tscn",
	15: "res://scenes/units/Collector.tscn",
	16: "res://scenes/units/Shield.tscn",
	17: "res://scenes/units/Offense.tscn",
	18: "res://scenes/units/Hub.tscn",
	19: "res://scenes/units/Flare.tscn",
	20: "res://scenes/units/Thumper.tscn",
	21: "res://scenes/units/Pylon.tscn",
	22: "res://scenes/units/Capacitor.tscn",
	23: "res://scenes/units/DroneBay.tscn",
	24: "res://scenes/units/Tsar.tscn",
	25: "res://scenes/units/Leech.tscn",
	26: "res://scenes/units/Mortar.tscn",
	"collector_geo": "res://scenes/units/CollectorGeothermal.tscn",
	"1_ironworks": "res://scenes/units/BombIronworks.tscn",
	"2_ironworks": "res://scenes/units/RepairIronworks.tscn",
	"3_ironworks": "res://scenes/units/BridgeIronworks.tscn",
	"4_ironworks": "res://scenes/units/SpikeIronworks.tscn",
	"5_ironworks": "res://scenes/units/ReclaimIronworks.tscn",
	"6_ironworks": "res://scenes/units/MineIronworks.tscn",
	"7_ironworks": "res://scenes/units/ClusterIronworks.tscn",
	"8_ironworks": "res://scenes/units/AntiAirIronworks.tscn",
	"9_ironworks": "res://scenes/units/TowerIronworks.tscn",
	"10_ironworks": "res://scenes/units/EmpIronworks.tscn",
	"11_ironworks": "res://scenes/units/BalloonIronworks.tscn",
	"12_ironworks": "res://scenes/units/CrawlerIronworks.tscn",
	"13_ironworks": "res://scenes/units/MissileIronworks.tscn",
	"14_ironworks": "res://scenes/units/VirusIronworks.tscn",
	"15_ironworks": "res://scenes/units/CollectorIronworks.tscn",
	"16_ironworks": "res://scenes/units/ShieldIronworks.tscn",
	"17_ironworks": "res://scenes/units/OffenseIronworks.tscn",
	"18_ironworks": "res://scenes/units/HubIronworks.tscn",
	"19_ironworks": "res://scenes/units/FlareIronworks.tscn",
	"20_ironworks": "res://scenes/units/ThumperIronworks.tscn",
	"21_ironworks": "res://scenes/units/PylonIronworks.tscn",
	"22_ironworks": "res://scenes/units/CapacitorIronworks.tscn",
	"23_ironworks": "res://scenes/units/DroneBayIronworks.tscn",
	"24_ironworks": "res://scenes/units/TsarIronworks.tscn",
	"25_ironworks": "res://scenes/units/LeechIronworks.tscn",
	"26_ironworks": "res://scenes/units/MortarIronworks.tscn",
	"collector_geo_ironworks": "res://scenes/units/CollectorGeothermalIronworks.tscn",
	"redundancy_hub_biosphere": "res://scenes/units/RedundancyHubBiosphere.tscn",
	"redundancy_hub_ironworks": "res://scenes/units/RedundancyHubIronworks.tscn",
}

var _vp: SubViewport
var _env: Environment
var _pivot: Node3D
var _keys: Array = []
var _idx: int = 0
var _step: int = 0
var _img_black: Image


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/icons/units"))
	RenderingServer.set_default_clear_color(Color(0.0, 0.0, 0.0, 0.0))
	_keys = UNIT_PATHS.keys()
	_keys.sort_custom(func(a, b): return str(a) < str(b))

	_vp = SubViewport.new()
	_vp.size = Vector2i(256, 256)
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.0, 0.0, 0.0, 1.0)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.46, 0.54, 0.66, 1.0)
	_env.ambient_light_energy = 0.72
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = _env
	_vp.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_energy = 2.4
	sun.light_color = Color(0.98, 0.98, 1.0)
	_vp.add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-24.0, -138.0, 0.0)
	rim.light_energy = 1.05
	rim.light_color = Color(0.50, 0.78, 1.0)
	_vp.add_child(rim)

	var cam := Camera3D.new()
	cam.fov = 34.0
	cam.near = 0.1
	cam.far = 80.0
	_vp.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 2.45, 5.25), Vector3(0.0, 0.56, 0.0), Vector3.UP)

	_pivot = Node3D.new()
	_pivot.rotation.y = 0.55
	_vp.add_child(_pivot)


func _process(_delta: float) -> bool:
	if _idx >= _keys.size():
		print("[ICON_GEN] Complete! Rendered %d transparent unit icons." % _keys.size())
		quit(0)
		return true

	var key = _keys[_idx]
	var ut: int = int(key) if typeof(key) == TYPE_INT else -1
	var scale_ut: int = ut
	if scale_ut < 0:
		var prefix: String = str(key).split("_")[0]
		if prefix.is_valid_int():
			scale_ut = int(prefix)
	if _step == 0:
		for c in _pivot.get_children():
			_pivot.remove_child(c)
			c.queue_free()
		var packed: PackedScene = load(UNIT_PATHS[key]) as PackedScene
		var inst := packed.instantiate() as Node3D
		_pivot.add_child(inst)
		_strip_lights(inst)
		var sc: float = 1.35 if scale_ut in [1, 2, 4, 5, 6, 7, 10, 13, 14, 19, 20, 24, 25] else 0.95
		if str(key).begins_with("redundancy_hub"):
			sc = 0.72
		inst.scale = Vector3.ONE * sc
		if inst.has_method("apply_team_color"):
			inst.apply_team_color(Color(0.20, 0.72, 0.48, 1.0))
		inst.set_process(false)
		_strip_lights(inst)
		_tame_icon_emissives(inst)
		_env.background_color = Color(0.0, 0.0, 0.0, 1.0)
		_step = 1
		return false

	if _step < 3:
		_step += 1
		return false

	if _step == 3:
		_img_black = _vp.get_texture().get_image()
		_env.background_color = Color(1.0, 1.0, 1.0, 1.0)
		_step = 4
		return false

	if _step < 6:
		_step += 1
		return false

	var img_white: Image = _vp.get_texture().get_image()
	var img: Image = _extract_alpha_diff(_img_black, img_white)
	var cropped: Image = _tight_crop_and_fit(img, 128)
	var fname: String = ("unit_%d.png" % ut) if ut >= 0 else ("unit_%s.png" % str(key))
	var out_path: String = ProjectSettings.globalize_path("res://assets/icons/units/%s" % fname)
	cropped.save_png(out_path)
	print("[ICON_GEN] Saved %s (top-left alpha=%.2f)" % [fname, cropped.get_pixel(0, 0).a])
	_idx += 1
	_step = 0
	return false


func _extract_alpha_diff(img_b: Image, img_w: Image) -> Image:
	var w: int = img_b.get_width()
	var h: int = img_b.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var cb: Color = img_b.get_pixel(x, y)
			var cw: Color = img_w.get_pixel(x, y)
			var diff: float = ((cw.r - cb.r) + (cw.g - cb.g) + (cw.b - cb.b)) / 3.0
			var a: float = clampf(1.0 - diff, 0.0, 1.0)
			if a <= 0.03:
				out.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
			else:
				var inv_a: float = 1.0 / a
				var r: float = clampf(cb.r * inv_a, 0.0, 1.0)
				var g: float = clampf(cb.g * inv_a, 0.0, 1.0)
				var b: float = clampf(cb.b * inv_a, 0.0, 1.0)
				out.set_pixel(x, y, Color(r, g, b, a))
	return out


func _tight_crop_and_fit(src: Image, out_sz: int) -> Image:
	var w: int = src.get_width()
	var h: int = src.get_height()
	var min_x: int = w
	var min_y: int = h
	var max_x: int = -1
	var max_y: int = -1
	for y in range(h):
		for x in range(w):
			if src.get_pixel(x, y).a > 0.04:
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	if max_x < min_x or max_y < min_y:
		var empty := Image.create(out_sz, out_sz, false, Image.FORMAT_RGBA8)
		return empty
	var bw: int = max_x - min_x + 1
	var bh: int = max_y - min_y + 1
	var side: int = maxi(bw, bh)
	var pad: int = maxi(2, int(round(float(side) * 0.03)))
	var sq: int = side + pad * 2
	var cx: int = (min_x + max_x) / 2
	var cy: int = (min_y + max_y) / 2
	var ox: int = cx - sq / 2
	var oy: int = cy - sq / 2
	var canvas := Image.create(sq, sq, false, Image.FORMAT_RGBA8)
	canvas.blit_rect(src, Rect2i(0, 0, w, h), Vector2i(-ox, -oy))
	canvas.resize(out_sz, out_sz, Image.INTERPOLATE_LANCZOS)
	return canvas


func _strip_lights(node: Node) -> void:
	for c in node.get_children():
		if c is Light3D:
			c.visible = false
		if c is MeshInstance3D:
			if not (c.name in ["Mesh", "AnimSpinner", "AnimTurret", "AnimPiston", "FlareCore"]):
				c.visible = false
		_strip_lights(c)


func _tame_icon_emissives(node: Node) -> void:
	for c in node.get_children():
		if c is MeshInstance3D and c.mesh != null:
			var mi := c as MeshInstance3D
			for i in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(i)
				if mat is StandardMaterial3D and (mat as StandardMaterial3D).emission_enabled:
					var sm := mat as StandardMaterial3D
					sm.emission_energy_multiplier = minf(sm.emission_energy_multiplier, 1.45)
		_tame_icon_emissives(c)
