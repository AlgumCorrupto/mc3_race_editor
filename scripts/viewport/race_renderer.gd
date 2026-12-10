class_name RaceRenderer
extends Node3D
## Draws the race (checkpoints, links, trigger lines, shortcuts, opponents,
## player start) and builds one StaticBody3D "pick proxy" per selectable item.
## The body carries meta "item" so the viewport can map a ray hit to model data.
## Rebuilt (deferred, coalesced) whenever the race or selection changes.

const COL_CP := Color(0.2, 0.8, 1.0)
const BEACON_HEIGHT := 15000.0 ## how far up the far-away beacon goes (the camera's far plane is 20000)
## Checkpoint labels are WorldLabels (2D overlay: real pixels, stick to the view edge when
## off-screen, fade out with distance).
const CP_LABEL_FONT_SIZE := 78 ## px
const CP_LABEL_HEIGHT := 0.25 ## fraction of the cylinder height (0 = its base, 1 = its top)
const CP_LABEL_EDGE_MARGIN := 24.0 ## px from the view border when stuck to it
const CP_LABEL_FADE_START := 50.0 ## world units from the camera: fully visible closer than this
const CP_LABEL_FADE_END := 100.0 ## ... fully hidden from this distance on
const COL_SEL := MonokaiTheme.YELLOW
const COL_START := Color(0.2, 1.0, 0.3)
## The model inside a checkpoint (CheckpointStyle.create_marker), sized and placed relative to the ring radius.
const CP_MARKER_SIZE := 1.2 ## longest side of the model, in radii
const CP_MARKER_HEIGHT := 0.7 ## height of the model's centre above the checkpoint's base, in radii
const COL_TRIGGER := MonokaiTheme.ORANGE
const TRIGGER_HEIGHT := 4.0 ## height of the plane drawn for a trigger line
const VEHICLE_VISIBLE_M := 900.0 ## ambient vehicle meshes further than this from the camera are skipped
const COL_SHORTCUT := Color(0.9, 0.3, 1.0) ## base purple (route edges that follow a shortcut); each shortcut draws its own shade
const COL_OPP := Color(1.0, 0.3, 0.3)
const COL_COP := Color(0.25, 0.45, 1.0) ## police cars (OpponentData.is_cop)
const COL_PROP := Color(0.35, 0.8, 1.0)
const COL_SPLINE := Color(0.3, 1.0, 0.7)
const COL_POWERUP := Color(0.65, 0.25, 1.0) ## paint races: the power-up collectables (purple)
const POWERUP_MODEL := "res://resources/models/hud_powerup.obj" ## the model standing still inside a power-up (StationaryMarker)
const PU_MARKER_SIZE := 0.8 ## longest side of that model, in power-up radii
const PU_MARKER_HEIGHT := 0.55 ## height of its centre above the base, as a fraction of the power-up's height
const PU_SELECTED_LIGHTEN := 0.4 ## how far a selected power-up's colour moves towards white
const COL_AMBIENT := MonokaiTheme.MAGENTA ## controlled ambients (traffic vehicle + its path)
const COL_TRAIN := Color(1.0, 0.7, 0.3) ## controlled trams
## Half sizes of the placeholder box shown for a prop whose pack has no geometry (or is not found).
const PROP_BOX := Vector3(2.0, 2.0, 2.0)
const COL_INTERSECTION := Color(0.35, 0.6, 0.55, 0.8)

var _dirty := false
var _next_ok_ms := 0 ## a rebuild asked for before this tick waits for it (see request_rebuild)
var _amb_layer: Node3D ## the vehicles of the controlled ambients: kept between rebuilds (only moved / recoloured), not re-created
var _amb_cache := {} ## ControlledAmbient -> { "mi": MeshInstance3D, "key": String }
var _marker_layer: Node3D ## the models inside the checkpoints: kept between rebuilds so their animation keeps running
var _marker_cache := {} ## CheckpointData -> { "node": CheckpointMarker, "key": String }
var _marker_seen := {} ## checkpoints drawn by the rebuild in progress
var _amb_seen := {} ## ambients drawn by the rebuild in progress
var _models_game_path := ""
var _unshaded: StandardMaterial3D
var _fill_mat: StandardMaterial3D
var _cp_mat: ShaderMaterial ## checkpoint beams (resources/shaders/checkpoint_cylinder.gdshader)
var _cp_shader: Shader
var _cp_shader_no_depth: Shader ## same code with depth_test_disabled (Settings.gizmo_depth_test off)
var _pu_mat: ShaderMaterial ## power-up beams (resources/shaders/power_up_cylinder.gdshader)
var _pu_shader: Shader
var _pu_shader_no_depth: Shader
var _beacon_mat: ShaderMaterial ## far-away beacons (resources/shaders/checkpoint_beacon.gdshader)
var _beacon_shader: Shader
var _beacon_shader_no_depth: Shader
var _conv_mat: ShaderMaterial ## conveyor arrows of shortcut edges (resources/shaders/shortcut_conveyor.gdshader)
var _conv_shader: Shader
var _conv_shader_no_depth: Shader
var _conveyor: ShortcutConveyor ## filled while the routes are drawn, built at the end of _rebuild()
var _trig_mat: ShaderMaterial ## trigger line planes (resources/shaders/trigger_line.gdshader)
var _trig_shader: Shader
var _trig_shader_no_depth: Shader
var _dot_mat: ShaderMaterial ## moving dotted line of the Shortcut blocks (resources/shaders/dotted_line.gdshader)
var _dot_shader: Shader
var _dot_shader_no_depth: Shader
var _dotted: DottedPath ## filled while the shortcuts are drawn, built right after them

