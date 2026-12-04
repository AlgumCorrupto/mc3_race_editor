extends SceneTree
## Headless check of the AI route model (RouteData / RouteWaypoint / RouteEdge) on a synthetic
## opponent block, so no sample races are needed:
##   godot --headless --path . -s tests/route_test.gd
## Checks: an untouched Route block is written back byte for byte at the same place; edits
## only rewrite the lines they touch; edges follow their waypoints when indices shift; a
## route survives the project JSON; an opponent without a Route can get one.

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _block() -> Array[String]:
	return [
		"\tCarType vp_test",
		"\tPosDir 1.000000\t2.000000\t3.000000  0.000000\t0.000000\t1.000000 ",
		"\tPersonality 3 ",
		"\tRoute",
		"\t{",
		"\t\tWaypoint 10 0 -1.000000 -1.000000 -1.000000 -1.000000 ",
		"\t\tWaypoint 20 0 -1.000000 -1.000000 -1.000000 -1.000000 ",
		"\t\tWaypoint 30 0 -1.000000 -1.000000 -1.000000 -1.000000 ",
		"\t\tedge -1 0 1.000000 -1 ",
		"\t\tedge 0 1 0.600000 -1 ",
		"\t\tedge 0 2 0.400000 -1 ",
		"\t\tedge 1 -1 1.000000 -1 ",
		"\t}",
		"\tRubberBand 1 ",
	]

func _expected(block: Array[String], route_lines: Array) -> Array:
	var o := OpponentData.parse(block)
	var out: Array = ["Opponent", "{", "\tCarType vp_test",
		"\tPosDir %s  %s " % [TextUtil.v3(o.position), TextUtil.v3(o.direction)], "\tPersonality 3 "]
	out.append_array(route_lines)
	out.append("\tRubberBand 1 ")
	out.append("}")
	return out

func _init() -> void:
	var block := _block()
	var o := OpponentData.parse(block)
	check(o.route.present, "route found")
	check(o.other_lines.size() == 2, "Route block pulled out of other_lines")
	check(o.route.waypoints.size() == 3, "3 waypoints")
	check(o.route.edges.size() == 4, "4 edges")
	check(o.route.edges[0].from == null and o.route.edges[0].to == o.route.waypoints[0], "edge from the start")
	check(o.route.edges[3].to == null and o.route.edges[3].from == o.route.waypoints[1], "edge to the end")
	check(Array(o.serialize()) == _expected(block, block.slice(3, 13)), "untouched route is written back byte for byte")

	# Edit one probability: only that line changes.
	o.route.edges[1].probability = 0.5
	var lines := Array(o.serialize())
	check(lines.has("\t\tedge 0 1 0.500000 -1 "), "edited edge rewritten")
	check(lines.has("\t\tedge 0 2 0.400000 -1 "), "other edges untouched")
	o.route.edges[1].probability = 0.6
	check(Array(o.serialize()) == _expected(block, block.slice(3, 13)), "setting the value back restores the original text")

	# Normalize-style helper maths used by RouteActions.connect_waypoints: new share keeps the total.
	var out0 := o.route.outgoing(o.route.waypoints[0])
	check(out0.size() == 2, "outgoing of wp0")
	check(o.route.outgoing(null).size() == 1, "outgoing of the start")
	check(o.route.edge_between(o.route.waypoints[0], o.route.waypoints[2]) != null, "edge_between")

	# Add a waypoint + edge: appended after the existing ones.
	var w := RouteWaypoint.new()
	w.road_id = 40
	o.route.waypoints.append(w)
	var ne := RouteEdge.new()
	ne.from = o.route.waypoints[2]
	ne.to = w
	o.route.edges.append(ne)
	lines = Array(o.serialize())
	check(lines.has("\t\tWaypoint 40 0 -1.000000 -1.000000 -1.000000 -1.000000 "), "new waypoint written")
	check(lines.has("\t\tedge 2 3 1.000000 -1 "), "new edge written with the waypoint's index")
	o.route.edges.erase(ne)
	o.route.waypoints.erase(w)

	# Delete waypoint 1 (and the edges that touch it): remaining edges are re-indexed.
	var doomed := o.route.waypoints[1]
	for e in o.route.edges_touching(doomed):
		o.route.edges.erase(e)
	o.route.waypoints.erase(doomed)
	lines = Array(o.serialize())
	check(lines.has("\t\tedge 0 1 0.400000 -1 "), "edge 0->2 became 0->1 after deleting waypoint 1")
	check(lines.has("\t\tedge -1 0 1.000000 -1 "), "start edge untouched")
	check(not lines.has("\t\tWaypoint 20 0 -1.000000 -1.000000 -1.000000 -1.000000 "), "waypoint gone")

	# Project JSON round trip (edited route).
	var d := ProjectFile._route_to_dict(o.route)
	var parsed: Variant = JSON.parse_string(JSON.stringify(d))
	check(parsed is Dictionary, "route JSON parses")
	if parsed is Dictionary:
		var r2 := ProjectFile._route_from_dict(parsed)
		check(r2.serialize() == o.route.serialize(), "route survives the project JSON")
		check(r2.waypoints.size() == o.route.waypoints.size() and r2.edges.size() == o.route.edges.size(), "same counts after JSON")

	# Untouched route through JSON keeps its raw lines.
	var o2 := OpponentData.parse(_block())
	var parsed2: Variant = JSON.parse_string(JSON.stringify(ProjectFile._route_to_dict(o2.route)))
	if parsed2 is Dictionary:
		o2.route = ProjectFile._route_from_dict(parsed2)
		check(Array(o2.serialize()) == _expected(_block(), _block().slice(3, 13)), "untouched route byte for byte after JSON")

	# Opponent without a Route gets one at the end of its block.
	var plain: Array[String] = ["\tCarType vp_test", "\tPosDir 0.000000\t0.000000\t0.000000  0.000000\t0.000000\t1.000000 ", "\tPersonality 3 "]
	var o3 := OpponentData.parse(plain)
	check(not o3.route.present and Array(o3.serialize()).size() == 6, "no Route: nothing written")
	var w3 := RouteWaypoint.new()
	w3.road_id = 5
	o3.route.waypoints.append(w3)
	o3.route.present = true
	var l3 := Array(o3.serialize())
	check(l3[l3.size() - 1] == "}" and l3[l3.size() - 2] == "\t}" and l3[5] == "\tRoute", "new Route block written before the closing brace")

	print("route_test: ", "OK" if failures == 0 else "%d failure(s)" % failures)
	quit(failures)
