shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 128x128 RGBAF: R = height, G = crater scorch [0..1], B = fog visibility [0..1], A = unused
uniform sampler2D u_height_fog_tex : filter_linear, repeat_enable;
// 128x128 RGF: R = finite-volume blue waterDepth, G = deep royal-purple Energy Pool poolDepth
uniform sampler2D u_liquid_tex : filter_linear, repeat_enable;
// Seamless tileable RGBA8 procedural noise: R = macro fBM, G = fine grit, B = Voronoi F2-F1 ridges, A = phase-shifted fBM
uniform sampler2D u_noise_tex : filter_linear_mipmap, repeat_enable;

uniform vec2 u_patch_origin = vec2(0.0, 0.0);
uniform float u_world_size = 144.0;
// 0 = LUNA, 1 = MARS, 2 = EUROPA, 3 = TITAN, 4 = TRITON, 5 = MIRANDA
uniform int u_biome_id = 0;

// Linear-space planetary palette (calibrated for Godot 4 Forward+ PBR + ACES Filmic)
uniform vec3 u_ground_low = vec3(0.052, 0.055, 0.060);
uniform vec3 u_ground_high = vec3(0.145, 0.146, 0.150);
uniform vec3 u_crater_tint = vec3(0.020, 0.022, 0.026);
uniform vec3 u_vent_color = vec3(0.38, 0.16, 0.62);
uniform float u_fog_enabled = 1.0;

varying vec3 v_world_pos;
varying vec2 v_toroidal_xz;
varying vec3 v_geo_normal;
varying float v_scorch;
varying float v_fog;
varying float v_cavity;

void vertex() {
	vec2 xz = u_patch_origin + VERTEX.xz;
	float ws = max(u_world_size, 1.0);
	vec2 uv = xz / ws;

	vec4 data = textureLod(u_height_fog_tex, uv, 0.0);
	float eps = 1.0 / 128.0;
	float hL = textureLod(u_height_fog_tex, uv - vec2(eps, 0.0), 0.0).r;
	float hR = textureLod(u_height_fog_tex, uv + vec2(eps, 0.0), 0.0).r;
	float hD = textureLod(u_height_fog_tex, uv - vec2(0.0, eps), 0.0).r;
	float hU = textureLod(u_height_fog_tex, uv + vec2(0.0, eps), 0.0).r;
	float step_world = ws * eps;

	VERTEX.y = data.r;
	vec3 geo_n = normalize(vec3(hL - hR, 2.0 * step_world, hD - hU));
	NORMAL = geo_n;

	// Orthonormal tangent frame aligned with world +X and +Z for NORMAL_MAP perturbation
	vec3 binorm = normalize(vec3(0.0, hU - hD, 2.0 * step_world));
	vec3 tang = normalize(cross(geo_n, binorm));
	TANGENT = tang;
	BINORMAL = normalize(cross(tang, geo_n));

	v_world_pos = vec3(xz.x, data.r, xz.y);
	v_toroidal_xz = xz;
	v_geo_normal = geo_n;
	v_scorch = data.g;
	v_fog = data.b;
	v_cavity = clamp((hL + hR + hD + hU) * 0.25 - data.r, -0.45, 0.85);
}

