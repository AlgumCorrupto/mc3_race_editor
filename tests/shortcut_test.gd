extends SceneTree
## Headless check of shortcut creation and how it hooks into the AI route:
##   godot --headless --path . -s tests/shortcut_test.gd
## ShortcutActions / RouteActions go through the Editor autoload (history, race), which does not
## exist yet in _init(), so the checks run in _initialize().

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _initialize() -> void:
	Editor.history.clear()
	var race := Editor.race
	var shared := race.shared_opponent.route
	var pts_a: Array[Vector3] = [Vector3(0, 0, 0), Vector3(10, 0, 5), Vector3(20, 0, 0)]
	var pts_b: Array[Vector3] = [Vector3(0, 0, 0), Vector3(30, 0, 30)]

	# The shortcut itself survives the file text.
	var made := ShortcutActions.create(7, 9, pts_a)
	var text := made.serialize()
	var block: Array[String] = []
	for i in range(2, text.size() - 1): # between "Shortcut" / "{" and "}"
		block.append(text[i])
	var back := ShortcutData.parse(block)
	check(back.source_intersection == 7 and back.destination_intersection == 9, "source / destination written and read back")
	check(back.nodes.size() == 3 and back.nodes[1].position.is_equal_approx(Vector3(10, 0, 5)), "nodes written and read back")
	check(text.has("\tnumShortcutNodes 3 "), "node count written")

	# Adding a shortcut only adds the shortcut: the route is never touched.
	var sc0 := ShortcutActions.add(7, 9, pts_a)
	check(race.shortcuts.size() == 1 and race.shortcuts[0] == sc0, "shortcut appended to the race")
	check(shared.waypoints.is_empty() and shared.edges.is_empty(), "adding a shortcut does not touch the route")
	Editor.history.undo()
	check(race.shortcuts.is_empty() and not Editor.history.can_undo(), "one undo removes the shortcut, nothing else was on the undo stack")
	Editor.history.redo()
	check(race.shortcuts.size() == 1, "redo restores it")

	# Connecting waypoints on its two roads makes the edge follow it.
	var wp7 := RouteActions.add_waypoint(race.shared_opponent, 7)
	var wp9 := RouteActions.add_waypoint(race.shared_opponent, 9)
	check(shared.waypoints.size() == 2 and shared.waypoints[0].road_id == 7 and shared.waypoints[1].road_id == 9, "waypoints on the source and destination roads")
	check(RouteActions.matching_shortcut(race.shared_opponent, wp7, wp9) == 0 and RouteActions.matching_shortcut(race.shared_opponent, wp9, wp7) == -1, "the shortcut is found in its own direction only")
	var e0 := RouteActions.connect_waypoints(race.shared_opponent, wp7, wp9)
	check(shared.edges.size() == 1 and shared.edges[0] == e0, "one edge")
	check(e0.from == wp7 and e0.to == wp9 and e0.shortcut == 0 and is_equal_approx(e0.probability, 1.0), "the edge follows shortcut 0 with probability 1")

	# Waypoints on roads no shortcut connects: a plain edge.
	var wp30 := RouteActions.add_waypoint(race.shared_opponent, 30)
	var plain30 := RouteActions.connect_waypoints(race.shared_opponent, wp9, wp30)
	check(plain30.shortcut == -1, "no shortcut between the roads: plain edge")
	Editor.history.undo() # the edge
	Editor.history.undo() # the waypoint
	check(shared.waypoints.size() == 2 and shared.edges.size() == 1, "undone")

	# A second shortcut from the same road: connecting to a waypoint on its destination road follows it, the probability is shared.
	var sc1 := ShortcutActions.add(7, 11, pts_b)
	check(race.shortcuts.size() == 2 and race.shortcuts[1] == sc1, "second shortcut is index 1")
	var wp11 := RouteActions.add_waypoint(race.shared_opponent, 11)
	RouteActions.connect_waypoints(race.shared_opponent, wp7, wp11)
	check(shared.waypoints.size() == 3, "three waypoints")
	var out := shared.outgoing(wp7)
	check(out.size() == 2 and is_equal_approx(out[0].probability, 0.5) and is_equal_approx(out[1].probability, 0.5), "edges leaving the source share the probability")
	check(out.size() == 2 and out[0].shortcut == 0 and out[1].shortcut == 1, "each edge follows its own shortcut")

	# The same road pair again: a new shortcut between them, so the next connect follows that one; the earlier edge is kept.
	ShortcutActions.add(7, 9, pts_a)
	RouteActions.connect_waypoints(race.shared_opponent, wp7, wp9)
	var between := shared.edges.filter(func(e: RouteEdge) -> bool: return e.from == wp7 and e.to == wp9)
	check(between.size() == 2 and between[0].shortcut == 0 and between[1].shortcut == 2, "a second shortcut between the same roads is a second edge")
	var total := 0.0
	for e in shared.outgoing(wp7):
		total += e.probability
	check(is_equal_approx(total, 1.0), "probabilities leaving the source still add up to 1")

	# What the game file gets: the opponent's route = shared route, edges ending in the shortcut index.
	var opp := OpponentData.new()
	opp.car_type = "vp_test"
	race.opponents.append(opp)
	var lines := Array(opp.serialize(shared))
	check(lines.has("\t\tedge 0 1 0.333333 0 "), "export: edge 0 -> 1 follows shortcut 0")
	check(lines.has("\t\tedge 0 2 0.333333 1 "), "export: edge 0 -> 2 follows shortcut 1")
	check(lines.has("\t\tedge 0 1 0.333333 2 "), "export: edge 0 -> 1 follows shortcut 2")
	race.opponents.erase(opp)

	# The route with shortcut edges survives the project JSON.
	var parsed: Variant = JSON.parse_string(JSON.stringify(ProjectFile._route_to_dict(shared)))
	check(parsed is Dictionary, "route JSON parses")
	if parsed is Dictionary:
		var r2 := ProjectFile._route_from_dict(parsed)
		check(r2.edges.size() == shared.edges.size(), "same edge count after JSON")
		var kept := true
		for i in r2.edges.size():
			kept = kept and r2.edges[i].shortcut == shared.edges[i].shortcut
		check(kept, "edges keep their shortcut index through the project JSON")

	# Every shortcut between the two roads is in use: connecting again adds ONE plain edge, then returns it.
	var plain := RouteActions.connect_waypoints(race.shared_opponent, wp7, wp9)
	check(plain.shortcut == -1 and shared.edges.filter(func(e: RouteEdge) -> bool: return e.from == wp7 and e.to == wp9).size() == 3, "all shortcuts in use: a plain edge next to them")
	check(RouteActions.connect_waypoints(race.shared_opponent, wp7, wp9) == plain, "connecting again returns the plain edge")
	Editor.history.undo()
	check(shared.edges.size() == 3, "undo takes the plain edge away")

	# Adding a shortcut never touches the route.
	var wps := shared.waypoints.size()
	var eds := shared.edges.size()
	var before := race.shortcuts.size()
	ShortcutActions.add(20, 21, pts_b)
	check(race.shortcuts.size() == before + 1 and shared.waypoints.size() == wps and shared.edges.size() == eds, "route untouched")

	# ---- editing an existing shortcut: inner nodes can be deleted (neighbours joined) or added, undoably
	check(sc0.nodes.size() == 3, "sc0 has its 3 nodes")
	check(ShortcutActions.node_delete_problem(sc0, 0) != "" and ShortcutActions.node_delete_problem(sc0, 2) != "", "the first / last node cannot be deleted")
	check(ShortcutActions.node_delete_problem(sc0, 1) == "", "an inner node can be deleted")
	var mid_node := sc0.nodes[1]
	check(ShortcutActions.delete_node(sc0, 1) and sc0.nodes.size() == 2, "inner node deleted")
	check(sc0.nodes[0].position.is_equal_approx(Vector3(0, 0, 0)) and sc0.nodes[1].position.is_equal_approx(Vector3(20, 0, 0)), "the neighbours of the deleted node are now next to each other")
	check(not ShortcutActions.delete_node(sc0, 1), "a 2-node shortcut has no inner node left")
	Editor.history.undo()
	check(sc0.nodes.size() == 3 and sc0.nodes[1] == mid_node, "undo puts the node back at its place")
	var added := ShortcutActions.insert_node(sc0, 1, Vector3(5, 0, 2))
	check(added != null and sc0.nodes.size() == 4 and sc0.nodes[1] == added and sc0.nodes[2] == mid_node, "node inserted between the first two")
	check(added != null and is_equal_approx(added.width, sc0.nodes[0].width) and added.rest == sc0.nodes[0].rest, "the new node copies width / trailing fields of the node before it")
	check(sc0.serialize().has("\tnumShortcutNodes 4 "), "node count written for the new node")
	Editor.history.undo()
	check(sc0.nodes.size() == 3 and sc0.nodes[1] == mid_node, "undo removes the inserted node")

	# ---- deleting a whole shortcut: its edges go, the edges of later shortcuts are renumbered
	var op2 := OpponentData.new()
	op2.car_type = "vp_test2"
	race.opponents.append(op2)
	var own := RouteEdge.new() # an opponent's own edge that follows shortcut 2 (index of the 3rd shortcut)
	own.from = shared.waypoints[0]
	own.to = shared.waypoints[1]
	own.shortcut = 2
	own.probability = 0.25
	op2.route.edges.append(own)
	var shortcuts_before := race.shortcuts.size()
	var removed := ShortcutActions.delete_shortcut(sc1) # index 1: follows edge 0 -> 2
	check(removed == 1, "one edge followed shortcut 1 and was removed")
	check(race.shortcuts.size() == shortcuts_before - 1 and not race.shortcuts.has(sc1), "shortcut removed from the race")
	var idxs: Array = []
	for e in shared.edges:
		idxs.append(e.shortcut)
	check(idxs == [0, 1], "shared edges: shortcut 1 edge gone, the one of shortcut 2 is now 1 (got %s)" % str(idxs))
	check(own.shortcut == 1, "an opponent's own edge is renumbered too")
	Editor.history.undo()
	check(race.shortcuts.size() == shortcuts_before and race.shortcuts[1] == sc1, "one undo brings the shortcut back at index 1")
	idxs = []
	for e in shared.edges:
		idxs.append(e.shortcut)
	check(idxs == [0, 1, 2], "... and the edges with their old numbers (got %s)" % str(idxs))
	check(own.shortcut == 2, "... also the opponent's own edge")
	var last_removed := ShortcutActions.delete_shortcut(race.shortcuts[race.shortcuts.size() - 1]) # no edge follows the last one
	check(last_removed == 0 and race.shortcuts.size() == shortcuts_before - 1, "a shortcut no edge follows only removes itself")
	Editor.history.undo()
	race.opponents.erase(op2)

	print("shortcut_test: ", "OK" if failures == 0 else "%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
