class_name RouteWaypoint
extends RefCounted
## One AI waypoint of an opponent's route. It sits on a road: `road_id` is an aiRoad id of
## <city>_city.aib (its record index; the .override ellipse ids are NOT always the same numbers), so its
## world position is the road's position (Editor.road_position).
##
## File line:  Waypoint <road id> <flag> f f f f
## `flag` and the trailing floats (`tail`, four in MC3, two in MC2) are not understood yet and
## are kept as the original text. A waypoint that was not edited is written back from
## `raw_line` unchanged.

var road_id: int = 0
var flag: String = "0"
var tail: PackedStringArray = PackedStringArray(["-1.000000", "-1.000000", "-1.000000", "-1.000000"])
var raw_line: String = "" ## original file text ("" = created in the editor)
var raw_sig: String = "" ## signature() when raw_line was read; raw_line is only reused while it still matches

## World position of the road this waypoint sits on, or null if the road is unknown.
func world_position() -> Variant:
	return Editor.road_position(road_id)

func signature() -> String:
	return "%d|%s|%s" % [road_id, flag, " ".join(tail)]

func serialize() -> String:
	if raw_line != "" and raw_sig == signature():
		return raw_line
	return "\t\tWaypoint %d %s %s " % [road_id, flag, " ".join(tail)]
