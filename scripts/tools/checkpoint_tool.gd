class_name CheckpointTool
extends EditorTool
## Checkpoint tool (key 3): places checkpoints. Press on the world to place one
## (snapped to the bound mesh) at the tool's Index (0..checkpoint count); keep the
## button held and drag to set its radius. The Index starts at the end of the chain, goes
## up by one after every placement, follows the selection (selecting a checkpoint sets it
## to just after that one) and can be typed in the options row to insert in between.
## The whole gesture is ONE undo step, and the radius you end with is used for the next one.
## Selecting, moving and resizing placed checkpoints is done with the Select / Edit tools.
## Paint races (RaceMode.has_power_ups) add a second subtool, Power-up: click to place a power-up collectable (a row of them
## when Count is above 1: hold and drag to aim the row). Placed power-ups are moved / edited / deleted with the Edit tool.

const DEFAULT_RADIUS := 20.0
const CHECKPOINT := &"checkpoint"
const POWERUP := &"powerup"
const PU_DEADZONE := 4.0 ## pixels before a press on the Power-up subtool counts as a drag (aiming the row)
const COL_PU_PREVIEW := Color(1.0, 0.85, 0.2, 0.3)

var new_radius: float = DEFAULT_RADIUS
## Where the next checkpoint is inserted (clamp with insert_index() before use).
var insert_at: int = 0

## Power-up subtool: the settings every new power-up gets (radius, respawn time, types ...) and how many go in a row.
var power_up := PowerUpData.new()
var row_count: int = 1
var row_spacing: float = PowerUpData.DEFAULT_SPACING

var _sub_checkpoint: Dictionary
var _sub_power_up: Dictionary
var _new_pus: Array[PowerUpData] = [] ## the row being placed: in the race temporarily (no history) until release
var _pu_origin := Vector3.ZERO
var _pu_dir := Vector3.RIGHT ## direction of the next row: the last aimed one (+X to begin with)
var _pu_press := Vector2.ZERO
var _pu_dragged := false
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
	_sub_checkpoint = {"id": CHECKPOINT, "name": "Checkpoint", "hint": hint}
	_sub_power_up = {"id": POWERUP, "name": "Power-up",
		"hint": "Click to place a power-up collectable (with Count above 1: a row; hold and drag to aim it). Move or edit placed ones with the Edit tool."}
	subtool = CHECKPOINT
	Editor.race_replaced.connect(func() -> void: insert_at = Editor.race.checkpoints.size())
	Editor.selection_changed.connect(_on_selection_changed)
	# Only paint races have power-ups: any other mode shows no subtool row at all, as before. A mode change (Race panel, undo /
	# redo) or a different race can add or remove the Power-up subtool.
	Editor.history.changed.connect(_sync_subtools)
	Editor.race_replaced.connect(_sync_subtools)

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
	_sync_subtools()
	Editor.notify(current_hint())

func deactivate() -> void:
	_cancel_place()
	_cancel_row()
	if _vp != null and is_instance_valid(_vp):
		_vp.clear_preview()

func build_options(c: Control) -> void:
	if subtool == POWERUP:
		c.add_child(PowerUpToolOptions.new(self))
	else:
		c.add_child(CheckpointToolOptions.new(self))

## Shows the Power-up subtool only in modes that have power-ups (paint).
func _sync_subtools() -> void:
	if Editor.race == null:
		return
	var want: Array[Dictionary] = []
	if Editor.race.mode().has_power_ups:
		want = [_sub_checkpoint, _sub_power_up]
	var same := want.size() == subtools.size()
	if same:
		for i in want.size():
			if want[i]["id"] != subtools[i]["id"]:
				same = false
	if same:
		return
	_cancel_row()
	subtools = want
	if not Editor.race.mode().has_power_ups:
		subtool = CHECKPOINT
	subtool_changed.emit()

## Switching subtool drops a half-made row and the hover preview of the other one.
func set_subtool(sub_id: StringName) -> void:
	if sub_id != subtool:
		_cancel_row()
		_cancel_place()
		if _vp != null and is_instance_valid(_vp):
			_vp.clear_preview()
	super.set_subtool(sub_id)
	if Editor.current_tool == self:
		Editor.notify(current_hint())

