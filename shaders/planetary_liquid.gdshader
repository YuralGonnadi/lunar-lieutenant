shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

// 128x128 RGBAF: R = height, G = scorch, B = fog [0..1], A = unused
uniform sampler2D u_height_fog_tex : filter_linear, repeat_enable;
// 128x128 RGBAF: R = waterDepth, G = poolDepth, B = extrapolated flat waterSurface (> -500) OR encoded poolRim (< -1500: -2000-surf) OR -999 dry, A = flowSpeed
uniform sampler2D u_liquid_tex : filter_linear, repeat_enable;
// Seamless tileable RGBA8 procedural noise
uniform sampler2D u_noise_tex : filter_linear_mipmap, repeat_enable;
// Screen-space refraction texture for distorting the underwater terrain floor
uniform sampler2D u_screen_tex : hint_screen_texture, filter_linear;

uniform vec2 u_patch_origin = vec2(0.0, 0.0);
uniform float u_world_size = 144.0;
uniform float u_fog_enabled = 1.0;

// Biome-aware Energy Pool translucent fluid palette (driven by TerrainLiquidController.set_biome)
uniform vec3 u_pool_deep_col = vec3(0.018, 0.005, 0.062);
uniform vec3 u_pool_mid_col = vec3(0.068, 0.022, 0.210);
uniform vec3 u_pool_vein_col = vec3(0.195, 0.075, 0.480);
uniform vec3 u_pool_hot_col = vec3(0.720, 0.560, 0.980);
uniform float u_pool_emission_scale = 1.0;
// 0.0 = translucent glowing fluid Energy Pool, 1.0 = Geothermal Vent / Magma-Heat Fissure
uniform float u_geothermal_mode = 0.0;

varying vec3 v_world_pos;
varying vec2 v_toroidal_xz;
varying vec2 v_uv;
varying vec2 v_grad;

// Exact 4-tap hardware-accelerated C2-continuous Cubic B-Spline lookup (zero bilinear texel kinks!)
vec4 sample_bicubic_bspline(sampler2D tex, vec2 uv, vec2 tex_size) {
	vec2 inv_size = 1.0 / tex_size;
	vec2 tc = uv * tex_size - 0.5;
	vec2 f = fract(tc);
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;

	vec2 w0 = (1.0 / 6.0) * (-f3 + 3.0 * f2 - 3.0 * f + 1.0);
	vec2 w1 = (1.0 / 6.0) * (3.0 * f3 - 6.0 * f2 + 4.0);
	vec2 w2 = (1.0 / 6.0) * (-3.0 * f3 + 3.0 * f2 + 3.0 * f + 1.0);
	vec2 w3 = (1.0 / 6.0) * f3;

	vec2 g0 = w0 + w1;
	vec2 g1 = w2 + w3;
	vec2 h0 = (w1 / g0) - 0.5;
	vec2 h1 = (w3 / g1) + 1.5;

	vec2 base = floor(tc);
	vec2 uv0 = (base + h0) * inv_size;
	vec2 uv1 = (base + h1) * inv_size;

	vec4 s00 = textureLod(tex, vec2(uv0.x, uv0.y), 0.0);
	vec4 s10 = textureLod(tex, vec2(uv1.x, uv0.y), 0.0);
	vec4 s01 = textureLod(tex, vec2(uv0.x, uv1.y), 0.0);
	vec4 s11 = textureLod(tex, vec2(uv1.x, uv1.y), 0.0);

	return mix(mix(s11, s01, g0.x), mix(s10, s00, g0.x), g0.y);
}

