class_name RacerTool
extends EditorTool
## Racer tool (key 7): places the player's start and the AI opponents.
## Subtools (toolbar row 2):
##   Opponent  click the world to add an opponent (snapped to the bound); keep the button
##             held and drag to rotate it (Shift: 15 degree steps).
##   Cop       the same, but the new opponent is a police car (is_cop; its car type goes to the .rinf's CopCarTypes).
##   Formation opens a dialog to build a starting-grid template (rows x columns, a car or no car per slot, the player's slot).
##             OK, then move the mouse over the map: the whole grid follows it, each car snapped to the bound on its own.
##             Click to place it (hold and drag to aim it), as many times as you like; Esc stops. Several grids can live in
##             one race; the player's start is only moved by the first placement (there is a single player).
##   Player    click to put the player's start there; hold and drag to rotate it.
## Moving / rotating placed racers is done with the Edit tool (Move / Rotate subtools).
## Every gesture is ONE undo step. Delete / Backspace removes the selected opponents.
## Frenzy races have no opponents: the Opponent subtool is hidden (RaceMode.no_opponents).
## Follow races: the one opponent is the leader the player follows (a second one is refused), and the Player
## subtool is hidden because a follow race has no player start (RaceMode.has_player_start).

const OPPONENT := &"opponent"
const PLAYER := &"player"
const COP := &"cop"
const FORMATION := &"formation"
const AIM_DEADZONE := 4.0 ## pixels before a press counts as a drag

## Car type given to new opponents (starts as the default car; blank = same as the last opponent in the race).
var car_type: String = OpponentData.DEFAULT_CAR_TYPE
## Car type given to new cops (Cop subtool).
var cop_car_type: String = OpponentData.COP_CAR_TYPES[0]

var _sub_opponent: Dictionary
var _sub_cop: Dictionary
var _sub_player: Dictionary
var _sub_formation: Dictionary

## The starting-grid template of the Formation subtool (edited in FormationDialog).
var formation := FormationTemplate.new()
## Set when the Formation subtool is picked: RacerToolOptions opens the dialog once it has been built.
var open_formation_dialog := false

var _fx_on := false ## a formation is armed: it follows the mouse and a click places it
var _fx_temps: Array[OpponentData] = [] ## the cars of the preview (in race.opponents, but not in the history)
var _fx_player_moved := false
var _fx_player_pos := Vector3.ZERO ## the player start before the preview moved it
var _fx_player_dir := Vector3.ZERO
var _fx_player_done := false ## the player has been placed by this formation session: later copies leave it alone
var _fx_origin := Vector3.ZERO ## the centre of the grid
var _fx_dir := Vector3.RIGHT
var _fx_ref_y := 0.0
var _fx_held := false
var _fx_press_pos := Vector2.ZERO
var _fx_dragged := false
var _vp: RaceViewport
var _target: Object ## OpponentData being placed/moved, or RaceData (= player start)
var _is_new := false
var _old_pos := Vector3.ZERO
var _old_dir := Vector3.ZERO
var _press_pos := Vector2.ZERO
var _dragged := false

func _init() -> void:
	id = &"racer"
	display_name = "Racer"
	hint = "Place the player start and the opponents."
	shortcut_key = KEY_7
	_sub_opponent = {"id": OPPONENT, "name": "Opponent", "hint": "Click to place an opponent; hold and drag to rotate it. Move / rotate placed ones with the Edit tool."}
	_sub_cop = {"id": COP, "name": "Cop", "hint": "Click to place a police car; hold and drag to rotate it. Pick its car in Car type; the Edit tool changes its settings."}
	_sub_formation = {"id": FORMATION, "name": "Formation", "hint": "Build a starting grid in the dialog, press Place, then click the map to put it down (hold and drag to aim it). Esc stops placing."}
	_sub_player = {"id": PLAYER, "name": "Player", "hint": "Click to set the player's start; hold and drag to rotate it. Move / rotate it with the Edit tool."}
	subtools = [_sub_opponent, _sub_cop, _sub_formation, _sub_player]
	subtool = OPPONENT
	# A mode change (Race panel, undo / redo) or a different race can hide the Player subtool.
	Editor.history.changed.connect(_sync_subtools)
	Editor.race_replaced.connect(_sync_subtools)
	Editor.race_replaced.connect(_fx_forget)
	subtool_changed.connect(_on_subtool_changed)

