class_name SetPropertyCommand
extends EditorCommand
## Generic "set obj.property = value" edit. Covers most inspector edits and
## moving things (position). Consecutive edits to the same property merge, so
## dragging a spin box or a gizmo is a single undo step.

var target: Object
var property: StringName
var old_value: Variant
var new_value: Variant

func _init(p_target: Object, p_property: StringName, p_new_value: Variant, p_description: String = "") -> void:
	target = p_target
	property = p_property
	new_value = p_new_value
	old_value = p_target.get(p_property)
	description = p_description if p_description != "" else "Set %s" % p_property
	merge_key = "set:%d:%s" % [p_target.get_instance_id(), p_property]

func do_it(_race: RaceData) -> void:
	target.set(property, new_value)

func undo_it(_race: RaceData) -> void:
	target.set(property, old_value)

func try_merge(other: EditorCommand) -> bool:
	if other is SetPropertyCommand and other.target == target and other.property == property:
		new_value = other.new_value
		return true
	return false
