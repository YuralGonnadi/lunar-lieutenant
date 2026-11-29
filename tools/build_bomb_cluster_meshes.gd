extends SceneTree

## Generates brushed-metal PBR textures + stepped-incision Bomb (shell.tres)
## and 3-orb triangular capsule Cluster (cluster.tres), centered around (0, 0, 0).

const MAT_DIR := "res://assets/meshes/materials"


func _build_steel_textures() -> Dictionary:
	var sz := 256
	var img_alb := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var img_rgh := Image.create(sz, sz, false, Image.FORMAT_L8)
	var img_nrm := Image.create(sz, sz, false, Image.FORMAT_RGB8)

	var rng := RandomNumberGenerator.new()
	rng.seed = 4242

	# Precompute horizontal brushed-metal row streaks + subtle vertical panel grain
	var row_bias: PackedFloat32Array = []
	row_bias.resize(sz)
	for y in range(sz):
		row_bias[y] = rng.randf_range(-0.08, 0.08) + 0.035 * sin(float(y) * 0.45)

	var heights := PackedFloat32Array()
	heights.resize(sz * sz)

	for y in range(sz):
		var rb := row_bias[y] * 0.45
		for x in range(sz):
			var streak := 0.022 * sin(float(y) * 0.55) + 0.012 * cos(float(x) * 0.05 + float(y) * 0.25)
			var val := clampf(0.66 + rb + streak, 0.52, 0.80)
			img_alb.set_pixel(x, y, Color(val * 0.96, val * 0.99, val * 1.04, 1.0))

			var rgh := clampf(0.24 - rb * 0.55 + streak * 0.7, 0.14, 0.34)
			img_rgh.set_pixel(x, y, Color(rgh, rgh, rgh, 1.0))
			heights[y * sz + x] = val

	for y in range(sz):
		var ym := (y - 1 + sz) % sz
		var yp := (y + 1) % sz
		for x in range(sz):
			var xm := (x - 1 + sz) % sz
			var xp := (x + 1) % sz
			var dx := (heights[y * sz + xp] - heights[y * sz + xm]) * 2.2
			var dy := (heights[yp * sz + x] - heights[ym * sz + x]) * 2.2
			var n := Vector3(-dx, -dy, 1.0).normalized()
			img_nrm.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5, 1.0))

	var alb_path := "%s/steel_albedo.png" % MAT_DIR
	var rgh_path := "%s/steel_roughness.png" % MAT_DIR
	var nrm_path := "%s/steel_normal.png" % MAT_DIR
	img_alb.save_png(ProjectSettings.globalize_path(alb_path))
	img_rgh.save_png(ProjectSettings.globalize_path(rgh_path))
	img_nrm.save_png(ProjectSettings.globalize_path(nrm_path))

	return {
		"alb": ImageTexture.create_from_image(img_alb),
		"rgh": ImageTexture.create_from_image(img_rgh),
		"nrm": ImageTexture.create_from_image(img_nrm),
	}


func _make_steel_orb_mat(_tex: Dictionary) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "mat_steel_orb"
	m.albedo_color = Color(0.28, 0.31, 0.36, 1.0)
	m.metallic = 0.72
	m.metallic_specular = 0.78
	m.roughness = 0.24
	return m


func _make_capsule_metal_mat(_tex: Dictionary) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "mat_capsule_metal"
	m.albedo_color = Color(0.15, 0.17, 0.21, 1.0)
	m.metallic = 0.70
	m.metallic_specular = 0.65
	m.roughness = 0.30
	return m


func _make_incision_glow_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "mat_incision_glow"
	m.albedo_color = Color(0.08, 0.62, 0.22, 1.0)
	m.metallic = 0.10
	m.roughness = 0.18
	m.emission_enabled = true
	m.emission = Color(0.10, 0.78, 0.28, 1.0)
	m.emission_energy_multiplier = 4.2
	return m


func _add_tri_cw(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, u0: Vector2 = Vector2.ZERO, u1: Vector2 = Vector2.ZERO, u2: Vector2 = Vector2.ZERO) -> void:
	var geo := (p1 - p0).cross(p2 - p0)
	var navg := (n0 + n1 + n2)
	if geo.dot(navg) > 0.0:
		st.set_normal(n0); st.set_uv(u0); st.add_vertex(p0)
		st.set_normal(n2); st.set_uv(u2); st.add_vertex(p2)
		st.set_normal(n1); st.set_uv(u1); st.add_vertex(p1)
	else:
		st.set_normal(n0); st.set_uv(u0); st.add_vertex(p0)
		st.set_normal(n1); st.set_uv(u1); st.add_vertex(p1)
		st.set_normal(n2); st.set_uv(u2); st.add_vertex(p2)


