class_name EditTool
extends EditorTool
## Edit tool (key 2): CONTEXTUAL - its subtools (row 2) and properties (row 3) follow what is
## selected. Placing things is done with the Checkpoint / Racer / Shortcut / Scripted Events tools.
##   Checkpoint  Move (flat circle gizmo, snapped to the bound), Radius (drag inside the cylinder,
##               Shift = whole units), Delete. Properties: radius.
##   Power-up    (a paint race collectable) Move (drag it, snapped to the bound), Delete. Properties: every field of the block (PowerUpEditOptions). Placing them is the Checkpoint tool's Power-up subtool.
##   Racer       (player start / opponent) Move (drag the marker, snapped to the bound), Rotate
##               (drag to face the cursor, Shift = 15 degree steps), Delete. Properties: car type, heading.
##   Route       (AI waypoint / edge) Probability: drag up / down on an edge (Shift = fine) or type it.
##   Prop        (a plain prop) Move (drag it, snapped to the bound), Rotate (drag to face the cursor,
##               Shift = 15 degree steps), Delete. Properties: heading, checkpoint index, start frame.
##   Prop spline (a prop spline) Edit points (drag a control point; click a segment to insert a point and drag
##               it; Shift + click a point to delete it, min. 2), Delete (click a spline). Properties: prop,
##               spacing, curved / linear, checkpoint index, start frame.
##               The kind follows the FIRST selected object: click a prop or a spline to switch between the two.
##   Trigger line (a Scripted Events trigger line) Move (drag an end of the line, or the line anywhere else to move it
##               whole; snapped to the bound), Delete. Properties: flag, who triggers it, randomness, min / max
##               triggered (TriggerEditOptions).
##   Ambient     (a controlled ambient: a traffic vehicle with a path) Move (drag the vehicle, snapped to the bound; hold
##               Alt to take its whole path along), Rotate (drag to face the cursor, Shift = 15 degree steps), Path nodes
##               (drag a node; click a segment to insert a node; Shift + click a node to delete it; Ctrl + click the
##               ground to add a node at the end of the path), Speed (drag the vehicle or its path up / down, Shift = fine),
##               Delete. Properties: model, speed, heading, path type (AmbientEditOptions).
##   Tram        (a controlled tram: position, direction, speed; it follows the rails) Move, Rotate, Speed, Delete as for an
##               ambient, without path nodes. Properties: speed, heading (TrainEditOptions).
##   Shortcut    (an AI shortcut) Move (drag a node, snapped to the bound), Add node (click a segment: a node is inserted
##               there and can be dragged right away), Delete node (click an inner node; its neighbours are joined),
##               Delete shortcut (click a shortcut: it goes, and so do the route edges that follow it). Every node of every
##               shortcut shows a handle while this kind is active. Properties: snap, delete (ShortcutUtil, ShortcutActions).
##   Nothing     no subtools; click an object to select it and the matching ones appear.
## Every drag is a single undo step (DragEdit).

const MOVE := &"move"
const RADIUS := &"radius"
const DELETE := &"delete"
const PROBABILITY := &"probability"
const ROTATE := &"rotate"
const SPLINE_POINTS := &"spline_points" ## prop spline: move / insert / delete control points
const AMBIENT_NODES := &"ambient_nodes" ## controlled ambient: move / insert / delete path nodes
const SPEED := &"speed" ## controlled ambient: drag to change its speed
const ADD_NODE := &"add_node" ## shortcut: click a segment to insert a node
const DELETE_NODE := &"delete_node" ## shortcut: click a node to delete it
const DELETE_SHORTCUT := &"delete_shortcut" ## shortcut: click a shortcut to delete it
const PROP_DEADZONE := 4.0 ## pixels before a press on a prop counts as a drag
const TRIGGER_END_PX := 16.0 ## how close (control pixels) a press must be to an end of a trigger line to drag that end

enum Kind { NONE, CHECKPOINT, RACER, ROUTE, PROP, PROP_SPLINE, TRIGGER, AMBIENT, TRAIN, SHORTCUT, POWERUP }
enum Drag { NONE, MOVE, RADIUS, PROB, MOVE_RACER, ROTATE_RACER, MOVE_PROP, ROTATE_PROP, SPLINE_POINT, MOVE_TRIGGER, MOVE_TRIGGER_END,
	MOVE_AMBIENT, ROTATE_AMBIENT, AMBIENT_NODE, AMBIENT_SPEED, SHORTCUT_NODE, MOVE_POWERUP }

var _vp: RaceViewport
var _kind: Kind = Kind.NONE
var _mode: Drag = Drag.NONE
var _drag: DragEdit
var _cp: CheckpointData
var _idx: int = -1
var _grab := Vector2.ZERO ## move: checkpoint xz minus the cursor's ground xz at the press
var _d0: float = 0.0 ## radius: cursor distance from the centre at the press
var _r0: float = 0.0 ## radius: radius at the press
var _racer: Object ## racer being moved / rotated (OpponentData or RaceData = player start)
var _edge: RouteEdge ## probability: the edge being dragged
var _p0: float = 0.0 ## probability: value at the press
var _y0: float = 0.0 ## probability: cursor y at the press
var _prop: PropData ## prop being moved / rotated
var _powerup: PowerUpData ## power-up being moved (uses the prop's _prop_press / _prop_dragged dead zone)
var _prop_press := Vector2.ZERO ## prop move / rotate: cursor position at the press
var _prop_dragged := false ## prop move / rotate: the cursor left the dead zone
var _spline_point: PropSplinePoint ## prop spline: control point being dragged
var _trigger: TriggerData ## trigger line being moved / having an end moved
var _trigger_end: StringName ## move end: &"line_a" or &"line_b"
var _idx2 := -1 ## move line: DragEdit index of line_b (line_a is _idx)
var _trig_p0 := Vector3.ZERO ## move line: cursor on the plane _trig_y0 at the press
var _trig_y0: float = 0.0 ## move line: height of that plane (the line's mean height at the press)
var _trig_a0 := Vector3.ZERO ## move line: line_a at the press
var _trig_b0 := Vector3.ZERO ## move line: line_b at the press
var _ambient = null ## the ControlledAmbient or ControlledTrain being moved / turned / sped up (both have position, direction, speed)
var _amb_node: ControlledAmbient.PathNode ## path node being dragged
var _sc_node: ShortcutData.ShortcutNode ## shortcut node being dragged
var _sc_snap := {} ## shortcut node drag: intersection { "id", "position" } the node is snapped to right now, or {}
var _amb_press := Vector2.ZERO ## ambient move / rotate: cursor position at the press
var _amb_dragged := false ## ambient move / rotate: the cursor left the dead zone
var _amb_p0 := Vector3.ZERO ## ambient move: cursor on the plane of the vehicle at the press
var _amb_pos0 := Vector3.ZERO ## ambient move: vehicle position at the press
var _amb_node_idx: Array[int] = [] ## ambient move with its path (Alt): DragEdit index of every node
var _amb_node_pos0: Array[Vector3] = [] ## ... and their positions at the press
var _amb_v0: float = 0.0 ## ambient speed: speed at the press
var _amb_y0: float = 0.0 ## ambient speed: cursor y at the press
var _amb_hover := {} ## ambient path nodes: { "a", "node"? / "position"? } under the cursor
var _hover := {} ## prop spline: { "sp", "index", "point"?, "position"? } under the cursor
var _live: MeshInstance3D ## hover marks of the prop spline subtools (updated on mouse move, no scene rebuild)
var _mat: StandardMaterial3D

