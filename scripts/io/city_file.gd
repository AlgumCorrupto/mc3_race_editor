class_name CityFile
extends RefCounted
## Reader for the MC3 PS2 city map `<city>.pck` (container type 67 / 4): the textured, vertex-coloured world.
## A GDScript port of extract_city_models() from mc3_extract_models.py (MC3_Extract_City), with the texture decoding of
## mc3_extract_textures.py in PpfTextures. Read-only. Instead of writing .obj / .mtl files the result is baked into a CityMap.
##
## The file is a RAM image: pointers are virtual addresses, offset = pointer - base. The engine chain that is followed:
##   mcCity (+0x80) -> hoods (+20 / +24) -> placements: instances (96-byte records: matrix, sector byte at +10, lighting
##   set at +0x1c) and blocks (28-byte records, world position = the type's centre) -> type (+0x0C of the record):
##   name pointer (+8), centre (+44), five model slots (+60..+76: main, ground, reflect, hdr, alpha)
##   -> rmcModelGeom: chunks = a shader index + VIF packets, per vertex a palette index (the baked lighting).
##   sector g -> mcCity+12 [g] -> shader array -> shader (type byte at +4) -> texture object (.ppf pixels).
##
## What follows the Python extractor (see its docstrings for the evidence behind each rule):
##  * every packet is parsed as batches: [multiplier, count] header, V3-16 positions, V2-16 / V4-16 / V2-8 UVs, the ADC
##    bit of u is the strip restart flag, V4-8 / masked V3-8 carry a palette index in w
##  * the reflection slot (2) is NOT drawn (mirrored simplified copy used for wet-road reflections)
##  * the baked lighting is per placement: a type with several lighting sets uses the one in the instance record
##  * windows (shader 16): wall texture with the glass cut out + the interior texture on the second UV pair, 5 cm behind
##  * roads (shader 17): base texture * (1 - detail texture alpha at 4x tiling); hdr slot: glow, alpha-blended;
##    alpha slot: cut-out; "basecolor" tints of shader type 2; chunks that lie on top of others are lifted 5 cm per level
##  * duplicate faces (same material, same vertices, any order) are dropped
## The sky dome (two layers: sky and clouds) is built as CityMap.sky_mesh in unit coordinates, drawn by city_sky.gdshader
## (always around the camera, at the far plane). Meshes no placement reaches are not drawn.
##
## Coordinates need no conversion: the map is in the same Y-up game space as the bound meshes and the race data.
## Texture rows stay in FILE order (row 0 is where v = 0 points, which is also row 0 of a Godot Image), UVs are unchanged.
##
## Use CityFile.load_file(path): returns a CityMap or null (see last_error). Safe to call from a worker thread.

static var last_error: String = ""
## Set to true (e.g. when the application quits) to make a running load stop early; it then returns null.
static var cancel: bool = false

## Baked lighting gain. 1.0 = the palette colour as stored ("texture unchanged"); the Blender importer of the extractor
## uses 2.0 to approximate the glow pass of the game, which makes the picture as bright as in game. The mesh stores the
## colour halved (VCOL_STORE), the shader (vcol_scale) doubles it again so values up to 2.0 survive 8-bit colour.
const VCOL_GAIN := 2.0
const VCOL_STORE := 0.5

# shader `kind` (uniform) of a material
const KIND_PLAIN := 0 ## texture * vertex colour
const KIND_ROAD := 1 ## texture * (1 - detail alpha) * vertex colour
const KIND_WINDOW := 2 ## window interior: texture * tint, lit by itself (no baked lighting)
const KIND_NONE := 3 ## no texture: tint * vertex colour
# shader `alpha_mode` (uniform). Opaque shader: 0 opaque, 1 cut by alpha, 2 cut by inverted alpha. Blend shader: 0 alpha, 1 luminance.
const ALPHA_OPAQUE := 0
const ALPHA_CUT := 1
const ALPHA_CUT_INV := 2
const ALPHA_BLEND := 0
const ALPHA_BLEND_LUM := 1

const _SLOT_MAIN := 0
const _SLOT_GROUND := 1
const _SLOT_REFLECT := 2
const _SLOT_HDR := 3
const _SLOT_ALPHA := 4
const _FNV_BASIS := -3750763034362895579 ## FNV-1a 64-bit (wraps)
const _FNV_PRIME := 1099511628211
const _LIFT_PER_LEVEL := 0.05 ## metres a chunk lying on top of another is raised (and a window interior sunk)

static var _shader_opaque: Shader
static var _shader_blend: Shader

var _d := PackedByteArray()
var _n := 0
var _base := 0
var _error := ""

var _n_groups := 0
var _garr := 0 ## file offset of the shader group array (mcCity+12)
var _palette := PackedColorArray() ## 256 stored colours (palette * gain * store), empty = no palette
var _ppf: PpfTextures ## texture descriptors + pixels, null = none
var _ppf_path := ""
var _stats := {} ## diagnostics (reason -> count)

var _types := {} ## type file offset -> type Dictionary (or null when it has no usable geometry)
var _variants := {} ## type * 256 + sector -> Array of parts
var _set_cache := {} ## model * 4096 + lighting set -> Array of PackedByteArray (per chunk)
var _lift_cache := {}

# textures: canonical id (1-based; identical pictures share one)
var _textures: Array = [] ## {img, has_alpha, soft}
var _tex_by_hash := {}
var _obj_tex := {} ## texture object offset -> canonical id (0 = none)
var _tex_info := {} ## id -> {transparent (fraction alpha < 128), dark (fraction luminance < 25)}
var _matdefs: Array = [] ## material definitions
var _matdef_ids := {} ## key -> 1-based id
var _chunk_mat_cache := {}
var _placements: Array = [] ## [name, Transform3D] of every placement (for tests / tools)

# ============================================================================ public

static func load_file(path: String) -> CityMap:
	last_error = ""
	var d := FileAccess.get_file_as_bytes(path)
	if d.size() < 0x100:
		last_error = "Could not read %s" % path
		return null
	var cf := CityFile.new()
	cf._ppf_path = PpfTextures.find_pair(path)
	var map := cf._load(d)
	if map == null and cf._ppf_path != "" and not cancel:
		# The .ppf (possibly borrowed from another variant) made the load fail: draw without the real textures.
		push_warning("CityFile: %s failed with %s (%s), retrying without textures" % [path.get_file(), cf._ppf_path.get_file(), cf._error])
		cf = CityFile.new()
		map = cf._load(d)
	if map == null:
		last_error = "%s: %s" % [path.get_file(), cf._error if cf._error != "" else "no map geometry found"]
		return null
	map.source_path = path
	return map

# ============================================================================ helpers

func _stat(key: String, n: int = 1) -> void:
	_stats[key] = int(_stats.get(key, 0)) + n

func _stats_text() -> String:
	var parts: PackedStringArray = []
	var keys := _stats.keys()
	keys.sort()
	for k in keys:
		parts.append("%s=%d" % [k, int(_stats[k])])
	return ", ".join(parts)

func _u32(o: int) -> int:
	if o < 0 or o > _n - 4:
		return 0
	return _d.decode_u32(o)