func _add_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3, u0: Vector2 = Vector2.ZERO, u1: Vector2 = Vector2.ZERO, u2: Vector2 = Vector2.ZERO, u3: Vector2 = Vector2.ZERO) -> void:
	_add_tri_cw(st, p0, p1, p2, n0, n1, n2, u0, u1, u2)
	_add_tri_cw(st, p0, p2, p3, n0, n2, n3, u0, u2, u3)


func _seam_lat_at(phi: float, phase_off: float = 0.0) -> float:
	# Periodic stepped circuit-trace path around 0..TAU that meets seamlessly back up at TAU:
	# runs flat, steps UP, runs high, steps DOWN low, steps mid, etc.
	var u := fmod(phi + phase_off + TAU * 4.0, TAU) / TAU
	# 6-waypoint smooth-stepped path (values in degrees)
	var pts := [6.0, 6.0, 24.0, 24.0, -12.0, -12.0, 16.0, 16.0, -6.0, 6.0]
	var n := pts.size() - 1
	var pos := u * float(n)
	var idx := clampi(int(floor(pos)), 0, n - 1)
	var f := smoothstep(0.0, 1.0, pos - float(idx))
	return deg_to_rad(lerpf(pts[idx], pts[idx + 1], f))


func _is_cut_open(phi: float, num_cuts: int = 6, duty: float = 0.72, phase_off: float = 0.0) -> bool:
	var u := fmod((phi + phase_off) / TAU * float(num_cuts) + 10.0, 1.0)
	return u < duty


