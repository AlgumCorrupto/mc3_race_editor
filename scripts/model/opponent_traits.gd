class_name OpponentTraits
extends RefCounted
## Reads and edits two things that live in an opponent's raw block lines (`OpponentData.other_lines`):
##
##   \tNonCompetitorAi                  a bare flag line: the car does not race for position
##   \tnumPersonality 2                 number of entries of the block below (0 and no block = none)
##   \tPersonality
##   \t{
##   \t\tUseNitro -1
##   \t\tUseBurnoutStart -1
##   \t}
##
## Every edit is returned as an undoable command (null = nothing to change). Lines that are not
## touched (other personality keys, ...) stay verbatim.

const NON_COMPETITOR := "NonCompetitorAi"
const NUM_PERSONALITY := "numPersonality"
const PERSONALITY := "Personality"
## The personality entries every opponent carries: the editor never leaves one out (-1 = the game's default).
const PERSONALITY_KEYS := ["UseNitro", "UseBurnoutStart"]
const PERSONALITY_DEFAULT := "-1"

# ------------------------------------------------------------------ scanning

## Index of the first TOP-LEVEL line (not inside a { } block) whose first word is `key`, -1 if none.
static func _top_index(lines: Array[String], key: String) -> int:
	var depth := 0
	for i in lines.size():
		var t := lines[i].strip_edges()
		if t == "{":
			depth += 1
			continue
		if t == "}":
			depth = maxi(0, depth - 1)
			continue
		if depth == 0 and t != "":
			var tk := TextUtil.tokens(t)
			if tk[0] == key:
				return i
	return -1

## The Personality of `lines`: {num: index of numPersonality or -1, header: index of the
## `Personality` line or -1, close: index of the block's `}` or -1, entries: [{index, key, value}]}.
static func _personality(lines: Array[String]) -> Dictionary:
	var res := {"num": _top_index(lines, NUM_PERSONALITY), "header": -1, "close": -1, "entries": []}
	var h := _top_index(lines, PERSONALITY)
	if h == -1 or h + 1 >= lines.size() or lines[h + 1].strip_edges() != "{":
		return res
	var entries: Array = []
	var depth := 0
	for i in range(h + 1, lines.size()):
		var t := lines[i].strip_edges()
		if t == "{":
			depth += 1
		elif t == "}":
			depth -= 1
			if depth == 0:
				res["header"] = h
				res["close"] = i
				res["entries"] = entries
				return res
		elif t != "" and depth == 1:
			var tk := TextUtil.tokens(t)
			entries.append({"index": i, "key": tk[0], "value": tk[1] if tk.size() > 1 else ""})
	return res

# ------------------------------------------------------------------ non competitor

static func is_non_competitor(o: OpponentData) -> bool:
	return _top_index(o.other_lines, NON_COMPETITOR) != -1

static func set_non_competitor(o: OpponentData, on: bool) -> EditorCommand:
	var lines := o.other_lines
	var idx := _top_index(lines, NON_COMPETITOR)
	if on == (idx != -1):
		return null
	if not on:
		return OpponentLinesCommand.new(o, [{"lo": idx, "hi": idx + 1, "lines": []}], "Clear non-competitor")
	# Where the game's files have it: right after InitialSpeed.
	var at := _top_index(lines, "InitialSpeed")
	if at != -1:
		at += 1
	else:
		at = _top_index(lines, "ThrottleLimit")
		if at == -1:
			at = lines.size()
	return OpponentLinesCommand.new(o, [{"lo": at, "hi": at, "lines": ["\t" + NON_COMPETITOR]}], "Set non-competitor")

# ------------------------------------------------------------------ personality

## The value of personality entry `key` as text ("-1", "0", "1", ...), "" if it is not in the block.
static func personality_value(o: OpponentData, key: String) -> String:
	for e in _personality(o.other_lines)["entries"]:
		if e["key"] == key:
			return str(e["value"])
	return ""

