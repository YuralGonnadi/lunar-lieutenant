extends Control

## 1:1 Godot restoration of C++ App.cpp::drawSetupUI()
## Includes live generated topographic terrain preview via LLSimBridge + live 3D Citadel preview + RussoOne/ChakraPetch fonts.

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"

const BIOMES := [
	{"id": 0, "name": "LUNA", "subtitle": "Earth's Moon - Basalt mares & cratered silver highlands", "low": Color(0.052, 0.055, 0.060), "vent": Color(0.38, 0.16, 0.62)},
	{"id": 1, "name": "MARS", "subtitle": "Red Planet - Iron-oxide canyons, mesas & dust dunes", "low": Color(0.082, 0.038, 0.026), "vent": Color(0.42, 0.18, 0.60)},
	{"id": 2, "name": "EUROPA", "subtitle": "Jovian Ice Moon - Glacial crust & mineral lineae", "low": Color(0.052, 0.082, 0.122), "vent": Color(0.36, 0.16, 0.64)},
	{"id": 3, "name": "TITAN", "subtitle": "Saturnian Moon - Hydrocarbon dunes & cryo-basins", "low": Color(0.062, 0.046, 0.034), "vent": Color(0.40, 0.16, 0.62)},
	{"id": 4, "name": "TRITON", "subtitle": "Neptunian Cryo-Moon - Nitrogen frost & cantaloupe ridges", "low": Color(0.042, 0.056, 0.092), "vent": Color(0.36, 0.16, 0.64)},
	{"id": 5, "name": "MIRANDA", "subtitle": "Uranian Moon - Chevron fault-scarps & ice coronae", "low": Color(0.044, 0.052, 0.064), "vent": Color(0.36, 0.16, 0.62)},
]

const MAP_SIZES := [108.0, 144.0, 192.0]
const WIND_NAMES := ["CALM", "LIGHT", "GALE"]
const CLOCK_VALS := [0, 30, 60]
const TREATY_VALS := [0, 3, 5, 10]
const BOT_SKILLS := [
	"ROOKIE SPARK", "CADET ORBIT", "ENSIGN CRATER", "SCOUT VANCE", "CAPTAIN ARIS",
	"MAJOR BASALT", "COMMANDER NYX", "COLONEL KRAG", "ADMIRAL VEX", "PHANTOM OVERLORD"
]

const FACTIONS := [
	{"code": "IRONWORKS", "name": "Vulcan Ironworks", "commander": "Commander Vance", "tagline": "Cog-wheel foundry citadel with diagonal hazard deck", "accent": Color(0.98, 0.72, 0.16)},
	{"code": "BIOSPHERE", "name": "Solstice Biosphere", "commander": "Chief Botanist Aris", "tagline": "Tri-lobe sculpted orbital pod & recessed iris cockpit", "accent": Color(0.28, 0.94, 0.56)},
	{"code": "AETHERIUM", "name": "Aetherium Directorate", "commander": "Director Nyx", "tagline": "Swept delta-fin stabilizer wings & cryo core", "accent": Color(0.30, 0.84, 1.00)},
	{"code": "RUSTBELT", "name": "Cinder Salvage Guild", "commander": "Foreman Krag", "tagline": "Reinforced ring-barge hull & quad radial sponsons", "accent": Color(0.96, 0.36, 0.24)},
]

const LIVERIES := GameConstants.LIVERIES

var _config: Dictionary = {}
var _slot_controls: Array[Dictionary] = []
var _biome_buttons: Array[Button] = []
var _size_buttons: Array[Button] = []
var _wind_buttons: Array[Button] = []
var _clock_buttons: Array[Button] = []
var _fog_buttons: Array[Button] = []
var _treaty_buttons: Array[Button] = []
var _citadel_color_buttons: Array[Button] = []
var _citadel_faction_buttons: Array[Button] = []
var _selected_slot_idx: int = 0
var _is_hotseat: bool = false
var _bot_modal: BotRosterModal = null
var _bot_modal_slot: int = 1

var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null
var _preview_sim: Node = null
var _preview_sig: String = ""

