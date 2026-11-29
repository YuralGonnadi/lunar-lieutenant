shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Corrugated dark aerospace armor sheath / titanium rails for MultiMesh ConduitTube (surfaces 0 & 1)
uniform vec3 u_sheath_albedo : source_color = vec3(0.07, 0.09, 0.13);
uniform float u_metallic = 0.72;
uniform float u_roughness = 0.36;

varying vec4 v_inst_color;
varying vec4 v_inst_custom;

void vertex() {
	v_inst_color = COLOR;
	v_inst_custom = INSTANCE_CUSTOM;
}

void fragment() {
	float dist_along = mix(v_inst_custom.x, v_inst_custom.y, clamp(UV.y, 0.0, 1.0));
	float rib = 0.84 + 0.16 * sin(dist_along * 12.5);
	vec3 base = u_sheath_albedo * rib;
	base = mix(base, v_inst_color.rgb * 0.32, 0.14);

	ALBEDO = base;
	METALLIC = u_metallic;
	ROUGHNESS = u_roughness;
}
