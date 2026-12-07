class_name PropToolOptions
extends HBoxContainer
## Row 3 of the Prop tool (the tool that CREATES props; moving / rotating / editing is the Edit tool's job).
##  - Place / Spline subtools: the prop type of new props / splines, "Add .pck...", the checkpoint index and start frame given to them;
##  - Spline subtool only: the spacing and curved / linear of new splines;
##  - always: "Snap to bound", and the PropSelectionOptions rows (heading / checkpoint index / start frame of the selected props,
##    prop / spacing / curved / ... of the selected splines) so a fresh prop or spline can be tweaked at once.

var _tool: PropTool
var _type: Button ## opens the prop browser; shows the chosen type
var _browser: PropBrowserDialog
var _types: Array[PropTypeFile] = []
var _dialog: FileDialog

func _init(tool: PropTool) -> void:
	_tool = tool

func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	add_theme_constant_override("separation", 8)
	var spline_mode: bool = _tool.subtool == PropTool.SPLINE
	var places: bool = _tool.subtool == PropTool.PLACE or _tool.subtool == PropTool.SPLINE ## subtools that create props

	if places:
		add_child(_label("Type"))
		_type = Button.new()
		_type.custom_minimum_size.x = 200
		_type.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_type.clip_text = true
		_type.tooltip_text = "The prop new props / new splines use. Click to browse them."
		_type.pressed.connect(_open_browser)
		add_child(_type)
		_browser = PropBrowserDialog.new()
		_browser.prop_chosen.connect(_on_type)
		add_child(_browser)
		var add := Button.new()
		add.text = "Add .pck..."
		add.tooltip_text = "Add a prop pack (e.g. sd_midnight_cloudy_s_prop_race_flare_01x.pck, or a city sd_midnight_cloudy_props.pck with many types) that is not in <game path>/assets/resources/prop."
		add.pressed.connect(_on_add_pressed)
		add_child(add)

	if spline_mode:
		var sp := _spin("Spacing", "Metres between two props along a NEW spline (the selected spline has its own, in the Selected row).", PropSplineData.MIN_SPACING, 500.0, 0.1, self)
		sp.value = _tool.spline_spacing
		sp.suffix = " m"
		sp.value_changed.connect(func(v: float) -> void: _tool.spline_spacing = v)
		var cb := CheckBox.new()
		cb.text = "Curved"
		cb.tooltip_text = "New splines run along a smooth curve through the points (off: straight segments)."
		cb.button_pressed = _tool.spline_curved
		cb.toggled.connect(func(on: bool) -> void: _tool.spline_curved = on)
		add_child(cb)
	if places:
		var ncpv := _spin("CP index", "Checkpoint index new props / splines are tied to (-1 = none). Provisional: the meaning of `cpvindex` is not confirmed.", -1, 999, 1.0, self)
		ncpv.value = _tool.cpv_index
		ncpv.value_changed.connect(func(v: float) -> void: _tool.cpv_index = int(v))
		var nframe := _spin("Start frame", "Start frame of new props / splines (`startframe`).", 0, 9999, 1.0, self)
		nframe.value = _tool.start_frame
		nframe.value_changed.connect(func(v: float) -> void: _tool.start_frame = v)
	add_child(SnapCheckBox.new())

	# --- the selected props / splines (also shown by the Edit tool)
	add_child(PropSelectionOptions.new(true, true, true))

	_dialog = FileDialog.new()
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.filters = PackedStringArray(["*.pck ; Prop packs"])
	_dialog.title = "Add prop pack(s)"
	_dialog.files_selected.connect(_on_files)
	add_child(_dialog)

	_reload_types()
	Editor.race_replaced.connect(_reload_types)
	var ms := Time.get_ticks_msec() - t0
	if ms > 30: # the row is rebuilt on every tool / subtool switch: it must stay instant
		push_warning("Prop tool options took %d ms to build (%d prop packs listed)." % [ms, _types.size()])

func _exit_tree() -> void:
	if Editor.race_replaced.is_connected(_reload_types):
		Editor.race_replaced.disconnect(_reload_types)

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
	if _type == null: # this subtool has no "new prop" type picker; the list is still needed by the selected-spline dropdown
		return
	if _types.is_empty():
		_type.text = "(no prop packs found)"
		_type.tooltip_text = ""
		_type.disabled = true
		_tool.type_name = ""
		return
	_type.disabled = false
	var selected := 0
	for i in _types.size():
		if _types[i].type_name == _tool.type_name:
			selected = i
	_tool.type_name = _types[selected].type_name
	_refresh_type_button()

func _refresh_type_button() -> void:
	for t in _types:
		if t.type_name == _tool.type_name:
			_type.text = t.display_name() + "  ▾"
			_type.tooltip_text = "The prop new props / new splines use. Click to browse them.\n" + t.tooltip()
			return

func _open_browser() -> void:
	if not _types.is_empty():
		_browser.popup_for(_types, _tool.type_name)

func _on_type(type_name: String) -> void:
	_tool.type_name = type_name
	_refresh_type_button()

func _on_add_pressed() -> void:
	var dir := PropLibrary.prop_dir()
	if dir != "":
		_dialog.current_dir = dir
	_dialog.popup_centered_ratio(0.6)

func _on_files(paths: PackedStringArray) -> void:
	var bad := 0
	var last := ""
	for p in paths:
		var t := PropLibrary.add_file(p)
		if t == null:
			bad += 1
		else:
			last = t.type_name
	if last != "":
		_tool.type_name = last
	_reload_types()
	if bad > 0:
		Editor.notify("%d file(s) are not prop packs." % bad)
