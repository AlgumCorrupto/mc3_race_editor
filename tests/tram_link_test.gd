extends SceneTree
## Headless check of the trigger -> tram links (`Event 12 <tram index>`), written with the same pattern as the ambient
## ones (`Event 10`). Not run here (no Godot available when it was written): run it first.
##   godot --headless --path . -s tests/tram_link_test.gd
##   godot --headless --path . -s tests/tram_link_test.gd -- /path/to/races    (also checks every .rac under it, recursively)
## The Editor autoload (history, race) does not exist yet in _init(), so the checks run in _initialize().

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
	print("tram_link_test: ", "OK" if failures == 0 else "%d FAILED" % failures)
	quit(1 if failures > 0 else 0)

## Every `Event 12` of the sample races names a tram that exists, and every tram is started by some trigger.
func _files(dir_path: String) -> void:
	var races := 0
	var events := 0
	for path in _rac_files(dir_path):
		var race := RaceFile.load_race(path)
		if race == null:
			check(false, "load " + path)
			continue
		if race.trains.is_empty():
			continue
		races += 1
		for t in TriggerLinks.all_triggers(race):
			for e in t.events:
				if e.type_id == TriggerLinks.EVENT_TRAIN:
					events += 1
					check(TriggerLinks.target_of(e, race) is ControlledTrain, path.get_file() + ": Event 12 names an existing tram")
		for i in race.trains.size():
			check(not TriggerLinks.triggers_for(race.trains[i], race).is_empty(), path.get_file() + ": tram %d is started by a trigger" % i)
	print("tram_link_test: %d races with trams, %d Event 12 lines" % [races, events])

func _rac_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() == "rac":
			out.append(dir_path.path_join(f))
	for d in DirAccess.get_directories_at(dir_path):
		out.append_array(_rac_files(dir_path.path_join(d)))
	return out

func _actions() -> void:
	Editor.history.clear()
	var race := Editor.race
	var base_trams := race.trains.size()
	var base_ambients := race.ambients.size()
	var tr0 := TrainActions.create(Vector3(0, 0, 0), 0.0, 25.0)
	var tr1 := TrainActions.create(Vector3(50, 0, 0), 0.0, 10.0)
	TrainActions.add(tr0)
	TrainActions.add(tr1)
	var i1 := base_trams + 1
	var no_path: Array[Vector3] = []
	var amb := AmbientActions.create("va_civic_sh", Vector3(0, 0, 30), 0.0, 20.0, "StartToEndPath", false, no_path)
	AmbientActions.add(amb)
	var t := TriggerLinks.add_timer(5.0)

	# A tram that no trigger starts is reported.
	var warned := false
	for w in TriggerLinks.warnings():
		if w["item"] == tr1:
			warned = true
	check(warned, "a tram that no trigger starts is reported")

	# Linking: Event 12 <index> -1 0.000000 -111 -222, ONE undo step, no duplicates.
	var e := TriggerLinks.link(t, tr1)
	check(e != null and e.type_id == 12, "link writes an Event 12")
	check(e != null and e.args == PackedStringArray([str(i1), "-1", "0.000000", "-111", "-222"]), "the new Event 12 carries the tram index and the usual trailing values")
	check(TriggerLinks.is_linked(t, tr1) and not TriggerLinks.is_linked(t, tr0), "is_linked tells which tram")
	check(TriggerLinks.link(t, tr1) == null, "the same link is not made twice")
	var starters := TriggerLinks.triggers_for(tr1)
	check(starters.size() == 1 and starters[0] == t, "triggers_for lists the trigger")
	var started := TriggerLinks.trains_of(t)
	check(started.size() == 1 and started[0] == tr1, "trains_of lists the tram")
	check(TriggerLinks.ambients_of(t).is_empty(), "a tram link is not an ambient link")
	check(TriggerLinks.target_of(e) == tr1, "target_of resolves the event to the tram")
	check(TriggerLinks.ambient_index(e) == -1 and TriggerLinks.ambient_of(e) == null, "an Event 12 is not an ambient start")
	var still_warned := false
	for w in TriggerLinks.warnings():
		if w["item"] == tr1:
			still_warned = true
	check(not still_warned, "the warning is gone once a trigger starts the tram")

	# A tram and an ambient with the same number do not get mixed up.
	check(race.ambients.find(amb) == base_ambients, "test setup: the ambient is at the expected index")
	var e_amb := TriggerLinks.link(t, amb)
	check(e_amb != null and e_amb.type_id == 10, "an ambient still gets an Event 10")
	check(TriggerLinks.event_for(t, amb) == e_amb and TriggerLinks.event_for(t, tr1) == e, "each target finds its own event")
	check(TriggerLinks.ambients_of(t) == [amb] and TriggerLinks.trains_of(t) == [tr1], "ambients_of / trains_of keep them apart")
	Editor.history.undo() # the ambient link
	check(not TriggerLinks.is_linked(t, amb) and TriggerLinks.is_linked(t, tr1), "undo removes only the last link")
	Editor.history.undo() # the tram link
	check(t.events.is_empty(), "one undo removes the tram link")
	Editor.history.redo()
	check(TriggerLinks.is_linked(t, tr1), "redo brings it back")

	# It is written to the file text and read back.
	var text := t.serialize()
	var block: Array[String] = []
	for i in range(2, text.size() - 1):
		block.append(text[i])
	var back := TriggerData.parse(block)
	check(back.events.size() == 1 and back.events[0].type_id == 12 and TriggerLinks.target_index(back.events[0]) == i1, "tram link written and read back")
	check("\n".join(text).contains("Event 12  %d  -1  0.000000  -111  -222" % i1), "the .rac line looks like the ones of the sample races")

	# Unlink: ONE undo step.
	TriggerLinks.unlink(t, e)
	check(t.events.is_empty(), "unlink removes the event")
	Editor.history.undo()
	check(t.events.size() == 1, "undo brings the link back")

	# A link to a tram that is not there is reported, and is not resolved.
	var ghost := EventData.new()
	ghost.type_id = 12
	ghost.args = PackedStringArray(["99", "-1", "0.000000", "-111", "-222"])
	t.events.append(ghost)
	check(TriggerLinks.target_of(ghost) == null and TriggerLinks.target_index(ghost) == 99, "a number past the last tram resolves to nothing")
	var ghost_warned := false
	for w in TriggerLinks.warnings():
		if w["item"] == t:
			ghost_warned = true
	check(ghost_warned, "a link to a missing tram is reported")
	t.events.erase(ghost)

	# Other types stay raw.
	var other := EventData.new()
	other.type_id = 22
	other.args = PackedStringArray(["87", "0"])
	check(TriggerLinks.target_of(other) == null, "type 22 resolves to nothing")
	check(TriggerLinks.is_target(tr0) and TriggerLinks.is_target(amb) and not TriggerLinks.is_target(t), "ambients and trams are start targets, triggers are not")

	print("tram_link_test: actions done (trams in the test race: %d)" % race.trains.size())
