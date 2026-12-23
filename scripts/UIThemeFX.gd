class_name UIThemeFX
extends RefCounted

## Authentic Y2K Moonbase Commander Electric-Cobalt Hardware UI System:
## - Tiled halftone dot-grid + glowing bokeh circles + deep ultramarine->sapphire backdrop (no flat solid/dark fills!)
## - Screen-aware purple circuit conduit networks (MainMenu right bus + citadel halo vs MatchSetup transparent wireframes)
## - High-gloss Y2K stadium candy pill StyleBoxTexture (white upper sheen, vivid pigment, crisp ink border, 3D extruded bottom)
## - Hover white/ice-blue outer bloom halo + smooth tactile animations

static var _candy_pill_tex: ImageTexture = null
static var _candy_pill_hero_tex: ImageTexture = null
static var _halftone_tex: ImageTexture = null


static func _build_pill_tex(w: int, h: int, r: float) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var dx: float = maxf(0.0, maxf(r - float(x), float(x) - (float(w - 1) - r)))
			var dy: float = maxf(0.0, maxf(r - float(y), float(y) - (float(h - 1) - r)))
			var dist: float = sqrt(dx * dx + dy * dy)
			if dist > r + 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var outer_a: float = clampf((r + 0.6) - dist, 0.0, 1.0)
			if dist > r - 2.3:
				var rim_v: float = 0.20 if float(y) < float(h) * 0.45 else 0.05
				img.set_pixel(x, y, Color(rim_v, rim_v * 1.1, rim_v * 1.4, outer_a))
				continue

			var inner_d: float = r - 2.3 - dist
			var v: float = float(y) / float(h - 1)
			var lum: float = 0.90
			if v < 0.14:
				lum = lerpf(1.40, 1.28, v / 0.14)
			elif v < 0.36:
				lum = lerpf(1.26, 0.96, (v - 0.14) / 0.22)
			elif v < 0.74:
				lum = lerpf(0.95, 0.80, (v - 0.36) / 0.38)
			elif v < 0.88:
				lum = lerpf(0.76, 0.44, (v - 0.74) / 0.14)
			else:
				lum = lerpf(0.44, 0.28, (v - 0.88) / 0.12)

			var spec_boost: float = 0.0
			if v >= 0.08 and v <= 0.30 and inner_d > 2.2:
				spec_boost = sin(((v - 0.08) / 0.22) * PI) * 0.36
			var c: float = clampf(lum + spec_boost, 0.0, 1.0)
			img.set_pixel(x, y, Color(c, c, c, outer_a))
	return ImageTexture.create_from_image(img)


static func _get_candy_pill_texture() -> ImageTexture:
	if _candy_pill_tex == null:
		_candy_pill_tex = _build_pill_tex(160, 36, 16.0)
	return _candy_pill_tex


static func _get_candy_pill_hero_texture() -> ImageTexture:
	if _candy_pill_hero_tex == null:
		_candy_pill_hero_tex = _build_pill_tex(240, 96, 46.0)
	return _candy_pill_hero_tex


static func _get_halftone_tex() -> ImageTexture:
	if _halftone_tex != null:
		return _halftone_tex
	var s: int = 12
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var cx: float = float(s) * 0.5 - 0.5
	var cy: float = float(s) * 0.5 - 0.5
	var rad: float = 3.1
	for y in range(s):
		for x in range(s):
			var d: float = Vector2(float(x) - cx, float(y) - cy).length()
			var alpha: float = clampf((rad - d) * 0.65, 0.0, 1.0) * 0.24
			img.set_pixel(x, y, Color(0.02, 0.04, 0.26, alpha))
	_halftone_tex = ImageTexture.create_from_image(img)
	return _halftone_tex


