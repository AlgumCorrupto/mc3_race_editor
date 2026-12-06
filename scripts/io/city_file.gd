class_name CityFile
extends RefCounted
## Reader for the MC3 PS2 city map `<city>.pck` (container type 67 / 4): the textured, vertex-coloured world.
## A GDScript port of the city reader of mc3_city_importer.py (Blender add-on; itself a port of
## mc3_view.parse_ps2_city / mc3_vifpos / mc3_cityobj from mc3-znx-tools). Read-only.
##
## The file is a RAM image: pointers are virtual addresses, offset = pointer - base. What is read:
##   MapRoot -> hoods -> components (placed: 96-byte records with a matrix, static: 28-byte records)
##           -> ComponentData -> LOD slots -> mesh. Every mesh is placed once per component that uses it.
##   mesh    -> groups -> blocks of PS2 VIF packets: dequantised positions + 12-bit UVs, drawn as triangle strips
##   shaders -> TEX1 proxy id -> 16x16 thumbnail of the texture (kept in the pck) -> the picture drawn here
##   palette -> one 256-colour vertex palette; each vertex has one byte that indexes it (baked lighting)
##
## What is NOT drawn (like the importer's defaults): coarser LOD meshes, and meshes that no component reaches
## (their position would be a guess). Textures are the pck's own 16x16 thumbnails; the full-size pictures live in
## TEXTURE.DAT and are matched by look, which is far too slow for GDScript.
##
## Coordinates need no conversion: the map is in the same Y-up game space as the bound meshes and the race data.
##
## Use CityFile.load_file(path): returns a CityMap or null (see last_error). Safe to call from a worker thread.

static var last_error: String = ""
## Set to true (e.g. when the application quits) to make a running load stop early; it then returns null.
static var cancel: bool = false

## Palette colour * this = the vertex colour (PS2 vertex colours run 0..0.5 for "1.0"). The mesh stores the colour
## halved, the shader (vcol_scale) doubles it again.
const VCOL_GAIN := 2.0
const VCOL_STORE := 0.5

const _TAG_LO := 0x600000
const _TAG_HI := 0x7C0000

const KIND_PLAIN := 0
const KIND_TINT := 1
const KIND_WINDOW := 2
const KIND_ROAD := 3
const KIND_WATER := 4
const KIND_UNTEXTURED := 5
const _KIND_NAMES := ["plain", "tint", "window", "road"]

static var _shader: Shader

var _d := PackedByteArray()
var _n := 0
var _base := 0
var _error := ""

var _thumbs: Array = [] ## Array[PackedByteArray]: 16x16 RGBA, rows in file order
var _sgroups: Array = [] ## [[array pointer, count], ...]: shader (pass) groups
var _tex_cache := {} ## key -> thumbnail id
var _params := {} ## key -> [texture count, [thumbnail ids], [floats]]
var _matdefs: Array = [] ## Array[Dictionary]: {kind, tid, tid1, rgba}
var _matdef_ids := {} ## "kind|tid|tid1|rgba" -> 1-based id
var _matdef_cache := {} ## key -> matdef id (0 = none)
var _water_re: RegEx
var _stats := {} ## diagnostics: why geometry was skipped (reason -> count)
var _ppf: PpfTextures ## the real textures (<city>.ppf next to the .pck), null = thumbnails only
var _ppf_path := ""
var _obj_tid := {} ## texture object offset -> synthetic id (objects whose proxy id is 0)
var _tid_obj := {} ## thumbnail id -> texture object offset (its real texture lives in the .ppf)
var _tex_images := {} ## thumbnail id -> [ImageTexture, has_alpha, soft_alpha, zero_alpha]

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
		# The .ppf (possibly borrowed from another variant) made the load fail: draw with the pck's own thumbnails.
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

## One line listing every skip reason that occurred, for the log and the map summary.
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

## A usable pointer: non-null and inside the file.
func _ok(v: int) -> bool:
	return v != 0 and v - _base >= 0x80 and v - _base <= _n - 4

static func _small(v: Vector3) -> bool:
	return v.x > -1e5 and v.x < 1e5 and v.y > -1e5 and v.y < 1e5 and v.z > -1e5 and v.z < 1e5

# ============================================================================ load

func _load(d: PackedByteArray) -> CityMap:
	var meshes := _parse(d)
	if meshes.is_empty():
		return null
	if cancel:
		_error = "cancelled"
		return null
	var map := _build(meshes, _read_palette())
	if _ppf != null:
		_ppf.release()
		_ppf = null
	if map != null:
		map.ppf_path = _ppf_path if int(_stats.get("ppf_texture_objects", 0)) > 0 else ""
		map.diagnostics = _stats_text()
		print("CityFile: ", map.summary(), " | skipped: ", map.diagnostics)
	return map

## Index the real textures of the .ppf next to the .pck (if there is one and it matches).
func _open_ppf(d: PackedByteArray) -> void:
	_ppf = null
	if _ppf_path == "":
		return
	var px := PpfTextures.new()
	if px.load_pair(d, _ppf_path):
		_ppf = px
		_stat("ppf_texture_objects", px.chains.size())
	else:
		_stat("ppf_unusable")

