class_name IdUtil
extends RefCounted
## Stable ids for race objects. They never change when objects are reordered, so
## the project file, selection and cross-references can rely on them.

static func make(prefix: String) -> String:
	return "%s_%08x%04x" % [prefix, randi(), randi() & 0xFFFF]
