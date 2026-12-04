class_name ControlledAmbient
extends ScriptedEvent
## An ambient (traffic) vehicle that follows a fixed path, instead of the free traffic on the lanes.
## In the .rac it is a top-level block after `numControlledAmbients N` (see RaceFile / RaceData.ambients):
##
##   ControlledAmbient
##   {
##       PosDir  <x y z>  <dx dy dz>
##       Properties  va_citybus_d 0  1  0  1  15.000000  0.000000  1  MotionPathType  StartToEndPath [Parked|Wrecked|OnFire]
##       NumAmbientPathNode 2
##       <x y z>  <dx dy dz>  10.000000        <- one line per path node: position, direction, 3rd value
##       <x y z>  <dx dy dz>  10.000000
##   }
##
## Checked on the 3800 blocks of the Detroit sample races:
##  * the first node sits exactly on PosDir in 99.9% of them (a block with `NumAmbientPathNode 0` has none).
##    The editor keeps that node out of `nodes` (`start_linked`): it IS the vehicle, so moving the vehicle moves it.
##  * the number after `Properties <model>` that varies (10 / 15 / 20 / 25 / 30 ..., 0 for parked cars) is the
##    vehicle's speed; it is `speed` here. The 3rd value of the node lines does NOT follow it (it is 1.0 or 10.0 for a
##    whole race), so it is kept per node and new nodes copy what the race already uses (`default_node_value`).
##  * the four values in front of the speed are kept as read (`flags`). Their meaning is only guessed from the MC2
##    exporter and the samples: [0] stop after the path, [1] needs a trigger to start, [2] unknown, [3] has a path
##    (parked cars have 0 and speed 0). [1] is never set by hand: it is written as 1 when a trigger starts the ambient
##    and as 0 when none does (`serialize_for`, fed by TriggerLinks.is_started).
##  * path node directions are unit vectors (the way the vehicle faces at that node).
##
## An untouched block is written back byte for byte (`keep_source`); an edited one is written from the fields.
## Triggers start an ambient with `Event 10 <index>`; nothing here edits those yet.

const DEFAULT_MODEL := "va_civic_sh"
const DEFAULT_SPEED := 20.0 ## the most common speed in the samples
const MOTION_TYPES: PackedStringArray = ["StartToEndPath", "LoopPath", "ToAndFroPath"]
## Used by the model pickers when no traffic pack is loaded: the models seen in the Detroit samples.
const COMMON_MODELS: PackedStringArray = [
	"va_civic_sh", "va_tacoma_sh", "va_odessey_sh", "va_explorer_sh", "va_taxi_d", "va_cop_d", "va_citybus_d",
	"va_deliverytruck_d", "va_cargotruck_sh", "va_ambulance_d", "va_firetruck_sh", "va_snowplow_d",
	"va_garbagetruck_sh", "va_cementtruck_sh", "va_cranetruck_sh", "va_constructiontruck_sh", "va_flatbed_sh",
	"va_18wheeler_sh", "va_18wheelertanker_sh", "va_ambulance_sh", "va_utilityvan_sh", "va_military_s",
	"va_lifeguard_s", "va_surftruck_s", "va_gettocar_a", "va_bus_t", "va_cargotruck_t",
	"va_ambulance_a", "va_ambulance_s", "va_ambulance_t", "va_citybus_a", "va_citybus_s",
	"va_cop_a", "va_cop_s", "va_cop_t", "va_deliverytruck_a", "va_deliverytruck_s",
	"va_taxi_a", "va_taxi_s", "va_taxi_t",
]
const FLAG_NEEDS_TRIGGER := 1
const FLAG_HAS_PATH := 3

## One node of the path: where the vehicle has to be, which way it faces there, and the node's 3rd value.
class PathNode:
	extends RefCounted
	var position := Vector3.ZERO
	var direction := Vector3.ZERO
	var speed: float = 1.0 ## the 3rd value of the node line

	func _init(p_position := Vector3.ZERO, p_direction := Vector3.ZERO, p_value: float = 1.0) -> void:
		position = p_position
		direction = p_direction
		speed = p_value

