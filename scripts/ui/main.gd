extends Control
## Application shell: menu bar, two-row toolbar, 3D viewport, right dock,
## status bar and all dialogs. Pure UI; state lives in the Editor autoload.

enum FileId { NEW, OPEN, SAVE, SAVE_AS, BROWSE_LOC, ZIP_RACES, QUIT }
enum EditId { UNDO, REDO, FIX_ROAD_IDS }
enum ViewId { FRAME_ALL, FRAME_SEL, GRID, INTERSECTIONS, ROUTES, LOAD_BOUND, ROAD_GRAPH, LANES, APPLY_OVERRIDES, GIZMO_DEPTH, TOP_DOWN, TRIGGER_GRAPH, PREVIEW_CITY, LOAD_MAP }
enum OptId { SETTINGS }
enum HelpId { WELCOME, KEYBINDS, ABOUT }

var _file_menu: PopupMenu
var _edit_menu: PopupMenu
var _view_menu: PopupMenu
var _recent_menu: PopupMenu
var _tool_buttons: Dictionary = {}
var _subtool_bar: HBoxContainer
var _tool_options: HBoxContainer
var _viewport: RaceViewport
var _graph: TriggerGraphPanel
var _undo_btn: Button
var _redo_btn: Button
var _last_edit_action_ms: int = 0
var _status: ScrollLabel
var _info: Label

var _welcome: WelcomeDialog
var _about: AboutDialog
var _keybinds: KeybindsDialog
var _options: OptionsDialog
var _open_dialog: FileDialog
var _save_dialog: FileDialog
var _bound_dialog: FileDialog
var _map_dialog: FileDialog
var _zip_dialog: FileDialog
var _new_dialog: NewRaceDialog
var _loc_dialog: LocBrowseDialog
var _discard_dialog: ConfirmationDialog
var _after_discard: Callable

func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MonokaiTheme.apply(get_window())
	_apply_ui_scale()
	Settings.changed.connect(_apply_ui_scale)
	Settings.ui_scale_changed.connect(_apply_ui_scale)
	_build_layout()
	_build_dialogs()
	Editor.dirty_changed.connect(_on_state_changed)
	Editor.race_replaced.connect(_on_state_changed)
	Editor.race_replaced.connect(_refresh_tool_buttons)
	Editor.history.changed.connect(_refresh_tool_buttons) # a mode change can make a tool useless
	Editor.selection_changed.connect(_on_state_changed)
	Editor.status.connect(_set_status)
	Editor.tool_changed.connect(_on_tool_changed)
	for t in Editor.tools:
		t.subtool_changed.connect(_on_subtool_changed.bind(t))
	_on_tool_changed(Editor.current_tool)
	_on_state_changed()
	if Settings.show_welcome:
		(func() -> void: _welcome.popup_centered_clamped(Vector2i(560, 0), 0.9)).call_deferred()

## Crisp UI at any screen scale: the window does not stretch (project setting),
## instead the content scale factor is set from Settings.ui_scale, or when it is
## 0 (auto) from the screen scale / DPI.
func _apply_ui_scale() -> void:
	var f := Settings.ui_scale
	if f <= 0.0:
		f = DisplayServer.screen_get_scale()
		if f <= 1.0:
			var dpi := DisplayServer.screen_get_dpi()
			if dpi >= 120:
				f = snappedf(dpi / 96.0, 0.25)
		f = clampf(f, 1.0, 4.0)
	get_window().content_scale_factor = f

## Ctrl + Plus / Minus: change the UI scale by 0.25 and save it (also when it was on auto).
func _step_ui_scale(dir: int) -> void:
	var cur := get_window().content_scale_factor
	var f := clampf(snappedf(cur + 0.25 * dir, 0.25), 0.5, 4.0)
	if is_equal_approx(f, cur):
		return
	Settings.set_ui_scale(f)
	_set_status("UI scale: %d%%" % roundi(f * 100.0))

# ------------------------------------------------------------------ layout

