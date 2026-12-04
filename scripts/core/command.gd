class_name EditorCommand
extends RefCounted
## Base class for every undoable edit.
##
## All changes to the race MUST go through Editor.history.execute(cmd).
## Never mutate Editor.race directly from a tool or UI panel.

## Human readable text shown in Edit > Undo "<description>".
var description: String = "Command"

## Commands with the same non-empty merge_key that are executed back-to-back
## within MERGE_WINDOW_MSEC are merged into one undo step (e.g. dragging a
## gizmo or scrubbing a spin box).
var merge_key: String = ""

## Apply the change. Called on first execute and on redo.
func do_it(_race: RaceData) -> void:
	push_error("%s.do_it() not implemented" % get_script().resource_path)

## Revert the change.
func undo_it(_race: RaceData) -> void:
	push_error("%s.undo_it() not implemented" % get_script().resource_path)

## Return true and absorb `other` if it can be merged into this command.
func try_merge(_other: EditorCommand) -> bool:
	return false
