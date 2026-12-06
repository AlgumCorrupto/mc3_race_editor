class_name RaceData
extends RefCounted
## The in-memory race document. Everything the editor shows lives here.
## Mutate it ONLY through EditorCommands (see Editor.history).

signal changed ## Coarse "something changed" signal; views rebuild on it.

## Single-line header keys we keep as plain text so they round-trip.
const SCALAR_KEYS: PackedStringArray = [
	"RaceStartTime", "RaceDensity", "RacePreAudio", "RaceDurAudio",
	"BeforeCountDownLength", "CountDownLength", "FinishedLength",
	"AudioDelayCountdown", "CameraTransition", "FollowMaxDistance", "FollowCountdown",
]

var file_path: String = "" ## project (.racep) path ("" = never saved)
var import_name: String = "" ## name of the imported .rac, shown until saved as a project
var export_path: String = "" ## last .rac exported/imported
var notes: String = "" ## editor-only; stored in the project, never exported
var info := RaceInfo.new() ## .rinf contents

var mode_id: String = "sprint"
var laps: int = 1
var player_position := Vector3.ZERO
var player_direction := Vector3(-1, 0, 0)
## Follow races have no player start: the stock ones all write this placeholder (RaceMode.has_player_start).
const FOLLOW_PLAYER_POSITION := Vector3.ZERO
const FOLLOW_PLAYER_DIRECTION := Vector3(0, 0, 1)

var scalars: Dictionary = {} ## key -> raw text after the key
## The `RaceSpecificParams { ... }` block of the header (key -> raw text after the key, in file order). Only frenzy races have
## one (RaceMode.writes_specific_params); the project keeps it when the mode changes, the .rac gets it only in frenzy.
var specific_params: Dictionary = {}
var checkpoints: Array[CheckpointData] = []
var opponents: Array[OpponentData] = []
## The special opponent "all": its `route` is the AI route shared by every opponent. Each real
## opponent only stores its ramification of it (see RouteView). Not in `opponents`, not exported
## as an opponent: the .rac gets the merged route inside every real opponent.
var shared_opponent := _make_shared()
var timer_triggers: Array[TriggerData] = []
var triggers: Array[TriggerData] = []
var shortcuts: Array[ShortcutData] = []
## Paint races: the power-up collectables (`NumPowerUps N` + one `PowerUp` block each). Only paint writes them to the .rac
## (RaceMode.has_power_ups); the project keeps the ones a race holds when its mode changes.
var power_ups: Array[PowerUpData] = []
## Race props (flares, bulldozers, ramps, barriers ...): the "bangers" of the .rac (`numBangers N` + one line each).
## Read from the .rac, saved in the project and written back to the .rac.
var props: Array[PropData] = []
## The opened .rac had a `numBangers` block (even an empty one): keep writing it.
var props_in_file := false
## Props placed along splines. Stored as splines; their props are derived (see PropSplineData).
var prop_splines: Array[PropSplineData] = []
## Controlled ambients: traffic vehicles that follow a fixed path (`numControlledAmbients N` + one block each).
## Their index here is the number the triggers' `Event 10` lines use, so new ones are appended.
var ambients: Array[ControlledAmbient] = []
## The opened .rac had a `numControlledAmbients` line (even a 0): keep writing it.
var ambients_in_file := false
## Controlled trams / trains (`numControlledTrains N` + one block each): they drive along the railroad roads.
var trains: Array[ControlledTrain] = []
var trains_in_file := false

## Sections the editor doesn't understand yet (ambient traffic, cameras,
## cutscenes, trains, ...). Preserved verbatim so saving never loses data.
var raw_entries: Array[PackedStringArray] = []
## Order of sections in the file: "type", "laps", "scalar:<Key>", "player",
## "checkpoints", "opponents", "timer_triggers", "triggers", "shortcuts", "powerups", "props", "ambients", "trains", "raw:<i>"
var layout: PackedStringArray = []

static func _make_shared() -> OpponentData:
	var o := OpponentData.new()
	o.car_type = "all"
	return o

