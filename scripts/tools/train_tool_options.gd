class_name TrainToolOptions
extends HBoxContainer
## Row 3 of the Scripted Events tool's Controlled tram subtool: the speed of the next tram. (A tram has no path of
## its own: it follows the railroad roads, so the file only has its position, direction and speed.)

var _tool: ScriptedEventsTool

func _init(tool: ScriptedEventsTool) -> void:
	_tool = tool

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = "Speed"
	add_child(l)
	var sp := SpinBox.new()
	sp.min_value = 0.0
	sp.max_value = 200.0
	sp.step = 0.5
	sp.value = _tool.tram_speed
	sp.custom_minimum_size.x = 90
	sp.tooltip_text = "Speed of the tram: the value of its Properties line (10 / 20 / 25 / 30 / 35 / 40 in the sample races)."
	sp.value_changed.connect(func(v: float) -> void: _tool.tram_speed = v)
	add_child(sp)
	add_child(SnapCheckBox.new())
	var help := Label.new()
	help.text = "Click to put a tram (hold + drag to turn it, Shift = 15° steps, Esc cancels). It follows the rails: put it on a railroad road."
	help.modulate = Color(1, 1, 1, 0.65)
	add_child(help)