func _build_layout() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	# Menu bar
	var bar := MenuBar.new()
	root.add_child(bar)
	_file_menu = _make_menu(bar, "File")
	_recent_menu = PopupMenu.new()
	_recent_menu.name = "OpenRecent"
	_recent_menu.index_pressed.connect(_on_recent_pressed)
	_file_menu.add_item("New...", FileId.NEW, KEY_N | KEY_MASK_CMD_OR_CTRL)
	_file_menu.add_item("Open...", FileId.OPEN, KEY_O | KEY_MASK_CMD_OR_CTRL)
	_file_menu.add_child(_recent_menu)
	_file_menu.add_submenu_node_item("Open Recent", _recent_menu)
	_file_menu.add_separator()
	_file_menu.add_item("Save", FileId.SAVE, KEY_S | KEY_MASK_CMD_OR_CTRL)
	_file_menu.add_item("Save As...", FileId.SAVE_AS, KEY_S | KEY_MASK_CMD_OR_CTRL | KEY_MASK_SHIFT)
	_file_menu.add_item("Browse Races (.loc / .locinf)...", FileId.BROWSE_LOC)
	_file_menu.add_item("Zip Races for Sharing...", FileId.ZIP_RACES)
	_file_menu.add_separator()
	_file_menu.add_item("Quit", FileId.QUIT, KEY_Q | KEY_MASK_CMD_OR_CTRL)
	_file_menu.id_pressed.connect(_on_file_menu)
	_file_menu.about_to_popup.connect(_refresh_recent)

	_edit_menu = _make_menu(bar, "Edit")
	_edit_menu.add_item("Undo", EditId.UNDO, KEY_Z | KEY_MASK_CMD_OR_CTRL)
	_edit_menu.add_item("Redo", EditId.REDO, KEY_Y | KEY_MASK_CMD_OR_CTRL)
	_edit_menu.add_separator()
	_edit_menu.add_item("Fix Road Ids From Geometry", EditId.FIX_ROAD_IDS)
	_edit_menu.id_pressed.connect(_on_edit_menu)

	_view_menu = _make_menu(bar, "View")
	_view_menu.add_item("Frame All", ViewId.FRAME_ALL)
	_view_menu.add_item("Frame Selection", ViewId.FRAME_SEL)
	_view_menu.add_check_item("Top-Down Camera (T)", ViewId.TOP_DOWN)
	_view_menu.add_check_item("Trigger Graph", ViewId.TRIGGER_GRAPH)
	_view_menu.add_check_item("Show Grid", ViewId.GRID)
	_view_menu.set_item_checked(_view_menu.get_item_index(ViewId.GRID), Settings.grid_visible)
	_view_menu.add_check_item("Show Road Override Ellipses", ViewId.INTERSECTIONS)
	_view_menu.add_check_item("Show Road Graph (AIB)", ViewId.ROAD_GRAPH)
	_view_menu.add_check_item("Show Lanes (AIB)", ViewId.LANES)
	_view_menu.add_check_item("Apply Road Overrides", ViewId.APPLY_OVERRIDES)
	_view_menu.add_check_item("Gizmos Respect Depth", ViewId.GIZMO_DEPTH)
	_view_menu.set_item_checked(_view_menu.get_item_index(ViewId.INTERSECTIONS), Settings.show_intersections)
	_view_menu.add_separator()
	_view_menu.add_check_item("Preview City (off: Bound Mesh)", ViewId.PREVIEW_CITY)
	_view_menu.add_check_item("Show All AI Routes", ViewId.ROUTES)
	_view_menu.add_separator()
	_view_menu.add_item("Load Bound File...", ViewId.LOAD_BOUND)
	_view_menu.add_item("Load City Map File...", ViewId.LOAD_MAP)
	_sync_view_checks()
	Settings.changed.connect(_sync_view_checks) # e.g. the T key toggles the camera mode
	_view_menu.id_pressed.connect(_on_view_menu)

	var opt := _make_menu(bar, "Options")
	opt.add_item("Settings...", OptId.SETTINGS)
	opt.id_pressed.connect(func(_id: int) -> void: _options.popup_options())

	var help := _make_menu(bar, "Help")
	help.add_item("Welcome Window", HelpId.WELCOME)
	help.add_item("Keybinds", HelpId.KEYBINDS)
	help.add_separator()
	help.add_item("About", HelpId.ABOUT)
	help.id_pressed.connect(_on_help_menu)

	# Toolbar row 1: top level tools
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 4)
	root.add_child(row1)
	var group := ButtonGroup.new()
	for t in Editor.tools:
		var b := Button.new()
		b.text = t.display_name
		b.toggle_mode = true
		b.button_group = group
		b.tooltip_text = "%s  [%s]" % [t.hint, OS.get_keycode_string(t.shortcut_key)]
		b.pressed.connect(Editor.set_tool.bind(t.id))
		row1.add_child(b)
		_tool_buttons[t.id] = b
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(spacer)
	_undo_btn = Button.new()
	_undo_btn.text = "Undo"
	_undo_btn.pressed.connect(_undo)
	row1.add_child(_undo_btn)
	_redo_btn = Button.new()
	_redo_btn.text = "Redo"
	_redo_btn.pressed.connect(_redo)
	row1.add_child(_redo_btn)

	# Toolbar row 2: subtools of the active tool (hidden when it has none)
	_subtool_bar = HBoxContainer.new()
	_subtool_bar.add_theme_constant_override("separation", 4)
	_subtool_bar.visible = false
	root.add_child(_subtool_bar)

	# Toolbar row 3: properties of the active tool / subtool
	var row3_panel := PanelContainer.new()
	root.add_child(row3_panel)
	var row3_scroll := ScrollContainer.new() # a wide options row scrolls instead of widening the window
	row3_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	row3_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row3_panel.add_child(row3_scroll)
	_tool_options = HBoxContainer.new()
	_tool_options.custom_minimum_size.y = 28
	_tool_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row3_scroll.add_child(_tool_options)

	# Viewport | dock
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(split)
	var left := VSplitContainer.new() # viewport on top, the (hidden by default) trigger graph below it
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(left)
	_viewport = RaceViewport.new()
	_viewport.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_viewport)
	_graph = TriggerGraphPanel.new()
	_graph.visible = false
	_graph.item_focus_requested.connect(_viewport.focus_item)
	left.add_child(_graph)
	var tabs := TabContainer.new()
	tabs.custom_minimum_size.x = 320
	split.add_child(tabs)
	tabs.add_child(RacePanel.new())
	var outliner := OutlinerPanel.new()
	outliner.item_focus_requested.connect(_viewport.focus_item)
	tabs.add_child(outliner)
	tabs.add_child(InspectorPanel.new())
	tabs.add_child(HistoryPanel.new())

	# Status bar
	var sb := HBoxContainer.new()
	root.add_child(sb)
	# A long message scrolls (ScrollLabel) instead of widening the window and pushing the Undo / Redo
	# buttons and the dock off screen; it pauses under the mouse and the full text is the tooltip.
	_status = ScrollLabel.new()
	_set_status("Ready")
	sb.add_child(_status)
	_info = Label.new()
	sb.add_child(_info)

