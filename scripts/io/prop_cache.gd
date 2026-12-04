class_name PropCache
extends RefCounted
## Cache of the decoded prop geometry (PropMeshFile), one binary scene per prop pack, next to the city cache:
##   Linux   ~/.local/share/RaceEditor/cache/props/<pack file name>.scn
##   Windows %APPDATA%\RaceEditor\cache\props\<pack file name>.scn
##   macOS   ~/Library/Application Support/RaceEditor/cache/props/<pack file name>.scn
##
## Scene layout:
##   Prop_<pack>  (Node3D)  meta: version, stamp
##     mesh  (MeshInstance3D)   the decoded mesh (missing when the pack has no geometry in the known layout:
##                              that outcome is cached too, so it is not retried on every start)
##
## An entry is valid only if its `stamp` (pack path + size + mtime, cache version, decoder version) matches the
## pack as it is now, so a changed pack or an updated decoder rebuilds it automatically.
## The folder is separate from the city cache, so "Clear cache" there is told apart from this one.

const CACHE_VERSION := 1 ## bump when the scene layout changes
const DIR := "user://cache/props"

## `source` is the city props pack a split type comes from ("" for a single-prop pack): its entries are named
## `<props pack>__<type pack>.scn` so they never collide with a real single-prop pack file.
static func cache_path(pack_path: String, source: String = "") -> String:
	return "%s/%s.scn" % [DIR, _key(pack_path, source)]

static func _key(pack_path: String, source: String) -> String:
	if source == "":
		return pack_path.get_file().get_basename()
	return "%s__%s" % [source.get_file().get_basename(), pack_path.get_file().get_basename()]

static func global_dir() -> String:
	return ProjectSettings.globalize_path(DIR)

## The size / mtime are those of the file that holds the bytes: the city props pack for a split type.
static func make_stamp(pack_path: String, source: String = "") -> String:
	var file := source if source != "" else pack_path
	var length := 0
	var f := FileAccess.open(file, FileAccess.READ)
	if f != null:
		length = f.get_length()
	return "c%d|d%d|%s:%d:%d" % [CACHE_VERSION, PropMeshFile.DECODER_VERSION, pack_path, length, FileAccess.get_modified_time(file)]

## {} when there is no valid entry; otherwise { "mesh": ArrayMesh or null (cached "no geometry") }.
static func try_load(pack_path: String, source: String = "") -> Dictionary:
	var path := cache_path(pack_path, source)
	if not FileAccess.file_exists(path):
		return {}
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		return {}
	var root := scene.instantiate()
	if root == null:
		return {}
	var result := {}
	if root.get_meta("version", -1) == CACHE_VERSION and root.get_meta("stamp", "") == make_stamp(pack_path, source):
		var mi := root.get_node_or_null("mesh") as MeshInstance3D
		result = {"mesh": mi.mesh as ArrayMesh if mi != null else null}
	root.free()
	return result

static func save(pack_path: String, mesh: ArrayMesh, source: String = "") -> bool:
	DirAccess.make_dir_recursive_absolute(DIR)
	var root := Node3D.new()
	root.name = "Prop_" + _key(pack_path, source)
	root.set_meta("version", CACHE_VERSION)
	root.set_meta("stamp", make_stamp(pack_path, source))
	if mesh != null:
		var mi := MeshInstance3D.new()
		mi.name = "mesh"
		mi.mesh = mesh
		root.add_child(mi)
		mi.owner = root
	var packed := PackedScene.new()
	var ok := packed.pack(root) == OK
	root.free()
	if not ok:
		return false
	return ResourceSaver.save(packed, cache_path(pack_path, source), ResourceSaver.FLAG_COMPRESS) == OK

## Delete all cached props. Returns how many files were removed.
static func clear() -> int:
	var n := 0
	for f in DirAccess.get_files_at(DIR):
		if f.get_extension() == "scn":
			DirAccess.remove_absolute(DIR.path_join(f))
			n += 1
	return n
