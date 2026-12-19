extends SceneTree

## Converts fallback .obj files in res://assets/meshes/obj/ AND procedurally builds
## high-detail hard-surface sci-fi military ArrayMesh .tres files in res://assets/meshes/
## with linked PBR StandardMaterial3D surfaces and verified outward CW winding.

const OBJ_DIR := "res://assets/meshes/obj"
const OUT_DIR := "res://assets/meshes"
const MAT_DIR := "res://assets/meshes/materials"

const MAT_ORDER := [
	"mat_0_livery",
	"mat_1_gunmetal",
	"mat_2_titanium",
	"mat_3_emissive",
	"mat_4_hazard",
	"mat_5_ceramic",
]

var _mat_cache: Dictionary = {}
var _sts: Dictionary = {}


func _init() -> void:
	for mname in MAT_ORDER:
		var mpath := "%s/%s.tres" % [MAT_DIR, mname]
		var mat := ResourceLoader.load(mpath)
		if mat == null:
			push_error("Missing material: " + mpath)
			quit(1)
			return
		_mat_cache[mname] = mat

	var upgraded_builders := {
		"core_ironworks": Callable(self, "_build_core_ironworks"),
		"core_ironworks_spinner": Callable(self, "_build_core_ironworks_spinner"),
		"core_ironworks_piston": Callable(self, "_build_core_ironworks_piston"),
		"core_biosphere": Callable(self, "_build_core_biosphere"),
		"core_biosphere_spinner": Callable(self, "_build_core_biosphere_spinner"),
		"core_biosphere_piston": Callable(self, "_build_core_biosphere_piston"),
		"core_aetherium": Callable(self, "_build_core_aetherium"),
		"core_aetherium_spinner": Callable(self, "_build_core_aetherium_spinner"),
		"core_aetherium_piston": Callable(self, "_build_core_aetherium_piston"),
		"core_rustbelt": Callable(self, "_build_core_rustbelt"),
		"core_rustbelt_spinner": Callable(self, "_build_core_rustbelt_spinner"),
		"core_rustbelt_piston": Callable(self, "_build_core_rustbelt_piston"),
		"hub": Callable(self, "_build_hub"),
		"hub_spinner": Callable(self, "_build_hub_spinner"),
		"tower": Callable(self, "_build_tower"),
		"tower_spinner": Callable(self, "_build_tower_spinner"),
		"thumper": Callable(self, "_build_thumper"),
		"thumper_piston": Callable(self, "_build_thumper_piston"),
		"flak": Callable(self, "_build_flak"),
		"flak_turret": Callable(self, "_build_flak_turret"),
		"shield": Callable(self, "_build_shield"),
		"shield_spinner": Callable(self, "_build_shield_spinner"),
		"repair": Callable(self, "_build_repair"),
		"repair_spinner": Callable(self, "_build_repair_spinner"),
		"bridge": Callable(self, "_build_bridge"),
		"collector": Callable(self, "_build_collector"),
		"collector_piston": Callable(self, "_build_collector_piston"),
		"collector_spinner": Callable(self, "_build_collector_spinner"),
		"collector_geothermal": Callable(self, "_build_collector_geothermal"),
		"collector_geothermal_piston": Callable(self, "_build_collector_geothermal_piston"),
		"collector_geothermal_spinner": Callable(self, "_build_collector_geothermal_spinner"),
		"pylon": Callable(self, "_build_pylon"),
		"pylon_spinner": Callable(self, "_build_pylon_spinner"),
		"capacitor": Callable(self, "_build_capacitor"),
		"cannon": Callable(self, "_build_cannon"),
		"cannon_turret": Callable(self, "_build_cannon_turret"),
		"mortar_hub": Callable(self, "_build_mortar_hub"),
		"mortar_hub_turret": Callable(self, "_build_mortar_hub_turret"),
		"spike": Callable(self, "_build_spike"),
		"flare": Callable(self, "_build_flare"),
		"missile": Callable(self, "_build_missile"),
		"bunker_buster": Callable(self, "_build_bunker_buster"),
		"mine": Callable(self, "_build_mine"),
		"crawler": Callable(self, "_build_crawler"),
	}

	# Skip custom-built meshes owned by dedicated scripts
	var skip_obj := {
		"shell": true,
		"cluster": true,
		"virus": true,
	}

	var count_obj := 0
	var dir := DirAccess.open(OBJ_DIR)
	if dir != null:
		var files: PackedStringArray = dir.get_files()
		for fname in files:
			if not fname.ends_with(".obj"):
				continue
			var base_name := fname.get_basename()
			if upgraded_builders.has(base_name) or skip_obj.has(base_name):
				continue
			var obj_path := "%s/%s" % [OBJ_DIR, fname]
			var out_path := "%s/%s.tres" % [OUT_DIR, base_name]
			var am := _parse_obj_to_array_mesh(obj_path)
			if am == null or am.get_surface_count() == 0:
				push_error("Failed to build ArrayMesh from " + obj_path)
				quit(1)
				return
			var err := ResourceSaver.save(am, out_path)
			if err != OK:
				push_error("Failed saving %s (err=%d)" % [out_path, err])
				quit(1)
				return
			count_obj += 1

	var count_proc := 0
	for base_name in upgraded_builders.keys():
		_begin_mesh()
		var fn: Callable = upgraded_builders[base_name]
		fn.call()
		var am := _commit_mesh()
		if am == null or am.get_surface_count() == 0:
			push_error("Failed procedural build for " + base_name)
			quit(1)
			return
		var out_path := "%s/%s.tres" % [OUT_DIR, base_name]
		var err := ResourceSaver.save(am, out_path)
		if err != OK:
			push_error("Failed saving %s (err=%d)" % [out_path, err])
			quit(1)
			return
		var tris := 0
		for s in range(am.get_surface_count()):
			var arr := am.surface_get_arrays(s)
			var idx_var = arr[Mesh.ARRAY_INDEX]
			if idx_var != null and (idx_var as PackedInt32Array).size() > 0:
				tris += (idx_var as PackedInt32Array).size() / 3
			else:
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				tris += verts.size() / 3
		print("[MESH] %-16s tris=%5d surfaces=%d" % [base_name, tris, am.get_surface_count()])
		count_proc += 1

	print("Built %d procedural hard-surface + %d fallback OBJ ArrayMesh .tres files in %s" % [count_proc, count_obj, OUT_DIR])
	quit(0)


# =============================================================================
# SURFACE TOOL & HARD-SURFACE GEOMETRY PRIMITIVES (VERIFIED OUTWARD CW WINDING)
# =============================================================================

func _begin_mesh() -> void:
	_sts.clear()
	for mname in MAT_ORDER:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_sts[mname] = st


func _commit_mesh() -> ArrayMesh:
	var am := ArrayMesh.new()
	var surf_idx := 0
	for mname in MAT_ORDER:
		var st: SurfaceTool = _sts[mname]
		var tmp := st.commit()
		if tmp == null or tmp.get_surface_count() == 0:
			continue
		var arr := tmp.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_name(surf_idx, mname)
		am.surface_set_material(surf_idx, _mat_cache[mname])
		surf_idx += 1
	return am


func _tri(mname: String, p0: Vector3, p1: Vector3, p2: Vector3, n0: Vector3, n1: Vector3, n2: Vector3) -> void:
	var st: SurfaceTool = _sts[mname]
	var geo := (p1 - p0).cross(p2 - p0)
	if geo.length_squared() < 1e-12:
		return
	var navg := n0 + n1 + n2
	if geo.dot(navg) > 0.0:
		st.set_normal(n0); st.add_vertex(p0)
		st.set_normal(n2); st.add_vertex(p2)
		st.set_normal(n1); st.add_vertex(p1)
	else:
		st.set_normal(n0); st.add_vertex(p0)
		st.set_normal(n1); st.add_vertex(p1)
		st.set_normal(n2); st.add_vertex(p2)


func _tri_flat(mname: String, p0: Vector3, p1: Vector3, p2: Vector3, hint_n: Vector3) -> void:
	var n := (p1 - p0).cross(p2 - p0)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	if n.dot(hint_n) < 0.0:
		n = -n
	_tri(mname, p0, p1, p2, n, n, n)


func _quad(mname: String, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3) -> void:
	_tri(mname, p0, p1, p2, n0, n1, n2)
	_tri(mname, p0, p2, p3, n0, n2, n3)


func _quad_flat(mname: String, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, hint_n: Vector3) -> void:
	var n := (p1 - p0).cross(p2 - p0)
	if n.length_squared() < 1e-12:
		n = (p2 - p0).cross(p3 - p0)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	if n.dot(hint_n) < 0.0:
		n = -n
	_tri(mname, p0, p1, p2, n, n, n)
	_tri(mname, p0, p2, p3, n, n, n)


## Multi-profile lofted prism/cylinder with optional flat (hard-surface) or smooth normals.
## profile: Array of Vector2(radius, y) ordered from bottom to top.
func _add_lathe(mname: String, center: Vector3, profile: Array, segs: int, rot_y: float = 0.0,
		smooth: bool = false, cap_bot: bool = true, cap_top: bool = true) -> void:
	var n_prof := profile.size()
	if n_prof < 2 or segs < 3:
		return
	var rings: Array = []
	for p in profile:
		var r: float = p.x
		var y: float = p.y
		var ring: Array[Vector3] = []
		for s in range(segs):
			var a := rot_y + TAU * float(s) / float(segs)
			ring.append(center + Vector3(cos(a) * r, y, sin(a) * r))
		rings.append(ring)

	for i in range(n_prof - 1):
		var r0: float = profile[i].x
		var y0: float = profile[i].y
		var r1: float = profile[i + 1].x
		var y1: float = profile[i + 1].y
		var dr := r1 - r0
		var dy := y1 - y0
		var slope_len := sqrt(dr * dr + dy * dy)
		if slope_len < 1e-6:
			continue
		var ny := -dr / slope_len
		var nr := dy / slope_len
		var ring0: Array = rings[i]
		var ring1: Array = rings[i + 1]
		for s in range(segs):
			var sn := (s + 1) % segs
			var p0: Vector3 = ring0[s]
			var p1: Vector3 = ring0[sn]
			var p2: Vector3 = ring1[sn]
			var p3: Vector3 = ring1[s]
			var a0 := rot_y + TAU * float(s) / float(segs)
			var a1 := rot_y + TAU * float(sn) / float(segs)
			if smooth:
				var vn0 := Vector3(cos(a0) * nr, ny, sin(a0) * nr).normalized()
				var vn1 := Vector3(cos(a1) * nr, ny, sin(a1) * nr).normalized()
				_quad(mname, p0, p1, p2, p3, vn0, vn1, vn1, vn0)
			else:
				var amid := rot_y + TAU * (float(s) + 0.5) / float(segs)
				var hn := Vector3(cos(amid) * nr, ny, sin(amid) * nr).normalized()
				_quad_flat(mname, p0, p1, p2, p3, hn)

	if cap_bot and profile[0].x > 1e-4:
		var bc := center + Vector3(0.0, profile[0].y, 0.0)
		var ring_b: Array = rings[0]
		for s in range(segs):
			var sn := (s + 1) % segs
			_tri(mname, bc, ring_b[s], ring_b[sn], Vector3.DOWN, Vector3.DOWN, Vector3.DOWN)
	if cap_top and profile[n_prof - 1].x > 1e-4:
		var tc := center + Vector3(0.0, profile[n_prof - 1].y, 0.0)
		var ring_t: Array = rings[n_prof - 1]
		for s in range(segs):
			var sn := (s + 1) % segs
			_tri(mname, tc, ring_t[sn], ring_t[s], Vector3.UP, Vector3.UP, Vector3.UP)


## Chamfered polygonal armor tier (crisp sci-fi hard-surface silhouette).
func _add_chamfered_prism(mname: String, center: Vector3, r_bot: float, r_top: float,
		y_bot: float, y_top: float, sides: int, bevel_h: float = 0.04, bevel_r: float = 0.04,
		rot_y: float = 0.0, smooth: bool = false) -> void:
	var h := y_top - y_bot
	var bh := minf(bevel_h, h * 0.35)
	var profile := [
		Vector2(maxf(0.01, r_bot - bevel_r), y_bot),
		Vector2(r_bot, y_bot + bh),
		Vector2(r_top, y_top - bh),
		Vector2(maxf(0.01, r_top - bevel_r), y_top),
	]
	_add_lathe(mname, center, profile, sides, rot_y, smooth, true, true)


