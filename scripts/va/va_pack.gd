class_name VaPack
extends RefCounted
## PROVISIONAL (see docs/VA_PROVISIONAL.md; everything under scripts/va/ goes away together).
##
## Reader for a city's ambient vehicle container, `<city>_traffic.pck` (ASSETS/resources/city/ in the game):
## it packs every traffic vehicle ("va_civic_sh", "va_deliverytruck_a", ...) of the city. Layout, from
## mc3_traffic.py (mc3-znx-tools) -- NOT checked against a real file by this port (none was available):
##   file: u32 base address at 0; pointers are `value - base + 0x80` (same as the prop packs).
##   0xB0  vehicle directory: u32 -> list of vehicle objects, u16 count (+4), u32 -> name table (+8)
##         name table: 104 bytes per entry, the NUL-terminated name at +4
##   vehicle object +0x2A4 -> root;  root +0x10 -> mesh group (u16 count at +2, u32 -> array of piece pointers at +8)
##   root +0x68 -> skeleton header (u16 node count, tag 0x00010039 at +4, u32 -> nodes at +8); nodes are 68 bytes:
##         f32 x,y,z anchor at +0, u32 name pointer at +0x0C, u32 parent pointer at +0x1C, u16 bone id at +0x38
##   piece: same structure as a standalone mesh: u16 piece id at +6 (= a bone id of the skeleton: 0 = body
##         at "vroot", whl0..3 = wheels, "shadow"), u32 group count at +8, u32 -> block table at +0x10. That is
##         the layout of a prop model, so the geometry is decoded by PropMeshFile's VIF reader.
## Not decoded: UVs, vertex colours, textures, LODs, materials. Vehicles are drawn flat shaded in one colour.

const DIR_OFF := 0xB0
const DIR_NAME_STRIDE := 104
const DIR_NAME_AT := 4
const VEH_ROOT_AT := 0x2A4
const ROOT_MESHGROUP_AT := 0x10
const ROOT_SKEL_AT := 0x68
const MG_COUNT_AT := 2
const MG_ARRAY_AT := 8
const PIECE_ID_OFF := 0x06
const SKEL_TAG := 0x00010039
const SKEL_NODE_STRIDE := 68
const SKEL_NAME_AT := 0x0C
const SKEL_PARENT_AT := 0x1C
const SKEL_ID_AT := 0x38
const MAX_ANCHOR := 200.0 ## an anchor further than this from the origin is taken as garbage and ignored

## How wheel pieces are placed on the body (the layout of the skeleton is unverified, so it is switchable).
enum Wheels { NONE, ANCHOR, ANCHOR_SUM }

## Why the last load_file() returned null.
static var last_error: String = ""

var path: String = ""
var data := PackedByteArray()
var base: int = 0
## One Dictionary per vehicle: { "name": String, "pieces": Array[Dictionary] } with the pieces
## { "offset": int (file offset), "bone_id": int, "bone": String, "kind": "body"|"wheel"|"shadow"|"part",
##   "anchor": Vector3 (the node's own), "anchor_sum": Vector3 (summed along its parents) }.
var vehicles: Array = []
var _models: Dictionary = {} ## "<vehicle>|<wheel mode>" -> Model (null = no geometry)

## What a vehicle looks like: one mesh, one surface per piece (`kinds[i]` is that surface's piece kind).
class Model:
	extends RefCounted
	var mesh: ArrayMesh
	var kinds := PackedStringArray()
	var bounds := AABB()
	var is_loose := false ## read from a loose vehicle folder (VaLoose): already faces +Z, needs no VaLibrary.yaw_deg

static func load_file(file_path: String) -> VaPack:
	last_error = ""
	var d := FileAccess.get_file_as_bytes(file_path)
	if d.size() < DIR_OFF + 12:
		last_error = "%s is empty or too small to be a traffic pack" % file_path.get_file()
		return null
	var pack := VaPack.new()
	pack.path = file_path
	pack.data = d
	pack.base = d.decode_u32(0)
	pack._read_directory()
	if pack.vehicles.is_empty():
		last_error = "%s has no vehicle directory in the expected layout" % file_path.get_file()
		return null
	return pack

