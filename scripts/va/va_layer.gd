class_name VaLayer
extends Node3D
## PROVISIONAL (see docs/VA_PROVISIONAL.md). The ambient vehicles ("VA") the VA tool has spawned, drawn from the
## city's `<city>_traffic.pck` geometry (VaPack): flat shaded, one colour per vehicle, wheels darker.
##
## They are an editor-only scratch layer: NOT part of the race, never saved to the .racep / .rac, no undo. They are
## cleared when the city changes. Added to the race view next to the AibRenderer (RaceViewport._ready).

const PLACEHOLDER_SIZE := Vector3(1.9, 1.5, 4.5) ## box drawn for a vehicle whose geometry does not decode
const PREVIEW_ALPHA := 0.5
const BODY_COLORS: Array[Color] = [
	Color(0.80, 0.18, 0.15), Color(0.16, 0.38, 0.78), Color(0.92, 0.78, 0.15), Color(0.85, 0.85, 0.88),
	Color(0.20, 0.60, 0.32), Color(0.95, 0.50, 0.12), Color(0.45, 0.45, 0.50), Color(0.62, 0.30, 0.68),
]

## The layer of the open race view (null before the view exists).
static var current: VaLayer

## One Dictionary per spawned vehicle: { "name": String, "position": Vector3, "dir": Vector3, "node": MeshInstance3D }.
var items: Array = []
var _lanes: VaLanes
var _lanes_aib: AibData
var _preview: MeshInstance3D
var _preview_name := ""
var _preview_pos := Vector3.ZERO
var _preview_dir := Vector3.FORWARD
var _mats: Dictionary = {} ## "<vehicle>|<kind>|<translucent>" -> StandardMaterial3D
var _last_game_path := ""

func _ready() -> void:
	current = self
	_last_game_path = Settings.game_path
	Editor.city_changed.connect(_on_city_changed)
	Settings.changed.connect(_on_settings)

func _exit_tree() -> void:
	if current == self:
		current = null

func _on_city_changed() -> void:
	clear()
	_lanes = null
	VaLibrary.invalidate()

func _on_settings() -> void:
	if Settings.game_path != _last_game_path:
		_last_game_path = Settings.game_path
		VaLibrary.invalidate()
		refresh()

# ------------------------------------------------------------------ data

## The vehicle pack of the open race's city (null: none found; VaLibrary.status says why).
func pack() -> VaPack:
	return VaLibrary.pack_for(Editor.race.info.city)

## Lane index of the open city's traffic network (null without an .aib).
func lanes() -> VaLanes:
	if Editor.aib == null:
		_lanes = null
		_lanes_aib = null
		return null
	if _lanes == null or _lanes_aib != Editor.aib:
		_lanes = VaLanes.build(Editor.aib)
		_lanes_aib = Editor.aib
	return _lanes

## The RaceViewport control this layer lives in (its SubViewport's parent), or null.
func race_viewport() -> RaceViewport:
	var vp := get_viewport()
	return vp.get_parent() as RaceViewport if vp != null else null

## Names of the vehicles that can be spawned (empty without a pack).
func vehicle_names() -> PackedStringArray:
	var p := pack()
	return p.vehicle_names() if p != null else PackedStringArray()

# ---------------------------------------------------------------- spawning

## Spawns `vehicle_name` at `pos` facing `dir` (only its horizontal part counts); returns its index in `items`.
func spawn(vehicle_name: String, pos: Vector3, dir: Vector3) -> int:
	var node := _make_node(vehicle_name, false)
	add_child(node)
	var item := {"name": vehicle_name, "position": pos, "dir": _flat(dir), "node": node}
	items.append(item)
	_place(item)
	return items.size() - 1

func set_heading(index: int, dir: Vector3) -> void:
	if index < 0 or index >= items.size():
		return
	items[index]["dir"] = _flat(dir)
	_place(items[index])

func remove(index: int) -> void:
	if index < 0 or index >= items.size():
		return
	(items[index]["node"] as Node).queue_free()
	items.remove_at(index)