func viewport_input(vp: RaceViewport, event: InputEvent) -> bool:
	_vp = vp
	if subtool == POWERUP:
		return _power_up_input(vp, event)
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
	if ev.keycode == KEY_ESCAPE and not _new_pus.is_empty():
		_cancel_row()
		return true
	if ev.keycode == KEY_DELETE or ev.keycode == KEY_BACKSPACE:
		if subtool == POWERUP and PowerUpActions.delete_selected():
			return true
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

# --------------------------------------------------------- Power-up subtool

func _power_up_input(vp: RaceViewport, event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _new_pus.is_empty():
			_aim_row(vp, mm)
			return true
		if mm.button_mask == 0:
			_update_power_up_preview(vp, mm.position)
		return false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		return _begin_row(vp, mb) if mb.pressed else _finish_row()
	return false

## Press: the row (one power-up unless Count is above 1) goes in right away, temporarily, without touching the history.
func _begin_row(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var g := vp.pick_placement(mb.position, _power_up_reference_y())
	if g.is_empty():
		return true
	_pu_origin = g["position"]
	_pu_press = mb.position
	_pu_dragged = false
	_new_pus.clear()
	for pos in PowerUpActions.row_positions(_pu_origin, _pu_dir, row_count, row_spacing):
		var p := PowerUpActions.create(pos, power_up)
		_new_pus.append(p)
		Editor.race.power_ups.append(p)
	_drop_row(vp)
	Editor.race.touch()
	vp.clear_preview()
	return true

## Held + dragging: the row turns to follow the cursor (Shift: 15 degree steps).
func _aim_row(vp: RaceViewport, mm: InputEventMouseMotion) -> void:
	if not _pu_dragged and mm.position.distance_to(_pu_press) < PU_DEADZONE:
		return
	_pu_dragged = true
	var q: Variant = vp.ray_on_plane(mm.position, _pu_origin.y)
	if q == null:
		return
	var d := Vector3(q.x - _pu_origin.x, 0.0, q.z - _pu_origin.z)
	if d.length() < 0.5:
		return
	if mm.shift_pressed:
		var yaw := snappedf(atan2(d.x, d.z), deg_to_rad(15.0))
		d = Vector3(sin(yaw), 0.0, cos(yaw))
	_pu_dir = d.normalized()
	var positions := PowerUpActions.row_positions(_pu_origin, _pu_dir, _new_pus.size(), row_spacing)
	for i in _new_pus.size():
		_new_pus[i].position = positions[i]
	_drop_row(vp)
	Editor.race.touch()

## With Snap to bound on, every power-up after the first sits on the surface under it (the first is already where the
## cursor picked it).
func _drop_row(vp: RaceViewport) -> void:
	if not Settings.snap_to_bound:
		return
	for i in range(1, _new_pus.size()):
		var pos := _new_pus[i].position
		var h: Variant = vp.surface_height_at(pos.x, pos.z, pos.y)
		if h != null:
			_new_pus[i].position.y = float(h)

## Release: replace the temporary row by ONE undoable "Add power-ups".
func _finish_row() -> bool:
	if _new_pus.is_empty():
		return false
	var list: Array[PowerUpData] = []
	list.assign(_new_pus)
	for p in list:
		Editor.race.power_ups.erase(p)
	_new_pus.clear()
	PowerUpActions.add(list)
	return true

func _cancel_row() -> void:
	if _new_pus.is_empty():
		return
	for p in _new_pus:
		Editor.race.power_ups.erase(p)
	_new_pus.clear()
	Editor.race.touch()

func _power_up_reference_y() -> float:
	var sel := PowerUpActions.selected()
	if not sel.is_empty():
		return sel[0].position.y
	var pus := Editor.race.power_ups
	if not pus.is_empty():
		return pus.back().position.y
	return _reference_y()

func _update_power_up_preview(vp: RaceViewport, pos: Vector2) -> void:
	var g := vp.pick_placement(pos, _power_up_reference_y())
	if g.is_empty():
		vp.clear_preview()
		return
	vp.show_preview(g["position"], maxf(power_up.radius, 0.5), COL_PU_PREVIEW, maxf(power_up.height, 1.0))
