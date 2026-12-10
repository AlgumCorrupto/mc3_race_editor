class_name PropBrowserDialog
extends AcceptDialog
## Prop tool > Type: a popup asset browser. A grid of every prop type, each with a thumbnail of the model turning
## round and its name below it. The Filter field is a fuzzy search (FuzzyMatch): the grid shows the matches, best
## first. Click a prop to pick it (the dialog closes); Enter picks the best match.
##
## Thumbnails are made lazily and only turn while they are on screen: each one is a small SubViewport with a world of
## its own, created when its cell first scrolls into view (a couple per frame, so opening stays instant) and all of
## them are freed when the dialog closes.

signal prop_chosen(type_name: String)

const CELL_W := 128
const THUMB := 112
const NAME_H := 22
const PER_FRAME := 2 ## thumbnails built per frame
const SPIN_SPEED := 1.0 ## radians per second
const COL_PROP := Color(0.35, 0.8, 1.0) ## the colour props have in the 3D view

class _Entry extends RefCounted:
	var type: PropTypeFile
	var cell: Button
	var holder: Control
	var index := 0 ## position in the unfiltered list
	var built := false
	var svc: SubViewportContainer
	var svp: SubViewport
	var pivot: Node3D

var _filter: LineEdit
var _count: Label
var _empty: Label
var _scroll: ScrollContainer
var _flow: HFlowContainer
var _entries: Array[_Entry] = []
var _shown: Array[_Entry] = [] ## the entries that match the filter, in grid order
var _current := ""
var _angle := 0.0
var _mat: StandardMaterial3D

func _ready() -> void:
	title = "Prop browser"
	ok_button_text = "Close"
	min_size = Vector2i(360, 300) # small on purpose: the dialog is clamped to the window, the grid scrolls
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(box)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	box.add_child(top)
	var l := Label.new()
	l.text = "Filter"
	top.add_child(l)
	_filter = LineEdit.new()
	_filter.placeholder_text = "fuzzy search, e.g. \"flr 01\""
	_filter.clear_button_enabled = true
	_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter.text_changed.connect(_apply_filter)
	_filter.text_submitted.connect(func(_t: String) -> void:
		if not _shown.is_empty():
			_choose(_shown[0].type.type_name))
	top.add_child(_filter)
	_count = Label.new()
	_count.modulate = Color(1, 1, 1, 0.65)
	top.add_child(_count)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(CELL_W + 24, 160) # one column, a little height: the rest is the window's
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_scroll)
	_flow = HFlowContainer.new()
	_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_flow.add_theme_constant_override("h_separation", 6)
	_flow.add_theme_constant_override("v_separation", 6)
	_scroll.add_child(_flow)

	_empty = Label.new()
	_empty.text = "No prop matches the filter."
	_empty.modulate = Color(1, 1, 1, 0.6)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.visible = false
	box.add_child(_empty)

	set_process(false)
	visibility_changed.connect(_on_visibility)

## Opens the browser on `types`; the prop `current` is highlighted and scrolled into view.
func popup_for(types: Array[PropTypeFile], current: String) -> void:
	_current = current
	_clear()
	_build(types)
	_filter.text = ""
	_apply_filter("")
	popup_centered_clamped(Vector2i(960, 700), 0.85) # never larger than 85% of the window
	_filter.grab_focus.call_deferred()
	_reveal_current.call_deferred()

func _on_visibility() -> void:
	set_process(visible)
	if not visible:
		_clear() # frees every thumbnail viewport

func _clear() -> void:
	for c in _flow.get_children():
		_flow.remove_child(c)
		c.queue_free()
	_entries.clear()
	_shown.clear()

func _build(types: Array[PropTypeFile]) -> void:
	for i in types.size():
		var e := _Entry.new()
		e.type = types[i]
		e.index = i
		e.cell = _make_cell(e)
		_flow.add_child(e.cell)
		_entries.append(e)

func _make_cell(e: _Entry) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(CELL_W, THUMB + NAME_H + 10)
	b.tooltip_text = e.type.tooltip()
	b.clip_contents = true
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(_choose.bind(e.type.type_name))
	if e.type.type_name == _current:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(COL_PROP, 0.18)
		sb.border_color = COL_PROP
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		b.add_theme_stylebox_override("normal", sb)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 4
	v.offset_right = -4
	v.offset_top = 4
	v.offset_bottom = -4
	v.add_theme_constant_override("separation", 2)
	b.add_child(v)
	e.holder = Control.new()
	e.holder.custom_minimum_size = Vector2(THUMB, THUMB)
	e.holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	e.holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(e.holder)
	var name_l := Label.new()
	name_l.text = e.type.display_name()
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.clip_text = true
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.add_theme_font_size_override("font_size", 11)
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name_l)
	return b

