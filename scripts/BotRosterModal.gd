class_name BotRosterModal
extends CanvasLayer

signal bot_selected(tier: int, bot_name: String)
signal cancelled

var _panel: PanelContainer = null
var _list_vbox: VBoxContainer = null
var _title_lbl: Label = null
var _slot_idx: int = 0
var _spectrum_bar: Control = null
var _row_buttons: Array[Button] = []


class _GradientSpectrumBar extends Control:
	var active_tier: int = -1:
		set(v):
			active_tier = v
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if r.size.x <= 2.0 or r.size.y <= 2.0:
			return
		var bar_w: float = 20.0
		var bar_x: float = (r.size.x - bar_w) * 0.5
		var top_y: float = 6.0
		var bot_y: float = r.size.y - 6.0
		var span: float = maxf(10.0, bot_y - top_y)
		var steps: int = 36
		for s in range(steps):
			var t0: float = float(s) / float(steps)
			var t1: float = float(s + 1) / float(steps)
			var c0: Color = _tier_color(t0)
			var c1: Color = _tier_color(t1)
			var y0: float = top_y + t0 * span
			var y1: float = top_y + t1 * span
			var pts := PackedVector2Array([
				Vector2(bar_x, y0), Vector2(bar_x + bar_w, y0),
				Vector2(bar_x + bar_w, y1), Vector2(bar_x, y1)
			])
			draw_polygon(pts, PackedColorArray([c0, c0, c1, c1]))

		draw_rect(Rect2(bar_x, top_y, bar_w, span), Color(0.75, 0.90, 1.0, 0.45), false, 1.4)

		# Tick markers aligned with each of the 10 bot rows
		for i in range(10):
			var ty: float = top_y + (float(i) + 0.5) / 10.0 * span
			var is_sel: bool = (i == active_tier)
			var tick_col: Color = Color(1.0, 1.0, 1.0, 0.95) if is_sel else Color(0.85, 0.94, 1.0, 0.45)
			draw_line(Vector2(bar_x - (7.0 if is_sel else 4.0), ty), Vector2(bar_x + bar_w + (7.0 if is_sel else 4.0), ty), tick_col, 2.5 if is_sel else 1.2)
			if is_sel:
				draw_circle(Vector2(bar_x + bar_w * 0.5, ty), 5.5, Color(1.0, 1.0, 1.0, 0.95))

	func _tier_color(t: float) -> Color:
		if t < 0.45:
			return Color(0.18, 0.92, 0.42).lerp(Color(0.94, 0.86, 0.22), t / 0.45)
		elif t < 0.75:
			return Color(0.94, 0.86, 0.22).lerp(Color(0.98, 0.46, 0.16), (t - 0.45) / 0.30)
		return Color(0.98, 0.46, 0.16).lerp(Color(0.94, 0.12, 0.24), (t - 0.75) / 0.25)


class _TechOverlay extends Control:
	var accent: Color = Color(0.28, 0.82, 1.0, 0.85)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 10.0 or h < 10.0:
			return
		# Subtle futuristic scanlines
		var y := 6.0
		while y < h:
			draw_line(Vector2(4.0, y), Vector2(w - 4.0, y), Color(0.26, 0.68, 0.98, 0.04), 1.0)
			y += 8.0
		# Glowing corner brackets
		var cl: float = 22.0
		var lw: float = 2.4
		draw_line(Vector2(0, 0), Vector2(cl, 0), accent, lw)
		draw_line(Vector2(0, 0), Vector2(0, cl), accent, lw)
		draw_line(Vector2(w - cl, 0), Vector2(w, 0), accent, lw)
		draw_line(Vector2(w, 0), Vector2(w, cl), accent, lw)
		draw_line(Vector2(0, h), Vector2(cl, h), accent, lw)
		draw_line(Vector2(0, h - cl), Vector2(0, h), accent, lw)
		draw_line(Vector2(w - cl, h), Vector2(w, h), accent, lw)
		draw_line(Vector2(w, h - cl), Vector2(w, h), accent, lw)


