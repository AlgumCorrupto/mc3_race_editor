class_name RouteActions
extends RefCounted
## Undoable AI-route operations shared by the Edit tool and the options row.
## Everything goes through Editor.history, so each call is ONE undo step.
##
## `opp` is the route being edited: the special opponent "all" (Editor.race.shared_opponent) or a
## real opponent, whose changes are stored as a ramification of the shared route (see RouteView).

static func selected_waypoints() -> Array[RouteWaypoint]:
	var out: Array[RouteWaypoint] = []
	for it in Editor.selection:
		if it is RouteWaypoint:
			out.append(it)
	return out

static func selected_edges() -> Array[RouteEdge]:
	var out: Array[RouteEdge] = []
	for it in Editor.selection:
		if it is RouteEdge:
			out.append(it)
	return out

static func _set_route(target: Object, prop: StringName, value: Variant, label: String) -> void:
	var cmd := SetPropertyCommand.new(target, prop, value, label)
	cmd.merge_key = "" # route edits never merge into a neighbouring edit
	Editor.history.execute(cmd)

## Add a waypoint on road `road_id` to `opp`'s route (a copy of the last waypoint's flag / extra
## values, since their meaning is unknown). If `opp` already sees a waypoint on that road (its own
## or a shared one), that one is returned and nothing changes.
static func add_waypoint(opp: OpponentData, road_id: int) -> RouteWaypoint:
	var view := RouteView.waypoints(opp)
	for w in view:
		if w.road_id == road_id:
			return w
	var wp := RouteWaypoint.new()
	wp.road_id = road_id
	if not view.is_empty():
		var ref: RouteWaypoint = view.back()
		wp.flag = ref.flag
		wp.tail = ref.tail.duplicate()
	Editor.history.begin_group("Add waypoint")
	Editor.history.execute(ArrayInsertCommand.new(opp.route.waypoints, wp, opp.route.waypoints.size(), "Add waypoint"))
	if not opp.route.present:
		_set_route(opp.route, &"present", true, "Create route")
	Editor.history.end_group()
	return wp

## The edge of `opp`'s own route that carries `e`'s probability. For a shared edge seen from a real
## opponent that is an OVERRIDE (created on first use, and selected instead of `e`); otherwise `e`.
static func ensure_own_edge(opp: OpponentData, e: RouteEdge) -> RouteEdge:
	if RouteView.is_shared(opp) or opp.route.edges.has(e):
		return e
	var ov := RouteView.override_of(opp, e)
	if ov != null:
		return ov
	ov = RouteEdge.new()
	ov.from = e.from
	ov.to = e.to
	ov.shortcut = e.shortcut
	ov.probability = e.probability
	Editor.history.execute(ArrayInsertCommand.new(opp.route.edges, ov, -1, "Override edge probability"))
	if Editor.is_selected(e):
		Editor.select([ov])
	return ov

## Set an edge's probability as seen by `opp` (a shared edge of a real opponent gets an override).
static func set_probability(opp: OpponentData, e: RouteEdge, p: float, label: String) -> void:
	_set_route(ensure_own_edge(opp, e), &"probability", p, label)

## Pass as `shortcut` to connect_waypoints to let it look the shortcut up from the two waypoints' roads.
const AUTO_SHORTCUT := -2

## The shortcut an edge from waypoint `from` to waypoint `to` should follow: the first shortcut that
## runs from the road of `from` to the road of `to` and that `opp` has no edge for between these two
## waypoints yet. -1 = none (the edge is a plain, straight AI leg).
## A null end is the route's start / end, which the game writes as road -1 on the shortcut: an edge from
## the start follows a shortcut whose SourceIntersection is -1 and whose destination is the road of `to`
## (the path from the grid slot onto the road network), an edge to the end one that leaves the road of
## `from` and has DestinationIntersection -1. All 174 start edges and 70 end edges of the stock Tokyo races
## that follow a shortcut do it that way.
static func matching_shortcut(opp: OpponentData, from: RouteWaypoint, to: RouteWaypoint) -> int:
	if from == null and to == null:
		return -1
	var src_road := from.road_id if from != null else -1
	var dst_road := to.road_id if to != null else -1
	var shortcuts := Editor.race.shortcuts
	for i in shortcuts.size():
		var sc := shortcuts[i]
		if sc.source_intersection != src_road or sc.destination_intersection != dst_road:
			continue
		var used := false
		for e in RouteView.edges(opp):
			if e.from == from and e.to == to and e.shortcut == i:
				used = true
				break
		if not used:
			return i
	return -1

