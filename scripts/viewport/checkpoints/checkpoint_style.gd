class_name CheckpointStyle
extends RefCounted
## How one checkpoint looks, decided by its role in the race: its colour, its label (from its
## index) and the model drawn inside it. Concrete styles: StartCheckpointStyle, MiddleCheckpointStyle,
## FinishCheckpointStyle. Get one with `RaceMode.checkpoint_style(index, count)`.
##
## To change what a role looks like, edit its subclass; to add a model behaviour, add a
## CheckpointMarker subclass and return it from `create_marker`.

const ARROW_MODEL := "res://resources/models/hud_arrow_01x_h.obj"
const CHECKER_MODEL := "res://resources/models/checker.obj"
const SELECTED_LIGHTEN := 0.4 ## how far a selected checkpoint's colour moves towards white

var index: int = 0 ## position in the race's checkpoint list (set by RaceMode.checkpoint_style)
var ordered: bool = true ## RaceMode.ordered of the race this checkpoint belongs to
var color := Color.WHITE ## base colour of the cylinder, beacon and label (set by subclasses)
## Seconds this checkpoint adds to the clock (frenzy), shown after its label. Negative: the mode has no time bonus.
var time_bonus: float = -1.0

## Text shown above the checkpoint.
func label() -> String:
	return str(index) + _bonus_suffix()

## "  +4s" in a mode with time bonuses, else nothing. Subclasses add it to their own label.
func _bonus_suffix() -> String:
	if time_bonus < 0.0:
		return ""
	return "  +%ss" % String.num(time_bonus, 1).trim_suffix(".0")

## The colour to draw with; lightened when selected.
func display_color(selected: bool) -> Color:
	return color.lerp(Color.WHITE, SELECTED_LIGHTEN) if selected else color

## Colour of the label text (subclasses override it when `color` wouldn't be readable).
func label_color(selected: bool) -> Color:
	return display_color(selected)

## The model shown inside the checkpoint. `display_color` is the colour the checkpoint is drawn
## with right now; `next` is the checkpoint that follows it in the race (null if there is none).
## Never null: return NoMarker for "no model".
func create_marker(_display_color: Color, _next: CheckpointData) -> CheckpointMarker:
	return NoMarker.new()