## Hollow annular ring band (armored collars, glowing recessed plasma trenches).
func _add_ring_band(mname: String, center: Vector3, r_in: float, r_out: float,
		y_bot: float, y_top: float, segs: int, rot_y: float = 0.0, smooth: bool = false) -> void:
	for s in range(segs):
		var sn := (s + 1) % segs
		var a0 := rot_y + TAU * float(s) / float(segs)
		var a1 := rot_y + TAU * float(sn) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var bo0 := center + Vector3(c0 * r_out, y_bot, s0 * r_out)
		var bo1 := center + Vector3(c1 * r_out, y_bot, s1 * r_out)
		var to0 := center + Vector3(c0 * r_out, y_top, s0 * r_out)
		var to1 := center + Vector3(c1 * r_out, y_top, s1 * r_out)
		var bi0 := center + Vector3(c0 * r_in, y_bot, s0 * r_in)
		var bi1 := center + Vector3(c1 * r_in, y_bot, s1 * r_in)
		var ti0 := center + Vector3(c0 * r_in, y_top, s0 * r_in)
		var ti1 := center + Vector3(c1 * r_in, y_top, s1 * r_in)

		if smooth:
			var no0 := Vector3(c0, 0.0, s0)
			var no1 := Vector3(c1, 0.0, s1)
			_quad(mname, bo0, bo1, to1, to0, no0, no1, no1, no0)
			_quad(mname, bi1, bi0, ti0, ti1, -no1, -no0, -no0, -no1)
		else:
			var amid := rot_y + TAU * (float(s) + 0.5) / float(segs)
			var nm := Vector3(cos(amid), 0.0, sin(amid))
			_quad_flat(mname, bo0, bo1, to1, to0, nm)
			_quad_flat(mname, bi1, bi0, ti0, ti1, -nm)
		_quad(mname, ti0, to0, to1, ti1, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP)
		_quad(mname, bo0, bi0, bi1, bo1, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN)


## Oriented box (optionally tapered on top) with crisp flat face normals.
func _add_box(mname: String, xform: Transform3D, size: Vector3, top_scale: Vector2 = Vector2.ONE) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var tx := hx * top_scale.x
	var tz := hz * top_scale.y
	var v := [
		xform * Vector3(-hx, -hy, -hz), # 0
		xform * Vector3( hx, -hy, -hz), # 1
		xform * Vector3( hx, -hy,  hz), # 2
		xform * Vector3(-hx, -hy,  hz), # 3
		xform * Vector3(-tx,  hy, -tz), # 4
		xform * Vector3( tx,  hy, -tz), # 5
		xform * Vector3( tx,  hy,  tz), # 6
		xform * Vector3(-tx,  hy,  tz), # 7
	]
	var c := xform.origin
	var faces := [
		[0, 1, 2, 3], # -Y
		[4, 7, 6, 5], # +Y
		[0, 4, 5, 1], # -Z
		[2, 6, 7, 3], # +Z
		[0, 3, 7, 4], # -X
		[1, 5, 6, 2], # +X
	]
	for f in faces:
		var p0: Vector3 = v[f[0]]
		var p1: Vector3 = v[f[1]]
		var p2: Vector3 = v[f[2]]
		var p3: Vector3 = v[f[3]]
		var fc := (p0 + p1 + p2 + p3) * 0.25
		_quad_flat(mname, p0, p1, p2, p3, (fc - c).normalized())


## Beveled/chamfered military armor block (great for turrets, pods, buttresses, legs).
func _add_bevel_box(mname: String, xform: Transform3D, size: Vector3, bevel: float = 0.04) -> void:
	var b := minf(bevel, minf(size.x, minf(size.y, size.z)) * 0.28)
	var mid_h := maxf(0.005, size.y - 2.0 * b)
	var sx := maxf(0.2, (size.x - 2.0 * b) / maxf(0.001, size.x))
	var sz := maxf(0.2, (size.z - 2.0 * b) / maxf(0.001, size.z))
	# Middle full-width band
	_add_box(mname, xform, Vector3(size.x, mid_h, size.z), Vector2.ONE)
	# Top bevel cap
	var top_xf := xform * Transform3D(Basis.IDENTITY, Vector3(0.0, (mid_h + b) * 0.5, 0.0))
	_add_box(mname, top_xf, Vector3(size.x, b, size.z), Vector2(sx, sz))
	# Bottom bevel cap (flipped)
	var bot_xf := xform * Transform3D(Basis(Vector3.RIGHT, PI), Vector3(0.0, -(mid_h + b) * 0.5, 0.0))
	_add_box(mname, bot_xf, Vector3(size.x, b, size.z), Vector2(sx, sz))


## Smooth torus (glowing reactor rings, Tesla coils, armor collars).
func _add_torus(mname: String, center: Vector3, major_r: float, minor_r: float,
		segs: int = 24, tube_segs: int = 10, rot: Basis = Basis.IDENTITY) -> void:
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		for j in range(tube_segs):
			var b0 := TAU * float(j) / float(tube_segs)
			var b1 := TAU * float(j + 1) / float(tube_segs)
			var cb0 := cos(b0); var sb0 := sin(b0)
			var cb1 := cos(b1); var sb1 := sin(b1)
			var p00 := center + rot * Vector3((major_r + minor_r * cb0) * c0, minor_r * sb0, (major_r + minor_r * cb0) * s0)
			var p10 := center + rot * Vector3((major_r + minor_r * cb0) * c1, minor_r * sb0, (major_r + minor_r * cb0) * s1)
			var p11 := center + rot * Vector3((major_r + minor_r * cb1) * c1, minor_r * sb1, (major_r + minor_r * cb1) * s1)
			var p01 := center + rot * Vector3((major_r + minor_r * cb1) * c0, minor_r * sb1, (major_r + minor_r * cb1) * s0)
			var n00 := (rot * Vector3(cb0 * c0, sb0, cb0 * s0)).normalized()
			var n10 := (rot * Vector3(cb0 * c1, sb0, cb0 * s1)).normalized()
			var n11 := (rot * Vector3(cb1 * c1, sb1, cb1 * s1)).normalized()
			var n01 := (rot * Vector3(cb1 * c0, sb1, cb1 * s0)).normalized()
			_quad(mname, p00, p10, p11, p01, n00, n10, n11, n01)


## Smooth sphere / dome / ogive cap.
func _add_dome(mname: String, center: Vector3, radius: float, y_scale: float = 1.0,
		segs: int = 20, rings: int = 8, lat_min: float = 0.0, lat_max: float = PI * 0.5) -> void:
	for i in range(rings):
		var la0 := lerpf(lat_min, lat_max, float(i) / float(rings))
		var la1 := lerpf(lat_min, lat_max, float(i + 1) / float(rings))
		var cl0 := cos(la0); var sl0 := sin(la0)
		var cl1 := cos(la1); var sl1 := sin(la1)
		for s in range(segs):
			var a0 := TAU * float(s) / float(segs)
			var a1 := TAU * float(s + 1) / float(segs)
			var p0 := center + Vector3(cos(a0) * cl0 * radius, sl0 * radius * y_scale, sin(a0) * cl0 * radius)
			var p1 := center + Vector3(cos(a1) * cl0 * radius, sl0 * radius * y_scale, sin(a1) * cl0 * radius)
			var p2 := center + Vector3(cos(a1) * cl1 * radius, sl1 * radius * y_scale, sin(a1) * cl1 * radius)
			var p3 := center + Vector3(cos(a0) * cl1 * radius, sl1 * radius * y_scale, sin(a0) * cl1 * radius)
			var n0 := Vector3(cos(a0) * cl0, sl0 / maxf(0.15, y_scale), sin(a0) * cl0).normalized()
			var n1 := Vector3(cos(a1) * cl0, sl0 / maxf(0.15, y_scale), sin(a1) * cl0).normalized()
			var n2 := Vector3(cos(a1) * cl1, sl1 / maxf(0.15, y_scale), sin(a1) * cl1).normalized()
			var n3 := Vector3(cos(a0) * cl1, sl1 / maxf(0.15, y_scale), sin(a0) * cl1).normalized()
			_quad(mname, p0, p1, p2, p3, n0, n1, n2, n3)


## Oriented strut / piston / barrel / truss member connecting p0 -> p1.
func _add_strut(mname: String, p0: Vector3, p1: Vector3, r0: float, r1: float,
		sides: int = 8, smooth: bool = true) -> void:
	var axis := p1 - p0
	var length := axis.length()
	if length < 1e-5:
		return
	var dir := axis / length
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var right := dir.cross(up_ref).normalized()
	var fwd := right.cross(dir).normalized()
	var b := Basis(right, dir, fwd)
	var xf := Transform3D(b, p0)

	var ring0: Array[Vector3] = []
	var ring1: Array[Vector3] = []
	for s in range(sides):
		var a := TAU * float(s) / float(sides)
		var ca := cos(a); var sa := sin(a)
		ring0.append(xf * Vector3(ca * r0, 0.0, sa * r0))
		ring1.append(xf * Vector3(ca * r1, length, sa * r1))

	for s in range(sides):
		var sn := (s + 1) % sides
		var a0 := TAU * float(s) / float(sides)
		var a1 := TAU * float(sn) / float(sides)
		if smooth:
			var n0 := (b * Vector3(cos(a0), 0.0, sin(a0))).normalized()
			var n1 := (b * Vector3(cos(a1), 0.0, sin(a1))).normalized()
			_quad(mname, ring0[s], ring0[sn], ring1[sn], ring1[s], n0, n1, n1, n0)
		else:
			var amid := TAU * (float(s) + 0.5) / float(sides)
			var nm := (b * Vector3(cos(amid), 0.0, sin(amid))).normalized()
			_quad_flat(mname, ring0[s], ring0[sn], ring1[sn], ring1[s], nm)
		_tri(mname, p0, ring0[s], ring0[sn], -dir, -dir, -dir)
		_tri(mname, p1, ring1[sn], ring1[s], dir, dir, dir)


## Swept trapezoid armor fin / wing / buttress blade in local space (extends +X, height along Y).
func _add_fin(mname: String, xform: Transform3D, span_x: float, y_root0: float, y_root1: float,
		y_tip0: float, y_tip1: float, thick: float) -> void:
	var ht := thick * 0.5
	var p := [
		xform * Vector3(0.0,    y_root0, -ht), # 0
		xform * Vector3(span_x, y_tip0,  -ht), # 1
		xform * Vector3(span_x, y_tip1,  -ht), # 2
		xform * Vector3(0.0,    y_root1, -ht), # 3
		xform * Vector3(0.0,    y_root0,  ht), # 4
		xform * Vector3(span_x, y_tip0,   ht), # 5
		xform * Vector3(span_x, y_tip1,   ht), # 6
		xform * Vector3(0.0,    y_root1,  ht), # 7
	]
	var c := Vector3.ZERO
	for v in p:
		c += v
	c /= 8.0
	var faces := [
		[0, 3, 2, 1],
		[4, 5, 6, 7],
		[0, 1, 5, 4],
		[3, 7, 6, 2],
		[1, 2, 6, 5],
		[0, 4, 7, 3],
	]
	for f in faces:
		var q0: Vector3 = p[f[0]]
		var q1: Vector3 = p[f[1]]
		var q2: Vector3 = p[f[2]]
		var q3: Vector3 = p[f[3]]
		_quad_flat(mname, q0, q1, q2, q3, ((q0 + q1 + q2 + q3) * 0.25 - c).normalized())


## Reusable floodlamp housing pod pointing radially outward at angle yaw_rad.
func _add_floodlamp_pod(pos: Vector3, yaw_rad: float, scale_k: float = 1.0) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw_rad), pos)
	_add_bevel_box("mat_1_gunmetal", xf, Vector3(0.28, 0.20, 0.34) * scale_k, 0.03 * scale_k)
	var hood_xf := xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.06 * scale_k, 0.06 * scale_k))
	_add_box("mat_5_ceramic", hood_xf, Vector3(0.30, 0.07, 0.30) * scale_k, Vector2(0.85, 0.9))
	var lens_xf := xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -0.01 * scale_k, 0.16 * scale_k))
	_add_box("mat_3_emissive", lens_xf, Vector3(0.20, 0.11, 0.05) * scale_k)


# =============================================================================
# 1. FOUR FACTION COMMAND CORES (HERO STRUCTURES)
# =============================================================================