@onready var _slots_vbox: VBoxContainer = %SlotsVBox
@onready var _biome_card: PanelContainer = %BiomeCard
@onready var _terrain_preview: SectorRadar = %TerrainPreviewRadar
@onready var _biome_grid: GridContainer = %BiomeGrid
@onready var _biome_title: Label = %BiomeTitle
@onready var _biome_subtitle: Label = %BiomeSubtitle
@onready var _size_hbox: HBoxContainer = %SizeHBox
@onready var _wind_hbox: HBoxContainer = %WindHBox
@onready var _clock_hbox: HBoxContainer = %ClockHBox
@onready var _fog_hbox: HBoxContainer = %FogHBox
@onready var _treaty_hbox: HBoxContainer = %TreatyHBox
@onready var _seed_label: Label = %SeedLabel
@onready var _randomize_seed_btn: Button = %RandomizeSeedBtn
@onready var _graphics_toggle_btn: Button = %GraphicsToggleBtn
@onready var _citadel_card: PanelContainer = %CitadelInfoCard
@onready var _citadel_info_title: Label = %CitadelInfoTitle
@onready var _citadel_commander: Label = %CitadelCommander
@onready var _citadel_info_sub: Label = %CitadelInfoSub
@onready var _citadel_preview_3d: UnitPreview3D = %CitadelPreview3D
@onready var _citadel_color_grid: GridContainer = %CitadelColorGrid
@onready var _citadel_faction_grid: GridContainer = %CitadelFactionGrid
@onready var _back_btn: Button = %BackButton
@onready var _launch_btn: Button = %LaunchButton


func _ready() -> void:
	_load_prototype_fonts()
	if ClassDB.class_exists(&"LLSimBridge"):
		_preview_sim = ClassDB.instantiate(&"LLSimBridge")
		add_child(_preview_sim)
		if _preview_sim.has_method("load_data"):
			_preview_sim.load_data(ProjectSettings.globalize_path("res://data"))

	_init_default_config()
	_build_player_slot_rows()
	_build_citadel_selectors()
	_build_biome_grid()
	_build_option_rows()
	_bot_modal = BotRosterModal.new()
	add_child(_bot_modal)
	_bot_modal.bot_selected.connect(_on_bot_roster_selected)
	_apply_fonts_recursive(self)

	_randomize_seed_btn.pressed.connect(_on_randomize_seed)
	_graphics_toggle_btn.pressed.connect(_on_graphics_toggle)
	_back_btn.pressed.connect(_on_back_pressed)
	_launch_btn.pressed.connect(_on_launch_pressed)

	_refresh_all()
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.26)


func _load_prototype_fonts() -> void:
	if ResourceLoader.exists(FONT_DISPLAY_PATH):
		_font_display = load(FONT_DISPLAY_PATH) as Font
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH) as Font
	if ResourceLoader.exists(FONT_SEMI_PATH):
		_font_semi = load(FONT_SEMI_PATH) as Font


func _apply_fonts_recursive(node: Node) -> void:
	if node is Label:
		var lbl := node as Label
		var sz: int = lbl.get_theme_font_size("font_size")
		var f: Font = _font_display if sz >= 19 else (_font_bold if sz >= 15 else _font_semi)
		if f != null:
			lbl.add_theme_font_override("font", f)
	elif node is Button:
		var btn := node as Button
		btn.focus_mode = Control.FOCUS_NONE
		var sz: int = btn.get_theme_font_size("font_size")
		var f: Font = _font_display if sz >= 19 else _font_bold
		if f != null:
			btn.add_theme_font_override("font", f)
	for child in node.get_children():
		_apply_fonts_recursive(child)