class _MoonbaseBackdrop extends Control:
	var mode: String = "generic" # "main_menu", "setup", "lobby", "generic"
	var _t: float = 0.0
	var _bokeh: Array[Dictionary] = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var rng := RandomNumberGenerator.new()
		rng.seed = 20020814
		for _i in range(28):
			_bokeh.append({
				"u": rng.randf(),
				"v": rng.randf(),
				"r": rng.randf_range(44.0, 138.0),
				"a": rng.randf_range(0.05, 0.14),
				"ph": rng.randf_range(0.0, TAU),
			})

	func _process(delta: float) -> void:
		_t += delta
		if int(_t * 15.0) != int((_t - delta) * 15.0):
			queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 32.0 or h < 32.0:
			return

		# Stylized Lunar Regolith Titanium-Slate -> Sunlit Mare Silver-Indigo Gradient (zero flat black!)
		var c_tl := Color(0.16, 0.20, 0.30, 1.0)
		var c_tr := Color(0.12, 0.15, 0.24, 1.0)
		var c_mid_l := Color(0.22, 0.27, 0.40, 1.0)
		var c_mid_r := Color(0.15, 0.19, 0.30, 1.0)
		var c_bl := Color(0.08, 0.10, 0.17, 1.0)
		var c_br := Color(0.06, 0.08, 0.14, 1.0)
		draw_polygon(
			PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h * 0.45), Vector2(0, h * 0.45)]),
			PackedColorArray([c_tl, c_tr, c_mid_r, c_mid_l])
		)
		draw_polygon(
			PackedVector2Array([Vector2(0, h * 0.45), Vector2(w, h * 0.45), Vector2(w, h), Vector2(0, h)]),
			PackedColorArray([c_mid_l, c_mid_r, c_br, c_bl])
		)

		# Sculpted Y2K Lunar Craters with sunlit silver upper-left crescent & shaded basalt interior
		for b in _bokeh:
			var center := Vector2(float(b["u"]) * w, float(b["v"]) * h)
			var rad: float = float(b["r"]) * (maxf(w, h) / 1400.0)
			var alpha: float = float(b["a"]) + 0.02 * sin(_t * 0.8 + float(b["ph"]))
			draw_circle(center, rad, Color(0.05, 0.07, 0.14, alpha * 0.90))
			draw_arc(center, rad * 0.82, PI * 0.85, PI * 1.95, 24, Color(0.76, 0.84, 0.96, alpha * 1.25), 2.8, true)
			draw_arc(center, rad * 0.82, -PI * 0.05, PI * 0.85, 24, Color(0.03, 0.04, 0.09, alpha * 1.10), 3.0, true)

		# Halftone moon-dust dot matrix across full surface
		var dots := UIThemeFX._get_halftone_tex()
		if dots != null:
			draw_texture_rect(dots, Rect2(0, 0, w, h), true)

		# Glowing Lunar Titanium-Silver & Helium-Cyan Orbital Conduit Lines
		var glow_c := Color(0.46, 0.78, 0.98, 0.24)
		var core_c := Color(0.70, 0.82, 0.96, 0.86)
		var hi_c := Color(1.0, 0.86, 0.34, 0.92)

		if mode == "main_menu":
			# Left Citadel Orbital Halo & drop conduit (Picture 1)
			var halo_c := Vector2(w * 0.235, h * 0.54)
			var halo_r: float = minf(w, h) * 0.26
			draw_arc(halo_c, halo_r, 0.0, TAU, 72, glow_c, 7.0, true)
			draw_arc(halo_c, halo_r, 0.0, TAU, 72, core_c, 2.4, true)
			var stem := PackedVector2Array([Vector2(halo_c.x, halo_c.y + halo_r), Vector2(halo_c.x, h)])
			draw_polyline(stem, glow_c, 6.0)
			draw_polyline(stem, core_c, 2.2)

			# Right-edge vertical bus feeding cleanly into exact centers of the 6 CommandDeck buttons
			var bus_x: float = w * 0.928
			var tap_fracs := [0.222, 0.353, 0.484, 0.616, 0.747, 0.878]
			var y_top: float = h * tap_fracs[0]
			var y_bot: float = h * tap_fracs[tap_fracs.size() - 1]
			draw_line(Vector2(bus_x, y_top), Vector2(bus_x, y_bot), glow_c, 7.0)
			draw_line(Vector2(bus_x, y_top), Vector2(bus_x, y_bot), core_c, 2.4)
			draw_line(Vector2(bus_x, h * 0.55), Vector2(w, h * 0.55), glow_c, 6.0)
			draw_line(Vector2(bus_x, h * 0.55), Vector2(w, h * 0.55), core_c, 2.2)
			for tf in tap_fracs:
				var ty: float = h * tf
				draw_line(Vector2(w * 0.885, ty), Vector2(bus_x, ty), glow_c, 6.0)
				draw_line(Vector2(w * 0.885, ty), Vector2(bus_x, ty), core_c, 2.2)
				draw_circle(Vector2(bus_x, ty), 4.0, hi_c)

			var pulse_y: float = lerpf(y_top, y_bot, 0.5 + 0.5 * sin(_t * 1.4))
			draw_circle(Vector2(bus_x, pulse_y), 5.0, Color(0.65, 0.96, 1.0, 0.92))
		elif mode == "setup":
			# Match Setup connecting conduits (Picture 2): Wheel <-> Left Edge & Wheel -> Roster & Radar -> Carousel
			var c_y1: float = h * 0.34
			draw_line(Vector2(0, c_y1), Vector2(w * 0.04, c_y1), glow_c, 6.0)
			draw_line(Vector2(0, c_y1), Vector2(w * 0.04, c_y1), core_c, 2.4)
			draw_line(Vector2(w * 0.295, c_y1), Vector2(w * 0.325, c_y1), glow_c, 6.0)
			draw_line(Vector2(w * 0.295, c_y1), Vector2(w * 0.325, c_y1), core_c, 2.4)
			draw_line(Vector2(w * 0.955, h * 0.055), Vector2(w, h * 0.055), glow_c, 6.0)
			draw_line(Vector2(w * 0.955, h * 0.055), Vector2(w, h * 0.055), core_c, 2.4)
		else:
			draw_line(Vector2(0, h * 0.08), Vector2(w, h * 0.08), glow_c, 6.0)
			draw_line(Vector2(0, h * 0.08), Vector2(w, h * 0.08), core_c, 2.2)
			draw_line(Vector2(0, h * 0.92), Vector2(w, h * 0.92), glow_c, 6.0)
			draw_line(Vector2(0, h * 0.92), Vector2(w, h * 0.92), core_c, 2.2)


