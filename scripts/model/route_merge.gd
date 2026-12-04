class_name RouteMerge
extends RefCounted
## Converts between the file's per-opponent routes and the editor's shared route + ramifications
## (see RouteView).
##
##  split()         .rac / old project -> shared route ("all") + a ramification per opponent.
##  export_route()  shared + ramification -> the opponent's own full route for the .rac. If it is
##                  still equivalent to the route that was imported, the imported lines are written
##                  back byte for byte.
##
## split() in detail:
##  1. Waypoints are matched by KEY = signature (road, flag, tail) + occurrence number of that signature
##     inside the route ("93#0", "93#1"). That is what lets a route that visits the same road twice be
##     shared; two waypoints on one road are told apart by their order.
##  2. Opponents do not all have to look alike. The SHARING GROUP is the biggest set of opponents with
##     the same waypoints, plus opponents with a similar route as long as "all" stays worth it (see
##     sharing_group). Opponents outside it (an empty route, a cop with a single waypoint of its own, ...)
##     set `uses_shared = false`: they keep their full route as their own and never get the shared one.
##     A group of fewer than two opponents shares nothing.
##  3. Inside the group, what EVERY member has in common goes to "all": waypoints by key, edges by leg
##     (from key, to key, shortcut). A shared edge's probability is the most common one among the members;
##     members that differ keep an own edge with the same leg (an override).

const EPS := 0.000001

## Key of every waypoint of `r` (waypoint object -> "<signature>#<occurrence>").
static func waypoint_keys(r: RouteData) -> Dictionary:
	var out := {}
	var seen := {}
	for w in r.waypoints:
		var s := w.signature()
		var n := int(seen.get(s, 0))
		seen[s] = n + 1
		out[w] = "%s#%d" % [s, n]
	return out

## Order-insensitive description of a route (what makes two routes "the same").
static func semantic_key(r: RouteData) -> String:
	var keys := waypoint_keys(r)
	var parts := PackedStringArray()
	for w in r.waypoints:
		parts.append("W" + str(keys[w]))
	for e in r.edges:
		parts.append("E%s>%s|%.6f|%d" % [_end_key(e.from, keys), _end_key(e.to, keys), e.probability, e.shortcut])
	parts.sort()
	return "\n".join(parts)

static func _end_key(w: RouteWaypoint, keys: Dictionary) -> String:
	if w == null:
		return "^"
	return str(keys.get(w, "?"))

static func _copy_edge(e: RouteEdge, from: RouteWaypoint, to: RouteWaypoint, p: float) -> RouteEdge:
	var n := RouteEdge.new()
	n.from = from
	n.to = to
	n.probability = p
	n.shortcut = e.shortcut
	return n

## Indices of the opponents that share the route "all" (see the header). Empty = share nothing.
## Seed: the most common identical set of waypoint keys. Other opponents are tried by how much of the
## seed_key they contain; one joins only if the shared part stays worth it, i.e. members * shared waypoints
## does not drop (a stray route that would shrink "all" to a waypoint or two stays out).
static func sharing_group(full: Array[RouteData], keys: Array[Dictionary]) -> Array[int]:
	var sets: Array[Dictionary] = [] # per opponent: key -> true ({} = no waypoints)
	var canon: Array[String] = []
	var counts := {}
	for i in full.size():
		var d := {}
		for k in keys[i].values():
			d[k] = true
		sets.append(d)
		if d.is_empty():
			canon.append("")
			continue
		var ks := PackedStringArray(d.keys())
		ks.sort()
		var c := "\n".join(ks)
		canon.append(c)
		counts[c] = int(counts.get(c, 0)) + 1
	var seed_key := ""
	var best_n := 0
	var best_len := 0
	for c in counts:
		var n: int = counts[c]
		var size := String(c).count("\n") + 1
		if n > best_n or (n == best_n and size > best_len):
			seed_key = c
			best_n = n
			best_len = size
	var group: Array[int] = []
	if seed_key == "":
		return group
	var common := {}
	for k in seed_key.split("\n"):
		common[k] = true
	var rest: Array[int] = []
	for i in full.size():
		if canon[i] == seed_key:
			group.append(i)
		elif canon[i] != "":
			rest.append(i)
	# Most overlap with the seed first (stable, so ties keep file order).
	var overlap := {}
	for i in rest:
		var hits := 0
		for k in sets[i]:
			if common.has(k):
				hits += 1
		overlap[i] = hits
	rest.sort_custom(func(a: int, b: int) -> bool: return overlap[a] > overlap[b] or (overlap[a] == overlap[b] and a < b))
	for i in rest:
		if overlap[i] == 0:
			continue
		var next := {}
		for k in common:
			if sets[i].has(k):
				next[k] = true
		if group.size() * next.size() >= (group.size() - 1) * common.size():
			group.append(i)
			common = next
	if group.size() < 2:
		group.clear()
	group.sort()
	return group

