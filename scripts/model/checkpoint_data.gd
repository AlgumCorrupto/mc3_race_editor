class_name CheckpointData
extends RefCounted
## One node of the race's checkpoint chain. Order in RaceData.checkpoints IS the
## linked list (next = index + 1; in circuit modes the last links back to 0).
##
## NOTE: param_a..param_d are provisional names. Format example:
##   Checkpoint X Y Z  5.0  21.2  500.0  0.0  Arrow 10.0  0  Type Normal
## Rename them once their meaning is confirmed.

var uid: String = IdUtil.make("cp") ## stable id (project file)
var position := Vector3.ZERO
var param_a: float = 5.0
var param_b: float = 20.0 ## varies a lot between checkpoints; likely the gate width/radius
var param_c: float = 500.0
var param_d: float = 0.0
var marker: String = "Arrow"
var marker_size: float = 10.0
var flags: int = 0
var cp_type: String = "Normal"

## The ring radius the editor shows/edits. It is param_b: the larger of the two
## size values in every sample checkpoint (param_a < param_b in all 165). Provisional.
var radius: float:
	get:
		return param_b
	set(value):
		param_b = value

## Frenzy races: seconds this checkpoint adds to the clock. It is the 4th number of the line (param_d): 0 in every
## checkpoint of the other modes, 2-12 in the frenzy samples. The meaning is inferred from that pattern, the files do not say.
var time_bonus: float:
	get:
		return param_d
	set(value):
		param_d = value

## Height of the checkpoint cylinder (a tall translucent beacon visible across the city).
static func height() -> float:
	return Settings.checkpoint_height

## If the source line didn't match the expected layout it is kept verbatim.
var raw_line: String = ""

static func parse(line: String) -> CheckpointData:
	var cp := CheckpointData.new()
	var t := TextUtil.tokens(line)
	if t.size() < 13 or t[0] != "Checkpoint" or t[11] != "Type":
		cp.raw_line = line
		return cp
	cp.position = Vector3(float(t[1]), float(t[2]), float(t[3]))
	cp.param_a = float(t[4])
	cp.param_b = float(t[5])
	cp.param_c = float(t[6])
	cp.param_d = float(t[7])
	cp.marker = t[8]
	cp.marker_size = float(t[9])
	cp.flags = int(t[10])
	cp.cp_type = t[12]
	return cp

## `keep_time_bonus` false (every mode but frenzy): the 4th number is written as 0, as in the stock races.
func serialize(keep_time_bonus: bool = true) -> String:
	if raw_line != "":
		return raw_line
	return "Checkpoint %s  %s  %s  %s  %s  %s %s  %d  Type %s " % [
		TextUtil.v3(position), TextUtil.f(param_a), TextUtil.f(param_b),
		TextUtil.f(param_c), TextUtil.f(param_d if keep_time_bonus else 0.0), marker,
		TextUtil.f(marker_size), flags, cp_type]
