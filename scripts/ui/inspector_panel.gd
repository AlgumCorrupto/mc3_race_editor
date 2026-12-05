class_name InspectorPanel
extends VBoxContainer
## View of the selected item's script variables. Opponents are editable (car type, position,
## direction and every other property line of their block, all through the undo history);
## everything else is still a read-only listing.
## TODO: replace the remaining read-only views with editable fields that emit SetPropertyCommand.

var _label: RichTextLabel
var _scroll: ScrollContainer
var _form: VBoxContainer
var _shown: OpponentData ## opponent the form was built for
var _shown_sig := "" ## property-line layout the form was built for
var _car_edit: LineEdit
var _pos_spins: Array[SpinBox] = []
var _dir_spins: Array[SpinBox] = []
var _line_edits: Dictionary = {} ## index in other_lines -> LineEdit (value part)

func _ready() -> void:
	name = "Inspector"
	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_label)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.visible = false
	add_child(_scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_form)
	Editor.selection_changed.connect(_refresh)
	Editor.history.changed.connect(_refresh)
	_refresh()

func _refresh() -> void:
	var sel := Editor.selection
	if sel.size() == 1 and sel[0] is OpponentData:
		_label.visible = false
		_scroll.visible = true
		_show_opponent(sel[0])
		return
	_label.visible = true
	_scroll.visible = false
	_shown = null
	if sel.is_empty():
		_label.text = "[i]Nothing selected[/i]"
		return
	if sel.size() > 1:
		_label.text = "[b]%d items selected[/b]" % sel.size()
		return
	var item: Object = sel[0]
	var t := "[b]%s[/b]\n\n" % SelectionUtil.label_of(item)
	if item is RaceData:
		t += "position: %s\ndirection: %s" % [item.player_position, item.player_direction]
	elif item is AibRoad:
		t += "[color=gray]type[/color]  %s\n[color=gray]position[/color]  %s\n[color=gray]radius[/color]  %.1f\n[color=gray]rails[/color]  %d\n" % [item.type_name(), item.position, item.radius, item.rails.size()]
		if item.has_override():
			t += "[color=gray]override[/color]  ellipse at (%.1f, %.1f)  radii %.1f / %.1f  (file position %.1f, %.1f)\n" % [
				item.override_ellipse.position.x, item.override_ellipse.position.z,
				item.override_ellipse.radius_a, item.override_ellipse.radius_b, item.position.x, item.position.z]
		t += "[color=gray]neighbours[/color]  %s\n" % ", ".join(PackedStringArray(Array(item.neighbors).map(func(i: int) -> String: return str(i))))
	elif item is RouteWaypoint:
		var wo := Editor.route_owner(item)
		var wpos: Variant = item.world_position()
		t += "[color=gray]route[/color]  %s\n[color=gray]road id[/color]  %d\n[color=gray]position[/color]  %s\n" % [RouteView.name_of(wo) if wo != null else "?", item.road_id, str(wpos) if wpos != null else "(unknown road)"]
		t += "[color=gray]flag[/color]  %s\n[color=gray]other values[/color]  %s\n" % [item.flag, " ".join(item.tail)]
		if wo != null:
			t += "[color=gray]leaves to[/color]  %d edge(s)\n" % RouteView.outgoing(wo, item).size()
	elif item is RouteEdge:
		var eo := Editor.route_owner(item)
		if RouteActions.probability_locked(item):
			t += "[color=gray]start edge[/color]  no probability (one per racer)\n[color=gray]shortcut[/color]  %d\n" % item.shortcut
		else:
			t += "[color=gray]probability[/color]  %.3f\n[color=gray]shortcut[/color]  %d\n" % [item.probability, item.shortcut]
		if eo != null and not RouteActions.probability_locked(item):
			var total := 0.0
			for sib in RouteView.outgoing(eo, item.from):
				total += sib.probability
			t += "[color=gray]outgoing total from the same waypoint[/color]  %.3f\n" % total
	else:
		for p in item.get_property_list():
			if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and p["name"] not in ["raw_line", "other_lines"]:
				var v: Variant = item.get(p["name"])
				if v is Array:
					v = "[%d items]" % v.size()
				t += "[color=gray]%s[/color]  %s\n" % [p["name"], str(v)]
	if item is ShortcutData:
		for pair in [["source", item.source_intersection], ["destination", item.destination_intersection]]:
			var rp: Variant = Editor.road_position(pair[1])
			t += "\n[color=gray]%s road %d[/color]  %s" % [pair[0], pair[1], ("at %s" % rp) if rp != null else "(unknown road)"]
	_label.text = t


