shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

// Ultra-lightweight 4K in-world atmospheric wind wisp ribbon for MultiMeshInstance3D.
// Per-instance COLOR: rgb = biome-tinted wind color, a = speed-scaled opacity.

varying vec4 v_inst_color;

void vertex() {
	v_inst_color = COLOR;
}

void fragment() {
	// Gentle organic S-curve drift across the wisp so it reads as silky airflow, not a rigid straight needle
	float curve = sin(UV.x * 6.2831853 + TIME * 2.2) * 0.14;
	float cy = UV.y - 0.5 + curve;
	float len_fade = smoothstep(0.0, 0.42, UV.x) * smoothstep(1.0, 0.36, UV.x);
	float wid_fade = exp(-pow(cy * 3.1, 2.0));
	float wisp_mod = 0.72 + 0.28 * sin(UV.x * 9.42 - TIME * 4.5);
	float a = len_fade * wid_fade * wisp_mod * v_inst_color.a;
	ALBEDO = v_inst_color.rgb * (0.68 + 0.32 * smoothstep(0.25, 0.75, UV.x));
	ALPHA = clamp(a, 0.0, 0.45);
}
