class_name AibData
extends RefCounted
## The city traffic network parsed from <city>_city.aib:
##   nodes  (0x4101, 28 bytes): position + unit tangent
##   rails  (0x4109, 20 bytes): directed lane segment node->node, owned by a road
##   roads  (0x4107): see AibRoad
## Rails are directed lanes; their length (decimetres) equals the straight node
## distance, so they are drawn as straight segments.

const FLAG_CLOSED := 0x02 ## bit 1: "no traffic" (appears together with 0x20 in retail files)

var node_pos := PackedVector3Array()
var node_dir := PackedVector3Array()
var rail_from := PackedInt32Array()
var rail_to := PackedInt32Array()
var rail_road := PackedInt32Array()
var rail_flags := PackedInt32Array()
var rail_length_dm := PackedInt32Array()
var roads: Array[AibRoad] = []
var extents := AABB()

## Flatten to packed arrays (for the city cache scene metadata).
func pack() -> Dictionary:
	var names := PackedStringArray()
	var types := PackedInt32Array()
	var info := PackedFloat32Array()
	var rail_flat := PackedInt32Array()
	var rail_n := PackedInt32Array()
	var nb_flat := PackedInt32Array()
	var nb_n := PackedInt32Array()
	for r in roads:
		names.append(r.name)
		types.append(r.road_type)
		info.append_array(PackedFloat32Array([r.position.x, r.position.y, r.position.z, r.radius]))
		rail_flat.append_array(r.rails)
		rail_n.append(r.rails.size())
		nb_flat.append_array(r.neighbors)
		nb_n.append(r.neighbors.size())
	return {
		"node_pos": node_pos, "node_dir": node_dir, "rail_from": rail_from, "rail_to": rail_to,
		"rail_road": rail_road, "rail_flags": rail_flags, "rail_length_dm": rail_length_dm,
		"road_names": names, "road_types": types, "road_info": info,
		"road_rails": rail_flat, "road_rail_n": rail_n, "road_nb": nb_flat, "road_nb_n": nb_n,
		"extents": extents,
	}

static func unpack(d: Dictionary) -> AibData:
	var a := AibData.new()
	a.node_pos = d["node_pos"]
	a.node_dir = d["node_dir"]
	a.rail_from = d["rail_from"]
	a.rail_to = d["rail_to"]
	a.rail_road = d["rail_road"]
	a.rail_flags = d["rail_flags"]
	a.rail_length_dm = d["rail_length_dm"]
	a.extents = d["extents"]
	var names: PackedStringArray = d["road_names"]
	var types: PackedInt32Array = d["road_types"]
	var info: PackedFloat32Array = d["road_info"]
	var rails: PackedInt32Array = d["road_rails"]
	var rail_n: PackedInt32Array = d["road_rail_n"]
	var nbs: PackedInt32Array = d["road_nb"]
	var nb_n: PackedInt32Array = d["road_nb_n"]
	var ro := 0
	var no := 0
	for i in names.size():
		var r := AibRoad.new()
		r.index = i
		r.name = names[i]
		r.road_type = types[i]
		r.position = Vector3(info[i * 4], info[i * 4 + 1], info[i * 4 + 2])
		r.radius = info[i * 4 + 3]
		r.rails = rails.slice(ro, ro + rail_n[i])
		ro += rail_n[i]
		r.neighbors = nbs.slice(no, no + nb_n[i])
		no += nb_n[i]
		a.roads.append(r)
	return a
