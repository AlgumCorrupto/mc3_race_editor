class_name TriggerGraphView
extends Control
## The drawing part of the Trigger graph (TriggerGraphPanel owns the toolbar around it).
##
##   left column   every trigger. Timed triggers first, sorted by their timer, each with a bar on a shared time axis
##                 (so "what fires when" reads off the screen); then the trigger lines.
##   right column  what they start: the controlled ambients (noting whether a trigger starts them),
##                 then every other `Event` line the editor cannot resolve (kept raw), then ambients that are named
##                 but do not exist.
##   curves        one per `Event` line of a trigger.
##
## Mouse:  click a card = select it (Ctrl / Shift toggles, double click = camera goes there if it has a place).
##         Drag from the dot on a trigger to an ambient (or from an ambient to a trigger) = connect them.
##         Click the x on a curve / on an "other event" card (or right click either) = remove that event at once.
##         Click a curve = select that link, Del = remove it. Click an "other event" card = select that event, Del = remove it. Del on a selected ambient / trigger deletes it (and its links). Wheel = scroll.
## Everything is written through TriggerLinks / Editor.history, so every edit is one undo step.

signal link_selection_changed
signal focus_requested(item: Object)

const ROW_H := 28.0
const PAD := 8.0
const PORT_R := 5.0
const PORT_HIT := 10.0
const LINK_HIT := 8.0
const X_HIT := 9.0 ## radius of the little x that removes one event
const CURVE_STEPS := 20

const COL_TIMER := MonokaiTheme.BLUE
const COL_LINE := MonokaiTheme.ORANGE ## RaceRenderer.COL_TRIGGER
const COL_AMBIENT := MonokaiTheme.MAGENTA ## RaceRenderer.COL_AMBIENT
const COL_OTHER := MonokaiTheme.CYAN
const COL_BAD := MonokaiTheme.RED
const COL_WARN := MonokaiTheme.ORANGE
const COL_SEL := MonokaiTheme.YELLOW

const K_HEADER := &"header"
const K_TRIGGER := &"trigger"
const K_AMBIENT := &"ambient"
const K_OTHER := &"other"
const K_MISSING := &"missing"

## One drawn row. `y` is in content coordinates (before scrolling); side 0 = left column, 1 = right column.
class Row:
	extends RefCounted
	var kind: StringName = &"header"
	var side: int = 0
	var y: float = 0.0
	var item: Object ## TriggerData / ControlledAmbient (null for headers and missing ambients)
	var event: EventData ## OTHER rows: the event line
	var index: int = -1 ## AMBIENT / MISSING rows: the ambient number
	var text: String = ""
	var sub: String = ""
	var tag: String = ""
	var tag_color := Color.WHITE
	var color := Color.WHITE
	var value: float = 0.0 ## timer rows: the timer
	var count: int = 0 ## trigger rows: number of events, ambient rows: number of triggers
	var axis := false ## header of the timed triggers: draws the time axis

## Show only the selected triggers / ambients and what they are connected to.
var only_selected := false:
	set(v):
		only_selected = v
		mark_dirty()

var _rows: Array[Row] = []
var _row_of_trigger: Dictionary = {} ## TriggerData -> Row
var _row_of_ambient: Dictionary = {} ## ControlledAmbient -> Row
var _row_of_missing: Dictionary = {} ## int -> Row
var _row_of_event: Dictionary = {} ## EventData -> Row (OTHER rows)
var _links: Array[Dictionary] = [] ## filled by _draw: { "t": TriggerData, "e": EventData, "pts": PackedVector2Array, "to": Row, "mid": Vector2, "badge": bool }
var _sel_link: Dictionary = {} ## { "t", "e" } or {}
var _hover: Row = null
var _hover_link: EventData = null ## the event whose curve is under the mouse
var _drag_from: Row = null
var _drag_pos := Vector2.ZERO
var _scroll := 0.0
var _content_h := 0.0
var _max_timer := 1.0
var _dirty := true
var _font: Font
var _fs := 14

func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	custom_minimum_size = Vector2(320, 120)
	mouse_exited.connect(func() -> void:
		if _hover != null or _hover_link != null:
			_hover = null
			_hover_link = null
			queue_redraw())
	resized.connect(queue_redraw)
	Editor.race_replaced.connect(_on_race_replaced)
	Editor.history.changed.connect(mark_dirty)
	Editor.selection_changed.connect(mark_dirty)
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			mark_dirty())