func _make_menu(bar: MenuBar, title: String) -> PopupMenu:
	var m := PopupMenu.new()
	m.name = title
	bar.add_child(m)
	return m

func _build_dialogs() -> void:
	_welcome = WelcomeDialog.new()
	_welcome.open_options_requested.connect(func() -> void: _options.popup_options())
	add_child(_welcome)
	_new_dialog = NewRaceDialog.new()
	_new_dialog.race_requested.connect(func(p: Dictionary) -> void: Editor.new_race(p))
	add_child(_new_dialog)
	_loc_dialog = LocBrowseDialog.new()
	_loc_dialog.export_requested.connect(func(p: Dictionary) -> void: Editor.export_to_loc(p))
	_loc_dialog.import_requested.connect(func(p: Dictionary) -> void:
		_guard_unsaved(func() -> void: Editor.import_from_loc(p)))
	add_child(_loc_dialog)
	_about = AboutDialog.new(); add_child(_about)
	_keybinds = KeybindsDialog.new(); add_child(_keybinds)
	_options = OptionsDialog.new(); add_child(_options)

	_open_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Open Race")
	_open_dialog.filters = PackedStringArray([
		"*.racep, *.rac ; Race projects and race files",
		"*.racep ; Race projects",
		"*.rac ; Race files (import)"])
	_open_dialog.file_selected.connect(_open_path)
	_save_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Save Race As")
	_save_dialog.filters = PackedStringArray(["*.racep ; Race projects"])
	_save_dialog.file_selected.connect(_save_as_path)

	_bound_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Load Bound File")
	_bound_dialog.filters = PackedStringArray(["*.pck ; Bound files (*_bnd.pck)"])
	_bound_dialog.file_selected.connect(func(p: String) -> void: Editor.load_bound(p))
	_map_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Load City Map File")
	_map_dialog.filters = PackedStringArray(["*.pck ; City map files (<city>.pck)"])
	_map_dialog.file_selected.connect(func(p: String) -> void: Editor.load_map(p))

	_zip_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Zip Races (assets/tune/race)")
	_zip_dialog.filters = PackedStringArray(["*.zip ; Zip archives"])
	_zip_dialog.file_selected.connect(func(p: String) -> void: Editor.zip_races(p))

	_discard_dialog = ConfirmationDialog.new()
	_discard_dialog.title = "Unsaved changes"
	_discard_dialog.dialog_text = "The race has unsaved changes."
	_discard_dialog.ok_button_text = "Save"
	_discard_dialog.add_button("Discard", true, "discard")
	_discard_dialog.confirmed.connect(func() -> void:
		if _do_save(): _after_discard.call())
	_discard_dialog.custom_action.connect(func(_a: StringName) -> void:
		_discard_dialog.hide()
		_after_discard.call())
	add_child(_discard_dialog)

