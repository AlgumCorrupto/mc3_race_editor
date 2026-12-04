class_name MiddleCheckpointStyle
extends CheckpointStyle
## Every checkpoint between the start and the finish, numbered by its index. Yellow-orange.
## In loop modes (circuit, track) this is also the last checkpoint, which has no styling of its own.
## Ordered races show an arrow pointing at the next checkpoint; unordered races show an arrow that
## spins around an ever-changing axis (there is no "next").

func _init() -> void:
	color = Color(1.00, 0.65, 0.15) # yellow-orange

func create_marker(display_color: Color, next: CheckpointData) -> CheckpointMarker:
	if not ordered:
		var spinner := RandomRotationMarker.new()
		spinner.configure(ARROW_MODEL, display_color)
		return spinner
	if next == null:
		return NoMarker.new()
	var marker := PointToNextMarker.new()
	marker.configure(ARROW_MODEL, display_color)
	marker.target = next.position
	return marker
