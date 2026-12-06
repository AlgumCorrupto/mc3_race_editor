# Scripted events - trigger lines and the planned event model

## What works now: the Trigger line subtool

**Scripted Events tool (key 5) > Trigger line**

* Click once: first end of the line. Click again: second end, the line is finished.
  Both points snap to the bound (Snap). A rubber band shows the line while you move.
* Esc / Backspace / Del cancels the line being drawn. Clicks closer than 0.5 m are ignored.
* The finished line is ONE undo step and is selected. It stays in the subtool, so the next click starts the next line.

**Edit tool (key 2)** with a trigger line selected (Select tool or right after placing it):

* **Move** - drag an end of the line to move that end, or the line anywhere else to move it whole (snaps to the bound).
* **Delete** - click a line (or Del).
* **Row 3** - Flag, Player / Opponent / Reset prop (the `TriggerBy` pairs), Randomness, Min / Max triggered, and the
  number of events (shown only; editing events is not done yet).

New lines are a plain `TriggerData` (kind LINE) with its defaults, so they are saved in the project file and written to
the `.rac` like the lines read from a race. Code: `scripts/tools/scripted_events_tool.gd`, `trigger_actions.gd`,
`trigger_edit_options.gd`, the Edit tool hooks in `edit_tool.gd`, and `tests/trigger_test.gd`.

## Connect subtool (connecting triggers to events in the 3D view)

**Scripted Events tool (key 5) > Connect**

* **Anchor**: the trigger or ambient the next clicks connect to. Click a trigger line or an ambient to make it the anchor (it is also
  selected, so its links turn yellow). Selecting one anywhere else (outliner, Edit tool, Trigger Graph) sets the anchor too.
* **Connect / disconnect**: with a trigger as anchor, click ambients: each click adds `Event 10 <index>` to the trigger, clicking one
  that is already connected removes it. With an ambient as anchor, click trigger lines the same way. One undo step per click. A yellow
  rubber band follows the cursor from the anchor.
* **Timed triggers** have no place in the world: pick one in the row 3 drop-down (it becomes the anchor, or connects / disconnects when an
  ambient is the anchor). **Add timer** creates one and makes it the anchor; its time is edited in the Trigger Graph.
* **Row 3** also shows what the anchor is connected to now (ambients, plus how many other raw events a trigger has). Esc / **Clear anchor**
  clears it.

Code: `scripted_events_tool.gd` (`click_trigger`, `click_target`, anchor), `connect_tool_options.gd`, `trigger_links.gd` (link / unlink).

**Trams** connect the same way: click a trigger line, then trams (or the other way round). A tram link is `Event 12 <tram index> -1 0.000000 -111 -222`
(`TriggerLinks.EVENT_TRAIN`). Evidence from the 234 sample races: type 12 occurs ONLY in the 33 races that have `ControlledTrain` blocks, its first
argument is always below the number of trams, and every tram of those races is started by at least one trigger (37 line triggers, 4 timed ones; one race
has two triggers for the same tram). So a tram that no trigger starts is reported as a warning. Not verified in the game. The 2nd argument
(`-1`, once `5`) and the 3rd (`0.0` or `-3.0`) are unknown and new links use `-1` / `0.000000`. Deleting a tram that is not the last shifts the numbers
of the ones after it (the status bar warns, like for ambients). The Trigger Graph does not show trams yet: it still lists `Event 12` as a raw event.

**Changing a link's action:** in the Trigger Graph, click the link to an opponent (its curve or its "other event" card): a row appears with an **Action** menu, *Enable opponent (-1)* or *Nitro? (4)*, which rewrites the number after the opponent index (one undo step). Any other value is shown as *Other (n)*.

