class_name PowerUpToolOptions
extends HBoxContainer
## Row 3 of the Checkpoint tool's Power-up subtool (paint races): the settings of the power-ups it places and how many go in a row.

var _tool: CheckpointTool

func _init(tool: CheckpointTool) -> void:
	_tool = tool

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_add_spin("Count", 1, 50, 1, _tool.row_count, "How many power-ups one click places, in a row. Hold and drag after the click to aim the row.",
		func(v: float) -> void: _tool.row_count = int(v))
	_add_spin("Spacing", 1.0, 200.0, 0.5, _tool.row_spacing, "Distance between neighbours of a row (10-14 in the stock races).",
		func(v: float) -> void: _tool.row_spacing = v)
	_add_spin("Radius", 0.5, 100.0, 0.5, _tool.power_up.radius, "Radius of new power-ups (5 in nearly all stock ones).",
		func(v: float) -> void:
			_tool.power_up.radius = v
			_tool.power_up.radius_b = v)
	_add_spin("Respawn (s)", 0.0, 600.0, 0.5, _tool.power_up.spawn_interval,
		"SpawnInterval: 3 in every stock power-up. Read as the seconds until a taken pickup is back; the files do not say.",
		func(v: float) -> void: _tool.power_up.spawn_interval = v)
	var types := PowerUpTypesButton.new()
	add_child(types)
	types.setup(func() -> PackedStringArray: return _tool.power_up.types,
		func(t: PackedStringArray) -> void: _tool.power_up.types = t)
	add_child(SnapCheckBox.new())
	var hint := Label.new()
	hint.text = "(click to place; hold and drag to aim a row)"
	hint.modulate = Color(1, 1, 1, 0.6)
	add_child(hint)

func _add_spin(label: String, min_v: float, max_v: float, step: float, value: float, tip: String, on_change: Callable) -> void:
	var l := Label.new()
	l.text = label
	l.tooltip_text = tip
	add_child(l)
	var sb := SpinBox.new()
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = step
	sb.value = value
	sb.custom_minimum_size.x = 80
	sb.tooltip_text = tip
	sb.value_changed.connect(on_change)
	add_child(sb)