func mark_dirty() -> void:
	_dirty = true
	queue_redraw()

func _on_race_replaced() -> void:
	_sel_link = {}
	_scroll = 0.0
	_drag_from = null
	mark_dirty()

# ------------------------------------------------------------------- link selection (used by the panel)

func has_selected_link() -> bool:
	return not _sel_link.is_empty()

## The event line of the selected link / "other event" card, or null.
func selected_event() -> EventData:
	return _sel_link.get("e", null) if not _sel_link.is_empty() else null

## Del in the graph: the selected link / other event, else the selected ambients, trams and triggers
## (a connected one too: its links go with it). True if anything was deleted.
func delete_selected() -> bool:
	if unlink_selected():
		return true
	var done := false
	if AmbientActions.delete_selected():
		done = true
	if TrainActions.delete_selected():
		done = true
	var trig: Array[TriggerData] = []
	for it in Editor.selection:
		if it is TriggerData:
			trig.append(it)
	if not trig.is_empty():
		Editor.history.begin_group("Delete triggers" if trig.size() > 1 else "Delete trigger")
		for t in trig:
			TriggerLinks.delete_trigger(t)
		Editor.history.end_group()
		Editor.clear_selection()
		done = true
	if done:
		mark_dirty()
	return done

func unlink_selected() -> bool:
	if _sel_link.is_empty():
		return false
	var t: TriggerData = _sel_link["t"]
	var e: EventData = _sel_link["e"]
	_sel_link = {}
	TriggerLinks.unlink(t, e)
	link_selection_changed.emit()
	mark_dirty()
	return true

## Remove one event line right away (ONE undo step), whatever is selected.
func remove_event(t: TriggerData, e: EventData) -> void:
	if not _sel_link.is_empty() and _sel_link["e"] == e:
		_sel_link = {}
		link_selection_changed.emit()
	if t.events.has(e):
		TriggerLinks.unlink(t, e)
		Editor.notify("Removed an event of %s." % TriggerLinks.label(t))
	mark_dirty()

## The event whose x (on a curve, or on an "other event" card) is under `pos`, as { "t", "e" }, else {}.
func _x_hit(pos: Vector2) -> Dictionary:
	for r in _rows:
		if r.kind == K_OTHER and r.event != null and _x_center(r).distance_to(pos) <= X_HIT:
			return {"t": r.item, "e": r.event}
	for l in _links:
		if l["badge"] and (l["mid"] as Vector2).distance_to(pos) <= X_HIT:
			return {"t": l["t"], "e": l["e"]}
	return {}

func _x_center(r: Row) -> Vector2:
	var rc := _row_rect(r)
	return Vector2(rc.end.x - 14.0, rc.position.y + rc.size.y * 0.5)

func _draw_x(c: Vector2, strong: bool) -> void:
	draw_circle(c, 7.0, Color(MonokaiTheme.CRUST, 0.92))
	draw_arc(c, 7.0, 0.0, TAU, 16, Color(COL_BAD, 0.95 if strong else 0.6), 1.2, true)
	var d := 2.6
	draw_line(c + Vector2(-d, -d), c + Vector2(d, d), COL_BAD, 1.6)
	draw_line(c + Vector2(-d, d), c + Vector2(d, -d), COL_BAD, 1.6)

# ------------------------------------------------------------------- model

