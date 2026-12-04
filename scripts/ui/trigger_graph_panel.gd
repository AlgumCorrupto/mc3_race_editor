class_name TriggerGraphPanel
extends VBoxContainer
## Bottom panel (View > Trigger Graph): which trigger starts what, and when the timed ones fire.
## Row 1: Add timer, Unlink, "Selected only", warnings. Row 2: the selected trigger's own values
## (timer, randomness, min / max triggered) and Delete. The drawing and the mouse live in TriggerGraphView.

signal item_focus_requested(item: Object)

var _view: TriggerGraphView
var _unlink: Button
var _warn: Label
var _sel_label: Label
var _timer_label: Label
var _timer: SpinBox
var _randomness: SpinBox
var _min: SpinBox
var _max: SpinBox
var _delete: Button
var _building := false

func _ready() -> void:
	name = "TriggerGraph"
	custom_minimum_size.y = 200

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	add_child(row1)
	var title := Label.new()
	title.text = "Trigger graph"
	row1.add_child(title)
	var add := Button.new()
	add.text = "Add timer"
	add.tooltip_text = "A new timed trigger. Drag from its dot to an ambient to say what it starts."
	add.pressed.connect(_on_add_timer)
	row1.add_child(add)
	_unlink = Button.new()
	_unlink.text = "Unlink"
	_unlink.tooltip_text = "Remove the selected link (click a curve to select it; Del does the same)."
	_unlink.pressed.connect(func() -> void: _view.unlink_selected())
	row1.add_child(_unlink)
	var only := CheckBox.new()
	only.text = "Selected only"
	only.tooltip_text = "Show only the selected triggers / ambients and what they are connected to."
	only.toggled.connect(func(on: bool) -> void: _view.only_selected = on)
	row1.add_child(only)
	_warn = Label.new()
	row1.add_child(_warn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(spacer)
	var help := Label.new()
	help.text = "Drag a dot onto the other side to connect. Click the x on an event (or right click it) to remove it."
	help.modulate = Color(1, 1, 1, 0.55)
	row1.add_child(help)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	add_child(row2)
	_sel_label = Label.new()
	row2.add_child(_sel_label)
	_timer_label = _label(row2, "Timer", "The `Timer` entry of a timed trigger (the unit is not confirmed).")
	_timer = _spin(row2, 0.0, 99999.0, 0.1, "The `Timer` entry of a timed trigger (the unit is not confirmed).", _on_timer)
	_label(row2, "Randomness", "Randomness: chance (0 to 1) that the trigger fires when crossed; sample races mostly use 0.25 to 1.")
	_randomness = _spin(row2, 0.0, 1.0, 0.01, "Randomness: chance (0 to 1) that the trigger fires when crossed; sample races mostly use 0.25 to 1.", _on_randomness)
	_label(row2, "Min", "MinTriggered (-1 as in the sample races).")
	_min = _spin(row2, -1.0, 9999.0, 1.0, "MinTriggered (-1 as in the sample races).", _on_min)
	_label(row2, "Max", "MaxTriggered (-1 as in the sample races).")
	_max = _spin(row2, -1.0, 9999.0, 1.0, "MaxTriggered (-1 as in the sample races).", _on_max)
	_delete = Button.new()
	_delete.text = "Delete"
	_delete.tooltip_text = "Delete the selected link / event, or the selected triggers, ambients and trams (a connected one too: its links go with it). Del does the same."
	_delete.pressed.connect(_on_delete)
	row2.add_child(_delete)

	_view = TriggerGraphView.new()
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.focus_requested.connect(func(item: Object) -> void: item_focus_requested.emit(item))
	_view.link_selection_changed.connect(_refresh)
	add_child(_view)

	Editor.selection_changed.connect(_refresh)
	Editor.history.changed.connect(_refresh)
	Editor.race_replaced.connect(_refresh)
	visibility_changed.connect(_refresh)
	_refresh()

func _label(parent: Control, text: String, tip: String) -> Label:
	var l := Label.new()
	l.text = text
	l.tooltip_text = tip
	parent.add_child(l)
	return l

func _spin(parent: Control, lo: float, hi: float, step: float, tip: String, handler: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.tooltip_text = tip
	s.custom_minimum_size.x = 80
	s.value_changed.connect(handler)
	parent.add_child(s)
	return s

func _selected() -> Array[TriggerData]:
	var out: Array[TriggerData] = []
	for it in Editor.selection:
		if it is TriggerData:
			out.append(it)
	return out

func _refresh() -> void:
	if not is_visible_in_tree():
		return
	_building = true
	var sel := _selected()
	_unlink.disabled = not _view.has_selected_link()
	for s in [_timer, _randomness, _min, _max]:
		(s as SpinBox).editable = not sel.is_empty()
	_delete.disabled = not (_view.has_selected_link() or _has_deletable())
	if sel.is_empty():
		_sel_label.text = "No trigger selected."
		_timer.visible = false
		_timer_label.visible = false
	else:
		var t := sel[0]
		_sel_label.text = "%s%s:" % [TriggerLinks.label(t), " (+%d)" % (sel.size() - 1) if sel.size() > 1 else ""]
		var is_timer := t.kind == TriggerData.Kind.TIMER
		_timer.visible = is_timer
		_timer_label.visible = is_timer
		_show(_timer, t.timer)
		_show(_randomness, t.randomness)
		_show(_min, t.min_triggered)
		_show(_max, t.max_triggered)
	var warnings := TriggerLinks.warnings()
	if warnings.is_empty():
		_warn.text = ""
		_warn.tooltip_text = ""
	else:
		_warn.text = "%d warning(s)" % warnings.size()
		_warn.modulate = TriggerGraphView.COL_WARN
		var lines := PackedStringArray()
		for w in warnings:
			lines.append(w["text"])
		_warn.tooltip_text = "\n".join(lines)
		_warn.mouse_filter = Control.MOUSE_FILTER_STOP
	_building = false

## Show `v` in `s` unless the user is typing in it.
func _show(s: SpinBox, v: float) -> void:
	if not s.get_line_edit().has_focus():
		s.set_value_no_signal(v)

func _set_all(property: StringName, value: Variant, text: String, only_timers: bool = false) -> void:
	if _building:
		return
	for t in _selected():
		if only_timers and t.kind != TriggerData.Kind.TIMER:
			continue
		Editor.history.execute(SetPropertyCommand.new(t, property, value, text))

func _on_timer(v: float) -> void:
	_set_all(&"timer", v, "Set timer", true)

func _on_randomness(v: float) -> void:
	_set_all(&"randomness", v, "Set trigger randomness")

func _on_min(v: float) -> void:
	_set_all(&"min_triggered", int(v), "Set trigger min triggered")

func _on_max(v: float) -> void:
	_set_all(&"max_triggered", int(v), "Set trigger max triggered")

func _on_add_timer() -> void:
	var t := TriggerLinks.add_timer()
	Editor.select([t])
	Editor.notify("Added a timed trigger. Drag from its dot to an ambient to connect it.")

func _has_deletable() -> bool:
	for it in Editor.selection:
		if it is TriggerData or it is ControlledAmbient or it is ControlledTrain:
			return true
	return false

func _on_delete() -> void:
	_view.delete_selected()
