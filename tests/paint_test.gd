extends SceneTree
## Headless check of paint races (RaceType paint: a turf war of unordered capture checkpoints plus power-up collectables).
##   1. a paint race built in code: the mode's flags, the `NumPowerUps` section and its `PowerUp` blocks, the round trip, what
##      another mode writes, the project file
##   2. PowerUpData parses and writes the block shapes of the samples (all types, one type, none, an unknown key)
##   3. every `RaceType paint` .rac found under the given folder (recursively) loads as the paint mode, keeps all its power-ups,
##      writes the power-up section exactly as the file has it, and survives load -> save -> load
## Run:  godot --headless --path . -s tests/paint_test.gd -- /path/to/races
## (without a folder only parts 1 and 2 run)

var failures := 0

func _check(ok: bool, what: String) -> void:
	print("OK   " if ok else "FAIL ", what)
	if not ok:
		failures += 1

func _init() -> void:
	_synthetic()
	_blocks()
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_samples(args[0])
	quit(failures)

func _synthetic() -> void:
	var r := RaceData.create_default()
	r.mode_id = "paint"
	for i in 3:
		var cp := CheckpointData.new()
		cp.position = Vector3(100.0 * i, 0.0, 50.0)
		r.checkpoints.append(cp)
	var m := r.mode()
	_check(RaceMode.detect("paint", 1).id == "paint", "RaceType paint is detected as the paint mode")
	_check(m.race_type == "paint", "the paint mode writes RaceType paint")
	_check(not m.ordered and not m.closed_loop and not m.finish_marker and not m.has_lap_setting(),
		"paint: unordered, no loop, no finish, no lap setting")
	_check(m.has_power_ups and m.uniform_checkpoints and not m.checkpoint_links, "paint: power-ups, uniform checkpoints, no links")
	_check(m.checkpoint_role(0, 3) == RaceMode.CheckpointRole.MIDDLE and m.checkpoint_role(2, 3) == RaceMode.CheckpointRole.MIDDLE,
		"paint: no checkpoint is styled as the start or the finish")
	var pst := m.checkpoint_style(1, 3, r.checkpoints[1])
	_check(pst.label() == "1" and pst.color == Color.WHITE, "paint checkpoints are white and labelled by index")
	_check(m.checkpoint_style(0, 3, r.checkpoints[0]).create_marker(Color.WHITE, r.checkpoints[1]) is NoMarker,
		"... with no model (no arrow) inside, whichever checkpoint is next")
	_check(m.issues(r).is_empty(), "a clean paint race has no issues")
	_check(not RaceMode.by_id("sprint").has_power_ups and RaceMode.by_id("sprint").checkpoint_links, "other modes have no power-ups and keep their links")

	# no power-ups yet: the section is there with a zero count
	var text0 := RaceFile.serialize_race(r)
	_check(text0.contains("NumPowerUps 0 \n\n"), "a paint race without power-ups writes `NumPowerUps 0`")

	var a := PowerUpData.new()
	a.position = Vector3(1.0, 2.0, 3.0)
	var b := PowerUpData.new()
	b.position = Vector3(4.0, 5.0, 6.0)
	b.radius = 7.5
	b.spawn_interval = 12.0
	b.types = PackedStringArray(["Nitro", "Missile"])
	r.power_ups.append(a)
	r.power_ups.append(b)
	var text := RaceFile.serialize_race(r)
	_check(text.contains("RaceType paint\n"), "exports RaceType paint")
	_check(text.contains("NumPowerUps 2 \n\nPowerUp\n{\n\tPosition 1.000000\t2.000000\t3.000000 \n"), "exports NumPowerUps, a blank line and the first block")
	_check(text.contains("\tRadius 7.500000  5.000000  \n"), "... with the edited radius (the second value stays as it was)")
	_check(text.contains("\tSpawnInterval 12.000000 \n\tNumPowerUpTypes 2 \n\t{\n\t\tNitro\n\t\tMissile\n\t}\n}"), "... the respawn time and the type list")
	_check(text.find("NumShortcut") < text.find("NumPowerUps"), "the power-ups come after the shortcuts, as in the samples")
	_check(text.count("PowerUp\n{") == 2, "one block per power-up")

	var tmp := "user://_paint_test.rac"
	var fh := FileAccess.open(tmp, FileAccess.WRITE)
	fh.store_string(text)
	fh.close()
	var c := RaceFile.load_race(tmp)
	_check(c != null, "the exported paint race loads again")
	if c != null:
		_check(c.mode_id == "paint", "... as the paint mode")
		_check(c.power_ups.size() == 2 and c.power_ups[1].types == PackedStringArray(["Nitro", "Missile"])
			and is_equal_approx(c.power_ups[1].radius, 7.5), "... with its power-ups")
		_check(RaceFile.serialize_race(c) == text, "... and exports the same text")

	# another mode: no power-ups in the file, the race keeps them, the Race panel says so
	r.mode_id = "unordered"
	var plain := RaceFile.serialize_race(r)
	_check(not plain.contains("NumPowerUps") and not plain.contains("PowerUp\n{"), "another mode writes no power-ups")
	_check(r.power_ups.size() == 2, "... but the race keeps them")
	_check(r.mode().issues(r).size() == 1, "... and the Race panel reports them")
	r.mode_id = "paint"
	_check(RaceFile.serialize_race(r) == text, "back in paint the export is the same again")

	# project file
	var d := ProjectFile.to_dict(r)
	_check(d.has("power_ups") and (d["power_ups"] as Array).size() == 2, "the project file holds the power-ups")
	var back := ProjectFile.from_dict(d)
	_check(back.power_ups.size() == 2 and back.power_ups[0].uid == a.uid and back.power_ups[1].types == b.types
		and is_equal_approx(back.power_ups[1].spawn_interval, 12.0), "... and reads them back")
	_check(back.mode_id == "paint" and RaceFile.serialize_race(back) == text, "... and the reopened project exports the same text")

	# selection helpers
	_check(SelectionUtil.position_of(a) == Vector3(1.0, 2.0, 3.0), "a power-up has a position for selection and framing")
	var row := PowerUpActions.row_positions(Vector3(10.0, 1.0, 10.0), Vector3(0.0, 5.0, 2.0), 3, 10.0)
	_check(row.size() == 3 and row[0] == Vector3(10.0, 1.0, 10.0) and row[2].is_equal_approx(Vector3(10.0, 1.0, 30.0)),
		"a row runs along the (horizontal) direction, `spacing` apart")
	_check(PowerUpActions.row_positions(Vector3.ZERO, Vector3.ZERO, 2, 4.0)[1].is_equal_approx(Vector3(4.0, 0.0, 0.0)),
		"a row without a direction runs along +X")

