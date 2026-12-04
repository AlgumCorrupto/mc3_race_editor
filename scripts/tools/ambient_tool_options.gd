class_name AmbientToolOptions
extends HBoxContainer
## Row 3 of the Scripted Events tool's Controlled ambient subtool: the vehicle model, the path speed, the motion
## path type and whether a trigger has to start it. They are the settings of the ambient being placed (changing them
## while one is being placed updates it) and of the next one.

var _tool: ScriptedEventsTool
var _model: OptionButton
var _names: PackedStringArray = PackedStringArray()

func _init(tool: ScriptedEventsTool) -> void:
	_tool = tool

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	add_child(_label("Model"))
	_model = OptionButton.new()
	_model.custom_minimum_size.x = 200
	_model.tooltip_text = "The ambient vehicle (va_*). The list comes from the city's traffic pack when it is loaded (VA tool > Load .pck...), else the models of the sample races."
	_names = AmbientDraw.vehicle_names()
	for n in _names:
		_model.add_item(n)
	var at := _names.find(_tool.current_model())
	_model.select(maxi(at, 0))
	_model.item_selected.connect(func(i: int) -> void:
		_tool.model_name = _names[i]
		_tool.refresh_draft())
	add_child(_model)

	add_child(_label("Speed"))
	var sp := SpinBox.new()
	sp.min_value = 0.0
	sp.max_value = 200.0
	sp.step = 0.5
	sp.value = _tool.speed
	sp.custom_minimum_size.x = 90
	sp.tooltip_text = "Path speed: the speed value of the vehicle's Properties line (15 / 20 / 25 / 30 in the sample races, 0 for parked cars)."
	sp.value_changed.connect(func(v: float) -> void:
		_tool.speed = v
		_tool.refresh_draft())
	add_child(sp)

	add_child(_label("Path"))
	var mt := OptionButton.new()
	for t in ControlledAmbient.MOTION_TYPES:
		mt.add_item(t)
	mt.select(maxi(ControlledAmbient.MOTION_TYPES.find(_tool.motion_type), 0))
	mt.tooltip_text = "MotionPathType. The sample races only use StartToEndPath; LoopPath / ToAndFroPath come from the MC2 tools and are not verified for this game."
	mt.item_selected.connect(func(i: int) -> void:
		_tool.motion_type = ControlledAmbient.MOTION_TYPES[i]
		_tool.refresh_draft())
	add_child(mt)

	var trig := CheckBox.new()
	trig.text = "Needs trigger"
	trig.button_pressed = _tool.needs_trigger
	trig.tooltip_text = "Off: the vehicle drives from the start of the race. On: a trigger has to start it (`Event 10 <ambient number>`; trigger events cannot be edited yet)."
	trig.toggled.connect(func(on: bool) -> void:
		_tool.needs_trigger = on
		_tool.refresh_draft())
	add_child(trig)

	add_child(SnapCheckBox.new())
	var help := _label("Click: vehicle (hold + drag: turn). Then click: path. Enter / double click: finish. Esc: cancel.")
	help.modulate = Color(1, 1, 1, 0.65)
	add_child(help)

func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l
