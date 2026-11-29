extends SceneTree

func _initialize() -> void:
	var livery_mat: Material = load("res://assets/meshes/materials/mat_0_livery.tres") as Material
	var white_mat := StandardMaterial3D.new()
	white_mat.resource_name = "mat_white_pill"
	white_mat.albedo_color = Color(0.95, 0.96, 0.98, 1.0)
	white_mat.metallic = 0.08
	white_mat.roughness = 0.22
	white_mat.clearcoat_enabled = true
	white_mat.clearcoat = 0.35
	white_mat.clearcoat_roughness = 0.18

	var mesh := ArrayMesh.new()
	var tilt := Basis(Vector3(0.0, 0.0, 1.0), deg_to_rad(-28.0))
	var offset := Vector3(0.0, 0.36, 0.0)

	# Build a smooth capsule (radius 0.24, total height 0.92: cyl half-h 0.22, caps 0.24)
	var r := 0.24
	var half_cyl := 0.22
	var segs := 28
	var rings := 10

	var st_top := SurfaceTool.new()
	st_top.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_bot := SurfaceTool.new()
	st_bot.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Helper to add a quad (a, b, c, d) in CCW order
	var add_quad := func(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3) -> void:
		st.set_normal(tilt * n0); st.add_vertex(tilt * p0 + offset)
		st.set_normal(tilt * n1); st.add_vertex(tilt * p1 + offset)
		st.set_normal(tilt * n2); st.add_vertex(tilt * p2 + offset)
		st.set_normal(tilt * n0); st.add_vertex(tilt * p0 + offset)
		st.set_normal(tilt * n2); st.add_vertex(tilt * p2 + offset)
		st.set_normal(tilt * n3); st.add_vertex(tilt * p3 + offset)

	# Upper cylinder (y: 0 -> +half_cyl) + upper hemisphere
	for s in range(segs):
		var a0 := TAU * float(s) / float(segs)
		var a1 := TAU * float(s + 1) / float(segs)
		var n0 := Vector3(cos(a0), 0.0, sin(a0))
		var n1 := Vector3(cos(a1), 0.0, sin(a1))
		# Top cylinder
		add_quad.call(st_top,
			Vector3(n0.x * r, 0.0, n0.z * r),
			Vector3(n1.x * r, 0.0, n1.z * r),
			Vector3(n1.x * r, half_cyl, n1.z * r),
			Vector3(n0.x * r, half_cyl, n0.z * r),
			n0, n1, n1, n0)
		# Bottom cylinder
		add_quad.call(st_bot,
			Vector3(n0.x * r, -half_cyl, n0.z * r),
			Vector3(n1.x * r, -half_cyl, n1.z * r),
			Vector3(n1.x * r, 0.0, n1.z * r),
			Vector3(n0.x * r, 0.0, n0.z * r),
			n0, n1, n1, n0)

		# Hemispheres
		for k in range(rings):
			var lat0 := (PI * 0.5) * float(k) / float(rings)
			var lat1 := (PI * 0.5) * float(k + 1) / float(rings)
			var c0 := cos(lat0); var s0 := sin(lat0)
			var c1 := cos(lat1); var s1 := sin(lat1)

			# Top hemisphere
			var tp0 := Vector3(cos(a0) * c0 * r, half_cyl + s0 * r, sin(a0) * c0 * r)
			var tp1 := Vector3(cos(a1) * c0 * r, half_cyl + s0 * r, sin(a1) * c0 * r)
			var tp2 := Vector3(cos(a1) * c1 * r, half_cyl + s1 * r, sin(a1) * c1 * r)
			var tp3 := Vector3(cos(a0) * c1 * r, half_cyl + s1 * r, sin(a0) * c1 * r)
			var tn0 := Vector3(cos(a0) * c0, s0, sin(a0) * c0).normalized()
			var tn1 := Vector3(cos(a1) * c0, s0, sin(a1) * c0).normalized()
			var tn2 := Vector3(cos(a1) * c1, s1, sin(a1) * c1).normalized()
			var tn3 := Vector3(cos(a0) * c1, s1, sin(a0) * c1).normalized()
			add_quad.call(st_top, tp0, tp1, tp2, tp3, tn0, tn1, tn2, tn3)

			# Bottom hemisphere
			var bp0 := Vector3(cos(a0) * c1 * r, -half_cyl - s1 * r, sin(a0) * c1 * r)
			var bp1 := Vector3(cos(a1) * c1 * r, -half_cyl - s1 * r, sin(a1) * c1 * r)
			var bp2 := Vector3(cos(a1) * c0 * r, -half_cyl - s0 * r, sin(a1) * c0 * r)
			var bp3 := Vector3(cos(a0) * c0 * r, -half_cyl - s0 * r, sin(a0) * c0 * r)
			var bn0 := Vector3(cos(a0) * c1, -s1, sin(a0) * c1).normalized()
			var bn1 := Vector3(cos(a1) * c1, -s1, sin(a1) * c1).normalized()
			var bn2 := Vector3(cos(a1) * c0, -s0, sin(a1) * c0).normalized()
			var bn3 := Vector3(cos(a0) * c0, -s0, sin(a0) * c0).normalized()
			add_quad.call(st_bot, bp0, bp1, bp2, bp3, bn0, bn1, bn2, bn3)

	st_top.commit(mesh)
	mesh.surface_set_name(0, "mat_0_livery")
	mesh.surface_set_material(0, livery_mat)

	st_bot.commit(mesh)
	mesh.surface_set_name(1, "mat_white_pill")
	mesh.surface_set_material(1, white_mat)

	var err := ResourceSaver.save(mesh, "res://assets/meshes/virus.tres")
	print("[VIRUS_MESH] Saved virus.tres err=%d surfaces=%d" % [err, mesh.get_surface_count()])
	quit(0)