func _blocks() -> void:
	var all_types := "\tPosition 258.647552\t0.000000\t550.252319 \n\tRadius 5.000000  5.413971  \n\tHeight 4.000000 \n\tPickupType Powerup\n" \
		+ "\tResetOnLap 1 \n\tMysteryPowerUp 0 \n\tDisableInAIGame 0 \n\tSpawnInterval 3.000000 \n\tNumPowerUpTypes 15 \n\t{\n"
	for t in PowerUpData.ALL_TYPES:
		all_types += "\t\t%s\n" % t
	all_types += "\t}"
	var p := PowerUpData.parse(all_types.split("\n"))
	_check(p.types == PowerUpData.ALL_TYPES and is_equal_approx(p.radius_b, 5.413971) and p.position.is_equal_approx(Vector3(258.647552, 0.0, 550.252319)),
		"a stock block with all 15 types parses")
	_check("\n".join(p.serialize()) == "PowerUp\n{\n" + all_types + "\n}", "... and is written back exactly")

	var one := "\tPosition 1.000000\t0.000000\t2.000000 \n\tRadius 5.000000  5.000000  \n\tHeight 4.000000 \n\tPickupType Powerup\n" \
		+ "\tResetOnLap 1 \n\tMysteryPowerUp 0 \n\tDisableInAIGame 0 \n\tSpawnInterval 3.000000 \n\tNumPowerUpTypes 1 \n\t{\n\t\tMissile\n\t}"
	var q := PowerUpData.parse(one.split("\n"))
	_check(q.types == PackedStringArray(["Missile"]) and "\n".join(q.serialize()) == "PowerUp\n{\n" + one + "\n}", "a one-type block round-trips")

	var none := "\tPosition 1.000000\t0.000000\t2.000000 \n\tRadius 5.000000  5.000000  \n\tHeight 4.000000 \n\tPickupType Powerup\n" \
		+ "\tResetOnLap 1 \n\tMysteryPowerUp 0 \n\tDisableInAIGame 0 \n\tSpawnInterval 3.000000 \n\tNumPowerUpTypes 0 "
	var z := PowerUpData.parse(none.split("\n"))
	_check(z.types.is_empty(), "a block with `NumPowerUpTypes 0` has no type list")
	_check("\n".join(z.serialize()) == "PowerUp\n{\n" + none.trim_suffix(" ") + " \n}", "... and is written without braces for it")

	var odd := PowerUpData.parse((one + "\n\tSomethingNew 7 ").split("\n"))
	_check(odd.extra_lines == PackedStringArray(["SomethingNew 7"]) and "\n".join(odd.serialize()).contains("\tSomethingNew 7\n\tNumPowerUpTypes 1"),
		"an unknown key is kept and written back before the type list")
	_check(PowerUpData.new().types_summary() == "all types" and q.types_summary() == "Missile" and z.types_summary() == "no types",
		"the types summary reads all types / the one type / no types")

