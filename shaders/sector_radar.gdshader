shader_type canvas_item;

// GPU-accelerated fixed-center rotating Sector Radar (1:1 with C++ UI4K::drawMinimap, ZERO CPU pixel loops!)
uniform sampler2D u_height_fog_tex : filter_linear, repeat_enable;
uniform sampler2D u_liquid_tex : filter_linear, repeat_enable;
uniform vec3 u_ground_low = vec3(0.052, 0.055, 0.060);
uniform vec3 u_ground_high = vec3(0.145, 0.146, 0.150);
uniform vec3 u_crater_tint = vec3(0.020, 0.022, 0.026);
uniform float u_cam_yaw = 0.0;
uniform float u_fog_enabled = 1.0;

void fragment() {
	float du = UV.x - 0.5;
	float dv = UV.y - 0.5;
	float s = sin(u_cam_yaw);
	float c = cos(u_cam_yaw);
	// Match UI4K.cpp: fwd=(-sin(yr), -cos(yr)), right=(cos(yr), -sin(yr))
	// pos = 0.5 + right * du - fwd * dv
	vec2 wuv = fract(vec2(0.5 + c * du + s * dv, 0.5 - s * du + c * dv));

	vec4 hf = texture(u_height_fog_tex, wuv);
	vec2 liq = texture(u_liquid_tex, wuv).rg;

	float h = hf.r;
	float sc = hf.g;
	float fog = (u_fog_enabled > 0.5) ? clamp(hf.b, 0.0, 1.0) : 1.0;
	float wd = liq.r;
	float pd = liq.g;

	vec3 col;
	if (pd > 0.06) {
		col = vec3(0.52, 0.16, 0.92);
	} else if (wd > 0.06) {
		col = mix(vec3(0.14, 0.42, 0.82), vec3(0.05, 0.18, 0.52), clamp(wd * 0.65, 0.0, 1.0));
	} else {
		float t = clamp((h + 2.5) / 5.0, 0.0, 1.0);
		col = mix(u_ground_low, u_ground_high, t);
		col = mix(col, u_crater_tint, clamp(sc * 0.75, 0.0, 1.0));
	}

	float vis = 0.0;
	if (fog > 0.02) {
		vis = clamp(0.36 + smoothstep(0.02, 0.68, fog) * 0.76, 0.0, 1.0);
	}
	col = clamp(col * vis * 1.55, vec3(0.0), vec3(1.0));
	COLOR = vec4(col, 0.98);
}