static func install_backdrop(root_ctrl: Control, p_mode: String = "generic") -> void:
	if root_ctrl == null:
		return
	var existing := root_ctrl.get_node_or_null("MoonbaseBackdrop") as _MoonbaseBackdrop
	if existing == null:
		existing = _MoonbaseBackdrop.new()
		existing.name = "MoonbaseBackdrop"
		existing.mode = p_mode
		root_ctrl.add_child(existing)
		root_ctrl.move_child(existing, 0)
	else:
		existing.mode = p_mode
		existing.queue_redraw()
	if root_ctrl.has_node("BgRect"):
		var old_bg := root_ctrl.get_node("BgRect")
		if old_bg is CanvasItem:
			(old_bg as CanvasItem).visible = false


static func make_moonbase_wire_panel(tint: Color = Color(0.08, 0.11, 0.20, 0.28), wire: Color = Color(0.66, 0.78, 0.94, 0.94), chamfer: int = 8, pad_x: float = 16.0, pad_y: float = 12.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = tint
	sb.border_color = wire
	sb.set_border_width_all(2)
	sb.corner_detail = 2
	sb.corner_radius_top_left = chamfer
	sb.corner_radius_top_right = chamfer
	sb.corner_radius_bottom_right = chamfer
	sb.corner_radius_bottom_left = chamfer
	sb.shadow_color = Color(0.45, 0.76, 0.98, 0.28)
	sb.shadow_size = 5
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_chamfer_panel(bg: Color = Color(0.09, 0.12, 0.21, 0.88), border: Color = Color(0.68, 0.80, 0.96, 0.95), chamfer: int = 10, pad_x: float = 16.0, pad_y: float = 12.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 3
	sb.border_width_bottom = 4
	sb.corner_detail = 2
	sb.corner_radius_top_left = chamfer
	sb.corner_radius_top_right = chamfer
	sb.corner_radius_bottom_right = chamfer
	sb.corner_radius_bottom_left = chamfer
	sb.shadow_color = Color(0.02, 0.03, 0.06, 0.65)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(2, 4)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_recessed_well(bg: Color = Color(0.055, 0.075, 0.145, 0.92), rim: Color = Color(0.42, 0.54, 0.72, 0.92), chamfer: int = 6, pad_x: float = 8.0, pad_y: float = 6.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = rim
	sb.border_width_left = 2
	sb.border_width_top = 3
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.corner_detail = 1
	sb.corner_radius_top_left = chamfer
	sb.corner_radius_top_right = chamfer
	sb.corner_radius_bottom_right = chamfer
	sb.corner_radius_bottom_left = chamfer
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_rocker_segment(active: bool, hovered: bool = false, accent: Color = Color(0.28, 0.68, 0.92, 1.0), pad_x: float = 6.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if active:
		sb.bg_color = Color(accent.r * 0.82, accent.g * 0.82, accent.b * 0.82, 1.0)
		sb.border_color = accent.lightened(0.45)
	elif hovered:
		sb.bg_color = Color(0.14, 0.18, 0.28, 0.98).lerp(accent, 0.22)
		sb.border_color = accent.lerp(Color(0.86, 0.92, 1.0), 0.35)
	else:
		sb.bg_color = Color(0.10, 0.13, 0.22, 0.96)
		sb.border_color = accent.lerp(Color(0.28, 0.34, 0.48), 0.72)
	sb.set_border_width_all(2)
	sb.corner_radius_top_left = 3
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_right = 3
	sb.corner_radius_bottom_left = 3
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	return sb


static func make_tile_frame(accent: Color, is_selected: bool, is_hover: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.13, 0.20, 0.98).lerp(accent, 0.38) if is_selected else (Color(0.12, 0.15, 0.24, 0.96).lerp(accent, 0.22) if is_hover else Color(0.08, 0.10, 0.18, 0.95).lerp(accent, 0.06))
	sb.border_color = accent.lightened(0.45) if is_selected else (accent.lightened(0.20) if is_hover else accent.lerp(Color(0.32, 0.38, 0.50), 0.52))
	# Strictly identical border_width and content_margin across all states so tiles NEVER shift or resize on hover/select
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.corner_detail = 1
	sb.corner_radius_top_left = 3
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_right = 3
	sb.corner_radius_bottom_left = 3
	sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.72) if is_selected else Color(0.01, 0.02, 0.14, 0.55)
	sb.shadow_size = 5 if is_selected else 2
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


static func make_rail_panel(bg: Color, accent: Color, chamfer: int = 12, pad_x: float = 14.0, pad_y: float = 14.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = accent
	sb.border_width_left = 3
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_detail = 1
	sb.corner_radius_top_left = chamfer
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_right = 3
	sb.corner_radius_bottom_left = chamfer
	sb.shadow_color = Color(accent.r * 0.4, accent.g * 0.4, accent.b * 0.4, 0.22)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(-2, 0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_rail_well(bg: Color, accent: Color, pad_x: float = 8.0, pad_y: float = 5.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.62)
	sb.border_width_left = 2
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 1
	sb.corner_detail = 1
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_right = 2
	sb.corner_radius_bottom_left = 2
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func make_rail_tab(active: bool, hovered: bool, accent: Color, pad_x: float = 6.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if active:
		sb.bg_color = Color(accent.r, accent.g, accent.b, 0.18)
		sb.border_color = accent.lightened(0.32)
	elif hovered:
		sb.bg_color = Color(accent.r, accent.g, accent.b, 0.10)
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.58)
	else:
		sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.22)
	sb.border_width_left = 0
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 2
	sb.corner_detail = 1
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_right = 0
	sb.corner_radius_bottom_left = 0
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = 3.0
	sb.content_margin_bottom = 3.0
	return sb


static func make_rail_tile_frame(accent: Color, is_selected: bool, is_hover: bool = false) -> StyleBoxFlat:
	# Ultra-clean 100% borderless floating tile for FULL STYLIZED RAIL:
	# Zero closed box border in ANY state (normal, hover, OR selected); open corner L-brackets
	# and selected bottom neon bar are drawn cleanly by the tile bracket overlay.
	# Border width & content margin remain strictly constant (2px / 3px) across all states -> 0.000px shift!
	var sb := StyleBoxFlat.new()
	if is_selected:
		sb.bg_color = Color(accent.r, accent.g, accent.b, 0.20)
	elif is_hover:
		sb.bg_color = Color(accent.r, accent.g, accent.b, 0.11)
	else:
		sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.border_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.shadow_size = 0
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.corner_detail = 1
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_right = 6
	sb.corner_radius_bottom_left = 6
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


static func make_candy_pill_style(base_col: Color, hovered: bool = false, pressed: bool = false, pad_x: float = 18.0, pad_y: float = 6.0, hero_capsule: bool = false) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	if hero_capsule:
		sb.texture = _get_candy_pill_hero_texture()
		sb.texture_margin_left = 47.0
		sb.texture_margin_right = 47.0
		sb.texture_margin_top = 24.0
		sb.texture_margin_bottom = 24.0
	else:
		sb.texture = _get_candy_pill_texture()
		sb.texture_margin_left = 17.0
		sb.texture_margin_right = 17.0
		sb.texture_margin_top = 8.0
		sb.texture_margin_bottom = 8.0
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	var tint := base_col
	if pressed:
		tint = base_col.darkened(0.14)
	elif hovered:
		tint = base_col.lightened(0.24)
	sb.modulate_color = tint
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static var _textured_action_tex_cache: Dictionary = {}


static func _get_textured_action_texture(pressed: bool) -> ImageTexture:
	var key: String = "pressed" if pressed else "normal"
	if _textured_action_tex_cache.has(key):
		return _textured_action_tex_cache[key] as ImageTexture
	var w: int = 256
	var h: int = 96
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var chamfer: float = 16.0
	for y in range(h):
		var fy: float = float(y) / float(h - 1)
		for x in range(w):
			# Chamfered octagonal tactical armor plate SDF
			var dx: float = minf(float(x), float(w - 1 - x))
			var dy: float = minf(float(y), float(h - 1 - y))
			var c_dist: float = (dx + dy) - chamfer
			if c_dist < 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var edge_d: float = minf(minf(dx, dy), c_dist * 0.7071)
			# Anti-aliased outer edge
			var alpha: float = clampf(edge_d * 1.15, 0.0, 1.0)
			# Brushed horizontal metal grain + diagonal diamond micro-tread texture
			var brush: float = sin(float(y) * 1.9 + sin(float(x) * 0.07) * 3.0) * 0.032
			var hash_v: float = fposmod(sin(float(x) * 12.9898 + float(y) * 78.233) * 43758.5453, 1.0)
			var grain: float = (hash_v - 0.5) * 0.045
			var diag1: float = absf(fposmod(float(x + y) * 0.16, 2.0) - 1.0)
			var diag2: float = absf(fposmod(float(x - y + 512) * 0.16, 2.0) - 1.0)
			var tread: float = (1.0 - minf(diag1, diag2)) * 0.065

			# Vertical metallic lighting gradient (bright top bevel -> rich brushed mid -> deep shadow lip)
			var lit: float
			if pressed:
				lit = lerpf(0.68, 0.92, fy) - 0.06
			else:
				lit = lerpf(1.16, 0.62, pow(fy, 1.15))
				# Crisp upper glass/metallic specular ridge
				if dy < 14.0 and float(y) < float(h) * 0.5:
					lit += (1.0 - dy / 14.0) * 0.22
			var val: float = clampf(lit + brush + grain + tread, 0.18, 1.35)

			# Outer dark-steel armor bezel (0..4px), glowing metallic inner rim (4..7px), recessed groove (7..10px)
			if edge_d < 3.2:
				val = 0.24
			elif edge_d < 5.8:
				val = 1.32 if not pressed else 0.92
			elif edge_d < 8.0:
				val *= 0.62

			# Side industrial chevron grip ribs on left & right flanks
			var flank_x: float = minf(float(x), float(w - 1 - x))
			if flank_x >= 14.0 and flank_x <= 34.0 and dy >= 22.0:
				var rib: float = fposmod(flank_x + absf(float(y) - float(h) * 0.5) * 0.55, 7.0)
				if rib < 2.2:
					val *= 0.74
				elif rib < 3.5:
					val *= 1.12

			# 4 machined corner hex-bolt rivets
			for bx in [18.0, float(w - 19)]:
				for by in [16.0, float(h - 17)]:
					var rd: float = Vector2(float(x) - bx, float(y) - by).length()
					if rd < 4.5:
						if rd > 3.2:
							val = 0.26
						elif rd < 1.6:
							val = 0.38
						else:
							val = 1.24

			img.set_pixel(x, y, Color(val, val, val, alpha))
	var tex := ImageTexture.create_from_image(img)
	_textured_action_tex_cache[key] = tex
	return tex


static func make_textured_action_style(base_col: Color, hovered: bool = false, pressed: bool = false) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = _get_textured_action_texture(pressed)
	sb.texture_margin_left = 42.0
	sb.texture_margin_right = 42.0
	sb.texture_margin_top = 24.0
	sb.texture_margin_bottom = 24.0
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	var tint := base_col
	if pressed:
		tint = base_col.darkened(0.16)
	elif hovered:
		tint = base_col.lightened(0.22)
	sb.modulate_color = tint
	sb.content_margin_left = 22.0
	sb.content_margin_right = 22.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	return sb


static func apply_textured_action_button(btn: Button, base_col: Color, text_col: Color = Color(1.0, 1.0, 1.0)) -> void:
	if btn == null:
		return
	btn.add_theme_stylebox_override("normal", make_textured_action_style(base_col, false, false))
	btn.add_theme_stylebox_override("hover", make_textured_action_style(base_col, true, false))
	btn.add_theme_stylebox_override("pressed", make_textured_action_style(base_col, false, true))
	btn.add_theme_stylebox_override("disabled", make_textured_action_style(base_col.darkened(0.30), false, true))
	btn.add_theme_stylebox_override("focus", make_textured_action_style(base_col, false, false))
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.92, 0.96, 1.0))
	btn.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.10, 0.98))
	btn.add_theme_constant_override("outline_size", 4)
	attach_button_fx(btn)