## Marks as cops the opponents whose car type the .rinf lists in CopCarTypes (one list entry per
## opponent: two cops of the same type need two entries). Run after the .rac + .rinf were read.
func derive_cops() -> void:
	var left: Array = Array(info.cop_car_types)
	for o in opponents:
		var i := left.find(o.car_type)
		o.is_cop = i != -1
		if i != -1:
			left.remove_at(i)

## Keeps info.cop_car_types in step with the opponents' cop flags. A list that already holds the
## same car types is left alone (so its order is kept), else it becomes one entry per cop.
func sync_cop_types() -> void:
	var want: Array = []
	for o in opponents:
		if o.is_cop:
			want.append(o.car_type)
	var have: Array = Array(info.cop_car_types)
	want.sort()
	have.sort()
	if want == have:
		return
	var out := PackedStringArray()
	for o in opponents:
		if o.is_cop:
			out.append(o.car_type)
	info.cop_car_types = out

func mode() -> RaceMode:
	return RaceMode.by_id(mode_id)

# ------------------------------------------------------------- follow settings

## `FollowMaxDistance` / `FollowCountdown`: header scalars of every race, used by follow races (200 / 5 in the stock ones).
## Exposed as properties so the Race panel edits them through SetPropertyCommand (undoable).
var follow_max_distance: float:
	get: return _scalar_float("FollowMaxDistance", 200.0)
	set(v): _set_scalar_float("FollowMaxDistance", v)

var follow_countdown: float:
	get: return _scalar_float("FollowCountdown", 5.0)
	set(v): _set_scalar_float("FollowCountdown", v)

func _scalar_float(key: String, fallback: float) -> float:
	var t := TextUtil.tokens(str(scalars.get(key, "")))
	return float(t[0]) if not t.is_empty() else fallback

func _set_scalar_float(key: String, v: float) -> void:
	scalars[key] = TextUtil.f(v)
	var token := "scalar:" + key
	if not layout.has(token): # a race whose header lacked the line: write it in front of the player line
		var at := layout.find("player")
		layout.insert(at if at != -1 else layout.size(), token)

# ------------------------------------------------------------- paint power-ups

## Makes sure `layout` has the "powerups" token (a race that was not paint when opened has no `NumPowerUps` line): right after
## the shortcuts, where the paint samples have it (NumShortcut, NumPowerUps, numSounds).
func ensure_power_ups_slot() -> void:
	if layout.has("powerups"):
		return
	var at := layout.find("shortcuts")
	layout.insert(at + 1 if at != -1 else layout.size(), "powerups")

# ------------------------------------------------------------- frenzy settings

## What a frenzy race gets for a `RaceSpecificParams` key it does not hold yet (the values of the easiest stock race).
const SPECIFIC_DEFAULTS := {
	"InitialAmbientsPassedGoal": 5, "AmbientsGoalIncrement": 1,
	"FinalAmbientsPassedGoal": 100, "InitialPlayerLives": 3,
}

## `RaceStartTime`: 0 in every mode but frenzy, where it is the starting clock (6-17 s, 120 in one race).
var start_time: float:
	get: return _scalar_float("RaceStartTime", 0.0)
	set(v): _set_scalar_float("RaceStartTime", v)

## Frenzy: how many ambient cars must be passed for the first goal ...
var initial_ambients_goal: int:
	get: return _specific_int("InitialAmbientsPassedGoal")
	set(v): specific_params["InitialAmbientsPassedGoal"] = str(v)

## ... how much the goal grows each time it is reached ...
var ambients_goal_increment: int:
	get: return _specific_int("AmbientsGoalIncrement")
	set(v): specific_params["AmbientsGoalIncrement"] = str(v)

## ... the goal that ends the race (100 easy, 75 / 200 medium, 300 hard in the samples) ...
var final_ambients_goal: int:
	get: return _specific_int("FinalAmbientsPassedGoal")
	set(v): specific_params["FinalAmbientsPassedGoal"] = str(v)

## ... and the player's lives (3 in every sample). The names are the file's; their exact effect is read from them.
var initial_player_lives: int:
	get: return _specific_int("InitialPlayerLives")
	set(v): specific_params["InitialPlayerLives"] = str(v)