func _add_circuit_incision_orb(
	st_steel: SurfaceTool,
	st_glow: SurfaceTool,
	center: Vector3,
	rot: Basis,
	radius: float,
	num_cuts: int = 6,
	segs: int = 96,
	rings_per_half: int = 10,
	phase_off: float = 0.0
) -> void:
	# Smooth metallic sphere with stepped/jagged segmented inward incisions and recessed glowing core.
	var half_outer := deg_to_rad(9.5)
	var half_inner := deg_to_rad(5.0)
	var r_inner := radius * 0.85
	var r_core := radius * 0.89

	var pt_on_orb := func(phi: float, lat: float, r: float) -> Dictionary:
		var cl := cos(lat); var sl := sin(lat)
		var d := Vector3(cos(phi) * cl, sl, sin(phi) * cl).normalized()
		return {
			"p": center + rot * (d * r),
			"n": (rot * d).normalized(),
			"uv": Vector2(phi / TAU, (lat + PI * 0.5) / PI),
		}

	for s in range(segs):
		var phi0 := TAU * float(s) / float(segs)
		var phi1 := TAU * float(s + 1) / float(segs)
		var phi_mid := 0.5 * (phi0 + phi1)

		var l_c0 := _seam_lat_at(phi0, phase_off)
		var l_c1 := _seam_lat_at(phi1, phase_off)
		var cut_on := _is_cut_open(phi_mid, num_cuts, 0.72, phase_off)

		# Upper steel dome from (l_c + half_outer) up to +PI/2
		for i in range(rings_per_half):
			var t0 := float(i) / float(rings_per_half)
			var t1 := float(i + 1) / float(rings_per_half)
			var la0 := lerpf(l_c0 + half_outer, PI * 0.5, t0)
			var la1 := lerpf(l_c1 + half_outer, PI * 0.5, t0)
			var lb1 := lerpf(l_c1 + half_outer, PI * 0.5, t1)
			var lb0 := lerpf(l_c0 + half_outer, PI * 0.5, t1)
			var q0: Dictionary = pt_on_orb.call(phi0, la0, radius)
			var q1: Dictionary = pt_on_orb.call(phi1, la1, radius)
			var q2: Dictionary = pt_on_orb.call(phi1, lb1, radius)
			var q3: Dictionary = pt_on_orb.call(phi0, lb0, radius)
			_add_quad(st_steel, q0["p"], q1["p"], q2["p"], q3["p"], q0["n"], q1["n"], q2["n"], q3["n"], q0["uv"], q1["uv"], q2["uv"], q3["uv"])

		# Lower steel dome from -PI/2 up to (l_c - half_outer)
		for i in range(rings_per_half):
			var t0 := float(i) / float(rings_per_half)
			var t1 := float(i + 1) / float(rings_per_half)
			var la0 := lerpf(-PI * 0.5, l_c0 - half_outer, t0)
			var la1 := lerpf(-PI * 0.5, l_c1 - half_outer, t0)
			var lb1 := lerpf(-PI * 0.5, l_c1 - half_outer, t1)
			var lb0 := lerpf(-PI * 0.5, l_c0 - half_outer, t1)
			var q0: Dictionary = pt_on_orb.call(phi0, la0, radius)
			var q1: Dictionary = pt_on_orb.call(phi1, la1, radius)
			var q2: Dictionary = pt_on_orb.call(phi1, lb1, radius)
			var q3: Dictionary = pt_on_orb.call(phi0, lb0, radius)
			_add_quad(st_steel, q0["p"], q1["p"], q2["p"], q3["p"], q0["n"], q1["n"], q2["n"], q3["n"], q0["uv"], q1["uv"], q2["uv"], q3["uv"])

		if cut_on:
			# Carved inward steel bevel walls + recessed glowing dark-green core inside the incision
			var u0: Dictionary = pt_on_orb.call(phi0, l_c0 + half_inner, r_inner)
			var u1: Dictionary = pt_on_orb.call(phi1, l_c1 + half_inner, r_inner)
			var u2: Dictionary = pt_on_orb.call(phi1, l_c1 + half_outer, radius)
			var u3: Dictionary = pt_on_orb.call(phi0, l_c0 + half_outer, radius)
			_add_quad(st_steel, u0["p"], u1["p"], u2["p"], u3["p"], u0["n"], u1["n"], u2["n"], u3["n"], u0["uv"], u1["uv"], u2["uv"], u3["uv"])

			var d0: Dictionary = pt_on_orb.call(phi0, l_c0 - half_outer, radius)
			var d1: Dictionary = pt_on_orb.call(phi1, l_c1 - half_outer, radius)
			var d2: Dictionary = pt_on_orb.call(phi1, l_c1 - half_inner, r_inner)
			var d3: Dictionary = pt_on_orb.call(phi0, l_c0 - half_inner, r_inner)
			_add_quad(st_steel, d0["p"], d1["p"], d2["p"], d3["p"], d0["n"], d1["n"], d2["n"], d3["n"], d0["uv"], d1["uv"], d2["uv"], d3["uv"])

			var g0: Dictionary = pt_on_orb.call(phi0, l_c0 - half_inner * 1.1, r_core)
			var g1: Dictionary = pt_on_orb.call(phi1, l_c1 - half_inner * 1.1, r_core)
			var g2: Dictionary = pt_on_orb.call(phi1, l_c1 + half_inner * 1.1, r_core)
			var g3: Dictionary = pt_on_orb.call(phi0, l_c0 + half_inner * 1.1, r_core)
			_add_quad(st_glow, g0["p"], g1["p"], g2["p"], g3["p"], g0["n"], g1["n"], g2["n"], g3["n"], g0["uv"], g1["uv"], g2["uv"], g3["uv"])
		else:
			# Steel bridge separating smaller cuts (unbroken outer steel surface)
			var b0: Dictionary = pt_on_orb.call(phi0, l_c0 - half_outer, radius)
			var b1: Dictionary = pt_on_orb.call(phi1, l_c1 - half_outer, radius)
			var b2: Dictionary = pt_on_orb.call(phi1, l_c1 + half_outer, radius)
			var b3: Dictionary = pt_on_orb.call(phi0, l_c0 + half_outer, radius)
			_add_quad(st_steel, b0["p"], b1["p"], b2["p"], b3["p"], b0["n"], b1["n"], b2["n"], b3["n"], b0["uv"], b1["uv"], b2["uv"], b3["uv"])


