shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

// 128x128 RGBAF: R = height, G = scorch, B = fog [0..1], A = unused
uniform sampler2D u_height_fog_tex : filter_linear, repeat_enable;
// 128x128 RGF: R = finite-volume blue waterDepth, G = deep royal-purple Energy Pool poolDepth
uniform sampler2D u_liquid_tex : filter_linear, repeat_enable;
// Seamless tileable RGBA8 procedural noise
uniform sampler2D u_noise_tex : filter_linear_mipmap, repeat_enable;
// Screen-space refraction texture for distorting the underwater terrain floor
uniform sampler2D u_screen_tex : hint_screen_texture, filter_linear_mipmap;

uniform vec2 u_patch_origin = vec2(0.0, 0.0);
uniform float u_world_size = 144.0;
uniform float u_fog_enabled = 1.0;

varying vec3 v_world_pos;
varying vec2 v_toroidal_xz;
varying vec2 v_uv;
varying vec2 v_grad;

void vertex() {
	vec2 xz = u_patch_origin + VERTEX.xz;
	float ws = max(u_world_size, 1.0);
	vec2 uv = xz / ws;

	float terrain_h = textureLod(u_height_fog_tex, uv, 0.0).r;
	vec2 liq = textureLod(u_liquid_tex, uv, 0.0).rg;
	float depth = max(liq.r, liq.g);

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

	float wy;
	if (depth > 0.008) {
		// Finite-volume liquid elevation = terrain_h + depth + gentle dynamic wave swell
		float wave_amp = smoothstep(0.05, 0.90, depth) * 0.045;
		float w1 = sin(xz.x * 1.05 + xz.y * 0.65 + TIME * 1.45);
		float w2 = cos(xz.x * 0.62 - xz.y * 1.18 - TIME * 1.10);
		wy = terrain_h + depth + (w1 * 0.58 + w2 * 0.42) * wave_amp;
	} else {
		// Unrolled 4-tap N/S/E/W neighbor snap: dry shore vertices snap flat to neighbor liquid
		// surface so water never climbs banks; dry upland vertices sink below terrain.
		float w_sum = 0.0;
		float s_sum = 0.0;

		vec2 liq_l = textureLod(u_liquid_tex, uv_l, 0.0).rg;
		float nd_l = max(liq_l.r, liq_l.g);
		if (nd_l > 0.008) { s_sum += (hL + nd_l) * nd_l; w_sum += nd_l; }

		vec2 liq_r = textureLod(u_liquid_tex, uv_r, 0.0).rg;
		float nd_r = max(liq_r.r, liq_r.g);
		if (nd_r > 0.008) { s_sum += (hR + nd_r) * nd_r; w_sum += nd_r; }

		vec2 liq_d = textureLod(u_liquid_tex, uv_d, 0.0).rg;
		float nd_d = max(liq_d.r, liq_d.g);
		if (nd_d > 0.008) { s_sum += (hD + nd_d) * nd_d; w_sum += nd_d; }

		vec2 liq_u = textureLod(u_liquid_tex, uv_u, 0.0).rg;
		float nd_u = max(liq_u.r, liq_u.g);
		if (nd_u > 0.008) { s_sum += (hU + nd_u) * nd_u; w_sum += nd_u; }

		// Also check diagonals so lake corners don't plunge below the terrain
		vec2 uv_ul = uv + vec2(-eps, eps);
		float nd_ul = max(textureLod(u_liquid_tex, uv_ul, 0.0).r, textureLod(u_liquid_tex, uv_ul, 0.0).g);
		if (nd_ul > 0.008) { s_sum += (textureLod(u_height_fog_tex, uv_ul, 0.0).r + nd_ul) * nd_ul * 0.7; w_sum += nd_ul * 0.7; }

		vec2 uv_ur = uv + vec2(eps, eps);
		float nd_ur = max(textureLod(u_liquid_tex, uv_ur, 0.0).r, textureLod(u_liquid_tex, uv_ur, 0.0).g);
		if (nd_ur > 0.008) { s_sum += (textureLod(u_height_fog_tex, uv_ur, 0.0).r + nd_ur) * nd_ur * 0.7; w_sum += nd_ur * 0.7; }

		vec2 uv_dl = uv + vec2(-eps, -eps);
		float nd_dl = max(textureLod(u_liquid_tex, uv_dl, 0.0).r, textureLod(u_liquid_tex, uv_dl, 0.0).g);
		if (nd_dl > 0.008) { s_sum += (textureLod(u_height_fog_tex, uv_dl, 0.0).r + nd_dl) * nd_dl * 0.7; w_sum += nd_dl * 0.7; }

		vec2 uv_dr = uv + vec2(eps, -eps);
		float nd_dr = max(textureLod(u_liquid_tex, uv_dr, 0.0).r, textureLod(u_liquid_tex, uv_dr, 0.0).g);
		if (nd_dr > 0.008) { s_sum += (textureLod(u_height_fog_tex, uv_dr, 0.0).r + nd_dr) * nd_dr * 0.7; w_sum += nd_dr * 0.7; }

		wy = (w_sum > 0.0) ? (s_sum / w_sum) : (terrain_h - 0.12);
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

	vec2 liq = textureLod(u_liquid_tex, v_uv, 0.0).rg;
	float tex_depth = max(liq.r, liq.g);
	float terrain_h = h_data.r;
	float geo_depth = v_world_pos.y - terrain_h;
	float valid = step(0.008, fog_val) * smoothstep(0.015, 0.065, tex_depth) * smoothstep(-0.02, 0.04, geo_depth);

	float depth = max(tex_depth, 0.0);
	float is_pool = smoothstep(0.02, 0.14, liq.g - liq.r * 0.5);

	// Smooth, moire-free dual-layer world-space dynamic water ripples
	float flow_speed = mix(0.45, 1.15, smoothstep(0.12, 2.0, depth));
	vec2 dir_a = vec2(0.842, 0.539);
	vec2 dir_b = vec2(-0.485, 0.874);

	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float noise_lod = clamp((cam_dist - 18.0) * 0.035, 0.0, 2.5);

	vec2 wp = v_toroidal_xz;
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
	vec2 pert_xz = (deriv_rip - swell_grad) * n_gain;

	vec3 ts_n = normalize(vec3(pert_xz.x, pert_xz.y, 1.0));
	NORMAL_MAP = ts_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// World-space view Fresnel for glossy reflections & shoreline meniscus
	vec3 world_n = normalize(vec3(pert_xz.x, 1.0, pert_xz.y));
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float ndv = max(dot(world_n, V), 0.001);
	float fres = 0.04 + 0.96 * pow(1.0 - ndv, 3.6);

	// Subtle, clean screen-space floor refraction (never pulls dry shoreline rock!)
	float refract_mask = smoothstep(0.08, 0.45, depth) * (1.0 - is_pool * 0.70);
	vec2 refract_uv = clamp(SCREEN_UV + pert_xz * (0.006 + 0.005 * smoothstep(0.10, 1.4, depth)) * refract_mask, vec2(0.002), vec2(0.998));
	vec3 floor_col = textureLod(u_screen_tex, refract_uv, 0.0).rgb;

	// Element A: Medium-Deep Sapphire Liquid Water (~25% darker)
	vec3 absorb = exp(-depth * vec3(1.15, 0.55, 0.24));
	vec3 shallow_blue = vec3(0.058, 0.250, 0.520);
	vec3 deep_blue = vec3(0.014, 0.082, 0.225);
	vec3 ocean_tint = mix(deep_blue, shallow_blue, clamp(absorb.g * 0.94, 0.0, 1.0));
	float water_opacity = clamp(0.16 + 0.64 * (1.0 - exp(-depth * 1.05)), 0.0, 0.84);
	vec3 floor_tint = mix(vec3(1.0), vec3(0.22, 0.42, 0.72), clamp(depth * 0.75, 0.0, 1.0));
	vec3 ocean_body = mix(floor_col * floor_tint, ocean_tint, water_opacity);

	// Element B: Deep Royal-Purple & Twilight-Amethyst Energy Pool
	float pool_shallow_t = clamp(exp(-depth * 1.15), 0.0, 1.0);
	vec3 pool_shallow_amethyst = vec3(0.320, 0.072, 0.580);
	vec3 pool_deep_violet = vec3(0.130, 0.030, 0.340);
	vec3 pool_deep_plum = vec3(0.220, 0.052, 0.460);
	float broad_amethyst = smoothstep(0.20, 0.85, n_flow.r) * 0.55;
	vec3 pool_deep_core = mix(pool_deep_violet, pool_deep_plum, broad_amethyst);
	vec3 pool_body = mix(pool_deep_core, pool_shallow_amethyst, pool_shallow_t * 0.82);

	vec3 water_body = mix(ocean_body, pool_body, is_pool);

	// Subtle shoreline meniscus
	float foam_band = smoothstep(0.040, 0.100, depth) * smoothstep(0.220, 0.110, depth);
	float foam_edge = foam_band * smoothstep(0.34, 0.74, n_flow.g);
	vec3 ocean_foam = vec3(0.28, 0.48, 0.72);
	vec3 pool_foam = mix(vec3(0.38, 0.14, 0.68), vec3(0.56, 0.22, 0.86), broad_amethyst);
	vec3 albedo = mix(water_body, mix(ocean_foam, pool_foam, is_pool), foam_edge * mix(0.26, 0.42, is_pool));

	// Clean Fresnel reflection lift without blotchy caustics
	float star_glint = pow(max(n_flow.g, 0.0), 8.0) * 0.42;
	vec3 ocean_em = vec3(0.020, 0.068, 0.160) * (0.35 + fres * 0.75)
				  + vec3(0.35, 0.58, 0.88) * star_glint * 0.18;
	vec3 pool_em = mix(vec3(0.14, 0.03, 0.32), vec3(0.30, 0.07, 0.56), broad_amethyst) * (0.48 + 0.40 * fres)
				 + pool_foam * foam_edge * 0.45
				 + vec3(0.70, 0.48, 0.96) * star_glint * 0.20;
	vec3 emission = mix(ocean_em, pool_em, is_pool);

	// Smooth shoreline edge eliminating dark rim & blocky steps
	float edge_feather = smoothstep(0.020, 0.22, depth);
	float ocean_alpha = clamp(max(water_opacity, fres * 0.58), 0.0, 0.92);
	float pool_alpha = clamp(max(clamp(0.35 + 0.60 * (1.0 - exp(-depth * 1.35)), 0.0, 0.92), fres * 0.64) + foam_edge * 0.14, 0.0, 0.94);
	float alpha = mix(ocean_alpha, pool_alpha, is_pool) * edge_feather;

	float fog_mask = smoothstep(0.01, 0.90, fog_val) * valid;
	ALBEDO = albedo * fog_mask;
	ROUGHNESS = mix(0.06, 0.14, foam_edge);
	METALLIC = mix(0.18, 0.12, is_pool);
	SPECULAR = 0.95 * fog_mask;
	EMISSION = emission * fog_mask;
	ALPHA = alpha * fog_mask;
}
