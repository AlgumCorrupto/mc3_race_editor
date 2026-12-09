class_name ShortcutTool
extends EditorTool
## Shortcut tool (key 4): draws AI shortcuts. Subtools (toolbar row 2):
##   Start  click the ground / an intersection: draws the START shortcut from the grid slot of the selected
##          opponent (else the first one) to the first intersection of the route. Source road -1: its edge leaves
##          the route's start, so the AI follows the road instead of aiming in a straight line at the first waypoint.
##   New   click an intersection          starts a shortcut there (its first point)
##         click the ground               adds a point to the path (snapped to the bound)
##         click another intersection     finishes it: the last point sits on that intersection
##         A shortcut also puts waypoints on its two roads and the edge between them (the route stays one connected path).
##         Esc cancels the shortcut being drawn, Backspace / Del removes its last point.
##   End   like New, but a click never finishes the shortcut (an intersection under the cursor is just ground): press
##         Enter to finish it as the END shortcut (destination -1). Its last spline is the path to the route's end waypoint.
##   Connect click an intersection (it must already be on the AI route, unless the route is empty), then click another one:
##          puts a waypoint on both roads (existing ones are reused) and joins them with an AI route edge, WITHOUT drawing
##          a shortcut. If a shortcut already runs between the two roads the edge follows it (RouteActions.connect_waypoints).
##          Like the shortcut subtools it cannot make a disjoint connection: the route stays one connected path.
## While drawing, the draft lives in this tool, not in the race: nothing is written until the
## shortcut is finished, and then it is ONE undo step (ShortcutActions.add).
## Moving a node, adding / deleting a node and deleting a shortcut live in the Edit tool (key 2, with a shortcut selected).
##
## New / Start / End only make the GEOMETRY of a shortcut (ShortcutActions.add); Connect is the subtool that wires the AI route.
## The AI uses a shortcut when an AI route edge between waypoints on its source and destination roads follows it
## (RouteActions.connect_waypoints; ShortcutActions.add also switches existing plain edges between those roads over to it).
##
## "Intersection" = a road of the traffic network (<city>_city.aib) of type street / freeway
## intersection (untick "Intersections only" to start / end on any road). Without the traffic
## network the <city>.override ellipses are used. Intersections are picked by distance on screen.

const NEW := &"new"
const START := &"start"
const END := &"end"
const CONNECT := &"connect"
const PICK_PX := 24.0 ## how close (control pixels) the cursor must be to an intersection to pick it
const COL_DRAFT := Color(1.0, 0.45, 1.0)
const COL_MARK := Color(0.9, 0.55, 1.0, 0.55) ## every intersection that can be picked
const COL_OK := Color(0.4, 1.0, 0.5) ## hovered intersection that would be used
const COL_SAME := Color(0.7, 0.7, 0.7, 0.8) ## hovered, but it is where the shortcut starts

var intersections_only := true

var _vp: RaceViewport
var _src_id := -1 ## road id the shortcut starts on (-1 = nothing is being drawn)
var _pts: Array[Vector3] = [] ## points of the shortcut being drawn; the first is on the source intersection
var _hover := {} ## intersection under the cursor: { "id": int, "position": Vector3 } or {}
var _cursor := Vector3.ZERO ## where the next point would go (rubber band end)
var _press_consumed := false
var _mat: StandardMaterial3D
var _live: MeshInstance3D ## rubber band + hover ring: updated on every mouse move without rebuilding the race view
var _roads_for: AibData
var _roads_only := true
var _road_cache: Array[AibRoad] = [] ## the roads that can be picked (see _roads())

