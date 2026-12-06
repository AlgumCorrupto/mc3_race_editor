class_name FinishCheckpointStyle
extends CheckpointStyle
## Last checkpoint of ordered and unordered races (RaceMode.finish_marker). Red, labelled "F",
## with a white checker flag that always faces the camera.

const FLAG_COLOR := Color.WHITE

func _init() -> void:
	color = Color(0.95, 0.20, 0.20) # red

func label() -> String:
	return "F" + _bonus_suffix()

func create_marker(_display_color: Color, _next: CheckpointData) -> CheckpointMarker:
	var marker := CameraFacingMarker.new()
	marker.configure(CHECKER_MODEL, FLAG_COLOR)
	return marker
