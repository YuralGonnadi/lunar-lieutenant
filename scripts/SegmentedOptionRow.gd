class_name SegmentedOptionRow
extends HBoxContainer

## Moonbase Commander-style segmented option bar:
## [Orchid-Violet Gloss Pill Label] --- [Recessed Track containing N clickable Option Segments]

signal option_selected(index: int, value: Variant)

var label_text: String = "OPTION"
var options: Array = [] # [{"text": "60", "value": 60}, ...]
var selected_index: int = 0
var _pill_lbl: Label = null
var _seg_buttons: Array[Button] = []
var _track_panel: PanelContainer = null


func setup(p_label: String, p_options: Array, p_selected_idx: int = 0, p_font_label: Font = null, p_font_seg: Font = null) -> void:
	label_text = p_label
	options = p_options
	selected_index = clampi(p_selected_idx, 0, maxi(0, options.size() - 1))

	for c in get_children():
		c.queue_free()
	_seg_buttons.clear()
	add_theme_constant_override("separation", 0)

	# Left glossy Lunar Titanium-Slate label pill
	var label_panel := PanelContainer.new()
	label_panel.custom_minimum_size = Vector2(106, 30)
	label_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label_panel.add_theme_stylebox_override("panel", UIThemeFX.make_candy_pill_style(Color(0.32, 0.42, 0.58), false, false, 12.0, 2.0))
	add_child(label_panel)

	_pill_lbl = Label.new()
	_pill_lbl.text = label_text
	_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pill_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pill_lbl.add_theme_font_size_override("font_size", 12)
	_pill_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	_pill_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.06, 0.12, 0.95))
	_pill_lbl.add_theme_constant_override("outline_size", 3)
	if p_font_label != null:
		_pill_lbl.add_theme_font_override("font", p_font_label)
	label_panel.add_child(_pill_lbl)

	# Horizontal hardware tap wire between pill & rocker rack
	var wire := Control.new()
	wire.custom_minimum_size = Vector2(12, 30)
	wire.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	wire.draw.connect(func():
		var cy: float = wire.size.y * 0.5
		wire.draw_line(Vector2(0.0, cy), Vector2(wire.size.x, cy), Color(0.04, 0.06, 0.12, 0.95), 4.0)
		wire.draw_line(Vector2(0.0, cy), Vector2(wire.size.x, cy), Color(0.68, 0.80, 0.96, 0.95), 2.0)
	)
	add_child(wire)

	# Sunken metallic rocker groove containing all segment choices flush
	_track_panel = PanelContainer.new()
	_track_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_track_panel.custom_minimum_size = Vector2(210, 30)
	_track_panel.add_theme_stylebox_override("panel", UIThemeFX.make_recessed_well(Color(0.055, 0.075, 0.145, 0.96), Color(0.42, 0.54, 0.72, 0.95), 4, 2.0, 2.0))
	add_child(_track_panel)

	var seg_hbox := HBoxContainer.new()
	seg_hbox.add_theme_constant_override("separation", 2)
	_track_panel.add_child(seg_hbox)

	for i in range(options.size()):
		var opt: Dictionary = options[i]
		var btn := Button.new()
		btn.text = String(opt.get("text", ""))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.clip_text = true
		btn.custom_minimum_size = Vector2(28, 24)
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_font_size_override("font_size", 10 if options.size() >= 6 else 11)
		if p_font_seg != null:
			btn.add_theme_font_override("font", p_font_seg)
		btn.add_theme_constant_override("outline_size", 3)
		btn.add_theme_color_override("font_outline_color", Color(0.02, 0.05, 0.22, 0.95))
		var idx := i
		btn.pressed.connect(func():
			set_selected_index(idx)
			option_selected.emit(idx, options[idx]["value"])
		)
		seg_hbox.add_child(btn)
		_seg_buttons.append(btn)

	_refresh_segments()


func set_selected_index(idx: int) -> void:
	selected_index = clampi(idx, 0, maxi(0, options.size() - 1))
	_refresh_segments()


func set_selected_value(val: Variant) -> void:
	for i in range(options.size()):
		if typeof(options[i]["value"]) == TYPE_FLOAT and typeof(val) == TYPE_FLOAT:
			if absf(float(options[i]["value"]) - float(val)) < 0.5:
				set_selected_index(i)
				return
		elif options[i]["value"] == val:
			set_selected_index(i)
			return


func _refresh_segments() -> void:
	for i in range(_seg_buttons.size()):
		var btn := _seg_buttons[i]
		var active: bool = (i == selected_index)
		btn.add_theme_stylebox_override("normal", UIThemeFX.make_rocker_segment(active, false))
		btn.add_theme_stylebox_override("hover", UIThemeFX.make_rocker_segment(active, true))
		btn.add_theme_stylebox_override("pressed", UIThemeFX.make_rocker_segment(true, true))
		btn.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0) if active else Color(0.54, 0.72, 1.0))