func _init() -> void:
	id = &"shortcut"
	display_name = "Shortcut"
	hint = "Draw AI shortcuts between intersections."
	shortcut_key = KEY_4
	pick_mask = RaceViewport.LAYER_ITEMS # checkpoints are not clickable here
	subtools = [
		{"id": NEW, "name": "New", "hint": "Click an intersection to start a shortcut, click to add points, click another intersection to finish it. Esc cancels, Backspace removes the last point."},
		{"id": START, "name": "Start", "hint": "Draw the start shortcut: click along the road from the opponent's grid slot, then click the route's first intersection to finish it. Select an opponent first to use its slot."},
		{"id": END, "name": "End", "hint": "Draw the end shortcut: click an intersection already on the route to start, click the ground to add points (clicking an intersection does not finish it), press Enter to finish: its last spline is the path to the route's end. Esc cancels, Backspace removes the last point."},
		{"id": CONNECT, "name": "Connect", "hint": "Connect two intersections on the AI route without a shortcut: click an intersection already on the route, then click another one. Both get a waypoint and an edge joins them (it follows a shortcut if one runs between them). Esc cancels."},
	]
	subtool = NEW
	Editor.race_replaced.connect(_cancel)
	Editor.city_changed.connect(_cancel) # the draft's roads belong to the old city
	subtool_changed.connect(_on_subtool_changed)

func _on_subtool_changed() -> void:
	_cancel() # a draft belongs to New
	_hover = {}
	_update_live()
	if Editor.current_tool == self:
		Editor.notify(current_hint())

func activate() -> void:
	if Editor.aib == null and Editor.intersections.is_empty():
		Editor.notify("No intersections to pick: the city's traffic network (<city>_city.aib) is not loaded - set the game path in Options > Settings.")
	elif Editor.aib == null:
		Editor.notify("WARNING: the traffic network (<city>_city.aib) is not loaded. The ids below come from the .override ellipses, which are not verified to be road ids: the AI may steer for the wrong roads. Set the game path in Options > Settings.")
	else:
		Editor.notify(current_hint())

func deactivate() -> void:
	_cancel()
	_free_live()

func build_options(c: Control) -> void:
	_build_new_options(c)

func _build_new_options(c: Control) -> void:
	var only_cb := CheckBox.new()
	only_cb.text = "Intersections only"
	only_cb.tooltip_text = "Only street / freeway intersections can start or end a shortcut. Untick to use any road of the traffic network."
	only_cb.button_pressed = intersections_only
	only_cb.toggled.connect(func(on: bool) -> void:
		intersections_only = on
		_hover = {}
		Editor.race.touch()) # redraw the pickable markers
	c.add_child(only_cb)
	c.add_child(SnapCheckBox.new())
	c.add_child(RouteToolOptions.new())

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
		var consumed := _press_consumed
		_press_consumed = false
		return consumed
	return false

func key_input(_vp_unused: RaceViewport, ev: InputEventKey) -> bool:
	if _pts.is_empty():
		return false
	if ev.keycode == KEY_ESCAPE:
		_cancel()
		Editor.notify("Connection cancelled." if subtool == CONNECT else "Shortcut cancelled.")
		return true
	if ev.keycode == KEY_ENTER or ev.keycode == KEY_KP_ENTER:
		if subtool == END:
			_finish_end()
		elif subtool == CONNECT:
			Editor.notify("Click another intersection to finish the connection.")
		else:
			Editor.notify("Enter only finishes a shortcut in the End subtool. Click an intersection to finish this one.")
		return true
	if ev.keycode == KEY_BACKSPACE or ev.keycode == KEY_DELETE:
		if _pts.size() <= 1:
			_cancel()
			Editor.notify("Shortcut cancelled.")
		else:
			_pts.pop_back()
			_drawing_changed()
		return true
	return false

func _motion(vp: RaceViewport, mm: InputEventMouseMotion) -> bool:
	_hover = _nearest(vp, mm.position)
	if subtool == END and not _pts.is_empty():
		_hover = {} # End: intersections are ordinary ground once the shortcut has started
	if not _hover.is_empty():
		_cursor = _hover["position"]
	elif not _pts.is_empty():
		var g2 := vp.pick_placement(mm.position, _last().y)
		if not g2.is_empty():
			_cursor = g2["position"]
	_update_live()
	return false