func _ready() -> void:
	_unshaded = StandardMaterial3D.new()
	_unshaded.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_unshaded.vertex_color_use_as_albedo = true
	_unshaded.no_depth_test = not Settings.gizmo_depth_test
	_unshaded.render_priority = 10
	_unshaded.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mat = StandardMaterial3D.new()
	_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill_mat.vertex_color_use_as_albedo = true
	_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fill_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED # translucent: never hides what is behind it
	_cp_shader = load("res://resources/shaders/checkpoint_cylinder.gdshader")
	_cp_shader_no_depth = _no_depth_variant(_cp_shader)
	_cp_mat = ShaderMaterial.new()
	_pu_shader = load("res://resources/shaders/power_up_cylinder.gdshader")
	_pu_shader_no_depth = _no_depth_variant(_pu_shader)
	_pu_mat = ShaderMaterial.new()
	_beacon_shader = load("res://resources/shaders/checkpoint_beacon.gdshader")
	_beacon_shader_no_depth = _no_depth_variant(_beacon_shader)
	_beacon_mat = ShaderMaterial.new()
	_conv_shader = load("res://resources/shaders/shortcut_conveyor.gdshader")
	_conv_shader_no_depth = _no_depth_variant(_conv_shader)
	_conv_mat = ShaderMaterial.new()
	_conv_mat.set_shader_parameter("arrow_tex", load("res://resources/textures/vector_arrow.svg"))
	_trig_shader = load("res://resources/shaders/trigger_line.gdshader")
	_trig_shader_no_depth = _no_depth_variant(_trig_shader)
	_trig_mat = ShaderMaterial.new()
	_dot_shader = load("res://resources/shaders/dotted_line.gdshader")
	_dot_shader_no_depth = _no_depth_variant(_dot_shader)
	_dot_mat = ShaderMaterial.new()
	_dot_mat.set_shader_parameter("line_tex", load("res://resources/textures/dotted_line.svg"))
	Editor.race_replaced.connect(_hook_race)
	Editor.selection_changed.connect(request_rebuild)
	Editor.intersections_changed.connect(request_rebuild)
	Editor.bounds_changed.connect(request_rebuild)
	Editor.tool_changed.connect(func(_t: EditorTool) -> void: request_rebuild())
	for t in Editor.tools:
		t.subtool_changed.connect(request_rebuild)
	Settings.changed.connect(request_rebuild)
	# The vehicle models are looked up under the game path / for the open city: look again when either changes
	# (a "not found" answer is remembered, so it would otherwise stay until a restart).
	_models_game_path = Settings.game_path
	Settings.changed.connect(func() -> void:
		if Settings.game_path != _models_game_path:
			_models_game_path = Settings.game_path
			_forget_vehicle_models())
	Editor.city_changed.connect(_forget_vehicle_models)
	_hook_race()

## Copy of a gizmo shader that ignores the depth buffer (View > Gizmos Respect Depth off).
func _no_depth_variant(shader: Shader) -> Shader:
	var v := Shader.new()
	v.code = shader.code.replace("render_mode unshaded,", "render_mode unshaded, depth_test_disabled,")
	return v

func _hook_race() -> void:
	if not Editor.race.changed.is_connected(request_rebuild):
		Editor.race.changed.connect(request_rebuild)
	request_rebuild()

func request_rebuild() -> void:
	if _dirty:
		return
	_dirty = true
	# The whole view is rebuilt on every change, so a drag asks for it on every mouse move. When a rebuild is slow, the next one
	# waits as long as the last took: the view then gets at most half of the time and the viewport keeps rendering in between.
	var wait := _next_ok_ms - Time.get_ticks_msec()
	if wait > 0 and is_inside_tree():
		get_tree().create_timer(wait / 1000.0).timeout.connect(_rebuild, CONNECT_ONE_SHOT)
	else:
		_rebuild.call_deferred()

## A purple of its own for every shortcut, taken from its id so it stays the same across redraws, saves and loads of the project
## (shortcuts drawn on top of each other can be told apart by colour).
static func _shortcut_shade(s: ShortcutData) -> Color:
	var h := absi(hash(s.uid))
	var hue := 0.70 + 0.13 * float(h % 1000) / 999.0 ## violet .. magenta
	var sat := 0.40 + 0.55 * float((h / 1000) % 1000) / 999.0
	var val := 0.75 + 0.25 * float((h / 1000000) % 1000) / 999.0
	return Color.from_hsv(hue, sat, val)

func _col(item: Object, base: Color) -> Color:
	return COL_SEL if Editor.is_selected(item) else base

func _rebuild() -> void:
	var t0 := Time.get_ticks_usec()
	_rebuild_now()
	_next_ok_ms = Time.get_ticks_msec() + int((Time.get_ticks_usec() - t0) / 1000.0)

