class_name OpponentSettingsButton
extends Button
## "Settings...": a popup with the opponent block lines that are not the personality: the on / off flags (DisabledAtStart,
## RemoveAtEnd, RespawnCop, AttackPlayersOnly, CopBehave*), InitialSpeed / ThrottleLimit / ModValue and the RubberBand
## block. Applies to every selected opponent, one undo step per edit (OpponentTraits does the line editing).

const FLAG_TIPS := {
	"DisabledAtStart": "The opponent is not there at the start (a trigger or event brings it in).",
	"RemoveAtEnd": "The opponent is removed when the race ends.",
	"RespawnCop": "A cop that comes back after being wrecked.",
	"AttackPlayersOnly": "Attacks only the player (cops).",
	"CopBehaveRam": "Cop behaviour: ram.",
	"CopBehaveNudge": "Cop behaviour: nudge.",
	"CopBehaveBlock": "Cop behaviour: block.",
	"CopBehaveAlongside": "Cop behaviour: drive alongside.",
}

var _popup: PopupPanel
var _flags := {} ## key -> CheckBox
var _numbers := {} ## key -> SpinBox
var _rubber_on: CheckBox
var _rubber := {} ## key -> SpinBox
var _title: Label
var _building := false

func _init() -> void:
	text = "Settings..."
	tooltip_text = "More opponent settings: flags, speed / throttle, rubber band."
	pressed.connect(_open)

func _ready() -> void:
	_popup = PopupPanel.new()
	add_child(_popup)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_popup.add_child(box)
	_title = Label.new()
	box.add_child(_title)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	box.add_child(grid)
	for key in OpponentTraits.SETTING_FLAGS:
		var cb := CheckBox.new()
		cb.text = key
		cb.tooltip_text = FLAG_TIPS.get(key, "")
		cb.toggled.connect(_on_flag.bind(key))
		grid.add_child(cb)
		_flags[key] = cb

	box.add_child(HSeparator.new())
	var ngrid := GridContainer.new()
	ngrid.columns = 2
	box.add_child(ngrid)
	for key in OpponentTraits.SETTING_NUMBERS:
		_numbers[key] = _row(ngrid, key, _on_number.bind(key))

	box.add_child(HSeparator.new())
	_rubber_on = CheckBox.new()
	_rubber_on.text = "Rubber band"
	_rubber_on.tooltip_text = "The AI speeds up when far behind and eases off when far ahead (RubberBand block).\nOn = the usual values of the stock races."
	_rubber_on.toggled.connect(_on_rubber_on)
	box.add_child(_rubber_on)
	var rgrid := GridContainer.new()
	rgrid.columns = 2
	box.add_child(rgrid)
	for key in OpponentTraits.RUBBER_KEYS:
		_rubber[key] = _row(rgrid, key.trim_prefix("RubberBand"), _on_rubber_value.bind(key))
	set_process(true)

func _row(parent: Control, label_text: String, handler: Callable) -> SpinBox:
	var l := Label.new()
	l.text = label_text
	parent.add_child(l)
	var sb := SpinBox.new()
	sb.min_value = 0.0
	sb.max_value = 1000.0
	sb.allow_greater = true
	sb.step = 0.01
	sb.custom_minimum_size.x = 110
	sb.value_changed.connect(handler)
	parent.add_child(sb)
	return sb

func _open() -> void:
	_refresh()
	_popup.popup_centered()

func _process(_delta: float) -> void:
	if _popup != null and _popup.visible:
		_refresh()

func _first() -> OpponentData:
	for it in Editor.selection:
		if it is OpponentData:
			return it
	return null

func _refresh() -> void:
	var o := _first()
	_building = true
	_title.text = "No opponent selected." if o == null else "Opponent %d" % Editor.race.opponents.find(o)
	for key in _flags:
		var cb: CheckBox = _flags[key]
		cb.disabled = o == null
		cb.set_pressed_no_signal(o != null and OpponentTraits.top_value(o, key) == "1")
	for key in _numbers:
		var sb: SpinBox = _numbers[key]
		sb.editable = o != null
		if o != null and not sb.get_line_edit().has_focus():
			sb.set_value_no_signal(float(OpponentTraits.top_value(o, key)))
	var has_rb := o != null and OpponentTraits.has_rubber_band(o)
	_rubber_on.disabled = o == null
	_rubber_on.set_pressed_no_signal(has_rb)
	for key in _rubber:
		var sb: SpinBox = _rubber[key]
		sb.editable = has_rb
		if has_rb and not sb.get_line_edit().has_focus():
			sb.set_value_no_signal(float(OpponentTraits.rubber_value(o, key)))
	_building = false

func _on_flag(on: bool, key: String) -> void:
	if _building:
		return
	var value := "1" if on else "0"
	_apply(func(o: OpponentData) -> EditorCommand: return OpponentTraits.set_top_value(o, key, value), "Set %s" % key)

func _on_number(v: float, key: String) -> void:
	if _building:
		return
	var value := TextUtil.f(v)
	_apply(func(o: OpponentData) -> EditorCommand: return OpponentTraits.set_top_value(o, key, value), "Set %s" % key)

func _on_rubber_on(on: bool) -> void:
	if _building:
		return
	_apply(func(o: OpponentData) -> EditorCommand: return OpponentTraits.set_rubber_band(o, on), "Set rubber band")

func _on_rubber_value(v: float, key: String) -> void:
	if _building:
		return
	var value := TextUtil.f(v)
	_apply(func(o: OpponentData) -> EditorCommand: return OpponentTraits.set_rubber_value(o, key, value), "Set %s" % key)

## One undo step: `make` (OpponentData -> EditorCommand or null) for every selected opponent.
func _apply(make: Callable, description: String) -> void:
	var group := CompositeCommand.new()
	group.description = description
	for it in Editor.selection:
		if it is OpponentData:
			var cmd: EditorCommand = make.call(it)
			if cmd != null:
				group.add(cmd)
	if not group.commands.is_empty():
		Editor.history.execute(group)
