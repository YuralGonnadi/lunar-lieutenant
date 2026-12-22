shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec4 core_color : source_color = vec4(1.0, 0.95, 0.72, 1.0);
uniform vec4 tip_color : source_color = vec4(1.0, 0.36, 0.06, 1.0);
uniform float plume_height = 1.0;
uniform float intensity = 2.4;
uniform float flow_speed = 12.0;
uniform float edge_power = 1.45;
uniform float tip_falloff = 1.65;
uniform float mach_strength = 0.45;
uniform float noise_scale = 5.5;

varying float v_along;
varying float v_angle;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	// CylinderMesh spans VERTEX.y in [-plume_height*0.5, +plume_height*0.5]
	// v_along = 0.0 at nozzle exit (+Y), 1.0 at exhaust tip (-Y)
	v_along = clamp((0.5 * plume_height - VERTEX.y) / max(plume_height, 0.001), 0.0, 1.0);
	v_angle = atan(VERTEX.z, VERTEX.x);
	// Subtle high-frequency turbulence flutter only downstream (pinned 100% rigid at nozzle exit v_along=0!)
	float flutter = sin(v_along * 18.0 - TIME * flow_speed * 2.2 + v_angle * 2.0) * 0.045 * v_along * v_along;
	VERTEX.xz *= (1.0 + flutter);
}

void fragment() {
	float along = clamp(v_along, 0.0, 1.0);

	// Soft volumetric Fresnel silhouette fade (eliminates hard cone edges from every angle)
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_fade = pow(clamp(ndv, 0.0, 1.0), edge_power);

	// Smooth nozzle-lip contact + exponential tip dissipation to zero before mesh end
	float nozzle_in = smoothstep(0.0, 0.055, along);
	float tip_out = pow(clamp(1.0 - along, 0.0, 1.0), tip_falloff);

	// Fast scrolling axial exhaust streaks & wispy gas turbulence
	vec2 n_uv1 = vec2(v_angle * 1.6, along * noise_scale - TIME * flow_speed);
	vec2 n_uv2 = vec2(v_angle * 3.2 + 1.7, along * (noise_scale * 1.9) - TIME * (flow_speed * 1.45));
	float turb = 0.62 * vnoise(n_uv1) + 0.38 * vnoise(n_uv2);
	float streak = mix(0.68, 1.28, turb);

	// Optional pulsing Mach shock diamonds for rocket booster flame
	float mach = 1.0 + mach_strength * pow(max(0.0, cos(along * 22.0 - TIME * flow_speed * 0.6)), 4.0) * (1.0 - along);

	// Color gradient from bright hot nozzle throat -> rich outer exhaust/mist
	vec3 col = mix(core_color.rgb, tip_color.rgb, smoothstep(0.08, 0.72, along));
	float alpha = nozzle_in * tip_out * edge_fade * streak;

	ALBEDO = col * intensity * mach * mix(1.25, 0.55, along);
	ALPHA = clamp(alpha * core_color.a, 0.0, 1.0);
}
