extends Node3D

## Refined & Optimized 3D Interactive Map Editor & Sector Terraformer for Lunar Lieutenant:
## - Single-call C++ raycast + C++ ring sampler + localized zero-alloc smoothing + GPU-only brush sync
## - 4K terrain-hugging translucent brush ribbons + symmetry ghost reticles + center crosshair
## - Continuous toroidal stroke interpolation (zero polka-dot gaps on fast drags)
## - 8 Tools (Raise, Lower, Flatten, Smooth, Water+, Drain, Energy Vent, Spawn Pad) + 3 Brush Profiles
## - Live Buildability cursor indicator, Water Settling, Auto-Space 2P/4P/6P/8P Spawns, & Minimap Spawn Pins
## - 24-step binary snapshot Undo/Redo (Ctrl+Z / Ctrl+Y), Ctrl+Scroll brush resize, Tab fullscreen toggle

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"

const MAP_SIZES: Array[float] = [84.0, 108.0, 144.0, 192.0, 240.0]
const ARCHETYPE_NAMES: Array[String] = ["BASINS", "ISLANDS", "CANYONS", "CALDERA", "MESAS"]
const PROFILE_LABELS: Array[String] = ["SOFT", "PLATEAU", "CRISP"]
const SYMMETRY_LABELS: Array[String] = ["OFF", "MIRROR X", "ROT 180°", "QUAD 4X"]
const MAX_UNDO: int = 24
const RING_SEGS: int = 44

enum Tool {
	RAISE = 0,
	LOWER = 1,
	FLATTEN = 2,
	SMOOTH = 3,
	WATER_ADD = 4,
	WATER_DRAIN = 5,
	VENT = 6,
	SPAWN = 7,
}

enum Symmetry {
	NONE = 0,
	MIRROR_X = 1,
	ROT_180 = 2,
	QUAD_4X = 3,
}

const TOOL_META: Array[Dictionary] = [
	{"id": Tool.RAISE, "key": "1", "label": "RAISE", "color": Color(0.18, 0.86, 0.46), "hint": "Raise terrain (Shift+LMB lowers | Profile: Soft/Plateau/Crisp)"},
	{"id": Tool.LOWER, "key": "2", "label": "LOWER", "color": Color(0.90, 0.30, 0.24), "hint": "Carve craters & canyons (Shift+LMB raises)"},
	{"id": Tool.FLATTEN, "key": "3", "label": "FLATTEN", "color": Color(0.94, 0.74, 0.20), "hint": "Sample height on click & level buildable plateaus"},
	{"id": Tool.SMOOTH, "key": "4", "label": "SMOOTH", "color": Color(0.24, 0.78, 0.96), "hint": "Soften steep cliffs into clean buildable slopes"},
	{"id": Tool.WATER_ADD, "key": "5", "label": "WATER +", "color": Color(0.20, 0.56, 0.98), "hint": "Paint lakes & rivers (auto-settles on release | Shift drains)"},
	{"id": Tool.WATER_DRAIN, "key": "6", "label": "DRAIN", "color": Color(0.88, 0.56, 0.18), "hint": "Evaporate water from basins"},
	{"id": Tool.VENT, "key": "7", "label": "ENERGY VENT", "color": Color(0.68, 0.36, 0.98), "hint": "LMB: Place Pool/Geothermal Vent | Shift+LMB: Erase vents"},
	{"id": Tool.SPAWN, "key": "8", "label": "SPAWN PAD", "color": Color(0.28, 0.90, 0.66), "hint": "Place Commander Spawn P1..P8 with auto-leveled dry pad"},
]

@onready var sim: Node = $SimBridge
@onready var planetary_world: TerrainLiquidController = $PlanetaryWorld
@onready var camera: TacticalCamera = $TacticalCamera
@onready var overlays_root: Node3D = $OverlaysRoot
@onready var hud_layer: CanvasLayer = $EditorHUD

var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null

var _world_size: float = 144.0
var _biome_id: int = 0
var _map_type: int = 0
var _geothermal_mode: bool = false
var _seed_counter: int = 40812

var _active_tool: int = Tool.RAISE
var _brush_profile: int = 1 # Default PLATEAU for crisp Lunar Lieutenant buildable plateaus!
var _symmetry_mode: int = Symmetry.NONE
var _brush_radius: float = 8.0
var _brush_strength: float = 0.55
var _selected_spawn_slot: int = 0
var _docks_visible: bool = true

var _is_painting: bool = false
var _water_stroke_dirty: bool = false
var _flatten_target_h: float = 0.45
var _last_paint_xz: Vector2 = Vector2.ZERO
var _hover_valid: bool = false
var _hover_world_xz: Vector2 = Vector2(72.0, 72.0)
var _hover_height: float = 0.0
var _hover_water: float = 0.0
var _hover_pool: float = 0.0
var _hover_buildable: bool = true
var _paint_accum: float = 0.0
var _ui_time: float = 0.0
var _terrain_ver_counter: int = 1
var _current_saved_path: String = ""

# Dirty-gating caches (eliminates redundant raycasts, bridge array copies, and mesh rebuilds on steady frames)
var _last_mouse_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _raycast_dirty: bool = true
var _ring_dirty: bool = true
var _last_ring_visible: int = -1
var _last_ring_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _last_ring_rad: float = -1.0
var _last_ring_mode: int = -1
var _last_ring_cam_xz: Vector2 = Vector2(-9999.0, -9999.0)
var _last_ring_terrain_ver: int = -1
var _cached_spawns: Array = []
var _cached_vents: Array = []
var _spawns_dirty: bool = true
var _vents_dirty: bool = true
var _beacons_scale_default: bool = true
var _last_pulsed_spawn_slot: int = -1
var _bound_sim: Node = null
var _last_beacon_cam_xz: Vector2 = Vector2(-9999.0, -9999.0)
var _stroke_vents_dirty: bool = false
var _stroke_spawns_dirty: bool = false
var _stroke_beacon_h_dirty: bool = false
var _prev_tool_idx: int = -1
var _prev_profile_idx: int = -1
var _prev_sym_idx: int = -1
var _prev_spawn_slot_idx: int = -1

var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []

# 3D overlay nodes
var _brush_ring_nodes: Array[MeshInstance3D] = []
var _spawn_beacons: Array[Node3D] = []
var _vent_markers_root: Node3D = null
var _vent_marker_nodes: Array[MeshInstance3D] = []
var _shared_vent_torus: TorusMesh = null
var _shared_vent_mat: StandardMaterial3D = null

# UI controls
var _ui_root: Control = null
var _left_panel: PanelContainer = null
var _right_panel: PanelContainer = null
var _coords_label: Label = null
var _status_pill_label: Label = null
var _tool_hint_label: Label = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0
var _undo_btn: Button = null
var _redo_btn: Button = null
var _gfx_btn: Button = null
var _tool_buttons: Array[Button] = []
var _profile_buttons: Array[Button] = []
var _sym_buttons: Array[Button] = []
var _spawn_slot_box: Control = null
var _spawn_slot_buttons: Array[Button] = []
var _radius_slider: HSlider = null
var _radius_val_label: Label = null
var _strength_slider: HSlider = null
var _strength_val_label: Label = null
var _radar: SectorRadar = null

var _map_name_edit: LineEdit = null
var _biome_opt: OptionButton = null
var _size_opt: OptionButton = null
var _archetype_opt: OptionButton = null
var _energy_mode_btn: Button = null
var _saved_maps_vbox: VBoxContainer = null
var _saved_maps_count_label: Label = null


func _ready() -> void:
	GameSession.load_settings()
	GameSession.apply_native_display_resolution()
	_load_fonts()
	GameSession.ensure_custom_maps_dir()
	_geothermal_mode = GameSession.geothermal_vents

	_load_sim_data()
	_build_3d_overlays()
	_build_editor_ui()

	if not GameSession.custom_map_path.is_empty() and FileAccess.file_exists(GameSession.custom_map_path):
		if not _load_map_file(GameSession.custom_map_path, false):
			_generate_procedural_base(false)
	else:
		_generate_procedural_base(false)

	_refresh_saved_maps_list()
	_refresh_tool_buttons()
	_refresh_profile_buttons()
	_refresh_symmetry_buttons()
	_refresh_spawn_slot_buttons()
	_refresh_undo_redo_buttons()
	_refresh_gfx_button()
	_show_toast("SECTOR FORGE READY — LMB SCULPT | CTRL+SCROLL RADIUS | TAB HIDE DOCKS", Color(0.32, 0.90, 1.0))


func _load_fonts() -> void:
	if ResourceLoader.exists(FONT_DISPLAY_PATH):
		_font_display = load(FONT_DISPLAY_PATH) as Font
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH) as Font
	if ResourceLoader.exists(FONT_SEMI_PATH):
		_font_semi = load(FONT_SEMI_PATH) as Font


func _load_sim_data() -> void:
	if sim == null:
		return
	if sim.has_method("load_data_from_json") and FileAccess.file_exists("res://data/factions.json") and FileAccess.file_exists("res://data/units.json"):
		var fj: String = FileAccess.get_file_as_string("res://data/factions.json")
		var uj: String = GameSession.get_effective_units_json()
		if not fj.is_empty() and not uj.is_empty():
			sim.call("load_data_from_json", fj, uj)
			return
	if sim.has_method("load_data"):
		sim.call("load_data", ProjectSettings.globalize_path("res://data"))


