shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 u_base_color : source_color = vec3(0.16, 0.36, 0.76);
uniform vec3 u_flow_color : source_color = vec3(0.24, 0.68, 1.0);
// x = distance at parent end, y = distance at child end (in world units)
uniform vec2 u_seg_range = vec2(0.0, 10.0);
uniform float u_flow_speed = 4.6;
uniform float u_flow_boost = 1.15;
uniform float u_emped = 0.0;
uniform float u_virus = 0.0;

// BurningTether fry / smolder mode:
// u_burn_mode: 0 = normal powered conduit, 1 = reverse-to-hub burn (child -> parent), 2 = dual-front cascading fry
uniform int u_burn_mode = 0;
// u_burn_progress: [0..1] along the tether
uniform float u_burn_progress = 0.0;

void fragment() {
	float t_uv = clamp(UV.y, 0.0, 1.0);
	float dist_along = mix(u_seg_range.x, u_seg_range.y, t_uv);

	// Corrugated dark aerospace armor sheath + central optical energy channel
	float rib = 0.84 + 0.16 * sin(dist_along * 12.5);
	float center_channel = 1.0 - smoothstep(0.22, 0.34, abs(UV.x - 0.5));

	// Directional power flow moving child -> parent (toward Base Hub)
	float p_cycle = fract((dist_along + TIME * u_flow_speed) / 3.8);
	float packet = smoothstep(0.02, 0.12, p_cycle) * exp(-max(p_cycle - 0.12, 0.0) * 5.0);

	// Directional V-chevrons pointing toward Base Hub
	float cx = abs(UV.x - 0.5) * 2.0;
	float chev_arg = (dist_along - cx * 0.55 + TIME * (u_flow_speed * 0.62)) / 1.35;
	float chev_f = fract(chev_arg);
	float fw_c = max(fwidth(chev_arg), 0.035);
	float chev = smoothstep(0.14 - fw_c, 0.14 + fw_c, chev_f) * (1.0 - smoothstep(0.46 - fw_c, 0.46 + fw_c, chev_f));

	vec3 active_col = mix(u_flow_color, vec3(0.44, 1.0, 0.28), clamp(u_virus, 0.0, 1.0));
	active_col = mix(active_col, vec3(0.24, 0.32, 0.42), clamp(u_emped, 0.0, 1.0) * 0.85);
	float active_scale = (1.0 - clamp(u_emped, 0.0, 1.0) * 0.82) * u_flow_boost;

	vec3 sheath_col = mix(vec3(0.07, 0.09, 0.13) * rib, u_base_color * 0.42, 0.18);
	vec3 rail_col = vec3(0.38, 0.42, 0.48) * rib;
	float rail_mask = smoothstep(0.30, 0.38, abs(UV.x - 0.5)) * (1.0 - smoothstep(0.42, 0.48, abs(UV.x - 0.5)));
	vec3 base_albedo = mix(sheath_col, rail_col, rail_mask);
	base_albedo = mix(base_albedo, vec3(0.02, 0.03, 0.05), center_channel);

	vec3 channel_em = active_col * (0.20 + 1.25 * chev) * active_scale
					+ mix(active_col * 1.35, vec3(0.75, 0.88, 1.0), 0.25) * (packet * 1.85 * active_scale);
	vec3 sheath_em = u_flow_color * (packet * 0.22 * active_scale);
	vec3 emission = mix(sheath_em, channel_em, center_channel);

	float roughness = mix(0.34, 0.16, center_channel);
	float metallic = mix(0.78, 0.15, center_channel);

	// BurningTether fry / smolder override
	if (u_burn_mode > 0) {
		float p = clamp(u_burn_progress, 0.0, 1.0);
		float front_dist = 1.0;
		float burned_mask = 0.0;

		if (u_burn_mode == 1) {
			// Reverse-to-hub burn: burns from child end (t_uv = 1.0) back toward parent (t_uv = 0.0)
			float front_t = 1.0 - p;
			front_dist = abs(t_uv - front_t);
			burned_mask = smoothstep(front_t - 0.04, front_t + 0.04, t_uv);
		} else {
			// Dual-front cascading fry: burns simultaneously from both ends toward center
			float front_a = p * 0.55;
			float front_b = 1.0 - p * 0.55;
			front_dist = min(abs(t_uv - front_a), abs(t_uv - front_b));
			float burn_a = 1.0 - smoothstep(front_a - 0.04, front_a + 0.04, t_uv);
			float burn_b = smoothstep(front_b - 0.04, front_b + 0.04, t_uv);
			burned_mask = clamp(max(burn_a, burn_b), 0.0, 1.0);
		}

		float flicker = 0.78 + 0.22 * sin(TIME * 28.0 + dist_along * 9.0) * cos(TIME * 19.0 - dist_along * 5.0);
		float arc_band = exp(-pow(front_dist / 0.055, 2.0));
		float smolder_band = burned_mask * exp(-front_dist * 4.5) * (0.55 + 0.45 * sin(dist_along * 6.0 - TIME * 7.0));

		// Charred carbon behind the burn front
		base_albedo = mix(base_albedo, vec3(0.03, 0.025, 0.025), burned_mask * 0.92);
		roughness = mix(roughness, 0.92, burned_mask);
		metallic = mix(metallic, 0.10, burned_mask);

		// Kill normal power flow behind burn front; ignite white-orange plasma arc + smoldering embers
		vec3 live_em = emission * (1.0 - burned_mask);
		vec3 spark_em = mix(vec3(1.0, 0.36, 0.06), vec3(1.0, 0.88, 0.55), arc_band) * (arc_band * 4.2 * flicker);
		vec3 ember_em = vec3(0.95, 0.22, 0.04) * (smolder_band * 1.45);
		emission = live_em + spark_em + ember_em;
	}

	ALBEDO = base_albedo;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	EMISSION = emission;
}
