extends SceneTree

## Generates 4 ultra-clean, seamlessly tileable 512x512 micro-grained sci-fi PBR texture sets
## (albedo, normal, roughness) under res://assets/textures/units/:
##   - ironworks : Sleek directional brushed titanium / gunmetal satin grain
##   - biosphere : Smooth satin aerospace ceramic-composite with ultra-subtle micro-pebble sheen
##   - aetherium : Refined anodized pearl-titanium / fine bead-blasted composite
##   - rustbelt  : Subtly hammered & matte-weathered industrial iron patina
## Zero arbitrary diagonal cuts, zero fake grid lines — lets the 3D geometry bevels define the panels.

const OUT_DIR := "res://assets/textures/units"
const SZ := 512

const N_GRID := 128
var _noise_grid: PackedFloat32Array = PackedFloat32Array()
var _noise_grid_b: PackedFloat32Array = PackedFloat32Array()


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_init_periodic_noise()

	_generate_ironworks()
	_generate_biosphere()
	_generate_aetherium()
	_generate_rustbelt()

	print("[UNIT_TEX] Generated all 4 cut-free micro-grained 512x512 PBR texture sets in %s" % OUT_DIR)
	quit(0)


func _init_periodic_noise() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260412
	_noise_grid.resize(N_GRID * N_GRID)
	_noise_grid_b.resize(N_GRID * N_GRID)
	for i in range(N_GRID * N_GRID):
		_noise_grid[i] = rng.randf()
		_noise_grid_b[i] = rng.randf()


## Seamless periodic bilinear value noise in [0, 1] for UV in [0, 1), tiled at integer (fx_freq, fy_freq).
func _pnoise_aniso(u: float, v: float, fx_freq: int, fy_freq: int, use_b: bool = false) -> float:
	var x := u * float(fx_freq)
	var y := v * float(fy_freq)
	var xi := int(floor(x))
	var yi := int(floor(y))
	var fx := x - float(xi)
	var fy := y - float(yi)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var x0 := posmod(xi, fx_freq) % N_GRID
	var x1 := posmod(xi + 1, fx_freq) % N_GRID
	var y0 := posmod(yi, fy_freq) % N_GRID
	var y1 := posmod(yi + 1, fy_freq) % N_GRID
	var grid := _noise_grid_b if use_b else _noise_grid
	var a := grid[y0 * N_GRID + x0]
	var b := grid[y0 * N_GRID + x1]
	var c := grid[y1 * N_GRID + x0]
	var d := grid[y1 * N_GRID + x1]
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


func _fbm_clean(u: float, v: float, base_freq: int, use_b: bool = false) -> float:
	var n := _pnoise_aniso(u, v, base_freq, base_freq, use_b) * 0.52
	n += _pnoise_aniso(u + 0.17, v + 0.31, base_freq * 2, base_freq * 2, use_b) * 0.30
	n += _pnoise_aniso(u + 0.43, v + 0.13, base_freq * 4, base_freq * 4, use_b) * 0.18
	return n


func _save_pbr_set(prefix: String, img_alb: Image, heights: PackedFloat32Array, img_rgh: Image, normal_strength: float) -> void:
	var img_nrm := Image.create(SZ, SZ, false, Image.FORMAT_RGB8)
	for y in range(SZ):
		var ym := (y - 1 + SZ) % SZ
		var yp := (y + 1) % SZ
		for x in range(SZ):
			var xm := (x - 1 + SZ) % SZ
			var xp := (x + 1) % SZ
			# Clean 3x3 Sobel gradient for smooth, alias-free 4K micro-normals
			var tl := heights[ym * SZ + xm]
			var tc := heights[ym * SZ + x]
			var tr := heights[ym * SZ + xp]
			var ml := heights[y * SZ + xm]
			var mr := heights[y * SZ + xp]
			var bl := heights[yp * SZ + xm]
			var bc := heights[yp * SZ + x]
			var br := heights[yp * SZ + xp]
			var dx := ((tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)) * 0.25
			var dy := ((bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)) * 0.25
			var n := Vector3(-dx * normal_strength, -dy * normal_strength, 1.0).normalized()
			img_nrm.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))

	var p_alb := "%s/%s_albedo.png" % [OUT_DIR, prefix]
	var p_nrm := "%s/%s_normal.png" % [OUT_DIR, prefix]
	var p_rgh := "%s/%s_roughness.png" % [OUT_DIR, prefix]
	img_alb.save_png(ProjectSettings.globalize_path(p_alb))
	img_nrm.save_png(ProjectSettings.globalize_path(p_nrm))
	img_rgh.save_png(ProjectSettings.globalize_path(p_rgh))
	print("[UNIT_TEX] Saved clean micro-grained %s (_albedo, _normal, _roughness)" % prefix)


