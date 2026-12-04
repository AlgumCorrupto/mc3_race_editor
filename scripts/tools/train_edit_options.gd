class_name TrainEditOptions
extends HBoxContainer
## Row 3 of the Edit tool while a controlled tram is selected: speed and heading. Edits are undoable; scrubbing a spin
## box merges into one step. The speed can also be dragged with the Speed subtool.

var _label: Label
var _speed: SpinBox
var _heading: SpinBox
var _building := false

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_label = Label.new()
	add_child(_label)
	_speed = _spin("Speed", "Speed of the tram: the value of its Properties line.", 0.0, 200.0, 0.5, "", _on_speed)
	_heading = _spin("Heading", "Direction the tram faces, in degrees.", -180.0, 180.0, 1.0, "°", _on_heading)
	add_child(SnapCheckBox.new())
	var del := Button.new()
	del.text = "Delete"
	del.pressed.connect(TrainActions.delete_selected)
	add_child(del)
	set_process(true)

func _spin(title: String, tip: String, lo: float, hi: float, step: float, suffix: String, handler: Callable) -> SpinBox:
	var l := Label.new()
	l.text = title
	add_child(l)
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.suffix = suffix
	s.tooltip_text = tip
	s.custom_minimum_size.x = 90
	s.value_changed.connect(handler)
	add_child(s)
	return s

func _process(_delta: float) -> void: # follows live drags and undo / redo
	var sel := TrainActions.selected()
	_building = true
	_speed.editable = not sel.is_empty()
	_heading.editable = not sel.is_empty()
	if sel.is_empty():
		_label.text = "No tram selected."
	else:
		var tr: ControlledTrain = sel[0]
		_label.text = "Tram %d%s:" % [Editor.race.trains.find(tr), " (+%d)" % (sel.size() - 1) if sel.size() > 1 else ""]
		if not _speed.get_line_edit().has_focus():
			_speed.set_value_no_signal(tr.speed)
		if not _heading.get_line_edit().has_focus():
			_heading.set_value_no_signal(snappedf(tr.heading, 0.01))
	_building = false

func _set_all(property: StringName, value: Variant, text: String) -> void:
	if _building:
		return
	for tr in TrainActions.selected():
		Editor.history.execute(SetPropertyCommand.new(tr, property, value, text))

func _on_speed(v: float) -> void:
	_set_all(&"speed", v, "Set tram speed")

func _on_heading(v: float) -> void:
	_set_all(&"heading", v, "Set tram heading")