func _rebuild_now() -> void:
	_unshaded.no_depth_test = not Settings.gizmo_depth_test
	_fill_mat.no_depth_test = not Settings.gizmo_depth_test
	var cp_shader := _cp_shader if Settings.gizmo_depth_test else _cp_shader_no_depth
	if _cp_mat.shader != cp_shader:
		_cp_mat.shader = cp_shader
	var pu_shader := _pu_shader if Settings.gizmo_depth_test else _pu_shader_no_depth
	if _pu_mat.shader != pu_shader:
		_pu_mat.shader = pu_shader
	var beacon_shader := _beacon_shader if Settings.gizmo_depth_test else _beacon_shader_no_depth
	if _beacon_mat.shader != beacon_shader:
		_beacon_mat.shader = beacon_shader
	var conv_shader := _conv_shader if Settings.gizmo_depth_test else _conv_shader_no_depth
	if _conv_mat.shader != conv_shader:
		_conv_mat.shader = conv_shader
	var trig_shader := _trig_shader if Settings.gizmo_depth_test else _trig_shader_no_depth
	if _trig_mat.shader != trig_shader:
		_trig_mat.shader = trig_shader
	var dot_shader := _dot_shader if Settings.gizmo_depth_test else _dot_shader_no_depth
	if _dot_mat.shader != dot_shader:
		_dot_mat.shader = dot_shader
	_dirty = false
	if _amb_layer == null or not is_instance_valid(_amb_layer):
		_amb_layer = Node3D.new()
		_amb_layer.name = "AmbientVehicles"
		add_child(_amb_layer)
		_amb_cache.clear()
	if _marker_layer == null or not is_instance_valid(_marker_layer):
		_marker_layer = Node3D.new()
		_marker_layer.name = "CheckpointMarkers"
		add_child(_marker_layer)
		_marker_cache.clear()
	for c in get_children():
		if c != _amb_layer and c != _marker_layer:
			c.queue_free()
	_amb_seen.clear()
	_marker_seen.clear()
	_conveyor = ShortcutConveyor.new()
	add_child(_conveyor)
	_dotted = DottedPath.new()
	add_child(_dotted)
	var race := Editor.race
	var lines := ImmediateMesh.new()
	lines.surface_begin(Mesh.PRIMITIVE_LINES, _unshaded)

	# Checkpoints: translucent cylinders (fill only, no outline) styled by role (CheckpointStyle)
	var fill_pos := PackedVector3Array()
	var fill_col := PackedColorArray()
	var beam_pos := PackedVector3Array()
	var beam_col := PackedColorArray()
	var beam_uv := PackedVector2Array()
	var beam_uv2 := PackedVector2Array()
	var beacon_pos := PackedVector3Array()
	var beacon_col := PackedColorArray()
	var beacon_uv := PackedVector2Array()
	var H := CheckpointData.height()
	var mode := race.mode()
	var count := race.checkpoints.size() if mode.has_checkpoints else 0 # follow races: none drawn (kept in the project)
	var show_move_gizmo := Editor.current_tool != null and Editor.current_tool.id == &"edit" \
		and Editor.current_tool.subtool == &"move"
	for i in count:
		var cp := race.checkpoints[i]
		var selected := Editor.is_selected(cp)
		var style := mode.checkpoint_style(i, count, cp)
		var col := style.display_color(selected)
		var nxt := race.next_checkpoint(cp)
		var r := maxf(cp.param_b, 2.0)
		GizmoDraw.beam_faces(beam_pos, beam_col, beam_uv, beam_uv2, cp.position, r, H, Color(col, 0.40 if selected else 0.22))
		GizmoDraw.beacon_faces(beacon_pos, beacon_col, beacon_uv, cp.position + Vector3.UP * H, BEACON_HEIGHT, Color(col, 1.0))
		_checkpoint_label(cp.position + Vector3(0, H * CP_LABEL_HEIGHT, 0), style.label(), style.label_color(selected))
		_checkpoint_marker(style.create_marker(col, nxt), cp, r)
		_cylinder_proxy(cp, r, H)
		# Edit tool > Move: a flat circle on the ground; dragging inside it moves the checkpoint.
		if show_move_gizmo and not Editor.selection.is_empty() and Editor.selection[0] == cp:
			GizmoDraw.disc_faces(fill_pos, fill_col, cp.position + Vector3.UP * 0.6, r, Color(0.85, 0.92, 1.0, 0.55))
			_move_handle(cp, r)
		if nxt != null and mode.checkpoint_links: # paint: capture points, no route from one to the next
			_line(lines, cp.position + Vector3.UP * 2, nxt.position + Vector3.UP * 2, Color(1, 1, 1, 0.5))
	if not beacon_pos.is_empty():
		var barr := []
		barr.resize(Mesh.ARRAY_MAX)
		barr[Mesh.ARRAY_VERTEX] = beacon_pos
		barr[Mesh.ARRAY_COLOR] = beacon_col
		barr[Mesh.ARRAY_TEX_UV] = beacon_uv
		var beacon_mesh := ArrayMesh.new()
		beacon_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, barr)
		var beacon_mi := MeshInstance3D.new()
		beacon_mi.mesh = beacon_mesh
		beacon_mi.material_override = _beacon_mat
		beacon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beacon_mi.extra_cull_margin = 500.0 # the shader widens the ribbon beyond its (zero-width) bounds
		add_child(beacon_mi)
	if not beam_pos.is_empty():
		var barrays := []
		barrays.resize(Mesh.ARRAY_MAX)
		barrays[Mesh.ARRAY_VERTEX] = beam_pos
		barrays[Mesh.ARRAY_COLOR] = beam_col
		barrays[Mesh.ARRAY_TEX_UV] = beam_uv
		barrays[Mesh.ARRAY_TEX_UV2] = beam_uv2
		var beam_mesh := ArrayMesh.new()
		beam_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, barrays)
		var beam_mi := MeshInstance3D.new()
		beam_mi.mesh = beam_mesh
		beam_mi.material_override = _cp_mat
		beam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(beam_mi)
	if not fill_pos.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = fill_pos
		arrays[Mesh.ARRAY_COLOR] = fill_col
		var fill_mesh := ArrayMesh.new()
		fill_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var fill_mi := MeshInstance3D.new()
		fill_mi.mesh = fill_mesh
		fill_mi.material_override = _fill_mat
		fill_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fill_mi)

	# Player start and opponents: the car model, one solid colour, facing their direction
	if mode.has_player_start: # a follow race has none: its PlayerPosDir is a (0,0,0) placeholder
		var sc := _col(race, COL_START)
		_car(race.player_position, race.player_direction, sc)
		_label(race.player_position + Vector3(0, 4, 0), "START", sc)
		_car_proxy(race, race.player_position, race.player_direction)
	for o in race.opponents:
		var oc := _col(o, COL_COP if o.is_cop else COL_OPP)
		_car(o.position, o.direction, oc)
		_car_proxy(o, o.position, o.direction)
		if mode.single_opponent:
			# Follow race: this car is the leader. The ring is FollowMaxDistance around it.
			_label(o.position + Vector3(0, 4, 0), "LEADER", oc)
			_ring(lines, o.position, race.follow_max_distance, Color(oc, 0.45), 96)

	# Props: a box with a nose arrow (the +Z side), the type as label
	for p in race.props:
		_prop_gizmo(lines, p)
	for sp in race.prop_splines:
		_spline_gizmo(lines, sp)

	# Paint races: the power-up collectables. A purple beam (opaque base, transparent top) with the power-up model standing still in it
	if mode.has_power_ups:
		var pu_pos := PackedVector3Array()
		var pu_col := PackedColorArray()
		var pu_uv := PackedVector2Array()
		var pu_uv2 := PackedVector2Array()
		for pu in race.power_ups:
			_power_up(pu, pu_pos, pu_col, pu_uv, pu_uv2)
		if not pu_pos.is_empty():
			var parrays := []
			parrays.resize(Mesh.ARRAY_MAX)
			parrays[Mesh.ARRAY_VERTEX] = pu_pos
			parrays[Mesh.ARRAY_COLOR] = pu_col
			parrays[Mesh.ARRAY_TEX_UV] = pu_uv
			parrays[Mesh.ARRAY_TEX_UV2] = pu_uv2
			var pu_mesh := ArrayMesh.new()
			pu_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parrays)
			var pu_mi := MeshInstance3D.new()
			pu_mi.mesh = pu_mesh
			pu_mi.material_override = _pu_mat
			pu_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(pu_mi)

	# Controlled ambients: the vehicle and the path it drives
	for a in race.ambients:
		_ambient_gizmo(lines, a)
	for tr in race.trains:
		_train_gizmo(lines, tr)
	for gone_cp in _marker_cache.keys():
		if not _marker_seen.has(gone_cp):
			(_marker_cache[gone_cp]["node"] as Node).queue_free()
			_marker_cache.erase(gone_cp)
	for gone in _amb_cache.keys():
		if not _amb_seen.has(gone):
			(_amb_cache[gone]["mi"] as MeshInstance3D).queue_free()
			_amb_cache.erase(gone)

	# Trigger lines: a plane (opaque at the bottom, transparent at the top) with a U stroke
	var trig_pos := PackedVector3Array()
	var trig_col := PackedColorArray()
	var trig_uv := PackedVector2Array()
	var trig_uv2 := PackedVector2Array()
	for t in race.triggers:
		if t.kind != TriggerData.Kind.LINE:
			continue
		var tc := _col(t, COL_TRIGGER)
		if t.line_a.distance_to(t.line_b) > 0.001:
			GizmoDraw.trigger_plane_faces(trig_pos, trig_col, trig_uv, trig_uv2, t.line_a, t.line_b, TRIGGER_HEIGHT, tc)
		var mid := (t.line_a + t.line_b) * 0.5
		_proxy(t, mid + Vector3.UP * 2, Vector3(maxf(t.line_a.distance_to(t.line_b), 2.0), 5, 3), \
			Basis(Vector3.UP, atan2(-(t.line_b - t.line_a).z, (t.line_b - t.line_a).x)))

	if not trig_pos.is_empty():
		var tarr := []
		tarr.resize(Mesh.ARRAY_MAX)
		tarr[Mesh.ARRAY_VERTEX] = trig_pos
		tarr[Mesh.ARRAY_COLOR] = trig_col
		tarr[Mesh.ARRAY_TEX_UV] = trig_uv
		tarr[Mesh.ARRAY_TEX_UV2] = trig_uv2
		var trig_mesh := ArrayMesh.new()
		trig_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tarr)
		var trig_mi := MeshInstance3D.new()
		trig_mi.mesh = trig_mesh
		trig_mi.material_override = _trig_mat
		trig_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(trig_mi)

	# What the triggers start: a line from the trigger line to each ambient it starts, a label for the timed ones
	_trigger_links(lines, race)

	# Shortcuts
	for si in race.shortcuts.size():
		var s := race.shortcuts[si]
		var shc := _col(s, _shortcut_shade(s))
		if _shortcut_edge_selected(si):
			shc = COL_SEL
		var body := _new_body(s)
		var path := PackedVector3Array() # drawn as a moving dotted line, start -> end = the way the AI drives it
		for n in s.nodes:
			path.append(n.position)
		_dotted.add_path(path, shc)
		for i in s.nodes.size():
			var cs := CollisionShape3D.new()
			cs.shape = SphereShape3D.new()
			(cs.shape as SphereShape3D).radius = 4.0
			cs.position = s.nodes[i].position
			body.add_child(cs)
		# Dotted link from the path ends to the intersections they connect.
		if not s.nodes.is_empty():
			var src: Variant = Editor.road_position(s.source_intersection)
			var dst: Variant = Editor.road_position(s.destination_intersection)
			if src != null:
				_line(lines, s.nodes[0].position, src, Color(shc, 0.5))
			if dst != null:
				_line(lines, s.nodes[s.nodes.size() - 1].position, dst, Color(shc, 0.5))

	_dotted.build(_dot_mat)

	# AI routes: waypoints sit on roads, edges carry the probabilities
	_draw_routes(lines, race)
	_conveyor.build(_conv_mat)

	# Intersections (read-only reference layer)
	if Settings.show_intersections:
		for e in Editor.intersections:
			var ic := _col(e, COL_INTERSECTION)
			_ellipse(lines, e, ic)
			var body := _new_body(e)
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = maxf(maxf(e.radius_a, e.radius_b), 3.0)
			cyl.height = 2.0
			cs.shape = cyl
			cs.position = e.position
			body.add_child(cs)
			if Editor.is_selected(e):
				_label(e.position + Vector3(0, 6, 0), str(e.id), ic)

	lines.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = lines
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	for t in Editor.tools:
		t.draw_overlay(self)

