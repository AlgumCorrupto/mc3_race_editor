class_name TextUtil
extends RefCounted
## Small helpers shared by the race file reader/writer.

static func tokens(line: String) -> PackedStringArray:
	var out := PackedStringArray()
	for p in line.split(" ", false):
		for q in p.split("\t", false):
			var s := q.strip_edges()
			if s != "":
				out.append(s)
	return out

## Fixed 6-decimal float, matching the game's own files.
static func f(v: float) -> String:
	return "%f" % v

## "x\ty\tz" with 6 decimals.
static func v3(v: Vector3) -> String:
	return "%f\t%f\t%f" % [v.x, v.y, v.z]

## `lines[open_idx]` must be "{". Returns the lines strictly between it and its
## matching "}" (nesting aware). Returns [] if there is no block there.
static func take_block(lines: Array[String], open_idx: int) -> Array[String]:
	var out: Array[String] = []
	if open_idx >= lines.size() or lines[open_idx].strip_edges() != "{":
		return out
	var depth := 0
	for i in range(open_idx, lines.size()):
		var s := lines[i].strip_edges()
		if s == "{":
			depth += 1
			if depth == 1:
				continue
		elif s == "}":
			depth -= 1
			if depth == 0:
				return out
		out.append(lines[i])
	return out # unterminated block: return what we have