var position := Vector3.ZERO ## PosDir: where it spawns
var direction := Vector3(0, 0, 1) ## PosDir: the way it faces (unit vector, small tilt kept from the file)
var vehicle: String = DEFAULT_MODEL ## the va_* model, first token of Properties (see VaLibrary)
var flags: PackedStringArray = PackedStringArray(["0", "0", "0", "1"]) ## the four tokens before the speed, as read
var speed: float = DEFAULT_SPEED ## Properties: the vehicle's speed
var tail_tokens: PackedStringArray = PackedStringArray(["0.000000", "1"]) ## the tokens between the speed and MotionPathType
var motion_path_type: String = "StartToEndPath"
var tags: PackedStringArray = PackedStringArray() ## after the path type: Parked / Wrecked / OnFire

## Node 0 of the file sits on the vehicle: it is `start_node` and follows `position`.
var start_linked: bool = true
var start_node := PathNode.new(Vector3.ZERO, Vector3.ZERO, 1.0)
## The nodes after the vehicle's own (all of the file's nodes when it has no start node).
var nodes: Array[PathNode] = []

# Imported block, written back byte for byte while nothing it describes has changed.
var _src_lines: PackedStringArray = PackedStringArray()
var _src_sig: String = ""
var _src_path_sig: String = ""

func kind_name() -> StringName:
	return &"controlled_ambient"

func event_type_id() -> int:
	return 10 # `Event 10 <index>` of a trigger. NOT VERIFIED (see docs/SCRIPTED_EVENTS.md)

func world_position() -> Variant:
	return position

# ------------------------------------------------------------- properties

## Heading in degrees around +Y (0 = facing +Z), what the editor shows.
var heading: float:
	get:
		return rad_to_deg(yaw)
	set(value):
		yaw = deg_to_rad(value)

## Heading in radians (same convention as PropData.yaw: atan2(x, z)).
var yaw: float:
	get:
		if Vector2(direction.x, direction.z).length() < 0.000001:
			return 0.0
		return atan2(direction.x, direction.z)
	set(value):
		var h := sqrt(maxf(0.0, 1.0 - direction.y * direction.y))
		direction = Vector3(sin(value) * h, direction.y, cos(value) * h)

## Flag [1] of Properties: the vehicle only starts when a trigger says so. As READ from the file / project: the
## editor does not edit it, the file gets it from the links on export (see `serialize_for`).
var needs_trigger: bool:
	get:
		return flags.size() > FLAG_NEEDS_TRIGGER and flags[FLAG_NEEDS_TRIGGER] != "0"
	set(value):
		_set_flag(FLAG_NEEDS_TRIGGER, "1" if value else "0")

func _set_flag(i: int, v: String) -> void:
	var f := flags.duplicate()
	while f.size() <= i:
		f.append("0")
	f[i] = v
	flags = f

## The Heading frame basis (turns +Z onto the vehicle's heading).
func orientation() -> Basis:
	return Basis(Vector3.UP, yaw)

## Control points the vehicle drives through, in order: its own position first when it has a start node.
func path_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	if start_linked:
		out.append(position)
	for n in nodes:
		out.append(n.position)
	return out

## Index in `nodes` for a node inserted into segment `seg` of path_points() (the one from point `seg` to `seg + 1`).
func insert_index_for_segment(seg: int) -> int:
	return seg if start_linked else seg + 1

## Number of node lines the file gets.
func file_node_count() -> int:
	return nodes.size() + (1 if start_linked else 0)

func set_has_path(on: bool) -> void:
	_set_flag(FLAG_HAS_PATH, "1" if on else "0")

# -------------------------------------------------------- node directions

## Directions of the node lines (start node first when there is one). While the path is as it was imported they are
## the imported ones; once a node was added / moved / removed (or for a new ambient) they are worked out from the
## path: towards the next node, the bisector of the two segments in the middle, the vehicle's own heading for a
## single node.
func node_directions() -> PackedVector3Array:
	var pts := path_points()
	var out := PackedVector3Array()
	if _src_path_sig != "" and _path_sig() == _src_path_sig:
		if start_linked:
			out.append(start_node.direction)
		for n in nodes:
			out.append(n.direction)
		return out
	var flat_dir := Vector3(direction.x, 0.0, direction.z)
	flat_dir = flat_dir.normalized() if flat_dir.length() > 0.001 else Vector3(0, 0, 1)
	for i in pts.size():
		var d_out := Vector3.ZERO
		var d_in := Vector3.ZERO
		if i + 1 < pts.size():
			d_out = _flat_unit(pts[i + 1] - pts[i])
		if i > 0:
			d_in = _flat_unit(pts[i] - pts[i - 1])
		var d := d_out + d_in
		if d.length() < 0.001:
			d = d_out if d_out != Vector3.ZERO else (d_in if d_in != Vector3.ZERO else flat_dir)
		out.append(d.normalized())
	return out

