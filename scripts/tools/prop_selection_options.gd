class_name PropSelectionOptions
extends HBoxContainer
## Properties of the SELECTED props / prop splines, as one row. Used by the Edit tool (a row for the
## kind it is editing) and by the Prop tool (both, so a fresh prop / spline can be tweaked at once).
##  - selected props:   heading, checkpoint index, start frame;
##  - selected splines: prop, spacing, curved / linear, checkpoint index, start frame, a prop count.
## Edits are undoable; scrubbing a field merges into one step. Hidden while nothing it shows is selected.

var _show_props: bool
var _show_splines: bool
var _separator: VSeparator
var _types: Array[PropTypeFile] = []
var _building := false

# selected props
var _sel_box: HBoxContainer
var _heading: SpinBox
var _cpv: SpinBox
var _frame: SpinBox

# selected splines
var _spl_box: HBoxContainer
var _spl_type: OptionButton
var _spl_spacing: SpinBox
var _spl_curved: CheckBox
var _spl_cpv: SpinBox
var _spl_frame: SpinBox
var _spl_info: Label
var _spl_type_names: Array[String] = [] ## type name of every item of _spl_type

func _init(show_props: bool = true, show_splines: bool = true, with_separator: bool = false) -> void:
	_show_props = show_props
	_show_splines = show_splines
	if with_separator:
		_separator = VSeparator.new()

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	if _separator != null:
		add_child(_separator)

	if _show_props:
		_sel_box = HBoxContainer.new()
		_sel_box.add_theme_constant_override("separation", 8)
		add_child(_sel_box)
		_sel_box.add_child(_label("Selected prop:"))
		_heading = _spin("Heading", "Direction the prop faces, in degrees.", -180, 180, 1.0, _sel_box)
		_heading.suffix = "°"
		_heading.value_changed.connect(func(v: float) -> void: _apply_props(&"heading", v))
		_cpv = _spin("CP index", "`cpvindex` of the selected props.", -1, 999, 1.0, _sel_box)
		_cpv.value_changed.connect(func(v: float) -> void: _apply_props(&"cpv_index", int(v)))
		_frame = _spin("Start frame", "`startframe` of the selected props.", 0, 9999, 1.0, _sel_box)
		_frame.value_changed.connect(func(v: float) -> void: _apply_props(&"start_frame", v))

	if _show_splines:
		_spl_box = HBoxContainer.new()
		_spl_box.add_theme_constant_override("separation", 8)
		add_child(_spl_box)
		_spl_box.add_child(_label("Selected spline:"))
		_spl_type = OptionButton.new()
		_spl_type.custom_minimum_size.x = 180
		_spl_type.tooltip_text = "The prop placed along the selected spline."
		_spl_type.item_selected.connect(_on_spl_type)
		_spl_box.add_child(_spl_type)
		_spl_spacing = _spin("Spacing", "Metres between two props, measured along the spline.", PropSplineData.MIN_SPACING, 500.0, 0.1, _spl_box)
		_spl_spacing.suffix = " m"
		_spl_spacing.value_changed.connect(func(v: float) -> void: _apply_splines(&"spacing", v))
		_spl_curved = CheckBox.new()
		_spl_curved.text = "Curved"
		_spl_curved.tooltip_text = "Smooth curve through the control points (off: straight segments)."
		_spl_curved.toggled.connect(func(on: bool) -> void: _apply_splines(&"curved", on))
		_spl_box.add_child(_spl_curved)
		_spl_cpv = _spin("CP index", "`cpvindex` of the props of the selected splines.", -1, 999, 1.0, _spl_box)
		_spl_cpv.value_changed.connect(func(v: float) -> void: _apply_splines(&"cpv_index", int(v)))
		_spl_frame = _spin("Start frame", "`startframe` of the props of the selected splines.", 0, 9999, 1.0, _spl_box)
		_spl_frame.value_changed.connect(func(v: float) -> void: _apply_splines(&"start_frame", v))
		_spl_info = _label("")
		_spl_box.add_child(_spl_info)

	_reload_types()
	Editor.selection_changed.connect(_sync)
	Editor.history.changed.connect(_sync)
	Editor.race_replaced.connect(_reload_types)
	_sync()

