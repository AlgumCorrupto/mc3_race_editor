class_name PropLibrary
extends RefCounted
## The race props the Prop tool can place: every `*prop_race*.pck` in `<game path>/assets/resources/prop`
## (folders matched case-insensitively), preferring the ones named for the open race's
## city / time / weather (`sd_midnight_cloudy_s_prop_race_flare_01x.pck`), plus any pack added by hand
## with "Add .pck...". One entry per prop type.
## City props packs (`sd_midnight_rainy_props.pck`, many prop types in one file) are read too: each type inside
## is listed as if it were a pack of its own (see PropPackSplitter).

static var _extra: Array[PropTypeFile] = []
static var _cache: Dictionary = {} ## path -> PropTypeFile (null = not a prop pack)
static var _found: Dictionary = {} ## type name -> PropTypeFile, memo of find()
static var _missing: Dictionary = {} ## type names find() did not find (so a missing pack is not searched for on every redraw)
static var _splits: Dictionary = {} ## `_props.pck` path -> Array[PropTypeFile] (read once per run)
static var _lists: Dictionary = {} ## city_time_weather_ prefix -> Array[PropTypeFile], memo of types_for()

## Forget what was memoized (the game path changed, or a pack was added).
static func invalidate() -> void:
	_found.clear()
	_missing.clear()
	_lists.clear()

## <game path>/assets/resources/prop, or "" when the game path is not set / has no such folder.
static func prop_dir() -> String:
	var dir := Settings.game_path
	if dir == "":
		return ""
	for part in ["assets", "resources", "prop"]:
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

static func types_for(info: RaceInfo) -> Array[PropTypeFile]:
	var prefix := "%s_%s_%s_" % [info.city, info.time_of_day, info.weather]
	if _lists.has(prefix):
		return _lists[prefix]
	var all: Array[PropTypeFile] = []
	var from_props: Array[PropTypeFile] = [] # after the single-prop packs, so those win for a type that is in both
	var dir := prop_dir()
	if dir != "":
		for f in DirAccess.get_files_at(dir):
			if PropPackSplitter.is_props_file_name(f):
				from_props.append_array(read_packs(dir.path_join(f)))
			elif f.to_lower().ends_with(".pck") and f.to_lower().contains("prop"):
				var t := _read_cached(dir.path_join(f))
				if t != null:
					all.append(t)
	all.append_array(from_props)
	all.append_array(_extra)
	var matching: Array = all.filter(func(t: PropTypeFile) -> bool: return t.prefix.to_lower() == prefix.to_lower())
	var source: Array = matching if not matching.is_empty() else all
	var seen := {}
	var out: Array[PropTypeFile] = []
	for t in source:
		if not seen.has(t.type_name):
			seen[t.type_name] = true
			out.append(t)
	out.sort_custom(func(a: PropTypeFile, b: PropTypeFile) -> bool: return a.type_name < b.type_name)
	if not out.is_empty():
		_lists[prefix] = out
	return out

## Paths of every race prop pack and city props pack (`*_props.pck`) in <game path>/assets/resources/prop
## (empty when there is no such folder).
static func pack_files() -> PackedStringArray:
	var out := PackedStringArray()
	var dir := prop_dir()
	if dir == "":
		return out
	for f in DirAccess.get_files_at(dir):
		if PropPackSplitter.is_props_file_name(f) or (f.to_lower().ends_with(".pck") and f.to_lower().contains("prop_race")):
			out.append(dir.path_join(f))
	return out

## The header of one pack (read once, then remembered); null if it is not a prop pack.
static func read_pack(path: String) -> PropTypeFile:
	return _read_cached(path)

## Every prop type of a pack file: all the types inside a city props pack (`*_props.pck`, or any file that
## holds several), otherwise the one type of a single-prop pack. Empty when the file is not a prop pack.
## Read once, then remembered.
static func read_packs(path: String) -> Array[PropTypeFile]:
	if _splits.has(path):
		return _splits[path]
	var out: Array[PropTypeFile] = []
	if PropPackSplitter.is_props_file_name(path.get_file()):
		out = PropPackSplitter.read_file(path)
	else:
		var t := _read_cached(path)
		if t != null:
			out.append(t)
	_splits[path] = out
	return out

## Adds a pack picked by hand; returns the last type added (null if the file is not a prop pack).
## A city props pack adds all of its types.
static func add_file(path: String) -> PropTypeFile:
	var added: Array[PropTypeFile] = []
	if PropPackSplitter.is_props_file_name(path.get_file()):
		added = PropPackSplitter.read_file(path)
	else:
		var t := PropTypeFile.read(path)
		if t != null:
			added.append(t)
		else:
			added = PropPackSplitter.read_file(path) # a props pack under another name
	if added.is_empty():
		return null
	for t in added:
		for e in _extra:
			if e.type_name == t.type_name:
				_extra.erase(e)
				break
		_extra.append(t)
	invalidate()
	return added[added.size() - 1]

## The pack of a prop type (any city's, the open race's first); null if none is known.
## Used to draw props that are already in the race.
static func find(type_name: String) -> PropTypeFile:
	if _found.has(type_name):
		return _found[type_name]
	if _missing.has(type_name):
		return null
	var hit := _find_uncached(type_name)
	if hit != null:
		_found[type_name] = hit
	elif prop_dir() != "":
		_missing[type_name] = true # cleared by invalidate(): new game path, or a pack added by hand
	return hit

static func _find_uncached(type_name: String) -> PropTypeFile:
	for t in _extra:
		if t.type_name == type_name:
			return t
	var list := types_for(Editor.race.info)
	for t in list:
		if t.type_name == type_name:
			return t
	var dir := prop_dir()
	if dir != "":
		for f in DirAccess.get_files_at(dir): # the types of other cities' props packs
			if PropPackSplitter.is_props_file_name(f):
				for t in read_packs(dir.path_join(f)):
					if t.type_name == type_name:
						return t
		for f in DirAccess.get_files_at(dir):
			if not PropPackSplitter.is_props_file_name(f) and f.to_lower().ends_with(".pck") and f.to_lower().contains(type_name.to_lower()):
				var t := _read_cached(dir.path_join(f))
				if t != null and t.type_name == type_name:
					return t
	return null

static func _read_cached(path: String) -> PropTypeFile:
	if not _cache.has(path):
		_cache[path] = PropTypeFile.read(path)
	return _cache[path]