## ONE route per race (the shared "all" route), written for every opponent; there are no per-opponent
## ramifications any more. Takes the fullest route found in the file / old project (the opponent with the most
## waypoints) as that route and drops everything not reachable from its start (see prune_unreachable).
## `OpponentData.imported_route` is kept, so the opponent whose route this was is still written back byte for byte.
static func split(race: RaceData) -> void:
	var shared := RouteData.new()
	race.shared_opponent.route = shared
	var best: RouteData = null
	for o in race.opponents:
		if o.imported_route == null:
			o.imported_route = o.route
		o.imported_key = semantic_key(o.imported_route)
		o.route = RouteData.new()
		o.uses_shared = true
		var r := o.imported_route
		if not r.waypoints.is_empty() and (best == null or r.waypoints.size() > best.waypoints.size()):
			best = r
	if best == null:
		return
	for w in best.waypoints:
		shared.waypoints.append(w)
	for e in best.edges:
		shared.edges.append(_copy_edge(e, e.from, e.to, e.probability))
	shared.present = true
	prune_unreachable(shared)

## A project saved with ramifications: they are dropped (opponents only ever follow the shared route now),
## then the shared route loses what is not connected to its start.
static func flatten(race: RaceData) -> void:
	for o in race.opponents:
		o.route = RouteData.new()
		o.uses_shared = true
	prune_unreachable(race.shared_opponent.route)

## Waypoints reachable from the route's start: the targets of its start edges, else its first waypoint.
## Returns { RouteWaypoint: true }.
static func reachable_set(r: RouteData) -> Dictionary:
	var seen := {}
	if r.waypoints.is_empty():
		return seen
	var todo: Array[RouteWaypoint] = []
	for e in r.edges:
		if e.from == null and e.to != null and not todo.has(e.to):
			todo.append(e.to)
	if todo.is_empty():
		todo.append(r.waypoints[0])
	while not todo.is_empty():
		var cur: RouteWaypoint = todo.pop_back()
		if seen.has(cur):
			continue
		seen[cur] = true
		for e in r.edges:
			if e.from == cur and e.to != null and not seen.has(e.to):
				todo.append(e.to)
	return seen

## A route is ONE connected graph: removes (without undo) every waypoint that cannot be reached from the
## start and every edge touching one. Returns how many items went.
static func prune_unreachable(r: RouteData) -> int:
	var seen := reachable_set(r)
	var keep_w: Array[RouteWaypoint] = []
	for w in r.waypoints:
		if seen.has(w):
			keep_w.append(w)
	var keep_e: Array[RouteEdge] = []
	for e in r.edges:
		if (e.from == null or seen.has(e.from)) and (e.to == null or seen.has(e.to)):
			keep_e.append(e)
	var gone := (r.waypoints.size() - keep_w.size()) + (r.edges.size() - keep_e.size())
	r.waypoints = keep_w
	r.edges = keep_e
	return gone

## The shared waypoint standing in for `w` (or `w` itself when it is the route's own; null stays null).
static func _map_end(w: RouteWaypoint, keyof: Dictionary, shared_by_key: Dictionary) -> RouteWaypoint:
	if w == null:
		return null
	var k: String = keyof.get(w, "")
	return shared_by_key[k] if shared_by_key.has(k) else w

## Key of an edge's leg, or "" if an end is a route-own waypoint.
static func _leg_of(e: RouteEdge, keyof: Dictionary, shared_by_key: Dictionary) -> String:
	var fk := "^"
	var tk := "^"
	if e.from != null:
		fk = str(keyof.get(e.from, ""))
		if fk == "" or not shared_by_key.has(fk):
			return ""
	if e.to != null:
		tk = str(keyof.get(e.to, ""))
		if tk == "" or not shared_by_key.has(tk):
			return ""
	return "%s>%s|%d" % [fk, tk, e.shortcut]

## The opponent's own full route for the .rac: shared route + its ramification (just its own route when
## it does not use the shared one). Returns the imported route object itself when nothing that matters
## changed since the import.
## `race_laps` >= 0: the route is written with the full header, NumOfLaps = the race's laps, and even an
## empty route gets its block (as the game's files do). -1 = leave header and laps as imported.
static func export_route(shared: RouteData, o: OpponentData, race_laps: int = -1) -> RouteData:
	var src: RouteData = o.imported_route
	var merged := RouteData.new()
	if o.uses_shared:
		merged.waypoints.append_array(shared.waypoints)
	merged.waypoints.append_array(o.route.waypoints)
	var used: Array[RouteEdge] = []
	if o.uses_shared:
		for e in shared.edges:
			var ov: RouteEdge = null
			for own in o.route.edges:
				if RouteView.same_leg(own, e):
					ov = own
					break
			if ov != null:
				used.append(ov)
				merged.edges.append(ov)
			else:
				merged.edges.append(e)
	for own in o.route.edges:
		if not used.has(own):
			merged.edges.append(own)
	# Drop edges that point at a waypoint that no longer exists.
	var ok_edges: Array[RouteEdge] = []
	for e in merged.edges:
		if (e.from == null or merged.waypoints.has(e.from)) and (e.to == null or merged.waypoints.has(e.to)):
			ok_edges.append(e)
	merged.edges = ok_edges
	merged.present = not merged.waypoints.is_empty() or not merged.edges.is_empty()
	if src != null:
		merged.present = merged.present or src.present
		merged.at = src.at
		merged.head = src.head
		merged.close_line = src.close_line
		merged.extra_lines = src.extra_lines
		merged.header_present = src.header_present
		merged.redo_start_cut = src.redo_start_cut
		merged.laps = src.laps
		if semantic_key(merged) == o.imported_key and (race_laps < 0 or src.laps < 0 or src.laps == race_laps):
			return src
	if race_laps >= 0:
		merged.present = true
		merged.header_present = true
		merged.laps = race_laps
	return merged

