class_name RacerEditOptions
extends HBoxContainer
## Row 3 of the Edit tool while a racer (opponent / player start) is selected:
## car type (opponents), heading, and for opponents: cop, non-competitor and the personality
## (UseNitro / UseBurnoutStart). Edits are undoable and apply to every selected opponent;
## scrubbing merges into one step.

## [label, value written after the key]. No "not set" choice: an entry missing from the Personality block
## caused bugs on export, so every opponent always has both entries (OpponentTraits.fill_personality).
const PERSONALITY_CHOICES := [["Default (-1)", "-1"], ["Off (0)", "0"], ["On (1)", "1"]]

var _label: Label
var _car: LineEdit
var _heading: SpinBox
var _cop: CheckBox
var _noncomp: CheckBox
var _nitro: OptionButton
var _burnout: OptionButton
var _building := false

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_label = Label.new()
	add_child(_label)
	var cl := Label.new()
	cl.text = "Car type"
	add_child(cl)
	_car = LineEdit.new()
	_car.custom_minimum_size.x = 160
	_car.text_submitted.connect(_on_car)
	_car.focus_exited.connect(func() -> void: _on_car(_car.text))
	add_child(_car)
	var hl := Label.new()
	hl.text = "Heading"
	add_child(hl)
	_heading = SpinBox.new()
	_heading.min_value = -180.0
	_heading.max_value = 180.0
	_heading.step = 1.0
	_heading.suffix = "°"
	_heading.custom_minimum_size.x = 100
	_heading.value_changed.connect(_on_heading)
	add_child(_heading)
	_cop = CheckBox.new()
	_cop.text = "Cop"
	_cop.tooltip_text = "A police car: its car type is listed in the .rinf's CopCarTypes when you export.\nThe car model is not changed: pick a cop car type in Car type."
	_cop.toggled.connect(_on_cop)
	add_child(_cop)
	_noncomp = CheckBox.new()
	_noncomp.text = "Non-competitor"
	_noncomp.tooltip_text = "Adds a NonCompetitorAi line to the opponent: it does not race for position."
	_noncomp.toggled.connect(_on_noncomp)
	add_child(_noncomp)
	var pl := Label.new()
	pl.text = "Personality"
	add_child(pl)
	_nitro = _personality_option("UseNitro")
	_burnout = _personality_option("UseBurnoutStart")
	add_child(OpponentSettingsButton.new())
	add_child(SnapCheckBox.new())
	set_process(true)

func _selected() -> Array[Object]:
	var out: Array[Object] = []
	for it in Editor.selection:
		if it is OpponentData or it == Editor.race:
			out.append(it)
	return out

func _process(_delta: float) -> void:
	var sel := _selected()
	_building = true
	if sel.is_empty():
		_label.text = "No racer selected."
	else:
		var it: Object = sel[0]
		_label.text = ("Player start:" if it is RaceData else "Opponent %d:" % Editor.race.opponents.find(it)) \
			+ (" (+%d)" % (sel.size() - 1) if sel.size() > 1 else "")
		_car.editable = it is OpponentData
		if not _car.has_focus():
			_car.text = it.car_type if it is OpponentData else "-"
		if not _heading.get_line_edit().has_focus():
			var d: Vector3 = RacerTool.dir_of(it)
			_heading.set_value_no_signal(snappedf(rad_to_deg(atan2(d.z, d.x)), 0.01))
	_heading.editable = not sel.is_empty()
	var opp: OpponentData = (sel[0] as OpponentData) if not sel.is_empty() else null
	_cop.disabled = opp == null
	_noncomp.disabled = opp == null
	_nitro.disabled = opp == null
	_burnout.disabled = opp == null
	_cop.set_pressed_no_signal(opp != null and opp.is_cop)
	_noncomp.set_pressed_no_signal(opp != null and OpponentTraits.is_non_competitor(opp))
	_show_choice(_nitro, OpponentTraits.personality_value(opp, "UseNitro") if opp != null else "")
	_show_choice(_burnout, OpponentTraits.personality_value(opp, "UseBurnoutStart") if opp != null else "")
	_building = false

func _on_car(text: String) -> void:
	if _building:
		return
	for it in _selected():
		if it is OpponentData and it.car_type != text.strip_edges() and text.strip_edges() != "":
			Editor.history.execute(SetPropertyCommand.new(it, &"car_type", text.strip_edges(), "Set car type"))

func _on_heading(v: float) -> void:
	if _building:
		return
	var d := Vector3(cos(deg_to_rad(v)), 0.0, sin(deg_to_rad(v)))
	for it in _selected():
		var prop := &"player_direction" if it is RaceData else &"direction"
		Editor.history.execute(SetPropertyCommand.new(it, prop, d, "Rotate racer"))

func _on_cop(on: bool) -> void:
	if _building:
		return
	_apply_to_opponents(_make_cop.bind(on), "Set cop")

func _on_noncomp(on: bool) -> void:
	if _building:
		return
	_apply_to_opponents(_make_noncomp.bind(on), "Set non-competitor")

func _on_personality(_index: int, key: String, ob: OptionButton) -> void:
	if _building:
		return
	var value: String = str(ob.get_item_metadata(ob.selected))
	_apply_to_opponents(_make_personality.bind(key, value), "Set personality %s" % key)

func _make_cop(o: OpponentData, on: bool) -> EditorCommand:
	if o.is_cop == on:
		return null
	return SetPropertyCommand.new(o, &"is_cop", on, "Set cop")

func _make_noncomp(o: OpponentData, on: bool) -> EditorCommand:
	return OpponentTraits.set_non_competitor(o, on)

func _make_personality(o: OpponentData, key: String, value: String) -> EditorCommand:
	return OpponentTraits.set_personality(o, key, value)

## One undo step: `make` (OpponentData -> EditorCommand or null) for every selected opponent.
func _apply_to_opponents(make: Callable, description: String) -> void:
	var group := CompositeCommand.new()
	group.description = description
	for it in _selected():
		if it is OpponentData:
			var cmd: EditorCommand = make.call(it)
			if cmd != null:
				group.add(cmd)
	if not group.commands.is_empty():
		Editor.history.execute(group)

func _personality_option(key: String) -> OptionButton:
	var ob := OptionButton.new()
	ob.tooltip_text = "%s in the opponent's Personality block" % key
	for c in PERSONALITY_CHOICES:
		ob.add_item("%s: %s" % [key.trim_prefix("Use"), c[0]])
		ob.set_item_metadata(ob.item_count - 1, c[1])
	ob.item_selected.connect(_on_personality.bind(key, ob))
	add_child(ob)
	return ob

## Selects the entry for `value`; a value the list does not know (the game's files may hold others) gets a temporary entry.
func _show_choice(ob: OptionButton, value: String) -> void:
	if value == "":
		value = OpponentTraits.PERSONALITY_DEFAULT # nothing selected (no opponent): show the default
	while ob.item_count > PERSONALITY_CHOICES.size():
		ob.remove_item(ob.item_count - 1)
	for i in ob.item_count:
		if str(ob.get_item_metadata(i)) == value:
			ob.select(i)
			return
	ob.add_item(value)
	ob.set_item_metadata(ob.item_count - 1, value)
	ob.select(ob.item_count - 1)