func _init_default_config() -> void:
	var ultra: bool = GameSession.ultra_sdfgi
	var hotseat: bool = bool(get_tree().root.get_meta("setup_preset_hotseat", false))
	_is_hotseat = hotseat
	var feat_fac: int = int(get_tree().root.get_meta("featured_faction", 0)) % 4
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var init_seed: int = rng.randi_range(100000, 999999)

	var plist: Array = []
	for i in range(GameConstants.MAX_PLAYERS):
		var k: int = 0 if i == 0 else (0 if (hotseat and i == 1) else (1 if i == 1 else 2))
		var b_tier: int = clampi(i * 2, 0, 9)
		var pname: String = "LIEUTENANT" if i == 0 else ("COMMANDER 2" if (hotseat and i == 1) else String(GameConstants.BOT_ROSTER[b_tier]["name"]))
		plist.append({
			"name": pname,
			"kind": k,
			"faction_id": (feat_fac + i) % 4,
			"color_id": i % LIVERIES.size(),
			"team": i % GameConstants.TEAM_SHAPES.size(),
			"bot_skill": b_tier,
		})

	_config = {
		"seed": init_seed,
		"biome_id": 0,
		"map_type": init_seed % 5,
		"world_size": 144.0,
		"wind_mode": 1,
		"turn_time_sec": 60,
		"fog_enabled": true,
		"treaty_rounds": 0,
		"ultra_sdfgi": ultra,
		"players": plist,
	}


func _make_style(bg: Color, border: Color, border_w: int = 2, corner_r: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(corner_r)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _style_button(btn: Button, active: bool, accent: Color = Color(0.36, 0.78, 1.0), fill_override: Color = Color(-1, 0, 0)) -> void:
	var base_bg: Color = fill_override if fill_override.r >= 0.0 else (Color(0.11, 0.26, 0.40, 0.96) if active else Color(0.07, 0.10, 0.16, 0.92))
	var hover_bg: Color = base_bg.lightened(0.12)
	var brd: Color = accent if active else Color(0.28, 0.44, 0.64, 0.74)
	btn.add_theme_stylebox_override("normal", _make_style(base_bg, brd, 2 if active else 1, 6))
	btn.add_theme_stylebox_override("hover", _make_style(hover_bg, accent.lightened(0.12), 2, 6))
	btn.add_theme_stylebox_override("pressed", _make_style(base_bg.lightened(0.18), accent, 2, 6))
	btn.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0) if active else Color(0.84, 0.90, 0.96))


func _build_player_slot_rows() -> void:
	for child in _slots_vbox.get_children():
		child.queue_free()
	_slot_controls.clear()

	for i in range(GameConstants.MAX_PLAYERS):
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 72)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 6)
		card.add_child(vbox)

		var hdr := Label.new()
		hdr.add_theme_font_size_override("font_size", 16)
		vbox.add_child(hdr)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		vbox.add_child(row)

		var kind_btn := Button.new()
		kind_btn.custom_minimum_size = Vector2(110, 36)
		kind_btn.add_theme_font_size_override("font_size", 14)
		row.add_child(kind_btn)

		var fac_btn := Button.new()
		fac_btn.custom_minimum_size = Vector2(150, 36)
		fac_btn.add_theme_font_size_override("font_size", 14)
		row.add_child(fac_btn)

		var col_btn := Button.new()
		col_btn.custom_minimum_size = Vector2(38, 36)
		col_btn.add_theme_font_size_override("font_size", 12)
		row.add_child(col_btn)

		var team_icon := TeamShapeIcon.new()
		team_icon.custom_minimum_size = Vector2(24, 24)
		row.add_child(team_icon)

		var team_btn := Button.new()
		team_btn.custom_minimum_size = Vector2(106, 36)
		team_btn.add_theme_font_size_override("font_size", 13)
		row.add_child(team_btn)

		var skill_btn := Button.new()
		skill_btn.custom_minimum_size = Vector2(154, 36)
		skill_btn.add_theme_font_size_override("font_size", 12)
		row.add_child(skill_btn)

		var off_hint := Label.new()
		off_hint.text = "CLICK 'OFF' TO ENABLE COMMANDER"
		off_hint.add_theme_font_size_override("font_size", 13)
		off_hint.add_theme_color_override("font_color", Color(0.58, 0.68, 0.78, 0.85))
		off_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(off_hint)

		var idx := i
		kind_btn.pressed.connect(func():
			_selected_slot_idx = idx
			if idx > 0:
				_cycle_player_kind(idx)
			else:
				_refresh_slots()
		)
		fac_btn.pressed.connect(func():
			_selected_slot_idx = idx
			_cycle_player_faction(idx)
		)
		col_btn.pressed.connect(func():
			_selected_slot_idx = idx
			_cycle_player_color(idx)
		)
		team_btn.pressed.connect(func():
			_selected_slot_idx = idx
			_cycle_player_team(idx)
		)
		skill_btn.pressed.connect(func():
			_selected_slot_idx = idx
			_cycle_player_skill(idx)
		)

		_slots_vbox.add_child(card)
		_slot_controls.append({
			"card": card, "hdr": hdr, "kind_btn": kind_btn, "fac_btn": fac_btn,
			"col_btn": col_btn, "team_icon": team_icon, "team_btn": team_btn, "skill_btn": skill_btn, "off_hint": off_hint,
		})


