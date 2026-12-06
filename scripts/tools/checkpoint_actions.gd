class_name CheckpointActions
extends RefCounted
## Undoable checkpoint operations shared by the Checkpoint and Edit tools.

static func selected() -> Array[CheckpointData]:
	var out: Array[CheckpointData] = []
	for it in Editor.selection:
		if it is CheckpointData:
			out.append(it)
	return out

## Reference checkpoint for new ones: the selected one, else the last.
static func _reference() -> CheckpointData:
	var sel := selected()
	if not sel.is_empty():
		return sel[0]
	var cps := Editor.race.checkpoints
	return cps.back() if not cps.is_empty() else null

## Index a new checkpoint is inserted at: after the reference, else the end.
static func insert_index() -> int:
	var ref := _reference()
	var race := Editor.race
	return race.checkpoints.find(ref) + 1 if ref != null else race.checkpoints.size()

## A new (not yet inserted) checkpoint; it inherits the neighbour's look. With `at_index`
## (where it will be inserted) the neighbour is the checkpoint before that slot (or the
## first one when inserting at 0); without it, the reference checkpoint is used.
static func create(position: Vector3, radius: float, at_index: int = -1) -> CheckpointData:
	var ref := _reference()
	if at_index >= 0:
		var cps := Editor.race.checkpoints
		if cps.is_empty():
			ref = null
		else:
			ref = cps[clampi(at_index - 1, 0, cps.size() - 1)]
	var cp := CheckpointData.new()
	cp.position = position
	cp.radius = radius
	if ref != null:
		cp.param_a = ref.param_a
		cp.param_c = ref.param_c
		cp.marker_size = ref.marker_size
		cp.param_d = ref.param_d # frenzy: the neighbour's time bonus
	elif Editor.race.mode().checkpoint_time_bonus:
		cp.param_d = RaceMode.DEFAULT_TIME_BONUS
	return cp

## Insert a new checkpoint (one undo step) and select it.
static func add(position: Vector3, radius: float) -> void:
	var cp := create(position, radius)
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.checkpoints, cp, insert_index(), "Add checkpoint"))
	Editor.select([cp])

static func delete_selected() -> void:
	var doomed := selected()
	if doomed.is_empty():
		return
	if doomed.size() > 1:
		Editor.history.begin_group("Delete checkpoints")
	for cp in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(Editor.race.checkpoints, cp, "Delete checkpoint"))
	if doomed.size() > 1:
		Editor.history.end_group()

## Move the selected checkpoint to `new_index` in the chain (one undo step; scrubbing merges).
## The chain order is the checkpoint order, so this changes which one comes next / is the
## start / finish. Only the first selected checkpoint moves.
static func move_selected_to(new_index: int) -> void:
	var sel := selected()
	if sel.is_empty():
		return
	var cps := Editor.race.checkpoints
	var cp := sel[0]
	var target := clampi(new_index, 0, cps.size() - 1)
	if cps.find(cp) == target:
		return
	Editor.history.execute(ArrayMoveCommand.new(cps, cp, target, "Move checkpoint in chain"))

## Shift the selected checkpoint one slot earlier (-1) or later (+1).
static func nudge_selected(delta: int) -> void:
	var sel := selected()
	if sel.is_empty():
		return
	move_selected_to(Editor.race.checkpoints.find(sel[0]) + delta)