func _build_3d_overlays() -> void:
	# 4 terrain-hugging translucent ribbon brush reticles (primary + up to 3 symmetry ghosts)
	for i in range(4):
		var mi := MeshInstance3D.new()
		mi.name = "BrushRing_%d" % i
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.mesh = ImmediateMesh.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mi.material_override = mat
		mi.visible = false
		overlays_root.add_child(mi)
		_brush_ring_nodes.append(mi)

	_vent_markers_root = Node3D.new()
	_vent_markers_root.name = "VentMarkers"
	overlays_root.add_child(_vent_markers_root)

	# 8 numbered Player Spawn Beacons (P1..P8) sharing 2 clean primitive meshes
	var shared_torus := TorusMesh.new()
	shared_torus.inner_radius = 2.05
	shared_torus.outer_radius = 2.45
	shared_torus.rings = 24
	shared_torus.ring_segments = 8
	var shared_beam := CylinderMesh.new()
	shared_beam.top_radius = 0.14
	shared_beam.bottom_radius = 0.42
	shared_beam.height = 7.5
	shared_beam.radial_segments = 12

	for i in range(GameConstants.MAX_PLAYERS):
		var col: Color = GameConstants.LIVERIES[i % GameConstants.LIVERIES.size()]["emissive"]
		var beacon := Node3D.new()
		beacon.name = "SpawnBeacon_%d" % i

		var ring_mi := MeshInstance3D.new()
		ring_mi.mesh = shared_torus
		ring_mi.position = Vector3(0.0, 0.18, 0.0)
		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.albedo_color = col
		ring_mi.material_override = ring_mat
		ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beacon.add_child(ring_mi)

		var beam_mi := MeshInstance3D.new()
		beam_mi.mesh = shared_beam
		beam_mi.position = Vector3(0.0, 3.85, 0.0)
		var beam_mat := StandardMaterial3D.new()
		beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beam_mat.albedo_color = Color(col.r, col.g, col.b, 0.52)
		beam_mi.material_override = beam_mat
		beam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beacon.add_child(beam_mi)

		var lbl := Label3D.new()
		lbl.text = "P%d" % (i + 1)
		lbl.font_size = 64
		lbl.outline_size = 14
		lbl.pixel_size = 0.032
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.modulate = Color(1.0, 1.0, 1.0, 1.0)
		lbl.outline_modulate = Color(0.02, 0.04, 0.10, 0.98)
		lbl.position = Vector3(0.0, 8.2, 0.0)
		if _font_display != null:
			lbl.font = _font_display
		beacon.add_child(lbl)

		overlays_root.add_child(beacon)
		_spawn_beacons.append(beacon)


