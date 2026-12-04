extends SceneTree
## Headless check of trigger line creation / deletion (undo) and the TriggerBy helpers:
##   godot --headless --path . -s tests/trigger_test.gd
## TriggerActions goes through the Editor autoload (history, race), which does not exist yet in
## _init(), so the checks run in _initialize().

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _initialize() -> void:
	Editor.history.clear()
	var race := Editor.race
	var before := race.triggers.size()

	# Adding a line is ONE undo step.
	var t := TriggerActions.add_line(Vector3(0, 0, 0), Vector3(10, 0, 0))
	check(race.triggers.size() == before + 1 and race.triggers.back() == t, "line appended to the race")
	check(t.kind == TriggerData.Kind.LINE and t.line_b == Vector3(10, 0, 0), "it is a LINE with both ends")
	Editor.history.undo()
	check(race.triggers.size() == before, "one undo removes the line")
	Editor.history.redo()
	check(race.triggers.size() == before + 1, "redo restores it")

	# The line survives the file text.
	var text := t.serialize()
	var block: Array[String] = []
	for i in range(2, text.size() - 1): # between "Trigger" / "{" and "}"
		block.append(text[i])
	var back := TriggerData.parse(block)
	check(back.kind == TriggerData.Kind.LINE and back.line_a.is_equal_approx(t.line_a) and back.line_b.is_equal_approx(t.line_b), "line written and read back")
	check(back.trigger_by.strip_edges() == t.trigger_by.strip_edges(), "TriggerBy written and read back")

	# TriggerBy: one pair changes, the others stay.
	t.trigger_by = "PlayerTriggered 1  OpponentTriggered  -2 "
	check(TriggerActions.trigger_by_get(t, TriggerActions.KEY_PLAYER) == 1, "reads PlayerTriggered")
	check(TriggerActions.trigger_by_get(t, TriggerActions.KEY_OPPONENT) == -2, "reads OpponentTriggered")
	check(not TriggerActions.trigger_by_has(t, TriggerActions.KEY_RESET_PROP), "ResetProp is absent")
	var changed := TriggerActions.trigger_by_with(t, TriggerActions.KEY_PLAYER, 0)
	check(TextUtil.tokens(changed) == PackedStringArray(["PlayerTriggered", "0", "OpponentTriggered", "-2"]), "setting one pair keeps the others")
	t.trigger_by = TriggerActions.trigger_by_with(t, TriggerActions.KEY_RESET_PROP, -2)
	check(TriggerActions.trigger_by_get(t, TriggerActions.KEY_RESET_PROP) == -2, "a missing pair is appended")

	# Delete selected: ONE undo step.
	Editor.select([t])
	check(TriggerActions.delete_selected() and race.triggers.size() == before, "delete removes the selected line")
	Editor.history.undo()
	check(race.triggers.size() == before + 1, "undo brings it back")

	print("trigger_test: ", "OK" if failures == 0 else "%d FAILED" % failures)
	quit(1 if failures > 0 else 0)
