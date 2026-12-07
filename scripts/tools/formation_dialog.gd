class_name FormationDialog
extends ConfirmationDialog
## Racer tool > Formation: builds a starting-grid template. Add / remove rows and columns; left click a slot to toggle
## opponent / no opponent, right click it to put the player's start there. OK emits formation_confirmed with the
## template and the tool lets you place it with the mouse (RacerTool.start_formation).

signal formation_confirmed(template: FormationTemplate)

const CELL := Vector2(64, 48)
const COL_OPP := Color(1.0, 0.55, 0.5)
const COL_PLAYER := Color(0.45, 1.0, 0.55)

var _t := FormationTemplate.new()
var _grid: GridContainer
var _info: Label
var _lane: SpinBox
var _row: SpinBox

func _ready() -> void:
	title = "Starting grid formation"
	ok_button_text = "Place..."
	exclusive = true
	min_size = Vector2i(460, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)

	var hint := Label.new()
	hint.text = "Left click a slot: opponent / no opponent.  Right click: player start."
	hint.modulate = Color(1, 1, 1, 0.7)
	box.add_child(hint)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	_button(bar, "Add row", func() -> void: _t.add_row(); _rebuild())
	_button(bar, "Remove row", func() -> void: _t.remove_row(); _rebuild())
	_button(bar, "Add column", func() -> void: _t.add_column(); _rebuild())
	_button(bar, "Remove column", func() -> void: _t.remove_column(); _rebuild())
	box.add_child(bar)

	var front := Label.new()
	front.text = "▲ front (direction of travel)"
	front.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	front.modulate = Color(1, 1, 1, 0.6)
	box.add_child(front)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(420, 230)
	box.add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 4)
	_grid.add_theme_constant_override("v_separation", 4)
	center.add_child(_grid)

	var back := Label.new()
	back.text = "▼ back"
	back.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	back.modulate = Color(1, 1, 1, 0.6)
	box.add_child(back)

	var sp := HBoxContainer.new()
	sp.add_theme_constant_override("separation", 8)
	var l1 := Label.new()
	l1.text = "Slot spacing (sideways)"
	sp.add_child(l1)
	_lane = _spin(0.5, 40.0, 0.5, func(v: float) -> void: _t.lane_spacing = v)
	sp.add_child(_lane)
	var l2 := Label.new()
	l2.text = "Row spacing"
	sp.add_child(l2)
	_row = _spin(0.5, 60.0, 0.5, func(v: float) -> void: _t.row_spacing = v)
	sp.add_child(_row)
	box.add_child(sp)

	_info = Label.new()
	_info.modulate = Color(1, 1, 1, 0.7)
	box.add_child(_info)

	confirmed.connect(func() -> void: formation_confirmed.emit(_t.copy()))
	_rebuild()

## Opens the dialog on a copy of `template` (Cancel leaves the tool's formation untouched).
func popup_for(template: FormationTemplate) -> void:
	_t = template.copy()
	_lane.set_value_no_signal(_t.lane_spacing)
	_row.set_value_no_signal(_t.row_spacing)
	_rebuild()
	popup_centered_clamped(Vector2i(480, 0), 0.9)

func _button(parent: Control, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	parent.add_child(b)

func _spin(lo: float, hi: float, step: float, cb: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size.x = 80
	s.value_changed.connect(cb)
	return s

func _rebuild() -> void:
	if _grid == null:
		return
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_grid.columns = _t.cols
	for r in _t.rows:
		for c in _t.cols:
			var b := Button.new()
			b.custom_minimum_size = CELL
			b.focus_mode = Control.FOCUS_NONE
			match _t.get_cell(r, c):
				FormationTemplate.OPPONENT:
					b.text = "Car"
					b.modulate = COL_OPP
				FormationTemplate.PLAYER:
					b.text = "Player"
					b.modulate = COL_PLAYER
				_:
					b.text = ""
					b.modulate = Color(1, 1, 1, 0.35)
			b.tooltip_text = "Row %d, column %d\nLeft click: opponent / none. Right click: player." % [r + 1, c + 1]
			b.gui_input.connect(_on_cell_input.bind(r, c))
			_grid.add_child(b)
	var n := _t.opponent_count()
	_info.text = "%d opponent(s), %s" % [n, "player start set" if _t.has_player() else "no player start (it stays where it is)"]
	var ok := get_ok_button()
	if ok != null:
		ok.disabled = n == 0 and not _t.has_player()

func _on_cell_input(ev: InputEvent, r: int, c: int) -> void:
	if not (ev is InputEventMouseButton) or not (ev as InputEventMouseButton).pressed:
		return
	var idx := (ev as InputEventMouseButton).button_index
	if idx == MOUSE_BUTTON_LEFT:
		_t.toggle(r, c)
	elif idx == MOUSE_BUTTON_RIGHT:
		_t.toggle_player(r, c)
	else:
		return
	get_viewport().set_input_as_handled()
	_rebuild()
