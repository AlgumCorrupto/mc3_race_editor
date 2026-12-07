class_name RacerToolOptions
extends HBoxContainer
## Row 3 of the Racer tool: car type of new opponents.

var _tool: RacerTool

func _init(tool: RacerTool) -> void:
	_tool = tool

var _dialog: FormationDialog

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	if _tool.subtool == RacerTool.FORMATION:
		_build_formation()
		return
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
	if _tool.subtool == RacerTool.COP:
		e.placeholder_text = OpponentData.COP_CAR_TYPES[0]
		e.text = _tool.cop_car_type
		e.text_changed.connect(func(t: String) -> void: _tool.cop_car_type = t)
		add_child(e)
		var stock := OptionButton.new()
		stock.tooltip_text = "Police cars of the stock races"
		stock.add_item("Stock cop cars...")
		for c in OpponentData.COP_CAR_TYPES:
			stock.add_item(c)
		stock.item_selected.connect(func(i: int) -> void:
			if i > 0:
				e.text = stock.get_item_text(i)
				_tool.cop_car_type = e.text
			stock.select(0))
		add_child(stock)
	else:
		e.placeholder_text = "(same as last opponent)"
		e.text = _tool.car_type
		e.text_changed.connect(func(t: String) -> void: _tool.car_type = t)
		add_child(e)
	add_child(SnapCheckBox.new())
	var h := Label.new()
	h.text = "(hold and drag after placing to aim)"
	h.modulate = Color(1, 1, 1, 0.6)
	add_child(h)

## Formation: the dialog button, the car type of the grid's opponents and Snap to bound.
func _build_formation() -> void:
	var b := Button.new()
	b.text = "Edit formation..."
	b.tooltip_text = "Open the starting grid dialog, then place the grid with the mouse."
	b.pressed.connect(_open_formation)
	add_child(b)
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
	h.text = "(each car snaps to the bound on its own; hold and drag after clicking to aim)"
	h.modulate = Color(1, 1, 1, 0.6)
	add_child(h)
	_dialog = FormationDialog.new()
	add_child(_dialog)
	_dialog.formation_confirmed.connect(_tool.start_formation)
	if _tool.open_formation_dialog:
		_tool.open_formation_dialog = false
		_open_formation.call_deferred()

func _open_formation() -> void:
	_tool.stop_formation()
	_dialog.popup_for(_tool.formation)
