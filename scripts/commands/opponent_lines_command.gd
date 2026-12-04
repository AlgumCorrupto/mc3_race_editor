class_name OpponentLinesCommand
extends EditorCommand
## Several edits to an opponent's raw block lines (`OpponentData.other_lines`) as ONE undo step.
## Each op replaces the lines [lo, hi) by `lines` (lo == hi inserts, empty `lines` removes). The
## indices of all ops refer to the lines as they are when the command is made, and the ops must
## not overlap. Keeps the Route block's insertion index (`route.at`) pointing at the same place.

var opponent: OpponentData
var _old_lines: Array[String] = []
var _new_lines: Array[String] = []
var _old_ats: Array[int] = []
var _new_ats: Array[int] = []

## ops: Array of {lo: int, hi: int, lines: Array}
func _init(p_opponent: OpponentData, ops: Array, p_description: String = "") -> void:
	opponent = p_opponent
	description = p_description if p_description != "" else "Edit opponent"
	_old_lines = opponent.other_lines.duplicate()
	for r in _routes():
		_old_ats.append(r.at)
	_new_lines = _old_lines.duplicate()
	_new_ats = _old_ats.duplicate()
	# Highest index first: the indices of the ops still to apply stay valid.
	var ordered := ops.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["lo"] > b["lo"])
	for op in ordered:
		var lo: int = op["lo"]
		var hi: int = op["hi"]
		var repl: Array = op["lines"]
		var out: Array[String] = []
		for i in lo:
			out.append(_new_lines[i])
		for s in repl:
			out.append(str(s))
		for i in range(hi, _new_lines.size()):
			out.append(_new_lines[i])
		_new_lines = out
		var delta := repl.size() - (hi - lo)
		for k in _new_ats.size():
			var a := _new_ats[k]
			if a < 0:
				continue # -1 = the route goes at the end
			if a >= hi:
				a += delta
			elif a > lo:
				a = lo + repl.size()
			_new_ats[k] = a

func _routes() -> Array[RouteData]:
	var rs: Array[RouteData] = [opponent.route]
	if opponent.imported_route != null:
		rs.append(opponent.imported_route)
	return rs

func do_it(_race: RaceData) -> void:
	_apply(_new_lines, _new_ats)

func undo_it(_race: RaceData) -> void:
	_apply(_old_lines, _old_ats)

func _apply(lines: Array[String], ats: Array[int]) -> void:
	opponent.other_lines = lines.duplicate()
	var rs := _routes()
	for i in mini(rs.size(), ats.size()):
		rs[i].at = ats[i]
