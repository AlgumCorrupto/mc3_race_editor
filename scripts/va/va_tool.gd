class_name VaTool
extends EditorTool
## PROVISIONAL (see docs/VA_PROVISIONAL.md; remove together with the rest of scripts/va/). Key 9.
##
## Spawns ambient vehicles ("VA", the `va_*` models of the city's `<city>_traffic.pck`) in the view so their
## models can be looked at, on the lanes of the traffic network (`<city>_city.aib`). It does not edit the race:
## the vehicles are a scratch layer (VaLayer) that is not saved, not exported and has no undo.
## Subtools:
##   Lane    click: put the chosen model on the lane nearest to the cursor (within 15 m), facing the lane's
##           direction; a translucent preview follows the cursor.
##   Free    click: put it on the ground; hold and drag to turn it (Shift: 15 degree steps).
##   Delete  click a spawned vehicle to remove it.
## The row below adds: model picker (Random = a different one each click), "Load .pck...", the mesh yaw and
## wheel placement (unverified guesses), "Scatter" (N vehicles on random lanes around the screen centre) and "Clear all".

const LANE := &"lane"
const FREE := &"free"
const DELETE := &"delete"
const SNAP_DISTANCE := 15.0 ## metres: how far from a lane a Lane click still counts
const PICK_PX := 24.0 ## Delete: how close (control pixels) the cursor must be to a vehicle
const AIM_DEADZONE := 4.0 ## pixels before a Free press counts as a drag
const MAX_SCATTER := 400
const PLACEHOLDER_NAME := "va_placeholder" ## spawned when no pack is loaded: a plain box on the lane

## "" = Random (a new pick for every spawn).
var model_name: String = ""
var scatter_count: int = 30
var scatter_radius: float = 250.0
var scatter_spacing: float = 14.0

var _rng := RandomNumberGenerator.new()
var _next_random := "" ## the random pick the preview shows, so the click spawns what was previewed
var _free_index := -1 ## Free: the vehicle being placed / turned, -1 = none
var _free_press := Vector2.ZERO
var _free_dragged := false
var _free_dir := Vector3.FORWARD ## heading the Free preview (and the next Free vehicle) starts with
var _consumed_press := false ## a left press was taken by this tool: its release is ours too
var _options: Options

func _init() -> void:
	id = &"va"
	display_name = "VA (temp)"
	hint = "Provisional: spawn ambient vehicles (va_*) to look at them. Not saved."
	shortcut_key = KEY_9
	pick_mask = RaceViewport.LAYER_ITEMS
	subtools = [
		{"id": LANE, "name": "Lane", "hint": "Click to put a vehicle on the nearest lane (within %d m), facing the lane's direction. Not saved." % int(SNAP_DISTANCE)},
		{"id": FREE, "name": "Free", "hint": "Click to put a vehicle on the ground; hold and drag to turn it (Shift: 15° steps). Not saved."},
		{"id": DELETE, "name": "Delete", "hint": "Click a spawned vehicle to remove it."},
	]
	subtool = LANE
	_rng.randomize()
	subtool_changed.connect(_on_subtool_changed)

func activate() -> void:
	Editor.notify(current_hint())

func deactivate() -> void:
	_cancel_free()
	_consumed_press = false
	if VaLayer.current != null:
		VaLayer.current.hide_preview()

func build_options(c: Control) -> void:
	_options = Options.new(self)
	c.add_child(_options)

func _on_subtool_changed() -> void:
	_cancel_free()
	if VaLayer.current != null:
		VaLayer.current.hide_preview()
	if Editor.current_tool == self:
		Editor.notify(current_hint())

# ------------------------------------------------------------------ spawning

## The vehicle the next click spawns (see `model_name`).
func next_name() -> String:
	if model_name != "":
		return model_name
	var layer := VaLayer.current
	var names := layer.vehicle_names() if layer != null else PackedStringArray()
	if names.is_empty():
		return PLACEHOLDER_NAME
	if _next_random == "" or not names.has(_next_random):
		_next_random = names[_rng.randi() % names.size()]
	return _next_random

func _spawned() -> void:
	_next_random = ""
	if _options != null and is_instance_valid(_options):
		_options.refresh_status()

## Puts `scatter_count` vehicles on random lanes within `scatter_radius` of the screen centre.
func scatter() -> void:
	var layer := VaLayer.current
	if layer == null:
		return
	var lanes := layer.lanes()
	if lanes == null or lanes.is_empty():
		Editor.notify("No lanes: the city's _city.aib is not loaded (set the game path in Options > Settings).")
		return
	var rv := layer.race_viewport()
	var center := Vector3.ZERO
	if rv != null:
		var g := rv.pick_ground(rv.size * 0.5, _reference_y())
		center = g["position"] if not g.is_empty() else rv.camera.global_position
	var pts := lanes.scatter(center, scatter_radius, mini(scatter_count, MAX_SCATTER), scatter_spacing, _rng)
	for pt in pts:
		_next_random = ""
		layer.spawn(next_name(), pt["position"], pt["dir"])
	_spawned()
	Editor.notify("Scattered %d of %d requested vehicles (lanes within %d m of the screen centre)." % [pts.size(), scatter_count, int(scatter_radius)])

