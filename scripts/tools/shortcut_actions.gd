class_name ShortcutActions
extends RefCounted
## Undoable shortcut operations used by the Shortcut tool.
##
## A shortcut (ShortcutData) is a path from one road of the traffic network to another: pure geometry.
## The AI only drives it when its route says so: `edge <from wp> <to wp> <probability> <shortcut>`, where
## `shortcut` is the shortcut's index in RaceData.shortcuts and the edge joins a waypoint on the
## shortcut's source road with one on its destination road (see RouteEdge). That edge is made by the AI
## Path tool (RouteActions.connect_waypoints detects the shortcut from the two waypoints' roads), never
## by the Shortcut tool; add() only adds the shortcut (and switches existing plain edges between its roads over to it).

## A new, not yet inserted shortcut from road `source_id` to road `dest_id` along `points`
## (first point on the source road, last on the destination road). Node width and the unknown
## trailing fields are ShortcutNode's defaults.
static func create(source_id: int, dest_id: int, points: Array[Vector3]) -> ShortcutData:
	var sc := ShortcutData.new()
	sc.source_intersection = source_id
	sc.destination_intersection = dest_id
	for p in points:
		var n := ShortcutData.ShortcutNode.new()
		n.position = p
		sc.nodes.append(n)
	return sc

## How many plain edges the last add() switched over to the new shortcut (for the message).
static var last_adopted: int = 0

## Why a shortcut cannot start on road `source_id` ("" = it can): a route is ONE connected graph, so once the
## route has waypoints a new shortcut must leave a road that already has one. -1 (a start shortcut) is always fine.
static func start_problem(source_id: int) -> String:
	var shared := Editor.race.shared_opponent
	if source_id < 0 or RouteView.waypoints(shared).is_empty():
		return ""
	if RouteView.waypoint_on_road(shared, source_id) != null:
		return ""
	return "Start the shortcut on a road that is already on the AI route (a waypoint sits there): the route is one connected path. The first shortcut of a route can start anywhere."

## Append a finished shortcut to the race (ONE undo step) and return it, or null if it cannot start there
## (start_problem). The route is built along with it:
##  - a waypoint is put on its source road and on its destination road (existing ones are reused),
##  - an edge from the one to the other follows the shortcut,
##  - destination -1 is the END shortcut: its edge goes to the end of the route (no second waypoint);
##    source -1 is a start shortcut: its edge leaves the route's start.
## Existing plain edges between its two roads switch over to it first (adopt_plain_edges). The route stays
## connected: the source waypoint is already on it, so the new part hangs off it.
static func add(source_id: int, dest_id: int, points: Array[Vector3]) -> ShortcutData:
	var why := start_problem(source_id)
	if why != "":
		Editor.notify(why)
		return null
	var race := Editor.race
	var shared := race.shared_opponent
	var sc := create(source_id, dest_id, points)
	Editor.history.begin_group("Add shortcut")
	Editor.history.execute(ArrayInsertCommand.new(race.shortcuts, sc, race.shortcuts.size(), "Add shortcut")) # appended last, so no existing edge's shortcut index shifts
	var idx := race.shortcuts.size() - 1
	last_adopted = adopt_plain_edges(idx)
	var from_wp: RouteWaypoint = null
	if source_id >= 0:
		from_wp = RouteActions.add_waypoint(shared, source_id)
	var to_wp: RouteWaypoint = null
	if dest_id >= 0:
		to_wp = RouteActions.add_waypoint(shared, dest_id)
	var linked := false
	for e in RouteView.edges(shared):
		if e.from == from_wp and e.to == to_wp and e.shortcut == idx:
			linked = true
			break
	if not linked and (from_wp != null or to_wp != null):
		RouteActions.connect_waypoints(shared, from_wp, to_wp, idx)
	Editor.history.end_group()
	return sc

## Make every plain edge between the roads of shortcut `idx` follow it (see add). Must run inside an open
## history group. Returns the number of edges changed.
static func adopt_plain_edges(idx: int) -> int:
	var race := Editor.race
	if idx < 0 or idx >= race.shortcuts.size():
		return 0
	var sc := race.shortcuts[idx]
	var holders: Array[OpponentData] = [race.shared_opponent]
	holders.append_array(race.opponents)
	var changed := 0
	for h in holders:
		for e in h.route.edges:
			if e.shortcut >= 0 or (e.from == null and e.to == null):
				continue
			var src_road := e.from.road_id if e.from != null else -1
			var dst_road := e.to.road_id if e.to != null else -1
			if src_road != sc.source_intersection or dst_road != sc.destination_intersection:
				continue
			var cmd := SetPropertyCommand.new(e, &"shortcut", idx, "Edge follows shortcut")
			cmd.merge_key = "" # never merges into a neighbouring edit
			Editor.history.execute(cmd)
			changed += 1
	return changed