func _choose(type_name: String) -> void:
	prop_chosen.emit(type_name)
	hide()

# ------------------------------------------------------------------ filter

func _apply_filter(text: String) -> void:
	var scored: Array[_Entry] = []
	var scores := {}
	for e in _entries:
		var s := FuzzyMatch.score(text, e.type.type_name)
		if s > FuzzyMatch.NO_MATCH * 0.5:
			scores[e] = s
			scored.append(e)
		e.cell.visible = scores.has(e)
	if text.strip_edges() != "":
		scored.sort_custom(func(a: _Entry, b: _Entry) -> bool:
			if scores[a] != scores[b]:
				return scores[a] > scores[b]
			return a.index < b.index)
	for i in scored.size():
		_flow.move_child(scored[i].cell, i)
	_shown = scored
	_count.text = "%d / %d" % [scored.size(), _entries.size()]
	_empty.visible = scored.is_empty() and not _entries.is_empty()
	_scroll.scroll_vertical = 0

func _reveal_current() -> void:
	await get_tree().process_frame
	for e in _entries:
		if e.type.type_name == _current and e.cell.visible:
			_scroll.ensure_control_visible(e.cell)
			return

# -------------------------------------------------------------- thumbnails

func _process(delta: float) -> void:
	_angle = fmod(_angle + delta * SPIN_SPEED, TAU)
	var view := _scroll.get_global_rect()
	var budget := PER_FRAME
	for e in _shown:
		var on_screen := e.cell.get_global_rect().intersects(view)
		if on_screen:
			if not e.built and budget > 0:
				_make_thumb(e)
				budget -= 1
			if e.svp != null:
				if e.svp.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
					e.svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				e.pivot.rotation.y = _angle
		elif e.svp != null and e.svp.render_target_update_mode != SubViewport.UPDATE_DISABLED:
			e.svp.render_target_update_mode = SubViewport.UPDATE_DISABLED # keeps its last frame, costs nothing

func _material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.albedo_color = COL_PROP
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED # the strip winding of the packs is not trusted (as in the 3D view)
	return _mat

## The turning model of one entry (or a "no model" note when the pack has no geometry).
func _make_thumb(e: _Entry) -> void:
	e.built = true
	var mesh := e.type.get_mesh()
	if mesh == null:
		var l := Label.new()
		l.text = "no model"
		l.modulate = Color(1, 1, 1, 0.5)
		l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		e.holder.add_child(l)
		return
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(THUMB, THUMB)
	svc.size = Vector2(THUMB, THUMB)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var svp := SubViewport.new()
	svp.size = Vector2i(THUMB, THUMB)
	svp.own_world_3d = true
	svp.transparent_bg = true
	svp.msaa_3d = Viewport.MSAA_2X
	svp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(svp)

	var aabb := mesh.get_aabb()
	var radius := maxf(aabb.size.length() * 0.5, 0.05)
	var fix := PropData.model_basis() # the 3D view turns the model by this so its front faces the arrow
	var pivot := Node3D.new()
	svp.add_child(pivot)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if mesh.get_surface_count() == 0 or mesh.surface_get_material(0) == null:
		mi.material_override = _material() # no decoded materials: the plain tint
	mi.transform = Transform3D(fix, -(fix * aabb.get_center())) # centred on the pivot, so it turns about its middle
	pivot.add_child(mi)

	var fov := 35.0
	var dist := radius / sin(deg_to_rad(fov * 0.5)) * 1.08
	var cam := Camera3D.new()
	cam.fov = fov
	cam.near = maxf(dist - radius * 1.5, 0.01)
	cam.far = dist + radius * 3.0
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.55
	cam.environment = env
	cam.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, dist * 0.35, dist * 0.94)).looking_at(Vector3.ZERO, Vector3.UP)
	svp.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40.0, 35.0, 0.0)
	light.light_energy = 1.1
	svp.add_child(light)

	e.holder.add_child(svc)
	e.svc = svc
	e.svp = svp
	e.pivot = pivot
