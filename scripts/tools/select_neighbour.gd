class_name SelectNeighbour
extends RefCounted
## The ' key: replaces the selection with the closest object that is not selected. Overlapping objects (shortcuts on top of each
## other, props in a pile) cannot be told apart by clicking, so pressing it again walks on to the next closest one, nearest first;
## Shift + ' walks back. The order is fixed when the walk starts (from what was selected then) and kept while each press only
## moves the selection to the object it picked. Select something else and the walk starts over.
##
## "Closest" compares the shapes, not one point each: the smallest distance between any point of the selection and any point
## of the other object (every node of a shortcut or path, both ends of a trigger line, ...), so two shortcuts that run side by
## side are at distance ~0 even when their first nodes are far apart. With nothing selected it is the object closest to the camera.

const MAX_LIST := 24 ## how many neighbours a walk keeps
const MAX_POINTS := 64 ## long shapes are sampled down to this many points

static var _list: Array = [] ## items, nearest first
static var _dist: PackedFloat32Array = PackedFloat32Array()
static var _pos: int = -1 ## index in _list of the item the last press selected
static var _race: RaceData

## Every selectable thing with a place in the world (timer triggers have none; roads and route parts are reference layers).
static func candidates(race: RaceData) -> Array:
	var out: Array = [race]
	out.append_array(race.checkpoints)
	if race.mode().has_power_ups:
		out.append_array(race.power_ups)
	out.append_array(race.opponents)
	for t in race.triggers:
		if t.kind == TriggerData.Kind.LINE:
			out.append(t)
	out.append_array(race.shortcuts)
	out.append_array(race.props)
	out.append_array(race.prop_splines)
	out.append_array(race.ambients)
	out.append_array(race.trains)
	return out

## The points that stand for the item's shape.
static func points_of(item: Object) -> PackedVector3Array:
	var pts := PackedVector3Array()
	if item is ShortcutData:
		for n in item.nodes:
			pts.append(n.position)
	elif item is PropSplineData:
		for p in item.points:
			pts.append(p.position)
	elif item is ControlledAmbient:
		pts.append(item.position)
		for n in item.nodes:
			pts.append(n.position)
	elif item is TriggerData:
		pts.append(item.line_a)
		pts.append(item.line_b)
		pts.append((item.line_a + item.line_b) * 0.5)
	else:
		var p: Variant = SelectionUtil.position_of(item)
		if p != null:
			pts.append(p)
	if pts.size() > MAX_POINTS:
		var thin := PackedVector3Array()
		var step := float(pts.size() - 1) / float(MAX_POINTS - 1)
		for i in MAX_POINTS:
			thin.append(pts[int(round(i * step))])
		pts = thin
	return pts

static func _gap_sq(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var best := INF
	for p in a:
		for q in b:
			var d := p.distance_squared_to(q)
			if d < best:
				best = d
	return best

## Selects the next (or with `backwards` the previous) neighbour. `camera_pos` is used when nothing is selected.
static func step(camera_pos: Vector3, backwards: bool = false) -> void:
	var race := Editor.race
	var sel := Editor.selection
	var walking: bool = _race == race and _pos >= 0 and _pos < _list.size() and sel.size() == 1 and sel[0] == _list[_pos]
	if not walking:
		if not _start(race, camera_pos):
			Editor.notify("Nothing else to select.")
			return
	var n := _list.size()
	if walking:
		_pos = posmod(_pos + (-1 if backwards else 1), n)
	else:
		_pos = n - 1 if backwards else 0
	var item: Object = _list[_pos]
	Editor.select([item])
	Editor.notify("%s - %.1f m away (%d of %d nearest; ' again for the next one, Shift+' back)" % [
		SelectionUtil.label_of(item), sqrt(_dist[_pos]), _pos + 1, n])

static func _start(race: RaceData, camera_pos: Vector3) -> bool:
	_race = race
	_list = []
	_dist = PackedFloat32Array()
	_pos = -1
	var ref := PackedVector3Array()
	for it in Editor.selection:
		ref.append_array(points_of(it))
	if ref.is_empty():
		ref.append(camera_pos)
	var scored: Array = [] # [distance squared, item]
	for it in candidates(race):
		if Editor.is_selected(it):
			continue
		var pts := points_of(it)
		if pts.is_empty():
			continue
		scored.append([_gap_sq(ref, pts), it])
	if scored.is_empty():
		return false
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in mini(scored.size(), MAX_LIST):
		_list.append(scored[i][1])
		_dist.append(scored[i][0])
	return true
