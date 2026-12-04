class_name PropTool
extends EditorTool
## Prop tool (key 8): CREATES the race props (flares, bulldozers, ramps, signs ...).
## Subtools (toolbar row 2):
##   Place        click the world to put a prop of the chosen type there (snapped to the bound); keep the
##                button held and drag to turn it (Shift: 15 degree steps). Clicking a placed prop selects it.
##   Spline       draw a prop spline: click the ground to add control points, Enter or a double click
##                finishes it (Esc cancels, Backspace removes the last point). The props of the chosen type
##                are placed along it at the chosen spacing, straight (linear) or along a Catmull-Rom curve.
##                The result STAYS a spline (PropSplineData): its props are derived, never converted into
##                ordinary props. Clicking a point or segment of an existing spline selects it.
## Moving / rotating / deleting props and editing / deleting splines is done with the EDIT tool (2), which
## shows different subtools for a selected prop and for a selected prop spline.
## Every gesture is ONE undo step. Checkpoints are not clickable while this tool is active.

const PLACE := &"place"
const SPLINE := &"spline"
const AIM_DEADZONE := 4.0 ## pixels before a press counts as a drag
const PREVIEW_RADIUS := 2.5
const PREVIEW_HEIGHT := 3.0
const COL_DRAFT := Color(0.3, 1.0, 0.7)

## Type given to new props and new splines (the type_name of a PropTypeFile).
var type_name: String = ""
## Defaults of new props / splines.
var cpv_index: int = -1
var start_frame: float = 0.0
var spline_spacing: float = 8.0 ## metres between the props of a new spline
var spline_curved: bool = true

var _vp: RaceViewport
var _target: PropData ## prop being placed (temporary: not in the history until the button is released)
var _press_pos := Vector2.ZERO
var _dragged := false

var _draft: Array[Vector3] = [] ## control points of the spline being drawn (nothing is stored until it is finished)
var _cursor := Vector3.ZERO ## where the next point would go (rubber band end)
var _hover := {} ## Spline: { "sp" } under the cursor (a click selects it)
var _live: MeshInstance3D ## draft + hover marks: updated on every mouse move without rebuilding the race view
var _mat: StandardMaterial3D

func _init() -> void:
	id = &"prop"
	display_name = "Prop"
	hint = "Place the race props."
	shortcut_key = KEY_8
	pick_mask = RaceViewport.LAYER_ITEMS # checkpoints are not clickable here
	subtools = [
		{"id": PLACE, "name": "Place", "hint": "Click to place a prop of the chosen type; hold and drag to turn it (Shift: 15° steps). Move / rotate / delete it with the Edit tool (2)."},
		{"id": SPLINE, "name": "Spline", "hint": "Click the ground to add control points; Enter or a double click finishes the spline, Esc cancels, Backspace removes the last point. The props are placed along it; select it and use the Edit tool (2) to change it."},
	]
	subtool = PLACE
	Editor.race_replaced.connect(_reset_all)
	subtool_changed.connect(_on_subtool_changed)

func _on_subtool_changed() -> void:
	_reset_all()
	if Editor.current_tool == self:
		Editor.notify(current_hint())

func activate() -> void:
	Editor.notify(current_hint())

func deactivate() -> void:
	_reset_all()
	if _vp != null and is_instance_valid(_vp):
		_vp.clear_preview()
	_free_live()

func build_options(c: Control) -> void:
	c.add_child(PropToolOptions.new(self))

# ------------------------------------------------------------------- input

func viewport_input(vp: RaceViewport, event: InputEvent) -> bool:
	_vp = vp
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _target != null:
			_drag_prop(vp, mm)
			return true
		if mm.button_mask == 0:
			_hover_update(vp, mm.position)
		return false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		return _press(vp, mb) if mb.pressed else _release()
	return false

func key_input(_vp_unused: RaceViewport, ev: InputEventKey) -> bool:
	if ev.keycode == KEY_ESCAPE:
		if not _draft.is_empty():
			_draft.clear()
			_update_live()
			Editor.race.touch()
			Editor.notify("Spline cancelled.")
			return true
		if _target != null:
			_cancel()
			return true
		return false
	if not _draft.is_empty():
		if ev.keycode == KEY_ENTER or ev.keycode == KEY_KP_ENTER:
			_finish_spline()
			return true
		if ev.keycode == KEY_BACKSPACE or ev.keycode == KEY_DELETE:
			_draft.pop_back()
			_draft_changed()
			return true
	if ev.keycode == KEY_DELETE or ev.keycode == KEY_BACKSPACE:
		return PropActions.delete_selected()
	return false

