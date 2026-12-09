extends Node
## Autoload "Editor": the one place that owns editor-wide state.
##   race       - the open RaceData
##   history    - undo/redo (all edits go through history.execute)
##   selection  - selected items (CheckpointData, TriggerData, ... or the
##                RaceData itself to mean "player start")
##   tools      - registry of tools; current_tool is the active one

signal race_replaced ## a different race object is now open (new/open)
signal selection_changed
signal tool_changed(tool: EditorTool)
signal dirty_changed
signal intersections_changed
signal bounds_changed
signal map_changed ## the textured city map (city_map) was (re)loaded or cleared
signal aib_changed
signal city_changed ## the city data (roads, collision, ...) was reloaded
signal route_opponent_changed ## the opponent whose AI route the route tools edit changed
signal status(message: String)

var race: RaceData
var history := EditHistory.new()
var selection: Array = []
var tools: Array[EditorTool] = []
var current_tool: EditorTool
## Opponent whose AI route the Edit > Probability work on (follows the selection;
## use active_route_opponent(), which falls back to the shared route "all").
var route_opponent: OpponentData

## Intersections of the current race's city (from <city>.override).
var intersections: Array[IntersectionData] = []
var intersections_by_id: Dictionary = {} ## id -> Array[IntersectionData]
var intersections_city: String = ""

## Meshes of the loaded <city>_bnd.pck: { BoundMesh.KIND_* -> BoundMesh }.
var bounds: Dictionary = {}
var bounds_path: String = ""
var bounds_city: String = ""
var _last_game_path: String = ""

## The textured, vertex-coloured map of the current city (<city>.pck), or null while it loads / if it is not found.
var city_map: CityMap
var map_city: String = "" ## city of the loaded map (the preview always uses its midnight_clear variant)
var map_loading: bool = false
var _map_game_path: String = ""
var _map_failed: bool = false
var _map_thread: Thread
var _map_job: int = 0
var _map_queued: Array = [] ## [job, city, path, cached] waiting for the running thread to finish
var _prop_preloader: PropPreloader
var city_loaded: String = ""

## Traffic network of the current city (<city>_city.aib), or null.
var aib: AibData ## city whose data was last (re)loaded

func _ready() -> void:
	_last_game_path = Settings.game_path
	Keybinds.register_input_map()
	tools = ToolRegistry.create_all()
	history.changed.connect(func() -> void: dirty_changed.emit())
	selection_changed.connect(_sync_route_opponent)
	_prop_preloader = PropPreloader.new()
	add_child(_prop_preloader) # loads the race props in the background (starts itself)
	Settings.changed.connect(func() -> void:
		# Game path changed (or still nothing loaded): look for the city data again.
		if Settings.game_path != _last_game_path or (intersections.is_empty() and bounds.is_empty() and aib == null):
			if Settings.game_path != _last_game_path:
				_prop_preloader.start() # a new game path: load its props
			_last_game_path = Settings.game_path
			reload_city_data(true)
		else:
			reload_map()) # no-op unless the city preview was just switched on and its map is not loaded yet
	new_race()
	set_tool(tools[0].id)

# ------------------------------------------------------------------- files

func new_race(params: Dictionary = {}) -> void:
	_set_race(RaceData.create_new(params))

## Open a .racep project, or import a game .rac (+ .rinf). Returns true on success.
func open_race(path: String) -> bool:
	var r: RaceData
	var is_project: bool = path.get_extension().to_lower() == ProjectFile.EXTENSION
	if is_project:
		r = ProjectFile.load_file(path)
		if r == null:
			status.emit(ProjectFile.last_error)
			return false
	else:
		r = RaceFile.load_race(path)
		if r == null:
			status.emit(RaceFile.last_error)
			return false
	_set_race(r)
	Settings.add_recent(path)
	status.emit("Opened %s" % path if is_project else "Imported %s - use Save As to keep it as a project" % path)
	return true