func activate() -> void:
	Editor.notify(current_hint())

func deactivate() -> void:
	_cancel()
	_fx_stop()
	if _vp != null and is_instance_valid(_vp):
		_vp.clear_preview()

func build_options(c: Control) -> void:
	c.add_child(RacerToolOptions.new(self))

## Shows the Opponent subtool only in modes that have opponents (not frenzy) and the Player subtool only in modes that
## have a player start (not follow).
func _sync_subtools() -> void:
	if Editor.race == null:
		return
	var mode := Editor.race.mode()
	var want: Array[Dictionary] = []
	if not mode.no_opponents:
		want.append(_sub_opponent)
		want.append(_sub_cop)
		if not mode.single_opponent:
			want.append(_sub_formation) # a follow race has one leader: no grid
	if mode.has_player_start:
		want.append(_sub_player)
	if want.is_empty():
		want.append(_sub_opponent) # no mode lacks both; never leave the tool without a subtool
	var same := want.size() == subtools.size()
	if same:
		for i in want.size():
			if want[i]["id"] != subtools[i]["id"]:
				same = false
	if same:
		return
	subtools = want
	var keeps := false
	for s in want:
		if s["id"] == subtool:
			keeps = true
	if not keeps:
		subtool = want[0]["id"]
	subtool_changed.emit()

## True for the subtools that add an AI car (Opponent, Cop).
func _places_opponent() -> bool:
	return subtool == OPPONENT or subtool == COP

## True when a second opponent would break the mode (follow: one leader).
func _leader_taken() -> bool:
	var race := Editor.race
	return race.mode().single_opponent and not race.opponents.is_empty()

## True when the mode has no opponents at all (frenzy).
func _opponents_refused() -> bool:
	return Editor.race.mode().no_opponents

const NO_OPPONENTS_MSG := "A frenzy race has no opponents."
const LEADER_TAKEN_MSG := "A follow race has one leader car: move it with the Edit tool, or delete it first."

## Car type for the next opponent.
func new_car_type() -> String:
	# Follow races: the stock leader is always FOLLOW_CAR_TYPE, so an untouched Car type field gives that one.
	if Editor.race.mode().single_opponent and car_type.strip_edges() in ["", OpponentData.DEFAULT_CAR_TYPE]:
		return OpponentData.FOLLOW_CAR_TYPE
	if car_type.strip_edges() != "":
		return car_type.strip_edges()
	var ops := Editor.race.opponents
	return ops.back().car_type if not ops.is_empty() else OpponentData.DEFAULT_CAR_TYPE

# ------------------------------------------------------------------- input

func viewport_input(vp: RaceViewport, event: InputEvent) -> bool:
	_vp = vp
	if subtool == FORMATION:
		return _formation_input(vp, event)
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _target != null:
			_drag(vp, mm)
			return true
		if mm.button_mask == 0:
			_update_preview(vp, mm.position)
		return false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		return _press(vp, mb) if mb.pressed else _release()
	return false

func key_input(_vp_unused: RaceViewport, ev: InputEventKey) -> bool:
	if ev.keycode == KEY_ESCAPE and _fx_on:
		_fx_stop()
		Editor.notify("Stopped placing the formation.")
		return true
	if ev.keycode == KEY_ESCAPE and _target != null:
		_cancel()
		return true
	if ev.keycode == KEY_DELETE or ev.keycode == KEY_BACKSPACE:
		return delete_selected()
	return false