func _u16(o: int) -> int:
	if o < 0 or o > _n - 2:
		return 0
	return _d.decode_u16(o)

func _f32(o: int) -> float:
	if o < 0 or o > _n - 4:
		return 0.0
	return _d.decode_float(o)

func _byte(o: int) -> int:
	if o < 0 or o >= _n:
		return 0
	return _d[o]

## A pointer is an address inside the loaded file (mc3_extract_models.ok).
func _ok(p: int) -> bool:
	return p != 0 and p - _base >= 0x80 and p - _base < _n

func _fo(p: int) -> int:
	return p - _base

# ============================================================================ load

func _load(d: PackedByteArray) -> CityMap:
	_d = d
	_n = d.size()
	var kind := _u32(4)
	if (kind != 67 and kind != 4) or _u32(8) != 1:
		_error = "not a city container (type %d, version %d): pick resources/city/<city>.pck" % [kind, _u32(8)]
		return null
	_base = _u32(0) - 0x80
	var city := 0x80
	var hood_count := _u32(city + 20)
	var hood_va := _u32(city + 24)
	if city + 28 > _n or not _ok(hood_va) or hood_count <= 0 or hood_count >= 100:
		_error = "no districts (mcHood) found"
		return null
	var hood_arr := _fo(hood_va)
	_n_groups = _u32(city + 8)
	_garr = _fo(_u32(city + 12))
	_read_palette(city)
	_open_ppf()

	# ---- placements -> baked geometry, grouped by material
	var surfaces := {} ## matdef id (0 = untextured) -> Surf
	var types_used := {}
	var instances := 0
	var textured := 0
	var tri_total := 0
	var counter := 0
	for pass_i in 2:
		var is_inst := pass_i == 0
		var cnt_off := 12 if is_inst else 4
		var arr_off := 16 if is_inst else 8
		var stride := 96 if is_inst else 28
		for hi in hood_count:
			var h := hood_arr + 20 * hi
			var nr := _u32(h + cnt_off)
			var av := _u32(h + arr_off)
			if not _ok(av) or nr <= 0 or nr >= 20000:
				continue
			for i in nr:
				counter += 1
				if (counter & 255) == 0 and cancel:
					_error = "cancelled"
					_release_ppf()
					return null
				var e := _fo(av) + stride * i
				if e + stride > _n:
					continue
				var tp := _u32(e + 0x0C)
				if not _ok(tp):
					continue
				var t := _fo(tp)
				var td: Variant = _type_geom(t)
				if td == null:
					continue
				var g := _byte(e + 10)
				var xf := Transform3D.IDENTITY
				var cpv_set := 0
				if is_inst:
					var xr := Vector3(_f32(e + 0x20), _f32(e + 0x24), _f32(e + 0x28))
					var yr := Vector3(_f32(e + 0x2C), _f32(e + 0x30), _f32(e + 0x34))
					var zr := Vector3(_f32(e + 0x38), _f32(e + 0x3C), _f32(e + 0x40))
					var pp := Vector3(_f32(e + 0x44), _f32(e + 0x48), _f32(e + 0x4C))
					# world = x*xr + y*yr + z*zr + p (xr..zr are the basis columns here)
					xf = Transform3D(Basis(xr, yr, zr), pp)
					# lighting set of this placement; only meaningful when the model has more than one set
					cpv_set = _u16(e + 0x1C)
					var nsets: int = td["nsets"]
					if nsets <= 1 or cpv_set >= nsets:
						cpv_set = 0
				else:
					xf = Transform3D(Basis.IDENTITY, td["center"])
				_placements.append([td["name"], xf])
				if is_inst:
					_stat("instances")
				else:
					_stat("blocks")
				types_used[t] = true
				instances += 1
				var parts: Array = _variant(t, td, g)
				for pt in parts:
					var part: Dictionary = pt
					var mat: int = part["mat"]
					var s: Surf = surfaces.get(mat)
					if s == null:
						s = Surf.new()
						surfaces[mat] = s
					var chunk: Dictionary = part["chunk"]
					var verts: PackedVector3Array = part["pos"]
					var voff := s.pos.size()
					s.pos.append_array(xf * verts)
					s.uv.append_array(part["uv"])
					s.col.append_array(_colors(td, chunk, cpv_set) if not part["win"] else _neutral(verts.size()))
					var idx: PackedInt32Array = part["idx"]
					var o := s.idx.size()
					s.idx.resize(o + idx.size())
					for q in idx.size():
						s.idx[o + q] = idx[q] + voff
					tri_total += idx.size() / 3
					_stat("tris_slot%d" % int(part["k"]), idx.size() / 3)
					if mat > 0:
						textured += idx.size() / 3
	var sky := _build_sky(city)
	_release_ppf()
	if surfaces.is_empty():
		_error = "no placed geometry found"
		return null

	var map := _bake(surfaces)
	if map == null:
		return null
	map.sky_mesh = sky
	_read_clear_color(city, map)
	map.mesh_count = types_used.size()
	map.instance_count = instances
	map.textured_triangles = textured
	map.ppf_path = _ppf_path if _textures.size() > 0 else ""
	map.diagnostics = _stats_text()
	print("CityFile: ", map.summary(), " | ", map.diagnostics)
	return map

func _release_ppf() -> void:
	if _ppf != null:
		_ppf.release()
		_ppf = null

## The city's 256-entry baked-lighting palette (mcCity+44 -> 256 float RGBA entries), as stored vertex colours.
func _read_palette(city: int) -> void:
	_palette = PackedColorArray()
	var pp := _u32(city + 44)
	if not _ok(pp) or _fo(pp) + 4096 > _n:
		return
	var o := _fo(pp)
	_palette.resize(256)
	for i in 256:
		_palette[i] = _store_color(Vector3(_f32(o + 16 * i), _f32(o + 16 * i + 4), _f32(o + 16 * i + 8)))

static func _store_color(p: Vector3) -> Color:
	var q := p * VCOL_GAIN * VCOL_STORE
	return Color(clampf(q.x, 0.0, 1.0), clampf(q.y, 0.0, 1.0), clampf(q.z, 0.0, 1.0), 1.0)

## Index the texture descriptors of the .pck and the pixels of the .ppf next to it (if there is one and it matches).
func _open_ppf() -> void:
	_ppf = null
	var px := PpfTextures.new()
	if px.load_pair(_d, _ppf_path):
		_ppf = px
		_stat("texture_objects", px.chains.size())
	elif _ppf_path != "":
		_stat("ppf_unusable")

func _neutral(n: int) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(n)
	out.fill(_store_color(Vector3.ONE))
	return out

# ============================================================================ types

