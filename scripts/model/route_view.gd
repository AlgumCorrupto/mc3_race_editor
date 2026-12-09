class_name RouteView
extends RefCounted
## What an opponent's AI route looks like IN THE EDITOR.
##
## The race has one shared route (`race.shared_opponent`, the special opponent "all") and every
## real opponent only stores a RAMIFICATION of it (`opponent.route`): its own waypoints and its
## own edges. Ramification edges may start / end at shared waypoints. An own edge with the same
## leg (from, to, shortcut) as a shared edge is an OVERRIDE: it replaces that shared edge for this
## opponent (this is how per-opponent probabilities are stored).
##
## The real per-opponent routes only exist when exporting to .rac (RouteMerge.export_route).
## "opp" below is either race.shared_opponent ("all") or a real opponent.

## Route id of the shared route "all". Real opponents use their index in race.opponents (0, 1, ...), so
## the shared route never collides with "route 0" = the first opponent's route.
const SHARED_ID := -1

## Route id of `opp`: SHARED_ID for "all", else its index in race.opponents (-1 if it is not one of them).
static func id_of(opp: OpponentData) -> int:
	return SHARED_ID if is_shared(opp) else Editor.race.opponents.find(opp)

## The route with id `id` (null when no such opponent).
static func by_id(id: int) -> OpponentData:
	if id == SHARED_ID:
		return shared()
	return Editor.race.opponents[id] if id >= 0 and id < Editor.race.opponents.size() else null

static func shared() -> OpponentData:
	return Editor.race.shared_opponent

static func is_shared(opp: OpponentData) -> bool:
	return opp == Editor.race.shared_opponent

static func same_leg(a: RouteEdge, b: RouteEdge) -> bool:
	return a.from == b.from and a.to == b.to and a.shortcut == b.shortcut

## Own edge of `opp` that overrides shared edge `e` (null = none).
static func override_of(opp: OpponentData, e: RouteEdge) -> RouteEdge:
	if is_shared(opp):
		return null
	for own in opp.route.edges:
		if same_leg(own, e):
			return own
	return null

## Waypoints `opp` sees: the shared ones, then its own.
static func waypoints(opp: OpponentData) -> Array[RouteWaypoint]:
	var out: Array[RouteWaypoint] = []
	if is_shared(opp) or opp.uses_shared:
		out.append_array(shared().route.waypoints)
	if not is_shared(opp):
		out.append_array(opp.route.waypoints)
	return out

## Shared edges `opp` still uses (not overridden by one of its own).
static func shared_edges(opp: OpponentData) -> Array[RouteEdge]:
	var out: Array[RouteEdge] = []
	if not is_shared(opp) and not opp.uses_shared:
		return out
	for e in shared().route.edges:
		if override_of(opp, e) == null:
			out.append(e)
	return out

## Edges `opp` sees: shared (minus overridden) + own (overrides included).
static func edges(opp: OpponentData) -> Array[RouteEdge]:
	var out := shared_edges(opp)
	if not is_shared(opp):
		out.append_array(opp.route.edges)
	return out

static func has_waypoint(opp: OpponentData, w: Object) -> bool:
	return (shared().route.waypoints.has(w) and (is_shared(opp) or opp.uses_shared)) or (not is_shared(opp) and opp.route.waypoints.has(w))

static func has_edge(opp: OpponentData, e: Object) -> bool:
	return edges(opp).has(e)

static func waypoint_index(opp: OpponentData, w: RouteWaypoint) -> int:
	return waypoints(opp).find(w) if w != null else -1

static func outgoing(opp: OpponentData, from: RouteWaypoint) -> Array[RouteEdge]:
	var out: Array[RouteEdge] = []
	for e in edges(opp):
		if e.from == from:
			out.append(e)
	return out

## `plain_only`: ignore edges that follow a Shortcut, so a straight AI leg can sit next to the shortcut
## edge between the same two waypoints (they are different legs, see same_leg).
static func edge_between(opp: OpponentData, from: RouteWaypoint, to: RouteWaypoint, plain_only := false) -> RouteEdge:
	for e in edges(opp):
		if e.from == from and e.to == to and not (plain_only and e.shortcut >= 0):
			return e
	return null

## True if the item belongs to the shared route ("all").
static func item_is_shared(item: Object) -> bool:
	var r := shared().route
	return r.waypoints.has(item) or r.edges.has(item)

## "all" or the opponent's index, for labels.
static func name_of(opp: OpponentData) -> String:
	return "all" if is_shared(opp) else str(Editor.race.opponents.find(opp))

# ---------------------------------------------------------------- shortcuts

## The waypoint `opp` sees on road `road_id` (null = none; -1 never matches).
static func waypoint_on_road(opp: OpponentData, road_id: int) -> RouteWaypoint:
	if road_id < 0:
		return null
	for w in waypoints(opp):
		if w.road_id == road_id:
			return w
	return null

## True if `to` can be reached from `from` by following `opp`'s edges (any number of them, plain or
## shortcut edges). A waypoint reaches itself.
static func reachable(opp: OpponentData, from: RouteWaypoint, to: RouteWaypoint) -> bool:
	if from == null or to == null:
		return false
	var seen := {from: true}
	var todo: Array[RouteWaypoint] = [from]
	var es := edges(opp)
	while not todo.is_empty():
		var cur: RouteWaypoint = todo.pop_back()
		if cur == to:
			return true
		for e in es:
			if e.from == cur and e.to != null and not seen.has(e.to):
				seen[e.to] = true
				todo.append(e.to)
	return false

## Shortcuts that are NOT disjoint from `opp`'s route graph but unused: `opp` has waypoints on the
## shortcut's source and destination roads, the destination is reachable from the source through any
## path of edges (not only a direct edge), and no edge follows that shortcut between them yet.
static func ghost_shortcuts(opp: OpponentData) -> Array[int]:
	var out: Array[int] = []
	var shortcuts := Editor.race.shortcuts
	var es := edges(opp)
	for i in shortcuts.size():
		var a := waypoint_on_road(opp, shortcuts[i].source_intersection)
		var b := waypoint_on_road(opp, shortcuts[i].destination_intersection)
		if a == null or b == null or a == b:
			continue
		var used := false
		for e in es:
			if e.from == a and e.to == b and e.shortcut == i:
				used = true
				break
		if not used and reachable(opp, a, b):
			out.append(i)
	return out

## True if waypoint `w` exists on the shared route but cannot be reached from the route's start (the targets of its start
## edges, else its first waypoint). A shortcut / connection leaving it would hang off nothing: it would be disjoint.
static func cut_off(w: RouteWaypoint) -> bool:
	if w == null:
		return false
	var r := shared().route
	if not r.waypoints.has(w):
		return false
	return not RouteMerge.reachable_set(r).has(w)
