class_name RouteToolOptions
extends HBoxContainer
## Row 3 of the Edit tool's Probability subtool (and of the Shortcut tool):
##   route picker     - "all" (the route shared by every opponent) or an opponent, whose own
##                      waypoints / edges / probabilities are stored as a ramification of it
##   edge fields      - probability of the selected edge, total of the edges leaving the same
##                      waypoint, Normalize (scale them so they add up to 1)
## Values are written with SetPropertyCommand / RouteActions, so they are undoable (scrubbing
## the spin box merges into one step).

var _picker: OptionButton
var _info: Label
var _edge_box: HBoxContainer
var _prob: SpinBox
var _total: Label
var _picker_sig := ""

var _edge_source := Callable() ## optional: returns the edges the fields work on (default: the selected route edges)

## `edge_source`: a Callable returning Array[RouteEdge], for callers whose selection is not an edge (the Edit tool's shortcut
## Probability subtool works on the edges that follow the selected shortcut).
func _init(edge_source: Callable = Callable()) -> void:
	_edge_source = edge_source

## The edges the fields work on. Start edges (see RouteActions.probability_locked) are left out: their probability
## is not editable, so when only those are selected the whole probability row is hidden.
func _edges() -> Array[RouteEdge]:
	var all: Array[RouteEdge] = []
	if _edge_source.is_valid():
		all.assign(_edge_source.call())
	else:
		all = RouteActions.selected_edges()
	var out: Array[RouteEdge] = []
	for e in all:
		if not RouteActions.probability_locked(e):
			out.append(e)
	return out

func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = "Route"
	l.visible = false # one route per race: nothing to pick
	add_child(l)
	_picker = OptionButton.new()
	_picker.item_selected.connect(_on_picked)
	_picker.visible = false
	add_child(_picker)
	_info = Label.new()
	_info.clip_text = true
	_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_info.modulate = Color(1, 1, 1, 0.65)
	add_child(_info)

	_edge_box = HBoxContainer.new()
	_edge_box.add_theme_constant_override("separation", 8)
	var pl := Label.new()
	pl.text = "Edge probability"
	_edge_box.add_child(pl)
	_prob = SpinBox.new()
	_prob.min_value = 0.0
	_prob.max_value = 1.0
	_prob.step = 0.01
	_prob.custom_minimum_size.x = 90
	_prob.value_changed.connect(_on_prob)
	_edge_box.add_child(_prob)
	_total = Label.new()
	_total.tooltip_text = "Total probability of the edges leaving the same waypoint. It is assumed to be meant to add up to 1 (not verified against the game)."
	_edge_box.add_child(_total)
	var norm := Button.new()
	norm.text = "Normalize"
	norm.tooltip_text = "Scale the edges leaving the same waypoint so their probabilities add up to 1."
	norm.pressed.connect(_on_normalize)
	_edge_box.add_child(norm)
	add_child(_edge_box)

	Editor.race_replaced.connect(_refresh)
	Editor.selection_changed.connect(_refresh)
	_refresh()
	set_process(true)

func _process(_delta: float) -> void:
	_refresh() # follows live drags, undo / redo and the selection

func _refresh() -> void:
	var race := Editor.race
	var sig := "%d:%d" % [race.get_instance_id(), race.opponents.size()]
	if sig != _picker_sig:
		_picker_sig = sig
		_picker.clear()
		# Each entry carries its route id (RouteView.id_of) as metadata: "all" is SHARED_ID, an opponent's
		# route is its opponent index, so the shared route is not "route 0".
		_picker.add_item("all (shared)")
		_picker.set_item_metadata(0, RouteView.SHARED_ID)
		for i in race.opponents.size():
			_picker.add_item("%d: %s" % [i, race.opponents[i].car_type])
			_picker.set_item_metadata(i + 1, i)
	var opp := Editor.active_route_opponent()
	var idx := _picker_index_of(RouteView.id_of(opp))
	if idx >= 0 and _picker.selected != idx:
		_picker.select(idx)
	var net := "" if Editor.aib != null else "  (traffic network not loaded: waypoints cannot be placed)"
	if RouteView.is_shared(opp):
		_info.text = "shared by every opponent: %d waypoints, %d edges%s" % [opp.route.waypoints.size(), opp.route.edges.size(), net]
	else:
		_info.text = "+ %d own waypoints, %d own edges (on top of the shared route)%s" % [opp.route.waypoints.size(), opp.route.edges.size(), net]

	var edges := _edges()
	_edge_box.visible = not edges.is_empty()
	if not edges.is_empty():
		var e := edges[0]
		var own := RouteView.override_of(opp, e)
		var shown := own if own != null else e
		if not _prob.get_line_edit().has_focus():
			_prob.set_value_no_signal(shown.probability)
		var total := 0.0
		for sib in RouteView.outgoing(opp, e.from):
			total += sib.probability
		_total.text = "(edges from here add up to %.2f)" % total
		_total.modulate = Color(1, 1, 1, 0.65) if absf(total - 1.0) < 0.001 else MonokaiTheme.ORANGE

func _picker_index_of(route_id: int) -> int:
	for i in _picker.item_count:
		if int(_picker.get_item_metadata(i)) == route_id:
			return i
	return -1

func _on_picked(i: int) -> void:
	var opp := RouteView.by_id(int(_picker.get_item_metadata(i)))
	if opp != null:
		Editor.set_route_opponent(opp)

func _on_prob(v: float) -> void:
	var opp := Editor.active_route_opponent()
	for e in _edges():
		# The box shows 2 decimals: a value it merely re-submits (focus leaving it) must not write anything, least of all an
		# override for a real opponent.
		var own := RouteView.override_of(opp, e)
		if absf((own if own != null else e).probability - v) < 0.005:
			continue
		var t := RouteActions.ensure_own_edge(opp, e) # a shared edge of a real opponent gets an override
		Editor.history.execute(SetPropertyCommand.new(t, &"probability", v, "Set edge probability"))

func _on_normalize() -> void:
	var edges := _edges()
	if not edges.is_empty():
		RouteActions.normalize_outgoing(Editor.active_route_opponent(), edges[0].from)
