extends SceneTree
## Headless check of Split edge (RouteActions.split_edge), the (removed) AI Path tool's subtool that replaced an
## edge A -> B by A -> N -> B with N a waypoint on a chosen road:
##   godot --headless --path . -s tests/split_edge_test.gd
## RouteActions goes through the Editor autoload (history, race), which does not exist yet in
## _init(), so the checks run in _initialize().

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _edges_of(route: RouteData) -> Array:
	var out: Array = []
	for e in route.edges:
		out.append("%d>%d|%.2f|%d" % [route.waypoint_index(e.from), route.waypoint_index(e.to), e.probability, e.shortcut])
	return out

func _initialize() -> void:
	Editor.history.clear()
	var race := Editor.race
	var shared := race.shared_opponent
	var route := shared.route

	# Route:  start -> A(road 10) -> B(road 20) -> end,  plus A -> C(road 30)
	var a := RouteActions.add_waypoint(shared, 10)
	var b := RouteActions.add_waypoint(shared, 20)
	var c := RouteActions.add_waypoint(shared, 30)
	RouteActions.connect_waypoints(shared, null, a)
	var ab := RouteActions.connect_waypoints(shared, a, b)
	RouteActions.connect_waypoints(shared, a, c)
	RouteActions.connect_waypoints(shared, b, null)
	Editor.history.clear()
	var edges_before := route.edges.size() # start->A, A->B, A->C, B->end
	var p_ab := ab.probability
	check(is_equal_approx(p_ab, 0.5), "A -> B has half of A's probability (setup)")

	# --- problems are reported, nothing changes
	check(RouteActions.split_problem(shared, ab, -1) == "", "a plain edge can be split")
	check(RouteActions.split_problem(shared, ab, 10) != "", "the road of the edge's start is refused")
	check(RouteActions.split_problem(shared, ab, 20) != "", "the road of the edge's end is refused")
	check(RouteActions.split_problem(shared, ab, 30) != "", "A already has an edge to the waypoint on road 30")
	check(RouteActions.split_edge(shared, ab, 10) == null and route.edges.size() == edges_before and not Editor.history.can_undo(), "a refused split changes nothing")

	# --- split A -> B at a new road 40
	var n := RouteActions.split_edge(shared, ab, 40)
	check(n != null and n.road_id == 40, "a waypoint on road 40 is returned")
	check(route.waypoints.size() == 4 and route.waypoints[3] == n, "the waypoint was added to the route")
	check(not route.edges.has(ab), "the old edge is gone")
	var first := route.edge_between(a, n)
	var second := route.edge_between(n, b)
	check(first != null and is_equal_approx(first.probability, p_ab), "A -> N keeps the probability of A -> B")
	check(second != null and is_equal_approx(second.probability, 1.0), "N -> B is the first edge leaving N: probability 1")
	check(route.edges.size() == edges_before + 1, "one edge became two")
	var total := 0.0
	for e in route.outgoing(a):
		total += e.probability
	check(is_equal_approx(total, 1.0), "probabilities leaving A still add up to 1")

	# --- ONE undo step restores everything, redo splits again
	Editor.history.undo()
	check(route.waypoints.size() == 3 and route.edges.size() == edges_before and route.edges.has(ab) and is_equal_approx(ab.probability, p_ab), "one undo restores the edge and removes the waypoint")
	check(not Editor.history.can_undo(), "the split was a single undo step")
	Editor.history.redo()
	check(route.waypoints.size() == 4 and route.edge_between(a, route.waypoints[3]) != null, "redo splits again")
	Editor.history.undo()

	# --- an existing waypoint on the road is reused
	var d := RouteActions.add_waypoint(shared, 50)
	Editor.history.clear()
	var n3 := RouteActions.split_edge(shared, ab, 50)
	check(n3 == d and route.waypoints.size() == 4, "a waypoint that already sits on the road is reused, not duplicated")
	Editor.history.undo()

	# --- the end of the route: B -> end becomes B -> N -> end
	var b_end := route.edge_between(b, null)
	var n4 := RouteActions.split_edge(shared, b_end, 60)
	check(n4 != null and route.edge_between(b, n4) != null and route.edge_between(n4, null) != null and not route.edges.has(b_end), "B -> end became B -> N -> end")
	Editor.history.undo()

	# --- the start of the route: start -> A becomes start -> N -> A
	var s_a := route.edge_between(null, a)
	var n5 := RouteActions.split_edge(shared, s_a, 70)
	check(n5 != null and route.edge_between(null, n5) != null and route.edge_between(n5, a) != null and not route.edges.has(s_a), "start -> A became start -> N -> A")
	Editor.history.undo()

	# --- an edge that follows a shortcut cannot be split
	var sc_pts: Array[Vector3] = [Vector3.ZERO, Vector3(10, 0, 0)]
	Editor.history.begin_group("test: shortcut edge")
	var sc := ShortcutActions.add(10, 20, sc_pts)
	RouteActions.connect_waypoints(shared, RouteActions.add_waypoint(shared, 10), RouteActions.add_waypoint(shared, 20))
	Editor.history.end_group()
	var sc_edge: RouteEdge = null
	for e in route.edges:
		if e.shortcut == 0:
			sc_edge = e
	check(sc != null and sc_edge != null and RouteActions.split_problem(shared, sc_edge, -1) != "", "a shortcut edge is refused")
	Editor.history.undo()

	# --- per-opponent probabilities of the edge move to the first half
	var opp := OpponentData.new()
	opp.car_type = "vp_test"
	race.opponents.append(opp)
	RouteActions.set_probability(opp, ab, 0.3, "test") # creates the opponent's override of A -> B
	check(opp.route.edges.size() == 1 and is_equal_approx(RouteView.edge_between(opp, a, b).probability, 0.3), "setup: the opponent overrides A -> B")
	var ov := opp.route.edges[0]
	var why := RouteActions.split_problem(opp, ov, -1)
	check(why.contains("shared"), "a shared edge (here: the opponent's override of it) cannot be split while a real opponent is the active route")
	Editor.history.clear()
	var n6 := RouteActions.split_edge(shared, ab, 80)
	var view := RouteView.edge_between(opp, a, n6)
	check(n6 != null and view != null and is_equal_approx(view.probability, 0.3), "the opponent keeps its own probability on A -> N")
	check(RouteView.edge_between(opp, a, b) == null, "the opponent's override of the old edge is gone")
	check(RouteView.edge_between(opp, n6, b) != null, "the opponent follows N -> B (shared)")
	Editor.history.undo()
	check(opp.route.edges.size() == 1 and RouteView.edge_between(opp, a, b) != null and is_equal_approx(RouteView.edge_between(opp, a, b).probability, 0.3), "undo brings the override back")
	race.opponents.erase(opp)

	# --- an opponent's OWN edge can be split while that opponent is active
	var opp2 := OpponentData.new()
	opp2.car_type = "vp_test2"
	race.opponents.append(opp2)
	var own_w := RouteActions.add_waypoint(opp2, 90)
	var own_e := RouteActions.connect_waypoints(opp2, c, own_w)
	check(RouteActions.split_problem(opp2, own_e, -1) == "", "an opponent's own edge can be split")
	Editor.history.clear()
	var n7 := RouteActions.split_edge(opp2, own_e, 100)
	check(n7 != null and opp2.route.waypoints.has(n7) and opp2.route.edge_between(c, n7) != null and opp2.route.edge_between(n7, own_w) != null and not opp2.route.edges.has(own_e), "the opponent's edge was split inside its own route")
	check(route.waypoints.size() == 4, "the shared route was not touched")
	race.opponents.erase(opp2)

	print("split_edge_test: ", "OK" if failures == 0 else "%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
