class_name VaLanes
extends RefCounted
## PROVISIONAL (see docs/VA_PROVISIONAL.md). Spatial index over the directed lanes ("rails") of the city traffic
## network (AibData), so the VA tool can find the lane nearest to the cursor and pick random lane positions.
## Closed rails (AibData.FLAG_CLOSED) and railroad roads (type 3: trains) are left out: ambient cars do not drive there.

const CELL := 64.0
const ROAD_RAILROAD := 3

var aib: AibData
var rails := PackedInt32Array() ## indices of the rails that are indexed
var _cells: Dictionary = {} ## Vector2i -> PackedInt32Array of rail indices

static func build(data: AibData) -> VaLanes:
	var l := VaLanes.new()
	l.aib = data
	for i in data.rail_from.size():
		var a := data.rail_from[i]
		var b := data.rail_to[i]
		if a < 0 or b < 0 or a >= data.node_pos.size() or b >= data.node_pos.size():
			continue
		if (data.rail_flags[i] & AibData.FLAG_CLOSED) != 0:
			continue
		var road := data.rail_road[i]
		if road >= 0 and road < data.roads.size() and data.roads[road].road_type == ROAD_RAILROAD:
			continue
		l._add(i, data.node_pos[a], data.node_pos[b])
	return l

func _add(index: int, a: Vector3, b: Vector3) -> void:
	rails.append(index)
	var length := a.distance_to(b)
	var steps := maxi(1, ceili(length / (CELL * 0.5)))
	var last := Vector2i(1 << 30, 1 << 30)
	for s in steps + 1:
		var p := a.lerp(b, float(s) / float(steps))
		var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if c == last:
			continue
		last = c
		var list: PackedInt32Array = _cells.get(c, PackedInt32Array())
		if list.is_empty() or list[list.size() - 1] != index:
			list.append(index)
		_cells[c] = list

func is_empty() -> bool:
	return rails.is_empty()

## Position / heading of a rail at fraction t: { "rail", "t", "position", "dir" } (dir is the unit direction a -> b).
func point_on(rail: int, t: float) -> Dictionary:
	var a := aib.node_pos[aib.rail_from[rail]]
	var b := aib.node_pos[aib.rail_to[rail]]
	var d := b - a
	var dir := d.normalized() if d.length() > 0.001 else Vector3.FORWARD
	return {"rail": rail, "t": t, "position": a.lerp(b, t), "dir": dir}

## The indexed lane nearest to `p` within `max_dist` metres (height differences count half, so a lane on an
## overpass is not taken for the road underneath): { "rail", "t", "position", "dir", "distance" } or {}.
func nearest(p: Vector3, max_dist: float) -> Dictionary:
	var best := {}
	var best_d := max_dist
	var reach := ceili(max_dist / CELL)
	var c0 := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	var seen := {}
	for cx in range(c0.x - reach, c0.x + reach + 1):
		for cz in range(c0.y - reach, c0.y + reach + 1):
			var list: PackedInt32Array = _cells.get(Vector2i(cx, cz), PackedInt32Array())
			for r in list:
				if seen.has(r):
					continue
				seen[r] = true
				var a := aib.node_pos[aib.rail_from[r]]
				var b := aib.node_pos[aib.rail_to[r]]
				var ab := b - a
				var len2 := ab.length_squared()
				var t := 0.0 if len2 < 0.000001 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var q := a + ab * t
				var dx := p.x - q.x
				var dz := p.z - q.z
				var dy := (p.y - q.y) * 0.5
				var d := sqrt(dx * dx + dz * dz + dy * dy)
				if d < best_d:
					best_d = d
					best = point_on(r, t)
					best["distance"] = d
	return best

## Random rail positions inside the disc (`center` XZ, `radius`), at least `spacing` metres apart, up to `count`
## of them. Rails are drawn with a probability proportional to their length. Each is a point_on() Dictionary.
func scatter(center: Vector3, radius: float, count: int, spacing: float, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	# The rails near the disc (grid cells that overlap it), with a running length for the weighted pick.
	var near: Array[int] = []
	var running := PackedFloat32Array()
	var total := 0.0
	var seen := {}
	var reach := ceili(radius / CELL) + 1
	var c0 := Vector2i(floori(center.x / CELL), floori(center.z / CELL))
	for cx in range(c0.x - reach, c0.x + reach + 1):
		for cz in range(c0.y - reach, c0.y + reach + 1):
			var list: PackedInt32Array = _cells.get(Vector2i(cx, cz), PackedInt32Array())
			for r in list:
				if seen.has(r):
					continue
				seen[r] = true
				near.append(r)
				total += aib.node_pos[aib.rail_from[r]].distance_to(aib.node_pos[aib.rail_to[r]]) + 0.01
				running.append(total)
	if near.is_empty():
		return out
	var tries := count * 40
	while out.size() < count and tries > 0:
		tries -= 1
		var pick := rng.randf() * total
		var lo := 0
		var hi := near.size() - 1
		while lo < hi: # first rail whose running length reaches `pick`
			var mid := (lo + hi) >> 1
			if running[mid] < pick:
				lo = mid + 1
			else:
				hi = mid
		var pt := point_on(near[lo], rng.randf())
		var pos: Vector3 = pt["position"]
		if Vector2(pos.x - center.x, pos.z - center.z).length() > radius:
			continue
		var clear := true
		for o in out:
			if (o["position"] as Vector3).distance_to(pos) < spacing:
				clear = false
				break
		if clear:
			out.append(pt)
	return out
