shader_type canvas_item;

// Dynamically shifts pre-rendered emerald-green unit icon livery & emissive strips
// to match the local player's chosen livery color, while preserving dark gunmetal
// armor, specular highlights, yellow hazard trim, and warm gold/orange weapon FX.

uniform vec4 u_livery_color : source_color = vec4(0.16, 0.72, 0.28, 1.0);
uniform vec4 u_emissive_color : source_color = vec4(0.24, 0.96, 0.56, 1.0);
uniform float u_enabled : hint_range(0.0, 1.0) = 1.0;

varying vec4 v_modulate;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-5;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	if (tex.a <= 0.004 || u_enabled <= 0.001) {
		COLOR = tex * v_modulate;
	} else {
		vec3 hsv = rgb2hsv(tex.rgb);

		// Narrow emerald-mint green window (excludes yellow hazard < 0.22 and blue-slate gunmetal > 0.56)
		float hue_lo = smoothstep(0.22, 0.29, hsv.x);
		float hue_hi = 1.0 - smoothstep(0.50, 0.56, hsv.x);
		float hue_mask = hue_lo * hue_hi;

		// Primary & titanium-tinted green livery surfaces
		float livery_mask = hue_mask * smoothstep(0.11, 0.24, hsv.y) * smoothstep(0.07, 0.16, hsv.z);

		// Bright mint-white emissive coils/rings (high value, slight green bias)
		float green_bias = clamp((tex.g - tex.r) * 7.5, 0.0, 1.0);
		float glow_mask = smoothstep(0.24, 0.34, hsv.x)
			* (1.0 - smoothstep(0.49, 0.55, hsv.x))
			* smoothstep(0.72, 0.94, hsv.z)
			* green_bias
			* (1.0 - livery_mask);

		vec3 tgt_hsv = rgb2hsv(u_livery_color.rgb);
		float new_h = fract(tgt_hsv.x + (hsv.x - 0.422) * 0.12);
		float sat_scale = clamp(tgt_hsv.y / 0.68, 0.06, 1.32);
		float new_s = clamp(hsv.y * sat_scale, 0.0, 1.0);
		float val_scale = clamp(tgt_hsv.z / 0.74, 0.90, 1.15);
		float new_v = clamp(hsv.z * val_scale, 0.0, 1.0);
		vec3 recolored_livery = hsv2rgb(vec3(new_h, new_s, new_v));

		// Preserve hot incandescent core on emissive rings while shifting fringe to player emissive
		vec3 glow_tint = mix(
			vec3(hsv.z),
			u_emissive_color.rgb * max(hsv.z, 0.94),
			clamp(hsv.y * 2.4 + 0.34, 0.24, 0.86)
		);

		vec3 out_rgb = mix(tex.rgb, recolored_livery, livery_mask * u_enabled);
		out_rgb = mix(out_rgb, glow_tint, glow_mask * u_enabled);
		COLOR = vec4(out_rgb * v_modulate.rgb, tex.a * v_modulate.a);
	}
}
