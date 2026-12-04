class_name RandomRotationMarker
extends CheckpointMarker
## Spins continuously, and the axis it spins around keeps changing: the axis swings towards a
## random new axis, and when it gets there another one is picked. Used where no order exists, so
## there is no "next" to point at.

const SPIN_SPEED := 10.0 ## radians per second around the current axis
const AXIS_TURN_SPEED := 5.0 ## radians per second the spin axis swings towards its next random axis

var _axis := Vector3.UP
var _target_axis := Vector3.UP

func _setup() -> void:
	_axis = _random_axis()
	_target_axis = _random_axis()
	basis = Basis(_random_axis(), randf() * TAU) # random start, so neighbours don't spin in sync
	set_process(true)

func _animate(delta: float) -> void:
	# Swing the spin axis towards the target axis; pick a new target once it arrives.
	var remaining := _axis.angle_to(_target_axis)
	var step := AXIS_TURN_SPEED * delta
	if remaining <= step:
		_axis = _target_axis
		_target_axis = _random_axis()
	else:
		var swing := _axis.cross(_target_axis)
		if swing.length_squared() < 0.000001: # exactly opposite: no unique way round, choose another target
			_target_axis = _random_axis()
		else:
			_axis = _axis.rotated(swing.normalized(), step)
	# Spin the model around the (world-space) axis.
	basis = (Basis(_axis.normalized(), SPIN_SPEED * delta) * basis).orthonormalized()

func _random_axis() -> Vector3:
	var v := Vector3.ZERO
	while v.length_squared() < 0.0001:
		v = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
	return v.normalized()
