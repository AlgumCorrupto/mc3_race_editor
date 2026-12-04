class_name WorldLabel
extends Label
## A text label attached to a point in the 3D world, drawn as a 2D overlay on top of the
## 3D view (so `font_size` is in real pixels and never depends on distance).
##   * follows `world_position` every frame (no rebuild needed when the camera moves);
##   * off-screen (or behind the camera): sticks to the border of the view, `edge_margin`
##     px inside it, towards where the point is (turn `stick_to_edges` off to hide instead);
##   * fades out between `fade_start` and `fade_end` (world units from the camera) and is
##     hidden beyond `fade_end` (`fade_end <= fade_start` turns distance fading off).
##     `fade_axes` picks which axes count towards that distance: Vector3(1, 0, 1) ignores
##     height, so raising the camera doesn't fade the label out.
##
## Usage - add it to anything that is drawn in the viewport that shows the camera, e.g. a
## Node3D inside the SubViewport, or a Control that covers the 3D view:
##     var l := WorldLabel.new("12", Vector3(10, 5, 3), Color.ORANGE, 92)
##     l.fade_start = 1000.0
##     some_node.add_child(l)
## The area it sticks to is the parent Control's size, or the whole viewport when the parent
## is not a Control. `camera` null = the viewport's current 3D camera.

var camera: Camera3D
var world_position := Vector3.ZERO
var color := Color.WHITE ## base colour; its alpha is multiplied by the distance fade
var edge_margin: float = 24.0 ## px between the label box and the view border when stuck to it
var stick_to_edges := true
var fade_start: float = 50.0
var fade_end: float = 150.0
## Per-axis weight of the camera-to-label offset in the fade distance. (1, 1, 1) = true 3D
## distance; (1, 0, 1) = horizontal distance only (the vertical axis is ignored).
var fade_axes := Vector3.ONE

# --- keeping labels apart -------------------------------------------------------------
## Labels that would overlap on screen form a group: it is stacked into a tidy column centred on
## where they were (each keeps its own text), so none covers another. Groups of labels that
## share a parent are laid out together. Positions only depend on the labels' world positions
## and the camera, so nothing jitters.
const GAP := 2.0 ## px between stacked labels
const CELL := 96.0 ## px, bucket size of the overlap search

static var _all: Array[WorldLabel] = []
static var _layout_pending := false
var _desired := Vector2.ZERO ## where the label wants to be (top-left, parent coordinates)
var _rect := Rect2()

func _init(p_text: String = "", p_world_position := Vector3.ZERO, p_color := Color.WHITE, p_font_size: int = 92) -> void:
	text = p_text
	world_position = p_world_position
	color = p_color
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size", p_font_size)
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	add_theme_constant_override("outline_size", maxi(4, p_font_size / 8))
	visible = false # shown by the first _process

func set_font_size(px: int) -> void:
	add_theme_font_size_override("font_size", px)
	add_theme_constant_override("outline_size", maxi(4, px / 8))

func _enter_tree() -> void:
	_all.append(self)

func _exit_tree() -> void:
	_all.erase(self)

func _process(_delta: float) -> void:
	_update()

func _update() -> void:
	var cam := camera if camera != null else get_viewport().get_camera_3d()
	if cam == null or not cam.is_inside_tree():
		visible = false
		return
	var alpha := _distance_alpha(cam)
	if alpha <= 0.01:
		visible = false
		return
	var area := _area_size()
	var view := cam.get_viewport().get_visible_rect().size
	if area.x < 1.0 or area.y < 1.0 or view.x < 1.0 or view.y < 1.0:
		visible = false
		return
	var sz := get_combined_minimum_size()
	size = sz
	var half := sz * 0.5
	var center := area * 0.5
	var lo := Vector2(edge_margin, edge_margin) + half # allowed range of the label's centre
	var hi := (area - Vector2(edge_margin, edge_margin) - half).max(lo)
	var p: Vector2
	if cam.is_position_behind(world_position):
		if not stick_to_edges:
			visible = false
			return
		# Behind the camera: the projection is mirrored, so use the direction in camera space
		# and push the label out to the border along it.
		var local := cam.global_transform.affine_inverse() * world_position
		var dir := Vector2(local.x, -local.y)
		dir = dir.normalized() if dir.length() > 0.001 else Vector2.DOWN
		var reach := (hi - center).max(Vector2.ZERO)
		var tx := reach.x / absf(dir.x) if absf(dir.x) > 0.0001 else INF
		var ty := reach.y / absf(dir.y) if absf(dir.y) > 0.0001 else INF
		p = center + dir * minf(tx, ty)
	else:
		p = cam.unproject_position(world_position) * (area / view) # view -> our area
		if stick_to_edges:
			p = p.clamp(lo, hi)
		elif p.x < 0.0 or p.y < 0.0 or p.x > area.x or p.y > area.y:
			visible = false
			return
	_desired = p - half
	position = _desired
	modulate = Color(color, color.a * alpha)
	visible = true
	if not _layout_pending: # once per frame, after every label has been placed
		_layout_pending = true
		_run_layout.call_deferred()

