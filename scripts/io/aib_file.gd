class_name AibFile
extends RefCounted
## Reader for <city>_city.aib (ASSETS/city/<city>/). A "TSV1" container of
## records: u16 tag, u32 length, body. Layouts verified against the four retail
## cities (every road record parses to its exact length; rail road ids, node ids
## and neighbour lists are all in range and consistent):
##
##   0x4100  u16 nodes, rails, roads, lights, controls
##   0x410C  6 floats: bounding box min xyz, max xyz
##   0x4101  nodes, 28 B: f32 x,y,z; f32 dx,dy,dz (unit tangent); 4 B unknown
##   0x4109  rails, 20 B: u16 from, u16 to, u32 unknown, u16 length (dm), 4 B unknown,
##           u16 road index, u16 flags
##   0x4107  roads (variable): u16 n; n B name; u8 0; u8 type; f32 x, z, radius;
##           u16 k; k x u16 rail indices; u16 m; m x u16 neighbour road indices
## Other tags (lights 0x410D, controls 0x4105, router 0x4106/0x42xx) are skipped.

static var last_error: String = ""

static func load_file(path: String) -> AibData:
	last_error = ""
	var d := FileAccess.get_file_as_bytes(path)
	if d.size() < 10 or d.slice(0, 4).get_string_from_ascii() != "TSV1":
		last_error = "%s is not a TSV1 .aib file" % path.get_file()
		return null
	var aib := AibData.new()
	var nodes := PackedByteArray()
	var rails := PackedByteArray()
	var road_bodies: Array[PackedByteArray] = []
	var p := 4
	while p + 6 <= d.size():
		var tag := d.decode_u16(p)
		var ln := int(d.decode_u32(p + 2))
		var body := p + 6
		if body + ln > d.size():
			break
		match tag:
			0x4101: nodes = d.slice(body, body + ln)
			0x4109: rails = d.slice(body, body + ln)
			0x4107: road_bodies.append(d.slice(body, body + ln))
			0x410C:
				if ln >= 24:
					var lo := Vector3(d.decode_float(body), d.decode_float(body + 4), d.decode_float(body + 8))
					var hi := Vector3(d.decode_float(body + 12), d.decode_float(body + 16), d.decode_float(body + 20))
					aib.extents = AABB(lo, hi - lo)
		p = body + ln
	if nodes.is_empty() or rails.is_empty() or road_bodies.is_empty():
		last_error = "%s: missing nodes, rails or roads" % path.get_file()
		return null

	var nn := nodes.size() / 28
	aib.node_pos.resize(nn)
	aib.node_dir.resize(nn)
	for i in nn:
		var o := i * 28
		aib.node_pos[i] = Vector3(nodes.decode_float(o), nodes.decode_float(o + 4), nodes.decode_float(o + 8))
		aib.node_dir[i] = Vector3(nodes.decode_float(o + 12), nodes.decode_float(o + 16), nodes.decode_float(o + 20))

	var nr := rails.size() / 20
	aib.rail_from.resize(nr)
	aib.rail_to.resize(nr)
	aib.rail_road.resize(nr)
	aib.rail_flags.resize(nr)
	aib.rail_length_dm.resize(nr)
	for i in nr:
		var o := i * 20
		aib.rail_from[i] = rails.decode_u16(o)
		aib.rail_to[i] = rails.decode_u16(o + 2)
		aib.rail_length_dm[i] = rails.decode_u16(o + 8)
		aib.rail_road[i] = rails.decode_u16(o + 16)
		aib.rail_flags[i] = rails.decode_u16(o + 18)

	for i in road_bodies.size():
		var r := _parse_road(road_bodies[i], i, aib)
		if r == null:
			last_error = "%s: road %d has an unexpected layout" % [path.get_file(), i]
			return null
		aib.roads.append(r)
	return aib

static func _parse_road(b: PackedByteArray, index: int, aib: AibData) -> AibRoad:
	if b.size() < 4:
		return null
	var n := b.decode_u16(0)
	var o := 2 + n
	if o + 2 + 12 + 2 > b.size():
		return null
	var r := AibRoad.new()
	r.index = index
	r.name = b.slice(2, 2 + n).get_string_from_ascii()
	r.road_type = b[o + 1]
	o += 2
	var x := b.decode_float(o)
	var z := b.decode_float(o + 4)
	r.radius = b.decode_float(o + 8)
	o += 12
	var k := b.decode_u16(o)
	o += 2
	if o + 2 * k + 2 > b.size():
		return null
	for i in k:
		r.rails.append(b.decode_u16(o + 2 * i))
	o += 2 * k
	var m := b.decode_u16(o)
	o += 2
	if o + 2 * m > b.size():
		return null
	for i in m:
		r.neighbors.append(b.decode_u16(o + 2 * i))
	# y is not stored on the road: average the heights of its rails' start nodes.
	var ys := 0.0
	var cnt := 0
	for rail in r.rails:
		if rail < aib.rail_from.size() and aib.rail_from[rail] < aib.node_pos.size():
			ys += aib.node_pos[aib.rail_from[rail]].y
			cnt += 1
	r.position = Vector3(x, ys / cnt if cnt > 0 else 0.0, z)
	return r