func _build_editor_ui() -> void:
	_ui_root = Control.new()
	_ui_root.name = "EditorUIRoot"
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(_ui_root)

	# --- TOP BAR ---
	var top_bar := PanelContainer.new()
	top_bar.anchor_left = 0.0
	top_bar.anchor_right = 1.0
	top_bar.offset_left = 14.0
	top_bar.offset_right = -14.0
	top_bar.offset_top = 10.0
	top_bar.offset_bottom = 60.0
	top_bar.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.06, 0.085, 0.155, 0.93), Color(0.56, 0.72, 0.94, 0.95), 8, 12.0, 5.0))
	_ui_root.add_child(top_bar)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 10)
	top_bar.add_child(top_hbox)

	var title_lbl := Label.new()
	title_lbl.text = "SECTOR FORGE"
	title_lbl.add_theme_font_size_override("font_size", 18)
	title_lbl.add_theme_color_override("font_color", Color(0.98, 0.88, 0.30))
	title_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.10, 0.96))
	title_lbl.add_theme_constant_override("outline_size", 4)
	if _font_display != null:
		title_lbl.add_theme_font_override("font", _font_display)
	top_hbox.add_child(title_lbl)

	_coords_label = Label.new()
	_coords_label.text = "X: 72.0  Z: 72.0  H: +0.45u  WATER: 0.00u"
	_coords_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_coords_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_coords_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_coords_label.add_theme_font_size_override("font_size", 13)
	_coords_label.add_theme_color_override("font_color", Color(0.80, 0.92, 1.0))
	if _font_bold != null:
		_coords_label.add_theme_font_override("font", _font_bold)
	top_hbox.add_child(_coords_label)

	_status_pill_label = Label.new()
	_status_pill_label.text = "[BUILDABLE]"
	_status_pill_label.custom_minimum_size = Vector2(114, 0)
	_status_pill_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_pill_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_pill_label.add_theme_font_size_override("font_size", 12)
	_status_pill_label.add_theme_color_override("font_color", Color(0.28, 0.96, 0.56))
	if _font_bold != null:
		_status_pill_label.add_theme_font_override("font", _font_bold)
	top_hbox.add_child(_status_pill_label)

	_undo_btn = _make_pill_button("UNDO (0)", Color(0.28, 0.44, 0.72), Vector2(96, 32))
	_undo_btn.pressed.connect(_perform_undo)
	top_hbox.add_child(_undo_btn)

	_redo_btn = _make_pill_button("REDO (0)", Color(0.28, 0.44, 0.72), Vector2(96, 32))
	_redo_btn.pressed.connect(_perform_redo)
	top_hbox.add_child(_redo_btn)

	_gfx_btn = _make_pill_button("GFX: HIGH", Color(0.30, 0.42, 0.60), Vector2(102, 32))
	_gfx_btn.pressed.connect(_on_toggle_graphics)
	top_hbox.add_child(_gfx_btn)

	var play_btn := Button.new()
	play_btn.text = "PLAY IN SKIRMISH"
	play_btn.custom_minimum_size = Vector2(162, 34)
	play_btn.focus_mode = Control.FOCUS_NONE
	play_btn.add_theme_font_size_override("font_size", 12)
	if _font_display != null:
		play_btn.add_theme_font_override("font", _font_display)
	UIThemeFX.apply_textured_action_button(play_btn, Color(0.18, 0.72, 0.42), Color(1.0, 1.0, 1.0))
	play_btn.pressed.connect(_on_play_in_skirmish)
	top_hbox.add_child(play_btn)

	var exit_btn := Button.new()
	exit_btn.text = "MAIN MENU"
	exit_btn.custom_minimum_size = Vector2(118, 34)
	exit_btn.focus_mode = Control.FOCUS_NONE
	exit_btn.add_theme_font_size_override("font_size", 12)
	if _font_display != null:
		exit_btn.add_theme_font_override("font", _font_display)
	UIThemeFX.apply_textured_action_button(exit_btn, Color(0.78, 0.20, 0.22), Color(1.0, 1.0, 1.0))
	exit_btn.pressed.connect(_on_back_to_menu)
	top_hbox.add_child(exit_btn)

	# --- TOAST NOTIFICATION ---
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.offset_left = -290.0
	_toast_panel.offset_right = 290.0
	_toast_panel.offset_top = 68.0
	_toast_panel.offset_bottom = 102.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_toast_panel.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.05, 0.08, 0.16, 0.94), Color(0.45, 0.85, 1.0, 0.96), 8, 12.0, 4.0))
	_ui_root.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 12)
	if _font_bold != null:
		_toast_label.add_theme_font_override("font", _font_bold)
	_toast_panel.add_child(_toast_label)

	# --- LEFT SCULPTING DOCK ---
	_left_panel = PanelContainer.new()
	_left_panel.anchor_bottom = 1.0
	_left_panel.offset_left = 14.0
	_left_panel.offset_right = 278.0
	_left_panel.offset_top = 70.0
	_left_panel.offset_bottom = -14.0
	_left_panel.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.06, 0.085, 0.155, 0.92), Color(0.52, 0.68, 0.90, 0.94), 10, 10.0, 8.0))
	_ui_root.add_child(_left_panel)

	var left_scroll := ScrollContainer.new()
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_panel.add_child(left_scroll)

	var left_vbox := VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vbox.add_theme_constant_override("separation", 7)
	left_scroll.add_child(left_vbox)

	left_vbox.add_child(_make_section_header("TERRAFORM TOOLS (1-8)"))
	var tools_grid := GridContainer.new()
	tools_grid.columns = 2
	tools_grid.add_theme_constant_override("h_separation", 5)
	tools_grid.add_theme_constant_override("v_separation", 5)
	left_vbox.add_child(tools_grid)

	for tm in TOOL_META:
		var tid: int = int(tm["id"])
		var btn := Button.new()
		btn.text = "[%s] %s" % [String(tm["key"]), String(tm["label"])]
		btn.custom_minimum_size = Vector2(114, 32)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.tooltip_text = String(tm["hint"])
		btn.add_theme_font_size_override("font_size", 11)
		if _font_bold != null:
			btn.add_theme_font_override("font", _font_bold)
		var t_cap: int = tid
		btn.pressed.connect(func() -> void: _select_tool(t_cap))
		tools_grid.add_child(btn)
		_tool_buttons.append(btn)

	_tool_hint_label = Label.new()
	_tool_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tool_hint_label.add_theme_font_size_override("font_size", 11)
	_tool_hint_label.add_theme_color_override("font_color", Color(0.76, 0.86, 0.98))
	if _font_semi != null:
		_tool_hint_label.add_theme_font_override("font", _font_semi)
	left_vbox.add_child(_tool_hint_label)

	# Spawn slot & auto-space box (visible when SPAWN tool active)
	_spawn_slot_box = VBoxContainer.new()
	_spawn_slot_box.add_theme_constant_override("separation", 4)
	_spawn_slot_box.visible = false
	left_vbox.add_child(_spawn_slot_box)
	_spawn_slot_box.add_child(_make_section_header("SPAWN SLOT & AUTO-LAYOUT"))
	var sp_grid := GridContainer.new()
	sp_grid.columns = 4
	sp_grid.add_theme_constant_override("h_separation", 4)
	sp_grid.add_theme_constant_override("v_separation", 4)
	_spawn_slot_box.add_child(sp_grid)
	for si in range(GameConstants.MAX_PLAYERS):
		var sb := Button.new()
		sb.text = "P%d" % (si + 1)
		sb.custom_minimum_size = Vector2(52, 26)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.focus_mode = Control.FOCUS_NONE
		sb.add_theme_font_size_override("font_size", 11)
		if _font_bold != null:
			sb.add_theme_font_override("font", _font_bold)
		var s_cap: int = si
		sb.pressed.connect(func() -> void:
			_selected_spawn_slot = s_cap
			_refresh_spawn_slot_buttons()
			_ring_dirty = true
		)
		sp_grid.add_child(sb)
		_spawn_slot_buttons.append(sb)

	var auto_sp_row := HBoxContainer.new()
	auto_sp_row.add_theme_constant_override("separation", 4)
	for pcnt in [2, 4, 6, 8]:
		var ab := _make_pill_button("%dP" % pcnt, Color(0.22, 0.56, 0.78), Vector2(0, 26))
		ab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ab.tooltip_text = "Auto-place %d symmetric leveled spawn pads around sector" % pcnt
		var n_cap: int = pcnt
		ab.pressed.connect(func() -> void: _auto_space_spawns(n_cap))
		auto_sp_row.add_child(ab)
	_spawn_slot_box.add_child(auto_sp_row)

	# Brush size, strength & falloff profile
	left_vbox.add_child(_make_section_header("BRUSH ([ / ] OR CTRL+SCROLL)"))
	var rad_row := HBoxContainer.new()
	var rad_lbl := Label.new()
	rad_lbl.text = "RADIUS"
	rad_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rad_lbl.add_theme_font_size_override("font_size", 11)
	if _font_bold != null:
		rad_lbl.add_theme_font_override("font", _font_bold)
	_radius_val_label = Label.new()
	_radius_val_label.text = "%.1fu" % _brush_radius
	_radius_val_label.add_theme_font_size_override("font_size", 12)
	_radius_val_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.34))
	if _font_bold != null:
		_radius_val_label.add_theme_font_override("font", _font_bold)
	rad_row.add_child(rad_lbl)
	rad_row.add_child(_radius_val_label)
	left_vbox.add_child(rad_row)

	_radius_slider = HSlider.new()
	_radius_slider.min_value = 2.0
	_radius_slider.max_value = 22.0
	_radius_slider.step = 0.5
	_radius_slider.value = _brush_radius
	_radius_slider.focus_mode = Control.FOCUS_NONE
	_radius_slider.value_changed.connect(func(v: float) -> void:
		_brush_radius = v
		_radius_val_label.text = "%.1fu" % v
		_ring_dirty = true
	)
	left_vbox.add_child(_radius_slider)

	var str_row := HBoxContainer.new()
	var str_lbl := Label.new()
	str_lbl.text = "STRENGTH"
	str_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	str_lbl.add_theme_font_size_override("font_size", 11)
	if _font_bold != null:
		str_lbl.add_theme_font_override("font", _font_bold)
	_strength_val_label = Label.new()
	_strength_val_label.text = "%d%%" % int(round(_brush_strength * 100.0))
	_strength_val_label.add_theme_font_size_override("font_size", 12)
	_strength_val_label.add_theme_color_override("font_color", Color(0.98, 0.88, 0.34))
	if _font_bold != null:
		_strength_val_label.add_theme_font_override("font", _font_bold)
	str_row.add_child(str_lbl)
	str_row.add_child(_strength_val_label)
	left_vbox.add_child(str_row)

	_strength_slider = HSlider.new()
	_strength_slider.min_value = 0.10
	_strength_slider.max_value = 1.00
	_strength_slider.step = 0.05
	_strength_slider.value = _brush_strength
	_strength_slider.focus_mode = Control.FOCUS_NONE
	_strength_slider.value_changed.connect(func(v: float) -> void:
		_brush_strength = v
		_strength_val_label.text = "%d%%" % int(round(v * 100.0))
	)
	left_vbox.add_child(_strength_slider)

	var prof_row := HBoxContainer.new()
	prof_row.add_theme_constant_override("separation", 4)
	for pi in range(PROFILE_LABELS.size()):
		var pb := Button.new()
		pb.text = PROFILE_LABELS[pi]
		pb.custom_minimum_size = Vector2(0, 26)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.focus_mode = Control.FOCUS_NONE
		pb.add_theme_font_size_override("font_size", 10)
		if _font_bold != null:
			pb.add_theme_font_override("font", _font_bold)
		var p_cap: int = pi
		pb.pressed.connect(func() -> void:
			_brush_profile = p_cap
			_refresh_profile_buttons()
		)
		prof_row.add_child(pb)
		_profile_buttons.append(pb)
	left_vbox.add_child(prof_row)

	var settle_btn := _make_pill_button("SETTLE WATER LEVEL", Color(0.18, 0.50, 0.86), Vector2(0, 28))
	settle_btn.tooltip_text = "Run finite-volume water flow so hand-painted lakes and rivers level out physically"
	settle_btn.pressed.connect(func() -> void:
		if sim != null and sim.has_method("editor_settle_water"):
			_push_undo_snapshot()
			sim.call("editor_settle_water", 36)
			_sync_terrain_textures(false)
			_show_toast("WATER VOLUMES SETTLED PHYSICALLY", Color(0.36, 0.84, 1.0))
	)
	left_vbox.add_child(settle_btn)

	# Symmetry mode
	left_vbox.add_child(_make_section_header("COMPETITIVE SYMMETRY"))
	var sym_grid := GridContainer.new()
	sym_grid.columns = 2
	sym_grid.add_theme_constant_override("h_separation", 5)
	sym_grid.add_theme_constant_override("v_separation", 5)
	left_vbox.add_child(sym_grid)
	for sy in range(SYMMETRY_LABELS.size()):
		var sb := Button.new()
		sb.text = SYMMETRY_LABELS[sy]
		sb.custom_minimum_size = Vector2(114, 28)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.focus_mode = Control.FOCUS_NONE
		sb.add_theme_font_size_override("font_size", 11)
		if _font_bold != null:
			sb.add_theme_font_override("font", _font_bold)
		var sy_cap: int = sy
		sb.pressed.connect(func() -> void:
			_symmetry_mode = sy_cap
			_refresh_symmetry_buttons()
			_ring_dirty = true
			_show_toast("SYMMETRY MODE: %s" % SYMMETRY_LABELS[sy_cap], Color(0.46, 0.88, 1.0))
		)
		sym_grid.add_child(sb)
		_sym_buttons.append(sb)

	# Live Minimap SectorRadar with Spawn Pins (when supported by SectorRadar)
	left_vbox.add_child(_make_section_header("SECTOR RADAR (CLICK TO JUMP)"))
	var radar_frame := PanelContainer.new()
	radar_frame.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.03, 0.05, 0.10, 0.96), Color(0.42, 0.64, 0.90, 0.92), 6, 4.0, 4.0))
	left_vbox.add_child(radar_frame)

	_radar = SectorRadar.new()
	_radar.custom_minimum_size = Vector2(220, 220)
	_radar.show_grid_lines = true
	_radar.radar_jump_requested.connect(func(wx: float, wz: float) -> void:
		camera.jump_to(wx, wz, false)
	)
	radar_frame.add_child(_radar)

	# --- RIGHT SECTOR PROPERTIES & SAVED MAPS PANEL ---
	_right_panel = PanelContainer.new()
	_right_panel.anchor_left = 1.0
	_right_panel.anchor_right = 1.0
	_right_panel.anchor_bottom = 1.0
	_right_panel.offset_left = -296.0
	_right_panel.offset_right = -14.0
	_right_panel.offset_top = 70.0
	_right_panel.offset_bottom = -14.0
	_right_panel.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.06, 0.085, 0.155, 0.92), Color(0.52, 0.68, 0.90, 0.94), 10, 12.0, 8.0))
	_ui_root.add_child(_right_panel)

	var right_vbox := VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 7)
	_right_panel.add_child(right_vbox)

	right_vbox.add_child(_make_section_header("SECTOR METADATA"))
	_map_name_edit = LineEdit.new()
	_map_name_edit.text = "CRATER BASIN ALPHA"
	_map_name_edit.placeholder_text = "Enter custom map name..."
	_map_name_edit.max_length = 32
	_map_name_edit.custom_minimum_size = Vector2(0, 32)
	_map_name_edit.add_theme_font_size_override("font_size", 13)
	if _font_bold != null:
		_map_name_edit.add_theme_font_override("font", _font_bold)
	_map_name_edit.add_theme_stylebox_override("normal", UIThemeFX.make_recessed_well(Color(0.04, 0.06, 0.13, 0.96), Color(0.46, 0.66, 0.92, 0.94), 6, 8.0, 4.0))
	_map_name_edit.add_theme_stylebox_override("focus", UIThemeFX.make_recessed_well(Color(0.06, 0.10, 0.20, 0.98), Color(0.98, 0.88, 0.34, 1.0), 6, 8.0, 4.0))
	_map_name_edit.text_changed.connect(func(new_t: String) -> void:
		if sim != null and sim.has_method("editor_set_meta"):
			sim.call("editor_set_meta", new_t.strip_edges(), _biome_id)
	)
	right_vbox.add_child(_map_name_edit)

	var bio_row := HBoxContainer.new()
	bio_row.add_theme_constant_override("separation", 6)
	var bio_lbl := _make_row_label("PLANET")
	_biome_opt = OptionButton.new()
	_biome_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_biome_opt.custom_minimum_size = Vector2(0, 30)
	_biome_opt.focus_mode = Control.FOCUS_NONE
	for p in GameConstants.PLANETS:
		_biome_opt.add_item(String(p["name"]), int(p["id"]))
	_style_option_button(_biome_opt, Color(0.24, 0.42, 0.72))
	_biome_opt.item_selected.connect(_on_biome_selected)
	bio_row.add_child(bio_lbl)
	bio_row.add_child(_biome_opt)
	right_vbox.add_child(bio_row)

	var sz_row := HBoxContainer.new()
	sz_row.add_theme_constant_override("separation", 6)
	var sz_lbl := _make_row_label("SIZE")
	_size_opt = OptionButton.new()
	_size_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_size_opt.custom_minimum_size = Vector2(0, 30)
	_size_opt.focus_mode = Control.FOCUS_NONE
	for i in range(MAP_SIZES.size()):
		_size_opt.add_item("%du SECTOR" % int(MAP_SIZES[i]), i)
	_size_opt.select(2)
	_style_option_button(_size_opt, Color(0.24, 0.42, 0.72))
	_size_opt.item_selected.connect(func(idx: int) -> void:
		_world_size = MAP_SIZES[clampi(idx, 0, MAP_SIZES.size() - 1)]
		_generate_procedural_base(true)
	)
	sz_row.add_child(sz_lbl)
	sz_row.add_child(_size_opt)
	right_vbox.add_child(sz_row)

	var mt_row := HBoxContainer.new()
	mt_row.add_theme_constant_override("separation", 6)
	var mt_lbl := _make_row_label("BASE TYPE")
	_archetype_opt = OptionButton.new()
	_archetype_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_archetype_opt.custom_minimum_size = Vector2(0, 30)
	_archetype_opt.focus_mode = Control.FOCUS_NONE
	for i in range(ARCHETYPE_NAMES.size()):
		_archetype_opt.add_item(ARCHETYPE_NAMES[i], i)
	_style_option_button(_archetype_opt, Color(0.24, 0.42, 0.72))
	_archetype_opt.item_selected.connect(func(idx: int) -> void:
		_map_type = clampi(idx, 0, ARCHETYPE_NAMES.size() - 1)
	)
	mt_row.add_child(mt_lbl)
	mt_row.add_child(_archetype_opt)
	right_vbox.add_child(mt_row)

	_energy_mode_btn = _make_pill_button("ENERGY: POOLS", Color(0.50, 0.28, 0.84), Vector2(0, 30))
	_energy_mode_btn.pressed.connect(func() -> void:
		_geothermal_mode = not _geothermal_mode
		GameSession.set_geothermal_vents(_geothermal_mode)
		_refresh_energy_mode_button()
		_sync_terrain_textures(true)
	)
	right_vbox.add_child(_energy_mode_btn)
	_refresh_energy_mode_button()

	var gen_row := HBoxContainer.new()
	gen_row.add_theme_constant_override("separation", 6)
	var gen_btn := _make_pill_button("GEN SEED", Color(0.20, 0.56, 0.86), Vector2(0, 32))
	gen_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gen_btn.pressed.connect(func() -> void:
		_seed_counter = (_seed_counter * 1664525 + 1013904223) & 0x7FFFFFFF
		_generate_procedural_base(true)
		_show_toast("GENERATED NEW %s SEED #%d" % [ARCHETYPE_NAMES[_map_type], _seed_counter % 100000], Color(0.36, 0.88, 1.0))
	)
	var flat_btn := _make_pill_button("FLAT CANVAS", Color(0.38, 0.46, 0.62), Vector2(0, 32))
	flat_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flat_btn.pressed.connect(_reset_flat_canvas)
	gen_row.add_child(gen_btn)
	gen_row.add_child(flat_btn)
	right_vbox.add_child(gen_row)

	var save_btn := _make_pill_button("SAVE CUSTOM MAP (CTRL+S)", Color(0.18, 0.72, 0.42), Vector2(0, 36))
	save_btn.add_theme_font_size_override("font_size", 12)
	if _font_display != null:
		save_btn.add_theme_font_override("font", _font_display)
	save_btn.pressed.connect(_on_save_map_pressed)
	right_vbox.add_child(save_btn)

	_saved_maps_count_label = _make_section_header("SAVED CUSTOM MAPS (0)")
	right_vbox.add_child(_saved_maps_count_label)

	var list_well := PanelContainer.new()
	list_well.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_well.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.035, 0.055, 0.115, 0.94), Color(0.38, 0.54, 0.78, 0.88), 6, 6.0, 6.0))
	right_vbox.add_child(list_well)

	var list_scroll := ScrollContainer.new()
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_well.add_child(list_scroll)

	_saved_maps_vbox = VBoxContainer.new()
	_saved_maps_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_saved_maps_vbox.add_theme_constant_override("separation", 5)
	list_scroll.add_child(_saved_maps_vbox)

	var help_lbl := Label.new()
	help_lbl.text = "LMB: Sculpt | Shift+LMB: Invert | Tab: Hide UI\nRMB/WASD: Pan | Shift+RMB/Q,E: Orbit | H: Center\nCtrl+Scroll or [ ]: Radius | Ctrl+Z/Y: Undo/Redo"
	help_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_lbl.add_theme_font_size_override("font_size", 10)
	help_lbl.add_theme_color_override("font_color", Color(0.68, 0.80, 0.94))
	if _font_semi != null:
		help_lbl.add_theme_font_override("font", _font_semi)
	right_vbox.add_child(help_lbl)