func _build_core_ironworks() -> void:
	# Heavy fortified octagonal bastion (footprint R<=1.78, H~1.72)
	var oct_rot := PI / 8.0
	# Grounded armored foundation skirt
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.66, 1.54, -0.06, 0.24, 8, 0.05, 0.05, oct_rot)
	# Heavy livery lower armor terrace
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 1.48, 1.32, 0.20, 0.56, 8, 0.06, 0.06, oct_rot)
	# Recessed glowing perimeter energy trench + titanium guard collar + segmented gunmetal cleats
	_add_ring_band("mat_3_emissive", Vector3.ZERO, 1.14, 1.25, 0.54, 0.61, 16, oct_rot, true)
	_add_ring_band("mat_2_titanium", Vector3.ZERO, 1.25, 1.35, 0.52, 0.64, 8, oct_rot, false)
	for k in range(8):
		var c_ang := float(k) * (TAU / 8.0) + oct_rot
		var c_xf := Transform3D(Basis(Vector3.UP, c_ang), Vector3(sin(c_ang) * 1.19, 0.59, cos(c_ang) * 1.19))
		_add_box("mat_1_gunmetal", c_xf, Vector3(0.14, 0.08, 0.20))
	# Sculpted ceramic citadel upper tier
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 1.12, 0.92, 0.58, 0.98, 8, 0.06, 0.06, oct_rot)
	# Upper armored containment collar around recessed reactor dome
	_add_ring_band("mat_1_gunmetal", Vector3.ZERO, 0.60, 0.88, 0.94, 1.14, 8, oct_rot, false)
	_add_ring_band("mat_0_livery", Vector3.ZERO, 0.66, 0.84, 1.10, 1.20, 8, oct_rot, false)
	# Recessed glowing plasma reactor core dome framed by dark gunmetal containment cage
	_add_dome("mat_3_emissive", Vector3(0.0, 0.96, 0.0), 0.54, 0.72, 24, 8, 0.0, PI * 0.5)
	_add_torus("mat_1_gunmetal", Vector3(0.0, 1.14, 0.0), 0.50, 0.042, 20, 6)
	_add_torus("mat_1_gunmetal", Vector3(0.0, 1.28, 0.0), 0.34, 0.036, 16, 6)
	# 8 armored containment ribs (4 heavy titanium + 4 dark gunmetal) arching over the reactor core
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var xf := Transform3D(Basis(Vector3.UP, ang), Vector3.ZERO)
		_add_strut("mat_2_titanium", xf * Vector3(0.84, 0.98, 0.0), xf * Vector3(0.46, 1.42, 0.0), 0.065, 0.05, 6, false)
		_add_strut("mat_1_gunmetal", xf * Vector3(0.46, 1.42, 0.0), xf * Vector3(0.16, 1.48, 0.0), 0.05, 0.04, 6, false)
		var g_ang := float(k) * (PI * 0.5)
		var gxf := Transform3D(Basis(Vector3.UP, g_ang), Vector3.ZERO)
		_add_strut("mat_1_gunmetal", gxf * Vector3(0.64, 1.06, 0.0), gxf * Vector3(0.20, 1.44, 0.0), 0.052, 0.042, 6, false)
	# Central command cap spire & comms array
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.24, 0.16, 1.38, 1.54, 8, 0.02, 0.02, oct_rot)
	_add_torus("mat_3_emissive", Vector3(0.0, 1.52, 0.0), 0.16, 0.025, 16, 6)
	_add_strut("mat_2_titanium", Vector3(0.14, 1.48, 0.14), Vector3(0.14, 1.76, 0.14), 0.022, 0.010, 6, true)
	_add_strut("mat_2_titanium", Vector3(-0.16, 1.48, -0.10), Vector3(-0.16, 1.68, -0.10), 0.018, 0.008, 6, true)

	# 4 heavy cardinal buttresses + floodlamp pods (aligned with CoreIronworks Floodlamp0..3 at R=1.56, Y=0.64)
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var b_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.44 + Vector3(0.0, 0.22, 0.0))
		_add_bevel_box("mat_0_livery", b_xf, Vector3(0.56, 0.52, 0.62), 0.05)
		# Hazard blast bumper at foot of each buttress
		var haz_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.70 + Vector3(0.0, 0.06, 0.0))
		_add_box("mat_4_hazard", haz_xf, Vector3(0.46, 0.16, 0.14), Vector2(0.85, 0.75))
		# Floodlamp pod
		_add_floodlamp_pod(dir * 1.50 + Vector3(0.0, 0.64, 0.0), ang, 1.0)
		# Vertical glowing power slit on each buttress flank
		var glow_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.18 + Vector3(0.0, 0.76, 0.0))
		_add_box("mat_3_emissive", glow_xf, Vector3(0.12, 0.30, 0.14))

	# 4 diagonal hydraulic landing struts + radiator fin banks
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var p_top := dir * 1.05 + Vector3(0.0, 0.86, 0.0)
		var p_bot := dir * 1.64 + Vector3(0.0, 0.04, 0.0)
		_add_strut("mat_2_titanium", p_top, p_bot, 0.08, 0.10, 6, false)
		var pad_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.66 + Vector3(0.0, 0.02, 0.0))
		_add_bevel_box("mat_1_gunmetal", pad_xf, Vector3(0.38, 0.14, 0.34), 0.03)
		# Radiator fin bank
		for f in range(-1, 2):
			var fin_xf := Transform3D(Basis(Vector3.UP, ang + PI * 0.5), dir * 1.16 + Vector3(0.0, 0.38, 0.0) + Vector3(cos(ang), 0.0, -sin(ang)) * (float(f) * 0.12))
			_add_fin("mat_1_gunmetal", fin_xf, 0.24, -0.14, 0.18, -0.10, 0.10, 0.035)


func _build_core_ironworks_spinner() -> void:
	# Pivot at (0, 1.18, 0): Rotating armored turbine drum + 6 swept titanium blades + glowing plasma tips
	_add_ring_band("mat_1_gunmetal", Vector3.ZERO, 0.56, 0.65, -0.05, 0.05, 16)
	_add_torus("mat_2_titanium", Vector3(0.0, 0.05, 0.0), 0.62, 0.024, 20, 6)
	for k in range(6):
		var ang := float(k) * (TAU / 6.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var fin_xf := Transform3D(Basis(Vector3.UP, ang - PI * 0.5), dir * 0.60)
		_add_fin("mat_2_titanium", fin_xf, 0.22, -0.06, 0.08, -0.02, 0.12, 0.045)
		_add_box("mat_3_emissive", Transform3D(Basis(Vector3.UP, ang), dir * 0.80 + Vector3(0.0, 0.05, 0.0)), Vector3(0.06, 0.08, 0.06))


func _build_core_ironworks_piston() -> void:
	# Pivot at (0, 0.56, 0): 4 heavy cardinal hydraulic reactor pistons reciprocating inside buttresses
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var p_base := dir * 1.18
		_add_chamfered_prism("mat_2_titanium", p_base, 0.12, 0.10, -0.14, 0.28, 8, 0.02, 0.02)
		_add_torus("mat_3_emissive", p_base + Vector3(0.0, 0.22, 0.0), 0.115, 0.024, 14, 6)
		_add_chamfered_prism("mat_1_gunmetal", p_base, 0.14, 0.13, 0.26, 0.34, 8, 0.02, 0.02)


func _build_core_biosphere() -> void:
	# Sleek tri-radial biodome command citadel (footprint R<=1.75, H~1.50)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.56, 1.44, -0.06, 0.20, 12, 0.04, 0.04, 0.0, true)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 1.38, 1.24, 0.16, 0.44, 12, 0.05, 0.05, 0.0, true)
	# Glowing bio-energy equatorial ring (trimmed & framed)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.46, 0.0), 1.20, 0.036, 24, 8)
	# Sculpted ceramic inner collar
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 1.16, 1.02, 0.44, 0.72, 12, 0.05, 0.05, 0.0, true)
	# Recessed luminous bio-reactor dome with heavy geodesic armored cage
	_add_dome("mat_3_emissive", Vector3(0.0, 0.66, 0.0), 0.80, 0.80, 24, 10, 0.0, PI * 0.5)
	_add_torus("mat_1_gunmetal", Vector3(0.0, 0.88, 0.0), 0.76, 0.048, 24, 6)
	_add_torus("mat_1_gunmetal", Vector3(0.0, 1.14, 0.0), 0.56, 0.044, 24, 6)
	# Geodesic armored dome ribs (orbital sensor halo moved to AnimSpinner, apex crown to AnimPiston)
	for k in range(6):
		var ang := float(k) * (TAU / 6.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_1_gunmetal", dir * 0.88 + Vector3(0.0, 0.66, 0.0), dir * 0.56 + Vector3(0.0, 1.20, 0.0), 0.068, 0.055, 6, false)
		_add_strut("mat_5_ceramic", dir * 0.56 + Vector3(0.0, 1.20, 0.0), Vector3(0.0, 1.36, 0.0), 0.055, 0.042, 6, false)

	# 3 sweeping primary stabilizer buttresses + 3 intermediate pods (matching CoreBiosphere Floodlamp0..5)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var b_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.40 + Vector3(0.0, 0.24, 0.0))
		_add_bevel_box("mat_5_ceramic", b_xf, Vector3(0.58, 0.44, 0.66), 0.05)
		_add_strut("mat_2_titanium", dir * 0.95 + Vector3(0.0, 0.92, 0.0), dir * 1.56 + Vector3(0.0, 0.26, 0.0), 0.07, 0.09, 6, false)
		var haz_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.72 + Vector3(0.0, 0.06, 0.0))
		_add_box("mat_4_hazard", haz_xf, Vector3(0.42, 0.14, 0.12))
		_add_floodlamp_pod(dir * 1.54 + Vector3(0.0, 0.44, 0.0), ang, 0.95)

		var mid_ang := ang + (TAU / 6.0)
		var mid_dir := Vector3(sin(mid_ang), 0.0, cos(mid_ang))
		var m_xf := Transform3D(Basis(Vector3.UP, mid_ang), mid_dir * 1.24 + Vector3(0.0, 0.18, 0.0))
		_add_bevel_box("mat_0_livery", m_xf, Vector3(0.42, 0.34, 0.42), 0.04)
		_add_floodlamp_pod(mid_dir * 1.34 + Vector3(0.0, 0.34, 0.0), mid_ang, 0.85)


func _build_core_biosphere_spinner() -> void:
	# Pivot at (0, 1.06, 0): Sweeping orbital geodesic bio-sensor ring + 3 collector pods
	_add_torus("mat_2_titanium", Vector3.ZERO, 0.86, 0.040, 24, 8)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.03, 0.0), 0.82, 0.018, 24, 6)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var p_xf := Transform3D(Basis(Vector3.UP, ang), dir * 0.88 + Vector3(0.0, 0.06, 0.0))
		_add_bevel_box("mat_5_ceramic", p_xf, Vector3(0.24, 0.14, 0.28), 0.03)
		_add_dome("mat_3_emissive", dir * 0.88 + Vector3(0.0, 0.14, 0.0), 0.075, 0.8, 10, 4, 0.0, PI * 0.5)


func _build_core_biosphere_piston() -> void:
	# Pivot at (0, 0.72, 0): Breathing bio-core apex diffuser + 3 radial hydraulic pistons
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.30, 0.22, 0.58, 0.74, 6, 0.02, 0.02)
	_add_dome("mat_3_emissive", Vector3(0.0, 0.72, 0.0), 0.15, 0.75, 12, 5, 0.0, PI * 0.5)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0) + TAU / 6.0
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_2_titanium", dir * 0.34 + Vector3(0.0, 0.44, 0.0), dir * 0.22 + Vector3(0.0, 0.70, 0.0), 0.042, 0.036, 6, true)


