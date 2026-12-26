extends Control

## Replay Theatre: Match Telemetry & Deterministic Turn Replay Archive Browser
## Lists saved user://replays/*.llrep files, previews each sector live via LLSimBridge + SectorRadar,
## displays commander roster & match metrics, and launches MainScene.tscn in Spectator Replay Mode.

const FONT_DISPLAY_PATH := "res://assets/fonts/RussoOne-Regular.ttf"
const FONT_BOLD_PATH := "res://assets/fonts/ChakraPetch-Bold.ttf"
const FONT_SEMI_PATH := "res://assets/fonts/ChakraPetch-SemiBold.ttf"

const FACTION_CODES: Array[String] = ["IRONWORKS", "BIOSPHERE", "AETHERIUM", "RUSTBELT"]

var _font_display: Font = null
var _font_bold: Font = null
var _font_semi: Font = null

var _preview_sim: Node = null
var _replays: Array[Dictionary] = []
var _selected_idx: int = -1
var _selected_full_data: Dictionary = {}

var _list_vbox: VBoxContainer = null
var _count_label: Label = null
var _detail_title: Label = null
var _detail_meta: Label = null
var _detail_winner: Label = null
var _roster_vbox: VBoxContainer = null
var _radar: SectorRadar = null
var _watch_btn: Button = null
var _delete_btn: Button = null
var _back_btn: Button = null


func _ready() -> void:
	GameSession.load_settings()
	GameSession.clear_replay_mode()
	_load_fonts()

	if ClassDB.class_exists(&"LLSimBridge"):
		_preview_sim = ClassDB.instantiate(&"LLSimBridge")
		add_child(_preview_sim)
		if _preview_sim.has_method("load_data_from_json") and FileAccess.file_exists("res://data/factions.json") and FileAccess.file_exists("res://data/units.json"):
			var fj: String = FileAccess.get_file_as_string("res://data/factions.json")
			var uj: String = GameSession.get_effective_units_json()
			if not fj.is_empty() and not uj.is_empty():
				_preview_sim.call("load_data_from_json", fj, uj)
		elif _preview_sim.has_method("load_data"):
			_preview_sim.call("load_data", ProjectSettings.globalize_path("res://data"))

	_build_ui()
	UIThemeFX.install_backdrop(self, "setup")
	UIThemeFX.apply_to(self, Color(0.68, 0.80, 0.96, 0.96))
	_refresh_replays()