func _rebuild() -> void:
	_dirty = false
	_rows.clear()
	_row_of_trigger.clear()
	_row_of_ambient.clear()
	_row_of_missing.clear()
	_row_of_event.clear()
	var race := Editor.race
	var all := TriggerLinks.all_triggers(race)

	# Which triggers / ambients are shown.
	var filter := false
	var keep_t := {}
	var keep_a := {}
	if only_selected:
		for it in Editor.selection:
			if it is TriggerData:
				filter = true
				keep_t[it] = true
				for a in TriggerLinks.ambients_of(it as TriggerData, race):
					keep_a[a] = true
			elif it is ControlledAmbient:
				filter = true
				keep_a[it] = true
				for t in TriggerLinks.triggers_for(it as ControlledAmbient, race):
					keep_t[t] = true

	# How many triggers start each ambient.
	var starts := {}
	for t in all:
		for a in TriggerLinks.ambients_of(t, race):
			starts[a] = int(starts.get(a, 0)) + 1

	_max_timer = 0.0
	for t in race.timer_triggers:
		_max_timer = maxf(_max_timer, t.timer)
	if _max_timer <= 0.0:
		_max_timer = 1.0

	var timers: Array[TriggerData] = []
	var lines: Array[TriggerData] = []
	for t in all:
		if filter and not keep_t.has(t):
			continue
		if t.kind == TriggerData.Kind.TIMER:
			timers.append(t)
		else:
			lines.append(t)

	# ---- left column
	var y := 0.0
	var h := _push(0, K_HEADER, y)
	h.text = "Timed triggers (%d)" % timers.size()
	h.axis = true
	y += ROW_H
	for t in timers:
		var r := _push(0, K_TRIGGER, y)
		r.item = t
		r.text = TriggerLinks.label(t, race)
		r.value = t.timer
		r.count = t.events.size()
		r.color = COL_TIMER
		_row_of_trigger[t] = r
		y += ROW_H
	y += 6.0
	h = _push(0, K_HEADER, y)
	h.text = "Trigger lines (%d)" % lines.size()
	y += ROW_H
	for t in lines:
		var r := _push(0, K_TRIGGER, y)
		r.item = t
		r.text = TriggerLinks.label(t, race)
		r.count = t.events.size()
		r.color = COL_LINE
		r.sub = "P%d O%d%s" % [
			TriggerActions.trigger_by_get(t, TriggerActions.KEY_PLAYER),
			TriggerActions.trigger_by_get(t, TriggerActions.KEY_OPPONENT),
			"  rand %s" % _num(t.randomness) if not is_equal_approx(t.randomness, 1.0) else ""]
		_row_of_trigger[t] = r
		y += ROW_H
	var left_end := y

	# ---- right column
	y = 0.0
	var shown_ambients := 0
	for i in race.ambients.size():
		if not (filter and not keep_a.has(race.ambients[i])):
			shown_ambients += 1
	h = _push(1, K_HEADER, y)
	h.text = "Controlled ambients (%d)" % shown_ambients
	y += ROW_H
	for i in race.ambients.size():
		var a := race.ambients[i]
		if filter and not keep_a.has(a):
			continue
		var r := _push(1, K_AMBIENT, y)
		r.item = a
		r.index = i
		r.text = "Ambient %d  %s" % [i, a.vehicle]
		r.count = int(starts.get(a, 0))
		r.color = COL_AMBIENT
		if r.count > 0:
			r.tag = "started by a trigger"
			r.tag_color = COL_AMBIENT
		else:
			r.tag = "runs from the start"
			r.tag_color = Color(1, 1, 1, 0.4)
		_row_of_ambient[a] = r
		y += ROW_H

	# Events that are not an ambient start, and ambients that are named but missing.
	var others: Array[Row] = []
	var missing: Array[Row] = []
	for t in all:
		if filter and not keep_t.has(t):
			continue
		for e in t.events:
			var idx := TriggerLinks.ambient_index(e)
			if e.type_id == TriggerLinks.EVENT_AMBIENT and idx >= 0:
				if idx >= race.ambients.size() and not _row_of_missing.has(idx):
					var m := Row.new()
					m.kind = K_MISSING
					m.side = 1
					m.index = idx
					m.text = "Ambient %d  (does not exist)" % idx
					m.color = COL_BAD
					_row_of_missing[idx] = m
					missing.append(m)
				continue
			var o := Row.new()
			o.kind = K_OTHER
			o.side = 1
			o.item = t
			o.event = e
			o.text = TriggerLinks.raw_text(e)
			o.sub = "from %s" % TriggerLinks.label(t, race)
			o.color = COL_OTHER
			_row_of_event[e] = o
			others.append(o)
	if not others.is_empty():
		y += 6.0
		h = _push(1, K_HEADER, y)
		h.text = "Other events (%d)  - not resolved by the editor" % others.size()
		y += ROW_H
		for o in others:
			o.y = y
			_rows.append(o)
			y += ROW_H
	if not missing.is_empty():
		y += 6.0
		h = _push(1, K_HEADER, y)
		h.text = "Missing targets (%d)" % missing.size()
		y += ROW_H
		for m in missing:
			m.y = y
			_rows.append(m)
			y += ROW_H

	_content_h = maxf(left_end, y) + PAD
	_clamp_scroll()
	if _hover != null and not _rows.has(_hover):
		_hover = null
	if _drag_from != null and not _rows.has(_drag_from):
		_drag_from = null
	if not _sel_link.is_empty():
		var t: TriggerData = _sel_link["t"]
		if not _row_of_trigger.has(t) or not t.events.has(_sel_link["e"]):
			_sel_link = {}
			link_selection_changed.emit()

