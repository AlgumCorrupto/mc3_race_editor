class_name AmbientEditOptions
extends HBoxContainer
## Row 3 of the Edit tool while a controlled ambient is selected: model, speed, heading and motion path type. Values are
## written with SetPropertyCommand, so they are undoable (scrubbing a spin box merges into one step). The speed can also
## be dragged with the Speed subtool. There is no "needs trigger" setting: the file gets that flag from the trigger links.

var _label: Label
var _model: OptionButton
var _speed: SpinBox
var _heading: SpinBox
var _type: OptionButton
var _info: Label
var _names: PackedStringArray = PackedStringArray()
var _note: Label
var _building := false

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_label = Label.new()
	add_child(_label)
	add_child(_title("Model"))
	_model = OptionButton.new()
	_model.custom_minimum_size.x = 200
	_model.tooltip_text = "The ambient vehicle (va_*)."
	_model.item_selected.connect(_on_model)
	add_child(_model)
	var pck := VehiclePckButton.new()
	pck.loaded.connect(_reload_models)
	add_child(pck)
	_note = Label.new()
	_note.modulate = Color(MonokaiTheme.YELLOW, 0.9)
	_note.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_note)
	_speed = _spin("Speed", "Path speed: the speed value of the vehicle's Properties line.", 0.0, 200.0, 0.5, _on_speed)
	_heading = _spin("Heading", "Direction the vehicle faces at the start, in degrees.", -180.0, 180.0, 1.0, _on_heading)
	_heading.suffix = "°"
	add_child(_title("Path"))
	_type = OptionButton.new()
	for t in ControlledAmbient.MOTION_TYPES:
		_type.add_item(t)
	_type.tooltip_text = "MotionPathType (the sample races only use StartToEndPath)."
	_type.item_selected.connect(_on_type)
	add_child(_type)
	_info = Label.new()
	_info.modulate = Color(1, 1, 1, 0.65)
	add_child(_info)
	add_child(SnapCheckBox.new())
	var del := Button.new()
	del.text = "Delete"
	del.pressed.connect(AmbientActions.delete_selected)
	add_child(del)
	Editor.selection_changed.connect(_reload_models)
	Editor.race_replaced.connect(_reload_models)
	_reload_models()
	set_process(true)

func _title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l

func _spin(title: String, tip: String, lo: float, hi: float, step: float, handler: Callable) -> SpinBox:
	add_child(_title(title))
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.tooltip_text = tip
	s.custom_minimum_size.x = 90
	s.value_changed.connect(handler)
	add_child(s)
	return s

## The model list (it includes the models of the race, so the selected vehicle is always in it).
func _reload_models() -> void:
	_names = AmbientDraw.vehicle_names()
	_model.clear()
	for n in _names:
		_model.add_item(n)

func _process(_delta: float) -> void:
	_refresh() # follows live drags and undo / redo

func _refresh() -> void:
	var sel := AmbientActions.selected()
	_building = true
	for c in [_model, _speed, _heading, _type]:
		if c is SpinBox:
			(c as SpinBox).editable = not sel.is_empty()
		else:
			c.disabled = sel.is_empty()
	if sel.is_empty():
		_label.text = "No ambient selected."
		_info.text = ""
		_note.text = ""
	else:
		var a: ControlledAmbient = sel[0]
		_label.text = "Ambient %d%s:" % [Editor.race.ambients.find(a), " (+%d)" % (sel.size() - 1) if sel.size() > 1 else ""]
		var at := _names.find(a.vehicle)
		if at < 0: # not in the list (a model of another city): add it so it can be shown
			_names.append(a.vehicle)
			_model.add_item(a.vehicle)
			at = _names.size() - 1
		_model.select(at)
		_note.text = AmbientDraw.model_note(a.vehicle)
		_note.tooltip_text = AmbientDraw.model_tip(a.vehicle)
		_show_value(_speed, a.speed)
		_show_value(_heading, snappedf(a.heading, 0.01))
		_type.select(maxi(ControlledAmbient.MOTION_TYPES.find(a.motion_path_type), 0))
		_info.text = "%d path node(s)" % a.nodes.size() + ("  [%s]" % " ".join(a.tags) if not a.tags.is_empty() else "")
	_building = false

func _show_value(s: SpinBox, v: float) -> void:
	if not s.get_line_edit().has_focus():
		s.set_value_no_signal(v)

func _set_all(property: StringName, value: Variant, text: String) -> void:
	if _building:
		return
	for a in AmbientActions.selected():
		Editor.history.execute(SetPropertyCommand.new(a, property, value, text))

func _on_model(i: int) -> void:
	if i >= 0 and i < _names.size():
		_set_all(&"vehicle", _names[i], "Set ambient model")

func _on_speed(v: float) -> void:
	_set_all(&"speed", v, "Set ambient speed")

func _on_heading(v: float) -> void:
	_set_all(&"heading", v, "Set ambient heading")

func _on_type(i: int) -> void:
	_set_all(&"motion_path_type", ControlledAmbient.MOTION_TYPES[i], "Set ambient path type")
