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
	vec3 col = mix(u_sky_horizon, u_sky_top, pow(up_t, 0.68));

	// Provide rich cosmic/earthshine IBL reflections for metallic unit armor, pipes & liquids
	// even when Fog of War masks the background sky behind black unexplored tiles.
	if (AT_CUBEMAP_PASS) {
		float hor_glow = pow(1.0 - abs(EYEDIR.y), 2.8);
		float upper_band = smoothstep(-0.15, 0.45, EYEDIR.y);
		vec3 earthshine_dir = normalize(vec3(-0.72, 0.40, -0.56));
		float rim_lobe = pow(max(dot(EYEDIR, earthshine_dir), 0.0), 4.5);
		float fill_lobe = pow(max(dot(EYEDIR, normalize(vec3(-0.25, 0.82, 0.52))), 0.0), 3.0);
		vec3 ibl_base = mix(vec3(0.04, 0.07, 0.14), vec3(0.14, 0.26, 0.46), hor_glow);
		ibl_base += vec3(0.06, 0.10, 0.22) * upper_band;
		ibl_base += vec3(0.32, 0.58, 0.96) * rim_lobe;
		ibl_base += vec3(0.18, 0.24, 0.52) * fill_lobe;
		float sun_lobe = pow(max(dot(EYEDIR, normalize(vec3(0.7275, 0.4540, 0.5144))), 0.0), 42.0);
		float sun_halo = pow(max(dot(EYEDIR, normalize(vec3(0.7275, 0.4540, 0.5144))), 0.0), 6.0);
		ibl_base += vec3(1.25, 1.22, 1.15) * sun_lobe + vec3(0.22, 0.26, 0.34) * sun_halo;
		col = max(col, ibl_base);
	}

	if (u_show_stars > 0.5 || AT_CUBEMAP_PASS) {
		vec2 sky_uv = vec2(atan(EYEDIR.x, EYEDIR.z) / 6.2831853 + 0.5, acos(clamp(EYEDIR.y, -1.0, 1.0)) / 3.1415926);
		// Primary bright star tier
		vec2 grid = sky_uv * vec2(420.0, 210.0);
		vec2 g = floor(grid);
		vec2 f = fract(grid) - 0.5;
		float h = hash21(g);
		if (h > 0.989) {
			float dist = length(f);
			// Only animate twinkle during main camera pass so radiance cubemap caches once cleanly
			float tw = AT_CUBEMAP_PASS ? 1.0 : (0.74 + 0.26 * sin(TIME * 1.8 + h * 90.0));
			float star = smoothstep(0.38, 0.02, dist) * tw * (0.50 + 0.50 * fract(h * 73.1));
			vec3 s_col = mix(vec3(0.68, 0.86, 1.0), vec3(1.0, 0.90, 0.74), fract(h * 19.7));
			col += s_col * star * 1.45;
		}
		// Subtle atmospheric horizon depth & deep-space nebula veil
		float hor_veil = pow(1.0 - abs(EYEDIR.y), 4.5);
		float neb = sin(sky_uv.x * 9.0 + sky_uv.y * 4.5) * cos(sky_uv.x * 5.0 - sky_uv.y * 6.0);
		col += u_sky_horizon * (0.34 * max(neb, 0.0) + 0.45 * hor_veil);
		col += vec3(0.014, 0.028, 0.062) * max(neb, 0.0) * smoothstep(0.0, 0.55, up_t);
	}

	COLOR = col;
}
