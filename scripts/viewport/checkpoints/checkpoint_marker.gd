class_name CheckpointMarker
extends Node3D
## Base class of the model drawn inside a checkpoint's cylinder. It loads `mesh_path`, scales it so
## its longest side is `size` world units, centres it on this node, and draws it unshaded in `color`.
##
## What the model DOES is decided by the subclasses, which override the two hooks below:
##   * `NoMarker`             - nothing is drawn
##   * `PointToNextMarker`    - points at the next checkpoint, spinning around that axis
##   * `RandomRotationMarker` - spins around a constantly changing axis
##   * `CameraFacingMarker`   - always faces the camera
## Set `size` / `position` (and subclass fields) BEFORE adding the node to the tree.

var mesh_path: String = ""
var color := Color.WHITE
var size: float = 10.0 ## world units, longest side of the model

var _model: MeshInstance3D

func configure(p_mesh_path: String, p_color: Color) -> void:
	mesh_path = p_mesh_path
	color = p_color

func _ready() -> void:
	set_process(false) # only the animated subclasses turn this on, in _setup()
	_build_model()
	_setup()

func _process(delta: float) -> void:
	_animate(delta)

## Called once the model exists and the node is in the tree. Subclasses set their initial
## orientation here (and call `set_process(true)` if they need `_animate`).
func _setup() -> void:
	pass

## Called every frame while processing is enabled.
func _animate(_delta: float) -> void:
	pass

## Another frame of the same marker (the renderer keeps markers between rebuilds, so their animation is not restarted every
## time the view is redrawn, e.g. on every mouse move of a drag). Only what changed is applied.
func refresh(p_position: Vector3, p_color: Color, p_size: float) -> void:
	position = p_position
	if p_color == color and is_equal_approx(p_size, size):
		return
	color = p_color
	size = p_size
	if _model != null and is_instance_valid(_model):
		_model.queue_free()
		_model = null
	if is_inside_tree():
		_build_model()

func _build_model() -> void:
	var mesh := load(mesh_path) as Mesh
	if mesh == null:
		push_warning("CheckpointMarker: could not load mesh '%s'" % mesh_path)
		return
	var aabb := mesh.get_aabb()
	var longest := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if longest <= 0.0:
		return
	var s := size / longest
	_model = MeshInstance3D.new()
	_model.mesh = mesh
	_model.scale = Vector3.ONE * s # scale lives on the mesh so this node's basis stays a pure rotation
	_model.position = -aabb.get_center() * s
	_model.material_override = _make_material()
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_model)

func _make_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED # the models are flat; show both sides
	m.no_depth_test = not Settings.gizmo_depth_test
	return m
