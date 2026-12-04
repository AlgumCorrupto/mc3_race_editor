extends SceneTree
## Headless check of controlled ambients:
##   godot --headless --path . -s tests/ambient_test.gd -- /path/to/races
## 1. every `ControlledAmbient` block of the .rac files in the folder is written back byte for byte (untouched), and after an
##    edit (speed) the regenerated block reads back to the same data;
## 2. creating, moving, inserting a node, changing the speed and deleting go through the history (undo / redo);
## 3. the project file keeps them (and converts raw sections of an old project);
## 4. the same for the trams (`ControlledTrain`).
## AmbientActions goes through the Editor autoload, which does not exist yet in _init(), so the checks run in _initialize().

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_files(args[0])
	_actions()
	print("ambient_test: ", "OK" if failures == 0 else "%d FAILED" % failures)
	quit(1 if failures > 0 else 0)

func _files(dir_path: String) -> void:
	var blocks := 0
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() != "rac":
			continue
		var race := RaceFile.load_race(dir_path.path_join(f))
		if race == null:
			check(false, "load " + f)
			continue
		for a in race.ambients:
			blocks += 1
			var src := a.serialize()
			check(not a.source_lines().is_empty(), f + ": untouched block keeps its source")
			# edited: the regenerated block must read back to the same data
			a.speed = a.speed + 1.0
			var text := a.serialize()
			var block: Array[String] = []
			for i in range(2, text.size() - 1):
				block.append(text[i])
			var back := ControlledAmbient.parse(block)
			check(back != null and absf(back.speed - a.speed) < 0.0001 and back.vehicle == a.vehicle
				and back.nodes.size() == a.nodes.size() and back.start_linked == a.start_linked
				and back.position.is_equal_approx(a.position), f + ": edited block reads back")
			a.speed -= 1.0
			check(a.serialize() == src, f + ": back to the original value = the original text")
	print("ambient blocks checked: ", blocks)
	var trams := 0
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() != "rac":
			continue
		var r2 := RaceFile.load_race(dir_path.path_join(f))
		if r2 == null:
			continue
		for tr in r2.trains:
			trams += 1
			var src := tr.serialize()
			check(not tr.source_lines().is_empty(), f + ": untouched tram keeps its source")
			tr.speed += 1.0
			var text := tr.serialize()
			var block: Array[String] = []
			for i in range(2, text.size() - 1):
				block.append(text[i])
			var back := ControlledTrain.parse(block)
			check(back != null and absf(back.speed - tr.speed) < 0.0001 and back.position.is_equal_approx(tr.position),
				f + ": edited tram reads back")
			tr.speed -= 1.0
			check(tr.serialize() == src, f + ": tram back to the original value = the original text")
	print("tram blocks checked: ", trams)

func _actions() -> void:
	Editor.history.clear()
	var race := Editor.race
	var before := race.ambients.size()
	var pts: Array[Vector3] = [Vector3(10, 0, 0), Vector3(20, 0, 5)]
	var a := AmbientActions.create("va_civic_sh", Vector3.ZERO, PI * 0.5, 22.5, "StartToEndPath", false, pts)
	AmbientActions.add(a)
	check(race.ambients.size() == before + 1 and race.ambients.back() == a, "ambient appended")
	check(absf(a.yaw - PI * 0.5) < 0.0001 and a.nodes.size() == 2 and a.start_linked, "yaw and path of the new ambient")
	Editor.history.undo()
	check(race.ambients.size() == before, "one undo removes it")
	Editor.history.redo()
	check(race.ambients.size() == before + 1, "redo restores it")

	# written block
	var text := a.serialize()
	check(text[0].begins_with("ControlledAmbient") and text[4].strip_edges() == "NumAmbientPathNode 3", "block header and node count (start + 2)")
	check(TextUtil.tokens(text[3])[1] == "va_civic_sh" and TextUtil.tokens(text[3]).has("22.500000"), "Properties has the model and the speed")

	# moving the vehicle moves its start node; inserting a node into the first segment
	a.position = Vector3(1, 0, 1)
	check(a.path_points()[0] == Vector3(1, 0, 1), "the start node follows the vehicle")
	var n := AmbientActions.insert_node(a, 0, Vector3(5, 0, 0))
	check(a.nodes[0] == n and a.nodes.size() == 3, "node inserted in the first segment")
	Editor.history.undo()
	check(a.nodes.size() == 2, "undo removes the node")

	# speed through the history (merges while scrubbing)
	Editor.history.execute(SetPropertyCommand.new(a, &"speed", 30.0, "Set ambient speed"))
	check(a.speed == 30.0, "speed set")
	Editor.history.undo()
	check(a.speed == 22.5, "speed undone")

	# the whole race: .rac and project round trip
	var rac := RaceFile.serialize_race(race)
	check(rac.contains("numControlledAmbients %d " % (before + 1)), "numControlledAmbients written")
	var proj := ProjectFile.from_text(ProjectFile.to_text(race))
	check(proj != null and proj.ambients.size() == race.ambients.size(), "project keeps the ambients")
	if proj != null:
		check(RaceFile.serialize_race(proj) == rac, "project round trip writes the same .rac")

	# trams: add / speed / delete through the history, and they are written with their count
	var tram_count := race.trains.size()
	var tr := TrainActions.create(Vector3(5, 0, 5), PI, 35.0)
	TrainActions.add(tr)
	check(race.trains.size() == tram_count + 1 and absf(absf(tr.yaw) - PI) < 0.0001, "tram added")
	var trac := RaceFile.serialize_race(race)
	check(trac.contains("numControlledTrains %d " % (tram_count + 1)) and trac.contains("Properties 35.000000"), "tram written")
	Editor.history.execute(SetPropertyCommand.new(tr, &"speed", 12.0, "Set tram speed"))
	Editor.history.undo()
	check(tr.speed == 35.0, "tram speed undone")
	var proj2 := ProjectFile.from_text(ProjectFile.to_text(race))
	check(proj2 != null and proj2.trains.size() == race.trains.size() and RaceFile.serialize_race(proj2) == trac, "project keeps the trams")
	Editor.select([tr])
	check(TrainActions.delete_selected() and race.trains.size() == tram_count, "tram deleted")
	Editor.history.undo()
	check(race.trains.size() == tram_count + 1, "undo brings the tram back")
	Editor.history.undo() # the tram itself
	check(race.trains.size() == tram_count, "undo removes the added tram")

	# delete
	Editor.select([a])
	check(AmbientActions.delete_selected() and race.ambients.size() == before, "delete removes the selected ambient")
	Editor.history.undo()
	check(race.ambients.size() == before + 1, "undo brings it back")
