class_name DottedPath
extends Node3D
## Moving dotted lines for the Shortcut blocks (race.shortcuts): a flat ribbon along each shortcut's
## nodes, textured with resources/textures/dotted_line.svg, whose dots flow from the first node to the
## last one (resources/shaders/dotted_line.gdshader, TIME based: nothing runs per frame on the CPU).
## The ribbon is one continuous strip, so the dots run smoothly around the corners.
##
## Usage (RaceRenderer): add_path() for every shortcut while drawing, then build() once.
## All paths share one mesh. This is not the AI path edge effect, see ShortcutConveyor for that.

const WIDTH := 2.8 ## width of the ribbon, world units (dot size + room for the outline; keep WIDTH : shader `period` = 1 : 2 for round dots)
const LIFT := 1.0 ## above the nodes, same as the old polyline
const MAX_MITER := 2.0 ## sharp corners are never widened more than this

var _paths: Array[PackedVector3Array] = []
var _cols := PackedColorArray()

func add_path(points: PackedVector3Array, c: Color) -> void:
	if points.size() < 2:
		return
	_paths.append(points)
	_cols.append(c)

## `mat` is a ShaderMaterial using dotted_line.gdshader.
func build(mat: ShaderMaterial) -> void:
	if _paths.is_empty():
		return
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	for k in _paths.size():
		var pts := _paths[k]
		var first := pos.size()
		var dist := 0.0
		for i in pts.size():
			if i > 0:
				dist += pts[i].distance_to(pts[i - 1])
			var p := pts[i] + Vector3.UP * LIFT
			var off := _offset(pts, i) * (WIDTH * 0.5)
			pos.append(p - off)
			pos.append(p + off)
			uv.append(Vector2(0.0, dist))
			uv.append(Vector2(1.0, dist))
			col.append(_cols[k])
			col.append(_cols[k])
		for i in pts.size() - 1:
			var a := first + i * 2
			idx.append_array(PackedInt32Array([a, a + 1, a + 2, a + 1, a + 3, a + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## Horizontal direction of the segment a -> b (zero if it has no horizontal length).
func _flat(a: Vector3, b: Vector3) -> Vector3:
	var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
	return d.normalized() if d.length_squared() > 0.000001 else Vector3.ZERO

## Unit vector across the ribbon at point i (mitered between the two segments that meet there).
func _offset(pts: PackedVector3Array, i: int) -> Vector3:
	var d0 := _flat(pts[i - 1], pts[i]) if i > 0 else Vector3.ZERO
	var d1 := _flat(pts[i], pts[i + 1]) if i < pts.size() - 1 else Vector3.ZERO
	var d := d0 + d1
	if d.length_squared() < 0.01: # one end, a vertical piece, or a hairpin
		d = d1 if not d1.is_zero_approx() else d0
	if d.is_zero_approx():
		return Vector3.RIGHT
	d = d.normalized()
	var side := Vector3(-d.z, 0.0, d.x)
	var seg := d1 if not d1.is_zero_approx() else d0
	if seg.is_zero_approx():
		return side
	var m := side.dot(Vector3(-seg.z, 0.0, seg.x))
	return side / clampf(m, 1.0 / MAX_MITER, 1.0)