func vehicle_names() -> PackedStringArray:
	var out := PackedStringArray()
	for v in vehicles:
		out.append(v["name"])
	return out

func find_vehicle(vehicle_name: String) -> Dictionary:
	for v in vehicles:
		if v["name"] == vehicle_name:
			return v
	return {}

## File offset of a pointer value, or -1 when it falls outside the file or leaves no room for `need` bytes.
func ptr(value: int, need: int = 4) -> int:
	var o := value - base + 0x80
	if value < base or o < 0 or o + need > data.size():
		return -1
	return o

func _cstr(offset: int, max_len: int) -> String:
	var end := offset
	var limit := mini(offset + max_len, data.size())
	while end < limit and data[end] != 0:
		end += 1
	return data.slice(offset, end).get_string_from_ascii()

func _read_directory() -> void:
	var list := ptr(data.decode_u32(DIR_OFF), 4)
	var count := data.decode_u16(DIR_OFF + 4)
	var names := ptr(data.decode_u32(DIR_OFF + 8), DIR_NAME_STRIDE)
	if list < 0 or names < 0 or count < 1 or count > 256:
		return
	for i in count:
		if list + 4 * i + 4 > data.size():
			break
		var obj := ptr(data.decode_u32(list + 4 * i), VEH_ROOT_AT + 4)
		if obj < 0:
			continue # no meshes: the game loads this one from an external file
		var root := ptr(data.decode_u32(obj + VEH_ROOT_AT), ROOT_SKEL_AT + 4)
		if root < 0:
			continue
		var group := ptr(data.decode_u32(root + ROOT_MESHGROUP_AT), MG_ARRAY_AT + 4)
		if group < 0:
			continue
		var cnt := data.decode_u16(group + MG_COUNT_AT)
		var arr := ptr(data.decode_u32(group + MG_ARRAY_AT), 4 * cnt)
		if arr < 0 or cnt < 1 or cnt > 256:
			continue
		var name_at := names + i * DIR_NAME_STRIDE + DIR_NAME_AT
		if name_at >= data.size():
			continue
		var vname := _cstr(name_at, 60)
		if vname == "":
			continue
		var bones := _skeleton(root)
		var pieces: Array = []
		for k in cnt:
			var piece := ptr(data.decode_u32(arr + 4 * k), 0x20)
			if piece < 0:
				continue
			var pid := data.decode_u16(piece + PIECE_ID_OFF)
			var bone: Dictionary = bones.get(pid, {})
			var bone_name: String = bone.get("name", "")
			pieces.append({
				"offset": piece, "bone_id": pid, "bone": bone_name, "kind": _kind(pid, bone_name),
				"anchor": bone.get("anchor", Vector3.ZERO), "anchor_sum": bone.get("anchor_sum", Vector3.ZERO),
			})
		if not pieces.is_empty():
			vehicles.append({"name": vname, "pieces": pieces})

static func _kind(bone_id: int, bone_name: String) -> String:
	var n := bone_name.to_lower()
	if n.begins_with("whl"):
		return "wheel"
	if n.begins_with("shadow"):
		return "shadow"
	if bone_id == 0 or n.begins_with("vroot"):
		return "body"
	return "part"