func _add_rounded_tri_prism(st: SurfaceTool, y_bot: float, y_top: float, corner_r: float, bevel_r: float, segs_per_corner: int = 10) -> void:
	var pts: Array[Vector2] = []
	var norms: Array[Vector2] = []
	var corners := [deg_to_rad(90.0), deg_to_rad(210.0), deg_to_rad(330.0)]
	for c_idx in range(3):
		var c_ang: float = corners[c_idx]
		var center_2d := Vector2(cos(c_ang), sin(c_ang)) * corner_r
		var start_ang := c_ang - PI / 3.0
		var end_ang := c_ang + PI / 3.0
		for s in range(segs_per_corner + 1):
			var t := float(s) / float(segs_per_corner)
			var ang := lerpf(start_ang, end_ang, t)
			var n2 := Vector2(cos(ang), sin(ang))
			pts.append(center_2d + n2 * bevel_r)
			norms.append(n2)

	var n_pts := pts.size()
	for i in range(n_pts):
		var j := (i + 1) % n_pts
		var p0 := Vector3(pts[i].x, y_bot, pts[i].y)
		var p1 := Vector3(pts[j].x, y_bot, pts[j].y)
		var p2 := Vector3(pts[j].x, y_top, pts[j].y)
		var p3 := Vector3(pts[i].x, y_top, pts[i].y)
		var n0 := Vector3(norms[i].x, 0.0, norms[i].y).normalized()
		var n1 := Vector3(norms[j].x, 0.0, norms[j].y).normalized()
		var u0 := Vector2(float(i) / float(n_pts), 0.0)
		var u1 := Vector2(float(i + 1) / float(n_pts), 0.0)
		var u2 := Vector2(float(i + 1) / float(n_pts), 1.0)
		var u3 := Vector2(float(i) / float(n_pts), 1.0)
		_add_quad(st, p0, p1, p2, p3, n0, n1, n1, n0, u0, u1, u2, u3)

		var top_c := Vector3(0.0, y_top, 0.0)
		var bot_c := Vector3(0.0, y_bot, 0.0)
		_add_tri_cw(st, top_c, p3, p2, Vector3.UP, Vector3.UP, Vector3.UP, Vector2(0.5, 0.5), Vector2(pts[i].x + 0.5, pts[i].y + 0.5), Vector2(pts[j].x + 0.5, pts[j].y + 0.5))
		_add_tri_cw(st, bot_c, p0, p1, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector2(0.5, 0.5), Vector2(pts[i].x + 0.5, pts[i].y + 0.5), Vector2(pts[j].x + 0.5, pts[j].y + 0.5))


func _add_cylinder(st: SurfaceTool, y_bot: float, y_top: float, r_bot: float, r_top: float, segs: int = 24) -> void:
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var n0 := Vector3(cos(a0), 0.0, sin(a0)).normalized()
		var n1 := Vector3(cos(a1), 0.0, sin(a1)).normalized()
		var p0 := Vector3(n0.x * r_bot, y_bot, n0.z * r_bot)
		var p1 := Vector3(n1.x * r_bot, y_bot, n1.z * r_bot)
		var p2 := Vector3(n1.x * r_top, y_top, n1.z * r_top)
		var p3 := Vector3(n0.x * r_top, y_top, n0.z * r_top)
		_add_quad(st, p0, p1, p2, p3, n0, n1, n1, n0, Vector2(float(i) / float(segs), 0.0), Vector2(float(i + 1) / float(segs), 0.0), Vector2(float(i + 1) / float(segs), 1.0), Vector2(float(i) / float(segs), 1.0))
		_add_tri_cw(st, Vector3(0.0, y_top, 0.0), p3, p2, Vector3.UP, Vector3.UP, Vector3.UP)
		_add_tri_cw(st, Vector3(0.0, y_bot, 0.0), p0, p1, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN)


