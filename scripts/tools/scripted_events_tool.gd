class_name ScriptedEventsTool
extends EditorTool
## Scripted Events tool (key 5). Subtools (toolbar row 2):
##   Trigger line        click once to put the first end of a line, click again to put the second end
##                       and finish it. Both points snap to the bound (Snap). Esc / Backspace / Del
##                       cancels the line being drawn. The finished line is ONE undo step
##                       (TriggerActions.add_line) and is selected: switch to the Edit tool (key 2)
##                       to change its properties (flag, who triggers it, randomness, ...), move its
##                       ends or delete it.
##   Controlled ambient  a traffic vehicle (va_*) that follows a path. The FIRST click puts the vehicle on the
##                       ground (keep the button held and drag to turn it, Shift = 15 degree steps); every
##                       following click adds a node of its path. Enter or a double click finishes, Esc cancels,
##                       Backspace removes the last node. The result is ONE undo step (AmbientActions.add) and is
##                       selected: the Edit tool (2) moves / turns it, moves its path nodes and changes its speed.
##                       Row 3: model, path speed, motion path type, needs trigger (AmbientToolOptions).
##   Controlled tram     a tram / train (`ControlledTrain`). It has no path of its own, it follows the railroad roads, so
##                       one click-drag is all: press puts it on the ground, drag turns it (Shift = 15 degree steps),
##                       release adds it (ONE undo step, selected). Esc while holding cancels. Row 3: speed
##                       (TrainToolOptions). The Edit tool (2) moves / turns it and changes its speed.
##
##   Connect             connects triggers to the things they start, in the 3D view. Click a trigger line (or pick a timed
##                       trigger in row 3, or select one in the outliner) to make it the ANCHOR, then click ambients, trams or opponents:
##                       each click connects it (`Event 10` / `Event 12` / `Event 16`, the last one probably nitro), clicking a connected one disconnects it (one undo
##                       step each). Works the other way round too: click an ambient or a tram first, then trigger lines /
##                       timed triggers. Esc clears the anchor.
##                       Row 3: ConnectToolOptions (what the anchor is connected to, timed trigger picker, Add timer).
##
## While a line is being drawn the draft lives in this tool, not in the race: nothing is written
## until the second click.
##
## The Trigger Graph (View > Trigger Graph, TriggerGraphPanel) is still there for an overview and for editing timers.
## TODO: laps active, the other event type (22).

const TRIGGER_LINE := &"trigger_line"
const CONTROLLED_AMBIENT := &"controlled_ambient"
const CONTROLLED_TRAIN := &"controlled_train"
const CONNECT := &"connect"

const COL_DRAFT := Color(1.0, 0.55, 0.1) ## same orange as the finished trigger lines (RaceRenderer.COL_TRIGGER)
const POST_HEIGHT := 4.0 ## the vertical posts at the two ends, like the finished lines

var _vp: RaceViewport
var _placing := false ## the first end is down, waiting for the second click
var _a := Vector3.ZERO ## first end of the line being drawn
var _cursor := Vector3.ZERO ## where the second end would go (rubber band end)
var _has_cursor := false
var _press_consumed := false
var _mat: StandardMaterial3D
var _live: MeshInstance3D ## rubber band / cursor mark: updated on every mouse move without rebuilding the race view