func _push(side: int, kind: StringName, y: float) -> Row:
	var r := Row.new()
	r.side = side
	r.kind = kind
	r.y = y
	_rows.append(r)
	return r

func _clamp_scroll() -> void:
	_scroll = clampf(_scroll, 0.0, maxf(0.0, _content_h - size.y))

# ------------------------------------------------------------------- geometry

func _left_x0() -> float:
	return PAD

func _left_x1() -> float:
	return PAD + clampf(size.x * 0.52, 260.0, 560.0)

func _right_x1() -> float:
	return maxf(size.x - PAD - 6.0, _right_x0() + 120.0)

func _right_x0() -> float:
	return maxf(_left_x1() + 90.0, size.x - PAD - 6.0 - clampf(size.x * 0.32, 200.0, 380.0))

func _row_rect(r: Row) -> Rect2:
	var x0 := _left_x0() if r.side == 0 else _right_x0()
	var x1 := _left_x1() if r.side == 0 else _right_x1()
	return Rect2(x0, r.y - _scroll + 2.0, x1 - x0, ROW_H - 4.0)

func _port(r: Row) -> Vector2:
	var rc := _row_rect(r)
	return Vector2(rc.end.x if r.side == 0 else rc.position.x, rc.position.y + rc.size.y * 0.5)

func _has_port(r: Row) -> bool:
	return r.kind != K_HEADER

## Rows you can start a connection from.
func _can_start(r: Row) -> bool:
	return r.kind == K_TRIGGER or r.kind == K_AMBIENT

func _row_at(pos: Vector2) -> Row:
	for r in _rows:
		if r.kind != K_HEADER and _row_rect(r).has_point(pos):
			return r
	return null

func _port_row_at(pos: Vector2) -> Row:
	for r in _rows:
		if _can_start(r) and _port(r).distance_to(pos) <= PORT_HIT:
			return r
	return null

func _target_row(e: EventData) -> Row:
	var idx := TriggerLinks.ambient_index(e)
	if e.type_id == TriggerLinks.EVENT_AMBIENT and idx >= 0:
		if idx < Editor.race.ambients.size():
			return _row_of_ambient.get(Editor.race.ambients[idx])
		return _row_of_missing.get(idx)
	return _row_of_event.get(e)

func _curve(a: Vector2, b: Vector2) -> PackedVector2Array:
	var dx := maxf(40.0, absf(b.x - a.x) * 0.5)
	var c1 := a + Vector2(dx, 0.0)
	var c2 := b - Vector2(dx, 0.0)
	var pts := PackedVector2Array()
	for i in range(CURVE_STEPS + 1):
		pts.append(a.bezier_interpolate(c1, c2, b, float(i) / CURVE_STEPS))
	return pts

func _link_at(pos: Vector2) -> Dictionary:
	var best := {}
	var best_d := LINK_HIT
	for l in _links:
		var pts: PackedVector2Array = l["pts"]
		for i in range(1, pts.size()):
			var d := pos.distance_to(Geometry2D.get_closest_point_to_segment(pos, pts[i - 1], pts[i]))
			if d < best_d:
				best_d = d
				best = l
	return best

# ------------------------------------------------------------------- drawing

