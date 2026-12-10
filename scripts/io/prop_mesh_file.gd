class_name PropMeshFile
extends RefCounted
## Geometry of a race prop pack (`*_s_prop_race_*.pck`) as a Godot mesh.
##
## load_mesh*() now decode with PropModelParser (textured, one surface per shader, UVs and normals; see there and
## docs/PROP_FORMAT.md). The decoder below (`_load_legacy_at`, positions only, flat shaded) is kept for two reasons:
## it is the fallback when a model does not follow the layout PropModelParser expects, and `_read_block` is still
## used by VaPack for vehicle pieces. What follows describes that older reader and the container layout.
##
## Layout (checked on the four sample packs: rstar, flare, dirtramp, bulldoze; every region's vertex
## count matches the one its block list declares, and the bounds are sane: bulldozer 5 x 3 x 2.6 m):
##   file: u32 base address at 0, objects from 0x80; pointers are `value - base + 0x80`.
##   prop type object at 0x90; its pointer at +180 is the model; model +8 = group count and
##   model +16 = array of groups (u32 ptr + u16 count) -> block list (u32 ptr + u16 qwords + u16 vertices)
##   -> a PS2 VIF command stream holding several batches (each ends with MSCAL).
##   Per batch: an S-32 header (the scale float, 2^-13 or 2^-12), a V3-16 stream (positions),
##   optionally a V3-8 stream whose x byte bit 0 is the ADC flag (skip the triangle ending there).
##   The batch is one triangle strip: triangle i = (i-2, i-1, i) for even i, (i-1, i-2, i) for odd i.
## Not decoded: UVs, vertex colours, textures, LODs, particle rules. Based on mc3_mesh_convert.py /
## mc3_view.py (mc3-znx-tools); only meshes that follow this layout load, anything else returns null.

## Bump when load_mesh() would return a different mesh for the same pack: it invalidates PropCache entries.
const DECODER_VERSION := 2 ## 2: PropModelParser (UVs, normals, textures, correct strip restarts)
const TYPE_OBJECT := 0x90
const MODEL_POINTER := 180
const SHADER_GROUP_POINTER := 184 ## in the type object: the pack's shader group
const DEFAULT_SCALE := 1.0 / 8192.0

## VIF UNPACK formats (low nibble of the command): components per element, bits per component.
const _COMPS := {0: 1, 1: 1, 2: 1, 4: 2, 5: 2, 6: 2, 8: 3, 9: 3, 10: 3, 12: 4, 13: 4, 14: 4, 15: 4}
const _BITS := {0: 32, 1: 16, 2: 8, 4: 32, 5: 16, 6: 8, 8: 32, 9: 16, 10: 8, 12: 32, 13: 16, 14: 8, 15: 16}

## Mesh of the whole prop (one surface per shader, textured when the pack's textures can be decoded), or null when the
## pack does not hold geometry in the known layout.
static func load_mesh(path: String) -> ArrayMesh:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var d := f.get_buffer(f.get_length())
	f.close()
	return load_mesh_bytes(d, _type_name_of(path))

## Same, from the bytes of a single-prop pack (type object at 0x90, its shader group pointer at +184).
static func load_mesh_bytes(d: PackedByteArray, type_name: String = "") -> ArrayMesh:
	if d.size() < TYPE_OBJECT + MODEL_POINTER + 4:
		return null
	var base := d.decode_u32(0)
	var model := _off(d, base, d.decode_u32(TYPE_OBJECT + MODEL_POINTER), 24)
	if model < 0:
		return null
	var ctx := PropPackContext.create(d, d.decode_u32(TYPE_OBJECT + SHADER_GROUP_POINTER))
	return load_mesh_at(d, model, ctx, type_name)

## Same, for the model at file offset `model` of the image `d` (a city props pack holds many models, see PropPackSplitter).
## `ctx` supplies the materials (shader group + embedded textures); without one the surfaces have none.
static func load_mesh_at(d: PackedByteArray, model: int, ctx: PropPackContext = null, type_name: String = "") -> ArrayMesh:
	var decoded := PropModelParser.parse_model(d, model)
	if not decoded.is_empty():
		var materials := Callable()
		if ctx != null:
			materials = func(c: PropModel.Chunk) -> Material: return ctx.material_for(c.shader, type_name)
		return decoded.build_mesh(materials)
	return _load_legacy_at(d, model)

## The pack's type name for a file named `<city>_<time>_<weather>_<type>.pck` ("" when it cannot be told).
static func _type_name_of(path: String) -> String:
	var base := path.get_file().get_basename()
	var i := base.find("_prop_")
	return base.substr(i - 1) if i > 0 else ""

