class_name ScrollLabel
extends Control
## A one-line label that never widens its parent: when the text is longer than the space it gets, it
## scrolls (marquee). It waits HOLD seconds at the start, scrolls to the end, waits HOLD seconds there,
## jumps back and repeats. While the mouse is over it the scroll is paused; HOLD seconds after the mouse
## leaves it continues. A new text starts again from the beginning (after the same wait). The full text
## is also the tooltip.

const SPEED := 45.0 ## px per second
const HOLD := 3.0 ## seconds: at the start, at the end, and after the mouse leaves

enum Phase { START, SCROLL, END }

var text: String = "":
	set(v):
		if v == text:
			return
		text = v
		tooltip_text = v
		_label.text = v
		_restart()
		update_minimum_size()

var _label := Label.new()
var _phase := Phase.START
var _wait := HOLD
var _hover := false

func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_PASS # needs the mouse events (hover + tooltip)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	add_child(_label)
	mouse_entered.connect(func() -> void: _hover = true)
	mouse_exited.connect(_on_mouse_exited)

## Never asks for the text's width (that is what widened the window), only for its height.
func _get_minimum_size() -> Vector2:
	return Vector2(0.0, _label.get_minimum_size().y)

func _restart() -> void:
	_phase = Phase.START
	_wait = HOLD
	_label.position.x = 0.0

func _on_mouse_exited() -> void:
	_hover = false
	_wait = HOLD # wait before it starts moving again

func _process(delta: float) -> void:
	var overflow := _label.get_minimum_size().x - size.x
	if overflow <= 0.0:
		_label.position.x = 0.0
		_phase = Phase.START
		_wait = HOLD
		return
	if _hover:
		return # paused under the mouse
	if _wait > 0.0:
		_wait -= delta
		return
	match _phase:
		Phase.START:
			_phase = Phase.SCROLL
		Phase.SCROLL:
			_label.position.x = maxf(-overflow, _label.position.x - SPEED * delta)
			if _label.position.x <= -overflow:
				_phase = Phase.END
				_wait = HOLD
		Phase.END:
			_restart()
