extends SceneTree
## Headless check of the one-route system: shortcuts build the route, the route is always connected.
##   godot --headless --path . -s tests/simple_route_test.gd
## (Written without a Godot to run it on: run it once. tests/shortcut_test.gd, split_edge_test.gd and
## route_test.gd were written for the old shared-route system and may need updating.)

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _initialize() -> void:
	Editor.history.clear()
	var race := Editor.race
	var shared := race.shared_opponent
	var r := shared.route
	var pts: Array[Vector3] = [Vector3(0, 0, 0), Vector3(10, 0, 5)]

	# The first shortcut creates both waypoints and the edge that follows it.
	var s0 := ShortcutActions.add(7, 9, pts)
	check(s0 != null and r.waypoints.size() == 2 and r.edges.size() == 1, "first shortcut: 2 waypoints, 1 edge")
	check(r.edges[0].shortcut == 0 and r.edges[0].from.road_id == 7 and r.edges[0].to.road_id == 9, "the edge follows shortcut 0")
	Editor.history.undo()
	check(race.shortcuts.is_empty() and r.waypoints.is_empty() and r.edges.is_empty(), "one undo takes shortcut, waypoints and edge away")
	Editor.history.redo()

	# A shortcut must hang off the route: starting on a road without a waypoint is refused.
	check(ShortcutActions.add(40, 41, pts) == null and race.shortcuts.size() == 1, "disjoint shortcut refused")
	var s1 := ShortcutActions.add(9, 11, pts)
	check(s1 != null and r.waypoints.size() == 3 and r.edges.size() == 2, "chained shortcut reuses the waypoint on road 9")

	# END shortcut: destination -1 gives an edge to the end, no new waypoint.
	var s2 := ShortcutActions.add(11, -1, pts)
	check(s2 != null and r.waypoints.size() == 3 and r.edges.size() == 3, "end shortcut adds only an edge")
	check(r.edges[2].to == null and r.edges[2].shortcut == 2, "that edge goes to the end of the route")
	check(RouteMerge.route_problems(race).is_empty() or race.opponents.is_empty(), "no opponents: nothing to report")

	# Deleting a shortcut cuts off what hung off it (no disjoint graphs).
	ShortcutActions.delete_shortcut(s1)
	check(r.waypoints.size() == 2 and r.edges.size() == 1, "deleting the middle shortcut removes the cut-off part")
	Editor.history.undo()
	check(r.waypoints.size() == 3 and r.edges.size() == 3, "undo brings it all back")

	# The Waypoint tool never leaves a waypoint alone: a new road is chained to the end of the route.
	var tl := RouteActions.tail(shared)
	check(tl != null and tl.road_id == 11, "tail = last waypoint nothing leaves")
	check(RouteMerge.prune_unreachable(r) == 0, "a connected route has nothing to prune")

	print("simple_route_test: ", "OK" if failures == 0 else "%d FAILED" % failures)
	quit(failures)
