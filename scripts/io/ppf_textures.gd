class_name PpfTextures
extends RefCounted
## The real textures of a city. A city <name>.pck only carries 16x16 thumbnails; the actual PS2 textures are in the pair
## file <name>.ppf (pixels) while the .pck holds their descriptors. Port of D7R's mc3_extract_textures.py / textures.py.
##
## .ppf: "pf05", page count, page size; then one u32 per page (start sector | sector count << 20). A page is a heap
## snapshot: data starts ALLOC_HDR bytes after the address a texture object gives.
## Texture object (rmcTexturePS2) = first level descriptor (TEX0) at +16 minus 16: +72 holds one 12-byte location entry
## per mip level (pointer in the .pck | 0, offset in page, (dictionary << 23) | page). Palette follows the last level.
## Indices are GS-swizzled (8 bpp: PSMT8, 4 bpp: PSMT4); CLUT of 256 colours uses the CSM1 permutation; alpha is 0..128.
## Rows stay in file order (row 0 = v 0, which is also row 0 of a Godot Image), so UVs are used unchanged.
## Safe to use from a worker thread.

const ALLOC_HDR := 144
const SECTOR := 2048
const PCK_HDR := 0x80
const PPF_MAGIC := 0x35306670 ## "pf05"

# GS addressing tables (from the game's code, via D7R)
const BLOCK32: Array[int] = [
	0, 1, 4, 5, 16, 17, 20, 21, 2, 3, 6, 7, 18, 19, 22, 23, 8, 9, 12, 13, 24, 25, 28, 29, 10, 11, 14, 15, 26, 27, 30, 31,
]

const COLUMNWORD32: Array[int] = [
	0, 1, 4, 5, 8, 9, 12, 13, 2, 3, 6, 7, 10, 11, 14, 15,
]

const BLOCK4: Array[int] = [
	0, 2, 8, 10, 1, 3, 9, 11, 4, 6, 12, 14, 5, 7, 13, 15, 16, 18, 24, 26, 17, 19, 25, 27, 20, 22, 28, 30, 21, 23, 29, 31,
]

const COLUMNWORD4: Array[int] = [
	0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13,
	2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15,
	8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5,
	10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7,
	8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5,
	10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7,
	0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13, 0, 1, 4, 5, 8, 9, 12, 13,
	2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15, 2, 3, 6, 7, 10, 11, 14, 15,
]

const COLUMNBYTE4: Array[int] = [
	0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 2, 2, 2, 2, 2, 2, 4, 4, 4, 4, 4, 4, 4, 4, 6, 6, 6, 6, 6, 6, 6, 6,
	0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 2, 2, 2, 2, 2, 2, 4, 4, 4, 4, 4, 4, 4, 4, 6, 6, 6, 6, 6, 6, 6, 6,
	1, 1, 1, 1, 1, 1, 1, 1, 3, 3, 3, 3, 3, 3, 3, 3, 5, 5, 5, 5, 5, 5, 5, 5, 7, 7, 7, 7, 7, 7, 7, 7,
	1, 1, 1, 1, 1, 1, 1, 1, 3, 3, 3, 3, 3, 3, 3, 3, 5, 5, 5, 5, 5, 5, 5, 5, 7, 7, 7, 7, 7, 7, 7, 7,
]

var _pck := PackedByteArray()
var _ppf := PackedByteArray()
var _ptr_base := 0
var _pages: Array = [] ## [start byte, size in bytes] per page
var chains := {} ## texture object file offset -> Array[Dictionary] {off, psm, w, h, swizzled, size} (mip levels)
var _map8 := {} ## (w << 16 | h) -> PackedInt32Array: source byte of every pixel
var _map4 := {} ## (w << 16 | h) -> [PackedInt32Array source byte, PackedByteArray nibble]

## <name>.ppf next to <name>.pck (case-insensitive). When this variant has none, the .ppf of another variant of the
## same city (<city>_<time>_<weather>.ppf in the same folder) is used: the one with the same time of day first, then the
## same weather, then any, ties by name. "" if the city has no .ppf at all.
static func find_pair(pck_path: String) -> String:
	var dir := pck_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	var base := pck_path.get_file().get_basename().to_lower()
	var want := base + ".ppf"
	var files := DirAccess.get_files_at(dir)
	for f in files:
		if f.to_lower() == want:
			return dir.path_join(f)
	var parts := base.trim_suffix("_fog").split("_")
	if parts.size() < 3:
		return ""
	var best := ""
	var best_score := -1
	var sorted_files := Array(files)
	sorted_files.sort()
	for f: String in sorted_files:
		var lf := f.to_lower()
		if not lf.ends_with(".ppf") or not lf.begins_with(parts[0] + "_"):
			continue
		var p := lf.get_basename().trim_suffix("_fog").split("_")
		if p.size() < 3:
			continue
		var score := (2 if p[1] == parts[1] else 0) + (1 if p[2] == parts[2] else 0)
		if score > best_score:
			best_score = score
			best = f
	return dir.path_join(best) if best != "" else ""

