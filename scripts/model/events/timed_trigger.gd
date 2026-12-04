class_name TimedTrigger
extends TriggerBase
## BOILERPLATE - not used anywhere yet and nothing in it is implemented.
## A trigger that fires after `timer`. Same data as a TriggerData of kind TIMER.

var timer: float = 0.0 ## the value of the `Timer` entry (unit not confirmed)

func kind_name() -> StringName:
	return &"timer"