func clear_all() -> void:
	if VaLayer.current != null:
		VaLayer.current.clear()
	_cancel_free()
	_spawned()

# --------------------------------------------------------------------- input

func viewport_input(vp: RaceViewport, event: InputEvent) -> bool:
	var layer := VaLayer.current
	if layer == null:
		return false
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _free_index >= 0:
			_drag_free(vp, layer, mm)
			return true
		if mm.button_mask == 0:
			_update_preview(vp, layer, mm.position)
		return false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_consumed_press = _press(vp, layer, mb)
			return _consumed_press
		var mine := _consumed_press
		_consumed_press = false
		if _free_index >= 0:
			_finish_free()
		return mine
	return false

func key_input(_vp: RaceViewport, ev: InputEventKey) -> bool:
	if ev.keycode == KEY_ESCAPE and _free_index >= 0:
		_cancel_free()
		return true
	return false

func _press(vp: RaceViewport, layer: VaLayer, mb: InputEventMouseButton) -> bool:
	match subtool:
		DELETE:
			var i := layer.nearest_on_screen(vp, mb.position, PICK_PX)
			if i >= 0:
				layer.remove(i)
				_spawned()
			return true
		LANE:
			var hit := _lane_at(vp, layer, mb.position)
			if hit.is_empty():
				Editor.notify("No lane within %d m of the click. Use the Free subtool to put one anywhere." % int(SNAP_DISTANCE))
				return true
			layer.spawn(next_name(), hit["position"], hit["dir"])
			layer.hide_preview()
			_spawned()
			return true
		FREE:
			var g := vp.pick_placement(mb.position, _reference_y())
			if g.is_empty():
				return true
			layer.hide_preview()
			_free_index = layer.spawn(next_name(), g["position"], _free_dir)
			_free_press = mb.position
			_free_dragged = false
			return true
	return false

func _drag_free(vp: RaceViewport, layer: VaLayer, mm: InputEventMouseMotion) -> void:
	if not _free_dragged and mm.position.distance_to(_free_press) < AIM_DEADZONE:
		return
	_free_dragged = true
	if _free_index >= layer.items.size():
		_free_index = -1
		return
	var pos: Vector3 = layer.items[_free_index]["position"]
	var p: Variant = vp.ray_on_plane(mm.position, pos.y)
	if p == null:
		return
	var d := Vector3(p.x - pos.x, 0.0, p.z - pos.z)
	if d.length() < 0.5:
		return
	d = d.normalized()
	if mm.shift_pressed:
		var a := snappedf(atan2(d.z, d.x), deg_to_rad(15.0))
		d = Vector3(cos(a), 0.0, sin(a))
	layer.set_heading(_free_index, d)
	_free_dir = d

func _finish_free() -> void:
	_free_index = -1
	_spawned()

## Esc: the vehicle that is being placed goes away again.
func _cancel_free() -> void:
	if _free_index >= 0 and VaLayer.current != null:
		VaLayer.current.remove(_free_index)
		_spawned()
	_free_index = -1

func _update_preview(vp: RaceViewport, layer: VaLayer, local_pos: Vector2) -> void:
	match subtool:
		LANE:
			var hit := _lane_at(vp, layer, local_pos)
			if hit.is_empty():
				layer.hide_preview()
			else:
				layer.show_preview(next_name(), hit["position"], hit["dir"])
		FREE:
			var g := vp.pick_placement(local_pos, _reference_y())
			if g.is_empty():
				layer.hide_preview()
			else:
				layer.show_preview(next_name(), g["position"], _free_dir)
		_:
			layer.hide_preview()

## The lane nearest to the cursor (VaLanes.nearest() Dictionary) or {}.
func _lane_at(vp: RaceViewport, layer: VaLayer, local_pos: Vector2) -> Dictionary:
	var lanes := layer.lanes()
	if lanes == null:
		return {}
	var g := vp.pick_placement(local_pos, _reference_y())
	if g.is_empty():
		return {}
	return lanes.nearest(g["position"], SNAP_DISTANCE)

## Height used when the cursor is not over the bound mesh (the traffic network's own base height).
func _reference_y() -> float:
	if Editor.aib != null:
		return Editor.aib.extents.position.y
	return 0.0

# --------------------------------------------------------------- options row

