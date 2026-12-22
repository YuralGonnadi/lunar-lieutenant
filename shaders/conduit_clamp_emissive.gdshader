shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Synchronized pulsing emissive strip on ConduitClamp collars (MultiMesh surface 2)
// Per-instance COLOR: rgb = flow_color, a = flow_boost
// Per-instance INSTANCE_CUSTOM: r = dist_along, g = flow_speed, b = emped_f
varying vec4 v_inst_color;
varying vec4 v_inst_custom;

void vertex() {
	v_inst_color = COLOR;
	v_inst_custom = INSTANCE_CUSTOM;
}

void fragment() {
	float dist_along = v_inst_custom.r;
	float flow_speed = max(v_inst_custom.g, 0.1);
	float emped_f = v_inst_custom.b;
	float flow_boost = max(v_inst_color.a, 0.1);
	float cyc = fract((dist_along + TIME * flow_speed) / 3.8);
	float p_wave = smoothstep(0.02, 0.12, cyc) * exp(-max(cyc - 0.12, 0.0) * 5.0);
	float lum = (1.0 - emped_f * 0.82) * (0.45 + p_wave * 1.45) * flow_boost;
	vec3 c = v_inst_color.rgb * lum;
	ALBEDO = c * 0.25;
	ROUGHNESS = 0.15;
	METALLIC = 0.15;
	EMISSION = c * 1.45;
}
