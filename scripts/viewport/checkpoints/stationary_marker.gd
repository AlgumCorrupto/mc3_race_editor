class_name StationaryMarker
extends CheckpointMarker
## "Stationary": the model stays where it is, upright, and never turns or animates (no per-frame processing at all).
## Used inside the power-ups of paint races.
##   * `NoMarker`             - nothing is drawn
##   * `PointToNextMarker`    - points at the next checkpoint, spinning around that axis
##   * `RandomRotationMarker` - spins around a constantly changing axis
##   * `CameraFacingMarker`   - always faces the camera
##   * `StationaryMarker`     - fixed: it keeps the orientation the model was made with

func _setup() -> void:
	basis = Basis.IDENTITY # the model's own orientation (its +Y up), never changed afterwards
	set_process(false)