func _build_citadel_selectors() -> void:
	for c in _citadel_color_grid.get_children():
		c.queue_free()
	_citadel_color_buttons.clear()
	for ci in range(LIVERIES.size()):
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(36, 28)
		btn.tooltip_text = String(LIVERIES[ci]["name"])
		var c_idx := ci
		btn.pressed.connect(func():
			if not _is_color_taken(c_idx, _selected_slot_idx):
				_config["players"][_selected_slot_idx]["color_id"] = c_idx
				_refresh_slots()
		)
		_citadel_color_grid.add_child(btn)
		_citadel_color_buttons.append(btn)

	for c in _citadel_faction_grid.get_children():
		c.queue_free()
	_citadel_faction_buttons.clear()
	for fi in range(FACTIONS.size()):
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(126, 30)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 12)
		btn.text = String(FACTIONS[fi]["code"])
		var f_idx := fi
		btn.pressed.connect(func():
			_config["players"][_selected_slot_idx]["faction_id"] = f_idx
			_refresh_slots()
		)
		_citadel_faction_grid.add_child(btn)
		_citadel_faction_buttons.append(btn)


func _build_biome_grid() -> void:
	for child in _biome_grid.get_children():
		child.queue_free()
	_biome_buttons.clear()
	for b in BIOMES:
		var btn := Button.new()
		btn.text = String(b["name"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 36)
		btn.add_theme_font_size_override("font_size", 14)
		var bid: int = int(b["id"])
		btn.pressed.connect(func():
			_config["biome_id"] = bid
			_refresh_sector_controls()
		)
		_biome_grid.add_child(btn)
		_biome_buttons.append(btn)


func _build_option_rows() -> void:
	_size_buttons = _populate_row(_size_hbox, ["108u", "144u", "192u"], func(k: int):
		_config["world_size"] = MAP_SIZES[k]
		_refresh_sector_controls()
	)
	_wind_buttons = _populate_row(_wind_hbox, WIND_NAMES, func(k: int):
		_config["wind_mode"] = k
		_refresh_sector_controls()
	)
	_clock_buttons = _populate_row(_clock_hbox, ["OFF", "30s", "60s"], func(k: int):
		_config["turn_time_sec"] = CLOCK_VALS[k]
		_refresh_sector_controls()
	)
	_fog_buttons = _populate_row(_fog_hbox, ["REVEALED", "TACTICAL FOG"], func(k: int):
		_config["fog_enabled"] = (k == 1)
		_refresh_sector_controls()
	)
	_treaty_buttons = _populate_row(_treaty_hbox, ["OFF", "3 GEN", "5 GEN", "10 GEN"], func(k: int):
		_config["treaty_rounds"] = TREATY_VALS[k]
		_refresh_sector_controls()
	)


func _populate_row(container: HBoxContainer, labels: Array, on_pick: Callable) -> Array[Button]:
	for child in container.get_children():
		child.queue_free()
	var btns: Array[Button] = []
	for k in range(labels.size()):
		var btn := Button.new()
		btn.text = String(labels[k])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 34)
		btn.add_theme_font_size_override("font_size", 14)
		var idx := k
		btn.pressed.connect(func(): on_pick.call(idx))
		container.add_child(btn)
		btns.append(btn)
	return btns


func _active_player_count() -> int:
	var c: int = 0
	for p in _config["players"]:
		if int(p["kind"]) != 2:
			c += 1
	return c


func _is_color_taken(color_idx: int, exclude_slot: int) -> bool:
	var players: Array = _config["players"]
	for i in range(players.size()):
		if i == exclude_slot:
			continue
		if int(players[i]["kind"]) != 2 and int(players[i]["color_id"]) == color_idx:
			return true
	return false