# =============================================================================
# 1. IRONWORKS: Sleek directional brushed titanium / gunmetal satin grain
# =============================================================================
func _generate_ironworks() -> void:
	var img_alb := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	var img_rgh := Image.create(SZ, SZ, false, Image.FORMAT_L8)
	var heights := PackedFloat32Array()
	heights.resize(SZ * SZ)

	for y in range(SZ):
		var v := float(y) / float(SZ)
		# Fine parallel satin brush filaments along U
		var row_fine := (_pnoise_aniso(0.07, v, 4, 128, false) - 0.5) * 0.65
		var row_med := (_pnoise_aniso(0.23, v, 4, 48, true) - 0.5) * 0.35
		for x in range(SZ):
			var u := float(x) / float(SZ)
			# Anisotropic elongated brush streaks + subtle broad rolled-metal tonal variation
			var streak_a := _pnoise_aniso(u, v, 6, 96, false) - 0.5
			var streak_b := _pnoise_aniso(u + 0.37, v + 0.11, 12, 128, true) - 0.5
			var broad := _fbm_clean(u, v, 4, false) - 0.5

			var brush := streak_a * 0.50 + streak_b * 0.25 + (row_fine + row_med) * 0.25
			var h := 0.50 + brush * 0.28 + broad * 0.08
			var alb := clampf(0.92 + brush * 0.055 + broad * 0.045, 0.86, 0.98)
			var rgh := clampf(0.27 - brush * 0.075 + broad * 0.06, 0.20, 0.36)

			heights[y * SZ + x] = h
			img_alb.set_pixel(x, y, Color(alb * 0.985, alb * 0.995, alb, 1.0))
			img_rgh.set_pixel(x, y, Color(rgh, rgh, rgh, 1.0))

	_save_pbr_set("ironworks", img_alb, heights, img_rgh, 1.8)


# =============================================================================
# 2. BIOSPHERE: Smooth satin aerospace ceramic-composite (subtle micro-pebble)
# =============================================================================
func _generate_biosphere() -> void:
	var img_alb := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	var img_rgh := Image.create(SZ, SZ, false, Image.FORMAT_L8)
	var heights := PackedFloat32Array()
	heights.resize(SZ * SZ)

	for y in range(SZ):
		var v := float(y) / float(SZ)
		for x in range(SZ):
			var u := float(x) / float(SZ)
			# Silky micro-pebble ceramic glaze + gentle broad composite sheen
			var pebble_hi := _pnoise_aniso(u, v, 64, 64, false) - 0.5
			var pebble_mid := _pnoise_aniso(u + 0.29, v + 0.17, 32, 32, true) - 0.5
			var sheen_cloud := _fbm_clean(u, v, 4, true) - 0.5

			var micro := pebble_hi * 0.55 + pebble_mid * 0.45
			var h := 0.50 + micro * 0.22 + sheen_cloud * 0.06
			var alb := clampf(0.94 + micro * 0.025 + sheen_cloud * 0.035, 0.89, 0.98)
			var rgh := clampf(0.28 + micro * 0.065 + sheen_cloud * 0.085, 0.20, 0.38)

			heights[y * SZ + x] = h
			img_alb.set_pixel(x, y, Color(alb * 0.99, alb, alb * 0.995, 1.0))
			img_rgh.set_pixel(x, y, Color(rgh, rgh, rgh, 1.0))

	_save_pbr_set("biosphere", img_alb, heights, img_rgh, 1.4)