## All placed meshes: Array of Dictionary {name, verts, uvs, tris, tri_tex, vidx, instances}.
func _parse(d: PackedByteArray) -> Array:
	_d = d
	_n = d.size()
	var kind := _u32(4)
	if (kind != 67 and kind != 4) or _u32(8) != 1:
		_error = "not a city container (type %d, version %d): pick resources/city/<city>.pck" % [kind, _u32(8)]
		return []
	_base = _u32(0) - 0x80
	_water_re = RegEx.create_from_string("(?i)(river|moat|water|canal|harbou?r|bay|pond|lake)")

	# ---- the mesh tag: a build-time vtable token that differs per city, so take the value that most often sits in
	# front of a usable group table.
	var words := d.slice(0x80, 0x80 + ((_n - 0x80) >> 2) * 4).to_int32_array()
	var votes := {}
	var cands := {}
	for i in words.size():
		var v: int = words[i]
		if v < _TAG_LO or v >= _TAG_HI:
			continue
		var o := 0x80 + 4 * i
		var ng := _u16(o + 8)
		var gt := _u32(o + 0x10)
		if ng < 1 or ng > 64 or not _ok(gt) or gt - _base + 8 > _n:
			continue
		if not cands.has(v):
			cands[v] = []
		(cands[v] as Array).append(o)
		var lp := _u32(gt - _base)
		var cnt := _u16(gt - _base + 4)
		if _ok(lp) and cnt >= 1 and cnt <= 4096:
			votes[v] = int(votes.get(v, 0)) + 1
	if votes.is_empty():
		_error = "no meshes found"
		return []
	var tag := -1
	var best := 0
	for v in votes:
		if int(votes[v]) > best:
			best = int(votes[v])
			tag = int(v)

	var info := _read_components()
	_thumbs = _read_thumbnails()
	_open_ppf(d)
	_read_shader_groups()

	var meshes: Array = []
	for mo in cands[tag]:
		if cancel:
			return []
		var m := _read_mesh(int(mo), info)
		if not m.is_empty():
			meshes.append(m)
	if meshes.is_empty():
		_error = "no placed geometry found"
	return meshes

# ============================================================================ object graph

## mesh virtual address -> {name, sg (shader group), mats: Array[Transform3D] (the primary-LOD placements)}.
## MapRoot -> hoods -> the two component arrays -> ComponentData (+0x0C) -> 2 sets x 5 passes of meshes (+0x3C).
func _read_components() -> Dictionary:
	var info := {}
	var nh := _u32(0x80 + 0x14)
	var hp := _u32(0x80 + 0x18)
	if not _ok(hp):
		return info
	var hb := hp - _base
	for h in (nh if nh < 64 else 0):
		var e := hb + 20 * h
		for pass_i in 2:
			var placed := pass_i == 1
			var cnt := _u32(e + (0x0C if placed else 0x04))
			var arr_va := _u32(e + (0x10 if placed else 0x08))
			var stride := 96 if placed else 28
			if not _ok(arr_va) or cnt > 20000:
				continue
			var ab := arr_va - _base
			for k in cnt:
				var comp := ab + stride * k
				var dp := _u32(comp + 0x0C)
				if not _ok(dp):
					continue
				var cd := dp - _base
				if cd + 0xB0 > _n:
					continue
				var sgrp := _byte(comp + 0x0A) # shader (pass) group of the component
				var nm := _read_name(cd + 0x70)
				var xf := Transform3D.IDENTITY
				if placed:
					# world = x*r0 + y*r1 + z*r2 + t  (r0..r2 are the basis columns here)
					if comp + 0x20 + 48 <= _n:
						var r0 := Vector3(_f32(comp + 0x20), _f32(comp + 0x24), _f32(comp + 0x28))
						var r1 := Vector3(_f32(comp + 0x2C), _f32(comp + 0x30), _f32(comp + 0x34))
						var r2 := Vector3(_f32(comp + 0x38), _f32(comp + 0x3C), _f32(comp + 0x40))
						var tl := Vector3(_f32(comp + 0x44), _f32(comp + 0x48), _f32(comp + 0x4C))
						if _small(tl):
							xf = Transform3D(Basis(r0, r1, r2), tl)
				else:
					var c := Vector3(_f32(cd + 0x2C), _f32(cd + 0x30), _f32(cd + 0x34))
					if _small(c):
						xf = Transform3D(Basis.IDENTITY, c)
				# A type holds 2 SETS x 5 render PASSES of model pointers at +0x3C + 20*set + 4*pass (pass 0 opaque,
				# 1 road, 2/3 extra, 4 alpha). A placed record picks its set with the byte at +0x08; an empty set falls
				# back to the other one. EVERY filled pass of the chosen set is drawn (they are not LODs: dropping all
				# but the first lost the roads, alpha trees and extra layers).
				var want_set := (_byte(comp + 0x08) & 1) if placed else 0
				var seen := {}
				for sset in [want_set, 1 - want_set]:
					for pass_k in 5:
						var mp := _u32(cd + 0x3C + 20 * sset + 4 * pass_k)
						if not _ok(mp) or seen.has(mp):
							continue
						seen[mp] = true
						var ent: Variant = info.get(mp)
						if ent == null:
							ent = {"name": nm, "sg": sgrp, "pass": pass_k, "mats": []}
							info[mp] = ent
						if (ent["mats"] as Array).is_empty():
							ent["name"] = nm
							ent["sg"] = sgrp
						(ent["mats"] as Array).append(xf)
					if not seen.is_empty():
						break
	return info

func _read_name(o: int) -> String:
	var s := ""
	for j in 64:
		var b := _byte(o + j)
		if b == 0:
			break
		if b < 32 or b >= 127:
			return ""
		s += char(b)
	return s

# ============================================================================ textures

