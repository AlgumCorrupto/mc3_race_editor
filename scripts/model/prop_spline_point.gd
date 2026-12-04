class_name PropSplinePoint
extends RefCounted
## A control point of a PropSplineData.

var position := Vector3.ZERO

func _init(p_position: Vector3 = Vector3.ZERO) -> void:
	position = p_position
