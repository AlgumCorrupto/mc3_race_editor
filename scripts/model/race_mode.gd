class_name RaceMode
extends RefCounted
## Describes a race mode: how it maps to the file's RaceType and which
## mode-specific properties it exposes. To add a mode, add an entry to
## `all()` -- the Race panel builds its UI from `properties`.
##
## Each property: { name: String (a RaceData member), label: String,
##                  type: "int"|"float"|"bool", min, max, step }

var id: String
var display_name: String
var description: String
var race_type: String ## value written to RaceType
var ordered: bool ## checkpoints must be taken in order
var closed_loop: bool ## last checkpoint links back to first
## The last checkpoint is the race's finish (drawn red, labelled F). Loop modes have
## no finish checkpoint: their last one is styled like any middle checkpoint.
var finish_marker: bool
## Follow races (RaceType follow) have no checkpoints: the course is the route of one leader car the player
## has to stay behind. These flags describe what such a mode lacks / limits (all true / false for the others).
var has_checkpoints: bool = true ## false: no checkpoints are drawn, placed or written (`numCheckpoints 0`)
var has_player_start: bool = true ## false: PlayerPosDir is a placeholder (0,0,0), the player start is not drawn or placeable
var single_opponent: bool = false ## true: the race has exactly one opponent, the leader
## Frenzy races have no opponents (numOpponents 0 in every sample); the Racer tool's Opponent subtool is hidden.
var no_opponents: bool = false
## Frenzy: `RaceStartTime` is the starting clock (6-17 s, 120 in one sample); it is 0 in every other mode.
var has_clock: bool = false
## Frenzy: each checkpoint carries a time bonus in seconds (CheckpointData.time_bonus). Every other mode writes 0 there.
var checkpoint_time_bonus: bool = false
## Frenzy: the header holds a `RaceSpecificParams` block (RaceData.specific_params); other modes never write it.
var writes_specific_params: bool = false
## Paint: the race has power-up collectables (RaceData.power_ups: `NumPowerUps` + one `PowerUp` block each). Other modes never
## write them; the project keeps the ones a race holds when its mode changes.
var has_power_ups: bool = false
## Paint: every checkpoint is a capture point like any other: white, no model inside, none drawn as the START one (PaintCheckpointStyle).
var uniform_checkpoints: bool = false
## False in paint: there is no route to follow, so no line is drawn from each checkpoint to the next.
var checkpoint_links: bool = true
var properties: Array[Dictionary] = []

## Time bonus a new frenzy checkpoint gets when there is no neighbour to copy it from (the samples run 2-12, mostly 3-5).
const DEFAULT_TIME_BONUS := 4.0
## Starting clock of a race that becomes frenzy with none set (the samples run 6-17 s, 120 in one).
const DEFAULT_START_TIME := 10.0

enum CheckpointRole { START, MIDDLE, FINISH }

## Role of checkpoint `index` of `count` in this mode (future modes override the rules here).
func checkpoint_role(index: int, count: int) -> CheckpointRole:
	if uniform_checkpoints:
		return CheckpointRole.MIDDLE
	if index == 0:
		return CheckpointRole.START
	if finish_marker and index == count - 1:
		return CheckpointRole.FINISH
	return CheckpointRole.MIDDLE

## How checkpoint `index` of `count` looks (colour, label, model inside it). The concrete
## style comes from its role; it also knows whether this mode is ordered.
func checkpoint_style(index: int, count: int, cp: CheckpointData = null) -> CheckpointStyle:
	var style: CheckpointStyle
	if uniform_checkpoints: # paint: white capture points with no model inside
		style = PaintCheckpointStyle.new()
	else:
		match checkpoint_role(index, count):
			CheckpointRole.START: style = StartCheckpointStyle.new()
			CheckpointRole.FINISH: style = FinishCheckpointStyle.new()
			_: style = MiddleCheckpointStyle.new()
	style.index = index
	style.ordered = ordered
	if checkpoint_time_bonus and cp != null:
		style.time_bonus = cp.time_bonus
	return style

