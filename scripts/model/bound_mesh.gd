class_name BoundMesh
extends RefCounted
## One tree of a <city>_bnd.pck converted to a renderable mesh.
## kind 9  = octree   -> world collision
## kind 10 = quadtree -> road network

const KIND_COLLISION := 9
const KIND_ROADS := 10

var kind: int = 0
var mesh: ArrayMesh
var aabb := AABB()
var polygon_count: int = 0
var vertex_count: int = 0
var material_ids: PackedInt32Array = PackedInt32Array() ## global ids used (table order)

func label() -> String:
	return "collision (octree)" if kind == KIND_COLLISION else "roads (quadtree)"
