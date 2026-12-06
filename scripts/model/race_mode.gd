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
var properties: Array[Dictionary] = []

enum CheckpointRole { START, MIDDLE, FINISH }

## Role of checkpoint `index` of `count` in this mode (future modes override the rules here).
func checkpoint_role(index: int, count: int) -> CheckpointRole:
	if index == 0:
		return CheckpointRole.START
	if finish_marker and index == count - 1:
		return CheckpointRole.FINISH
	return CheckpointRole.MIDDLE

## How checkpoint `index` of `count` looks (colour, label, model inside it). The concrete
## style comes from its role; it also knows whether this mode is ordered.
func checkpoint_style(index: int, count: int) -> CheckpointStyle:
	var style: CheckpointStyle
	match checkpoint_role(index, count):
		CheckpointRole.START: style = StartCheckpointStyle.new()
		CheckpointRole.FINISH: style = FinishCheckpointStyle.new()
		_: style = MiddleCheckpointStyle.new()
	style.index = index
	style.ordered = ordered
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
		_: return by_id("circuit" if laps > 1 else "sprint")
