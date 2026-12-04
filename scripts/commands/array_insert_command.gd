class_name ArrayInsertCommand
extends EditorCommand
## Insert `item` into one of RaceData's arrays (checkpoints, triggers, ...).
## `index` -1 appends.

var array: Array
var item: Object
var index: int

func _init(p_array: Array, p_item: Object, p_index: int = -1, p_description: String = "Add") -> void:
	array = p_array
	item = p_item
	index = p_index if p_index >= 0 else p_array.size()
	description = p_description

func do_it(_race: RaceData) -> void:
	array.insert(index, item)

func undo_it(_race: RaceData) -> void:
	array.erase(item)
