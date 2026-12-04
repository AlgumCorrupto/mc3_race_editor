class_name EditorCamera
extends Camera3D
## Editor camera: WASD + Q/E move, RMB drag rotates (free look), Alt+RMB drag pans,
## Alt+Shift+RMB drag orbits around the selection / focus point, wheel dolly.
## Top-down mode (`top_down`, Settings.top_down_camera): still a perspective camera but looking
## straight down with a fixed orientation (map -Z is screen up). W/A/S/D move over the map,
## Q/E and a middle-mouse drag lower/raise the camera, the wheel zooms; rotating/orbiting is off.
##
## Damping: all input moves a GOAL (`goal_position`, `yaw`, `pitch`); every frame the real
## transform eases towards it (Settings.camera_move_damping / camera_rotate_damping, a rate in
## 1/s; 0 = no smoothing). So `yaw` / `pitch` are the goal angles, `position` is the real one.

var yaw: float = 0.0 ## goal
var pitch: float = -0.5 ## goal
var goal_position := Vector3.ZERO
var panning := false
var rotating := false ## rotate in place (free look)
var orbiting := false
var pivot := Vector3.ZERO
var orbit_distance: float = 30.0
var top_down := false
var _cur_yaw: float = 0.0 ## the angles actually shown (they ease towards yaw / pitch)
var _cur_pitch: float = -0.5
var _saved_yaw: float = 0.0
var _saved_pitch: float = -0.5

func _ready() -> void:
	far = 20000.0
	near = 0.1
	position = Vector3(0, 120, 200)
	goal_position = position
	_cur_yaw = yaw
	_cur_pitch = pitch
	_apply_rotation()

func _apply_rotation() -> void:
	rotation = Vector3(_cur_pitch, _cur_yaw, 0)

## Orientation the camera is heading for (movement is relative to this, not to the lagging view).
func _goal_basis() -> Basis:
	return Basis.from_euler(Vector3(pitch, yaw, 0))

## Ease the real transform towards the goal. Called every frame.
func _process(delta: float) -> void:
	var tm := _blend(Settings.camera_move_damping, delta)
	var tr := _blend(Settings.camera_rotate_damping, delta)
	_cur_yaw = lerpf(_cur_yaw, yaw, tr)
	_cur_pitch = lerpf(_cur_pitch, pitch, tr)
	_apply_rotation()
	if orbiting:
		# Follow the eased angles so the pivot stays where it is while the view swings round it.
		position = pivot + Basis.from_euler(Vector3(_cur_pitch, _cur_yaw, 0)).z * orbit_distance
	else:
		position = position.lerp(goal_position, tm)

## Fraction of the remaining distance to cover this frame (frame-rate independent).
static func _blend(rate: float, delta: float) -> float:
	return 1.0 if rate <= 0.0 else 1.0 - exp(-rate * delta)

## Switch between the free camera and the top-down camera. The camera keeps looking at the
## same spot of the map (the ground, y = 0, is assumed when leaving top-down).
func set_top_down(on: bool) -> void:
	if on == top_down:
		return
	var turns := floorf(yaw / TAU) * TAU # keep the turn from spinning several times round
	yaw -= turns
	_cur_yaw -= turns
	if on:
		_saved_yaw = yaw
		_saved_pitch = pitch
		var fwd := -_goal_basis().z
		var height := maxf(absf(goal_position.y), 20.0)
		if fwd.y < -0.05: # looking at the ground: hover above that spot
			var ground := goal_position + fwd * (goal_position.y / -fwd.y)
			goal_position = Vector3(ground.x, height, ground.z)
		else:
			goal_position.y = height
		top_down = true
		yaw = 0.0
		pitch = -PI * 0.5
	else:
		top_down = false
		yaw = _saved_yaw
		pitch = _saved_pitch
		if pitch < -0.05: # step back so the spot below stays in view
			var back := Vector3(-sin(yaw), 0, -cos(yaw)) # horizontal forward of the restored view
			goal_position -= back * (maxf(goal_position.y, 1.0) / tan(-pitch))

## Start a right-mouse drag. Plain = rotate, Alt = pan, Alt+Shift = orbit.
## Top-down: always a pan (rotating / orbiting is disabled).
func begin_drag(alt: bool, shift: bool) -> void:
	if top_down:
		panning = true
		rotating = false
		orbiting = false
		return
	panning = alt and not shift
	rotating = not alt
	orbiting = alt and shift
	if orbiting:
		pivot = _focus_point()
		orbit_distance = maxf(1.0, (pivot - goal_position).length())