func _press(vp: RaceViewport, mb: InputEventMouseButton) -> bool:
	var race := Editor.race
	var hit := vp.pick(mb.position)
	if hit is OpponentData or hit == race:
		return false # an existing racer: normal click-to-select (move / rotate it with the Edit tool)
	if subtool == PLAYER and not race.mode().has_player_start:
		return true # a follow race has no player start
	if _places_opponent() and _opponents_refused():
		Editor.notify(NO_OPPONENTS_MSG)
		return true
	if _places_opponent() and _leader_taken():
		Editor.notify(LEADER_TAKEN_MSG)
		return true
	var g := vp.pick_placement(mb.position, _reference_y())
	vp.clear_preview()
	if g.is_empty():
		return true
	_press_pos = mb.position
	_dragged = false
	_is_new = true
	if subtool == PLAYER:
		_target = race
	else:
		var o := OpponentData.new()
		if subtool == COP:
			o.car_type = cop_car_type.strip_edges() if cop_car_type.strip_edges() != "" else OpponentData.COP_CAR_TYPES[0]
			o.is_cop = true
		else:
			o.car_type = new_car_type()
		o.direction = race.player_direction
		o.other_lines = OpponentData.default_lines()
		_target = o
		race.opponents.append(o) # temporary (no history) until release
	_old_pos = pos_of(_target)
	_old_dir = dir_of(_target)
	set_pos(_target, g["position"])
	if _target is OpponentData:
		Editor.select([_target])
	race.touch()
	return true

## Held + dragging: the racer turns to face the cursor (Shift: 15 degree steps).
func _drag(vp: RaceViewport, mm: InputEventMouseMotion) -> void:
	if not _dragged and mm.position.distance_to(_press_pos) < AIM_DEADZONE:
		return
	_dragged = true
	var pos := pos_of(_target)
	var p: Variant = vp.ray_on_plane(mm.position, pos.y)
	if p == null:
		return
	var d := Vector3(p.x - pos.x, 0.0, p.z - pos.z)
	if d.length() < 0.5:
		return
	d = d.normalized()
	if mm.shift_pressed:
		var a := snappedf(atan2(d.z, d.x), deg_to_rad(15.0))
		d = Vector3(cos(a), 0.0, sin(a))
	set_dir(_target, d)
	Editor.race.touch()

func _release() -> bool:
	if _target == null:
		return false
	var t := _target
	var new_pos := pos_of(t)
	var new_dir := dir_of(t)
	_target = null
	var race := Editor.race
	# Roll the temporary edits back, then redo them as ONE undoable step.
	if t is OpponentData:
		race.opponents.erase(t)
		t.position = new_pos
		t.direction = new_dir
		Editor.history.execute(ArrayInsertCommand.new(race.opponents, t, -1, "Add cop" if t.is_cop else "Add opponent"))
	else:
		set_pos(t, _old_pos)
		set_dir(t, _old_dir)
		Editor.history.begin_group("Set player start")
		Editor.history.execute(SetPropertyCommand.new(t, &"player_position", new_pos))
		Editor.history.execute(SetPropertyCommand.new(t, &"player_direction", new_dir))
		Editor.history.end_group()
	Editor.select([t])
	race.touch()
	return true

func _cancel() -> void:
	if _target == null:
		return
	if _target is OpponentData:
		Editor.race.opponents.erase(_target)
	else:
		set_pos(_target, _old_pos)
		set_dir(_target, _old_dir)
	_target = null
	Editor.race.touch()

## Delete the selected opponents (one undo step). True if there were any.
static func delete_selected() -> bool:
	var doomed: Array[OpponentData] = []
	for it in Editor.selection:
		if it is OpponentData:
			doomed.append(it)
	if doomed.is_empty():
		return false
	var shifts := false
	for o in doomed:
		if Editor.race.opponents.find(o) < Editor.race.opponents.size() - doomed.size():
			shifts = true
	if doomed.size() > 1:
		Editor.history.begin_group("Delete opponents")
	for o in doomed:
		Editor.history.execute(ArrayRemoveCommand.new(Editor.race.opponents, o, "Delete opponent"))
	if doomed.size() > 1:
		Editor.history.end_group()
	if shifts and _has_opponent_events():
		Editor.notify("Deleted. The triggers' `Event 16` numbers still count the old opponent order: check them.")
	return true

