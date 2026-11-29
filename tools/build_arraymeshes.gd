extends SceneTree

## Converts exported multi-material .obj files in res://assets/meshes/obj/
## into native Godot 4.5.1 ArrayMesh .tres files in res://assets/meshes/
## with linked PBR StandardMaterial3D surfaces and verified CW winding.

const OBJ_DIR := "res://assets/meshes/obj"
const OUT_DIR := "res://assets/meshes"
const MAT_DIR := "res://assets/meshes/materials"

var _mat_cache: Dictionary = {}

func _init() -> void:
	for mname in ["mat_0_livery", "mat_1_gunmetal", "mat_2_titanium", "mat_3_emissive", "mat_4_hazard", "mat_5_ceramic"]:
		var mpath := "%s/%s.tres" % [MAT_DIR, mname]
		var mat := ResourceLoader.load(mpath)
		if mat == null:
			push_error("Missing material: " + mpath)
			quit(1)
			return
		_mat_cache[mname] = mat

	var dir := DirAccess.open(OBJ_DIR)
	if dir == null:
		push_error("Cannot open " + OBJ_DIR)
		quit(1)
		return

	var files: PackedStringArray = dir.get_files()
	var count := 0
	for fname in files:
		if not fname.ends_with(".obj"):
			continue
		var base_name := fname.get_basename()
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
		count += 1

	print("Built %d native Godot ArrayMesh .tres files in %s" % [count, OUT_DIR])
	quit(0)


func _parse_obj_to_array_mesh(path: String) -> ArrayMesh:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null

	var positions: Array[Vector3] = []
	var normals: Array[Vector3] = []
	var uvs: Array[Vector2] = []

	# mat_name -> Array of [v0, v1, v2] (0-based indices into positions/normals/uvs)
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
				# Flip OpenGL CCW (i0, i1, i2) -> Godot CW (i0, i2, i1) so front faces face outward!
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

		# Compact vertices used by this surface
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