func _distance_alpha(cam: Camera3D) -> float:
	if fade_end <= fade_start:
		return 1.0
	var offset := (cam.global_position - world_position) * fade_axes
	return 1.0 - smoothstep(fade_start, fade_end, offset.length())

func _area_size() -> Vector2:
	var par := get_parent()
	if par is Control:
		return (par as Control).size
	return get_viewport_rect().size

static func _run_layout() -> void:
	_layout_pending = false
	var groups := {} # parent -> Array[WorldLabel]
	for l in _all:
		if is_instance_valid(l) and l.visible:
			var par := l.get_parent()
			if not groups.has(par):
				groups[par] = []
			groups[par].append(l)
	for par in groups:
		_layout_group(groups[par])

static func _layout_group(ls: Array) -> void:
	if ls.size() < 2:
		return
	var area: Vector2 = (ls[0] as WorldLabel)._area_size()
	for l in ls:
		l._rect = Rect2(l._desired, l.size)
	for _pass in 4: # stacking a group can bump into a neighbour: repeat until nothing overlaps
		var moved := false
		for comp in _overlap_groups(ls):
			if comp.size() > 1:
				_stack(comp, area)
				moved = true
		if not moved:
			break
	for l in ls:
		l.position = l._rect.position

## Connected groups of labels whose rectangles overlap (bucketed, so it stays cheap with many labels).
static func _overlap_groups(ls: Array) -> Array:
	var n := ls.size()
	var parent: Array[int] = []
	for i in n:
		parent.append(i)
	var cells := {} # Vector2i -> Array[int]
	for i in n:
		var r: Rect2 = ls[i]._rect.grow(GAP * 0.5)
		var c0 := Vector2i((r.position / CELL).floor())
		var c1 := Vector2i((r.end / CELL).floor())
		for cx in range(c0.x, c1.x + 1):
			for cy in range(c0.y, c1.y + 1):
				var key := Vector2i(cx, cy)
				if not cells.has(key):
					cells[key] = []
				for j in cells[key]:
					if (ls[j]._rect as Rect2).grow(GAP * 0.5).intersects(r):
						_union(parent, i, j)
				cells[key].append(i)
	var by_root := {}
	for i in n:
		var root := _find(parent, i)
		if not by_root.has(root):
			by_root[root] = []
		by_root[root].append(ls[i])
	return by_root.values()

static func _find(parent: Array[int], i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i

static func _union(parent: Array[int], a: int, b: int) -> void:
	parent[_find(parent, a)] = _find(parent, b)

## One column, centred on the group's original centre, top to bottom in screen order.
static func _stack(comp: Array, area: Vector2) -> void:
	comp.sort_custom(func(a: WorldLabel, b: WorldLabel) -> bool:
		var ay := a._desired.y + a.size.y * 0.5
		var by := b._desired.y + b.size.y * 0.5
		if absf(ay - by) > 0.5:
			return ay < by
		return a.get_instance_id() < b.get_instance_id())
	var total := GAP * (comp.size() - 1)
	var center := Vector2.ZERO
	for l in comp:
		total += l.size.y
		center += l._desired + l.size * 0.5
	center /= comp.size()
	var y := clampf(center.y - total * 0.5, 4.0, maxf(4.0, area.y - 4.0 - total))
	for l in comp:
		var x := clampf(center.x - l.size.x * 0.5, 4.0, maxf(4.0, area.x - 4.0 - l.size.x))
		l._rect = Rect2(Vector2(x, y), l.size)
		y += l.size.y + GAP