## The city's texture thumbnails (rmcTextureProxyPS2 at MapRoot+0x228): per texture one 16x16 4-bit image (128 bytes)
## and one 16-entry RGBA palette (64 bytes). Array of 1024-byte RGBA images, alpha 0..255. Rows stay in FILE order:
## row 0 is where texture coordinate v = 0 points, which is also row 0 of a Godot Image, so UVs are used unchanged.
func _read_thumbnails() -> Array:
	var out: Array = []
	var pv := _u32(0x80 + 0x228)
	if pv == 0:
		return out
	var po := pv - _base
	if po < 0 or po + 12 > _n:
		return out
	var n := _u16(po)
	var th := _u32(po + 4) - _base
	var pal := _u32(po + 8) - _base
	if n <= 0 or n > 4096 or th < 0 or pal < 0 or th + 128 * n > _n or pal + 64 * n > _n:
		return out
	for i in n:
		var img := PackedByteArray()
		img.resize(1024)
		var raw := th + 128 * i
		var pp := pal + 64 * i
		for k in 256:
			var b := _d[raw + (k >> 1)]
			var idx := (b >> 4) if (k & 1) == 1 else (b & 15)
			var q := pp + idx * 4
			var o := k * 4
			img[o] = _d[q]
			img[o + 1] = _d[q + 1]
			img[o + 2] = _d[q + 2]
			img[o + 3] = mini(255, _d[q + 3] * 2)
		out.append(img)
	return out

## Shader (pass) groups: MapRoot+0x0C holds one array of shaders per group; a component picks its group with the byte
## at +0x0A of its record.
func _read_shader_groups() -> void:
	_sgroups.clear()
	var ngrp := _u32(0x80 + 0x08)
	var gva := _u32(0x80 + 0x0C)
	if ngrp <= 0 or ngrp > 64 or not _ok(gva):
		return
	for g in ngrp:
		var o := gva - _base + 16 * g
		if o + 16 > _n:
			break
		_sgroups.append([_u32(o + 4), _u16(o + 8)])

## Thumbnail id (1-based, 0 = none) of a material: material index -> shader -> texture parameter -> TEX1 proxy id
## (11 bits). Also records the shader's parameters for _resolve_mat.
func _resolve_tex(sg: int, mat: int) -> int:
	var key := sg * 65536 + mat
	if _tex_cache.has(key):
		return int(_tex_cache[key])
	var tid := 0
	if sg >= 0 and sg < _sgroups.size():
		var arr_va: int = _sgroups[sg][0]
		var sc: int = _sgroups[sg][1]
		if _ok(arr_va) and mat < sc and arr_va - _base + 4 * mat + 4 <= _n:
			var sp := _u32(arr_va - _base + 4 * mat)
			if _ok(sp) and sp - _base + 0x20 <= _n:
				var o := sp - _base
				var flags := _u32(o + 4)
				var n := (flags >> 22) & 7
				var mask := (flags >> 25) & 0x7F
				if n == 0:
					mask = 1 # slot 0 exists even with a zero count
				var tids: Array = []
				var floats: Array = []
				for i in maxi(n, 1):
					if ((mask >> i) & 1) == 0:
						if n != 0 and o - _base + 8 + 4 * i + 4 <= _n:
							floats.append(_f32(o + 8 + 4 * i))
						continue
					var t_id := 0
					var pp := _u32(o + 8 + 4 * i)
					var t := (pp - _base) if _ok(pp) else -1
					if t >= 0 and t + 0x90 <= _n:
						var kind := _byte(t + 4)
						if kind == 2: # a reference: follow it
							var w := _u32(t + 0x0C)
							t = (w - _base) if (_ok(w) and w - _base + 0x90 <= _n) else -1
							kind = _byte(t + 4) if t >= 0 else -1
						if kind == 0 and t >= 0:
							t_id = (_u32(t + 0x88) >> 21) & 0x7FF
					if t_id == 0 and t >= 0 and _ppf != null and _ppf.has_chain(t):
						# No proxy thumbnail (id 0) but the .ppf has the picture: give it an id above the thumbnails.
						if not _obj_tid.has(t):
							_obj_tid[t] = _thumbs.size() + 1 + _obj_tid.size()
							_tid_obj[int(_obj_tid[t])] = t
						t_id = int(_obj_tid[t])
					elif t_id != 0 and t_id <= _thumbs.size() and t >= 0 and _ppf != null and not _tid_obj.has(t_id) and _ppf.has_chain(t):
						_tid_obj[t_id] = t
					tids.append(t_id if (t_id <= _thumbs.size() or _tid_obj.has(t_id)) else 0)
				_params[key] = [n, tids, floats]
				for x in tids:
					if int(x) != 0:
						tid = int(x)
						break
	if tid > _thumbs.size() and not _tid_obj.has(tid):
		tid = 0
	_tex_cache[key] = tid
	return tid