## Read the .ppf and index the texture descriptors of `pck` (the city file's bytes). false = unusable pair.
## An empty `ppf_path` indexes the .pck alone: only the textures stored inside it (sky strips etc.) can be decoded.
func load_pair(pck: PackedByteArray, ppf_path: String) -> bool:
	_pck = pck
	_ptr_base = _pck.decode_u32(0)
	_pages.clear()
	_ppf = PackedByteArray()
	if ppf_path != "":
		_ppf = FileAccess.get_file_as_bytes(ppf_path)
		if _ppf.size() < 64 or _ppf.decode_u32(0) != PPF_MAGIC:
			_ppf = PackedByteArray()
			return false
		var count := _ppf.decode_u32(4)
		for i in count:
			if 12 + 4 * i + 4 > _ppf.size():
				break
			var v := _ppf.decode_u32(12 + 4 * i)
			_pages.append([(v & 0x7FFFF) * SECTOR, (v >> 20) * SECTOR])
	_collect_descriptors()
	return not chains.is_empty()

func release() -> void:
	_pck = PackedByteArray()
	_ppf = PackedByteArray()
	_map8.clear()
	_map4.clear()

func has_chain(obj: int) -> bool:
	return chains.has(obj)

static func _log2sh(v: int) -> int:
	var n := 0
	v >>= 1
	while v != 0:
		v >>= 1
		n += 1
	return n

## Texture descriptors (TEX0 words with a plausible PSM/size, checked against the upload rectangle two words before)
## grouped into mip chains (descriptors 16 bytes apart).
func _collect_descriptors() -> void:
	chains.clear()
	var words := _pck.slice(0, (_pck.size() >> 2) << 2).to_int32_array()
	var recs: Array = []
	for i in range(2, words.size() - 2):
		var lo: int = words[i] & 0xFFFFFFFF
		var psm := (lo >> 20) & 0x3F
		if psm != 19 and psm != 20:
			continue
		var tbw := (lo >> 14) & 0x3F
		var tw := (lo >> 26) & 0xF
		if tbw == 0 or tbw > 16 or tw < 3 or tw > 10:
			continue
		var hi: int = words[i + 1] & 0xFFFFFFFF
		var th := ((lo >> 30) & 3) | ((hi & 3) << 2)
		if th < 3 or th > 10:
			continue
		var w := 1 << tw
		var h := 1 << th
		if tbw != maxi(1, w >> 6):
			continue
		var q0: int = words[i - 2] & 0xFFFFFFFF
		var aw := q0 & 0x1F
		var ah := (q0 >> 5) & 0x1F
		var ow: int
		var oh: int
		if psm == 19:
			ow = w >> 1
			oh = h >> 1
		elif w == h:
			ow = h >> 1
			oh = h >> 2
		else:
			ow = w >> 2
			oh = h >> 1
		var conv := aw == _log2sh(ow) and ah == _log2sh(oh)
		var lin := aw == _log2sh(w) and ah == _log2sh(h)
		if not (conv or lin):
			continue # false positive
		recs.append({"off": 4 * i, "psm": psm, "w": w, "h": h, "swizzled": conv, "size": (w * h) if psm == 19 else (w * h) >> 1})
	var cur: Array = []
	for r in recs:
		if not cur.is_empty() and int(r["off"]) - int((cur[cur.size() - 1] as Dictionary)["off"]) != 16:
			chains[int((cur[0] as Dictionary)["off"]) - 16] = cur
			cur = []
		cur.append(r)
	if not cur.is_empty():
		chains[int((cur[0] as Dictionary)["off"]) - 16] = cur