## A start edge (from the route's start, from == null) has no probability to edit: each racer takes its own start
## shortcut to the first intersection, so these edges are not alternatives that have to add up to 1.
static func probability_locked(e: RouteEdge) -> bool:
	return e != null and e.from == null

## "start" / "end" / "road N" for messages (a null waypoint is the route's start or end).
static func _road_text(w: RouteWaypoint, null_is: String) -> String:
	return "road %d" % w.road_id if w != null else null_is

## Link `from` -> `to` (null = the start / the end of the route). Returns the new edge, or the existing
## one (own or shared) if they were already linked by a plain edge.
## The shortcut is detected from the waypoints: if a shortcut runs between their two roads (and no edge
## follows it between these two waypoints yet) the new edge follows it. This is the ONLY place a shortcut
## gets used by the AI; drawing a shortcut never touches the route. When every shortcut between the two
## roads is already in use, a plain edge is added (once). Pass `shortcut` = -1 to force a plain edge,
## or a shortcut index to force that one.
static func connect_waypoints(opp: OpponentData, from: RouteWaypoint, to: RouteWaypoint, shortcut: int = AUTO_SHORTCUT, rescale: bool = true) -> RouteEdge:
	var detected := shortcut == AUTO_SHORTCUT
	if detected:
		shortcut = matching_shortcut(opp, from, to)
	if shortcut < 0:
		# Detected (the normal Connect): every shortcut between the two is in use, so the route already links them and a plain
		# copy would only steal probability. Forced plain (-1): a shortcut edge between them does not count.
		var existing := RouteView.edge_between(opp, from, to, not detected)
		if existing != null:
			return existing
	var out := RouteView.outgoing(opp, from)
	var edge := RouteEdge.new()
	edge.from = from
	edge.to = to
	edge.shortcut = shortcut
	Editor.history.begin_group("Connect waypoints")
	# Start shortcuts (from the route's start) that lead to the SAME intersection are one per racer, not alternatives:
	# they keep the probability of their siblings (1.0 for the first) and nobody gets rescaled.
	var same_target: Array[RouteEdge] = []
	if from == null and shortcut >= 0 and to != null:
		for e in out:
			if e.to == to and e.shortcut >= 0:
				same_target.append(e)
	if out.is_empty():
		edge.probability = 1.0
	elif not same_target.is_empty():
		edge.probability = same_target[0].probability # no rescaling: the siblings are not touched
	elif not rescale:
		edge.probability = 0.0 # the other edges keep what was set (they are not rescaled, so a real opponent gets no overrides)
	else:
		var total := 0.0
		for e in out:
			total += e.probability
		if total <= 0.0:
			total = 1.0
		var n := float(out.size())
		edge.probability = total / (n + 1.0)
		for e in out:
			set_probability(opp, e, e.probability * n / (n + 1.0), "Rescale edge probability")
	Editor.history.execute(ArrayInsertCommand.new(opp.route.edges, edge, -1, "Add edge"))
	Editor.history.end_group()
	if detected and shortcut >= 0:
		Editor.notify("%s -> %s is the shortcut %d: the new edge follows it." % [_road_text(from, "Start"), _road_text(to, "end"), shortcut])
	return edge

## Click on a ghost shortcut entry: add the real edge that follows the shortcut and select it so its probability can be
## edited. It starts at 0.00 (as the "0.00 (add)" label says) and the probabilities already set on the edges leaving the same
## waypoint are NOT touched (unlike Connect, which gives the new edge an equal share): set it, then Normalize if wanted.
## The very first edge leaving a waypoint gets 1.0.
static func add_ghost(opp: OpponentData, g: GhostEntry) -> RouteEdge:
	var e := connect_waypoints(opp, g.from, g.to, g.shortcut, false)
	# Select the SHORTCUT the new edge follows (all its subtools), not the bare edge (Probability only).
	var sc: ShortcutData = Editor.race.shortcuts[g.shortcut] if g.shortcut >= 0 and g.shortcut < Editor.race.shortcuts.size() else null
	Editor.select([sc if sc != null else e])
	if e.probability == 0.0:
		Editor.notify("Added the edge of shortcut %d with probability 0.00; the other edges were left as they were. Set it below (Normalize makes them add up to 1)." % g.shortcut)
	return e

## Scale the probabilities of all edges `opp` has leaving `from` so they add up to 1.
static func normalize_outgoing(opp: OpponentData, from: RouteWaypoint) -> void:
	var out := RouteView.outgoing(opp, from)
	if out.is_empty():
		return
	var total := 0.0
	for e in out:
		total += e.probability
	Editor.history.begin_group("Normalize probabilities")
	for e in out:
		set_probability(opp, e, e.probability / total if total > 0.0 else 1.0 / out.size(), "Normalize probabilities")
	Editor.history.end_group()