# Controlled ambient settings (row 3) and the one being placed. The draft lives here, not in the race: nothing is
# stored until it is finished.
const COL_AMBIENT := Color(0.72, 0.55, 1.0) ## same as RaceRenderer.COL_AMBIENT
const COL_TRAM := Color(1.0, 0.7, 0.3) ## same as RaceRenderer.COL_TRAIN
const AIM_DEADZONE := 4.0 ## pixels before a press on the vehicle counts as a drag
const DOUBLE_CLICK_PX := 6.0 ## a double click finishes the path only when both clicks are this close
enum Stage { IDLE, AIMING, PATH } ## nothing placed / vehicle down, button held (turning it) / vehicle down, adding nodes
var model_name: String = "" ## "" = the default of AmbientDraw.vehicle_names()
var speed: float = ControlledAmbient.DEFAULT_SPEED
var motion_type: String = "StartToEndPath"
var needs_trigger: bool = false
var _stage := Stage.IDLE
var _amb_pos := Vector3.ZERO ## the vehicle being placed
var _amb_yaw: float = 0.0 ## its heading (radians, atan2(x, z))
var _amb_yaw_set := false ## the heading was chosen by dragging; otherwise the first node decides it
var _last_yaw: float = 0.0 ## heading the next vehicle starts with
var _amb_nodes: Array[Vector3] = [] ## its path nodes so far
var _amb_press := Vector2.ZERO
var _amb_dragged := false
var _last_click := Vector2(-1000, -1000)
var _veh: MeshInstance3D ## translucent preview of the vehicle (in the viewport, like _live)

# Controlled tram settings (row 3) and the one being placed (button held).
var tram_speed: float = ControlledTrain.DEFAULT_SPEED
var _tram_down := false ## the button is held: the tram is on the ground and turns with the cursor
var _tram_pos := Vector3.ZERO
var _tram_yaw: float = 0.0
var _last_tram_yaw: float = 0.0 ## heading the next tram starts with
var _tram_press := Vector2.ZERO
var _tram_dragged := false
var _tram_veh: MeshInstance3D ## translucent preview of the tram
var _veh_name := ""

# Connect subtool: the anchor is a trigger OR a start target (a ControlledAmbient or a ControlledTrain); clicking something
# of the other kind connects / disconnects it.
signal anchor_changed
var anchor_trigger: TriggerData = null
var anchor_target: Object = null

func _init() -> void:
	id = &"events"
	display_name = "Scripted Events"
	hint = "Trigger lines and their events."
	shortcut_key = KEY_5
	subtools = [
		{"id": TRIGGER_LINE, "name": "Trigger line", "hint": "Click to place the first end of a trigger line, click again to place the second end. Esc cancels. Use the Edit tool to change it afterwards."},
		{"id": CONTROLLED_AMBIENT, "name": "Controlled ambient", "hint": "Click to put an ambient vehicle (hold + drag to turn it), then click to add its path. Enter / double click finishes, Esc cancels, Backspace removes the last node. Use the Edit tool (2) to change it afterwards."},
		{"id": CONTROLLED_TRAIN, "name": "Controlled tram", "hint": "Click to put a tram on a railroad road (hold + drag to turn it, Shift = 15 degree steps, Esc cancels). Use the Edit tool (2) to move it, turn it or change its speed."},
		{"id": CONNECT, "name": "Connect", "hint": "Connect triggers to what they start: click a trigger line (or pick a timed trigger in the options row), then click ambients, trams or opponents (probable nitro event) to connect / disconnect them. Or click one of those first, then triggers. Esc clears."},
	]
	subtool = TRIGGER_LINE
	Editor.selection_changed.connect(_sync_anchor_from_selection)
	Editor.race_replaced.connect(_on_race_replaced)
	subtool_changed.connect(_on_subtool_changed)

func _on_race_replaced() -> void:
	_clear_anchor()
	_cancel()
	_drop_ambient()
	_drop_tram()

func _on_subtool_changed() -> void:
	if subtool == CONNECT:
		_sync_anchor_from_selection()
	_cancel()
	_drop_tram() # a tram is only placed by releasing the button
	_finish_ambient() # leaving the subtool with an ambient half placed keeps it
	_update_live()
	if Editor.current_tool == self:
		Editor.notify(current_hint())

func activate() -> void:
	Editor.notify(current_hint())

func deactivate() -> void:
	_cancel()
	_drop_tram()
	_finish_ambient()
	_free_live()

func build_options(c: Control) -> void:
	match subtool:
		CONTROLLED_AMBIENT:
			c.add_child(AmbientToolOptions.new(self))
		CONTROLLED_TRAIN:
			c.add_child(TrainToolOptions.new(self))
		CONNECT:
			c.add_child(ConnectToolOptions.new(self))
		_:
			_stub_label(c, current_hint())
			c.add_child(SnapCheckBox.new())

