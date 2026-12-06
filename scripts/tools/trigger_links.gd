class_name TriggerLinks
extends RefCounted
## Everything about "which trigger starts which event" in one place, shared by the Trigger graph panel, the 3D
## renderer (link lines) and the tests. Nothing here draws.
##
## A link is one `EventData` (`Event <type> <args>`) inside a trigger's `events`. The kinds the editor can resolve to
## something it knows are the "start targets":
##   type 10  first argument = index of a ControlledAmbient in RaceData.ambients (looks like it in the sample races,
##            NOT VERIFIED, see docs/SCRIPTED_EVENTS.md)
##   type 12  first argument = index of a ControlledTrain (tram) in RaceData.trains. Checked on the sample races: type 12
##            only occurs in the 33 races that have trams, the index is always below the number of trams, and every tram
##            of those races is started by at least one trigger. NOT verified in the game.
##   type 16  PROBABLE opponent nitro: first argument = index of an OpponentData in RaceData.opponents. Same layout as the MC2
##            exporter's nitro trigger (`Event 15 <opponent index> 4 0.000000 -111 -222`); in the sample races the index is
##            always below the number of opponents and the same line is repeated once per racer (0-6). NOT verified in the game.
## Every other type (22) is kept raw. All changes go through Editor.history, so each one is ONE undo step.

const EVENT_AMBIENT := 10
const EVENT_TRAIN := 12
const EVENT_NITRO := 16 ## probable, see above

## What follows the tram index in a NEW `Event 12`. Taken from the sample races (`Event 12  0  -1  0.000000  -111  -222`, 36 of
## the 41 lines; the others differ only in the 3rd / 2nd value).
## What follows the ambient index in a NEW `Event 10` when the race has none to copy from. Every `Event 10` of the sample
## races has these four values (`Event 10  0  -1  0.000000  -111  -222`); a bare `Event 10  0` is not read by the game.
const AMBIENT_ARGS_AFTER_INDEX: Array[String] = ["-1", "0.000000", "-111", "-222"]

const TRAIN_ARGS_AFTER_INDEX: Array[String] = ["-1", "0.000000", "-111", "-222"]

## What follows the opponent index in a NEW `Event 16` (3076 of the 3089 lines of the sample races have `4` after the index;
## the other 13 have `-1`; what the 4 means is not known).
const NITRO_ARGS_AFTER_INDEX: Array[String] = ["4", "0.000000", "-111", "-222"]
## The same line aimed at an opponent that has `DisabledAtStart 1`: in the 56 San Diego sample races that have such opponents,
## 18 of the 19 `Event 16` lines that point at one carry `-1` after the index (against 14 of 3106 for the others), so
## `-1` is "enable / bring in this opponent": tested in the game (a cop with `DisabledAtStart 1` appears when its trigger fires).
const ENABLE_ARGS_AFTER_INDEX: Array[String] = ["-1", "0.000000", "-111", "-222"]

## New timers start here (the unit of `Timer` is not confirmed, the sample races use small whole numbers).
const DEFAULT_TIMER := 5.0

# ----------------------------------------------------------------- reading

## Every trigger of the race: timed ones first (by their timer, then file order), then the lines (file order).
static func all_triggers(race: RaceData = null) -> Array[TriggerData]:
	var r := race if race != null else Editor.race
	var timers: Array[TriggerData] = []
	timers.append_array(r.timer_triggers)
	# Stable: equal timers keep their file order.
	var order := {}
	for i in timers.size():
		order[timers[i]] = i
	timers.sort_custom(func(a: TriggerData, b: TriggerData) -> bool:
		if is_equal_approx(a.timer, b.timer):
			return order[a] < order[b]
		return a.timer < b.timer)
	var out: Array[TriggerData] = []
	out.append_array(timers)
	out.append_array(r.triggers)
	return out

## True for the things a trigger can start (ControlledAmbient, ControlledTrain, OpponentData for the probable nitro event).
static func is_target(item: Object) -> bool:
	return item is ControlledAmbient or item is ControlledTrain or item is OpponentData

