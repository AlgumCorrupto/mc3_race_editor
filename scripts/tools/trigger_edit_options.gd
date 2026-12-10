class_name TriggerEditOptions
extends VBoxContainer
## Row 3 of the Edit tool while a trigger line is selected: its properties. Values are written
## with SetPropertyCommand, so they are undoable (scrubbing a spin box merges into one step).
##
## What the numbers mean is only partly known (the sample races use PlayerTriggered 1 and
## OpponentTriggered -2 / 0, flag 1, randomness 1 or 0.5, min / max -1), so they are plain
## numbers with the file's own names. The events of the trigger are listed by count only for now;
## editing them is part of the scripted events work (see docs/SCRIPTED_EVENTS.md).
##
## Two lines (identity + TriggerBy, then randomness / min / max / buttons) so nothing is pushed off the
## right edge of the scrolling options row, where the Max box used to be hidden.

var _label: Label
var _flag: SpinBox
var _player: SpinBox
var _opponent: SpinBox
var _reset_prop: SpinBox
var _randomness: SpinBox
var _min_triggered: SpinBox
var _max_triggered: SpinBox
var _events: Label
var _building := false

func _ready() -> void:
	add_theme_constant_override("separation", 2)
	var top := _row()
	var bottom := _row()
	_label = Label.new()
	top.add_child(_label)
	_flag = _spin(top, "Flag", -9999.0, 9999.0, 1.0, "The number after the two points of the Line entry.", _on_flag)
	_player = _spin(top, "Player", -99.0, 99.0, 1.0, "TriggerBy: PlayerTriggered", _on_player)
	_opponent = _spin(top, "Opponent", -99.0, 99.0, 1.0, "TriggerBy: OpponentTriggered", _on_opponent)
	_reset_prop = _spin(top, "Reset prop", -99.0, 99.0, 1.0, "TriggerBy: ResetProp", _on_reset_prop)
	_randomness = _spin(bottom, "Randomness", 0.0, 1.0, 0.01, "Randomness: chance (0 to 1) that the trigger fires when crossed; sample races mostly use 0.25 to 1.", _on_randomness)
	_min_triggered = _spin(bottom, "Min triggered", -1.0, 9999.0, 1.0, "MinTriggered (-1 as in the sample races).", _on_min_triggered)
	_max_triggered = _spin(bottom, "Max triggered", -1.0, 9999.0, 1.0, "MaxTriggered (-1 as in the sample races).", _on_max_triggered)
	_events = Label.new()
	_events.modulate = Color(1, 1, 1, 0.65)
	bottom.add_child(_events)
	bottom.add_child(SnapCheckBox.new())
	var del := Button.new()
	del.text = "Delete"
	del.pressed.connect(TriggerActions.delete_selected)
	bottom.add_child(del)
	Editor.selection_changed.connect(_refresh)
	Editor.race_replaced.connect(_refresh)
	_refresh()
	set_process(true)

func _row() -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 8)
	add_child(r)
	return r

func _spin(parent: Control, title: String, lo: float, hi: float, step: float, tip: String, handler: Callable) -> SpinBox:
	var l := Label.new()
	l.text = title
	l.tooltip_text = tip
	parent.add_child(l)
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.tooltip_text = tip
	s.custom_minimum_size.x = 80
	s.value_changed.connect(handler)
	parent.add_child(s)
	return s

func _process(_delta: float) -> void:
	_refresh() # follows live drags and undo / redo

func _refresh() -> void:
	var sel := TriggerActions.selected_lines()
	_building = true
	for s in [_flag, _player, _opponent, _reset_prop, _randomness, _min_triggered, _max_triggered]:
		(s as SpinBox).editable = not sel.is_empty()
	if sel.is_empty():
		_label.text = "No trigger line selected."
		_events.text = ""
	else:
		var t: TriggerData = sel[0]
		_label.text = "Trigger %d%s:" % [Editor.race.triggers.find(t), " (+%d)" % (sel.size() - 1) if sel.size() > 1 else ""]
		_show_value(_flag, t.line_flag)
		_show_value(_player, TriggerActions.trigger_by_get(t, TriggerActions.KEY_PLAYER))
		_show_value(_opponent, TriggerActions.trigger_by_get(t, TriggerActions.KEY_OPPONENT))
		_show_value(_reset_prop, TriggerActions.trigger_by_get(t, TriggerActions.KEY_RESET_PROP))
		_show_value(_randomness, t.randomness)
		_show_value(_min_triggered, t.min_triggered)
		_show_value(_max_triggered, t.max_triggered)
		_events.text = "%d event(s)" % t.events.size()
	_building = false

## Show `v` in `s` unless the user is typing in it.
func _show_value(s: SpinBox, v: float) -> void:
	if not s.get_line_edit().has_focus():
		s.set_value_no_signal(v)

func _set_all(property: StringName, value: Variant, text: String) -> void:
	if _building:
		return
	for t in TriggerActions.selected_lines():
		Editor.history.execute(SetPropertyCommand.new(t, property, value, text))

func _set_trigger_by(key: String, v: float) -> void:
	if _building:
		return
	for t in TriggerActions.selected_lines():
		Editor.history.execute(SetPropertyCommand.new(t, &"trigger_by", TriggerActions.trigger_by_with(t, key, int(v)), "Set trigger by"))

func _on_flag(v: float) -> void:
	_set_all(&"line_flag", int(v), "Set trigger flag")

func _on_player(v: float) -> void:
	_set_trigger_by(TriggerActions.KEY_PLAYER, v)

func _on_opponent(v: float) -> void:
	_set_trigger_by(TriggerActions.KEY_OPPONENT, v)

func _on_reset_prop(v: float) -> void:
	_set_trigger_by(TriggerActions.KEY_RESET_PROP, v)

func _on_randomness(v: float) -> void:
	_set_all(&"randomness", v, "Set trigger randomness")

func _on_min_triggered(v: float) -> void:
	_set_all(&"min_triggered", int(v), "Set trigger min triggered")

func _on_max_triggered(v: float) -> void:
	_set_all(&"max_triggered", int(v), "Set trigger max triggered")
