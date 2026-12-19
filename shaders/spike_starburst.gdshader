shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

// Precision 4K Sci-Fi Solar Flare for Solar Spike:
// - Tight blazing electric white-cyan incandescent nucleus (no muddy yellow blob)
// - Razor-thin anamorphic horizontal cinema lens streak with cyan/cobalt edge taper
// - Subtle ultra-thin 45-degree micro-glints
// - Delicate chromatic prism dispersion rings (cyan / indigo / violet optical glass rings)
// - Clean circular radial edge fade (zero quad clipping)

uniform vec3 u_core_color : source_color = vec3(0.95, 0.99, 1.0);
uniform vec3 u_ray_color : source_color = vec3(0.38, 0.86, 1.0);
uniform vec3 u_corona_color : source_color = vec3(0.24, 0.56, 1.0);
uniform float u_intensity = 2.85;
uniform float u_flash_alpha = 1.0;
uniform float u_seed = 0.0;
uniform float u_spin_speed = 0.95;
uniform float u_burst_expand = 0.0; // 0 = continuous orb, >0 = expanding optical shock-ring

void vertex() {
	// True camera-facing billboard preserving per-axis node scale
	vec3 sx = vec3(length(MODEL_MATRIX[0].xyz), 0.0, 0.0);
	vec3 sy = vec3(0.0, length(MODEL_MATRIX[1].xyz), 0.0);
	vec3 sz = vec3(0.0, 0.0, length(MODEL_MATRIX[2].xyz));
	mat4 bb = mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * sx.x, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * sy.y, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * sz.z, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float edge_fade = smoothstep(1.0, 0.72, r);
	if (edge_fade <= 0.001 || u_flash_alpha <= 0.001) {
		ALBEDO = vec3(0.0);
		ALPHA = 0.0;
	} else {
		float t = TIME + u_seed * 7.13;
		float ang = atan(p.y, p.x);

		// Crisp high-frequency electric shimmer
		float strobe = 0.88 + 0.12 * sin(t * 28.0) * cos(t * 17.3 + u_seed);

		// 1. Tight searing electric white-cyan nucleus (crisp optical pinpoint core)
		float core_pin = exp(-r * r * 110.0) * 3.1;
		float core_halo = exp(-r * 11.5) * 0.85;

		// 2. Razor-thin anamorphic horizontal cinema lens streak (sleek cyan-white beam)
		float anam_core = exp(-abs(p.y) * 95.0) * exp(-abs(p.x) * 1.45);
		float anam_glow = exp(-abs(p.y) * 26.0) * exp(-abs(p.x) * 2.15) * 0.42;
		float anam_vert = exp(-abs(p.x) * 85.0) * exp(-abs(p.y) * 5.2) * 0.55;
		float x_taper = smoothstep(0.98, 0.12, abs(p.x));
		vec3 anam_col = mix(u_core_color, u_ray_color, smoothstep(0.08, 0.62, abs(p.x))) * (anam_core * 1.65 + anam_glow) * x_taper;
		anam_col += u_core_color * anam_vert;

		// 3. Subtle ultra-thin 45-degree micro-glints (slow precision optical drift)
		float a_glint = t * 0.18;
		float cg = cos(a_glint);
		float sg = sin(a_glint);
		vec2 pg = vec2(p.x * cg - p.y * sg, p.x * sg + p.y * cg);
		vec2 p45 = vec2(pg.x + pg.y, pg.y - pg.x) * 0.70710678;
		float g1 = exp(-abs(p45.y) * 105.0) * exp(-abs(p45.x) * 4.4);
		float g2 = exp(-abs(p45.x) * 105.0) * exp(-abs(p45.y) * 4.4);
		float glints = (g1 + g2) * (0.72 + 0.28 * sin(t * 21.0 + r * 10.0));

		// 4. Delicate chromatic prism dispersion rings (cyan -> indigo -> violet optical glass rings)
		float ring_c = exp(-pow((r - 0.22) / 0.028, 2.0));
		float ring_i = exp(-pow((r - 0.27) / 0.032, 2.0));
		float ring_v = exp(-pow((r - 0.33) / 0.038, 2.0));
		float caust = 0.72 + 0.28 * sin(ang * 6.0 - t * u_spin_speed * 2.4);
		vec3 prism = (vec3(0.36, 0.94, 1.0) * ring_c * 0.52
		            + vec3(0.32, 0.46, 1.0) * ring_i * 0.42
		            + vec3(0.62, 0.32, 1.0) * ring_v * 0.34) * caust;

		// 5. Crisp expanding optical shock-ring on impact burst
		vec3 shock_col = vec3(0.0);
		if (u_burst_expand > 0.001) {
			float sr = clamp(u_burst_expand, 0.05, 0.90);
			float sr_thin = exp(-pow((r - sr) / 0.036, 2.0));
			float sr_disp = exp(-pow((r - sr * 1.08) / 0.045, 2.0));
			float sr_fade = 1.0 - sr * 0.55;
			shock_col = (u_core_color * sr_thin * 1.65 + vec3(0.35, 0.78, 1.0) * sr_disp * 0.95) * sr_fade;
		}

		vec3 col = u_core_color * (core_pin + core_halo * 0.65)
		         + u_corona_color * (core_halo * 0.55)
		         + anam_col
		         + u_ray_color * (glints * 0.85)
		         + prism
		         + shock_col;
		col *= u_intensity * strobe * edge_fade * u_flash_alpha;

		ALBEDO = col;
		ALPHA = clamp(max(col.r, max(col.g, col.b)), 0.0, 1.0) * edge_fade * u_flash_alpha;
	}
}
