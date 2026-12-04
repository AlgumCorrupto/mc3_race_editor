extends SceneTree
## Headless check of the trigger -> opponent links (`Event 16 <opponent index> 4 0.000000 -111 -222`, probably the opponent
## nitro event: the same layout as the MC2 exporter's `Event 15`). Not run where it was written (no Godot): run it first.
##   godot --headless --path . -s tests/nitro_link_test.gd
##   godot --headless --path . -s tests/nitro_link_test.gd -- /path/to/races    (also checks every .rac under it, recursively)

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
	print("nitro_link_test: ", "OK" if failures == 0 else "%d FAILED" % failures)
	quit(1 if failures > 0 else 0)

## Every `Event 16` of the sample races names an opponent that exists.
func _files(dir_path: String) -> void:
	var events := 0
	for path in _rac_files(dir_path):
		var race := RaceFile.load_race(path)
		if race == null:
			check(false, "load " + path)
			continue
		for t in TriggerLinks.all_triggers(race):
			for e in t.events:
				if e.type_id == TriggerLinks.EVENT_NITRO:
					events += 1
					check(TriggerLinks.target_of(e, race) is OpponentData, path.get_file() + ": Event 16 names an existing opponent")
	print("nitro_link_test: %d Event 16 lines" % events)

func _rac_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() == "rac":
			out.append(dir_path.path_join(f))
	for d in DirAccess.get_directories_at(dir_path):
		out.append_array(_rac_files(dir_path.path_join(d)))
	return out

func _new_opponent(x: float) -> OpponentData:
	var o := OpponentData.new()
	o.car_type = "test_car"
	o.position = Vector3(x, 0, 0)
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.opponents, o, -1, "Add opponent"))
	return o

func _actions() -> void:
	Editor.history.clear()
	var race := Editor.race
	var base := race.opponents.size()
	var o0 := _new_opponent(0.0)
	var o1 := _new_opponent(10.0)
	var t := TriggerLinks.add_timer(5.0)

	var e := TriggerLinks.link(t, o1)
	check(e != null and e.type_id == 16, "link writes an Event 16")
	check(e != null and e.args == PackedStringArray([str(base + 1), "4", "0.000000", "-111", "-222"]), "the new Event 16 carries the opponent index and the usual trailing values")
	check(TriggerLinks.is_linked(t, o1) and not TriggerLinks.is_linked(t, o0), "is_linked tells which opponent")
	check(TriggerLinks.link(t, o1) == null, "the same link is not made twice")
	check(TriggerLinks.opponents_of(t) == [o1], "opponents_of lists the opponent")
	check(TriggerLinks.triggers_for(o1) == [t], "triggers_for lists the trigger")
	check(TriggerLinks.target_of(e) == o1, "target_of resolves the event to the opponent")
	check(TriggerLinks.ambients_of(t).is_empty() and TriggerLinks.trains_of(t).is_empty(), "an opponent link is not an ambient or tram link")
	check(TriggerLinks.ambient_index(e) == -1, "an Event 16 is not an ambient start")

	# Written and read back.
	var text := t.serialize()
	var block: Array[String] = []
	for i in range(2, text.size() - 1):
		block.append(text[i])
	var back := TriggerData.parse(block)
	check(back.events.size() == 1 and back.events[0].type_id == 16 and TriggerLinks.target_index(back.events[0]) == base + 1, "opponent link written and read back")
	check("\n".join(text).contains("Event 16  %d  4  0.000000  -111  -222" % (base + 1)), "the .rac line looks like the ones of the sample races")

	# One undo step.
	Editor.history.undo()
	check(t.events.is_empty(), "one undo removes the opponent link")
	Editor.history.redo()
	check(t.events.size() == 1, "redo brings it back")

	# A link to an opponent that is not there is reported.
	var ghost := EventData.new()
	ghost.type_id = 16
	ghost.args = PackedStringArray(["99", "4", "0.000000", "-111", "-222"])
	t.events.append(ghost)
	check(TriggerLinks.target_of(ghost) == null, "a number past the last opponent resolves to nothing")
	var warned := false
	for w in TriggerLinks.warnings():
		if w["item"] == t:
			warned = true
	check(warned, "a link to a missing opponent is reported")
	t.events.erase(ghost)

	check(TriggerLinks.is_target(o0) and TriggerLinks.is_target(o1), "opponents are start targets")
	print("nitro_link_test: actions done")
