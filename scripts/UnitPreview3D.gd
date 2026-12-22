class_name UnitPreview3D
extends SubViewportContainer

## Lightweight live 3D rotating turntable widget matching C++ Renderer3D::renderUnitPreview
## & renderTitleBackdrop (Moon + Citadel for Title, Citadel for Setup, Unit for HUD console).

const CORE_PATHS := [
	"res://scenes/units/CoreIronworks.tscn",
	"res://scenes/units/CoreBiosphere.tscn",
	"res://scenes/units/CoreAetherium.tscn",
	"res://scenes/units/CoreRustbelt.tscn",
]

const HUB_PATHS := [
	"res://scenes/units/HubIronworks.tscn",
	"res://scenes/units/Hub.tscn",
	"res://scenes/units/Hub.tscn",
	"res://scenes/units/Hub.tscn",
]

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
}

const IRONWORKS_UNIT_PATHS := {
	1: "res://scenes/units/BombIronworks.tscn",
	2: "res://scenes/units/RepairIronworks.tscn",
	3: "res://scenes/units/BridgeIronworks.tscn",
	4: "res://scenes/units/SpikeIronworks.tscn",
	5: "res://scenes/units/ReclaimIronworks.tscn",
	6: "res://scenes/units/MineIronworks.tscn",
	7: "res://scenes/units/ClusterIronworks.tscn",
	8: "res://scenes/units/AntiAirIronworks.tscn",
	9: "res://scenes/units/TowerIronworks.tscn",
	10: "res://scenes/units/EmpIronworks.tscn",
	11: "res://scenes/units/BalloonIronworks.tscn",
	12: "res://scenes/units/CrawlerIronworks.tscn",
	13: "res://scenes/units/MissileIronworks.tscn",
	14: "res://scenes/units/VirusIronworks.tscn",
	15: "res://scenes/units/CollectorIronworks.tscn",
	16: "res://scenes/units/ShieldIronworks.tscn",
	17: "res://scenes/units/OffenseIronworks.tscn",
	18: "res://scenes/units/HubIronworks.tscn",
	19: "res://scenes/units/FlareIronworks.tscn",
	20: "res://scenes/units/ThumperIronworks.tscn",
	21: "res://scenes/units/PylonIronworks.tscn",
	22: "res://scenes/units/CapacitorIronworks.tscn",
	23: "res://scenes/units/DroneBayIronworks.tscn",
	24: "res://scenes/units/TsarIronworks.tscn",
	25: "res://scenes/units/LeechIronworks.tscn",
	26: "res://scenes/units/MortarIronworks.tscn",
}
const COLLECTOR_GEO_PATH := "res://scenes/units/CollectorGeothermal.tscn"
const COLLECTOR_GEO_IRONWORKS_PATH := "res://scenes/units/CollectorGeothermalIronworks.tscn"
const MOON_MESH_PATH := "res://assets/meshes/moon_title_sphere.tres"

@export var show_moon_backdrop: bool = false
@export var spin_speed: float = 0.55
@export var cam_distance: float = 5.4
@export var cam_height: float = 2.6

var _viewport: SubViewport = null
var _world_root: Node3D = null
var _pivot: Node3D = null
var _moon_pivot: Node3D = null
var _cam: Camera3D = null
var _rim_light: DirectionalLight3D = null
var _current_model: Node3D = null
var _current_key: String = ""
var _current_faction_id: int = -1
var _current_color: Color = Color(0.08, 0.20, 0.48)
var _scene_cache: Dictionary = {}
var _angle: float = 0.4


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(_viewport)

	# Ensure D3D12 Forward+ 3D SubViewport composites with true background transparency onto UI
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nvoid fragment() {\n\tvec4 c = texture(TEXTURE, UV);\n\tfloat lum = max(c.r, max(c.g, c.b));\n\tfloat mask = smoothstep(0.003, 0.015, lum);\n\tCOLOR = vec4(c.rgb, c.a * mask);\n}\n"
	var smat := ShaderMaterial.new()
	smat.shader = sh
	material = smat

	_world_root = Node3D.new()
	_viewport.add_child(_world_root)

	# Keep SubViewport free of WorldEnvironment background pass so transparent_bg alpha=0 works on D3D12 Forward+.
	# Use a gentle sky-fill DirectionalLight3D from above to replace ambient bounce cleanly.
	var fill_up := DirectionalLight3D.new()
	fill_up.rotation_degrees = Vector3(-75.0, -35.0, 0.0)
	fill_up.light_energy = 0.65
	fill_up.light_color = Color(0.45, 0.62, 0.96)
	fill_up.shadow_enabled = false
	_world_root.add_child(fill_up)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_energy = 2.2
	sun.light_color = Color(0.96, 0.97, 1.0)
	sun.shadow_enabled = false
	_world_root.add_child(sun)

	_rim_light = DirectionalLight3D.new()
	_rim_light.rotation_degrees = Vector3(-24.0, -138.0, 0.0)
	_rim_light.light_energy = 0.95
	_rim_light.light_color = Color(0.68, 0.78, 0.94)
	_rim_light.shadow_enabled = false
	_world_root.add_child(_rim_light)

	_cam = Camera3D.new()
	_cam.fov = 38.0 if show_moon_backdrop else 36.0
	_cam.near = 0.1
	_cam.far = 120.0
	_world_root.add_child(_cam)

	if show_moon_backdrop:
		_cam.position = Vector3(-1.35, 1.65, 8.2)
		_cam.look_at(Vector3(-0.95, 0.25, 0.0), Vector3.UP)

		_pivot = Node3D.new()
		_pivot.position = Vector3(0.42, 0.15, 1.4)
		_pivot.rotation_degrees = Vector3(22.0, -14.6, 0.0)
		_world_root.add_child(_pivot)
	else:
		_cam.position = Vector3(0.0, cam_height, cam_distance)
		_cam.look_at(Vector3(0.0, 0.55, 0.0), Vector3.UP)
		_pivot = Node3D.new()
		_world_root.add_child(_pivot)


