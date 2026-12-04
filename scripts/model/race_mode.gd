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
		_: return by_id("circuit" if laps > 1 else "sprint")
