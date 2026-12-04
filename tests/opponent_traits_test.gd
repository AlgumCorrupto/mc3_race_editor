extends SceneTree
## Headless check of the opponent cop / non-competitor / personality edits. For every .rac in a folder:
##   - the cop flags found on import match the .rinf's CopCarTypes and exporting does not change that list;
##   - non-competitor and personality edits survive an export + re-import, and undo gives the same .rac back;
##   - toggling a cop on / off changes the exported CopCarTypes.
## Run:  godot --headless --path . -s tests/opponent_traits_test.gd -- /path/to/races

const TMP := "user://opponent_traits_test.rac"

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var dir_path := args[0] if args.size() > 0 else "res://races"
	var failures := 0
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() != "rac":
			continue
		var race := RaceFile.load_race(dir_path.path_join(f))
		if race == null:
			print("FAIL (import) ", f, ": ", RaceFile.last_error)
			failures += 1
			continue
		var problems := _check(race)
		print("OK   " if problems.is_empty() else "FAIL ", f, "  ", ", ".join(problems))
		if not problems.is_empty():
			failures += 1
	print("failures: ", failures)
	quit(1 if failures > 0 else 0)

func _check(race: RaceData) -> PackedStringArray:
	var problems := PackedStringArray()
	var before := RaceFile.serialize_race(race)

	# --- cops: derived from the .rinf, and the list is not rewritten while nothing changed
	var listed := Array(race.info.cop_car_types)
	var cops := 0
	for o in race.opponents:
		if o.is_cop:
			cops += 1
	if cops != listed.size():
		problems.append("cops %d != CopCarTypes %d" % [cops, listed.size()])
	race.sync_cop_types()
	if Array(race.info.cop_car_types) != listed:
		problems.append("sync changed an unchanged cop list")
	if race.opponents.is_empty():
		return problems

	# --- toggling a cop changes the list, toggling back restores its size
	var o0 := race.opponents[0]
	var was := o0.is_cop
	o0.is_cop = not was
	race.sync_cop_types()
	if race.info.cop_car_types.size() != listed.size() + (-1 if was else 1):
		problems.append("cop toggle did not change CopCarTypes")
	o0.is_cop = was
	race.sync_cop_types()
	if race.info.cop_car_types.size() != listed.size():
		problems.append("cop toggle back did not restore CopCarTypes")

	# --- non-competitor + personality on every opponent, then export + re-import
	var cmds: Array[EditorCommand] = []
	for o in race.opponents:
		var want := not OpponentTraits.is_non_competitor(o)
		var c1 := OpponentTraits.set_non_competitor(o, want)
		if c1 == null:
			problems.append("no command for non-competitor")
			continue
		c1.do_it(race)
		cmds.append(c1)
		var c2 := OpponentTraits.set_personality(o, "UseNitro", "1")
		if c2 != null:
			c2.do_it(race)
			cmds.append(c2)
		if OpponentTraits.is_non_competitor(o) != want or OpponentTraits.personality_value(o, "UseNitro") != "1":
			problems.append("edit not applied")
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string(RaceFile.serialize_race(race))
	f.close()
	var back := RaceFile.load_race(TMP)
	if back == null:
		problems.append("edited race does not load: " + RaceFile.last_error)
	else:
		if back.opponents.size() != race.opponents.size():
			problems.append("opponent count changed")
		else:
			for i in race.opponents.size():
				var a := race.opponents[i]
				var b := back.opponents[i]
				if OpponentTraits.is_non_competitor(a) != OpponentTraits.is_non_competitor(b):
					problems.append("non-competitor lost in opponent %d" % i)
				if OpponentTraits.personality_value(b, "UseNitro") != "1":
					problems.append("personality lost in opponent %d" % i)

	# --- undo everything: same .rac as before
	for i in range(cmds.size() - 1, -1, -1):
		cmds[i].undo_it(race)
	if RaceFile.serialize_race(race) != before:
		problems.append("undo does not restore the .rac")

	# --- remove the personality entries again: numPersonality 0 and no block
	for o in race.opponents:
		for key in ["UseNitro", "UseBurnoutStart"]:
			var c := OpponentTraits.set_personality(o, key, "")
			if c != null:
				c.do_it(race)
		if OpponentTraits.personality_value(o, "UseNitro") != "" or OpponentTraits.personality_value(o, "UseBurnoutStart") != "":
			problems.append("personality not removed")

	# --- fill_personality (what opening a race does): every entry exists again, none is left unset
	for o in race.opponents:
		OpponentTraits.fill_personality(o, race)
		for key in OpponentTraits.PERSONALITY_KEYS:
			if OpponentTraits.personality_value(o, key) != OpponentTraits.PERSONALITY_DEFAULT:
				problems.append("personality %s not filled in" % key)
	return problems
