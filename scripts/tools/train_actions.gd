class_name TrainActions
extends RefCounted
## Undoable controlled tram operations shared by the Scripted Events tool (placing) and the Edit tool.

static func selected() -> Array[ControlledTrain]:
	var out: Array[ControlledTrain] = []
	for it in Editor.selection:
		if it is ControlledTrain:
			out.append(it)
	return out

## A new, not yet inserted tram at `pos` facing `yaw` (radians, atan2(x, z)).
static func create(pos: Vector3, yaw: float, speed: float) -> ControlledTrain:
	var tr := ControlledTrain.new()
	tr.position = pos
	tr.yaw = yaw
	tr.speed = speed
	return tr

## Append a tram to the race (ONE undo step).
static func add(tr: ControlledTrain) -> void:
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.trains, tr, -1, "Add tram"))

## Delete the given trams (ONE undo step). The `Event 12` lines of the triggers that start a deleted tram are removed with
## it, and the numbers of the ones that count past it are lowered, so the other links stay on the right tram.
static func delete(doomed: Array[ControlledTrain]) -> void:
	if doomed.is_empty():
		return
	var trains := Editor.race.trains
	Editor.history.begin_group("Delete trams" if doomed.size() > 1 else "Delete tram")
	var links := TriggerLinks.detach_deleted(TriggerLinks.EVENT_TRAIN, trains, doomed)
	for tr in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(trains, tr, "Delete tram"))
	Editor.history.end_group()
	Editor.clear_selection()
	if links > 0:
		Editor.notify("Deleted. %d trigger event(s) removed or renumbered." % links)

## Del / Backspace: the selected trams. False if none was selected.
static func delete_selected() -> bool:
	var doomed := selected()
	if doomed.is_empty():
		return false
	delete(doomed)
	return true