// Valid-only bilinear sampler for extrapolated flat water surface (B > -500) so dry/pool sentinels never bleed!
vec2 sample_valid_water_surface(vec2 uv) {
	vec2 tc = uv * 128.0 - 0.5;
	vec2 f = fract(tc);
	ivec2 b = ivec2(floor(tc));
	ivec2 i00 = ivec2(b.x & 127, b.y & 127);
	ivec2 i10 = ivec2((b.x + 1) & 127, b.y & 127);
	ivec2 i01 = ivec2(b.x & 127, (b.y + 1) & 127);
	ivec2 i11 = ivec2((b.x + 1) & 127, (b.y + 1) & 127);

	float s00 = texelFetch(u_liquid_tex, i00, 0).b;
	float s10 = texelFetch(u_liquid_tex, i10, 0).b;
	float s01 = texelFetch(u_liquid_tex, i01, 0).b;
	float s11 = texelFetch(u_liquid_tex, i11, 0).b;

	float w00 = (s00 > -500.0) ? ((1.0 - f.x) * (1.0 - f.y)) : 0.0;
	float w10 = (s10 > -500.0) ? (f.x * (1.0 - f.y)) : 0.0;
	float w01 = (s01 > -500.0) ? ((1.0 - f.x) * f.y) : 0.0;
	float w11 = (s11 > -500.0) ? (f.x * f.y) : 0.0;

	float w_tot = w00 + w10 + w01 + w11;
	if (w_tot <= 0.0001) {
		return vec2(-999.0, 0.0);
	}
	return vec2((s00 * w00 + s10 * w10 + s01 * w01 + s11 * w11) / w_tot, 1.0);
}

void vertex() {
	vec2 xz = u_patch_origin + VERTEX.xz;
	float ws = max(u_world_size, 1.0);
	vec2 uv = xz / ws;

	float terrain_h = textureLod(u_height_fog_tex, uv, 0.0).r;
	vec4 liq = textureLod(u_liquid_tex, uv, 0.0);

	float eps = 1.0 / 128.0;
	vec2 uv_l = uv - vec2(eps, 0.0);
	vec2 uv_r = uv + vec2(eps, 0.0);
	vec2 uv_d = uv - vec2(0.0, eps);
	vec2 uv_u = uv + vec2(0.0, eps);
	float hL = textureLod(u_height_fog_tex, uv_l, 0.0).r;
	float hR = textureLod(u_height_fog_tex, uv_r, 0.0).r;
	float hD = textureLod(u_height_fog_tex, uv_d, 0.0).r;
	float hU = textureLod(u_height_fog_tex, uv_u, 0.0).r;
	v_grad = vec2(hR - hL, hU - hD);

	float wy = terrain_h - 0.12;
	float geo_flat = 1.0 - step(0.5, u_geothermal_mode);

	if (liq.g > 0.008 && liq.g >= liq.r * 0.8) {
		// Calm in-place standing breathing heave on translucent Energy Pools (zero directional drift!)
		float wave_amp = smoothstep(0.05, 0.85, liq.g) * 0.024 * geo_flat;
		float pool_stand = sin(xz.x * 1.10) * cos(xz.y * 1.05) * sin(TIME * 1.05) * 0.60
		                 + cos(xz.x * 1.55 - xz.y * 1.45) * cos(TIME * 0.82 + 1.2) * 0.40;
		// +0.075 vertical cushion keeps the C2 B-Spline shoreline cleanly above coarse 1u terrain triangles
		wy = terrain_h + liq.g + (0.075 * geo_flat) + pool_stand * wave_amp;
	} else if (liq.b > -950.0) {
		// Extrapolated flat ocean/lake surface: deep interior uses bilinear liq.b; shore uses 4-tap valid-only filter!
		vec2 ws_info = (liq.r > 0.35 && liq.b > -500.0) ? vec2(liq.b, 1.0) : sample_valid_water_surface(uv);
		if (ws_info.y > 0.5) {
			float water_plane_y = ws_info.x;
			float local_d = max(water_plane_y - terrain_h, 0.0);
			float wave_amp = smoothstep(0.08, 0.90, local_d) * (0.024 + clamp(liq.a, 0.0, 2.0) * 0.022);
			float stand_w = sin(xz.x * 0.95) * cos(xz.y * 0.88) * sin(TIME * 1.15) * 0.55
			              + cos(xz.x * 1.40 - xz.y * 1.25) * cos(TIME * 0.92 + 0.8) * 0.45;
			wy = water_plane_y + stand_w * wave_amp;
		}
	} else if (liq.b < -1500.0) {
		// CPU-precomputed 1-ring Energy Pool rim lift (encoded as -2000.0 - poolSurf)
		wy = (-2000.0 - liq.b) + (0.075 * geo_flat);
	}

	VERTEX.y = wy;
	NORMAL = vec3(0.0, 1.0, 0.0);
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, 1.0);

	v_world_pos = vec3(xz.x, wy, xz.y);
	v_toroidal_xz = xz;
	v_uv = uv;
}

