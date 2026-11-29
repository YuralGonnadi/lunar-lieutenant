class_name BotRosterModal
extends Control

signal bot_selected(tier: int, bot_name: String)
signal cancelled

var _panel: PanelContainer = null
var _list_vbox: VBoxContainer = null
var _title_lbl: Label = null
var _slot_idx: int = 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 90

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.02, 0.05, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(620, 640)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.11, 0.97)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.32, 0.74, 0.98, 0.92)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 24
	sb.content_margin_top = 20
	sb.content_margin_right = 24
	sb.content_margin_bottom = 20
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	_panel.add_child(root_v)

	var hdr := HBoxContainer.new()
	root_v.add_child(hdr)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "SELECT AI COMMANDER (EASIEST -> HARDEST)"
	_title_lbl.add_theme_font_size_override("font_size", 20)
	_title_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	hdr.add_child(_title_lbl)

	var close_btn := Button.new()
	close_btn.text = "CANCEL"
	close_btn.custom_minimum_size = Vector2(100, 36)
	close_btn.pressed.connect(func():
		visible = false
		cancelled.emit()
	)
	hdr.add_child(close_btn)

	var sub := Label.new()
	sub.text = "Green = Novice AI  |  Yellow = Tactical  |  Red = Apex Predator. Multiple bots may share a name (delineated by color)."
	sub.add_theme_font_size_override("font_size", 13)
	sub.add_theme_color_override("font_color", Color(0.68, 0.78, 0.90))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_v.add_child(sub)

	_list_vbox = VBoxContainer.new()
	_list_vbox.add_theme_constant_override("separation", 8)
	root_v.add_child(_list_vbox)

	for entry in GameConstants.BOT_ROSTER:
		var tier: int = int(entry["tier"])
		var bname: String = str(entry["name"])
		var rank_txt: String = str(entry["rank"])
		var col: Color = entry["color"]

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 44)
		btn.text = "  %s   —   %s" % [bname, rank_txt]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 16)
		btn.add_theme_color_override("font_color", Color(0.97, 0.99, 1.0))

		var b_sb := StyleBoxFlat.new()
		b_sb.bg_color = Color(col.r * 0.16, col.g * 0.16, col.b * 0.16, 0.94)
		b_sb.border_width_left = 6
		b_sb.border_width_top = 1
		b_sb.border_width_right = 1
		b_sb.border_width_bottom = 1
		b_sb.border_color = col
		b_sb.set_corner_radius_all(7)
		btn.add_theme_stylebox_override("normal", b_sb)

		var b_hov := b_sb.duplicate() as StyleBoxFlat
		b_hov.bg_color = Color(col.r * 0.30, col.g * 0.30, col.b * 0.30, 1.0)
		b_hov.border_width_top = 2
		b_hov.border_width_right = 2
		b_hov.border_width_bottom = 2
		btn.add_theme_stylebox_override("hover", b_hov)
		btn.add_theme_stylebox_override("pressed", b_hov)

		btn.pressed.connect(func():
			visible = false
			bot_selected.emit(tier, bname)
		)
		_list_vbox.add_child(btn)


func open_for_slot(slot_idx: int) -> void:
	_slot_idx = slot_idx
	_title_lbl.text = "SLOT %d // SELECT AI COMMANDER" % (slot_idx + 1)
	visible = true
