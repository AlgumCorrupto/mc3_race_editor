class_name PropPackSplitter
extends RefCounted
## Reads a city props pack `<city>_<time>_<weather>_props.pck` (port of split_props_pck.py).
##
## A single-prop pack (`PropTypeFile` / `PropMeshFile`) is a relocated memory image: u32 base address at 0,
## objects from 0x80, pointers are `value - base + 0x80`, the type object at 0x90 with its model pointer at +180
## and the type name at 0x210 (= type object + 0x180). A city props pack is ONE such image holding many type
## objects back to back (type object, name at +0x180, model at +0x1A0, group table, block lists, VIF blocks,
## next type...). A type object is recognised by a name `<x>_prop_<name>` at +0x180 whose model pointer (+180)
## lands just after the name.
##
## The Python tool copied each type's span into its own pack and relocated the pointers. The editor does not need
## that: the mesh of a type is decoded straight from the shared image (`PropMeshFile.load_mesh_at`), which gives the
## same triangles the relocated copy would. So a type here is only (name, type object offset, model offset, span);
## the image itself is shared by all of them (PackedByteArray is copy-on-write: no duplication).

const HDR := 0x80
const NAME_OFFSET := 0x180 ## name inside the type object
const MODEL_POINTER := 180 ## model pointer inside the type object (decimal, as in PropMeshFile)

## True for a file name of the form `<city>_<time>_<weather>_props.pck`.
static func is_props_file_name(file_name: String) -> bool:
	return file_name.to_lower().ends_with("_props.pck")

## `sd_midnight_rainy_` for `sd_midnight_rainy_props.pck` ("" when the name does not follow the pattern).
static func prefix_of(file_name: String) -> String:
	var base := file_name.get_file().get_basename()
	if base.to_lower().ends_with("_props"):
		return base.substr(0, base.length() - "props".length())
	return ""

## The prop types inside the image `d`: Array of
## { "name": String, "type": int (type object offset), "model": int (model offset), "start": int, "end": int }
## sorted by offset. `start`..`end` is the span of the type (type object up to the next type / its last VIF block).
static func find_types(d: PackedByteArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n := d.size()
	if n < HDR + 4:
		return out
	var base := d.decode_u32(0)
	var i := d.find(0x5F, HDR) # '_' ; names look like `[a-z]_prop_[a-z0-9_]+\0`
	while i >= 0 and i < n:
		var name_start := i - 1
		var end := -1
		if name_start >= 0 and _is_lower(d[name_start]) and i + 6 < n \
				and d[i + 1] == 0x70 and d[i + 2] == 0x72 and d[i + 3] == 0x6F and d[i + 4] == 0x70 and d[i + 5] == 0x5F:
			var k := i + 6
			while k < n and _is_name_char(d[k]):
				k += 1
			if k > i + 6 and k < n and d[k] == 0:
				end = k
		if end < 0:
			i = d.find(0x5F, i + 1)
			continue
		var t := name_start - NAME_OFFSET
		if t >= HDR and t + MODEL_POINTER + 4 <= n:
			var mo := _off(d, base, d.decode_u32(t + MODEL_POINTER), 24)
			if mo > 0 and mo > name_start and mo - name_start < 0x100:
				out.append({"name": d.slice(name_start, end).get_string_from_ascii(), "type": t, "model": mo})
		i = d.find(0x5F, end + 1)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["type"] < b["type"])
	for idx in out.size():
		var span := _span(d, base, out, idx)
		out[idx]["start"] = out[idx]["type"]
		out[idx]["end"] = span
	return out

## PropTypeFile of every type of a props pack file; empty when the file is unreadable or holds no type.
## `prefix` is the `<city>_<time>_<weather>_` part used to pick the packs of the open race.
static func read_file(path: String) -> Array[PropTypeFile]:
	var out: Array[PropTypeFile] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var d := f.get_buffer(f.get_length())
	f.close()
	var prefix := prefix_of(path)
	for t in find_types(d):
		out.append(PropTypeFile.from_image(path, prefix, t["name"], d, t["model"], t["start"], t["end"]))
	return out

## File offset of a pointer value, -1 when it is outside the image (or before the first object / leaves < `need` bytes).
static func _off(d: PackedByteArray, base: int, value: int, need: int) -> int:
	var o := value - base + HDR
	if value < base or o < HDR or o + need > d.size():
		return -1
	return o

## End of the span of type `idx` (python `split()`): after the last VIF block, snapped to the next type object when
## that is close (<= 0x400 bytes away); without decodable blocks, up to the next type (<= 0x4000) or 0x200 bytes.
static func _span(d: PackedByteArray, base: int, types: Array[Dictionary], idx: int) -> int:
	var t: int = types[idx]["type"]
	var nxt := -1
	if idx + 1 < types.size():
		nxt = types[idx + 1]["type"]
	var blocks := PropMeshFile.model_blocks(d, base, types[idx]["model"])
	var end: int
	if not blocks.is_empty():
		var bmax := 0
		for b in blocks:
			bmax = maxi(bmax, b.x + b.y)
		end = (bmax + 15) & ~15
		if nxt >= 0 and nxt >= end and nxt - end <= 0x400:
			end = nxt
	else:
		end = nxt if nxt >= 0 and nxt - t <= 0x4000 else t + 0x200
	return mini(end, d.size())

static func _is_lower(b: int) -> bool:
	return b >= 0x61 and b <= 0x7A

static func _is_name_char(b: int) -> bool:
	return _is_lower(b) or (b >= 0x30 and b <= 0x39) or b == 0x5F
