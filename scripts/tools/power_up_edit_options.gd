class_name PowerUpEditOptions
extends HBoxContainer
## Row 3 of the Edit tool for a selected power-up (paint races): every field of its `PowerUp` block, written with
## SetPropertyCommand so they are undoable (scrubbing a spin box merges into one step). Position needs ONE selected power-up;
## the other fields apply to every selected one. The row scrolls sideways when the window is narrow (see Main).
##   Position X / Y / Z, Radius, Radius 2 (the block's second Radius value, meaning unknown), Height, Respawn (SpawnInterval),
##   Pickup type (PickupType, "Powerup" in every sample), Reset on lap, Mystery, Disable in AI game, the types, Snap, Delete.

var _label: Label
var _pos: Array[SpinBox] = [] ## X, Y, Z
var _spins := {} ## property -> SpinBox
var _checks := {} ## property -> CheckBox
var _pickup: LineEdit
var _types: PowerUpTypesButton
var _building := false

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_label = Label.new()
	add_child(_label)
	for axis in 3:
		var sb := _add_spin("XYZ"[axis], -100000.0, 100000.0, 0.1, "Position, world units. Needs a single power-up selected.", null)
		sb.value_changed.connect(_on_position.bind(axis))
		_pos.append(sb)
	_spins[&"radius"] = _add_spin("Radius", 0.5, 100.0, 0.5, "Radius of the pickup (5 in nearly all stock power-ups).", &"radius")
	_spins[&"radius_b"] = _add_spin("Radius 2", 0.0, 100.0, 0.1,
		"The block's second Radius value (3.2-10 in the stock races). What it does is not known: it is kept as read.", &"radius_b")
	_spins[&"height"] = _add_spin("Height", 0.5, 500.0, 0.5, "Height of the pickup (4 in every stock power-up).", &"height")
	_spins[&"spawn_interval"] = _add_spin("Respawn (s)", 0.0, 600.0, 0.5,
		"SpawnInterval: 3 in every stock power-up. Read as the seconds until a taken pickup is back; the files do not say.", &"spawn_interval")
	var pl := Label.new()
	pl.text = "Pickup type"
	pl.tooltip_text = "PickupType: \"Powerup\" in every stock power-up; other values are not known."
	add_child(pl)
	_pickup = LineEdit.new()
	_pickup.custom_minimum_size.x = 90
	_pickup.tooltip_text = pl.tooltip_text
	_pickup.text_submitted.connect(func(t: String) -> void: _on_pickup(t))
	_pickup.focus_exited.connect(func() -> void: _on_pickup(_pickup.text))
	add_child(_pickup)
	_checks[&"reset_on_lap"] = _add_check("Reset on lap", "ResetOnLap: 1 in every stock power-up. Read as: the pickup comes back each lap.", &"reset_on_lap")
	_checks[&"mystery"] = _add_check("Mystery", "MysteryPowerUp: 0 in every stock power-up. Read as: a random power-up, hidden until taken.", &"mystery")
	_checks[&"disable_in_ai_game"] = _add_check("Disable in AI game", "DisableInAIGame: 0 in every stock power-up.", &"disable_in_ai_game")
	_types = PowerUpTypesButton.new()
	add_child(_types)
	_types.setup(_current_types, _on_types)
	add_child(SnapCheckBox.new())
	var del := Button.new()
	del.text = "Delete"
	del.pressed.connect(PowerUpActions.delete_selected)
	add_child(del)
	Editor.selection_changed.connect(_refresh)
	Editor.race_replaced.connect(_refresh)
	_refresh()
	set_process(true)

## A labelled spin box. `prop` null: the caller connects it (position); else it edits that PowerUpData property.
func _add_spin(label: String, min_v: float, max_v: float, step: float, tip: String, prop: Variant) -> SpinBox:
	var l := Label.new()
	l.text = label
	l.tooltip_text = tip
	add_child(l)
	var sb := SpinBox.new()
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = step
	sb.custom_minimum_size.x = 80
	sb.tooltip_text = tip
	if prop != null:
		sb.value_changed.connect(_on_spin.bind(prop, label))
	add_child(sb)
	return sb

func _add_check(label: String, tip: String, prop: StringName) -> CheckBox:
	var cb := CheckBox.new()
	cb.text = label
	cb.tooltip_text = tip
	cb.toggled.connect(func(on: bool) -> void: _on_check(on, prop, label))
	add_child(cb)
	return cb

func _process(_delta: float) -> void:
	_refresh() # follows live drags, undo / redo and the other fields

func _current_types() -> PackedStringArray:
	var sel := PowerUpActions.selected()
	return sel[0].types if not sel.is_empty() else PackedStringArray()

func _refresh() -> void:
	var sel := PowerUpActions.selected()
	var any := not sel.is_empty()
	_building = true
	if not any:
		_label.text = "No power-up selected."
	else:
		_label.text = "Power-up %d%s:" % [Editor.race.power_ups.find(sel[0]), " (+%d)" % (sel.size() - 1) if sel.size() > 1 else ""]
	for i in 3:
		_pos[i].editable = sel.size() == 1
		if any and not _pos[i].get_line_edit().has_focus():
			_pos[i].set_value_no_signal(sel[0].position[i])
	for prop in _spins:
		var sb: SpinBox = _spins[prop]
		sb.editable = any
		if any and not sb.get_line_edit().has_focus():
			sb.set_value_no_signal(float(sel[0].get(prop)))
	for prop in _checks:
		var cb: CheckBox = _checks[prop]
		cb.disabled = not any
		if any:
			cb.set_pressed_no_signal(int(sel[0].get(prop)) != 0)
	_pickup.editable = any
	if any and not _pickup.has_focus():
		_pickup.text = sel[0].pickup_type
	_types.disabled = not any
	_types.refresh()
	_building = false

func _on_position(v: float, axis: int) -> void:
	if _building:
		return
	var sel := PowerUpActions.selected()
	if sel.size() != 1:
		return
	var p := sel[0].position
	p[axis] = v
	Editor.history.execute(SetPropertyCommand.new(sel[0], &"position", p, "Move power-up"))

func _on_spin(v: float, prop: StringName, label: String) -> void:
	if _building:
		return
	for p in PowerUpActions.selected():
		Editor.history.execute(SetPropertyCommand.new(p, prop, v, "Set power-up " + label.to_lower()))

func _on_check(on: bool, prop: StringName, label: String) -> void:
	if _building:
		return
	for p in PowerUpActions.selected():
		Editor.history.execute(SetPropertyCommand.new(p, prop, 1 if on else 0, "Set power-up " + label.to_lower()))

func _on_pickup(t: String) -> void:
	if _building:
		return
	var text := t.strip_edges()
	if text == "" or text.contains(" "):
		return # the value is one word in the file; an empty or spaced one would break the line
	for p in PowerUpActions.selected():
		if p.pickup_type != text:
			Editor.history.execute(SetPropertyCommand.new(p, &"pickup_type", text, "Set power-up pickup type"))

func _on_types(t: PackedStringArray) -> void:
	var sel := PowerUpActions.selected()
	if sel.size() > 1:
		Editor.history.begin_group("Set power-up types")
	for p in sel:
		Editor.history.execute(SetPropertyCommand.new(p, &"types", t, "Set power-up types"))
	if sel.size() > 1:
		Editor.history.end_group()
