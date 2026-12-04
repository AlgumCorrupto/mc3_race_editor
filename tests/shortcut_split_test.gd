extends SceneTree
## Headless check of dividing a shortcut at an intersection (ShortcutActions.split_at), what the Edit tool does when a
## shortcut node is dropped on an intersection:
##   godot --headless --path . -s tests/shortcut_split_test.gd

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _initialize() -> void:
	Editor.history.clear()
	var race := Editor.race
	var shared := race.shared_opponent
	var pts: Array[Vector3] = [Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(20, 0, 0), Vector3(30, 0, 0)]
	var sc := ShortcutActions.add(7, 9, pts) # route: wp7 -> wp9 follows shortcut 0
	check(shared.route.waypoints.size() == 2 and shared.route.edges.size() == 1, "setup: two waypoints, one edge")
	var p_before := shared.route.edges[0].probability
	Editor.history.clear()

	# problems are reported, nothing changes
	check(ShortcutActions.split_problem(sc, 0, 5) != "" and ShortcutActions.split_problem(sc, 3, 5) != "", "end nodes cannot split")
	check(ShortcutActions.split_problem(sc, 1, 7) != "" and ShortcutActions.split_problem(sc, 1, 9) != "", "the shortcut's own roads are refused")
	check(ShortcutActions.split_at(sc, 1, 7) == null and not Editor.history.can_undo(), "a refused split changes nothing")

	# split at node 2 on road 5
	var second := ShortcutActions.split_at(sc, 2, 5)
	check(second != null and race.shortcuts.size() == 2 and race.shortcuts[1] == second, "the new shortcut is appended last")
	check(sc.source_intersection == 7 and sc.destination_intersection == 5 and sc.nodes.size() == 3, "first part: road 7 -> road 5, nodes 0..2")
	check(second.source_intersection == 5 and second.destination_intersection == 9 and second.nodes.size() == 2, "second part: road 5 -> road 9, nodes 2..3")
	check(sc.nodes[2].position.is_equal_approx(second.nodes[0].position) and sc.nodes[2] != second.nodes[0], "both parts have a node on the intersection (own copies)")
	check(second.nodes[1].position.is_equal_approx(Vector3(30, 0, 0)), "the last node went to the second part")
	var mid := RouteView.waypoint_on_road(shared, 5)
	check(mid != null and shared.route.waypoints.size() == 3, "road 5 is a waypoint of the route now")
	check(shared.route.edges.size() == 2, "one edge became two")
	var first_e: RouteEdge = null
	var second_e: RouteEdge = null
	for e in shared.route.edges:
		if e.to == mid:
			first_e = e
		elif e.from == mid:
			second_e = e
	check(first_e != null and first_e.shortcut == 0 and first_e.from.road_id == 7 and is_equal_approx(first_e.probability, p_before), "7 -> 5 follows the first part, probability kept")
	check(second_e != null and second_e.shortcut == 1 and second_e.to.road_id == 9 and is_equal_approx(second_e.probability, 1.0), "5 -> 9 follows the second part, probability 1")
	check(ShortcutActions.last_split_edges == 1, "one edge divided")

	# one undo puts everything back
	Editor.history.undo()
	check(race.shortcuts.size() == 1 and sc.destination_intersection == 9 and sc.nodes.size() == 4, "undo: one shortcut again")
	check(shared.route.waypoints.size() == 2 and shared.route.edges.size() == 1 and shared.route.edges[0].to.road_id == 9 and shared.route.edges[0].shortcut == 0, "undo: route as before")
	check(not Editor.history.can_undo(), "the split was ONE undo step")
	Editor.history.redo()
	check(race.shortcuts.size() == 2 and shared.route.edges.size() == 2, "redo divides it again")

	# an unused shortcut is only divided: no waypoint
	Editor.history.clear()
	var pts2: Array[Vector3] = [Vector3(0, 0, 50), Vector3(10, 0, 50), Vector3(20, 0, 50)]
	var lone := ShortcutActions.create(40, 41, pts2)
	race.shortcuts.append(lone)
	var wps := shared.route.waypoints.size()
	var half := ShortcutActions.split_at(lone, 1, 42)
	check(half != null and shared.route.waypoints.size() == wps and ShortcutActions.last_split_edges == 0, "no edge follows it: divided, no waypoint added")

	print("shortcut_split_test: ", "OK" if failures == 0 else "%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
