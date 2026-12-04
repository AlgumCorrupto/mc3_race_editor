class_name OpponentLineCommand
extends EditorCommand
## Edit one raw property line of an opponent block (`OpponentData.other_lines`):
## replace its text, insert a new line, or remove one. Keeps the Route block's insertion
## index (`route.at`) pointing at the same place.

enum Mode { SET, INSERT, REMOVE }

var opponent: OpponentData
var mode: Mode
var index: int
var new_text: String = ""
var old_text: String = ""
var _old_ats: Array[int] = []

func _init(p_opponent: OpponentData, p_mode: Mode, p_index: int, p_text: String = "", p_description: String = "") -> void:
	opponent = p_opponent
	mode = p_mode
	index = p_index
	new_text = p_text
	if mode != Mode.INSERT and index >= 0 and index < opponent.other_lines.size():
		old_text = opponent.other_lines[index]
	description = p_description if p_description != "" else "Edit opponent property"
	if mode == Mode.SET:
		merge_key = "opline:%d:%d" % [opponent.get_instance_id(), index]

func _routes() -> Array[RouteData]:
	var rs: Array[RouteData] = [opponent.route]
	if opponent.imported_route != null:
		rs.append(opponent.imported_route)
	return rs

func do_it(_race: RaceData) -> void:
	_old_ats.clear()
	for r in _routes():
		_old_ats.append(r.at)
	match mode:
		Mode.SET:
			opponent.other_lines[index] = new_text
		Mode.INSERT:
			opponent.other_lines.insert(index, new_text)
			for r in _routes():
				if r.at >= index:
					r.at += 1
		Mode.REMOVE:
			opponent.other_lines.remove_at(index)
			for r in _routes():
				if r.at > index:
					r.at -= 1

func undo_it(_race: RaceData) -> void:
	match mode:
		Mode.SET:
			opponent.other_lines[index] = old_text
		Mode.INSERT:
			opponent.other_lines.remove_at(index)
		Mode.REMOVE:
			opponent.other_lines.insert(index, old_text)
	var rs := _routes()
	for i in mini(rs.size(), _old_ats.size()):
		rs[i].at = _old_ats[i]

func try_merge(other: EditorCommand) -> bool:
	if other is OpponentLineCommand and mode == Mode.SET and other.mode == Mode.SET \
			and other.opponent == opponent and other.index == index:
		new_text = other.new_text
		return true
	return false
