class_name VaLibrary
extends RefCounted
## Finds the ambient vehicle pack (`<city>_traffic.pck`) of the open
## race's city under the game path and remembers it, plus the display settings (yaw, wheels) of the vehicle drawing (AmbientDraw).
##
## Search order: the pack picked by hand ("Load .pck..."), `<city>_traffic.pck` anywhere under the game path
## (OverrideFile.find_file, case-insensitive), then any `.pck` whose name has "traffic" and the city's name.

## Turn applied to the mesh so its front faces the heading (+Z). Same story as PropData.MODEL_YAW: the pack
## geometry is assumed to face -X like the prop packs do; unverified for vehicles, hence adjustable in the tool.
static var yaw_deg: float = 90.0
static var wheel_mode: int = VaPack.Wheels.ANCHOR

static var _pack: VaPack
static var _pack_city: String = ""
static var _manual: VaPack ## picked by hand; wins over the search
static var status: String = ""
## Bumped whenever the pack in use may have changed, so previews know to redraw.
static var revision: int = 0

## Forget what was found (game path or city changed).
static func invalidate() -> void:
	revision += 1
	_pack = null
	_pack_city = ""

## The pack of `city` (cached); null when there is none. `status` says what happened.
static func pack_for(city: String) -> VaPack:
	if _manual != null:
		return _manual
	if _pack != null and _pack_city == city:
		return _pack
	if _pack == null and _pack_city == city:
		return null # already looked, nothing there: do not walk the game folder again on every redraw
	_pack_city = city
	_pack = null
	if Settings.game_path == "":
		status = "Set the game path in Options > Settings to find %s_traffic.pck." % city
		return null
	var path := find_pack_path(city)
	if path == "":
		status = "No %s_traffic.pck under the game path (use Load .pck...)." % city
		return null
	_pack = VaPack.load_file(path)
	if _pack == null:
		status = VaPack.last_error
		return null
	status = "%d vehicles from %s" % [_pack.vehicles.size(), path.get_file()]
	return _pack

## Loads a pack picked by hand; it is used for every city until invalidated with clear_manual().
static func load_manual(path: String) -> VaPack:
	var p := VaPack.load_file(path)
	if p == null:
		status = VaPack.last_error
		return null
	_manual = p
	revision += 1
	status = "%d vehicles from %s (picked by hand)" % [p.vehicles.size(), path.get_file()]
	return p

static func clear_manual() -> void:
	revision += 1
	_manual = null

static func find_pack_path(city: String) -> String:
	var hit := OverrideFile.find_file(city + "_traffic.pck")
	if hit != "":
		return hit
	var root := Settings.game_path
	if root == "" or not DirAccess.dir_exists_absolute(root):
		return ""
	return _scan(root, city.to_lower(), 4)

static func _scan(dir: String, city_lc: String, depth: int) -> String:
	for f in DirAccess.get_files_at(dir):
		var lc := f.to_lower()
		if lc.ends_with(".pck") and lc.contains("traffic") and lc.contains(city_lc):
			return dir.path_join(f)
	if depth == 0:
		return ""
	for d in DirAccess.get_directories_at(dir):
		var hit := _scan(dir.path_join(d), city_lc, depth - 1)
		if hit != "":
			return hit
	return ""
