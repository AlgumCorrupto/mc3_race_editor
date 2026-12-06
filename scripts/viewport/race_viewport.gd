class_name RaceViewport
extends Control
## The main 3D viewport. Owns the world (camera, light, grid, RaceRenderer),
## handles camera input, picks items under the mouse and forwards events to the
## active tool.

const GRID_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float cell = 50.0;          // minor grid spacing (world units)
uniform float major_every = 10.0;   // every Nth line is a major line
uniform float fade_distance = 3000.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Anti-aliased line coverage, fading out when lines get denser than ~2px.
float grid_line(vec2 p, float size) {
	vec2 c = p / size;
	vec2 w = max(fwidth(c), vec2(0.00001));
	vec2 g = abs(fract(c - 0.5) - 0.5) / w;
	float line = 1.0 - min(min(g.x, g.y), 1.0);
	float density = max(w.x, w.y);
	return line * (1.0 - smoothstep(0.15, 0.5, density));
}

void fragment() {
	vec2 p = wpos.xz;
	float minor = grid_line(p, cell);
	float major = grid_line(p, cell * major_every);

	// World axes: X axis (z = 0) red, Z axis (x = 0) blue, 1px wide.
	vec2 w = max(fwidth(p), vec2(0.00001));
	float ax_x = 1.0 - min(abs(p.y) / w.y, 1.0);
	float ax_z = 1.0 - min(abs(p.x) / w.x, 1.0);

	float dist = length(p - CAMERA_POSITION_WORLD.xz);
	float fade = 1.0 - smoothstep(fade_distance * 0.4, fade_distance, dist);

	vec3 col = vec3(0.533); // Monokai subtext (#c1c0c0), linear
	float a = max(minor * 0.22, major * 0.45);
	col = mix(col, vec3(1.0, 0.12, 0.246), ax_x);
	a = max(a, ax_x * 0.8);
	col = mix(col, vec3(0.188, 0.716, 0.807), ax_z);
	a = max(a, ax_z * 0.8);

	ALBEDO = col;
	ALPHA = a * fade;
}
"""

var viewport: SubViewport
var camera: EditorCamera
var renderer: RaceRenderer
var _grid: MeshInstance3D
var _tex: TextureRect
var _preview: MeshInstance3D
var _preview_mat: StandardMaterial3D
var _hovered := false
var _press_pos := Vector2.ZERO
var _pressed_left := false
var _elevating := false ## top-down: middle mouse held, dragging raises / lowers the camera

func _ready() -> void:
	focus_mode = Control.FOCUS_CLICK
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func() -> void: _hovered = true)
	mouse_exited.connect(func() -> void:
		_hovered = false
		clear_preview())

	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	# Show the SubViewport through a TextureRect. The SubViewport is sized in
	# PHYSICAL pixels (container size x UI/stretch scale), so the 3D view is never
	# upscaled and stays sharp at any UI scale.
	_tex = TextureRect.new()
	_tex.texture = viewport.get_texture()
	_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex.stretch_mode = TextureRect.STRETCH_SCALE
	_tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_tex)
	set_notify_transform(true)
	resized.connect(_update_viewport_size)
	get_window().size_changed.connect(_update_viewport_size)
	_update_viewport_size()

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = MonokaiTheme.MANTLE
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.75)
	var we := WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	viewport.add_child(sun)

	camera = EditorCamera.new()
	viewport.add_child(camera)
	camera.current = true

	viewport.add_child(MapRenderer.new())
	viewport.add_child(BoundRenderer.new())
	viewport.add_child(AibRenderer.new())

	_preview_mat = StandardMaterial3D.new()
	_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_preview_mat.vertex_color_use_as_albedo = true
	_preview_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_preview_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_mat.no_depth_test = not Settings.gizmo_depth_test
	_preview = MeshInstance3D.new()
	_preview.visible = false
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport.add_child(_preview)

	renderer = RaceRenderer.new()
	viewport.add_child(renderer)

	var plane := PlaneMesh.new()
	plane.size = Vector2(20000, 20000)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = GRID_SHADER
	_grid = MeshInstance3D.new()
	_grid.mesh = plane
	_grid.material_override = mat
	_grid.visible = Settings.grid_visible
	viewport.add_child(_grid)
	Settings.changed.connect(func() -> void: _grid.visible = Settings.grid_visible)
	Settings.changed.connect(_apply_camera_mode)
	_apply_camera_mode()

	Editor.race_replaced.connect(frame_all)
	Editor.city_changed.connect(func() -> void: frame_all.call_deferred())
	frame_all.call_deferred()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED or what == NOTIFICATION_RESIZED:
		_update_viewport_size()

func _update_viewport_size() -> void:
	if viewport == null or size.x < 2.0 or size.y < 2.0:
		return
	var sc := get_global_transform_with_canvas().get_scale()
	var px := Vector2i((size * sc).round()).max(Vector2i(2, 2))
	if viewport.size != px:
		viewport.size = px

## Control-local mouse position -> SubViewport pixel position.
func _to_vp(pos: Vector2) -> Vector2:
	return pos * Vector2(viewport.size) / size

## Same as _to_vp, for tools: the mouse in the pixels `camera.unproject_position()` returns, so
## a world point can be compared with the cursor on screen. `pixel_scale()` converts a size in
## control pixels (what you would hard-code) into those pixels.
func viewport_pos(local_pos: Vector2) -> Vector2:
	return _to_vp(local_pos)

func pixel_scale() -> float:
	return float(viewport.size.x) / maxf(size.x, 1.0)

func frame_all() -> void:
	var mode := Editor.race.mode()
	var pts: Array[Vector3] = []
	if mode.has_checkpoints:
		for cp in Editor.race.checkpoints:
			pts.append(cp.position)
	if mode.has_player_start: # a follow race has none (its PlayerPosDir is a placeholder at 0,0,0)
		pts.append(Editor.race.player_position)
	else:
		for o in Editor.race.opponents:
			pts.append(o.position)
	if pts.is_empty():
		pts.append(Vector3.ZERO)
	# Nothing to frame but a start (no checkpoints, or a mode without any): show the whole city instead.
	var no_course := Editor.race.checkpoints.is_empty() or not mode.has_checkpoints
	if no_course and Editor.city_map != null:
		pts = [Editor.city_map.aabb.position, Editor.city_map.aabb.end]
	elif no_course and Editor.bounds.has(BoundMesh.KIND_COLLISION):
		var bb: AABB = (Editor.bounds[BoundMesh.KIND_COLLISION] as BoundMesh).aabb
		pts = [bb.position, bb.end]
	camera.frame(pts)

## Teleport the camera to an item (e.g. double-clicked in the outliner).
func focus_item(item: Object) -> void:
	var p: Variant = SelectionUtil.position_of(item)
	if p != null:
		camera.teleport_to(p)

func frame_selection() -> void:
	var pts: Array[Vector3] = []
	for it in Editor.selection:
		var p: Variant = SelectionUtil.position_of(it)
		if p != null:
			pts.append(p)
	if pts.is_empty():
		frame_all()
	else:
		camera.frame(pts)

func _process(delta: float) -> void:
	# 5cm above y=0 so it does not z-fight with ground meshes sitting at y=0.
	_grid.global_position = Vector3(camera.global_position.x, 0.05, camera.global_position.z)
	var focus := get_viewport().gui_get_focus_owner()
	var typing := focus is LineEdit or focus is TextEdit or focus is SpinBox
	# Ctrl/Meta (and a lone Alt) mean a shortcut, not flying. But Alt is part of the pan/orbit
	# gestures (Alt + RMB), and WASD must keep working while those are held.
	var mods := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META) \
		or (Input.is_key_pressed(KEY_ALT) and not camera.dragging())
	camera.fly(delta, (_hovered or camera.dragging()) and not typing and not mods)

# ------------------------------------------------------------------- input

func _apply_camera_mode() -> void:
	if camera.top_down != Settings.top_down_camera:
		camera.set_top_down(Settings.top_down_camera)

func _gui_input(event: InputEvent) -> void:
	if _elevating and event is InputEventMouseMotion:
		camera.elevate(-(event as InputEventMouseMotion).relative.y) # drag up = raise
		accept_event()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed and camera.top_down:
				grab_focus()
				_elevating = true
				accept_event()
				return
			if not mb.pressed and _elevating:
				_elevating = false
				accept_event()
				return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				grab_focus()
				camera.begin_drag(mb.alt_pressed, mb.shift_pressed)
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else:
				_end_look()
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera.dolly(1.5); accept_event(); return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera.dolly(-1.5); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_LEFT and not camera.dragging():
			# Tools get the first chance (placing / dragging things); if they decline,
			# fall back to click-to-select below.
			if Editor.current_tool != null and Editor.current_tool.viewport_input(self, event):
				accept_event()
				return
			if mb.pressed:
				grab_focus()
				_press_pos = mb.position
				_pressed_left = true
			elif _pressed_left:
				_pressed_left = false
				# Treat as a click only if the mouse barely moved (not a drag).
				if mb.position.distance_to(_press_pos) < 5.0:
					_click(mb)
			accept_event()
			return
	if Editor.current_tool != null and Editor.current_tool.viewport_input(self, event):
		accept_event()

func _input(event: InputEvent) -> void:
	# Mouse motion while captured is delivered globally, not via _gui_input.
	if camera.dragging() and event is InputEventMouseMotion:
		camera.drag_delta((event as InputEventMouseMotion).relative)
		get_viewport().set_input_as_handled()
	elif camera.dragging() and event is InputEventMouseButton \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT \
			and not (event as InputEventMouseButton).pressed:
		_end_look()
	elif event is InputEventKey and event.pressed and not event.echo and _hovered:
		_handle_key(event as InputEventKey)

func _end_look() -> void:
	camera.end_drag()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _handle_key(ev: InputEventKey) -> void:
	if ev.ctrl_pressed or ev.meta_pressed or ev.alt_pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or focus is SpinBox:
		return
	if ev.keycode == KEY_APOSTROPHE or ev.unicode == 39:
		SelectNeighbour.step(camera.global_position, ev.shift_pressed)
		return
	if Editor.current_tool != null and Editor.current_tool.key_input(self, ev):
		return
	if ev.keycode == KEY_T:
		Settings.top_down_camera = not Settings.top_down_camera
		Settings.save_settings()
	elif ev.keycode == KEY_F:
		frame_selection()
	elif ev.keycode == KEY_ESCAPE:
		Editor.clear_selection()
	else:
		for t in Editor.tools:
			if t.shortcut_key != KEY_NONE and t.shortcut_key == ev.keycode:
				Editor.set_tool(t.id)
				break

# ----------------------------------------------------------------- picking

## Physics layers (values are bit masks): 1 = selectable proxies (items, handles), 2 = bound meshes
## (snap targets), 4 = checkpoint cylinders and their move handle. Checkpoints have their own layer so
## a tool can opt out of picking them (EditorTool.pick_mask).
const LAYER_ITEMS := 1
const LAYER_SNAP := 2
const LAYER_CHECKPOINTS := 4
const PICK_ALL := LAYER_ITEMS | LAYER_CHECKPOINTS

## Mask for item picking: the active tool's pick_mask (PICK_ALL when there is none).
func _pick_mask() -> int:
	return Editor.current_tool.pick_mask if Editor.current_tool != null else PICK_ALL

func pick(local_pos: Vector2) -> Object:
	# Look through everything under the cursor; race objects win over the
	# reference overlays (roads, override ellipses) that happen to be in front.
	var mouse_pos := _to_vp(local_pos)
	var from := camera.project_ray_origin(mouse_pos)
	var to := from + camera.project_ray_normal(mouse_pos) * 20000.0
	var space := camera.get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	var overlay: Object = null
	var mask := _pick_mask()
	for i in 16:
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.collision_mask = mask
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var col: Object = hit["collider"]
		exclude.append(hit["rid"])
		if not col.has_meta("item"):
			continue
		var item: Object = col.get_meta("item")
		if item is AibRoad or item is IntersectionData:
			if overlay == null:
				overlay = item
			continue
		return item
	return overlay

## Best proxy under the mouse that `want_item(item, handle) -> bool` accepts,
## looking through unwanted ones. A handle beats an item. Returns
## { "item": Object, "handle": String } or {}.
func pick_hit(local_pos: Vector2, want_item: Callable = Callable()) -> Dictionary:
	var mouse_pos := _to_vp(local_pos)
	var from := camera.project_ray_origin(mouse_pos)
	var to := from + camera.project_ray_normal(mouse_pos) * 20000.0
	var space := camera.get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	var best := {}
	var mask := _pick_mask()
	for i in 16:
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.collision_mask = mask
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var col: Object = hit["collider"]
		exclude.append(hit["rid"])
		if not col.has_meta("item"):
			continue
		var item: Object = col.get_meta("item")
		var handle: String = col.get_meta("handle", "")
		if want_item.is_valid() and not want_item.call(item, handle):
			continue
		if handle != "":
			return {"item": item, "handle": handle}
		if best.is_empty():
			best = {"item": item, "handle": ""}
	return best

## Point on the bound mesh under the mouse (collision / road meshes, even when
## hidden). Falls back to the horizontal plane y = fallback_y when no mesh is hit
## or none is loaded. Returns { position, normal, snapped } or {} (ray misses the plane).
func pick_ground(local_pos: Vector2, fallback_y: float = 0.0) -> Dictionary:
	var mouse_pos := _to_vp(local_pos)
	var from := camera.project_ray_origin(mouse_pos)
	var dir := camera.project_ray_normal(mouse_pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 20000.0)
	q.collision_mask = LAYER_SNAP
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		return {"position": hit["position"], "normal": hit["normal"], "snapped": true}
	var p: Variant = Plane(Vector3.UP, fallback_y).intersects_ray(from, dir)
	if p == null:
		return {}
	return {"position": p, "normal": Vector3.UP, "snapped": false}

## Where a tool should put something under the mouse: on the bound surface when
## Settings.snap_to_bound is on, else on the horizontal plane at fallback_y.
## Returns { position, normal, snapped } or {}.
func pick_placement(local_pos: Vector2, fallback_y: float = 0.0) -> Dictionary:
	if Settings.snap_to_bound:
		return pick_ground(local_pos, fallback_y)
	var p: Variant = ray_on_plane(local_pos, fallback_y)
	return {} if p == null else {"position": p, "normal": Vector3.UP, "snapped": false}

## Height of the bound surface at (x, z): the first hit searching down from
## y_hint + up_margin. null if there is none (outside the mesh).
func surface_height_at(x: float, z: float, y_hint: float, up_margin: float = 25.0) -> Variant:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, y_hint + up_margin, z), Vector3(x, y_hint - 600.0, z))
	q.collision_mask = LAYER_SNAP
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"].y if not hit.is_empty() else null

## Point under the mouse on the horizontal plane at height y (null if parallel/behind).
func ray_on_plane(local_pos: Vector2, y: float) -> Variant:
	var mouse_pos := _to_vp(local_pos)
	return Plane(Vector3.UP, y).intersects_ray(camera.project_ray_origin(mouse_pos), camera.project_ray_normal(mouse_pos))

## World point under the mouse on the y=0 plane.
func ground_point(local_pos: Vector2) -> Variant:
	return ray_on_plane(local_pos, 0.0)

# ---------------------------------------------------------- tool preview

## A transient translucent cylinder (e.g. where a checkpoint would be placed).
func show_preview(center: Vector3, radius: float, c: Color = Color(1, 1, 1, 0.3), height: float = -1.0) -> void:
	_preview_mat.no_depth_test = not Settings.gizmo_depth_test
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	GizmoDraw.cylinder_faces(pos, col, center, radius, height if height > 0.0 else CheckpointData.height(), c)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_COLOR] = col
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_preview.mesh = mesh
	_preview.material_override = _preview_mat
	_preview.visible = true

func clear_preview() -> void:
	if _preview != null:
		_preview.visible = false

func _click(mb: InputEventMouseButton) -> void:
	if Editor.current_tool != null and Editor.current_tool.viewport_input(self, mb):
		return
	var item := pick(mb.position)
	var additive := mb.shift_pressed
	var toggle := mb.ctrl_pressed or mb.meta_pressed
	if item == null:
		if not additive and not toggle:
			Editor.clear_selection()
		return
	Editor.select([item], additive, toggle)
