class_name PropPreloader
extends Node
## Loads the race props when the application starts (and again when the game path changes): every
## `*prop_race*.pck` and every city props pack (`*_props.pck`, one mesh per type inside) of
## <game path>/assets/resources/prop is read and its mesh is decoded, or taken from
## the PropCache (.scn) when it is there. The work is spread over frames (a few milliseconds each), so the
## window stays responsive; when it is done the view is redrawn, so props already in the race show their meshes.
## Added as a child of the Editor autoload.

const BUDGET_MS := 6 ## per frame

var _queue: PackedStringArray = []
var _pending: Array[PropTypeFile] = [] ## types of the pack being read (a city props pack holds many)
var _total := 0
var _done := 0
var _decoded := 0
var _t0 := 0

func _ready() -> void:
	set_process(false)
	start()

## (Re)starts the preload of the packs of the current game path.
func start() -> void:
	PropLibrary.invalidate()
	_t0 = Time.get_ticks_msec()
	_queue = PropLibrary.pack_files()
	_total = _queue.size()
	_pending.clear()
	_done = 0
	_decoded = 0
	set_process(_total > 0)

func _process(_delta: float) -> void:
	var t0 := Time.get_ticks_msec()
	while (not _pending.is_empty() or _done < _total) and Time.get_ticks_msec() - t0 < BUDGET_MS:
		if _pending.is_empty():
			var packs := PropLibrary.read_packs(_queue[_done])
			for i in range(packs.size() - 1, -1, -1): # reversed: pop_back() takes them in file order
				_pending.append(packs[i])
			_done += 1
			continue
		var pack: PropTypeFile = _pending.pop_back()
		if pack.get_mesh() != null:
			_decoded += 1
	if not _pending.is_empty() or _done < _total:
		if _done % 5 == 0:
			Editor.status.emit("Loading props %d / %d..." % [_done, _total])
		return
	set_process(false)
	print("PropPreloader: %d files, %d prop types with geometry, %d ms" % [_total, _decoded, Time.get_ticks_msec() - _t0])
	Editor.status.emit("Props loaded: %d prop types have geometry." % _decoded)
	PropLibrary.invalidate() # lists made while loading may have been partial
	if not Editor.race.props.is_empty() or not Editor.race.prop_splines.is_empty():
		Editor.race.touch() # redraw: the props in the race can show their meshes now