# --------------------------------------------------------------- AI routes

## The opponent whose route is being edited: the Edit tool is active (its route click targets, Edit > Probability).
func _route_focus() -> OpponentData:
	var t := Editor.current_tool
	if t == null:
		return null
	# The Edit tool always shows the route's click targets, so an edge can be clicked to start editing it.
	if t.id == &"edit":
		return Editor.active_route_opponent()
	return null

## Probability labels are drawn for Edit > Probability and every subtool of a selected shortcut (each
## shortcut shows the probability of the edge that follows it, or "0.00 (add)" when none does); the Edit tool in any other
## state only needs the click targets.
func _edge_labels_on() -> bool:
	var t := Editor.current_tool
	if t == null:
		return false
	return t.id == &"edit" and (t.subtool == &"probability" or EditTool.kind_of_selection() == EditTool.Kind.SHORTCUT)

## AI routes. Two rules only:
##   View > Show All AI Routes ON : the shared route + every opponent's own route are drawn.
##   OFF                          : only the route being edited (Edit > Probability)
##                                  + the shared route.
## The edited route is bright yellow, the shared route is pale yellow while an opponent is edited, every
## other opponent's route is red. Only the edited route has pick proxies and probability labels, so
## overlapping routes cannot be hit instead. Nothing is de-duplicated.
func _draw_routes(lines: ImmediateMesh, race: RaceData) -> void:
	var focus := _route_focus()
	var shared := race.shared_opponent
	var show := Settings.show_routes
	var dim := Color(1.0, 0.45, 0.35, 0.45)
	var bright_c := Color(1, 1, 0.3, 1.0)
	var pale := Color(0.95, 0.9, 0.55, 0.85)
	var grid_start: Vector3 = (race.opponents[0].position if not race.opponents.is_empty() else race.player_position) + Vector3.UP
	var shared_count := shared.route.waypoints.size()

	if focus == shared:
		_draw_route_set(lines, shared.route.waypoints, shared.route.edges, 0, grid_start, bright_c, true, true, true)
	elif focus != null:
		if focus.uses_shared:
			_draw_route_set(lines, shared.route.waypoints, RouteView.shared_edges(focus), 0, focus.position + Vector3.UP, pale, true, true, true)
	elif show:
		_draw_route_set(lines, shared.route.waypoints, shared.route.edges, 0, grid_start, dim, false, false, true)

	if focus != null:
		_draw_ghost_shortcuts(focus)

	# Every other opponent's own route, in red, labelled by nothing but its colour. Only when "Routes" is
	# on; with it off just the edited route (+ the shared one above) is drawn. No de-duplication: each
	# opponent's route is drawn, even when it is identical to another's.
	for o in race.opponents:
		var is_focus := o == focus
		if not show and not is_focus:
			continue
		if o.route.waypoints.is_empty() and o.route.edges.is_empty():
			continue
		_draw_route_set(lines, o.route.waypoints, o.route.edges, shared_count if o.uses_shared else 0, o.position + Vector3.UP,
			bright_c if is_focus else dim, is_focus, is_focus, false)

