class_name OutlinerPanel
extends Tree
## Tree of everything in the race; clicking selects, selection is mirrored.

## Emitted when an item is double-clicked (or Enter is pressed on it).
signal item_focus_requested(item: Object)

var _syncing := false

func _ready() -> void:
	name = "Outliner"
	hide_root = true
	select_mode = Tree.SELECT_MULTI
	multi_selected.connect(_on_multi_selected)
	item_activated.connect(_on_item_activated)
	Editor.race_replaced.connect(_queue_rebuild)
	Editor.history.changed.connect(_queue_rebuild)
	Editor.intersections_changed.connect(_queue_rebuild)
	Editor.aib_changed.connect(_queue_rebuild)
	Editor.selection_changed.connect(_sync_selection)
	_rebuild()

var _pending := false
func _queue_rebuild() -> void:
	if _pending:
		return
	_pending = true
	_rebuild.call_deferred()

func _rebuild() -> void:
	_pending = false
	_syncing = true
	clear()
	var root := create_item()
	var r := Editor.race
	var mode := r.mode()
	if mode.has_player_start:
		_group(root, "Player start", [r])
	if mode.has_checkpoints:
		_group(root, "Checkpoints", r.checkpoints)
	if mode.has_power_ups:
		_group(root, "Power-ups", r.power_ups)
	_group(root, "Opponents", r.opponents)
	_group(root, "Trigger lines", r.triggers)
	_group(root, "Timer triggers", r.timer_triggers)
	_group(root, "Controlled ambients", r.ambients)
	_group(root, "Trams", r.trains)
	_group(root, "Shortcuts", r.shortcuts)
	_group(root, "Props", r.props)
	_group(root, "Prop splines", r.prop_splines)
	_group(root, "Road overrides (%s)" % Editor.intersections_city, Editor.intersections, true)
	if Editor.aib != null:
		_group(root, "Roads (AIB)", Editor.aib.roads, true)
	_syncing = false
	_sync_selection()

func _group(root: TreeItem, title: String, items: Array, collapse: bool = false) -> void:
	var g := create_item(root)
	g.set_text(0, "%s (%d)" % [title, items.size()])
	g.set_selectable(0, false)
	g.collapsed = collapse or items.size() > 40
	for it in items:
		var ti := create_item(g)
		ti.set_text(0, SelectionUtil.label_of(it))
		ti.set_metadata(0, it)

func _on_multi_selected(item: TreeItem, _col: int, _sel: bool) -> void:
	if _syncing:
		return
	var picked: Array = []
	var it := get_next_selected(null)
	while it != null:
		picked.append(it.get_metadata(0))
		it = get_next_selected(it)
	_syncing = true
	Editor.select(picked)
	_syncing = false

func _on_item_activated() -> void:
	var ti := get_selected()
	if ti == null or ti.get_metadata(0) == null:
		return
	item_focus_requested.emit(ti.get_metadata(0))

func _sync_selection() -> void:
	if _syncing:
		return
	_syncing = true
	deselect_all()
	var g := get_root().get_first_child() if get_root() else null
	while g != null:
		var c := g.get_first_child()
		while c != null:
			if Editor.is_selected(c.get_metadata(0)):
				c.select(0)
			c = c.get_next()
		g = g.get_next()
	_syncing = false