func _build_core_aetherium() -> void:
	# High-tech angular crystalline/sci-fi nexus (footprint R<=1.62, H~1.62)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.42, 1.26, -0.06, 0.20, 6, 0.04, 0.04)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 1.22, 1.02, 0.18, 0.48, 6, 0.05, 0.05)
	_add_ring_band("mat_3_emissive", Vector3.ZERO, 0.74, 0.98, 0.46, 0.56, 6)
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 0.82, 0.58, 0.54, 0.84, 6, 0.04, 0.04)

	# Tall central glowing plasma spire framed by dark gunmetal containment ribs & baffle rings
	_add_lathe("mat_3_emissive", Vector3.ZERO, [
		Vector2(0.28, 0.78),
		Vector2(0.36, 1.04),
		Vector2(0.24, 1.38),
		Vector2(0.05, 1.60),
	], 6, 0.0, false, true, true)
	_add_torus("mat_1_gunmetal", Vector3(0.0, 0.96, 0.0), 0.37, 0.040, 18, 6)
	_add_torus("mat_1_gunmetal", Vector3(0.0, 1.24, 0.0), 0.30, 0.036, 18, 6)
	for k in range(3):
		var sang := float(k) * (TAU / 3.0) + TAU / 6.0
		var sdir := Vector3(sin(sang), 0.0, cos(sang))
		_add_strut("mat_1_gunmetal", sdir * 0.42 + Vector3(0.0, 0.76, 0.0), sdir * 0.12 + Vector3(0.0, 1.54, 0.0), 0.055, 0.032, 6, false)

	# 3 swept cantilevered pylon legs + 3 mid pods (matching CoreAetherium Floodlamp0..5)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var fin_xf := Transform3D(Basis(Vector3.UP, ang - PI * 0.5), Vector3.ZERO)
		_add_fin("mat_5_ceramic", fin_xf, 1.56, 0.14, 1.16, -0.04, 0.46, 0.26)
		_add_fin("mat_0_livery", fin_xf, 1.62, -0.04, 0.54, -0.06, 0.24, 0.34)
		# Glowing energy vein along each swept pylon
		_add_strut("mat_3_emissive", dir * 0.70 + Vector3(0.0, 1.04, 0.0), dir * 1.46 + Vector3(0.0, 0.38, 0.0), 0.04, 0.03, 6, true)
		_add_floodlamp_pod(dir * 1.50 + Vector3(0.0, 0.38, 0.0), ang, 0.90)

		var mid_ang := ang + (TAU / 6.0)
		var mid_dir := Vector3(sin(mid_ang), 0.0, cos(mid_ang))
		var m_xf := Transform3D(Basis(Vector3.UP, mid_ang), mid_dir * 0.98 + Vector3(0.0, 0.24, 0.0))
		_add_bevel_box("mat_1_gunmetal", m_xf, Vector3(0.36, 0.42, 0.36), 0.04)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, mid_ang), mid_dir * 1.15 + Vector3(0.0, 0.12, 0.0)), Vector3(0.28, 0.10, 0.08))
		_add_floodlamp_pod(mid_dir * 1.04 + Vector3(0.0, 0.44, 0.0), mid_ang, 0.85)


func _build_core_aetherium_spinner() -> void:
	# Pivot at (0, 1.10, 0): Floating/orbiting twin counter-tilted gyro rings + 3 crystal focus shards
	_add_torus("mat_2_titanium", Vector3.ZERO, 0.76, 0.044, 24, 8, Basis(Vector3(1, 0, 0.3).normalized(), 0.34))
	_add_torus("mat_3_emissive", Vector3.ZERO, 0.68, 0.024, 24, 6, Basis(Vector3(1, 0, 0.3).normalized(), 0.34))
	_add_torus("mat_1_gunmetal", Vector3(0.0, 0.04, 0.0), 0.64, 0.038, 24, 8, Basis(Vector3(-0.4, 0, 1).normalized(), -0.38))
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_lathe("mat_3_emissive", dir * 0.78, [Vector2(0.01, -0.14), Vector2(0.08, 0.0), Vector2(0.01, 0.16)], 4, ang, false)


func _build_core_aetherium_piston() -> void:
	# Pivot at (0, 0.82, 0): Levitating crystal focus collar bobbing along the plasma spire
	_add_ring_band("mat_2_titanium", Vector3.ZERO, 0.38, 0.48, 0.16, 0.28, 6)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.22, 0.0), 0.46, 0.024, 18, 6)


func _build_core_rustbelt() -> void:
	# Rugged heavy-industrial bunker core (footprint R<=1.64, H~1.22)
	var oct_rot := PI / 8.0
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.58, 1.46, -0.06, 0.24, 8, 0.05, 0.05, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 1.38, 1.24, 0.22, 0.56, 8, 0.05, 0.05, oct_rot)
	# Heavy armored central command bunker
	_add_bevel_box("mat_5_ceramic", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.72, 0.0)), Vector3(1.42, 0.44, 1.42), 0.08)
	# Recessed glowing reactor furnace core on roof + side exhaust vents
	_add_ring_band("mat_1_gunmetal", Vector3.ZERO, 0.42, 0.62, 0.90, 1.06, 8, oct_rot)
	_add_dome("mat_3_emissive", Vector3(0.0, 0.90, 0.0), 0.42, 0.55, 16, 6, 0.0, PI * 0.5)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.62, 0.0), 1.10, 0.045, 16, 6)

	# 4 heavy blast-shield buttresses + hazard bumpers + floodlamp pods (matching CoreRustbelt Floodlamp0..3)
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var b_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.32 + Vector3(0.0, 0.28, 0.0))
		_add_bevel_box("mat_1_gunmetal", b_xf, Vector3(0.68, 0.54, 0.52), 0.05)
		var haz_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.58 + Vector3(0.0, 0.14, 0.0))
		_add_box("mat_4_hazard", haz_xf, Vector3(0.60, 0.18, 0.12))
		_add_floodlamp_pod(dir * 1.42 + Vector3(0.0, 0.48, 0.0), ang, 0.95)

	# Twin heavy industrial exhaust/radiator stacks + comms gantry (exhaust pistons moved to AnimPiston)
	for sx in [-0.62, 0.62]:
		_add_chamfered_prism("mat_1_gunmetal", Vector3(sx, 0.0, -0.52), 0.22, 0.19, 0.52, 1.14, 8, 0.03, 0.03)
		_add_ring_band("mat_3_emissive", Vector3(sx, 0.0, -0.52), 0.14, 0.20, 0.96, 1.04, 8)
		_add_ring_band("mat_4_hazard", Vector3(sx, 0.0, -0.52), 0.17, 0.21, 0.78, 0.86, 8)
	_add_strut("mat_2_titanium", Vector3(-0.62, 1.12, -0.52), Vector3(0.62, 1.12, -0.52), 0.04, 0.04, 6, false)
	_add_strut("mat_2_titanium", Vector3(0.0, 1.12, -0.52), Vector3(0.0, 1.44, -0.52), 0.024, 0.012, 6, true)


func _build_core_rustbelt_spinner() -> void:
	# Pivot at (0, 1.02, 0): Heavy industrial iron flywheel rotor with 6 chunky vanes + hazard tips
	_add_ring_band("mat_1_gunmetal", Vector3.ZERO, 0.42, 0.56, 0.0, 0.11, 12)
	for k in range(6):
		var ang := float(k) * (TAU / 6.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var b_xf := Transform3D(Basis(Vector3.UP, ang), dir * 0.58 + Vector3(0.0, 0.06, 0.0))
		_add_bevel_box("mat_2_titanium", b_xf, Vector3(0.11, 0.12, 0.22), 0.02)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 0.69 + Vector3(0.0, 0.06, 0.0)), Vector3(0.09, 0.09, 0.06))


func _build_core_rustbelt_piston() -> void:
	# Pivot at (0, 0.86, 0): Dual heavy reciprocating exhaust pistons plunging in the twin rear stacks
	for sx in [-0.62, 0.62]:
		_add_chamfered_prism("mat_2_titanium", Vector3(sx, 0.0, -0.52), 0.13, 0.13, 0.12, 0.44, 8, 0.02, 0.02)
		_add_chamfered_prism("mat_1_gunmetal", Vector3(sx, 0.0, -0.52), 0.17, 0.15, 0.42, 0.50, 8, 0.02, 0.02)
		_add_torus("mat_3_emissive", Vector3(sx, 0.36, -0.52), 0.135, 0.022, 12, 6)


# =============================================================================
# 2. HERO TACTICAL STRUCTURES (HUB, TOWER, SHIELD, COLLECTOR, PYLON, ETC.)
# =============================================================================

func _build_hub() -> void:
	# Forward Tactical Relay Hub (footprint R<=1.14, H~1.16)
	var oct_rot := PI / 8.0
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.08, 0.98, -0.05, 0.18, 8, 0.04, 0.04, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.94, 0.82, 0.16, 0.46, 8, 0.05, 0.05, oct_rot)
	# Recessed glowing plasma power ring with dark gunmetal segmented cleats
	_add_ring_band("mat_3_emissive", Vector3.ZERO, 0.70, 0.79, 0.44, 0.51, 16, oct_rot, true)
	for k in range(8):
		var c_ang := float(k) * (TAU / 8.0) + oct_rot
		var c_xf := Transform3D(Basis(Vector3.UP, c_ang), Vector3(sin(c_ang) * 0.75, 0.49, cos(c_ang) * 0.75))
		_add_box("mat_1_gunmetal", c_xf, Vector3(0.11, 0.07, 0.16))
	# Upper armored command deck
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 0.74, 0.58, 0.50, 0.80, 8, 0.04, 0.04, oct_rot)
	# Glowing central reactor dome framed by dark gunmetal cage ring + 8 containment ribs
	_add_dome("mat_3_emissive", Vector3(0.0, 0.76, 0.0), 0.38, 0.68, 20, 7, 0.0, PI * 0.5)
	_add_torus("mat_1_gunmetal", Vector3(0.0, 0.88, 0.0), 0.37, 0.038, 16, 6)
	_add_torus("mat_2_titanium", Vector3(0.0, 0.82, 0.0), 0.45, 0.034, 16, 6)
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_2_titanium", dir * 0.60 + Vector3(0.0, 0.72, 0.0), dir * 0.24 + Vector3(0.0, 1.06, 0.0), 0.044, 0.034, 6, false)
		var d_ang := ang + PI * 0.25
		var d_dir := Vector3(sin(d_ang), 0.0, cos(d_ang))
		_add_strut("mat_1_gunmetal", d_dir * 0.46 + Vector3(0.0, 0.80, 0.0), d_dir * 0.16 + Vector3(0.0, 1.04, 0.0), 0.038, 0.030, 6, false)
	# Top beacon cap
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.18, 0.12, 1.02, 1.12, 8, 0.02, 0.02, oct_rot)
	_add_torus("mat_3_emissive", Vector3(0.0, 1.10, 0.0), 0.13, 0.022, 16, 6)

	# 4 diagonal landing struts + floodlamp pods (matching Hub Floodlamp0..3 at R=1.04, Y=0.44)
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var b_xf := Transform3D(Basis(Vector3.UP, ang), dir * 0.94 + Vector3(0.0, 0.20, 0.0))
		_add_bevel_box("mat_1_gunmetal", b_xf, Vector3(0.36, 0.34, 0.42), 0.03)
		var haz_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.10 + Vector3(0.0, 0.06, 0.0))
		_add_box("mat_4_hazard", haz_xf, Vector3(0.30, 0.12, 0.08))
		_add_floodlamp_pod(dir * 1.00 + Vector3(0.0, 0.44, 0.0), ang, 0.85)


func _build_hub_spinner() -> void:
	# Pivot at (0, 1.08, 0): Spinning top comm-rotor / turbine crown with 3 swept vanes & glowing tips
	_add_chamfered_prism("mat_2_titanium", Vector3.ZERO, 0.15, 0.11, 0.0, 0.14, 8, 0.02, 0.02)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var fin_xf := Transform3D(Basis(Vector3.UP, ang - PI * 0.5), Vector3(0.0, 0.05, 0.0))
		_add_fin("mat_2_titanium", fin_xf, 0.42, -0.02, 0.06, 0.08, 0.16, 0.032)
		_add_dome("mat_3_emissive", dir * 0.42 + Vector3(0.0, 0.17, 0.0), 0.045, 1.0, 8, 4, -PI * 0.5, PI * 0.5)


