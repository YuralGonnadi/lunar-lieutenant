shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// Hub 1 (Solstice Biosphere) geodesic triangulated energy dome shader.
// Expects split-vertex triangles with barycentric coordinates (1,0), (0,1), (0,0) in UV.

uniform vec3 u_color : source_color = vec3(0.58, 0.26, 1.0);
uniform float u_pulse_speed = 1.35;
uniform float u_opacity = 1.0;
uniform float u_hit_flash = 0.0;
uniform float u_deploy_progress : hint_range(0.0, 1.0) = 1.0;
uniform float u_panel_mode = 0.0;
uniform sampler2D u_panel_state : filter_nearest, repeat_disable;

varying vec3 v_local_pos;
varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_tri_hash;

void vertex() {
	v_local_pos = VERTEX;
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world_pos = wp.xyz;
	v_world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	// Deterministic facet hash from flat face normal (constant across all 3 split verts of each triangle)
	vec3 qn = floor(NORMAL * 18.0 + 0.5);
	v_tri_hash = fract(sin(dot(qn, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void fragment() {
	// Deploy sweep clip from ground skirt (-0.18) up to apex (1.08)
	float dep = clamp(u_deploy_progress, 0.0, 1.0);
	float h_cut = mix(-0.18, 1.08, dep);
	if (v_local_pos.y > h_cut + 0.06) {
		discard;
	}
	float sweep_mask = 1.0 - smoothstep(h_cut - 0.02, h_cut + 0.04, v_local_pos.y);
	float lead_band = (dep < 0.992 && dep > 0.01)
		? smoothstep(0.09, 0.0, abs(v_local_pos.y - h_cut)) * 1.15
		: 0.0;

	// Optional per-panel geodesic destruction state (UV2.x = (panel_id + 0.5) / 256.0)
	float panel_dmg = 0.0;
	float panel_flicker = 1.0;
	if (u_panel_mode > 0.5) {
		float hp_norm = texture(u_panel_state, vec2(UV2.x, 0.5)).r;
		if (hp_norm < 0.15) {
			discard;
		} else if (hp_norm < 0.50) {
			panel_dmg = 1.0; // 1 HP critical
			panel_flicker = 0.45 + 0.55 * abs(sin(TIME * 18.0 + v_tri_hash * 31.4159));
		} else if (hp_norm < 0.85) {
			panel_dmg = 0.45; // 2 HP damaged
			panel_flicker = 0.84 + 0.16 * sin(TIME * 9.0 + v_tri_hash * 19.2);
		}
	}

	vec3 N = normalize(v_world_normal);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float ndv = abs(dot(N, V));

	// Smooth base feathering seated cleanly on terrain
	float dome_cut = smoothstep(-0.16, 0.03, v_local_pos.y);
	float base_collar = smoothstep(0.08, 0.0, abs(v_local_pos.y - 0.01)) * 0.58;

	// Barycentric geodesic wireframe lines (glTF flips V: 1.0 - UV.y restores exact triangle barycentrics!)
	vec2 buv = vec2(UV.x, 1.0 - UV.y);
	vec3 bary = vec3(buv.x, buv.y, max(0.0, 1.0 - buv.x - buv.y));
	vec3 fw = max(fwidth(bary), vec3(0.0008));
	vec3 edge_aa = smoothstep(vec3(0.0), fw * 1.45, bary);
	float wire = 1.0 - min(edge_aa.x, min(edge_aa.y, edge_aa.z));

	// Delicate secondary glow halo around each razor-thin geodesic edge
	float min_b = min(bary.x, min(bary.y, bary.z));
	float edge_halo = smoothstep(0.045, 0.0, min_b) * 0.22;

	// Crisp luminous star-nodes at every geodesic vertex intersection
	float max_b = max(bary.x, max(bary.y, bary.z));
	float node_dot = smoothstep(0.91, 0.985, max_b) * 0.85;

	// Subtle translucent Fresnel shell + facet specular glint (echoes bright triangle in concept art)
	float fres = pow(1.0 - ndv, 3.0) * 0.44;
	float facet_pulse = 0.78 + 0.22 * sin(TIME * u_pulse_speed + v_tri_hash * 6.2831853);
	vec3 sun_dir = normalize(vec3(0.55, 0.68, 0.48));
	vec3 H = normalize(V + sun_dir);
	float spec_raw = pow(max(abs(dot(N, H)), 0.0), 28.0);
	float facet_glint = smoothstep(0.32, 0.78, spec_raw) * 0.34;

	// Swirling soft misty plasma interior variation
	float az = atan(v_local_pos.z, v_local_pos.x);
	float elev = asin(clamp(normalize(v_local_pos).y, -1.0, 1.0));
	float mist = 0.5 + 0.5 * sin(az * 3.0 + TIME * 0.45 + sin(elev * 5.0 - TIME * 0.62));
	float body_fill = (0.065 + 0.055 * mist) * facet_pulse;

	// Hit / EMP shock ripple
	float hit = clamp(u_hit_flash, 0.0, 1.0);
	float shock_ripple = abs(sin(v_local_pos.y * 26.0 - TIME * 22.0)) * hit;
	float arc_spark = smoothstep(0.62, 0.98, sin(az * 9.0 + TIME * 32.0) * cos(elev * 7.0 - TIME * 24.0)) * hit;

	float energy = (body_fill + fres + wire * (0.52 + panel_dmg * 0.65) + edge_halo + node_dot * 0.48 + base_collar * 0.72
		+ facet_glint + lead_band + hit * 0.44 + shock_ripple * 0.32 + arc_spark * 0.24) * panel_flicker;
	float alpha = clamp(energy * dome_cut * sweep_mask * u_opacity, 0.0, 0.76);
	if (alpha < 0.01) {
		discard;
	}

	vec3 hot_white = mix(u_color, vec3(0.95, 0.97, 1.0), 0.70);
	float hot_mix = clamp(wire * 0.52 + node_dot * 0.78 + facet_glint * 0.85 + lead_band * 0.85 + hit * 0.68 + arc_spark * 0.45, 0.0, 1.0);
	vec3 col = mix(u_color, hot_white, hot_mix);
	col = mix(col, vec3(1.0, 0.42, 0.16), panel_dmg * 0.58);

	ALBEDO = col * (0.95 + fres * 0.75 + wire * (0.65 + panel_dmg * 0.65) + node_dot * 0.95 + facet_glint * 0.95 + lead_band * 1.4 + hit * 2.0) * panel_flicker;
	ALPHA = alpha;
}