## Why node `index` of `sc` cannot be deleted ("" = it can). The first and last node sit on the source /
## destination road; every other node can go, its two neighbours are then simply joined (the shortcut is
## a polyline through its nodes).
static func node_delete_problem(sc: ShortcutData, index: int) -> String:
	if index <= 0 or index >= sc.nodes.size() - 1:
		return "The first and last node sit on the shortcut's source / destination road and cannot be deleted. Use Delete shortcut to remove the whole shortcut."
	return ""

## Delete node `index` (ONE undo step); the nodes next to it are bridged. False if it cannot be deleted.
static func delete_node(sc: ShortcutData, index: int) -> bool:
	if node_delete_problem(sc, index) != "":
		return false
	Editor.history.execute(ArrayRemoveCommand.new(sc.nodes, sc.nodes[index], "Delete shortcut node"))
	return true

## Insert a new node at `index` (so it ends up between the old nodes index - 1 and index), at `position`
## (ONE undo step). Width and the unknown trailing fields are copied from the node before it.
## Returns the node, or null if the shortcut has fewer than two nodes.
static func insert_node(sc: ShortcutData, index: int, position: Vector3) -> ShortcutData.ShortcutNode:
	if sc.nodes.size() < 2:
		return null
	index = clampi(index, 1, sc.nodes.size() - 1)
	var prev := sc.nodes[index - 1]
	var n := ShortcutData.ShortcutNode.new()
	n.position = position
	n.width = prev.width
	n.rest = prev.rest
	Editor.history.execute(ArrayInsertCommand.new(sc.nodes, n, index, "Add shortcut node"))
	return n

## Delete a whole shortcut (ONE undo step). Route edges refer to shortcuts by their INDEX in
## RaceData.shortcuts, so every route (the shared one and every opponent's ramification):
##   - edges that follow this shortcut are removed (they only existed to drive it),
##   - edges that follow a later shortcut are renumbered (index - 1).
## The waypoints stay. Returns how many edges were removed.
static func delete_shortcut(sc: ShortcutData) -> int:
	var race := Editor.race
	var idx := race.shortcuts.find(sc)
	if idx < 0:
		return 0
	var holders: Array[OpponentData] = [race.shared_opponent]
	holders.append_array(race.opponents)
	var removed := 0
	Editor.history.begin_group("Delete shortcut")
	for h in holders:
		var affected: Array[RouteEdge] = []
		for e in h.route.edges:
			if e.shortcut >= idx:
				affected.append(e)
		for e in affected:
			if e.shortcut == idx:
				Editor.history.execute(ArrayRemoveCommand.new(h.route.edges, e, "Delete edge"))
				removed += 1
			else:
				var cmd := SetPropertyCommand.new(e, &"shortcut", e.shortcut - 1, "Renumber shortcut edge")
				cmd.merge_key = "" # never merges into a neighbouring edit
				Editor.history.execute(cmd)
	Editor.history.execute(ArrayRemoveCommand.new(race.shortcuts, sc, "Delete shortcut"))
	removed += RouteActions.prune_disjoint() # what only hung off the removed edges is cut off: no disjoint graphs
	Editor.history.end_group()
	return removed

## Del / Backspace: delete every selected shortcut (ONE undo step) and say what happened. False if none was selected.
static func delete_selected() -> bool:
	var doomed: Array[ShortcutData] = []
	for it in Editor.selection:
		if it is ShortcutData:
			doomed.append(it)
	if doomed.is_empty():
		return false
	var removed := 0
	Editor.history.begin_group("Delete shortcuts" if doomed.size() > 1 else "Delete shortcut")
	for sc in doomed:
		removed += delete_shortcut(sc)
	Editor.history.end_group()
	Editor.notify(deleted_message("Deleted %d shortcut(s)" % doomed.size(), removed))
	return true

static func deleted_message(what: String, removed_edges: int) -> String:
	if removed_edges == 0:
		return what + "."
	return what + " and the %d AI route edge(s) that followed it. Probabilities of the other edges were left as they were (Edit > Probability > Normalize)." % removed_edges

## The edges of `opp`'s route (shared + its own) that follow `sc`: what the shortcut's probability is.
static func following_edges(sc: ShortcutData, opp: OpponentData) -> Array[RouteEdge]:
	var out: Array[RouteEdge] = []
	var idx := Editor.race.shortcuts.find(sc)
	if idx < 0 or opp == null:
		return out
	for e in RouteView.edges(opp):
		if e.shortcut == idx:
			out.append(e)
	return out

## Those edges for every selected shortcut, in the active route.
static func selected_following_edges() -> Array[RouteEdge]:
	var out: Array[RouteEdge] = []
	var opp := Editor.active_route_opponent()
	for it in Editor.selection:
		if it is ShortcutData:
			out.append_array(following_edges(it, opp))
	return out