# --- Opponent form -----------------------------------------------------------------------------

## Property lines of an opponent block that can be edited as "Key value": top level, not part of
## a nested { } block. Returns [{index, key, value, indent}]; block headers are returned as
## {index, key, block = true} so they can be listed read-only.
static func _opponent_lines(o: OpponentData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var depth := 0
	var lines := o.other_lines
	for i in lines.size():
		var raw := lines[i]
		var t := raw.strip_edges()
		if t == "":
			continue
		if t == "{":
			depth += 1
			continue
		if t == "}":
			depth = maxi(0, depth - 1)
			continue
		if depth > 0:
			continue
		var next := lines[i + 1].strip_edges() if i + 1 < lines.size() else ""
		var sp := t.find(" ")
		var tab := t.find("\t")
		var cut := sp if tab == -1 else (tab if sp == -1 else mini(sp, tab))
		var key := t if cut == -1 else t.substr(0, cut)
		var value := "" if cut == -1 else t.substr(cut + 1).strip_edges()
		out.append({
			"index": i, "key": key, "value": value,
			"indent": raw.substr(0, raw.length() - raw.lstrip(" \t").length()),
			"block": next == "{",
		})
	return out

func _show_opponent(o: OpponentData) -> void:
	var props := _opponent_lines(o)
	var keys: PackedStringArray = []
	for p in props:
		keys.append("%d:%s:%s" % [p["index"], p["key"], p["block"]])
	var sig := ",".join(keys)
	if o == _shown and sig == _shown_sig:
		_update_opponent_values(o, props)
		return
	_shown = o
	_shown_sig = sig
	_build_opponent_form(o, props)

func _clear_form() -> void:
	for c in _form.get_children():
		_form.remove_child(c)
		c.queue_free()
	_pos_spins.clear()
	_dir_spins.clear()
	_line_edits.clear()

func _row(label_text: String, control: Control) -> void:
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size.x = 90
	l.modulate = Color(1, 1, 1, 0.65)
	h.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(control)
	_form.add_child(h)

func _heading(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	_form.add_child(l)

func _vec_row(label_text: String, prop: StringName, spins: Array[SpinBox], v: Vector3) -> void:
	var h := HBoxContainer.new()
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in 3:
		var sb := SpinBox.new()
		sb.min_value = -100000.0
		sb.max_value = 100000.0
		sb.step = 0.001
		sb.custom_arrow_step = 1.0
		sb.allow_greater = true
		sb.allow_lesser = true
		sb.select_all_on_focus = true
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.set_value_no_signal(v[c])
		sb.value_changed.connect(_on_vec_changed.bind(prop, c))
		spins.append(sb)
		h.add_child(sb)
	_row(label_text, h)

func _build_opponent_form(o: OpponentData, props: Array[Dictionary]) -> void:
	_clear_form()
	var title := Label.new()
	title.text = SelectionUtil.label_of(o)
	title.add_theme_font_size_override("font_size", 16)
	_form.add_child(title)
	_form.add_child(HSeparator.new())

	_car_edit = LineEdit.new()
	_car_edit.text = o.car_type
	_car_edit.text_submitted.connect(func(t: String) -> void: _commit_car(t))
	_car_edit.focus_exited.connect(func() -> void: _commit_car(_car_edit.text))
	_row("Car type", _car_edit)
	_vec_row("Position", &"position", _pos_spins, o.position)
	_vec_row("Direction", &"direction", _dir_spins, o.direction)

	_form.add_child(HSeparator.new())
	_heading("Other properties")
	var any := false
	for p in props:
		any = true
		if p["block"]:
			var l := Label.new()
			l.text = "%s  { ... }  (kept as is)" % p["key"]
			l.modulate = Color(1, 1, 1, 0.5)
			_form.add_child(l)
			continue
		var h := HBoxContainer.new()
		var le := LineEdit.new()
		le.text = p["value"]
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx: int = p["index"]
		# Guard: a LineEdit that was dropped by a rebuild must not write into the (shifted) lines.
		le.text_submitted.connect(func(t: String) -> void:
			if _line_edits.get(idx) == le: _commit_line(idx, t))
		le.focus_exited.connect(func() -> void:
			if _line_edits.get(idx) == le: _commit_line(idx, le.text))
		_line_edits[idx] = le
		var l := Label.new()
		l.text = p["key"]
		l.custom_minimum_size.x = 90
		l.modulate = Color(1, 1, 1, 0.65)
		l.tooltip_text = p["key"]
		l.clip_text = true
		h.add_child(l)
		h.add_child(le)
		var rm := Button.new()
		rm.text = "x"
		rm.tooltip_text = "Remove this property"
		rm.pressed.connect(func() -> void: _remove_line(idx))
		h.add_child(rm)
		_form.add_child(h)
	if not any:
		var none := Label.new()
		none.text = "(none)"
		none.modulate = Color(1, 1, 1, 0.5)
		_form.add_child(none)

	_form.add_child(HSeparator.new())
	_heading("Add property")
	var add := HBoxContainer.new()
	var key_edit := LineEdit.new()
	key_edit.placeholder_text = "Name (e.g. RubberBand)"
	key_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var val_edit := LineEdit.new()
	val_edit.placeholder_text = "Value"
	val_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var btn := Button.new()
	btn.text = "Add"
	var do_add := func() -> void:
		if _add_line(key_edit.text, val_edit.text):
			key_edit.text = ""
			val_edit.text = ""
	btn.pressed.connect(do_add)
	val_edit.text_submitted.connect(func(_t: String) -> void: do_add.call())
	add.add_child(key_edit)
	add.add_child(val_edit)
	add.add_child(btn)
	_form.add_child(add)

## Refresh the shown values (undo / redo, drags in the viewport) without rebuilding, so a field
## being typed in or scrubbed keeps focus.
func _update_opponent_values(o: OpponentData, props: Array[Dictionary]) -> void:
	if _car_edit != null and not _car_edit.has_focus():
		_car_edit.text = o.car_type
	for c in 3:
		if c < _pos_spins.size() and not _pos_spins[c].get_line_edit().has_focus():
			_pos_spins[c].set_value_no_signal(o.position[c])
		if c < _dir_spins.size() and not _dir_spins[c].get_line_edit().has_focus():
			_dir_spins[c].set_value_no_signal(o.direction[c])
	for p in props:
		var le: LineEdit = _line_edits.get(p["index"])
		if le != null and not le.has_focus():
			le.text = p["value"]

func _on_vec_changed(v: float, prop: StringName, comp: int) -> void:
	if _shown == null:
		return
	var cur: Vector3 = _shown.get(prop)
	if is_equal_approx(cur[comp], v):
		return
	cur[comp] = v
	Editor.history.execute(SetPropertyCommand.new(_shown, prop, cur, "Set opponent %s" % prop))

func _commit_car(text: String) -> void:
	var t := text.strip_edges()
	if _shown == null or t == "" or t == _shown.car_type or t.contains(" "):
		if _car_edit != null and _shown != null:
			_car_edit.text = _shown.car_type
		return
	Editor.history.execute(SetPropertyCommand.new(_shown, &"car_type", t, "Set opponent car type"))

func _format_line(indent: String, key: String, value: String) -> String:
	return "%s%s %s " % [indent, key, value.strip_edges()] # same shape as the game's own lines

func _commit_line(index: int, value: String) -> void:
	if _shown == null or index >= _shown.other_lines.size():
		return
	var props := _opponent_lines(_shown)
	for p in props:
		if p["index"] == index and not p["block"]:
			if value.strip_edges() == p["value"]:
				return
			Editor.history.execute(OpponentLineCommand.new(_shown, OpponentLineCommand.Mode.SET, index,
				_format_line(p["indent"], p["key"], value), "Set opponent %s" % p["key"]))
			return

func _remove_line(index: int) -> void:
	if _shown == null or index >= _shown.other_lines.size():
		return
	Editor.history.execute(OpponentLineCommand.new(_shown, OpponentLineCommand.Mode.REMOVE, index, "",
		"Remove opponent property"))

func _add_line(key: String, value: String) -> bool:
	var k := key.strip_edges()
	if _shown == null or k == "" or k.contains(" ") or k.contains("\t") or k in ["{", "}"]:
		return false
	var indent := "\t"
	var at := _shown.other_lines.size()
	Editor.history.execute(OpponentLineCommand.new(_shown, OpponentLineCommand.Mode.INSERT, at,
		_format_line(indent, k, value), "Add opponent property %s" % k))
	return true
