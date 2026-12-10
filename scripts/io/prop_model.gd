class_name PropModel
extends RefCounted
## Decoded geometry of one prop model (see PropModelParser): one chunk per material slot (shader), each with
## positions, optional per-vertex normals / UVs / lighting-palette index and a triangle list.
## Pure data: no engine resources are made until build_mesh().

## One draw call of the model: the faces that share a shader.
class Chunk extends RefCounted:
	var shader := -1 ## index into the pack's shader group (-1: the model has no shader table)
	var positions := PackedVector3Array()
	var normals := PackedVector3Array() ## unit vectors, or Vector3.ZERO where the data had none (see finish())
	var uvs := PackedVector2Array() ## in Godot's convention (row 0 of the texture = v 0)
	var has_uv := false
	var palette := PackedInt32Array() ## baked-lighting palette index per vertex, -1 where the data has none
	var indices := PackedInt32Array() ## triangles, 3 per face

	func triangle_count() -> int:
		return indices.size() / 3

var chunks: Array[Chunk] = []

func is_empty() -> bool:
	return triangle_count() == 0

func triangle_count() -> int:
	var n := 0
	for c in chunks:
		n += c.triangle_count()
	return n

func aabb() -> AABB:
	var box := AABB()
	var first := true
	for c in chunks:
		if c.indices.is_empty():
			continue
		for i in c.indices:
			var p := c.positions[i]
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	return box

## Drops what draws nothing (empty chunks) and gives every vertex a normal: the stored one when the data had it,
## otherwise the average of the faces that use the vertex.
func finish() -> void:
	var kept: Array[Chunk] = []
	for c in chunks:
		if c.indices.is_empty():
			continue
		_fill_normals(c)
		kept.append(c)
	chunks = kept

static func _fill_normals(c: Chunk) -> void:
	var need := false
	for n in c.normals:
		if n == Vector3.ZERO:
			need = true
			break
	if not need:
		return
	var acc := PackedVector3Array()
	acc.resize(c.positions.size())
	for t in range(0, c.indices.size(), 3):
		var a := c.indices[t]
		var b := c.indices[t + 1]
		var d := c.indices[t + 2]
		var fn := (c.positions[b] - c.positions[a]).cross(c.positions[d] - c.positions[a]) # area weighted
		acc[a] += fn
		acc[b] += fn
		acc[d] += fn
	for i in c.normals.size():
		if c.normals[i] == Vector3.ZERO:
			var n := acc[i]
			c.normals[i] = n.normalized() if n.length() > 0.000001 else Vector3.UP

## One surface per chunk, as a plain triangle list (3 vertices per face, so `surface_get_array_len(s) / 3` is the
## number of triangles). `material_of` is called with each Chunk and may return a Material (or null).
func build_mesh(material_of: Callable = Callable()) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for c in chunks:
		if c.indices.is_empty():
			continue
		var count := c.indices.size()
		var pos := PackedVector3Array()
		var nrm := PackedVector3Array()
		var uv := PackedVector2Array()
		pos.resize(count)
		nrm.resize(count)
		if c.has_uv:
			uv.resize(count)
		for k in count:
			var i := c.indices[k]
			pos[k] = c.positions[i]
			nrm[k] = c.normals[i]
			if c.has_uv:
				uv[k] = c.uvs[i]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_NORMAL] = nrm
		if c.has_uv:
			arrays[Mesh.ARRAY_TEX_UV] = uv
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if material_of.is_valid():
			var m: Material = material_of.call(c)
			if m != null:
				mesh.surface_set_material(mesh.get_surface_count() - 1, m)
	return mesh