## Sets personality entry `key` to `value` (an entry is added if missing); "" removes it. The block
## and `numPersonality` are created / dropped / recounted as needed.
static func set_personality(o: OpponentData, key: String, value: String) -> EditorCommand:
	var lines := o.other_lines
	var p := _personality(lines)
	var keys: Array[String] = []
	var raws: Array[String] = []
	for e in p["entries"]:
		keys.append(str(e["key"]))
		raws.append(lines[e["index"]])
	var found := keys.find(key)
	var changed := false
	if value == "":
		if found == -1:
			return null
		keys.remove_at(found)
		raws.remove_at(found)
		changed = true
	elif found != -1:
		var old := raws[found]
		var indent := old.substr(0, old.length() - old.lstrip(" \t").length())
		var text := "%s%s %s  " % [indent, key, value]
		if text != old:
			raws[found] = text
			changed = true
	else:
		keys.append(key)
		raws.append("\t\t%s %s  " % [key, value])
		changed = true
	if not changed:
		return null

	var block: Array = []
	if not keys.is_empty():
		var header: String = lines[p["header"]] if p["header"] != -1 else "\t" + PERSONALITY + " "
		var open: String = lines[p["header"] + 1] if p["header"] != -1 else "\t{"
		var close: String = lines[p["close"]] if p["close"] != -1 else "\t}"
		block = [header, open]
		block.append_array(raws)
		block.append(close)
	var num_line := "\t%s %d " % [NUM_PERSONALITY, keys.size()]

	var ops: Array = []
	var has_block: bool = p["header"] != -1
	var num: int = p["num"]
	if num != -1:
		ops.append({"lo": num, "hi": num + 1, "lines": [num_line]})
		if has_block:
			ops.append({"lo": p["header"], "hi": p["close"] + 1, "lines": block})
		elif not block.is_empty():
			ops.append({"lo": num + 1, "hi": num + 1, "lines": block}) # right after numPersonality
	else:
		# No count line yet: one op writes the count line and the block together.
		var lo: int
		var hi: int
		if has_block:
			lo = p["header"]
			hi = p["close"] + 1
		else:
			lo = _top_index(lines, "NumCarAiInfo")
			if lo == -1:
				lo = lines.size()
			hi = lo
		var both: Array = [num_line]
		both.append_array(block)
		ops.append({"lo": lo, "hi": hi, "lines": both})
	return OpponentLinesCommand.new(o, ops, "Set personality %s" % key)

## Gives `o` every personality entry it does not have yet (value -1 = the game's default), so no opponent is ever
## left with an unset one. Applied straight away, not as an undo step: used when a race is opened.
static func fill_personality(o: OpponentData, race: RaceData) -> void:
	for key in PERSONALITY_KEYS:
		if personality_value(o, key) == "":
			var cmd := set_personality(o, key, PERSONALITY_DEFAULT)
			if cmd != null:
				cmd.do_it(race)


# ------------------------------------------------------------------ other opponent settings

## Single-value lines of an opponent block that the game's own races vary (survey of the 1010 opponents of the stock
## San Diego races): the on / off flags and the numbers. Written as `\tKey value `.
const SETTING_FLAGS := ["DisabledAtStart", "RemoveAtEnd", "RespawnCop", "AttackPlayersOnly",
		"CopBehaveRam", "CopBehaveNudge", "CopBehaveBlock", "CopBehaveAlongside"]
const SETTING_NUMBERS := ["InitialSpeed", "ThrottleLimit", "ModValue"]
## The RubberBand block: `NumUsedRubberBand 7` + `RubberBand { 7 lines }` (0 and no block = no rubber band).
const NUM_RUBBER := "NumUsedRubberBand"
const RUBBER := "RubberBand"
const RUBBER_KEYS := ["RubberBandMinDist", "RubberBandMaxDist", "RubberBandMinThrottle", "RubberBandBehindMaxThrottle",
		"RubberBandMinSpeed", "RubberBandBehindMinDist", "RubberBandBehindMaxDist"]
## The most common values of the stock races (386 of 393 blocks).
const RUBBER_DEFAULTS := [25.0, 75.0, 0.6, 1.0, 70.0, 10.0, 25.0]

## The value of the top-level line `key` as text, "" when the opponent has no such line.
static func top_value(o: OpponentData, key: String) -> String:
	var i := _top_index(o.other_lines, key)
	if i == -1:
		return ""
	var tk := TextUtil.tokens(o.other_lines[i])
	return tk[1] if tk.size() > 1 else ""

static func _same_value(a: String, b: String) -> bool:
	if a == b:
		return true
	return a.is_valid_float() and b.is_valid_float() and absf(float(a) - float(b)) < 0.0000005