## One placeable type (mc3_extract_models.type_geom): {name, slots: [[k, chunks]], center, nsets}, or null.
func _type_geom(t: int) -> Variant:
	if _types.has(t):
		return _types[t]
	var res: Variant = null
	if t + 80 <= _n:
		var radius := _f32(t + 56)
		var name := _read_name(_u32(t + 8))
		var slots: Array = []
		for k in 5:
			if k == _SLOT_REFLECT:
				continue
			var mp := _u32(t + 60 + 4 * k)
			if _ok(mp):
				var chunks := _read_model_geom(_fo(mp))
				if not chunks.is_empty():
					for ch in chunks:
						(ch as Dictionary)["k"] = k
					slots.append([k, chunks])
		if name != "" and not slots.is_empty() and radius > 0.0 and radius < 1e5:
			var nsets := 0
			for k in 5:
				var mp0 := _u32(t + 60 + 4 * k)
				if _ok(mp0):
					nsets = maxi(nsets, _u16(_fo(mp0) + 10))
			_overlay_levels(slots)
			var models := PackedInt32Array()
			for k in 5:
				var mp1 := _u32(t + 60 + 4 * k)
				models.append(_fo(mp1) if _ok(mp1) else -1)
			res = {
				"name": name, "slots": slots, "nsets": nsets, "models": models,
				"center": Vector3(_f32(t + 44), _f32(t + 48), _f32(t + 52)),
			}
			_stat("types")
	_types[t] = res
	return res

## The type's name: a pointer to 3..47 printable characters, else "".
func _read_name(p: int) -> String:
	if not _ok(p):
		return ""
	var o := _fo(p)
	var s := ""
	for j in 48:
		var b := _byte(o + j)
		if b == 0:
			break
		if b < 32 or b >= 127:
			return ""
		s += char(b)
	if s.length() < 3 or s.length() > 47:
		return ""
	return s

# ============================================================================ geometry (VIF packets)

## rmcModelGeom -> chunks: [{si (shader index), ci (chunk index), pos, uv, uv2, has_uv2, faces, cpv0, v48, npk}, ...].
## +8 chunk count, +10 lighting set count, +12 u16 shader index per chunk, +16 per chunk [packet list ptr][u16 count],
## each packet [ptr][u16 quadwords], +20 lighting sets (set 0 is read here, the others per placement).
func _read_model_geom(m: int) -> Array:
	var nch := _u16(m + 8)
	var ip := _u32(m + 12)
	var gp := _u32(m + 16)
	if nch <= 0 or nch >= 256 or not _ok(ip) or not _ok(gp):
		return []
	var ncpv := _u16(m + 10)
	var cpv0 := -1
	var cp := _u32(m + 20)
	if ncpv != 0 and _ok(cp):
		var o0 := _u32(_fo(cp))
		if _ok(o0):
			cpv0 = _fo(o0)
	var chunks: Array = []
	for i in nch:
		var p := _u32(_fo(gp) + 8 * i)
		var cnt := _u16(_fo(gp) + 8 * i + 4)
		var pos := PackedVector3Array()
		var uv := PackedVector2Array()
		var uv2 := PackedVector2Array()
		var faces := PackedInt32Array()
		var cpv := PackedInt32Array()
		var v48 := PackedInt32Array()
		var npk := PackedInt32Array() ## vertices per packet (all batches), for the other lighting sets
		if _ok(p) and cnt > 0 and cnt < 256:
			for k in cnt:
				var p2 := _u32(_fo(p) + 8 * k)
				var qw := _u16(_fo(p) + 8 * k + 4)
				if not _ok(p2) or qw <= 0 or qw >= 4096:
					npk.append(0)
					continue
				var batches := _parse_batches(_fo(p2), qw)
				var total := 0
				for b in batches:
					total += (b[0] as PackedVector3Array).size()
				npk.append(total)
				var pk_start := pos.size()
				for b in batches:
					var bv: PackedVector3Array = b[0]
					var nv := bv.size()
					if nv < 3:
						continue
					var first := pos.size()
					pos.append_array(bv)
					var buv: PackedInt32Array = b[1]
					var ncomp: int = b[2]
					var adc := PackedByteArray()
					adc.resize(nv)
					for r in nv:
						if ncomp >= 2:
							var u0: int = buv[ncomp * r]
							adc[r] = u0 & 1
							uv.append(Vector2(float(u0 & ~1) / 4096.0, float(buv[ncomp * r + 1]) / 4096.0))
						else:
							uv.append(Vector2.ZERO)
						if ncomp == 4:
							uv2.append(Vector2(float(buv[4 * r + 2]) / 4096.0, float(buv[4 * r + 3]) / 4096.0))
						else:
							uv2.append(Vector2.ZERO)
					var bp: PackedInt32Array = b[3]
					for r in nv:
						v48.append(bp[r] if bp.size() == nv else -1)
					# strip topology from the data: a flagged vertex ends no triangle; winding alternates from the batch start
					for j in range(2, nv):
						if adc[j] != 0:
							continue
						var a := first + j - 2
						var bb := first + j - 1
						if (j & 1) == 1:
							a = first + j - 1
							bb = first + j - 2
						var c := first + j
						if pos[a] == pos[bb] or pos[bb] == pos[c] or pos[a] == pos[c]:
							_stat("tri_degenerate")
							continue
						faces.append(a)
						faces.append(bb)
						faces.append(c)
				var nvp := pos.size() - pk_start
				if nvp == 0:
					continue
				# the lighting palette index of every vertex of this packet (set 0), -1 = none
				var got := false
				if cpv0 >= 0:
					var arrp := _u32(cpv0 + 8 * i + 4)
					if _ok(arrp):
						var cv := _u32(_fo(arrp) + 4 * k)
						if _ok(cv) and _fo(cv) + nvp <= _n:
							for r in nvp:
								cpv.append(_d[_fo(cv) + r])
							got = true
				if not got:
					for r in nvp:
						cpv.append(-1)
		if pos.is_empty():
			continue
		var has2 := false
		var lo := INF
		var hi := -INF
		for q in uv2:
			lo = minf(lo, minf(q.x, q.y))
			hi = maxf(hi, maxf(q.x, q.y))
		has2 = hi - lo > 1e-9
		chunks.append({
			"si": _u16(_fo(ip) + 2 * i), "ci": i, "pos": pos, "uv": uv, "uv2": uv2, "has_uv2": has2,
			"faces": faces, "cpv0": cpv, "v48": v48, "npk": npk, "level": 0,
		})
	return chunks