func _load_fonts() -> void:
	if ResourceLoader.exists(FONT_DISPLAY_PATH):
		_font_display = load(FONT_DISPLAY_PATH) as Font
	if ResourceLoader.exists(FONT_BOLD_PATH):
		_font_bold = load(FONT_BOLD_PATH) as Font
	if ResourceLoader.exists(FONT_SEMI_PATH):
		_font_semi = load(FONT_SEMI_PATH) as Font


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 14)
	margin.add_child(root_vbox)

	# Header bar
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	root_vbox.add_child(header)

	var title_lbl := Label.new()
	title_lbl.text = "REPLAY THEATRE // TELEMETRY ARCHIVE"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 28)
	title_lbl.add_theme_color_override("font_color", Color(0.98, 0.90, 0.32))
	title_lbl.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.12, 0.96))
	title_lbl.add_theme_constant_override("outline_size", 5)
	if _font_display != null:
		title_lbl.add_theme_font_override("font", _font_display)
	header.add_child(title_lbl)

	_count_label = Label.new()
	_count_label.text = "0 ARCHIVED MATCHES"
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_label.add_theme_font_size_override("font_size", 14)
	_count_label.add_theme_color_override("font_color", Color(0.76, 0.88, 1.0))
	if _font_bold != null:
		_count_label.add_theme_font_override("font", _font_bold)
	header.add_child(_count_label)

	var refresh_btn := _make_pill_btn("REFRESH", Color(0.28, 0.48, 0.78), Vector2(124, 38))
	refresh_btn.pressed.connect(_refresh_replays)
	header.add_child(refresh_btn)

	# Body split
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	root_vbox.add_child(body)

	# Left: Archive list
	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 1.25
	left_panel.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.06, 0.085, 0.16, 0.94), Color(0.56, 0.72, 0.94, 0.95), 12, 14.0, 12.0))
	body.add_child(left_panel)

	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 8)
	left_panel.add_child(left_vbox)

	var list_hdr := Label.new()
	list_hdr.text = "RECORDED MATCHES (AUTO-SAVED ON COMPLETION OR VIA PAUSE MENU)"
	list_hdr.add_theme_font_size_override("font_size", 12)
	list_hdr.add_theme_color_override("font_color", Color(0.98, 0.88, 0.34))
	if _font_bold != null:
		list_hdr.add_theme_font_override("font", _font_bold)
	left_vbox.add_child(list_hdr)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vbox.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_vbox)

	# Right: Telemetry & preview inspector
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 0.95
	right_panel.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.06, 0.085, 0.16, 0.94), Color(0.56, 0.72, 0.94, 0.95), 12, 16.0, 14.0))
	body.add_child(right_panel)

	var right_vbox := VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 10)
	right_panel.add_child(right_vbox)

	_detail_title = Label.new()
	_detail_title.text = "NO REPLAY SELECTED"
	_detail_title.add_theme_font_size_override("font_size", 20)
	_detail_title.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	if _font_display != null:
		_detail_title.add_theme_font_override("font", _font_display)
	right_vbox.add_child(_detail_title)

	_detail_meta = Label.new()
	_detail_meta.text = "Finish a match or save mid-match from Pause Menu to record deterministic replays."
	_detail_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_meta.add_theme_font_size_override("font_size", 12)
	_detail_meta.add_theme_color_override("font_color", Color(0.76, 0.88, 1.0))
	if _font_semi != null:
		_detail_meta.add_theme_font_override("font", _font_semi)
	right_vbox.add_child(_detail_meta)

	_detail_winner = Label.new()
	_detail_winner.text = ""
	_detail_winner.add_theme_font_size_override("font_size", 14)
	_detail_winner.add_theme_color_override("font_color", Color(0.30, 0.96, 0.56))
	if _font_bold != null:
		_detail_winner.add_theme_font_override("font", _font_bold)
	right_vbox.add_child(_detail_winner)

	var preview_hbox := HBoxContainer.new()
	preview_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_hbox.add_theme_constant_override("separation", 14)
	right_vbox.add_child(preview_hbox)

	var radar_well := PanelContainer.new()
	radar_well.custom_minimum_size = Vector2(232, 232)
	radar_well.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	radar_well.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.03, 0.05, 0.10, 0.96), Color(0.46, 0.66, 0.92, 0.92), 6, 4.0, 4.0))
	preview_hbox.add_child(radar_well)

	_radar = SectorRadar.new()
	_radar.custom_minimum_size = Vector2(224, 224)
	_radar.show_grid_lines = true
	radar_well.add_child(_radar)

	var roster_scroll := ScrollContainer.new()
	roster_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	preview_hbox.add_child(roster_scroll)

	_roster_vbox = VBoxContainer.new()
	_roster_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_vbox.add_theme_constant_override("separation", 6)
	roster_scroll.add_child(_roster_vbox)

	# Bottom action bar
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 14)
	root_vbox.add_child(footer)

	_back_btn = Button.new()
	_back_btn.text = "BACK TO BRIDGE"
	_back_btn.custom_minimum_size = Vector2(210, 48)
	_back_btn.focus_mode = Control.FOCUS_NONE
	_back_btn.add_theme_font_size_override("font_size", 16)
	if _font_display != null:
		_back_btn.add_theme_font_override("font", _font_display)
	UIThemeFX.apply_textured_action_button(_back_btn, Color(0.76, 0.20, 0.22), Color(1.0, 1.0, 1.0))
	_back_btn.pressed.connect(func() -> void:
		if not GameSession.is_transitioning(get_tree()):
			GameSession.transition_to_scene(get_tree(), "res://scenes/ui/MainMenu.tscn", 0.24, 0.24)
	)
	footer.add_child(_back_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	_delete_btn = _make_pill_btn("DELETE ARCHIVE", Color(0.66, 0.22, 0.24), Vector2(170, 44))
	_delete_btn.pressed.connect(_on_delete_pressed)
	footer.add_child(_delete_btn)

	_watch_btn = Button.new()
	_watch_btn.text = "WATCH REPLAY"
	_watch_btn.custom_minimum_size = Vector2(240, 48)
	_watch_btn.focus_mode = Control.FOCUS_NONE
	_watch_btn.add_theme_font_size_override("font_size", 17)
	if _font_display != null:
		_watch_btn.add_theme_font_override("font", _font_display)
	UIThemeFX.apply_textured_action_button(_watch_btn, Color(0.18, 0.72, 0.42), Color(1.0, 1.0, 1.0))
	_watch_btn.pressed.connect(_on_watch_pressed)
	footer.add_child(_watch_btn)


func _make_pill_btn(txt: String, col: Color, min_sz: Vector2) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = min_sz
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 12)
	if _font_bold != null:
		btn.add_theme_font_override("font", _font_bold)
	UIThemeFX.apply_candy_pill_button(btn, col, Color(1.0, 1.0, 1.0))
	return btn


