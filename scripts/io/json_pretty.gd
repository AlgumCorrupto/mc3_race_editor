class_name JsonPretty
extends RefCounted
## JSON writer tuned for readable, diff-friendly files: containers that only hold
## simple values (and fit on a line) stay on one line, everything else is
## indented with tabs, so editing one checkpoint changes one line.

const INLINE_MAX := 150

static func stringify(v: Variant, indent: int = 0) -> String:
	var pad := "\t".repeat(indent + 1)
	var end_pad := "\t".repeat(indent)
	if v is Dictionary:
		var d: Dictionary = v
		if d.is_empty():
			return "{}"
		if _is_flat(d):
			var inl := _inline(d)
			if inl.length() <= INLINE_MAX:
				return inl
		var parts := PackedStringArray()
		for k in d:
			parts.append("%s%s: %s" % [pad, JSON.stringify(str(k)), stringify(d[k], indent + 1)])
		return "{\n" + ",\n".join(parts) + "\n" + end_pad + "}"
	if v is Array:
		var a: Array = v
		if a.is_empty():
			return "[]"
		if _is_flat(a):
			var inl2 := _inline(a)
			if inl2.length() <= INLINE_MAX:
				return inl2
		var parts2 := PackedStringArray()
		for e in a:
			parts2.append(pad + stringify(e, indent + 1))
		return "[\n" + ",\n".join(parts2) + "\n" + end_pad + "]"
	return JSON.stringify(v)

static func _is_container(v: Variant) -> bool:
	return v is Dictionary or v is Array

## Flat = holds only scalars, or (for dictionaries) scalars and arrays of scalars.
static func _is_flat(v: Variant) -> bool:
	if v is Dictionary:
		for k in v:
			var x: Variant = v[k]
			if x is Dictionary:
				return false
			if x is Array:
				for y in x:
					if _is_container(y):
						return false
		return true
	for x in v:
		if _is_container(x):
			return false
	return true

static func _inline(v: Variant) -> String:
	if v is Dictionary:
		var parts := PackedStringArray()
		for k in v:
			parts.append("%s: %s" % [JSON.stringify(str(k)), _inline(v[k])])
		return "{" + ", ".join(parts) + "}"
	if v is Array:
		var parts2 := PackedStringArray()
		for e in v:
			parts2.append(_inline(e))
		return "[" + ", ".join(parts2) + "]"
	return JSON.stringify(v)
