class_name NewRaceDialog
extends ConfirmationDialog
## File > New: initial race properties. Emits race_requested with
## { city, mode, laps, time, weather }; Editor.new_race() builds the race.

signal race_requested(params: Dictionary)

var _city: OptionButton
var _mode: OptionButton
var _desc: Label
var _laps: SpinBox
var _laps_row: HBoxContainer
var _time: OptionButton
var _weather: OptionButton
var _warn: Label

func _ready() -> void:
	title = "New Race"
	ok_button_text = "Create"
	exclusive = true
	min_size = Vector2i(440, 0)
	_build()
	confirmed.connect(func() -> void: race_requested.emit(_params()))

func popup_for(current_city: String) -> void:
	_select_meta(_city, current_city)
	_on_mode_changed(_mode.selected)
	_warn.visible = Settings.game_path == ""
	popup_centered_clamped(Vector2i(460, 0), 0.9) # never larger than 90% of the window

func _row(parent: Control, label: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 110
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	parent.add_child(row)
	return row

func _options(items: Array) -> OptionButton:
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(it[1])
		ob.set_item_metadata(ob.item_count - 1, it[0])
	return ob

func _select_meta(ob: OptionButton, value: String) -> void:
	for i in ob.item_count:
		if ob.get_item_metadata(i) == value:
			ob.select(i)
			return

func _build() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)

	_city = _options(Cities.LIST)
	_row(box, "City", _city)

	var modes: Array = []
	for m in RaceMode.all():
		modes.append([m.id, m.display_name])
	_mode = _options(modes)
	_mode.item_selected.connect(_on_mode_changed)
	_row(box, "Mode", _mode)
	_desc = Label.new()
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.custom_minimum_size.x = 400
	_desc.modulate = Color(1, 1, 1, 0.6)
	box.add_child(_desc)

	_laps = SpinBox.new()
	_laps_row = _row(box, "Laps", _laps)

	_time = _options(Cities.TIMES)
	_row(box, "Time of day", _time)
	_weather = _options(Cities.WEATHERS)
	_row(box, "Weather", _weather)

	_warn = Label.new()
	_warn.text = "Game path not set: city data (roads, collision) can't load until you set it in Options > Settings."
	_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn.custom_minimum_size.x = 400
	_warn.modulate = MonokaiTheme.YELLOW
	box.add_child(_warn)

func _on_mode_changed(idx: int) -> void:
	var mode := RaceMode.by_id(str(_mode.get_item_metadata(idx)))
	_desc.text = mode.description
	var laps_prop := {}
	for p in mode.properties:
		if p["name"] == "laps":
			laps_prop = p
	_laps_row.visible = not laps_prop.is_empty()
	if not laps_prop.is_empty():
		_laps.min_value = laps_prop["min"]
		_laps.max_value = laps_prop["max"]
		_laps.step = laps_prop["step"]
		_laps.value = maxf(_laps.value, _laps.min_value) if _laps.value > 1 else 3
	reset_size()

func _params() -> Dictionary:
	var mode := RaceMode.by_id(str(_mode.get_item_metadata(_mode.selected)))
	return {
		"city": _city.get_item_metadata(_city.selected),
		"mode": mode.id,
		"laps": int(_laps.value) if _laps_row.visible else 1,
		"time": _time.get_item_metadata(_time.selected),
		"weather": _weather.get_item_metadata(_weather.selected),
	}