func _build_tower() -> void:
	# Tactical Surveillance & Relay Tower (footprint R<=0.88, H~2.15, SearchlightPivot at Y=1.65)
	var oct_rot := PI / 8.0
	# Heavy armored bunker base
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.86, 0.74, -0.05, 0.22, 8, 0.04, 0.04, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.70, 0.56, 0.20, 0.42, 8, 0.04, 0.04, oct_rot)
	# Base glowing energy ring
	_add_torus("mat_3_emissive", Vector3(0.0, 0.42, 0.0), 0.54, 0.038, 20, 6)

	# 4 splayed armored lattice legs + X-bracing from Y=0.14 up to Y=1.42
	var r_bot := 0.66
	var r_mid := 0.46
	var r_top := 0.34
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var ang_n := float((k + 1) % 4) * (PI * 0.5) + PI * 0.25
		var d0 := Vector3(sin(ang), 0.0, cos(ang))
		var d1 := Vector3(sin(ang_n), 0.0, cos(ang_n))
		# Heavy footpad + hazard cap
		var pad_xf := Transform3D(Basis(Vector3.UP, ang), d0 * 0.78 + Vector3(0.0, 0.05, 0.0))
		_add_bevel_box("mat_1_gunmetal", pad_xf, Vector3(0.28, 0.16, 0.30), 0.025)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), d0 * 0.86 + Vector3(0.0, 0.06, 0.0)), Vector3(0.22, 0.08, 0.06))
		# Main corner leg struts (lower + upper)
		var p_b := d0 * r_bot + Vector3(0.0, 0.14, 0.0)
		var p_m := d0 * r_mid + Vector3(0.0, 0.84, 0.0)
		var p_t := d0 * r_top + Vector3(0.0, 1.44, 0.0)
		_add_strut("mat_2_titanium", p_b, p_m, 0.065, 0.055, 6, false)
		_add_strut("mat_2_titanium", p_m, p_t, 0.055, 0.048, 6, false)
		# X-bracing between adjacent legs
		var pn_b := d1 * r_bot + Vector3(0.0, 0.14, 0.0)
		var pn_m := d1 * r_mid + Vector3(0.0, 0.84, 0.0)
		var pn_t := d1 * r_top + Vector3(0.0, 1.44, 0.0)
		_add_strut("mat_1_gunmetal", p_b, pn_m, 0.028, 0.028, 6, false)
		_add_strut("mat_1_gunmetal", pn_b, p_m, 0.028, 0.028, 6, false)
		_add_strut("mat_1_gunmetal", p_m, pn_t, 0.024, 0.024, 6, false)
		_add_strut("mat_1_gunmetal", pn_m, p_t, 0.024, 0.024, 6, false)

	# Central vertical glowing plasma conduit spine
	_add_lathe("mat_3_emissive", Vector3.ZERO, [Vector2(0.14, 0.36), Vector2(0.11, 1.44)], 12, 0.0, true)
	# Mid-tower armored stabilizer collar
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 0.52, 0.48, 0.78, 0.94, 8, 0.03, 0.03, oct_rot)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.86, 0.0), 0.50, 0.028, 16, 6)

	# Elevated armored observation/searchlight head (centered around Y=1.65 for SearchlightPivot)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.44, 0.56, 1.38, 1.54, 8, 0.03, 0.03, oct_rot)
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 0.56, 0.52, 1.52, 1.78, 8, 0.04, 0.04, oct_rot)
	# Continuous glowing 360 optical sensor band around searchlight head
	_add_ring_band("mat_3_emissive", Vector3.ZERO, 0.46, 0.55, 1.59, 1.71, 16, oct_rot, true)
	# Top armored roof cap (rotating radar dish + sensor array moved to AnimSpinner at Y=1.94)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.50, 0.34, 1.78, 1.94, 8, 0.03, 0.03, oct_rot)
	_add_torus("mat_3_emissive", Vector3(0.0, 1.94, 0.0), 0.24, 0.024, 16, 6)


func _build_tower_spinner() -> void:
	# Pivot at (0, 1.94, 0): Sweeping 360-deg parabolic surveillance radar dish + sensor booms
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.16, 0.12, 0.0, 0.18, 8, 0.02, 0.02)
	# Swept parabolic radar dish tilted forward (+Z)
	var dish_xf := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-24.0)), Vector3(0.0, 0.24, 0.14))
	_add_bevel_box("mat_5_ceramic", dish_xf, Vector3(0.62, 0.30, 0.08), 0.03)
	_add_bevel_box("mat_1_gunmetal", dish_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.05)), Vector3(0.46, 0.20, 0.06), 0.02)
	# Receiver feed horn projecting in front of dish
	_add_strut("mat_2_titanium", dish_xf * Vector3(0.0, 0.0, 0.02), dish_xf * Vector3(0.0, 0.0, 0.24), 0.025, 0.015, 6, true)
	_add_dome("mat_3_emissive", dish_xf * Vector3(0.0, 0.0, 0.25), 0.052, 1.0, 10, 5, -PI * 0.5, PI * 0.5)
	# Rear counter-balance sensor boom + whip antenna
	_add_bevel_box("mat_2_titanium", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.16, -0.20)), Vector3(0.14, 0.10, 0.26), 0.02)
	_add_strut("mat_2_titanium", Vector3(0.0, 0.18, -0.26), Vector3(0.0, 0.44, -0.28), 0.018, 0.008, 6, true)
	_add_dome("mat_3_emissive", Vector3(0.0, 0.44, -0.28), 0.034, 1.0, 8, 4, -PI * 0.5, PI * 0.5)


func _build_shield() -> void:
	# Aegis Field Projector (footprint R<=0.98, H~0.92, CoreGlow at Y=0.62)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.96, 0.86, -0.05, 0.16, 6, 0.04, 0.04)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.82, 0.72, 0.14, 0.36, 6, 0.04, 0.04)
	# Wide glowing plasma field coil ring
	_add_torus("mat_3_emissive", Vector3(0.0, 0.38, 0.0), 0.70, 0.055, 24, 8)
	_add_ring_band("mat_5_ceramic", Vector3.ZERO, 0.44, 0.66, 0.34, 0.48, 6)
	# Central glowing Aegis emitter orb (3 curved emitter pylons + equatorial ring moved to AnimSpinner)
	_add_dome("mat_3_emissive", Vector3(0.0, 0.64, 0.0), 0.26, 1.0, 20, 8, -PI * 0.5, PI * 0.5)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var haz_xf := Transform3D(Basis(Vector3.UP, ang), dir * 0.82 + Vector3(0.0, 0.06, 0.0))
		_add_box("mat_4_hazard", haz_xf, Vector3(0.24, 0.10, 0.14))


func _build_shield_spinner() -> void:
	# Pivot at (0, 0.64, 0): Rotating 3-prong Aegis field-emitter crown + equatorial containment ring
	_add_torus("mat_2_titanium", Vector3.ZERO, 0.42, 0.036, 20, 6)
	_add_torus("mat_1_gunmetal", Vector3(0.0, -0.18, 0.0), 0.68, 0.042, 18, 6)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var p_base := dir * 0.72 + Vector3(0.0, -0.22, 0.0)
		var p_elbow := dir * 0.74 + Vector3(0.0, 0.04, 0.0)
		var p_tip := dir * 0.42 + Vector3(0.0, 0.28, 0.0)
		_add_strut("mat_5_ceramic", p_base, p_elbow, 0.095, 0.080, 6, false)
		_add_strut("mat_2_titanium", p_elbow, p_tip, 0.075, 0.048, 6, false)
		_add_dome("mat_3_emissive", p_tip, 0.068, 1.0, 10, 5, -PI * 0.5, PI * 0.5)


func _build_collector() -> void:
	# Deep-Core Energy Harvester (footprint R<=1.14, Y=[-0.30, 1.38], CoreGlow at Y=0.85)
	var oct_rot := PI / 8.0
	# Ground anchor ring (central drill/siphon piston moved to AnimPiston; top impeller to AnimSpinner)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.06, 0.94, -0.06, 0.18, 8, 0.04, 0.04, oct_rot)
	_add_ring_band("mat_1_gunmetal", Vector3.ZERO, 0.34, 0.52, 0.14, 0.26, 8, oct_rot)
	# 4 heavy gantry legs + radial capacitor pods
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_0_livery", dir * 0.96 + Vector3(0.0, 0.08, 0.0), dir * 0.52 + Vector3(0.0, 1.18, 0.0), 0.10, 0.07, 6, false)
		var pad_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.04 + Vector3(0.0, 0.06, 0.0))
		_add_bevel_box("mat_1_gunmetal", pad_xf, Vector3(0.32, 0.18, 0.32), 0.03)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 1.14 + Vector3(0.0, 0.08, 0.0)), Vector3(0.24, 0.10, 0.06))
		# Radial capacitor drum at cardinal offsets
		var c_ang := float(k) * (PI * 0.5)
		var c_dir := Vector3(sin(c_ang), 0.0, cos(c_ang))
		var drum_c := c_dir * 0.68
		_add_chamfered_prism("mat_5_ceramic", drum_c, 0.20, 0.18, 0.16, 0.72, 10, 0.03, 0.03, 0.0, true)
		_add_torus("mat_3_emissive", drum_c + Vector3(0.0, 0.46, 0.0), 0.20, 0.028, 14, 6)
		_add_strut("mat_2_titanium", drum_c + Vector3(0.0, 0.70, 0.0), c_dir * 0.32 + Vector3(0.0, 1.04, 0.0), 0.04, 0.035, 6, true)

	# Elevated armored harvester crown (open center collar for AnimSpinner)
	_add_ring_band("mat_5_ceramic", Vector3.ZERO, 0.28, 0.58, 1.08, 1.26, 8, oct_rot)


func _build_collector_piston() -> void:
	# Pivot at (0, 0.45, 0): Central reciprocating extractor drill/siphon piston assembly
	_add_lathe("mat_2_titanium", Vector3.ZERO, [
		Vector2(0.08, -0.68),
		Vector2(0.24, -0.35),
		Vector2(0.22,  0.54),
	], 12, 0.0, true)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.30, 0.26, 0.34, 0.50, 8, 0.02, 0.02)
	for y_ring in [-0.14, 0.08, 0.28]:
		_add_torus("mat_3_emissive", Vector3(0.0, y_ring, 0.0), 0.28, 0.042, 18, 8)


func _build_collector_spinner() -> void:
	# Pivot at (0, 1.26, 0): Spinning top intake turbine rotor with 4 angled impeller blades
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.26, 0.20, 0.0, 0.14, 8, 0.02, 0.02)
	_add_dome("mat_3_emissive", Vector3(0.0, 0.12, 0.0), 0.16, 0.65, 14, 5, 0.0, PI * 0.5)
	_add_torus("mat_2_titanium", Vector3(0.0, 0.08, 0.0), 0.52, 0.028, 20, 6)
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var fin_xf := Transform3D(Basis(Vector3.UP, ang), Vector3(0.0, 0.06, 0.0))
		_add_fin("mat_2_titanium", fin_xf, 0.50, -0.04, 0.06, 0.02, 0.12, 0.036)