func _draw() -> void:
	if _dirty:
		_rebuild()
	_clamp_scroll()
	_font = get_theme_default_font()
	_fs = get_theme_default_font_size()
	var text_col := get_theme_color("font_color", "Label")
	draw_rect(Rect2(Vector2.ZERO, size), MonokaiTheme.MANTLE)

	var any_trigger := false
	for r in _rows:
		if r.kind == K_TRIGGER or r.kind == K_AMBIENT:
			any_trigger = true
			break
	if not any_trigger:
		_draw_centered("Nothing to show yet.\nAdd a timer above, or place a trigger line / controlled ambient with the Scripted Events tool (key 5).", text_col)
		return

	_draw_links()
	for r in _rows:
		var rc := _row_rect(r)
		if rc.end.y < 0.0 or rc.position.y > size.y:
			continue
		match r.kind:
			K_HEADER:
				_draw_header(r, rc, text_col)
			K_TRIGGER:
				_draw_trigger(r, rc, text_col)
			K_AMBIENT:
				_draw_ambient(r, rc, text_col)
			K_OTHER:
				_draw_other(r, rc, text_col)
			K_MISSING:
				_draw_missing(r, rc, text_col)
	_draw_drag()
	if _content_h > size.y:
		var th := maxf(24.0, size.y * size.y / _content_h)
		var ty := (size.y - th) * (_scroll / maxf(1.0, _content_h - size.y))
		draw_rect(Rect2(size.x - 4.0, ty, 3.0, th), Color(1, 1, 1, 0.25))

func _draw_centered(text: String, col: Color) -> void:
	var lines := text.split("\n")
	var y := size.y * 0.5 - lines.size() * (_fs + 6) * 0.5
	for l in lines:
		var w := _font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x
		draw_string(_font, Vector2((size.x - w) * 0.5, y + _fs), l, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, Color(col, 0.6))
		y += _fs + 6

func _draw_links() -> void:
	_links.clear()
	var any_focus := not Editor.selection.is_empty() or _hover != null
	for r in _rows:
		if r.kind != K_TRIGGER:
			continue
		var t: TriggerData = r.item
		var a := _port(r)
		for e in t.events:
			var to := _target_row(e)
			if to == null:
				continue
			var b := _port(to)
			var pts := _curve(a, b)
			var is_sel: bool = not _sel_link.is_empty() and _sel_link["e"] == e
			var hot := Editor.is_selected(t) or (to.item != null and Editor.is_selected(to.item)) or _hover == r or _hover == to
			var badge: bool = hot or is_sel or _hover_link == e
			var mid := pts[pts.size() / 2]
			_links.append({"t": t, "e": e, "pts": pts, "to": to, "mid": mid, "badge": badge})
			var col := r.color
			var width := 1.6
			if to.kind == K_MISSING:
				col = COL_BAD
			if is_sel:
				col = COL_SEL
				width = 3.0
			elif hot:
				width = 2.4
			var alpha := 0.9 if (hot or is_sel) else (0.28 if any_focus else 0.65)
			draw_polyline(pts, Color(col, alpha), width, true)
			# arrow head at the target end
			var d := (b - pts[pts.size() - 2]).normalized()
			var n := Vector2(-d.y, d.x)
			draw_colored_polygon(PackedVector2Array([b - d * 1.0, b - d * 9.0 + n * 4.0, b - d * 9.0 - n * 4.0]), Color(col, alpha))
			if badge and mid.y > 0.0 and mid.y < size.y:
				_draw_x(mid, is_sel or _hover_link == e)

func _draw_card(r: Row, rc: Rect2) -> void:
	var selected := r.item != null and Editor.is_selected(r.item)
	var hover := _hover == r
	var drop := _drag_from != null and _drop_ok(_drag_from, r)
	draw_rect(rc, Color(r.color, 0.22 if hover or drop else 0.11))
	var border := COL_SEL if selected or (drop and hover) else Color(r.color, 0.55)
	draw_rect(rc, border, false, 2.0 if selected or (drop and hover) else 1.0)
	var p := _port(r)
	draw_circle(p, PORT_R + (2.0 if (hover or drop) else 0.0), r.color)
	draw_arc(p, PORT_R + 2.0, 0.0, TAU, 16, Color(MonokaiTheme.CRUST, 0.8), 1.0)