class Options:
	extends HBoxContainer
	## Row 3 of the VA tool.

	var _tool: VaTool
	var _model: OptionButton
	var _status: Label
	var _dialog: FileDialog

	func _init(tool: VaTool) -> void:
		_tool = tool

	func _ready() -> void:
		add_theme_constant_override("separation", 8)
		add_child(_label("Model"))
		_model = OptionButton.new()
		_model.custom_minimum_size.x = 200
		_model.tooltip_text = "Vehicle the next click spawns. Random: a different one every time."
		_model.item_selected.connect(_on_model)
		add_child(_model)
		var load_btn := Button.new()
		load_btn.text = "Load .pck..."
		load_btn.tooltip_text = "Pick a <city>_traffic.pck by hand (when it is not found under the game path)."
		load_btn.pressed.connect(_on_load_pressed)
		add_child(load_btn)

		var yaw := _spin("Yaw", "Degrees the vehicle mesh is turned so its front faces the heading. 90 matches the prop packs; the vehicles' own front is unverified: change it if they drive sideways or backwards.", -360.0, 360.0, 15.0)
		yaw.value = VaLibrary.yaw_deg
		yaw.suffix = "°"
		yaw.value_changed.connect(func(v: float) -> void:
			VaLibrary.yaw_deg = v
			_refresh_layer())
		add_child(_label("Wheels"))
		var wheels := OptionButton.new()
		wheels.add_item("None", VaPack.Wheels.NONE)
		wheels.add_item("At anchor", VaPack.Wheels.ANCHOR)
		wheels.add_item("Anchor + parents", VaPack.Wheels.ANCHOR_SUM)
		wheels.tooltip_text = "Where the wheel pieces go. The skeleton layout is unverified: if the wheels float or pile up, try the other mode."
		wheels.select(wheels.get_item_index(VaLibrary.wheel_mode))
		wheels.item_selected.connect(func(i: int) -> void:
			VaLibrary.wheel_mode = wheels.get_item_id(i)
			_refresh_layer())
		add_child(wheels)

		add_child(VSeparator.new())
		var count := _spin("Scatter", "How many vehicles Scatter puts on random lanes.", 1.0, float(VaTool.MAX_SCATTER), 1.0)
		count.value = _tool.scatter_count
		count.value_changed.connect(func(v: float) -> void: _tool.scatter_count = int(v))
		var radius := _spin("within", "Radius (metres) around the centre of the view.", 20.0, 3000.0, 10.0)
		radius.value = _tool.scatter_radius
		radius.suffix = " m"
		radius.value_changed.connect(func(v: float) -> void: _tool.scatter_radius = v)
		var go := Button.new()
		go.text = "Scatter"
		go.tooltip_text = "Put that many vehicles on random open lanes around the centre of the view."
		go.pressed.connect(_tool.scatter)
		add_child(go)
		var clear := Button.new()
		clear.text = "Clear all"
		clear.tooltip_text = "Remove every spawned vehicle."
		clear.pressed.connect(_tool.clear_all)
		add_child(clear)

		_status = Label.new()
		_status.modulate = Color(1, 1, 1, 0.65)
		add_child(_status)

		_dialog = FileDialog.new()
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.filters = PackedStringArray(["*.pck ; Pack files"])
		_dialog.file_selected.connect(_on_file)
		add_child(_dialog)

		_reload_models()
		refresh_status()

	func _label(text: String) -> Label:
		var l := Label.new()
		l.text = text
		return l

	func _spin(label: String, tip: String, lo: float, hi: float, step: float) -> SpinBox:
		add_child(_label(label))
		var sb := SpinBox.new()
		sb.min_value = lo
		sb.max_value = hi
		sb.step = step
		sb.tooltip_text = tip
		sb.custom_minimum_size.x = 90
		add_child(sb)
		return sb

	func _reload_models() -> void:
		_model.clear()
		_model.add_item("Random")
		var layer := VaLayer.current
		var names := layer.vehicle_names() if layer != null else PackedStringArray()
		for n in names:
			_model.add_item(n)
		var at := names.find(_tool.model_name)
		if _tool.model_name != "" and at < 0:
			_tool.model_name = ""
		_model.select(0 if at < 0 else at + 1)

	func _on_model(i: int) -> void:
		_tool.model_name = "" if i <= 0 else _model.get_item_text(i)
		_tool._next_random = ""

	func _on_load_pressed() -> void:
		_dialog.popup_centered_ratio(0.6)

	func _on_file(path: String) -> void:
		VaLibrary.load_manual(path)
		_refresh_layer()
		_reload_models()
		refresh_status()

	func _refresh_layer() -> void:
		if VaLayer.current != null:
			VaLayer.current.refresh()

	func refresh_status() -> void:
		var layer := VaLayer.current
		if layer == null:
			_status.text = "VA layer not ready"
			return
		layer.pack() # makes VaLibrary.status current
		_status.text = "%s | %d spawned" % [VaLibrary.status, layer.items.size()]