## Returns true when the click was used (otherwise the viewport does its normal click-to-select).
func _press(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	if subtool == CONNECT:
		return _press_connect(vp, mb)
	return _press_new(vp, mb)

## Connect: first click picks the road the edge leaves, second click the road it arrives at.
func _press_connect(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var hit := _nearest(vp, mb.position)
	if hit.is_empty():
		return not _pts.is_empty() # not on an intersection: swallow it while a connection is pending, else normal click-to-select
	var id := int(hit["id"])
	if _pts.is_empty():
		var why := _connect_start_problem(id)
		if why != "":
			Editor.notify(why)
			return true
		_src_id = id
		_pts.append(hit["position"])
		_cursor = hit["position"]
		_drawing_changed()
		return true
	if id == _src_id:
		Editor.notify("The connection starts on this intersection: click another one to connect it, Esc cancels.")
		return true
	_finish_connect(id)
	return true

## Why a connection cannot leave road `road_id` ("" = it can): once the route has waypoints, it has to leave one that is on it.
func _connect_start_problem(road_id: int) -> String:
	var opp := Editor.active_route_opponent()
	if RouteView.waypoints(opp).is_empty():
		return ""
	var at := RouteView.waypoint_on_road(opp, road_id)
	if at != null:
		if RouteView.is_shared(opp) and RouteView.cut_off(at):
			return "The waypoint on road %d is cut off from the start of the AI route, so a connection from it would be disjoint. Start from a waypoint that is reachable from the route's start." % road_id
		return ""
	return "Start on an intersection that is already on the AI route (a waypoint sits there): the route is one connected path. The first connection of a route can start anywhere."

## Second click: waypoints on both roads (existing ones reused) and an edge between them. ONE undo step.
func _finish_connect(dst_id: int) -> void:
	var src := _src_id
	_reset()
	var opp := Editor.active_route_opponent()
	Editor.history.begin_group("Connect intersections")
	var from_wp := RouteActions.add_waypoint(opp, src)
	var to_wp := RouteActions.add_waypoint(opp, dst_id)
	var edges_before := RouteView.edges(opp).size()
	var edge := RouteActions.connect_waypoints(opp, from_wp, to_wp)
	Editor.history.end_group()
	if edge.shortcut >= 0 and edge.shortcut < Editor.race.shortcuts.size():
		Editor.select([Editor.race.shortcuts[edge.shortcut]]) # the Edit tool then offers every shortcut subtool, not only Probability
	else:
		Editor.select([edge])
	if RouteView.edges(opp).size() == edges_before:
		Editor.notify("Road %d is already connected to road %d." % [src, dst_id])
	else:
		Editor.notify("Connected road %d -> road %d on the AI route." % [src, dst_id])

func _press_new(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var hit := _nearest(vp, mb.position)
	if subtool == END and not _pts.is_empty():
		hit = {} # End: a click never finishes the shortcut, Enter does
	if _pts.is_empty() and subtool == START:
		var grid := _grid_start()
		if grid.is_empty():
			Editor.notify("Place an opponent first (Racer tool): the start shortcut leaves its grid slot.")
			return true
		_src_id = -1 # start shortcut: no source road, its edge leaves the route's start
		_pts.append(grid["position"])
		# no return: this same click is the next point of the shortcut (or finishes it on an intersection)
	elif _pts.is_empty():
		if hit.is_empty():
			return false # not on an intersection
		var why := ShortcutActions.start_problem(int(hit["id"]))
		if why != "":
			Editor.notify(why)
			return true
		_src_id = int(hit["id"])
		_pts.append(hit["position"])
		_drawing_changed()
		return true
	if not hit.is_empty():
		if int(hit["id"]) == _src_id:
			Editor.notify("The shortcut starts on this intersection: click another one to finish it, or the ground to add a point.")
		else:
			_finish(hit)
		return true
	var g := vp.pick_placement(mb.position, _last().y)
	if g.is_empty():
		return true # swallow the click: a stray select would only lose the draft's context
	var p: Vector3 = g["position"]
	_pts.append(p)
	_cursor = p
	_drawing_changed()
	return true

## The last click: the shortcut ends on `hit`. One undo step; the new shortcut is selected.
func _finish(hit: Dictionary) -> void:
	var points: Array[Vector3] = []
	points.append_array(_pts)
	points.append(hit["position"])
	var src := _src_id
	var dst := int(hit["id"])
	_reset()
	var sc := ShortcutActions.add(src, dst, points)
	if sc == null:
		return
	Editor.select([sc])
	var msg := "Added shortcut %d: road %d -> road %d (%d points)." % [Editor.race.shortcuts.find(sc), src, dst, points.size()]
	if ShortcutActions.last_adopted > 0:
		msg += " %d existing plain AI edge(s) between these roads now follow it." % ShortcutActions.last_adopted
	Editor.notify(msg)

## Enter: the shortcut ends where it is, at the END of the route (destination -1). Its edge goes to the route's end.
func _finish_end() -> void:
	if _src_id < 0:
		Editor.notify("A start shortcut has to end on an intersection: click the route's first intersection.")
		return
	if _pts.size() < 2:
		Editor.notify("Add at least one ground point after the first intersection, then press Enter to end the route there.")
		return
	var points: Array[Vector3] = []
	points.append_array(_pts)
	var src := _src_id
	_reset()
	var sc := ShortcutActions.add(src, -1, points)
	if sc == null:
		return
	Editor.select([sc])
	Editor.notify("Added the END shortcut %d from road %d (%d points): its edge goes to the end of the route." % [Editor.race.shortcuts.find(sc), src, points.size()])

func _cancel() -> void:
	if _pts.is_empty():
		return
	_reset()
	Editor.race.touch()

func _reset() -> void:
	_src_id = -1
	_pts.clear()
	_hover = {}
	_update_live()

func _drawing_changed() -> void:
	var from_txt := "the grid" if _src_id < 0 else "road %d" % _src_id
	if subtool == END:
		Editor.notify("End shortcut from %s, %d point(s): click the ground to add points, press Enter to finish (Esc cancels, Backspace removes the last point)." % [from_txt, _pts.size()])
		Editor.race.touch()
		_update_live()
		return
	if subtool == CONNECT:
		Editor.notify("Connecting from road %d: click another intersection to connect it (Esc cancels)." % _src_id)
		Editor.race.touch()
		_update_live()
		return
	Editor.notify("Shortcut from %s, %d point(s): click the ground to add points, click another intersection to finish (Esc cancels, Backspace removes the last point)." % [from_txt, _pts.size()])
	Editor.race.touch() # redraw the draft
	_update_live()

func _last() -> Vector3:
	return _pts[_pts.size() - 1]

## Where a start shortcut begins: the grid slot of the selected opponent, else of the first one. {} = no opponent.
func _grid_start() -> Dictionary:
	for it in Editor.selection:
		if it is OpponentData:
			return {"position": (it as OpponentData).position}
	if not Editor.race.opponents.is_empty():
		return {"position": Editor.race.opponents[0].position}
	return {}

# ------------------------------------------- editing existing shortcuts

# ---------------------------------------- picking existing shortcuts

# ---------------------------------------------------------- picking

## The intersection nearest to the cursor on screen (within PICK_PX), or {}.
func _nearest(vp: RaceViewport, pos: Vector2) -> Dictionary:
	var cam := vp.camera
	var mouse := vp.viewport_pos(pos)
	var max_px := PICK_PX * vp.pixel_scale()
	var best := {}
	var best_d := max_px * max_px
	var aib := Editor.aib
	if aib != null:
		for r in _roads(aib):
			var p := r.effective_position()
			if cam.is_position_behind(p):
				continue
			var d := cam.unproject_position(p).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"id": r.index, "position": p}
	else: # no traffic network: the override ellipses are all there is
		for e in Editor.intersections:
			if cam.is_position_behind(e.position):
				continue
			var d := cam.unproject_position(e.position).distance_squared_to(mouse)
			if d < best_d:
				best_d = d
				best = {"id": e.id, "position": e.position}
	return best

## The roads that can start / end a shortcut. Cached per traffic network and "Intersections only".
func _roads(aib: AibData) -> Array[AibRoad]:
	if _roads_for != aib or _roads_only != intersections_only:
		_roads_for = aib
		_roads_only = intersections_only
		_road_cache.clear()
		for r in aib.roads:
			if not intersections_only or r.is_intersection():
				_road_cache.append(r)
	return _road_cache

func _candidate_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	var aib := Editor.aib
	if aib != null:
		for r in _roads(aib):
			out.append(r.effective_position())
	else:
		for e in Editor.intersections:
			out.append(e.position)
	return out

# ---------------------------------------------------------------- drawing

static func _add_line(pos: PackedVector3Array, col: PackedColorArray, a: Vector3, b: Vector3, c: Color) -> void:
	pos.append(a)
	pos.append(b)
	col.append(c)
	col.append(c)

static func _add_ring(pos: PackedVector3Array, col: PackedColorArray, center: Vector3, r: float, c: Color, seg: int = 20) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		_add_line(pos, col, center + Vector3(cos(a0) * r, 0.5, sin(a0) * r), center + Vector3(cos(a1) * r, 0.5, sin(a1) * r), c)

func _ensure_mat() -> void:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.vertex_color_use_as_albedo = true
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.render_priority = 12
	_mat.no_depth_test = not Settings.gizmo_depth_test

func _flush(m: ImmediateMesh, pos: PackedVector3Array, col: PackedColorArray) -> void:
	if pos.is_empty():
		return
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	for i in pos.size():
		m.surface_set_color(col[i])
		m.surface_add_vertex(pos[i])
	m.surface_end()

## Called whenever the race view is rebuilt: the pickable intersections and the shortcut being drawn.
func draw_overlay(renderer: Node3D) -> void:
	if Editor.current_tool != self:
		return
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	if not (subtool == END and not _pts.is_empty()): # End: nothing to pick once it has started
		for q in _candidate_positions():
			_add_ring(pos, col, q, 6.0, COL_MARK, 12)
			_add_line(pos, col, q, q + Vector3.UP * 10.0, COL_MARK)
	for i in _pts.size():
		var p := _pts[i]
		_add_line(pos, col, p + Vector3(-2, 0.5, 0), p + Vector3(2, 0.5, 0), COL_DRAFT)
		_add_line(pos, col, p + Vector3(0, 0.5, -2), p + Vector3(0, 0.5, 2), COL_DRAFT)
		if i > 0:
			_add_line(pos, col, _pts[i - 1] + Vector3.UP, p + Vector3.UP, COL_DRAFT)
	if not _pts.is_empty():
		_add_ring(pos, col, _pts[0], 9.0, COL_DRAFT)
	if pos.is_empty():
		return
	_ensure_mat()
	var m := ImmediateMesh.new()
	_flush(m, pos, col)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	renderer.add_child(mi)

## The part that follows the mouse: a ring on the hovered intersection and the rubber band from the
## last point to the cursor. Lives in the viewport (not the race view), so moving the mouse is cheap.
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
	_live_new(pos, col)
	_ensure_mat()
	_flush(m, pos, col)

## New: the rubber band from the last point to the cursor, and a ring on the hovered intersection.
func _live_new(pos: PackedVector3Array, col: PackedColorArray) -> void:
	if not _pts.is_empty():
		var a := _last() + Vector3.UP
		var b := _cursor + Vector3.UP
		_add_line(pos, col, a, b, Color(COL_DRAFT, 0.8))
		var d := b - a
		if d.length() > 1.0:
			d = d.normalized()
			var side := Vector3(-d.z, 0, d.x)
			_add_line(pos, col, b, b - d * 5.0 + side * 2.5, Color(COL_DRAFT, 0.8))
			_add_line(pos, col, b, b - d * 5.0 - side * 2.5, Color(COL_DRAFT, 0.8))
	if not _hover.is_empty():
		var hp: Vector3 = _hover["position"]
		var same := not _pts.is_empty() and int(_hover["id"]) == _src_id
		var hc := COL_SAME if same else COL_OK
		_add_ring(pos, col, hp, 10.0, hc)
		_add_line(pos, col, hp, hp + Vector3.UP * 14.0, hc)

func _free_live() -> void:
	if _live != null and is_instance_valid(_live):
		_live.queue_free()
	_live = null
