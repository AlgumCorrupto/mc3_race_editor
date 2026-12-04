class_name RouteData
extends RefCounted
## The AI route of one opponent: a graph of waypoints (roads) and probability-weighted edges.
##
##   \tRoute
##   \t{
##   \t\tWaypoint <road id> <flag> f f f f      (index in this list = waypoint index)
##   \t\tedge <from wp> <to wp> <probability> <shortcut>
##   \t}
##
## The block is pulled out of OpponentData.other_lines on load (`extract`) and written back
## at the same place on save (`OpponentData.serialize`). Lines that were not edited are
## written back byte for byte; lines this class does not understand are kept in
## `extra_lines` (written before the waypoints).

const END_STUB := 12.0 ## world units: how far the stub of an edge to the route's end points up

var present: bool = false ## write a Route block at all (true once the file had one or a waypoint was added)
var at: int = -1 ## index in the opponent's other_lines where the block goes (-1 = at the end)
var head: Array[String] = ["\tRoute", "\t{"]
var close_line: String = "\t}"
var waypoints: Array[RouteWaypoint] = []
var edges: Array[RouteEdge] = []
var extra_lines: Array[String] = []

## Block header as the game writes it (MC2 + MC3 samples), in this order:
##   RedoStartCutOnLap <n> / NumOfLaps <n> / numWaypoints <count> / Waypoint ... / numEdges <count> / edge ...
## The two counts are never stored: they are regenerated on every write. `laps` is -1 when the
## source had no NumOfLaps line. `header_present` = write the header lines at all.
var header_present: bool = false
var redo_start_cut: String = "1"
var laps: int = -1
## The block body exactly as read, reused while nothing changed (state_key() == raw_state).
var raw_body: Array[String] = []
var raw_state: String = ""

static func sig(from_index: int, to_index: int, p: float, shortcut: int) -> String:
	return "%d %d %.6f %d" % [from_index, to_index, p, shortcut]

## Removes the Route block from `lines` (in place) and returns it parsed. If there is none,
## `lines` is untouched and the result has present == false.
static func extract(lines: Array[String]) -> RouteData:
	var r := RouteData.new()
	var i := 0
	while i < lines.size():
		if lines[i].strip_edges() == "Route" and i + 1 < lines.size() and lines[i + 1].strip_edges() == "{":
			break
		i += 1
	if i >= lines.size():
		return r
	var body := TextUtil.take_block(lines, i + 1)
	var close_idx := i + 2 + body.size()
	var terminated := close_idx < lines.size() and lines[close_idx].strip_edges() == "}"
	r.present = true
	r.at = i
	r.head.clear()
	r.head.append(lines[i])
	r.head.append(lines[i + 1])
	if terminated:
		r.close_line = lines[close_idx]
	var edge_lines: Array[String] = []
	for l in body:
		var t := TextUtil.tokens(l)
		if t.size() >= 3 and t[0] == "Waypoint":
			var w := RouteWaypoint.new()
			w.road_id = int(t[1])
			w.flag = t[2]
			w.tail = t.slice(3)
			w.raw_line = l
			w.raw_sig = w.signature()
			r.waypoints.append(w)
		elif t.size() >= 3 and t[0] == "edge":
			edge_lines.append(l)
		elif r.take_header_line(l):
			pass
		elif l.strip_edges() == "":
			pass # stray blank line (the samples have one before numEdges); not worth keeping
		else:
			r.extra_lines.append(l)
	for l in edge_lines:
		var t := TextUtil.tokens(l)
		var fi := int(t[1])
		var ti := int(t[2])
		var e := RouteEdge.new()
		e.from = r.waypoints[fi] if fi >= 0 and fi < r.waypoints.size() else null
		e.to = r.waypoints[ti] if ti >= 0 and ti < r.waypoints.size() else null
		e.probability = float(t[3]) if t.size() >= 4 else 1.0
		e.shortcut = int(t[4]) if t.size() >= 5 else -1
		e.raw_line = l
		e.raw_sig = sig(fi, ti, e.probability, e.shortcut)
		r.edges.append(e)
	r.raw_body.assign(body)
	r.raw_state = r.state_key()
	var count := (close_idx - i + 1) if terminated else (lines.size() - i)
	for _k in count:
		lines.remove_at(i)
	return r

