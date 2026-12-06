class_name MapRenderer
extends Node3D
## Draws the city map (Editor.city_map: textured, vertex-coloured, from <city>.pck). It has no collider: tools still
## snap to the (invisible by default) bound meshes, see BoundRenderer.

var _mis: Array[MeshInstance3D] = []

func _ready() -> void:
	Editor.map_changed.connect(_rebuild)
	Settings.changed.connect(_apply_settings)
	_rebuild()

func _rebuild() -> void:
	for mi in _mis:
		mi.queue_free()
	_mis.clear()
	var map: CityMap = Editor.city_map
	if map == null:
		return
	for m in map.meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_mis.append(mi)
	_apply_settings()

func _apply_settings() -> void:
	for mi in _mis:
		mi.visible = Settings.preview_city