static func _flat_unit(v: Vector3) -> Vector3:
	var f := Vector3(v.x, 0.0, v.z)
	return f.normalized() if f.length() > 0.0001 else Vector3.ZERO

# ------------------------------------------------------------- the .rac

## Reads the lines between the braces of one `ControlledAmbient` block. null if there is no `PosDir`.
static func parse(block: Array[String]) -> ControlledAmbient:
	var a := ControlledAmbient.new()
	var found_pos := false
	var nodes_left := 0
	var file_nodes: Array[PathNode] = []
	for line in block:
		var t := TextUtil.tokens(line)
		if t.is_empty():
			continue
		if nodes_left > 0 and t.size() >= 6 and t[0].is_valid_float():
			var n := PathNode.new(Vector3(float(t[0]), float(t[1]), float(t[2])), Vector3(float(t[3]), float(t[4]), float(t[5])), \
				float(t[6]) if t.size() > 6 else 1.0)
			file_nodes.append(n)
			nodes_left -= 1
			continue
		match t[0]:
			"PosDir":
				if t.size() >= 7:
					a.position = Vector3(float(t[1]), float(t[2]), float(t[3]))
					a.direction = Vector3(float(t[4]), float(t[5]), float(t[6]))
					found_pos = true
			"Properties":
				a._parse_properties(t)
			"NumAmbientPathNode":
				nodes_left = int(t[1]) if t.size() > 1 else 0
	if not found_pos:
		return null
	if not file_nodes.is_empty() and file_nodes[0].position.distance_to(a.position) < 0.01:
		a.start_linked = true
		a.start_node = file_nodes[0]
		a.nodes.assign(file_nodes.slice(1))
	else:
		a.start_linked = false
		a.nodes.assign(file_nodes)
	return a

func _parse_properties(t: PackedStringArray) -> void:
	if t.size() < 2:
		return
	vehicle = t[1]
	var k := t.find("MotionPathType")
	var mid := t.slice(2, k) if k >= 0 else t.slice(2)
	if k >= 0:
		if k + 1 < t.size():
			motion_path_type = t[k + 1]
		tags = t.slice(k + 2) if k + 2 < t.size() else PackedStringArray()
	flags = mid.slice(0, 4)
	while flags.size() < 4:
		flags.append("0")
	speed = float(mid[4]) if mid.size() > 4 and mid[4].is_valid_float() else 0.0
	tail_tokens = mid.slice(5) if mid.size() > 5 else PackedStringArray()

## Remember the lines this ambient was read from (header, "{", block, "}"): they are written back unchanged until
## something the block describes changes.
func keep_source(lines: PackedStringArray) -> void:
	_src_lines = lines
	_src_sig = signature()
	_src_path_sig = _path_sig()

## The raw lines to store in the project file ([] once the ambient was edited).
func source_lines() -> PackedStringArray:
	return _src_lines if (not _src_lines.is_empty() and signature() == _src_sig) else PackedStringArray()

static func _v(v: Vector3) -> String:
	return "%.6f,%.6f,%.6f" % [v.x, v.y, v.z]

func _path_sig() -> String:
	var parts := PackedStringArray()
	for p in path_points():
		parts.append(_v(p))
	return ";".join(parts)

## Everything the written block depends on, as text: changes exactly when the block would change.
func signature() -> String:
	var parts := PackedStringArray([vehicle, _v(position), _v(direction), ",".join(flags), "%.6f" % speed,
		",".join(tail_tokens), motion_path_type, ",".join(tags), str(start_linked), _path_sig()])
	if start_linked:
		parts.append("%s/%.6f" % [_v(start_node.direction), start_node.speed])
	for n in nodes:
		parts.append("%s/%.6f" % [_v(n.direction), n.speed])
	return "|".join(parts)

## The block as it goes into the .rac (header line included), with the flag as stored.
func serialize() -> PackedStringArray:
	return serialize_for(needs_trigger)