func set_preview_unit(unit_type: int, faction_id: int, team_color: Color) -> void:
	if _pivot == null:
		return
	var path: String = ""
	var fidx: int = posmod(faction_id, CORE_PATHS.size())
	if unit_type == 0:
		path = CORE_PATHS[fidx]
	elif unit_type == 18:
		path = HUB_PATHS[fidx]
	elif unit_type == 15 and GameSession.geothermal_vents:
		path = COLLECTOR_GEO_IRONWORKS_PATH if (fidx == 0 and ResourceLoader.exists(COLLECTOR_GEO_IRONWORKS_PATH)) else COLLECTOR_GEO_PATH
	elif fidx == 0 and IRONWORKS_UNIT_PATHS.has(unit_type):
		path = str(IRONWORKS_UNIT_PATHS[unit_type])
	else:
		path = str(UNIT_PATHS.get(unit_type, UNIT_PATHS[1]))
	var key: String = "%s|%d" % [path, unit_type]
	if key != _current_key:
		_current_key = key
		if _current_model != null and is_instance_valid(_current_model):
			_current_model.queue_free()
			_current_model = null
		var packed: PackedScene = _scene_cache.get(path) as PackedScene
		if packed == null and ResourceLoader.exists(path):
			packed = load(path) as PackedScene
			_scene_cache[path] = packed
		if packed != null:
			_current_model = packed.instantiate() as Node3D
			_pivot.add_child(_current_model)
			_strip_heavy_shadows(_current_model)
			var sc: float = 1.0 if show_moon_backdrop else (0.95 if unit_type == 0 else (1.35 if unit_type in [1, 2, 4, 5, 6, 7, 10, 13, 14, 19, 20, 24, 25] else 1.05))
			_current_model.scale = Vector3.ONE * sc
	if _current_model != null and is_instance_valid(_current_model):
		if _current_faction_id != faction_id or _current_model.get_meta("styled", false) == false:
			_current_faction_id = faction_id
			if _current_model.has_method("apply_faction_style"):
				_current_model.apply_faction_style(faction_id)
			_current_model.set_meta("styled", true)
		if not _current_color.is_equal_approx(team_color) or _current_model.get_meta("tinted", false) == false:
			_current_color = team_color
			if _current_model.has_method("apply_team_color"):
				_current_model.apply_team_color(team_color)
			if _rim_light != null:
				_rim_light.light_color = team_color.lightened(0.42).lerp(Color(0.84, 0.90, 0.98), 0.48)
			_current_model.set_meta("tinted", true)


func _strip_heavy_shadows(node: Node) -> void:
	for c in node.get_children():
		if c is Light3D:
			(c as Light3D).shadow_enabled = false
		if c is MeshInstance3D and c.name == "ShieldDome":
			c.scale = Vector3(1.6, 1.2, 1.6)
		_strip_heavy_shadows(c)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_angle += delta * spin_speed
	if show_moon_backdrop:
		if _current_model != null and is_instance_valid(_current_model):
			_current_model.rotation.y = _angle
	elif _pivot != null:
		_pivot.rotation.y = _angle
