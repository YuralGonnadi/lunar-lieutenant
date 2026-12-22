shader_type spatial;
render_mode cull_back;

// Opaque frosted aerospace geodesic dome glass:
// Blocks crisp interior detail while allowing vague, softly diffused, organically
// pulsing team-colored light & subtle depth-parallax energy clouds to glow through.

uniform vec3 u_team_color : source_color = vec3(0.58, 0.24, 1.0);
uniform float u_energy_mult = 1.0;
uniform float u_surge = 0.0;
uniform float u_phase_seed = 0.0;
uniform int u_status_mode = 0; // 0 = normal, 1 = EMP, 2 = Virus

varying vec3 v_local_pos;
varying vec3 v_local_nrm;
varying vec3 v_cam_local;

// Smooth 3D value-like organic wave field (fast, branchless, zero texture lookups)
float organic_cloud(vec3 p, float t) {
	float a = sin(p.x * 3.1 + t * 0.65) * cos(p.z * 2.9 - t * 0.52);
	float b = sin(p.y * 4.2 - p.x * 2.1 + t * 0.88) * cos(p.z * 3.4 + p.y * 1.8 - t * 0.41);
	float c = cos((p.x + p.z) * 4.8 + p.y * 2.5 - t * 1.15);
	return clamp(0.5 + 0.28 * a + 0.22 * b + 0.14 * c, 0.0, 1.0);
}

void vertex() {
	v_local_pos = VERTEX;
	v_local_nrm = normalize(NORMAL);
	// Camera position in object-local space (zero inverse() in fragment!)
	v_cam_local = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	float t = TIME + u_phase_seed;
	vec3 n_view = normalize(NORMAL);
	vec3 v_dir = normalize(VIEW);
	float ndv = clamp(abs(dot(n_view, v_dir)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.8);

	// Parallax-offset interior sample point behind the thick frosted glass
	vec3 view_obj = normalize(v_local_pos - v_cam_local);
	vec3 inner_p = v_local_pos + view_obj * 0.28;

	// Normalize dome radial height (works for both Base Hub R~0.86 and Auxiliary Hub R~0.56)
	float r_len = max(length(v_local_pos.xz), 0.001);
	float dome_h = clamp(v_local_pos.y / max(r_len + v_local_pos.y, 0.35), 0.0, 1.0);

	// Softly rotating & drifting vague interior energy lobes (mimics blurred glowing chamber behind dark frosted glass)
	float rot_a = t * 0.36;
	float cr = cos(rot_a);
	float sr = sin(rot_a);
	vec3 rot_p = vec3(inner_p.x * cr - inner_p.z * sr, inner_p.y, inner_p.x * sr + inner_p.z * cr);

	float cloud1 = organic_cloud(rot_p * 2.25, t * 0.78);
	float cloud2 = organic_cloud(inner_p * 3.35 + vec3(1.7, -0.9, 2.3), -t * 0.55);
	// High-contrast blurred hotspots so dark smoked glass pockets contrast against vague pulsing light
	float pocket1 = smoothstep(0.32, 0.88, cloud1);
	float pocket2 = smoothstep(0.38, 0.90, cloud2);

	// Vague blurred interior silhouettes behind the frosted glass
	float az = atan(rot_p.z, rot_p.x);
	float inner_rib_shadow = 0.72 + 0.28 * smoothstep(-0.3, 0.4, cos(az * 6.0));

	// Soft vertical diffusion: vague deep core band + occasional muted upper crown glow
	float mid_band = exp(-pow((dome_h - 0.42) * 2.8, 2.0));
	float crown_spot = exp(-pow((dome_h - 0.84) * 3.8, 2.0)) * (0.25 + 0.75 * pocket2);
	float breath = 0.58 + 0.42 * sin(t * 1.35 + cloud1 * 2.6);

	float glow_field = (0.04 + 0.58 * pocket1 * mid_band + 0.46 * crown_spot + 0.18 * pocket2 * (1.0 - dome_h * 0.5)) * breath * inner_rib_shadow;
	glow_field = clamp(glow_field, 0.0, 1.0);

	// Resolve effective color with subtle analog hue drift across the frosted glass
	vec3 base_glow_col = u_team_color;
	if (u_status_mode == 1) {
		base_glow_col = vec3(0.24, 0.58, 1.0);
	} else if (u_status_mode == 2) {
		base_glow_col = vec3(0.52, 0.98, 0.20);
	}
	// Slight organic color nuance (cool/warm shift across drifting interior pockets)
	vec3 shift_col = clamp(vec3(
		base_glow_col.r * 0.74 + base_glow_col.b * 0.30,
		base_glow_col.g * 0.84 + base_glow_col.r * 0.12,
		base_glow_col.b * 0.80 + base_glow_col.g * 0.24
	), vec3(0.0), vec3(1.0));
	vec3 vague_col = mix(base_glow_col, shift_col, smoothstep(0.28, 0.82, cloud2) * 0.55);

	// Frosted micro-texture roughness modulation so panes read as heavy dark smoked architectural glass
	float frost_grain = sin(v_local_pos.x * 46.0 + v_local_pos.y * 38.0) * cos(v_local_pos.z * 44.0 - v_local_pos.y * 31.0);
	float frosted_rough = clamp(0.16 + frost_grain * 0.032 - fresnel * 0.06, 0.08, 0.24);

	// Deep smoked obsidian-slate opaque glass albedo with subtle lunar reflection at grazing angles
	vec3 glass_dark = vec3(0.022, 0.025, 0.034);
	vec3 sky_sheen = vec3(0.11, 0.13, 0.17);
	vec3 tinted_glass = mix(glass_dark, vague_col * 0.10, 0.24 * clamp(u_energy_mult, 0.0, 1.2));
	ALBEDO = mix(tinted_glass, sky_sheen, fresnel * 0.28);

	METALLIC = 0.28;
	ROUGHNESS = frosted_rough;
	SPECULAR = 0.62;
	CLEARCOAT = 0.95;
	CLEARCOAT_ROUGHNESS = 0.05;

	// Faded, vague interior light pulsing softly through the opaque smoked glass (fades strongly at grazing angles)
	float transmission = mix(0.92, 0.14, fresnel);
	float pulse_intensity = (0.72 + 0.50 * u_surge) * clamp(u_energy_mult, 0.04, 1.35);
	EMISSION = vague_col * (glow_field * transmission * pulse_intensity * 0.66);
}
