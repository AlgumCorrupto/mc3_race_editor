class_name PointToNextMarker
extends CheckpointMarker
## Points (horizontally) at `target`, the next checkpoint's position, and spins around that
## pointing axis (a roll about the arrow's own length). The model's front is its -Z axis
## (the arrow tip), as in Godot.

const ROLL_SPEED := 0.5 ## radians per second around the pointing axis

var target := Vector3.ZERO ## world position to point at

var _aim := Basis.IDENTITY ## orientation with the tip towards `target`, before the roll
var _roll := 0.0

## Point at another target / from another place without restarting the roll.
func retarget(p_position: Vector3, p_target: Vector3) -> void:
	position = p_position
	target = p_target
	_update_aim()

func _update_aim() -> void:
	var dir := target - position # this node is placed in world space (the renderer is at the origin)
	dir.y = 0.0
	if dir.length_squared() >= 0.0001:
		_aim = Basis.looking_at(dir.normalized(), Vector3.UP)

func _setup() -> void:
	_update_aim()
	_roll = randf() * TAU # so neighbouring checkpoints don't spin in sync
	basis = _aim * Basis(Vector3.BACK, _roll)
	set_process(true)

func _animate(delta: float) -> void:
	_roll = wrapf(_roll + ROLL_SPEED * delta, 0.0, TAU)
	basis = _aim * Basis(Vector3.BACK, _roll) # roll about the model's own Z axis = the pointing axis