## The `Event` type that starts `target`.
static func event_type_for(target: Object) -> int:
	if target is ControlledTrain:
		return EVENT_TRAIN
	if target is OpponentData:
		return EVENT_NITRO
	return EVENT_AMBIENT

## The list of the race that the number of an event of `type_id` counts in.
static func _list_for(type_id: int, race: RaceData) -> Array:
	match type_id:
		EVENT_TRAIN:
			return race.trains
		EVENT_NITRO:
			return race.opponents
	return race.ambients

## The number an `Event 10` / `Event 12` / `Event 16` carries, or -1 when `e` is another type or has no usable number.
static func target_index(e: EventData) -> int:
	if (e.type_id != EVENT_AMBIENT and e.type_id != EVENT_TRAIN and e.type_id != EVENT_NITRO) or e.args.is_empty() or not e.args[0].is_valid_int():
		return -1
	return int(e.args[0])

## The ambient, tram or opponent `e` starts, or null (other type, number out of range).
static func target_of(e: EventData, race: RaceData = null) -> Object:
	var r := race if race != null else Editor.race
	var i := target_index(e)
	if i < 0:
		return null
	var list := _list_for(e.type_id, r)
	if i >= list.size():
		return null
	return list[i]

## The ambient index an `Event 10` points at, or -1 when `e` is another type or has no usable number.
static func ambient_index(e: EventData) -> int:
	if e.type_id != EVENT_AMBIENT or e.args.is_empty() or not e.args[0].is_valid_int():
		return -1
	return int(e.args[0])

## The ambient `e` starts, or null (other type, number out of range).
static func ambient_of(e: EventData, race: RaceData = null) -> ControlledAmbient:
	var r := race if race != null else Editor.race
	var i := ambient_index(e)
	if i < 0 or i >= r.ambients.size():
		return null
	return r.ambients[i]

## The `Event` of `t` that starts `target` (an ambient: `Event 10`, a tram: `Event 12`, an opponent: `Event 16`), or null.
static func event_for(t: TriggerData, target: Object, race: RaceData = null) -> EventData:
	var r := race if race != null else Editor.race
	var type_id := event_type_for(target)
	var idx := _list_for(type_id, r).find(target)
	if idx == -1:
		return null
	for e in t.events:
		if e.type_id == type_id and target_index(e) == idx:
			return e
	return null

static func is_linked(t: TriggerData, target: Object, race: RaceData = null) -> bool:
	return event_for(t, target, race) != null

## True when at least one trigger starts the ambient. This IS the ambient's "needs trigger" flag: the export writes 1
## for a started ambient and 0 for one that no trigger starts (there is no switch for it in the editor).
static func is_started(a: ControlledAmbient, race: RaceData = null) -> bool:
	for t in all_triggers(race):
		if event_for(t, a, race) != null:
			return true
	return false

## Triggers that start `target` (an ambient, a tram or an opponent), in all_triggers() order.
static func triggers_for(target: Object, race: RaceData = null) -> Array[TriggerData]:
	var out: Array[TriggerData] = []
	for t in all_triggers(race):
		if event_for(t, target, race) != null:
			out.append(t)
	return out

## Ambients that `t` starts, in event order (an ambient started twice is listed once).
static func ambients_of(t: TriggerData, race: RaceData = null) -> Array[ControlledAmbient]:
	var out: Array[ControlledAmbient] = []
	for e in t.events:
		var a := ambient_of(e, race)
		if a != null and not out.has(a):
			out.append(a)
	return out

## Trams that `t` starts, in event order (a tram started twice is listed once).
static func trains_of(t: TriggerData, race: RaceData = null) -> Array[ControlledTrain]:
	var out: Array[ControlledTrain] = []
	for e in t.events:
		if e.type_id != EVENT_TRAIN:
			continue
		var tr := target_of(e, race) as ControlledTrain
		if tr != null and not out.has(tr):
			out.append(tr)
	return out

