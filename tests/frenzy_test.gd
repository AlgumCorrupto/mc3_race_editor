extends SceneTree
## Headless check of frenzy races (RaceType frenzy: a clock, per-checkpoint time bonuses, an ambient-car goal, no opponents).
##   1. a frenzy race built in code: its header block, start time, checkpoint bonuses, round trip; the same race in another
##      mode writes none of it
##   2. every `RaceType frenzy` .rac found under the given folder (recursively) loads as the frenzy mode and survives
##      load -> save -> load
## Run:  godot --headless --path . -s tests/frenzy_test.gd -- /path/to/races
## (without a folder only part 1 runs)

var failures := 0

func _check(ok: bool, what: String) -> void:
	print("OK   " if ok else "FAIL ", what)
	if not ok:
		failures += 1

func _init() -> void:
	_synthetic()
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_samples(args[0])
	quit(failures)

func _synthetic() -> void:
	var r := RaceData.create_default()
	r.mode_id = "frenzy"
	for bonus in [4.0, 2.5, 8.0]:
		var cp := CheckpointData.new()
		cp.time_bonus = bonus
		r.checkpoints.append(cp)

	var m := r.mode()
	_check(RaceMode.detect("frenzy", 1).id == "frenzy", "RaceType frenzy is detected as the frenzy mode")
	_check(m.race_type == "frenzy", "the frenzy mode writes RaceType frenzy")
	_check(m.no_opponents and m.has_clock and m.checkpoint_time_bonus and m.writes_specific_params and not m.has_lap_setting(),
		"frenzy: no opponents, a clock, time bonuses, a params block, no lap setting")
	_check(m.ordered and m.closed_loop and not m.finish_marker, "frenzy checkpoints: ordered ring, no finish")
	_check(m.issues(r).is_empty(), "a clean frenzy race has no issues")
	_check(m.checkpoint_style(0, 3, r.checkpoints[0]).label() == "S  +4s", "the first checkpoint's label shows its bonus (S  +4s)")
	_check(m.checkpoint_style(1, 3, r.checkpoints[1]).label() == "1  +2.5s", "a middle checkpoint's label shows its bonus (1  +2.5s)")
	_check(RaceMode.by_id("sprint").checkpoint_style(1, 3, r.checkpoints[1]).label() == "1", "other modes show no bonus")

	# defaults before anything is set
	_check(r.initial_ambients_goal == 5 and r.ambients_goal_increment == 1 and r.final_ambients_goal == 100 \
		and r.initial_player_lives == 3, "the params read their defaults (5 / 1 / 100 / 3) before they are set")

	r.start_time = 17.0
	r.initial_ambients_goal = 7
	r.final_ambients_goal = 300
	var text := RaceFile.serialize_race(r)
	_check(text.contains("RaceType frenzy"), "exports RaceType frenzy")
	_check(text.contains("RaceStartTime 17.000000 "), "exports the start time")
	_check(text.contains("RaceSpecificParams\t\n{\n"), "exports the RaceSpecificParams block")
	_check(text.contains("\tInitialAmbientsPassedGoal 7 \n"), "... with the edited first goal")
	_check(text.contains("\tFinalAmbientsPassedGoal 300 \n"), "... and the edited final goal")
	_check(text.contains("\tAmbientsGoalIncrement 1 \n") and text.contains("\tInitialPlayerLives 3 \n"), "... and the default increment and lives")
	_check(text.find("RaceSpecificParams") < text.find("PlayerPosDir"), "the block sits before PlayerPosDir, as in the samples")
	_check(text.contains("  4.000000  Arrow") and text.contains("  2.500000  Arrow") and text.contains("  8.000000  Arrow"),
		"the checkpoint lines carry their time bonuses")

	var tmp := "user://_frenzy_test.rac"
	var fh := FileAccess.open(tmp, FileAccess.WRITE)
	fh.store_string(text)
	fh.close()
	var b := RaceFile.load_race(tmp)
	_check(b != null, "the exported frenzy race loads again")
	if b != null:
		_check(b.mode_id == "frenzy", "... as the frenzy mode")
		_check(is_equal_approx(b.start_time, 17.0) and b.initial_ambients_goal == 7 and b.final_ambients_goal == 300 \
			and b.ambients_goal_increment == 1 and b.initial_player_lives == 3, "... with its settings")
		_check(b.checkpoints.size() == 3 and is_equal_approx(b.checkpoints[1].time_bonus, 2.5), "... and its checkpoint bonuses")
		_check(RaceFile.serialize_race(b) == text, "... and exports the same text")

	# The same race in another mode: no block, bonuses written as 0, the project keeps both.
	r.mode_id = "sprint"
	var plain := RaceFile.serialize_race(r)
	_check(not plain.contains("RaceSpecificParams"), "another mode writes no RaceSpecificParams block")
	_check(not plain.contains("  4.000000  Arrow") and not plain.contains("  8.000000  Arrow"), "another mode writes the bonuses as 0")
	_check(r.checkpoints[2].time_bonus == 8.0 and r.final_ambients_goal == 300, "... but the race keeps them")
	_check(r.mode().issues(r).size() == 1, "... and the Race panel reports the bonuses that are not written")
	r.mode_id = "frenzy"
	_check(RaceFile.serialize_race(r) == text, "back in frenzy the export is the same again")

	# opponents are reported
	r.opponents.append(OpponentData.new())
	_check(r.mode().issues(r).size() == 1, "a frenzy race with an opponent reports it")
	r.opponents.clear()

	# project file keeps the block
	var d := ProjectFile.to_dict(r)
	_check(d.has("specific_params"), "the project file holds the params block")

func _samples(dir_path: String) -> void:
	var found := 0
	for path in _rac_files(dir_path):
		var head := FileAccess.get_file_as_string(path).get_slice("\n", 0).strip_edges()
		if head != "RaceType frenzy":
			continue
		found += 1
		var a := RaceFile.load_race(path)
		if a == null:
			_check(false, "%s loads (%s)" % [path.get_file(), RaceFile.last_error])
			continue
		var text_a := RaceFile.serialize_race(a)
		var fh := FileAccess.open("user://_frenzy_rt.rac", FileAccess.WRITE)
		fh.store_string(text_a)
		fh.close()
		var b := RaceFile.load_race("user://_frenzy_rt.rac")
		var bonuses := 0
		for c in a.checkpoints:
			if c.time_bonus > 0.0:
				bonuses += 1
		var ok := a.mode_id == "frenzy" and a.opponents.is_empty() and a.laps == 1 \
			and a.specific_params.size() == 4 and text_a.contains("RaceSpecificParams") \
			and b != null and b.mode_id == "frenzy" and RaceFile.serialize_race(b) == text_a \
			and a.mode().issues(a).is_empty()
		_check(ok, "%s  start=%s checkpoints=%d (%d with a bonus) goals=%d/+%d/%d lives=%d" % [path.get_file(),
			str(a.start_time), a.checkpoints.size(), bonuses, a.initial_ambients_goal, a.ambients_goal_increment,
			a.final_ambients_goal, a.initial_player_lives])
	_check(found > 0, "found %d frenzy race(s) under %s" % [found, dir_path])

func _rac_files(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() == "rac":
			out.append(dir_path.path_join(f))
	for d in DirAccess.get_directories_at(dir_path):
		out.append_array(_rac_files(dir_path.path_join(d)))
	return out
