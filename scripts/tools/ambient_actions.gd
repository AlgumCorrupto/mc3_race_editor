class_name AmbientActions
extends RefCounted
## Undoable controlled ambient operations shared by the Scripted Events tool (placing) and the Edit tool
## (properties, move, rotate, path nodes, speed, delete).
##
## New ambients are APPENDED to RaceData.ambients: triggers refer to them by index (`Event 10 <index>`),
## so adding one never renumbers the others. Deleting one does (see delete()).

## Shorter than this (metres) between two clicks is a click that did not move: no new node.
const MIN_NODE_GAP := 1.0

static func selected() -> Array[ControlledAmbient]:
	var out: Array[ControlledAmbient] = []
	for it in Editor.selection:
		if it is ControlledAmbient:
			out.append(it)
	return out

## A node for a new path point: facing is worked out when the block is written, the 3rd value is the race's usual one.
static func new_node(p: Vector3) -> ControlledAmbient.PathNode:
	return ControlledAmbient.PathNode.new(p, Vector3.ZERO, Editor.race.default_node_value())

## A new, not yet inserted ambient: the vehicle at `pos` facing `yaw` (radians, atan2(x, z)) and the path nodes after it.
static func create(model: String, pos: Vector3, yaw: float, speed: float, motion_type: String, needs_trigger: bool,
		points: Array[Vector3]) -> ControlledAmbient:
	var a := ControlledAmbient.new()
	a.vehicle = model
	a.position = pos
	a.yaw = yaw
	a.speed = speed
	a.motion_path_type = motion_type
	a.needs_trigger = needs_trigger
	a.start_node = ControlledAmbient.PathNode.new(pos, Vector3.ZERO, Editor.race.default_node_value())
	for p in points:
		a.nodes.append(new_node(p))
	a.set_has_path(not points.is_empty())
	return a

## Append a finished ambient to the race (ONE undo step).
static func add(a: ControlledAmbient) -> void:
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.ambients, a, -1, "Add controlled ambient"))

## Delete the given ambients (ONE undo step). The `Event 10` lines of the triggers that start a deleted ambient are removed
## with it, and the numbers of the ones that count past it are lowered, so the other links stay on the right ambient.
static func delete(doomed: Array[ControlledAmbient]) -> void:
	if doomed.is_empty():
		return
	var ambients := Editor.race.ambients
	Editor.history.begin_group("Delete controlled ambients" if doomed.size() > 1 else "Delete controlled ambient")
	var links := TriggerLinks.detach_deleted(TriggerLinks.EVENT_AMBIENT, ambients, doomed)
	for a in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(ambients, a, "Delete controlled ambient"))
	Editor.history.end_group()
	Editor.clear_selection()
	if links > 0:
		Editor.notify("Deleted. %d trigger event(s) removed or renumbered." % links)

## Del / Backspace: the selected ambients. False if none was selected.
static func delete_selected() -> bool:
	var doomed := selected()
	if doomed.is_empty():
		return false
	delete(doomed)
	return true

## Append a path node at `p` (ONE undo step); returns the node.
static func append_node(a: ControlledAmbient, p: Vector3) -> ControlledAmbient.PathNode:
	var n := new_node(p)
	Editor.history.execute(ArrayInsertCommand.new(a.nodes, n, -1, "Add path node"))
	return n

## Insert a path node into segment `seg` of the path (ONE undo step); returns the node.
static func insert_node(a: ControlledAmbient, seg: int, p: Vector3) -> ControlledAmbient.PathNode:
	var n := new_node(p)
	Editor.history.execute(ArrayInsertCommand.new(a.nodes, n, a.insert_index_for_segment(seg), "Insert path node"))
	return n

static func remove_node(a: ControlledAmbient, n: ControlledAmbient.PathNode) -> void:
	Editor.history.execute(ArrayRemoveCommand.new(a.nodes, n, "Delete path node"))
