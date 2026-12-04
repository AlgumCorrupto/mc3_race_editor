class_name ArrayRemoveCommand
extends EditorCommand
## Remove `item` from one of RaceData's arrays, remembering where it was.

var array: Array
var item: Object
var index: int = -1

func _init(p_array: Array, p_item: Object, p_description: String = "Delete") -> void:
	array = p_array
	item = p_item
	description = p_description

func do_it(_race: RaceData) -> void:
	index = array.find(item)
	if index != -1:
		array.remove_at(index)

func undo_it(_race: RaceData) -> void:
	if index != -1:
		array.insert(index, item)
