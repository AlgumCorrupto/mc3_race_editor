class_name LocBrowseDialog
extends ConfirmationDialog
## File > Browse Races (.loc / .locinf): browse the races listed in a city's .loc, import one into the
## editor, or export the open race into that list. Not a file dialog -- the game folder is taken from
## Options > Settings.
##
## Pick a listed race (it fills the fields) or type a new mode / difficulty / name.
##   Import: loads <city>/<mode>/<difficulty>/<name>.rac, with its world settings taken from the
##           city's .locinf (the game reads those, not the .rinf). Double-clicking a race imports it.
##   Export: a race that is already listed (same mode, difficulty and name) is edited in place; any other is
##           appended to the end of the race list in <city>.loc and to the end of <city>.locinf. Exports always
##           go to the open race's city.
## Emits export_requested { mode, difficulty, name, purpose, modifier } and
## import_requested { city, mode, difficulty, name }; Editor.export_to_loc() / import_from_loc() do the work.

signal export_requested(params: Dictionary)
signal import_requested(params: Dictionary)

var _race: RaceData
var _race_dir: String = ""
var _entries: Array[Dictionary] = []

var _city: OptionButton
var _import_btn: Button
var _filter: LineEdit
var _tree: Tree
var _mode: OptionButton
var _difficulty: OptionButton
var _name: LineEdit
var _purpose: LineEdit
var _modifier: LineEdit
var _status: Label
var _target: Label

func _ready() -> void:
	title = "Browse Races (.loc / .locinf)"
	ok_button_text = "Export"
	exclusive = true
	min_size = Vector2i(480, 360)
	_build()
	confirmed.connect(func() -> void: export_requested.emit(_params()))
	_import_btn = add_button("Import", false, "import")
	custom_action.connect(func(action: StringName) -> void:
		if action == &"import":
			_import())

func popup_for(race: RaceData) -> void:
	_race = race
	_race_dir = OverrideFile.race_dir()
	_city.clear()
	for c in Cities.LIST:
		_city.add_item(c[1])
		_city.set_item_metadata(_city.item_count - 1, c[0])
	if race.info.city != "" and _city_idx(race.info.city) < 0:
		_city.add_item(race.info.city)
		_city.set_item_metadata(_city.item_count - 1, race.info.city)
	_city.select(maxi(_city_idx(race.info.city), 0))
	_reload()
	_prefill()
	_refresh()
	popup_centered_clamped(Vector2i(600, 640), 0.9) # never larger than 90% of the window

func _city_idx(city: String) -> int:
	for i in _city.item_count:
		if str(_city.get_item_metadata(i)) == city:
			return i
	return -1

func _city_id() -> String:
	return str(_city.get_item_metadata(_city.selected)) if _city.selected >= 0 else ""

## (Re)read the selected city's .loc.
func _reload() -> void:
	var city := _city_id()
	_entries = LocFile.list_races(_race_dir, city) if _race_dir != "" and city != "" else []
	_fill_choices()
	_filter.text = ""
	_rebuild_tree()

# ------------------------------------------------------------------ layout