func _draw_header(r: Row, rc: Rect2, text_col: Color) -> void:
	var x := rc.position.x
	draw_string(_font, Vector2(x, rc.position.y + rc.size.y * 0.5 + _fs * 0.35), r.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, Color(text_col, 0.6))
	if r.axis:
		# Time axis over the bars of the timed triggers: 0, half, max.
		var b0 := _bar_x0()
		var b1 := _bar_x1()
		for k in range(3):
			var f := k * 0.5
			var tx := lerpf(b0, b1, f)
			draw_line(Vector2(tx, rc.end.y - 7.0), Vector2(tx, rc.end.y - 1.0), Color(COL_TIMER, 0.7), 1.0)
			var s := _num(_max_timer * f)
			var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 2).x
			var sx := clampf(tx - w * 0.5, b0 - 4.0, b1 - w + 4.0)
			draw_string(_font, Vector2(sx, rc.end.y - 9.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 2, Color(COL_TIMER, 0.8))

func _bar_x0() -> float:
	return _left_x0() + 98.0

func _bar_x1() -> float:
	return _left_x1() - 92.0

func _draw_trigger(r: Row, rc: Rect2, text_col: Color) -> void:
	_draw_card(r, rc)
	var cy := rc.position.y + rc.size.y * 0.5
	var base := cy + _fs * 0.35
	var t: TriggerData = r.item
	if t.kind == TriggerData.Kind.TIMER:
		_icon_timer(Vector2(rc.position.x + 13.0, cy), r.color)
	else:
		_icon_line(Vector2(rc.position.x + 13.0, cy), r.color)
	draw_string(_font, Vector2(rc.position.x + 28.0, base), r.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, text_col)
	# right side: event count
	var cnt := "%d ev" % r.count if r.count != 1 else "1 ev"
	var cw := _font.get_string_size(cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 1).x
	var cnt_col := Color(text_col, 0.75) if r.count > 0 else Color(COL_WARN, 0.9)
	if t.kind == TriggerData.Kind.TIMER:
		# bar on the shared axis + the value
		var b0 := _bar_x0()
		var b1 := _bar_x1()
		draw_rect(Rect2(b0, cy - 3.0, b1 - b0, 6.0), Color(1, 1, 1, 0.10))
		var fx := lerpf(b0, b1, clampf(r.value / _max_timer, 0.0, 1.0))
		draw_rect(Rect2(b0, cy - 3.0, fx - b0, 6.0), Color(r.color, 0.55))
		draw_circle(Vector2(fx, cy), 4.5, r.color)
		var v := _num(r.value)
		var vw := _font.get_string_size(v, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x
		draw_string(_font, Vector2(rc.end.x - 10.0 - vw, base), v, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, r.color)
		draw_string(_font, Vector2(rc.end.x - 54.0 - cw, base), cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 1, cnt_col)
	else:
		draw_string(_font, Vector2(rc.end.x - 12.0 - cw, base), cnt, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 1, cnt_col)
		var sx := rc.position.x + 100.0
		var room := rc.end.x - 20.0 - cw - sx
		draw_string(_font, Vector2(sx, base), _fit(r.sub, room), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 1, Color(text_col, 0.5))

func _draw_ambient(r: Row, rc: Rect2, text_col: Color) -> void:
	_draw_card(r, rc)
	var cy := rc.position.y + rc.size.y * 0.5
	var base := cy + _fs * 0.35
	_icon_car(Vector2(rc.position.x + 14.0, cy), r.color)
	var tw := _font.get_string_size(r.tag, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 2).x
	var tag_x := rc.end.x - 8.0 - tw
	var room := tag_x - 8.0 - (rc.position.x + 28.0)
	if room < 70.0:
		# narrow: the tag goes, the name stays
		room = rc.end.x - 8.0 - (rc.position.x + 28.0)
		tag_x = INF
	draw_string(_font, Vector2(rc.position.x + 28.0, base), _fit(r.text, room), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, text_col)
	if tag_x < INF:
		draw_string(_font, Vector2(tag_x, base), r.tag, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 2, r.tag_color)

func _draw_other(r: Row, rc: Rect2, text_col: Color) -> void:
	_draw_card(r, rc)
	var cy := rc.position.y + rc.size.y * 0.5
	var base := cy + _fs * 0.35
	var c := Vector2(rc.position.x + 14.0, cy)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(6, 0), c + Vector2(0, 6), c + Vector2(-6, 0)]), r.color)
	var sw := _font.get_string_size(r.sub, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 2).x
	var right := rc.end.x - 28.0 ## room for the x
	var room := right - sw - 8.0 - (rc.position.x + 28.0)
	draw_string(_font, Vector2(rc.position.x + 28.0, base), _fit(r.text, room), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, text_col)
	draw_string(_font, Vector2(right - sw, base), r.sub, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs - 2, Color(text_col, 0.5))
	_draw_x(_x_center(r), _hover == r)

