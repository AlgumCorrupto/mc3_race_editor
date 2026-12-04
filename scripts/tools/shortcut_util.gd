class_name ShortcutUtil
extends RefCounted
## Screen-space picking, hover marks and node handles of existing shortcuts, used by the Edit tool's shortcut subtools
## (Move, Add node, Delete node, Delete shortcut). Nodes and segments are picked by distance on screen.

const NODE_PICK_PX := 16.0 ## how close (control pixels) the cursor must be to a node / segment
const COL_NODE := Color(1.0, 0.6, 1.0, 0.9) ## handle of a node of a shortcut
const COL_NODE_SEL := MonokaiTheme.YELLOW ## ... of the selected shortcut
const COL_DEL := Color(1.0, 0.3, 0.3) ## what a click would delete
const COL_OK := Color(0.4, 1.0, 0.5) ## what a click would use
const COL_SAME := Color(0.7, 0.7, 0.7, 0.8) ## hovered, but it cannot be used
const SNAP_PX := 24.0 ## a dragged / added node snaps to an intersection this close to the cursor (control pixels)

## The intersection nearest to the cursor on screen (within SNAP_PX), or {}: { "id", "position" }. Ids in `exclude` are
## skipped. Same candidates as the Shortcut tool: street / freeway intersections of the traffic network, else the
## <city>.override ellipses when there is no traffic network.
static func nearest_intersection(vp: RaceViewport, pos: Vector2, exclude: PackedInt32Array = PackedInt32Array()) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var max_px := SNAP_PX * vp.pixel_scale()
	var best := {}
	var best_d := max_px * max_px
	var aib := Editor.aib
	if aib != null:
		for r in aib.roads:
			if not r.is_intersection() or exclude.has(r.index):
				continue
			var p := r.effective_position()
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"id": r.index, "position": p}
	else:
		for e in Editor.intersections:
			if exclude.has(e.id) or cam.is_position_behind(e.position):
				continue
			var d := cam.unproject_position(e.position).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"id": e.id, "position": e.position}
	return best

## The shortcut `node` belongs to and its index there: { "sc", "index" } or {}.
static func owner_of(node: ShortcutData.ShortcutNode) -> Dictionary:
	for sc in Editor.race.shortcuts:
		var i := sc.nodes.find(node)
		if i >= 0:
			return {"sc": sc, "index": i}
	return {}

## The mark of an intersection a node would snap to.
static func snap_lines(p: Vector3, pos: PackedVector3Array, col: PackedColorArray) -> void:
	add_ring(pos, col, p, 9.0, COL_OK, 16)
	add_ring(pos, col, p, 5.0, COL_OK, 12)
	add_line(pos, col, p, p + Vector3.UP * 14.0, COL_OK)

## The node of any shortcut nearest to the cursor on screen (within NODE_PICK_PX), or {}:
## { "sc", "index", "node", "d" }.
static func nearest_node(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var max_px := NODE_PICK_PX * vp.pixel_scale()
	var best := {}
	var best_d := max_px * max_px
	for sc in Editor.race.shortcuts:
		for i in sc.nodes.size():
			var p := sc.nodes[i].position
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"sc": sc, "index": i, "node": sc.nodes[i], "d": d}
	return best

## The point of any shortcut's segments nearest to the cursor on screen (within NODE_PICK_PX), or {}:
## { "sc", "index" (the segment's first node), "position" (on the segment, world), "d" }.
static func nearest_segment(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var from := cam.project_ray_origin(mouse)
	var to := from + cam.project_ray_normal(mouse) * 20000.0
	var max_px := NODE_PICK_PX * vp.pixel_scale()
	var best := {}
	var best_d := max_px * max_px
	for sc in Editor.race.shortcuts:
		for i in range(sc.nodes.size() - 1):
			# Closest point of the segment to the cursor ray: exact in 3D, whatever the perspective.
			var closest := Geometry3D.get_closest_points_between_segments(sc.nodes[i].position, sc.nodes[i + 1].position, from, to)
			var p: Vector3 = closest[0]
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"sc": sc, "index": i, "position": p, "d": d}
	return best