func clear() -> void:
	for it in items:
		(it["node"] as Node).queue_free()
	items.clear()
	hide_preview()

## Rebuild every vehicle's mesh (the pack, the wheel mode or the yaw changed).
func refresh() -> void:
	for it in items:
		(it["node"] as Node).queue_free()
		var node := _make_node(it["name"], false)
		add_child(node)
		it["node"] = node
		_place(it)
	if _preview != null and _preview.visible:
		var pname := _preview_name
		_preview.queue_free()
		_preview = null
		_preview_name = ""
		show_preview(pname, _preview_pos, _preview_dir)

## Index of the spawned vehicle nearest to the mouse on screen within `max_px` (control pixels), or -1.
func nearest_on_screen(vp: RaceViewport, local_pos: Vector2, max_px: float) -> int:
	var mouse := vp.viewport_pos(local_pos)
	var limit := max_px * vp.pixel_scale()
	var best := -1
	var best_d := limit
	for i in items.size():
		var world: Vector3 = items[i]["position"] + Vector3.UP * 0.8
		if vp.camera.is_position_behind(world):
			continue
		var d := vp.camera.unproject_position(world).distance_to(mouse)
		if d < best_d:
			best_d = d
			best = i
	return best

# ----------------------------------------------------------------- preview

## A translucent copy of `vehicle_name` where a click would put it.
func show_preview(vehicle_name: String, pos: Vector3, dir: Vector3) -> void:
	if _preview == null or _preview_name != vehicle_name:
		if _preview != null:
			_preview.queue_free()
		_preview = _make_node(vehicle_name, true)
		_preview_name = vehicle_name
		add_child(_preview)
	_preview_pos = pos
	_preview_dir = dir
	_preview.visible = true
	_preview.transform = _transform_for(vehicle_name, pos, dir)

func hide_preview() -> void:
	if _preview != null:
		_preview.visible = false

# ---------------------------------------------------------------- drawing

func _place(item: Dictionary) -> void:
	(item["node"] as Node3D).transform = _transform_for(item["name"], item["position"], item["dir"])

func _flat(dir: Vector3) -> Vector3:
	var f := Vector3(dir.x, 0.0, dir.z)
	return f.normalized() if f.length() > 0.001 else Vector3.FORWARD

## The model's front (after VaLibrary.yaw_deg) turned onto `dir`, the vehicle's lowest point on `pos`.
func _transform_for(vehicle_name: String, pos: Vector3, dir: Vector3) -> Transform3D:
	var f := _flat(dir)
	var heading := Basis(Vector3.UP, atan2(f.x, f.z))
	var fix := Basis(Vector3.UP, deg_to_rad(VaLibrary.yaw_deg))
	var lift := PLACEHOLDER_SIZE.y * 0.5
	var p := pack()
	if p != null:
		var model := p.model(vehicle_name, VaLibrary.wheel_mode)
		if model != null:
			lift = -model.bounds.position.y
	return Transform3D(heading * fix, pos + Vector3.UP * lift)

func _make_node(vehicle_name: String, translucent: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var p := pack()
	var model: VaPack.Model = p.model(vehicle_name, VaLibrary.wheel_mode) if p != null else null
	if model != null:
		mi.mesh = model.mesh
		for s in model.kinds.size():
			mi.set_surface_override_material(s, _material(vehicle_name, model.kinds[s], translucent))
	else:
		var box := BoxMesh.new()
		box.size = PLACEHOLDER_SIZE
		mi.mesh = box
		mi.material_override = _material(vehicle_name, "placeholder", translucent)
	return mi

func _material(vehicle_name: String, kind: String, translucent: bool) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [vehicle_name, kind, translucent]
	if _mats.has(key):
		return _mats[key]
	var c: Color
	match kind:
		"wheel":
			c = Color(0.10, 0.10, 0.11)
		"part":
			c = Color(0.45, 0.45, 0.48)
		_:
			c = BODY_COLORS[absi(vehicle_name.hash()) % BODY_COLORS.size()]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, PREVIEW_ALPHA if translucent else 1.0)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED # the strip winding of the packs is not trusted
	if translucent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m