void fragment() {
	// Zero discard & zero dFdx/dFdy: 100% uniform control flow for Intel D3D12 DXIL stability.
	vec4 h_data = textureLod(u_height_fog_tex, v_uv, 0.0);
	float fog_val = (u_fog_enabled > 0.5) ? clamp(h_data.b, 0.0, 1.0) : 1.0;

	vec4 liq = textureLod(u_liquid_tex, v_uv, 0.0);
	float geo_mode = step(0.5, u_geothermal_mode);

	// True C2-continuous 4-tap Cubic B-Spline depth & terrain lookup: mathematically smooth curves, ZERO bilinear texel kinks!
	vec4 smooth_liq = sample_bicubic_bspline(u_liquid_tex, v_uv, vec2(128.0));
	float smooth_terrain_h = sample_bicubic_bspline(u_height_fog_tex, v_uv, vec2(128.0)).r;
	float smooth_water_d = max(smooth_liq.r, 0.0);
	float smooth_pool_d = max(smooth_liq.g, 0.0);
	float is_pool = smoothstep(0.02, 0.14, max(liq.g, smooth_pool_d) - max(liq.r, smooth_water_d) * 0.5);

	vec2 wp = v_toroidal_xz;
	// Gentle 4K per-pixel organic scalloped shoreline undulation riding the C2 B-Spline contour
	float sc1 = sin(wp.x * 1.55 + wp.y * 0.95) * cos(wp.x * 0.88 - wp.y * 1.48);
	float sc2 = sin(wp.x * 2.15 - wp.y * 1.75 + 1.1) * 0.30;
	float scallop_wave = sc1 * 0.74 + sc2 * 0.26;
	float scallop_env = smoothstep(0.06, 0.22, smooth_pool_d) * smoothstep(0.62, 0.18, smooth_pool_d);
	float edge_depth_pool = max(smooth_pool_d + scallop_wave * scallop_env * 0.042 * (1.0 - geo_mode), 0.0);

	// Flat extrapolated water surface intersection eliminates stairstepping on ocean/lake shorelines
	vec2 ws_frag = (liq.r > 0.35 && liq.b > -500.0) ? vec2(liq.b, 1.0) : sample_valid_water_surface(v_uv);
	float bank_h = mix(h_data.r, smooth_terrain_h, 0.55);
	float raw_plane_d = (ws_frag.y > 0.5) ? (ws_frag.x - bank_h) : 0.0;
	float shore_ripple = scallop_wave * 0.016 * smoothstep(0.0, 0.16, raw_plane_d) * smoothstep(0.40, 0.08, raw_plane_d);
	float water_plane_d = max(raw_plane_d + shore_ripple, 0.0);
	float water_presence = smoothstep(0.002, 0.032, smooth_water_d);
	float effective_water_d = water_plane_d * water_presence;

	float tex_depth = mix(effective_water_d, mix(edge_depth_pool, liq.g, geo_mode), is_pool);
	float geo_depth = v_world_pos.y - smooth_terrain_h;
	// For fluid pools, the C2 Cubic B-Spline pool_feather defines the shoreline cleanly above 1u terrain triangles
	float geo_valid = mix(smoothstep(-0.015, 0.025, effective_water_d), smoothstep(-0.14, -0.02, geo_depth), is_pool * (1.0 - geo_mode));
	float valid = step(0.008, fog_val) * smoothstep(0.008, 0.045, tex_depth) * geo_valid;

	float depth = max(tex_depth, 0.0);

	// Smooth, moire-free dual-layer world-space dynamic water ripples driven by finite-volume flowSpeed (liq.a)
	float hyd_speed = clamp(liq.a, 0.0, 2.5);
	float rush_factor = smoothstep(0.06, 0.65, hyd_speed);
	float flow_speed = mix(0.22, 1.25, smoothstep(0.06, 0.90, hyd_speed));
	vec2 dir_a = vec2(0.842, 0.539);
	vec2 dir_b = vec2(-0.485, 0.874);

	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float noise_lod = clamp((cam_dist - 18.0) * 0.035, 0.0, 2.5);

	vec2 uv0 = wp * 0.034 + dir_a * (TIME * 0.048 * flow_speed);
	vec2 uv1 = wp * 0.072 + dir_b * (TIME * 0.068 * flow_speed) + vec2(0.37, 0.61);

	vec4 n0 = textureLod(u_noise_tex, uv0, noise_lod);
	vec4 n1 = textureLod(u_noise_tex, uv1, noise_lod);
	vec4 n_flow = mix(n0, n1, 0.45);

	// Smooth finite-difference normal from two clean noise octaves
	float du = 1.0 / 128.0;
	vec4 n0_x = textureLod(u_noise_tex, uv0 + vec2(du, 0.0), noise_lod);
	vec4 n0_z = textureLod(u_noise_tex, uv0 + vec2(0.0, du), noise_lod);
	vec4 n1_x = textureLod(u_noise_tex, uv1 + vec2(du, 0.0), noise_lod);
	vec4 n1_z = textureLod(u_noise_tex, uv1 + vec2(0.0, du), noise_lod);

	float rip_h  = n0.r * 0.58 + n1.g * 0.42;
	float rip_hx = n0_x.r * 0.58 + n1_x.g * 0.42;
	float rip_hz = n0_z.r * 0.58 + n1_z.g * 0.42;
	vec2 deriv_rip = clamp(vec2(rip_hx - rip_h, rip_hz - rip_h) * 2.8, vec2(-0.42), vec2(0.42));

	// Dynamic fixed-direction swell
	float pA = dot(wp, dir_a) * 0.92 - TIME * 1.95;
	float pB = dot(wp, dir_b) * 1.32 + TIME * 1.45;
	vec2 swell_grad = dir_a * (cos(pA) * 0.11) + dir_b * (cos(pB) * 0.08);

	float deep_boost = mix(0.45, 0.95, smoothstep(0.06, 1.40, depth));
	float dist_atten = clamp(1.0 - (cam_dist - 24.0) / 120.0, 0.45, 1.0);
	float n_gain = 0.28 * dist_atten * deep_boost;

	// Balanced standing-pool liquid ripple solver (100% silky analytic gradients — ZERO crinkly noise & ZERO net flow!):
	// Oscillating multi-axis standing swells + iterative domain warp create smooth, calm, realistic standing liquid!
	vec2 q = wp + vec2(
		sin(wp.y * 0.85 + wp.x * 0.38) * cos(TIME * 0.44) * 0.62 + cos(wp.y * 1.45 - wp.x * 0.75) * sin(TIME * 0.36 + 1.1) * 0.30,
		cos(wp.x * 0.82 - wp.y * 0.42) * sin(TIME * 0.41 + 0.7) * 0.62 + sin(wp.x * 1.38 + wp.y * 0.82) * cos(TIME * 0.33 + 2.3) * 0.30
	);

	// 6 isotropically balanced standing wave modes across 60-deg rotated axes -> exact zero directional drift
	vec2 wv1 = vec2(0.866, 0.500) * 1.85;
	vec2 wv2 = vec2(-0.866, 0.500) * 2.05;
	vec2 wv3 = vec2(0.000, 1.000) * 2.35;
	vec2 wv4 = vec2(0.500, -0.866) * 3.10;
	vec2 wv5 = vec2(-0.500, -0.866) * 3.65;
	vec2 wv6 = vec2(0.966, -0.259) * 4.55;

	float a1 = dot(q, wv1) + 0.4 + 0.38 * sin(TIME * 0.62 + 0.3);
	float t1 = 0.65 + 0.35 * cos(TIME * 0.74 + 0.3);
	float s1 = sin(a1) * t1;
	vec2 g1 = wv1 * (cos(a1) * t1);

	float a2 = dot(q, wv2) + 1.7 + 0.38 * cos(TIME * 0.58 + 1.1);
	float t2 = 0.65 + 0.35 * sin(TIME * 0.68 + 1.1);
	float s2 = sin(a2) * t2;
	vec2 g2 = wv2 * (cos(a2) * t2);

	float a3 = dot(q, wv3) + 2.9 + 0.35 * sin(TIME * 0.66 + 2.2);
	float t3 = 0.65 + 0.35 * cos(TIME * 0.80 + 2.2);
	float s3 = sin(a3) * t3;
	vec2 g3 = wv3 * (cos(a3) * t3);

	// Iterative organic warp bends medium/fine standing wavelets smoothly along the primary swells
	vec2 q2 = q - (g1 * 0.075 + g2 * 0.075 + g3 * 0.060);

	float a4 = dot(q2, wv4) + 0.9 + 0.42 * cos(TIME * 0.88 + 0.5);
	float t4 = 0.60 + 0.40 * sin(TIME * 0.96 + 0.5);
	float s4 = sin(a4) * t4;
	vec2 g4 = wv4 * (cos(a4) * t4);

	float a5 = dot(q2, wv5) + 3.4 + 0.42 * sin(TIME * 0.94 + 1.9);
	float t5 = 0.60 + 0.40 * cos(TIME * 1.04 + 1.9);
	float s5 = sin(a5) * t5;
	vec2 g5 = wv5 * (cos(a5) * t5);

	float a6 = dot(q2, wv6) + 2.1 + 0.40 * cos(TIME * 1.12 + 2.8);
	float t6 = 0.58 + 0.42 * sin(TIME * 1.22 + 2.8);
	float s6 = sin(a6) * t6;
	vec2 g6 = wv6 * (cos(a6) * t6);

	// Crisp fine standing capillary wavelets so light catches sharp wet-water glints across the ripples
	vec2 wv7 = vec2(0.38, 0.925) * 6.40;
	vec2 wv8 = vec2(-0.82, -0.57) * 8.20;
	float a7 = dot(q2, wv7) + 1.3 + 0.45 * sin(TIME * 1.32 + 0.8);
	float t7 = 0.55 + 0.45 * cos(TIME * 1.42 + 0.8);
	vec2 g7 = wv7 * (cos(a7) * t7);
	float a8 = dot(q2, wv8) + 4.0 + 0.45 * cos(TIME * 1.54 + 2.1);
	float t8 = 0.55 + 0.45 * sin(TIME * 1.62 + 2.1);
	vec2 g8 = wv8 * (cos(a8) * t8);

	float stand_h = (s1 * 0.28 + s2 * 0.25 + s3 * 0.21 + s4 * 0.13 + s5 * 0.09 + s6 * 0.05);
	float pool_wave_h = clamp(0.50 + stand_h * 0.58, 0.0, 1.0);
	vec2 wave_grad = g1 * 0.13 + g2 * 0.12 + g3 * 0.10 + g4 * 0.072 + g5 * 0.056 + g6 * 0.036 + g7 * 0.022 + g8 * 0.014;

	float pool_n_gain = mix(0.36, 1.05, smoothstep(0.10, 0.42, edge_depth_pool)) * dist_atten;
	vec2 pool_pert = clamp((-wave_grad * 0.62) * pool_n_gain, vec2(-0.56), vec2(0.56));

	// Ocean ripples vs calm standing fluid pool vs cracked volcanic geothermal crust
	vec2 ocean_pert = (deriv_rip - swell_grad) * n_gain;
	vec2 geo_crust_pert = (vec2(n0.r - 0.5, n1.g - 0.5) * 0.42 + deriv_rip * 0.14) * dist_atten;
	vec2 pert_xz = mix(ocean_pert, mix(pool_pert, geo_crust_pert, geo_mode), is_pool);

	vec3 ts_n = normalize(vec3(pert_xz.x, pert_xz.y, 1.0));
	NORMAL_MAP = ts_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// World-space view Fresnel & crisp wet-liquid specular highlights (gleaming crests, deep rich purple body!)
	vec3 world_n = normalize(vec3(pert_xz.x, 1.0, pert_xz.y));
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float ndv = max(dot(world_n, V), 0.001);
	float fres = 0.04 + 0.96 * pow(1.0 - ndv, 3.6);

	vec3 sun_dir = normalize(vec3(0.65, 0.58, 0.49));
	vec3 rim_dir = normalize(vec3(-0.48, 0.78, -0.40));
	vec3 h_sun = normalize(sun_dir + V);
	vec3 h_rim = normalize(rim_dir + V);
	float ndh_s = max(dot(world_n, h_sun), 0.0);
	float ndh_r = max(dot(world_n, h_rim), 0.0);
	// Crisp glossy wet-water specular glints on curved standing ripple crests
	float pool_spec_sharp = pow(ndh_s, 140.0) * 1.45 + pow(ndh_r, 95.0) * 0.72;
	float pool_spec_sheen = pow(ndh_s, 36.0) * 0.16 + pow(ndh_r, 28.0) * 0.09;

	// Clean screen-space floor refraction (active for both ocean and translucent fluid pools, off for solid basalt vents)
	float refract_mask = smoothstep(0.08, 0.42, depth) * (1.0 - is_pool * geo_mode);
	float refract_amt = mix(0.006 + 0.005 * smoothstep(0.10, 1.4, depth), 0.015 + 0.008 * smoothstep(0.08, 0.85, depth), is_pool);
	vec2 refract_uv = clamp(SCREEN_UV + pert_xz * refract_amt * refract_mask, vec2(0.002), vec2(0.998));
	vec3 floor_col = textureLod(u_screen_tex, refract_uv, 0.0).rgb;

	// Element A: Medium-Deep Sapphire Liquid Water (~25% darker)
	vec3 absorb = exp(-depth * vec3(1.15, 0.55, 0.24));
	vec3 shallow_blue = vec3(0.058, 0.250, 0.520);
	vec3 deep_blue = vec3(0.014, 0.082, 0.225);
	vec3 ocean_tint = mix(deep_blue, shallow_blue, clamp(absorb.g * 0.94, 0.0, 1.0));
	float water_opacity = clamp(0.16 + 0.64 * (1.0 - exp(-depth * 1.05)), 0.0, 0.84);
	vec3 floor_tint = mix(vec3(1.0), vec3(0.22, 0.42, 0.72), clamp(depth * 0.75, 0.0, 1.0));
	vec3 ocean_body = mix(floor_col * floor_tint, ocean_tint, water_opacity);

	// Element B1: Deep Translucent Slightly-Glowing Standing Fluid Pool (default when u_geothermal_mode < 0.5)
	float depth_factor = smoothstep(0.08, 0.82, edge_depth_pool);
	vec2 view_par = -V.xz / max(V.y + 0.44, 0.44);
	vec2 wp_hi = wp + view_par * (0.18 * depth_factor);
	vec2 wp_mid = wp + view_par * (0.52 * depth_factor);
	vec2 wp_deep = wp + view_par * (0.95 * depth_factor);

	float pool_lod_hi = clamp(noise_lod * 0.25, 0.0, 0.55);
	float pool_lod_mid = clamp(noise_lod * 0.35 + 0.35, 0.35, 1.2);
	float pool_lod_deep = clamp(noise_lod * 0.45 + 0.60, 0.60, 1.6);

	// Non-drifting breathing subsurface depth clouds (oscillating gently in place, zero conveyor scrolling!)
	vec2 sub_osc = vec2(sin(TIME * 0.32), cos(TIME * 0.27)) * 0.014;
	vec2 uv_deep = wp_deep * 0.075 + sub_osc + vec2(0.71, 0.19);
	vec4 pc = textureLod(u_noise_tex, uv_deep, pool_lod_deep);
	vec2 gentle_drift = (pc.ra - 0.5) * 0.08;

	vec2 uv_mid = wp_mid * 0.155 + gentle_drift - sub_osc * 0.8 + vec2(0.37, 0.61);
	vec2 uv_hi = wp_hi * 0.340 - gentle_drift * 0.5 + sub_osc * 0.5;
	vec4 pb = textureLod(u_noise_tex, uv_mid, pool_lod_mid);
	vec4 pa = textureLod(u_noise_tex, uv_hi, pool_lod_hi);

	// Rich deep royal-violet translucent fluid, subtle internal glow in the center, delicate crisp waterline
	float sub_swirl = smoothstep(0.24, 0.82, mix(pc.r, pb.a, 0.50 + 0.18 * sin(TIME * 0.75 + pc.a * 4.0)));
	float soft_pulse = 0.92 + 0.08 * sin(TIME * 0.95 + pc.r * 3.6);
	float center_core = smoothstep(0.22, 0.72, edge_depth_pool) * (0.74 + 0.26 * sub_swirl);
	float wave_crest = smoothstep(0.50, 0.88, pool_wave_h);
	float trough_shade = smoothstep(0.54, 0.14, pool_wave_h);
	// Thin delicate translucent waterline meniscus glint along the C2 B-Spline edge
	float shoreline_glow = smoothstep(0.155, 0.200, edge_depth_pool) * smoothstep(0.265, 0.195, edge_depth_pool);

	// Rich opaque-leaning translucent liquid absorption (same deep violet color, less see-through)
	float pool_opacity = clamp(0.72 + 0.25 * smoothstep(0.10, 0.52, edge_depth_pool), 0.0, 0.97);
	vec3 fluid_body = mix(u_pool_deep_col, u_pool_mid_col, clamp(0.22 + center_core * 0.55 + pool_wave_h * 0.36, 0.0, 1.0));
	fluid_body = mix(fluid_body, u_pool_deep_col * 0.45, trough_shade * mix(0.60, 0.36, center_core));
	fluid_body = mix(fluid_body, u_pool_vein_col, wave_crest * (0.24 + 0.30 * center_core) + center_core * 0.18);
	vec3 purple_pool_body = mix(floor_col * vec3(0.24, 0.11, 0.42), fluid_body, pool_opacity);

	// Element B2: Geothermal Vent / Magma-Heat Fissure (when u_geothermal_mode > 0.5; ZERO purple!)
	float geo_depth_mask = smoothstep(0.05, 0.62, depth);
	// Rising animated heat-shimmer warp inside the fissure core
	vec2 shimmer_off = vec2(
		sin(TIME * 2.6 + wp.y * 1.8 + pc.r * 5.0),
		cos(TIME * 2.2 - wp.x * 1.7 + pb.a * 4.5)
	) * (0.008 * geo_depth_mask);
	vec2 crack_uv0 = wp * 0.135 + (pb.ra - 0.5) * 0.095 + shimmer_off;
	vec2 crack_uv1 = wp * 0.270 - (pa.ra - 0.5) * 0.065 + vec2(0.41, 0.73) - shimmer_off * 0.7;
	float cr0 = textureLod(u_noise_tex, crack_uv0, pool_lod_hi).b;
	float cr1 = textureLod(u_noise_tex, crack_uv1, pool_lod_hi).b;

	float fissure_main = 1.0 - smoothstep(0.015, 0.145, cr0);
	float fissure_sub = (1.0 - smoothstep(0.010, 0.105, cr1)) * smoothstep(0.24, 0.78, pb.r);
	float heat_wave = 0.78 + 0.22 * sin(TIME * 3.1 + wp.x * 2.3 - wp.y * 1.8 + pa.g * 5.0);
	float heat_pulse = 0.82 + 0.18 * sin(TIME * 1.55 + pc.r * 4.5);
	float magma_core = clamp((fissure_main * 1.05 + fissure_sub * 0.52) * (0.30 + 0.70 * geo_depth_mask), 0.0, 1.0);
	float hot_throat = pow(clamp(1.0 - smoothstep(0.005, 0.052, cr0), 0.0, 1.0), 1.55) * geo_depth_mask * heat_wave;

	// Cracked dark volcanic basalt/obsidian crust (matte rock, scorched iron lip near fissures)
	vec3 basalt_dark = vec3(0.020, 0.019, 0.022) * (0.62 + 0.72 * pa.g);
	vec3 basalt_lip = vec3(0.062, 0.028, 0.018) * (0.72 + 0.52 * pb.r);
	vec3 geo_pool_body = mix(basalt_dark, basalt_lip, clamp(fissure_main * 0.75 + fissure_sub * 0.35, 0.0, 1.0));

	vec3 pool_body = mix(purple_pool_body, geo_pool_body, geo_mode);
	vec3 water_body = mix(ocean_body, pool_body, is_pool);

	// Crisp crystalline ocean foam + rushing-channel rapids foam (energy pools & geothermal vents blend cleanly into crater rock)
	float foam_band = smoothstep(0.015, 0.065, effective_water_d) * smoothstep(0.185, 0.075, effective_water_d);
	float rapid_foam = rush_factor * smoothstep(0.30, 0.70, n_flow.g) * 0.50;
	float foam_edge = clamp(foam_band * smoothstep(0.32, 0.72, n_flow.g) + rapid_foam, 0.0, 1.0);
	vec3 ocean_foam = mix(vec3(0.32, 0.56, 0.84), vec3(0.76, 0.88, 0.98), rush_factor);
	vec3 albedo = mix(water_body, ocean_foam, foam_edge * 0.30 * (1.0 - is_pool));

	// Emission: Ocean vs Restrained "Slightly Glowing" Deep Violet Liquid vs Incandescent Geothermal Magma
	float star_glint = pow(max(n_flow.g, 0.0), 9.0) * 0.55;
	vec3 ocean_em = vec3(0.012, 0.052, 0.145) * (0.28 + fres * 0.90)
				  + vec3(0.40, 0.66, 0.96) * star_glint * 0.24;
	vec3 purple_pool_em = (
		u_pool_mid_col * (0.22 + 0.40 * center_core) * (1.0 - trough_shade * 0.48)
		+ u_pool_vein_col * (center_core * (0.44 + 0.26 * wave_crest) * soft_pulse + wave_crest * 0.18)
		+ mix(u_pool_vein_col, u_pool_hot_col, 0.30) * (shoreline_glow * 0.22)
		+ u_pool_hot_col * (pool_spec_sharp * 0.72 + pool_spec_sheen * 0.30 + fres * 0.09)
	) * u_pool_emission_scale;
	vec3 geo_pool_em = (
		vec3(0.75, 0.11, 0.015) * ((fissure_sub * 0.68 + fissure_main * 0.42) * geo_depth_mask)
		+ vec3(1.00, 0.35, 0.035) * (pow(magma_core, 1.45) * 1.65 * heat_pulse)
		+ vec3(1.00, 0.78, 0.22) * (hot_throat * 1.85)
	);
	vec3 pool_em = mix(purple_pool_em, geo_pool_em, geo_mode);
	vec3 emission = mix(ocean_em, pool_em, is_pool);

	// Silky flat-plane ocean shoreline & C2-continuous Cubic B-Spline pool waterline (zero 1u polygon chords!)
	float ocean_feather = smoothstep(0.006, 0.085, effective_water_d);
	float pool_feather = smoothstep(0.155, 0.235, edge_depth_pool);
	float geo_feather = smoothstep(0.016, 0.14, liq.g);
	float edge_feather = mix(ocean_feather, mix(pool_feather, geo_feather, geo_mode), is_pool);
	float ocean_alpha = clamp(max(water_opacity, fres * 0.64), 0.0, 0.92);
	float purple_alpha = clamp(0.82 + 0.16 * smoothstep(0.10, 0.48, edge_depth_pool) + fres * 0.08, 0.0, 0.985);
	float geo_alpha = clamp(0.88 + magma_core * 0.12, 0.0, 1.0);
	float pool_alpha = mix(purple_alpha, geo_alpha, geo_mode);
	float alpha = mix(ocean_alpha, pool_alpha, is_pool) * edge_feather;

	float fog_mask = smoothstep(0.01, 0.90, fog_val) * valid;
	float pool_rough = mix(mix(0.018, 0.052, trough_shade), mix(0.84, 0.65, magma_core), geo_mode);
	ALBEDO = albedo * fog_mask;
	ROUGHNESS = mix(mix(0.035, 0.11, foam_edge), pool_rough, is_pool);
	METALLIC = mix(0.26, mix(0.05, 0.04, geo_mode), is_pool);
	SPECULAR = mix(1.0, mix(0.98, 0.22, geo_mode), is_pool) * fog_mask;
	EMISSION = emission * fog_mask;
	ALPHA = alpha * fog_mask;
}