func _init() -> void:
	id = &"edit"
	display_name = "Edit"
	hint = "Edit the selected object."
	shortcut_key = KEY_2
	Editor.selection_changed.connect(_refresh_context)
	Editor.race_replaced.connect(_refresh_context)
	subtool_changed.connect(_clear_hover)
	_refresh_context()

## Kind of object the selection is about (decides the subtools and properties).
static func kind_of_selection() -> Kind:
	if Editor.selection.is_empty():
		return Kind.NONE
	var it: Object = Editor.selection[0]
	if it is CheckpointData:
		return Kind.CHECKPOINT
	if it is OpponentData or it == Editor.race:
		return Kind.RACER
	if it is RouteWaypoint or it is RouteEdge:
		return Kind.ROUTE
	if it is PropData:
		return Kind.PROP
	if it is PropSplineData:
		return Kind.PROP_SPLINE
	if it is TriggerData and (it as TriggerData).kind == TriggerData.Kind.LINE:
		return Kind.TRIGGER
	if it is ControlledAmbient:
		return Kind.AMBIENT
	if it is ControlledTrain:
		return Kind.TRAIN
	if it is ShortcutData:
		return Kind.SHORTCUT
	if it is PowerUpData:
		return Kind.POWERUP
	return Kind.NONE

func _sub(sub_id: StringName, name: String, tip: String) -> Dictionary:
	return {"id": sub_id, "name": name, "hint": tip}

func _refresh_context() -> void:
	var k := kind_of_selection()
	if _mode != Drag.NONE:
		return # never swap the tool under an active drag
	if k == _kind:
		return
	_kind = k
	var list: Array[Dictionary] = []
	match k:
		Kind.CHECKPOINT:
			list = [
				_sub(MOVE, "Move", "Drag the circle on the ground to move the checkpoint (snaps to the bound)."),
				_sub(RADIUS, "Radius", "Press inside the cylinder and drag to change its radius (Shift: whole units)."),
				_sub(DELETE, "Delete", "Click a checkpoint to delete it (the whole selection if it is selected)."),
			]
		Kind.RACER:
			list = [
				_sub(MOVE, "Move", "Drag the player start / an opponent to move it (snaps to the bound)."),
				_sub(ROTATE, "Rotate", "Drag the player start / an opponent to turn it (Shift: 15 degree steps)."),
				_sub(DELETE, "Delete", "Click an opponent to delete it (the whole selection if it is selected)."),
			]
		Kind.ROUTE:
			list = [
				_sub(PROBABILITY, "Probability", "Drag up / down on an edge to change its probability (Shift: fine), or type it below."),
			]
		Kind.PROP:
			list = [
				_sub(MOVE, "Move", "Drag a prop to move it (snaps to the bound)."),
				_sub(ROTATE, "Rotate", "Drag a prop to turn it towards the cursor (Shift: 15 degree steps)."),
				_sub(DELETE, "Delete", "Click a prop to delete it."),
			]
		Kind.POWERUP:
			list = [
				_sub(MOVE, "Move", "Drag a power-up to move it (snaps to the bound)."),
				_sub(DELETE, "Delete", "Click a power-up to delete it (the whole selection if it is selected)."),
			]
		Kind.PROP_SPLINE:
			list = [
				_sub(SPLINE_POINTS, "Edit points", "Drag a control point to move it; click a segment to insert a point (and drag it); Shift + click a point to delete it (min. 2)."),
				_sub(DELETE, "Delete", "Click a prop spline to delete the whole spline."),
			]
		Kind.TRIGGER:
			list = [
				_sub(MOVE, "Move", "Drag an end of a trigger line to move it, or the line anywhere else to move it whole (snaps to the bound)."),
				_sub(DELETE, "Delete", "Click a trigger line to delete it (the whole selection if it is selected)."),
			]
		Kind.TRAIN:
			list = [
				_sub(MOVE, "Move", "Drag the tram to move it (snaps to the bound). It has no path: it follows the rails."),
				_sub(ROTATE, "Rotate", "Drag the tram to turn it towards the cursor (Shift: 15 degree steps)."),
				_sub(SPEED, "Speed", "Drag the tram up / down to change its speed (Shift: fine), or type it below."),
				_sub(DELETE, "Delete", "Click a tram to delete it."),
			]
		Kind.SHORTCUT:
			list = [
				_sub(MOVE, "Move", "Drag a node of a shortcut to move it (snaps to the bound)."),
				_sub(ADD_NODE, "Add node", "Click a segment of a shortcut to add a node between its two nodes (drag to place it right away)."),
				_sub(DELETE_NODE, "Delete node", "Click a node to delete it: the nodes next to it are joined. The first and last node cannot be deleted."),
				_sub(PROBABILITY, "Probability", "Drag a shortcut up / down to change the probability of the AI route edge that follows it (Shift: fine), or type it below. Nothing is written until you drag."),
				_sub(DELETE_SHORTCUT, "Delete shortcut", "Click a shortcut to delete it, together with the AI route edges that follow it (Del / Backspace: the selected shortcuts)."),
			]
		Kind.AMBIENT:
			list = [
				_sub(MOVE, "Move", "Drag the vehicle to move it (snaps to the bound). Hold Alt to take its whole path along."),
				_sub(ROTATE, "Rotate", "Drag the vehicle to turn it towards the cursor (Shift: 15 degree steps)."),
				_sub(AMBIENT_NODES, "Path nodes", "Drag a node to move it; click a segment to insert a node (and drag it); Shift + click a node to delete it; Ctrl + click the ground to add a node at the end of the path."),
				_sub(SPEED, "Speed", "Drag the vehicle or its path up / down to change its speed (Shift: fine), or type it below."),
				_sub(DELETE, "Delete", "Click an ambient vehicle (or its path) to delete it."),
			]
	subtools = list
	var keep := false
	for s in list:
		if s["id"] == subtool:
			keep = true
	subtool = list[0]["id"] if (not keep and not list.is_empty()) else (subtool if keep else &"")
	subtool_changed.emit()
	if Editor.current_tool == self:
		Editor.notify(current_hint())

func activate() -> void:
	_refresh_context()
	Editor.notify(current_hint())