## Shortcuts that connect to the edited route (waypoints on both roads, joined by any path of edges) but
## that no edge follows yet: a pale "0.00 (add)" on the shortcut; clicking it adds the edge.
func _draw_ghost_shortcuts(focus: OpponentData) -> void:
	var shortcuts := Editor.race.shortcuts
	for idx in RouteView.ghost_shortcuts(focus):
		var sc := shortcuts[idx]
		var ws := RouteView.waypoint_on_road(focus, sc.source_intersection)
		var wd := RouteView.waypoint_on_road(focus, sc.destination_intersection)
		var path := PackedVector3Array()
		for n in sc.nodes:
			path.append(n.position)
		if path.size() < 2:
			var pa: Variant = ws.world_position()
			var pb: Variant = wd.world_position()
			if pa == null or pb == null:
				continue
			path = PackedVector3Array([pa, pb])
		var g := GhostEntry.new()
		g.from = ws
		g.to = wd
		g.shortcut = idx
		for i in range(1, path.size()):
			_edge_proxy(g, path[i - 1], path[i])
		if _edge_labels_on():
			_edge_label(path, "0.00 (add)", Color(COL_SHORTCUT, 0.6))

## One group of waypoints + edges: markers, arrows, and (when `proxies`) click targets and labels.
## `first_index` is the index of the first waypoint in the opponent's route (labels). With
## `chain` and no edges the waypoints are simply chained in order.
func _draw_route_set(lines: ImmediateMesh, wps: Array[RouteWaypoint], edges: Array[RouteEdge], first_index: int,
		start: Vector3, rc: Color, labels: bool, proxies: bool, chain: bool) -> void:
	for i in wps.size():
		var w := wps[i]
		var p: Variant = w.world_position()
		if p == null:
			continue
		var wc := COL_SEL if Editor.is_selected(w) else rc
		_vline(lines, p, 6.0, wc)
		_line(lines, p + Vector3(-2, 0.5, 0), p + Vector3(2, 0.5, 0), wc)
		_line(lines, p + Vector3(0, 0.5, -2), p + Vector3(0, 0.5, 2), wc)
		if labels and _edge_labels_on():
			_label(p + Vector3(0, 8, 0), "wp%d (#%d)" % [first_index + i, w.road_id], wc)
		if proxies:
			_sphere_proxy(w, p + Vector3.UP * 3.0, 5.0)
	if edges.is_empty():
		if chain:
			for i in range(1, wps.size()):
				var pa: Variant = wps[i - 1].world_position()
				var pb: Variant = wps[i].world_position()
				if pa != null and pb != null:
					_conveyor.add_edge(pa, pb, rc)
		return
	var geometry := Editor.race.shared_opponent.route # edge_ends() only needs the edge itself
	for e in edges:
		var ends := geometry.edge_ends(e, start)
		var path := _edge_path(e, ends)
		if path.size() < 2:
			continue # nothing to draw: unknown road and no shortcut path to fall back on
		var ec := rc
		if e.shortcut >= 0:
			ec = Color(COL_SHORTCUT, rc.a) # follows a Shortcut block; plain edges are straight AI legs
		if Editor.is_selected(e):
			ec = COL_SEL
		if e.shortcut < 0 and not ends.is_empty(): # edges that follow a Shortcut draw nothing: the shortcut's dotted line is already there
			_conveyor.add_edge(ends[0], ends[1], ec) # no polyline: arrows flow along the edge instead
		if proxies:
			# An edge that follows a shortcut has NO hitbox: its path is the shortcut's own dotted line, and a click
			# there must select the SHORTCUT (all its subtools), never the bare edge (Probability only). Only
			# straight legs between two waypoints are clickable edges. The label below is still drawn on the path.
			if e.shortcut < 0 or e.shortcut >= Editor.race.shortcuts.size():
				for i in range(1, path.size()):
					_edge_proxy(e, path[i - 1], path[i])
			if _edge_labels_on() and not RouteActions.probability_locked(e): # start edges have no probability
				var text := "%.2f" % e.probability if e.to != null else "%.2f -> end" % e.probability
				_edge_label(path, text, ec)

## Where an edge is drawn / clicked: its two ends, or, for an edge that follows a Shortcut block, the nodes of it.
## `ends` may be empty (a waypoint's road is unknown): a shortcut edge still has its own path then.
func _edge_path(e: RouteEdge, ends: Array[Vector3]) -> PackedVector3Array:
	var shortcuts := Editor.race.shortcuts
	if e.shortcut >= 0 and e.shortcut < shortcuts.size() and shortcuts[e.shortcut].nodes.size() >= 2:
		var out := PackedVector3Array()
		for n in shortcuts[e.shortcut].nodes:
			out.append(n.position)
		return out
	if ends.size() < 2:
		return PackedVector3Array()
	return PackedVector3Array([ends[0], ends[1]])

## The point half way along a polyline (by length).
func _path_midpoint(path: PackedVector3Array) -> Vector3:
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
	var left := total * 0.5
	for i in range(1, path.size()):
		var seg := path[i - 1].distance_to(path[i])
		if left <= seg and seg > 0.0:
			return path[i - 1].lerp(path[i], left / seg)
		left -= seg
	return path[path.size() - 1]

## True if a selected route edge follows shortcut block `index` (its dotted line is then drawn selected).
func _shortcut_edge_selected(index: int) -> bool:
	for it in Editor.selection:
		if it is RouteEdge and it.shortcut == index:
			return true
	return false

## Probability label of an edge: fixed at the midpoint of its path (half way along its shortcut's
## spline for a shortcut edge), it never moves.
func _edge_label(path: PackedVector3Array, text: String, c: Color) -> void:
	var l := WorldLabel.new(text, _path_midpoint(path) + Vector3.UP * 3.0, c, 30)
	l.stick_to_edges = false
	l.fade_start = 250.0
	l.fade_end = 600.0
	l.fade_axes = Vector3(1, 0, 1)
	add_child(l)

## Click target of a waypoint: a sphere around its marker.
func _sphere_proxy(item: Object, center: Vector3, radius: float) -> void:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = center
	_new_body(item).add_child(cs)