**Opponents (probable nitro, `Event 16`)**: the Connect subtool also links a trigger to an opponent: `Event 16 <opponent index> 4 0.000000 -111 -222`
(`TriggerLinks.EVENT_NITRO`). Evidence, NOT verified in the game: the MC2 exporter (`export_builder.py`) writes its per-opponent nitro triggers as
`Event 15 <opponent index> 4 0.000000 -111 -222`, the same layout; in the 62 sample races that use type 16 every trigger has exactly one such event
(3088 of 3089), the index is always below the number of opponents (racers 0-6, cops / blockers never), and 374 trigger lines are repeated once per racer.
**Disabled opponents:** an opponent with `DisabledAtStart 1` (63 in the 56 San Diego sample races that have any, nearly all cops) is linked as `Event 16 <index> -1 0.000000 -111 -222`
(`TriggerLinks.ENABLE_ARGS_AFTER_INDEX`): 18 of the 19 `Event 16` lines that point at one have `-1`, against 14 of 3106 for the others, so `-1` is "enable / bring in
this opponent": **verified in the game** (a cop with `DisabledAtStart 1` appears when its trigger fires). The Connect row says `[enable]` instead of `[nitro?]` for these. The `4` variant is still unverified; 45 of the 63 disabled opponents have no trigger pointing at them at all.
Unknown: the meaning of the `4` (3076 lines; 13 have `-1`), and what `OpponentTriggered` in the trigger's `TriggerBy` means next to the event index (it is 0 on
many lines whose index is 1-6). A race has dozens of these, so the link lines to the opponents are drawn only while the trigger or the opponent is
selected. Deleting an opponent that is not the last shifts the numbers of the ones after it (status bar warning). The Trigger Graph still lists them as raw events.

## Trigger graph (View > Trigger Graph)

A panel under the 3D view that shows every trigger and what it starts, and lets you connect them.

* **Left column**: the timed triggers first, sorted by their timer, each with a bar on one shared time axis (0, half, max), so what
  fires when reads off the screen. Then the trigger lines. Each card shows how many events the trigger has.
* **Right column**: the controlled ambients (a note saying whether a trigger starts the vehicle), then every
  `Event` line the editor cannot resolve (type 12 = trams, 16, 22 ... kept raw: the graph does not resolve trams yet, the Connect subtool does), then ambients that are named but do not exist.
* **Curves**: one per `Event` line. The ones of the selected trigger / ambient (or the one under the mouse) are bright, the rest fade.
* **Connect**: drag from the dot of a trigger onto an ambient, or from an ambient onto a trigger. This adds `Event 10 <index>` to the
  trigger (one undo step). If the race already has an `Event 10`, its other arguments are copied, else only the index is written.
* **Disconnect**: click a curve (or an "Other events" card), press Del (or the Unlink button / Delete).
* **Delete a connected ambient, tram or trigger**: select it (card or 3D view) and press Del or the Delete button. Its `Event` lines are removed with it and the numbers of the later ambients / trams are lowered, so the remaining links keep pointing at the same ones. One undo step.
* **Add timer** creates a timed trigger (the editor could not make one before). Row 2 edits the selected trigger: timer, randomness,
  min / max triggered, Delete. Timed triggers have no place in the world, so this panel is where they are edited.
* **Selected only** shows just the selected triggers / ambients and what they are connected to (for races with many ambients).
* **Warnings** (tooltip lists them): an ambient that needs a trigger and has none; a link to an ambient number that does not exist
  (what deleting an ambient in the middle leaves behind); a timer without events.
* **In the 3D view**: a faint orange line from each trigger line to the ambients it starts (yellow while either is selected), and a
  "starts at Timer 2: 12" label over an ambient while it or its timer is selected.

Code: `scripts/tools/trigger_links.gd` (all link logic, undoable), `scripts/ui/trigger_graph_view.gd` (drawing, mouse),
`scripts/ui/trigger_graph_panel.gd` (toolbar, edit row), `RaceRenderer._trigger_links`, `tests/trigger_graph_test.gd`.
It rests on the same unverified guess as everything else here: `Event 10 N` starts ambient N (see the open questions below).

## Controlled ambient subtool (implemented)

**Scripted Events tool (key 5) > Controlled ambient**

* **First click**: puts the vehicle on the ground (snapped to the bound). Keep the button held and drag to turn it (yaw; Shift = 15
  degree steps). Without a drag the vehicle turns towards the first path node.
* **Following clicks**: one path node each (rubber band from the last node). Enter / double click finishes, Esc cancels, Backspace
  removes the last node (none left: the vehicle). Switching subtool or tool finishes the ambient.