func _row(parent: Control, label: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 120
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	parent.add_child(row)

func _build() -> void:
	# Everything sits in a scroll container, so the dialog never grows past the window.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)

	_city = OptionButton.new()
	_city.item_selected.connect(func(_i: int) -> void:
		_reload()
		_refresh())
	_row(box, "City", _city)

	var browse := Label.new()
	browse.text = "Races in the city's .loc (click one to fill the fields, double-click to import it):"
	browse.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	browse.custom_minimum_size.x = 300
	box.add_child(browse)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Filter..."
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(func(_t: String) -> void: _rebuild_tree())
	box.add_child(_filter)
	_tree = Tree.new()
	_tree.columns = 2
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_SINGLE
	_tree.custom_minimum_size = Vector2(300, 140)
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.set_column_expand(0, true)
	_tree.set_column_expand(1, false)
	_tree.set_column_custom_minimum_width(1, 130)
	_tree.item_selected.connect(_on_tree_selected)
	_tree.item_activated.connect(func() -> void:
		if _on_tree_selected_ok():
			_import())
	box.add_child(_tree)

	box.add_child(HSeparator.new())

	_mode = OptionButton.new()
	_mode.item_selected.connect(func(_i: int) -> void: _refresh())
	_row(box, "Mode", _mode)
	_difficulty = OptionButton.new()
	_difficulty.item_selected.connect(func(_i: int) -> void: _refresh())
	_row(box, "Difficulty", _difficulty)
	_name = LineEdit.new()
	_name.placeholder_text = "e.g. circuit_easy01_myrace_race01"
	_name.text_changed.connect(func(_t: String) -> void: _refresh())
	_row(box, "Race name", _name)
	_purpose = LineEdit.new()
	_purpose.placeholder_text = "optional, e.g. SideQuest_Filler / Hookman_Only"
	_row(box, "Purpose", _purpose)
	_modifier = LineEdit.new()
	_modifier.placeholder_text = "optional, e.g. 0.95"
	_row(box, "Difficulty modifier", _modifier)

	_target = Label.new()
	_target.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_target.custom_minimum_size.x = 300
	_target.modulate = Color(1, 1, 1, 0.6)
	box.add_child(_target)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 300
	box.add_child(_status)

# ------------------------------------------------------------------ content

## Mode / difficulty choices: the usual ones plus everything the city's .loc uses.
func _fill_choices() -> void:
	var modes := PackedStringArray(LocFile.DEFAULT_MODES)
	var diffs := PackedStringArray(LocFile.DEFAULT_DIFFICULTIES)
	for e in _entries:
		if not _has_ci(modes, str(e["mode"])):
			modes.append(str(e["mode"]).to_lower())
		if not _has_ci(diffs, str(e["difficulty"])):
			diffs.append(str(e["difficulty"]).to_lower())
	_mode.clear()
	for m in modes:
		_mode.add_item(m)
	_difficulty.clear()
	for d in diffs:
		_difficulty.add_item(d)

static func _has_ci(list: PackedStringArray, value: String) -> bool:
	for s in list:
		if s.to_lower() == value.to_lower():
			return true
	return false

func _select_text(ob: OptionButton, value: String) -> void:
	for i in ob.item_count:
		if ob.get_item_text(i).to_lower() == value.to_lower():
			ob.select(i)
			return

func _rebuild_tree() -> void:
	_tree.clear()
	var root := _tree.create_item()
	var needle := _filter.text.strip_edges().to_lower()
	var mode_items := {}
	var diff_items := {}
	for e in _entries:
		if needle != "" and not str(e["path"]).to_lower().contains(needle):
			continue
		var mode := str(e["mode"]).to_lower()
		if not mode_items.has(mode):
			var mi := _tree.create_item(root)
			mi.set_text(0, mode)
			mi.set_selectable(0, false)
			mi.set_selectable(1, false)
			mi.set_custom_color(0, MonokaiTheme.BLUE)
			mode_items[mode] = mi
		var dkey := mode + "\\" + str(e["difficulty"]).to_lower()
		if not diff_items.has(dkey):
			var di := _tree.create_item(mode_items[mode])
			di.set_text(0, str(e["difficulty"]).to_lower())
			di.set_selectable(0, false)
			di.set_selectable(1, false)
			di.set_custom_color(0, MonokaiTheme.SUBTEXT)
			diff_items[dkey] = di
		var it := _tree.create_item(diff_items[dkey])
		it.set_text(0, str(e["name"]))
		it.set_text(1, str(e["purpose"]))
		it.set_metadata(0, e)
		if not e["has_info"]:
			it.set_custom_color(0, MonokaiTheme.YELLOW)
			it.set_tooltip_text(0, "Listed in the .loc but has no .locinf block")
	# with a filter, open everything; otherwise keep it compact
	if needle != "":
		for mi in root.get_children():
			mi.collapsed = false
			for di in mi.get_children():
				di.collapsed = false
	else:
		for mi in root.get_children():
			mi.collapsed = true
			for di in mi.get_children():
				di.collapsed = true

func _on_tree_selected() -> void:
	var it := _tree.get_selected()
	if it == null or it.get_metadata(0) == null:
		return
	var e: Dictionary = it.get_metadata(0)
	_select_text(_mode, str(e["mode"]))
	_select_text(_difficulty, str(e["difficulty"]))
	_name.text = str(e["name"])
	_purpose.text = str(e["purpose"])
	_modifier.text = str(e["modifier"])
	_refresh()

## Start from where the race was last exported to (<city>/<mode>/<difficulty>/<name>.rac), else guess.
func _prefill() -> void:
	_purpose.text = ""
	_modifier.text = ""
	var mode := ""
	var diff := "easy"
	var race_name := _slug(_race.display_name())
	var parts := _race.export_path.replace("\\", "/").split("/")
	if parts.size() >= 4 and parts[parts.size() - 4].to_lower() == _race.info.city.to_lower():
		mode = parts[parts.size() - 3]
		diff = parts[parts.size() - 2]
		race_name = parts[parts.size() - 1].get_basename()
	if mode == "":
		mode = _guess_mode()
	_select_text(_mode, mode)
	_select_text(_difficulty, diff)
	_name.text = race_name
	# an existing entry brings its purpose / modifier along
	var e := _find_entry(mode, diff, race_name)
	if not e.is_empty():
		_purpose.text = str(e["purpose"])
		_modifier.text = str(e["modifier"])

func _guess_mode() -> String:
	match _race.mode_id:
		"circuit", "track": return "circuit"
		"unordered": return "unordered"
		"follow": return "follow"
		"frenzy": return "frenzy"
		"paint": return "paint"
		_: return "ordered"

static func _slug(s: String) -> String:
	var out := s.strip_edges().to_lower().replace(" ", "_")
	for bad in ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]:
		out = out.replace(bad, "")
	return out