# ------------------------------------------------------------------- input

func viewport_input(vp: RaceViewport, event: InputEvent) -> bool:
	_vp = vp
	if event is InputEventMouseMotion:
		return _motion(vp, event as InputEventMouseMotion)
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_press_consumed = _press(vp, mb)
			return _press_consumed
		var consumed := _press_consumed # the release of a click we used must not select anything either
		_press_consumed = false
		if subtool == CONTROLLED_AMBIENT:
			_release_controlled_ambient()
		elif subtool == CONTROLLED_TRAIN:
			_release_tram()
		return consumed
	return false

func key_input(_vp_unused: RaceViewport, ev: InputEventKey) -> bool:
	match subtool:
		TRIGGER_LINE:
			if _placing and (ev.keycode == KEY_ESCAPE or ev.keycode == KEY_BACKSPACE or ev.keycode == KEY_DELETE):
				_cancel()
				Editor.notify("Trigger line cancelled.")
				return true
		CONTROLLED_AMBIENT:
			return _key_controlled_ambient(ev)
		CONNECT:
			if ev.keycode == KEY_ESCAPE and (anchor_trigger != null or anchor_target != null):
				_clear_anchor()
				Editor.notify("Anchor cleared.")
				return true
		CONTROLLED_TRAIN:
			if _tram_down and ev.keycode == KEY_ESCAPE:
				_drop_tram()
				Editor.notify("Tram cancelled.")
				return true
	return false

func _motion(vp: RaceViewport, mm: InputEventMouseMotion) -> bool:
	match subtool:
		TRIGGER_LINE:
			var g := vp.pick_placement(mm.position, _reference_y())
			if not g.is_empty():
				_cursor = g["position"]
				_has_cursor = true
			_update_live()
		CONTROLLED_AMBIENT:
			return _motion_controlled_ambient(vp, mm)
		CONTROLLED_TRAIN:
			return _motion_tram(vp, mm)
		CONNECT:
			var g2 := vp.pick_placement(mm.position, _reference_y())
			if not g2.is_empty():
				_cursor = g2["position"]
				_has_cursor = true
			_update_live()
	return false