## Material definition id (1-based, 0 = none) of a (pass group, material). The definition keeps what the shader uses
## beyond its first texture: the window shader (6 params) has a window mask in texture 0, a lit interior in texture 1
## and an RGBA light colour; the tinted shaders (5 params) have one texture and an RGBA multiplier.
func _resolve_mat(sg: int, mat: int, pass_k: int = 0) -> int:
	var key := (sg * 65536 + mat) * 8 + pass_k
	if _matdef_cache.has(key):
		return int(_matdef_cache[key])
	var tid := _resolve_tex(sg, mat)
	var out := 0
	if tid != 0:
		var p: Array = _params.get(key, [0, [], []])
		var n: int = p[0]
		var tids: Array = p[1]
		var floats: Array = p[2]
		var kind := "plain"
		var tid1 := 0
		var rgba: Array = []
		if n == 6 and tids.size() >= 2 and int(tids[1]) != 0 and floats.size() >= 4:
			kind = "window"
			tid1 = int(tids[1])
			rgba = floats.slice(0, 4)
		elif n == 5 and floats.size() >= 4:
			kind = "tint"
			rgba = floats.slice(0, 4)
		elif n == 4 and tids.size() >= 2 and int(tids[1]) == 0:
			kind = "road"
		# Alpha is only transparency in the extra/alpha render passes (2..4) and in window decals. In the opaque pass
		# (0) the alpha byte of a wall texture is a window-pane / gloss mask: cutting on it makes the wall vanish.
		var cut := pass_k >= 2 or kind == "window"
		var id_key := "%s|%d|%d|%s|%d" % [kind, tid, tid1, str(rgba), 1 if cut else 0]
		if not _matdef_ids.has(id_key):
			_matdefs.append({"kind": kind, "tid": tid, "tid1": tid1, "rgba": rgba, "cut": cut})
			_matdef_ids[id_key] = _matdefs.size()
		out = int(_matdef_ids[id_key])
	_matdef_cache[key] = out
	return out

# ============================================================================ meshes

## One mesh of the file: geometry of all its blocks. Returns {} for a mesh that is not placed by the object graph, or
## that has no triangles.
func _read_mesh(mo: int, info: Dictionary) -> Dictionary:
	_stat("mesh_candidates")
	var ngrp := _u16(mo + 8)
	var gt := _u32(mo + 0x10)
	var mt := _u32(mo + 0x0C)
	if ngrp < 1 or ngrp > 64 or not _ok(gt):
		_stat("mesh_bad_header")
		return {}
	var ent: Variant = info.get(mo + _base)
	if ent == null or (ent["mats"] as Array).is_empty():
		_stat("mesh_not_placed")
		return {} # coarse LOD only, or not reachable from the object graph: not drawn
	var sg0: int = ent["sg"]
	var pass_k: int = ent.get("pass", 0)
	var mesh_name: String = ent["name"]
	# material table: one u16 per group, so the groups of one mesh can use different materials
	var gmat: Array = []
	for i in ngrp:
		gmat.append(_u16(mt - _base + 2 * i) if _ok(mt) else 0)

	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var tris := PackedInt32Array()
	var tri_tex := PackedInt32Array()
	var blk_at := {} # group * 8192 + block -> [first vertex, vertex count]
	var adcs: Variant = null # per-MSCAL ADC streams; only walked when a batch has no UV stream
	var is_water := _water_re.search(mesh_name) != null

	for gi in ngrp:
		if gt - _base + 8 * gi + 8 > _n:
			break
		var lp := _u32(gt - _base + 8 * gi)
		var cnt := _u16(gt - _base + 8 * gi + 4)
		if not _ok(lp) or cnt > 4096:
			_stat("group_bad_list")
			break
		var tx := _resolve_mat(sg0, int(gmat[gi]), pass_k) if sg0 >= 0 else 0
		if tx == 0 and is_water:
			tx = -1 # water surface with no usable texture
		if tx == 0:
			_stat("group_no_material")
		for bi in cnt:
			if lp - _base + 8 * bi + 8 > _n:
				break
			var bp := _u32(lp - _base + 8 * bi)
			var qw := _u16(lp - _base + 8 * bi + 4)
			var nv := _u16(lp - _base + 8 * bi + 6)
			# nv is a u16 and one block may hold many strips (trees, palms and billboards run to ~1700 vertices);
			# the decoder checks the real total below, so no upper limit is needed here.
			_stat("blocks")
			if not _ok(bp) or nv < 3:
				_stat("block_bad_ptr_or_tiny")
				continue
			var b := bp - _base
			var dec: Variant = _decode_batches(b, mini(b + qw * 16, _n))
			if dec == null:
				_stat("block_not_decodable")
				_stat("verts_in_undecodable_blocks", nv)
				continue
			var pos_batches: Array = dec[0]
			var uv_batches: Array = dec[1]
			var total := 0
			for pb in pos_batches:
				total += (pb as PackedVector3Array).size()
			if total != nv:
				_stat("block_vertex_count_mismatch")
				_stat("verts_in_mismatched_blocks", nv)
				continue
			_stat("blocks_decoded")
			blk_at[gi * 8192 + bi] = [verts.size(), nv]
			# every batch is its own strip: joining them would bridge parts of the mesh that never touch
			for li in pos_batches.size():
				var positions: PackedVector3Array = pos_batches[li]
				var vn := positions.size()
				var first := verts.size()
				verts.append_array(positions)
				var skip := PackedByteArray()
				skip.resize(vn)
				if uv_batches[li] != null:
					uvs.append_array(uv_batches[li][0])
					skip = uv_batches[li][1]
				else:
					var zero := PackedVector2Array()
					zero.resize(vn)
					uvs.append_array(zero)
					if adcs == null:
						adcs = _adc_streams(b, qw * 16)
					if li < (adcs as Array).size() and adcs[li] != null:
						var no: int = adcs[li][0]
						var st: int = adcs[li][1]
						if no + st * vn <= _n:
							for i in vn:
								skip[i] = _d[no + st * i] & 1
				for i in range(2, vn):
					if skip[i] != 0:
						_stat("tri_skipped_restart_flag")
						continue
					var a := i - 2
					var bb := i - 1
					if i % 2 == 1:
						a = i - 1
						bb = i - 2
					var pa := verts[first + a]
					var pb2 := verts[first + bb]
					var pc := verts[first + i]
					if pa == pb2 or pb2 == pc or pa == pc:
						_stat("tri_degenerate")
						continue
					tris.append(first + a)
					tris.append(first + bb)
					tris.append(first + i)
					tri_tex.append(tx)
	if tris.is_empty():
		_stat("mesh_no_triangles")
		_stat("mesh_no_triangles_groups", ngrp)
		if int(_stats.get("mesh_no_triangles", 0)) <= 8:
			print("CityFile: no triangles in mesh '", mesh_name, "' groups=", ngrp, " verts=", verts.size(), " placements=", (ent["mats"] as Array).size())
		return {}
	_stat("mesh_with_triangles")
	return {
		"name": mesh_name,
		"verts": verts, "uvs": uvs, "tris": tris, "tri_tex": tri_tex,
		"vidx": _read_vertex_index(mo, ngrp, blk_at, verts.size()),
		"instances": ent["mats"],
	}