func _draw_missing(r: Row, rc: Rect2, _text_col: Color) -> void:
	_draw_card(r, rc)
	var cy := rc.position.y + rc.size.y * 0.5
	draw_string(_font, Vector2(rc.position.x + 12.0, cy + _fs * 0.35), _fit(r.text, rc.size.x - 20.0), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs, COL_BAD)

func _draw_drag() -> void:
	if _drag_from == null:
		return
	var p := _port(_drag_from)
	var pts := _curve(p, _drag_pos) if _drag_from.side == 0 else _curve(_drag_pos, p)
	draw_polyline(pts, Color(COL_SEL, 0.9), 2.5, true)

# -- little icons (drawn, so no font / texture needed)

func _icon_timer(c: Vector2, col: Color) -> void:
	draw_arc(c, 7.0, 0.0, TAU, 20, col, 1.5, true)
	draw_line(c, c + Vector2(0, -5), col, 1.5)
	draw_line(c, c + Vector2(4, 2), col, 1.5)

func _icon_line(c: Vector2, col: Color) -> void:
	draw_line(c + Vector2(-7, 4), c + Vector2(7, -4), col, 2.0)
	draw_line(c + Vector2(-7, 0), c + Vector2(-7, 7), col, 1.5)
	draw_line(c + Vector2(7, -7), c + Vector2(7, 0), col, 1.5)

func _icon_car(c: Vector2, col: Color) -> void:
	draw_rect(Rect2(c + Vector2(-8, -4), Vector2(16, 7)), col)
	draw_circle(c + Vector2(-4, 4), 2.2, col)
	draw_circle(c + Vector2(4, 4), 2.2, col)

# -- text helpers