## The waypoint a new one should be chained to: the last waypoint nothing leaves (the end of the route), else the
## last waypoint. `exclude` is skipped (the waypoint being added). null when there is none.
static func tail(opp: OpponentData, exclude: RouteWaypoint = null) -> RouteWaypoint:
	var view := RouteView.waypoints(opp)
	var fallback: RouteWaypoint = null
	for i in range(view.size() - 1, -1, -1):
		var w := view[i]
		if w == exclude:
			continue
		if fallback == null:
			fallback = w
		if RouteView.outgoing(opp, w).is_empty():
			return w
	return fallback

## A route is ONE connected graph: deletes (undoably, inside the caller's group) every waypoint that cannot be
## reached from the start and every edge touching one. Returns how many items went.
static func prune_disjoint() -> int:
	var r := Editor.race.shared_opponent.route
	var seen := RouteMerge.reachable_set(r)
	var n := 0
	for e in r.edges.duplicate():
		if (e.from != null and not seen.has(e.from)) or (e.to != null and not seen.has(e.to)):
			Editor.history.execute(ArrayRemoveCommand.new(r.edges, e, "Delete edge"))
			n += 1
	for w in r.waypoints.duplicate():
		if not seen.has(w):
			Editor.history.execute(ArrayRemoveCommand.new(r.waypoints, w, "Delete waypoint"))
			n += 1
	return n

## Delete the selected waypoints and edges. A deleted waypoint that sits in the middle of a path
## (edges arrive AND leave) is bridged: each arriving edge is joined to each leaving one, so the
## route stays connected (see bridge_waypoint). Its remaining edges go with it.
## Shared items ("all") can only be deleted while "all" is the active route; deleting a shared
## waypoint / edge also removes the opponents' edges that touch / override it.
## Returns false if no route item was selected.
static func delete_selected() -> bool:
	var wps := selected_waypoints()
	var eds := selected_edges()
	if wps.is_empty() and eds.is_empty():
		return false
	var race := Editor.race
	var active := Editor.active_route_opponent()
	var refused := false
	Editor.history.begin_group("Delete route items")
	for e in eds:
		var eo := Editor.route_owner(e)
		if eo == null or not eo.route.edges.has(e):
			continue
		if eo == race.shared_opponent and active != race.shared_opponent:
			refused = true
			continue
		Editor.history.execute(ArrayRemoveCommand.new(eo.route.edges, e, "Delete edge"))
		if eo == race.shared_opponent:
			for op in race.opponents:
				var ov := RouteView.override_of(op, e) # same leg: no longer an override of anything
				if ov != null:
					Editor.history.execute(ArrayRemoveCommand.new(op.route.edges, ov, "Delete edge"))
	for w in wps:
		var o := Editor.route_owner(w)
		if o == null:
			continue
		if o == race.shared_opponent and active != race.shared_opponent:
			refused = true
			continue
		bridge_waypoint(o, w)
		_keep_start(o, w)
		var holders: Array[OpponentData] = [o]
		if o == race.shared_opponent:
			holders.append_array(race.opponents) # their ramifications may point at it
		for h in holders:
			for e in h.route.edges_touching(w):
				Editor.history.execute(ArrayRemoveCommand.new(h.route.edges, e, "Delete edge"))
		Editor.history.execute(ArrayRemoveCommand.new(o.route.waypoints, w, "Delete waypoint"))
	var pruned := prune_disjoint()
	Editor.history.end_group()
	if pruned > 0:
		Editor.notify("%d waypoint(s) / edge(s) were cut off from the start of the route by this and were removed too (a route is one connected graph)." % pruned)
	if refused:
		Editor.notify("Waypoints and edges of the shared route can only be deleted while \"all\" is the active route (Opponent picker in the Edit tool's Probability row).")
	return true

