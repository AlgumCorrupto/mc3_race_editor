class_name AmbientUtil
extends RefCounted
## Screen-space picking and hover marks for the path nodes of controlled ambients, used by the Edit tool's
## Path nodes subtool (same idea as PropSplineUtil).

const NODE_PICK_PX := 16.0 ## how close (control pixels) the cursor must be to a node / segment
const COL_OK := Color(0.4, 1.0, 0.5)

## The path node (not the vehicle's own start) of any ambient nearest to the cursor on screen, or {}:
## { "a": ControlledAmbient, "node": PathNode, "index": int, "d": float }.
static func nearest_node(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var best := {}
	var best_d := NODE_PICK_PX * vp.pixel_scale()
	best_d *= best_d
	for a in Editor.race.ambients:
		for i in a.nodes.size():
			var p := a.nodes[i].position
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"a": a, "node": a.nodes[i], "index": i, "d": d}
	return best

## The point of any ambient's path nearest to the cursor on screen, or {}:
## { "a": ControlledAmbient, "index": segment (from path point `index` to `index + 1`), "position": Vector3, "d": float }.
static func nearest_segment(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var from := cam.project_ray_origin(mouse)
	var to := from + cam.project_ray_normal(mouse) * 20000.0
	var best := {}
	var best_d := NODE_PICK_PX * vp.pixel_scale()
	best_d *= best_d
	for a in Editor.race.ambients:
		var pts := a.path_points()
		for i in range(pts.size() - 1):
			var closest := Geometry3D.get_closest_points_between_segments(pts[i], pts[i + 1], from, to)
			var p: Vector3 = closest[0]
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"a": a, "index": i, "position": p, "d": d}
	return best

## Hover marks: a ring on hover["node"], else a cross on hover["position"] (where a click would insert a node).
static func hover_lines(hover: Dictionary, c: Color, pos: PackedVector3Array, col: PackedColorArray) -> void:
	if hover.is_empty():
		return
	if hover.has("node"):
		var p: Vector3 = (hover["node"] as ControlledAmbient.PathNode).position
		PropSplineUtil.add_ring(pos, col, p, 4.5, c)
		PropSplineUtil.add_line(pos, col, p, p + Vector3.UP * 8.0, c)
	elif hover.has("position"):
		var q: Vector3 = hover["position"]
		PropSplineUtil.add_ring(pos, col, q, 3.0, c)
		PropSplineUtil.add_line(pos, col, q + Vector3(-2, 0.5, 0), q + Vector3(2, 0.5, 0), c)
		PropSplineUtil.add_line(pos, col, q + Vector3(0, 0.5, -2), q + Vector3(0, 0.5, 2), c)