## Returns true when the click was used (otherwise the viewport does its normal click-to-select).
func _press(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	match subtool:
		TRIGGER_LINE:
			return _press_line(vp, mb)
		CONTROLLED_AMBIENT:
			return _press_controlled_ambient(vp, mb)
		CONTROLLED_TRAIN:
			return _press_tram(vp, mb)
		CONNECT:
			return _press_connect(vp, mb)
	return false

# ------------------------------------------------------------ trigger line

func _press_line(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var g := vp.pick_placement(mb.position, _reference_y())
	if g.is_empty():
		return true # swallow the click: a stray select would only lose the draft
	var p: Vector3 = g["position"]
	if not _placing:
		_placing = true
		_a = p
		_cursor = p
		_has_cursor = true
		Editor.notify("Trigger line started: click again to place the other end (Esc cancels).")
		_update_live()
		return true
	if p.distance_to(_a) < TriggerActions.MIN_LENGTH:
		Editor.notify("The line would be too short: click somewhere else to finish it (Esc cancels).")
		return true
	var a := _a
	_reset()
	var t := TriggerActions.add_line(a, p)
	Editor.select([t])
	Editor.notify("Added trigger line %d. Use the Edit tool (2) to change its properties." % Editor.race.triggers.find(t))
	return true

## Height used where the bound cannot be hit (or Snap is off): the first end's height while drawing,
## else the first checkpoint's, else the player start's.
func _reference_y() -> float:
	if _placing:
		return _a.y
	var cps := Editor.race.checkpoints
	return cps[0].position.y if not cps.is_empty() else Editor.race.player_position.y

func _cancel() -> void:
	if not _placing:
		return
	_reset()

func _reset() -> void:
	_placing = false
	_update_live()

# ---------------------------------------------------------------- connect

static func _is_connectable(item: Object, _handle: String) -> bool:
	return TriggerLinks.is_target(item) or (item is TriggerData and (item as TriggerData).kind == TriggerData.Kind.LINE)

func _press_connect(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var hit := vp.pick_hit(mb.position, _is_connectable)
	if hit.is_empty():
		return true # swallow: a stray select would only change the anchor by accident
	var item: Object = hit["item"]
	if item is TriggerData:
		click_trigger(item)
	elif TriggerLinks.is_target(item):
		click_target(item)
	return true

## A trigger was clicked (viewport, or the timed trigger picker of row 3): connects / disconnects it when an ambient or
## a tram is the anchor, else it becomes the anchor.
func click_trigger(t: TriggerData) -> void:
	if anchor_target != null:
		_toggle(t, anchor_target)
		return
	_set_anchor(t, null)
	Editor.select([t])

## An ambient or a tram was clicked: connects / disconnects it when a trigger is the anchor, else it becomes the anchor.
func click_target(target: Object) -> void:
	if anchor_trigger != null:
		_toggle(anchor_trigger, target)
		return
	_set_anchor(null, target)
	Editor.select([target])

func _toggle(t: TriggerData, target: Object) -> void:
	var e := TriggerLinks.event_for(t, target)
	if e != null:
		TriggerLinks.unlink(t, e)
		Editor.notify("Disconnected %s from %s." % [SelectionUtil.label_of(t), SelectionUtil.label_of(target)])
	else:
		TriggerLinks.link(t, target)
		Editor.notify("%s now starts %s." % [SelectionUtil.label_of(t), SelectionUtil.label_of(target)])
	anchor_changed.emit() # the links changed

func clear_anchor() -> void:
	_clear_anchor()

func _clear_anchor() -> void:
	_set_anchor(null, null)

func _set_anchor(t: TriggerData, target: Object) -> void:
	if t == anchor_trigger and target == anchor_target:
		return
	anchor_trigger = t
	anchor_target = target
	anchor_changed.emit()
	_update_live()

## Selecting a trigger, an ambient or a tram anywhere (outliner, Edit tool, trigger graph) makes it the anchor of the Connect subtool.
func _sync_anchor_from_selection() -> void:
	if Editor.current_tool != self or subtool != CONNECT or Editor.selection.is_empty():
		return
	var first: Object = Editor.selection[0]
	if first is TriggerData:
		_set_anchor(first, null)
	elif TriggerLinks.is_target(first):
		_set_anchor(null, first)

# -------------------------------------------------------------- live mark

## The part that follows the mouse: the rubber band while drawing, a small cross at the cursor
## otherwise. Lives in the viewport (not the race view), so moving the mouse is cheap.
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
	if subtool == CONTROLLED_AMBIENT:
		_hide_tram()
		_update_ambient_live(m)
		return
	if subtool == CONTROLLED_TRAIN:
		_hide_vehicle()
		_update_tram_live(m)
		return
	_hide_vehicle()
	_hide_tram()
	if subtool == CONNECT:
		_draw_connect_band(m)
		return
	if subtool != TRIGGER_LINE or not _has_cursor:
		return
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	if _placing:
		_add_line(pos, col, _a, _cursor, COL_DRAFT)
		_add_line(pos, col, _a, _a + Vector3.UP * POST_HEIGHT, COL_DRAFT)
		_add_line(pos, col, _cursor, _cursor + Vector3.UP * POST_HEIGHT, COL_DRAFT)
	else:
		var c := Color(COL_DRAFT, 0.7)
		_add_line(pos, col, _cursor + Vector3(-2, 0.5, 0), _cursor + Vector3(2, 0.5, 0), c)
		_add_line(pos, col, _cursor + Vector3(0, 0.5, -2), _cursor + Vector3(0, 0.5, 2), c)
		_add_line(pos, col, _cursor, _cursor + Vector3.UP * POST_HEIGHT, c)
	_ensure_mat()
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	for i in pos.size():
		m.surface_set_color(col[i])
		m.surface_add_vertex(pos[i])
	m.surface_end()

## Rubber band from the anchor to the cursor while the Connect subtool is active (a timed trigger has no place in the world).
func _draw_connect_band(m: ImmediateMesh) -> void:
	var anchor: Object = anchor_trigger if anchor_trigger != null else anchor_target
	if anchor == null or not _has_cursor:
		return
	var from: Variant = SelectionUtil.position_of(anchor)
	if from == null:
		return
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	_add_line(pos, col, (from as Vector3) + Vector3.UP * 2.0, _cursor + Vector3.UP * 0.5, Color(1.0, 0.9, 0.1, 0.8))
	_ensure_mat()
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	for i in pos.size():
		m.surface_set_color(col[i])
		m.surface_add_vertex(pos[i])
	m.surface_end()

static func _add_line(pos: PackedVector3Array, col: PackedColorArray, a: Vector3, b: Vector3, c: Color) -> void:
	pos.append(a)
	pos.append(b)
	col.append(c)
	col.append(c)

func _ensure_mat() -> void:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.vertex_color_use_as_albedo = true
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.render_priority = 12
	_mat.no_depth_test = not Settings.gizmo_depth_test

func _free_live() -> void:
	if _live != null and is_instance_valid(_live):
		_live.queue_free()
	_live = null
	if _veh != null and is_instance_valid(_veh):
		_veh.queue_free()
	_veh = null
	_veh_name = ""
	if _tram_veh != null and is_instance_valid(_tram_veh):
		_tram_veh.queue_free()
	_tram_veh = null

# ======================================================================
# Controlled ambient subtool
#
#   click            put the vehicle on the ground (snapped to the bound); keep the button held and drag to turn it
#                    (Shift: 15 degree steps). Without a drag it turns towards the first path node.
#   click ...        add path nodes, one per click
#   Enter / double click   finish (ONE undo step, the new ambient is selected); Esc cancels;
#                    Backspace removes the last node (with no node left: the vehicle); changing subtool / tool finishes
# The ambient is created with AmbientActions.create from the row 3 settings (model, speed, path type, needs trigger).
# ======================================================================

## The model of the next ambient: the picked one, else the default.
func current_model() -> String:
	if model_name != "":
		return model_name
	var names := AmbientDraw.vehicle_names()
	if names.has(ControlledAmbient.DEFAULT_MODEL) or names.is_empty():
		return ControlledAmbient.DEFAULT_MODEL
	return names[0]

## Row 3 changed something: redraw the preview.
func refresh_draft() -> void:
	_update_live()

func _amb_reference_y() -> float:
	if not _amb_nodes.is_empty():
		return _amb_nodes[_amb_nodes.size() - 1].y
	if _stage != Stage.IDLE:
		return _amb_pos.y
	return _reference_y()

## Heading of the vehicle being placed: the chosen one, else towards the first node / the cursor.
func _draft_yaw() -> float:
	if _stage == Stage.IDLE:
		return _last_yaw
	if _amb_yaw_set or not _amb_nodes.is_empty():
		return _amb_yaw
	if _has_cursor and Vector2(_cursor.x - _amb_pos.x, _cursor.z - _amb_pos.z).length() >= 1.0:
		return atan2(_cursor.x - _amb_pos.x, _cursor.z - _amb_pos.z)
	return _amb_yaw

func _press_controlled_ambient(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	match _stage:
		Stage.IDLE:
			var g := vp.pick_placement(mb.position, _amb_reference_y())
			if g.is_empty():
				return true
			_amb_pos = g["position"]
			_amb_yaw = _last_yaw
			_amb_yaw_set = false
			_amb_nodes.clear()
			_amb_press = mb.position
			_amb_dragged = false
			_last_click = mb.position
			_stage = Stage.AIMING
			Editor.notify("Vehicle placed. Drag to turn it, then click to add the path (Enter finishes, Esc cancels).")
			_update_live()
			return true
		Stage.AIMING:
			return true
		_:
			if mb.double_click and mb.position.distance_to(_last_click) < DOUBLE_CLICK_PX:
				_finish_ambient() # the first click of the double click already added the last node
				return true
			var g2 := vp.pick_placement(mb.position, _amb_reference_y())
			if g2.is_empty():
				return true
			var p: Vector3 = g2["position"]
			var last: Vector3 = _amb_pos
			if not _amb_nodes.is_empty():
				last = _amb_nodes[_amb_nodes.size() - 1]
			if p.distance_to(last) < AmbientActions.MIN_NODE_GAP:
				return true # the same spot twice: no zero-length segment
			if _amb_nodes.is_empty() and not _amb_yaw_set:
				_amb_yaw = atan2(p.x - _amb_pos.x, p.z - _amb_pos.z) # face the way it is going
				_last_yaw = _amb_yaw
			_amb_nodes.append(p)
			_last_click = mb.position
			Editor.notify("Path: %d node(s). Click to add more, Enter / double click to finish, Backspace removes the last, Esc cancels." % _amb_nodes.size())
			_update_live()
			return true

## Button released: the vehicle stays where it is and the following clicks build its path.
func _release_controlled_ambient() -> void:
	if _stage != Stage.AIMING:
		return
	_stage = Stage.PATH
	if _amb_dragged:
		_last_yaw = _amb_yaw
	Editor.notify("Click to add path nodes (Enter / double click finishes, Backspace removes the last, Esc cancels).")
	_update_live()

func _motion_controlled_ambient(vp: RaceViewport, mm: InputEventMouseMotion) -> bool:
	if _stage == Stage.AIMING:
		if not _amb_dragged and mm.position.distance_to(_amb_press) < AIM_DEADZONE:
			return true
		_amb_dragged = true
		var p: Variant = vp.ray_on_plane(mm.position, _amb_pos.y)
		if p != null:
			var d := Vector3(p.x - _amb_pos.x, 0.0, p.z - _amb_pos.z)
			if d.length() >= 0.5:
				var yaw := atan2(d.x, d.z)
				if mm.shift_pressed:
					yaw = snappedf(yaw, deg_to_rad(15.0))
				_amb_yaw = yaw
				_amb_yaw_set = true
		_update_live()
		return true
	var g := vp.pick_placement(mm.position, _amb_reference_y())
	if not g.is_empty():
		_cursor = g["position"]
		_has_cursor = true
	_update_live()
	return false

func _key_controlled_ambient(ev: InputEventKey) -> bool:
	if _stage == Stage.IDLE:
		return false
	match ev.keycode:
		KEY_ESCAPE:
			_drop_ambient()
			Editor.notify("Controlled ambient cancelled.")
			return true
		KEY_ENTER, KEY_KP_ENTER:
			_finish_ambient()
			return true
		KEY_BACKSPACE, KEY_DELETE:
			if not _amb_nodes.is_empty():
				_amb_nodes.pop_back()
				Editor.notify("Path: %d node(s)." % _amb_nodes.size())
			else:
				_drop_ambient()
				Editor.notify("Controlled ambient cancelled.")
			_update_live()
			return true
	return false

## The draft becomes a ControlledAmbient (ONE undo step) and is selected. Nothing to do when none is being placed.
func _finish_ambient() -> void:
	if _stage == Stage.IDLE:
		return
	var yaw := _draft_yaw()
	var a := AmbientActions.create(current_model(), _amb_pos, yaw, speed, motion_type, needs_trigger, _amb_nodes)
	_last_yaw = yaw
	_reset_ambient()
	AmbientActions.add(a)
	Editor.select([a])
	Editor.notify("Added controlled ambient %d (%s, %d path node(s)). Use the Edit tool (2) to move, turn or re-route it and to change its speed." % [
		Editor.race.ambients.find(a), a.vehicle, a.nodes.size()])
	_update_live()

## Throw the draft away.
func _drop_ambient() -> void:
	_reset_ambient()
	_update_live()

func _reset_ambient() -> void:
	_stage = Stage.IDLE
	_amb_nodes.clear()
	_amb_yaw_set = false
	_amb_dragged = false

# ---------------------------------------------------- ambient live marks

func _hide_vehicle() -> void:
	if _veh != null and is_instance_valid(_veh):
		_veh.visible = false

## The vehicle (translucent model) and the path being drawn, with the rubber band to the cursor.
func _update_ambient_live(m: ImmediateMesh) -> void:
	var showing := _stage != Stage.IDLE or _has_cursor
	if not showing:
		_hide_vehicle()
		return
	var pos := _amb_pos if _stage != Stage.IDLE else _cursor
	var yaw := _draft_yaw()
	_show_vehicle(pos, yaw, 0.75 if _stage != Stage.IDLE else 0.45)
	var lp := PackedVector3Array()
	var lc := PackedColorArray()
	if _stage != Stage.IDLE:
		var lift := Vector3.UP * 0.4
		var pts: Array[Vector3] = [_amb_pos]
		pts.append_array(_amb_nodes)
		var end_pt: Vector3 = pts[pts.size() - 1]
		if _stage == Stage.PATH and _has_cursor and _cursor.distance_to(end_pt) > 0.5:
			_add_line(lp, lc, end_pt + lift, _cursor + lift, Color(COL_AMBIENT, 0.5)) # rubber band
		for i in range(1, pts.size()):
			_add_line(lp, lc, pts[i - 1] + lift, pts[i] + lift, COL_AMBIENT)
		for n in _amb_nodes:
			_add_line(lp, lc, n, n + Vector3.UP * 3.0, COL_AMBIENT)
			_add_line(lp, lc, n + Vector3(-1.2, 0.5, 0), n + Vector3(1.2, 0.5, 0), COL_AMBIENT)
			_add_line(lp, lc, n + Vector3(0, 0.5, -1.2), n + Vector3(0, 0.5, 1.2), COL_AMBIENT)
	# heading arrow
	var box := AmbientDraw.local_box(current_model())
	var b := Basis(Vector3.UP, yaw)
	var nose := pos + Vector3.UP * (box.size.y + 0.3)
	var tip := nose + b * Vector3(0, 0, box.size.z * 0.5 + 3.0)
	var hc := Color(COL_AMBIENT, 0.9 if _stage != Stage.IDLE else 0.5)
	_add_line(lp, lc, nose, tip, hc)
	_add_line(lp, lc, tip, tip + b * Vector3(-0.8, 0, -1.6), hc)
	_add_line(lp, lc, tip, tip + b * Vector3(0.8, 0, -1.6), hc)
	_ensure_mat()
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	for i in lp.size():
		m.surface_set_color(lc[i])
		m.surface_add_vertex(lp[i])
	m.surface_end()

func _show_vehicle(pos: Vector3, yaw: float, alpha: float) -> void:
	var vname := current_model()
	if _veh == null or not is_instance_valid(_veh) or _veh_name != vname or absf(float(_veh.get_meta("alpha", 0.0)) - alpha) > 0.01:
		if _veh != null and is_instance_valid(_veh):
			_veh.queue_free()
		_veh = AmbientDraw.make_instance(vname, COL_AMBIENT, alpha)
		_veh.set_meta("alpha", alpha)
		_veh_name = vname
		_vp.viewport.add_child(_veh)
	_veh.visible = true
	_veh.transform = AmbientDraw.transform_for(vname, pos, yaw)

# ======================================================================
# Controlled tram subtool
#
#   press            put the tram on the ground (snapped to the bound)
#   drag             turn it towards the cursor (Shift: 15 degree steps)
#   release          add it (ONE undo step, TrainActions.add) and select it; Esc while holding cancels
# A tram has no path in the file (only position, direction, speed): it drives along the railroad roads.
# ======================================================================

func _tram_reference_y() -> float:
	return _tram_pos.y if _tram_down else _reference_y()

func _press_tram(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var g := vp.pick_placement(mb.position, _tram_reference_y())
	if g.is_empty():
		return true
	_tram_pos = g["position"]
	_tram_yaw = _last_tram_yaw
	_tram_press = mb.position
	_tram_dragged = false
	_tram_down = true
	Editor.notify("Tram placed. Drag to turn it, release to add it (Esc cancels).")
	_update_live()
	return true

func _motion_tram(vp: RaceViewport, mm: InputEventMouseMotion) -> bool:
	if _tram_down:
		if not _tram_dragged and mm.position.distance_to(_tram_press) < AIM_DEADZONE:
			return true
		_tram_dragged = true
		var p: Variant = vp.ray_on_plane(mm.position, _tram_pos.y)
		if p != null:
			var d := Vector3(p.x - _tram_pos.x, 0.0, p.z - _tram_pos.z)
			if d.length() >= 0.5:
				var yaw := atan2(d.x, d.z)
				if mm.shift_pressed:
					yaw = snappedf(yaw, deg_to_rad(15.0))
				_tram_yaw = yaw
		_update_live()
		return true
	var g := vp.pick_placement(mm.position, _tram_reference_y())
	if not g.is_empty():
		_cursor = g["position"]
		_has_cursor = true
	_update_live()
	return false

func _release_tram() -> void:
	if not _tram_down:
		return
	_tram_down = false
	_last_tram_yaw = _tram_yaw
	var tr := TrainActions.create(_tram_pos, _tram_yaw, tram_speed)
	TrainActions.add(tr)
	Editor.select([tr])
	Editor.notify("Added tram %d. Use the Edit tool (2) to move it, turn it or change its speed." % Editor.race.trains.find(tr))
	_update_live()

## Throw away a tram that is being placed (nothing was stored yet).
func _drop_tram() -> void:
	if not _tram_down:
		return
	_tram_down = false
	_update_live()

func _hide_tram() -> void:
	if _tram_veh != null and is_instance_valid(_tram_veh):
		_tram_veh.visible = false

## The tram (translucent box) at the cursor, or where it is being placed, with its heading arrow.
func _update_tram_live(m: ImmediateMesh) -> void:
	if not _tram_down and not _has_cursor:
		_hide_tram()
		return
	var pos := _tram_pos if _tram_down else _cursor
	var yaw := _tram_yaw if _tram_down else _last_tram_yaw
	var alpha := 0.75 if _tram_down else 0.45
	if _tram_veh == null or not is_instance_valid(_tram_veh) or absf(float(_tram_veh.get_meta("alpha", 0.0)) - alpha) > 0.01:
		if _tram_veh != null and is_instance_valid(_tram_veh):
			_tram_veh.queue_free()
		_tram_veh = TrainDraw.make_instance(COL_TRAM, alpha)
		_tram_veh.set_meta("alpha", alpha)
		_vp.viewport.add_child(_tram_veh)
	_tram_veh.visible = true
	_tram_veh.transform = TrainDraw.transform_for(pos, yaw)
	var lp := PackedVector3Array()
	var lc := PackedColorArray()
	var box := TrainDraw.local_box()
	var b := Basis(Vector3.UP, yaw)
	var nose := pos + Vector3.UP * (box.size.y + 0.3)
	var tip := nose + b * Vector3(0, 0, box.size.z * 0.5 + 4.0)
	var hc := Color(COL_TRAM, 0.9 if _tram_down else 0.5)
	_add_line(lp, lc, nose, tip, hc)
	_add_line(lp, lc, tip, tip + b * Vector3(-1.0, 0, -2.0), hc)
	_add_line(lp, lc, tip, tip + b * Vector3(1.0, 0, -2.0), hc)
	_ensure_mat()
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	for i in lp.size():
		m.surface_set_color(lc[i])
		m.surface_add_vertex(lp[i])
	m.surface_end()
