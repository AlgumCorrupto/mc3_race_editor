# Race Editor (Godot 4.3+ skeleton)

Open the folder in Godot 4.3+ and run. **Nothing here has been run yet** (it was written
without a Godot install), so expect to fix a few typos/typing errors on first launch.
First thing to do: run the round-trip test against your sample races:

    godot --headless --path . -s tests/roundtrip_test.gd -- /path/to/races

## Layout
| Path | Role |
|---|---|
| `scripts/core/editor_context.gd` | Autoload `Editor`: current race, selection, active tool, open/save |
| `scripts/core/history.gd`, `command.gd`, `composite_command.gd` | Undo/redo (merge support, grouping, dirty tracking) |
| `scripts/core/settings.gd` | Autoload `Settings` (game path, camera, recent files, welcome flag) |
| `scripts/core/keybinds.gd` | InputMap registration + the table shown in Help > Keybinds |
| `scripts/model/` | `RaceData`, `CheckpointData`, `TriggerData`, `EventData`, `ShortcutData`, `OpponentData`, `RouteData` / `RouteWaypoint` / `RouteEdge` (an opponent's AI route), `RaceInfo` (.rinf), `RaceMode` |
| `scripts/io/` | `RaceFile` reader/writer (.rac + .rinf), `TextUtil` |
| `scripts/commands/` | `SetPropertyCommand`, `ArrayInsertCommand`, `ArrayRemoveCommand` |
| `scripts/tools/` | `EditorTool` base + one stub per top-level tool, `ToolRegistry` |
| `scripts/viewport/` | `RaceViewport` (input, picking), `EditorCamera`, `RaceRenderer` |
| `scripts/viewport/checkpoints/` | `CheckpointStyle` (+ `Start`/`Middle`/`FinishCheckpointStyle`) and `CheckpointMarker` (+ `NoMarker`, `PointToNextMarker`, `RandomRotationMarker`, `CameraFacingMarker`) |
| `resources/shaders/checkpoint_cylinder.gdshader` | Checkpoint beam shader: opaque base, opacity falling with height + animated Perlin noise (uniforms tune it; mesh built by `GizmoDraw.beam_faces`) |
| `resources/shaders/checkpoint_beacon.gdshader` | Far-away checkpoint beacon: camera-facing ribbon from the cylinder top upwards; 0 opacity at its start, full 10 units up, fades in with the camera's horizontal distance (height ignored) |
| `scripts/ui/` | `main.gd` (menus, toolbar rows, dock, status bar), dialogs, panels |

## Tools
`Select` (1), `Edit` (2, contextual: subtools + properties follow the selection - checkpoint / racer / AI route / trigger line), `Checkpoint` (3), `Shortcut` (4: draw shortcuts, which also build the AI route; see **Shortcuts** below; the former AI Path tool (6) was removed, key 6 is unused), `Scripted Events` (5: **Trigger line** subtool - click twice to draw a line, change it with the Edit tool; **Controlled ambient** subtool - click to put a traffic vehicle (hold + drag to turn it), click again for each node of its path; see **Controlled ambients** below), `Racer` (7: place opponents / player start; drag to rotate; new opponents are `vp_350z_04` unless you change the tool's Car type, and always carry the standard settings and an explicit Personality (`UseNitro` / `UseBurnoutStart`, -1 = default). There is no "not set" personality: a missing entry caused export bugs, so opening a race fills in any missing one), `Prop` (8: place race props, see **Props**).

Opponent settings: with an opponent selected, the Edit tool's racer row has a **Settings...** button: flags (DisabledAtStart, RemoveAtEnd, RespawnCop, AttackPlayersOnly, CopBehave*), InitialSpeed / ThrottleLimit / ModValue and the RubberBand block (on = the stock values). Applies to every selected opponent, undoable.

## Follow races (mode "Follow", `RaceType follow`)
A follow race has no checkpoints: the course is the AI route of one **leader** car the player has to stay behind. What the sample races
(`sd/follow/easy/*_follow.rac`) show, and what the editor does with it:
* **No checkpoints.** `numCheckpoints 0`. The Checkpoint tool is greyed out, checkpoints are not drawn or listed, and a mode switch never deletes them:
  they stay in the project and are simply not written to the `.rac` (the Race panel says so).
* **No player start.** `PlayerPosDir` is the placeholder `0 0 0  0 0 1` in every sample, so the START car is not drawn, the Racer tool's Player
  subtool is hidden, and switching a race to Follow resets the stored start to that placeholder (one undo step).
* **One leader.** `numOpponents 1`, car `vp_jetta_03` in every sample (an untouched Car type field in the Racer tool gives it). The Opponent subtool
  places the leader and refuses a second one; it is drawn labelled LEADER. Its route is the race's AI route as always (Shortcut tool); the samples build
  the route almost entirely from shortcuts. The leader carries no rubber band.
* **Settings.** `FollowMaxDistance` (200) and `FollowCountdown` (5) are in every race's header and only the follow mode shows them in the Race panel. A
  ring of FollowMaxDistance is drawn around the leader. Their exact meaning (how far the player may fall behind, and for how long) is read from the
  names; the files do not state it.
* `tests/follow_test.gd` checks the mode, the export and the round trip (also of every `RaceType follow` file under a folder).

## Frenzy races (mode "Frenzy", `RaceType frenzy`)
A frenzy race is a checkpoint race with a clock and an ambient-car goal. What the six sample races (`sd/frenzy/{easy,med,hard}/*.rac`) show, and what the
editor does with it. The files give names and numbers, not explanations, so what each number *does* is read from the pattern and marked as such:
* **Checkpoints, one lap, no opponents.** `numCheckpoints` 10-18, `NumOfLaps 1`, `numOpponents 0` in every sample. The Racer tool's Opponent
  subtool is hidden and refuses to place one; a frenzy race that has opponents says so in the Race panel. There is no AI route to build.
* **Ring of checkpoints, no finish** (a guess). In 4 of the 6 races the last checkpoint is about one normal gap from the first, as in circuits (in
  ordered races it is far). So the mode is an ordered closed loop: the arrows point to the next checkpoint, the last one points back to the first,
  and there is no red finish checkpoint. The race seems to end on the ambient goal below, not on a finish line.
* **A clock.** `RaceStartTime` is 6-17 s in five samples and 120 in the sixth, where every other mode has 0. The Race panel shows it as *Start
  time* (a race switched to frenzy gets 10 s, one switched away gets 0 again).
* **Time bonus per checkpoint.** The 4th number of a `Checkpoint` line (`param_d`) is always 0 in the other modes (1,500+ checkpoints) and 2-12 in
  frenzy (0 only in the 120 s race). The sums (53-70 s of bonus against 8-17 s of start time) fit "seconds added to the clock", but the files do not
  say so. `CheckpointData.time_bonus` is that number: the Edit tool shows a *Time bonus (s)* field (frenzy only), the checkpoint label shows it
  (`3  +4s`), and a new checkpoint copies its neighbour's. Other modes write the number as 0 (the project keeps it, the Race panel reports it).
* **`RaceSpecificParams` block** before `PlayerPosDir`: `InitialAmbientsPassedGoal` (5, or 200 in the 120 s race), `AmbientsGoalIncrement` (1),
  `FinalAmbientsPassedGoal` (100 easy, 75 / 200 medium, 300 hard) and `InitialPlayerLives` (3). Read as an ambient-car goal that grows by the increment up
  to the final one, and lives. `RaceData.specific_params` holds the block as text in file order (so an unknown extra key survives); the Race panel edits
  the four known ones. Only frenzy writes the block; the project keeps it when the mode changes.
* **Same machinery as ordered races otherwise**: triggers (`Event 22` / `Event 12`, the kinds the ordered and circuit races also use), trams, ambient
  roads and props are read and written as always. The `.rinf` carries `RaceType frenzy`, no opponents and low ambient / ped density (0-4 in the samples).
* `tests/frenzy_test.gd` checks the mode, the header block, the bonuses, the export in other modes and the round trip (also of every
  `RaceType frenzy` file under a folder).

## Paint races (mode "Paint", `RaceType paint`)
A paint race is a turf war: capture checkpoints, collect power-ups. What the 19 sample races (`sd/paint/{easy,med,hard}/*.rac`) show, and what the
editor does with it. The files give names and numbers, not explanations, so what each thing *does* is read from the pattern:
* **Capture checkpoints, any order, no finish.** 6-21 checkpoints (`Type Normal`, no time bonus) spread over the whole map (median 280 units between
  neighbours). The mode is unordered, has no finish and no laps; every checkpoint looks like any other (none is drawn as START) and no line links
  one to the next. "The team with the most checkpoints wins" is game logic: the files have no team, owner or score field.
* **Seven opponents without an AI route**, always `vp_jetta_03`, so there is nothing for the Shortcut tool to build.
* **Power-ups.** `NumPowerUps N` + one `PowerUp { }` block each (63-199 per race), `RaceData.power_ups` / `PowerUpData`: position, radius (5), height (4),
  `SpawnInterval` (3, read as the respawn time), and the list of types it can give (all 15 in 94 % of the blocks; a few give only Nitro, Missile, Guns
  or Quad; `NumPowerUpTypes 0` has no list). They sit in short rows of about 12 units. Other modes never write them: the project keeps the ones a race
  holds, the Race panel says so. The block round-trips byte for byte on all 2,186 sample blocks.
* **Tools.** The Checkpoint tool gets a **Power-up** subtool (only in paint): click to place one; with *Count* above 1 a row goes in and holding the button
  and dragging aims it (Shift = 15 degree steps); the options row sets count, spacing, radius, respawn time and the types. The Edit tool edits a selected
  power-up: Move, Delete, and every field of its block (position, both radii, height, respawn time, pickup type, reset on lap, mystery, disable in AI game, types). They are listed in the outliner and drawn as a purple beam (opaque base, transparent top: `resources/shaders/power_up_cylinder.gdshader`) with `hud_powerup.obj` standing still in it (`StationaryMarker`, a marker that never turns). Paint checkpoints are white with no model inside (`PaintCheckpointStyle`).
* The `...n` sample variants are alternate layouts of the same map, not night races (every paint race is `Time midnight`).
* `tests/paint_test.gd` checks the mode, the section, the block shapes, the project file and (with a folder) every `RaceType paint` file.

## AI route: ONE route per race
The race has a single AI route (`RaceData.shared_opponent.route`); every opponent is written with it. There are no per-opponent routes,
overrides or ramifications any more (`RouteMerge.split` keeps the fullest route of an imported race; old projects drop theirs on load).
* **Always one connected graph.** Everything reachable from the route's start (start-edge targets, else the first waypoint) is the route.
  A waypoint is never placed alone (a shortcut puts waypoints on its two roads and chains them to the route), and deleting something prunes whatever it cut off (`RouteActions.prune_disjoint`, one undo step).
* **Shortcuts build the route.** Finishing a shortcut puts a waypoint on its source and destination roads (existing ones are reused) and the edge
  between them, following the shortcut. It must start on a road that already has a waypoint (the first shortcut can start anywhere), so the route
  stays connected. The **End** subtool draws the **END shortcut** (destination -1): its edge goes to the end of the route.
  The **Start** subtool draws the **START shortcut** (source -1) from the grid slot of the selected opponent (else the first one) to the route's
  first intersection, so the AI drives the road instead of a straight line from the grid to the first waypoint (a plain `edge -1 N ... -1`).
  On export the editor now checks that every shortcut's first / last node sits on the road its id names (needs `<city>_city.aib`);
  a wrong id makes the AI steer for a road elsewhere on the map. New opponents also get the standard settings the stock races carry.
  **Edit > Fix Road Ids From Geometry** repairs a race whose waypoint / shortcut ids name the wrong roads: each id whose shortcut ends do not lie on its road
  is replaced, everywhere, by the intersection they do lie on (one undo step). The editor also links a `.override` ellipse to a road only when it lies on it
  (Tokyo's override numbering is not the traffic network's), and new races start in the city of the last race (Tokyo the first time).
* Export warns about unreachable waypoints and edges without a shortcut (`RouteMerge.route_problems`).
Test: `godot --headless --path . -s tests/simple_route_test.gd`.

## Props (Prop tool, 8)
Race props (`s_prop_race_flare_01x`, bulldozer, dirt ramp, Rockstar sign ...) live in packs named
`<city>_<time>_<weather>_<type>.pck` under `<game path>/assets/resources/prop` (`PropLibrary` lists the ones that
match the open race, else all; \"Add .pck...\" adds any pack by hand). `PropTypeFile` reads the type name stored at
0x210 of the pack (checked on four samples) and lists the model / particle / shader names inside.
* **City props packs** (`<city>_<time>_<weather>_props.pck`, e.g. `sd_midnight_rainy_props.pck`) are read directly, no
  need to split them first: `PropPackSplitter` (port of `split_props_pck.py`) finds every prop type inside (a name
  `<x>_prop_<name>` at +0x180 of a type object whose model pointer at +180 lands just after it) and each shows up in the
  prop list like a single-prop pack (`PropTypeFile.from_image`; tooltip `<props pack> > <type>`). Meshes are decoded straight
  from the shared image (`PropMeshFile.load_mesh_at`), so the pointer relocation of the Python tool, which only existed to
  write standalone packs, is not needed. They are found in `<game path>/assets/resources/prop`, preloaded and cached like the
  others (cache entries `props/<props pack>__<type pack>.scn`, stamped with the props pack's size / mtime), and "Add .pck..."
  accepts them (all their types are added). When a single-prop pack and a props pack hold the same type, the single pack wins.
  Test: `godot --headless --path . -s tests/prop_split_test.gd` (fixture made by `tests/make_props_fixture.py`).
* The Prop tool only **creates**. Subtools: **Place** (click; drag to turn, Shift = 15 degree steps) and **Spline**. One undo
  step per gesture. Checkpoints are not clickable while the tool is active. The properties row shows the type / `cpvindex` /
  `startframe` defaults of new props (Place and Spline only; spacing / curved only for Spline), and the selection's own row.
* **Editing is done with the Edit tool (2)**, which tells a plain prop from a prop spline by what is selected (click one to
  switch): a **prop** gets **Move** (drag, snapped to the bound), **Rotate** (drag to face the cursor, Shift = 15 degree steps)
  and **Delete** (click, or Del) with heading / `cpvindex` / `startframe` in the row; a **prop spline** gets **Edit points** and
  **Delete** with prop / spacing / curved / `cpvindex` / `startframe` in the row (see below).
* A pack's geometry faces its local -X, so the mesh is turned by `PropData.MODEL_YAW` (90 degrees) when drawn: the model's front
  points where the nose arrow / heading points. Heading, saved data and the export are not affected.
* Props are drawn from the pack's own geometry (`PropMeshFile`: positions only, flat shaded, no textures / UVs / colours / LODs;
  the pack holds PS2 VIF strips, layout in the class comment, checked on four packs). A pack that does not load in that layout, or is
  not found, is drawn as a placeholder box; a selected prop also shows its bounding box, a nose arrow (+Z) and its type name.
  The strips are drawn double-sided; the Rockstar sign's strips look untidy, so the ADC / strip handling may still be off for some packs.
* Props are the **bangers** of the `.rac`: `numBangers N`, a blank line, then one line per prop
  (`<type> px py pz  dx dy dz  a  b  "" "" "" ""`, format confirmed on the 644 props of the 49 sample races that have the block).
  They are **read on open** (shown in the viewport, selectable and editable with the Edit tool), saved in the `.racep` and
  **written on export**. Position and heading (`yaw` = direction vector) are edited; the tilt (`dy`), the two floats `a` / `b`
  (meaning unknown) and the four string slots are kept as read, and an untouched imported line is written back byte for byte.
  `cpvindex` / `startframe` in the options row are editor-only and are NOT written (the real line has no such fields).
  Spline props are exported as ordinary lines (the `.rac` has no splines); the spline itself lives in the `.racep`.
* **Spline** subtool: props along a spline. Click the ground to add control points (Enter or a double click finishes,
  Esc cancels, Backspace removes the last point); the options row sets the prop, the spacing (metres between props, measured
  along the path) and curved (Catmull-Rom) / linear of NEW splines. The first prop sits on the first point and every prop faces along the path.
  The result stays a `PropSplineData` (control points + settings, saved in the `.racep` as `prop_splines`); its props are
  derived whenever they are needed (drawing, export via `RaceData.all_props()`), never converted into ordinary props.
  **Edit tool > Edit points** (a prop spline selected): drag a point, click a segment to insert a point (and drag it), Shift +
  click a point to delete it (min. 2); selecting a spline shows its own prop / spacing / curved / CP index / start frame in the
  row, editable at any time. Del or the Edit tool's Delete subtool removes a whole spline. Props between control points follow the points' heights (they are not
  snapped to the bound one by one), and a spline is capped at 2000 props.
* Test: `godot --headless --path . -s tests/prop_test.gd -- /folder/with/the/prop/pcks`.

## Controlled ambients (Scripted Events > Controlled ambient)
Traffic vehicles (`va_*`) that follow a fixed path: the `numControlledAmbients` / `ControlledAmbient { }` blocks of the `.rac`
(`ControlledAmbient`, `RaceData.ambients`; read on open, saved in the `.racep`, written on export; an untouched block is written
back byte for byte, an old `.racep` that still holds them as raw sections is converted when it is opened).
* **Place** (Scripted Events tool, key 5, subtool *Controlled ambient*): the **first click** puts the vehicle on the ground (snapped to the
  bound) - keep the button held and drag to turn it (Shift = 15 degree steps; without a drag it faces its first path node). **Every
  following click** adds a node of its path. Enter or a double click finishes, Esc cancels, Backspace removes the last node; leaving the
  subtool finishes. One undo step; the new ambient is selected.
* **Row 3** while placing: model (the city's traffic pack when it is loaded, else the models of the sample races), **path speed**, motion
  path type. (Whether a trigger has to start the vehicle is not set by hand: the `needs trigger` flag is written automatically, 1 when a trigger starts it and 0 when none does.)
* **Edit tool (2)** with an ambient selected: **Move** (drag the vehicle; hold Alt to take its whole path along), **Rotate** (drag), **Path
  nodes** (drag a node; click a segment to insert one; Shift + click deletes; Ctrl + click the ground appends one), **Speed** (drag the
  vehicle or its path up / down, Shift = fine) and **Delete**. Row 3: model, speed, heading, path type.
* What is verified: the block layout and the way it is written, against the 3830 blocks of the Detroit samples. What is NOT: the meaning of
  the four flags in front of the speed (`needs trigger` is flag 2, `has path` flag 4 - guessed from the MC2 exporter and the samples; the editor writes flag 2 itself from the trigger links), the
  `LoopPath` / `ToAndFroPath` types (MC2 only), and whether the game reads the speed from `Properties` (it is what the samples vary) or
  from the node lines (constant per race: 1.0 or 10.0, so new nodes copy the race's usual value).
* Triggers refer to ambients by index (`Event 10 <index>`); new ambients are appended so nothing shifts, deleting one in the middle does
  (the status bar warns). Connecting a trigger to an ambient is not done yet.
* Test: `godot --headless --path . -s tests/ambient_test.gd -- /path/to/races`.

## Controlled trams (Scripted Events > Controlled tram)
Trams / trains: the `numControlledTrains` / `ControlledTrain { }` blocks (`ControlledTrain`, `RaceData.trains`; read on open, saved in the
`.racep`, exported to the `.rac`; untouched blocks are written back byte for byte, trams held as raw sections by an old `.racep` are
converted when it is opened). Checked on the 33 blocks of the Detroit samples: a block is only `PosDir` + `Properties <speed>` (10 / 20 / 25 /
30 / 35 / 40), **there is no path**: the tram follows the railroad roads (AI road type 3), so put it on one.
* **Place** (Scripted Events tool, key 5, subtool *Controlled tram*): press puts the tram on the ground (snapped to the bound), drag turns it
  (Shift = 15 degree steps), release adds it (one undo step, selected). Esc while holding cancels. Row 3: speed.
* **Edit tool (2)** with a tram selected: **Move**, **Rotate**, **Speed** (drag up / down, Shift = fine), **Delete**; row 3: speed, heading.
* The editor has no tram model: it draws a 3 x 3.6 x 20 m box (`TrainDraw.SIZE`, a guess, only for orientation and picking).
* Triggers start trams with `Event 12 <tram index> ...` (type 12 only occurs in races that have trams, and every tram is started by a trigger in all 33 of them; not verified in the game). Connect them with Scripted Events > Connect, like ambients; see docs/SCRIPTED_EVENTS.md. Not known: whether the speed unit is the same as the ambients'.
* Test: `tests/tram_link_test.gd`.
* Triggers also link to opponents with `Event 16 <opponent index> 4 ...`, probably nitro (same layout as MC2's `Event 15`; not verified): Scripted Events > Connect, click an opponent. Test: `tests/nitro_link_test.gd`. See docs/SCRIPTED_EVENTS.md.
* Test: `tests/ambient_test.gd` also covers trams.

## Shortcut entries that are not used yet ("ghosts")
A shortcut is part of the route graph when the route has waypoints on its source and destination roads and the destination can be
reached from the source through ANY path of edges (`RouteView.reachable`), not only a direct edge. If no edge follows that shortcut
yet, the Edit tool draws a pale **0.00 (add)** on it (`RouteView.ghost_shortcuts`, `GhostEntry`); clicking it adds the real
edge (`RouteActions.add_ghost`, an equal share like Connect) and selects it for editing. Nothing changes until you click.

## Rules of the architecture
* **Never mutate `Editor.race` directly.** Create an `EditorCommand` and call
  `Editor.history.execute(cmd)`. Use `begin_group/end_group` for multi-step actions.
  Commands with the same `merge_key` fired quickly merge (drags, spin-box scrubbing).
* **Adding a tool:** subclass `EditorTool`, add to `ToolRegistry`. Row 1 button, row 2 options
  (`build_options`), viewport input (`viewport_input`), `1`-`7` shortcuts all come for free.
* **Adding a race mode:** add an entry in `RaceMode.all()`; the Race panel builds its property UI from it.
* **Selectable things** get a `StaticBody3D` proxy in `RaceRenderer` carrying `meta("item")`.

## File format notes (from the 12 sample races)
* `.rac`: keyword lines + `{ }` blocks. Typed: checkpoints, opponents (pos/car only), trigger lines,
  timer triggers, shortcuts, player start, laps, mode. **Everything else is preserved verbatim**
  (ControlledAmbient, ClosedRoads, AmbientRoads, cameras, cutscenes, trains, FinishingGrid, CopImmune, sounds...).
  Opponent `Route` blocks are modelled (`RouteData`, see AI paths below); an untouched route is written back byte for byte.
* Some files split shortcuts into two `NumShortcut` sections (balboa); on save they merge into one.
* Mode is derived: `cp_unordered` -> Unordered, `ordered_track` -> Track, `cp_ordered` with laps>1 -> Circuit, else Ordered (id `sprint`, kept so saved projects still load).
* `.rinf` is loaded/saved next to the `.rac`; `RaceType`, `NumLaps`, `OpponentCount`, `StartBeaconPosition` are synced from the race on save.
* Checkpoint fields `param_a..d` and `EventData.args` are unnamed because their meaning isn't known yet.
* Line endings are written as LF (`RaceFile.EOL`); the samples mix LF/CRLF. Verify the game accepts it.

## Intersections (`<city>.override`)
`IntersectionData` / `OverrideFile` read `detroit.override` etc. (`Ellipse <id> <pos> <dir> <radius_a> <radius_b>`).
Ids match `Waypoint` ids in opponent routes and `Shortcut` Source/DestinationIntersection; `-1` = none.
Checked against the sample races: nearly all ids resolve, a few (e.g. 0, 8, 83 in sd; 240, 264 in tokyo) don't,
so the override is likely partial. `AmbientRoads`/`ClosedRoads` ids are a different id space (roads, not intersections).
The file is read from `<game path>/assets/tune/race/<city>.override` (city from the `.rinf`; folder names matched case-insensitively). Set only the game root in Options.
It is shown as a read-only, selectable layer (View > Show Intersections) and listed in the Outliner.

## City map (`<city>.pck`): textures and vertex colours
The viewport draws the real city instead of the bound meshes. `CityFile` (`scripts/io/city_file.gd`) is a GDScript port of
the city reader of `mc3_city_importer.py` (the Blender add-on): it walks MapRoot -> hoods -> components -> LOD slots ->
meshes, decodes the PS2 VIF packets (dequantised positions, 12-bit UVs, strip-restart flags), resolves each material's
texture through the shader table, and reads the per-vertex palette index that holds the baked lighting. Every placement is
baked into world space and grouped by material into one `ArrayMesh` (`CityMap`), drawn unlit by
`resources/shaders/city_map.gdshader` (`MapRenderer`). Same Y-up space as the race data, no conversion.
* Found as `<game>/assets/resources/city/<city>.pck` (else searched under the game path); View > Load City Map File... picks one.
* View > **Show City Map** toggles it (on by default). The bound collision/road meshes stay available as debug overlays and
  tools still snap to the bound surface.
* Loading runs on a worker thread. The first time a city is parsed (slow in GDScript) the result is cached as
  `<city>_map.scn` in the cache folder; later starts load that. Options > Clear cache removes it too.
* Like the importer's defaults: coarser LOD meshes and meshes no component reaches are not drawn. Window shaders glow, tinted
  shaders use their RGBA, road shaders draw lane markings over dark asphalt, water is flat blue, ground thumbnails are darkened.
* **Limitation:** textures are the 16x16 thumbnails stored in the `.pck`. The full-size pictures live in `TEXTURE.DAT` and the
  importer finds them by comparing looks (numpy); that is too slow in GDScript, so it is not done here. Soft alpha is cut at 50%
  (the importer dithers it in Blender).
* **Alpha and render passes:** a model type has 5 render passes (0 opaque, 1 road, 2/3 extra layers, 4 alpha). The alpha byte of a texture is only treated as transparency (cut-out) in passes 2-4 and for window decals. In the opaque pass 0 it is a window-pane / gloss mask on wall textures, and cutting on it made whole building walls invisible (only the window quads were left). Textures whose proxy-thumbnail id is 0 but that exist in the .ppf get a synthetic id so they are no longer drawn flat grey. `tests/render_view.gd` renders a view of a city for checking this (`xvfb-run godot --rendering-driver vulkan --path . -s tests/render_view.gd -- <city.pck> <mesh name part> <out.png>`).
* Tests: `godot --headless --path . -s tests/city_test.gd` (synthetic fixture from `tests/make_city_fixture.py`, checked against
  the importer's parser); add `-- /path/to/<city>.pck` to time a real city.

## Bound meshes (`<city>_bnd.pck`) and AI routes
`BoundFile` is a GDScript port of the loader documented in `mc3_bound.py` (mc3-znx-tools): the pck holds an
**octree = world collision** (type 9) and a **quadtree = road network** (type 10). Both are turned into flat-shaded
meshes coloured by physical material (road, sidewalk, wall, grass, water, ...).
Coordinates need no conversion: the road quadtree overlaps the `.override` intersections without flipping an axis
(84/145 sd and 88/172 atlanta intersections fall inside road polygons; flipped axes give ~40).
* Auto-loaded as `<city>_bnd.pck` by searching the game path (recursive), or View > Load Bound File...
* View menu toggles: collision mesh, road mesh, intersections, AI routes. Opacity in Options > Viewport.
* AI routes: opponent `Route` waypoints are drawn as markers + arrows between waypoints following the `edge` lines
  (selected opponent = bright, with labels). Documented in the research repos: a waypoint id is an **aiRoad id** of
  `ASSETS/city/<city>/<city>_city.aib`; `edge <from wp index> <to wp index> <probability> <shortcut index>` where the
  last field is the Shortcut block the AI follows (`-1` = straight line between the two waypoints; tinted when set).
  The route is `OpponentData.route` (`RouteData`); see **AI paths** below for editing it.
* **Traffic network (`<city>_city.aib`)** is now loaded (`AibFile`, `AibData`, `AibRoad`, drawn by `AibRenderer`), from
  `<game>/assets/city/<city>/<city>_city.aib`. View > Show Road Graph draws every road centre (coloured by type:
  street, street intersection, freeway, freeway intersection, railroad) joined to its neighbour roads; View > Show Lanes
  draws the directed lane rails (brightness ramps along the direction; rails flagged closed are grey). Roads are
  selectable: the road and its neighbours highlight and the Inspector lists them. Waypoint / shortcut road ids now
  resolve to the AIB road centres (the override ellipse is only a fallback). Verified on all four cities
  (`tests/aib_test.gd`). Unknown: the meaning of the rail flag bits and of the two 4-byte fields in node/rail records.
  The Tokyo override's ids do not line up with `tokyo_city.aib` roads (other cities do), so Tokyo's ellipses are
  not trustworthy by id.
* **Road overrides:** an `Ellipse <id>` overrides road `<id>`. With View > Apply Road Overrides (default on) a road that has
  one is drawn/selected/used by waypoints at the ellipse's x,z (height stays the road's), with a faint orange line from its
  file position; the ellipse is drawn there too. Turn it off for Tokyo, whose override ids don't match its roads.
* **Gizmo depth:** overlays (checkpoints, triggers, routes, roads, lanes, ellipses, labels) are depth-tested, so
  buildings/terrain hide them; View > Gizmos Respect Depth turns that off to draw them always on top.
* (older note) The `.override` only holds per-road ellipses (shape overrides by road id). There are no connections in it: road
  connectivity (nodes, roads, directed lane "rails", router next-hop table) is in `<city>_city.aib` (TSV1 container:
  0x4101 nodes, 0x4107 roads, 0x4109 rails, 0x4106 router), which the editor does not load yet.
* Shortcuts show dotted links from their path ends to their source/destination intersection.
* Only sd and atlanta bounds were provided; detroit/tokyo need their own `_bnd.pck`.
* `tests/bound_test.gd` checks vertex/polygon counts against the reference parser.

## AI paths (Edit > Probability)
An opponent's `Route` is a graph: **waypoints** (a waypoint is a road of the traffic network, `Waypoint <road id> <flag> f f f f`)
and directed **edges** (`edge <from> <to> <probability> <shortcut>`, `-1` = the opponent's start / the end of the route).
In the model (`RouteData`) edges point at waypoint *objects*, not indices, so deleting a waypoint can never leave an edge
pointing at the wrong one; indices are computed when the file is written. Lines that were not edited are written back
unchanged (`raw_line`); `flag`, the trailing floats, `shortcut` and unknown lines inside the block are preserved as they were.
The project file keeps the route under `opponents[].route` (older projects that still carry the block in `other_lines` are
upgraded on load).
* **Probability** (Edit tool, 2): click an edge to select it, drag up / down on it (200 px = 0..1, Shift = fine) or type the value in
  the row. The row also shows the total of the edges leaving the same waypoint and a Normalize button (scales them to add up to 1).
* Connecting a waypoint that already has outgoing edges gives the new edge an equal share and scales the others down so the total
  stays what it was (first edge = 1.0). Connecting two waypoints that are already linked selects the existing edge instead.
* New edges use shortcut `-1` (straight leg between the two waypoints); finishing a shortcut creates the edge with a shortcut index (see **Shortcuts**). A new waypoint copies `flag` and the trailing floats of the
  route's last waypoint (`0` and `-1.0` x4 when the route is empty): their meaning is not known. New waypoints are appended at the
  end of the route; a route created for an opponent that had none is written at the end of its block.
* Assumptions not checked against the game: probabilities leaving a waypoint should add up to 1; block order inside the opponent
  does not matter to the game.
* `tests/route_test.gd` checks parse / edit / re-index / JSON round trip on a synthetic block (`godot --headless --path . -s tests/route_test.gd`).

## Shortcuts (Shortcut tool, 4)
A shortcut (`ShortcutData`) is a path of nodes from one road of the traffic network to another; its `SourceIntersection` /
`DestinationIntersection` are road ids (same id space as waypoints). The AI only drives it when an opponent's route has an
edge whose last field is the shortcut's **index in the race's shortcut list**: `edge <from wp> <to wp> <probability> <shortcut>`,
from a waypoint on the shortcut's source road to one on its destination road.
* **New** subtool: click an intersection to start (first point), click the ground to add points (snapped to the bound, like the
  Checkpoint tool), click a *different* intersection to finish (last point sits on that intersection). Esc cancels, Backspace / Del
  removes the last point. Clicking the start intersection again does nothing. The hovered intersection gets a ring (green = would be
  used, grey = it is the start), a rubber band follows the cursor, and every pickable intersection is marked while the tool is active.
  Clicks that are not on an intersection while nothing is being drawn fall through to normal click-to-select.
* **End** subtool: like New (click an intersection that is already on the route, click the ground to add points), but a click never finishes
  the shortcut: an intersection under the cursor is just ground. **Enter** finishes it as the END shortcut (destination -1, needs at least one
  ground point); its last spline is the path to the route's end. Esc cancels, Backspace / Del removes the last point.
* The draft lives in the tool; nothing touches the race until the shortcut is finished. Finishing is **one undo step**
  (`ShortcutActions.add`). The new shortcut is selected. The Shortcut tool only adds the shortcut, its two waypoints and the edge between them.
* **AI route:** a shortcut is only geometry; the AI uses it through an edge whose `shortcut` field is its index. Finishing a shortcut creates that
  edge (`RouteActions.connect_waypoints`, an equal share of the probability; edit it afterwards with Edit > Probability). Edges that follow a shortcut draw nothing of
  their own: the shortcut is drawn as a moving dotted line (yellow while its edge is selected), and the edge's probability label sits on it.
* "Intersection" = a road of type *street intersection* / *freeway intersection* of `<city>_city.aib`. **Intersections only** (default on) can be
  turned off to start / end on any road. Without the traffic network the `.override` ellipses are used. Intersections are picked by distance on
  screen (24 px), so it works from any camera height / angle.
* Node width and the unknown trailing node fields use `ShortcutNode`'s defaults (`10`, `0 -1 -1 -1`); there is no editor for them yet.
  Shortcuts are stored / drawn as a polyline through the nodes. Assumption not checked against the game: whether it smooths them.
* **Adopting plain edges:** finishing a shortcut also switches every existing *plain* edge (`shortcut -1`) between a waypoint on its
  source road and one on its destination road over to it (shared route and every ramification, one undo step; edges that already follow
  another shortcut are left alone and get the ghost entry). Like `_auto_assign_shortcut` in the MC2 addon, minus overwriting edges that follow another shortcut.
* **Start / end edges** follow shortcuts with road `-1` on the open side (start edge: `SourceIntersection -1` -> road of the waypoint; end edge:
  road of the waypoint -> `DestinationIntersection -1`), as in the stock races (`RouteActions.matching_shortcut`).
* **Route check on export:** `RouteMerge.route_problems` looks at each opponent's route as written and warns (status bar + Output log) about
  waypoints that cannot be reached from the start, and about edges without a shortcut. All 4277 edges of the stock Tokyo races follow a shortcut.
* **Editing existing shortcuts** lives in the **Edit tool** (2): select a shortcut and its subtools appear (nodes and segments are picked by
  distance on screen, 16 px, like intersections; every action is one undo step, and while a shortcut is selected every node of every shortcut
  gets a handle, the selected shortcut's in yellow). The Shortcut tool itself only has **New**, **Start** and **End**:
  * **Move**: drag a node (snaps to the bound unless "Snap to bound" is off). Esc cancels the drag. Pressing on a node also selects its shortcut (select any shortcut first to bring up these subtools).
    **Snap to intersection**: drag an inner node (or pull out a new one with Add node) near a street / freeway intersection and it jumps onto it (a green ring shows it; hold Alt to turn this off). Letting go there **divides the shortcut in two**: the first part now ends on that intersection, a new shortcut continues from it to the old destination, and the intersection becomes a waypoint of the AI route (the edges that followed the shortcut are divided too, probabilities kept). One undo step. A shortcut no route edge follows is only divided. End nodes never snap (they belong to their road).
  * **Add node**: click a segment: a node is inserted on it at the point you clicked (the shape does not change yet; drag it with Move). It copies
    width / trailing fields from the node before it.
  * **Delete node**: click a node: it is removed and its two neighbours are joined by one segment. The first and last node cannot be deleted
    (they sit on the source / destination road); the hover ring is grey on those. A shortcut keeps at least its two end nodes.
  * **Probability**: drag a shortcut up / down (Shift: fine) to change the probability of the AI route edge that follows it in the active route, or type it in the row below (with the route picker, total and Normalize). Nothing is written by a plain click; for a specific opponent the override is made on the first move.
  * **Delete shortcut**: click a shortcut (the hovered one turns red), or press Del / Backspace to delete the selected ones. Route edges refer to
    shortcuts by their **index**, so `ShortcutActions.delete_shortcut` also removes the edges that follow the deleted shortcut (in the shared
    route and in every opponent's ramification) and renumbers (index - 1) the edges of every later shortcut. The waypoints it created stay, and
    the other edges leaving the same waypoint keep their probabilities (the row's total turns orange when it no longer adds up to 1: Normalize).
    Undo brings back the shortcut, its edges and their old numbers together.
* Shortcuts are only ever appended by New, so existing edges' shortcut indices stay valid; only Delete shortcut renumbers them. Reordering shortcuts is not implemented.
* Tests: `godot --headless --path . -s tests/shortcut_test.gd` (also covers the node / shortcut editing) , `... -s tests/shortcut_split_test.gd` (dividing a shortcut at an intersection) and `... -s tests/split_edge_test.gd` (the removed Split edge subtool's `RouteActions.split_edge`).

## City cache
Parsing the `.override` and `_bnd.pck` is done once per city, then stored as a binary scene
(`CityCache`): `~/.local/share/RaceEditor/cache/<city>.scn` on Linux, `%APPDATA%\RaceEditor\cache` on Windows,
`~/Library/Application Support/RaceEditor/cache` on macOS. It holds the bound meshes as `MeshInstance3D` nodes and the
intersections as node metadata. Each entry carries a stamp (source paths, sizes, mtimes, cache version); if a source
file changes, or `CACHE_VERSION` is bumped after a parser change, the entry is rebuilt automatically.
The props are loaded when the application starts (and when the game path changes) by `PropPreloader`: it reads every
race prop pack and decodes (or loads from the cache) its mesh a few milliseconds per frame, so the window stays responsive;
props already in the race are redrawn with their meshes when it is done. The first start decodes everything, later ones
read the `.scn` files.
Options > Settings > General shows the folder and has a "Clear cache" button. `settings.cfg` lives in the same folder.
`View > Load Bound File...` bypasses the cache.

The decoded prop meshes are cached the same way (`PropCache`): one binary scene per prop pack in the `props` subfolder of the
cache folder (`props/<pack file name>.scn`, a `Node3D` with the mesh as a `MeshInstance3D` child). The stamp holds the pack's
path, size and mtime plus the cache and decoder versions (`PropMeshFile.DECODER_VERSION`: bump it when the decoder's output
changes), so a changed pack or decoder rebuilds the entry. A pack without geometry in the known layout is cached as such.
"Clear cache" removes the props too.

## Project format (`.racep`)
Races are saved as **standalone, versioned JSON** (`ProjectFile`, `JsonPretty`), not Godot resources: no code can run
when loading a file, files diff cleanly in git, other tools (your Python research repos) can read them, and the format is
independent of this project's class layout. `.tres` is still used for the *regenerable* city cache.
* File > Save / Save As write `.racep`; File > Open loads `.racep` or **imports** a game `.rac` (+ `.rinf`);
  the game files (`.rac` + `.rinf`) are written by File > Browse Races > Export (below).
* File > **Browse Races (.loc / .locinf)...** opens an in-app dialog (no file browser; it uses the game path from Options).
  Pick a city and it lists that city's races from `<city>.loc` (filterable); click one to fill the mode / difficulty /
  name fields.
  * **Import** (or double-click a race) loads `<city>/<mode>/<difficulty>/<name>.rac`; its world settings come from the
    city's `.locinf` block (what the game reads), not from a `.rinf`.
  * **Export** writes the open race to `<city>/<mode>/<difficulty>/<name>.rac` (+ `.rinf`) and registers it: if
    `<mode>\<difficulty>\<name>` is already listed, its `Race` block in `<city>.loc` and its block in `<city>.locinf` are
    edited in place; otherwise a new block is appended (to the end of the race list in the `.loc`, right after the last
    `Race` block so `RaceLinkage` / `Movies` / `CareerOrder` stay behind it, and to the end of the `.locinf`). Exports
    always go to the open race's city. Untouched lines keep their bytes and the first change of a file leaves a
    `<file>.bak` (`LocFile`, `tests/loc_file_test.gd`).
* Every checkpoint / trigger / shortcut / opponent has a stable `id` (`IdUtil`).
* Sections the editor doesn't model yet stay verbatim in `raw_sections` (referenced by `layout`), so export reproduces
  the original file; `editor` holds editor-only data (notes) that is never exported.
* `RaceType`, `NumLaps`, `OpponentCount` are derived at export, not stored.
* No compatibility guarantees yet: bump `ProjectFile.VERSION` and add a step to `_migrate()` when the layout changes.
* `tests/project_test.gd` checks import -> project -> export equality, stable JSON and unique ids on your sample races.

## Tool layout: tools -> subtools -> properties
The toolbar is hierarchical: **row 1** the tools, **row 2** the active tool's subtools (`EditorTool.subtools`, shown
only when it has any), **row 3** the tool/subtool properties (`build_options`).

## Checkpoints
A checkpoint is a **translucent cylinder** (fill only, no outline; height in Options > Viewport, default 120, so it reads
across the city) standing on the bound surface at its position, with the ring radius as its radius. Clicking anywhere on
the cylinder selects it (Select tool).

How a checkpoint looks is decided by its role (`RaceMode.checkpoint_role`), through a `CheckpointStyle`
(`RaceMode.checkpoint_style(index, count)`; classes in `scripts/viewport/checkpoints/`). A style stores the colour, builds the
label from the index, and creates the **marker**: the model drawn inside the cylinder.

| Style | Colour / label | Marker: ordered, circuit, track (ordered) | Marker: unordered |
|---|---|---|---|
| `StartCheckpointStyle` (first) | green, "S" | `hud_arrow_01x_h` in the checkpoint colour, points at the next checkpoint and spins around that axis (none if there isn't one) | none |
| `MiddleCheckpointStyle` | yellow-orange, its index | `hud_arrow_01x_h` in the checkpoint colour, points at the next checkpoint and spins around that axis | `hud_arrow_01x_h` that spins, around an axis that keeps changing |
| `FinishCheckpointStyle` (last; ordered and unordered only) | red, "F" | `checker` (white), always faces the camera | same |

In circuit / track modes there is no finish: the last checkpoint is a `MiddleCheckpointStyle` (`RaceMode.finish_marker`), and
since the loop is closed its arrow points back at the first checkpoint.

The marker's behaviour is a `CheckpointMarker` subclass: `NoMarker`, `PointToNextMarker`, `RandomRotationMarker`,
`CameraFacingMarker`. To add one, subclass `CheckpointMarker` (override `_setup()` for a fixed orientation, `_animate(delta)` +
`set_process(true)` for motion) and return it from a style's `create_marker`. Marker size/height are `RaceRenderer.CP_MARKER_SIZE` /
`CP_MARKER_HEIGHT`, in ring radii. Markers are rebuilt with the rest of the scene and have no collider (picking uses the cylinder).
* **Checkpoint tool (3)** only places: press to place one (after the selected one), snapped to the bound mesh, with a
  translucent preview; keep the button held and drag to set its radius (Shift = whole units). The whole gesture is one
  undo step and the radius you end with is used for the next checkpoint. The properties row also sets the default radius
  and "Snap to bound".
* **Edit tool (2)** follows the selection (checkpoint, racer, AI route edge, prop, prop spline; see above for the last two). For a checkpoint it has two subtools: **Move** shows a flat circle on the ground, dragging inside it moves the selected
  checkpoint (snapped to the surface); **Radius**: press inside the cylinder and drag to resize (Shift = whole units).
  The properties row has a numeric Radius, an **Index** box with ◀ ▶ buttons (moves the selected checkpoint earlier / later in the chain, one undo step; the chain order is the array order, so this changes next / start / finish), Snap to bound and Delete. Every drag is one undo step (`DragEdit`).
* There is no direction arrow/heading any more. **Radius** edits `param_b` (the larger size value; `param_a < param_b`
  in all 165 sample checkpoints) - provisional.
* Snapping uses trimesh colliders on the bound meshes (own physics layer, so it works even if the mesh is hidden); with no
  bound loaded it falls back to the ground plane. The lines between checkpoints, trigger lines, routes, etc. are still
  1px lines.

## New race / city
File > New... opens a dialog (city, mode, laps, time of day, weather). The city is a race property
(`RaceInfo.city`, stored in the project and the .rinf): changing it in the Race panel is undoable and makes the
editor load that city's data (road overrides, collision mesh, traffic network) and frame the view. Cities, times and
weathers are listed in `scripts/model/cities.gd` (times: dusk / dawn / midnight; weathers: rainy / cloudy / clear).

## Camera controls
WASD / Q / E move, **right mouse drag rotates** (in place), **Alt + right mouse drag pans**, Alt + Shift + right mouse
orbits around the selection / focus point, wheel dollies, Shift speeds things up, F frames the selection.

## Display scaling
The window does not use stretch mode (it blurs everything). `Settings.ui_scale` (Options > General, 0 = auto from
screen scale/DPI; Ctrl + Plus / Ctrl + Minus change it in 0.25 steps and save it) sets the window content scale factor, and `RaceViewport` renders its SubViewport at physical
pixel size and shows it through a TextureRect, so both the UI and the 3D view stay sharp.

## Not implemented (by request)
Editing tools for triggers, editable inspector,
autosave (the setting exists but is unused). Options > game path is stored but not yet used.
Map textures and shaders are not decoded (surfaces are flat, vertex-coloured).

## Importing a race into a project (.rac + .rinf -> .racep)
`RaceImporter.import_file(rac, out)` (File > Open on a `.rac` does the same in the editor): reads the `.rac` and the `.rinf`
next to it, merges similar AI routes into the shared route (above), writes the `.racep`, then reads it back and checks that
exporting it reproduces the original `.rac` / `.rinf` text (`verified`). Headless, one race or a whole folder:

    godot --headless --path . -s tools/import_race.gd -- /abs/path/races [--out /abs/path/out] [--quiet]

It prints, per race, how many opponents share "all" and how many waypoints / edges are stored versus in the file.
Test: `godot --headless --path . -s tests/route_import_test.gd -- /path/to/races`.

### Ambient vehicle models
The Ambient Controller draws each vehicle from `<game path>/assets/vehicle/<va_name>/` (loose `.type`/`.skel`/`.mesh` folders, read by `scripts/va/va_loose.gd`), falling back to the city `<city>_traffic.pck`, then to a box. Flat-shaded, no textures. Those folders also fill the model picker; **Load .pck...** in the ambient rows picks a traffic pack by hand. See `docs/AMBIENT_VEHICLES.md`.

### Selecting overlapping objects
`'` selects the closest object that is not selected (measured shape to shape, so side-by-side shortcuts count as touching); press again for the next closest, Shift+`'` goes back. Shortcuts are drawn in a purple of their own.


## City textures (.ppf)

If `<city>.ppf` sits next to `<city>.pck` the map uses the real PS2 textures from it (descriptors in the .pck, pixels in the .ppf; see `scripts/io/ppf_textures.gd`). Without a .ppf it falls back to the 16x16 thumbnails stored in the .pck. The loaded map's status line says which one was used.