func _refresh_replays() -> void:
	_replays = GameSession.list_replays()
	_count_label.text = "%d ARCHIVED MATCH%s" % [_replays.size(), "" if _replays.size() == 1 else "ES"]
	for c in _list_vbox.get_children():
		c.queue_free()

	if _replays.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No match replays recorded yet.\n\nComplete any Skirmish, Hotseat, or Multiplayer match (or click SAVE REPLAY from the Pause Menu) to archive it here for instant spectator playback."
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 14)
		empty_lbl.add_theme_color_override("font_color", Color(0.68, 0.78, 0.92))
		_list_vbox.add_child(empty_lbl)
		_select_replay(-1)
		return

	for i in range(_replays.size()):
		var r: Dictionary = _replays[i]
		var bid: int = clampi(int(r.get("biome_id", 0)), 0, GameConstants.PLANETS.size() - 1)
		var p_col: Color = GameConstants.PLANETS[bid]["vent"]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 58)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		var p_cnt: int = (r.get("players_summary", []) as Array).size()
		btn.text = "  %s   •   %dP  •  GEN %d  •  %d CMDS   |   VICTOR: %s   (%s)" % [
			String(r["title"]),
			p_cnt,
			int(r.get("rounds", 1)),
			int(r.get("command_count", 0)),
			String(r.get("winner_name", "")).to_upper(),
			String(r.get("timestamp", ""))
		]
		btn.add_theme_font_size_override("font_size", 13)
		if _font_bold != null:
			btn.add_theme_font_override("font", _font_bold)
		var idx_cap: int = i
		btn.pressed.connect(func() -> void: _select_replay(idx_cap))
		btn.set_meta("accent", p_col)
		_list_vbox.add_child(btn)

	_select_replay(0)


