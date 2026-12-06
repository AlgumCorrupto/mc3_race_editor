class_name OverrideFile
extends RefCounted
## Reader for <city>.override (read-only for now).

static func load_file(path: String) -> Array[IntersectionData]:
	var out: Array[IntersectionData] = []
	if not FileAccess.file_exists(path):
		return out
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var t := TextUtil.tokens(line)
		if t.size() >= 10 and t[0] == "Ellipse":
			var e := IntersectionData.new()
			e.id = int(t[1])
			e.position = Vector3(float(t[2]), float(t[3]), float(t[4]))
			e.direction = Vector3(float(t[5]), float(t[6]), float(t[7]))
			e.radius_a = float(t[8])
			e.radius_b = float(t[9])
			out.append(e)
	return out

## Race data folder relative to the game root.
const RACE_SUBPATH: PackedStringArray = ["assets", "tune", "race"]

## <game path>/assets/tune/race (matched case-insensitively), or "" if the game
## path is unset or the folder doesn't exist.
static func race_dir() -> String:
	if Settings.game_path == "":
		return ""
	var dir := Settings.game_path
	for part in RACE_SUBPATH:
		dir = _child_ci(dir, part, true)
		if dir == "":
			return ""
	return dir

## <city>.override from the race folder ("" if not found).
static func find(city: String) -> String:
	var dir := race_dir()
	return _child_ci(dir, city + ".override", false) if dir != "" else ""

## <game path>/assets/city/<city>/<city>_city.aib (case-insensitive), falling back
## to a recursive search under the game path. "" if not found.
static func find_aib(city: String) -> String:
	if Settings.game_path != "":
		var dir := Settings.game_path
		for part in ["assets", "city", city]:
			dir = _child_ci(dir, part, true)
			if dir == "":
				break
		if dir != "":
			var hit := _child_ci(dir, city + "_city.aib", false)
			if hit != "":
				return hit
	return find_file(city + "_city.aib")

## The textured map of a city: <game path>/assets/resources/city/<city>_<time>_<weather>.pck (e.g.
## sd_dusk_rainy.pck; case-insensitive). The *_fog variants are not used. Falls back to a plain <city>.pck, and to
## a recursive search under the game path. "" if not found. With no time / weather only <city>.pck is looked for.
static func find_city_pck(city: String, time_of_day: String = "", weather: String = "") -> String:
	var names: PackedStringArray = []
	if time_of_day != "" and weather != "":
		names.append("%s_%s_%s.pck" % [city, time_of_day, weather])
	names.append(city + ".pck")
	if Settings.game_path != "":
		var dir := Settings.game_path
		for part in ["assets", "resources", "city"]:
			dir = _child_ci(dir, part, true)
			if dir == "":
				break
		if dir != "":
			for n in names:
				var hit := _child_ci(dir, n, false)
				if hit != "":
					return hit
	for n in names:
		var found := find_file(n)
		if found != "":
			return found
	return ""

## Find any file by name (e.g. "sd_bnd.pck") anywhere under the game path
## (recursive, depth 4, case-insensitive).
static func find_file(file: String) -> String:
	var root := Settings.game_path
	if root != "" and DirAccess.dir_exists_absolute(root):
		return _search(root, file, 4)
	return ""

## Case-insensitive lookup of a child folder/file of `dir`; "" if missing.
static func _child_ci(dir: String, name: String, want_dir: bool) -> String:
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	var entries := DirAccess.get_directories_at(dir) if want_dir else DirAccess.get_files_at(dir)
	for e in entries:
		if e.to_lower() == name.to_lower():
			return dir.path_join(e)
	return ""

static func _search(dir: String, file: String, depth: int) -> String:
	var hit := _child_ci(dir, file, false)
	if hit != "":
		return hit
	if depth == 0:
		return ""
	for d in DirAccess.get_directories_at(dir):
		var p := _search(dir.path_join(d), file, depth - 1)
		if p != "":
			return p
	return ""