func _make_file_dialog(mode: FileDialog.FileMode, p_title: String) -> FileDialog:
	var d := FileDialog.new()
	d.file_mode = mode
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.title = p_title
	d.filters = PackedStringArray(["*.rac ; Race files"])
	if Settings.game_path != "":
		d.current_dir = Settings.game_path
	add_child(d)
	return d

# --------------------------------------------------------------- callbacks

func _on_file_menu(id: int) -> void:
	match id:
		FileId.NEW: _guard_unsaved(func() -> void: _new_dialog.popup_for(Editor.race.info.city))
		FileId.OPEN: _guard_unsaved(func() -> void:
			_goto_race_dir(_open_dialog)
			_open_dialog.popup_centered_ratio(0.6))
		FileId.SAVE: _do_save()
		FileId.SAVE_AS: _popup_save_dialog()
		FileId.BROWSE_LOC: _loc_dialog.popup_for(Editor.race)
		FileId.ZIP_RACES: _popup_zip_dialog()
		FileId.QUIT: _guard_unsaved(func() -> void: get_tree().quit())

func _on_edit_menu(id: int) -> void:
	if id == EditId.UNDO: _undo()
	elif id == EditId.REDO: _redo()
	elif id == EditId.FIX_ROAD_IDS: Editor.notify(RoadIdFix.run())

## Undo/redo entry points (menu, toolbar buttons, key fallback). The short
## de-dup window stops one key press that reaches two of these paths from
## undoing twice.
func _edit_action_ok() -> bool:
	var now := Time.get_ticks_msec()
	if now - _last_edit_action_ms < 60:
		return false
	_last_edit_action_ms = now
	return true

func _undo() -> void:
	if not _edit_action_ok() or not Editor.history.can_undo():
		return
	var what := Editor.history.undo_text()
	Editor.history.undo()
	Editor.notify("Undid: %s" % what)

func _redo() -> void:
	if not _edit_action_ok() or not Editor.history.can_redo():
		return
	var what := Editor.history.redo_text()
	Editor.history.redo()
	Editor.notify("Redid: %s" % what)

