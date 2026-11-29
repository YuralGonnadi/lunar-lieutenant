shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Synchronized pulsing emissive strip on ConduitClamp collars (MultiMesh surface 2)
// Per-instance COLOR: rgb = flow_color * lum
varying vec4 v_inst_color;

void vertex() {
	v_inst_color = COLOR;
}

void fragment() {
	ALBEDO = v_inst_color.rgb * 0.25;
	ROUGHNESS = 0.15;
	METALLIC = 0.15;
	EMISSION = v_inst_color.rgb * 1.45;
}