func _build_collector_geothermal() -> void:
	# Geothermal Heat-Harvester Collector (footprint R<=1.20, Y=[-0.14, 1.30], CoreGlow at Y=0.82)
	# Heavy octagonal thermal containment bell shroud clamping down over volcanic fissure
	var oct_rot := PI / 8.0
	# Deep grounded thermal containment skirt (embeds firmly into sloped fissure rock)
	_add_ring_band("mat_1_gunmetal", Vector3.ZERO, 0.72, 1.06, -0.14, 0.26, 8, oct_rot)
	# Tapered armored thermal bell shroud
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.98, 0.76, 0.22, 0.64, 8, 0.05, 0.05, oct_rot)
	# Amber high-temperature caution band around lower containment rim
	_add_ring_band("mat_4_hazard", Vector3.ZERO, 0.92, 1.01, 0.22, 0.30, 8, oct_rot)
	# Upper armored heat-exchanger condenser collar (open center well for AnimPiston & AnimSpinner)
	_add_ring_band("mat_5_ceramic", Vector3.ZERO, 0.38, 0.72, 0.62, 1.12, 8, oct_rot)
	_add_ring_band("mat_1_gunmetal", Vector3.ZERO, 0.34, 0.64, 1.08, 1.18, 8, oct_rot)
	# Recessed glowing thermal conversion ring around condenser throat
	_add_torus("mat_3_emissive", Vector3(0.0, 0.66, 0.0), 0.74, 0.038, 22, 6)
	_add_torus("mat_3_emissive", Vector3(0.0, 1.08, 0.0), 0.66, 0.030, 22, 6)

	# 4 wide bolted industrial anchor strut legs firmly planted on fissure rock edges
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		# Heavy diagonal anchor strut + secondary hydraulic brace
		_add_strut("mat_1_gunmetal", dir * 0.68 + Vector3(0.0, 0.92, 0.0), dir * 1.08 + Vector3(0.0, 0.04, 0.0), 0.11, 0.13, 6, false)
		_add_strut("mat_2_titanium", dir * 0.80 + Vector3(0.0, 0.44, 0.0), dir * 1.12 + Vector3(0.0, 0.08, 0.0), 0.055, 0.065, 6, true)
		# Wide bolted rock-clamp footpad + amber hazard bumper
		var pad_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.10 + Vector3(0.0, 0.02, 0.0))
		_add_bevel_box("mat_1_gunmetal", pad_xf, Vector3(0.42, 0.20, 0.38), 0.035)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 1.24 + Vector3(0.0, 0.06, 0.0)), Vector3(0.30, 0.10, 0.08))

	# 8 radial vertical heat-exchanger radiator fins ringing the outer drum
	for k in range(8):
		var ang := float(k) * (TAU / 8.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var fin_xf := Transform3D(Basis(Vector3.UP, ang - PI * 0.5), dir * 0.66)
		_add_fin("mat_1_gunmetal", fin_xf, 0.34, 0.34, 1.04, 0.42, 0.96, 0.055)
		# Armored ceramic outer heat-fin spine cap + titanium manifold pipe
		_add_strut("mat_5_ceramic", dir * 0.98 + Vector3(0.0, 0.44, 0.0), dir * 0.96 + Vector3(0.0, 0.96, 0.0), 0.042, 0.036, 6, false)
		_add_strut("mat_2_titanium", dir * 0.84 + Vector3(0.0, 0.28, 0.0), dir * 0.72 + Vector3(0.0, 1.08, 0.0), 0.032, 0.028, 6, true)


func _build_collector_geothermal_piston() -> void:
	# Pivot at (0, 0.56, 0): Central thermal-to-energy conversion core & reciprocating heat-pump piston
	_add_lathe("mat_2_titanium", Vector3.ZERO, [
		Vector2(0.18, -0.58),
		Vector2(0.28, -0.34),
		Vector2(0.26,  0.46),
	], 12, 0.0, true)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.34, 0.30, 0.34, 0.52, 8, 0.025, 0.025)
	for y_ring in [-0.24, 0.02, 0.24]:
		_add_torus("mat_3_emissive", Vector3(0.0, y_ring, 0.0), 0.31, 0.046, 18, 8)


func _build_collector_geothermal_spinner() -> void:
	# Pivot at (0, 1.18, 0): Top rotating steam/thermal exhaust turbine & pressure vents
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.26, 0.20, 0.0, 0.14, 8, 0.02, 0.02)
	_add_dome("mat_3_emissive", Vector3(0.0, 0.12, 0.0), 0.17, 0.65, 14, 5, 0.0, PI * 0.5)
	# Outer exhaust shroud ring
	_add_torus("mat_2_titanium", Vector3(0.0, 0.09, 0.0), 0.56, 0.034, 22, 6)
	# 6 angled steam exhaust turbine impeller blades
	for k in range(6):
		var ang := float(k) * (TAU / 6.0)
		var fin_xf := Transform3D(Basis(Vector3.UP, ang), Vector3(0.0, 0.07, 0.0))
		_add_fin("mat_2_titanium", fin_xf, 0.54, -0.04, 0.06, 0.02, 0.12, 0.036)
	# 3 perimeter high-pressure steam release vent nozzles with amber hazard collars
	for k in range(3):
		var ang := float(k) * (TAU / 3.0) + TAU / 6.0
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_1_gunmetal", dir * 0.44 + Vector3(0.0, 0.04, 0.0), dir * 0.60 + Vector3(0.0, 0.20, 0.0), 0.055, 0.042, 8, false)
		_add_torus("mat_4_hazard", dir * 0.58 + Vector3(0.0, 0.18, 0.0), 0.048, 0.016, 10, 5)


func _build_pylon() -> void:
	# High-Voltage Tesla Arc Pylon (footprint R<=0.84, H~1.78, ElectricGlow at Y=1.50)
	var oct_rot := PI / 8.0
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.82, 0.70, -0.05, 0.18, 8, 0.04, 0.04, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.66, 0.50, 0.16, 0.46, 8, 0.04, 0.04, oct_rot)
	# Central titanium high-voltage mast
	_add_lathe("mat_2_titanium", Vector3.ZERO, [Vector2(0.24, 0.42), Vector2(0.14, 1.44)], 14, 0.0, true)
	# 4 graduated glowing Tesla induction torus coils
	var coil_y := [0.64, 0.88, 1.10, 1.30]
	var coil_r := [0.46, 0.40, 0.34, 0.28]
	for i in range(4):
		_add_torus("mat_3_emissive", Vector3(0.0, coil_y[i], 0.0), coil_r[i], 0.048, 22, 8)
		_add_torus("mat_1_gunmetal", Vector3(0.0, coil_y[i] - 0.05, 0.0), coil_r[i] * 0.88, 0.026, 18, 6)

	# 4 splayed ceramic/gunmetal insulator buttresses + hazard foot caps
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var fin_xf := Transform3D(Basis(Vector3.UP, ang - PI * 0.5), Vector3.ZERO)
		_add_fin("mat_5_ceramic", fin_xf, 0.80, 0.14, 0.72, -0.02, 0.28, 0.14)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 0.80 + Vector3(0.0, 0.08, 0.0)), Vector3(0.16, 0.10, 0.08))

	# High-voltage discharge sphere (outer capacitor ring + 3 arc-electrodes moved to AnimSpinner)
	_add_dome("mat_3_emissive", Vector3(0.0, 1.54, 0.0), 0.22, 1.0, 20, 8, -PI * 0.5, PI * 0.5)


func _build_pylon_spinner() -> void:
	# Pivot at (0, 1.54, 0): Spinning upper capacitor discharge ring + 3 pronged arc-electrodes
	_add_torus("mat_2_titanium", Vector3.ZERO, 0.32, 0.034, 20, 6)
	_add_torus("mat_3_emissive", Vector3(0.0, -0.18, 0.0), 0.34, 0.026, 20, 6)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_2_titanium", dir * 0.26 + Vector3(0.0, -0.06, 0.0), dir * 0.44 + Vector3(0.0, 0.20, 0.0), 0.034, 0.018, 6, true)
		_add_dome("mat_3_emissive", dir * 0.44 + Vector3(0.0, 0.20, 0.0), 0.050, 1.0, 8, 4, -PI * 0.5, PI * 0.5)


func _build_capacitor() -> void:
	# Heavy Energy Storage Bank (footprint R<=0.94, H~1.30, CoreGlow at Y=0.72)
	var oct_rot := PI / 8.0
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.92, 0.84, -0.05, 0.20, 8, 0.04, 0.04, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.80, 0.74, 0.18, 0.36, 8, 0.03, 0.03, oct_rot)
	# Central glowing energy core column
	_add_lathe("mat_3_emissive", Vector3.ZERO, [Vector2(0.22, 0.34), Vector2(0.22, 1.14)], 14, 0.0, true)
	# 4 massive quad-cluster vertical battery cells
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var pos := Vector3(sin(ang) * 0.44, 0.0, cos(ang) * 0.44)
		_add_chamfered_prism("mat_5_ceramic", pos, 0.26, 0.24, 0.28, 1.12, 12, 0.04, 0.03, 0.0, true)
		_add_ring_band("mat_1_gunmetal", pos, 0.23, 0.285, 0.46, 0.54, 12, 0.0, true)
		_add_ring_band("mat_1_gunmetal", pos, 0.23, 0.285, 0.82, 0.90, 12, 0.0, true)
		_add_torus("mat_3_emissive", pos + Vector3(0.0, 0.68, 0.0), 0.255, 0.024, 16, 6)
		_add_torus("mat_3_emissive", pos + Vector3(0.0, 1.00, 0.0), 0.24, 0.022, 16, 6)
		# 4 vertical dark gunmetal retainer ribs framing each battery cell
		for r_idx in range(4):
			var r_ang := float(r_idx) * (PI * 0.5) + PI * 0.25
			var r_off := Vector3(sin(r_ang) * 0.265, 0.0, cos(r_ang) * 0.265)
			_add_strut("mat_1_gunmetal", pos + r_off + Vector3(0.0, 0.34, 0.0), pos + r_off + Vector3(0.0, 1.08, 0.0), 0.028, 0.028, 6, false)
		# Heavy titanium top terminal
		_add_chamfered_prism("mat_2_titanium", pos, 0.14, 0.10, 1.12, 1.24, 8, 0.02, 0.02)
	# Top titanium busbar cross-bridge linking the 4 cells
	_add_bevel_box("mat_2_titanium", Transform3D(Basis.IDENTITY, Vector3(0.0, 1.18, 0.0)), Vector3(0.88, 0.10, 0.16), 0.02)
	_add_bevel_box("mat_2_titanium", Transform3D(Basis.IDENTITY, Vector3(0.0, 1.18, 0.0)), Vector3(0.16, 0.10, 0.88), 0.02)
	_add_dome("mat_3_emissive", Vector3(0.0, 1.22, 0.0), 0.16, 0.65, 14, 6, 0.0, PI * 0.5)
	# Cardinal hazard bumpers
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 0.88 + Vector3(0.0, 0.10, 0.0)), Vector3(0.32, 0.12, 0.08))


func _build_bridge() -> void:
	# Tactical Energy Bridge Platform (footprint R<=1.46, Y=[-0.18, 0.30], WorkGlow at Y=0.34)
	var oct_rot := PI / 8.0
	# Beveled underside structural girder truss
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.18, 1.44, -0.18, 0.10, 8, 0.04, 0.04, oct_rot)
	# Armored perimeter deck ring
	_add_ring_band("mat_0_livery", Vector3.ZERO, 0.92, 1.42, 0.08, 0.22, 8, oct_rot)
	_add_ring_band("mat_5_ceramic", Vector3.ZERO, 1.14, 1.38, 0.20, 0.26, 8, oct_rot)
	# Recessed glowing hard-light energy deck core
	_add_chamfered_prism("mat_3_emissive", Vector3.ZERO, 0.94, 0.92, 0.10, 0.19, 8, 0.02, 0.02, oct_rot)
	# Crisp titanium structural deck ribs crossing the glowing core
	for k in range(4):
		var ang := float(k) * (PI * 0.25)
		var xf := Transform3D(Basis(Vector3.UP, ang), Vector3(0.0, 0.20, 0.0))
		_add_box("mat_2_titanium", xf, Vector3(2.24, 0.06, 0.11))
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.34, 0.28, 0.18, 0.26, 8, 0.02, 0.02, oct_rot)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.26, 0.0), 0.20, 0.025, 16, 6)
	# 4 corner anchor pylons with hazard bumper caps
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var p_xf := Transform3D(Basis(Vector3.UP, ang), dir * 1.32 + Vector3(0.0, 0.18, 0.0))
		_add_bevel_box("mat_1_gunmetal", p_xf, Vector3(0.32, 0.24, 0.26), 0.03)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 1.42 + Vector3(0.0, 0.18, 0.0)), Vector3(0.24, 0.12, 0.08))


func _build_flak() -> void:
	# Quad-Barrel CIWS Anti-Air Battery static armored base (turret head moved to AnimTurret at Y=0.36)
	var oct_rot := PI / 8.0
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.88, 0.78, -0.05, 0.18, 8, 0.04, 0.04, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.72, 0.64, 0.16, 0.36, 8, 0.04, 0.04, oct_rot)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.36, 0.0), 0.62, 0.032, 20, 6)
	# 4 stabilizer outriggers with hazard caps
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_bevel_box("mat_1_gunmetal", Transform3D(Basis(Vector3.UP, ang), dir * 0.78 + Vector3(0.0, 0.08, 0.0)), Vector3(0.26, 0.18, 0.28), 0.025)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 0.88 + Vector3(0.0, 0.08, 0.0)), Vector3(0.20, 0.08, 0.06))


