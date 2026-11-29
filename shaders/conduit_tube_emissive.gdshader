shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Port of C++ Renderer3D.cpp CONDUIT_FS for MultiMeshInstance3D ConduitTube (surface 2: optical top channel)
// Per-instance COLOR: rgb = flow_color, a = flow_boost
// Per-instance INSTANCE_CUSTOM: x = seg_d0, y = seg_d1, z = flow_speed, w = flags (0=normal, 1=emped, 2=virus)

varying vec4 v_inst_color;
varying vec4 v_inst_custom;
varying vec3 v_local_norm;

void vertex() {
	v_inst_color = COLOR;
	v_inst_custom = INSTANCE_CUSTOM;
	v_local_norm = NORMAL;
}

void fragment() {
	float dist_along = mix(v_inst_custom.x, v_inst_custom.y, clamp(UV.y, 0.0, 1.0));
	float flow_speed = max(v_inst_custom.z, 0.1);
	float flow_boost = max(v_inst_color.a, 0.1);
	int flag_mode = int(v_inst_custom.w + 0.5);
	float emped = (flag_mode == 1) ? 1.0 : 0.0;
	float virus = (flag_mode == 2) ? 1.0 : 0.0;

	// Directional power flow moving strictly child -> parent (decreasing dist_along toward Base Hub)
	float p_cycle = fract((dist_along + TIME * flow_speed) / 3.8);
	float packet = smoothstep(0.02, 0.12, p_cycle) * exp(-max(p_cycle - 0.12, 0.0) * 5.0);

	// High-contrast dark optical conduit channel + vivid directional V-chevrons pointing toward Base Hub
	float is_top_bus = step(0.45, v_local_norm.z);
	float cx = is_top_bus * abs(UV.x - 0.5) * 2.0;
	float chev_arg = (dist_along - cx * 0.55 + TIME * (flow_speed * 0.62)) / 1.35;
	float chev_f = fract(chev_arg);
	float fw_c = 0.045;
	float chev = smoothstep(0.14 - fw_c, 0.14 + fw_c, chev_f) * (1.0 - smoothstep(0.46 - fw_c, 0.46 + fw_c, chev_f));

	vec3 active_col = mix(v_inst_color.rgb, vec3(0.44, 1.0, 0.28), virus);
	active_col = mix(active_col, vec3(0.24, 0.32, 0.42), emped * 0.85);
	float active_scale = (1.0 - emped * 0.82) * flow_boost;

	vec3 pkt_col = mix(active_col * 1.18, vec3(0.45, 0.62, 0.75), 0.22);
	vec3 em = active_col * (0.14 + 1.15 * chev) * active_scale
	        + pkt_col * (packet * 1.65 * active_scale);

	ALBEDO = vec3(0.02, 0.03, 0.05);
	ROUGHNESS = 0.18;
	METALLIC = 0.15;
	EMISSION = em;
}
