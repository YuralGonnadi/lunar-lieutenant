shader_type sky;

uniform vec3 u_sky_top = vec3(0.005, 0.007, 0.014);
uniform vec3 u_sky_horizon = vec3(0.016, 0.020, 0.034);
// Strictly 0.0 during Fog-of-War matches so zero stars ever leak at screen edges!
uniform float u_show_stars = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void sky() {
	float up_t = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 col = mix(u_sky_horizon, u_sky_top, pow(up_t, 0.72));

	if (u_show_stars > 0.5) {
		vec2 sky_uv = vec2(atan(EYEDIR.x, EYEDIR.z) / 6.2831853 + 0.5, acos(clamp(EYEDIR.y, -1.0, 1.0)) / 3.1415926);
		vec2 grid = sky_uv * vec2(420.0, 210.0);
		vec2 g = floor(grid);
		vec2 f = fract(grid) - 0.5;
		float h = hash21(g);
		if (h > 0.991) {
			float dist = length(f);
			float tw = 0.72 + 0.28 * sin(TIME * 1.8 + h * 90.0);
			float star = smoothstep(0.38, 0.02, dist) * tw * (0.45 + 0.55 * fract(h * 73.1));
			vec3 s_col = mix(vec3(0.75, 0.86, 1.0), vec3(1.0, 0.88, 0.70), fract(h * 19.7));
			col += s_col * star * 1.25;
		}
		float neb = sin(sky_uv.x * 9.0 + sky_uv.y * 4.5) * cos(sky_uv.x * 5.0 - sky_uv.y * 6.0);
		col += u_sky_horizon * (0.22 * max(neb, 0.0));
	}

	COLOR = col;
}