func _exit_tree() -> void:
	for pair in [[Editor.selection_changed, _sync], [Editor.history.changed, _sync], [Editor.race_replaced, _reload_types]]:
		if pair[0].is_connected(pair[1]):
			pair[0].disconnect(pair[1])

func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l

func _spin(label: String, tip: String, lo: float, hi: float, step: float, parent: Control) -> SpinBox:
	parent.add_child(_label(label))
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.tooltip_text = tip
	sb.custom_minimum_size.x = 90
	parent.add_child(sb)
	return sb

func _reload_types() -> void:
	_types = PropLibrary.types_for(Editor.race.info)
	_sync()

# ------------------------------------------------------- selection

func _sync() -> void:
	var props: Array[PropData] = []
	var splines: Array[PropSplineData] = []
	if _show_props:
		props = PropActions.selected()
	if _show_splines:
		splines = PropActions.selected_splines()
	if _sel_box != null:
		_sel_box.visible = not props.is_empty()
	if _spl_box != null:
		_spl_box.visible = not splines.is_empty()
	if _separator != null:
		_separator.visible = not props.is_empty() or not splines.is_empty()
	_building = true
	if not props.is_empty():
		_heading.set_value_no_signal(snappedf(props[0].heading, 0.01))
		_cpv.set_value_no_signal(props[0].cpv_index)
		_frame.set_value_no_signal(props[0].start_frame)
	if not splines.is_empty():
		var sp := splines[0]
		_fill_spline_types(sp.type_name)
		_spl_spacing.set_value_no_signal(sp.spacing)
		_spl_curved.set_pressed_no_signal(sp.curved)
		_spl_cpv.set_value_no_signal(sp.cpv_index)
		_spl_frame.set_value_no_signal(sp.start_frame)
		var count := sp.placements().size()
		_spl_info.text = "%d props, %.0f m%s" % [count, sp.length(), "  (capped)" if count >= PropSplineData.MAX_PROPS else ""]
	_building = false

## The prop list of the selected-spline dropdown: the library, plus the spline's own type when it is not in it.
func _fill_spline_types(current: String) -> void:
	_spl_type.clear()
	_spl_type_names.clear()
	var at := -1
	for t in _types:
		_spl_type.add_item(t.display_name())
		_spl_type.set_item_tooltip(_spl_type.item_count - 1, t.tooltip())
		_spl_type_names.append(t.type_name)
		if t.type_name == current:
			at = _spl_type.item_count - 1
	if at < 0:
		_spl_type.add_item(current.trim_prefix("s_prop_race_").trim_prefix("s_prop_") if current != "" else "(none)")
		_spl_type_names.append(current)
		at = _spl_type.item_count - 1
	_spl_type.select(at)

func _on_spl_type(i: int) -> void:
	if i >= 0 and i < _spl_type_names.size():
		_apply_splines(&"type_name", _spl_type_names[i])

func _apply_props(property: StringName, value: Variant) -> void:
	if _building:
		return
	var sel := PropActions.selected()
	if sel.is_empty():
		return
	if sel.size() > 1:
		Editor.history.begin_group("Set %s" % property)
	for p in sel:
		Editor.history.execute(SetPropertyCommand.new(p, property, value))
	if sel.size() > 1:
		Editor.history.end_group()
	Editor.race.touch()

func _apply_splines(property: StringName, value: Variant) -> void:
	if _building:
		return
	var sel := PropActions.selected_splines()
	if sel.is_empty():
		return
	if sel.size() > 1:
		Editor.history.begin_group("Set %s" % property)
	for sp in sel:
		Editor.history.execute(SetPropertyCommand.new(sp, property, value))
	if sel.size() > 1:
		Editor.history.end_group()
	Editor.race.touch()
