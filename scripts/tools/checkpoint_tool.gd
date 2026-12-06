class_name CheckpointTool
extends EditorTool
## Checkpoint tool (key 3): places checkpoints. Press on the world to place one
## (snapped to the bound mesh) at the tool's Index (0..checkpoint count); keep the
## button held and drag to set its radius. The Index starts at the end of the chain, goes
## up by one after every placement, follows the selection (selecting a checkpoint sets it
## to just after that one) and can be typed in the options row to insert in between.
## The whole gesture is ONE undo step, and the radius you end with is used for the next one.
## Selecting, moving and resizing placed checkpoints is done with the Select / Edit tools.

const DEFAULT_RADIUS := 20.0

var new_radius: float = DEFAULT_RADIUS
## Where the next checkpoint is inserted (clamp with insert_index() before use).
var insert_at: int = 0

var _vp: RaceViewport
var _new_cp: CheckpointData ## being placed: inserted temporarily (no history) until release
var _new_index: int = 0
var _press_pos := Vector2.ZERO
var _dragged := false

func _init() -> void:
	id = &"checkpoint"
	display_name = "Checkpoint"
	hint = "Click to place a checkpoint at the Index; hold and drag to set its radius. Use the Edit tool to change it later."
	shortcut_key = KEY_3
	Editor.race_replaced.connect(func() -> void: insert_at = Editor.race.checkpoints.size())
	Editor.selection_changed.connect(_on_selection_changed)

## Where a checkpoint placed now goes: 0 (before the first) .. count (after the last).
func insert_index() -> int:
	return clampi(insert_at, 0, Editor.race.checkpoints.size())

## Selecting a checkpoint makes the next one go right after it.
func _on_selection_changed() -> void:
	if _new_cp != null:
		return # mid-placement: _finish_place sets the index
	var sel := CheckpointActions.selected()
	if not sel.is_empty():
		insert_at = Editor.race.checkpoints.find(sel[0]) + 1

func is_available() -> bool:
	return Editor.race == null or Editor.race.mode().has_checkpoints

func unavailable_reason() -> String:
	return "%s races have no checkpoints." % Editor.race.mode().display_name

func activate() -> void:
	Editor.notify(hint)

func deactivate() -> void:
	_cancel_place()
	if _vp != null and is_instance_valid(_vp):
		_vp.clear_preview()

func build_options(c: Control) -> void:
	c.add_child(CheckpointToolOptions.new(self))

func viewport_input(vp: RaceViewport, event: InputEvent) -> bool:
	_vp = vp
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _new_cp != null:
			_resize(vp, mm)
			return true
		if mm.button_mask == 0:
			_update_preview(vp, mm.position)
		return false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		return _begin_place(vp, mb) if mb.pressed else _finish_place()
	return false

## Press: place the checkpoint right away (temporarily, without touching the history).
func _begin_place(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var g := vp.pick_placement(mb.position, _reference_y())
	if g.is_empty():
		return true
	_new_index = insert_index() # before the selection changes
	_new_cp = CheckpointActions.create(g["position"], new_radius, _new_index)
	Editor.race.checkpoints.insert(_new_index, _new_cp)
	Editor.race.touch()
	Editor.select([_new_cp])
	_press_pos = mb.position
	_dragged = false
	vp.clear_preview()
	return true

## Held + dragging: the radius follows the cursor's distance from the centre.
func _resize(vp: RaceViewport, mm: InputEventMouseMotion) -> void:
	if not _dragged and mm.position.distance_to(_press_pos) < 4.0:
		return # still a click: keep the default radius
	_dragged = true
	var p: Variant = vp.ray_on_plane(mm.position, _new_cp.position.y)
	if p == null:
		return
	var r := maxf(1.0, Vector2(p.x - _new_cp.position.x, p.z - _new_cp.position.z).length())
	_new_cp.radius = snappedf(r, 1.0) if mm.shift_pressed else r
	Editor.race.touch()

## Release: replace the temporary insert by ONE undoable "Add checkpoint".
func _finish_place() -> bool:
	if _new_cp == null:
		return false
	var cp := _new_cp
	_new_cp = null
	Editor.race.checkpoints.erase(cp)
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.checkpoints, cp, _new_index, "Add checkpoint"))
	Editor.select([cp])
	insert_at = _new_index + 1 # the next one goes right after this one
	if _dragged:
		new_radius = cp.radius # the next checkpoint starts with this radius
	return true

func _cancel_place() -> void:
	if _new_cp == null:
		return
	Editor.race.checkpoints.erase(_new_cp)
	_new_cp = null
	Editor.clear_selection()
	Editor.race.touch()

func key_input(_vp_unused: RaceViewport, ev: InputEventKey) -> bool:
	if ev.keycode == KEY_DELETE or ev.keycode == KEY_BACKSPACE:
		CheckpointActions.delete_selected()
		return true
	return false

func _reference_y() -> float:
	var sel := CheckpointActions.selected()
	if not sel.is_empty():
		return sel[0].position.y
	var cps := Editor.race.checkpoints
	return cps.back().position.y if not cps.is_empty() else 0.0

func _update_preview(vp: RaceViewport, pos: Vector2) -> void:
	var g := vp.pick_placement(pos, _reference_y())
	if g.is_empty():
		vp.clear_preview()
		return
	var c := Color(0.4, 1.0, 0.5, 0.3) if g["snapped"] else Color(1.0, 1.0, 1.0, 0.2)
	vp.show_preview(g["position"], new_radius, c)
