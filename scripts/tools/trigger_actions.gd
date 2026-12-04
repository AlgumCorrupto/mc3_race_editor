class_name TriggerActions
extends RefCounted
## Undoable trigger line operations used by the Scripted Events tool (placing) and the Edit tool
## (properties, move, delete).
##
## A trigger line is a TriggerData of kind LINE: two 3D points (line_a, line_b) and the
## properties the .rac keeps for it (flag, TriggerBy, randomness, min / max triggered, events,
## laps active). Nothing here touches the events of a trigger.

## Shorter than this (metres, between the two points) is a click that did not move: not a line.
const MIN_LENGTH := 0.5

## "TriggerBy" keys seen in the sample races, e.g. `PlayerTriggered 1  OpponentTriggered  -2`.
const KEY_PLAYER := "PlayerTriggered"
const KEY_OPPONENT := "OpponentTriggered"
const KEY_RESET_PROP := "ResetProp"

## A new, not yet inserted trigger line. Everything but the two points is TriggerData's default.
static func create_line(a: Vector3, b: Vector3) -> TriggerData:
	var t := TriggerData.new()
	t.kind = TriggerData.Kind.LINE
	t.line_a = a
	t.line_b = b
	return t

## Append a finished line to the race (ONE undo step) and return it.
static func add_line(a: Vector3, b: Vector3) -> TriggerData:
	var t := create_line(a, b)
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.triggers, t, -1, "Add trigger line"))
	return t

static func selected_lines() -> Array[TriggerData]:
	var out: Array[TriggerData] = []
	for it in Editor.selection:
		if it is TriggerData and (it as TriggerData).kind == TriggerData.Kind.LINE:
			out.append(it)
	return out

## Delete the selected trigger lines (ONE undo step). False if none was selected.
static func delete_selected() -> bool:
	var doomed := selected_lines()
	if doomed.is_empty():
		return false
	Editor.history.begin_group("Delete trigger lines" if doomed.size() > 1 else "Delete trigger line")
	for t in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(Editor.race.triggers, t, "Delete trigger line"))
	Editor.history.end_group()
	return true

# ----------------------------------------------------------------- TriggerBy

## The raw "TriggerBy" text is kept as a string (TriggerData.trigger_by); these read / write one
## `Key value` pair of it and leave every other token alone.
static func trigger_by_has(t: TriggerData, key: String) -> bool:
	var tk := TextUtil.tokens(t.trigger_by)
	for i in range(0, tk.size() - 1):
		if tk[i] == key:
			return true
	return false

static func trigger_by_get(t: TriggerData, key: String, fallback: int = 0) -> int:
	var tk := TextUtil.tokens(t.trigger_by)
	for i in range(0, tk.size() - 1):
		if tk[i] == key:
			return int(tk[i + 1])
	return fallback

## The TriggerBy text with `key` set to `value` (the pair is appended if it was not there).
static func trigger_by_with(t: TriggerData, key: String, value: int) -> String:
	var tk := TextUtil.tokens(t.trigger_by)
	for i in range(0, tk.size() - 1):
		if tk[i] == key:
			tk[i + 1] = str(value)
			return " ".join(tk) + " "
	tk.append(key)
	tk.append(str(value))
	return " ".join(tk) + " "
