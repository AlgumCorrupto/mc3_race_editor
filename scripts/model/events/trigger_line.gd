class_name TriggerLine
extends TriggerBase
## BOILERPLATE - not used anywhere yet and nothing in it is implemented.
## A trigger that fires when a vehicle crosses the segment line_a -> line_b.
## Same data as a TriggerData of kind LINE.

var line_a := Vector3.ZERO
var line_b := Vector3.ZERO
var line_flag: int = 1 ## the number after the two points of the `Line` entry (meaning unknown)
## Raw text inside TriggerBy { }, e.g. "PlayerTriggered 1  OpponentTriggered  -2 ".
## TODO: split into who may trigger it (player / opponents / ambient vehicles ...) once known.
var trigger_by: String = "PlayerTriggered 1  OpponentTriggered  0  ResetProp -2 "

func kind_name() -> StringName:
	return &"line"

## TODO: does a vehicle moving from `from` to `to` cross the line (editor-side preview / tests).
func crosses(_from: Vector3, _to: Vector3) -> bool:
	return false
