class_name PropModelParser
extends RefCounted
## Decoder of a prop model (rmcModelGeom) into a PropModel. Port of the prop part of MC3_Extract_City's
## mc3_extract_models.py (read_model_geom / parse_packet_batches / extract_region_mesh), checked against it on the
## Tokyo samples: every prop type gives the same positions, UVs and faces as the Python tool.
##
## Model (all pointers `value - base + 0x80`, see PropMeshFile):
##   +8   u16  chunk count          +10 u16 CPV set count (not used)
##   +12  ptr  u16[chunks] shader index of each chunk (an index into the pack's shader group, see PropPackContext)
##   +16  ptr  per chunk 8 bytes [ptr to packet list][u16 count]; packet list entry = [ptr][u16 quadwords][u16 verts]
## A packet is a PS2 VIF command stream holding one or more BATCHES (each ends with MSCAL):
##   UNPACK V1-32 x2     header: the dequantisation scale (a power of two, per batch) and the vertex count
##   UNPACK V3-16        positions, int16 * scale. STMOD 1 / 2 (offset / delta modes, with STROW) apply to it
##   UNPACK V2-16 / V4-16 / V2-8   UVs (/ 4096). Bit 0 of u is NOT a coordinate: it is the strip-restart (ADC) flag,
##                       set on vertices 0 and 1 of every batch (171 of 171 textured batches, runs always of 2)
##   UNPACK V4-8         int8 normal + lighting palette index (w)
##   UNPACK(masked) V3-8 with STMASK 0x40404040: int8 normal, palette index from STROW.w (one for the batch)
## A batch is a triangle strip. The winding alternates from the start of the BATCH, a face that ends on a
## restart-flagged vertex is not drawn.
## The older PropMeshFile decoder took the restart flag from bit 0 of the V3-8 normals instead (random bits: boxes came
## out with 20 triangles instead of 12), ignored STMOD, UVs and the per-chunk shader.
##
## Not decoded: the UVs of `t_prop_gar_interior`-style batches (V4-8 under STMOD 2), baked-light palette colours
## (the index is kept in Chunk.palette; the palette itself is in the city file).

const DEFAULT_SCALE := 1.0 / 8192.0 ## used only when a batch has no scale header

## VIF UNPACK formats (low nibble of the command): components per element, bits per component.
const _COMPS := {0: 1, 1: 1, 2: 1, 4: 2, 5: 2, 6: 2, 8: 3, 9: 3, 10: 3, 12: 4, 13: 4, 14: 4, 15: 4}
const _BITS := {0: 32, 1: 16, 2: 8, 4: 32, 5: 16, 6: 8, 8: 32, 9: 16, 10: 8, 12: 32, 13: 16, 14: 8, 15: 16}

## One decoded batch of a packet (a triangle strip).
class Batch extends RefCounted:
	var positions := PackedVector3Array()
	var uv := PackedInt32Array() ## raw (u, v) pairs, empty when the batch has none; bit 0 of u is the ADC flag
	var normals := PackedVector3Array() ## empty when the batch has none
	var palette := PackedInt32Array() ## empty when the batch has none

## Decodes the model at file offset `model` of the image `d` (a whole pack file). Empty model when the structure is
## not valid.
static func parse_model(d: PackedByteArray, model: int) -> PropModel:
	var out := PropModel.new()
	if d.size() < 0x80 + 4 or model < 0 or model + 24 > d.size():
		return out
	var base := d.decode_u32(0)
	var nch := d.decode_u16(model + 8)
	if nch < 1 or nch >= 256:
		return out
	var table := _off(d, base, d.decode_u32(model + 16), 8 * nch)
	if table < 0:
		return out
	var shaders := _off(d, base, d.decode_u32(model + 12), 2 * nch)
	for i in nch:
		var chunk := PropModel.Chunk.new()
		chunk.shader = d.decode_u16(shaders + 2 * i) if shaders >= 0 else -1
		var list := _off(d, base, d.decode_u32(table + 8 * i), 8)
		var count := d.decode_u16(table + 8 * i + 4)
		if list >= 0 and count > 0 and count <= 4096:
			for k in count:
				var entry := list + 8 * k
				if entry + 8 > d.size():
					break
				var packet := _off(d, base, d.decode_u32(entry), 16)
				var qwords := d.decode_u16(entry + 4)
				if packet < 0 or qwords == 0:
					continue
				for b in parse_packet(d, packet, qwords):
					_append_batch(chunk, b)
		_dedupe(chunk)
		out.chunks.append(chunk)
	out.finish()
	return out