## One entry per batch of a packet: [PackedVector3Array positions, PackedInt32Array raw uv (ncomp per vertex),
## ncomp (0 = none, 2, 4), PackedInt32Array palette index per vertex (empty = none)].
## A batch starts with UNPACK V1-32 num=2 [multiplier, vertex count]; V3-16 positions are multiplied by it.
## Values: STMOD 1 adds STROW, STMOD 2 accumulates from STROW (mc3_extract_models.parse_packet_batches).
func _parse_batches(t: int, qw: int) -> Array:
	var end := t + qw * 16
	var pos := t
	var batches: Array = []
	var scale := 1.0
	var row := [0, 0, 0, 0]
	var stmask := 0
	var mode := 0
	var cur: Array = []
	while pos < end - 4:
		var w := _u32(pos)
		var c := (w >> 24) & 0x7F
		var num := (w >> 16) & 0xFF
		if (c & 0x60) == 0x60:
			var vn := (c >> 2) & 3
			var vl := c & 3
			var masked := (c >> 4) & 1
			var usn := (w >> 14) & 1
			var bits: int = [32, 16, 8, 5][vl]
			var comps := vn + 1
			var size := 0
			if vl != 3:
				size = ((comps * bits * num + 31) / 32) * 4
			else:
				size = ((16 * num + 31) / 32) * 4
			var body := pos + 4
			if pos + 4 + size > _n:
				break
			if vn == 0 and vl == 0 and num == 2 and masked == 0:
				var f := _f32(body)
				scale = f if (f > 0.0 and f < 1.0) else 1.0
				cur = []
			elif masked != 0:
				if vn == 2 and vl == 2 and stmask == 0x40404040 and not cur.is_empty() \
						and num == (cur[0] as PackedVector3Array).size() and (cur[3] as PackedInt32Array).is_empty():
					# V3-8 with mask 0x40404040: ONE palette index (STROW.w) for the whole block
					var pw := PackedInt32Array()
					pw.resize(num)
					pw.fill(int(row[3]) & 0xFF)
					cur[3] = pw
			elif vn == 3 and vl == 2 and not cur.is_empty() and num == (cur[0] as PackedVector3Array).size() \
					and (cur[3] as PackedInt32Array).is_empty():
				# V4-8: normal xyz + palette index in w
				var pw2 := PackedInt32Array()
				pw2.resize(num)
				for r in num:
					pw2[r] = _d[body + 4 * r + 3]
				cur[3] = pw2
			elif vn == 2 and vl == 1 and num >= 3:
				var bv := PackedVector3Array()
				bv.resize(num)
				var ax := 0
				var ay := 0
				var az := 0
				for r in num:
					var x := _d.decode_s16(body + 6 * r)
					var y := _d.decode_s16(body + 6 * r + 2)
					var z := _d.decode_s16(body + 6 * r + 4)
					if mode == 1:
						x += int(row[0])
						y += int(row[1])
						z += int(row[2])
					elif mode == 2:
						ax += x
						ay += y
						az += z
						x = ax + int(row[0])
						y = ay + int(row[1])
						z = az + int(row[2])
					bv[r] = Vector3(x, y, z) * scale
				cur = [bv, PackedInt32Array(), 0, PackedInt32Array()]
				batches.append(cur)
			elif not cur.is_empty() and (cur[2] as int) == 0 and num == (cur[0] as PackedVector3Array).size():
				var uvr := PackedInt32Array()
				var nc := 0
				if vl == 1 and (vn == 1 or vn == 3):
					nc = 2 if vn == 1 else 4
					uvr.resize(num * nc)
					for r in num * nc:
						uvr[r] = _d.decode_s16(body + 2 * r)
				elif vl == 2 and vn == 1:
					nc = 2
					uvr.resize(num * 2)
					var au := 0
					var av := 0
					for r in num:
						var ux: int = _d[body + 2 * r] if usn == 1 else _d.decode_s8(body + 2 * r)
						var uy: int = _d[body + 2 * r + 1] if usn == 1 else _d.decode_s8(body + 2 * r + 1)
						if mode == 1:
							ux += int(row[0])
							uy += int(row[1])
						elif mode == 2:
							au += ux
							av += uy
							ux = au + int(row[0])
							uy = av + int(row[1])
						uvr[2 * r] = ux
						uvr[2 * r + 1] = uy
				if nc != 0:
					cur[1] = uvr
					cur[2] = nc
			pos += 4 + size
		elif c == 0x20:
			if pos + 8 <= _n:
				stmask = _u32(pos + 4)
			pos += 8
		elif c == 0x30 or c == 0x31:
			if c == 0x30 and pos + 20 <= _n:
				row = [_d.decode_s32(pos + 4), _d.decode_s32(pos + 8), _d.decode_s32(pos + 12), _d.decode_s32(pos + 16)]
			pos += 20
		elif c == 0x05:
			mode = w & 3
			pos += 4
		elif c == 0 or c == 1 or c == 2 or c == 3 or c == 4 or c == 0x10 or c == 0x11 or c == 0x14 \
				or c == 0x15 or c == 0x17 or c == 0x32 or c == 0x33:
			pos += 4
		else:
			break
	return batches

## Palette index bytes of lighting set `set_idx` of the model at file offset `m`: per chunk (index = chunk number of the
## file) a PackedByteArray with one byte per vertex of the chunk's packets, empty when unavailable
## (mc3_extract_models.cpv_indices).
func _set_indices(td: Dictionary, k: int, set_idx: int) -> Array:
	var m: int = (td["models"] as PackedInt32Array)[k]
	var key := m * 4096 + set_idx
	if _set_cache.has(key):
		return _set_cache[key]
	var out: Array = []
	var nch := _u16(m + 8)
	var ncpv := _u16(m + 10)
	var cp := _u32(m + 20)
	var gp := _u32(m + 16)
	if set_idx < ncpv and _ok(cp) and _ok(gp):
		var o := _u32(_fo(cp) + 4 * set_idx)
		if _ok(o):
			var ob := _fo(o)
			# the packets of the chunks: (the same lists as in _read_model_geom)
			var chunk_pk := {} ## chunk index -> npk
			for ch in _chunks_of(td, k):
				chunk_pk[int((ch as Dictionary)["ci"])] = (ch as Dictionary)["npk"]
			for i in nch:
				var arrp := _u32(ob + 8 * i + 4)
				var bytes := PackedByteArray()
				var npk: PackedInt32Array = chunk_pk.get(i, PackedInt32Array())
				if _ok(arrp) and not npk.is_empty():
					var good := true
					for kk in npk.size():
						var cv := _u32(_fo(arrp) + 4 * kk)
						if not _ok(cv):
							good = false
							break
						bytes.append_array(_d.slice(_fo(cv), mini(_fo(cv) + npk[kk], _n)))
					if not good:
						bytes = PackedByteArray()
				out.append(bytes)
	_set_cache[key] = out
	return out

func _chunks_of(td: Dictionary, k: int) -> Array:
	for s in td["slots"]:
		if int(s[0]) == k:
			return s[1]
	return []

## Per-vertex colours of a chunk (stored colours: see _store_color): the placement's own lighting set when the model has
## several, else set 0, else the V4-8 / STROW palette index, else neutral.
func _colors(td: Dictionary, chunk: Dictionary, cpv_set: int) -> PackedColorArray:
	var nv: int = (chunk["pos"] as PackedVector3Array).size()
	if _palette.is_empty():
		return _neutral(nv)
	var idx: PackedInt32Array = chunk["cpv0"]
	if cpv_set > 0:
		var k: int = chunk["k"]
		var arrs := _set_indices(td, k, cpv_set)
		var ci: int = chunk["ci"]
		if ci < arrs.size() and (arrs[ci] as PackedByteArray).size() == nv:
			var b: PackedByteArray = arrs[ci]
			var out := PackedColorArray()
			out.resize(nv)
			for i in nv:
				out[i] = _palette[b[i]]
			_stat("own_lighting_verts", nv)
			return out
	var use := idx
	var all_ok := true
	for v in use:
		if v < 0:
			all_ok = false
			break
	if not all_ok:
		use = chunk["v48"]
		all_ok = true
		for v in use:
			if v < 0:
				all_ok = false
				break
		if all_ok:
			_stat("v48_verts", nv)
	else:
		_stat("colored_verts", nv)
	if not all_ok or use.size() != nv:
		return _neutral(nv)
	var res := PackedColorArray()
	res.resize(nv)
	for i in nv:
		res[i] = _palette[clampi(use[i], 0, 255)]
	return res