## Opponents that `t` gives the probable nitro event to (`Event 16`), in event order.
static func opponents_of(t: TriggerData, race: RaceData = null) -> Array[OpponentData]:
	var out: Array[OpponentData] = []
	for e in t.events:
		if e.type_id != EVENT_NITRO:
			continue
		var o := target_of(e, race) as OpponentData
		if o != null and not out.has(o):
			out.append(o)
	return out

## The trigger that owns event `e`, or null.
static func owner_of(e: EventData, race: RaceData = null) -> TriggerData:
	for t in all_triggers(race):
		if t.events.has(e):
			return t
	return null

## Short text for an event that is not an ambient start: `type 22: 87 0 -4.0 278 -1`.
## Type 16 (the opponent event) is shown as `ControlledOpponents: ...`.
static func raw_text(e: EventData) -> String:
	var head := "ControlledOpponents" if e.type_id == EVENT_NITRO else "type %d" % e.type_id
	return "%s: %s" % [head, " ".join(e.args)] if not e.args.is_empty() else head

## What is probably wrong with the links: [{ "text": String, "item": Object }].
static func warnings(race: RaceData = null) -> Array[Dictionary]:
	var r := race if race != null else Editor.race
	var out: Array[Dictionary] = []
	# Every tram of the sample races is started by a trigger (33 of 33 races), so one that is not is probably a mistake.
	for i in r.trains.size():
		if triggers_for(r.trains[i], r).is_empty():
			out.append({"text": "Tram %d is not started by any trigger" % i, "item": r.trains[i]})
	for t in all_triggers(r):
		for e in t.events:
			if e.type_id == EVENT_AMBIENT:
				var idx := ambient_index(e)
				if idx < 0 or idx >= r.ambients.size():
					out.append({"text": "%s starts ambient %s, which does not exist" % [label(t, r), e.args[0] if not e.args.is_empty() else "?"], "item": t})
			elif e.type_id == EVENT_NITRO:
				var oidx := target_index(e)
				if oidx < 0 or oidx >= r.opponents.size():
					out.append({"text": "%s has a nitro event (16) for opponent %s, which does not exist" % [label(t, r), e.args[0] if not e.args.is_empty() else "?"], "item": t})
			elif e.type_id == EVENT_TRAIN:
				var tidx := target_index(e)
				if tidx < 0 or tidx >= r.trains.size():
					out.append({"text": "%s starts tram %s, which does not exist" % [label(t, r), e.args[0] if not e.args.is_empty() else "?"], "item": t})
		if t.kind == TriggerData.Kind.TIMER and t.events.is_empty():
			out.append({"text": "%s has no events" % label(t, r), "item": t})
	return out

static func label(t: TriggerData, race: RaceData = null) -> String:
	var r := race if race != null else Editor.race
	if t.kind == TriggerData.Kind.TIMER:
		return "Timer %d" % r.timer_triggers.find(t)
	return "Trigger %d" % r.triggers.find(t)

# ---------------------------------------------------------------- changing

## The args a new `Event 10 <index>` gets: copied from an existing one of the race (so whatever follows the index in
## the sample races is kept), else just the index.
static func _ambient_args(index: int, race: RaceData) -> PackedStringArray:
	for t in all_triggers(race):
		for e in t.events:
			if e.type_id == EVENT_AMBIENT and e.args.size() > 1: # skip short ones (saved by older versions)
				var a := e.args.duplicate()
				a[0] = str(index)
				return a
	var d := PackedStringArray([str(index)])
	d.append_array(PackedStringArray(AMBIENT_ARGS_AFTER_INDEX))
	return d

## The args a new `Event 12 <index>` gets: the index plus what the sample races have after it.
static func _train_args(index: int) -> PackedStringArray:
	var a := PackedStringArray([str(index)])
	a.append_array(PackedStringArray(TRAIN_ARGS_AFTER_INDEX))
	return a