func deactivate() -> void:
	_cancel_drag()
	_clear_hover()
	_free_live()

func build_options(c: Control) -> void:
	match _kind:
		Kind.CHECKPOINT:
			c.add_child(EditToolOptions.new())
		Kind.RACER:
			c.add_child(RacerEditOptions.new())
		Kind.ROUTE:
			c.add_child(RouteToolOptions.new())
		Kind.PROP:
			_prop_options(c, true)
		Kind.PROP_SPLINE:
			_prop_options(c, false)
		Kind.POWERUP:
			c.add_child(PowerUpEditOptions.new())
		Kind.TRIGGER:
			c.add_child(TriggerEditOptions.new())
		Kind.AMBIENT:
			c.add_child(AmbientEditOptions.new())
		Kind.TRAIN:
			c.add_child(TrainEditOptions.new())
		Kind.SHORTCUT:
			if subtool == PROBABILITY:
				c.add_child(RouteToolOptions.new(ShortcutActions.selected_following_edges))
			c.add_child(SnapCheckBox.new())
			var del_sc := Button.new()
			del_sc.text = "Delete shortcut"
			del_sc.pressed.connect(ShortcutActions.delete_selected)
			c.add_child(del_sc)
		_:
			_stub_label(c, "Select a checkpoint, a power-up, the player start, an opponent, a trigger line, a controlled ambient, a tram or an AI route edge to edit it.")

## Row 3 for a selected prop (heading ...) or prop spline (prop, spacing, curved ...), plus Snap and Delete.
func _prop_options(c: Control, props: bool) -> void:
	c.add_child(PropSelectionOptions.new(props, not props))
	c.add_child(SnapCheckBox.new())
	var del := Button.new()
	del.text = "Delete"
	del.pressed.connect(PropActions.delete_selected)
	c.add_child(del)

# ------------------------------------------------------------------- input

func viewport_input(vp: RaceViewport, event: InputEvent) -> bool:
	_vp = vp
	if event is InputEventMouseMotion:
		return _motion(vp, event as InputEventMouseMotion)
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		return _press(vp, mb) if mb.pressed else _release()
	return false

func key_input(_vp_unused: RaceViewport, ev: InputEventKey) -> bool:
	if ev.keycode == KEY_ESCAPE and _mode != Drag.NONE:
		_cancel_drag()
		Editor.notify("Cancelled.")
		return true
	if ev.keycode == KEY_DELETE or ev.keycode == KEY_BACKSPACE:
		if RouteActions.delete_selected():
			return true # selected route waypoints / edges
		if PropActions.delete_selected():
			return true # selected props / prop splines
		if TriggerActions.delete_selected():
			return true # selected trigger lines
		if AmbientActions.delete_selected():
			return true # selected controlled ambients
		if TrainActions.delete_selected():
			return true # selected trams
		if ShortcutActions.delete_selected():
			return true # selected shortcuts
		if PowerUpActions.delete_selected():
			return true # selected power-ups
		CheckpointActions.delete_selected()
		return true
	return false

func _is_move_gizmo(item: Object, handle: String) -> bool:
	return item is CheckpointData and handle == "move"

func _is_racer(item: Object, _handle: String) -> bool:
	return item is OpponentData or item == Editor.race

func _is_checkpoint(item: Object, _handle: String) -> bool:
	return item is CheckpointData

func _is_route_edge(item: Object, _handle: String) -> bool:
	return item is RouteEdge

func _is_prop(item: Object, _handle: String) -> bool:
	return item is PropData

func _is_power_up(item: Object, _handle: String) -> bool:
	return item is PowerUpData