func _first_free_color(exclude_slot: int) -> int:
	for ci in range(LIVERIES.size()):
		if not _is_color_taken(ci, exclude_slot):
			return ci
	return exclude_slot % LIVERIES.size()


func _cycle_player_kind(idx: int) -> void:
	var p: Dictionary = _config["players"][idx]
	var cur: int = int(p["kind"])
	var nxt: int = 1
	if _is_hotseat:
		nxt = 2 if cur == 1 else (0 if cur == 2 else 1)
		if nxt == 2 and _active_player_count() <= 2:
			nxt = 0
	else:
		nxt = 2 if cur == 1 else 1
		if nxt == 2 and _active_player_count() <= 2:
			nxt = 1
	p["kind"] = nxt
	if nxt != 2 and _is_color_taken(int(p["color_id"]), idx):
		p["color_id"] = _first_free_color(idx)
	if nxt == 0:
		p["name"] = "COMMANDER %d" % (idx + 1)
	elif nxt == 1:
		var tier: int = clampi(int(p.get("bot_skill", 1)), 0, GameConstants.BOT_ROSTER.size() - 1)
		p["name"] = String(GameConstants.BOT_ROSTER[tier]["name"])
		_refresh_slots()
		_open_bot_roster_for_slot(idx)
		return
	_refresh_slots()


func _open_bot_roster_for_slot(idx: int) -> void:
	_bot_modal_slot = idx
	if _bot_modal != null:
		_bot_modal.open_for_slot(idx)


func _on_bot_roster_selected(tier: int, bot_name: String) -> void:
	if _bot_modal_slot >= 0 and _bot_modal_slot < _config["players"].size():
		_config["players"][_bot_modal_slot]["kind"] = 1
		_config["players"][_bot_modal_slot]["bot_skill"] = tier
		_config["players"][_bot_modal_slot]["name"] = bot_name
		if _is_color_taken(int(_config["players"][_bot_modal_slot]["color_id"]), _bot_modal_slot):
			_config["players"][_bot_modal_slot]["color_id"] = _first_free_color(_bot_modal_slot)
		_selected_slot_idx = _bot_modal_slot
		_refresh_slots()


func _cycle_player_faction(idx: int) -> void:
	_config["players"][idx]["faction_id"] = (int(_config["players"][idx]["faction_id"]) + 1) % FACTIONS.size()
	_refresh_slots()


func _cycle_player_color(idx: int) -> void:
	var cur: int = int(_config["players"][idx]["color_id"])
	for step in range(1, LIVERIES.size() + 1):
		var cand: int = (cur + step) % LIVERIES.size()
		if not _is_color_taken(cand, idx):
			_config["players"][idx]["color_id"] = cand
			break
	_refresh_slots()


func _cycle_player_team(idx: int) -> void:
	_config["players"][idx]["team"] = (int(_config["players"][idx]["team"]) + 1) % GameConstants.TEAM_SHAPES.size()
	_refresh_slots()


func _cycle_player_skill(idx: int) -> void:
	_open_bot_roster_for_slot(idx)


func _on_randomize_seed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var next_seed: int = rng.randi_range(100000, 999999)
	_config["seed"] = next_seed
	_config["map_type"] = next_seed % 5
	_refresh_sector_controls()


func _on_graphics_toggle() -> void:
	_config["ultra_sdfgi"] = not bool(_config["ultra_sdfgi"])
	var ultra: bool = bool(_config["ultra_sdfgi"])
	GameSession.ultra_sdfgi = ultra
	get_tree().root.set_meta("ultra_sdfgi", ultra)
	_refresh_sector_controls()


func _refresh_all() -> void:
	_refresh_slots()
	_refresh_sector_controls()


