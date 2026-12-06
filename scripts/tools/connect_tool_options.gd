class_name ConnectToolOptions
extends HBoxContainer
## Row 3 of the Scripted Events tool > Connect: what the anchor (the trigger, ambient or tram the next clicks connect to) is
## connected to now, a picker for the timed triggers (they have no place in the 3D view), and Add timer.
## The clicking itself is in ScriptedEventsTool (click_trigger / click_target); every change is ONE undo step.

var _tool: ScriptedEventsTool
var _status: Label
var _picker: OptionButton
var _timers: Array[TriggerData] = [] ## what the picker items 1.. stand for

func _init(tool: ScriptedEventsTool) -> void:
	_tool = tool

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_status = Label.new()
	add_child(_status)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(spacer)
	_picker = OptionButton.new()
	_picker.tooltip_text = "Timed triggers have no place in the 3D view: pick one here. With an ambient or a tram as anchor it connects / disconnects, otherwise it becomes the anchor."
	_picker.item_selected.connect(_on_picked)
	add_child(_picker)
	var add := Button.new()
	add.text = "Add timer"
	add.tooltip_text = "A new timed trigger (its value is edited in View > Trigger Graph). It becomes the anchor: click ambients or trams to connect it."
	add.pressed.connect(_on_add_timer)
	add_child(add)
	var clear := Button.new()
	clear.text = "Clear anchor"
	clear.tooltip_text = "Esc does the same."
	clear.pressed.connect(_tool.clear_anchor)
	add_child(clear)
	_tool.anchor_changed.connect(_refresh)
	Editor.history.changed.connect(_refresh)
	Editor.race_replaced.connect(_refresh)
	_refresh()

func _refresh() -> void:
	if _status == null:
		return
	_rebuild_picker()
	var race := Editor.race
	var t := _tool.anchor_trigger
	var a := _tool.anchor_target
	if t != null:
		var names := PackedStringArray()
		for amb in TriggerLinks.ambients_of(t, race):
			names.append(SelectionUtil.label_of(amb))
		for tram in TriggerLinks.trains_of(t, race):
			names.append(SelectionUtil.label_of(tram))
		for opp in TriggerLinks.opponents_of(t, race):
			names.append(SelectionUtil.label_of(opp) + (" [enable]" if TriggerLinks.is_disabled_at_start(opp) else " [nitro?]"))
		var other := 0
		for e in t.events:
			if TriggerLinks.target_of(e, race) == null:
				other += 1
		var text := "%s starts: %s" % [TriggerLinks.label(t, race), ", ".join(names) if not names.is_empty() else "nothing yet"]
		if other > 0:
			text += "  (+%d other event(s))" % other
		_status.text = text + "   |   click an ambient, a tram or an opponent to connect / disconnect"
	elif a != null:
		var names2 := PackedStringArray()
		for tr in TriggerLinks.triggers_for(a, race):
			names2.append(TriggerLinks.label(tr, race))
		_status.text = "%s is started by: %s   |   click a trigger line (or pick a timer) to connect / disconnect" % [
			SelectionUtil.label_of(a), ", ".join(names2) if not names2.is_empty() else "nothing yet"]
	else:
		_status.text = "Click a trigger line or an ambient to start, or pick a timed trigger."

func _rebuild_picker() -> void:
	_timers.clear()
	_timers.append_array(Editor.race.timer_triggers)
	_picker.clear()
	_picker.add_item("Timed trigger..." if not _timers.is_empty() else "No timed triggers")
	_picker.set_item_disabled(0, true)
	for i in _timers.size():
		_picker.add_item("%s (%s)" % [TriggerLinks.label(_timers[i]), str(snappedf(_timers[i].timer, 0.01))])
	_picker.select(0)

func _on_picked(index: int) -> void:
	if index < 1 or index > _timers.size():
		return
	var t := _timers[index - 1]
	_tool.click_trigger(t)
	_picker.select(0)

func _on_add_timer() -> void:
	var t := TriggerLinks.add_timer()
	Editor.select([t])
	Editor.notify("Added %s. Click ambients or trams to connect it, change its time in View > Trigger Graph." % TriggerLinks.label(t))