func _specific_int(key: String) -> int:
	var t := TextUtil.tokens(str(specific_params.get(key, "")))
	return int(t[0]) if not t.is_empty() else int(SPECIFIC_DEFAULTS[key])

## The block as written to the .rac: the keys the race holds in file order, then any standard one it lacks.
func specific_lines() -> PackedStringArray:
	var merged: Dictionary = specific_params.duplicate()
	for k in SPECIFIC_DEFAULTS:
		if not merged.has(k):
			merged[k] = str(SPECIFIC_DEFAULTS[k])
	var out := PackedStringArray(["RaceSpecificParams\t", "{"])
	for k in merged:
		out.append("\t%s %s " % [k, str(merged[k])])
	out.append("}")
	return out

## Makes sure `layout` has the "specific" token (a race that was not frenzy when opened has no block): in front of the
## player line, where the samples have it.
func ensure_specific_slot() -> void:
	if layout.has("specific"):
		return
	var at := layout.find("player")
	layout.insert(at if at != -1 else layout.size(), "specific")

func display_name() -> String:
	if file_path != "":
		return file_path.get_file().get_basename()
	return import_name if import_name != "" else "Untitled"

## Called by EditHistory after any change. Views listen to `changed`.
func touch() -> void:
	changed.emit()

## Every prop of the race: the placed ones plus those the splines generate (derived, never stored).
func all_props() -> Array[PropData]:
	var out: Array[PropData] = []
	out.append_array(props)
	for sp in prop_splines:
		out.append_array(sp.generated_props())
	return out

## Linked-list helper over the checkpoint array.
func next_checkpoint(cp: CheckpointData) -> CheckpointData:
	var i := checkpoints.find(cp)
	if i == -1:
		return null
	if i + 1 < checkpoints.size():
		return checkpoints[i + 1]
	return checkpoints[0] if mode().closed_loop and checkpoints.size() > 1 else null

## A new race from the File > New dialog: { city, mode, laps, time, weather }.
static func create_new(p: Dictionary) -> RaceData:
	var r := create_default()
	r.info.city = str(p.get("city", Settings.last_city))
	r.info.time_of_day = str(p.get("time", r.info.time_of_day))
	r.info.weather = str(p.get("weather", r.info.weather))
	r.mode_id = RaceMode.by_id(str(p.get("mode", "sprint"))).id
	r.laps = int(p.get("laps", 1))
	r.info.race_type = r.mode().race_type
	r.info.num_laps = r.laps
	if r.mode().has_clock:
		r.start_time = RaceMode.DEFAULT_START_TIME
	if not r.mode().has_player_start:
		r.player_position = FOLLOW_PLAYER_POSITION
		r.player_direction = FOLLOW_PLAYER_DIRECTION
		r.info.start_beacon = r.player_position
	return r

static func create_default() -> RaceData:
	var r := RaceData.new()
	r.scalars = {
		"RaceStartTime": "0.000000 ", "RaceDensity": "1.000000  1.000000 ",
		"RacePreAudio": "1 1 1 1 1 1 ", "RaceDurAudio": "1 1 1 1 1 1 1 ",
		"BeforeCountDownLength": "0.500000 ", "CountDownLength": "3.000000 ",
		"FinishedLength": "1.500000 ", "CameraTransition": "EndOfPreRaceCamera",
		"FollowMaxDistance": "200.000000 ", "FollowCountdown": "5.000000 ",
	}
	r.layout = ["type", "scalar:RaceStartTime", "laps"]
	for k in ["RaceDensity", "RacePreAudio", "RaceDurAudio", "BeforeCountDownLength",
			"CountDownLength", "FinishedLength", "CameraTransition", "FollowMaxDistance",
			"FollowCountdown"]:
		r.layout.append("scalar:" + k)
	r.layout.append_array(["player", "checkpoints", "opponents", "timer_triggers", "triggers", "shortcuts", "powerups", "props"])
	r.ensure_ambients_slot()
	r.ensure_trains_slot()
	return r

# ------------------------------------------------------- controlled ambients

## Top-level keys that come AFTER `numControlledAmbients` in the sample races (when the block is missing from a
## race the new one goes in front of the first of them).
const AFTER_AMBIENTS: PackedStringArray = ["NumPreRaceCameras", "numControlledTrains", "numAutoCopNodes", "numSounds"]

