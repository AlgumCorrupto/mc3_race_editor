class_name EditorTool
extends RefCounted
## Base class for top-level tools. The toolbar is hierarchical:
##   row 1  the tools                       (EditorTool)
##   row 2  the active tool's subtools      (`subtools`, `subtool`)
##   row 3  the active tool's properties    (`build_options`)
## The active tool also receives viewport input.
## To add a tool: subclass this, set the fields in _init, add it to ToolRegistry.

var id: StringName
var display_name: String
var hint: String = "" ## shown in the status bar while active
var shortcut_key: Key = KEY_NONE
## Physics layers this tool's viewport picking (RaceViewport.pick / pick_hit, including the default
## click-to-select) can hit. Drop RaceViewport.LAYER_CHECKPOINTS to make checkpoints unclickable.
var pick_mask: int = RaceViewport.PICK_ALL

signal subtool_changed
## Subtools shown in toolbar row 2: [{ "id": StringName, "name": String, "hint": String }].
## Empty = the tool has none (row 2 is hidden).
var subtools: Array[Dictionary] = []
var subtool: StringName = &""

func set_subtool(sub_id: StringName) -> void:
	if sub_id == subtool:
		return
	subtool = sub_id
	subtool_changed.emit()

## Hint of the active subtool (falls back to the tool's hint).
func current_hint() -> String:
	for s in subtools:
		if s["id"] == subtool:
			return s.get("hint", hint)
	return hint

func activate() -> void: pass
func deactivate() -> void: pass

## False when the open race has no use for this tool (e.g. the Checkpoint tool in a follow race, which has no
## checkpoints). The toolbar greys it out and Editor.set_tool refuses it.
func is_available() -> bool:
	return true

## Why the tool is unavailable, shown in the status bar and its tooltip.
func unavailable_reason() -> String:
	return ""

## Fill `container` (an HBoxContainer) with this tool's controls.
func build_options(_container: Control) -> void: pass

## Called for mouse/key events in the 3D viewport. Return true if consumed
## (the default click-to-select behaviour is skipped when consumed).
func viewport_input(_vp: RaceViewport, _event: InputEvent) -> bool:
	return false

## Key press while the mouse is over the viewport. Return true if consumed.
func key_input(_vp: RaceViewport, _event: InputEventKey) -> bool:
	return false

## Optional extra drawing/overlay hook, called when the race is rebuilt.
func draw_overlay(_renderer: Node3D) -> void: pass

func _stub_label(container: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.modulate = Color(1, 1, 1, 0.65)
	container.add_child(l)
