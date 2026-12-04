class_name TriggerData
extends RefCounted
## A "trigger line" (crossing it fires events) or a timer trigger (fires after
## a delay). Both kinds share randomness, events and lap activation.

enum Kind { LINE, TIMER }

var uid: String = IdUtil.make("tr") ## stable id (project file)
var kind: Kind = Kind.LINE

# LINE
var line_a := Vector3.ZERO
var line_b := Vector3.ZERO
var line_flag: int = 1
## A shape the editor can't edit (`Circle x y z radius`, seen in ordered_easy01_tokyowarf): the original line is kept and written back.
var shape_raw: String = ""
var trigger_by: String = "PlayerTriggered 1  OpponentTriggered  0  ResetProp -2 " ## raw inner text

# TIMER
var timer: float = 0.0

# Shared
var randomness: float = 1.0
var min_triggered: int = -1
var max_triggered: int = -1
var events: Array[EventData] = []
var laps_active: Array[String] = ["1  1 "] ## raw lines inside LapsActive { }

static func parse(block: Array[String]) -> TriggerData:
	## `block` = the lines between (excluding) the outer { }.
	var trg := TriggerData.new()
	trg.events.clear()
	trg.laps_active.clear()
	var i := 0
	while i < block.size():
		var line: String = block[i]
		var t := TextUtil.tokens(line)
		if t.is_empty():
			i += 1
			continue
		match t[0]:
			"Line":
				trg.kind = Kind.LINE
				if t.size() >= 8:
					trg.line_a = Vector3(float(t[1]), float(t[2]), float(t[3]))
					trg.line_b = Vector3(float(t[4]), float(t[5]), float(t[6]))
					trg.line_flag = int(t[7])
			"Circle":
				trg.kind = Kind.LINE
				trg.shape_raw = line.strip_edges()
			"Timer":
				trg.kind = Kind.TIMER
				if t.size() >= 2:
					trg.timer = float(t[1])
			"TriggerBy":
				var inner: Array[String] = TextUtil.take_block(block, i + 1)
				trg.trigger_by = " ".join(PackedStringArray(inner.map(func(s: String) -> String: return s.strip_edges())))
				i += inner.size() + 3
				continue
			"Randomness":
				if t.size() >= 6: # Randomness <r> MinTriggered <n> MaxTriggered <m> = 6 tokens
					trg.randomness = float(t[1])
					trg.min_triggered = int(t[3])
					trg.max_triggered = int(t[5])
			"Event":
				trg.events.append(EventData.parse(line))
			"LapsActive":
				var inner2: Array[String] = TextUtil.take_block(block, i + 1)
				for s in inner2:
					trg.laps_active.append(s.strip_edges() + " ")
				i += inner2.size() + 3
				continue
		i += 1
	return trg

func serialize() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("Trigger")
	out.append("{")
	if kind == Kind.TIMER:
		out.append("\tTimer %s  " % TextUtil.f(timer))
	else:
		if shape_raw != "":
			out.append("\t" + shape_raw + "  ")
		else:
			out.append("\tLine %s  %s  %d  " % [TextUtil.v3(line_a), TextUtil.v3(line_b), line_flag])
		out.append("\tTriggerBy")
		out.append("\t{")
		out.append("\t\t" + trigger_by)
		out.append("\t}")
	out.append("\tRandomness %s MinTriggered %d MaxTriggered %d " % [TextUtil.f(randomness), min_triggered, max_triggered])
	out.append("\tNumTriggerEvent %d  " % events.size())
	for e in events:
		out.append("\t" + e.serialize())
	out.append("\tLapsActive")
	out.append("\t{")
	for l in laps_active:
		out.append("\t\t" + l)
	out.append("\t}")
	out.append("}")
	return out
