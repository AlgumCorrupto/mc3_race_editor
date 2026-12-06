class_name PowerUpData
extends RefCounted
## One power-up collectable of a paint race (a `PowerUp { ... }` block of the .rac, listed after `NumPowerUps N`).
## What the 19 stock paint races (sd/paint/{easy,med,hard}/*.rac, 2,186 blocks) show:
##
##   PowerUp
##   {
##   	Position <x>\t<y>\t<z>
##   	Radius <a>  <b>          5.0 and 3.2-10 (median 5.5) in the samples; only `a` is the editor's radius
##   	Height 4.000000          4 in every block
##   	PickupType Powerup       the only value in the samples
##   	ResetOnLap 1             1 in every block
##   	MysteryPowerUp 0         0 in every block
##   	DisableInAIGame 0        0 in every block
##   	SpawnInterval 3.000000   3 in every block (read as the seconds until a taken pickup comes back)
##   	NumPowerUpTypes 15       the types the pickup can give; 15 = all of ALL_TYPES (94 % of the blocks)
##   	{                        the list is only there when the count is above 0
##   		Nitro
##   		...
##   	}
##   }
##
## The files give names and numbers, not explanations: what each field does is read from its name. Keys the editor does
## not know are kept in `extra_lines` and written back after SpawnInterval, so a file with one still round-trips.
## Power-ups come in short rows of about 12 units (usually 3) in the samples; nothing in the file links them.

## The 15 types a power-up can give, in the order every stock block lists them.
const ALL_TYPES: PackedStringArray = [
	"Nitro", "Ice", "ReverseSteer", "SwapPosition", "StealthMode", "Disrupter", "Shield", "Quad", "Bouncy", "Go", "Stop",
	"Teleport", "Decoy", "Guns", "Missile",
]

const DEFAULT_RADIUS := 5.0 ## first Radius value in 97 % of the samples
const DEFAULT_HEIGHT := 4.0
const DEFAULT_SPAWN_INTERVAL := 3.0
const DEFAULT_SPACING := 10.0 ## distance between neighbours of a row (the samples run about 10-14)

var uid: String = IdUtil.make("pu") ## stable id (project file)
var position := Vector3.ZERO
var radius: float = DEFAULT_RADIUS ## first `Radius` value
var radius_b: float = DEFAULT_RADIUS ## second `Radius` value, kept as read (3.2-10 in the samples, meaning unknown)
var height: float = DEFAULT_HEIGHT
var pickup_type: String = "Powerup"
var reset_on_lap: int = 1
var mystery: int = 0
var disable_in_ai_game: int = 0
var spawn_interval: float = DEFAULT_SPAWN_INTERVAL
## Types the pickup can give (any subset of ALL_TYPES; an empty list writes `NumPowerUpTypes 0` and no list).
var types: PackedStringArray = ALL_TYPES.duplicate()
## Lines of the block the editor does not model (kept in order, written after SpawnInterval).
var extra_lines: PackedStringArray = PackedStringArray()

## A power-up from the lines between a `PowerUp` entry's braces (nested braces of the type list included).
static func parse(block: Variant) -> PowerUpData: # an Array or a PackedStringArray of lines
	var p := PowerUpData.new()
	p.types = PackedStringArray()
	var in_types := false
	for raw in block:
		var s: String = str(raw).strip_edges()
		if s == "":
			continue
		if in_types:
			if s == "}":
				in_types = false
			else:
				p.types.append(s)
			continue
		if s == "{":
			in_types = true # the list that follows NumPowerUpTypes
			continue
		var t := TextUtil.tokens(s)
		var v: String = t[1] if t.size() > 1 else ""
		match t[0]:
			"Position":
				if t.size() >= 4:
					p.position = Vector3(float(t[1]), float(t[2]), float(t[3]))
			"Radius":
				if t.size() >= 2:
					p.radius = float(t[1])
					p.radius_b = float(t[2]) if t.size() > 2 else p.radius
			"Height": p.height = float(v)
			"PickupType": p.pickup_type = v
			"ResetOnLap": p.reset_on_lap = int(v)
			"MysteryPowerUp": p.mystery = int(v)
			"DisableInAIGame": p.disable_in_ai_game = int(v)
			"SpawnInterval": p.spawn_interval = float(v)
			"NumPowerUpTypes": pass # implied by the list
			_: p.extra_lines.append(s)
	return p

## The block as written to the .rac (a `PowerUp` line, `{`, the fields, `}`), laid out like the stock files.
func serialize() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("PowerUp")
	out.append("{")
	out.append("\tPosition %s " % TextUtil.v3(position))
	out.append("\tRadius %s  %s  " % [TextUtil.f(radius), TextUtil.f(radius_b)])
	out.append("\tHeight %s " % TextUtil.f(height))
	out.append("\tPickupType %s" % pickup_type)
	out.append("\tResetOnLap %d " % reset_on_lap)
	out.append("\tMysteryPowerUp %d " % mystery)
	out.append("\tDisableInAIGame %d " % disable_in_ai_game)
	out.append("\tSpawnInterval %s " % TextUtil.f(spawn_interval))
	for l in extra_lines:
		out.append("\t" + l)
	if types.is_empty():
		out.append("\tNumPowerUpTypes 0 ")
	else:
		out.append("\tNumPowerUpTypes %d " % types.size())
		out.append("\t{")
		for ty in types:
			out.append("\t\t" + ty)
		out.append("\t}")
	out.append("}")
	return out

## `NumPowerUps N`, a blank line, then every block: the section as the .rac holds it.
static func rac_lines(list: Array) -> PackedStringArray:
	var out := PackedStringArray()
	out.append("NumPowerUps %d " % list.size())
	out.append("")
	for p in list:
		out.append_array((p as PowerUpData).serialize())
	return out

## Short text for the Race panel / labels: "all types", "Nitro" or "3 types".
func types_summary() -> String:
	if types.size() == ALL_TYPES.size():
		return "all types"
	if types.is_empty():
		return "no types"
	if types.size() == 1:
		return types[0]
	return "%d types" % types.size()

## Copy with a new uid (the Checkpoint tool's rows and duplicate placement start from the tool's template).
func duplicate_data() -> PowerUpData:
	var c := PowerUpData.new()
	c.position = position
	c.radius = radius
	c.radius_b = radius_b
	c.height = height
	c.pickup_type = pickup_type
	c.reset_on_lap = reset_on_lap
	c.mystery = mystery
	c.disable_in_ai_game = disable_in_ai_game
	c.spawn_interval = spawn_interval
	c.types = types.duplicate()
	c.extra_lines = extra_lines.duplicate()
	return c
