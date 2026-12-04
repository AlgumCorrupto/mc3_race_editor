class_name RoadIdFix
extends RefCounted
## Edit > Fix Road Ids From Geometry: repairs a race whose waypoint / shortcut road ids name the wrong roads
## (see RouteMerge.shortcut_road_problems). The AI navigates by those ids, so a race drawn while the editor
## linked override ellipses to the wrong roads makes the cars steer for roads elsewhere on the map.
##
## An id is "right" when the shortcut ends that use it lie on that road of the traffic network. An id whose
## every use is off its road is replaced by the intersection those ends do lie on, in the shortcuts AND in
## every waypoint of the shared route and of each opponent (one undo step). Ids that are right for some ends
## and wrong for others are left alone and reported.

const TOL_MIN := 30.0 ## same tolerance as RouteMerge.shortcut_road_problems
const TOL_EXTRA := 5.0

static func _near(road: AibRoad, p: Vector3) -> bool:
	return Vector2(p.x - road.position.x, p.z - road.position.z).length() <= maxf(road.radius, TOL_MIN) + TOL_EXTRA

static func _note(uses: Dictionary, id: int, p: Vector3) -> void:
	if id < 0:
		return
	if not uses.has(id):
		uses[id] = []
	uses[id].append(p)

## The intersection road all of `pts` lie on (the closest one), or -1.
static func _intersection_at(aib: AibData, pts: Array) -> int:
	var best := -1
	var best_d := INF
	for r in aib.roads:
		if not r.is_intersection():
			continue
		var ok := true
		var d := 0.0
		for p in pts:
			if not _near(r, p):
				ok = false
				break
			d += Vector2(p.x - r.position.x, p.z - r.position.z).length()
		if ok and d < best_d:
			best_d = d
			best = r.index
	return best

static func _set_property(obj: Object, prop: StringName, value: int) -> void:
	var cmd := SetPropertyCommand.new(obj, prop, value, "Fix road id")
	cmd.merge_key = "" # never merges into a neighbouring edit
	Editor.history.execute(cmd)

## Runs the repair and returns the text for the status bar.
static func run() -> String:
	var aib := Editor.aib
	if aib == null:
		return "Fix road ids: the traffic network (<city>_city.aib) is not loaded - set the game path in Options > Settings."
	var race := Editor.race
	var uses := {} # road id -> the shortcut end points that use it
	for sc in race.shortcuts:
		if sc.nodes.size() < 2:
			continue
		_note(uses, sc.source_intersection, sc.nodes[0].position)
		_note(uses, sc.destination_intersection, sc.nodes[sc.nodes.size() - 1].position)
	var map := {} # wrong id -> id of the intersection the shortcut ends lie on
	var unsure: Array[String] = []
	for id in uses:
		var pts: Array = uses[id]
		var good := 0
		if id < aib.roads.size():
			for p in pts:
				if _near(aib.roads[id], p):
					good += 1
		if good == pts.size():
			continue # right
		if good > 0:
			unsure.append(str(id)) # right for some ends, wrong for others
			continue
		var found := _intersection_at(aib, pts)
		if found < 0:
			unsure.append(str(id))
		else:
			map[id] = found
	var tail := ""
	if not unsure.is_empty():
		tail = " Left alone (no single road fits all their shortcut ends): %s." % ", ".join(unsure)
	if map.is_empty():
		return "Fix road ids: every shortcut end already lies on the road its id names." + tail
	var changed := 0
	Editor.history.begin_group("Fix road ids")
	for sc in race.shortcuts:
		var src: int = sc.source_intersection
		var dst: int = sc.destination_intersection
		if map.has(src):
			_set_property(sc, &"source_intersection", int(map[src]))
			changed += 1
		if map.has(dst):
			_set_property(sc, &"destination_intersection", int(map[dst]))
			changed += 1
	var holders: Array[OpponentData] = [race.shared_opponent]
	holders.append_array(race.opponents)
	for h in holders:
		for w in h.route.waypoints:
			var old: int = w.road_id
			if map.has(old):
				_set_property(w, &"road_id", int(map[old]))
				changed += 1
	Editor.history.end_group()
	var parts: PackedStringArray = []
	for k in map:
		parts.append("%d -> %d" % [k, map[k]])
	return "Fix road ids: changed %d place(s): %s.%s" % [changed, ", ".join(parts), tail]
