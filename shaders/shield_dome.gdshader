shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec3 u_color : source_color = vec3(0.18, 0.62, 1.0);
uniform float u_pulse_speed = 1.4;
uniform float u_hex_scale = 14.0;
uniform float u_opacity = 1.0;
uniform float u_hit_flash = 0.0;

varying vec3 v_local_pos;
varying vec3 v_world_pos;
varying vec3 v_world_normal;

// Crisp procedural hexagonal distance field
float hex_edge(vec2 p) {
	p *= u_hex_scale;
	vec2 r = vec2(1.0, 1.7320508);
	vec2 h = r * 0.5;
	vec2 a = mod(p, r) - h;
	vec2 b = mod(p - h, r) - h;
	vec2 gv = (dot(a, a) < dot(b, b)) ? a : b;
	vec2 q = abs(gv);
	float d = max(dot(q, normalize(vec2(1.0, 1.7320508))), q.x);
	return smoothstep(0.42, 0.495, d);
}

void vertex() {
	v_local_pos = VERTEX;
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world_pos = wp.xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 N = normalize(v_world_normal);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float ndv = abs(dot(N, V));

	// Smooth dome base cut so hemisphere sits cleanly on terrain
	float dome_cut = smoothstep(-0.02, 0.14, v_local_pos.y);

	// Fresnel edge glow
	float fres = pow(1.0 - ndv, 3.6) * 0.55;

	// Spherical coordinates for clean hex + energy lattice lines
	float az = atan(v_local_pos.z, v_local_pos.x);
	float elev = asin(clamp(normalize(v_local_pos).y, -1.0, 1.0));
	float hex_line = hex_edge(vec2(az * 0.6366, elev * 1.15));

	float scan_wave = smoothstep(0.86, 0.99, abs(sin(v_local_pos.y * 12.0 - TIME * u_pulse_speed)));
	float lattice = max(hex_line * 0.38, scan_wave * 0.24) * (0.35 + 0.65 * (1.0 - ndv));

	float hit = clamp(u_hit_flash, 0.0, 1.0);
	float shock_ripple = abs(sin(v_local_pos.y * 28.0 - TIME * 22.0)) * hit;
	float arc_spark = smoothstep(0.65, 0.98, sin(az * 9.0 + TIME * 34.0) * cos(elev * 7.0 - TIME * 26.0)) * hit;
	float alpha = clamp((fres + lattice + hit * 0.42 + shock_ripple * 0.32 + arc_spark * 0.25) * dome_cut * u_opacity, 0.0, 0.82);
	if (alpha < 0.012) {
		discard;
	}

	vec3 col = mix(u_color, vec3(0.75, 0.96, 1.0), clamp(hit * 0.72 + arc_spark * 0.45, 0.0, 1.0));
	ALBEDO = col * (1.35 + fres * 1.6 + hit * 2.4 + shock_ripple * 1.8);
	ALPHA = alpha;
}
