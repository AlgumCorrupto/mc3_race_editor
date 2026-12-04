class_name EventData
extends RefCounted
## A scripted event fired by a trigger, e.g. "Event 22 87 0 -4.0 278 -1".
## The first field is the event type id; the remaining fields are kept as raw
## tokens until each event type's argument layout is understood.
## Types seen in the sample races: 10, 12, 16, 22.

var type_id: int = 0
var args: PackedStringArray = PackedStringArray()

static func parse(line: String) -> EventData:
	var e := EventData.new()
	var t := TextUtil.tokens(line)
	if t.size() >= 2:
		e.type_id = int(t[1])
		e.args = t.slice(2)
	return e

func serialize() -> String:
	return "Event %d  %s  " % [type_id, "  ".join(args)]
