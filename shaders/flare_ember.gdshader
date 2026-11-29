shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// 0 = falling charred ash ribbon with glowing ember tip, 1 = ground-resting smoldering ember shard
uniform int u_mode = 0;
uniform vec3 u_ash_color : source_color = vec3(0.10, 0.08, 0.07);
uniform vec3 u_ember_hot : source_color = vec3(1.0, 0.68, 0.18);
uniform vec3 u_ember_cool : source_color = vec3(0.82, 0.20, 0.03);
uniform float u_glow_intensity = 2.6;
uniform float u_pulse_speed = 3.2;

varying float v_seed;

void vertex() {
	v_seed = float(INSTANCE_ID) * 1.73 + dot(MODEL_MATRIX[3].xyz, vec3(0.37, 0.19, 0.53));
}

void fragment() {
	float breath = 0.45 + 0.55 * (0.5 + 0.5 * sin(TIME * u_pulse_speed + v_seed * 6.28318));

	if (u_mode == 0) {
		// Tumbling elongated charred ash ribbon with hot glowing ember edge
		float tip_mask = smoothstep(0.35, 0.92, UV.y);
		float edge_fade = 1.0 - smoothstep(0.36, 0.50, abs(UV.x - 0.5));
		vec3 ember_col = mix(u_ember_cool, u_ember_hot, breath) * u_glow_intensity;
		vec3 col = mix(u_ash_color, ember_col, tip_mask);
		col *= COLOR.rgb;
		float alpha = mix(0.82, 0.95, tip_mask) * edge_fade * COLOR.a;
		if (alpha < 0.02) {
			discard;
		}
		ALBEDO = col;
		ALPHA = alpha;
	} else {
		// Ground-resting tapered coal ember shard breathing softly on lunar dust
		vec2 centered = (UV - vec2(0.5)) * 2.0;
		float diamond = abs(centered.x) * 1.35 + abs(centered.y) * 0.85;
		float shape = 1.0 - smoothstep(0.45, 1.0, diamond);
		if (shape < 0.02) {
			discard;
		}
		float core = 1.0 - smoothstep(0.0, 0.65, diamond);
		vec3 ember_col = mix(u_ember_cool, u_ember_hot, core * breath) * (u_glow_intensity * (0.65 + 0.55 * breath));
		ALBEDO = ember_col * COLOR.rgb;
		ALPHA = shape * (0.45 + 0.50 * breath) * COLOR.a;
	}
}