func _ready() -> void:
	layer = 90
	visible = false

	var root_ctrl := Control.new()
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root_ctrl)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.02, 0.05, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root_ctrl.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(560, 610)
	_panel.pivot_offset = Vector2(280, 305)
	_panel.add_theme_stylebox_override("panel", UIThemeFX.make_chamfer_panel(Color(0.09, 0.12, 0.22, 0.97), Color(0.72, 0.82, 0.96, 0.98), 12, 24.0, 20.0))
	center.add_child(_panel)

	var tech := _TechOverlay.new()
	_panel.add_child(tech)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	_panel.add_child(root_v)

	var hdr := HBoxContainer.new()
	root_v.add_child(hdr)

	_title_lbl = Label.new()
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.text = "AI COMMANDER ROSTER"
	_title_lbl.add_theme_font_size_override("font_size", 20)
	_title_lbl.add_theme_color_override("font_color", Color(0.88, 0.96, 1.0))
	hdr.add_child(_title_lbl)

	var close_btn := Button.new()
	close_btn.text = "CANCEL"
	close_btn.custom_minimum_size = Vector2(116, 36)
	UIThemeFX.apply_candy_pill_button(close_btn, Color(0.86, 0.16, 0.22))
	close_btn.pressed.connect(func():
		visible = false
		cancelled.emit()
	)
	hdr.add_child(close_btn)

	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 2)
	div.color = Color(0.26, 0.76, 0.98, 0.45)
	root_v.add_child(div)

	var body_h := HBoxContainer.new()
	body_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_h.add_theme_constant_override("separation", 16)
	root_v.add_child(body_h)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 7)
	body_h.add_child(_list_vbox)

	var right_col := VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(56, 0)
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 4)
	body_h.add_child(right_col)

	var easy_lbl := Label.new()
	easy_lbl.text = "EASY"
	easy_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	easy_lbl.add_theme_font_size_override("font_size", 11)
	easy_lbl.add_theme_color_override("font_color", Color(0.24, 0.94, 0.48))
	right_col.add_child(easy_lbl)

	_spectrum_bar = _GradientSpectrumBar.new()
	_spectrum_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(_spectrum_bar)

	var hard_lbl := Label.new()
	hard_lbl.text = "HARD"
	hard_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hard_lbl.add_theme_font_size_override("font_size", 11)
	hard_lbl.add_theme_color_override("font_color", Color(0.96, 0.22, 0.28))
	right_col.add_child(hard_lbl)

	_row_buttons.clear()
	for entry in GameConstants.BOT_ROSTER:
		var tier: int = int(entry["tier"])
		var bname: String = str(entry["name"])
		var col: Color = entry["color"]

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 42)
		btn.text = "  %02d  //  %s" % [tier + 1, bname]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 16)
		btn.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))

		var b_sb := StyleBoxFlat.new()
		b_sb.bg_color = Color(0.10, 0.14, 0.24, 0.94)
		b_sb.border_width_left = 6
		b_sb.border_width_top = 2
		b_sb.border_width_right = 2
		b_sb.border_width_bottom = 2
		b_sb.border_color = Color(col.r, col.g, col.b, 0.92)
		b_sb.set_corner_radius_all(18)
		btn.add_theme_stylebox_override("normal", b_sb)

		var b_hov := b_sb.duplicate() as StyleBoxFlat
		b_hov.bg_color = Color(col.r * 0.36 + 0.12, col.g * 0.36 + 0.16, col.b * 0.36 + 0.24, 1.0)
		b_hov.border_width_left = 8
		b_hov.border_color = Color(0.88, 0.98, 1.0, 1.0)
		btn.add_theme_stylebox_override("hover", b_hov)
		btn.add_theme_stylebox_override("pressed", b_hov)
		btn.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.18, 0.96))
		btn.add_theme_constant_override("outline_size", 3)

		btn.mouse_entered.connect(func():
			if _spectrum_bar != null:
				_spectrum_bar.active_tier = tier
			var tw := create_tween()
			tw.tween_property(btn, "scale", Vector2(1.02, 1.02), 0.08)
		)
		btn.mouse_exited.connect(func():
			var tw := create_tween()
			tw.tween_property(btn, "scale", Vector2.ONE, 0.08)
		)
		btn.pressed.connect(func():
			var tw := create_tween()
			tw.tween_property(_panel, "modulate:a", 0.0, 0.10)
			tw.finished.connect(func():
				visible = false
				_panel.modulate.a = 1.0
				bot_selected.emit(tier, bname)
			)
		)
		_list_vbox.add_child(btn)
		_row_buttons.append(btn)


func open_for_slot(slot_idx: int) -> void:
	_slot_idx = slot_idx
	_title_lbl.text = "SLOT %d // AI COMMANDER ROSTER" % (slot_idx + 1)
	if _spectrum_bar != null:
		_spectrum_bar.active_tier = -1
	visible = true
	if _panel != null:
		_panel.scale = Vector2(0.93, 0.93)
		_panel.modulate.a = 0.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(_panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_panel, "modulate:a", 1.0, 0.14)
	for i in range(_row_buttons.size()):
		var b: Button = _row_buttons[i]
		b.modulate.a = 0.0
		var btw := create_tween()
		btw.tween_interval(0.015 * float(i))
		btw.tween_property(b, "modulate:a", 1.0, 0.12)