## Takes a header line (RedoStartCutOnLap / NumOfLaps / numWaypoints / numEdges) into the fields.
## Returns false for any other line. The two counts are only recognised, not stored.
func take_header_line(l: String) -> bool:
	var t := TextUtil.tokens(l)
	if t.size() < 2:
		return false
	match t[0]:
		"RedoStartCutOnLap":
			redo_start_cut = t[1]
		"NumOfLaps":
			laps = int(t[1])
		"numWaypoints", "numEdges":
			pass
		_:
			return false
	header_present = true
	return true

## Everything that ends up in the file, for "did anything change since it was read".
func state_key() -> String:
	var s := PackedStringArray([redo_start_cut, str(laps), "|".join(extra_lines)])
	for w in waypoints:
		s.append("W" + w.signature())
	for e in edges:
		s.append("E%d>%d|%.6f|%d" % [waypoint_index(e.from), waypoint_index(e.to), e.probability, e.shortcut])
	return "\n".join(s)

## The block as file lines (empty when not present).
func serialize() -> PackedStringArray:
	var out := PackedStringArray()
	if not present:
		return out
	out.append(head[0])
	out.append(head[1])
	if not raw_body.is_empty() and state_key() == raw_state:
		out.append_array(PackedStringArray(raw_body)) # untouched: byte for byte
		out.append(close_line)
		return out
	if header_present:
		out.append("\t\tRedoStartCutOnLap %s " % redo_start_cut)
		if laps >= 0:
			out.append("\t\tNumOfLaps %d " % laps)
		out.append("\t\tnumWaypoints %d " % waypoints.size())
	for l in extra_lines:
		out.append(l)
	for w in waypoints:
		out.append(w.serialize())
	if header_present:
		out.append("\t\tnumEdges %d " % edges.size())
	for e in edges:
		out.append(edge_line(e))
	out.append(close_line)
	return out

func edge_line(e: RouteEdge) -> String:
	var fi := waypoint_index(e.from)
	var ti := waypoint_index(e.to)
	if e.raw_line != "" and e.raw_sig == sig(fi, ti, e.probability, e.shortcut):
		return e.raw_line
	return "\t\tedge %d %d %.6f %d " % [fi, ti, e.probability, e.shortcut]

## File index of a waypoint (-1 for null = start / end).
func waypoint_index(w: RouteWaypoint) -> int:
	return waypoints.find(w) if w != null else -1

func is_empty() -> bool:
	return waypoints.is_empty() and edges.is_empty()

## Edges that leave `from` (null = the opponent's start).
func outgoing(from: RouteWaypoint) -> Array[RouteEdge]:
	var out: Array[RouteEdge] = []
	for e in edges:
		if e.from == from:
			out.append(e)
	return out

func edge_between(from: RouteWaypoint, to: RouteWaypoint) -> RouteEdge:
	for e in edges:
		if e.from == from and e.to == to:
			return e
	return null

## Edges that start or end at `w`.
func edges_touching(w: RouteWaypoint) -> Array[RouteEdge]:
	var out: Array[RouteEdge] = []
	for e in edges:
		if e.from == w or e.to == w:
			out.append(e)
	return out

## World ends [a, b] of an edge, or [] if a road is unknown. `start` is where an edge
## from the start begins (the opponent's grid slot). An edge to the end gets a short upward stub.
func edge_ends(e: RouteEdge, start: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var a: Vector3 = start
	if e.from != null:
		var pa: Variant = e.from.world_position()
		if pa == null:
			return out
		a = pa
	var b: Vector3 = a + Vector3.UP * END_STUB
	if e.to != null:
		var pb: Variant = e.to.world_position()
		if pb == null:
			return out
		b = pb
	out.append(a)
	out.append(b)
	return out

## Same graph = same key (used to draw identical routes of several opponents once).
func key() -> String:
	var s := PackedStringArray()
	for w in waypoints:
		s.append(str(w.road_id))
	for e in edges:
		# By road, not by index: ramification edges may end at waypoints of the shared route.
		s.append("%d>%d" % [e.from.road_id if e.from != null else -1, e.to.road_id if e.to != null else -1])
	return ",".join(s)