## Save the race project (.racep). Returns false if there is no path yet.
func save_project(path: String = "") -> bool:
	var target := path if path != "" else race.file_path
	if target == "":
		return false # caller should run Save As
	if target.get_extension().to_lower() != ProjectFile.EXTENSION:
		target += "." + ProjectFile.EXTENSION
	if not ProjectFile.save(race, target):
		status.emit(ProjectFile.last_error)
		return false
	history.mark_saved()
	Settings.add_recent(target)
	status.emit("Saved %s" % target)
	return true

## Write the game files (<name>.rac + <name>.rinf). Does not touch the project.
func export_race(path: String) -> bool:
	if path.get_extension().to_lower() != "rac":
		path += ".rac"
	if not RaceFile.save_race(race, path):
		status.emit(RaceFile.last_error)
		return false
	var problems := RouteMerge.route_problems(race)
	if problems.is_empty():
		status.emit("Exported %s (+ .rinf)" % path)
	else:
		for p in problems:
			push_warning("AI route: " + p)
		status.emit("Exported %s (+ .rinf), but %d AI route problem(s): %s%s" % [path, problems.size(), problems[0], " (all in the Output log)" if problems.size() > 1 else ""])
	return true

## Export the race into the game's city lists: writes <race dir>/<city>/<mode>/<difficulty>/<name>.rac
## (+ .rinf) and edits the entry `mode\difficulty\name` in <city>.loc and <city>.locinf, or appends it
## to both when it is not listed yet (see LocFile). `p`: { mode, difficulty, name, purpose, modifier }.
func export_to_loc(p: Dictionary) -> bool:
	var dir := OverrideFile.race_dir()
	if dir == "":
		status.emit("Set the game path in Options > Settings first (assets/tune/race was not found).")
		return false
	var city := race.info.city
	if city == "":
		status.emit("The race has no city.")
		return false
	var mode := str(p["mode"])
	var difficulty := str(p["difficulty"])
	var race_name := str(p["name"])
	var rac_dir := LocFile.resolve_dir(dir, [city, mode, difficulty])
	DirAccess.make_dir_recursive_absolute(rac_dir)
	var rac_path := rac_dir.path_join(race_name + ".rac")
	if not RaceFile.save_race(race, rac_path): # also syncs race.info and writes the .rinf
		status.emit(RaceFile.last_error)
		return false
	var res := LocFile.export_entry(dir, city, mode, difficulty, race_name, race.info,
		str(p.get("purpose", "")), str(p.get("modifier", "")))
	if not res["ok"]:
		status.emit("Exported %s, but the city lists were not updated: %s" % [rac_path, res["error"]])
		return false
	var msg := "Exported %s + .rinf -- %s.loc %s, %s.locinf %s" % [rac_path.get_file(), city,
		res["loc_action"], city, res["inf_action"]]
	var problems := RouteMerge.route_problems(race)
	if not problems.is_empty():
		for pr in problems:
			push_warning("AI route: " + pr)
		msg += " (%d AI route problem(s): %s)" % [problems.size(), problems[0]]
	status.emit(msg)
	return true

## Zip the game's race folder (assets/tune/race) to `path`, to share custom races with online peers.
func zip_races(path: String) -> bool:
	var dir := OverrideFile.race_dir()
	if dir == "":
		status.emit("Set the game path in Options > Settings first (assets/tune/race was not found).")
		return false
	if path.get_extension().to_lower() != "zip":
		path += ".zip"
	if not RaceZip.pack(dir, path):
		status.emit(RaceZip.last_error)
		return false
	status.emit("Zipped %d race file(s) to %s - peers unzip it into assets/tune (it contains the race folder)" % [RaceZip.last_count, path])
	return true