## Before `w` is deleted: join every edge arriving at it (A -> w) with every edge leaving it
## (w -> B), as `opp` sees them, into a new edge A -> B. The arriving edge keeps its probability,
## split between the leaving edges in proportion to theirs, so A's outgoing total is unchanged. If
## A -> B already exists, the share is added to it. Self-loops and A == B are skipped.
## Must run inside an open history group (it only issues commands).
static func bridge_waypoint(opp: OpponentData, w: RouteWaypoint) -> void:
	var incoming: Array[RouteEdge] = []
	var outgoing: Array[RouteEdge] = []
	for e in RouteView.edges(opp):
		if e.to == w and e.from != w:
			incoming.append(e)
		elif e.from == w and e.to != w:
			outgoing.append(e)
	if incoming.is_empty() or outgoing.is_empty():
		return
	var out_total := 0.0
	for o in outgoing:
		out_total += o.probability
	for i in incoming:
		for o in outgoing:
			if i.from == o.to:
				continue
			var share := o.probability / out_total if out_total > 0.0 else 1.0 / outgoing.size()
			var p := i.probability * share
			var existing := RouteView.edge_between(opp, i.from, o.to)
			if existing != null:
				set_probability(opp, existing, existing.probability + p, "Merge edge probability")
				continue
			var ne := RouteEdge.new()
			ne.from = i.from
			ne.to = o.to
			ne.probability = p
			ne.shortcut = i.shortcut
			Editor.history.execute(ArrayInsertCommand.new(opp.route.edges, ne, -1, "Join edges"))

## `w` is about to be deleted. If it is the start of the route (the first waypoint, with no start edge), its
## successors become the start (start edges), so what follows it is not cut off.
static func _keep_start(opp: OpponentData, w: RouteWaypoint) -> void:
	var r := opp.route
	if r.waypoints.is_empty() or r.waypoints[0] != w:
		return
	for e in r.edges:
		if e.from == null:
			return
	for e in RouteView.outgoing(opp, w):
		if e.to != null and e.to != w and RouteView.edge_between(opp, null, e.to) == null:
			connect_waypoints(opp, null, e.to, AUTO_SHORTCUT, false)

## Why edge `e` cannot be split at road `road_id` in `opp`'s route ("" = it can). Pass road_id = -1 to
## check the edge alone (before the road is picked).
static func split_problem(opp: OpponentData, e: RouteEdge, road_id: int) -> String:
	if e == null or not RouteView.has_edge(opp, e):
		return "That edge is no longer part of the route."
	if e.shortcut >= 0:
		return "This edge follows a shortcut (it runs from the shortcut's source road to its destination road), so it cannot be split."
	if not RouteView.is_shared(opp):
		var shared_leg := RouteView.shared().route.edges.has(e)
		for se in RouteView.shared().route.edges:
			if RouteView.same_leg(se, e):
				shared_leg = true
		if shared_leg:
			return "This edge belongs to the shared route: pick \"all\" in the Route list to split it."
	if road_id < 0:
		return ""
	if (e.from != null and e.from.road_id == road_id) or (e.to != null and e.to.road_id == road_id):
		return "That road is already an end of this edge: click a different one."
	for w in RouteView.waypoints(opp):
		if w.road_id == road_id and RouteView.edge_between(opp, e.from, w) != null:
			return "The route already has an edge from this edge's start to that road's waypoint."
	return ""

## Split edge `e` of `opp`'s route in two, joined by a waypoint on road `road_id` (an existing waypoint
## of the route on that road is reused, else one is added): A -> B becomes A -> N and N -> B (A may be
## the start of the route, B its end). ONE undo step. Returns the waypoint, or null if the edge cannot
## be split (see split_problem).
## A -> N takes over the probability of A -> B (and the per-opponent overrides of it), so the total
## leaving A does not change. N -> B is the first edge leaving a new N (probability 1); a reused N
## shares its probability like any other new edge (connect_waypoints).
static func split_edge(opp: OpponentData, e: RouteEdge, road_id: int) -> RouteWaypoint:
	if split_problem(opp, e, road_id) != "":
		return null
	var race := Editor.race
	var from := e.from
	var to := e.to
	var p := e.probability
	Editor.history.begin_group("Split edge")
	var n := add_waypoint(opp, road_id)
	# Overrides of a SHARED edge (per-opponent probabilities) move to the first half.
	var overrides: Array[Array] = []
	if RouteView.is_shared(opp):
		for op in race.opponents:
			var ov := RouteView.override_of(op, e)
			if ov != null:
				overrides.append([op, ov.probability])
				Editor.history.execute(ArrayRemoveCommand.new(op.route.edges, ov, "Delete edge"))
	Editor.history.execute(ArrayRemoveCommand.new(opp.route.edges, e, "Delete edge"))
	var first := RouteEdge.new()
	first.from = from
	first.to = n
	first.probability = p
	Editor.history.execute(ArrayInsertCommand.new(opp.route.edges, first, -1, "Add edge"))
	for ob in overrides:
		var own := RouteEdge.new()
		own.from = from
		own.to = n
		own.probability = ob[1]
		Editor.history.execute(ArrayInsertCommand.new((ob[0] as OpponentData).route.edges, own, -1, "Add edge"))
	connect_waypoints(opp, n, to)
	Editor.history.end_group()
	return n