func _make_row_label(txt: String) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.custom_minimum_size = Vector2(74, 0)
	lbl.add_theme_font_size_override("font_size", 11)
	if _font_bold != null:
		lbl.add_theme_font_override("font", _font_bold)
	return lbl


func _make_section_header(txt: String) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.32))
	if _font_bold != null:
		lbl.add_theme_font_override("font", _font_bold)
	return lbl


func _make_pill_button(txt: String, col: Color, min_sz: Vector2) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = min_sz
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 11)
	if _font_bold != null:
		btn.add_theme_font_override("font", _font_bold)
	UIThemeFX.apply_candy_pill_button(btn, col, Color(1.0, 1.0, 1.0))
	return btn


func _style_option_button(opt: OptionButton, col: Color) -> void:
	opt.add_theme_font_size_override("font_size", 12)
	if _font_bold != null:
		opt.add_theme_font_override("font", _font_bold)
	UIThemeFX.apply_candy_pill_button(opt, col, Color(1.0, 1.0, 1.0))
	var pop := opt.get_popup()
	if pop != null:
		var pop_sb := StyleBoxFlat.new()
		pop_sb.bg_color = Color(0.055, 0.085, 0.165, 0.98)
		pop_sb.border_color = Color(0.54, 0.72, 0.96, 0.95)
		pop_sb.set_border_width_all(2)
		pop_sb.set_corner_radius_all(6)
		pop.add_theme_stylebox_override("panel", pop_sb)
		pop.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
		if _font_bold != null:
			pop.add_theme_font_override("font", _font_bold)
		pop.add_theme_font_size_override("font_size", 12)


func _refresh_energy_mode_button() -> void:
	if _energy_mode_btn == null:
		return
	if _geothermal_mode:
		_energy_mode_btn.text = "ENERGY: GEOTHERMAL"
		UIThemeFX.apply_candy_pill_button(_energy_mode_btn, Color(0.88, 0.42, 0.14), Color(1.0, 1.0, 1.0))
	else:
		_energy_mode_btn.text = "ENERGY: POOLS"
		UIThemeFX.apply_candy_pill_button(_energy_mode_btn, Color(0.50, 0.28, 0.84), Color(1.0, 1.0, 1.0))


func _refresh_gfx_button() -> void:
	if _gfx_btn == null:
		return
	var ultra: bool = GameSession.ultra_sdfgi
	_gfx_btn.text = "GFX: ULTRA" if ultra else "GFX: HIGH"
	UIThemeFX.apply_candy_pill_button(_gfx_btn, Color(0.18, 0.70, 0.46) if ultra else Color(0.30, 0.42, 0.60), Color(1.0, 1.0, 1.0))


func _on_toggle_graphics() -> void:
	GameSession.ultra_sdfgi = not GameSession.ultra_sdfgi
	GameSession.save_settings()
	get_tree().root.set_meta("ultra_sdfgi", GameSession.ultra_sdfgi)
	_refresh_gfx_button()
	_apply_environment_settings()


func _select_tool(tid: int) -> void:
	_active_tool = clampi(tid, 0, TOOL_META.size() - 1)
	_refresh_tool_buttons()
	_ring_dirty = true
	if _vent_markers_root != null:
		_vent_markers_root.visible = (_active_tool == Tool.VENT)
		if _vent_markers_root.visible:
			_vents_dirty = true


func _style_tool_button(i: int, is_sel: bool) -> void:
	if i < 0 or i >= _tool_buttons.size():
		return
	var col: Color = TOOL_META[i]["color"]
	UIThemeFX.apply_candy_pill_button(_tool_buttons[i], col if is_sel else col * 0.44, Color(1.0, 1.0, 1.0) if is_sel else Color(0.82, 0.88, 0.96))


func _refresh_tool_buttons() -> void:
	if _prev_tool_idx < 0:
		for i in range(_tool_buttons.size()):
			_style_tool_button(i, i == _active_tool)
	elif _prev_tool_idx != _active_tool:
		_style_tool_button(_prev_tool_idx, false)
		_style_tool_button(_active_tool, true)
	_prev_tool_idx = _active_tool
	if _tool_hint_label != null:
		_tool_hint_label.text = String(TOOL_META[_active_tool]["hint"])
	if _spawn_slot_box != null:
		_spawn_slot_box.visible = (_active_tool == Tool.SPAWN)


func _style_profile_button(i: int, is_sel: bool) -> void:
	if i < 0 or i >= _profile_buttons.size():
		return
	UIThemeFX.apply_candy_pill_button(_profile_buttons[i], Color(0.88, 0.62, 0.16) if is_sel else Color(0.20, 0.28, 0.42), Color(1.0, 1.0, 1.0) if is_sel else Color(0.78, 0.86, 0.94))


func _refresh_profile_buttons() -> void:
	if _prev_profile_idx < 0:
		for i in range(_profile_buttons.size()):
			_style_profile_button(i, i == _brush_profile)
	elif _prev_profile_idx != _brush_profile:
		_style_profile_button(_prev_profile_idx, false)
		_style_profile_button(_brush_profile, true)
	_prev_profile_idx = _brush_profile


func _style_sym_button(i: int, is_sel: bool) -> void:
	if i < 0 or i >= _sym_buttons.size():
		return
	UIThemeFX.apply_candy_pill_button(_sym_buttons[i], Color(0.22, 0.68, 0.86) if is_sel else Color(0.20, 0.28, 0.42), Color(1.0, 1.0, 1.0) if is_sel else Color(0.80, 0.86, 0.94))