## Import a race listed in <city>.loc: loads <city>/<mode>/<difficulty>/<name>.rac and takes its world
## settings (time, weather, densities, cops...) from the city's .locinf, which the game reads, rather than
## from a .rinf. The result is an unsaved import (Save As keeps it as a project).
## `p`: { city, mode, difficulty, name }.
func import_from_loc(p: Dictionary) -> bool:
	var dir := OverrideFile.race_dir()
	if dir == "":
		status.emit("Set the game path in Options > Settings first (assets/tune/race was not found).")
		return false
	var city := str(p["city"])
	var mode := str(p["mode"])
	var difficulty := str(p["difficulty"])
	var race_name := str(p["name"])
	var rac_path := LocFile.find_file(LocFile.resolve_dir(dir, [city, mode, difficulty]), race_name + ".rac")
	if rac_path == "":
		status.emit("%s/%s/%s/%s.rac does not exist." % [city, mode, difficulty, race_name])
		return false
	var r := RaceFile.load_race(rac_path)
	if r == null:
		status.emit(RaceFile.last_error)
		return false
	r.info.city = city
	var from_loc := LocFile.apply_info(dir, city, LocFile.race_path(mode, difficulty, race_name), r.info)
	_set_race(r)
	Settings.add_recent(rac_path)
	status.emit("Imported %s from %s.loc%s - use Save As to keep it as a project" % [rac_path.get_file(), city,
		"" if from_loc else " (no .locinf block: settings come from the .rinf)"])
	return true

func is_dirty() -> bool:
	return history.is_dirty()

func _set_race(r: RaceData) -> void:
	for o in r.opponents:
		OpponentTraits.fill_personality(o, r) # no opponent is left with an unset personality entry
	if race != null and race.changed.is_connected(_on_race_changed):
		race.changed.disconnect(_on_race_changed)
	race = r
	race.changed.connect(_on_race_changed)
	history.clear()
	selection.clear()
	route_opponent = null
	reload_city_data()
	race_replaced.emit()
	selection_changed.emit()

## Load the city reference data (intersections + bound meshes) for the race's
## city. Uses the cache in the user data folder when it matches the source
## files; otherwise parses the sources and (re)writes the cache.
func reload_city_data(force: bool = false) -> void:
	var city := race.info.city
	if not force and city_loaded == city and (not intersections.is_empty() or not bounds.is_empty() or aib != null):
		return
	city_loaded = city
	Settings.remember_city(city)
	var ovr_path := OverrideFile.find(city)
	var bnd_path := OverrideFile.find_file(city + "_bnd.pck")
	var aib_path := OverrideFile.find_aib(city)
	var new_aib: AibData = null
	var new_inter: Array[IntersectionData] = []
	var new_bounds: Dictionary = {}
	var how := ""
	if ovr_path == "" and bnd_path == "" and aib_path == "":
		status.emit("No %s.override (assets/tune/race), %s_bnd.pck or %s_city.aib found - set the game path in Options > Settings" % [city, city, city])
	else:
		var stamp := CityCache.make_stamp(ovr_path, bnd_path, aib_path)
		var cached := CityCache.try_load(city, stamp)
		if not cached.is_empty():
			new_inter = cached["intersections"]
			new_bounds = cached["bounds"]
			new_aib = cached["aib"]
			how = "cache"
		else:
			if ovr_path != "":
				new_inter = OverrideFile.load_file(ovr_path)
			if bnd_path != "":
				new_bounds = BoundFile.load_file(bnd_path)
				if new_bounds.is_empty():
					status.emit(BoundFile.last_error)
			if aib_path != "":
				new_aib = AibFile.load_file(aib_path)
				if new_aib == null:
					status.emit(AibFile.last_error)
			if not new_inter.is_empty() or not new_bounds.is_empty() or new_aib != null:
				how = "parsed, cache saved" if CityCache.save(city, stamp, new_bounds, new_inter, new_aib) else "parsed, cache NOT saved"
		if how != "":
			status.emit("Loaded '%s': %d road overrides, %d bound meshes, %d roads (%s)" % [city, new_inter.size(), new_bounds.size(), new_aib.roads.size() if new_aib != null else 0, how])
	aib = new_aib
	_link_overrides(new_inter)
	_set_intersections(new_inter, city)
	bounds = new_bounds
	bounds_path = bnd_path
	bounds_city = city
	bounds_changed.emit()
	aib_changed.emit()
	city_changed.emit()
	reload_map()