# ============================================================================ variants (type x sector)

## The drawable parts of a type seen in sector `g` (the sector decides the textures): Array of
## {mat (matdef id, 0 = none), pos (local), uv, idx (triangles, duplicates removed), chunk, win (window interior)}.
## Everything here is independent of the placement; only the lighting colours are added per placement.
func _variant(t: int, td: Dictionary, g: int) -> Array:
	var key := t * 256 + g
	if _variants.has(key):
		return _variants[key]
	var parts: Array = []
	var seen := {}
	for sl in td["slots"]:
		var k: int = sl[0]
		for ch in sl[1]:
			var chunk: Dictionary = ch
			var lvl: int = chunk["level"]
			var mats := _chunk_material(g, int(chunk["si"]), k, bool(chunk["has_uv2"]), lvl > 0)
			var mat: int = mats[0]
			var w := _lifted(chunk)
			var faces: PackedInt32Array = chunk["faces"]
			# duplicate faces: same material and the same vertices in any order (double-sided pairs, repeated strips)
			var vk := PackedInt64Array()
			vk.resize(w.size())
			for i in w.size():
				var p := w[i]
				var hv := _FNV_BASIS
				hv = (hv ^ (roundi(p.x * 10000.0) & 0xFFFFFFFF)) * _FNV_PRIME
				hv = (hv ^ (roundi(p.y * 10000.0) & 0xFFFFFFFF)) * _FNV_PRIME
				hv = (hv ^ (roundi(p.z * 10000.0) & 0xFFFFFFFF)) * _FNV_PRIME
				vk[i] = hv
			var kept := PackedInt32Array()
			for f in faces.size() / 3:
				var a := vk[faces[3 * f]]
				var b := vk[faces[3 * f + 1]]
				var c := vk[faces[3 * f + 2]]
				if a > b:
					var tmp := a
					a = b
					b = tmp
				if b > c:
					var tmp2 := b
					b = c
					c = tmp2
				if a > b:
					var tmp3 := a
					a = b
					b = tmp3
				var fk := ((((_FNV_BASIS ^ a) * _FNV_PRIME) ^ b) * _FNV_PRIME ^ c) * _FNV_PRIME ^ mat
				if seen.has(fk):
					_stat("dupes_removed")
					continue
				seen[fk] = true
				kept.append(faces[3 * f])
				kept.append(faces[3 * f + 1])
				kept.append(faces[3 * f + 2])
			_stat("chunks")
			if mat > 0:
				_stat("textured_chunks")
			parts.append({"mat": mat, "pos": w, "uv": chunk["uv"], "idx": kept, "chunk": chunk, "win": false, "k": k})
			# window shader: the interior behind the glass, second UV pair, 5 cm behind the wall
			var wm: int = mats[1]
			if wm > 0:
				_stat("window_passes")
				parts.append({"mat": wm, "pos": _sunk(chunk), "uv": chunk["uv2"], "idx": faces, "chunk": chunk, "win": true, "k": 9})
	_variants[key] = parts
	return parts

## Chunk positions raised 5 cm per overlay level along their own vertex normals (see _overlay_levels).
func _lifted(chunk: Dictionary) -> PackedVector3Array:
	var lvl: int = chunk["level"]
	var pos: PackedVector3Array = chunk["pos"]
	if lvl == 0:
		return pos
	if chunk.has("lpos"):
		return chunk["lpos"]
	var vn := _vertex_normals(pos, chunk["faces"])
	var out := PackedVector3Array()
	out.resize(pos.size())
	for i in pos.size():
		out[i] = pos[i] + vn[i] * (_LIFT_PER_LEVEL * lvl)
	chunk["lpos"] = out
	_stat("lifted_chunks")
	return out

## The window interior's positions: the (lifted) wall moved 5 cm against its normals.
func _sunk(chunk: Dictionary) -> PackedVector3Array:
	if chunk.has("wpos"):
		return chunk["wpos"]
	var w := _lifted(chunk)
	var vn := _vertex_normals(w, chunk["faces"])
	var out := PackedVector3Array()
	out.resize(w.size())
	for i in w.size():
		out[i] = w[i] - vn[i] * _LIFT_PER_LEVEL
	chunk["wpos"] = out
	return out

## Unit vertex normals: the sum of the (area weighted) face normals; zero where there is no usable face.
static func _vertex_normals(pos: PackedVector3Array, faces: PackedInt32Array) -> PackedVector3Array:
	var vn := PackedVector3Array()
	vn.resize(pos.size())
	for f in faces.size() / 3:
		var a := faces[3 * f]
		var b := faces[3 * f + 1]
		var c := faces[3 * f + 2]
		var fn := (pos[b] - pos[a]).cross(pos[c] - pos[a])
		vn[a] += fn
		vn[b] += fn
		vn[c] += fn
	for i in vn.size():
		var l := vn[i].length()
		vn[i] = vn[i] / l if l > 1e-9 else Vector3.ZERO
	return vn

# ============================================================================ overlay levels

## Chunks of one type that lie on top of each other in the same plane (road markings over asphalt, decals on a facade,
## arched windows on a wall) get a level: the later chunk one above the earlier. The game just draws the later one over
## the earlier at equal depth; a depth buffer would flicker, so _lifted raises each level by 5 cm. Draw order: main, hdr,
## alpha (ground is never lifted). Two chunks overlap when sample face centres of one lie on a PARALLEL face of the other.
func _overlay_levels(slots: Array) -> void:
	var done: Array = [] ## [frame, level]
	for sl in slots:
		var k: int = sl[0]
		if k != _SLOT_MAIN and k != _SLOT_HDR and k != _SLOT_ALPHA:
			continue
		for ch in sl[1]:
			var chunk: Dictionary = ch
			var lvl := 0
			var faces: PackedInt32Array = chunk["faces"]
			if faces.size() > 0:
				var fr := _frame(chunk["pos"], faces)
				if not fr.is_empty():
					for dn in done:
						var l2: int = dn[1]
						if l2 + 1 > lvl and (_any_on(fr, dn[0]) or _any_on(dn[0], fr)):
							lvl = l2 + 1
					done.append([fr, lvl])
			chunk["level"] = lvl

const _GRID := 2.0
const _MAX_SAMPLES := 64

