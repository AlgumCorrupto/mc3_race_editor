class_name RouteUtil
extends RefCounted
## Flat, read-only view of an opponent's AI route (the data itself lives in OpponentData.route,
## see RouteData / RouteWaypoint / RouteEdge for the file format).

## Returns { "ids": Array[int]            road id per waypoint,
##           "edges": Array[Vector3i]     (from index, to index, shortcut index; -1 = start / end / none),
##           "probs": Array[float]        parallel to edges }
static func parse(o: OpponentData) -> Dictionary:
	var ids: Array[int] = []
	var edges: Array[Vector3i] = []
	var probs: Array[float] = []
	var route := o.route
	for w in route.waypoints:
		ids.append(w.road_id)
	for e in route.edges:
		edges.append(Vector3i(route.waypoint_index(e.from), route.waypoint_index(e.to), e.shortcut))
		probs.append(e.probability)
	return {"ids": ids, "edges": edges, "probs": probs}
