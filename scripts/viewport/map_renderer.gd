class_name MapRenderer
extends Node3D
## Draws the city map (Editor.city_map: textured, vertex-coloured, from <city>.pck) and its sky dome. It has no collider:
## tools still snap to the (invisible by default) bound meshes, see BoundRenderer.
## The dome follows the camera by itself (city_sky.gdshader keeps it around the camera and at the far plane), so this node
## only has to keep it from being frustum-culled.

var _mis: Array[MeshInstance3D] = []
var _sky: MeshInstance3D

func _ready() -> void:
	Editor.map_changed.connect(_rebuild)
	Settings.changed.connect(_apply_settings)
	_rebuild()

func _rebuild() -> void:
	for mi in _mis:
		mi.queue_free()
	_mis.clear()
	if _sky != null:
		_sky.queue_free()
		_sky = null
	var map: CityMap = Editor.city_map
	if map == null:
		return
	for m in map.meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_mis.append(mi)
	if map.sky_mesh != null:
		_sky = MeshInstance3D.new()
		_sky.name = "Sky"
		_sky.mesh = map.sky_mesh
		_sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The dome is a transparent-pass object that never writes depth, so it has to be drawn before every other
		# transparent thing (checkpoint beams/beacons, gizmos). Set here, not in CityFile, so a cached map is fixed too.
		for s in map.sky_mesh.get_surface_count():
			var sm := map.sky_mesh.surface_get_material(s)
			if sm != null:
				sm.render_priority = -100 + s  # surfaces are added sky layer first, then clouds
		# The shader moves the dome to the camera, wherever that is: its box at the origin must never be culled.
		_sky.custom_aabb = AABB(Vector3(-1e7, -1e7, -1e7), Vector3(2e7, 2e7, 2e7))
		add_child(_sky)
	_apply_settings()

func _apply_settings() -> void:
	for mi in _mis:
		mi.visible = Settings.preview_city
	if _sky != null:
		_sky.visible = Settings.preview_city