## Triangle frames of a chunk (for point-on-triangle tests) with a uniform grid over their boxes, and sample points.
func _frame(pos: PackedVector3Array, faces: PackedInt32Array) -> Dictionary:
	var a := PackedVector3Array()
	var e1 := PackedVector3Array()
	var e2 := PackedVector3Array()
	var nh := PackedVector3Array()
	var lo := PackedVector3Array()
	var hi := PackedVector3Array()
	var d00 := PackedFloat32Array()
	var d01 := PackedFloat32Array()
	var d11 := PackedFloat32Array()
	var den := PackedFloat32Array()
	var sp := PackedVector3Array()
	var sn := PackedVector3Array()
	var good: Array = [] ## triangles with a usable normal
	var grid := {}
	var big := PackedInt32Array()
	for f in faces.size() / 3:
		var p0 := pos[faces[3 * f]]
		var p1 := pos[faces[3 * f + 1]]
		var p2 := pos[faces[3 * f + 2]]
		var q1 := p1 - p0
		var q2 := p2 - p0
		var n := q1.cross(q2)
		var ln := n.length()
		if ln <= 2e-6:
			continue
		var unit := n / ln
		good.append([(p0 + p1 + p2) / 3.0, unit])
		var dd00 := q1.dot(q1)
		var dd01 := q1.dot(q2)
		var dd11 := q2.dot(q2)
		var dn := dd00 * dd11 - dd01 * dd01
		if absf(dn) <= 1e-14:
			continue
		var ti := a.size()
		a.append(p0)
		e1.append(q1)
		e2.append(q2)
		nh.append(unit)
		d00.append(dd00)
		d01.append(dd01)
		d11.append(dd11)
		den.append(dn)
		var l3 := Vector3(minf(p0.x, minf(p1.x, p2.x)), minf(p0.y, minf(p1.y, p2.y)), minf(p0.z, minf(p1.z, p2.z))) - Vector3(0.03, 0.03, 0.03)
		var h3 := Vector3(maxf(p0.x, maxf(p1.x, p2.x)), maxf(p0.y, maxf(p1.y, p2.y)), maxf(p0.z, maxf(p1.z, p2.z))) + Vector3(0.03, 0.03, 0.03)
		lo.append(l3)
		hi.append(h3)
		var c0 := Vector3i((l3 / _GRID).floor())
		var c1 := Vector3i((h3 / _GRID).floor())
		var cells := (c1.x - c0.x + 1) * (c1.y - c0.y + 1) * (c1.z - c0.z + 1)
		if cells > 64:
			big.append(ti)
			continue
		for x in range(c0.x, c1.x + 1):
			for y in range(c0.y, c1.y + 1):
				for z in range(c0.z, c1.z + 1):
					var key := Vector3i(x, y, z)
					if not grid.has(key):
						grid[key] = PackedInt32Array()
					(grid[key] as PackedInt32Array).append(ti)
	if good.is_empty():
		return {}
	var step := maxi(1, good.size() / _MAX_SAMPLES)
	for i in range(0, good.size(), step):
		sp.append(good[i][0])
		sn.append(good[i][1])
	return {"a": a, "e1": e1, "e2": e2, "nh": nh, "lo": lo, "hi": hi, "d00": d00, "d01": d01, "d11": d11, "den": den,
		"sp": sp, "sn": sn, "grid": grid, "big": big}

## Does any sample point of `s` lie on (inside, within 2 cm of the plane of) a parallel triangle of frame `f`?
func _any_on(s: Dictionary, f: Dictionary) -> bool:
	var sp: PackedVector3Array = s["sp"]
	var sn: PackedVector3Array = s["sn"]
	var a: PackedVector3Array = f["a"]
	var e1: PackedVector3Array = f["e1"]
	var e2: PackedVector3Array = f["e2"]
	var nh: PackedVector3Array = f["nh"]
	var lo: PackedVector3Array = f["lo"]
	var hi: PackedVector3Array = f["hi"]
	var d00: PackedFloat32Array = f["d00"]
	var d01: PackedFloat32Array = f["d01"]
	var d11: PackedFloat32Array = f["d11"]
	var den: PackedFloat32Array = f["den"]
	var grid: Dictionary = f["grid"]
	var big: PackedInt32Array = f["big"]
	for i in sp.size():
		var pnt := sp[i]
		var cand: PackedInt32Array = grid.get(Vector3i((pnt / _GRID).floor()), big)
		if cand != big and not big.is_empty():
			cand = cand + big
		for ti in cand:
			var l := lo[ti]
			var h := hi[ti]
			if pnt.x < l.x or pnt.y < l.y or pnt.z < l.z or pnt.x > h.x or pnt.y > h.y or pnt.z > h.z:
				continue
			var w := pnt - a[ti]
			if absf(w.dot(nh[ti])) >= 0.02 or absf(nh[ti].dot(sn[i])) <= 0.95:
				continue
			var d20 := w.dot(e1[ti])
			var d21 := w.dot(e2[ti])
			var vv := (d11[ti] * d20 - d01[ti] * d21) / den[ti]
			var ww := (d00[ti] * d21 - d01[ti] * d20) / den[ti]
			if vv >= -1e-4 and ww >= -1e-4 and vv + ww <= 1.0 + 1e-4:
				return true
	return false

# ============================================================================ shaders and textures

## File offset of shader `si` of sector `g` (mcCity+12 [g] -> +4 shader array, +8 count), or -1.
func _shader_at(g: int, si: int) -> int:
	if g >= _n_groups:
		return -1
	var grp := _garr + 16 * g
	if si > _u16(grp + 8):
		return -1
	var sp := _u32(grp + 4)
	if not _ok(sp):
		return -1
	var shv := _u32(_fo(sp) + 4 * si)
	if not _ok(shv):
		return -1
	return _fo(shv)

## The texture object a shader points at, following references (type 2); -1 when it is not a texture with a descriptor.
func _resolve_tex(tx: int) -> int:
	for _i in 4:
		if tx < 0 or tx + 16 > _n:
			return -1
		var typ := _byte(tx + 4)
		if typ == 0 and _ppf != null and _ppf.has_chain(tx):
			return tx
		if typ == 2:
			var p := _u32(tx + 12)
			tx = _fo(p) if _ok(p) else -1
			continue
		return -1
	return -1

## rmcShaderBasic keeps its texture at +8; rmcShaderComplex (water) and the flare shaders keep it as the first
## element of the array at +0x10 (mc3_extract_models.shader_texture_ptr).
func _shader_tex_obj(S: int) -> int:
	var tv := _u32(S + 8)
	if _ok(tv):
		var t0 := _resolve_tex(_fo(tv))
		if t0 >= 0:
			return t0
	var arr := _u32(S + 0x10)
	if _ok(arr):
		tv = _u32(_fo(arr))
		if _ok(tv):
			return _resolve_tex(_fo(tv))
	return -1

## Canonical texture id (1-based) of a texture object: decoded once, identical pictures share one id. 0 = no picture.
func _tex_id(obj: int) -> int:
	if obj < 0:
		return 0
	if _obj_tex.has(obj):
		return _obj_tex[obj]
	var id := 0
	if _ppf != null:
		var dec: Variant = _ppf.decode(obj)
		if dec != null:
			var img: Image = dec[0]
			var hkey := "%dx%d:%d" % [img.get_width(), img.get_height(), hash(img.get_data())]
			if _tex_by_hash.has(hkey):
				id = _tex_by_hash[hkey]
			else:
				_textures.append({"img": img, "has_alpha": dec[1], "soft": dec[2], "tex": null})
				id = _textures.size()
				_tex_by_hash[hkey] = id
				_stat("textures_decoded")
		else:
			_stat("textures_undecodable")
	_obj_tex[obj] = id
	return id

