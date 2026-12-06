class_name EditToolOptions
extends HBoxContainer
## Row 3 of the Edit tool: properties of the selected checkpoint(s). Values are
## written with SetPropertyCommand, so they are undoable (scrubbing merges into one step).

var _label: Label
var _radius: SpinBox
var _bonus_label: Label ## frenzy only: the time bonus of the selected checkpoint(s)
var _bonus: SpinBox
var _index: SpinBox
var _prev: Button
var _next: Button
var _building := false

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_label = Label.new()
	add_child(_label)
	var l := Label.new()
	l.text = "Radius"
	add_child(l)
	_radius = SpinBox.new()
	_radius.min_value = 1.0
	_radius.max_value = 500.0
	_radius.step = 0.1
	_radius.custom_minimum_size.x = 90
	_radius.value_changed.connect(_on_radius)
	add_child(_radius)
	_bonus_label = Label.new()
	_bonus_label.text = "Time bonus (s)"
	_bonus_label.tooltip_text = "Seconds this checkpoint adds to the clock (frenzy races). Inferred from the sample races: the files do not say."
	add_child(_bonus_label)
	_bonus = SpinBox.new()
	_bonus.min_value = 0.0
	_bonus.max_value = 600.0
	_bonus.step = 0.5
	_bonus.custom_minimum_size.x = 90
	_bonus.value_changed.connect(_on_bonus)
	add_child(_bonus)
	var il := Label.new()
	il.text = "Index"
	add_child(il)
	_prev = Button.new()
	_prev.text = "◀"
	_prev.tooltip_text = "Move the checkpoint one step earlier in the chain"
	_prev.pressed.connect(CheckpointActions.nudge_selected.bind(-1))
	add_child(_prev)
	_index = SpinBox.new()
	_index.min_value = 0
	_index.step = 1
	_index.rounded = true
	_index.tooltip_text = "Position of the checkpoint in the chain (0 = start). Changing it reorders the checkpoints."
	_index.custom_minimum_size.x = 80
	_index.value_changed.connect(_on_index)
	add_child(_index)
	_next = Button.new()
	_next.text = "▶"
	_next.tooltip_text = "Move the checkpoint one step later in the chain"
	_next.pressed.connect(CheckpointActions.nudge_selected.bind(1))
	add_child(_next)
	add_child(SnapCheckBox.new())
	var del := Button.new()
	del.text = "Delete"
	del.pressed.connect(CheckpointActions.delete_selected)
	add_child(del)
	Editor.selection_changed.connect(_refresh)
	Editor.race_replaced.connect(_refresh)
	_refresh()
	set_process(true)

func _process(_delta: float) -> void:
	_refresh() # follows live drags and undo/redo

func _refresh() -> void:
	var sel := CheckpointActions.selected()
	_building = true
	_radius.editable = not sel.is_empty()
	var has_bonus := Editor.race.mode().checkpoint_time_bonus
	_bonus_label.visible = has_bonus
	_bonus.visible = has_bonus
	_bonus.editable = not sel.is_empty()
	_index.editable = not sel.is_empty()
	var n := Editor.race.checkpoints.size()
	var cur := Editor.race.checkpoints.find(sel[0]) if not sel.is_empty() else -1
	_prev.disabled = cur <= 0
	_next.disabled = cur < 0 or cur >= n - 1
	_index.max_value = maxi(n - 1, 0)
	if cur >= 0 and not _index.get_line_edit().has_focus():
		_index.set_value_no_signal(cur)
	if sel.is_empty():
		_label.text = "No checkpoint selected."
	else:
		_label.text = "Checkpoint %d%s:" % [Editor.race.checkpoints.find(sel[0]), " (+%d)" % (sel.size() - 1) if sel.size() > 1 else ""]
		if not _radius.get_line_edit().has_focus():
			_radius.set_value_no_signal(sel[0].radius)
		if not _bonus.get_line_edit().has_focus():
			_bonus.set_value_no_signal(sel[0].time_bonus)
	_building = false

func _on_radius(v: float) -> void:
	if _building:
		return
	for cp in CheckpointActions.selected():
		Editor.history.execute(SetPropertyCommand.new(cp, &"radius", v, "Set checkpoint radius"))

func _on_bonus(v: float) -> void:
	if _building:
		return
	for cp in CheckpointActions.selected():
		Editor.history.execute(SetPropertyCommand.new(cp, &"time_bonus", v, "Set checkpoint time bonus"))

func _on_index(v: float) -> void:
	if _building:
		return
	CheckpointActions.move_selected_to(int(v))