# =============================================================================
# 3. AETHERIUM: Anodized pearl-titanium / smooth bead-blasted composite
# =============================================================================
func _generate_aetherium() -> void:
	var img_alb := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	var img_rgh := Image.create(SZ, SZ, false, Image.FORMAT_L8)
	var heights := PackedFloat32Array()
	heights.resize(SZ * SZ)

	for y in range(SZ):
		var v := float(y) / float(SZ)
		for x in range(SZ):
			var u := float(x) / float(SZ)
			# Ultra-fine bead-blasted anodized satin + velvety pearl sheen variation
			var bead := (_pnoise_aniso(u, v, 96, 96, true) - 0.5) * 0.6 + (_pnoise_aniso(u + 0.19, v + 0.41, 48, 48, false) - 0.5) * 0.4
			var pearl := _fbm_clean(u, v, 3, false) - 0.5

			var h := 0.50 + bead * 0.16 + pearl * 0.04
			var alb := clampf(0.945 + pearl * 0.04 + bead * 0.02, 0.90, 0.985)
			var rgh := clampf(0.21 + pearl * 0.075 + bead * 0.045, 0.15, 0.29)

			heights[y * SZ + x] = h
			img_alb.set_pixel(x, y, Color(alb * 0.98, alb * 0.992, alb, 1.0))
			img_rgh.set_pixel(x, y, Color(rgh, rgh, rgh, 1.0))

	_save_pbr_set("aetherium", img_alb, heights, img_rgh, 1.2)


# =============================================================================
# 4. RUSTBELT: Subtly hammered & matte-weathered industrial iron patina
# =============================================================================
func _generate_rustbelt() -> void:
	var img_alb := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	var img_rgh := Image.create(SZ, SZ, false, Image.FORMAT_L8)
	var heights := PackedFloat32Array()
	heights.resize(SZ * SZ)

	for y in range(SZ):
		var v := float(y) / float(SZ)
		for x in range(SZ):
			var u := float(x) / float(SZ)
			# Organic hammered-iron dimples (soft multi-scale cellular depressions) + matte patina
			var d1 := _pnoise_aniso(u, v, 16, 16, false)
			var d2 := _pnoise_aniso(u + 0.33, v + 0.21, 32, 32, true)
			# Soft inverted-abs creates gentle hammered-metal scallops without harsh edges
			var hammer := (1.0 - absf(d1 * 2.0 - 1.0)) * 0.55 + (1.0 - absf(d2 * 2.0 - 1.0)) * 0.45
			var grit := _pnoise_aniso(u, v, 64, 64, false) - 0.5
			var patina := _fbm_clean(u, v, 6, true)

			var h := 0.50 + (hammer - 0.5) * 0.34 + grit * 0.12
			var oxid := smoothstep(0.42, 0.76, patina)
			var alb := clampf(0.91 - oxid * 0.09 + (hammer - 0.5) * 0.05 + grit * 0.03, 0.80, 0.96)
			var rgh := clampf(0.42 + oxid * 0.18 - (hammer - 0.5) * 0.08 + grit * 0.05, 0.36, 0.64)

			# Subtle warm matte-iron tone variation (preserves team livery cleanly)
			var r_col := clampf(alb * (1.0 + oxid * 0.03), 0.78, 0.98)
			var g_col := clampf(alb * (1.0 - oxid * 0.01), 0.78, 0.97)
			var b_col := clampf(alb * (1.0 - oxid * 0.04), 0.76, 0.96)

			heights[y * SZ + x] = h
			img_alb.set_pixel(x, y, Color(r_col, g_col, b_col, 1.0))
			img_rgh.set_pixel(x, y, Color(rgh, rgh, rgh, 1.0))

	_save_pbr_set("rustbelt", img_alb, heights, img_rgh, 2.6)
