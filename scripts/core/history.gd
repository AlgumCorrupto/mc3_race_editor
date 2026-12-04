class_name EditHistory
extends RefCounted
## Undo/redo stack with merge support and a "saved" marker for the dirty flag.

signal changed ## Emitted whenever the stacks or dirty state change.

const MERGE_WINDOW_MSEC := 600
const MAX_ENTRIES := 500

var _undo: Array[EditorCommand] = []
var _redo: Array[EditorCommand] = []
var _saved_marker: EditorCommand = null ## Top of the undo stack at last save.
var _saved_is_empty := true
var _last_exec_msec := 0
var _group_depth := 0
var _group: CompositeCommand = null

func can_undo() -> bool: return not _undo.is_empty()
func can_redo() -> bool: return not _redo.is_empty()
func undo_text() -> String: return _undo.back().description if can_undo() else ""
func redo_text() -> String: return _redo.back().description if can_redo() else ""

func undo_descriptions() -> PackedStringArray:
	var out := PackedStringArray()
	for c in _undo: out.append(c.description)
	return out

func redo_descriptions() -> PackedStringArray:
	var out := PackedStringArray()
	for i in range(_redo.size() - 1, -1, -1): out.append(_redo[i].description)
	return out

func is_dirty() -> bool:
	if _undo.is_empty():
		return not _saved_is_empty
	return _undo.back() != _saved_marker

func mark_saved() -> void:
	_saved_marker = _undo.back() if can_undo() else null
	_saved_is_empty = _undo.is_empty()
	_last_exec_msec = 0 # never merge across a save
	changed.emit()

func clear() -> void:
	_undo.clear()
	_redo.clear()
	_saved_marker = null
	_saved_is_empty = true
	_group = null
	_group_depth = 0
	changed.emit()

## Execute a command and push it onto the undo stack.
func execute(cmd: EditorCommand) -> void:
	var race := Editor.race
	if race == null:
		return
	cmd.do_it(race)
	if _group_depth > 0:
		_group.add(cmd)
		return
	var now := Time.get_ticks_msec()
	var merged := false
	if can_undo() and cmd.merge_key != "" and now - _last_exec_msec <= MERGE_WINDOW_MSEC:
		var top: EditorCommand = _undo.back()
		# Never merge into the command that represents the saved state.
		if top != _saved_marker and top.merge_key == cmd.merge_key:
			merged = top.try_merge(cmd)
	if not merged:
		_undo.append(cmd)
		if _undo.size() > MAX_ENTRIES:
			_undo.pop_front()
	_redo.clear()
	_last_exec_msec = now
	race.touch()
	changed.emit()

func undo() -> void:
	if not can_undo():
		return
	var cmd: EditorCommand = _undo.pop_back()
	cmd.undo_it(Editor.race)
	_redo.append(cmd)
	_last_exec_msec = 0
	Editor.race.touch()
	changed.emit()

func redo() -> void:
	if not can_redo():
		return
	var cmd: EditorCommand = _redo.pop_back()
	cmd.do_it(Editor.race)
	_undo.append(cmd)
	_last_exec_msec = 0
	Editor.race.touch()
	changed.emit()

## Group several commands into a single undo step:
##   Editor.history.begin_group("Delete selection")
##   ... execute(...) ...
##   Editor.history.end_group()
func begin_group(description: String) -> void:
	if _group_depth == 0:
		_group = CompositeCommand.new()
		_group.description = description
	_group_depth += 1

func end_group() -> void:
	_group_depth -= 1
	if _group_depth > 0:
		return
	var g := _group
	_group = null
	if g.commands.is_empty():
		return
	# Commands were already applied while grouped; just record them.
	_undo.append(g)
	_redo.clear()
	_last_exec_msec = 0
	Editor.race.touch()
	changed.emit()