## The older, positions-only decoder: flat-shaded mesh of the whole prop from the VIF blocks (see the header).
static func _load_legacy_at(d: PackedByteArray, model: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	for blk in model_blocks(d, d.decode_u32(0), model):
		_read_block(d, blk.x, blk.y, verts, normals)
	if verts.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## The VIF blocks of the model at offset `model`: Vector2i(block offset, size in bytes), in file order.
## Empty when the group table is not valid. model +8 = group count, +16 = group table (u32 ptr + u16 count),
## each group -> block list (u32 ptr + u16 qwords + u16 vertices).
static func model_blocks(d: PackedByteArray, base: int, model: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if model < 0 or model + 24 > d.size():
		return out
	var groups := d.decode_u32(model + 8)
	var table := _off(d, base, d.decode_u32(model + 16), 8)
	if table < 0 or groups < 1 or groups > 256:
		return out
	for gi in groups:
		if table + 8 * gi + 8 > d.size():
			break
		var list := _off(d, base, d.decode_u32(table + 8 * gi), 8)
		var count := d.decode_u16(table + 8 * gi + 4)
		if list < 0 or count < 1 or count > 4096:
			continue
		for k in count:
			var entry := list + 8 * k
			if entry + 8 > d.size():
				break
			var block := _off(d, base, d.decode_u32(entry), 16)
			var qwords := d.decode_u16(entry + 4)
			if block < 0 or qwords == 0:
				continue
			out.append(Vector2i(block, mini(qwords * 16, d.size() - block)))
	return out

## File offset of a pointer value (-1 when it is outside the file or leaves no room for `need` bytes).
static func _off(d: PackedByteArray, base: int, value: int, need: int) -> int:
	var o := value - base + 0x80
	if value < base or o < 0 or o + need > d.size():
		return -1
	return o

## Walk one block's VIF stream and append the triangles of every batch (one strip each).
static func _read_block(d: PackedByteArray, start: int, size: int, verts: PackedVector3Array, normals: PackedVector3Array) -> void:
	var end := start + size
	var q := start
	var mask := 0
	var cycle := 1
	var scale := 0.0
	var batch: Array[Dictionary] = []
	while q < end - 3:
		var cmd := d[q + 3]
		var num := d[q + 2]
		var imm := d[q] | (d[q + 1] << 8)
		if cmd == 0x20: # STMASK + 4 bytes
			mask = d.decode_u32(q + 4)
			q += 8
		elif cmd == 0x30 or cmd == 0x31: # STROW / STCOL + 16 bytes
			q += 20
		elif cmd == 0x01: # STCYCL
			cycle = imm & 0xFF
			q += 4
		elif cmd == 0x14 or cmd == 0x15 or cmd == 0x17: # MSCAL / MSCALF / MSCNT end a batch
			_emit_batch(d, batch, scale, verts, normals)
			batch = []
			q += 4
		elif (cmd & 0x60) == 0x60 and _COMPS.has(cmd & 0x0F):
			var data_size := _data_size(cmd, num, mask, cycle)
			if q + 4 + data_size > end:
				break
			var n := num if num != 0 else 256
			if (cmd & 0x0F) == 0 and num == 2 and scale == 0.0:
				scale = d.decode_float(q + 4) # S-32 header: the fixed-point scale
			batch.append({"cmd": cmd & 0x6F, "off": q + 4, "n": n})
			q += 4 + data_size
		else:
			q += 4
	_emit_batch(d, batch, scale, verts, normals)

static func _emit_batch(d: PackedByteArray, batch: Array[Dictionary], scale: float, verts: PackedVector3Array, normals: PackedVector3Array) -> void:
	var pos_off := -1
	var count := 0
	var adc_off := -1
	var adc_n := 0
	for s in batch:
		if s["cmd"] == 0x69 and pos_off < 0: # V3-16: positions
			pos_off = s["off"]
			count = s["n"]
		elif s["cmd"] == 0x6A and adc_off < 0: # V3-8: normals, bit 0 of x = ADC
			adc_off = s["off"]
			adc_n = s["n"]
	if pos_off < 0 or count < 3:
		return
	if scale <= 0.0 or scale > 0.01:
		scale = DEFAULT_SCALE
	var pts := PackedVector3Array()
	var skip := PackedByteArray()
	for i in count:
		var o := pos_off + 6 * i
		pts.append(Vector3(d.decode_s16(o), d.decode_s16(o + 2), d.decode_s16(o + 4)) * scale)
		skip.append(1 if adc_off >= 0 and adc_n == count and (d[adc_off + 3 * i] & 1) == 1 else 0)
	for i in range(2, count):
		if skip[i] == 1:
			continue
		var a := pts[i - 2]
		var b := pts[i - 1]
		var c := pts[i]
		if i % 2 == 1:
			a = pts[i - 1]
			b = pts[i - 2]
		if a.is_equal_approx(b) or b.is_equal_approx(c) or a.is_equal_approx(c):
			continue
		var n := (b - a).cross(c - a)
		n = n.normalized() if n.length() > 0.000001 else Vector3.UP
		verts.append(a)
		verts.append(b)
		verts.append(c)
		normals.append(n)
		normals.append(n)
		normals.append(n)

## Bytes of data an UNPACK consumes: padded to 4 bytes; a masked unpack only reads the components
## whose two mask bits are 00 (see mc3_view.py `_vif_data_size`).
static func _data_size(cmd: int, num: int, mask: int, cycle: int) -> int:
	var fmt := cmd & 0x0F
	var comps: int = _COMPS[fmt]
	var bits: int = _BITS[fmt]
	var n := num if num != 0 else 256
	var total_bits := 0
	if (cmd & 0x10) == 0 or fmt == 15:
		total_bits = n * (16 if fmt == 15 else comps * bits)
	else:
		var rows := cycle if cycle != 0 else 1
		var per: Array[int] = []
		for c in mini(rows, 4):
			var written := 0
			for k in comps:
				if ((mask >> (8 * c + 2 * k)) & 3) == 0:
					written += 1
			per.append(written)
		for k in n:
			total_bits += per[k % per.size()] * bits
	return (((total_bits + 7) >> 3) + 3) >> 2 << 2