## {transparent: fraction of pixels with alpha < 128, dark: fraction with luminance < 25}.
func _info_of(tid: int) -> Dictionary:
	if _tex_info.has(tid):
		return _tex_info[tid]
	var data: PackedByteArray = (_textures[tid - 1]["img"] as Image).get_data()
	var np := data.size() / 4
	var transp := 0
	var dark := 0
	for i in np:
		var o := 4 * i
		if data[o + 3] < 128:
			transp += 1
		if 0.299 * data[o] + 0.587 * data[o + 1] + 0.114 * data[o + 2] < 25.0:
			dark += 1
	var info := {"transparent": float(transp) / maxf(np, 1), "dark": float(dark) / maxf(np, 1)}
	_tex_info[tid] = info
	return info

## A decal: a lifted chunk whose texture has transparent areas (markings, manholes, stains).
func _is_decal(tid: int) -> bool:
	return float(_info_of(tid)["transparent"]) > 0.01

## The 4 colour floats (0..255) at `o` as 0..1 RGB, or null when out of range.
func _rgb_at(o: int) -> Variant:
	var v: Array = []
	for i in 4:
		var x := _f32(o + 4 * i)
		if not (x >= 0.0 and x <= 255.5):
			return null
		v.append(x)
	return Vector3(clampf(v[0] / 255.0, 0.0, 1.0), clampf(v[1] / 255.0, 0.0, 1.0), clampf(v[2] / 255.0, 0.0, 1.0))

## "basecolor" of hdr_object shaders (type 2, template 5 or 7): the texture is modulated by it (sign lettering). null = white.
func _shader_basecolor(S: int) -> Variant:
	if (_byte(S + 4) & 0x7F) != 2:
		return null
	var tmpl := (_u32(S + 4) >> 15) & 0x7F
	if tmpl != 5 and tmpl != 7:
		return null
	var rgb: Variant = _rgb_at(S + 12)
	if rgb == null or (rgb.x >= 0.995 and rgb.y >= 0.995 and rgb.z >= 0.995):
		return null
	return rgb

## Window shader (type 16): wall texture at +8, interior texture at +0x0C, interior tint (RGBA 0..255) at +16.
func _window_tex(S: int) -> int:
	if (_byte(S + 4) & 0x7F) != 16:
		return 0
	var tv := _u32(S + 0x0C)
	if not _ok(tv):
		return 0
	return _tex_id(_resolve_tex(_fo(tv)))

func _window_tint(S: int) -> Variant:
	if (_byte(S + 4) & 0x7F) != 16:
		return null
	var rgb: Variant = _rgb_at(S + 16)
	if rgb == null or (rgb.x >= 0.995 and rgb.y >= 0.995 and rgb.z >= 0.995):
		return null
	return rgb

## Road shader (type 17): detail texture at +0x0C tiled by the scale at +16 / +20 (4 x 4 when implausible).
## [texture id, su, sv] or [].
func _road_detail(S: int) -> Array:
	if (_byte(S + 4) & 0x7F) != 17:
		return []
	var tv := _u32(S + 0x0C)
	if not _ok(tv):
		return []
	var tid := _tex_id(_resolve_tex(_fo(tv)))
	if tid == 0:
		return []
	var su := _f32(S + 16)
	var sv := _f32(S + 20)
	if not (su > 0.01 and su < 64.0 and sv > 0.01 and sv < 64.0):
		su = 4.0
		sv = 4.0
	return [tid, snappedf(su, 0.001), snappedf(sv, 0.001)]

## [material id of the chunk, material id of its window interior] (0 = none) for shader index `si` of sector `g`,
## in slot `k` (mc3_extract_models.write_obj). `lifted`: the chunk lies on top of another one.
func _chunk_material(g: int, si: int, k: int, has_uv2: bool, lifted: bool) -> Array:
	var ck := (((g * 65536 + si) * 8 + k) * 2 + (1 if has_uv2 else 0)) * 2 + (1 if lifted else 0)
	if _chunk_mat_cache.has(ck):
		return _chunk_mat_cache[ck]
	var mat := 0
	var win := 0
	var S := _shader_at(g, si)
	if S >= 0:
		var tid := _tex_id(_shader_tex_obj(S))
		var wt := _window_tex(S)
		if tid != 0:
			var kind := "hdr" if k == _SLOT_HDR else ("alpha" if k == _SLOT_ALPHA else ("ground" if k == _SLOT_GROUND else "main"))
			var rd := _road_detail(S)
			if not rd.is_empty():
				kind = "road"
				_stat("road_detail")
			if k != _SLOT_HDR and has_uv2 and wt != 0:
				kind = "mask"
			# Only template shaders (type 2) give a lifted overlay transparency: basic shaders are drawn without blending
			if lifted and kind == "main" and (_byte(S + 4) & 0x7F) == 2 and _is_decal(tid):
				kind = "decal"
				_stat("decals")
			if kind == "mask" and not bool(_textures[tid - 1]["has_alpha"]):
				kind = "main" # no glass in this wall texture: a solid wall
			var tint: Variant = _shader_basecolor(S)
			if tint != null:
				_stat("tinted")
			mat = _matdef(kind, tid, tint if tint != null else Vector3.ONE, rd)
		if wt != 0 and has_uv2:
			var wtint: Variant = _window_tint(S)
			win = _matdef("win", wt, wtint if wtint != null else Vector3.ONE, [])
	var out := [mat, win]
	_chunk_mat_cache[ck] = out
	return out

func _matdef(kind: String, tid: int, tint: Vector3, rd: Array) -> int:
	var key := "%s|%d|%s|%s" % [kind, tid, str(tint), str(rd)]
	if _matdef_ids.has(key):
		return _matdef_ids[key]
	_matdefs.append({"kind": kind, "tid": tid, "tint": tint, "detail": rd})
	_matdef_ids[key] = _matdefs.size()
	return _matdefs.size()

# ============================================================================ building

class Surf extends RefCounted:
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()