# ------------------------------------------------------------------- city map

## The city preview always shows this variant, whatever time of day / weather the race has.
const PREVIEW_TIME := "midnight"
const PREVIEW_WEATHER := "clear"

## Load the textured map of the race's city (once per city / game path; runs on a worker thread, the first time it
## has to parse the .pck, later it comes from MapCache). `force` loads again even if this city is already loaded.
func reload_map(force: bool = false) -> void:
	if not force and not Settings.preview_city:
		return # the bound is previewed instead: the (big) map is loaded when the city preview is switched on
	var key := race.info.city
	if not force and map_city == key and _map_game_path == Settings.game_path and (city_map != null or map_loading or _map_failed):
		return
	map_city = key
	_map_game_path = Settings.game_path
	_map_failed = false
	if city_map != null:
		_set_map(null) # do not keep showing the previous time / weather while the new one loads
	var path := OverrideFile.find_city_pck(key, PREVIEW_TIME, PREVIEW_WEATHER)
	if path == "":
		_map_job += 1 # a load still running for the previous variant must not show up afterwards
		_set_map(null)
		_map_failed = true
		status.emit("No %s_%s_%s.pck (assets/resources/city) found: the city is not drawn" % [key, PREVIEW_TIME, PREVIEW_WEATHER])
		return
	status.emit("Loading the city map %s..." % path.get_file())
	_queue_map_job(path.get_file().get_basename(), path, true)

## View > Load City Map File...: draw a chosen <city>.pck (bypasses the cache).
func load_map(path: String) -> void:
	map_city = race.info.city
	_map_game_path = Settings.game_path
	_map_failed = false
	_queue_map_job(path.get_file().get_basename(), path, false)

func _queue_map_job(city: String, path: String, cached: bool) -> void:
	_map_job += 1
	map_loading = true
	if _map_thread != null:
		_map_queued = [_map_job, city, path, cached] # only the newest request matters
		CityFile.cancel = true # stop the running (now outdated) parse instead of waiting for it to finish
		return
	_start_map_thread(_map_job, city, path, cached)

func _start_map_thread(job: int, city: String, path: String, cached: bool) -> void:
	CityFile.cancel = false
	_map_thread = Thread.new()
	_map_thread.start(_map_worker.bind(job, city, path, cached))

## Worker thread: nothing here touches the scene tree; results come back through call_deferred.
func _map_worker(job: int, city: String, path: String, cached: bool) -> void:
	var stamp := MapCache.make_stamp(path)
	var map: CityMap = MapCache.try_load(city, stamp) if cached else null
	var how := "cache (%s)" % MapCache.last_timing if map != null else "cache"
	var err := ""
	if map == null:
		call_deferred("emit_signal", "status", "Reading the '%s' map (first time only, this can take a while)..." % city)
		map = CityFile.load_file(path)
		if map == null:
			how = ""
			err = CityFile.last_error
		elif cached:
			how = "parsed, cache saved" if MapCache.save(city, stamp, map) else "parsed, cache NOT saved"
			# What happened to the textures (only known when parsing, not when loading from the cache).
			var ppf := PpfTextures.find_pair(path)
			var own := ppf != "" and ppf.get_file().get_basename().to_lower() == path.get_file().get_basename().to_lower()
			var ppf_note := "no .ppf found" if ppf == "" else ("%s (own)" % ppf.get_file() if own else "%s (borrowed from another variant)" % ppf.get_file())
			call_deferred("emit_signal", "status", "Textures of %s: %s | %s" % [city, ppf_note, map.diagnostics])
		else:
			how = "parsed"
	_map_finished.call_deferred(job, city, map, how, err)

