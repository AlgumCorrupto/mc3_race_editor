class_name SelectTool
extends EditorTool

func _init() -> void:
	id = &"select"
	display_name = "Select"
	hint = "Click to select. Shift = add, Ctrl = toggle."
	shortcut_key = KEY_1

func build_options(c: Control) -> void:
	_stub_label(c, "Click objects in the viewport or the Outliner. Shift adds, Ctrl toggles.")