static func apply_candy_pill_button(btn: Button, base_col: Color, text_col: Color = Color(1.0, 1.0, 1.0), hero_capsule: bool = false) -> void:
	if btn == null:
		return
	btn.add_theme_stylebox_override("normal", make_candy_pill_style(base_col, false, false, 18.0, 6.0, hero_capsule))
	btn.add_theme_stylebox_override("hover", make_candy_pill_style(base_col, true, false, 18.0, 6.0, hero_capsule))
	btn.add_theme_stylebox_override("pressed", make_candy_pill_style(base_col, false, true, 18.0, 6.0, hero_capsule))
	btn.add_theme_stylebox_override("disabled", make_candy_pill_style(base_col.darkened(0.22), false, true, 18.0, 6.0, hero_capsule))
	btn.add_theme_stylebox_override("focus", make_candy_pill_style(base_col, false, false, 18.0, 6.0, hero_capsule))
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.92, 0.98, 1.0))
	btn.add_theme_color_override("font_disabled_color", Color(0.82, 0.88, 0.94, 0.90))
	btn.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.18, 0.95))
	btn.add_theme_constant_override("outline_size", 2)
	attach_button_fx(btn)


static func make_console_button(accent: Color, fill: Color, is_hover: bool = false, _chamfer: int = 10) -> StyleBoxTexture:
	return make_candy_pill_style(fill.lerp(accent, 0.14), is_hover, false, 14.0, 5.0)