## Makes sure `layout` has the "ambients" token (a race may not have the block yet, then it is written only once it
## holds an ambient). It goes in front of the first section that follows it in the samples, else at the end.
func ensure_ambients_slot() -> void:
	if layout.has("ambients"):
		return
	for i in layout.size():
		var token := layout[i]
		if token == "trains":
			layout.insert(i, "ambients")
			return
		if token.begins_with("raw:"):
			var idx := int(token.substr(4))
			if idx < raw_entries.size() and not raw_entries[idx].is_empty():
				var t := TextUtil.tokens(raw_entries[idx][0])
				if not t.is_empty() and AFTER_AMBIENTS.has(t[0]):
					layout.insert(i, "ambients")
					return
	layout.append("ambients")

## Top-level keys that come AFTER `numControlledTrains` in the sample races (it is in front of both in all but four of
## the 28 races that have trains; in front of NumPreRaceCameras in about half of them, so that one is not used).
const AFTER_TRAINS: PackedStringArray = ["numAutoCopNodes", "numSounds"]

## Same as ensure_ambients_slot() for the trams (`numControlledTrains`).
func ensure_trains_slot() -> void:
	if layout.has("trains"):
		return
	for i in layout.size():
		var token := layout[i]
		if token.begins_with("raw:"):
			var idx := int(token.substr(4))
			if idx < raw_entries.size() and not raw_entries[idx].is_empty():
				var t := TextUtil.tokens(raw_entries[idx][0])
				if not t.is_empty() and AFTER_TRAINS.has(t[0]):
					layout.insert(i, "trains")
					return
	layout.append("trains")

## Old project files (and a race opened before ambients / trams were modelled) hold `numControlledAmbients` / `numControlledTrains`
## and every `ControlledAmbient` / `ControlledTrain` block as raw sections: turn them into `ambients` / `trains`. The raw entries stay in `raw_entries`
## (their indices are referenced by the layout) but are no longer written.
func adopt_raw_ambients() -> void:
	var new_layout := PackedStringArray()
	for token in layout:
		if not token.begins_with("raw:"):
			new_layout.append(token)
			continue
		var idx := int(token.substr(4))
		var lines: PackedStringArray = raw_entries[idx] if idx < raw_entries.size() else PackedStringArray()
		var key := ""
		if not lines.is_empty():
			var t := TextUtil.tokens(lines[0])
			key = t[0] if not t.is_empty() else ""
		if key == "numControlledAmbients":
			ambients_in_file = true
			if not new_layout.has("ambients"):
				new_layout.append("ambients")
			continue
		if key == "numControlledTrains":
			trains_in_file = true
			if not new_layout.has("trains"):
				new_layout.append("trains")
			continue
		if key == "ControlledTrain" and lines.size() >= 3:
			var tblock: Array[String] = []
			for i in range(2, lines.size() - 1):
				tblock.append(lines[i])
			var tr := ControlledTrain.parse(tblock)
			if tr != null:
				tr.keep_source(lines)
				trains.append(tr)
				trains_in_file = true
				if not new_layout.has("trains"):
					new_layout.append("trains")
				continue
		if key == "ControlledAmbient" and lines.size() >= 3:
			var block: Array[String] = []
			for i in range(2, lines.size() - 1):
				block.append(lines[i])
			var a := ControlledAmbient.parse(block)
			if a != null:
				a.keep_source(lines)
				ambients.append(a)
				ambients_in_file = true
				if not new_layout.has("ambients"):
					new_layout.append("ambients")
				continue
		new_layout.append(token)
	layout = new_layout
	ensure_ambients_slot()
	ensure_trains_slot()

## The most used 3rd value of the nodes in this race (1.0 or 10.0 in the samples), for the nodes of new ambients.
func default_node_value() -> float:
	var counts := {}
	for a in ambients:
		for n in a.nodes:
			counts[n.speed] = int(counts.get(n.speed, 0)) + 1
	var best := 1.0
	var best_n := 0
	for v in counts:
		if int(counts[v]) > best_n:
			best_n = int(counts[v])
			best = float(v)
	return best
