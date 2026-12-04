class_name ArrayMoveCommand
extends EditorCommand
## Move `item` to another slot of one of RaceData's arrays (e.g. a checkpoint's place in the
## chain). `to_index` is the item's final index. Consecutive moves of the same item merge.

var array: Array
var item: Object
var from_index: int
var to_index: int

func _init(p_array: Array, p_item: Object, p_to_index: int, p_description: String = "Move") -> void:
	array = p_array
	item = p_item
	from_index = p_array.find(p_item)
	to_index = clampi(p_to_index, 0, maxi(p_array.size() - 1, 0))
	description = p_description
	merge_key = "move:%d" % p_item.get_instance_id()

func do_it(_race: RaceData) -> void:
	_move(to_index)

func undo_it(_race: RaceData) -> void:
	_move(from_index)

func _move(index: int) -> void:
	if array.find(item) == -1:
		return
	array.erase(item)
	array.insert(clampi(index, 0, array.size()), item)

func try_merge(other: EditorCommand) -> bool:
	if other is ArrayMoveCommand and other.item == item and other.array == array:
		to_index = other.to_index
		return true
	return false