## Click target of an edge: a thin cylinder along the arrow.
func _edge_proxy(e: Object, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var dist := d.length()
	if dist < 1.0:
		return
	var dir := d / dist
	var basis := Basis.IDENTITY
	if dir.is_equal_approx(Vector3.DOWN):
		basis = Basis(Vector3.RIGHT, PI)
	elif not dir.is_equal_approx(Vector3.UP):
		basis = Basis(Quaternion(Vector3.UP, dir))
	var shape := CylinderShape3D.new()
	shape.radius = 2.5
	shape.height = dist
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = Transform3D(basis, (a + b) * 0.5 + Vector3.UP * 1.0)
	_new_body(e).add_child(cs)

# ------------------------------------------------------------- car model

const CAR_MODEL := "res://resources/models/MURCIELAGO.obj"
## The model sits off-origin (x -2.46..-0.82, y -1.21..-0.44, z -2.43..0.75) and is 3.2 long, nose
## towards +Z. These put its bottom centre on the origin and scale it to about 4.8 m.
const CAR_OFFSET := Vector3(1.6357, 1.2063, 0.8376)
const CAR_SCALE := 1.5
const CAR_SIZE := Vector3(2.5, 1.2, 4.8) ## box of the model after scaling (click target)
var _car_mesh: Mesh
var _car_mats: Dictionary = {} ## Color -> StandardMaterial3D
var _prop_mats: Dictionary = {} ## Color -> StandardMaterial3D (props drawn from their pack geometry)

## Orientation that turns the model's nose (+Z) to `dir` (horizontal part only).
func _car_basis(dir: Vector3) -> Basis:
	var flat := Vector3(dir.x, 0.0, dir.z)
	var yaw := atan2(flat.x, flat.z) if flat.length() > 0.001 else 0.0
	return Basis(Vector3.UP, yaw)

## A car at `pos` (on the ground) facing `dir`: the whole mesh in ONE plain solid material.
func _car(pos: Vector3, dir: Vector3, color: Color) -> void:
	if _car_mesh == null:
		_car_mesh = load(CAR_MODEL) as Mesh
	if _car_mesh == null:
		return
	if not _car_mats.has(color):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		_car_mats[color] = m
	var basis := _car_basis(dir)
	var mi := MeshInstance3D.new()
	mi.mesh = _car_mesh
	mi.material_override = _car_mats[color]
	mi.transform = Transform3D(basis.scaled(Vector3.ONE * CAR_SCALE), pos + basis * (CAR_OFFSET * CAR_SCALE))
	add_child(mi)

func _car_proxy(item: Object, pos: Vector3, dir: Vector3) -> void:
	var basis := _car_basis(dir)
	_proxy(item, pos + Vector3.UP * (CAR_SIZE.y * 0.5), CAR_SIZE, basis)

# ------------------------------------------------------------------ props

func _prop_gizmo(lines: ImmediateMesh, p: PropData) -> void:
	var c := _col(p, COL_PROP)
	var b := p.orientation()
	var pack := PropLibrary.find(p.type_name)
	var mesh: ArrayMesh = pack.get_mesh() if pack != null else null
	# Local box of the prop: the mesh's bounds, or a placeholder when the pack has no geometry.
	var box := AABB(Vector3(-PROP_BOX.x, 0.0, -PROP_BOX.z), PROP_BOX * 2.0)
	if mesh != null:
		# The box / arrow / click target live in the heading frame (+Z = the arrow); the mesh is turned by
		# MODEL_YAW so the model's own front faces the arrow, and its bounds are turned with it.
		var fix := PropData.model_basis()
		box = Transform3D(fix, Vector3.ZERO) * mesh.get_aabb()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		if Editor.is_selected(p) or not _has_own_materials(mesh):
			mi.material_override = _prop_material(c) # the selection tint; otherwise the pack's own textured materials
		mi.transform = Transform3D(b * fix, p.position)
		add_child(mi)
	var selected := Editor.is_selected(p)
	if mesh == null or selected:
		var corners: Array[Vector3] = []
		for ix in 2:
			for iy in 2:
				for iz in 2:
					corners.append(p.position + b * (box.position + box.size * Vector3(ix, iy, iz)))
		# corner index = ix * 4 + iy * 2 + iz: edges join corners that differ in one bit
		for i in 8:
			for bit in [1, 2, 4]:
				if i & bit == 0:
					_line(lines, corners[i], corners[i | bit], c)
		# nose arrow along the prop's +Z, on top of the box
		var top := box.position.y + box.size.y
		var front := box.position.z + box.size.z
		var from := p.position + b * Vector3(0, top, 0)
		var nose := p.position + b * Vector3(0, top, front + box.size.z * 0.3)
		_line(lines, from, nose, c)
		_line(lines, nose, nose + b * Vector3(-box.size.x * 0.1, 0, -box.size.z * 0.1), c)
		_line(lines, nose, nose + b * Vector3(box.size.x * 0.1, 0, -box.size.z * 0.1), c)
	if selected:
		_label(p.position + b * Vector3(0, box.position.y + box.size.y, 0) + Vector3(0, 1.5, 0), p.type_name, c)
	var size := box.size.max(Vector3.ONE * 0.5)
	_proxy(p, p.position + b * box.get_center(), size, b)

## One power-up: its beam (a cylinder of its radius and height, added to the arrays the caller turns into ONE mesh), the model
## standing still inside it and a click target. Purple, lightened when selected.
func _power_up(pu: PowerUpData, pos: PackedVector3Array, col: PackedColorArray, uv: PackedVector2Array, uv2: PackedVector2Array) -> void:
	var c := COL_POWERUP.lerp(Color.WHITE, PU_SELECTED_LIGHTEN) if Editor.is_selected(pu) else COL_POWERUP
	var r := maxf(pu.radius, 0.5)
	var h := maxf(pu.height, 1.0)
	GizmoDraw.beam_faces(pos, col, uv, uv2, pu.position, r, h, Color(c, 1.0), 24)
	var marker := StationaryMarker.new()
	marker.configure(POWERUP_MODEL, c)
	_place_marker(marker, pu, pu.position + Vector3.UP * h * PU_MARKER_HEIGHT, r * PU_MARKER_SIZE)
	_sphere_proxy(pu, pu.position + Vector3.UP * h * 0.5, maxf(r * 0.6, 2.0))

## A prop spline: its path, its control points and the props along it (one MultiMesh per spline).
func _spline_gizmo(lines: ImmediateMesh, sp: PropSplineData) -> void:
	var c := _col(sp, COL_SPLINE)
	var selected := Editor.is_selected(sp)
	var pts := sp.path()
	for i in range(1, pts.size()):
		_line(lines, pts[i - 1] + Vector3.UP * 0.4, pts[i] + Vector3.UP * 0.4, c)
	var cross := 2.5 if selected else 1.2
	for pt in sp.points:
		var q := pt.position + Vector3.UP * 0.5
		_line(lines, q + Vector3(-cross, 0, 0), q + Vector3(cross, 0, 0), c)
		_line(lines, q + Vector3(0, 0, -cross), q + Vector3(0, 0, cross), c)
		_line(lines, pt.position, pt.position + Vector3.UP * (6.0 if selected else 3.0), c)
		_proxy(sp, pt.position + Vector3.UP * 1.5, Vector3(4.0, 3.0, 4.0)) # click a point to select the spline
	if selected and not sp.points.is_empty():
		_label(sp.points[0].position + Vector3(0, 8.0, 0), "%s x%d" % [sp.type_name, sp.placements().size()], c)
	var places := sp.placements()
	if places.is_empty():
		return
	var pack := PropLibrary.find(sp.type_name)
	var mesh: ArrayMesh = pack.get_mesh() if pack != null else null
	if mesh != null:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = places.size()
		var fix := PropData.model_basis()
		for i in places.size():
			mm.set_instance_transform(i, Transform3D(places[i].basis * fix, places[i].origin))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if selected or not _has_own_materials(mesh):
			mmi.material_override = _prop_material(c)
		add_child(mmi)
		return
	# No geometry (pack not found / not decodable): a placeholder box at every prop
	var box := AABB(Vector3(-PROP_BOX.x, 0.0, -PROP_BOX.z), PROP_BOX * 2.0)
	for t in places:
		for i in 8:
			for bit in [1, 2, 4]:
				if i & bit == 0:
					var a := t.origin + t.basis * (box.position + box.size * Vector3((i >> 2) & 1, (i >> 1) & 1, i & 1))
					var j: int = i | bit
					var b := t.origin + t.basis * (box.position + box.size * Vector3((j >> 2) & 1, (j >> 1) & 1, j & 1))
					_line(lines, a, b, c)

## True when the prop mesh carries the materials decoded from its pack (PropMeshFile), so it is drawn textured.
func _has_own_materials(mesh: ArrayMesh) -> bool:
	return mesh.get_surface_count() > 0 and mesh.surface_get_material(0) != null

func _prop_material(c: Color) -> StandardMaterial3D:
	if not _prop_mats.has(c):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.cull_mode = BaseMaterial3D.CULL_DISABLED # the strip winding of the packs is not trusted
		_prop_mats[c] = m
	return _prop_mats[c]

# -------------------------------------------------------- controlled ambients

func _forget_vehicle_models() -> void:
	VaLibrary.invalidate()
	VaLoose.invalidate()
	request_rebuild()

## A controlled ambient: its vehicle (the model, in one colour), the path it follows (line with direction arrows,
## a cross + post at every node) and, when selected, a nose arrow and a label with the model and the speed.
## Clicking the vehicle or any node selects it.
func _ambient_gizmo(lines: ImmediateMesh, a: ControlledAmbient) -> void:
	var c := _col(a, COL_AMBIENT)
	var selected := Editor.is_selected(a)
	var mdl := AmbientDraw.model(a.vehicle)
	var key := "%s|%s|%d" % [a.vehicle, c.to_html(false), mdl.get_instance_id() if mdl != null else 0]
	var entry: Dictionary = _amb_cache.get(a, {})
	if entry.is_empty() or entry["key"] != key:
		if not entry.is_empty():
			(entry["mi"] as MeshInstance3D).queue_free()
		var made := AmbientDraw.make_instance(a.vehicle, c)
		made.visibility_range_end = VEHICLE_VISIBLE_M # far vehicles are not drawn at all
		_amb_layer.add_child(made)
		entry = {"mi": made, "key": key}
		_amb_cache[a] = entry
	_amb_seen[a] = true
	(entry["mi"] as MeshInstance3D).transform = AmbientDraw.transform_for(a.vehicle, a.position, a.yaw)
	var b := a.orientation()
	var box := AmbientDraw.local_box(a.vehicle)
	_proxy(a, a.position + b * box.get_center(), box.size.max(Vector3.ONE), b)
	var lift := Vector3.UP * 0.4
	var pts := a.path_points()
	for i in range(1, pts.size()):
		_line(lines, pts[i - 1] + lift, pts[i] + lift, c)
		_path_arrow(lines, pts[i - 1] + lift, pts[i] + lift, c)
	if a.motion_path_type == "LoopPath" and pts.size() > 2:
		_line(lines, pts[pts.size() - 1] + lift, pts[0] + lift, Color(c, 0.45)) # goes back to the start
	var cross := 2.0 if selected else 1.0
	for n in a.nodes:
		var q := n.position + Vector3.UP * 0.5
		_line(lines, q + Vector3(-cross, 0, 0), q + Vector3(cross, 0, 0), c)
		_line(lines, q + Vector3(0, 0, -cross), q + Vector3(0, 0, cross), c)
		_vline(lines, n.position, 5.0 if selected else 2.5, c)
		_proxy(a, n.position + Vector3.UP * 1.0, Vector3(3.0, 2.0, 3.0))
	if selected:
		var nose := a.position + Vector3.UP * (box.size.y + 0.3)
		var tip := nose + b * Vector3(0, 0, box.size.z * 0.5 + 3.0)
		_line(lines, nose, tip, c)
		_line(lines, tip, tip + b * Vector3(-0.8, 0, -1.6), c)
		_line(lines, tip, tip + b * Vector3(0.8, 0, -1.6), c)
		_label(a.position + Vector3(0, box.size.y + 3.0, 0), "%s  speed %.1f" % [a.vehicle, a.speed], c)

## Links from the triggers to the ambients (`Event 10 <index>`), trams (`Event 12 <index>`) and opponents (`Event 16 <index>`,
## probable nitro; only while selected, there are dozens) they start. A trigger line
## gets a line to each one, orange and faint, yellow when the trigger or the target is selected. Timed triggers have no
## place in the world, so what they start gets a label ("starts at Timer 2: 12") while either of them is selected.
## Editing them: View > Trigger Graph.
func _trigger_links(lines: ImmediateMesh, race: RaceData) -> void:
	var lift := Vector3.UP * 2.0
	for t in TriggerLinks.all_triggers(race):
		var from: Variant = SelectionUtil.position_of(t) # null for a timed trigger
		var seen: Array[Object] = []
		for e in t.events:
			var a := TriggerLinks.target_of(e, race) # a ControlledAmbient or a ControlledTrain
			if a == null or seen.has(a):
				continue
			seen.append(a)
			var apos: Vector3 = SelectionUtil.position_of(a)
			var hot := Editor.is_selected(t) or Editor.is_selected(a)
			if a is OpponentData and not hot:
				continue # a race has dozens of these (one line per racer): drawn only while the trigger or the opponent is selected
			if from != null:
				var c := COL_SEL if hot else Color(COL_TRIGGER, 0.45)
				_line(lines, (from as Vector3) + lift, apos + lift, c)
				_path_arrow(lines, (from as Vector3) + lift, apos + lift, c)
			elif hot:
				_label(apos + Vector3(0, 6.0, 0), "starts at %s: %s" % [TriggerLinks.label(t, race), str(snappedf(t.timer, 0.01))], TriggerGraphView.COL_TIMER)

## A controlled tram: a box on the ground facing the way it goes, with a label (selected: nose arrow and speed).
## Clicking it selects it.
func _train_gizmo(lines: ImmediateMesh, tr: ControlledTrain) -> void:
	var c := _col(tr, COL_TRAIN)
	var mi := TrainDraw.make_instance(c)
	mi.transform = TrainDraw.transform_for(tr.position, tr.yaw)
	add_child(mi)
	var b := tr.orientation()
	var box := TrainDraw.local_box()
	_proxy(tr, tr.position + b * box.get_center(), box.size, b)
	var tip_h := Vector3.UP * (box.size.y + 0.3)
	if Editor.is_selected(tr):
		var nose := tr.position + tip_h
		var tip := nose + b * Vector3(0, 0, box.size.z * 0.5 + 4.0)
		_line(lines, nose, tip, c)
		_line(lines, tip, tip + b * Vector3(-1.0, 0, -2.0), c)
		_line(lines, tip, tip + b * Vector3(1.0, 0, -2.0), c)
		_label(tr.position + Vector3(0, box.size.y + 3.0, 0), "Tram %d  speed %.1f" % [Editor.race.trains.find(tr), tr.speed], c)
	else:
		_label(tr.position + Vector3(0, box.size.y + 1.5, 0), "Tram", Color(c, 0.8))

## A small arrowhead in the middle of a path segment (segments shorter than 6 m get none).
func _path_arrow(m: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	var d := b - a
	d.y = 0.0
	if d.length() < 6.0:
		return
	d = d.normalized()
	var side := Vector3(-d.z, 0.0, d.x)
	var tip := (a + b) * 0.5 + d * 1.2
	_line(m, tip, tip - d * 2.4 + side * 1.1, c)
	_line(m, tip, tip - d * 2.4 - side * 1.1, c)

# ---------------------------------------------------------------- helpers

func _line(m: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	m.surface_set_color(c)
	m.surface_add_vertex(a)
	m.surface_set_color(c)
	m.surface_add_vertex(b)

func _vline(m: ImmediateMesh, base: Vector3, h: float, c: Color) -> void:
	_line(m, base, base + Vector3.UP * h, c)

func _ring(m: ImmediateMesh, center: Vector3, r: float, c: Color, seg: int = 32) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		_line(m, center + Vector3(cos(a0), 0.2, sin(a0)) * r, center + Vector3(cos(a1), 0.2, sin(a1)) * r, c)

func _arrow(m: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	var up := Vector3.UP * 1.0
	_line(m, a + up, b + up, c)
	var d := (b - a)
	if d.length() < 0.01:
		return
	d = d.normalized()
	var side := Vector3(-d.z, 0, d.x)
	var tip := b + up
	_line(m, tip, tip - d * 5.0 + side * 2.5, c)
	_line(m, tip, tip - d * 5.0 - side * 2.5, c)

func _ellipse(m: ImmediateMesh, e: IntersectionData, c: Color, seg: int = 24) -> void:
	# radius_a along `direction`, radius_b across (provisional).
	var fwd := Vector3(e.direction.x, 0, e.direction.z)
	fwd = fwd.normalized() if fwd.length() > 0.001 else Vector3.FORWARD
	var side := Vector3(-fwd.z, 0, fwd.x)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := e.position + fwd * cos(a0) * e.radius_a + side * sin(a0) * e.radius_b + Vector3.UP * 0.3
		var p1 := e.position + fwd * cos(a1) * e.radius_a + side * sin(a1) * e.radius_b + Vector3.UP * 0.3
		_line(m, p0, p1, c)

func _checkpoint_label(pos: Vector3, text: String, c: Color) -> void:
	var l := WorldLabel.new(text, pos, c, CP_LABEL_FONT_SIZE)
	l.edge_margin = CP_LABEL_EDGE_MARGIN
	l.fade_start = CP_LABEL_FADE_START
	l.fade_end = CP_LABEL_FADE_END
	l.fade_axes = Vector3(1, 0, 1) # horizontal distance only: raising the camera must not fade the label
	add_child(l)

## The model inside a checkpoint: sized by the ring radius, floating above the checkpoint's base.
## Its behaviour (point to next, random rotation, face the camera, ...) lives in the CheckpointMarker.
func _checkpoint_marker(marker: CheckpointMarker, cp: CheckpointData, r: float) -> void:
	_place_marker(marker, cp, cp.position + Vector3.UP * r * CP_MARKER_HEIGHT, r * CP_MARKER_SIZE)

## Puts `marker` (the model inside a checkpoint or a power-up) at `pos`, `size` world units long, reusing the one already in the
## scene for `item` when it is the same kind for the same model.
func _place_marker(marker: CheckpointMarker, item: Object, pos: Vector3, size: float) -> void:
	marker.size = size
	marker.position = pos
	# The style makes a fresh marker on every rebuild. Keep the one already in the scene when it is the same kind of marker for
	# the same model, so its spin / roll goes on (a drag redraws the view on every mouse move and would restart it each time).
	var key := "%s|%s" % [(marker.get_script() as Script).resource_path, marker.mesh_path]
	var entry: Dictionary = _marker_cache.get(item, {})
	_marker_seen[item] = true
	if not entry.is_empty() and entry["key"] == key:
		var old: CheckpointMarker = entry["node"]
		if old is PointToNextMarker and marker is PointToNextMarker:
			(old as PointToNextMarker).retarget(marker.position, (marker as PointToNextMarker).target)
		old.refresh(marker.position, marker.color, marker.size)
		marker.free() # never entered the tree
		return
	if not entry.is_empty():
		(entry["node"] as Node).queue_free()
	_marker_layer.add_child(marker)
	_marker_cache[item] = {"node": marker, "key": key}

func _label(pos: Vector3, text: String, c: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = not Settings.gizmo_depth_test
	l.fixed_size = true
	l.pixel_size = 0.0007
	l.font_size = 28
	l.modulate = c
	add_child(l)

## Click target = the whole cylinder (ring area and everything above it).
func _cylinder_proxy(cp: CheckpointData, r: float, h: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = r
	shape.height = h
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = cp.position + Vector3.UP * h * 0.5
	_new_body(cp, RaceViewport.LAYER_CHECKPOINTS).add_child(cs)

## Drag area of the Move gizmo: a flat disc covering the circle.
func _move_handle(cp: CheckpointData, r: float) -> void:
	var body := _new_body(cp, RaceViewport.LAYER_CHECKPOINTS)
	body.set_meta("handle", "move")
	var shape := CylinderShape3D.new()
	shape.radius = r
	shape.height = 3.0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = cp.position + Vector3.UP * 1.5
	body.add_child(cs)

func _new_body(item: Object, layer: int = RaceViewport.LAYER_ITEMS) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	b.set_meta("item", item)
	add_child(b)
	return b

func _proxy(item: Object, center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	var body := _new_body(item)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.transform = Transform3D(basis, center)
	body.add_child(cs)
