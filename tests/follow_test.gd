extends SceneTree
## Headless check of follow races (RaceType follow: no checkpoints, no player start, one leader car).
##   1. a follow race built in code: its header, the follow settings, checkpoints not exported, round trip
##   2. every `RaceType follow` .rac found under the given folder (recursively) loads as the follow mode and
##      survives load -> save -> load
## Run:  godot --headless --path . -s tests/follow_test.gd -- /path/to/races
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
	r.mode_id = "follow"
	r.player_position = RaceData.FOLLOW_PLAYER_POSITION
	r.player_direction = RaceData.FOLLOW_PLAYER_DIRECTION
	r.checkpoints.append(CheckpointData.new()) # not allowed in a follow race: kept in the project, never exported
	var leader := OpponentData.new()
	leader.car_type = OpponentData.FOLLOW_CAR_TYPE
	leader.other_lines = OpponentData.default_lines()
	r.opponents.append(leader)

	_check(RaceMode.detect("follow", 1).id == "follow", "RaceType follow is detected as the follow mode")
	_check(r.mode().race_type == "follow", "the follow mode writes RaceType follow")
	_check(not r.mode().has_checkpoints and not r.mode().has_player_start and r.mode().single_opponent,
		"follow: no checkpoints, no player start, one opponent")
	_check(r.mode().issues(r).size() == 1, "one issue: the checkpoint that will not be exported")
	r.opponents.clear()
	_check(r.mode().issues(r).size() == 2, "two issues once the leader is gone")
	r.opponents.append(leader)

	r.follow_max_distance = 150.0
	r.follow_countdown = 7.5
	var text := RaceFile.serialize_race(r)
	_check(text.contains("RaceType follow"), "exports RaceType follow")
	_check(text.contains("numCheckpoints 0 "), "exports numCheckpoints 0")
	_check(not text.contains("\nCheckpoint "), "exports no Checkpoint lines")
	_check(text.contains("FollowMaxDistance 150.000000 "), "exports the edited FollowMaxDistance")
	_check(text.contains("FollowCountdown 7.500000 "), "exports the edited FollowCountdown")
	_check(text.contains("numOpponents 1 "), "exports the leader")

	var tmp := "user://_follow_test.rac"
	var fh := FileAccess.open(tmp, FileAccess.WRITE)
	fh.store_string(text)
	fh.close()
	var b := RaceFile.load_race(tmp)
	_check(b != null, "the exported follow race loads again")
	if b != null:
		_check(b.mode_id == "follow", "... as the follow mode")
		_check(is_equal_approx(b.follow_max_distance, 150.0) and is_equal_approx(b.follow_countdown, 7.5),
			"... with its follow settings")
		_check(b.checkpoints.is_empty() and b.opponents.size() == 1, "... with no checkpoints and one leader")
		_check(RaceFile.serialize_race(b) == text, "... and exports the same text")

func _samples(dir_path: String) -> void:
	var found := 0
	for path in _rac_files(dir_path):
		var head := FileAccess.get_file_as_string(path).get_slice("\n", 0).strip_edges()
		if head != "RaceType follow":
			continue
		found += 1
		var a := RaceFile.load_race(path)
		if a == null:
			_check(false, "%s loads (%s)" % [path.get_file(), RaceFile.last_error])
			continue
		var text_a := RaceFile.serialize_race(a)
		var fh := FileAccess.open("user://_follow_rt.rac", FileAccess.WRITE)
		fh.store_string(text_a)
		fh.close()
		var b := RaceFile.load_race("user://_follow_rt.rac")
		var ok := a.mode_id == "follow" and a.checkpoints.is_empty() and a.opponents.size() == 1 \
			and text_a.begins_with("RaceType follow") \
			and b != null and b.mode_id == "follow" and RaceFile.serialize_race(b) == text_a
		_check(ok, "%s  mode=%s opponents=%d shortcuts=%d" % [path.get_file(), a.mode_id, a.opponents.size(), a.shortcuts.size()])
	_check(found > 0, "found %d follow race(s) under %s" % [found, dir_path])

func _rac_files(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() == "rac":
			out.append(dir_path.path_join(f))
	for d in DirAccess.get_directories_at(dir_path):
		out.append_array(_rac_files(dir_path.path_join(d)))
	return out
