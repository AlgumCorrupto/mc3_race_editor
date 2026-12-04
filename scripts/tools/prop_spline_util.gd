class_name PropSplineUtil
extends RefCounted
## Screen-space picking and hover marks for prop splines, shared by the Prop tool (Spline subtool)
## and the Edit tool (prop spline subtools).

const POINT_PICK_PX := 16.0 ## how close (control pixels) the cursor must be to a spline point / segment
const COL_OK := Color(0.4, 1.0, 0.5)
const COL_DEL := Color(1.0, 0.3, 0.3)

## The control point of any spline nearest to the cursor on screen (within POINT_PICK_PX), or {}.
static func nearest_point(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var max_px := POINT_PICK_PX * vp.pixel_scale()
	var best := {}
	var best_d := max_px * max_px
	for sp in Editor.race.prop_splines:
		for i in sp.points.size():
			var p := sp.points[i].position
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"sp": sp, "index": i, "point": sp.points[i], "d": d}
	return best

## The point of any spline's path nearest to the cursor on screen (within POINT_PICK_PX), or {}.
## "index" is the control point the segment starts from, "position" the point on the path.
static func nearest_segment(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var from := cam.project_ray_origin(mouse)
	var to := from + cam.project_ray_normal(mouse) * 20000.0
	var max_px := POINT_PICK_PX * vp.pixel_scale()
	var best := {}
	var best_d := max_px * max_px
	for sp in Editor.race.prop_splines:
		var ps := sp.path_segments()
		var pts: PackedVector3Array = ps["pts"]
		var seg: PackedInt32Array = ps["seg"]
		for i in range(pts.size() - 1):
			var closest := Geometry3D.get_closest_points_between_segments(pts[i], pts[i + 1], from, to)
			var p: Vector3 = closest[0]
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"sp": sp, "index": seg[i], "position": p, "d": d}
	return best

## The spline whose point or path is nearest to the cursor, or null.
static func nearest_spline(vp: RaceViewport, pos: Vector2) -> PropSplineData:
	var n := nearest_point(vp, pos)
	var s := nearest_segment(vp, pos)
	if n.is_empty() and s.is_empty():
		return null
	if s.is_empty():
		return n["sp"]
	if n.is_empty():
		return s["sp"]
	return n["sp"] if float(n["d"]) <= float(s["d"]) else s["sp"]

static func add_line(pos: PackedVector3Array, col: PackedColorArray, a: Vector3, b: Vector3, c: Color) -> void:
	pos.append(a)
	pos.append(b)
	col.append(c)
	col.append(c)

static func add_ring(pos: PackedVector3Array, col: PackedColorArray, center: Vector3, r: float, c: Color, seg: int = 16) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		add_line(pos, col, center + Vector3(cos(a0) * r, 0.5, sin(a0) * r), center + Vector3(cos(a1) * r, 0.5, sin(a1) * r), c)

## Hover marks: the whole path of hover["sp"] (whole_spline), else a ring on hover["point"] or a cross on hover["position"].
static func hover_lines(hover: Dictionary, c: Color, whole_spline: bool, pos: PackedVector3Array, col: PackedColorArray) -> void:
	if hover.is_empty():
		return
	if whole_spline:
		var pts: PackedVector3Array = (hover["sp"] as PropSplineData).path()
		for i in range(1, pts.size()):
			add_line(pos, col, pts[i - 1] + Vector3.UP * 1.2, pts[i] + Vector3.UP * 1.2, c)
		return
	if hover.has("point"):
		var p: Vector3 = (hover["point"] as PropSplinePoint).position
		add_ring(pos, col, p, 4.5, c)
		add_line(pos, col, p, p + Vector3.UP * 8.0, c)
	elif hover.has("position"):
		var q: Vector3 = hover["position"]
		add_ring(pos, col, q, 3.0, c)
		add_line(pos, col, q + Vector3(-2, 0.5, 0), q + Vector3(2, 0.5, 0), c)
		add_line(pos, col, q + Vector3(0, 0.5, -2), q + Vector3(0, 0.5, 2), c)