static var _cache: Array[RaceMode] = []

static func all() -> Array[RaceMode]:
	if _cache.is_empty():
		_cache = [
			_make("sprint", "Ordered", "Ordered checkpoints, point to point.",
				"cp_ordered", true, false, true, []),
			_make("circuit", "Circuit", "Ordered checkpoints, repeated for several laps.",
				"cp_ordered", true, true, false,
				[{"name": "laps", "label": "Lap count", "type": "int", "min": 2, "max": 99, "step": 1}]),
			_make("track", "Track (ordered_track)", "Circuit variant used by some shipped races.",
				"ordered_track", true, true, false,
				[{"name": "laps", "label": "Lap count", "type": "int", "min": 1, "max": 99, "step": 1}]),
			_make("unordered", "Unordered", "Checkpoints can be taken in any order.",
				"cp_unordered", false, false, true, []),
			_make_follow(),
			_make_frenzy(),
			_make_paint(),
		]
	return _cache

static func _make(p_id: String, p_name: String, p_desc: String, p_type: String,
		p_ordered: bool, p_loop: bool, p_finish: bool, p_props: Array) -> RaceMode:
	var m := RaceMode.new()
	m.id = p_id
	m.display_name = p_name
	m.description = p_desc
	m.race_type = p_type
	m.ordered = p_ordered
	m.closed_loop = p_loop
	m.finish_marker = p_finish
	for p in p_props:
		m.properties.append(p)
	return m

## Follow the leader: no checkpoints and no player start; one opponent (the leader) whose AI route is the course.
## FollowMaxDistance / FollowCountdown sit in every race's header (200 / 5 by default) but only matter here, so
## only this mode shows them (RaceData.follow_max_distance / follow_countdown).
static func _make_follow() -> RaceMode:
	var m := _make("follow", "Follow", "Follow the leader car along its route. No checkpoints, no player start.",
		"follow", false, false, false, [
			{"name": "follow_max_distance", "label": "Follow max distance", "type": "float", "min": 1.0, "max": 5000.0, "step": 1.0},
			{"name": "follow_countdown", "label": "Follow countdown (s)", "type": "float", "min": 0.0, "max": 600.0, "step": 0.5},
		])
	m.has_checkpoints = false
	m.has_player_start = false
	m.single_opponent = true
	return m

## Frenzy: a clock plus an ambient-car goal. Read from the six stock samples (sd/frenzy), whose files do not explain it:
##  * `RaceType frenzy`, one lap, no opponents, so no AI route either.
##  * `RaceStartTime` is 6-17 s (120 in one race), where every other mode has 0: the starting clock.
##  * Each checkpoint's 4th number (`param_d`) is 2-12 (0 only in the 120 s race), always 0 in other modes: the seconds the
##    checkpoint adds to the clock. The sums fit that (53-70 s of bonus against 8-17 s of start time).
##  * A `RaceSpecificParams` block: InitialAmbientsPassedGoal / AmbientsGoalIncrement / FinalAmbientsPassedGoal (100 / 75 / 200 / 300 by
##    difficulty) and InitialPlayerLives (3): an ambient-car goal that grows by the increment, and lives.
##  * The checkpoints look like a ring (the last one is about one normal gap from the first in 4 of 6 races), so the mode is a closed
##    loop with no finish checkpoint: the race ends on the ambient goal, not on a finish line. That is a guess.
## Laps are always 1 and the mode has no lap setting.
static func _make_frenzy() -> RaceMode:
	var m := _make("frenzy", "Frenzy", "Ordered checkpoints that each add time to the clock, an ambient-car goal and lives. No opponents. "
		+ "Read from the sample races: the files do not say what the numbers mean.",
		"frenzy", true, true, false, [
			{"name": "start_time", "label": "Start time (s)", "type": "float", "min": 0.0, "max": 3600.0, "step": 1.0},
			{"name": "initial_ambients_goal", "label": "Ambients to pass (first goal)", "type": "int", "min": 0, "max": 9999, "step": 1},
			{"name": "ambients_goal_increment", "label": "Goal increment", "type": "int", "min": 0, "max": 9999, "step": 1},
			{"name": "final_ambients_goal", "label": "Ambients to pass (final goal)", "type": "int", "min": 0, "max": 9999, "step": 1},
			{"name": "initial_player_lives", "label": "Player lives", "type": "int", "min": 1, "max": 99, "step": 1},
		])
	m.no_opponents = true
	m.has_clock = true
	m.checkpoint_time_bonus = true
	m.writes_specific_params = true
	return m

