class_name ShortcutConveyor
extends Node3D
## Particle-like "conveyor belt" along the AI path (route) edges: a row of arrows
## (resources/textures/vector_arrow.svg, pointing up in the file) that flows from the start of the
## edge to its end, in the edge's colour. Replaces the polyline + arrowhead of those edges.
##
## Usage (RaceRenderer): add_edge() for every shortcut edge while drawing, then build() once.
## All edges share ONE MultiMesh; the motion is done in resources/shaders/shortcut_conveyor.gdshader
## (TIME based), so nothing runs per frame on the CPU and the arrows keep flowing across rebuilds.

const ARROW_SIZE := 6.0 ## width and length of one arrow quad, world units (the arrow fills 80% of it, the rest is its outline)
const SPACING := 14.0 ## distance between two arrows of the same edge (the real spacing is evened out per edge)
const LIFT := 1.0 ## above the edge's ends, same as the old polyline

var _from := PackedVector3Array()
var _to := PackedVector3Array()
var _col := PackedColorArray()

func add_edge(a: Vector3, b: Vector3, c: Color) -> void:
	if a.distance_to(b) < 1.0:
		return
	_from.append(a)
	_to.append(b)
	_col.append(c)

## Creates the instances; `mat` is a ShaderMaterial using shortcut_conveyor.gdshader.
func build(mat: ShaderMaterial) -> void:
	if _from.is_empty():
		return
	var counts := PackedInt32Array()
	var total := 0
	for i in _from.size():
		var n := maxi(1, roundi(_from[i].distance_to(_to[i]) / SPACING))
		counts.append(n)
		total += n

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _quad()
	mm.instance_count = total

	var lo := _from[0]
	var hi := _from[0]
	var k := 0
	for i in _from.size():
		var a := _from[i] + Vector3.UP * LIFT
		var b := _to[i] + Vector3.UP * LIFT
		var dir := (b - a).normalized()
		# local -Z = direction of travel, local Y = up (arrow lies flat, tilts with sloped edges)
		var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
		var basis := Basis.looking_at(dir, up)
		var edge_len := a.distance_to(b)
		for j in counts[i]:
			mm.set_instance_transform(k, Transform3D(basis, a))
			mm.set_instance_color(k, _col[i])
			mm.set_instance_custom_data(k, Color(edge_len, float(j) / counts[i], 0.0, 0.0))
			k += 1
		lo = lo.min(a.min(b))
		hi = hi.max(a.max(b))
	# The shader moves vertices away from where the instances sit: give the MultiMesh real bounds.
	mm.custom_aabb = AABB(lo, hi - lo).grow(ARROW_SIZE)

	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## A flat square in XZ, centred on the origin. The texture's top (v = 0) is at -Z: the arrow's tip.
func _quad() -> ArrayMesh:
	var h := ARROW_SIZE * 0.5
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
