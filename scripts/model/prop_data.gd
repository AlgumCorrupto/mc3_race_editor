class_name PropData
extends RefCounted
## One race prop placed in the world (the `s_prop_race_*` / `d_prop_race_*` objects: flare, bulldozer,
## dirt ramp, barrier, Rockstar sign ...). In a .rac these are the "bangers": confirmed on the 49 sample races
## that have the block (644 props, every line the same shape):
##
##   numBangers <N> 
##   <blank line>
##   <type> <px>\t<py>\t<pz>  <dx>\t<dy>\t<dz>  <a>  <b>  "" "" "" "" 
##
## position = world position, (dx, dy, dz) = unit direction vector (the prop's heading; dy is a small tilt that
## follows the road slope), `a` / `b` = two floats whose meaning is not known (`a` is 0, 5.0 or some other value;
## `b` is 0 in practice), then four string slots (empty `""` almost always, a few `-1.000` ones). The editor only
## edits position + heading; everything else is kept as read and written back unchanged.
## The block is NOT followed by a fixed section: other sections follow it, so it is read by its count.

var uid: String = IdUtil.make("pr")
var type_name: String = "" ## e.g. s_prop_race_flare_01x (the name stored inside the prop .pck)
var position := Vector3.ZERO
var yaw: float = 0.0 ## radians around +Y; 0 = the prop's +Z axis points along world +Z
## Vertical component of the direction vector (tilt). Kept from the file; 0 for props placed here.
var dir_y: float = 0.0
## The two unknown floats of the line (see the header). Kept from the file.
var param_a: float = 0.0
var param_b: float = 0.0
## The four trailing string slots, as text (`""` = empty). Kept from the file.
var tail: PackedStringArray = PackedStringArray(["\"\"", "\"\"", "\"\"", "\"\""])
## EDITOR ONLY, NOT in the .rac line (the real format has no such fields; they came from a guessed layout).
var cpv_index: int = -1
var start_frame: float = 0.0

# Imported line, written back byte for byte while position / heading / tilt are untouched.
var _src_line: String = ""
var _src_position := Vector3.ZERO
var _src_yaw: float = 0.0
var _src_dir_y: float = 0.0

## Heading in degrees (what the editor shows); same value as `yaw`.
var heading: float:
	get:
		return rad_to_deg(yaw)
	set(value):
		yaw = deg_to_rad(value)

## The pack geometry's own front is NOT +Z: it faces the model's -X (seen from above, 90 degrees clockwise of the
## heading arrow). The renderer turns the MESH by this much so the model's front lines up with the heading / arrow;
## `yaw`, `orientation()` and what is saved / exported are untouched (they stay the heading). If a pack ever shows
## up facing the other way, this is the one number to change (-PI / 2 for the opposite side).
const MODEL_YAW := PI * 1.5

## Turns the model's front onto the heading axis (+Z); apply to the mesh only, never to the heading.
static func model_basis() -> Basis:
	return Basis(Vector3.UP, MODEL_YAW)

func orientation() -> Basis:
	return Basis(Vector3.UP, yaw)

## The direction vector written to the .rac: unit length, horizontal part along `yaw`, vertical part `dir_y`.
func direction() -> Vector3:
	var h := sqrt(maxf(0.0, 1.0 - dir_y * dir_y))
	return Vector3(sin(yaw) * h, dir_y, cos(yaw) * h)

## One banger line from a .rac, or null if it does not have the expected shape.
static func parse(line: String) -> PropData:
	var t := TextUtil.tokens(line)
	if t.size() < 9:
		return null
	for i in range(1, 9):
		if not t[i].is_valid_float():
			return null
	var p := PropData.new()
	p.type_name = t[0]
	p.position = Vector3(float(t[1]), float(t[2]), float(t[3]))
	var d := Vector3(float(t[4]), float(t[5]), float(t[6]))
	if Vector2(d.x, d.z).length() > 0.000001:
		p.yaw = atan2(d.x, d.z)
	p.dir_y = d.y
	p.param_a = float(t[7])
	p.param_b = float(t[8])
	if t.size() > 9:
		p.tail = t.slice(9)
	p._src_line = "%s %s\t%s\t%s  %s\t%s\t%s  %s  %s  %s " % [t[0], t[1], t[2], t[3], t[4], t[5], t[6], t[7], t[8], " ".join(p.tail)]
	p._src_position = p.position
	p._src_yaw = p.yaw
	p._src_dir_y = p.dir_y
	return p

## The imported line text (for the project file) and the way back: while position / heading / tilt are as they
## were when `line` was recorded, `serialize()` returns it unchanged.
func source_line() -> String:
	return _src_line if (position == _src_position and yaw == _src_yaw and dir_y == _src_dir_y) else ""

func keep_source(line: String) -> void:
	_src_line = line
	_src_position = position
	_src_yaw = yaw
	_src_dir_y = dir_y

## The line as it goes into the .rac.
func serialize() -> String:
	if _src_line != "" and position == _src_position and yaw == _src_yaw and dir_y == _src_dir_y:
		return _src_line
	return "%s %s  %s  %s  %s  %s " % [type_name, TextUtil.v3(position), TextUtil.v3(direction()),
		TextUtil.f(param_a), TextUtil.f(param_b), " ".join(tail)]

## The whole block: `numBangers N`, a blank line, then one line per prop.
static func rac_lines(props: Array[PropData]) -> PackedStringArray:
	var out := PackedStringArray()
	out.append("numBangers %d " % props.size())
	out.append("")
	for p in props:
		out.append(p.serialize())
	return out