## Sets the top-level line `key` to `value` (a line is added, before the rubber band / personality part, if missing).
static func set_top_value(o: OpponentData, key: String, value: String) -> EditorCommand:
	var lines := o.other_lines
	var idx := _top_index(lines, key)
	if idx != -1:
		if _same_value(top_value(o, key), value):
			return null
		var old := lines[idx]
		var indent := old.substr(0, old.length() - old.lstrip(" \t").length())
		return OpponentLinesCommand.new(o, [{"lo": idx, "hi": idx + 1, "lines": ["%s%s %s " % [indent, key, value]]}], "Set %s" % key)
	var at := -1
	for anchor in [NUM_RUBBER, NUM_PERSONALITY, "NumCarAiInfo"]:
		at = _top_index(lines, anchor)
		if at != -1:
			break
	if at == -1:
		at = lines.size()
	return OpponentLinesCommand.new(o, [{"lo": at, "hi": at, "lines": ["\t%s %s " % [key, value]]}], "Set %s" % key)

## The rubber band block of `lines`: {num: index of NumUsedRubberBand or -1, header: index of `RubberBand` or -1,
## close: index of the block's `}` or -1, entries: [{index, key, value}]}.
static func _rubber(lines: Array[String]) -> Dictionary:
	var res := {"num": _top_index(lines, NUM_RUBBER), "header": -1, "close": -1, "entries": []}
	var h := _top_index(lines, RUBBER)
	if h == -1 or h + 1 >= lines.size() or lines[h + 1].strip_edges() != "{":
		return res
	var entries: Array = []
	var depth := 0
	for i in range(h + 1, lines.size()):
		var t := lines[i].strip_edges()
		if t == "{":
			depth += 1
		elif t == "}":
			depth -= 1
			if depth == 0:
				res["header"] = h
				res["close"] = i
				res["entries"] = entries
				return res
		elif t != "" and depth == 1:
			var tk := TextUtil.tokens(t)
			entries.append({"index": i, "key": tk[0], "value": tk[1] if tk.size() > 1 else ""})
	return res

static func has_rubber_band(o: OpponentData) -> bool:
	return _rubber(o.other_lines)["header"] != -1

## Value of rubber band entry `key` as text, "" if the opponent has no block / no such entry.
static func rubber_value(o: OpponentData, key: String) -> String:
	for e in _rubber(o.other_lines)["entries"]:
		if e["key"] == key:
			return str(e["value"])
	return ""

## Turns the rubber band on (a block with the usual values) or off (block removed, NumUsedRubberBand 0).
static func set_rubber_band(o: OpponentData, on: bool) -> EditorCommand:
	var lines := o.other_lines
	var r := _rubber(lines)
	var has_block: bool = r["header"] != -1
	if on == has_block:
		return null
	var num: int = r["num"]
	var ops: Array = []
	if not on:
		ops.append({"lo": r["header"], "hi": r["close"] + 1, "lines": []})
		if num != -1:
			ops.append({"lo": num, "hi": num + 1, "lines": ["\t%s 0 " % NUM_RUBBER]})
		return OpponentLinesCommand.new(o, ops, "Remove rubber band")
	var block: Array = ["\t%s %d " % [NUM_RUBBER, RUBBER_KEYS.size()], "\t" + RUBBER, "\t{"]
	for i in RUBBER_KEYS.size():
		block.append("\t\t%s %s " % [RUBBER_KEYS[i], TextUtil.f(RUBBER_DEFAULTS[i])])
	block.append("\t}")
	if num != -1:
		ops.append({"lo": num, "hi": num + 1, "lines": block})
	else:
		var at := -1
		for anchor in [NUM_PERSONALITY, "NumCarAiInfo"]:
			at = _top_index(lines, anchor)
			if at != -1:
				break
		if at == -1:
			at = lines.size()
		ops.append({"lo": at, "hi": at, "lines": block})
	return OpponentLinesCommand.new(o, ops, "Add rubber band")

## Sets rubber band entry `key` (null when the opponent has no block, or the value is the same).
static func set_rubber_value(o: OpponentData, key: String, value: String) -> EditorCommand:
	var lines := o.other_lines
	var r := _rubber(lines)
	if r["header"] == -1:
		return null
	for e in r["entries"]:
		if e["key"] == key:
			if _same_value(str(e["value"]), value):
				return null
			var old := lines[e["index"]]
			var indent := old.substr(0, old.length() - old.lstrip(" \t").length())
			return OpponentLinesCommand.new(o, [{"lo": e["index"], "hi": e["index"] + 1, "lines": ["%s%s %s " % [indent, key, value]]}], "Set %s" % key)
	var close: int = r["close"]
	return OpponentLinesCommand.new(o, [{"lo": close, "hi": close, "lines": ["\t\t%s %s " % [key, value]]}], "Set %s" % key)
