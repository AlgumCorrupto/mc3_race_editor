class_name VaLoose
extends RefCounted
## Ambient vehicles stored as loose folders: `<game path>/assets/vehicle/<va_name>/` with a `<va_name>.type`, a `.skel`
## and text `.mesh` files (the form the vehicles have in the game's art folders, same as the `va_list` zip).
##
##   .type  : `lodgroup { mesh { high <n> <file> <bone id> <file> <bone id> ... <switch distance> } }`
##   .skel  : nested `boneN name { offset x y z ... }`; a mesh sits on the bone whose index is its bone id
##   .mesh  : text. `Pos n { x y z ... }`, `Nrm n { ... }`, `Adj n { P i / N i / C0 i / T0 i ... }` (one corner per
##            4 lines: position and normal index) and `Prim { Type TRISTRIP|TRISTRIP2  Idx n { corner indices } }`.
##            Triangle strips, alternating winding. Not decoded: UVs, colours, textures, materials.
## Wheel meshes are centred on their own origin, so they are moved by their bone's offset (summed up the skeleton).
## The brake-light bones are at +Z, so the cars face -Z in the files: FACING_YAW_DEG turns them to face +Z.

const FACING_YAW_DEG := 180.0

static var _cache: Dictionary = {} ## folder path -> VaPack.Model (null = not readable)
static var _index: Dictionary = {} ## "<game path>" -> { lower-case vehicle name -> folder path }
static var _index_for: String = "<unset>"
static var last_error: String = "" ## why the last model() call gave null (shown in the model tooltip + printed to the console)

static func _fail(vehicle: String, why: String) -> VaPack.Model:
	last_error = "%s: %s" % [vehicle, why]
	push_warning("VaLoose " + last_error)
	return null

## <game path>/assets/vehicle (folders matched case-insensitively), or "" when it is not there.
static func vehicle_dir() -> String:
	var dir := Settings.game_path
	if dir == "":
		return ""
	for part in ["assets", "vehicle"]:
		var next := ""
		if DirAccess.dir_exists_absolute(dir):
			for e in DirAccess.get_directories_at(dir):
				if e.to_lower() == part:
					next = dir.path_join(e)
					break
		if next == "":
			return ""
		dir = next
	return dir

static func invalidate() -> void:
	_cache.clear()
	_index.clear()
	_index_for = "<unset>"

## Every va_* folder that has a .type file: lower-case name -> folder.
static func folders() -> Dictionary:
	if _index_for == Settings.game_path:
		return _index
	_index_for = Settings.game_path
	_index = {}
	var root := vehicle_dir()
	if root != "":
		for d in DirAccess.get_directories_at(root):
			if d.to_lower().begins_with("va_") and _find_type(root.path_join(d), d) != "":
				_index[d.to_lower()] = root.path_join(d)
	return _index

static func vehicle_names() -> PackedStringArray:
	var out := PackedStringArray()
	for k in folders():
		out.append(k)
	out.sort()
	return out

static func has_vehicle(vehicle: String) -> bool:
	return folders().has(vehicle.to_lower())

## The model of `vehicle`, or null when there is no such folder / it has no readable geometry.
static func model(vehicle: String, wheels: bool = true) -> VaPack.Model:
	var folder: String = folders().get(vehicle.to_lower(), "")
	if folder == "":
		if vehicle_dir() == "":
			last_error = "<game path>/assets/vehicle not found (game path = '%s')" % Settings.game_path
		else:
			last_error = "no folder %s with a %s.type in %s" % [vehicle, vehicle, vehicle_dir()]
		return null
	var key := "%s|%s" % [folder, wheels]
	if _cache.has(key):
		return _cache[key]
	var m := _build(folder, vehicle, wheels)
	_cache[key] = m
	return m

static func _find_type(folder: String, vehicle: String) -> String:
	for f in DirAccess.get_files_at(folder):
		if f.to_lower() == vehicle.to_lower() + ".type":
			return folder.path_join(f)
	return ""

static func _file_ci(folder: String, name: String) -> String:
	var lc := name.to_lower()
	for f in DirAccess.get_files_at(folder):
		if f.to_lower() == lc:
			return folder.path_join(f)
	return ""