static func apply_console_button_style(btn: Button, accent: Color, base_fill: Color) -> void:
	apply_candy_pill_button(btn, base_fill.lerp(accent, 0.12))


static func apply_to(root_node: Node, accent: Color = Color(0.68, 0.80, 0.96, 0.96)) -> void:
	if root_node is PanelContainer:
		var nname: String = root_node.name
		if nname in ["RosterPanel", "BiomeCard", "BrowserPanel", "HostPanel", "RoomSettingsPanel"]:
			var cur_sb: StyleBox = root_node.get_theme_stylebox("panel")
			var px: float = cur_sb.content_margin_left if cur_sb != null and cur_sb.content_margin_left > 0.0 else 16.0
			var py: float = cur_sb.content_margin_top if cur_sb != null and cur_sb.content_margin_top > 0.0 else 12.0
			root_node.add_theme_stylebox_override("panel", make_moonbase_wire_panel(Color(0.08, 0.11, 0.20, 0.26), accent, 8, px, py))
		elif nname in ["PauseCard", "SummaryCard"]:
			var cur_sb2: StyleBox = root_node.get_theme_stylebox("panel")
			var px2: float = cur_sb2.content_margin_left if cur_sb2 != null and cur_sb2.content_margin_left > 0.0 else 20.0
			var py2: float = cur_sb2.content_margin_top if cur_sb2 != null and cur_sb2.content_margin_top > 0.0 else 16.0
			root_node.add_theme_stylebox_override("panel", make_chamfer_panel(Color(0.09, 0.12, 0.22, 0.95), accent, 12, px2, py2))
	elif root_node is Button:
		if not (root_node is MapArrowButton):
			attach_button_fx(root_node as Button)
	for c in root_node.get_children():
		apply_to(c, accent)


static func attach_button_fx(btn: Button) -> void:
	if btn == null or btn.has_meta("_fx_btn"):
		return
	btn.set_meta("_fx_btn", true)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.resized.connect(func(): btn.pivot_offset = btn.size * 0.5)
	btn.pivot_offset = btn.size * 0.5
	btn.mouse_entered.connect(func():
		if btn.disabled:
			return
		btn.pivot_offset = btn.size * 0.5
		var tw := btn.create_tween().set_parallel(true)
		tw.tween_property(btn, "scale", Vector2(1.035, 1.035), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "modulate", Color(1.22, 1.26, 1.32, 1.0), 0.07)
	)
	btn.mouse_exited.connect(func():
		btn.pivot_offset = btn.size * 0.5
		var tw := btn.create_tween().set_parallel(true)
		tw.tween_property(btn, "scale", Vector2.ONE, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(btn, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.09)
	)
	btn.pressed.connect(func():
		if btn.disabled:
			return
		btn.pivot_offset = btn.size * 0.5
		var tw := btn.create_tween()
		tw.tween_property(btn, "scale", Vector2(0.95, 0.95), 0.04)
		tw.tween_property(btn, "scale", Vector2(1.02, 1.02), 0.08)
	)