func _refresh_slots() -> void:
	var players: Array = _config["players"]
	for i in range(GameConstants.MAX_PLAYERS):
		var p: Dictionary = players[i]
		var ui: Dictionary = _slot_controls[i]
		var kind: int = int(p["kind"])
		var liv: Dictionary = LIVERIES[int(p["color_id"]) % LIVERIES.size()]
		var fac: Dictionary = FACTIONS[int(p["faction_id"]) % FACTIONS.size()]

		var card: PanelContainer = ui["card"]
		var brd: Color = Color(0.25, 0.30, 0.38, 0.50) if kind == 2 else liv["emissive"]
		card.add_theme_stylebox_override("panel", _make_style(Color(0.07, 0.10, 0.16, 0.94), brd, 2, 8))

		var hdr: Label = ui["hdr"]
		hdr.text = "SLOT %d // %s" % [i + 1, String(p["name"])]
		hdr.add_theme_color_override("font_color", Color(0.50, 0.55, 0.62) if kind == 2 else Color(0.96, 0.98, 1.0))

		var kind_btn: Button = ui["kind_btn"]
		kind_btn.text = "HUMAN" if kind == 0 else ("BOT AI" if kind == 1 else "OFF")
		_style_button(kind_btn, i == 0 or kind == 0)

		var active: bool = (kind != 2)
		ui["fac_btn"].visible = active
		ui["col_btn"].visible = false
		ui["team_icon"].visible = active
		ui["team_btn"].visible = active
		ui["skill_btn"].visible = (kind == 1)
		ui["off_hint"].visible = not active

		if active:
			ui["fac_btn"].text = String(fac["code"])
			_style_button(ui["fac_btn"], false, fac["accent"])
			ui["col_btn"].text = ""
			_style_button(ui["col_btn"], true, liv["emissive"], liv["primary"] * 0.85)
			var t_id: int = posmod(int(p["team"]), GameConstants.TEAM_SHAPES.size())
			ui["team_icon"].shape_id = t_id
			ui["team_icon"].fill_color = liv["emissive"]
			ui["team_btn"].text = String(GameConstants.TEAM_SHAPES[t_id]["name"])
			_style_button(ui["team_btn"], false)
			var b_tier: int = clampi(int(p["bot_skill"]), 0, GameConstants.BOT_ROSTER.size() - 1)
			var b_entry: Dictionary = GameConstants.BOT_ROSTER[b_tier]
			ui["skill_btn"].text = "BOT: %s" % String(b_entry["name"])
			_style_button(ui["skill_btn"], false, b_entry["color"])

	# Update Active Citadel card + live 3D rotating Core preview for the selected active slot
	if int(players[_selected_slot_idx]["kind"]) == 2:
		_selected_slot_idx = 0
	var p_sel: Dictionary = players[_selected_slot_idx]
	var f0_id: int = int(p_sel["faction_id"]) % FACTIONS.size()
	var f0: Dictionary = FACTIONS[f0_id]
	var c0_id: int = int(p_sel["color_id"]) % LIVERIES.size()
	var l0: Dictionary = LIVERIES[c0_id]
	_citadel_card.add_theme_stylebox_override("panel", _make_style(Color(0.022, 0.034, 0.064, 0.96), l0["emissive"], 2, 10))
	_citadel_info_title.text = "SLOT %d CITADEL // %s" % [_selected_slot_idx + 1, f0["code"]]
	_citadel_info_title.add_theme_color_override("font_color", l0["emissive"])
	_citadel_commander.text = String(f0["commander"])
	_citadel_info_sub.text = String(f0["tagline"])
	for ci in range(_citadel_color_buttons.size()):
		var liv_c: Dictionary = LIVERIES[ci]
		var taken: bool = _is_color_taken(ci, _selected_slot_idx)
		_citadel_color_buttons[ci].disabled = taken
		_citadel_color_buttons[ci].tooltip_text = ("%s (IN USE)" % String(liv_c["name"])) if taken else String(liv_c["name"])
		_style_button(_citadel_color_buttons[ci], ci == c0_id, Color(0.25, 0.28, 0.34) if taken else liv_c["emissive"], (liv_c["primary"] * 0.35) if taken else (liv_c["primary"] * 0.85))
	for fi in range(_citadel_faction_buttons.size()):
		var fac_f: Dictionary = FACTIONS[fi]
		_style_button(_citadel_faction_buttons[fi], fi == f0_id, fac_f["accent"])
	if _citadel_preview_3d != null:
		_citadel_preview_3d.set_preview_unit(0, f0_id, l0["primary"])