## Where each mip level's pixels are: Array of [0 = .pck | 1 = .ppf, byte address]; empty if the object is unusable.
func _locate(chain: Array) -> Array:
	var obj := int((chain[0] as Dictionary)["off"]) - 16
	var out: Array = []
	if obj < 0 or obj + 72 + 12 * chain.size() > _pck.size() or _pck[obj + 4] != 0:
		return out
	for k in chain.size():
		var e := obj + 72 + 12 * k
		var ptr := _pck.decode_u32(e)
		var off := _pck.decode_u32(e + 4)
		var ref := _pck.decode_u32(e + 8)
		if (ref >> 23) != 0:
			var pidx := ref & 0x7FFFFF
			if _pages.is_empty() or pidx >= _pages.size() or off > 0x11000:
				return []
			out.append([1, int((_pages[pidx] as Array)[0]) + off + ALLOC_HDR])
		elif ptr >= _ptr_base and ptr < _ptr_base + 0x2000000:
			out.append([0, ptr - _ptr_base + PCK_HDR + ALLOC_HDR])
		else:
			return []
	return out

static func _alpha_ok(buf: PackedByteArray, a: int, sz: int) -> bool:
	if a < 0 or a + sz > buf.size():
		return false
	for k in range(a + 3, a + sz, 4):
		if buf[k] > 0x80:
			return false
	return true

## [Image (RGBA8), has_alpha, soft_alpha] of a texture object, or null when its pixels cannot be located.
## Follows mc3_extract_textures.extract (base mip level only): palette after the last level (alpha 0..128 -> *2; an all-zero
## alpha channel is an unused byte, so opaque), CSM1 permutation for 256 colours. When there is no usable palette the raw
## indices are returned as a grey image, like the Python extractor's idx_*.png.
func decode(obj: int) -> Variant:
	var chain: Array = chains.get(obj, [])
	if chain.is_empty():
		return null
	var locs := _locate(chain)
	if locs.is_empty():
		return null
	var last: Dictionary = chain[chain.size() - 1]
	var lloc: Array = locs[locs.size() - 1]
	var lbuf: PackedByteArray = _pck if int(lloc[0]) == 0 else _ppf
	var ncol := 256 if int(last["psm"]) == 19 else 16
	var palsz := ncol * 4
	var pa := int(lloc[1]) + int(last["size"])
	var pal_at := -1
	for cand in [pa, pa + ALLOC_HDR]:
		if _alpha_ok(lbuf, cand, palsz):
			pal_at = cand
			break
	var pal := PackedByteArray()
	if pal_at >= 0:
		pal = lbuf.slice(pal_at, pal_at + palsz)
		if ncol == 256:
			pal = _csm1(pal)
		var max_a := 0
		for i in ncol:
			var a := mini(255, int(pal[4 * i + 3]) * 2)
			pal[4 * i + 3] = a
			max_a = maxi(max_a, a)
		if max_a == 0:
			for i in ncol:
				pal[4 * i + 3] = 255 # an unused alpha byte, not a cut-out
	var lvl: Dictionary = chain[0]
	var loc: Array = locs[0]
	var src: PackedByteArray = _pck if int(loc[0]) == 0 else _ppf
	var at := int(loc[1])
	var w: int = lvl["w"]
	var h: int = lvl["h"]
	var size: int = lvl["size"]
	if at < 0 or at + size > src.size():
		return null
	var idx := _indices(src.slice(at, at + size), w, h, int(lvl["psm"]), bool(lvl["swizzled"]))
	var n := w * h
	var out := PackedByteArray()
	out.resize(n * 4)
	var usable := pal_at >= 0
	if usable:
		for i in n:
			if int(idx[i]) >= ncol:
				usable = false
				break
	if not usable:
		for i in n:
			var g: int = idx[i]
			out[4 * i] = g
			out[4 * i + 1] = g
			out[4 * i + 2] = g
			out[4 * i + 3] = 255
		return [Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out), false, false]
	var has_alpha := false
	var soft := false
	for i in n:
		var p: int = int(idx[i]) * 4
		var o := i * 4
		out[o] = pal[p]
		out[o + 1] = pal[p + 1]
		out[o + 2] = pal[p + 2]
		var al: int = pal[p + 3]
		out[o + 3] = al
		if al < 255:
			has_alpha = true
			if al > 0:
				soft = true
	return [Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, out), has_alpha, soft]

## CSM1 permutation of a 256-colour CLUT (bits 3 and 4 of the index swapped).
static func _csm1(pal: PackedByteArray) -> PackedByteArray:
	var out := pal.duplicate()
	for i in 256:
		var j := (i & ~0x18) | ((i >> 1) & 8) | ((i << 1) & 0x10)
		for c in 4:
			out[4 * j + c] = pal[4 * i + c]
	return out