func _fit(text: String, max_w: float) -> String:
	if max_w <= 8.0:
		return ""
	if _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x <= max_w:
		return text
	var s := text
	while s.length() > 1 and _font.get_string_size(s + "...", HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x > max_w:
		s = s.left(s.length() - 1)
	return s + "..."

static func _num(v: float) -> String:
	var s := "%.2f" % v
	if s.contains("."):
		s = s.rstrip("0").rstrip(".")
	return s

# ------------------------------------------------------------------- input

func _drop_ok(from: Row, to: Row) -> bool:
	return (from.kind == K_TRIGGER and to.kind == K_AMBIENT) or (from.kind == K_AMBIENT and to.kind == K_TRIGGER)

func _gui_input(event: InputEvent) -> void:
	if _dirty:
		_rebuild()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_scroll -= ROW_H * 2.0
			_clamp_scroll()
			queue_redraw()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_scroll += ROW_H * 2.0
			_clamp_scroll()
			queue_redraw()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press(mb)
			else:
				_release(mb)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_right_click(mb.position)
			accept_event()
	elif event is InputEventMouseMotion:
		_motion((event as InputEventMouseMotion).position)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and (k.keycode == KEY_DELETE or k.keycode == KEY_BACKSPACE):
			if delete_selected():
				accept_event()

func _press(mb: InputEventMouseButton) -> void:
	grab_focus()
	var pos := mb.position
	# 0. the x of an event: remove just that event
	var xh := _x_hit(pos)
	if not xh.is_empty():
		remove_event(xh["t"], xh["e"])
		return
	# 1. a port: start a connection
	var pr := _port_row_at(pos)
	if pr != null:
		_drag_from = pr
		_drag_pos = pos
		queue_redraw()
		return
	# 2. a card: select it
	var r := _row_at(pos)
	if r != null:
		if not _sel_link.is_empty():
			_sel_link = {}
			link_selection_changed.emit()
		if r.item != null:
			Editor.select([r.item], false, mb.ctrl_pressed or mb.shift_pressed)
			if r.kind == K_OTHER and r.event != null:
				# An "other event" card IS one event line: select it, so Del / Unlink removes just that event.
				_sel_link = {"t": r.item, "e": r.event}
				link_selection_changed.emit()
				queue_redraw()
			if mb.double_click and SelectionUtil.position_of(r.item) != null:
				focus_requested.emit(r.item)
		return
	# 3. a curve: select the link
	var l := _link_at(pos)
	if not l.is_empty():
		_sel_link = {"t": l["t"], "e": l["e"]}
		link_selection_changed.emit()
		queue_redraw()
		return
	# 4. empty space
	if not _sel_link.is_empty():
		_sel_link = {}
		link_selection_changed.emit()
		queue_redraw()

## Right click on a curve or on an "other event" card removes that event.
func _right_click(pos: Vector2) -> void:
	var xh := _x_hit(pos)
	if not xh.is_empty():
		remove_event(xh["t"], xh["e"])
		return
	var r := _row_at(pos)
	if r != null and r.kind == K_OTHER and r.event != null:
		remove_event(r.item, r.event)
		return
	var l := _link_at(pos)
	if not l.is_empty():
		remove_event(l["t"], l["e"])

func _release(mb: InputEventMouseButton) -> void:
	if _drag_from == null:
		return
	var from := _drag_from
	_drag_from = null
	var to := _row_at(mb.position)
	if to != null and _drop_ok(from, to):
		var t := (from.item if from.kind == K_TRIGGER else to.item) as TriggerData
		var a := (from.item if from.kind == K_AMBIENT else to.item) as ControlledAmbient
		if t != null and a != null:
			_connect(t, a)
	queue_redraw()

func _connect(t: TriggerData, a: ControlledAmbient) -> void:
	var idx := Editor.race.ambients.find(a)
	if TriggerLinks.is_linked(t, a):
		Editor.notify("%s already starts ambient %d." % [TriggerLinks.label(t), idx])
		return
	var e := TriggerLinks.link(t, a)
	if e == null:
		return
	_sel_link = {"t": t, "e": e}
	link_selection_changed.emit()
	Editor.notify("%s now starts ambient %d." % [TriggerLinks.label(t), idx])

func _motion(pos: Vector2) -> void:
	if _drag_from != null:
		_drag_pos = pos
	var h := _row_at(pos)
	var hl: EventData = null
	if h == null and _drag_from == null:
		var l := _link_at(pos)
		if not l.is_empty():
			hl = l["e"]
	if h != _hover or hl != _hover_link or _drag_from != null:
		_hover = h
		_hover_link = hl
		queue_redraw()

func _get_tooltip(at_position: Vector2) -> String:
	if _dirty:
		_rebuild()
	if not _x_hit(at_position).is_empty():
		return "Remove this event."
	var port := _port_row_at(at_position)
	if port != null:
		return "Drag to %s to connect." % ("an ambient" if port.kind == K_TRIGGER else "a trigger")
	var r := _row_at(at_position)
	if r != null:
		match r.kind:
			K_TRIGGER:
				var t: TriggerData = r.item
				if t.kind == TriggerData.Kind.TIMER:
					return "%s\nTimer %s (unit not confirmed), %d event(s)\nRandomness %s, min %d, max %d" % [r.text, _num(t.timer), t.events.size(), _num(t.randomness), t.min_triggered, t.max_triggered]
				return "%s\nTriggerBy: %s\n%d event(s)\nRandomness %s, min %d, max %d" % [r.text, t.trigger_by.strip_edges(), t.events.size(), _num(t.randomness), t.min_triggered, t.max_triggered]
			K_AMBIENT:
				var a: ControlledAmbient = r.item
				var names: PackedStringArray = PackedStringArray()
				for t2 in TriggerLinks.triggers_for(a):
					names.append(TriggerLinks.label(t2))
				return "%s, speed %s, %d path node(s)\nStarted by: %s" % [r.text, _num(a.speed), a.nodes.size(), ", ".join(names) if not names.is_empty() else "nothing"]
			K_OTHER:
				return "%s\nThe editor does not know what this event type does, so it is kept as it was read.\nClick the x (or right click) to remove this event." % r.text
			K_MISSING:
				return "A trigger starts ambient %d, but the race has only %d ambient(s). Deleting an ambient renumbers the ones after it; reconnect or remove this link." % [r.index, Editor.race.ambients.size()]
	var l := _link_at(at_position)
	if not l.is_empty():
		return "%s -> %s\nClick the x to remove, or click to select and press Del." % [TriggerLinks.label(l["t"]), (l["to"] as Row).text]
	return ""