## Paint: a turf war. Read from the 19 stock samples (sd/paint/{easy,med,hard}/*.rac); the files give names and numbers, not
## explanations, so what each thing *does* is read from the pattern and marked as such:
##  * `RaceType paint`, one lap, `RaceStartTime` 0, always 7 opponents (`vp_jetta_03`) with an empty AI route (no waypoints, no
##    personality, no rubber band), so the editor does not build one for them.
##  * 6-21 checkpoints, all `Type Normal` with the same numbers as any other mode (no time bonus). They are spread over the whole
##    map (a median of 280 units between neighbours; the first and last are far apart), so the mode is unordered like the
##    "any order" races, with no finish checkpoint. Read as the capture points of the turf war: the team that holds the most wins.
##    That scoring is game logic: the files have no team, owner or score field anywhere.
##  * 63-199 `PowerUp` blocks (RaceData.power_ups, see PowerUpData), the collectables the player drives through, in short rows.
## The `...n` variants of the samples are alternate layouts of the same map (another start and checkpoint set), not night races.
static func _make_paint() -> RaceMode:
	var m := _make("paint", "Paint", "Turf war: capture the checkpoints (any order, no finish) and collect power-ups; the team holding the most "
		+ "checkpoints wins. Read from the sample races: the files do not say how the scoring works.",
		"paint", false, false, false, [])
	m.has_power_ups = true
	m.uniform_checkpoints = true
	m.checkpoint_links = false
	return m

## True when the Race panel offers a lap count for this mode (circuit, track).
func has_lap_setting() -> bool:
	for p in properties:
		if p["name"] == "laps":
			return true
	return false

## Things in `race` (a RaceData) that do not fit this mode, for the Race panel to show. Nothing is changed or lost:
## they are only reported (checkpoints of a mode without any are kept in the project but not exported).
func issues(race: Object) -> PackedStringArray:
	var out := PackedStringArray()
	var cps: int = race.checkpoints.size()
	if not has_checkpoints and cps > 0:
		out.append("%d checkpoint(s) are kept in the project but not written to the .rac: %s races have none." % [cps, display_name])
	var opps: int = race.opponents.size()
	if single_opponent and opps != 1:
		out.append("A %s race has exactly one leader car; this one has %d." % [display_name.to_lower(), opps])
	if no_opponents and opps > 0:
		out.append("A %s race has no opponents; this one has %d." % [display_name.to_lower(), opps])
	var pus: int = race.power_ups.size()
	if not has_power_ups and pus > 0:
		out.append("%d power-up(s) are kept in the project but not written to the .rac: only paint races have them." % pus)
	if not checkpoint_time_bonus:
		var bonus := 0
		for c in race.checkpoints:
			if c.time_bonus != 0.0:
				bonus += 1
		if bonus > 0:
			out.append("%d checkpoint(s) carry a time bonus; it is written as 0 because only frenzy races use it." % bonus)
	return out

static func by_id(p_id: String) -> RaceMode:
	for m in all():
		if m.id == p_id:
			return m
	return all()[0]

## Derive the mode from the raw file values.
static func detect(file_race_type: String, laps: int) -> RaceMode:
	match file_race_type:
		"cp_unordered": return by_id("unordered")
		"ordered_track": return by_id("track")
		"follow": return by_id("follow")
		"frenzy": return by_id("frenzy")
		"paint": return by_id("paint")
		_: return by_id("circuit" if laps > 1 else "sprint")
