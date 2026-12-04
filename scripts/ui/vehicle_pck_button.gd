class_name VehiclePckButton
extends Button
## "Load .pck...": pick a <city>_traffic.pck by hand when it is not found under the game path. The vehicle drawing
## (AmbientDraw) uses it for every city until the editor restarts. `loaded` fires afterwards so pickers / previews refresh.

signal loaded

var _dialog: FileDialog

func _init() -> void:
	text = "Load .pck..."
	tooltip_text = "Pick a <city>_traffic.pck by hand (when the vehicle models are not found under the game path, ambients are drawn as boxes)."
	pressed.connect(func() -> void: _dialog.popup_centered_ratio(0.6))
	_dialog = FileDialog.new()
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.filters = PackedStringArray(["*.pck ; Pack files"])
	_dialog.file_selected.connect(_on_file)
	add_child(_dialog)

func _on_file(path: String) -> void:
	var p := VaLibrary.load_manual(path)
	Editor.notify(VaLibrary.status if p != null else "Could not read the pack: %s" % VaLibrary.status)
	loaded.emit()
	Editor.selection_changed.emit() # redraws the ambients in the 3D view