## The shortcut whose node or segment is nearest to the cursor, or null.
static func nearest_shortcut(vp: RaceViewport, pos: Vector2) -> ShortcutData:
	var n := nearest_node(vp, pos)
	var s := nearest_segment(vp, pos)
	if n.is_empty() and s.is_empty():
		return null
	if s.is_empty():
		return n["sc"]
	if n.is_empty():
		return s["sc"]
	return n["sc"] if float(n["d"]) <= float(s["d"]) else s["sc"]

static func add_line(pos: PackedVector3Array, col: PackedColorArray, a: Vector3, b: Vector3, c: Color) -> void:
	pos.append(a)
	pos.append(b)
	col.append(c)
	col.append(c)

static func add_ring(pos: PackedVector3Array, col: PackedColorArray, center: Vector3, r: float, c: Color, seg: int = 12) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		add_line(pos, col, center + Vector3(cos(a0) * r, 0.5, sin(a0) * r), center + Vector3(cos(a1) * r, 0.5, sin(a1) * r), c)

## A ring and a post on every node of every shortcut (the selected ones brighter; end nodes get a bigger ring).
static func node_handles(pos: PackedVector3Array, col: PackedColorArray) -> void:
	for sc in Editor.race.shortcuts:
		var nc := COL_NODE_SEL if Editor.is_selected(sc) else COL_NODE
		for i in sc.nodes.size():
			var q := sc.nodes[i].position
			var is_end := i == 0 or i == sc.nodes.size() - 1
			add_ring(pos, col, q, 5.0 if is_end else 3.0, nc)
			add_line(pos, col, q, q + Vector3.UP * 5.0, nc)

## The mark of what is under the cursor. `subtool_id`: &"move" / &"delete_node" (a node), &"add_node" (a point on a
## segment), &"delete_shortcut" (the whole shortcut in red). `hover` is the dictionary of nearest_node / nearest_segment
## / { "sc" } for the last one.
static func hover_lines(hover: Dictionary, subtool_id: StringName, pos: PackedVector3Array, col: PackedColorArray) -> void:
	if hover.is_empty():
		return
	match subtool_id:
		&"move":
			if hover.has("node"):
				var p: Vector3 = (hover["node"] as ShortcutData.ShortcutNode).position
				add_ring(pos, col, p, 7.0, COL_OK)
				add_line(pos, col, p, p + Vector3.UP * 10.0, COL_OK)
		&"delete_node":
			if hover.has("node"):
				var ok := ShortcutActions.node_delete_problem(hover["sc"], int(hover["index"])) == ""
				var c := COL_DEL if ok else COL_SAME
				var p2: Vector3 = (hover["node"] as ShortcutData.ShortcutNode).position
				add_ring(pos, col, p2, 7.0, c)
				add_line(pos, col, p2, p2 + Vector3.UP * 10.0, c)
		&"add_node":
			if hover.has("position"):
				var q: Vector3 = hover["position"]
				add_ring(pos, col, q, 5.0, COL_OK)
				add_line(pos, col, q + Vector3(-3, 0.5, 0), q + Vector3(3, 0.5, 0), COL_OK)
				add_line(pos, col, q + Vector3(0, 0.5, -3), q + Vector3(0, 0.5, 3), COL_OK)
		&"delete_shortcut", &"probability":
			var sc: ShortcutData = hover.get("sc")
			if sc != null:
				var wc := COL_DEL if subtool_id == &"delete_shortcut" else COL_OK
				for i in range(1, sc.nodes.size()):
					add_line(pos, col, sc.nodes[i - 1].position + Vector3.UP * 1.5, sc.nodes[i].position + Vector3.UP * 1.5, wc)