func _refresh_symmetry_buttons() -> void:
	if _prev_sym_idx < 0:
		for i in range(_sym_buttons.size()):
			_style_sym_button(i, i == _symmetry_mode)
	elif _prev_sym_idx != _symmetry_mode:
		_style_sym_button(_prev_sym_idx, false)
		_style_sym_button(_symmetry_mode, true)
	_prev_sym_idx = _symmetry_mode


func _style_spawn_slot_button(i: int, is_sel: bool) -> void:
	if i < 0 or i >= _spawn_slot_buttons.size():
		return
	var col: Color = GameConstants.LIVERIES[i % GameConstants.LIVERIES.size()]["emissive"]
	UIThemeFX.apply_candy_pill_button(_spawn_slot_buttons[i], col if is_sel else col * 0.38, Color(1.0, 1.0, 1.0))


func _refresh_spawn_slot_buttons() -> void:
	if _prev_spawn_slot_idx < 0:
		for i in range(_spawn_slot_buttons.size()):
			_style_spawn_slot_button(i, i == _selected_spawn_slot)
	elif _prev_spawn_slot_idx != _selected_spawn_slot:
		_style_spawn_slot_button(_prev_spawn_slot_idx, false)
		_style_spawn_slot_button(_selected_spawn_slot, true)
	_prev_spawn_slot_idx = _selected_spawn_slot


func _refresh_undo_redo_buttons() -> void:
	if _undo_btn != null:
		_undo_btn.text = "UNDO (%d)" % _undo_stack.size()
		_undo_btn.disabled = _undo_stack.is_empty()
	if _redo_btn != null:
		_redo_btn.text = "REDO (%d)" % _redo_stack.size()
		_redo_btn.disabled = _redo_stack.is_empty()


func _show_toast(msg: String, col: Color = Color(0.45, 0.92, 1.0)) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = msg
	_toast_label.add_theme_color_override("font_color", col)
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	_toast_timer = 2.6


func _compress_snapshot(snap: Dictionary) -> Dictionary:
	var raw: PackedByteArray = var_to_bytes(snap)
	return {
		"raw_size": raw.size(),
		"zstd": raw.compress(FileAccess.COMPRESSION_ZSTD),
	}


func _decompress_snapshot(entry: Dictionary) -> Dictionary:
	var raw_sz: int = int(entry.get("raw_size", 0))
	var comp: PackedByteArray = entry.get("zstd", PackedByteArray())
	if raw_sz <= 0 or comp.is_empty():
		return {}
	var raw: PackedByteArray = comp.decompress(raw_sz, FileAccess.COMPRESSION_ZSTD)
	if raw.is_empty():
		return {}
	var restored: Variant = bytes_to_var(raw)
	return restored as Dictionary if restored is Dictionary else {}


func _push_undo_snapshot() -> void:
	if sim == null or not sim.has_method("editor_capture_snapshot"):
		return
	var snap: Dictionary = sim.call("editor_capture_snapshot") as Dictionary
	if snap.is_empty():
		return
	_undo_stack.append(_compress_snapshot(snap))
	if _undo_stack.size() > MAX_UNDO:
		_undo_stack.pop_front()
	_redo_stack.clear()
	_refresh_undo_redo_buttons()


func _perform_undo() -> void:
	if _undo_stack.is_empty() or sim == null or not sim.has_method("editor_restore_snapshot"):
		return
	if sim.has_method("editor_capture_snapshot"):
		var cur: Dictionary = sim.call("editor_capture_snapshot") as Dictionary
		if not cur.is_empty():
			_redo_stack.append(_compress_snapshot(cur))
	var popped: Dictionary = _undo_stack.pop_back() as Dictionary
	var prev: Dictionary = _decompress_snapshot(popped)
	if not prev.is_empty() and bool(sim.call("editor_restore_snapshot", prev)):
		_sync_meta_from_sim()
		_apply_environment_settings()
		_sync_terrain_textures(true, true)
		_show_toast("UNDID LAST TERRAFORM STEP", Color(0.98, 0.86, 0.34))
	_refresh_undo_redo_buttons()


func _perform_redo() -> void:
	if _redo_stack.is_empty() or sim == null or not sim.has_method("editor_restore_snapshot"):
		return
	if sim.has_method("editor_capture_snapshot"):
		var cur: Dictionary = sim.call("editor_capture_snapshot") as Dictionary
		if not cur.is_empty():
			_undo_stack.append(_compress_snapshot(cur))
	var popped: Dictionary = _redo_stack.pop_back() as Dictionary
	var nxt: Dictionary = _decompress_snapshot(popped)
	if not nxt.is_empty() and bool(sim.call("editor_restore_snapshot", nxt)):
		_sync_meta_from_sim()
		_apply_environment_settings()
		_sync_terrain_textures(true, true)
		_show_toast("REDID TERRAFORM STEP", Color(0.42, 0.92, 0.62))
	_refresh_undo_redo_buttons()


func _on_biome_selected(idx: int) -> void:
	_biome_id = clampi(idx, 0, GameConstants.PLANETS.size() - 1)
	if sim != null and sim.has_method("editor_set_meta"):
		sim.call("editor_set_meta", _map_name_edit.text.strip_edges(), _biome_id)
	_apply_environment_settings()
	_sync_terrain_textures(false)


func _generate_procedural_base(record_undo: bool) -> void:
	if sim == null or not sim.has_method("start_match"):
		return
	if record_undo:
		_push_undo_snapshot()
	sim.call("start_match", {
		"seed": _seed_counter,
		"biome_id": _biome_id,
		"map_type": _map_type,
		"world_size": _world_size,
		"fog_enabled": false,
		"geothermal_vents": _geothermal_mode,
	})
	if sim.has_method("editor_set_meta"):
		var nm: String = _map_name_edit.text.strip_edges() if _map_name_edit != null else "CUSTOM SECTOR"
		sim.call("editor_set_meta", nm if not nm.is_empty() else "CUSTOM SECTOR", _biome_id)
	_apply_environment_settings()
	_sync_terrain_textures(true, true)
	camera.set_world_size(_world_size)
	camera.reset_view(_world_size * 0.5, _world_size * 0.5, 48.0, 52.0, 0.0)


func _reset_flat_canvas() -> void:
	if sim == null or not sim.has_method("editor_reset_flat"):
		return
	_push_undo_snapshot()
	var nm: String = _map_name_edit.text.strip_edges() if _map_name_edit != null else "CUSTOM SECTOR"
	sim.call("editor_reset_flat", _biome_id, _world_size, nm if not nm.is_empty() else "CUSTOM SECTOR")
	_apply_environment_settings()
	_sync_terrain_textures(true, true)
	camera.set_world_size(_world_size)
	camera.reset_view(_world_size * 0.5, _world_size * 0.5, 48.0, 52.0, 0.0)
	_show_toast("RESET TO FLAT %du CANVAS" % int(_world_size), Color(0.86, 0.90, 1.0))


func _auto_space_spawns(count: int) -> void:
	if sim == null or not sim.has_method("editor_auto_space_spawns"):
		return
	_push_undo_snapshot()
	sim.call("editor_auto_space_spawns", count)
	_sync_terrain_textures(false, true)
	_show_toast("AUTO-SPACED %d SYMMETRIC SPAWN PADS" % count, Color(0.32, 0.96, 0.64))


func _sync_meta_from_sim() -> void:
	if sim == null or not sim.has_method("get_match_state"):
		return
	var ms: Dictionary = sim.call("get_match_state") as Dictionary
	_biome_id = clampi(int(ms.get("biome_id", _biome_id)), 0, GameConstants.PLANETS.size() - 1)
	_world_size = float(ms.get("world_size", _world_size))
	var mname: String = str(ms.get("map_name", "")).strip_edges()
	if _map_name_edit != null and not mname.is_empty():
		_map_name_edit.text = mname
	if _biome_opt != null:
		_biome_opt.select(_biome_id)
	if _size_opt != null:
		var best_i: int = 2
		var best_d: float = 9999.0
		for i in range(MAP_SIZES.size()):
			var d: float = absf(MAP_SIZES[i] - _world_size)
			if d < best_d:
				best_d = d
				best_i = i
		_size_opt.select(best_i)
	camera.set_world_size(_world_size)


## Heavy environment/viewport setup — called ONLY on init, biome/size/graphics change, or map load!
func _apply_environment_settings() -> void:
	if sim == null or planetary_world == null:
		return
	planetary_world.set_world_size(_world_size)
	planetary_world.set_biome(_biome_id)
	planetary_world.set_fog_enabled(false)
	planetary_world.set_graphics_quality(GameSession.ultra_sdfgi)
	if _bound_sim != sim:
		_bound_sim = sim
		planetary_world.bind_sim_bridge(sim)
	if _radar != null:
		_radar.set_shared_textures(planetary_world.get_height_fog_texture(), planetary_world.get_liquid_texture())


## Ultra-fast hot-path GPU height/liquid texture refresh called while painting (0 viewport/shader stalls!)
func _sync_terrain_textures(refresh_vents: bool = false, refresh_spawns: bool = false, refresh_beacon_heights: bool = false) -> void:
	if sim == null or planetary_world == null:
		return
	_terrain_ver_counter += 1
	_raycast_dirty = true
	_ring_dirty = true
	planetary_world.set_viewer_and_dirty(0, true)
	planetary_world.sync_from_sim(sim, true)
	if refresh_vents and sim.has_method("get_vents"):
		_cached_vents = sim.call("get_vents") as Array
		_rebuild_vent_markers()
		_vents_dirty = true
	if refresh_spawns and sim.has_method("editor_get_spawns"):
		_cached_spawns = sim.call("editor_get_spawns") as Array
		_spawns_dirty = true
		if _radar != null and _radar.has_method("set_editor_spawns"):
			_radar.call("set_editor_spawns", _cached_spawns)
	elif refresh_beacon_heights and not _cached_spawns.is_empty():
		_spawns_dirty = true
	if refresh_spawns or refresh_beacon_heights or refresh_vents:
		_update_spawn_beacons(false)
	_update_radar(refresh_vents or refresh_spawns)


