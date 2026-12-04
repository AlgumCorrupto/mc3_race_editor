class_name OptionsDialog
extends ConfirmationDialog
## Application settings. Add a row in _build() + load/save in _load()/_apply().

var _game_path: LineEdit
var _browse: FileDialog
var _speed: SpinBox
var _fast: SpinBox
var _sens: SpinBox
var _invert: CheckBox
var _move_damping: SpinBox
var _rot_damping: SpinBox
var _grid: CheckBox
var _snap: SpinBox
var _bound_alpha: SpinBox
var _cp_height: SpinBox
var _autosave: SpinBox
var _ui_scale: SpinBox

func _ready() -> void:
	title = "Options"
	exclusive = true
	min_size = Vector2i(560, 380)
	ok_button_text = "Save"
	_build()
	confirmed.connect(_apply)

func popup_options() -> void:
	_load()
	popup_centered_clamped(Vector2i(560, 0), 0.9)

func _row(grid: GridContainer, label: String, control: Control) -> void:
	var l := Label.new()
	l.text = label
	grid.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)

func _spin(minv: float, maxv: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	return s

func _build() -> void:
	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(540, 280)
	add_child(tabs)

	var general := GridContainer.new()
	general.name = "General"
	general.columns = 2
	tabs.add_child(general)
	var path_row := HBoxContainer.new()
	_game_path = LineEdit.new()
	_game_path.placeholder_text = "Game root (contains assets/tune/race)"
	_game_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_row.add_child(_game_path)
	var b := Button.new()
	b.text = "Browse..."
	b.pressed.connect(func() -> void: _browse.popup_centered_ratio(0.6))
	path_row.add_child(b)
	_row(general, "Game path", path_row)
	var cache_row := HBoxContainer.new()
	var cache_label := Label.new()
	cache_label.text = CityCache.global_dir()
	cache_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cache_label.clip_text = true
	cache_label.tooltip_text = "Parsed intersections and bound meshes are cached here (decoded prop meshes in the props subfolder)."
	cache_row.add_child(cache_label)
	var clear_btn := Button.new()
	clear_btn.text = "Clear cache"
	clear_btn.pressed.connect(func() -> void:
		var n := CityCache.clear()
		var np := PropCache.clear()
		Editor.reload_city_data(true)
		Editor.notify("Cleared %d cached cities and %d cached props and reloaded" % [n, np]))
	cache_row.add_child(clear_btn)
	_row(general, "City cache", cache_row)
	_ui_scale = _spin(0, 4, 0.25)
	_ui_scale.tooltip_text = "0 = automatic (screen scale / DPI)"
	_row(general, "UI scale (0 = auto)", _ui_scale)
	_autosave = _spin(0, 120, 1)
	_autosave.suffix = "min (0 = off)"
	_row(general, "Autosave interval", _autosave)

	var cam := GridContainer.new()
	cam.name = "Camera"
	cam.columns = 2
	tabs.add_child(cam)
	_speed = _spin(1, 500, 1); _row(cam, "Move speed", _speed)
	_fast = _spin(1, 20, 0.5); _row(cam, "Shift multiplier", _fast)
	_sens = _spin(0.01, 2.0, 0.01); _row(cam, "Mouse sensitivity", _sens)
	_invert = CheckBox.new(); _row(cam, "Invert Y", _invert)
	_move_damping = _spin(0, 60, 0.5)
	_move_damping.tooltip_text = "Smoothing of WASD / Q E / right-mouse pan / wheel. Higher = snappier, 0 = off"
	_row(cam, "Movement damping (0 = off)", _move_damping)
	_rot_damping = _spin(0, 100, 0.5)
	_rot_damping.tooltip_text = "Smoothing of Alt + right-mouse rotate / orbit. Higher = snappier, 0 = off"
	_row(cam, "Rotation damping (0 = off)", _rot_damping)

	var vp := GridContainer.new()
	vp.name = "Viewport"
	vp.columns = 2
	tabs.add_child(vp)
	_grid = CheckBox.new(); _row(vp, "Show grid", _grid)
	_snap = _spin(0, 100, 0.5); _row(vp, "Grid snap (0 = off)", _snap)
	_bound_alpha = _spin(0.1, 1.0, 0.05); _row(vp, "Bound mesh opacity", _bound_alpha)
	_cp_height = _spin(10, 1000, 10); _row(vp, "Checkpoint cylinder height", _cp_height)

	_browse = FileDialog.new()
	_browse.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_browse.access = FileDialog.ACCESS_FILESYSTEM
	_browse.title = "Select game folder"
	_browse.dir_selected.connect(func(d: String) -> void: _game_path.text = d)
	add_child(_browse)

func _load() -> void:
	_game_path.text = Settings.game_path
	_autosave.value = Settings.autosave_minutes
	_ui_scale.value = Settings.ui_scale
	_speed.value = Settings.camera_speed
	_fast.value = Settings.camera_fast_multiplier
	_sens.value = Settings.mouse_sensitivity
	_invert.button_pressed = Settings.invert_y
	_move_damping.value = Settings.camera_move_damping
	_rot_damping.value = Settings.camera_rotate_damping
	_grid.button_pressed = Settings.grid_visible
	_snap.value = Settings.grid_snap
	_bound_alpha.value = Settings.bound_opacity
	_cp_height.value = Settings.checkpoint_height

func _apply() -> void:
	Settings.game_path = _game_path.text
	Settings.autosave_minutes = int(_autosave.value)
	Settings.ui_scale = _ui_scale.value
	Settings.camera_speed = _speed.value
	Settings.camera_fast_multiplier = _fast.value
	Settings.mouse_sensitivity = _sens.value
	Settings.invert_y = _invert.button_pressed
	Settings.camera_move_damping = _move_damping.value
	Settings.camera_rotate_damping = _rot_damping.value
	Settings.grid_visible = _grid.button_pressed
	Settings.grid_snap = _snap.value
	Settings.bound_opacity = _bound_alpha.value
	Settings.checkpoint_height = _cp_height.value
	Settings.save_settings()
