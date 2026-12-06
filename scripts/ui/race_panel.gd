class_name RacePanel
extends VBoxContainer
## Race-level properties. The UI for mode-specific properties is generated from
## RaceMode.properties. Every edit goes through SetPropertyCommand, which is
## the proof that the undo/redo pipeline works end to end.

var _mode_opt: OptionButton
var _desc: Label
var _warn: Label ## what does not fit the mode (RaceMode.issues)
var _props_box: VBoxContainer
var _building := false
var _built_mode := ""
var _spins := {}
var _info_opts := {} ## RaceInfo property -> OptionButton

func _ready() -> void:
	name = "Race"
	_add_info_option("City", Cities.LIST, &"city")
	_add_info_option("Time of day", Cities.TIMES, &"time_of_day")
	_add_info_option("Weather", Cities.WEATHERS, &"weather")
	var l := Label.new()
	l.text = "Mode"
	add_child(l)
	_mode_opt = OptionButton.new()
	for m in RaceMode.all():
		_mode_opt.add_item(m.display_name)
	_mode_opt.item_selected.connect(_on_mode_selected)
	add_child(_mode_opt)
	_desc = Label.new()
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc.modulate = Color(1, 1, 1, 0.6)
	add_child(_desc)
	_warn = Label.new()
	_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn.modulate = MonokaiTheme.YELLOW
	add_child(_warn)
	add_child(HSeparator.new())
	_props_box = VBoxContainer.new()
	add_child(_props_box)
	Editor.race_replaced.connect(func() -> void:
		_built_mode = ""
		_refresh())
	Editor.history.changed.connect(_refresh)
	_refresh()

func _add_info_option(label: String, items: Array, prop: StringName) -> void:
	var l := Label.new()
	l.text = label
	add_child(l)
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(it[1])
		ob.set_item_metadata(ob.item_count - 1, it[0])
	ob.item_selected.connect(func(i: int) -> void:
		if not _building:
			Editor.history.execute(SetPropertyCommand.new(Editor.race.info, prop, ob.get_item_metadata(i), "Set " + label)))
	add_child(ob)
	_info_opts[prop] = ob

func _on_mode_selected(idx: int) -> void:
	if _building:
		return
	var m := RaceMode.all()[idx]
	if m.id != Editor.race.mode_id:
		var had_clock := Editor.race.mode().has_clock
		Editor.history.begin_group("Change race mode")
		Editor.history.execute(SetPropertyCommand.new(Editor.race, &"mode_id", m.id))
		# Keep laps valid for the new mode (only circuit and track have a lap count; frenzy is always one lap).
		if not m.has_lap_setting() and Editor.race.laps != 1:
			Editor.history.execute(SetPropertyCommand.new(Editor.race, &"laps", 1))
		elif m.closed_loop and Editor.race.laps < 2 and m.id == "circuit":
			Editor.history.execute(SetPropertyCommand.new(Editor.race, &"laps", 2))
		# RaceStartTime is the clock in frenzy and 0 in every other mode.
		if m.has_clock and Editor.race.start_time <= 0.0:
			Editor.history.execute(SetPropertyCommand.new(Editor.race, &"start_time", RaceMode.DEFAULT_START_TIME, "Set start time"))
		elif had_clock and not m.has_clock and Editor.race.start_time != 0.0:
			Editor.history.execute(SetPropertyCommand.new(Editor.race, &"start_time", 0.0, "Set start time"))
		# A mode without a player start (follow) writes the stock placeholder, not wherever the start was.
		if not m.has_player_start:
			Editor.history.execute(SetPropertyCommand.new(Editor.race, &"player_position", RaceData.FOLLOW_PLAYER_POSITION))
			Editor.history.execute(SetPropertyCommand.new(Editor.race, &"player_direction", RaceData.FOLLOW_PLAYER_DIRECTION))
		Editor.history.end_group()

func _refresh() -> void:
	_building = true
	for prop in _info_opts:
		var ob: OptionButton = _info_opts[prop]
		var value: String = str(Editor.race.info.get(prop))
		var found := false
		for i in ob.item_count:
			if ob.get_item_metadata(i) == value:
				ob.select(i)
				found = true
		if not found: # value not in our known list (e.g. from an imported file): keep it
			ob.add_item(value)
			ob.set_item_metadata(ob.item_count - 1, value)
			ob.select(ob.item_count - 1)
	var mode := Editor.race.mode()
	var all := RaceMode.all()
	for i in all.size():
		if all[i].id == mode.id:
			_mode_opt.select(i)
	_desc.text = mode.description
	_warn.text = "\n".join(mode.issues(Editor.race))
	_warn.visible = _warn.text != ""
	if _built_mode != mode.id:
		_built_mode = mode.id
		_spins.clear()
		for c in _props_box.get_children():
			c.queue_free()
		for p in mode.properties:
			var row := HBoxContainer.new()
			var lab := Label.new()
			lab.text = p["label"]
			lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(lab)
			var sb := SpinBox.new()
			sb.min_value = p["min"]
			sb.max_value = p["max"]
			sb.step = p["step"]
			var prop_name: StringName = p["name"]
			var label_text: String = p["label"]
			var is_float: bool = str(p.get("type", "int")) == "float"
			sb.value_changed.connect(func(v: float) -> void:
				if not _building:
					Editor.history.execute(SetPropertyCommand.new(Editor.race, prop_name, v if is_float else int(v), "Set " + label_text)))
			row.add_child(sb)
			_props_box.add_child(row)
			_spins[prop_name] = sb
	for prop_name in _spins:
		(_spins[prop_name] as SpinBox).set_value_no_signal(Editor.race.get(prop_name))
	_building = false
