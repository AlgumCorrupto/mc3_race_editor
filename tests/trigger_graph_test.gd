extends SceneTree
## Headless check of the trigger -> event links the Trigger graph edits:
##   godot --headless --path . -s tests/trigger_graph_test.gd
## Goes through the Editor autoload (history, race), which does not exist yet in _init(), so the checks run in _initialize().

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

## Token of the "needs trigger" flag (the 4th one of the Properties line) as the export writes it for `a`.
func _flag(a: ControlledAmbient) -> String:
	for line in a.serialize_for(TriggerLinks.is_started(a)):
		var tk := TextUtil.tokens(line)
		if tk.size() > 3 and tk[0] == "Properties":
			return tk[3]
	return ""

func _initialize() -> void:
	Editor.history.clear()
	var race := Editor.race
	var path0: Array[Vector3] = [Vector3(0, 0, 50)]
	var path1: Array[Vector3] = []
	var a0 := AmbientActions.create("va_civic_sh", Vector3(0, 0, 0), 0.0, 20.0, "StartToEndPath", path0)
	var a1 := AmbientActions.create("va_taxi_d", Vector3(30, 0, 0), 0.0, 20.0, "StartToEndPath", path1)
	AmbientActions.add(a0)
	AmbientActions.add(a1)
	var base_timers := race.timer_triggers.size()

	# A new timer is ONE undo step and sorts by its value.
	var t_late := TriggerLinks.add_timer(30.0)
	var t_early := TriggerLinks.add_timer(2.5)
	check(race.timer_triggers.size() == base_timers + 2 and t_early.kind == TriggerData.Kind.TIMER, "timers are added")
	var order := TriggerLinks.all_triggers()
	check(order.find(t_early) < order.find(t_late), "timed triggers come sorted by their timer")
	Editor.history.undo()
	check(race.timer_triggers.size() == base_timers + 1, "one undo removes one timer")
	Editor.history.redo()

	# Nothing starts a0 yet: no warning (an ambient without a trigger runs from the start), and the flag is written 0.
	var warned := false
	for w in TriggerLinks.warnings():
		if w["item"] == a0:
			warned = true
	check(not warned, "an ambient no trigger starts is not reported")
	check(not TriggerLinks.is_started(a0) and _flag(a0) == "0", "not started by a trigger: needs-trigger flag written 0")

	# Linking: Event 10 <index>, ONE undo step, no duplicates.
	var e := TriggerLinks.link(t_early, a0)
	check(e != null and e.type_id == 10 and e.args[0] == "0", "link writes `Event 10 0`")
	check(TriggerLinks.is_linked(t_early, a0) and not TriggerLinks.is_linked(t_early, a1), "is_linked tells which ambient")
	check(TriggerLinks.link(t_early, a0) == null, "the same link is not made twice")
	var starters := TriggerLinks.triggers_for(a0)
	check(starters.size() == 1 and starters[0] == t_early, "triggers_for lists the trigger")
	var started := TriggerLinks.ambients_of(t_early)
	check(started.size() == 1 and started[0] == a0, "ambients_of lists the ambient")
	check(TriggerLinks.is_started(a0) and _flag(a0) == "1", "started by a trigger: needs-trigger flag written 1 automatically")
	check(not TriggerLinks.is_started(a1) and _flag(a1) == "0", "an ambient no trigger starts keeps flag 0")

	# A second link copies what follows the index of an existing Event 10.
	e.args = PackedStringArray(["0", "7", "7"])
	var e1 := TriggerLinks.link(t_late, a1)
	check(e1 != null and e1.args == PackedStringArray(["1", "7", "7"]), "a new link copies the other args of an existing Event 10")

	# It is written to the file text and read back.
	var text := t_early.serialize()
	var block: Array[String] = []
	for i in range(2, text.size() - 1):
		block.append(text[i])
	var back := TriggerData.parse(block)
	check(back.kind == TriggerData.Kind.TIMER and is_equal_approx(back.timer, 2.5) and back.events.size() == 1 and TriggerLinks.ambient_index(back.events[0]) == 0, "timer + link written and read back")

	# Unlink: ONE undo step.
	TriggerLinks.unlink(t_early, e)
	check(t_early.events.is_empty(), "unlink removes the event")
	check(not TriggerLinks.is_started(a0) and _flag(a0) == "0", "unlinked: the flag goes back to 0")
	Editor.history.undo()
	check(t_early.events.size() == 1, "undo brings the link back")
	check(TriggerLinks.is_started(a0) and _flag(a0) == "1", "undo: the flag is 1 again")

	# A link to an ambient that is not there is reported, and is not resolved.
	var ghost := EventData.new()
	ghost.type_id = 10
	ghost.args = PackedStringArray(["99"])
	t_late.events.append(ghost)
	check(TriggerLinks.ambient_of(ghost) == null and TriggerLinks.ambient_index(ghost) == 99, "a number past the last ambient resolves to nothing")
	var ghost_warned := false
	for w in TriggerLinks.warnings():
		if w["item"] == t_late:
			ghost_warned = true
	check(ghost_warned, "a link to a missing ambient is reported")
	var other := EventData.new()
	other.type_id = 22
	other.args = PackedStringArray(["87", "0"])
	check(TriggerLinks.ambient_index(other) == -1, "other event types are not ambient starts")

	# Deleting a timer takes its links with it, and undo restores both.
	TriggerLinks.delete_trigger(t_late)
	check(not race.timer_triggers.has(t_late), "delete removes the timer")
	Editor.history.undo()
	check(race.timer_triggers.has(t_late) and t_late.events.has(e1), "undo restores the timer with its events")

	print("trigger_graph_test: ", "OK" if failures == 0 else "%d FAILED" % failures)
	quit(1 if failures > 0 else 0)
