class_name BoundFile
extends RefCounted
## Reader for MC3 PS2 `<city>_bnd.pck` (container type 9). A GDScript port of the
## documented layout in mc3_bound.py (mc3-znx-tools). Read-only.
##
## The file is a RAM image: pointers are virtual addresses, offset = ptr - base.
## It holds two spatial trees of the same class: type 9 octree (world collision)
## and type 10 quadtree (road network). Each tree node carries vertices
## (float3) and 32-byte polygons (triangles or quads).

static var last_error: String = ""

const MATERIAL_NAMES := {
	0: "default", 1: "alley", 2: "cobblestone", 3: "death", 4: "dirt", 8: "grass",
	11: "interior", 13: "metal", 16: "railroad", 17: "road", 20: "sewer",
	21: "sidewalk", 25: "wall", 26: "water",
}

const MATERIAL_COLORS := {
	0:  Color("#727072"), # default     - overlay0
	1:  Color("#5b595c"), # alley       - surface2
	2:  Color("#939293"), # cobblestone - overlay2
	3:  Color("#ff6188"), # death       - red
	4:  Color("#fc9867"), # dirt        - orange
	8:  Color("#a9dc76"), # grass       - green
	11: Color("#ab9df2"), # interior    - magenta
	13: Color("#78dce8"), # metal       - blue
	16: Color("#ffd866"), # railroad    - yellow
	17: Color("#4e4c4f"), # road        - surface1
	20: Color("#91dcaf"), # sewer       - cyan
	21: Color("#c1c0c0"), # sidewalk    - subtext
	25: Color("#fcfcfa"), # wall        - text
	26: Color("#78dce8"), # water       - blue
}

static func material_color(id: int) -> Color:
	if MATERIAL_COLORS.has(id):
		return MATERIAL_COLORS[id]
	# Unknown ids: stable pseudo-random tint so different ids stay distinguishable.
	return Color.from_hsv(fmod(id * 0.137, 1.0), 0.5, 0.8)

## Returns { kind:int -> BoundMesh }, or {} on failure (see last_error).
static func load_file(path: String) -> Dictionary:
	last_error = ""
	var d := FileAccess.get_file_as_bytes(path)
	if d.size() < 0x90:
		last_error = "Could not read %s" % path
		return {}
	var base := int(d.decode_u32(0))
	var kind := int(d.decode_u32(4))
	var version := int(d.decode_u32(8))
	var size := int(d.decode_u32(12))
	if kind != 9 or version != 1:
		last_error = "%s is not a bound container (type %d, version %d)" % [path.get_file(), kind, version]
		return {}
	if size != d.size() - 128:
		last_error = "%s: body size %d does not match the file" % [path.get_file(), size]
		return {}
	base -= 0x80
	var s := int(d.decode_u32(0x8C)) - base
	if s < 0 or s + 8 > d.size():
		last_error = "%s: bad tree table pointer" % path.get_file()
		return {}
	var out := {}
	for slot in [0, 4]:
		var p := int(d.decode_u32(s + slot))
		if not _valid(d, base, p):
			continue
		var n1 := int(d.decode_u32(p - base + 4)) - base
		if n1 < 0 or n1 + 0x10 > d.size():
			continue
		var node := int(d.decode_u32(n1 + 0x0C)) - base
		if node < 0 or node + 0x98 > d.size():
			continue
		var bm := _build(d, base, node)
		if bm != null:
			out[bm.kind] = bm
	if out.is_empty():
		last_error = "%s: no trees found" % path.get_file()
	return out

static func _valid(d: PackedByteArray, base: int, virtual: int) -> bool:
	return virtual != 0 and virtual - base >= 0x80 and virtual - base < d.size() - 4

static func _build(d: PackedByteArray, base: int, node: int) -> BoundMesh:
	var bm := BoundMesh.new()
	bm.kind = d[node + 4]
	var nv := int(d.decode_u32(node + 0x4C))
	var npoly := int(d.decode_u32(node + 0x50))
	var vat := int(d.decode_u32(node + 0x68)) - base
	var pat := int(d.decode_u32(node + 0x6C)) - base
	if vat < 0 or pat < 0 or vat + nv * 12 > d.size() or pat + npoly * 32 > d.size():
		return null

	# Local material table -> global material ids.
	var mat_at := int(d.decode_u32(node + 0x70)) - base
	var mats := PackedInt32Array()
	if mat_at >= 0 and mat_at + 4 <= d.size():
		if bm.kind == BoundMesh.KIND_COLLISION:
			# Octree table is terminated by 0xCDCDCDCD padding.
			while mats.size() < 64 and mat_at + 4 * mats.size() + 4 <= d.size():
				var v := d.decode_u32(mat_at + 4 * mats.size())
				if v == 0xCDCDCDCD:
					break
				mats.append(int(v))
		else:
			# Quadtree: length inferred from the largest index the polygons use.
			var mx := 0
			for k in npoly:
				mx = maxi(mx, d[pat + 32 * k + 0x0C])
			for i in mini(mx + 1, 64):
				if mat_at + 4 * i + 4 <= d.size():
					mats.append(int(d.decode_u32(mat_at + 4 * i)))
	bm.material_ids = mats

	var verts := PackedVector3Array()
	verts.resize(nv)
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for i in nv:
		var v := Vector3(d.decode_float(vat + 12 * i), d.decode_float(vat + 12 * i + 4), d.decode_float(vat + 12 * i + 8))
		verts[i] = v
		lo = lo.min(v)
		hi = hi.max(v)

	# Flat-shaded mesh: vertices are duplicated per polygon so each polygon can
	# carry its own normal and material colour.
	var pos := PackedVector3Array()
	var nor := PackedVector3Array()
	var col := PackedColorArray()
	for k in npoly:
		var o := pat + 32 * k
		var n := Vector3(d.decode_float(o), d.decode_float(o + 4), d.decode_float(o + 8))
		var local := d[o + 0x0C]
		var gid: int = mats[local] if local < mats.size() else 0
		var c := material_color(gid)
		var i0 := d.decode_u16(o + 16)
		var i1 := d.decode_u16(o + 18)
		var i2 := d.decode_u16(o + 20)
		var i3 := d.decode_u16(o + 22)
		var n3 := d.decode_u16(o + 30)
		if i0 >= nv or i1 >= nv or i2 >= nv:
			continue
		var tris: Array = [[i0, i2, i1]] # reversed: game winding is CCW, Godot front faces are CW
		if not (i3 == 0 and n3 == 0xFFFF) and i3 < nv:
			tris.append([i0, i3, i2])
		for t in tris:
			for idx in t:
				pos.append(verts[idx])
				nor.append(n)
				col.append(c)
	bm.polygon_count = npoly
	bm.vertex_count = nv
	if pos.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nor
	arrays[Mesh.ARRAY_COLOR] = col
	bm.mesh = ArrayMesh.new()
	bm.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	bm.aabb = AABB(lo, hi - lo)
	return bm
