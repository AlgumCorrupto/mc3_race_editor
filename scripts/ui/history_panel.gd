class_name HistoryPanel
extends ItemList
## Shows the undo stack (oldest first) and redo stack (greyed).

func _ready() -> void:
	name = "History"
	Editor.history.changed.connect(_refresh)
	Editor.race_replaced.connect(_refresh)
	_refresh()

func _refresh() -> void:
	clear()
	for d in Editor.history.undo_descriptions():
		add_item(d)
	for d in Editor.history.redo_descriptions():
		var i := add_item(d)
		set_item_custom_fg_color(i, MonokaiTheme.OVERLAY2)
	if item_count > 0:
		ensure_current_is_visible()