## File offset of a pointer value (-1 when it is outside the file or leaves no room for `need` bytes).
static func _off(d: PackedByteArray, base: int, value: int, need: int) -> int:
	var o := value - base + 0x80
	if value < base or o < 0x80 or o + need > d.size():
		return -1
	return o

## The batches of the VIF packet of `qwords` quadwords at `start`.
static func parse_packet(d: PackedByteArray, start: int, qwords: int) -> Array[Batch]:
	var batches: Array[Batch] = []
	var end := mini(start + qwords * 16, d.size())
	var pos := start
	var scale := 0.0 # 0: no header seen
	var row := PackedInt32Array([0, 0, 0, 0])
	var mask := 0
	var cycle := 1
	var mode := 0
	var cur: Batch = null
	while pos < end - 3:
		var w := d.decode_u32(pos)
		var c := (w >> 24) & 0x7F
		var num := (w >> 16) & 0xFF
		if (c & 0x60) == 0x60:
			var fmt := c & 0x0F
			if not _COMPS.has(fmt):
				break
			var size := _data_size(c, num, mask, cycle)
			var body := pos + 4
			if body + size > end:
				break
			var count := num if num != 0 else 256
			var masked := (c & 0x10) != 0
			var vn := (c >> 2) & 3
			var vl := c & 3
			if vn == 0 and vl == 0 and num == 2 and not masked:
				var f := d.decode_float(body)
				scale = f if f > 0.0 and f < 1.0 else 0.0
				cur = null
			elif masked:
				if vn == 2 and vl == 2 and mask == 0x40404040 and cur != null and count == cur.positions.size() and cur.palette.is_empty():
					for i in count:
						cur.normals.append(_unit(d.decode_s8(body + 3 * i), d.decode_s8(body + 3 * i + 1), d.decode_s8(body + 3 * i + 2)))
					cur.palette.resize(count)
					cur.palette.fill(row[3] & 0xFF)
			elif vn == 3 and vl == 2 and cur != null and count == cur.positions.size() and cur.palette.is_empty():
				for i in count:
					var o := body + 4 * i
					cur.normals.append(_unit(d.decode_s8(o), d.decode_s8(o + 1), d.decode_s8(o + 2)))
					cur.palette.append(d[o + 3])
			elif vn == 2 and vl == 1 and count >= 3:
				var s := scale if scale > 0.0 else DEFAULT_SCALE
				var acc := Vector3i(row[0], row[1], row[2]) if mode == 2 else Vector3i.ZERO
				var pts := PackedVector3Array()
				pts.resize(count)
				for i in count:
					var o := body + 6 * i
					var v := Vector3i(d.decode_s16(o), d.decode_s16(o + 2), d.decode_s16(o + 4))
					if mode == 1:
						v += Vector3i(row[0], row[1], row[2])
					elif mode == 2:
						acc += v
						v = acc
					pts[i] = Vector3(v) * s
				cur = Batch.new()
				cur.positions = pts
				batches.append(cur)
			elif cur != null and cur.uv.is_empty() and count == cur.positions.size():
				if vl == 1 and (vn == 1 or vn == 3): # V2-16 / V4-16: the first pair
					var comps := vn + 1
					for i in count:
						cur.uv.append(d.decode_s16(body + 2 * comps * i))
						cur.uv.append(d.decode_s16(body + 2 * comps * i + 2))
				elif vl == 2 and vn == 1: # V2-8, plain or in STMOD offset / delta mode
					var unsigned := ((w >> 14) & 1) == 1
					var au := row[0] if mode == 2 else 0
					var av := row[1] if mode == 2 else 0
					for i in count:
						var bu := d[body + 2 * i] if unsigned else d.decode_s8(body + 2 * i)
						var bv := d[body + 2 * i + 1] if unsigned else d.decode_s8(body + 2 * i + 1)
						if mode == 1:
							bu += row[0]
							bv += row[1]
						elif mode == 2:
							au += bu
							av += bv
							bu = au
							bv = av
						cur.uv.append(bu)
						cur.uv.append(bv)
			pos += 4 + size
		elif c == 0x20: # STMASK + 1 word
			if pos + 8 <= d.size():
				mask = d.decode_u32(pos + 4)
			pos += 8
		elif c == 0x30 or c == 0x31: # STROW / STCOL + 4 words
			if c == 0x30 and pos + 20 <= d.size():
				for k in 4:
					row[k] = d.decode_s32(pos + 4 + 4 * k)
			pos += 20
		elif c == 0x01: # STCYCL
			cycle = w & 0xFF
			pos += 4
		elif c == 0x05: # STMOD
			mode = w & 3
			pos += 4
		elif c == 0x00 or c == 0x02 or c == 0x03 or c == 0x04 or c == 0x10 or c == 0x11 or c == 0x14 \
				or c == 0x15 or c == 0x17 or c == 0x32 or c == 0x33:
			pos += 4
		else:
			break # not a command we know: the stream is misaligned, stop rather than make rays
	return batches