func _build_flak_turret() -> void:
	# Pivot at (0, 0.36, 0): Slewing quad-barrel CIWS turret head + side radar dish + optic pod
	_add_bevel_box("mat_5_ceramic", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.22, -0.06)), Vector3(0.84, 0.42, 0.88), 0.07)
	_add_bevel_box("mat_1_gunmetal", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.26, -0.52)), Vector3(0.64, 0.30, 0.28), 0.04)
	var dish_c := Vector3(0.54, 0.46, -0.10)
	_add_strut("mat_2_titanium", Vector3(0.38, 0.30, -0.10), dish_c, 0.05, 0.04, 6, false)
	_add_chamfered_prism("mat_2_titanium", dish_c, 0.24, 0.18, -0.04, 0.06, 10, 0.02, 0.02)
	_add_dome("mat_3_emissive", Vector3(-0.46, 0.38, 0.16), 0.11, 1.0, 12, 5, -PI * 0.5, PI * 0.5)
	_add_bevel_box("mat_1_gunmetal", Transform3D(Basis.IDENTITY, Vector3(-0.46, 0.36, 0.04)), Vector3(0.20, 0.22, 0.28), 0.03)

	var pitch := deg_to_rad(-38.0)
	var gun_xf := Transform3D(Basis(Vector3.RIGHT, pitch), Vector3(0.0, 0.34, 0.22))
	_add_bevel_box("mat_1_gunmetal", gun_xf, Vector3(0.52, 0.28, 0.36), 0.04)
	for ox in [-0.17, 0.17]:
		for oy in [-0.07, 0.07]:
			var p0 := gun_xf * Vector3(ox, oy, 0.10)
			var p1 := gun_xf * Vector3(ox, oy, 0.96)
			_add_strut("mat_2_titanium", p0, p1, 0.046, 0.036, 8, true)
			var pm0 := gun_xf * Vector3(ox, oy, 0.86)
			var pm1 := gun_xf * Vector3(ox, oy, 0.98)
			_add_strut("mat_1_gunmetal", pm0, pm1, 0.056, 0.052, 8, false)
	_add_box("mat_3_emissive", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.44, 0.28)), Vector3(0.42, 0.06, 0.08))


func _build_cannon() -> void:
	# Heavy Railgun / Offense Artillery static bunker base (turret moved to AnimTurret at Y=0.48)
	var oct_rot := PI / 8.0
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.18, 1.04, -0.06, 0.22, 8, 0.05, 0.05, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.98, 0.86, 0.20, 0.48, 8, 0.05, 0.05, oct_rot)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.48, 0.0), 0.84, 0.042, 24, 6)
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_bevel_box("mat_1_gunmetal", Transform3D(Basis(Vector3.UP, ang), dir * 1.06 + Vector3(0.0, 0.12, 0.0)), Vector3(0.38, 0.26, 0.36), 0.04)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 1.20 + Vector3(0.0, 0.10, 0.0)), Vector3(0.30, 0.12, 0.08))


func _build_cannon_turret() -> void:
	# Pivot at (0, 0.48, 0): Slewing heavy railgun turret + twin magnetic accelerator rails
	_add_bevel_box("mat_5_ceramic", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.30, -0.10)), Vector3(1.10, 0.56, 1.18), 0.09)
	_add_bevel_box("mat_1_gunmetal", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.34, -0.74)), Vector3(0.86, 0.44, 0.36), 0.05)
	_add_box("mat_3_emissive", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.38, -0.92)), Vector3(0.62, 0.14, 0.06))

	var pitch := deg_to_rad(-26.0)
	var gun_xf := Transform3D(Basis(Vector3.RIGHT, pitch), Vector3(0.0, 0.40, 0.18))
	_add_bevel_box("mat_2_titanium", gun_xf * Transform3D(Basis.IDENTITY, Vector3(0.0,  0.14, 0.72)), Vector3(0.28, 0.11, 1.48), 0.025)
	_add_bevel_box("mat_2_titanium", gun_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -0.14, 0.72)), Vector3(0.28, 0.11, 1.48), 0.025)
	_add_bevel_box("mat_0_livery", gun_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.28)), Vector3(0.42, 0.40, 0.58), 0.05)
	_add_box("mat_3_emissive", gun_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.78)), Vector3(0.16, 0.14, 1.36))
	for zc in [0.76, 1.06, 1.32]:
		_add_bevel_box("mat_1_gunmetal", gun_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, zc)), Vector3(0.36, 0.36, 0.10), 0.02)


func _build_mortar_hub() -> void:
	# Heavy Siege Mortar Battery static recoil-spade base (turret/tube moved to AnimTurret at Y=0.54)
	var oct_rot := PI / 8.0
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 1.24, 1.12, -0.06, 0.24, 8, 0.05, 0.05, oct_rot)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 1.08, 0.96, 0.22, 0.54, 8, 0.05, 0.05, oct_rot)
	_add_ring_band("mat_3_emissive", Vector3.ZERO, 0.80, 0.94, 0.52, 0.60, 16, oct_rot, true)
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_bevel_box("mat_1_gunmetal", Transform3D(Basis(Vector3.UP, ang), dir * 1.12 + Vector3(0.0, 0.16, 0.0)), Vector3(0.48, 0.34, 0.42), 0.04)
		_add_box("mat_4_hazard", Transform3D(Basis(Vector3.UP, ang), dir * 1.26 + Vector3(0.0, 0.12, 0.0)), Vector3(0.40, 0.14, 0.08))


func _build_mortar_hub_turret() -> void:
	# Pivot at (0, 0.54, 0): Slewing trunnion cheeks + hydraulic recoil struts + high-angle siege mortar tube
	for sx in [-0.52, 0.52]:
		_add_bevel_box("mat_5_ceramic", Transform3D(Basis.IDENTITY, Vector3(sx, 0.28, -0.08)), Vector3(0.28, 0.68, 0.96), 0.05)
		_add_strut("mat_2_titanium", Vector3(sx * 1.2, -0.10, 0.48), Vector3(sx * 0.82, 0.64, 0.12), 0.075, 0.06, 8, true)

	var pitch := deg_to_rad(-62.0)
	var m_xf := Transform3D(Basis(Vector3.RIGHT, pitch), Vector3(0.0, 0.32, -0.06))
	var p_breech := m_xf * Vector3(0.0, 0.0, -0.34)
	var p_mid := m_xf * Vector3(0.0, 0.0, 0.42)
	_add_strut("mat_1_gunmetal", p_breech, p_mid, 0.38, 0.34, 14, true)
	_add_strut("mat_2_titanium", p_mid, m_xf * Vector3(0.0, 0.0, 1.21), 0.30, 0.27, 16, true)
	_add_strut("mat_1_gunmetal", m_xf * Vector3(0.0, 0.0, 1.06), m_xf * Vector3(0.0, 0.0, 1.24), 0.36, 0.34, 14, false)
	_add_strut("mat_1_gunmetal", m_xf * Vector3(0.0, 0.0, 1.235), m_xf * Vector3(0.0, 0.0, 1.25), 0.22, 0.22, 14, true)
	var ring_rot := m_xf.basis * Basis(Vector3.RIGHT, PI * 0.5)
	_add_torus("mat_3_emissive", m_xf * Vector3(0.0, 0.0, 0.46), 0.35, 0.048, 20, 8, ring_rot)
	_add_torus("mat_3_emissive", m_xf * Vector3(0.0, 0.0, 0.78), 0.32, 0.042, 20, 8, ring_rot)
	_add_torus("mat_4_hazard", m_xf * Vector3(0.0, 0.0, 1.14), 0.36, 0.032, 16, 6, ring_rot)


# =============================================================================
# 3. KEY WEAPONS & DEPLOYABLE UNITS
# =============================================================================

func _build_thumper() -> void:
	# Seismic Kinetic Hammer static outer frame & guide rails (central pounding hammer weight in AnimPiston)
	_add_ring_band("mat_5_ceramic", Vector3.ZERO, 0.26, 0.34, -0.16, 0.16, 8, PI / 8.0)
	_add_ring_band("mat_4_hazard", Vector3.ZERO, 0.28, 0.355, -0.22, -0.14, 8, PI / 8.0)
	_add_ring_band("mat_4_hazard", Vector3.ZERO, 0.26, 0.33, 0.16, 0.24, 8, PI / 8.0)
	# 4 external hydraulic shock-piston guide rails
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_2_titanium", dir * 0.34 + Vector3(0.0, -0.28, 0.0), dir * 0.32 + Vector3(0.0, 0.32, 0.0), 0.038, 0.032, 6, true)


func _build_thumper_piston() -> void:
	# Pivot at (0, 0, 0): Heavy central seismic kinetic hammer weight pounding vertically
	_add_lathe("mat_1_gunmetal", Vector3.ZERO, [
		Vector2(0.04, -0.44),
		Vector2(0.24, -0.32),
		Vector2(0.25,  0.22),
		Vector2(0.20,  0.36),
		Vector2(0.12,  0.44),
	], 8, PI / 8.0, false)
	_add_torus("mat_3_emissive", Vector3(0.0, -0.04, 0.0), 0.27, 0.034, 18, 6)
	_add_torus("mat_3_emissive", Vector3(0.0,  0.10, 0.0), 0.27, 0.034, 18, 6)


func _build_repair() -> void:
	# Nanite Repair Drone / Capsule (orbiting nanite-emitter halo arm in AnimSpinner at Y=0.06)
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 0.28, 0.30, -0.16, 0.18, 8, 0.04, 0.04, PI / 8.0)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.22, 0.16, -0.22, -0.14, 8, 0.02, 0.02, PI / 8.0)
	_add_dome("mat_0_livery", Vector3(0.0, 0.16, 0.0), 0.24, 0.50, 16, 6, 0.0, PI * 0.5)
	_add_torus("mat_3_emissive", Vector3(0.0, 0.02, 0.0), 0.295, 0.040, 20, 6)
	_add_box("mat_3_emissive", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.28, 0.0)), Vector3(0.24, 0.06, 0.075))
	_add_box("mat_3_emissive", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.28, 0.0)), Vector3(0.075, 0.06, 0.24))


func _build_repair_spinner() -> void:
	# Pivot at (0, 0.06, 0): Orbiting nanite-emitter halo ring + 3 articulated projector arms
	_add_torus("mat_2_titanium", Vector3.ZERO, 0.36, 0.024, 20, 6)
	for k in range(3):
		var ang := float(k) * (TAU / 3.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_2_titanium", dir * 0.36, dir * 0.42 + Vector3(0.0, 0.12, 0.0), 0.028, 0.020, 6, false)
		_add_dome("mat_3_emissive", dir * 0.42 + Vector3(0.0, 0.13, 0.0), 0.048, 1.0, 8, 4, -PI * 0.5, PI * 0.5)


func _build_spike() -> void:
	# Moonbase Commander-inspired Blazing Starburst Energy Weapon Payload (centered at 0,0,0, NOT a building!)
	# Central incandescent faceted plasma core
	_add_dome("mat_3_emissive", Vector3.ZERO, 0.18, 1.0, 18, 8, -PI * 0.5, PI * 0.5)
	# Twin interlocking dark gunmetal & titanium gyro containment rings
	_add_torus("mat_1_gunmetal", Vector3.ZERO, 0.24, 0.028, 20, 6, Basis(Vector3(1.0, 0.0, 0.4).normalized(), deg_to_rad(38.0)))
	_add_torus("mat_2_titanium", Vector3.ZERO, 0.23, 0.022, 20, 6, Basis(Vector3(-0.4, 0.0, 1.0).normalized(), deg_to_rad(-38.0)))
	# 6 razor-sharp cardinal starburst energy blades (±X, ±Y, ±Z)
	var card_dirs := [
		Vector3( 1,  0,  0), Vector3(-1,  0,  0),
		Vector3( 0,  1,  0), Vector3( 0, -1,  0),
		Vector3( 0,  0,  1), Vector3( 0,  0, -1),
	]
	for d in card_dirs:
		# Glowing plasma starburst lance
		_add_strut("mat_3_emissive", d * 0.14, d * 0.54, 0.072, 0.006, 4, false)
		# Sleek machined titanium spine collar near root
		_add_strut("mat_2_titanium", d * 0.15, d * 0.30, 0.082, 0.042, 4, false)
	# 8 angled diagonal spiked light-lances for unmistakable 14-point starburst silhouette
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var dd := Vector3(sx, sy, sz).normalized()
				_add_strut("mat_2_titanium", dd * 0.15, dd * 0.34, 0.040, 0.014, 4, false)
				_add_strut("mat_3_emissive", dd * 0.28, dd * 0.42, 0.024, 0.005, 4, false)


func _build_flare() -> void:
	# Tactical Illumination & Recon Flare (footprint R<=0.28, Y=[-0.38, 0.42])
	# Aerodynamic nosecone & tail housing
	_add_lathe("mat_5_ceramic", Vector3.ZERO, [
		Vector2(0.14, 0.18),
		Vector2(0.11, 0.32),
		Vector2(0.02, 0.42),
	], 12, 0.0, true)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.15, 0.16, -0.34, -0.16, 8, 0.03, 0.02, PI / 8.0)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.16, 0.15, 0.14, 0.22, 8, 0.02, 0.02, PI / 8.0)
	# Central caged luminous magnesium/plasma lantern core
	_add_lathe("mat_3_emissive", Vector3.ZERO, [
		Vector2(0.12, -0.18),
		Vector2(0.15,  0.00),
		Vector2(0.12,  0.18),
	], 16, 0.0, true)
	# 4 protective titanium cage ribs + 4 swept stabilizer fins
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_2_titanium", dir * 0.155 + Vector3(0.0, -0.18, 0.0), dir * 0.155 + Vector3(0.0, 0.18, 0.0), 0.022, 0.022, 6, true)
		var fin_xf := Transform3D(Basis(Vector3.UP, ang), Vector3.ZERO)
		_add_fin("mat_0_livery", fin_xf, 0.27, -0.34, -0.14, -0.38, -0.24, 0.028)