static func _has_opponent_events() -> bool:
	for t in TriggerLinks.all_triggers():
		for e in t.events:
			if e.type_id == TriggerLinks.EVENT_NITRO:
				return true
	return false

# ----------------------------------------------------------------- helpers

static func pos_of(t: Object) -> Vector3:
	return t.player_position if t is RaceData else t.position

static func dir_of(t: Object) -> Vector3:
	return t.player_direction if t is RaceData else t.direction

static func set_pos(t: Object, v: Vector3) -> void:
	if t is RaceData:
		t.player_position = v
	else:
		t.position = v

static func set_dir(t: Object, v: Vector3) -> void:
	if t is RaceData:
		t.player_direction = v
	else:
		t.direction = v

func _reference_y() -> float:
	var race := Editor.race
	if _places_opponent() and not race.opponents.is_empty():
		return race.opponents.back().position.y
	return race.player_position.y

func _update_preview(vp: RaceViewport, pos: Vector2) -> void:
	if _places_opponent() and (_opponents_refused() or _leader_taken()):
		vp.clear_preview() # nothing can be placed
		return
	var g := vp.pick_placement(pos, _reference_y())
	if g.is_empty():
		vp.clear_preview()
		return
	var c := Color(0.4, 1.0, 0.5, 0.3) if g["snapped"] else Color(1.0, 1.0, 1.0, 0.2)
	vp.show_preview(g["position"], 2.0, c)

# --------------------------------------------------------------- formation

func _on_subtool_changed() -> void:
	_fx_stop()
	if subtool == FORMATION and Editor.current_tool == self:
		open_formation_dialog = true

## The dialog was confirmed: arm `t`. Nothing is in the race until the first click.
func start_formation(t: FormationTemplate) -> void:
	formation = t
	_fx_stop()
	var race := Editor.race
	_fx_on = true
	_fx_player_done = false
	_fx_dir = Vector3(race.player_direction.x, 0.0, race.player_direction.z)
	_fx_ref_y = race.player_position.y
	Editor.notify("Move over the map and click to place the formation (hold and drag to aim it, Shift: 15 degree steps). Esc stops.")

## Disarms the formation and removes its preview (the player start goes back where it was).
func stop_formation() -> void:
	_fx_stop()

func _fx_stop() -> void:
	var race := Editor.race
	var had := not _fx_temps.is_empty() or _fx_player_moved
	if race != null:
		for o in _fx_temps:
			race.opponents.erase(o)
		if _fx_player_moved:
			race.player_position = _fx_player_pos
			race.player_direction = _fx_player_dir
	_fx_temps.clear()
	_fx_player_moved = false
	_fx_on = false
	_fx_held = false
	_fx_dragged = false
	if had and race != null:
		race.touch()

## A different race was loaded: the preview went with the old one.
func _fx_forget() -> void:
	_fx_temps.clear()
	_fx_player_moved = false
	_fx_on = false
	_fx_held = false

func _formation_input(vp: RaceViewport, event: InputEvent) -> bool:
	if not _fx_on:
		return false # not armed: normal click-to-select
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _fx_held:
			if not _fx_dragged and mm.position.distance_to(_fx_press_pos) < AIM_DEADZONE:
				return true
			_fx_dragged = true
			var p: Variant = vp.ray_on_plane(mm.position, _fx_origin.y)
			if p == null:
				return true
			var d := Vector3(p.x - _fx_origin.x, 0.0, p.z - _fx_origin.z)
			if d.length() < 0.5:
				return true
			d = d.normalized()
			if mm.shift_pressed:
				var a := snappedf(atan2(d.z, d.x), deg_to_rad(15.0))
				d = Vector3(cos(a), 0.0, sin(a))
			_fx_dir = d
			_fx_layout(vp)
			return true
		if mm.button_mask == 0:
			var g := vp.pick_placement(mm.position, _fx_ref_y)
			if not g.is_empty():
				_fx_origin = g["position"]
				_fx_layout(vp)
		return false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			var g2 := vp.pick_placement(mb.position, _fx_ref_y)
			if g2.is_empty():
				return true
			_fx_origin = g2["position"]
			_fx_press_pos = mb.position
			_fx_dragged = false
			_fx_held = true
			_fx_layout(vp)
			return true
		if _fx_held:
			_fx_held = false
			_fx_commit()
			return true
	return false

