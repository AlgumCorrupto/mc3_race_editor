class_name AibRenderer
extends Node3D
## Draws the city traffic network from Editor.aib:
##   lanes      - directed rails; brightness ramps start -> end (direction), closed rails dim
##   road graph - road centres (coloured by type) joined to their neighbour roads
## Roads are selectable (pick proxies exist only while the road graph is shown).
## Selecting a road highlights it and its neighbours.

const ROAD_COLORS := {
	0: Color(0.95, 0.90, 0.40), 1: Color(1.00, 0.60, 0.20), 3: Color(0.70, 0.45, 0.30),
	4: Color(0.45, 0.75, 1.00), 5: Color(0.75, 0.55, 1.00),
}
const COL_EDGE := Color(0.65, 0.75, 0.85, 0.55)
const COL_SEL := Color(1.0, 0.9, 0.1)

var _lanes: MeshInstance3D
var _graph: MeshInstance3D
var _pick_root: Node3D
var _highlight: Node3D
var _mat: StandardMaterial3D
var _applied_overrides: bool = true
var _applied_depth: bool = true

func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.vertex_color_use_as_albedo = true
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.no_depth_test = not Settings.gizmo_depth_test
	_mat.render_priority = 5
	Editor.aib_changed.connect(_rebuild)
	Editor.selection_changed.connect(_rebuild_highlight)
	Settings.changed.connect(_apply_visibility)
	_rebuild()

func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	_lanes = null
	_graph = null
	_pick_root = null
	_highlight = null
	_applied_overrides = Settings.apply_overrides
	_applied_depth = Settings.gizmo_depth_test
	var aib := Editor.aib
	if aib == null:
		return
	_lanes = _lines_instance(_lane_arrays(aib))
	_graph = _lines_instance(_graph_arrays(aib))
	add_child(_lanes)
	add_child(_graph)
	_rebuild_highlight()
	_apply_visibility()

func _apply_visibility() -> void:
	if _lanes == null:
		return
	if _applied_depth != Settings.gizmo_depth_test:
		_applied_depth = Settings.gizmo_depth_test
		_mat.no_depth_test = not _applied_depth
		_rebuild_highlight() # its labels carry their own depth flag
	if _applied_overrides != Settings.apply_overrides:
		_rebuild() # road positions changed
		return
	_lanes.visible = Settings.show_lanes
	_graph.visible = Settings.show_road_graph
	if _highlight != null:
		_highlight.visible = Settings.show_road_graph
	# Pick proxies only while roads are visible, so hidden roads can't be clicked.
	if Settings.show_road_graph and _pick_root == null:
		_build_pick_proxies()
	elif not Settings.show_road_graph and _pick_root != null:
		_pick_root.queue_free()
		_pick_root = null

func _lines_instance(arrays: Array) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	if not (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	mi.mesh = mesh
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _arrays(pos: PackedVector3Array, col: PackedColorArray) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = pos
	a[Mesh.ARRAY_COLOR] = col
	return a

func _lane_arrays(aib: AibData) -> Array:
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var lift := Vector3.UP * 0.4
	for i in aib.rail_from.size():
		var a := aib.rail_from[i]
		var b := aib.rail_to[i]
		if a >= aib.node_pos.size() or b >= aib.node_pos.size():
			continue
		pos.append(aib.node_pos[a] + lift)
		pos.append(aib.node_pos[b] + lift)
		if aib.rail_flags[i] & AibData.FLAG_CLOSED:
			col.append(Color(0.55, 0.55, 0.6, 0.20))
			col.append(Color(0.55, 0.55, 0.6, 0.45))
		else:
			col.append(Color(0.15, 0.85, 0.35, 0.25)) # dim at the start...
			col.append(Color(0.35, 1.00, 0.55, 0.95)) # ...bright where the lane ends
	return _arrays(pos, col)

func _graph_arrays(aib: AibData) -> Array:
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	for r in aib.roads:
		var c: Color = ROAD_COLORS.get(r.road_type, Color.WHITE)
		var p := r.effective_position()
		pos.append_array(PackedVector3Array([p, p + Vector3.UP * 8.0,
			p + Vector3(-3, 1, 0), p + Vector3(3, 1, 0), p + Vector3(0, 1, -3), p + Vector3(0, 1, 3)]))
		col.append_array(PackedColorArray([c, c, c, c, c, c]))
		if r.position.distance_to(p) > 1.0:
			# Faint orange line from the road's file position to where its override puts it.
			pos.append(r.position + Vector3.UP)
			pos.append(p + Vector3.UP)
			col.append(Color(1.0, 0.5, 0.1, 0.25))
			col.append(Color(1.0, 0.5, 0.1, 0.8))
		for j in r.neighbors:
			if j >= aib.roads.size():
				continue
			# Draw each link once; draw one-way links (not mirrored) from their owner.
			if j > r.index or not aib.roads[j].neighbors.has(r.index):
				pos.append(p + Vector3.UP * 1.0)
				pos.append(aib.roads[j].effective_position() + Vector3.UP * 1.0)
				col.append(COL_EDGE)
				col.append(COL_EDGE)
	return _arrays(pos, col)

func _build_pick_proxies() -> void:
	var aib := Editor.aib
	_pick_root = Node3D.new()
	add_child(_pick_root)
	for r in aib.roads:
		var body := StaticBody3D.new()
		body.set_meta("item", r)
		var cs := CollisionShape3D.new()
		var s := SphereShape3D.new()
		s.radius = 5.0
		cs.shape = s
		cs.position = r.effective_position() + Vector3.UP * 3.0
		body.add_child(cs)
		_pick_root.add_child(body)

func _rebuild_highlight() -> void:
	if _highlight != null:
		_highlight.queue_free()
		_highlight = null
	var aib := Editor.aib
	if aib == null:
		return
	var sel: Array[AibRoad] = []
	for it in Editor.selection:
		if it is AibRoad:
			sel.append(it)
	if sel.is_empty():
		return
	var m := ImmediateMesh.new()
	m.surface_begin(Mesh.PRIMITIVE_LINES, _mat)
	_highlight = Node3D.new()
	for r in sel:
		_ring(m, r.effective_position(), maxf(r.radius, 6.0), COL_SEL)
		for j in r.neighbors:
			if j < aib.roads.size():
				var n := aib.roads[j]
				m.surface_set_color(COL_SEL)
				m.surface_add_vertex(r.effective_position() + Vector3.UP)
				m.surface_set_color(Color(COL_SEL, 0.6))
				m.surface_add_vertex(n.effective_position() + Vector3.UP)
				_ring(m, n.effective_position(), 4.0, Color(COL_SEL, 0.6), 12)
		var l := Label3D.new()
		l.text = "%d  %s" % [r.index, r.name]
		l.position = r.effective_position() + Vector3(0, 12, 0)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = not Settings.gizmo_depth_test
		l.fixed_size = true
		l.pixel_size = 0.0007
		l.font_size = 28
		l.modulate = COL_SEL
		_highlight.add_child(l)
	m.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_highlight.add_child(mi)
	add_child(_highlight)
	_highlight.visible = Settings.show_road_graph

func _ring(m: ImmediateMesh, center: Vector3, r: float, c: Color, seg: int = 28) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		m.surface_set_color(c)
		m.surface_add_vertex(center + Vector3(cos(a0), 0.3, sin(a0)) * r)
		m.surface_set_color(c)
		m.surface_add_vertex(center + Vector3(cos(a1), 0.3, sin(a1)) * r)
