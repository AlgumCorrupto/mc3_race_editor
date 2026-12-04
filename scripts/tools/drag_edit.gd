class_name DragEdit
extends RefCounted
## A live edit (mouse drag) that becomes ONE undo step.
##
## While dragging, values are written straight to the objects (so the viewport
## updates) without touching the history. commit() restores the original values
## and executes SetPropertyCommands, so undo returns to the state before the drag
## and redo re-applies the final one. Several tracked properties form one group.

var label: String
var _edits: Array[Dictionary] = []

func _init(p_label: String) -> void:
	label = p_label

## Start tracking target.prop; returns the index to use with apply().
func track(target: Object, prop: StringName) -> int:
	var v: Variant = target.get(prop)
	_edits.append({"target": target, "prop": prop, "old": v, "new": v})
	return _edits.size() - 1

func apply(index: int, value: Variant) -> void:
	var e := _edits[index]
	e["new"] = value
	(e["target"] as Object).set(e["prop"], value)
	Editor.race.touch()

func commit() -> void:
	var changed: Array[Dictionary] = []
	for e in _edits:
		if e["new"] != e["old"]:
			changed.append(e)
	_restore()
	if changed.is_empty():
		Editor.race.touch()
		return
	if changed.size() > 1:
		Editor.history.begin_group(label)
	for e in changed:
		var cmd := SetPropertyCommand.new(e["target"], e["prop"], e["new"], label)
		cmd.merge_key = "" # a drag never merges into the previous edit
		Editor.history.execute(cmd)
	if changed.size() > 1:
		Editor.history.end_group()

func cancel() -> void:
	_restore()
	Editor.race.touch()

func _restore() -> void:
	for e in _edits:
		(e["target"] as Object).set(e["prop"], e["old"])
