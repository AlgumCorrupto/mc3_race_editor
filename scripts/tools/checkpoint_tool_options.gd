class_name CheckpointToolOptions
extends HBoxContainer
## Row 3 of the Checkpoint tool: settings for the checkpoints it places.

var _tool: CheckpointTool
var _spin: SpinBox
var _index: SpinBox
var _range: Label

func _init(tool: CheckpointTool) -> void:
	_tool = tool

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var il := Label.new()
	il.text = "Index"
	add_child(il)
	_index = SpinBox.new()
	_index.min_value = 0
	_index.step = 1
	_index.rounded = true
	_index.custom_minimum_size.x = 80
	_index.max_value = Editor.race.checkpoints.size()
	_index.value = _tool.insert_index()
	_index.value_changed.connect(func(v: float) -> void: _tool.insert_at = int(v))
	add_child(_index)
	_range = Label.new()
	_range.modulate = Color(1, 1, 1, 0.6)
	add_child(_range)
	var l := Label.new()
	l.text = "Radius of new checkpoints"
	add_child(l)
	_spin = SpinBox.new()
	_spin.min_value = 1.0
	_spin.max_value = 500.0
	_spin.step = 0.5
	_spin.value = _tool.new_radius
	_spin.custom_minimum_size.x = 90
	_spin.value_changed.connect(func(v: float) -> void: _tool.new_radius = v)
	add_child(_spin)
	add_child(SnapCheckBox.new())
	var hint := Label.new()
	hint.text = "(hold and drag after placing to set it)"
	hint.modulate = Color(1, 1, 1, 0.6)
	add_child(hint)

func _process(_delta: float) -> void:
	# Index: 0..count, follows placements, selection, undo/redo and deletes.
	var n := Editor.race.checkpoints.size()
	if int(_index.max_value) != n:
		_index.max_value = n
	_range.text = "(0-%d)" % n
	if not _index.get_line_edit().has_focus() and int(_index.value) != _tool.insert_index():
		_index.set_value_no_signal(_tool.insert_index())
	# The radius you last dragged becomes the default for the next checkpoint.
	if not _spin.get_line_edit().has_focus() and not is_equal_approx(_spin.value, _tool.new_radius):
		_spin.set_value_no_signal(_tool.new_radius)