void fragment() {
	float fog_val = (u_fog_enabled > 0.5) ? clamp(v_fog, 0.0, 1.0) : 1.0;

	// Fog-of-War early-out: unexplored regions are pure #000000 space black with zero IBL/SDFGI bounce
	if (fog_val < 0.008) {
		ALBEDO = vec3(0.0);
		ROUGHNESS = 1.0;
		METALLIC = 0.0;
		SPECULAR = 0.0;
		EMISSION = vec3(0.0);
		AO = 0.0;
		AO_LIGHT_AFFECT = 1.0;
	} else {
		float ws = max(u_world_size, 1.0);
		vec2 uv01 = fract(v_toroidal_xz / ws);
		vec2 wrapped_xz = uv01 * ws;
		vec3 geo_n = normalize(v_geo_normal);
		float slope = clamp(1.0 - geo_n.y, 0.0, 1.0);
		float cliff_mask = smoothstep(0.24, 0.52, slope);

		// 3-scale seamless mipmapped procedural noise lookups (4K photogrammetry micro-grit without grid tiling)
		vec4 n_macro = texture(u_noise_tex, uv01 * 1.0);
		vec2 w_uv = uv01 + (vec2(n_macro.r, n_macro.a) - 0.5) * 0.045;
		vec4 n_med = texture(u_noise_tex, w_uv * 4.0);
		vec2 fine_uv = w_uv * 16.0;
		vec4 n_fine = texture(u_noise_tex, fine_uv);
		vec2 rot_uv = vec2(w_uv.x * 0.80 - w_uv.y * 0.60, w_uv.x * 0.60 + w_uv.y * 0.80);
		vec2 ultra_uv = rot_uv * 44.0 + vec2(n_med.g, n_fine.r) * 0.03;
		vec4 n_ultra = texture(u_noise_tex, ultra_uv);

		float macro_mare = n_macro.r;
		float warp_b = n_macro.a;
		float med_grain = n_med.r;
		float fine_grit = n_fine.g;
		float ultra_grit = n_ultra.g;
		float micro_pit = (1.0 - smoothstep(0.03, 0.14, n_ultra.b)) * cliff_mask;

		// Angular basalt fracture cracks strictly on steep cliff walls
		float rock_crack = (1.0 - smoothstep(0.04, 0.18, n_med.b)) * cliff_mask;

		// Geological strata bands exposed along crater walls & steep slopes
		float strata_arg = v_world_pos.y * 5.4 + macro_mare * 3.4 + med_grain * 1.1;
		float strata_broad = 0.5 + 0.5 * sin(strata_arg);
		float strata_thin = 0.5 + 0.5 * sin(strata_arg * 2.85 + warp_b * 2.5);
		float strata_band = mix(strata_broad, strata_thin, 0.38);

		// Dual-octave 4K finite-difference regolith + cliff fracture micro-normal perturbation
		float du = 1.0 / 512.0;
		float h_base = n_fine.g * 0.58 + n_ultra.g * 0.42 - micro_pit * 0.16;
		float h_x = texture(u_noise_tex, fine_uv + vec2(du, 0.0)).g * 0.58 + texture(u_noise_tex, ultra_uv + vec2(du, 0.0)).g * 0.42;
		float h_z = texture(u_noise_tex, fine_uv + vec2(0.0, du)).g * 0.58 + texture(u_noise_tex, ultra_uv + vec2(0.0, du)).g * 0.42;
		float norm_strength = mix(0.32, 0.68, cliff_mask);
		vec2 micro_pert = vec2(h_x - h_base, h_z - h_base) * (norm_strength * 4.8);

		// Calibrate linear PBR albedo for 1.4x direct Sun + 0.24x orbital Rim + SSIL/SDFGI
		vec3 g_low = u_ground_low * 0.58;
		vec3 g_high = u_ground_high * 0.58;
		vec3 c_tint = u_crater_tint * 0.52;

		float elev = smoothstep(-2.4, 6.4, v_world_pos.y + (macro_mare - 0.5) * 0.90);
		vec3 highland_dust = g_high * vec3(1.03, 1.02, 1.01);
		vec3 albedo = mix(g_low, highland_dust, elev);
		float roughness = 0.88;
		float metallic = 0.04;
		float spec_val = 0.35;
		float ejecta_boost = 0.34;

		if (u_biome_id == 0) {
			// 0 = LUNA: Powdery matte regolith micro-pitting, dark titanium-basalt mares & bright crater ejecta
			vec3 titanium_mare = g_low * vec3(0.88, 0.90, 0.96);
			vec3 silver_high = g_high * vec3(1.04, 1.03, 1.02);
			albedo = mix(titanium_mare, silver_high, elev);
			albedo = mix(albedo, mix(silver_high, titanium_mare, 0.45), smoothstep(0.45, 0.82, warp_b) * 0.30 * (1.0 - slope));
			vec3 basalt_cliff = g_low * vec3(0.56, 0.58, 0.63) * (0.78 + 0.30 * strata_band) * (1.0 - rock_crack * 0.36);
			albedo = mix(albedo, basalt_cliff, cliff_mask * 0.80);
			albedo *= (0.74 + 0.24 * macro_mare + 0.14 * med_grain + 0.18 * fine_grit);
			roughness = mix(0.92, 0.78, cliff_mask);
			metallic = 0.03;
			spec_val = 0.28;
			ejecta_boost = 0.48;
		} else if (u_biome_id == 1) {
			// 1 = MARS: Pronounced sedimentary canyon strata, windblown sand-dune ripples & iron-oxide patina
			float dune_phase = dot(wrapped_xz, vec2(0.82, 0.57)) * 3.8 + macro_mare * 4.6 + med_grain * 0.8;
			float dune_wave = sin(dune_phase);
			float dune_slope = cos(dune_phase) * (1.0 - cliff_mask) * 0.18;
			micro_pert += vec2(0.82 * dune_slope, 0.57 * dune_slope);
			vec3 dust_patina = g_high * vec3(1.08, 0.98, 0.88);
			vec3 iron_low = g_low * vec3(0.92, 0.84, 0.80);
			albedo = mix(iron_low, dust_patina, clamp(elev * 0.82 + (0.5 + 0.5 * dune_wave) * 0.26, 0.0, 1.0));
			float canyon_mask = smoothstep(0.12, 0.44, slope);
			vec3 sed_layer_a = g_high * vec3(1.06, 0.86, 0.68);
			vec3 sed_layer_b = g_low * vec3(0.54, 0.42, 0.38);
			vec3 strata_rock = mix(sed_layer_b, sed_layer_a, strata_band) * (1.0 - rock_crack * 0.38);
			albedo = mix(albedo, strata_rock, canyon_mask * 0.86);
			albedo *= (0.76 + 0.20 * macro_mare + 0.14 * med_grain + 0.14 * fine_grit);
			roughness = mix(0.88, 0.74, canyon_mask);
			metallic = 0.05;
			spec_val = 0.32;
		} else if (u_biome_id == 2) {
			// 2 = EUROPA: Glossy crystalline water-ice sheet sliced by sweeping tectonic mineral lineae
			vec3 ice_sheet = mix(g_low * vec3(0.92, 0.98, 1.08), g_high * vec3(1.04, 1.07, 1.11), elev);
			ice_sheet *= (0.84 + 0.14 * macro_mare + 0.10 * med_grain + 0.10 * fine_grit);
			float macro_linea = 1.0 - smoothstep(0.015, 0.085, n_macro.b);
			float secondary_linea = (1.0 - smoothstep(0.015, 0.075, n_med.b)) * smoothstep(0.42, 0.78, warp_b);
			float linea_mask = clamp(max(macro_linea * 0.90, secondary_linea * 0.55), 0.0, 1.0);
			vec3 mineral_rust = vec3(0.16, 0.072, 0.054) * (0.78 + 0.35 * med_grain);
			albedo = mix(ice_sheet, mineral_rust, linea_mask * 0.78);
			albedo = mix(albedo, g_low * vec3(0.68, 0.78, 0.90) * (0.82 + 0.28 * strata_band), cliff_mask * 0.58);
			micro_pert *= 0.65;
			roughness = mix(0.24, 0.76, linea_mask);
			metallic = 0.06 * (1.0 - linea_mask);
			spec_val = mix(0.76, 0.32, linea_mask);
		} else if (u_biome_id == 3) {
			// 3 = TITAN: Sweeping longitudinal dark amber-bronze hydrocarbon dunes & satin cryo-basins
			float dune_arg = dot(v_toroidal_xz, vec2(0.92, -0.39)) * 0.95 + macro_mare * 4.2 + med_grain * 0.9;
			float dune_crest = 0.5 + 0.5 * sin(dune_arg);
			float dune_grad = cos(dune_arg) * (1.0 - cliff_mask) * 0.15;
			micro_pert = micro_pert * 0.72 + vec2(0.92 * dune_grad, -0.39 * dune_grad);
			vec3 tar_trough = g_low * vec3(0.76, 0.70, 0.66);
			vec3 bronze_crest = g_high * vec3(1.08, 1.01, 0.90);
			albedo = mix(tar_trough, bronze_crest, clamp(elev * 0.58 + dune_crest * 0.52, 0.0, 1.0));
			albedo = mix(albedo, g_low * vec3(0.58, 0.52, 0.48) * (0.78 + 0.28 * strata_band), cliff_mask * 0.72);
			albedo *= (0.78 + 0.18 * macro_mare + 0.12 * med_grain + 0.10 * fine_grit);
			float basin_damp = smoothstep(0.55, -1.10, v_world_pos.y) * (1.0 - cliff_mask);
			roughness = mix(0.76, 0.36, basin_damp);
			metallic = mix(0.05, 0.12, basin_damp);
			spec_val = mix(0.38, 0.65, basin_damp);
		} else if (u_biome_id == 4) {
			// 4 = TRITON: Cellular dimpled cantaloupe-ridge cryo-terrain & dark nitrogen-geyser wind streaks
			float cant_ridge = 1.0 - smoothstep(0.06, 0.42, n_med.b);
			float cant_dimple = smoothstep(0.18, 0.72, n_med.b);
			float cb_x = textureLod(u_noise_tex, w_uv * 4.0 + vec2(du, 0.0), 0.5).b;
			float cb_z = textureLod(u_noise_tex, w_uv * 4.0 + vec2(0.0, du), 0.5).b;
			vec2 cant_grad = clamp(vec2(cb_x - n_med.b, cb_z - n_med.b) * 3.2, vec2(-0.35), vec2(0.35));
			micro_pert = micro_pert * 0.85 + cant_grad;
			vec3 cryo_low = g_low * vec3(0.86, 0.90, 1.04);
			vec3 frost_hi = g_high * vec3(1.04, 1.06, 1.10);
			albedo = mix(cryo_low, frost_hi, clamp(elev * 0.70 + cant_dimple * 0.36, 0.0, 1.0));
			albedo = mix(albedo, g_low * vec3(0.64, 0.70, 0.86), cant_ridge * 0.44);
			float streak_noise = smoothstep(0.58, 0.86, warp_b) * smoothstep(0.42, 0.80, n_med.a) * (1.0 - cliff_mask);
			albedo = mix(albedo, c_tint * 1.25, streak_noise * 0.52);
			albedo = mix(albedo, g_low * vec3(0.56, 0.62, 0.78) * (0.80 + 0.26 * strata_band), cliff_mask * 0.70);
			albedo *= (0.78 + 0.16 * macro_mare + 0.14 * med_grain + 0.12 * fine_grit);
			roughness = mix(0.42, 0.82, streak_noise);
			metallic = 0.05;
			spec_val = mix(0.60, 0.30, streak_noise);
		} else if (u_biome_id == 5) {
			// 5 = MIRANDA: Bold chevron & concentric grooved tectonic fault-scarps + stark graphite/silver-ice cliff bands
			float chev_coord = abs(dot(wrapped_xz, vec2(0.707, 0.707))) + abs(dot(wrapped_xz, vec2(-0.707, 0.707))) * 0.65;
			float groove_arg = chev_coord * 2.3 + macro_mare * 3.6 + med_grain * 0.8;
			float groove = 0.5 + 0.5 * sin(groove_arg);
			float fault_line = 1.0 - smoothstep(0.02, 0.11, n_macro.b);
			vec3 graphite = g_low * vec3(0.68, 0.72, 0.80);
			vec3 silver_ice = g_high * vec3(1.06, 1.10, 1.14);
			albedo = mix(graphite, silver_ice, clamp(elev * 0.56 + groove * 0.46, 0.0, 1.0));
			albedo *= (1.0 - fault_line * 0.45);
			vec3 scarp_face = mix(graphite * 0.65, silver_ice * 0.92, strata_band) * (1.0 - rock_crack * 0.45);
			albedo = mix(albedo, scarp_face, cliff_mask * 0.86);
			albedo *= (0.76 + 0.20 * macro_mare + 0.14 * med_grain + 0.14 * fine_grit);
			roughness = mix(0.62, 0.32, groove * (1.0 - fault_line));
			metallic = 0.08 * (1.0 - fault_line);
			spec_val = mix(0.45, 0.68, groove * (1.0 - fault_line));
		} else if (u_biome_id == 6 || u_biome_id == 9) {
			// 6 = IO (sulfur volcanic) & 9 = VENUS (copper massif): vibrant sulfur/copper strata & dark basalt cliffs
			vec3 low_basalt = g_low * vec3(0.74, 0.64, 0.56);
			vec3 hi_sulfur = g_high * vec3(1.10, 1.04, 0.82);
			albedo = mix(low_basalt, hi_sulfur, clamp(elev * 0.85 + med_grain * 0.25, 0.0, 1.0));
			vec3 obsidian_cliff = g_low * vec3(0.48, 0.42, 0.38) * (0.76 + 0.36 * strata_band) * (1.0 - rock_crack * 0.42);
			albedo = mix(albedo, obsidian_cliff, cliff_mask * 0.84);
			albedo *= (0.76 + 0.22 * macro_mare + 0.14 * med_grain + 0.14 * fine_grit);
			roughness = mix(0.74, 0.48, cliff_mask);
			metallic = 0.08;
			spec_val = mix(0.40, 0.58, cliff_mask);
		} else if (u_biome_id == 7 || u_biome_id == 12) {
			// 7 = ENCELADUS (tiger-stripe sapphire glacier) & 12 = PLUTO (tholin peaks + bright nitrogen glacier flats)
			vec3 dark_rock = g_low * vec3(0.84, 0.86, 0.96);
			vec3 bright_glacier = g_high * vec3(1.06, 1.08, 1.12);
			albedo = mix(dark_rock, bright_glacier, smoothstep(0.18, 0.85, elev + (macro_mare - 0.5) * 0.22));
			float fissure = 1.0 - smoothstep(0.02, 0.12, n_macro.b);
			albedo = mix(albedo, c_tint * 1.35, fissure * 0.72);
			albedo = mix(albedo, g_low * vec3(0.72, 0.78, 0.92) * (0.80 + 0.32 * strata_band), cliff_mask * 0.76);
			albedo *= (0.80 + 0.16 * macro_mare + 0.12 * med_grain + 0.10 * fine_grit);
			roughness = mix(0.30, 0.72, cliff_mask);
			metallic = 0.05;
			spec_val = mix(0.68, 0.34, cliff_mask);
		} else {
			// 8 = MERCURY, 10 = CALLISTO, 11 = PHOBOS, 13 = CERES, 14 = OBERON: high-contrast cratered regolith + steep strata cliffs
			vec3 reg_low = g_low * vec3(0.86, 0.88, 0.92);
			vec3 reg_hi = g_high * vec3(1.06, 1.06, 1.08);
			albedo = mix(reg_low, reg_hi, elev);
			float frost_vein = (1.0 - smoothstep(0.03, 0.14, n_med.b)) * (1.0 - cliff_mask);
			albedo = mix(albedo, reg_hi * 1.15, frost_vein * 0.42);
			vec3 scarp_rock = g_low * vec3(0.54, 0.56, 0.62) * (0.76 + 0.34 * strata_band) * (1.0 - rock_crack * 0.42);
			albedo = mix(albedo, scarp_rock, cliff_mask * 0.84);
			albedo *= (0.75 + 0.22 * macro_mare + 0.14 * med_grain + 0.16 * fine_grit);
			roughness = mix(0.84, 0.66, cliff_mask);
			metallic = 0.06;
			spec_val = mix(0.36, 0.50, cliff_mask);
		}

		// Crater blast ejecta streaks & scorched vitrified glass sheen inside fresh craters
		float ejecta_noise = n_med.a;
		float scorch_edge = smoothstep(0.05, 0.30, v_scorch + (ejecta_noise - 0.5) * 0.18) * (1.0 - smoothstep(0.32, 0.65, v_scorch));
		float scorch_core = smoothstep(0.14, 0.82, v_scorch);
		albedo = mix(albedo, highland_dust * 1.18, scorch_edge * ejecta_boost * smoothstep(0.35, 0.78, ejecta_noise));
		albedo = mix(albedo, c_tint * (0.48 + 0.34 * med_grain), scorch_core * 0.88);
		roughness = mix(roughness, 0.24, scorch_core * 0.70);

		// Finite-volume liquid shoreline wetness & submerged bed shading (zero blocky purple paint halo!)
		vec2 liq = texture(u_liquid_tex, uv01).rg;
		float total_depth = max(liq.r, liq.g);
		float wet_mask = smoothstep(0.010, 0.18, total_depth);
		float sub_mask = smoothstep(0.025, 0.24, total_depth);
		float is_pool_bed = smoothstep(0.02, 0.12, liq.g - liq.r * 0.5);

		albedo *= mix(1.0, 0.28, wet_mask);
		albedo = mix(albedo, albedo * mix(vec3(0.68, 0.78, 0.96), vec3(0.70, 0.56, 0.92), is_pool_bed), sub_mask * 0.42);
		roughness = mix(roughness, 0.14, wet_mask * (1.0 - sub_mask * 0.45));
		spec_val = mix(spec_val, 0.86, wet_mask);

		// Subtle deep violet glow strictly on submerged Energy Pool basin floor (crater rim gets real OmniLight bounce)
		vec3 emission = vec3(0.0);
		if (sub_mask > 0.005) {
			float depth_atten = exp(-max(total_depth, 0.0) * 0.80);
			vec3 pool_bed_tint = mix(vec3(0.08, 0.025, 0.20), vec3(0.18, 0.075, 0.42), smoothstep(0.28, 0.78, n_med.a));
			emission = pool_bed_tint * is_pool_bed * sub_mask * depth_atten * 0.45;
		}

		// Tangent-space normal map perturbation + cavity AO + crystalline ilmenite micro-glint
		vec3 ts_n = normalize(vec3(-micro_pert.x, -micro_pert.y, 1.0));
		NORMAL_MAP = ts_n * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = 1.35;

		float cav_ao = clamp(1.0 - smoothstep(0.02, 0.45, v_cavity) * 0.42 - rock_crack * 0.32 - micro_pit * 0.14, 0.32, 1.0);
		float ridge_lift = clamp(-v_cavity, 0.0, 0.35) * 0.38;
		float mineral_glint = pow(max(fine_grit * ultra_grit, 0.0), 5.0) * (1.0 - sub_mask);
		albedo = albedo * (0.94 + ridge_lift + (ultra_grit - 0.5) * 0.10);
		roughness = mix(roughness, max(0.18, roughness - 0.32), mineral_glint * 0.55);
		spec_val = clamp(spec_val + mineral_glint * 0.35, 0.0, 1.0);

		// Branchless 3-tap smooth directional horizon occlusion (soft crater/ridge shadows, zero spikes)
		vec2 sun_xz = normalize(vec2(0.69988, 0.49484));
		vec2 step_uv = sun_xz / ws;
		float h1 = textureLod(u_height_fog_tex, uv01 + step_uv * 2.2, 0.0).r;
		float h2 = textureLod(u_height_fog_tex, uv01 + step_uv * 5.2, 0.0).r;
		float h3 = textureLod(u_height_fog_tex, uv01 + step_uv * 10.5, 0.0).r;
		float occ = max(max((h1 - v_world_pos.y) / 2.2, (h2 - v_world_pos.y) / 5.2), (h3 - v_world_pos.y) / 10.5);
		float sun_vis = 1.0 - smoothstep(0.34, 0.88, occ);
		albedo *= mix(0.32, 1.0, sun_vis);
		spec_val *= mix(0.22, 1.0, sun_vis);

		// Fog-of-war fade strictly to pure black outside unit vision radius
		float fog_mask = smoothstep(0.01, 0.90, fog_val);
		ALBEDO = albedo * fog_mask;
		ROUGHNESS = mix(1.0, clamp(roughness, 0.08, 0.96), fog_mask);
		METALLIC = metallic * fog_mask;
		SPECULAR = spec_val * fog_mask;
		EMISSION = emission * fog_mask;
		AO = fog_mask * cav_ao;
		AO_LIGHT_AFFECT = 1.0;
	}
}
