class_name StartCheckpointStyle
extends CheckpointStyle
## First checkpoint. Green, labelled "S". Ordered races (ordered, circuit, track) show an arrow in
## the checkpoint colour pointing at the next checkpoint; unordered races show no model.

func _init() -> void:
	color = Color(0.20, 0.85, 0.30) # green

func label() -> String:
	return "S" + _bonus_suffix()

func create_marker(display_color: Color, next: CheckpointData) -> CheckpointMarker:
	if not ordered or next == null:
		return NoMarker.new()
	var marker := PointToNextMarker.new()
	marker.configure(ARROW_MODEL, display_color)
	marker.target = next.position
	return marker
