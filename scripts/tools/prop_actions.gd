class_name PropActions
extends RefCounted
## Undoable prop operations shared by the Prop tool and its options row.

static func selected() -> Array[PropData]:
	var out: Array[PropData] = []
	for it in Editor.selection:
		if it is PropData:
			out.append(it)
	return out

## A new (not yet inserted) prop.
static func create(type_name: String, position: Vector3, yaw: float, cpv_index: int, start_frame: float) -> PropData:
	var p := PropData.new()
	p.type_name = type_name
	p.position = position
	p.yaw = yaw
	p.cpv_index = cpv_index
	p.start_frame = start_frame
	return p

static func delete(doomed: Array[PropData]) -> void:
	if doomed.is_empty():
		return
	if doomed.size() > 1:
		Editor.history.begin_group("Delete props")
	for p in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(Editor.race.props, p, "Delete prop"))
	if doomed.size() > 1:
		Editor.history.end_group()
	Editor.clear_selection()

static func selected_splines() -> Array[PropSplineData]:
	var out: Array[PropSplineData] = []
	for it in Editor.selection:
		if it is PropSplineData:
			out.append(it)
	return out

## A new spline (not inserted); one undo step for the whole spline.
static func add_spline(sp: PropSplineData) -> void:
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.prop_splines, sp, -1, "Add prop spline"))

static func delete_spline(sp: PropSplineData) -> void:
	Editor.history.execute(ArrayRemoveCommand.new(Editor.race.prop_splines, sp, "Delete prop spline"))
	Editor.clear_selection()

## Del / Backspace: the selected props and prop splines (one undo step).
static func delete_selected() -> bool:
	var doomed := selected()
	var doomed_splines := selected_splines()
	if doomed.is_empty() and doomed_splines.is_empty():
		return false
	if doomed.size() + doomed_splines.size() > 1:
		Editor.history.begin_group("Delete props")
	for p in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(Editor.race.props, p, "Delete prop"))
	for sp in doomed_splines:
		Editor.history.execute(ArrayRemoveCommand.new(Editor.race.prop_splines, sp, "Delete prop spline"))
	if doomed.size() + doomed_splines.size() > 1:
		Editor.history.end_group()
	Editor.clear_selection()
	return true