## One palette index per pixel, rows in file order.
func _indices(chunk: PackedByteArray, w: int, h: int, psm: int, swizzled: bool) -> PackedByteArray:
	var n := w * h
	var px := PackedByteArray()
	px.resize(n)
	if not swizzled:
		if psm == 19:
			for i in mini(n, chunk.size()):
				px[i] = chunk[i]
		else:
			for k in mini(n >> 1, chunk.size()):
				var b: int = chunk[k]
				px[2 * k] = b & 0xF
				px[2 * k + 1] = b >> 4
		return px
	if psm == 19:
		var map: PackedInt32Array = _get_map8(w, h)
		for i in n:
			px[i] = chunk[map[i]]
		return px
	var m4: Array = _get_map4(w, h)
	var bpos: PackedInt32Array = m4[0]
	var nib: PackedByteArray = m4[1]
	var dlen := mini(n >> 1, chunk.size())
	for i in n:
		var bp := bpos[i]
		if bp < 0 or bp >= dlen:
			px[i] = 0
			continue
		var b: int = chunk[bp]
		px[i] = (b >> 4) if nib[i] == 1 else (b & 0xF)
	return px

func _get_map8(w: int, h: int) -> PackedInt32Array:
	var key := (w << 16) | h
	if _map8.has(key):
		return _map8[key]
	var map := PackedInt32Array()
	map.resize(w * h)
	var last := w * h - 1
	for y in h:
		var py := (((y & ~3) >> 1) + (y & 1)) & 7
		var ss := (((y + 2) >> 2) & 1) * 4
		var yb := (y & ~0xF) * w
		var ybn := (y >> 1) & 1
		for x in w:
			var bl := yb + (x & ~0xF) * 2
			var cl := py * w * 2 + ((x + ss) & 7) * 4
			var bn := ybn + ((x >> 2) & 2)
			map[y * w + x] = clampi(bl + cl + bn, 0, last)
	_map8[key] = map
	return map

static func _gs_word32(x: int, y: int, dbw: int) -> int:
	var v17 := y >> 5
	var v18 := y - 32 * v17
	var v21 := x >> 6
	var v23 := x - (v21 << 6)
	var v22 := 8 * (v18 >> 3)
	return (16 * ((v18 - v22) >> 1) + (BLOCK32[(v23 >> 3) + v22] << 6)
			+ ((v21 + v17 * dbw) << 11)
			+ COLUMNWORD32[8 * ((v18 - v22) & 1) + v23 - 8 * (v23 >> 3)])

func _get_map4(w: int, h: int) -> Array:
	var key := (w << 16) | h
	if _map4.has(key):
		return _map4[key]
	var dbw4 := maxi(1, (w + 63) >> 6)
	var ow: int
	var oh: int
	if w == h:
		ow = h >> 1
		oh = h >> 2
	else:
		ow = w >> 2
		oh = h >> 1
	ow = maxi(1, ow)
	oh = maxi(1, oh)
	var dbw32 := maxi(1, (ow + 63) >> 6)
	var rev := {}
	for y32 in oh:
		for x32 in ow:
			rev[_gs_word32(x32, y32, dbw32)] = y32 * ow + x32
	var bpos := PackedInt32Array()
	bpos.resize(w * h)
	bpos.fill(-1)
	var nib := PackedByteArray()
	nib.resize(w * h)
	for y in h:
		var v16 := y >> 7
		var v17 := v16 * (dbw4 >> 1)
		var v18 := y - (v16 << 7)
		var v21 := v18 >> 4
		var v23 := v18 - 16 * v21
		var v27 := v23 >> 2
		for x in w:
			var v22 := x >> 7
			var v24 := x - (v22 << 7)
			var v28 := v24 >> 5
			var v29 := v24 - 32 * v28 + 32 * (v23 - 4 * v27)
			var word: int = (16 * v27 + (BLOCK4[4 * v21 + v28] << 6) + ((v22 + v17) << 11) + COLUMNWORD4[128 * (v27 & 1) + v29])
			var v32: int = COLUMNBYTE4[v29]
			var gsb := 4 * word + (v32 >> 1)
			var nn: Variant = rev.get(gsb >> 2)
			if nn != null:
				bpos[y * w + x] = 4 * int(nn) + (gsb & 3)
				nib[y * w + x] = v32 & 1
	var out := [bpos, nib]
	_map4[key] = out
	return out
