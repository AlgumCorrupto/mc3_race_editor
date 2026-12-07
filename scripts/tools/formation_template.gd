class_name FormationTemplate
extends RefCounted
## A starting-grid formation: rows x columns of slots. Row 0 is the FRONT of the grid, column 0 its LEFT side
## (looking in the direction of travel). Each slot holds no car, an opponent, or the player's start (at most one).
## Used by FormationDialog (editing) and RacerTool's Formation subtool (placing).

const EMPTY := 0
const OPPONENT := 1
const PLAYER := 2

var rows := 2
var cols := 2
var cells := PackedInt32Array() ## row-major: cells[row * cols + col]
var lane_spacing := 5.0 ## distance between two slots of a row (sideways)
var row_spacing := 8.0 ## distance between two rows (along the direction of travel)

func _init() -> void:
	cells.resize(rows * cols)
	cells.fill(OPPONENT)

func get_cell(r: int, c: int) -> int:
	return cells[r * cols + c]

func set_cell(r: int, c: int, v: int) -> void:
	cells[r * cols + c] = v

## New rows go at the back, new columns on the right; new slots hold an opponent.
func add_row() -> void:
	rows += 1
	for c in cols:
		cells.append(OPPONENT)

func add_column() -> void:
	var out := PackedInt32Array()
	for r in rows:
		for c in cols:
			out.append(cells[r * cols + c])
		out.append(OPPONENT)
	cols += 1
	cells = out

func remove_row() -> void:
	if rows <= 1:
		return
	rows -= 1
	cells.resize(rows * cols)

func remove_column() -> void:
	if cols <= 1:
		return
	var out := PackedInt32Array()
	for r in rows:
		for c in cols - 1:
			out.append(cells[r * cols + c])
	cols -= 1
	cells = out

## Left click: opponent <-> no opponent. The player's slot becomes empty.
func toggle(r: int, c: int) -> void:
	set_cell(r, c, OPPONENT if get_cell(r, c) == EMPTY else EMPTY)

## Right click: the player's start goes here (the previous one is cleared); on the player's slot it removes it.
func toggle_player(r: int, c: int) -> void:
	if get_cell(r, c) == PLAYER:
		set_cell(r, c, EMPTY)
		return
	for i in cells.size():
		if cells[i] == PLAYER:
			cells[i] = EMPTY
	set_cell(r, c, PLAYER)

func opponent_count() -> int:
	var n := 0
	for v in cells:
		if v == OPPONENT:
			n += 1
	return n

func has_player() -> bool:
	return cells.has(PLAYER)

## Offset of a slot from the centre of the grid: x = sideways (to the right), y = forward.
func local_offset(r: int, c: int) -> Vector2:
	return Vector2((c - (cols - 1) * 0.5) * lane_spacing, ((rows - 1) * 0.5 - r) * row_spacing)

func copy() -> FormationTemplate:
	var t := FormationTemplate.new()
	t.rows = rows
	t.cols = cols
	t.cells = cells.duplicate()
	t.lane_spacing = lane_spacing
	t.row_spacing = row_spacing
	return t