## Puts the preview cars (and the player, the first time) on the grid around _fx_origin, facing _fx_dir. Every slot is
## snapped to the bound on its own, so a grid on a slope or a bend follows the surface.
func _fx_layout(vp: RaceViewport) -> void:
	var race := Editor.race
	var f := Vector3(_fx_dir.x, 0.0, _fx_dir.z)
	f = f.normalized() if f.length() > 0.001 else Vector3.RIGHT
	var right := f.cross(Vector3.UP)
	var place_player := formation.has_player() and race.mode().has_player_start and not _fx_player_done
	if _fx_temps.is_empty():
		var car := new_car_type()
		for _i in formation.opponent_count():
			var o := OpponentData.new()
			o.car_type = car
			o.other_lines = OpponentData.default_lines()
			race.opponents.append(o) # temporary (no history) until the click
			_fx_temps.append(o)
	var k := 0
	for r in formation.rows:
		for c in formation.cols:
			var v := formation.get_cell(r, c)
			if v == FormationTemplate.EMPTY:
				continue
			var off := formation.local_offset(r, c)
			var p := _fx_origin + right * off.x + f * off.y
			p.y = _fx_height(vp, p)
			if v == FormationTemplate.OPPONENT:
				if k < _fx_temps.size():
					_fx_temps[k].position = p
					_fx_temps[k].direction = f
				k += 1
			elif place_player:
				if not _fx_player_moved:
					_fx_player_moved = true
					_fx_player_pos = race.player_position
					_fx_player_dir = race.player_direction
				race.player_position = p
				race.player_direction = f
	race.touch()

func _fx_height(vp: RaceViewport, p: Vector3) -> float:
	if Settings.snap_to_bound:
		var h: Variant = vp.surface_height_at(p.x, p.z, _fx_origin.y)
		if h != null:
			return float(h)
	return _fx_origin.y

## The click: the preview becomes real, as ONE undo step. The formation stays armed for the next copy.
func _fx_commit() -> void:
	var race := Editor.race
	if _fx_temps.is_empty() and not _fx_player_moved:
		return
	var placed: Array[OpponentData] = []
	placed.append_array(_fx_temps)
	var moved := _fx_player_moved
	var new_pos := race.player_position
	var new_dir := race.player_direction
	# Roll the preview back, then redo it through the history.
	for o in placed:
		race.opponents.erase(o)
	if moved:
		race.player_position = _fx_player_pos
		race.player_direction = _fx_player_dir
	_fx_temps.clear()
	_fx_player_moved = false
	Editor.history.begin_group("Place formation")
	for o in placed:
		Editor.history.execute(ArrayInsertCommand.new(race.opponents, o, -1, "Add opponent"))
	if moved:
		Editor.history.execute(SetPropertyCommand.new(race, &"player_position", new_pos))
		Editor.history.execute(SetPropertyCommand.new(race, &"player_direction", new_dir))
		_fx_player_done = true
	Editor.history.end_group()
	_fx_ref_y = _fx_origin.y
	var sel: Array = []
	sel.append_array(placed)
	if moved:
		sel.append(race)
	Editor.select(sel)
	race.touch()
	Editor.notify("Placed %d opponent(s)%s. Click again for another copy, Esc stops." % [placed.size(), " and the player start" if moved else ""])