static func _build(folder: String, vehicle: String, wheels: bool) -> VaPack.Model:
	var type_path := _find_type(folder, folder.get_file())
	if type_path == "":
		return _fail(vehicle, "no .type file")
	var type_text := FileAccess.get_file_as_string(type_path)
	var pieces := _high_pieces(type_text)
	if pieces.is_empty():
		return _fail(vehicle, "no 'high <n> <file> <bone> ...' line in the .type (%d bytes read)" % type_text.length())
	var bones := _skeleton(_file_ci(folder, folder.get_file() + ".skel"))
	var mesh := ArrayMesh.new()
	var out := VaPack.Model.new()
	var kinds := PackedStringArray()
	var have := false
	var bounds := AABB()
	var turn := Basis(Vector3.UP, deg_to_rad(FACING_YAW_DEG))
	# One surface per kind (body, wheel): a vehicle is two draw calls however many pieces its .type lists, and a race can hold
	# a couple of hundred of them.
	var pos_by_kind := {} # kind -> PackedVector3Array
	var nrm_by_kind := {} # kind -> PackedVector3Array
	for p in pieces:
		var fname: String = p["file"]
		var kind := _kind(fname)
		if kind == "shadow" or kind == "light" or (kind == "wheel" and not wheels):
			continue
		var path := _file_ci(folder, fname)
		if path == "":
			push_warning("VaLoose %s: mesh %s listed in the .type is not in the folder" % [vehicle, fname])
			continue
		var geo := _read_mesh(FileAccess.get_file_as_string(path))
		var verts: PackedVector3Array = geo[0]
		var normals: PackedVector3Array = geo[1]
		if verts.is_empty():
			push_warning("VaLoose %s: %s gave no triangles (mesh text not understood)" % [vehicle, fname])
			continue
		var shift: Vector3 = bones.get(int(p["bone"]), Vector3.ZERO)
		for i in verts.size():
			verts[i] = turn * (verts[i] + shift)
			normals[i] = turn * normals[i]
		# Take the packed arrays out, grow them, put them back: appending to a copy made by a cast would be lost.
		var pv: PackedVector3Array = pos_by_kind.get(kind, PackedVector3Array())
		pv.append_array(verts)
		pos_by_kind[kind] = pv
		var nv: PackedVector3Array = nrm_by_kind.get(kind, PackedVector3Array())
		nv.append_array(normals)
		nrm_by_kind[kind] = nv
		for v in verts:
			if not have:
				bounds = AABB(v, Vector3.ZERO)
				have = true
			else:
				bounds = bounds.expand(v)
	for kind in ["body", "wheel"]:
		if not pos_by_kind.has(kind):
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos_by_kind[kind]
		arrays[Mesh.ARRAY_NORMAL] = nrm_by_kind[kind]
		var before := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mesh.get_surface_count() > before: # only a surface that exists gets a kind
			kinds.append(kind)
	if not have or mesh.get_surface_count() == 0:
		return _fail(vehicle, "none of the %d pieces gave triangles" % pieces.size())
	out.mesh = mesh
	out.kinds = kinds
	out.bounds = bounds
	out.is_loose = true
	return out

static func _kind(fname: String) -> String:
	var lc := fname.to_lower()
	if lc.contains("shadow"):
		return "shadow"
	if lc.contains("hlight") or lc.contains("glow"):
		return "light"
	if lc.begins_with("whl") or lc.contains("_whl"):
		return "wheel"
	return "body"

## The (file, bone id) pairs of the first `high` line of the .type file.
static func _high_pieces(text: String) -> Array:
	var out: Array = []
	for line in text.split("\n"):
		var t := line.strip_edges()
		if not t.begins_with("high "):
			continue
		var tok := t.split(" ", false)
		# high <n> (file bone)*n <distance>
		var n := int(tok[1])
		var i := 2
		for _k in n:
			if i + 1 >= tok.size():
				break
			out.append({"file": tok[i], "bone": int(tok[i + 1])})
			i += 2
		return out
	return out

## bone index -> offset summed up its parents.
static func _skeleton(path: String) -> Dictionary:
	var out := {}
	if path == "":
		return out
	var stack: Array = [] # of {id, offset}
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var t := line.strip_edges()
		if t.begins_with("bone") and t.ends_with("{"):
			var tok := t.split(" ", false)
			var id_text := tok[0].substr(4)
			if id_text.is_valid_int():
				stack.append({"id": int(id_text), "offset": Vector3.ZERO})
		elif t.begins_with("offset ") and not stack.is_empty():
			var f := t.split(" ", false)
			if f.size() >= 4:
				stack[stack.size() - 1]["offset"] = Vector3(float(f[1]), float(f[2]), float(f[3]))
				var sum := Vector3.ZERO
				for b in stack:
					sum += b["offset"]
				out[stack[stack.size() - 1]["id"]] = sum
		elif t == "}" and not stack.is_empty():
			stack.pop_back()
	return out

## [positions, normals] of the triangles of a text .mesh.
static func _read_mesh(text: String) -> Array:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var adj_p := PackedInt32Array()
	var adj_n := PackedInt32Array()
	var strips: Array = []
	var section := ""
	for line in text.split("\n"):
		var t := line.strip_edges()
		if section == "":
			if t.begins_with("Pos ") and t.ends_with("{"):
				section = "pos"
			elif t.begins_with("Nrm ") and t.ends_with("{"):
				section = "nrm"
			elif t.begins_with("Adj ") and t.ends_with("{"):
				section = "adj"
			elif t.begins_with("Idx ") and t.contains("{"):
				var a := t.get_slice("{", 1).get_slice("}", 0).split(" ", false)
				var idx := PackedInt32Array()
				for s in a:
					idx.append(int(s))
				strips.append(idx)
			continue
		if t == "}":
			section = ""
			continue
		match section:
			"pos":
				var f := t.split_floats("\t", false) if t.contains("\t") else t.split_floats(" ", false)
				if f.size() >= 3:
					pos.append(Vector3(f[0], f[1], f[2]))
			"nrm":
				var f := t.split_floats("\t", false) if t.contains("\t") else t.split_floats(" ", false)
				if f.size() >= 3:
					nrm.append(Vector3(f[0], f[1], f[2]))
			"adj":
				if t.begins_with("P "):
					adj_p.append(int(t.substr(2)))
				elif t.begins_with("N "):
					adj_n.append(int(t.substr(2)))
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	for s in strips:
		var idx: PackedInt32Array = s
		for i in range(2, idx.size()):
			var tri := [idx[i - 2], idx[i - 1], idx[i]] if i % 2 == 0 else [idx[i - 1], idx[i - 2], idx[i]]
			if tri[0] == tri[1] or tri[1] == tri[2] or tri[0] == tri[2]:
				continue
			var ok := true
			for c in tri:
				if c < 0 or c >= adj_p.size() or adj_p[c] >= pos.size():
					ok = false
			if not ok:
				continue
			for c in tri:
				verts.append(pos[adj_p[c]])
				var ni: int = adj_n[c] if c < adj_n.size() else -1
				normals.append(nrm[ni] if ni >= 0 and ni < nrm.size() else Vector3.UP)
	return [verts, normals]