## Per-vertex palette index of a mesh (a PackedByteArray), or an empty array when it has none.
## mesh+0x14 -> slot[0] -> per-group {counts, vectors} -> per-block vector of one byte per vertex. A block whose
## counts disagree with its geometry (or that did not decode) leaves 255.
func _read_vertex_index(mo: int, ngrp: int, blk_at: Dictionary, nverts: int) -> PackedByteArray:
	var empty := PackedByteArray()
	var pb := _u32(mo + 0x14)
	if _u16(mo + 10) == 0 or not _ok(pb):
		return empty
	var slot := _u32(pb - _base)
	if not _ok(slot):
		return empty
	var out := PackedByteArray()
	out.resize(nverts)
	out.fill(255)
	var got := false
	for gi in ngrp:
		var cva := _u32(slot - _base + 8 * gi)
		var vva := _u32(slot - _base + 8 * gi + 4)
		if not _ok(cva) or not _ok(vva):
			continue
		var nb := _u32(cva - _base)
		if nb > 4096:
			continue
		for j in nb:
			var at: Variant = blk_at.get(gi * 8192 + j)
			var cnt := _u32(cva - _base + 4 + 4 * j)
			var vp := _u32(vva - _base + 4 * j)
			if at == null or int(at[1]) != cnt or not _ok(vp) or vp - _base + cnt > _n:
				continue
			var first: int = at[0]
			for k in cnt:
				out[first + k] = _d[vp - _base + k]
			got = true
	return out if got else empty

## The city's 256-entry vertex colour palette (MapRoot+0x1290). Entries are RGB floats 0..1; empty if out of range.
func _read_palette() -> PackedVector3Array:
	var out := PackedVector3Array()
	var o := 0x80 + 0x1290
	if o + 4 * 1024 > _n:
		return out
	for i in 256:
		out.append(Vector3(_f32(o + 16 * i), _f32(o + 16 * i + 4), _f32(o + 16 * i + 8)))
	return out

# ============================================================================ VIF packets

## Bytes of source data an UNPACK consumes (padded to 4). Handles STCYCL fill writes (wl > cl: only the first cl rows
## of each cycle read data) and masked unpacks (only fields whose mask bits are 00 read data).
@warning_ignore("integer_division")
static func _unpack_size(cmd: int, num: int, mask: int, cl: int, wl: int) -> int:
	var n := num if num != 0 else 256
	var cols := ((cmd >> 2) & 3) + 1
	var vl := cmd & 3
	if vl == 3: # V4-5
		return (n * 2 + 3) & ~3
	var bits := 32
	if vl == 1:
		bits = 16
	elif vl == 2:
		bits = 8
	var total := 0
	if (cmd & 0x10) != 0:
		for i in n:
			if wl > cl and (i % wl) >= cl:
				continue
			var j := mini(i % wl, 3)
			for k in cols:
				if ((mask >> (8 * j + 2 * k)) & 3) == 0:
					total += 1
	else:
		var rows := n
		if wl > cl:
			rows = (n / wl) * cl + mini(n % wl, cl)
		total = rows * cols
	return (((total * bits + 7) >> 3) + 3) & ~3