## What would keep an opponent from driving its route, found on the routes AS THEY WILL BE WRITTEN
## (export_route: shared + ramification). One text per problem; empty = nothing found. Opponents without any
## waypoint (cops, blockers) are fine. Calibrated on the 537 routes of the stock Tokyo races: every waypoint
## of every one is reachable from the route's start (the targets of its start edges, else its first waypoint),
## and none of their 4277 edges is without a shortcut.
static func route_problems(race: RaceData) -> PackedStringArray:
	var out := PackedStringArray()
	var shared := race.shared_opponent.route
	for i in race.opponents.size():
		var r := export_route(shared, race.opponents[i], race.laps)
		if r.waypoints.is_empty():
			continue
		var seen := reachable_set(r)
		var lost: Array[String] = []
		var twins: Array[String] = []
		for w in r.waypoints:
			if seen.has(w):
				continue
			lost.append(str(w.road_id))
			for v in r.waypoints:
				if v != w and seen.has(v) and v.road_id == w.road_id and not twins.has(str(w.road_id)):
					twins.append(str(w.road_id))
		if not lost.is_empty():
			var stops: Array[String] = []
			for w in r.waypoints:
				if seen.has(w) and r.outgoing(w).is_empty():
					stops.append(str(w.road_id))
			var msg := "Opponent %d: %d of %d waypoints can never be reached from its start (roads %s)." % [i, lost.size(), r.waypoints.size(), ", ".join(lost)]
			if not stops.is_empty():
				msg += " The route stops at road %s: no edge leaves it." % ", ".join(stops)
			if not twins.is_empty():
				msg += " Roads %s have two waypoints (edges cannot cross between them; delete one and reconnect)." % ", ".join(twins)
			out.append(msg)
		var plain := 0
		for e in r.edges:
			if e.shortcut < 0:
				plain += 1
		if plain > 0:
			out.append("Opponent %d: %d edge(s) follow no shortcut (-1). Every edge in the game's own races follows one; whether the AI can drive a plain edge is not verified. A plain edge from the start aims in a straight line at the first waypoint: draw a start shortcut (Shortcut tool > Start)." % [i, plain])
	out.append_array(shortcut_road_problems(race))
	return out

## Shortcuts whose first / last node does not sit on the road their Source / DestinationIntersection names. The AI
## navigates by those ids, so a wrong id makes it steer for a road somewhere else on the map (the cars ignore the
## road layout, drive at walls or take another route). Needs the traffic network (<city>_city.aib).
## Calibrated on the stock Tokyo races: a shortcut leaves its source road's centre and ends within the destination
## road's extent, so more than max(radius, 30) + 5 units away means the id is not that road's.
static func shortcut_road_problems(race: RaceData) -> PackedStringArray:
	var out := PackedStringArray()
	if race.shortcuts.is_empty():
		return out
	var aib := Editor.aib
	if aib == null:
		out.append("The city's traffic network (<city>_city.aib) is not loaded, so the road ids of the shortcuts and waypoints could not be checked. A wrong id makes the AI steer for a road elsewhere on the map. Set the game path in Options > Settings.")
		return out
	for i in race.shortcuts.size():
		var sc := race.shortcuts[i]
		if sc.nodes.size() < 2:
			continue
		var checks: Array = [
			[sc.source_intersection, sc.nodes[0].position, "starts"],
			[sc.destination_intersection, sc.nodes[sc.nodes.size() - 1].position, "ends"],
		]
		for c in checks:
			var id: int = c[0]
			if id < 0:
				continue
			if id >= aib.roads.size():
				out.append("Shortcut %d: road %d does not exist (the traffic network has %d roads)." % [i, id, aib.roads.size()])
				continue
			var road := aib.roads[id]
			var p: Vector3 = c[1]
			var rp := road.effective_position()
			var d := Vector2(p.x - rp.x, p.z - rp.z).length()
			if d > maxf(road.radius, 30.0) + 5.0:
				out.append("Shortcut %d %s %.0f units from road %d (that road sits at %.0f, %.0f): the road id is probably wrong, so the AI would steer for the wrong place (Edit > Fix Road Ids From Geometry repairs it)." % [i, c[2], d, id, rp.x, rp.z])
	return out