func _build_bomb_mesh(steel_mat: Material, incision_mat: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var tilt := Basis(Vector3(1.0, 0.0, 0.0), deg_to_rad(22.0)) * Basis(Vector3(0.0, 0.0, 1.0), deg_to_rad(-16.0))

	var st_steel := SurfaceTool.new()
	st_steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_glow := SurfaceTool.new()
	st_glow.begin(Mesh.PRIMITIVE_TRIANGLES)

	_add_circuit_incision_orb(st_steel, st_glow, Vector3.ZERO, tilt, 0.36, 6, 96, 10, 0.0)

	st_steel.commit(mesh)
	mesh.surface_set_name(0, "mat_steel_orb")
	mesh.surface_set_material(0, steel_mat)

	st_glow.commit(mesh)
	mesh.surface_set_name(1, "mat_incision_glow")
	mesh.surface_set_material(1, incision_mat)

	return mesh


func _build_cluster_mesh(steel_mat: Material, capsule_mat: Material, incision_mat: Material, livery_mat: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()

	# Surface 0: Complete triangular capsule frame with top & bottom triangular retaining plates
	# PLUS a central structural core spine and tapered cap nose so the middle is substantial and complete
	var st_frame := SurfaceTool.new()
	st_frame.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Central hexagonal/cylindrical core column in the middle
	_add_cylinder(st_frame, -0.25, 0.25, 0.135, 0.135, 24)
	# Top & bottom triangular capsule plates cradling the 3 orbs
	_add_rounded_tri_prism(st_frame, 0.175, 0.255, 0.225, 0.125, 10)
	_add_rounded_tri_prism(st_frame, -0.255, -0.175, 0.225, 0.125, 10)
	# Top nose cap on the triangular capsule
	_add_cylinder(st_frame, 0.255, 0.305, 0.145, 0.085, 24)
	# Three vertical triangular spine ribs between the orbs
	_add_rounded_tri_prism(st_frame, -0.175, 0.175, 0.115, 0.085, 8)
	st_frame.commit(mesh)
	mesh.surface_set_name(0, "mat_capsule_metal")
	mesh.surface_set_material(0, capsule_mat)

	# Surface 1: Team-colored central collar ring & cap trim
	var st_liv := SurfaceTool.new()
	st_liv.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_cylinder(st_liv, -0.035, 0.035, 0.158, 0.158, 24)
	_add_rounded_tri_prism(st_liv, 0.205, 0.225, 0.232, 0.130, 10)
	st_liv.commit(mesh)
	mesh.surface_set_name(1, "mat_0_livery")
	mesh.surface_set_material(1, livery_mat)

	# Surface 2 & 3: Three smaller brushed-steel round bombs slotted into the 3 corners,
	# each with smaller stepped inward incisions and dark green glowing from inside the cuts
	var st_orbs := SurfaceTool.new()
	st_orbs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_incisions := SurfaceTool.new()
	st_incisions.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Also add a subtle glowing central energy core seam in the middle column
	_add_cylinder(st_incisions, -0.16, 0.16, 0.140, 0.140, 18)

	var slot_r := 0.22
	var orb_r := 0.178
	var corners := [deg_to_rad(90.0), deg_to_rad(210.0), deg_to_rad(330.0)]
	for idx in range(corners.size()):
		var c_ang: float = corners[idx]
		var orb_c := Vector3(cos(c_ang) * slot_r, 0.0, sin(c_ang) * slot_r)
		var out_axis := Vector3(-sin(c_ang), 0.0, cos(c_ang)).normalized()
		var seam_rot := Basis(out_axis, deg_to_rad(38.0))
		_add_circuit_incision_orb(st_orbs, st_incisions, orb_c, seam_rot, orb_r, 5, 72, 8, float(idx) * 1.1)

	st_orbs.commit(mesh)
	mesh.surface_set_name(2, "mat_steel_orb")
	mesh.surface_set_material(2, steel_mat)

	st_incisions.commit(mesh)
	mesh.surface_set_name(3, "mat_incision_glow")
	mesh.surface_set_material(3, incision_mat)

	return mesh


func _initialize() -> void:
	var tex := _build_steel_textures()
	var steel_mat := _make_steel_orb_mat(tex)
	var capsule_mat := _make_capsule_metal_mat(tex)
	var incision_mat := _make_incision_glow_mat()
	var livery_mat := load("%s/mat_0_livery.tres" % MAT_DIR) as Material

	var bomb_mesh := _build_bomb_mesh(steel_mat, incision_mat)
	var err_b := ResourceSaver.save(bomb_mesh, "res://assets/meshes/shell.tres")

	var cluster_mesh := _build_cluster_mesh(steel_mat, capsule_mat, incision_mat, livery_mat)
	var err_c := ResourceSaver.save(cluster_mesh, "res://assets/meshes/cluster.tres")

	print("[BOMB_CLUSTER_MESH] shell.tres err=%d surfaces=%d | cluster.tres err=%d surfaces=%d" % [
		err_b, bomb_mesh.get_surface_count(), err_c, cluster_mesh.get_surface_count()
	])
	quit(0)