func end_drag() -> void:
	panning = false
	rotating = false
	orbiting = false

func dragging() -> bool:
	return panning or rotating or orbiting

func _focus_point() -> Vector3:
	var pts: Array[Vector3] = []
	for it in Editor.selection:
		var p: Variant = SelectionUtil.position_of(it)
		if p != null:
			pts.append(p)
	if pts.is_empty():
		return goal_position - _goal_basis().z * 40.0
	var c := Vector3.ZERO
	for p in pts: c += p
	return c / pts.size()

## Mouse motion while a drag is active.
func drag_delta(rel: Vector2) -> void:
	if panning:
		_pan(rel)
	else:
		_rotate(rel)

func _pan(rel: Vector2) -> void:
	# Translate in the camera's own plane; the world follows the mouse.
	var k := 0.0015 * maxf(absf(goal_position.y), 20.0)
	if Input.is_key_pressed(KEY_SHIFT):
		k *= Settings.camera_fast_multiplier
	var b := _goal_basis()
	goal_position += (-b.x * rel.x + b.y * rel.y) * k

## Lower (negative) / raise (positive) the camera; used by the middle-mouse drag in top-down mode.
func elevate(amount: float) -> void:
	var k := 0.0025 * maxf(absf(goal_position.y), 20.0)
	if Input.is_key_pressed(KEY_SHIFT):
		k *= Settings.camera_fast_multiplier
	goal_position.y = maxf(1.0, goal_position.y + amount * k)

func _rotate(rel: Vector2) -> void:
	if top_down:
		return
	var s := Settings.mouse_sensitivity * 0.01
	yaw -= rel.x * s
	pitch -= rel.y * s * (-1.0 if Settings.invert_y else 1.0)
	pitch = clampf(pitch, -1.55, 1.55)
	if orbiting:
		goal_position = pivot + _goal_basis().z * orbit_distance

func dolly(amount: float) -> void:
	goal_position -= _goal_basis().z * amount * maxf(2.0, _height_scale())
	if top_down:
		goal_position.y = maxf(1.0, goal_position.y)

func _height_scale() -> float:
	return clampf(absf(goal_position.y) * 0.1, 1.0, 100.0)

## Jump (no easing) to look at `target`, keeping the current orientation. In top-down mode the
## camera keeps its height and hovers above the point; otherwise it sits `distance` away.
func teleport_to(target: Vector3, distance: float = 30.0) -> void:
	end_drag()
	if top_down:
		goal_position = Vector3(target.x, maxf(goal_position.y, 20.0), target.z)
	else:
		goal_position = target + _goal_basis().z * distance
	position = goal_position
	_cur_yaw = yaw
	_cur_pitch = pitch
	_apply_rotation()
	pivot = target

func frame(points: Array[Vector3]) -> void:
	if points.is_empty():
		return
	var lo := points[0]
	var hi := points[0]
	for p in points:
		lo = lo.min(p)
		hi = hi.max(p)
	var center := (lo + hi) * 0.5
	var radius := maxf(10.0, (hi - lo).length() * 0.5)
	goal_position = center + _goal_basis().z * radius * 1.8
	pivot = center

func fly(delta: float, allow_keys: bool) -> void:
	if not allow_keys:
		return
	var dir := Vector3.ZERO
	var b := _goal_basis()
	if top_down:
		b = Basis.IDENTITY # move over the map: W = -Z (screen up), D = +X (screen right)
	if Input.is_action_pressed("camera_forward"): dir -= b.z
	if Input.is_action_pressed("camera_back"): dir += b.z
	if Input.is_action_pressed("camera_left"): dir -= b.x
	if Input.is_action_pressed("camera_right"): dir += b.x
	if Input.is_action_pressed("camera_up"): dir += Vector3.UP
	if Input.is_action_pressed("camera_down"): dir += Vector3.DOWN
	if dir == Vector3.ZERO:
		return
	var speed := Settings.camera_speed * _height_scale()
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= Settings.camera_fast_multiplier
	goal_position += dir.normalized() * speed * delta
	if top_down:
		goal_position.y = maxf(1.0, goal_position.y)
