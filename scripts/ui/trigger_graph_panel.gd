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
var _link_row: HBoxContainer
var _link_label: Label
var _link_action: OptionButton
var _building := false

## What a link to an opponent (`Event 16 <opponent> <action> ...`) does, by the number after the opponent index.
## Both values are in the sample races; -1 on an opponent that has DisabledAtStart 1 was tested in the game (it enables it).
const LINK_ACTIONS := [["Enable opponent (-1)", "-1"], ["Nitro? (4)", "4"]]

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
	spacer.custom_minimum_size.x = 0
	row1.add_child(spacer)
	var help := Label.new()
	help.text = "Drag a dot onto the other side to connect. Click the x on an event (or right click it) to remove it."
	help.modulate = Color(1, 1, 1, 0.55)
	help.tooltip_text = help.text
	help.clip_text = true # shrinks (with an ellipsis) instead of forcing the panel wider
	help.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	help.mouse_filter = Control.MOUSE_FILTER_STOP
	row1.add_child(help)

	# Wraps onto a second line in a narrow dock (a plain HBox pushed Max and Delete off the edge).
	var row2 := HFlowContainer.new()
	row2.add_theme_constant_override("h_separation", 8)
	row2.add_theme_constant_override("v_separation", 2)
	add_child(row2)
	_sel_label = Label.new()
	row2.add_child(_sel_label)
	_timer_label = _label(row2, "Timer", "The `Timer` entry of a timed trigger (the unit is not confirmed).")
	_timer = _spin(row2, 0.0, 99999.0, 0.1, "The `Timer` entry of a timed trigger (the unit is not confirmed).", _on_timer)
	_label(row2, "Randomness", "Randomness: chance (0 to 1) that the trigger fires when crossed; sample races mostly use 0.25 to 1.")
	_randomness = _spin(row2, 0.0, 1.0, 0.01, "Randomness: chance (0 to 1) that the trigger fires when crossed; sample races mostly use 0.25 to 1.", _on_randomness)
	_label(row2, "Min triggered", "MinTriggered (-1 as in the sample races).")
	_min = _spin(row2, -1.0, 9999.0, 1.0, "MinTriggered (-1 as in the sample races).", _on_min)
	_label(row2, "Max triggered", "MaxTriggered (-1 as in the sample races).")
	_max = _spin(row2, -1.0, 9999.0, 1.0, "MaxTriggered (-1 as in the sample races).", _on_max)
	_delete = Button.new()
	_delete.text = "Delete"
	_delete.tooltip_text = "Delete the selected link / event, or the selected triggers, ambients and trams (a connected one too: its links go with it). Del does the same."
	_delete.pressed.connect(_on_delete)
	row2.add_child(_delete)

	_link_row = HBoxContainer.new()
	_link_row.add_theme_constant_override("separation", 8)
	_link_row.visible = false
	add_child(_link_row)
	_link_label = Label.new()
	_link_row.add_child(_link_label)
	var al := Label.new()
	al.text = "Action"
	_link_row.add_child(al)
	_link_action = OptionButton.new()
	_link_action.tooltip_text = "What the trigger does to this opponent (the number after the opponent index of the Event 16 line).\n-1 brings in an opponent that starts disabled (DisabledAtStart 1); 4 is the usual line of the sample races (probably nitro, not verified)."
	for a in LINK_ACTIONS:
		_link_action.add_item(a[0])
		_link_action.set_item_metadata(_link_action.item_count - 1, a[1])
	_link_action.item_selected.connect(_on_link_action)
	_link_row.add_child(_link_action)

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
	_refresh_link_row()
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

## The row for a selected link to an opponent: its action (Enable / Nitro), or the raw number when it is another one.
func _refresh_link_row() -> void:
	var ev := _view.selected_event()
	var show := ev != null and ev.type_id == TriggerLinks.EVENT_NITRO and not ev.args.is_empty()
	_link_row.visible = show
	if not show:
		return
	var o := TriggerLinks.target_of(ev) as OpponentData
	_link_label.text = "Link to %s:" % (SelectionUtil.label_of(o) if o != null else "opponent %s (missing)" % ev.args[0])
	while _link_action.item_count > LINK_ACTIONS.size():
		_link_action.remove_item(_link_action.item_count - 1)
	var value := ev.args[1] if ev.args.size() > 1 else ""
	for i in _link_action.item_count:
		if str(_link_action.get_item_metadata(i)) == value:
			_link_action.select(i)
			return
	_link_action.add_item("Other (%s)" % value)
	_link_action.set_item_metadata(_link_action.item_count - 1, value)
	_link_action.select(_link_action.item_count - 1)

func _on_link_action(index: int) -> void:
	if _building:
		return
	var ev := _view.selected_event()
	if ev == null or ev.type_id != TriggerLinks.EVENT_NITRO or ev.args.is_empty():
		return
	var value := str(_link_action.get_item_metadata(index))
	var args := ev.args.duplicate()
	if args.size() < 2:
		args.append(value)
	else:
		args[1] = value
	if args == ev.args:
		return
	Editor.history.execute(SetPropertyCommand.new(ev, &"args", args, "Set opponent link action"))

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