func _build_missile() -> void:
	# Tactical Guided Missile (footprint R<=0.38, Y=[-0.49, 0.72])
	# Sleek ogive warhead nosecone
	_add_lathe("mat_5_ceramic", Vector3.ZERO, [
		Vector2(0.14,  0.26),
		Vector2(0.12,  0.46),
		Vector2(0.06,  0.62),
		Vector2(0.01,  0.72),
	], 16, 0.0, true)
	# Glowing seeker-eye band + hazard warhead collar
	_add_torus("mat_3_emissive", Vector3(0.0, 0.44, 0.0), 0.125, 0.022, 18, 6)
	_add_ring_band("mat_4_hazard", Vector3.ZERO, 0.12, 0.15, 0.22, 0.30, 12, 0.0, true)
	# Main armored fuselage
	_add_lathe("mat_0_livery", Vector3.ZERO, [
		Vector2(0.135, -0.34),
		Vector2(0.145,  0.24),
	], 14, 0.0, true)
	# Flared titanium rocket nozzle + glowing thruster throat
	_add_lathe("mat_2_titanium", Vector3.ZERO, [
		Vector2(0.16, -0.49),
		Vector2(0.10, -0.34),
	], 14, 0.0, true)
	_add_dome("mat_3_emissive", Vector3(0.0, -0.45, 0.0), 0.10, 0.6, 12, 5, -PI * 0.5, 0.0)
	# 4 cruciform swept tail fins + 4 forward guidance canards
	for k in range(4):
		var ang := float(k) * (PI * 0.5)
		var fin_xf := Transform3D(Basis(Vector3.UP, ang), Vector3.ZERO)
		_add_fin("mat_1_gunmetal", fin_xf, 0.36, -0.38, -0.06, -0.44, -0.24, 0.032)
		_add_fin("mat_2_titanium", fin_xf, 0.24,  0.12,  0.26,  0.08,  0.18, 0.024)


func _build_bunker_buster() -> void:
	# Tsar / Heavy Thermonuclear Bunker-Buster Warhead (footprint R<=0.42, Y=[-0.54, 0.74])
	# Hardened tungsten penetrator nosecone
	_add_lathe("mat_2_titanium", Vector3.ZERO, [
		Vector2(0.20,  0.34),
		Vector2(0.14,  0.56),
		Vector2(0.02,  0.74),
	], 14, 0.0, true)
	# Stepped heavy armored warhead body
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.26, 0.23, -0.36, 0.36, 8, 0.05, 0.04, PI / 8.0)
	_add_chamfered_prism("mat_0_livery", Vector3.ZERO, 0.28, 0.27, -0.14, 0.18, 8, 0.04, 0.03, PI / 8.0)
	# Bold hazard radiation bands
	_add_ring_band("mat_4_hazard", Vector3.ZERO, 0.22, 0.29, 0.18, 0.27, 8, PI / 8.0)
	_add_ring_band("mat_4_hazard", Vector3.ZERO, 0.22, 0.29, -0.24, -0.15, 8, PI / 8.0)
	# 4 recessed glowing fusion-core containment slots
	for k in range(4):
		var ang := float(k) * (PI * 0.5) + PI * 0.25
		var xf := Transform3D(Basis(Vector3.UP, ang), Vector3(sin(ang) * 0.27, 0.02, cos(ang) * 0.27))
		_add_box("mat_3_emissive", xf, Vector3(0.10, 0.26, 0.06))
	# Heavy booster nozzle + glowing exhaust core
	_add_lathe("mat_2_titanium", Vector3.ZERO, [Vector2(0.24, -0.54), Vector2(0.18, -0.36)], 12, 0.0, true)
	_add_dome("mat_3_emissive", Vector3(0.0, -0.50, 0.0), 0.16, 0.5, 12, 4, -PI * 0.5, 0.0)
	# 6 heavy swept tail fins + stabilizer ring
	for k in range(6):
		var ang := float(k) * (TAU / 6.0)
		var fin_xf := Transform3D(Basis(Vector3.UP, ang), Vector3.ZERO)
		_add_fin("mat_1_gunmetal", fin_xf, 0.41, -0.46, -0.12, -0.50, -0.28, 0.036)
	_add_torus("mat_2_titanium", Vector3(0.0, -0.40, 0.0), 0.36, 0.028, 20, 6)


func _build_mine() -> void:
	# Proximity Plasma Mine (footprint R<=0.60, Y=[-0.04, 0.32], CoreGlow at Y=0.32)
	_add_chamfered_prism("mat_1_gunmetal", Vector3.ZERO, 0.54, 0.46, -0.04, 0.14, 6, 0.03, 0.03)
	_add_chamfered_prism("mat_5_ceramic", Vector3.ZERO, 0.42, 0.34, 0.12, 0.24, 6, 0.03, 0.03)
	_add_torus("mat_4_hazard", Vector3(0.0, 0.14, 0.0), 0.46, 0.028, 18, 6)
	# Central glowing proximity sensor dome + crosshair titanium cage
	_add_dome("mat_3_emissive", Vector3(0.0, 0.22, 0.0), 0.18, 0.65, 16, 6, 0.0, PI * 0.5)
	_add_box("mat_2_titanium", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.28, 0.0)), Vector3(0.40, 0.04, 0.05))
	_add_box("mat_2_titanium", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.28, 0.0)), Vector3(0.05, 0.04, 0.40))
	# 6 angled perimeter armor claws
	for k in range(6):
		var ang := float(k) * (TAU / 6.0)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		_add_strut("mat_2_titanium", dir * 0.44 + Vector3(0.0, 0.12, 0.0), dir * 0.60 + Vector3(0.0, 0.02, 0.0), 0.055, 0.022, 6, false)


func _build_crawler() -> void:
	# Autonomous Siege Walker / Spider-Drone (footprint R<=0.80, Y=[-0.01, 0.74])
	# Aggressive chamfered hexagonal armored carapace
	_add_chamfered_prism("mat_0_livery", Vector3(0.0, 0.26, 0.0), 0.48, 0.42, 0.0, 0.22, 6, 0.04, 0.04)
	_add_chamfered_prism("mat_5_ceramic", Vector3(0.0, 0.46, -0.02), 0.38, 0.26, 0.0, 0.18, 6, 0.04, 0.04)
	# Glowing forward optic visor slit + armored brow
	_add_bevel_box("mat_1_gunmetal", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.44, 0.38)), Vector3(0.42, 0.18, 0.22), 0.03)
	_add_box("mat_3_emissive", Transform3D(Basis.IDENTITY, Vector3(0.0, 0.44, 0.49)), Vector3(0.32, 0.08, 0.05))
	# Dorsal mini-reactor core + rear exhaust thrusters
	_add_dome("mat_3_emissive", Vector3(0.0, 0.62, -0.04), 0.16, 0.65, 14, 6, 0.0, PI * 0.5)
	_add_torus("mat_2_titanium", Vector3(0.0, 0.64, -0.04), 0.18, 0.025, 16, 6)
	for sx in [-0.20, 0.20]:
		_add_bevel_box("mat_1_gunmetal", Transform3D(Basis.IDENTITY, Vector3(sx, 0.42, -0.44)), Vector3(0.14, 0.14, 0.22), 0.02)
		_add_box("mat_4_hazard", Transform3D(Basis.IDENTITY, Vector3(sx, 0.48, -0.34)), Vector3(0.12, 0.05, 0.10))

	# 6 articulated bent spider-legs with knee joints & spiked footpads
	var leg_angles := [-52.0, 0.0, 52.0, 128.0, 180.0, 232.0]
	for deg in leg_angles:
		var ang := deg_to_rad(deg)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var p_hip := dir * 0.40 + Vector3(0.0, 0.34, 0.0)
		var p_knee := dir * 0.68 + Vector3(0.0, 0.48, 0.0)
		var p_foot := dir * 0.78 + Vector3(0.0, 0.01, 0.0)
		_add_strut("mat_1_gunmetal", p_hip, p_knee, 0.065, 0.055, 6, false)
		_add_dome("mat_2_titanium", p_knee, 0.068, 1.0, 8, 4, -PI * 0.5, PI * 0.5)
		_add_strut("mat_2_titanium", p_knee, p_foot, 0.055, 0.030, 6, false)


# =============================================================================
# FALLBACK OBJ PARSER (FOR UNCHANGED AUXILIARY MESHES)
# =============================================================================

func _parse_obj_to_array_mesh(path: String) -> ArrayMesh:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null

	var positions: Array[Vector3] = []
	var normals: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var groups: Dictionary = {}
	var group_order: Array[String] = []
	var current_mat := "mat_5_ceramic"

	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		if line.begins_with("v "):
			var parts := line.split(" ", false)
			if parts.size() >= 4:
				positions.append(Vector3(parts[1].to_float(), parts[2].to_float(), parts[3].to_float()))
		elif line.begins_with("vn "):
			var parts := line.split(" ", false)
			if parts.size() >= 4:
				normals.append(Vector3(parts[1].to_float(), parts[2].to_float(), parts[3].to_float()).normalized())
		elif line.begins_with("vt "):
			var parts := line.split(" ", false)
			if parts.size() >= 3:
				uvs.append(Vector2(parts[1].to_float(), parts[2].to_float()))
		elif line.begins_with("usemtl "):
			current_mat = line.substr(7).strip_edges()
			if not groups.has(current_mat):
				groups[current_mat] = PackedInt32Array()
				group_order.append(current_mat)
		elif line.begins_with("f "):
			var parts := line.split(" ", false)
			if parts.size() >= 4:
				if not groups.has(current_mat):
					groups[current_mat] = PackedInt32Array()
					group_order.append(current_mat)
				var i0 := parts[1].split("/")[0].to_int() - 1
				var i1 := parts[2].split("/")[0].to_int() - 1
				var i2 := parts[3].split("/")[0].to_int() - 1
				var arr: PackedInt32Array = groups[current_mat]
				arr.append(i0)
				arr.append(i2)
				arr.append(i1)
				groups[current_mat] = arr

	var am := ArrayMesh.new()
	var surf_idx := 0
	for mname in group_order:
		var tri_indices: PackedInt32Array = groups[mname]
		if tri_indices.is_empty():
			continue
		var remap: Dictionary = {}
		var s_pos := PackedVector3Array()
		var s_norm := PackedVector3Array()
		var s_uv := PackedVector2Array()
		var s_idx := PackedInt32Array()
		for orig_i in tri_indices:
			var new_i: int
			if remap.has(orig_i):
				new_i = remap[orig_i]
			else:
				new_i = s_pos.size()
				remap[orig_i] = new_i
				s_pos.append(positions[orig_i])
				s_norm.append(normals[orig_i] if orig_i < normals.size() else Vector3.UP)
				s_uv.append(uvs[orig_i] if orig_i < uvs.size() else Vector2.ZERO)
			s_idx.append(new_i)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s_pos
		arrays[Mesh.ARRAY_NORMAL] = s_norm
		arrays[Mesh.ARRAY_TEX_UV] = s_uv
		arrays[Mesh.ARRAY_INDEX] = s_idx
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		am.surface_set_name(surf_idx, mname)
		if _mat_cache.has(mname):
			am.surface_set_material(surf_idx, _mat_cache[mname])
		surf_idx += 1

	return am
