class_name ControlledTrain
extends ScriptedEvent
## A tram / train that drives along the railroad roads of the city (the AI road data has them as type 3). In the .rac
## it is a top-level block after `numControlledTrains N` (see RaceFile / RaceData.trains):
##
##   ControlledTrain
##   {
##       PosDir  <x y z>  <dx dy dz>
##       Properties  25.000000
##   }
##
## Checked on the 33 blocks of the Detroit sample races: every block has exactly these two lines and no path
## (unlike ControlledAmbient): it starts at PosDir facing that way and follows the rail. The speed is 10 / 20 / 25 /
## 30 / 35 / 40 (30 in two thirds of them).
##
## An untouched block is written back byte for byte (`keep_source`); an edited one is written from the fields.
## Triggers starting a train (an `Event` type id of its own) are not known yet.

const DEFAULT_SPEED := 30.0 ## the most common speed in the samples

var position := Vector3.ZERO ## PosDir: where it spawns
var direction := Vector3(0, 0, 1) ## PosDir: the way it faces (unit vector, small tilt kept from the file)
var speed: float = DEFAULT_SPEED ## Properties

# Imported block, written back byte for byte while nothing it describes has changed.
var _src_lines: PackedStringArray = PackedStringArray()
var _src_sig: String = ""

func kind_name() -> StringName:
	return &"controlled_train"

func world_position() -> Variant:
	return position

## Heading in degrees around +Y (0 = facing +Z), what the editor shows.
var heading: float:
	get:
		return rad_to_deg(yaw)
	set(value):
		yaw = deg_to_rad(value)

## Heading in radians (same convention as PropData.yaw / ControlledAmbient.yaw: atan2(x, z)).
var yaw: float:
	get:
		if Vector2(direction.x, direction.z).length() < 0.000001:
			return 0.0
		return atan2(direction.x, direction.z)
	set(value):
		var h := sqrt(maxf(0.0, 1.0 - direction.y * direction.y))
		direction = Vector3(sin(value) * h, direction.y, cos(value) * h)

## The Heading frame basis (turns +Z onto the train's heading).
func orientation() -> Basis:
	return Basis(Vector3.UP, yaw)

# ------------------------------------------------------------- the .rac

## Reads the lines between the braces of one `ControlledTrain` block. null if there is no `PosDir`.
static func parse(block: Array[String]) -> ControlledTrain:
	var tr := ControlledTrain.new()
	var found_pos := false
	for line in block:
		var t := TextUtil.tokens(line)
		if t.is_empty():
			continue
		match t[0]:
			"PosDir":
				if t.size() >= 7:
					tr.position = Vector3(float(t[1]), float(t[2]), float(t[3]))
					tr.direction = Vector3(float(t[4]), float(t[5]), float(t[6]))
					found_pos = true
			"Properties":
				if t.size() >= 2:
					tr.speed = float(t[1])
	return tr if found_pos else null

## Remember the lines this train was read from (header, "{", block, "}"): they are written back unchanged until
## something the block describes changes.
func keep_source(lines: PackedStringArray) -> void:
	_src_lines = lines
	_src_sig = signature()

## The raw lines to store in the project file ([] once the train was edited).
func source_lines() -> PackedStringArray:
	return _src_lines if (not _src_lines.is_empty() and signature() == _src_sig) else PackedStringArray()

static func _v(v: Vector3) -> String:
	return "%.6f,%.6f,%.6f" % [v.x, v.y, v.z]

## Everything the written block depends on, as text: changes exactly when the block would change.
func signature() -> String:
	return "%s|%s|%.6f" % [_v(position), _v(direction), speed]

## The block as it goes into the .rac (header line included).
func serialize() -> PackedStringArray:
	var src := source_lines()
	if not src.is_empty():
		return src
	return PackedStringArray([
		"ControlledTrain ",
		"{",
		"\tPosDir %s  %s " % [TextUtil.v3(position), TextUtil.v3(direction)],
		"\tProperties %s  " % TextUtil.f(speed),
		"}",
	])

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
	var d := {"id": uid, "pos": _arr(position), "dir": _arr(direction), "speed": _r(speed)}
	var src := source_lines()
	if not src.is_empty():
		d["raw"] = Array(src)
	return d

static func from_dict(d: Dictionary) -> ControlledTrain:
	var tr := ControlledTrain.new()
	tr.uid = str(d.get("id", IdUtil.make("tr")))
	tr.position = _vec(d.get("pos"))
	tr.direction = _vec(d.get("dir"), Vector3(0, 0, 1))
	tr.speed = float(d.get("speed", DEFAULT_SPEED))
	var raw: Variant = d.get("raw")
	if raw is Array and not (raw as Array).is_empty():
		var lines := PackedStringArray()
		for x in raw:
			lines.append(str(x))
		tr.keep_source(lines)
	return tr