static func _unit(x: int, y: int, z: int) -> Vector3:
	var v := Vector3(x, y, z)
	return v.normalized() if v.length() > 0.5 else Vector3.ZERO

## Adds a batch to a chunk: its vertices and the triangles of its strip.
static func _append_batch(chunk: PropModel.Chunk, b: Batch) -> void:
	var nv := b.positions.size()
	if nv < 3:
		return
	var voff := chunk.positions.size()
	var has_uv := b.uv.size() == nv * 2
	chunk.positions.append_array(b.positions)
	if b.normals.size() == nv:
		chunk.normals.append_array(b.normals)
	else:
		var z := PackedVector3Array()
		z.resize(nv)
		chunk.normals.append_array(z)
	if b.palette.size() == nv:
		chunk.palette.append_array(b.palette)
	else:
		var m := PackedInt32Array()
		m.resize(nv)
		m.fill(-1)
		chunk.palette.append_array(m)
	var restart := PackedByteArray()
	restart.resize(nv)
	for i in nv:
		if has_uv:
			var u := b.uv[2 * i]
			restart[i] = u & 1
			chunk.uvs.append(Vector2((u & ~1) / 4096.0, b.uv[2 * i + 1] / 4096.0))
		else:
			chunk.uvs.append(Vector2.ZERO)
	if has_uv:
		chunk.has_uv = true
	for j in range(2, nv):
		if restart[j] == 1:
			continue
		if j % 2 == 0:
			chunk.indices.append_array(PackedInt32Array([voff + j - 2, voff + j - 1, voff + j]))
		else:
			chunk.indices.append_array(PackedInt32Array([voff + j - 1, voff + j - 2, voff + j]))

## Drops degenerate triangles and exact duplicates (the packs repeat some faces; two-sided faces are stored twice
## with opposite winding, which the viewer draws double-sided anyway).
static func _dedupe(chunk: PropModel.Chunk) -> void:
	var seen := {}
	var kept := PackedInt32Array()
	for t in range(0, chunk.indices.size(), 3):
		var ka := _vertex_key(chunk.positions[chunk.indices[t]])
		var kb := _vertex_key(chunk.positions[chunk.indices[t + 1]])
		var kc := _vertex_key(chunk.positions[chunk.indices[t + 2]])
		if ka == kb or kb == kc or ka == kc:
			continue
		var keys := [ka, kb, kc]
		keys.sort()
		var key := "%s|%s|%s" % keys
		if seen.has(key):
			continue
		seen[key] = true
		kept.append(chunk.indices[t])
		kept.append(chunk.indices[t + 1])
		kept.append(chunk.indices[t + 2])
	chunk.indices = kept

static func _vertex_key(p: Vector3) -> String:
	return "%d,%d,%d" % [roundi(p.x * 10000.0), roundi(p.y * 10000.0), roundi(p.z * 10000.0)]

## Bytes of data an UNPACK consumes: padded to 4 bytes; a masked unpack only reads the components
## whose two mask bits are 00.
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