## The block as it goes into the .rac. `started` = a trigger starts this ambient (TriggerLinks.is_started): the "needs
## trigger" flag is written as 1 then and as 0 otherwise, so it can never disagree with the links. A block that was
## read from a file and is untouched is written back byte for byte while its flag already agrees.
func serialize_for(started: bool) -> PackedStringArray:
	var src := source_lines()
	if not src.is_empty() and started == needs_trigger:
		return src
	var f := flags.duplicate()
	while f.size() <= FLAG_NEEDS_TRIGGER:
		f.append("0")
	if started != needs_trigger:
		f[FLAG_NEEDS_TRIGGER] = "1" if started else "0"
	var out := PackedStringArray()
	out.append("ControlledAmbient ")
	out.append("{")
	out.append("\tPosDir %s  %s " % [TextUtil.v3(position), TextUtil.v3(direction)])
	var props := "\tProperties %s %s  %s  " % [vehicle, "  ".join(f), TextUtil.f(speed)]
	if not tail_tokens.is_empty():
		props += "  ".join(tail_tokens) + "  "
	props += "MotionPathType  " + motion_path_type
	for tg in tags:
		props += " " + tg
	out.append(props + "    ")
	out.append("\tNumAmbientPathNode %d " % file_node_count())
	var dirs := node_directions()
	var di := 0
	if start_linked:
		out.append("\t%s  %s  %s " % [TextUtil.v3(position), TextUtil.v3(dirs[di]), TextUtil.f(start_node.speed)])
		di += 1
	for n in nodes:
		out.append("\t%s  %s  %s " % [TextUtil.v3(n.position), TextUtil.v3(dirs[di]), TextUtil.f(n.speed)])
		di += 1
	out.append("}")
	return out

# ------------------------------------------------------------ project file

static func _r(x: float) -> float:
	return ("%.6f" % x).to_float()

static func _arr(v: Vector3) -> Array:
	return [_r(v.x), _r(v.y), _r(v.z)]

static func _vec(a: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback

func to_dict() -> Dictionary:
	var node_list: Array = []
	for n in nodes:
		node_list.append({"pos": _arr(n.position), "dir": _arr(n.direction), "value": _r(n.speed)})
	var d := {
		"id": uid, "vehicle": vehicle, "pos": _arr(position), "dir": _arr(direction),
		"flags": Array(flags), "speed": _r(speed), "tail": Array(tail_tokens),
		"path_type": motion_path_type, "tags": Array(tags), "start_linked": start_linked,
		"start": {"dir": _arr(start_node.direction), "value": _r(start_node.speed)},
		"nodes": node_list,
		# the node directions are still the file's (only things other than the path were edited): keep them
		"dirs_from_file": _src_path_sig != "" and _path_sig() == _src_path_sig,
	}
	var src := source_lines()
	if not src.is_empty():
		d["raw"] = Array(src)
	return d

static func from_dict(d: Dictionary) -> ControlledAmbient:
	var a := ControlledAmbient.new()
	a.uid = str(d.get("id", IdUtil.make("ca")))
	a.vehicle = str(d.get("vehicle", DEFAULT_MODEL))
	a.position = _vec(d.get("pos"))
	a.direction = _vec(d.get("dir"), Vector3(0, 0, 1))
	a.flags = _strings(d.get("flags", ["0", "0", "0", "1"]))
	a.speed = float(d.get("speed", DEFAULT_SPEED))
	a.tail_tokens = _strings(d.get("tail", ["0.000000", "1"]))
	a.motion_path_type = str(d.get("path_type", "StartToEndPath"))
	a.tags = _strings(d.get("tags", []))
	a.start_linked = bool(d.get("start_linked", true))
	var sd: Dictionary = d.get("start", {})
	a.start_node = PathNode.new(a.position, _vec(sd.get("dir")), float(sd.get("value", 1.0)))
	for nd in d.get("nodes", []):
		a.nodes.append(PathNode.new(_vec(nd.get("pos")), _vec(nd.get("dir")), float(nd.get("value", 1.0))))
	var raw: Variant = d.get("raw")
	if raw is Array and not (raw as Array).is_empty():
		a.keep_source(_strings(raw))
	elif bool(d.get("dirs_from_file", false)):
		a._src_path_sig = a._path_sig()
	return a

static func _strings(a: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if a is Array:
		for x in a:
			out.append(str(x))
	return out
