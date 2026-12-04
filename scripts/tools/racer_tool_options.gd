class_name RacerToolOptions
extends HBoxContainer
## Row 3 of the Racer tool: car type of new opponents.

var _tool: RacerTool

func _init(tool: RacerTool) -> void:
	_tool = tool

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	if _tool.subtool == RacerTool.PLAYER:
		var l := Label.new()
		l.text = "Click to set the player start; hold and drag to aim it (Shift: 15° steps)."
		l.modulate = Color(1, 1, 1, 0.65)
		add_child(l)
		return
	var l := Label.new()
	l.text = "Car type"
	add_child(l)
	var e := LineEdit.new()
	e.custom_minimum_size.x = 160
	e.placeholder_text = "(same as last opponent)"
	e.text = _tool.car_type
	e.text_changed.connect(func(t: String) -> void: _tool.car_type = t)
	add_child(e)
	add_child(SnapCheckBox.new())
	var h := Label.new()
	h.text = "(hold and drag after placing to aim)"
	h.modulate = Color(1, 1, 1, 0.6)
	add_child(h)