## One entry per short-packet chain of the block [start, end): [positions, uvs], both Arrays with one entry per chain.
## positions[i] is a PackedVector3Array of dequantised XYZ; uvs[i] is null or [PackedVector2Array (u, v), PackedByteArray
## (strip-restart flag)]: u and v are 12-bit fixed point so they can exceed 1 for tiled textures, and bit 0 of the 16-bit
## u is NOT texture data but the ADC flag: a set flag means "do not draw the triangle that ends at this vertex", which is
## how quads and separate pieces share one strip.
## Returns null when the block is not a plain position/UV block (the importer skips those too).
func _decode_batches(start: int, end: int) -> Variant:
	var pos_batches: Array = []
	var uv_batches: Array = []
	var uv_cur: Variant = null
	var current := PackedVector3Array()
	var have := false
	var base := 0
	var scale := 0.0
	var count := 0
	var rows := 0
	var row := [0, 0, 0]
	var mode := 0
	var cl := 1
	var wl := 1
	var mask := 0
	var off := start
	while off < end:
		if off + 4 > end:
			return null
		var cmd_off := off
		var word := _d.decode_u32(off)
		off += 4
		var cmd := (word >> 24) & 0x7F
		var num := (word >> 16) & 0xFF
		var imm := word & 0xFFFF
		var size := 0
		if cmd == 0 or cmd == 2 or cmd == 3 or cmd == 4 or cmd == 6 or cmd == 7 or cmd == 0x10 or cmd == 0x11 \
				or cmd == 0x13 or cmd == 0x14 or cmd == 0x15 or cmd == 0x17:
			pass
		elif cmd == 1: # STCYCL
			cl = (imm & 0xFF) if (imm & 0xFF) != 0 else 256
			wl = ((imm >> 8) & 0xFF) if ((imm >> 8) & 0xFF) != 0 else 256
		elif cmd == 5: # STMOD
			mode = imm & 3
		elif cmd == 0x20: # STMASK
			size = 4
			if off + 4 <= end:
				mask = _d.decode_u32(off)
		elif cmd == 0x30 or cmd == 0x31: # STROW / STCOL
			size = 16
		elif cmd == 0x4A: # MPG
			size = (num if num != 0 else 256) * 8
		elif cmd == 0x50 or cmd == 0x51: # DIRECT
			size = (imm if imm != 0 else 65536) * 16
		elif cmd >= 0x60 and cmd <= 0x7F: # UNPACK
			size = _unpack_size(cmd, num, mask, cl, wl)
		else:
			return null
		if off + size > end:
			return null
		var payload := off
		off += size

		var n := num if num != 0 else 256
		var fill := wl > cl
		# position chain header: V1-32 x2, scale + vertex count
		if cmd == 0x60 and n == 2 and (imm & 0x4000) != 0 and payload + 8 <= end:
			var sc := _d.decode_float(payload)
			var cn := _d.decode_u32(payload + 4)
			if is_finite(sc) and sc > 0.0 and sc <= 1.0 and cn > 0 and cn <= 255:
				if have:
					if rows != count:
						return null
					pos_batches.append(current)
					uv_batches.append(uv_cur if (uv_cur != null and (uv_cur[0] as PackedVector2Array).size() == count) else null)
				have = true
				base = imm & 0x3FF
				scale = sc
				count = cn
				current = PackedVector3Array()
				uv_cur = null
				rows = 0
				continue
		# UV stream at ITOP + 50, one entry per vertex. Two layouts exist:
		#   V2-16 (0x65): u, v
		#   V4-16 (0x6D): u0, v0, u1, v1 = two UV sets (dual-texture materials). Set 0 is the one used here; the
		#                 ADC flag is bit 0 of u0 (u1 never carries it).
		if have and (cmd == 0x65 or cmd == 0x6D) and not fill and n == count and (imm & 0x3FF) == ((base + 50) & 0x3FF):
			var uv_stride := 4 if cmd == 0x65 else 8
			var uv := PackedVector2Array()
			var adc := PackedByteArray()
			uv.resize(count)
			adc.resize(count)
			for r in count:
				# SIGNED 16-bit: values below 0 are real (e.g. v = -332). Read unsigned they become ~15.9 and the texture
				# repeats ~16 times across any triangle that also has a vertex near 1.0.
				var u16 := _d.decode_s16(payload + uv_stride * r)
				var v16 := _d.decode_s16(payload + uv_stride * r + 2)
				uv[r] = Vector2(float(u16 & ~1) / 4096.0, float(v16) / 4096.0)
				adc[r] = u16 & 1
			uv_cur = [uv, adc]
			continue
		if cmd == 0x30:
			row = [_d.decode_s32(payload), _d.decode_s32(payload + 4), _d.decode_s32(payload + 8)]
			continue
		if not have or not _is_position(cmd, imm, n, base, count):
			continue
		if (cmd & 0x10) != 0 or fill:
			return null # masked / fill-written positions are not understood
		var last := [0, 0, 0]
		if cmd == 0x68: # V3-32
			for r in n:
				var x := _d.decode_s32(payload + 12 * r)
				var y := _d.decode_s32(payload + 12 * r + 4)
				var z := _d.decode_s32(payload + 12 * r + 8)
				current.append(Vector3(x, y, z) * scale)
				last = [x, y, z]
		elif cmd == 0x69: # V3-16
			for r in n:
				var x := _d.decode_s16(payload + 6 * r)
				var y := _d.decode_s16(payload + 6 * r + 2)
				var z := _d.decode_s16(payload + 6 * r + 4)
				current.append(Vector3(x, y, z) * scale)
				last = [x, y, z]
		elif cmd == 0x6A: # V3-8, raw (mode 0) or as deltas from the previous vertex (mode 2)
			if mode != 0 and mode != 2:
				return null
			var prev: Array = row
			for r in n:
				var x := _d.decode_s8(payload + 3 * r)
				var y := _d.decode_s8(payload + 3 * r + 1)
				var z := _d.decode_s8(payload + 3 * r + 2)
				if mode == 2:
					x += int(prev[0])
					y += int(prev[1])
					z += int(prev[2])
				prev = [x, y, z]
				current.append(Vector3(x, y, z) * scale)
			last = prev
		else:
			return null
		rows += n
		if mode == 2:
			row = last
	if have:
		if rows != count:
			return null
		pos_batches.append(current)
		uv_batches.append(uv_cur if (uv_cur != null and (uv_cur[0] as PackedVector2Array).size() == count) else null)
	if pos_batches.is_empty():
		return null
	return [pos_batches, uv_batches]

