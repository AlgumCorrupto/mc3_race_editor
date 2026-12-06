class_name PowerUpActions
extends RefCounted
## Undoable power-up operations shared by the Checkpoint tool's Power-up subtool and the Edit tool (paint races).

static func selected() -> Array[PowerUpData]:
	var out: Array[PowerUpData] = []
	for it in Editor.selection:
		if it is PowerUpData:
			out.append(it)
	return out

## A new (not yet inserted) power-up at `position`, copying everything but the position from `template` (the Power-up
## subtool's settings: radius, spawn interval, types ...).
static func create(position: Vector3, template: PowerUpData) -> PowerUpData:
	var p := template.duplicate_data()
	p.position = position
	return p

## Positions of a row of `count` power-ups: the first at `origin`, the others `spacing` apart along `direction` (horizontal;
## a zero direction lays the row along +X).
static func row_positions(origin: Vector3, direction: Vector3, count: int, spacing: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var d := Vector3(direction.x, 0.0, direction.z)
	d = d.normalized() if d.length() > 0.0001 else Vector3.RIGHT
	for i in maxi(count, 1):
		out.append(origin + d * spacing * i)
	return out

## Add power-ups (ONE undo step for the whole row) and select them.
static func add(list: Array[PowerUpData]) -> void:
	if list.is_empty():
		return
	var many := list.size() > 1
	if many:
		Editor.history.begin_group("Add power-ups")
	for p in list:
		Editor.history.execute(ArrayInsertCommand.new(Editor.race.power_ups, p, -1, "Add power-up"))
	if many:
		Editor.history.end_group()
	var sel: Array = []
	sel.assign(list)
	Editor.select(sel)

static func delete(doomed: Array[PowerUpData]) -> void:
	if doomed.is_empty():
		return
	if doomed.size() > 1:
		Editor.history.begin_group("Delete power-ups")
	for p in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(Editor.race.power_ups, p, "Delete power-up"))
	if doomed.size() > 1:
		Editor.history.end_group()
	Editor.clear_selection()

## Del / Backspace: the selected power-ups. False when none is selected.
static func delete_selected() -> bool:
	var doomed := selected()
	if doomed.is_empty():
		return false
	delete(doomed)
	return true