func _rebuild_vent_markers() -> void:
	if _vent_markers_root == null:
		return
	for n in _vent_marker_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_vent_marker_nodes.clear()
	if _shared_vent_torus == null:
		_shared_vent_torus = TorusMesh.new()
		_shared_vent_torus.inner_radius = 0.94
		_shared_vent_torus.outer_radius = 1.06
		_shared_vent_torus.rings = 24
		_shared_vent_torus.ring_segments = 8
	var col: Color = Color(1.0, 0.56, 0.16, 0.85) if _geothermal_mode else Color(0.76, 0.42, 1.0, 0.85)
	if _shared_vent_mat == null:
		_shared_vent_mat = StandardMaterial3D.new()
		_shared_vent_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_vent_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shared_vent_mat.albedo_color = col
	for v in _cached_vents:
		var vd := v as Dictionary
		var vr: float = maxf(1.5, float(vd.get("radius", 3.0)))
		var mi := MeshInstance3D.new()
		mi.mesh = _shared_vent_torus
		mi.scale = Vector3(vr, 1.0, vr)
		mi.material_override = _shared_vent_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("vent_pos", vd.get("pos", Vector2.ZERO))
		_vent_markers_root.add_child(mi)
		_vent_marker_nodes.append(mi)
	_vents_dirty = true


func _update_spawn_beacons(force_heights: bool = false) -> void:
	if sim == null or camera == null:
		return
	var cam_xz: Vector2 = camera.focus_xz
	var cam_changed: bool = cam_xz.distance_squared_to(_last_beacon_cam_xz) > 1e-4
	if cam_changed:
		_last_beacon_cam_xz = cam_xz
	if force_heights or _spawns_dirty or cam_changed:
		_spawns_dirty = false
		for i in range(_spawn_beacons.size()):
			var b: Node3D = _spawn_beacons[i]
			if i < _cached_spawns.size():
				var sp: Vector2 = _cached_spawns[i]
				var wx: float = cam_xz.x + GameSession.wrap_delta_1d(cam_xz.x, sp.x, _world_size)
				var wz: float = cam_xz.y + GameSession.wrap_delta_1d(cam_xz.y, sp.y, _world_size)
				var hy: float = maxf(float(sim.call("get_terrain_height", sp.x, sp.y)), float(sim.call("get_liquid_surface", sp.x, sp.y)))
				b.position = Vector3(wx, hy, wz)
				b.visible = true
			else:
				b.visible = false

	if _vent_markers_root != null:
		var vent_vis: bool = (_active_tool == Tool.VENT)
		_vent_markers_root.visible = vent_vis
		if vent_vis and (force_heights or _vents_dirty or cam_changed):
			_vents_dirty = false
			for mi in _vent_marker_nodes:
				if not is_instance_valid(mi):
					continue
				var vp: Vector2 = mi.get_meta("vent_pos", Vector2.ZERO)
				var vy: float = float(sim.call("get_liquid_surface", vp.x, vp.y)) + 0.35
				mi.position = Vector3(
					cam_xz.x + GameSession.wrap_delta_1d(cam_xz.x, vp.x, _world_size),
					vy,
					cam_xz.y + GameSession.wrap_delta_1d(cam_xz.y, vp.y, _world_size)
				)

	# Lightweight pulse animation only on the active spawn beacon when SPAWN tool is selected
	if _active_tool == Tool.SPAWN and _selected_spawn_slot >= 0 and _selected_spawn_slot < _spawn_beacons.size():
		if _last_pulsed_spawn_slot >= 0 and _last_pulsed_spawn_slot != _selected_spawn_slot and _last_pulsed_spawn_slot < _spawn_beacons.size():
			_spawn_beacons[_last_pulsed_spawn_slot].scale = Vector3.ONE
		if _beacons_scale_default:
			_beacons_scale_default = false
			for i in range(_spawn_beacons.size()):
				if i != _selected_spawn_slot:
					_spawn_beacons[i].scale = Vector3.ONE
		_last_pulsed_spawn_slot = _selected_spawn_slot
		var s_mul: float = 1.15 + 0.08 * sin(_ui_time * 5.0)
		_spawn_beacons[_selected_spawn_slot].scale = Vector3.ONE * s_mul
	elif _last_pulsed_spawn_slot >= 0:
		if _last_pulsed_spawn_slot < _spawn_beacons.size():
			_spawn_beacons[_last_pulsed_spawn_slot].scale = Vector3.ONE
		_last_pulsed_spawn_slot = -1
		_beacons_scale_default = true


func _update_radar(dirty: bool) -> void:
	if _radar == null or camera == null:
		return
	_radar.update_radar_data(
		null,
		null,
		[],
		[],
		_cached_vents,
		[],
		0,
		_world_size,
		_biome_id,
		camera.focus_xz,
		camera.get_yaw_rad(),
		camera.distance,
		false,
		dirty,
		_terrain_ver_counter
	)


func _get_symmetry_points(wx: float, wz: float) -> Array[Vector2]:
	var x0: float = GameSession.wrap_coord(wx, _world_size)
	var z0: float = GameSession.wrap_coord(wz, _world_size)
	var pts: Array[Vector2] = [Vector2(x0, z0)]
	var mx: float = GameSession.wrap_coord(_world_size - x0, _world_size)
	var mz: float = GameSession.wrap_coord(_world_size - z0, _world_size)
	match _symmetry_mode:
		Symmetry.MIRROR_X:
			pts.append(Vector2(mx, z0))
		Symmetry.ROT_180:
			pts.append(Vector2(mx, mz))
		Symmetry.QUAD_4X:
			pts.append(Vector2(mx, z0))
			pts.append(Vector2(x0, mz))
			pts.append(Vector2(mx, mz))
	return pts


func _raycast_terrain_fast(screen_pos: Vector2) -> Dictionary:
	if camera == null or sim == null or not sim.has_method("editor_raycast"):
		return {"hit": false}
	var ro: Vector3 = camera.project_ray_origin(screen_pos)
	var rd: Vector3 = camera.project_ray_normal(screen_pos)
	return sim.call("editor_raycast", ro.x, ro.y, ro.z, rd.x, rd.y, rd.z) as Dictionary


func _update_brush_rings() -> void:
	if not _hover_valid or sim == null or not sim.has_method("editor_sample_ring"):
		if _last_ring_visible != 0:
			_last_ring_visible = 0
			_ring_dirty = true
			for mi in _brush_ring_nodes:
				mi.visible = false
		return

	var shift_held: bool = Input.is_key_pressed(KEY_SHIFT)
	var cam_xz: Vector2 = camera.focus_xz
	var mode_key: int = _active_tool | (_symmetry_mode << 4) | ((1 if shift_held else 0) << 8) | (_selected_spawn_slot << 9) | ((1 if _geothermal_mode else 0) << 13)
	if not _ring_dirty \
		and _last_ring_visible == 1 \
		and mode_key == _last_ring_mode \
		and _last_ring_rad == _brush_radius \
		and _last_ring_terrain_ver == _terrain_ver_counter \
		and _hover_world_xz.distance_squared_to(_last_ring_pos) <= 1e-4 \
		and cam_xz.distance_squared_to(_last_ring_cam_xz) <= 1e-4:
		return
	_ring_dirty = false
	_last_ring_visible = 1
	_last_ring_mode = mode_key
	_last_ring_rad = _brush_radius
	_last_ring_pos = _hover_world_xz
	_last_ring_cam_xz = cam_xz
	_last_ring_terrain_ver = _terrain_ver_counter

	var pts: Array[Vector2] = _get_symmetry_points(_hover_world_xz.x, _hover_world_xz.y)
	var tool_col: Color = TOOL_META[_active_tool]["color"]
	if _active_tool == Tool.SPAWN:
		tool_col = GameConstants.LIVERIES[_selected_spawn_slot % GameConstants.LIVERIES.size()]["emissive"]
	elif _active_tool == Tool.VENT:
		tool_col = Color(1.0, 0.30, 0.24) if shift_held else (Color(1.0, 0.46, 0.14) if _geothermal_mode else Color(0.76, 0.42, 1.0))
	elif shift_held and (_active_tool == Tool.RAISE or _active_tool == Tool.WATER_ADD):
		tool_col = Color(1.0, 0.36, 0.24)

	var ring_r: float = _brush_radius
	if _active_tool == Tool.SPAWN:
		ring_r = 4.2
	elif _active_tool == Tool.VENT:
		ring_r = clampf(_brush_radius * 0.42, 1.8, 5.8)

	var band_w: float = clampf(ring_r * 0.085, 0.22, 0.72)
	for i in range(_brush_ring_nodes.size()):
		var mi: MeshInstance3D = _brush_ring_nodes[i]
		if i >= pts.size():
			mi.visible = false
			continue
		mi.visible = true
		var alpha_mul: float = 0.92 if i == 0 else 0.46
		var c_pt: Vector2 = pts[i]
		var cx_cam: float = cam_xz.x + GameSession.wrap_delta_1d(cam_xz.x, c_pt.x, _world_size)
		var cz_cam: float = cam_xz.y + GameSession.wrap_delta_1d(cam_xz.y, c_pt.y, _world_size)

		# Single C++ call samples all RING_SEGS+1 surface elevations around this brush circle!
		var heights: Array = sim.call("editor_sample_ring", c_pt.x, c_pt.y, ring_r, RING_SEGS) as Array
		var im := mi.mesh as ImmediateMesh
		im.clear_surfaces()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var c_inner := Color(tool_col.r, tool_col.g, tool_col.b, alpha_mul)
		var c_outer := Color(tool_col.r, tool_col.g, tool_col.b, alpha_mul * 0.15)
		var r_in: float = maxf(0.4, ring_r - band_w * 0.5)
		var r_out: float = ring_r + band_w * 0.5
		for s in range(RING_SEGS + 1):
			var a: float = (TAU * float(s)) / float(RING_SEGS)
			var ca: float = cos(a)
			var sa: float = sin(a)
			var hy: float = float(heights[s]) + 0.26
			im.surface_set_color(c_inner)
			im.surface_add_vertex(Vector3(cx_cam + ca * r_in, hy, cz_cam + sa * r_in))
			im.surface_set_color(c_outer)
			im.surface_add_vertex(Vector3(cx_cam + ca * r_out, hy, cz_cam + sa * r_out))
		im.surface_end()

		# Crisp center crosshair quad strip on primary brush reticle
		if i == 0:
			var ch_y: float = maxf(_hover_height, _hover_height + maxf(_hover_water, _hover_pool)) + 0.34
			var arm: float = clampf(ring_r * 0.14, 0.55, 1.35)
			var w: float = 0.09
			var c_hi := Color(1.0, 1.0, 1.0, 0.90)
			im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			# X bar
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam - arm, ch_y, cz_cam - w))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam + arm, ch_y, cz_cam - w))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam + arm, ch_y, cz_cam + w))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam - arm, ch_y, cz_cam - w))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam + arm, ch_y, cz_cam + w))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam - arm, ch_y, cz_cam + w))
			# Z bar
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam - w, ch_y, cz_cam - arm))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam + w, ch_y, cz_cam - arm))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam + w, ch_y, cz_cam + arm))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam - w, ch_y, cz_cam - arm))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam + w, ch_y, cz_cam + arm))
			im.surface_set_color(c_hi); im.surface_add_vertex(Vector3(cx_cam - w, ch_y, cz_cam + arm))
			im.surface_end()


