class_name PowerUpTypesButton
extends MenuButton
## Drop-down with one check item per power-up type (PowerUpData.ALL_TYPES), plus All / None. Used by the Checkpoint tool's
## Power-up subtool (the types new power-ups get) and by the Edit tool (the types of the selected ones).
## `get_types` is called with no arguments and returns the PackedStringArray to show; `set_types` is called with the new list.

const ALL_ID := 100
const NONE_ID := 101

var _get: Callable
var _set: Callable

func setup(get_types: Callable, set_types: Callable) -> void:
	_get = get_types
	_set = set_types
	tooltip_text = "Which power-ups this pickup can give. All 15 in 94 % of the stock paint races; a few give only Nitro, Missile, Guns or Quad."
	var pm := get_popup()
	pm.hide_on_checkable_item_selection = false # stay open while ticking several
	pm.add_item("All types", ALL_ID)
	pm.add_item("No types", NONE_ID)
	pm.add_separator()
	for i in PowerUpData.ALL_TYPES.size():
		pm.add_check_item(PowerUpData.ALL_TYPES[i], i)
	pm.id_pressed.connect(_on_id)
	refresh()

## Ticks and caption follow the current value (call after the selection or the value changed from elsewhere).
func refresh() -> void:
	if not _get.is_valid():
		return
	var cur: PackedStringArray = _get.call()
	var pm := get_popup()
	for i in PowerUpData.ALL_TYPES.size():
		pm.set_item_checked(pm.get_item_index(i), cur.has(PowerUpData.ALL_TYPES[i]))
	if cur.size() == PowerUpData.ALL_TYPES.size():
		text = "Types: all"
	elif cur.is_empty():
		text = "Types: none"
	elif cur.size() == 1:
		text = "Types: " + cur[0]
	else:
		text = "Types: %d of %d" % [cur.size(), PowerUpData.ALL_TYPES.size()]

func _on_id(id: int) -> void:
	if not _get.is_valid() or not _set.is_valid():
		return
	var cur: PackedStringArray = _get.call()
	var next := PackedStringArray()
	if id == ALL_ID:
		next = PowerUpData.ALL_TYPES.duplicate()
	elif id != NONE_ID:
		var toggled: String = PowerUpData.ALL_TYPES[id]
		for t in PowerUpData.ALL_TYPES: # canonical order, as every stock block lists them
			var on := cur.has(t)
			if t == toggled:
				on = not on
			if on:
				next.append(t)
		for t in cur: # a type this editor does not list (from an imported file) stays
			if not PowerUpData.ALL_TYPES.has(t):
				next.append(t)
	_set.call(next)
	refresh()
