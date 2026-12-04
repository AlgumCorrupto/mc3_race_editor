extends SceneTree
## Headless check of the Route block header (RedoStartCutOnLap / NumOfLaps / numWaypoints / numEdges):
##   godot --headless --path . -s tests/route_header_test.gd
## Layout taken from the sample races: header, waypoints, numEdges, edges. Counts are regenerated.

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _wp(road: int) -> String:
	return "\t\tWaypoint %d  0  -1.000000  -1.000000  -1.000000  -1.000000  " % road

func _block() -> Array[String]:
	return [
		"\tCarType vp_test",
		"\tPosDir 1.000000\t2.000000\t3.000000  0.000000\t0.000000\t1.000000 ",
		"\tRoute",
		"\t{",
		"\t\tRedoStartCutOnLap 1 ",
		"\t\tNumOfLaps 2 ",
		"\t\tnumWaypoints 2 ",
		_wp(10), _wp(20),
		"", # the samples have a stray blank line here
		"\t\tnumEdges 3 ",
		"\t\tedge -1  0  1.000000  -1 ",
		"\t\tedge 0  1  1.000000  -1 ",
		"\t\tedge 1  -1  1.000000  -1 ",
		"\t}",
	]

func _index(lines: Array, text: String) -> int:
	for i in lines.size():
		if str(lines[i]).strip_edges().begins_with(text):
			return i
	return -1

func _init() -> void:
	var race := RaceData.new()
	race.laps = 2
	var o := OpponentData.parse(_block())
	race.opponents.append(o)
	var before := Array(o.serialize())
	RouteMerge.split(race)
	var shared := race.shared_opponent.route

	# Untouched: byte for byte, with matching laps.
	check(Array(o.serialize(shared, 2)) == before, "untouched route byte for byte")
	# JSON round trip of the untouched imported route keeps the bytes too.
	var imp: RouteData = o.imported_route
	var back := ProjectFile._route_from_dict(JSON.parse_string(JSON.stringify(ProjectFile._route_to_dict(imp))))
	check(back.serialize() == imp.serialize(), "untouched route byte for byte after JSON")

	# Edit: add a waypoint + an edge. Header order and counts must be right.
	var w := RouteWaypoint.new()
	w.road_id = 30
	shared.waypoints.append(w)
	var e := RouteEdge.new()
	e.from = shared.waypoints[1]
	e.to = w
	shared.edges.append(e)
	var lines := Array(o.serialize(shared, 2))
	var i_redo := _index(lines, "RedoStartCutOnLap")
	var i_laps := _index(lines, "NumOfLaps")
	var i_nw := _index(lines, "numWaypoints")
	var i_w0 := _index(lines, "Waypoint")
	var i_ne := _index(lines, "numEdges")
	var i_e0 := _index(lines, "edge")
	check(i_redo > 0 and i_redo < i_laps and i_laps < i_nw and i_nw < i_w0 and i_w0 < i_ne and i_ne < i_e0,
			"edited route: header, waypoints, numEdges, edges in file order")
	check(i_nw >= 0 and str(lines[i_nw]).strip_edges() == "numWaypoints 3", "numWaypoints regenerated")
	check(i_ne >= 0 and str(lines[i_ne]).strip_edges() == "numEdges 4", "numEdges regenerated")

	# Race laps changed: route NumOfLaps follows.
	shared.waypoints.erase(w)
	shared.edges.erase(e)
	var l3 := Array(o.serialize(shared, 3))
	var i3 := _index(l3, "NumOfLaps")
	check(i3 >= 0 and str(l3[i3]).strip_edges() == "NumOfLaps 3", "NumOfLaps follows the race laps")

	# New opponent without any route still gets a complete (empty) header block.
	var plain: Array[String] = ["\tCarType vp_test", "\tPosDir 0.000000\t0.000000\t0.000000  0.000000\t0.000000\t1.000000 "]
	var o2 := OpponentData.parse(plain)
	race.opponents.append(o2)
	RouteMerge.split(race)
	var l2 := Array(o2.serialize(race.shared_opponent.route, 2))
	check(_index(l2, "numWaypoints") >= 0 and _index(l2, "numEdges") >= 0, "empty route still written with numWaypoints/numEdges")
	var j := _index(l2, "numWaypoints")
	check(j >= 0 and str(l2[j]).strip_edges() == "numWaypoints 0", "empty route: numWaypoints 0")

	print("route_header_test: ", "OK" if failures == 0 else "%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
