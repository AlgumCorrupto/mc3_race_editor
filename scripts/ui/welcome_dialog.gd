class_name WelcomeDialog
extends AcceptDialog
## First-run modal. Reopen anytime from Help > Welcome Window.

signal open_options_requested

func _ready() -> void:
	title = "Welcome to Race Editor"
	exclusive = true
	min_size = Vector2i(560, 360)
	ok_button_text = "Close"

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)

	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.custom_minimum_size = Vector2(520, 220)
	text.text = "[b]Race Editor[/b] is a tool for creating and editing races.\n\n" \
		+ "A race is a chain of [b]checkpoints[/b] with a [b]mode[/b] (ordered, circuit, unordered, ...), " \
		+ "opponents and the paths the AI follows, shortcuts, and [b]scripted events[/b] fired when the " \
		+ "player crosses a trigger line.\n\n" \
		+ "[b]Getting started[/b]\n" \
		+ "  1. Open [b]Options[/b] and set the path to your game.\n" \
		+ "  2. Use [b]File > Open[/b] to load a .racep project or import a game .rac (its .rinf is loaded alongside). Use [b]File > Browse Races[/b] to import races from, or export the open race to, the game's .loc / .locinf lists (it writes the .rac + .rinf too).\n" \
		+ "  3. Move with WASD / Q / E; drag with the right mouse button to rotate the camera, Alt + right mouse to pan.\n\n" \
		+ "See [b]Help > Keybinds[/b] for all shortcuts."
	box.add_child(text)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)

	var opts := Button.new()
	opts.text = "Open Options..."
	opts.pressed.connect(func() -> void:
		hide()
		open_options_requested.emit())
	row.add_child(opts)

	var dont := Button.new()
	dont.text = "Don't show again"
	dont.pressed.connect(func() -> void:
		Settings.show_welcome = false
		Settings.save_settings()
		hide())
	row.add_child(dont)