* **Row 3**: model, path speed, motion path type. Changing them while placing updates the ambient being placed.
* The result is ONE undo step (`AmbientActions.add`) and is selected.

**Edit tool (key 2)** with an ambient selected: Move (Alt: with its path), Rotate, Path nodes (drag / insert on a segment / Shift+click
delete / Ctrl+click append), Speed (drag up / down), Delete; row 3 has model, speed, heading and path type.

Code: `scripts/model/events/controlled_ambient.gd` (model, parse, write), `scripts/tools/scripted_events_tool.gd` (placing),
`ambient_actions.gd`, `ambient_util.gd`, `ambient_tool_options.gd`, `ambient_edit_options.gd`, the Edit tool hooks in `edit_tool.gd`,
`scripts/viewport/ambient_draw.gd` + `race_renderer.gd` (drawing), `tests/ambient_test.gd`.

Model notes (checked on the 3830 sample blocks): the first node of the file sits on `PosDir` in 99.9% of them, so the editor keeps it as
the vehicle itself (`start_linked`); the speed is the number after the model in `Properties`; the 3rd value of the node lines is 1.0 or
10.0 for a whole race and does not follow the speed. Node directions are worked out from the path (towards the next node, bisector in the
middle) when the path is new or was edited, and kept as read otherwise.

## Controlled tram subtool (implemented)

**Scripted Events tool (key 5) > Controlled tram**: press puts a tram (`ControlledTrain`) on the ground, drag turns it, release adds it.
The block has no path (only `PosDir` and `Properties <speed>` in all 33 samples): trams follow the railroad roads. Edit tool: Move, Rotate,
Speed, Delete; row 3 speed and heading. Code: `controlled_train.gd`, `train_actions.gd`, `train_tool_options.gd`, `train_edit_options.gd`,
`scripts/viewport/train_draw.gd`, hooks in `scripted_events_tool.gd` / `edit_tool.gd` / `race_renderer.gd`.

## The planned event model (`scripts/model/events/`, other classes still boilerplate)

Nothing below except `ControlledAmbient` is used by the editor yet: not in `RaceData`, not in the race / project file code, not drawn.

```
TriggerBase                 uid, randomness, min / max triggered, laps_active, connections
  |- TriggerLine            line_a, line_b, line_flag, trigger_by
  `- TimedTrigger           timer
TriggerConnection           trigger -> event, plus the link's own raw args
ScriptedEvent               something a trigger can start
  `- ControlledAmbient      PosDir, va model, speed, motion path type, path of PathNode   (IMPLEMENTED)
```

`ScriptedEvent` is not called `Event` / `EventData` because `EventData` already is the raw `Event ...` line of a trigger.

### How it maps to what exists

| Today | In the model |
|---|---|
| `TriggerData` kind LINE | `TriggerLine` |
| `TriggerData` kind TIMER | `TimedTrigger` |
| `EventData` (`Event <type> <a> <b> <c> <d> <e>` in a Trigger block) | `TriggerConnection` (the link) pointing at a `ScriptedEvent` (the target) |
| `ControlledAmbient { }` block | `ControlledAmbient` in `RaceData.ambients` (done) |

### Open questions (not verified - no game or tool available to check)

* In the Detroit sample races the `Event 10` lines of the triggers carry a number that goes 0, 1, 2 ... in step with the
  `ControlledAmbient` blocks (a race with 7 ambients and 7 triggers uses 0-6). It looks like "start ambient number N".
  Confirm before relying on it. Type 12 looks like "start tram number N" (see Trams above, same caveat). Type 16 looks like "opponent nitro, opponent number N" (see Opponents above, same caveat). What type 22 does is
  unknown (22 is used with numbers like 78 that are not ambient indices).
* Which of the speeds is the one the game uses: the `Properties` line has 15 / 20 / 25 / 30, the path nodes have 1.0 or 10.0 for a whole
  race. The editor edits the `Properties` one (it is what differs between vehicles; 0 for parked cars).
* What the other `Properties` numbers (`0 1 0 1 ... 0.0 1`), the line flag and the `TriggerBy` values mean.
* The sample races use `OpponentTriggered -2`; `TriggerData` defaults to `OpponentTriggered 0  ResetProp -2`. New lines
  get the default; check which one is right.
