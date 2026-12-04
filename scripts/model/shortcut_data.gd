class_name ShortcutData
extends RefCounted
## An AI shortcut: a polyline of nodes leading from one road intersection to
## another. Intersection ids refer to the game's road network (-1 = none).

class ShortcutNode extends RefCounted:
	var position := Vector3.ZERO
	var width: float = 10.0
	var rest: String = "0  -1.000000  -1.000000  -1.000000" ## unknown trailing fields
	func serialize() -> String:
		return "%s  %s  %s  " % [TextUtil.v3(position), TextUtil.f(width), rest]

var uid: String = IdUtil.make("sc") ## stable id (project file)
var source_intersection: int = -1
var destination_intersection: int = -1
var nodes: Array[ShortcutNode] = []

static func parse(block: Array[String]) -> ShortcutData:
	var sc := ShortcutData.new()
	for line in block:
		var t := TextUtil.tokens(line)
		if t.is_empty():
			continue
		match t[0]:
			"SourceIntersection": sc.source_intersection = int(t[1])
			"DestinationIntersection": sc.destination_intersection = int(t[1])
			"numShortcutNodes": pass # implied by the node lines
			_:
				if t.size() >= 5 and t[0].is_valid_float():
					var n := ShortcutNode.new()
					n.position = Vector3(float(t[0]), float(t[1]), float(t[2]))
					n.width = float(t[3])
					n.rest = "  ".join(t.slice(4))
					sc.nodes.append(n)
	return sc

func serialize() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("Shortcut")
	out.append("{")
	out.append("\tSourceIntersection %d " % source_intersection)
	out.append("\tDestinationIntersection %d " % destination_intersection)
	out.append("\tnumShortcutNodes %d " % nodes.size())
	for n in nodes:
		out.append("\t" + n.serialize())
	out.append("}")
	return out