@warning_ignore("integer_division")
func _bake(surfaces: Dictionary) -> CityMap:
	var map := CityMap.new()
	var keys := surfaces.keys()
	keys.sort()
	var cur: ArrayMesh = null
	var have_aabb := false
	for key in keys:
		# Godot caps a mesh at 256 surfaces and silently drops the rest, so start a new mesh before reaching that.
		if cur == null or cur.get_surface_count() >= CityMap.MAX_SURFACES_PER_MESH:
			cur = ArrayMesh.new()
			map.meshes.append(cur)
		var s: Surf = surfaces[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s.pos
		arrays[Mesh.ARRAY_TEX_UV] = s.uv
		arrays[Mesh.ARRAY_COLOR] = s.col
		arrays[Mesh.ARRAY_INDEX] = s.idx
		cur.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		cur.surface_set_material(cur.get_surface_count() - 1, _material(int(key)))
		map.vertex_count += s.pos.size()
		map.triangle_count += s.idx.size() / 3
		if int(key) > 0:
			map.texture_count += 1
	if map.meshes.is_empty():
		return null
	map.mesh = map.meshes[0]
	for m in map.meshes:
		map.aabb = m.get_aabb() if not have_aabb else map.aabb.merge(m.get_aabb())
		have_aabb = true
	return map

static func _shaders() -> void:
	if _shader_opaque == null:
		_shader_opaque = load("res://resources/shaders/city_map.gdshader")
	if _shader_blend == null:
		_shader_blend = load("res://resources/shaders/city_map_blend.gdshader")

## Godot material of a matdef id (0 = untextured: baked lighting only).
func _material(id: int) -> ShaderMaterial:
	_shaders()
	var m := ShaderMaterial.new()
	if id <= 0 or id > _matdefs.size():
		m.shader = _shader_opaque
		m.set_shader_parameter("kind", KIND_NONE)
		return m
	var md: Dictionary = _matdefs[id - 1]
	var kind: String = md["kind"]
	var tid: int = md["tid"]
	var tint: Vector3 = md["tint"]
	var shader := _shader_opaque
	var kind_i := KIND_PLAIN
	var alpha := ALPHA_OPAQUE
	match kind:
		"alpha":
			alpha = ALPHA_CUT
		"mask":
			alpha = ALPHA_CUT_INV
		"win":
			kind_i = KIND_WINDOW
		"road":
			kind_i = KIND_ROAD
		"decal":
			shader = _shader_blend
			alpha = ALPHA_BLEND
		"hdr":
			# glow panels and spotlight beams: the picture's own alpha when it has transparent areas, luminance when it is
			# a glowing picture on black, else an opaque surface that glows
			var info := _info_of(tid)
			if float(info["transparent"]) >= 0.01:
				shader = _shader_blend
				alpha = ALPHA_BLEND
			elif float(info["dark"]) > 0.5:
				shader = _shader_blend
				alpha = ALPHA_BLEND_LUM
	m.shader = shader
	m.set_shader_parameter("kind", kind_i)
	m.set_shader_parameter("alpha_mode", alpha)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("tex0", _image_texture(tid))
	if kind == "road":
		var rd: Array = md["detail"]
		m.set_shader_parameter("tex1", _image_texture(int(rd[0])))
		m.set_shader_parameter("detail_scale", Vector2(float(rd[1]), float(rd[2])))
	return m

func _image_texture(tid: int) -> ImageTexture:
	var e: Dictionary = _textures[tid - 1]
	if e["tex"] == null:
		var img: Image = e["img"]
		img.generate_mipmaps()
		e["tex"] = ImageTexture.create_from_image(img)
	return e["tex"]

# ============================================================================ sky

## The sky dome: rmcModelGeom that no city type uses, whose shader indices all lie inside the sky shader group (mcCity+16,
## 10 shaders; Atlanta: two models of 5 chunks, radius ~98, height 0..33). They are found by scanning the file for the
## model vtable pointer of a known model. The sky textures are stored in the .pck itself.
## The mesh is returned in unit coordinates (largest horizontal radius 1); city_sky.gdshader puts it around the camera.
## Layer 0 (sky) is opaque, later layers (clouds) are blended by the alpha of their texture. null = no dome.
func _build_sky(city: int) -> ArrayMesh:
	var sgp := _u32(city + 16)
	if not _ok(sgp):
		return null
	var sa := _u32(_fo(sgp) + 4)
	if not _ok(sa):
		return null
	var sky_arr := _fo(sa)
	var sky_cnt := _u16(_fo(sgp) + 8)
	var used := {}
	var model_vt := -1
	for t in _types:
		var td: Variant = _types[t]
		if td == null:
			continue
		for m in td["models"] as PackedInt32Array:
			if m >= 0:
				used[m] = true
		if model_vt < 0:
			var m0: int = (td["models"] as PackedInt32Array)[0]
			if m0 >= 0:
				model_vt = _u32(m0)
	if model_vt < 0:
		return null
	var words := _d.slice(0, _n & ~3).to_int32_array()
	var pat := model_vt if model_vt < 0x80000000 else model_vt - 0x100000000
	var layers: Array = []
	var at := words.find(pat, 0)
	while at != -1:
		var i0 := at * 4
		if not used.has(i0):
			var nch := _u16(i0 + 8)
			var ip := _u32(i0 + 12)
			if nch > 0 and nch < 64 and _ok(ip):
				var worst := 0
				for c in nch:
					worst = maxi(worst, _u16(_fo(ip) + 2 * c))
				if worst < sky_cnt:
					var chunks := _read_model_geom(i0)
					if not chunks.is_empty():
						layers.append(chunks)
		at = words.find(pat, at + 1)
	if layers.is_empty():
		return null
	var rad := 1e-6
	for ch in layers:
		for c in ch:
			for p in (c as Dictionary)["pos"] as PackedVector3Array:
				rad = maxf(rad, maxf(absf(p.x), absf(p.z)))
	var mesh := ArrayMesh.new()
	var shader: Shader = load("res://resources/shaders/city_sky.gdshader")
	for li in layers.size():
		for c in layers[li]:
			var chunk: Dictionary = c
			var sh := sky_arr + 4 * int(chunk["si"])
			var shv := _u32(sh)
			var tid := 0
			if _ok(shv):
				tid = _tex_id(_shader_tex_obj(_fo(shv)))
			if tid == 0:
				_stat("sky_chunks_untextured")
				continue
			var faces: PackedInt32Array = chunk["faces"]
			if faces.is_empty():
				continue
			var pos: PackedVector3Array = chunk["pos"]
			var unit := PackedVector3Array()
			unit.resize(pos.size())
			for i in pos.size():
				unit[i] = pos[i] / rad
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = unit
			arrays[Mesh.ARRAY_TEX_UV] = chunk["uv"]
			arrays[Mesh.ARRAY_INDEX] = faces
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var m := ShaderMaterial.new()
			m.shader = shader
			m.set_shader_parameter("tex0", _image_texture(tid))
			# layer 0 is the sky itself; later layers are clouds, cut out by the picture's alpha
			m.set_shader_parameter("alpha_mode", 1 if li > 0 and bool(_textures[tid - 1]["has_alpha"]) else 0)
			# The dome is a transparent-pass object that never writes depth, so it must be drawn before everything else
			# (gizmos, checkpoint beams/beacons at priority 0..10). Otherwise it is sorted by distance and can paint over them.
			m.render_priority = -100 + li
			mesh.surface_set_material(mesh.get_surface_count() - 1, m)
			_stat("sky_chunks")
	if mesh.get_surface_count() == 0:
		return null
	_stat("sky_layers", layers.size())
	return mesh

## mcSkyHatClass (pointer at mcCity+400): m_clearColor, three floats at +176 of the object in the file.
func _read_clear_color(city: int, map: CityMap) -> void:
	var sp := _u32(city + 400)
	if not _ok(sp):
		return
	var o := _fo(sp) + 176
	var r := _f32(o)
	var g := _f32(o + 4)
	var b := _f32(o + 8)
	if r >= 0.0 and r <= 2.0 and g >= 0.0 and g <= 2.0 and b >= 0.0 and b <= 2.0:
		map.sky_clear_color = Color(r, g, b)
		map.has_sky_clear_color = true
