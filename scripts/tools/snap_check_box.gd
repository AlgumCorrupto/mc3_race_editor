class_name SnapCheckBox
extends CheckBox
## "Snap to bound" toggle shared by the placement/edit tools (Settings.snap_to_bound).

func _ready() -> void:
	text = "Snap to bound"
	tooltip_text = "Place and move things on the bound mesh surface (off: on the flat ground plane)."
	button_pressed = Settings.snap_to_bound
	toggled.connect(func(on: bool) -> void:
		Settings.snap_to_bound = on
		Settings.save_settings())
