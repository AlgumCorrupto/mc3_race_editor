class_name CameraFacingMarker
extends CheckpointMarker
## "Fixed to camera": a screen-aligned billboard. Every frame it copies the viewport camera's
## orientation, so the model's front (+Z) always faces the viewer and stays upright on screen
## (also from the top-down view, where a look-at with a world up vector would break).

func _setup() -> void:
	_animate(0.0)
	set_process(true)

func _animate(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		global_transform = Transform3D(cam.global_transform.basis, global_position)