## An UNPACK that writes the position stream of the current chain: V3, inside [base + 0x62, + count).
static func _is_position(cmd: int, imm: int, n: int, base: int, count: int) -> bool:
	if cmd < 0x60 or cmd > 0x7F:
		return false
	if (((cmd & ~0x10) >> 2) & 3) + 1 != 3:
		return false
	var start := (base + 0x62) & 0x3FF
	var addr := imm & 0x3FF
	return addr >= start and addr < start + count and addr + n <= start + count

## UNPACK formats the strip-restart walk knows: command (without the mask bit) -> [components, bits per component].
const _WALK_FORMATS := {
	0x60: [1, 32], 0x61: [1, 16], 0x62: [1, 8],
	0x64: [2, 32], 0x65: [2, 16], 0x66: [2, 8],
	0x68: [3, 32], 0x69: [3, 16], 0x6A: [3, 8],
	0x6C: [4, 32], 0x6D: [4, 16], 0x6E: [4, 8], 0x6F: [4, 5],
}

## Source-data size of a plain or masked UNPACK as the strip-restart walk counts it.
static func _walk_size(cmd: int, num: int, mask: int, cl: int) -> int:
	var fmt: Array = _WALK_FORMATS[cmd & 0x6F]
	var comps: int = fmt[0]
	var bits: int = fmt[1]
	var n := num if num != 0 else 256
	var total := 0
	if (cmd & 0x10) == 0:
		total = n * comps
	else:
		var rws := cl if cl != 0 else 1
		var per: Array = []
		for ci in mini(rws, 4):
			var cnt := 0
			for k in comps:
				if ((mask >> (8 * ci + 2 * k)) & 3) == 0:
					cnt += 1
			per.append(cnt)
		for k in n:
			total += int(per[k % per.size()])
	return ((((total * bits + 7) >> 3) + 3) >> 2) << 2

## Fallback for a chain without a UV stream: the strip-restart (ADC) flags live in the normal stream, one entry per
## vertex at relative address 2. Array with one entry per MSCAL: null or [data offset, stride].
func _adc_streams(base: int, size: int) -> Array:
	var end := mini(base + size, _n)
	var q := base + 0x0C
	var mask := 0
	var cl := 1
	var itop := -1
	var out: Array = []
	var pend: Array = [] ## [relative address, cmd, data offset]
	while q < end - 3:
		var cmd := _byte(q + 3)
		var num := _byte(q + 2)
		var imm := _byte(q) | (_byte(q + 1) << 8)
		if cmd == 0x20:
			mask = _u32(q + 4)
			q += 8
			continue
		if cmd == 0x30 or cmd == 0x31:
			q += 20
			continue
		if cmd == 0x01:
			cl = imm & 0xFF
			q += 4
			continue
		if cmd == 0x04:
			itop = imm
			q += 4
			continue
		if cmd == 0x14 or cmd == 0x15 or cmd == 0x17:
			if not pend.is_empty():
				out.append(_pick_adc(pend, itop))
			pend = []
			q += 4
			continue
		if (cmd & 0x60) == 0x60 and _WALK_FORMATS.has(cmd & 0x6F):
			var sz := _walk_size(cmd, num, mask, cl)
			if q + 4 + sz > end:
				return []
			pend.append([imm & 0x3FFF, cmd, q + 4])
			q += 4 + sz
			continue
		q += 4
	if not pend.is_empty():
		out.append(_pick_adc(pend, itop))
	return out

func _pick_adc(pend: Array, itop: int) -> Variant:
	for p in pend:
		var rel: int = int(p[0]) - itop if itop >= 0 else int(p[0])
		var c: int = int(p[1]) & 0x6F
		if rel == 2 and (c == 0x6A or c == 0x6E):
			return [int(p[2]), 3 if c == 0x6A else 4]
	return null

# ============================================================================ building

func _shader_res() -> Shader:
	if _shader == null:
		_shader = load("res://resources/shaders/city_map.gdshader")
	return _shader

@warning_ignore("integer_division")
## Bake every placement into world space and group the triangles by material: one surface per material.
func _build(meshes: Array, palette: PackedVector3Array) -> CityMap:
	var surfaces := {} ## material key (matdef id, -1 water, 0 untextured) -> Surf
	var instances := 0
	var textured := 0
	for m in meshes:
		if cancel:
			_error = "cancelled"
			return null
		var verts: PackedVector3Array = m["verts"]
		var uvs: PackedVector2Array = m["uvs"]
		var tris: PackedInt32Array = m["tris"]
		var tri_tex: PackedInt32Array = m["tri_tex"]
		var cols := _vertex_colors(m["vidx"], verts.size(), palette)
		var xforms: Array = m["instances"]
		instances += xforms.size()

		# triangles of this mesh by material
		var groups := {} ## material -> Local
		for t in tri_tex.size():
			var tx := tri_tex[t]
			var g: Local = groups.get(tx)
			if g == null:
				g = Local.new()
				groups[tx] = g
			g.src.append(tris[3 * t])
			g.src.append(tris[3 * t + 1])
			g.src.append(tris[3 * t + 2])
			if tx > 0:
				textured += xforms.size()
		for tx in groups:
			var g: Local = groups[tx]
			# only the vertices this material uses, renumbered
			var remap := PackedInt32Array()
			remap.resize(verts.size())
			remap.fill(-1)
			g.idx.resize(g.src.size())
			for i in g.src.size():
				var vi := g.src[i]
				var r := remap[vi]
				if r < 0:
					r = g.pos.size()
					remap[vi] = r
					g.pos.append(verts[vi])
					g.uv.append(uvs[vi])
					g.col.append(cols[vi])
				g.idx[i] = r
			var s: Surf = surfaces.get(tx)
			if s == null:
				s = Surf.new()
				surfaces[tx] = s
			var n_idx := g.idx.size()
			for xf in xforms:
				var voff := s.pos.size()
				s.pos.append_array((xf as Transform3D) * g.pos)
				s.uv.append_array(g.uv)
				s.col.append_array(g.col)
				var o := s.idx.size()
				s.idx.resize(o + n_idx)
				for i in n_idx:
					s.idx[o + i] = g.idx[i] + voff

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
	map.mesh_count = meshes.size()
	map.instance_count = instances
	map.textured_triangles = textured
	return map

