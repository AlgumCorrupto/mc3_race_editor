class_name TriggerConnection
extends RefCounted
## BOILERPLATE - not used anywhere yet and nothing in it is implemented.
##
## One link "when `trigger` fires, start `event`", plus the values that belong to the LINK and not
## to the event (so one event can be started by several triggers, each in its own way).
##
## In the .rac a link is an `Event <type> <a> <b> <c> <d> <e>` line inside the Trigger block, and the
## target is named by an index, not by an object. In the Detroit sample races the `Event 10` lines
## of one trigger each carry a number that counts 0, 1, 2 ... in step with the ControlledAmbient
## blocks, i.e. it looks like the index of the ControlledAmbient to start. NOT VERIFIED.
## What the other numbers mean, and what the type ids 12 / 16 / 22 start, is not known yet.

var trigger: TriggerBase
var event: ScriptedEvent
## Fields of the `Event` line that are not understood yet, kept raw so saving never loses them
## (like EventData.args).
var args: PackedStringArray = PackedStringArray()

## TODO: the `Event ...` line for the .rac. Needs the index of `event` in its list in the race.
func serialize(_event_index: int) -> String:
	return ""