func _press(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	if _press_subtool(vp, mb):
		return true
	if _select_shortcut_at(vp, mb):
		return true
	return _select_edge_at(vp, mb)

## A click on a shortcut's path selects the SHORTCUT (and its subtools), not the AI route edge that follows it: those edges are
## clickable along the same line, and would win. Only while no route item is selected, and only when nothing else is under the
## cursor (a checkpoint, prop, ... keeps its click).
func _select_shortcut_at(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	# An unused shortcut of the edited route ("0.00 (add)") keeps its click: it adds the edge (see _select_edge_at).
	if _kind == Kind.ROUTE and not vp.pick_hit(mb.position, func(item: Object, _h: String) -> bool: return item is GhostEntry).is_empty():
		return false
	var other := vp.pick_hit(mb.position, func(item: Object, _h: String) -> bool:
		return not (item is RouteEdge or item is GhostEntry or item is RouteWaypoint or item is ShortcutData))
	if not other.is_empty():
		return false
	var sc := ShortcutUtil.nearest_shortcut(vp, mb.position)
	if sc == null:
		return false
	Editor.select([sc], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	return true

## Clicking an AI route edge selects it, so the Probability subtool and the probability / Normalize fields appear. Edges that
## follow a shortcut (and the "add" entries of unused shortcuts) are only clickable while a route item is already selected.
## Only tried when the subtool did not claim the click (a gizmo, racer or checkpoint wins).
func _select_edge_at(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var opp := Editor.active_route_opponent()
	# Only while a route item is selected (Probability subtool). Otherwise the dotted path of a shortcut belongs to the SHORTCUT:
	# a click there selects it, and must never add the edge of an unused shortcut (that rescales every probability leaving
	# its waypoint, and for a real opponent turns them into overrides) or swap the selection for an edge that follows it.
	var in_route := _kind == Kind.ROUTE
	var hit := vp.pick_hit(mb.position, func(item: Object, _h: String) -> bool:
		if in_route:
			return (item is RouteEdge and RouteView.has_edge(opp, item)) or item is GhostEntry
		return item is RouteEdge and (item as RouteEdge).shortcut < 0 and RouteView.has_edge(opp, item))
	if hit.is_empty():
		return false
	if hit["item"] is GhostEntry:
		RouteActions.add_ghost(opp, hit["item"]) # an unused but connected shortcut: add its edge
		return true
	var picked_sc := _shortcut_of(hit["item"]) if hit["item"] is RouteEdge else null
	Editor.select([picked_sc if picked_sc != null else hit["item"]], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	return true

## The shortcut a route edge follows, or null for a plain edge (or an index that no longer exists).
func _shortcut_of(e: RouteEdge) -> ShortcutData:
	if e == null or e.shortcut < 0 or e.shortcut >= Editor.race.shortcuts.size():
		return null
	return Editor.race.shortcuts[e.shortcut]

func _press_subtool(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	if subtool == &"":
		return false # nothing selected: plain click-to-select, which brings up the matching subtools
	if _kind == Kind.PROP:
		return _press_prop(vp, mb)
	if _kind == Kind.PROP_SPLINE:
		return _press_prop_spline(vp, mb)
	if _kind == Kind.POWERUP:
		return _press_power_up(vp, mb)
	if _kind == Kind.TRIGGER:
		return _press_trigger(vp, mb)
	if _kind == Kind.AMBIENT or _kind == Kind.TRAIN:
		return _press_ambient(vp, mb)
	if _kind == Kind.SHORTCUT:
		return _press_shortcut(vp, mb)
	if subtool == ROTATE:
		return _press_racer(vp, mb, Drag.ROTATE_RACER)
	if subtool == MOVE:
		var hit := vp.pick_hit(mb.position, _is_move_gizmo)
		if hit.is_empty():
			return _press_racer(vp, mb, Drag.MOVE_RACER) # racer, else normal click-to-select
		_cp = hit["item"]
		_mode = Drag.MOVE
		_drag = DragEdit.new("Move checkpoint")
		_idx = _drag.track(_cp, &"position")
		var p: Variant = vp.ray_on_plane(mb.position, _cp.position.y)
		_grab = Vector2(_cp.position.x - p.x, _cp.position.z - p.z) if p != null else Vector2.ZERO
		return true
	if subtool == PROBABILITY:
		var hit_e := vp.pick_hit(mb.position, _is_route_edge)
		if hit_e.is_empty():
			return false # not on an edge: normal click-to-select
		var edge: RouteEdge = hit_e["item"]
		var edge_sc := _shortcut_of(edge)
		if edge_sc != null:
			# The edge follows a shortcut: its click target is the shortcut's own path. Select the SHORTCUT (all its subtools,
			# Probability included) instead of the bare edge, which only offers Probability.
			Editor.select([edge_sc], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
			return _press_shortcut(vp, mb)
		Editor.select([edge], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
		if not Editor.is_selected(edge):
			return true
		if RouteActions.probability_locked(edge):
			Editor.notify("A start edge has no probability: every racer takes its own start shortcut.")
			return true
		# A shared edge seen from a real opponent: the drag edits that opponent's override.
		# Nothing is written yet: a plain click only selects the edge. The override a real opponent needs for its own
		# probability is made when the cursor actually starts dragging (see Drag.PROB in _motion).
		var own := RouteView.override_of(Editor.active_route_opponent(), edge)
		_edge = edge
		_mode = Drag.PROB
		_drag = null
		_p0 = (own if own != null else edge).probability
		_y0 = mb.position.y
		return true
	if subtool == DELETE and _kind == Kind.RACER:
		var hit_r := vp.pick_hit(mb.position, _is_racer)
		if hit_r.is_empty() or not hit_r["item"] is OpponentData:
			return false
		if not Editor.is_selected(hit_r["item"]):
			Editor.select([hit_r["item"]])
		RacerTool.delete_selected()
		return true
	if subtool == DELETE:
		var hit_del := vp.pick_hit(mb.position, _is_checkpoint)
		if hit_del.is_empty():
			return false # not on a checkpoint: normal click-to-select
		var doomed: CheckpointData = hit_del["item"]
		if not Editor.is_selected(doomed):
			Editor.select([doomed])
		CheckpointActions.delete_selected()
		return true
	if subtool != RADIUS:
		return false
	# Radius subtool: pressing inside a cylinder selects it and starts resizing.
	var hit2 := vp.pick_hit(mb.position, _is_checkpoint)
	if hit2.is_empty():
		return false
	var cp: CheckpointData = hit2["item"]
	Editor.select([cp], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	if not Editor.is_selected(cp):
		return true
	var p0: Variant = vp.ray_on_plane(mb.position, cp.position.y)
	if p0 == null:
		return true
	_cp = cp
	_mode = Drag.RADIUS
	_drag = DragEdit.new("Change checkpoint radius")
	_idx = _drag.track(cp, &"radius")
	_r0 = cp.radius
	_d0 = Vector2(p0.x - cp.position.x, p0.z - cp.position.z).length()
	return true

## Plain prop: Move / Rotate press on a prop (it is selected, then dragged), Delete removes the prop clicked.
## Anything else (a spline, empty ground) is left to click-to-select, which switches the kind.
func _press_prop(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var hit := vp.pick_hit(mb.position, _is_prop)
	if hit.is_empty():
		return false
	var p: PropData = hit["item"]
	if subtool == DELETE:
		var doomed: Array[PropData] = [p]
		PropActions.delete(doomed)
		return true
	if subtool != MOVE and subtool != ROTATE:
		return false
	Editor.select([p], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	if not Editor.is_selected(p):
		return true
	_prop = p
	_prop_press = mb.position
	_prop_dragged = false
	if subtool == MOVE:
		_mode = Drag.MOVE_PROP
		_drag = DragEdit.new("Move prop")
		_idx = _drag.track(p, &"position")
	else:
		_mode = Drag.ROTATE_PROP
		_drag = DragEdit.new("Rotate prop")
		_idx = _drag.track(p, &"yaw")
	return true

## Power-up (paint races): Move presses on a power-up (it is selected, then dragged), Delete removes the one clicked (the whole
## selection when it is part of it). Anything else (empty ground, another kind of object) is left to click-to-select.
func _press_power_up(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var hit := vp.pick_hit(mb.position, _is_power_up)
	if hit.is_empty():
		return false
	var pu: PowerUpData = hit["item"]
	if subtool == DELETE:
		var doomed: Array[PowerUpData] = [pu]
		if Editor.is_selected(pu):
			doomed = PowerUpActions.selected()
		PowerUpActions.delete(doomed)
		return true
	if subtool != MOVE:
		return false
	Editor.select([pu], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	if not Editor.is_selected(pu):
		return true
	_powerup = pu
	_prop_press = mb.position
	_prop_dragged = false
	_mode = Drag.MOVE_POWERUP
	_drag = DragEdit.new("Move power-up")
	_idx = _drag.track(pu, &"position")
	return true

## Prop spline: Edit points drags / inserts / deletes control points, Delete removes the spline clicked.
func _press_prop_spline(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	if subtool == DELETE:
		var doomed := PropSplineUtil.nearest_spline(vp, mb.position)
		if doomed == null:
			return false
		PropActions.delete_spline(doomed)
		_clear_hover()
		return true
	if subtool != SPLINE_POINTS:
		return false
	var pt := PropSplineUtil.nearest_point(vp, mb.position)
	if not pt.is_empty():
		var sp: PropSplineData = pt["sp"]
		var point: PropSplinePoint = pt["point"]
		if mb.shift_pressed:
			if sp.points.size() <= 2:
				Editor.notify("A spline needs at least 2 points (use Delete to remove the whole spline).")
				return true
			Editor.history.execute(ArrayRemoveCommand.new(sp.points, point, "Delete spline point"))
			Editor.select([sp])
			_clear_hover()
			return true
		Editor.select([sp])
		_begin_point_drag(point)
		return true
	var seg := PropSplineUtil.nearest_segment(vp, mb.position)
	if seg.is_empty():
		return false # normal click-to-select
	var sp2: PropSplineData = seg["sp"]
	var np := PropSplinePoint.new(seg["position"])
	Editor.history.execute(ArrayInsertCommand.new(sp2.points, np, int(seg["index"]) + 1, "Insert spline point"))
	Editor.select([sp2])
	_begin_point_drag(np) # grab it right away: click-drag on a segment pulls out a new point
	return true

func _begin_point_drag(point: PropSplinePoint) -> void:
	_spline_point = point
	_mode = Drag.SPLINE_POINT
	_drag = DragEdit.new("Move spline point")
	_idx = _drag.track(point, &"position")
	_clear_hover()

## Shortcut: Move drags a node (its shortcut is selected first); Add node inserts a node on the clicked segment and grabs it;
## Delete node removes an inner node (its neighbours are joined); Delete shortcut removes the shortcut clicked.
## Anything else is left to click-to-select (which also switches to the Edit tool's other kinds).
func _press_shortcut(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	match subtool:
		MOVE:
			var hit := ShortcutUtil.nearest_node(vp, mb.position)
			if hit.is_empty():
				return false
			var sc: ShortcutData = hit["sc"]
			if not Editor.is_selected(sc):
				Editor.select([sc])
			_begin_shortcut_node_drag(hit["node"])
			return true
		ADD_NODE:
			var seg := ShortcutUtil.nearest_segment(vp, mb.position)
			if seg.is_empty():
				return false
			var sc2: ShortcutData = seg["sc"]
			var at := int(seg["index"]) + 1
			var snap := {} if mb.alt_pressed else ShortcutUtil.nearest_intersection(vp, mb.position, _snap_exclude(sc2))
			var at_pos: Vector3 = seg["position"] if snap.is_empty() else snap["position"]
			var n := ShortcutActions.insert_node(sc2, at, at_pos)
			if n == null:
				return true
			Editor.select([sc2])
			Editor.notify("Added node %d to shortcut %d." % [at, Editor.race.shortcuts.find(sc2)])
			_begin_shortcut_node_drag(n) # grab it right away: click-drag on a segment pulls out a new node
			_sc_snap = snap # on an intersection: letting go splits the shortcut there
			_update_live()
			return true
		DELETE_NODE:
			var nh := ShortcutUtil.nearest_node(vp, mb.position)
			if nh.is_empty():
				return false
			var sc3: ShortcutData = nh["sc"]
			var i := int(nh["index"])
			var why := ShortcutActions.node_delete_problem(sc3, i)
			if why != "":
				Editor.notify(why)
				return true
			ShortcutActions.delete_node(sc3, i)
			_clear_hover()
			Editor.select([sc3])
			Editor.notify("Deleted node %d of shortcut %d: node %d and node %d are now joined." % [i, Editor.race.shortcuts.find(sc3), i - 1, i])
			return true
		PROBABILITY:
			var ps := ShortcutUtil.nearest_shortcut(vp, mb.position)
			if ps == null:
				return false
			Editor.select([ps], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
			var following := ShortcutActions.following_edges(ps, Editor.active_route_opponent())
			if following.is_empty():
				Editor.notify("No AI route edge follows shortcut %d in this route, so it has no probability to edit." % Editor.race.shortcuts.find(ps))
				return true
			if RouteActions.probability_locked(following[0]):
				Editor.notify("Shortcut %d is a start shortcut: it has no probability to edit." % Editor.race.shortcuts.find(ps))
				return true
			# Same drag as the route edges' Probability subtool; the override a real opponent needs is made on the first move.
			var own := RouteView.override_of(Editor.active_route_opponent(), following[0])
			_edge = following[0]
			_mode = Drag.PROB
			_drag = null
			_p0 = (own if own != null else _edge).probability
			_y0 = mb.position.y
			return true
		DELETE_SHORTCUT:
			var doomed := ShortcutUtil.nearest_shortcut(vp, mb.position)
			if doomed == null:
				return false
			var index := Editor.race.shortcuts.find(doomed)
			var removed := ShortcutActions.delete_shortcut(doomed)
			_clear_hover()
			Editor.notify(ShortcutActions.deleted_message("Deleted shortcut %d" % index, removed))
			return true
	return false

## Roads a node of `sc` must not snap to: its own source / destination (it already ends there).
func _snap_exclude(sc: ShortcutData) -> PackedInt32Array:
	return PackedInt32Array([sc.source_intersection, sc.destination_intersection])

## The intersection the dragged shortcut node snaps to at cursor `pos`, or {}. Only inner nodes snap (the end nodes
## belong to their road); Alt turns snapping off.
func _sc_snap_at(vp: RaceViewport, mm: InputEventMouseMotion) -> Dictionary:
	if mm.alt_pressed or _sc_node == null:
		return {}
	var own := ShortcutUtil.owner_of(_sc_node)
	if own.is_empty():
		return {}
	var sc: ShortcutData = own["sc"]
	var i := int(own["index"])
	if i <= 0 or i >= sc.nodes.size() - 1:
		return {}
	return ShortcutUtil.nearest_intersection(vp, mm.position, _snap_exclude(sc))

## Let go of a shortcut node that sits on an intersection: the shortcut is divided there and the intersection becomes a
## waypoint (ShortcutActions.split_at). Must run inside the drag's history group.
func _split_at_snap(snap: Dictionary) -> void:
	var own := ShortcutUtil.owner_of(_sc_node)
	if own.is_empty():
		return
	var sc: ShortcutData = own["sc"]
	var i := int(own["index"])
	var road := int(snap["id"])
	var was := Editor.race.shortcuts.find(sc)
	var second := ShortcutActions.split_at(sc, i, road)
	if second == null:
		return
	Editor.select([sc])
	var msg := "Split shortcut %d at road %d: it now ends there, and the new shortcut %d continues to %s." % [was, road, Editor.race.shortcuts.find(second), "the end of the route" if second.destination_intersection < 0 else "road %d" % second.destination_intersection]
	if ShortcutActions.last_split_edges > 0:
		msg += " Road %d is a waypoint of the AI route now (%d edge(s) divided)." % [road, ShortcutActions.last_split_edges]
	else:
		msg += " No AI route edge followed it, so no waypoint was added."
	Editor.notify(msg)

func _begin_shortcut_node_drag(node: ShortcutData.ShortcutNode) -> void:
	_sc_snap = {}
	_sc_node = node
	_mode = Drag.SHORTCUT_NODE
	_drag = DragEdit.new("Move shortcut node")
	_idx = _drag.track(node, &"position")
	_clear_hover()

func _is_ambient(item: Object, _handle: String) -> bool:
	return item is ControlledAmbient or item is ControlledTrain

## Controlled ambient: Move / Rotate / Speed press on its vehicle or any node of its path (it is selected first, then
## dragged); Path nodes works on the nodes themselves; Delete removes the ambient clicked.
func _press_ambient(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	if subtool == AMBIENT_NODES:
		return _press_ambient_nodes(vp, mb)
	var hit := vp.pick_hit(mb.position, _is_ambient)
	if hit.is_empty():
		return false # not on an ambient: normal click-to-select
	var a = hit["item"] # a ControlledAmbient or a ControlledTrain (a tram)
	if subtool == DELETE:
		if not Editor.is_selected(a):
			Editor.select([a])
		if a is ControlledTrain:
			TrainActions.delete_selected()
		else:
			AmbientActions.delete_selected()
		return true
	if subtool != MOVE and subtool != ROTATE and subtool != SPEED:
		return false
	Editor.select([a], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	if not Editor.is_selected(a):
		return true
	_ambient = a
	_amb_press = mb.position
	_amb_dragged = false
	match subtool:
		MOVE:
			var with_path := mb.alt_pressed
			_mode = Drag.MOVE_AMBIENT
			_drag = DragEdit.new("Move ambient and its path" if with_path else "Move ambient")
			_idx = _drag.track(a, &"position")
			_amb_pos0 = a.position
			var p: Variant = vp.ray_on_plane(mb.position, a.position.y)
			_amb_p0 = Vector3(p.x, 0.0, p.z) if p != null else Vector3.ZERO
			_amb_node_idx.clear()
			_amb_node_pos0.clear()
			if with_path and a is ControlledAmbient:
				for n in a.nodes:
					_amb_node_idx.append(_drag.track(n, &"position"))
					_amb_node_pos0.append(n.position)
		ROTATE:
			_mode = Drag.ROTATE_AMBIENT
			_drag = DragEdit.new("Rotate ambient")
			_idx = _drag.track(a, &"direction") # the vector itself: an untouched ambient is not changed by a click
		SPEED:
			_mode = Drag.AMBIENT_SPEED
			_drag = DragEdit.new("Change ambient speed")
			_idx = _drag.track(a, &"speed")
			_amb_v0 = a.speed
			_amb_y0 = mb.position.y
	return true

## Path nodes: press a node to drag it (Shift + press deletes it), press a segment to insert a node there and drag it,
## Ctrl + press the ground to add a node at the end of the selected ambient's path.
func _press_ambient_nodes(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var pt := AmbientUtil.nearest_node(vp, mb.position)
	if not pt.is_empty():
		var a: ControlledAmbient = pt["a"]
		var node: ControlledAmbient.PathNode = pt["node"]
		if mb.shift_pressed:
			AmbientActions.remove_node(a, node)
			Editor.select([a])
			_clear_hover()
			return true
		Editor.select([a])
		_begin_node_drag(a, node)
		return true
	if mb.ctrl_pressed or mb.meta_pressed:
		var sel := AmbientActions.selected()
		if sel.is_empty():
			return false
		var target: ControlledAmbient = sel[0]
		var pts := target.path_points()
		var y := pts[pts.size() - 1].y if not pts.is_empty() else target.position.y
		var g := vp.pick_placement(mb.position, y)
		if g.is_empty():
			return true
		_begin_node_drag(target, AmbientActions.append_node(target, g["position"]))
		return true
	var seg := AmbientUtil.nearest_segment(vp, mb.position)
	if seg.is_empty():
		return false # normal click-to-select
	var owner_a: ControlledAmbient = seg["a"]
	Editor.select([owner_a])
	_begin_node_drag(owner_a, AmbientActions.insert_node(owner_a, int(seg["index"]), seg["position"])) # grab it right away
	return true

func _begin_node_drag(a: ControlledAmbient, node: ControlledAmbient.PathNode) -> void:
	_ambient = a
	_amb_node = node
	_mode = Drag.AMBIENT_NODE
	_drag = DragEdit.new("Move path node")
	_idx = _drag.track(node, &"position")
	_clear_hover()

func _is_trigger_line(item: Object, _handle: String) -> bool:
	return item is TriggerData and (item as TriggerData).kind == TriggerData.Kind.LINE

## Trigger line: Move on an end drags that end, on the line anywhere else drags the whole line (the line
## is selected first); Delete removes the line clicked. Anything else is left to click-to-select.
func _press_trigger(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var end_hit := _nearest_trigger_end(vp, mb.position)
	var t: TriggerData = null
	if not end_hit.is_empty():
		t = end_hit["t"]
	else:
		var hit := vp.pick_hit(mb.position, _is_trigger_line)
		if hit.is_empty():
			return false
		t = hit["item"]
	if subtool == DELETE:
		if not Editor.is_selected(t):
			Editor.select([t])
		TriggerActions.delete_selected()
		return true
	if subtool != MOVE:
		return false
	Editor.select([t], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	if not Editor.is_selected(t):
		return true
	_trigger = t
	if not end_hit.is_empty():
		_trigger_end = end_hit["end"]
		_mode = Drag.MOVE_TRIGGER_END
		_drag = DragEdit.new("Move trigger line end")
		_idx = _drag.track(t, _trigger_end)
		return true
	_trig_y0 = (t.line_a.y + t.line_b.y) * 0.5
	var p: Variant = vp.ray_on_plane(mb.position, _trig_y0)
	if p == null:
		_trigger = null
		return true
	_trig_p0 = Vector3(p.x, 0.0, p.z)
	_trig_a0 = t.line_a
	_trig_b0 = t.line_b
	_mode = Drag.MOVE_TRIGGER
	_drag = DragEdit.new("Move trigger line")
	_idx = _drag.track(t, &"line_a")
	_idx2 = _drag.track(t, &"line_b")
	return true

## The end of a trigger line nearest to the cursor on screen (within TRIGGER_END_PX): { "t", "end" } or {}.
func _nearest_trigger_end(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var max_px := TRIGGER_END_PX * vp.pixel_scale()
	var best := {}
	var best_d := max_px * max_px
	for t in Editor.race.triggers:
		if t.kind != TriggerData.Kind.LINE:
			continue
		for end in [&"line_a", &"line_b"]:
			var q: Vector3 = t.get(end)
			if cam.is_position_behind(q):
				continue
			var d := cam.unproject_position(q).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"t": t, "end": end}
	return best

## `p0` moved by `delta` on the ground plane; its height follows the bound when Snap is on.
func _moved_end(vp: RaceViewport, p0: Vector3, delta: Vector3) -> Vector3:
	var x := p0.x + delta.x
	var z := p0.z + delta.z
	var y := p0.y
	if Settings.snap_to_bound:
		var h: Variant = vp.surface_height_at(x, z, y)
		if h != null:
			y = h
	return Vector3(x, y, z)

## Press on a racer: select it and start moving / rotating it.
func _press_racer(vp: RaceViewport, mb: InputEventMouseButton, mode: Drag) -> bool:
	var hit := vp.pick_hit(mb.position, _is_racer)
	if hit.is_empty():
		return false
	var r: Object = hit["item"]
	Editor.select([r], mb.shift_pressed, mb.ctrl_pressed or mb.meta_pressed)
	if not Editor.is_selected(r):
		return true
	_racer = r
	_mode = mode
	var player := r is RaceData
	var pp := &"player_position" if player else &"position"
	var dp := &"player_direction" if player else &"direction"
	if mode == Drag.MOVE_RACER:
		_drag = DragEdit.new("Move player start" if player else "Move opponent")
		_idx = _drag.track(r, pp)
	else:
		_drag = DragEdit.new("Rotate player start" if player else "Rotate opponent")
		_idx = _drag.track(r, dp)
	return true

func _motion(vp: RaceViewport, mm: InputEventMouseMotion) -> bool:
	if _mode == Drag.NONE:
		if mm.button_mask == 0:
			_hover_update(vp, mm.position)
		return false
	match _mode:
		Drag.MOVE_PROP:
			if not _prop_dragged and mm.position.distance_to(_prop_press) < PROP_DEADZONE:
				return true
			_prop_dragged = true
			var gp := vp.pick_placement(mm.position, _prop.position.y)
			if not gp.is_empty():
				_drag.apply(_idx, gp["position"])
			return true
		Drag.MOVE_POWERUP:
			if not _prop_dragged and mm.position.distance_to(_prop_press) < PROP_DEADZONE:
				return true
			_prop_dragged = true
			var gpu := vp.pick_placement(mm.position, _powerup.position.y)
			if not gpu.is_empty():
				_drag.apply(_idx, gpu["position"])
			return true
		Drag.ROTATE_PROP:
			if not _prop_dragged and mm.position.distance_to(_prop_press) < PROP_DEADZONE:
				return true
			_prop_dragged = true
			var pq: Variant = vp.ray_on_plane(mm.position, _prop.position.y)
			if pq != null:
				var pd := Vector3(pq.x - _prop.position.x, 0.0, pq.z - _prop.position.z)
				if pd.length() >= 0.5:
					var yaw := atan2(pd.x, pd.z)
					if mm.shift_pressed:
						yaw = snappedf(yaw, deg_to_rad(15.0))
					_drag.apply(_idx, yaw)
			return true
		Drag.SPLINE_POINT:
			var gs := vp.pick_placement(mm.position, _spline_point.position.y)
			if not gs.is_empty():
				_drag.apply(_idx, gs["position"])
			_update_live()
			return true
		Drag.SHORTCUT_NODE:
			# Same ray the shortcut tool places its points with, so the node sits exactly under the cursor.
			# Close to an intersection the node jumps onto it (release = split there); Alt: no snapping.
			var sn := _sc_snap_at(vp, mm)
			if not sn.is_empty():
				_drag.apply(_idx, sn["position"])
			else:
				var gn := vp.pick_placement(mm.position, _sc_node.position.y)
				if not gn.is_empty():
					_drag.apply(_idx, gn["position"])
			if int(sn.get("id", -2)) != int(_sc_snap.get("id", -2)):
				_sc_snap = sn
				_update_live()
			return true
		Drag.MOVE_TRIGGER_END:
			var ge := vp.pick_placement(mm.position, (_trigger.get(_trigger_end) as Vector3).y)
			if not ge.is_empty():
				_drag.apply(_idx, ge["position"])
			return true
		Drag.MOVE_TRIGGER:
			var pm: Variant = vp.ray_on_plane(mm.position, _trig_y0)
			if pm != null:
				var shift := Vector3(pm.x - _trig_p0.x, 0.0, pm.z - _trig_p0.z)
				_drag.apply(_idx, _moved_end(vp, _trig_a0, shift))
				_drag.apply(_idx2, _moved_end(vp, _trig_b0, shift))
			return true
		Drag.MOVE_AMBIENT:
			if not _amb_dragged and mm.position.distance_to(_amb_press) < PROP_DEADZONE:
				return true
			_amb_dragged = true
			var pa: Variant = vp.ray_on_plane(mm.position, _amb_pos0.y)
			if pa != null:
				var delta := Vector3(pa.x - _amb_p0.x, 0.0, pa.z - _amb_p0.z)
				_drag.apply(_idx, _moved_end(vp, _amb_pos0, delta))
				for i in _amb_node_idx.size():
					_drag.apply(_amb_node_idx[i], _moved_end(vp, _amb_node_pos0[i], delta))
			return true
		Drag.ROTATE_AMBIENT:
			if not _amb_dragged and mm.position.distance_to(_amb_press) < PROP_DEADZONE:
				return true
			_amb_dragged = true
			var pr: Variant = vp.ray_on_plane(mm.position, _ambient.position.y)
			if pr != null:
				var dd := Vector3(pr.x - _ambient.position.x, 0.0, pr.z - _ambient.position.z)
				if dd.length() >= 0.5:
					var yaw := atan2(dd.x, dd.z)
					if mm.shift_pressed:
						yaw = snappedf(yaw, deg_to_rad(15.0))
					var dy: float = _ambient.direction.y # the tilt of the file's vector is kept
					var h := sqrt(maxf(0.0, 1.0 - dy * dy))
					_drag.apply(_idx, Vector3(sin(yaw) * h, dy, cos(yaw) * h))
			return true
		Drag.AMBIENT_NODE:
			var gn := vp.pick_placement(mm.position, _amb_node.position.y)
			if not gn.is_empty():
				_drag.apply(_idx, gn["position"])
			_update_live()
			return true
		Drag.AMBIENT_SPEED:
			# Dragging up raises the speed: 100 px = 10 (Shift: 100 px = 2), in steps of 0.5 (Shift: 0.1).
			var per_px := 0.02 if mm.shift_pressed else 0.1
			var v := clampf(_amb_v0 + (_amb_y0 - mm.position.y) * per_px, 0.0, 200.0)
			_drag.apply(_idx, snappedf(v, 0.1 if mm.shift_pressed else 0.5))
			Editor.notify("Speed %.1f" % _ambient.speed)
			return true
		Drag.PROB:
			if _drag == null:
				if absf(mm.position.y - _y0) < PROP_DEADZONE:
					return true # still a click
				_edge = RouteActions.ensure_own_edge(Editor.active_route_opponent(), _edge)
				_drag = DragEdit.new("Change edge probability")
				_idx = _drag.track(_edge, &"probability")
			# Dragging up raises the probability: 200 px = the whole 0..1 range (Shift: 1000 px).
			var per_px := 0.001 if mm.shift_pressed else 0.005
			var prob := clampf(_p0 + (_y0 - mm.position.y) * per_px, 0.0, 1.0)
			_drag.apply(_idx, snappedf(prob, 0.001 if mm.shift_pressed else 0.01))
			return true
		Drag.MOVE_RACER:
			# Same ray the Checkpoint / Racer tools place with, so the racer sits exactly under the cursor.
			var g := vp.pick_placement(mm.position, RacerTool.pos_of(_racer).y)
			if not g.is_empty():
				_drag.apply(_idx, g["position"])
			return true
		Drag.ROTATE_RACER:
			var rp2 := RacerTool.pos_of(_racer)
			var rq2: Variant = vp.ray_on_plane(mm.position, rp2.y)
			if rq2 != null:
				var d := Vector3(rq2.x - rp2.x, 0.0, rq2.z - rp2.z)
				if d.length() >= 0.5:
					d = d.normalized()
					if mm.shift_pressed:
						var a := snappedf(atan2(d.z, d.x), deg_to_rad(15.0))
						d = Vector3(cos(a), 0.0, sin(a))
					_drag.apply(_idx, d)
			return true
		Drag.MOVE:
			var p: Variant = vp.ray_on_plane(mm.position, _cp.position.y)
			if p != null:
				var x: float = p.x + _grab.x
				var z: float = p.z + _grab.y
				var y := _cp.position.y
				if Settings.snap_to_bound:
					var h: Variant = vp.surface_height_at(x, z, y)
					if h != null:
						y = h
				_drag.apply(_idx, Vector3(x, y, z))
			return true
		Drag.RADIUS:
			var q: Variant = vp.ray_on_plane(mm.position, _cp.position.y)
			if q != null:
				var d := Vector2(q.x - _cp.position.x, q.z - _cp.position.z).length()
				var r := maxf(1.0, _r0 + (d - _d0))
				_drag.apply(_idx, snappedf(r, 1.0) if mm.shift_pressed else r)
			return true
	return false

func _release() -> bool:
	if _mode == Drag.NONE:
		return false
	var snap := _sc_snap
	var split := _mode == Drag.SHORTCUT_NODE and not snap.is_empty() and _sc_node != null
	if split:
		Editor.history.begin_group("Move shortcut node") # the move and the split are ONE undo step
	if _drag != null:
		_drag.commit() # null: a click on an edge that was never dragged
	if split:
		_split_at_snap(snap)
		Editor.history.end_group()
	_mode = Drag.NONE
	_drag = null
	_cp = null
	_racer = null
	_edge = null
	_prop = null
	_powerup = null
	_spline_point = null
	_trigger = null
	_ambient = null
	_amb_node = null
	_sc_node = null
	_sc_snap = {}
	_update_live()
	return true

func _cancel_drag() -> void:
	if _drag != null:
		_drag.cancel()
	_mode = Drag.NONE
	_drag = null
	_cp = null
	_racer = null
	_edge = null
	_prop = null
	_powerup = null
	_spline_point = null
	_trigger = null
	_ambient = null
	_amb_node = null
	_sc_node = null
	_sc_snap = {}
	_update_live()

# ------------------------------------------------- prop spline hover marks

## Ring on the control point / segment under the cursor (Edit points), the whole spline in red (Delete).
func _hover_update(vp: RaceViewport, pos: Vector2) -> void:
	if _kind == Kind.AMBIENT:
		var ah := {}
		if subtool == AMBIENT_NODES:
			ah = AmbientUtil.nearest_node(vp, pos)
			if ah.is_empty():
				ah = AmbientUtil.nearest_segment(vp, pos)
		if not ah.is_empty() or not _amb_hover.is_empty():
			_amb_hover = ah
			_update_live()
		return
	var h := {}
	if _kind == Kind.SHORTCUT:
		match subtool:
			MOVE, DELETE_NODE:
				h = ShortcutUtil.nearest_node(vp, pos)
			ADD_NODE:
				h = ShortcutUtil.nearest_segment(vp, pos)
			DELETE_SHORTCUT, PROBABILITY:
				var hs := ShortcutUtil.nearest_shortcut(vp, pos)
				if hs != null:
					h = {"sc": hs}
		if h.is_empty() and _hover.is_empty():
			return
		_hover = h
		_update_live()
		return
	if _kind == Kind.PROP_SPLINE:
		if subtool == SPLINE_POINTS:
			h = PropSplineUtil.nearest_point(vp, pos)
			if h.is_empty():
				h = PropSplineUtil.nearest_segment(vp, pos)
		elif subtool == DELETE:
			var sp := PropSplineUtil.nearest_spline(vp, pos)
			if sp != null:
				h = {"sp": sp}
	if h.is_empty() and _hover.is_empty():
		return
	_hover = h
	_update_live()

func _clear_hover() -> void:
	if _hover.is_empty() and _amb_hover.is_empty():
		return
	_hover = {}
	_amb_hover = {}
	_update_live()

func _update_live() -> void:
	if Editor.current_tool != self or _vp == null or not is_instance_valid(_vp):
		_free_live()
		return
	if _live == null or not is_instance_valid(_live):
		if _hover.is_empty() and _amb_hover.is_empty() and _sc_snap.is_empty():
			return
		_live = MeshInstance3D.new()
		_live.mesh = ImmediateMesh.new()
		_live.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vp.viewport.add_child(_live)
	var m := _live.mesh as ImmediateMesh
	m.clear_surfaces()
	if _hover.is_empty() and _amb_hover.is_empty() and _sc_snap.is_empty():
		return
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var del := subtool == DELETE
	if not _amb_hover.is_empty():
		AmbientUtil.hover_lines(_amb_hover, AmbientUtil.COL_OK, pos, col)
	elif _kind == Kind.SHORTCUT:
		ShortcutUtil.hover_lines(_hover, subtool, pos, col)
		if not _sc_snap.is_empty():
			ShortcutUtil.snap_lines(_sc_snap["position"], pos, col)
	else:
		PropSplineUtil.hover_lines(_hover, PropSplineUtil.COL_DEL if del else PropSplineUtil.COL_OK, del, pos, col)
	if pos.is_empty():
		return
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.vertex_color_use_as_albedo = true
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.render_priority = 12
	_mat.no_depth_test = not Settings.gizmo_depth_test
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	for i in pos.size():
		m.surface_set_color(col[i])
		m.surface_add_vertex(pos[i])
	m.surface_end()

func _free_live() -> void:
	if _live != null and is_instance_valid(_live):
		_live.queue_free()
	_live = null

## While a shortcut is selected: a handle on every node of every shortcut, so the nodes can be seen and picked.
func draw_overlay(renderer: Node3D) -> void:
	if Editor.current_tool != self or _kind != Kind.SHORTCUT:
		return
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	ShortcutUtil.node_handles(pos, col)
	if pos.is_empty():
		return
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.vertex_color_use_as_albedo = true
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.render_priority = 12
	_mat.no_depth_test = not Settings.gizmo_depth_test
	var m := ImmediateMesh.new()
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	for i in pos.size():
		m.surface_set_color(col[i])
		m.surface_add_vertex(pos[i])
	m.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	renderer.add_child(mi)
