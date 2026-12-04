class_name PropSplineData
extends RefCounted
## Props placed along a spline. The spline is what is stored and edited (control points, prop type,
## spacing, curved / linear); the props are DERIVED from it every time they are needed (drawing,
## export), so they never turn into ordinary props and the spline can be tweaked at any time.
##
## Props sit at equal distances measured ALONG the path, the first one on the first control point,
## and face along the path (a prop's +Z axis points the way the spline runs).
## Linear: straight segments between the control points. Curved: a Catmull-Rom curve through them.

const MIN_SPACING := 0.5
const MAX_PROPS := 2000 ## safety cap: a tiny spacing on a long spline would otherwise make endless props

var uid: String = IdUtil.make("ps")
var type_name: String = "" ## the prop placed along the spline (e.g. s_prop_race_flare_01x)
var spacing: float = 8.0 ## metres between two props, along the path
var curved: bool = true
var cpv_index: int = -1 ## given to every generated prop (see PropData)
var start_frame: float = 0.0
var points: Array[PropSplinePoint] = []

## The path as a dense polyline (curved: sampled from the curve) plus, for every polyline segment,
## the index of the control point that segment starts from: {"pts": PackedVector3Array, "seg": PackedInt32Array}.
func path_segments() -> Dictionary:
	var pts := PackedVector3Array()
	var owner := PackedInt32Array() # per polyline point: the control segment it lies on
	var n := points.size()
	if n >= 2 and curved:
		for i in range(n - 1):
			var p0 := points[maxi(i - 1, 0)].position
			var p1 := points[i].position
			var p2 := points[i + 1].position
			var p3 := points[mini(i + 2, n - 1)].position
			var steps := clampi(ceili(p1.distance_to(p2) / 1.5), 4, 64)
			for k in steps:
				pts.append(_catmull_rom(p0, p1, p2, p3, float(k) / steps))
				owner.append(i)
		pts.append(points[n - 1].position)
		owner.append(n - 2)
	else:
		for i in n:
			pts.append(points[i].position)
			owner.append(mini(i, maxi(n - 2, 0)))
	# polyline segment j runs from point j to point j + 1 and belongs to owner[j]
	var seg := owner.slice(0, maxi(pts.size() - 1, 0))
	return {"pts": pts, "seg": seg}

func path() -> PackedVector3Array:
	return path_segments()["pts"]

## Length of the path in metres.
func length() -> float:
	var pts := path()
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	return total

## Where the props go: origin = position, basis = Basis(UP, heading along the path).
func placements() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var pts := path()
	if pts.size() < 2 or spacing < MIN_SPACING:
		return out
	var next := 0.0 # distance along the path of the next prop
	var travelled := 0.0 # distance along the path where the current segment starts
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg_len := a.distance_to(b)
		if seg_len < 0.0001:
			continue
		var dir := (b - a) / seg_len
		var yaw := atan2(dir.x, dir.z)
		while next <= travelled + seg_len + 0.0001:
			var along := clampf(next - travelled, 0.0, seg_len)
			out.append(Transform3D(Basis(Vector3.UP, yaw), a + dir * along))
			next += spacing
			if out.size() >= MAX_PROPS:
				return out
		travelled += seg_len
	return out

## The props this spline stands for, as plain PropData (for export; they are not stored anywhere).
func generated_props() -> Array[PropData]:
	var out: Array[PropData] = []
	for t in placements():
		var p := PropData.new()
		p.type_name = type_name
		p.position = t.origin
		p.yaw = atan2(t.basis.z.x, t.basis.z.z)
		p.cpv_index = cpv_index
		p.start_frame = start_frame
		out.append(p)
	return out

static func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)
