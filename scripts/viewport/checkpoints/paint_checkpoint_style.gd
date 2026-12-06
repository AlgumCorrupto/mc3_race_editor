class_name PaintCheckpointStyle
extends CheckpointStyle
## Every checkpoint of a paint race (RaceMode.uniform_checkpoints): a capture point like any other, so no START or finish
## styling. White, numbered by its index, and no model inside it (no arrow: there is no "next" and nothing to spin).

func _init() -> void:
	color = Color(1.0, 1.0, 1.0) # white

func create_marker(_display_color: Color, _next: CheckpointData) -> CheckpointMarker:
	return NoMarker.new()