func _press(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	if subtool == SPLINE:
		return _press_spline(vp, mb)
	# Place
	if vp.pick(mb.position) is PropData:
		return false # an existing prop: normal click-to-select
	if type_name == "":
		Editor.notify("Pick a prop type first (row 3).")
		return true
	var g := vp.pick_placement(mb.position, _reference_y())
	vp.clear_preview()
	if g.is_empty():
		return true
	var p := PropActions.create(type_name, g["position"], 0.0, cpv_index, start_frame)
	_target = p
	_press_pos = mb.position
	_dragged = false
	Editor.race.props.append(p) # temporary (no history) until release
	Editor.select([p])
	Editor.race.touch()
	return true

## Held + dragging after a Place click: turn the new prop to face the cursor.
func _drag_prop(vp: RaceViewport, mm: InputEventMouseMotion) -> void:
	if not _dragged and mm.position.distance_to(_press_pos) < AIM_DEADZONE:
		return
	_dragged = true
	var p: Variant = vp.ray_on_plane(mm.position, _target.position.y)
	if p == null:
		return
	var d := Vector3(p.x - _target.position.x, 0.0, p.z - _target.position.z)
	if d.length() < 0.5:
		return
	var yaw := atan2(d.x, d.z)
	if mm.shift_pressed:
		yaw = snappedf(yaw, deg_to_rad(15.0))
	_target.yaw = yaw
	Editor.race.touch()

## Button released: the temporary prop becomes ONE undoable "Add prop" step.
func _release() -> bool:
	if _target == null:
		return false
	var t := _target
	_target = null
	var race := Editor.race
	race.props.erase(t)
	Editor.history.execute(ArrayInsertCommand.new(race.props, t, -1, "Add prop"))
	Editor.select([t])
	race.touch()
	return true

## Esc / leaving the tool mid-gesture: drop the temporary prop.
func _cancel() -> void:
	if _target == null:
		return
	Editor.race.props.erase(_target)
	Editor.clear_selection()
	_target = null
	Editor.race.touch()

## Subtool change, tool change, new race: drop whatever gesture / draft is in progress.
func _reset_all() -> void:
	_cancel()
	var had_draft := not _draft.is_empty()
	_draft.clear()
	_hover = {}
	_update_live()
	if had_draft:
		Editor.race.touch()

func _reference_y() -> float:
	var sel := PropActions.selected()
	if not sel.is_empty():
		return sel[0].position.y
	var props := Editor.race.props
	return props.back().position.y if not props.is_empty() else 0.0

# ------------------------------------------------------------ splines

func _press_spline(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	if _draft.is_empty():
		# Not drawing: a click on an existing spline selects it; anywhere else starts a new one.
		var sp := PropSplineUtil.nearest_spline(vp, mb.position)
		if sp != null:
			Editor.select([sp])
			return true
	if mb.double_click and not _draft.is_empty():
		_finish_spline() # the first click of the double click already added the last point
		return true
	if type_name == "":
		Editor.notify("Pick a prop type first (row 3).")
		return true
	var y: float = _draft.back().y if not _draft.is_empty() else _reference_y()
	var g := vp.pick_placement(mb.position, y)
	if g.is_empty():
		return true
	var p: Vector3 = g["position"]
	if not _draft.is_empty() and p.distance_to(_draft.back()) < 0.5:
		return true # the same spot twice: no zero-length segment
	_draft.append(p)
	_cursor = p
	_draft_changed()
	return true

func _draft_changed() -> void:
	if _draft.is_empty():
		Editor.notify(current_hint())
	else:
		Editor.notify("Spline: %d point(s). Click to add more, Enter or double click to finish, Backspace removes the last, Esc cancels." % _draft.size())
	Editor.race.touch()
	_update_live()

## Enter / double click: the draft becomes a PropSplineData (one undo step) and is selected.
func _finish_spline() -> void:
	if _draft.size() < 2:
		Editor.notify("A spline needs at least 2 points.")
		return
	var sp := PropSplineData.new()
	sp.type_name = type_name
	sp.spacing = spline_spacing
	sp.curved = spline_curved
	sp.cpv_index = cpv_index
	sp.start_frame = start_frame
	for p in _draft:
		sp.points.append(PropSplinePoint.new(p))
	_draft.clear()
	PropActions.add_spline(sp)
	Editor.select([sp])
	_update_live()
	Editor.notify("Added prop spline %d: %d points, %d props. Select it and use the Edit tool (2) to tweak it." % [
		Editor.race.prop_splines.find(sp), sp.points.size(), sp.placements().size()])

# ------------------------------------------------- hover / live overlay

func _hover_update(vp: RaceViewport, pos: Vector2) -> void:
	match subtool:
		PLACE:
			_update_preview(vp, pos)
			return
		SPLINE:
			var y: float = _draft.back().y if not _draft.is_empty() else _reference_y()
			var g := vp.pick_placement(pos, y)
			if not g.is_empty():
				_cursor = g["position"]
			_hover = {}
			if _draft.is_empty():
				var sp := PropSplineUtil.nearest_spline(vp, pos)
				if sp != null:
					_hover = {"sp": sp}
	vp.clear_preview()
	_update_live()

func _update_preview(vp: RaceViewport, pos: Vector2) -> void:
	if type_name == "":
		vp.clear_preview()
		return
	var g := vp.pick_placement(pos, _reference_y())
	if g.is_empty():
		vp.clear_preview()
		return
	var c := Color(0.4, 0.8, 1.0, 0.35) if g["snapped"] else Color(1.0, 1.0, 1.0, 0.2)
	vp.show_preview(g["position"], PREVIEW_RADIUS, c, PREVIEW_HEIGHT)

func _ensure_mat() -> void:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.vertex_color_use_as_albedo = true
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.render_priority = 12
	_mat.no_depth_test = not Settings.gizmo_depth_test

## The part that follows the mouse: the spline being drawn (with the rubber band to the cursor) and
## a ring on the point / segment / spline under the cursor. Lives in the viewport, so it is cheap.
func _update_live() -> void:
	if Editor.current_tool != self or _vp == null or not is_instance_valid(_vp):
		_free_live()
		return
	if _live == null or not is_instance_valid(_live):
		_live = MeshInstance3D.new()
		_live.mesh = ImmediateMesh.new()
		_live.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vp.viewport.add_child(_live)
	var m := _live.mesh as ImmediateMesh
	m.clear_surfaces()
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	if subtool == SPLINE and not _draft.is_empty():
		_live_draft(pos, col)
	elif not _hover.is_empty():
		_live_hover(pos, col)
	if not pos.is_empty():
		_ensure_mat()
		m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
		for i in pos.size():
			m.surface_set_color(col[i])
			m.surface_add_vertex(pos[i])
		m.surface_end()

## The would-be spline (draft points + the cursor): its path and a tick where every prop would go.
func _live_draft(pos: PackedVector3Array, col: PackedColorArray) -> void:
	var sp := PropSplineData.new()
	sp.spacing = spline_spacing
	sp.curved = spline_curved
	for p in _draft:
		sp.points.append(PropSplinePoint.new(p))
	if _cursor.distance_to(_draft.back()) > 0.5:
		sp.points.append(PropSplinePoint.new(_cursor))
	var pts := sp.path()
	for i in range(1, pts.size()):
		PropSplineUtil.add_line(pos, col, pts[i - 1] + Vector3.UP * 0.4, pts[i] + Vector3.UP * 0.4, Color(COL_DRAFT, 0.8))
	for t in sp.placements():
		var o := t.origin + Vector3.UP * 0.5
		PropSplineUtil.add_line(pos, col, o + Vector3(-0.8, 0, 0), o + Vector3(0.8, 0, 0), COL_DRAFT)
		PropSplineUtil.add_line(pos, col, o + Vector3(0, 0, -0.8), o + Vector3(0, 0, 0.8), COL_DRAFT)
	for p in _draft:
		PropSplineUtil.add_ring(pos, col, p, 2.5, COL_DRAFT)
		PropSplineUtil.add_line(pos, col, p, p + Vector3.UP * 5.0, COL_DRAFT)

func _live_hover(pos: PackedVector3Array, col: PackedColorArray) -> void:
	PropSplineUtil.hover_lines(_hover, PropSplineUtil.COL_OK, true, pos, col)

func _free_live() -> void:
	if _live != null and is_instance_valid(_live):
		_live.queue_free()
	_live = null
