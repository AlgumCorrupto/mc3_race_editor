class_name BoundRenderer
extends Node3D
## Shows the meshes of the loaded <city>_bnd.pck: world collision (octree) and
## road network (quadtree). Visibility/opacity come from Settings.

var _instances: Dictionary = {} ## kind -> MeshInstance3D
var _snap_bodies: Array[StaticBody3D] = [] ## trimesh colliders used to snap tools to the surface

func _ready() -> void:
	Editor.bounds_changed.connect(_rebuild)
	Settings.changed.connect(_apply_settings)
	_rebuild()

func _rebuild() -> void:
	for b in _snap_bodies:
		b.queue_free()
	_snap_bodies.clear()
	for mi in _instances.values():
		mi.queue_free()
	_instances.clear()
	for kind in Editor.bounds:
		var bm: BoundMesh = Editor.bounds[kind]
		var mi := MeshInstance3D.new()
		mi.mesh = bm.mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_instances[kind] = mi
		# Snap collider: its own physics layer (RaceViewport.LAYER_SNAP), independent of
		# visibility, so tools can place things on the surface even when the mesh is hidden.
		var body := StaticBody3D.new()
		body.collision_layer = RaceViewport.LAYER_SNAP
		body.collision_mask = 0
		var shape := bm.mesh.create_trimesh_shape()
		shape.backface_collision = true
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		add_child(body)
		_snap_bodies.append(body)
	_apply_settings()

func _apply_settings() -> void:
	for kind in _instances:
		var mi: MeshInstance3D = _instances[kind]
		var is_collision: bool = kind == BoundMesh.KIND_COLLISION
		mi.visible = Settings.show_bound_collision if is_collision else Settings.show_bound_roads
		var m := ShaderMaterial.new()
		m.shader = _shader()
		m.set_shader_parameter("light_dir", _sun_dir())
		#var a := Settings.bound_opacity if is_collision else minf(Settings.bound_opacity, 0.7)
		var a := 1.0
		m.set_shader_parameter("tint", Color(1, 1, 1, a))
		if not is_collision:
			# Roads sit on the same surface as collision; nudge towards the camera.
			m.render_priority = 1
			m.set_shader_parameter("tint", Color(0.8, 1.0, 1.0, a))
		mi.material_override = m

## resources/shaders/bound.gdshader: flat sun lighting with a blue tone in the shade.
## Tweak `shadow_color` (multiplier on shaded faces) in the shader to change the tone.
static var _bound_shader: Shader

static func _shader() -> Shader:
	if _bound_shader == null:
		_bound_shader = load("res://resources/shaders/bound.gdshader")
	return _bound_shader

## Direction towards the sun, so the shader lights the same side the viewport's light does.
func _sun_dir() -> Vector3:
	var p := get_parent()
	if p != null:
		for n in p.get_children():
			if n is DirectionalLight3D:
				return (n as DirectionalLight3D).basis.z.normalized()
	return Vector3(0.4, 0.75, 0.52).normalized()