func _points_overlap_spawns(pts: Array[Vector2], margin: float) -> bool:
	if _cached_spawns.is_empty():
		return false
	var margin_sq: float = margin * margin
	for sp_v in _cached_spawns:
		var sp: Vector2 = sp_v
		for p in pts:
			var dx: float = GameSession.wrap_delta_1d(sp.x, p.x, _world_size)
			var dz: float = GameSession.wrap_delta_1d(sp.y, p.y, _world_size)
			if dx * dx + dz * dz <= margin_sq:
				return true
	return false


func _stamp_tool_at(center_xz: Vector2, step_weight: float, is_initial_click: bool) -> void:
	var shift_held: bool = Input.is_key_pressed(KEY_SHIFT)
	var pts: Array[Vector2] = _get_symmetry_points(center_xz.x, center_xz.y)

	match _active_tool:
		Tool.RAISE:
			if not sim.has_method("editor_sculpt_profile"):
				return
			var dh: float = _brush_strength * step_weight * (-1.0 if shift_held else 1.0)
			for p in pts:
				sim.call("editor_sculpt_profile", p.x, p.y, _brush_radius, dh, _brush_profile)
			if not _stroke_beacon_h_dirty and _points_overlap_spawns(pts, _brush_radius + 3.0):
				_stroke_beacon_h_dirty = true
		Tool.LOWER:
			if not sim.has_method("editor_sculpt_profile"):
				return
			var dh: float = _brush_strength * step_weight * (1.0 if shift_held else -1.0)
			for p in pts:
				sim.call("editor_sculpt_profile", p.x, p.y, _brush_radius, dh, _brush_profile)
			if not _stroke_beacon_h_dirty and _points_overlap_spawns(pts, _brush_radius + 3.0):
				_stroke_beacon_h_dirty = true
		Tool.FLATTEN:
			if not sim.has_method("editor_flatten"):
				return
			if is_initial_click:
				_flatten_target_h = float(sim.call("get_terrain_height", center_xz.x, center_xz.y))
			var st: float = clampf(_brush_strength * step_weight * 0.85, 0.06, 0.92)
			for p in pts:
				sim.call("editor_flatten", p.x, p.y, _brush_radius, _flatten_target_h, st)
			if not _stroke_beacon_h_dirty and _points_overlap_spawns(pts, _brush_radius + 3.0):
				_stroke_beacon_h_dirty = true
		Tool.SMOOTH:
			if not sim.has_method("editor_smooth"):
				return
			var st: float = clampf(_brush_strength * step_weight * 0.80, 0.06, 0.85)
			for p in pts:
				sim.call("editor_smooth", p.x, p.y, _brush_radius, st)
			if not _stroke_beacon_h_dirty and _points_overlap_spawns(pts, _brush_radius + 3.0):
				_stroke_beacon_h_dirty = true
		Tool.WATER_ADD:
			if not sim.has_method("editor_paint_water"):
				return
			var dw: float = _brush_strength * step_weight * 1.15 * (-1.0 if shift_held else 1.0)
			for p in pts:
				sim.call("editor_paint_water", p.x, p.y, _brush_radius, dw)
			_water_stroke_dirty = true
			if not _stroke_beacon_h_dirty and _points_overlap_spawns(pts, _brush_radius + 3.0):
				_stroke_beacon_h_dirty = true
		Tool.WATER_DRAIN:
			if not sim.has_method("editor_paint_water"):
				return
			var dw: float = -_brush_strength * step_weight * 1.35
			for p in pts:
				sim.call("editor_paint_water", p.x, p.y, _brush_radius, dw)
			_water_stroke_dirty = true
			if not _stroke_beacon_h_dirty and _points_overlap_spawns(pts, _brush_radius + 3.0):
				_stroke_beacon_h_dirty = true
		Tool.VENT:
			if not is_initial_click:
				return
			var vr: float = clampf(_brush_radius * 0.42, 1.8, 5.8)
			if shift_held:
				if not sim.has_method("editor_remove_vent"):
					return
				for p in pts:
					sim.call("editor_remove_vent", p.x, p.y, maxf(vr * 1.4, 4.5))
				_show_toast("ERASED ENERGY VENTS IN BRUSH", Color(1.0, 0.56, 0.36))
			else:
				if not sim.has_method("editor_add_vent"):
					return
				for p in pts:
					sim.call("editor_add_vent", p.x, p.y, vr, _geothermal_mode)
				_show_toast("PLACED %d %s" % [pts.size(), "GEOTHERMAL VENT(S)" if _geothermal_mode else "ENERGY POOL(S)"], Color(0.80, 0.56, 1.0))
			_stroke_vents_dirty = true
		Tool.SPAWN:
			if not is_initial_click or not sim.has_method("editor_set_spawn"):
				return
			for idx in range(pts.size()):
				var slot_i: int = (_selected_spawn_slot + idx) % GameConstants.MAX_PLAYERS
				sim.call("editor_set_spawn", slot_i, pts[idx].x, pts[idx].y)
			_show_toast("PLACED SPAWN P%d%s" % [_selected_spawn_slot + 1, (" (+%d SYMMETRIC)" % (pts.size() - 1)) if pts.size() > 1 else ""], Color(0.32, 0.94, 0.64))
			_stroke_spawns_dirty = true


func _apply_brush_stroke(delta: float, is_initial_click: bool) -> void:
	if not _hover_valid or sim == null:
		return
	_stroke_vents_dirty = false
	_stroke_spawns_dirty = false
	_stroke_beacon_h_dirty = false
	if is_initial_click or _active_tool == Tool.VENT or _active_tool == Tool.SPAWN:
		_stamp_tool_at(_hover_world_xz, 0.16 if is_initial_click else delta * 5.0, is_initial_click)
		_last_paint_xz = _hover_world_xz
	else:
		# Smooth toroidal interpolation along drag path -> zero polka-dot gaps on fast drags!
		var d_vec: Vector2 = GameSession.wrap_delta_2d(_last_paint_xz, _hover_world_xz, _world_size)
		var dist: float = d_vec.length()
		var spacing: float = maxf(0.45, _brush_radius * 0.25)
		var steps: int = clampi(int(ceil(dist / spacing)), 1, 12)
		var per_step_weight: float = (delta * 5.2) / float(steps)
		for s in range(1, steps + 1):
			var frac: float = float(s) / float(steps)
			var pt := Vector2(
				GameSession.wrap_coord(_last_paint_xz.x + d_vec.x * frac, _world_size),
				GameSession.wrap_coord(_last_paint_xz.y + d_vec.y * frac, _world_size)
			)
			_stamp_tool_at(pt, per_step_weight, false)
		_last_paint_xz = _hover_world_xz

	_sync_terrain_textures(_stroke_vents_dirty, _stroke_spawns_dirty, _stroke_beacon_h_dirty)


func _input(event: InputEvent) -> void:
	# Intercept Ctrl + Mouse Wheel BEFORE TacticalCamera so brush resize never zooms camera
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and Input.is_key_pressed(KEY_CTRL):
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_brush_radius = clampf(_brush_radius + 1.0, 2.0, 22.0)
				_radius_slider.value = _brush_radius
				get_viewport().set_input_as_handled()
				return
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_brush_radius = clampf(_brush_radius - 1.0, 2.0, 22.0)
				_radius_slider.value = _brush_radius
				get_viewport().set_input_as_handled()
				return