## The args a new `Event 16 <index>` gets: the index plus what the sample races have after it.
static func _nitro_args(index: int, target: OpponentData = null) -> PackedStringArray:
	var a := PackedStringArray([str(index)])
	var after := ENABLE_ARGS_AFTER_INDEX if is_disabled_at_start(target) else NITRO_ARGS_AFTER_INDEX
	a.append_array(PackedStringArray(after))
	return a

## True when `o` has `DisabledAtStart 1`: it is not in the race until something brings it in.
static func is_disabled_at_start(o: OpponentData) -> bool:
	return o != null and OpponentTraits.top_value(o, "DisabledAtStart") == "1"

## "When `t` fires, start `target`" (ONE undo step): `Event 10 <index>` for an ambient, `Event 12 <index>` for a tram,
## `Event 16 <index>` for an opponent (probable nitro).
## Returns the new event, or null if they are already linked / `target` is not in the race.
static func link(t: TriggerData, target: Object) -> EventData:
	var race := Editor.race
	if not is_target(target):
		return null
	var type_id := event_type_for(target)
	var idx := _list_for(type_id, race).find(target)
	if idx == -1 or is_linked(t, target, race):
		return null
	var e := EventData.new()
	e.type_id = type_id
	var undo_text := "Connect trigger to ambient"
	match type_id:
		EVENT_TRAIN:
			e.args = _train_args(idx)
			undo_text = "Connect trigger to tram"
		EVENT_NITRO:
			var opp := target as OpponentData
			e.args = _nitro_args(idx, opp)
			undo_text = "Connect trigger to opponent (enable)" if is_disabled_at_start(opp) else "Connect trigger to opponent (nitro)"
		_:
			e.args = _ambient_args(idx, race)
	Editor.history.execute(ArrayInsertCommand.new(t.events, e, -1, undo_text))
	return e

## Remove one link (ONE undo step).
static func unlink(t: TriggerData, e: EventData) -> void:
	if t.events.has(e):
		Editor.history.execute(ArrayRemoveCommand.new(t.events, e, "Disconnect trigger"))

## A new timed trigger at the end of the race's list (ONE undo step).
static func add_timer(value: float = DEFAULT_TIMER) -> TriggerData:
	var t := TriggerData.new()
	t.kind = TriggerData.Kind.TIMER
	t.timer = value
	Editor.history.execute(ArrayInsertCommand.new(Editor.race.timer_triggers, t, -1, "Add timer trigger"))
	return t

## Delete a trigger of either kind with all its links (ONE undo step).
static func delete_trigger(t: TriggerData) -> void:
	var arr: Array = Editor.race.timer_triggers if t.kind == TriggerData.Kind.TIMER else Editor.race.triggers
	if arr.has(t):
		Editor.history.execute(ArrayRemoveCommand.new(arr, t, "Delete timer trigger" if t.kind == TriggerData.Kind.TIMER else "Delete trigger"))

## Call BEFORE removing `doomed` from `list` (the race's ambients / trams): the `Event` lines of `type_id` that start a
## doomed one are removed from their triggers, and the number of every other one that counts past a doomed one is
## lowered, so the remaining links keep pointing at the same ambient / tram. Goes into the caller's undo step
## (call it inside begin_group). Returns how many event lines were removed or renumbered.
static func detach_deleted(type_id: int, list: Array, doomed: Array) -> int:
	var gone := {}
	for d in doomed:
		var i := list.find(d)
		if i != -1:
			gone[i] = true
	if gone.is_empty():
		return 0
	var changed := 0
	for t in all_triggers():
		for e in t.events.duplicate():
			if e.type_id != type_id:
				continue
			var idx := target_index(e)
			if idx < 0:
				continue
			if gone.has(idx):
				Editor.history.execute(ArrayRemoveCommand.new(t.events, e, "Disconnect trigger"))
				changed += 1
				continue
			var shift := 0
			for g in gone:
				if g < idx:
					shift += 1
			if shift > 0:
				var args = e.args.duplicate()
				args[0] = str(idx - shift)
				Editor.history.execute(SetPropertyCommand.new(e, &"args", args, "Renumber trigger event"))
				changed += 1
	return changed