func _on_view_menu(id: int) -> void:
	match id:
		ViewId.FRAME_ALL: _viewport.frame_all()
		ViewId.FRAME_SEL: _viewport.frame_selection()
		ViewId.INTERSECTIONS: _toggle_view_setting("show_intersections")
		ViewId.PREVIEW_CITY: _toggle_view_setting("preview_city")
		ViewId.ROUTES: _toggle_view_setting("show_routes")
		ViewId.ROAD_GRAPH: _toggle_view_setting("show_road_graph")
		ViewId.LANES: _toggle_view_setting("show_lanes")
		ViewId.APPLY_OVERRIDES: _toggle_view_setting("apply_overrides")
		ViewId.GIZMO_DEPTH: _toggle_view_setting("gizmo_depth_test")
		ViewId.LOAD_BOUND: _bound_dialog.popup_centered_ratio(0.6)
		ViewId.LOAD_MAP: _map_dialog.popup_centered_ratio(0.6)
		ViewId.GRID: _toggle_view_setting("grid_visible")
		ViewId.TOP_DOWN: _toggle_view_setting("top_down_camera")
		ViewId.TRIGGER_GRAPH:
			_graph.visible = not _graph.visible
			_view_menu.set_item_checked(_view_menu.get_item_index(ViewId.TRIGGER_GRAPH), _graph.visible)

func _sync_view_checks() -> void:
	var map := {
		ViewId.GRID: Settings.grid_visible, ViewId.INTERSECTIONS: Settings.show_intersections,
		ViewId.PREVIEW_CITY: Settings.preview_city,
		ViewId.ROUTES: Settings.show_routes, ViewId.ROAD_GRAPH: Settings.show_road_graph,
		ViewId.LANES: Settings.show_lanes, ViewId.APPLY_OVERRIDES: Settings.apply_overrides,
		ViewId.GIZMO_DEPTH: Settings.gizmo_depth_test, ViewId.TOP_DOWN: Settings.top_down_camera,
	}
	for id in map:
		_view_menu.set_item_checked(_view_menu.get_item_index(id), map[id])

func _toggle_view_setting(prop: String) -> void:
	Settings.set(prop, not Settings.get(prop))
	Settings.save_settings()
	_sync_view_checks()

func _on_help_menu(id: int) -> void:
	match id:
		HelpId.WELCOME: _welcome.popup_centered_clamped(Vector2i(560, 0), 0.9)
		HelpId.KEYBINDS: _keybinds.popup_centered_clamped(Vector2i(560, 480), 0.9)
		HelpId.ABOUT: _about.popup_centered_clamped(Vector2i(420, 0), 0.9)

func _refresh_recent() -> void:
	_recent_menu.clear()
	for p in Settings.recent_files:
		_recent_menu.add_item(p)
	if Settings.recent_files.is_empty():
		_recent_menu.add_item("(empty)")
		_recent_menu.set_item_disabled(0, true)
	else:
		_recent_menu.add_separator()
		_recent_menu.add_item("Clear Recent")

func _on_recent_pressed(idx: int) -> void:
	if idx < Settings.recent_files.size():
		var path := Settings.recent_files[idx]
		_guard_unsaved(func() -> void: _open_path(path))
	else:
		Settings.clear_recent()

func _on_tool_changed(t: EditorTool) -> void:
	if _tool_buttons.has(t.id):
		(_tool_buttons[t.id] as Button).set_pressed_no_signal(true)
	_rebuild_tool_rows(t)

## Greys out the tools the race's mode has no use for (the Checkpoint tool in a follow race); if the active one
## just became unavailable, falls back to the Select tool.
func _refresh_tool_buttons() -> void:
	for t in Editor.tools:
		if not _tool_buttons.has(t.id):
			continue
		var b: Button = _tool_buttons[t.id]
		var ok := t.is_available()
		b.disabled = not ok
		b.tooltip_text = "%s  [%s]" % [t.hint, OS.get_keycode_string(t.shortcut_key)] if ok \
			else t.unavailable_reason()
	if Editor.current_tool != null and not Editor.current_tool.is_available():
		Editor.set_tool(&"select")

func _on_subtool_changed(t: EditorTool) -> void:
	if t == Editor.current_tool:
		_rebuild_tool_rows(t)