func _samples(dir_path: String) -> void:
	var found := 0
	for path in _rac_files(dir_path):
		var original := FileAccess.get_file_as_string(path)
		if original.get_slice("\n", 0).strip_edges() != "RaceType paint":
			continue
		found += 1
		var a := RaceFile.load_race(path)
		if a == null:
			_check(false, "%s loads (%s)" % [path.get_file(), RaceFile.last_error])
			continue
		var text_a := RaceFile.serialize_race(a)
		var fh := FileAccess.open("user://_paint_rt.rac", FileAccess.WRITE)
		fh.store_string(text_a)
		fh.close()
		var b := RaceFile.load_race("user://_paint_rt.rac")
		var ok := a.mode_id == "paint" and a.laps == 1 and not a.power_ups.is_empty() \
			and _power_up_section(original) == _power_up_section(text_a) \
			and b != null and b.mode_id == "paint" and b.power_ups.size() == a.power_ups.size() \
			and RaceFile.serialize_race(b) == text_a and a.mode().issues(a).is_empty()
		_check(ok, "%s  checkpoints=%d power-ups=%d opponents=%d" % [path.get_file(), a.checkpoints.size(), a.power_ups.size(), a.opponents.size()])
	_check(found > 0, "found %d paint race(s) under %s" % [found, dir_path])

## The lines from `NumPowerUps` up to (not including) the next top-level key after the last block, without blank lines or
## line-ending differences: what the power-up section says, whatever the file's line endings.
func _power_up_section(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	var on := false
	for raw in text.split("\n"):
		var l := raw.trim_suffix("\r")
		if l.begins_with("NumPowerUps"):
			on = true
		elif on and l.begins_with("numSounds"):
			break
		if on and l.strip_edges() != "":
			out.append(l)
	return out

func _rac_files(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() == "rac":
			out.append(dir_path.path_join(f))
	for d in DirAccess.get_directories_at(dir_path):
		out.append_array(_rac_files(dir_path.path_join(d)))
	return out
