class_name OpponentData
extends RefCounted
## An AI racer. The grid position/car and the AI route (`route`, see RouteData) are
## modelled; everything else (behaviour flags, rubber band, personality, ...) is
## preserved verbatim in `other_lines` (OpponentTraits edits the non-competitor flag and the personality).

var uid: String = IdUtil.make("op") ## stable id (project file)
## The car every new opponent gets (the Racer tool's Car type field starts with it).
const DEFAULT_CAR_TYPE := "vp_jetta_03"
const FOLLOW_CAR_TYPE := "vp_jetta_03"
const COP_CAR_TYPES: PackedStringArray = [
	"vp_impalass_cop_s_96", 
	"vp_impalass_cop_d_96", 
	"vp_impalass_cop_a_96",
	"vp_d_tokyo_cop_01",
	"vp_kwz_cop_98"
]

var car_type: String = DEFAULT_CAR_TYPE
## A police car: its car type is listed in the .rinf's CopCarTypes (RaceData.derive_cops on import,
## RaceData.sync_cop_types on export). Not a line of the block: kept apart from `other_lines`.
var is_cop: bool = false
var position := Vector3.ZERO
var direction := Vector3.FORWARD
var other_lines: Array[String] = [] ## raw block lines (already tab indented), WITHOUT the Route block
## The opponent's RAMIFICATION of the race's shared route ("all", RaceData.shared_opponent):
## its own waypoints and edges (edges may touch shared waypoints; an edge with the same leg as a
## shared one overrides it, e.g. a different probability). See RouteView / RouteMerge.
## Right after OpponentData.parse it is still the file's full route; RouteMerge.split() then
## moves the common part to the shared route.
var route := RouteData.new()
## false = this opponent does NOT inherit the shared route "all": its `route` is its whole route (an empty
## route, or one too different from the others to share; see RouteMerge.split).
var uses_shared: bool = true
## The full route as it was in the .rac / old project, with `imported_key` = RouteMerge.semantic_key
## of it. While the opponent's merged route still matches, export writes these lines back as they were.
var imported_route: RouteData = null
var imported_key: String = ""

## The standard settings every opponent of the game's own races carries (the 988 opponents of the stock Tokyo
## races all have them; the most common value of each is used). A bare opponent (CarType + PosDir only) is
## written without them, and the game then falls back to unknown defaults. The Personality entries are always
## written (-1 = the game's default): the editor has no "not set" state for them. The Route block goes after these lines
## (RouteData.at = -1), as in the stock files.
static func default_lines() -> Array[String]:
	var out: Array[String] = [
		"\tDisabledAtStart 0 ",
		"\tRemoveAtEnd 0 ",
		"\tRespawnCop 0 ",
		"\tCopBehaveRam 1 ",
		"\tCopBehaveNudge 1 ",
		"\tCopBehaveBlock 1 ",
		"\tCopBehaveAlongside 1 ",
		"\tAttackPlayersOnly 0 ",
		"\tInitialSpeed 0.000000 ",
		"\tThrottleLimit 1.000000 ",
		"\tModValue 0.000000 ",
		"\tNumUsedRubberBand 0 ",
		"\tnumPersonality 2 ",
		"\tPersonality ",
		"\t{",
		"\t\tUseNitro -1  ",
		"\t\tUseBurnoutStart -1  ",
		"\t}",
		"\tNumCarAiInfo 0 ",
	]
	return out

static func parse(block: Array[String]) -> OpponentData:
	var o := OpponentData.new()
	for line in block:
		var t := TextUtil.tokens(line)
		if t.size() >= 2 and t[0] == "CarType":
			o.car_type = t[1]
		elif t.size() >= 7 and t[0] == "PosDir":
			o.position = Vector3(float(t[1]), float(t[2]), float(t[3]))
			o.direction = Vector3(float(t[4]), float(t[5]), float(t[6]))
		else:
			o.other_lines.append(line)
	o.route = RouteData.extract(o.other_lines)
	return o

## `shared`: the race's shared route; the opponent's route is written as shared + ramification.
## null = write `route` as it is (a standalone full route, as just parsed).
## `race_laps`: the race's lap count, written as the route's NumOfLaps (see RouteMerge.export_route).
func serialize(shared: RouteData = null, race_laps: int = -1) -> PackedStringArray:
	var route_out: RouteData = route if shared == null else RouteMerge.export_route(shared, self, race_laps)
	var out := PackedStringArray()
	out.append("Opponent")
	out.append("{")
	out.append("\tCarType %s" % car_type)
	out.append("\tPosDir %s  %s " % [TextUtil.v3(position), TextUtil.v3(direction)])
	var route_lines := route_out.serialize()
	var route_done := route_lines.is_empty()
	for i in other_lines.size():
		if not route_done and i == route_out.at:
			out.append_array(route_lines)
			route_done = true
		out.append(other_lines[i])
	if not route_done:
		out.append_array(route_lines) # new route (or one that was the last thing in the block)
	out.append("}")
	return out