## Per-vertex colour from the mesh's palette indices: palette * VCOL_GAIN, stored halved (see VCOL_STORE). White
## (untinted) where the mesh has no indices or the file has no palette.
func _vertex_colors(vidx: PackedByteArray, nverts: int, palette: PackedVector3Array) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(nverts)
	var white := Color(VCOL_STORE, VCOL_STORE, VCOL_STORE, 1.0)
	if vidx.size() != nverts or palette.size() < 256:
		out.fill(white)
		return out
	var table := PackedColorArray()
	table.resize(256)
	for i in 256:
		var p := palette[i] * VCOL_GAIN * VCOL_STORE
		table[i] = Color(clampf(p.x, 0.0, 1.0), clampf(p.y, 0.0, 1.0), clampf(p.z, 0.0, 1.0), 1.0)
	for i in nverts:
		out[i] = table[vidx[i]]
	return out

## Material of a surface: a matdef id (>= 1), -1 water, 0 untextured.
func _material(key: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader_res()
	if key == -1:
		m.set_shader_parameter("kind", KIND_WATER)
		return m
	if key <= 0 or key > _matdefs.size():
		m.set_shader_parameter("kind", KIND_UNTEXTURED)
		return m
	var md: Dictionary = _matdefs[key - 1]
	var kind: int = _KIND_NAMES.find(md["kind"])
	var rgba: Array = md["rgba"]
	var tex: Array = _texture(int(md["tid"]))
	var has_alpha: bool = tex[1] and bool(md.get("cut", true))
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("tex0", tex[0])
	if kind == KIND_ROAD:
		has_alpha = false # the lane markings' alpha is a blend factor over the asphalt, not a cut-out
	if tex[3] and kind == KIND_PLAIN:
		# Ground / asphalt tiles: the game draws them dark, but the embedded thumbnail is a pale base layer.
		m.set_shader_parameter("base_mul", Vector3(0.30, 0.30, 0.32))
	if kind == KIND_TINT and rgba.size() >= 4:
		m.set_shader_parameter("tint_rgba", Color(rgba[0] / 255.0, rgba[1] / 255.0, rgba[2] / 255.0, rgba[3] / 255.0))
		if rgba[3] < 255.0:
			has_alpha = true
	if kind == KIND_WINDOW and rgba.size() >= 4:
		m.set_shader_parameter("tint_rgba", Color(rgba[0] / 255.0, rgba[1] / 255.0, rgba[2] / 255.0, 1.0))
		if int(md["tid1"]) != 0:
			m.set_shader_parameter("tex1", (_texture(int(md["tid1"])))[0])
	m.set_shader_parameter("use_alpha", has_alpha)
	return m

## [ImageTexture, has_alpha, soft_alpha, zero_alpha] of a 16x16 thumbnail. An all-zero alpha channel means the shader
## ignores alpha (ground tiles etc.); keeping it would make the mesh invisible, so it is set to opaque.
func _texture(tid: int) -> Array:
	if _tex_images.has(tid):
		return _tex_images[tid]
	if _ppf != null and _tid_obj.has(tid):
		var dec: Variant = _ppf.decode(int(_tid_obj[tid]))
		if dec != null:
			var pimg: Image = dec[0]
			pimg.generate_mipmaps()
			var pout := [ImageTexture.create_from_image(pimg), dec[1], dec[2], false]
			_tex_images[tid] = pout
			_stat("textures_from_ppf")
			return pout
		_stat("textures_ppf_decode_failed")
	if tid > _thumbs.size():
		_stat("textures_ppf_decode_failed_no_thumb")
		var grey := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		grey.fill(Color(0.6, 0.6, 0.6, 1.0))
		var gout := [ImageTexture.create_from_image(grey), false, false, false]
		_tex_images[tid] = gout
		return gout
	_stat("textures_from_thumbnail")
	var raw: PackedByteArray = (_thumbs[tid - 1] as PackedByteArray).duplicate()
	var max_a := 0
	for i in range(3, 1024, 4):
		max_a = maxi(max_a, raw[i])
	var zero := max_a == 0
	if zero:
		for i in range(3, 1024, 4):
			raw[i] = 255
	var has_alpha := false
	var soft := false
	for i in range(3, 1024, 4):
		var a := raw[i]
		if a < 255:
			has_alpha = true
			if a > 0:
				soft = true
	var img := Image.create_from_data(16, 16, false, Image.FORMAT_RGBA8, raw)
	img.generate_mipmaps()
	var out := [ImageTexture.create_from_image(img), has_alpha, soft, zero]
	_tex_images[tid] = out
	return out

## Triangles of one mesh that share a material (indices into the mesh's own vertices, then renumbered).
class Local extends RefCounted:
	var src := PackedInt32Array()
	var idx := PackedInt32Array()
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()

## Everything baked for one material (one mesh surface).
class Surf extends RefCounted:
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
