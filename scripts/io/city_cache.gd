class_name CityCache
extends RefCounted
## Per-city cache of the expensive-to-parse reference data: the bound meshes
## (<city>_bnd.pck) and the intersections (<city>.override).
##
## Stored as a binary PackedScene in the app's user data folder:
##   Linux   ~/.local/share/RaceEditor/cache/<city>.scn
##   Windows %APPDATA%\RaceEditor\cache\<city>.scn
##   macOS   ~/Library/Application Support/RaceEditor/cache/<city>.scn
## (project.godot sets a custom user dir name so the path is predictable.)
##
## Scene layout:
##   City_<city> (Node3D)  meta: version, stamp, intersection_ids, intersection_data,
##                               aib_* (packed arrays of the traffic network)
##     collision (MeshInstance3D)  meta: kind, polygons, vertices, material_ids
##     roads     (MeshInstance3D)  meta: ...
##
## A cache entry is valid only if its `stamp` (source paths + sizes + mtimes +
## cache version) matches the current source files, so editing or replacing a
## source file invalidates it automatically.

const CACHE_VERSION := 2
const DIR := "user://cache"

static func cache_path(city: String) -> String:
	return "%s/%s.scn" % [DIR, city]

static func global_dir() -> String:
	return ProjectSettings.globalize_path(DIR)

## Fingerprint of the source files ("" path = file not available).
static func make_stamp(override_path: String, bound_path: String, aib_path: String = "") -> String:
	return "v%d|%s|%s|%s" % [CACHE_VERSION, _file_stamp(override_path), _file_stamp(bound_path), _file_stamp(aib_path)]

static func _file_stamp(path: String) -> String:
	if path == "" or not FileAccess.file_exists(path):
		return "none"
	var f := FileAccess.open(path, FileAccess.READ)
	var length := f.get_length() if f != null else 0
	return "%s:%d:%d" % [path, length, FileAccess.get_modified_time(path)]

## Returns { "bounds": Dictionary, "intersections": Array[IntersectionData] }
## or {} if there is no valid cache entry.
static func try_load(city: String, stamp: String) -> Dictionary:
	var path := cache_path(city)
	if not FileAccess.file_exists(path):
		return {}
	var res := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
	var scene := res as PackedScene
	if scene == null:
		return {}
	var root := scene.instantiate()
	if root == null:
		return {}
	var result := {}
	if root.get_meta("version", -1) == CACHE_VERSION and root.get_meta("stamp", "") == stamp:
		result = {"bounds": _read_bounds(root), "intersections": _read_intersections(root), "aib": _read_aib(root)}
	root.free()
	return result

static func _read_aib(root: Node) -> AibData:
	if not root.has_meta("aib_node_pos"):
		return null
	var d := {}
	for key in AibData.new().pack():
		if not root.has_meta("aib_" + key):
			return null
		d[key] = root.get_meta("aib_" + key)
	return AibData.unpack(d)

static func _read_bounds(root: Node) -> Dictionary:
	var out := {}
	for child in root.get_children():
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var bm := BoundMesh.new()
		bm.kind = mi.get_meta("kind", 0)
		bm.mesh = mi.mesh as ArrayMesh
		bm.aabb = mi.mesh.get_aabb()
		bm.polygon_count = mi.get_meta("polygons", 0)
		bm.vertex_count = mi.get_meta("vertices", 0)
		bm.material_ids = mi.get_meta("material_ids", PackedInt32Array())
		out[bm.kind] = bm
	return out

static func _read_intersections(root: Node) -> Array[IntersectionData]:
	var out: Array[IntersectionData] = []
	var ids: PackedInt32Array = root.get_meta("intersection_ids", PackedInt32Array())
	var f: PackedFloat32Array = root.get_meta("intersection_data", PackedFloat32Array())
	for i in ids.size():
		var e := IntersectionData.new()
		e.id = ids[i]
		var o := i * 8
		e.position = Vector3(f[o], f[o + 1], f[o + 2])
		e.direction = Vector3(f[o + 3], f[o + 4], f[o + 5])
		e.radius_a = f[o + 6]
		e.radius_b = f[o + 7]
		out.append(e)
	return out

static func save(city: String, stamp: String, bounds: Dictionary, intersections: Array[IntersectionData], aib: AibData = null) -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var root := Node3D.new()
	root.name = "City_" + city
	root.set_meta("version", CACHE_VERSION)
	root.set_meta("stamp", stamp)
	var ids := PackedInt32Array()
	var f := PackedFloat32Array()
	for e in intersections:
		ids.append(e.id)
		f.append_array(PackedFloat32Array([e.position.x, e.position.y, e.position.z,
			e.direction.x, e.direction.y, e.direction.z, e.radius_a, e.radius_b]))
	if aib != null:
		var packed_aib := aib.pack()
		for key in packed_aib:
			root.set_meta("aib_" + key, packed_aib[key])
	root.set_meta("intersection_ids", ids)
	root.set_meta("intersection_data", f)
	for kind in bounds:
		var bm: BoundMesh = bounds[kind]
		var mi := MeshInstance3D.new()
		mi.name = "collision" if kind == BoundMesh.KIND_COLLISION else "roads"
		mi.mesh = bm.mesh
		mi.set_meta("kind", bm.kind)
		mi.set_meta("polygons", bm.polygon_count)
		mi.set_meta("vertices", bm.vertex_count)
		mi.set_meta("material_ids", bm.material_ids)
		root.add_child(mi)
		mi.owner = root
	var packed := PackedScene.new()
	var ok := packed.pack(root) == OK
	root.free()
	if not ok:
		return false
	return ResourceSaver.save(packed, cache_path(city), ResourceSaver.FLAG_COMPRESS) == OK

## Delete all cached cities. Returns how many files were removed.
static func clear() -> int:
	var n := 0
	for f in DirAccess.get_files_at(DIR):
		if f.get_extension() == "scn":
			DirAccess.remove_absolute(DIR.path_join(f))
			n += 1
	return n