func _select_replay(idx: int) -> void:
	_selected_idx = idx
	_selected_full_data = {}
	for c in _roster_vbox.get_children():
		c.queue_free()

	var list_btns: Array[Node] = _list_vbox.get_children()
	for i in range(list_btns.size()):
		if list_btns[i] is Button:
			var b := list_btns[i] as Button
			var acc: Color = b.get_meta("accent", Color(0.32, 0.56, 0.88))
			UIThemeFX.apply_candy_pill_button(b, acc if i == _selected_idx else Color(0.16, 0.22, 0.36), Color(1.0, 1.0, 1.0) if i == _selected_idx else Color(0.84, 0.90, 0.98))

	if _selected_idx < 0 or _selected_idx >= _replays.size():
		_detail_title.text = "NO REPLAY SELECTED"
		_detail_meta.text = "Complete a match or save from the Pause Menu to record deterministic replays."
		_detail_winner.text = ""
		_watch_btn.disabled = true
		_delete_btn.disabled = true
		return

	var meta: Dictionary = _replays[_selected_idx]
	_selected_full_data = GameSession.load_replay_archive(String(meta["path"]))
	_watch_btn.disabled = _selected_full_data.is_empty()
	_delete_btn.disabled = false

	_detail_title.text = String(meta["title"]).to_upper()
	_detail_meta.text = "DATE: %s   |   SECTOR: %s (%du)   |   GENERATIONS: %d   |   RECORDED COMMANDS: %d" % [
		String(meta.get("timestamp", "")),
		String(meta.get("map_name", "LUNA")).to_upper(),
		int(round(float(meta.get("world_size", 144.0)))),
		int(meta.get("rounds", 1)),
		int(meta.get("command_count", 0))
	]
	_detail_winner.text = "VICTOR: %s" % String(meta.get("winner_name", "UNKNOWN")).to_upper()

	for p_var in (meta.get("players_summary", []) as Array):
		if not (p_var is Dictionary):
			continue
		var p := p_var as Dictionary
		var row := PanelContainer.new()
		var cid: int = posmod(int(p.get("color_id", 0)), GameConstants.LIVERIES.size())
		var col: Color = GameConstants.LIVERIES[cid]["emissive"]
		row.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.04, 0.06, 0.13, 0.92), col, 5, 8.0, 4.0))
		var lbl := Label.new()
		var fid: int = posmod(int(p.get("faction_id", 0)), FACTION_CODES.size())
		var k_tag: String = "BOT" if int(p.get("kind", 0)) == 1 else "HUMAN"
		lbl.text = "%s  [%s • %s]" % [str(p.get("name", "COMMANDER")), FACTION_CODES[fid], k_tag]
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", col.lightened(0.20))
		if _font_bold != null:
			lbl.add_theme_font_override("font", _font_bold)
		row.add_child(lbl)
		_roster_vbox.add_child(row)

	# Render live SectorRadar preview from the recorded MatchConfig!
	if _preview_sim != null and not _selected_full_data.is_empty():
		var cfg: Dictionary = (_selected_full_data.get("config", {}) as Dictionary).duplicate(true)
		cfg["fog_enabled"] = false
		var embedded: String = str(_selected_full_data.get("embedded_custom_map", ""))
		if not embedded.is_empty():
			var tmp_p := "user://_replay_preview_tmp.llmap"
			var fa := FileAccess.open(tmp_p, FileAccess.WRITE)
			if fa != null:
				fa.store_string(embedded)
				fa.close()
				cfg["custom_map_path"] = ProjectSettings.globalize_path(tmp_p)
		elif not str(cfg.get("custom_map_path", "")).is_empty():
			var cmp := str(cfg["custom_map_path"])
			if cmp.begins_with("user://") or cmp.begins_with("res://"):
				cfg["custom_map_path"] = ProjectSettings.globalize_path(cmp)
		_preview_sim.call("start_match", cfg)
		var ms: Dictionary = _preview_sim.call("get_match_state") as Dictionary
		_radar.set_static_preview_images(
			_preview_sim.call("get_height_fog_image") as Image,
			_preview_sim.call("get_liquid_image") as Image,
			_preview_sim.call("get_vents") as Array,
			float(ms.get("world_size", 144.0)),
			int(ms.get("biome_id", 0))
		)


func _on_watch_pressed() -> void:
	if _selected_full_data.is_empty() or GameSession.is_transitioning(get_tree()):
		return
	GameSession.set_replay_mode(_selected_full_data)
	GameSession.transition_to_scene(get_tree(), "res://scenes/MainScene.tscn", 0.28, 0.28)


func _on_delete_pressed() -> void:
	if _selected_idx < 0 or _selected_idx >= _replays.size():
		return
	var vpath: String = String(_replays[_selected_idx]["path"])
	if GameSession.delete_replay_archive(vpath):
		_refresh_replays()
