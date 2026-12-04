class_name ScriptedEvent
extends RefCounted
## Base class of anything a trigger can start: a ControlledAmbient today, later whatever else the
## `Event` lines target (ResetProp, trains, cutscenes ... the type ids seen in the samples are
## 10, 12, 16 and 22). The name is ScriptedEvent because EventData is already the raw
## `Event ...` line of a trigger (that is a TriggerConnection in the new model).
##
## Triggers are fired by vehicles (the player, opponents, ambient vehicles), so events that need
## the world (a position to draw, a path to show) override world_position().

var uid: String = IdUtil.make("ev") ## stable id (project file)

## Project file kind, e.g. &"controlled_ambient".
func kind_name() -> StringName:
	return &""

## The type id of the `Event` lines that start this kind of event; -1 = not known.
func event_type_id() -> int:
	return -1

## Where it sits in the world (selection, drawing, link lines from a trigger). null = nowhere.
func world_position() -> Variant:
	return null

## TODO: the block / lines of the .rac.
func serialize() -> PackedStringArray:
	return PackedStringArray()

## TODO: the project file entry.
func to_dict() -> Dictionary:
	return {}