func _refresh_sector_controls() -> void:
	var bid: int = clampi(int(_config["biome_id"]), 0, BIOMES.size() - 1)
	var biome: Dictionary = BIOMES[bid]
	_biome_title.text = "PLANET: " + String(biome["name"])
	_biome_subtitle.text = String(biome["subtitle"])
	var card_bg: Color = biome["low"] * 0.78
	card_bg.a = 0.96
	_biome_card.add_theme_stylebox_override("panel", _make_style(card_bg, biome["vent"], 2, 10))

	for i in range(_biome_buttons.size()):
		_style_button(_biome_buttons[i], i == bid, BIOMES[i]["vent"])

	var ws: float = float(_config["world_size"])
	var sz_idx: int = 0 if ws < 126.0 else (2 if ws > 168.0 else 1)
	for k in range(_size_buttons.size()):
		_style_button(_size_buttons[k], k == sz_idx)

	var wm: int = int(_config["wind_mode"])
	for k in range(_wind_buttons.size()):
		_style_button(_wind_buttons[k], k == wm)

	var tt: int = int(_config["turn_time_sec"])
	var clk_idx: int = 0 if tt == 0 else (1 if tt == 30 else 2)
	for k in range(_clock_buttons.size()):
		_style_button(_clock_buttons[k], k == clk_idx)

	var fog_idx: int = 1 if bool(_config["fog_enabled"]) else 0
	for k in range(_fog_buttons.size()):
		_style_button(_fog_buttons[k], k == fog_idx)

	var tr: int = int(_config["treaty_rounds"])
	var tr_idx: int = 1 if tr == 3 else (2 if tr == 5 else (3 if tr == 10 else 0))
	for k in range(_treaty_buttons.size()):
		_style_button(_treaty_buttons[k], k == tr_idx, Color(1.0, 0.84, 0.30))

	_seed_label.text = "SECTOR SEED: #%d" % int(_config["seed"])
	_style_button(_randomize_seed_btn, false)

	var ultra: bool = bool(_config["ultra_sdfgi"])
	_graphics_toggle_btn.text = "GRAPHICS: ULTRA (SDFGI)" if ultra else "GRAPHICS: HIGH 4K"
	_style_button(_graphics_toggle_btn, ultra, Color(0.36, 0.96, 0.68))

	_refresh_live_terrain_preview()


func _refresh_live_terrain_preview() -> void:
	if _preview_sim == null or _terrain_preview == null:
		return
	var bid: int = clampi(int(_config["biome_id"]), 0, BIOMES.size() - 1)
	var sig: String = "theme_%d" % bid
	if sig == _preview_sig:
		return
	_preview_sig = sig
	# Show a fixed biome theme sample rather than spoiling the randomized match layout
	var pcfg := {
		"seed": 71000 + bid * 137,
		"biome_id": bid,
		"map_type": bid % 5,
		"world_size": 144.0,
		"fog_enabled": false,
	}
	_preview_sim.start_match(pcfg)
	_terrain_preview.set_static_preview_images(
		_preview_sim.get_height_fog_image(),
		_preview_sim.get_liquid_image(),
		_preview_sim.get_vents(),
		144.0,
		bid
	)


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func _on_launch_pressed() -> void:
	_launch_btn.disabled = true
	AudioController.ensure_voice_ai_bus()
	var vp := AudioStreamPlayer.new()
	vp.bus = "VoiceAI"
	add_child(vp)
	var vpath := "res://assets/audio/voice/launching_game.mp3"
	if ResourceLoader.exists(vpath):
		vp.stream = load(vpath) as AudioStream
		if vp.stream != null:
			vp.play()
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.35)
	await tw.finished
	if vp.playing:
		var wt := 0.0
		while vp.playing and wt < 1.2:
			await get_tree().process_frame
			wt += get_process_delta_time()
	var cfg_copy: Dictionary = _config.duplicate(true)
	GameSession.set_match_config(cfg_copy)
	GameSession.ultra_sdfgi = bool(cfg_copy["ultra_sdfgi"])
	get_tree().root.set_meta("match_config", cfg_copy)
	get_tree().root.set_meta("ultra_sdfgi", bool(cfg_copy["ultra_sdfgi"]))
	get_tree().change_scene_to_file("res://scenes/MainScene.tscn")