## Rows 2 (subtools) and 3 (properties) for the active tool.
func _rebuild_tool_rows(t: EditorTool) -> void:
	for c in _subtool_bar.get_children():
		_subtool_bar.remove_child(c)
		c.queue_free()
	_subtool_bar.visible = not t.subtools.is_empty()
	if not t.subtools.is_empty():
		var l := Label.new()
		l.text = t.display_name + ":"
		_subtool_bar.add_child(l)
		var group := ButtonGroup.new()
		for s in t.subtools:
			var b := Button.new()
			b.text = s["name"]
			b.toggle_mode = true
			b.button_group = group
			b.tooltip_text = s.get("hint", "")
			b.button_pressed = s["id"] == t.subtool
			b.pressed.connect(t.set_subtool.bind(s["id"]))
			_subtool_bar.add_child(b)
	for c in _tool_options.get_children():
		_tool_options.remove_child(c)
		c.queue_free()
	t.build_options(_tool_options)
	_set_status(t.current_hint())

func _set_status(m: String) -> void:
	_status.text = m

func _on_state_changed() -> void:
	var h := Editor.history
	_edit_menu.set_item_text(0, "Undo " + h.undo_text() if h.can_undo() else "Undo")
	_edit_menu.set_item_text(1, "Redo " + h.redo_text() if h.can_redo() else "Redo")
	_edit_menu.set_item_disabled(0, not h.can_undo())
	_edit_menu.set_item_disabled(1, not h.can_redo())
	_undo_btn.disabled = not h.can_undo()
	_redo_btn.disabled = not h.can_redo()
	_undo_btn.tooltip_text = ("Undo: " + h.undo_text() + "  [Ctrl+Z]") if h.can_undo() else "Nothing to undo"
	_redo_btn.tooltip_text = ("Redo: " + h.redo_text() + "  [Ctrl+Y]") if h.can_redo() else "Nothing to redo"
	var title := "%s%s - Race Editor" % [Editor.race.display_name(), "*" if Editor.is_dirty() else ""]
	get_window().title = title
	_info.text = "Selected: %d   |   %s" % [Editor.selection.size(), Editor.race.mode().display_name]

# ------------------------------------------------------------------- files

## Start file dialogs in <game>/assets/tune/race when known.
func _goto_race_dir(d: FileDialog) -> void:
	var dir := OverrideFile.race_dir()
	if dir != "":
		d.current_dir = dir

func _guard_unsaved(then: Callable) -> void:
	if not Editor.is_dirty():
		then.call()
		return
	_after_discard = then
	_discard_dialog.popup_centered()

func _open_path(path: String) -> void:
	Editor.open_race(path)

func _do_save() -> bool:
	if Editor.race.file_path == "":
		_popup_save_dialog()
		return false
	return Editor.save_project()

func _popup_save_dialog() -> void:
	_save_dialog.current_file = Editor.race.display_name() + "." + ProjectFile.EXTENSION
	_save_dialog.popup_centered_ratio(0.6)

func _popup_zip_dialog() -> void:
	if OverrideFile.race_dir() == "":
		Editor.notify("Set the game path in Options > Settings first (assets/tune/race was not found).")
		return
	_zip_dialog.current_file = "races.zip"
	_zip_dialog.popup_centered_ratio(0.6)

func _save_as_path(path: String) -> void:
	Editor.save_project(path)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_guard_unsaved(func() -> void: get_tree().quit())

func _unhandled_key_input(event: InputEvent) -> void:
	# Fallback so Ctrl+Z / Ctrl+Y / Ctrl+Shift+Z work wherever focus is (the menu
	# accelerators handle them first when they fire; see _edit_action_ok).
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo or not (k.ctrl_pressed or k.meta_pressed):
		return
	# Ctrl + Plus / Minus: UI scale (works everywhere, also in text fields)
	var step := 0
	match k.keycode:
		KEY_MINUS, KEY_KP_SUBTRACT: step = -1
		KEY_PLUS, KEY_EQUAL, KEY_KP_ADD: step = 1
	if step != 0:
		_step_ui_scale(step)
		get_viewport().set_input_as_handled()
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return # text fields have their own undo
	if k.keycode == KEY_Z and not k.shift_pressed:
		_undo()
	elif k.keycode == KEY_Y or (k.keycode == KEY_Z and k.shift_pressed):
		_redo()
	else:
		return
	get_viewport().set_input_as_handled()