## { bone id: { "name", "anchor", "anchor_sum" } } of the skeleton hanging off a vehicle root (empty when it
## is not in the expected layout).
@warning_ignore("integer_division")
func _skeleton(root: int) -> Dictionary:
	var out := {}
	var hdr := ptr(data.decode_u32(root + ROOT_SKEL_AT), 12)
	if hdr < 0 or data.decode_u32(hdr + 4) != SKEL_TAG:
		return out
	var cnt := data.decode_u16(hdr)
	var arr := ptr(data.decode_u32(hdr + 8), 0)
	if arr < 0 or cnt < 1 or cnt > 256 or arr + cnt * SKEL_NODE_STRIDE > data.size():
		return out
	var local: Array[Vector3] = []
	var parent := PackedInt32Array()
	for k in cnt:
		var o := arr + k * SKEL_NODE_STRIDE
		var a := Vector3(data.decode_float(o), data.decode_float(o + 4), data.decode_float(o + 8))
		if not (is_finite(a.x) and is_finite(a.y) and is_finite(a.z)) or a.length() > MAX_ANCHOR:
			a = Vector3.ZERO
		local.append(a)
		var po := ptr(data.decode_u32(o + SKEL_PARENT_AT), 0)
		var pi := -1
		if po >= arr and (po - arr) % SKEL_NODE_STRIDE == 0 and (po - arr) / SKEL_NODE_STRIDE < cnt:
			pi = (po - arr) / SKEL_NODE_STRIDE
		parent.append(pi)
	for k in cnt:
		var o := arr + k * SKEL_NODE_STRIDE
		var sum := local[k]
		var p := parent[k]
		var guard := 0
		while p >= 0 and guard < 16:
			sum += local[p]
			p = parent[p]
			guard += 1
		var name_at := ptr(data.decode_u32(o + SKEL_NAME_AT), 1)
		var bname := _cstr(name_at, 64) if name_at >= 0 else ""
		var bid := data.decode_u16(o + SKEL_ID_AT)
		if not out.has(bid):
			out[bid] = {"name": bname, "anchor": local[k], "anchor_sum": sum}
	return out

## The vehicle drawn as one mesh (a surface per piece), or null when none of its pieces decodes.
## Shadow pieces are left out; wheels follow `wheel_mode`. Memoized per vehicle and wheel mode.
func model(vehicle_name: String, wheel_mode: int = Wheels.ANCHOR) -> Model:
	var key := "%s|%d" % [vehicle_name, wheel_mode]
	if _models.has(key):
		return _models[key]
	var m := _build_model(vehicle_name, wheel_mode)
	_models[key] = m
	return m

func _build_model(vehicle_name: String, wheel_mode: int) -> Model:
	var v := find_vehicle(vehicle_name)
	if v.is_empty():
		return null
	var mesh := ArrayMesh.new()
	var kinds := PackedStringArray()
	var bounds := AABB()
	var have_bounds := false
	for piece in v["pieces"]:
		var kind: String = piece["kind"]
		if kind == "shadow" or (kind == "wheel" and wheel_mode == Wheels.NONE):
			continue
		var geo := decode_piece(piece["offset"])
		var verts: PackedVector3Array = geo[0]
		var normals: PackedVector3Array = geo[1]
		if verts.is_empty():
			continue
		if kind == "wheel":
			var shift: Vector3 = piece["anchor_sum"] if wheel_mode == Wheels.ANCHOR_SUM else piece["anchor"]
			if shift != Vector3.ZERO:
				for i in verts.size():
					verts[i] += shift
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		kinds.append(kind)
		for p in verts:
			if not have_bounds:
				bounds = AABB(p, Vector3.ZERO)
				have_bounds = true
			else:
				bounds = bounds.expand(p)
	if mesh.get_surface_count() == 0:
		return null
	var out := Model.new()
	out.mesh = mesh
	out.kinds = kinds
	out.bounds = bounds
	return out

## [verts, normals] (flat shaded triangles) of the piece at file offset `offset`; both empty when it does not
## decode. Same walk as PropMeshFile.load_mesh(), from the piece instead of a prop model.
func decode_piece(offset: int) -> Array:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var groups := data.decode_u32(offset + 8)
	var table := ptr(data.decode_u32(offset + 16), 8)
	if table < 0 or groups < 1 or groups > 256:
		return [verts, normals]
	for gi in groups:
		if table + 8 * gi + 8 > data.size():
			break
		var list := ptr(data.decode_u32(table + 8 * gi), 8)
		var count := data.decode_u16(table + 8 * gi + 4)
		if list < 0 or count < 1 or count > 4096:
			continue
		for k in count:
			var entry := list + 8 * k
			if entry + 8 > data.size():
				break
			var block := ptr(data.decode_u32(entry), 16)
			var qwords := data.decode_u16(entry + 4)
			if block < 0 or qwords == 0:
				continue
			var size := mini(qwords * 16, data.size() - block)
			PropMeshFile._read_block(data, block, size, verts, normals)
	return [verts, normals]
