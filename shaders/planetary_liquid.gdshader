shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx;

// 128x128 RGBAF: R = height, G = scorch, B = fog [0..1], A = unused
uniform sampler2D u_height_fog_tex : filter_linear, repeat_enable;
// 128x128 RGF: R = finite-volume blue waterDepth, G = deep royal-purple Energy Pool poolDepth
uniform sampler2D u_liquid_tex : filter_linear, repeat_enable;
// Seamless tileable RGBA8 procedural noise
uniform sampler2D u_noise_tex : filter_linear_mipmap, repeat_enable;
// Screen-space refraction texture for distorting the underwater terrain floor
uniform sampler2D u_screen_tex : hint_screen_texture, filter_linear;

uniform vec2 u_patch_origin = vec2(0.0, 0.0);
uniform float u_world_size = 144.0;
uniform float u_fog_enabled = 1.0;

// Biome-aware Energy Pool plasma palette (driven by TerrainLiquidController.set_biome)
uniform vec3 u_pool_deep_col = vec3(0.008, 0.003, 0.034);
uniform vec3 u_pool_mid_col = vec3(0.068, 0.014, 0.215);
uniform vec3 u_pool_vein_col = vec3(0.520, 0.110, 1.000);
uniform vec3 u_pool_hot_col = vec3(0.320, 0.720, 1.000);
uniform float u_pool_emission_scale = 1.0;
// 0.0 = default purple nebula Energy Pool, 1.0 = Geothermal Vent / Magma-Heat Fissure
uniform float u_geothermal_mode = 0.0;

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
		// Finite-volume liquid elevation = terrain_h + depth + gentle dynamic wave swell (flat solid crust for geothermal vents)
		float v_is_pool = smoothstep(0.02, 0.14, liq.g - liq.r * 0.5);
		float geo_flat = 1.0 - step(0.5, u_geothermal_mode) * v_is_pool;
		float wave_amp = smoothstep(0.05, 0.90, depth) * 0.045 * geo_flat;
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
	float geo_mode = step(0.5, u_geothermal_mode);
	// Energy pools use calm, broad liquid undulation; geothermal vents use crisp cracked volcanic crust grain
	vec2 ocean_pert = (deriv_rip - swell_grad) * n_gain;
	vec2 pool_pert = (deriv_rip * 0.22 - swell_grad * 0.40) * n_gain;
	vec2 geo_crust_pert = (vec2(n0.r - 0.5, n1.g - 0.5) * 0.42 + deriv_rip * 0.14) * dist_atten;
	vec2 pert_xz = mix(ocean_pert, mix(pool_pert, geo_crust_pert, geo_mode), is_pool);

	vec3 ts_n = normalize(vec3(pert_xz.x, pert_xz.y, 1.0));
	NORMAL_MAP = ts_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// World-space view Fresnel for glossy ocean reflections & soft energy well depth falloff
	vec3 world_n = normalize(vec3(pert_xz.x, 1.0, pert_xz.y));
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float ndv = max(dot(world_n, V), 0.001);
	float fres = 0.04 + 0.96 * pow(1.0 - ndv, 3.6);

	// Subtle, clean screen-space floor refraction (never pulls dry shoreline rock!)
	float refract_mask = smoothstep(0.08, 0.45, depth) * (1.0 - is_pool * mix(0.72, 1.0, geo_mode));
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

	// Element B1: Crisp 4K Volumetric Purple Energy Pool (default when u_geothermal_mode < 0.5)
	float depth_factor = smoothstep(0.04, 1.05, depth);
	vec2 view_par = -V.xz / max(V.y + 0.44, 0.44);
	vec2 wp_hi = wp + view_par * (0.20 * depth_factor);
	vec2 wp_mid = wp + view_par * (0.62 * depth_factor);
	vec2 wp_deep = wp + view_par * (1.22 * depth_factor);

	// Sharp 4K mip sampling (0.0-0.65) across 3 parallax depths (.r/.a swirling clouds, .g fine 4K grain)
	float pool_lod_hi = clamp(noise_lod * 0.20, 0.0, 0.45);
	float pool_lod_mid = clamp(noise_lod * 0.28, 0.0, 0.55);
	float pool_lod_deep = clamp(noise_lod * 0.35, 0.0, 0.65);

	vec2 uv_deep = wp_deep * 0.085 + vec2(TIME * 0.011, -TIME * 0.008) + vec2(0.71, 0.19);
	vec4 pc = textureLod(u_noise_tex, uv_deep, pool_lod_deep);
	vec2 gentle_drift = (pc.ra - 0.5) * 0.10;

	vec2 uv_mid = wp_mid * 0.185 + gentle_drift + vec2(-TIME * 0.013, TIME * 0.015) + vec2(0.37, 0.61);
	vec2 uv_hi = wp_hi * 0.400 - gentle_drift * 0.65 + vec2(TIME * 0.016, TIME * 0.010);
	vec4 pb = textureLod(u_noise_tex, uv_mid, pool_lod_mid);
	vec4 pa = textureLod(u_noise_tex, uv_hi, pool_lod_hi);

	// High-contrast organic subsurface plasma clouds broken up by 4K fine turbulence
	float breath_a = 0.5 + 0.5 * sin(TIME * 0.95 + pc.r * 5.2);
	float breath_b = 0.5 + 0.5 * sin(TIME * 0.72 - pb.a * 4.6 + 1.9);
	float cloud_deep = smoothstep(0.24, 0.80, mix(pc.r, pc.a, breath_a));
	float cloud_mid = smoothstep(0.28, 0.84, mix(pb.r, pb.a, breath_b));
	float cloud_fine = smoothstep(0.22, 0.86, pa.g);

	float plasma_cloud = smoothstep(0.14, 0.82, cloud_deep * (0.42 + 0.78 * cloud_mid));
	float plasma_wisp = pow(clamp(cloud_mid * (0.45 + 0.75 * cloud_fine), 0.0, 1.0), 1.65) * smoothstep(0.06, 0.45, depth);
	float deep_core = smoothstep(0.22, 1.15, depth) * smoothstep(0.22, 0.85, cloud_deep * 0.65 + cloud_mid * 0.35) * (0.86 + 0.14 * sin(TIME * 1.45 + pc.a * 4.0));

	float pool_opacity = clamp(0.42 + 0.52 * (1.0 - exp(-depth * 1.60)), 0.0, 0.94);
	vec3 pool_deep_core = mix(u_pool_deep_col, u_pool_mid_col * 0.80, plasma_cloud * 0.62 + deep_core * 0.28);
	vec3 purple_pool_body = mix(floor_col * vec3(0.14, 0.07, 0.28), pool_deep_core, pool_opacity);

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

	// Crisp crystalline ocean foam (energy pools & geothermal vents blend cleanly into crater rock)
	float foam_band = smoothstep(0.030, 0.085, depth) * smoothstep(0.200, 0.095, depth);
	float foam_edge = foam_band * smoothstep(0.32, 0.72, n_flow.g);
	vec3 ocean_foam = vec3(0.32, 0.56, 0.84);
	vec3 albedo = mix(water_body, ocean_foam, foam_edge * 0.28 * (1.0 - is_pool));

	// Emission: Ocean vs Purple Energy Pool vs Incandescent Geothermal Magma Fissures (bloom >1.30 ONLY in hot veins)
	float star_glint = pow(max(n_flow.g, 0.0), 9.0) * 0.55;
	vec3 ocean_em = vec3(0.012, 0.052, 0.145) * (0.28 + fres * 0.90)
				  + vec3(0.40, 0.66, 0.96) * star_glint * 0.24;
	vec3 purple_pool_em = (
		u_pool_mid_col * (0.10 + plasma_cloud * 0.58)
		+ mix(u_pool_mid_col, u_pool_vein_col, 0.72) * (plasma_wisp * 0.92 + deep_core * 0.85)
		+ mix(u_pool_vein_col, u_pool_hot_col, 0.42) * (pow(deep_core * (0.55 + 0.65 * cloud_fine), 1.8) * 1.25)
		+ u_pool_mid_col * (fres * 0.14)
	) * u_pool_emission_scale;
	vec3 geo_pool_em = (
		vec3(0.75, 0.11, 0.015) * ((fissure_sub * 0.68 + fissure_main * 0.42) * geo_depth_mask)
		+ vec3(1.00, 0.35, 0.035) * (pow(magma_core, 1.45) * 1.65 * heat_pulse)
		+ vec3(1.00, 0.78, 0.22) * (hot_throat * 1.85)
	);
	vec3 pool_em = mix(purple_pool_em, geo_pool_em, geo_mode);
	vec3 emission = mix(ocean_em, pool_em, is_pool);

	// Smooth natural shoreline feather fading cleanly into crater rock
	float edge_feather = smoothstep(0.016, mix(0.14, mix(0.20, 0.14, geo_mode), is_pool), depth);
	float ocean_alpha = clamp(max(water_opacity, fres * 0.64), 0.0, 0.92);
	float purple_alpha = clamp(pool_opacity + deep_core * 0.06 + fres * 0.10, 0.0, 0.95);
	float geo_alpha = clamp(0.88 + magma_core * 0.12, 0.0, 1.0);
	float pool_alpha = mix(purple_alpha, geo_alpha, geo_mode);
	float alpha = mix(ocean_alpha, pool_alpha, is_pool) * edge_feather;

	float fog_mask = smoothstep(0.01, 0.90, fog_val) * valid;
	float pool_rough = mix(mix(0.16, 0.22, cloud_fine), mix(0.84, 0.65, magma_core), geo_mode);
	ALBEDO = albedo * fog_mask;
	ROUGHNESS = mix(mix(0.035, 0.11, foam_edge), pool_rough, is_pool);
	METALLIC = mix(0.26, mix(0.05, 0.04, geo_mode), is_pool);
	SPECULAR = mix(1.0, mix(0.26, 0.22, geo_mode), is_pool) * fog_mask;
	EMISSION = emission * fog_mask;
	ALPHA = alpha * fog_mask;
}