func _unhandled_input(event: InputEvent) -> void:
	if _map_name_edit != null and _map_name_edit.has_focus():
		if event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			_map_name_edit.release_focus()
		return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.ctrl_pressed and ke.keycode == KEY_Z:
				if ke.shift_pressed:
					_perform_redo()
				else:
					_perform_undo()
				get_viewport().set_input_as_handled()
				return
			if ke.ctrl_pressed and ke.keycode == KEY_Y:
				_perform_redo()
				get_viewport().set_input_as_handled()
				return
			if ke.ctrl_pressed and ke.keycode == KEY_S:
				_on_save_map_pressed()
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_TAB:
				_docks_visible = not _docks_visible
				if _left_panel != null:
					_left_panel.visible = _docks_visible
				if _right_panel != null:
					_right_panel.visible = _docks_visible
				_show_toast("DOCKS %s (TAB)" % ("SHOWN" if _docks_visible else "HIDDEN"), Color(0.55, 0.88, 1.0))
				get_viewport().set_input_as_handled()
				return
			if ke.keycode >= KEY_1 and ke.keycode <= KEY_8:
				_select_tool(ke.keycode - KEY_1)
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_BRACKETLEFT:
				_brush_radius = clampf(_brush_radius - 1.5, 2.0, 22.0)
				_radius_slider.value = _brush_radius
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_BRACKETRIGHT:
				_brush_radius = clampf(_brush_radius + 1.5, 2.0, 22.0)
				_radius_slider.value = _brush_radius
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_H:
				camera.reset_view(_world_size * 0.5, _world_size * 0.5, 48.0, 52.0, 0.0)
				get_viewport().set_input_as_handled()
				return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var rc: Dictionary = _raycast_terrain_fast(mb.position)
				if bool(rc.get("hit", false)):
					_apply_raycast_result(rc)
					_push_undo_snapshot()
					_is_painting = true
					_water_stroke_dirty = false
					_paint_accum = 0.0
					_last_paint_xz = _hover_world_xz
					_apply_brush_stroke(0.016, true)
					get_viewport().set_input_as_handled()
			else:
				_finish_paint_stroke()


func _finish_paint_stroke() -> void:
	_is_painting = false
	if _water_stroke_dirty and sim != null and sim.has_method("editor_settle_water"):
		_water_stroke_dirty = false
		sim.call("editor_settle_water", 32)
		_sync_terrain_textures(false)


func _apply_raycast_result(rc: Dictionary) -> void:
	_hover_valid = bool(rc.get("hit", false))
	if not _hover_valid:
		return
	_hover_world_xz = rc.get("xz", Vector2.ZERO)
	_hover_height = float(rc.get("height", 0.0))
	_hover_water = float(rc.get("water_depth", 0.0))
	_hover_pool = float(rc.get("pool_depth", 0.0))
	_hover_buildable = bool(rc.get("buildable", false))
	if _coords_label != null:
		_coords_label.text = "X: %5.1f  Z: %5.1f  H: %+5.2fu  WATER: %.2fu  POOL: %.2fu" % [
			_hover_world_xz.x, _hover_world_xz.y, _hover_height, _hover_water, _hover_pool
		]
	if _status_pill_label != null:
		if _hover_pool > 0.12:
			_status_pill_label.text = "[ENERGY POOL]"
			_status_pill_label.add_theme_color_override("font_color", Color(0.82, 0.56, 1.0))
		elif _hover_water > 0.16:
			_status_pill_label.text = "[WATER]"
			_status_pill_label.add_theme_color_override("font_color", Color(0.36, 0.82, 1.0))
		elif _hover_buildable:
			_status_pill_label.text = "[BUILDABLE]"
			_status_pill_label.add_theme_color_override("font_color", Color(0.28, 0.96, 0.56))
		else:
			_status_pill_label.text = "[TOO STEEP]"
			_status_pill_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.32))


func _process(delta: float) -> void:
	_ui_time += delta
	if camera != null:
		camera.input_enabled = not (_map_name_edit != null and _map_name_edit.has_focus())
	if planetary_world != null and camera != null:
		planetary_world.snap_to_camera(camera.focus_xz)

	var vp := get_viewport()
	if vp != null and vp.gui_get_hovered_control() == null:
		var mpos: Vector2 = vp.get_mouse_position()
		if _raycast_dirty or _is_painting or (camera != null and camera.moved_this_frame) or mpos.distance_squared_to(_last_mouse_pos) > 0.25:
			_last_mouse_pos = mpos
			_raycast_dirty = false
			_apply_raycast_result(_raycast_terrain_fast(mpos))
	else:
		_hover_valid = false
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _is_painting:
			_finish_paint_stroke()

	if _is_painting and _hover_valid and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if _active_tool != Tool.VENT and _active_tool != Tool.SPAWN:
			_paint_accum += delta
			if _paint_accum >= 0.022:
				_apply_brush_stroke(_paint_accum, false)
				_paint_accum = 0.0
	elif _is_painting and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_finish_paint_stroke()

	# Live real-time hydraulic flow animation in Map Editor when water is painted or a dam is breached!
	if sim != null and sim.has_method("editor_step_water"):
		if bool(sim.call("editor_step_water", minf(delta, 0.033))):
			_sync_terrain_textures(false)

	_update_brush_rings()
	_update_spawn_beacons(false)
	if camera != null and camera.moved_this_frame:
		_update_radar(false)

	if _toast_timer > 0.0 and _toast_panel != null:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_panel.visible = false
		elif _toast_timer < 0.45:
			_toast_panel.modulate.a = clampf(_toast_timer / 0.45, 0.0, 1.0)


func _slugify_map_name(raw: String) -> String:
	var s: String = raw.strip_edges().to_lower()
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		var code: int = ch.unicode_at(0)
		if (code >= 97 and code <= 122) or (code >= 48 and code <= 57):
			out += ch
		elif ch == " " or ch == "-" or ch == "_":
			if not out.ends_with("_") and not out.is_empty():
				out += "_"
	out = out.trim_suffix("_")
	return out if not out.is_empty() else "custom_sector"


func _save_current_map() -> String:
	if sim == null or not sim.has_method("editor_save_map"):
		return ""
	GameSession.ensure_custom_maps_dir()
	var display_name: String = _map_name_edit.text.strip_edges() if _map_name_edit != null else "CUSTOM SECTOR"
	if display_name.is_empty():
		display_name = "CUSTOM SECTOR"
	if sim.has_method("editor_set_meta"):
		sim.call("editor_set_meta", display_name, _biome_id)
	var slug: String = _slugify_map_name(display_name)
	var vpath: String = "%s/%s.llmap" % [GameSession.CUSTOM_MAPS_DIR, slug]
	if bool(sim.call("editor_save_map", ProjectSettings.globalize_path(vpath))):
		_current_saved_path = vpath
		_refresh_saved_maps_list()
		return vpath
	return ""


func _on_save_map_pressed() -> void:
	var saved: String = _save_current_map()
	if not saved.is_empty():
		_show_toast("SAVED MAP: %s" % saved.get_file(), Color(0.28, 0.96, 0.56))
	else:
		_show_toast("ERROR: FAILED TO SAVE MAP FILE", Color(1.0, 0.34, 0.34))


func _load_map_file(vpath: String, record_undo: bool = true) -> bool:
	if sim == null or not sim.has_method("editor_load_map"):
		return false
	var abs_path: String = ProjectSettings.globalize_path(vpath) if (vpath.begins_with("user://") or vpath.begins_with("res://")) else vpath
	if record_undo:
		_push_undo_snapshot()
	if bool(sim.call("editor_load_map", abs_path)):
		_current_saved_path = vpath
		_sync_meta_from_sim()
		_apply_environment_settings()
		_sync_terrain_textures(true, true)
		camera.reset_view(_world_size * 0.5, _world_size * 0.5, 48.0, 52.0, 0.0)
		_show_toast("LOADED MAP: %s" % vpath.get_file(), Color(0.42, 0.90, 1.0))
		return true
	return false


func _refresh_saved_maps_list() -> void:
	if _saved_maps_vbox == null:
		return
	for c in _saved_maps_vbox.get_children():
		c.queue_free()
	var maps: Array[Dictionary] = GameSession.list_custom_maps()
	if _saved_maps_count_label != null:
		_saved_maps_count_label.text = "SAVED CUSTOM MAPS (%d)" % maps.size()
	if maps.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No saved maps yet.\nSculpt terrain & click SAVE."
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 11)
		empty_lbl.add_theme_color_override("font_color", Color(0.62, 0.72, 0.86))
		_saved_maps_vbox.add_child(empty_lbl)
		return
	for entry in maps:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var vpath: String = String(entry["path"])
		var mname: String = String(entry["name"])
		var ws: int = int(round(float(entry.get("world_size", 144.0))))
		var load_btn := _make_pill_button("%s (%du)" % [mname.substr(0, 16), ws], Color(0.24, 0.44, 0.76) if vpath != _current_saved_path else Color(0.18, 0.68, 0.46), Vector2(0, 28))
		load_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		load_btn.tooltip_text = vpath
		var vp_cap: String = vpath
		load_btn.pressed.connect(func() -> void: _load_map_file(vp_cap, true))
		var del_btn := _make_pill_button("X", Color(0.76, 0.20, 0.22), Vector2(28, 28))
		del_btn.tooltip_text = "Delete saved map"
		del_btn.pressed.connect(func() -> void:
			if DirAccess.remove_absolute(ProjectSettings.globalize_path(vp_cap)) == OK:
				if GameSession.custom_map_path == vp_cap:
					GameSession.clear_custom_map_path()
				_refresh_saved_maps_list()
				_show_toast("DELETED MAP: %s" % vp_cap.get_file(), Color(1.0, 0.52, 0.36))
		)
		row.add_child(load_btn)
		row.add_child(del_btn)
		_saved_maps_vbox.add_child(row)


func _on_play_in_skirmish() -> void:
	if GameSession.is_transitioning(get_tree()):
		return
	var saved: String = _save_current_map()
	if saved.is_empty():
		_show_toast("SAVE MAP FIRST BEFORE PLAYTEST", Color(1.0, 0.44, 0.34))
		return
	GameSession.set_custom_map_path(saved)
	get_tree().root.set_meta("setup_preset_hotseat", false)
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MatchSetup.tscn", 0.26, 0.26)


func _on_back_to_menu() -> void:
	if GameSession.is_transitioning(get_tree()):
		return
	GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MainMenu.tscn", 0.26, 0.26)
