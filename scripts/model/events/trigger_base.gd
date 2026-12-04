class_name TriggerBase
extends RefCounted
## BOILERPLATE - not used anywhere yet and nothing in it is implemented.
##
## Planned base class of everything that can FIRE: TriggerLine (crossed by a vehicle) and
## TimedTrigger (fires after a delay). What both share lives here: randomness, how many times it
## may fire, the laps it is active in, and its connections to events.
##
## Today a trigger is a TriggerData (kind LINE / TIMER) with its events as raw EventData lines, and
## that is what the race file / project file code reads and writes. The scripts in this folder are
## the shape it is meant to grow into; see docs/SCRIPTED_EVENTS.md for how they map to TriggerData.
##
##   TriggerBase  (this)
##     |- TriggerLine       two points, flag, who may trigger it
##     `- TimedTrigger      fires after `timer`
##   TriggerConnection      one link  trigger -> event (+ the link's own values)
##   ScriptedEvent          something a trigger can start
##     `- ControlledAmbient   spawns a traffic vehicle (va) that follows a path

var uid: String = IdUtil.make("tr") ## stable id (project file)
var randomness: float = 1.0 ## TriggerData.randomness
var min_triggered: int = -1 ## TriggerData.min_triggered
var max_triggered: int = -1 ## TriggerData.max_triggered
var laps_active: Array[String] = ["1  1 "] ## raw lines inside LapsActive { }, like TriggerData.laps_active
var connections: Array[TriggerConnection] = [] ## what this trigger starts when it fires

## Project file kind: &"line" / &"timer" (what ProjectFile writes as "kind").
func kind_name() -> StringName:
	return &""

## TODO: the `Trigger { ... }` block of the .rac (TriggerData.serialize()).
func serialize() -> PackedStringArray:
	return PackedStringArray()

## TODO: the project file entry (ProjectFile._trigger_to_dict()).
func to_dict() -> Dictionary:
	return {}

## TODO: bridge while TriggerData is still what RaceData stores.
func to_trigger_data() -> TriggerData:
	return null