func _map_finished(job: int, city: String, map: CityMap, how: String, err: String) -> void:
	_map_thread.wait_to_finish()
	_map_thread = null
	var stale := job != _map_job
	if not _map_queued.is_empty():
		var q := _map_queued
		_map_queued = []
		_start_map_thread(q[0], q[1], q[2], q[3])
	else:
		map_loading = false
	if stale:
		return
	if map == null:
		_map_failed = true
		status.emit("City map of '%s' not loaded: %s" % [city, err])
		_set_map(null)
		return
	var t := Time.get_ticks_msec()
	_set_map(map)
	status.emit("Loaded the '%s' map: %s (%s; shown in %d ms on the main thread)" % [city, map.summary(), how, Time.get_ticks_msec() - t])

func _set_map(map: CityMap) -> void:
	city_map = map
	map_changed.emit()

func _exit_tree() -> void:
	if _map_thread != null:
		CityFile.cancel = true
		_map_thread.wait_to_finish()

## An override ellipse is linked to its road only when it lies within the road's own extent (at least this many
## units). Tokyo's override: 21 ellipses sit within 30 units of the road with their number, every other one 32+ units
## away (mostly hundreds), so the numbers only coincide for a few roads.
const OVERRIDE_MIN_REACH := 25.0

## Attach each road's override ellipse (by id) and give ellipses their road's
## height (override files store y = 0).
## An ellipse is only linked when it really lies on that road: the <city>.override and the <city>_city.aib do not
## always share one numbering (Tokyo's do not), and linking by number alone moved a road to the spot of ANOTHER
## intersection - the editor then handed out that road's id for the wrong place, and the AI steered for it.
func _link_overrides(list: Array[IntersectionData]) -> void:
	if aib == null:
		return
	for road in aib.roads:
		road.override_ellipse = null
	var rejected := 0
	for e in list:
		if e.id >= 0 and e.id < aib.roads.size():
			var road := aib.roads[e.id]
			var shift := Vector2(e.position.x - road.position.x, e.position.z - road.position.z).length()
			if shift > maxf(road.radius, OVERRIDE_MIN_REACH):
				rejected += 1
				continue
			if road.override_ellipse == null:
				road.override_ellipse = e
			e.position.y = road.position.y
	if rejected > 0:
		status.emit("%d of %d override ellipses ignored: their ids are not the traffic network's road numbers (each sits far from the road with that number). Roads keep their own positions." % [rejected, list.size()])

func _set_intersections(list: Array[IntersectionData], city: String) -> void:
	intersections = list
	intersections_by_id.clear()
	for e in intersections:
		if not intersections_by_id.has(e.id):
			intersections_by_id[e.id] = []
		intersections_by_id[e.id].append(e)
	intersections_city = city
	intersections_changed.emit()

## Load a bound file explicitly (View > Load Bound File). Bypasses the cache.
func load_bound(path: String) -> bool:
	var b := BoundFile.load_file(path)
	if b.is_empty():
		status.emit(BoundFile.last_error)
		return false
	bounds = b
	bounds_path = path
	bounds_city = race.info.city
	var parts: PackedStringArray = []
	for k in b:
		parts.append("%d %s polys" % [(b[k] as BoundMesh).polygon_count, (b[k] as BoundMesh).label()])
	status.emit("Loaded %s: %s" % [path.get_file(), ", ".join(parts)])
	bounds_changed.emit()
	return true

## World position of a road id as used by waypoints / shortcuts: the AIB road
## centre when the traffic network is loaded, else the override ellipse; null if unknown.
func road_position(id: int) -> Variant:
	if aib != null and id >= 0 and id < aib.roads.size():
		return aib.roads[id].effective_position()
	var ix := intersection(id)
	return ix.position if ix != null else null