func _find_entry(mode: String, diff: String, race_name: String) -> Dictionary:
	var want := LocFile.key_of_path(LocFile.race_path(mode, diff, race_name))
	for e in _entries:
		if LocFile.key_of_path(str(e["path"])) == want:
			return e
	return {}

# ------------------------------------------------------------------ state

func _on_tree_selected_ok() -> bool:
	var it := _tree.get_selected()
	return it != null and it.get_metadata(0) != null and not _import_btn.disabled

func _rac_file(city: String, mode: String, diff: String, n: String) -> String:
	if _race_dir == "" or city == "" or mode == "" or diff == "" or n == "":
		return ""
	return LocFile.find_file(LocFile.resolve_dir(_race_dir, [city, mode, diff]), n + ".rac")

func _import() -> void:
	hide()
	var p := _params()
	p["city"] = _city_id()
	import_requested.emit(p)

func _mode_text() -> String:
	return _mode.get_item_text(_mode.selected) if _mode.selected >= 0 else ""

func _difficulty_text() -> String:
	return _difficulty.get_item_text(_difficulty.selected) if _difficulty.selected >= 0 else ""

func _valid_name(n: String) -> bool:
	return n != "" and n.is_valid_filename() and not n.contains(" ")

func _params() -> Dictionary:
	return {
		"mode": _mode_text(),
		"difficulty": _difficulty_text(),
		"name": _name.text.strip_edges(),
		"purpose": _purpose.text.strip_edges(),
		"modifier": _modifier.text.strip_edges(),
	}

## What the export / import will do, and whether they can be done.
func _refresh() -> void:
	var can_export := true
	var msg := ""
	var color := MonokaiTheme.GREEN
	var city := _city_id()
	var n := _name.text.strip_edges()
	var valid := _valid_name(n)
	if _race_dir == "":
		can_export = false
		msg = "The game's race folder (assets/tune/race) was not found. Set the game path in Options > Settings."
		color = MonokaiTheme.RED
	elif city == "" or LocFile.loc_path(_race_dir, city) == "" or LocFile.locinf_path(_race_dir, city) == "":
		can_export = false
		msg = "%s.loc / %s.locinf were not found in the race folder." % [city, city]
		color = MonokaiTheme.RED
	elif not valid:
		can_export = false
		msg = "Enter a race name (no spaces or path characters)."
		color = MonokaiTheme.YELLOW
	elif city != _race.info.city:
		can_export = false
		msg = "Browsing %s. Exports go to the open race's city (%s): select it to export." % [city, _race.info.city]
		color = MonokaiTheme.YELLOW
	else:
		var e := _find_entry(_mode_text(), _difficulty_text(), n)
		if e.is_empty():
			msg = "New race: export appends it to the end of %s.loc and %s.locinf." % [city, city]
		else:
			msg = "%s is already listed: export edits its entry in %s.loc / %s.locinf and overwrites its .rac." % [
				e["path"], city, city]
			color = MonokaiTheme.YELLOW
	var rac := _rac_file(city, _mode_text(), _difficulty_text(), n) if valid else ""
	_target.text = "Export writes %s/%s/%s/%s.rac + .rinf%s" % [city, _mode_text(), _difficulty_text(), n,
		"" if rac != "" else "  (no .rac there yet: nothing to import)"] if valid else ""
	_status.text = msg
	_status.modulate = color
	get_ok_button().disabled = not can_export
	_import_btn.disabled = rac == ""