## First intersection with this id, or null (-1 or unknown ids -> null).
func intersection(id: int) -> IntersectionData:
	var a: Array = intersections_by_id.get(id, [])
	return a[0] if not a.is_empty() else null

func _contains_identity(array: Array, item: Object) -> bool:
	for element in array:
		if is_instance_valid(element) and element == item:
			return true
	return false

func _on_race_changed() -> void:
	# The race's city property changed (edit, undo or redo): load that city's data.
	if race.info.city != city_loaded:
		reload_city_data() # also reloads the map
	else:
		reload_map() # no-op once the city's map is loaded
	# Drop selected items that no longer exist (e.g. after undoing an add).
	var kept: Array = []
	for item in selection:
		if _race_contains(item):
			kept.append(item)
	if kept.size() != selection.size():
		selection = kept
		selection_changed.emit()
		

func _race_contains(item: Object) -> bool:
	if item == null or not is_instance_valid(item):
		return false

	if item is RouteWaypoint or item is RouteEdge:
		return route_owner(item) != null

	if item is IntersectionData or item is AibRoad or item == race:
		return true

	if _contains_identity(race.checkpoints, item):
		return true

	if _contains_identity(race.opponents, item):
		return true

	if _contains_identity(race.triggers, item):
		return true

	if _contains_identity(race.timer_triggers, item):
		return true

	if _contains_identity(race.shortcuts, item):
		return true

	if _contains_identity(race.power_ups, item):
		return true

	if _contains_identity(race.props, item):
		return true

	if _contains_identity(race.prop_splines, item):
		return true

	if _contains_identity(race.ambients, item):
		return true

	if _contains_identity(race.trains, item):
		return true

	return false
# ------------------------------------------------------------- AI routes

## What the route tools work on: the last opponent picked / selected, or the special opponent
## "all" (race.shared_opponent, the route shared by everyone), which is the default.
func active_route_opponent() -> OpponentData:
	return race.shared_opponent

## There is one route per race now (every opponent follows it): nothing to pick.
func set_route_opponent(_o: OpponentData) -> void:
	pass

## The route owner of an item: the opponent itself, the special opponent "all" for waypoints /
## edges of the shared route, or the opponent whose ramification holds them.
func route_owner(item: Object) -> OpponentData:
	if item is OpponentData:
		return item
	if item is RouteWaypoint and race.shared_opponent.route.waypoints.has(item):
		return race.shared_opponent
	if item is RouteEdge and race.shared_opponent.route.edges.has(item):
		return race.shared_opponent
	for o in race.opponents:
		if item is RouteWaypoint and o.route.waypoints.has(item):
			return o
		if item is RouteEdge and o.route.edges.has(item):
			return o
	return null

func _sync_route_opponent() -> void:
	for it in selection:
		var o := route_owner(it)
		# Shared items are visible from every opponent: selecting one keeps the active opponent.
		if o != null and o != race.shared_opponent:
			if o != route_opponent:
				route_opponent = o
				route_opponent_changed.emit()
			return

# --------------------------------------------------------------- selection

func select(items: Array, additive: bool = false, toggle: bool = false) -> void:
	if not additive and not toggle:
		selection = items.duplicate()
	else:
		for it in items:
			var idx := selection.find(it)
			if idx == -1:
				selection.append(it)
			elif toggle:
				selection.remove_at(idx)
	selection_changed.emit()

func clear_selection() -> void:
	if selection.is_empty():
		return
	selection.clear()
	selection_changed.emit()

func is_selected(item: Object) -> bool:
	return selection.has(item)

# ------------------------------------------------------------------- tools

func set_tool(tool_id: StringName) -> void:
	for t in tools:
		if t.id == tool_id:
			if current_tool == t:
				return
			if not t.is_available():
				notify(t.unavailable_reason())
				return
			if current_tool != null:
				current_tool.deactivate()
			current_tool = t
			current_tool.activate()
			tool_changed.emit(t)
			return

func notify(message: String) -> void:
	status.emit(message)
