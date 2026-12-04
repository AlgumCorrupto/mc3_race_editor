extends Node
## Autoload "Settings": persistent user preferences (ConfigFile in user://).

signal changed
signal ui_scale_changed ## only the UI scale changed (no scene rebuild needed)

const PATH := "user://settings.cfg"
const MAX_RECENT := 10

var game_path: String = ""
var last_city: String = "tokyo" ## city of the last race opened / created: new races start in it
var show_intersections: bool = true
var show_bound_collision: bool = false ## the bound meshes are only a debug overlay now (collision snap stays on)
var show_bound_roads: bool = false
var show_routes: bool = true
var show_road_graph: bool = true
var show_lanes: bool = false
var gizmo_depth_test: bool = true ## overlays are hidden behind geometry (false = always on top)
var checkpoint_height: float = 120.0 ## height of the checkpoint cylinders
var snap_to_bound: bool = true ## tools place/move things on the bound mesh surface
var apply_overrides: bool = true ## roads with an override use the ellipse position
var bound_opacity: float = 0.85
var ui_scale: float = 0.0 ## 0 = auto (from screen scale / DPI)
var show_welcome: bool = true
var recent_files: PackedStringArray = []
var camera_speed: float = 40.0
var camera_fast_multiplier: float = 4.0
var mouse_sensitivity: float = 0.2
var invert_y: bool = false
var camera_move_damping: float = 12.0 ## smoothing rate (1/s) of camera movement; 0 = instant
var camera_rotate_damping: float = 25.0 ## smoothing rate (1/s) of camera rotation / orbit; 0 = instant
var top_down_camera: bool = false ## perspective camera looking straight down, rotation disabled
var autosave_minutes: int = 0 ## 0 = disabled
var grid_visible: bool = true
var grid_snap: float = 0.0 ## 0 = no snapping

func _ready() -> void:
	load_settings()

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	game_path = cfg.get_value("general", "game_path", game_path)
	last_city = cfg.get_value("general", "last_city", last_city)
	show_intersections = cfg.get_value("viewport", "show_intersections", show_intersections)
	# Older configs had both bound overlays on; they are switched off once (they can still
	# be turned on again in the View menu).
	if cfg.get_value("viewport", "bound_overlay_migrated", false):
		show_bound_collision = cfg.get_value("viewport", "show_bound_collision", show_bound_collision)
		show_bound_roads = cfg.get_value("viewport", "show_bound_roads", show_bound_roads)
	show_routes = cfg.get_value("viewport", "show_routes", show_routes)
	show_road_graph = cfg.get_value("viewport", "show_road_graph", show_road_graph)
	show_lanes = cfg.get_value("viewport", "show_lanes", show_lanes)
	apply_overrides = cfg.get_value("viewport", "apply_overrides", apply_overrides)
	checkpoint_height = cfg.get_value("viewport", "checkpoint_height", checkpoint_height)
	snap_to_bound = cfg.get_value("viewport", "snap_to_bound", snap_to_bound)
	gizmo_depth_test = cfg.get_value("viewport", "gizmo_depth_test", gizmo_depth_test)
	bound_opacity = cfg.get_value("viewport", "bound_opacity", bound_opacity)
	show_welcome = cfg.get_value("general", "show_welcome", show_welcome)
	ui_scale = cfg.get_value("general", "ui_scale", ui_scale)
	recent_files = cfg.get_value("general", "recent_files", recent_files)
	camera_speed = cfg.get_value("camera", "speed", camera_speed)
	camera_fast_multiplier = cfg.get_value("camera", "fast_multiplier", camera_fast_multiplier)
	mouse_sensitivity = cfg.get_value("camera", "mouse_sensitivity", mouse_sensitivity)
	invert_y = cfg.get_value("camera", "invert_y", invert_y)
	camera_move_damping = cfg.get_value("camera", "move_damping", camera_move_damping)
	camera_rotate_damping = cfg.get_value("camera", "rotate_damping", camera_rotate_damping)
	top_down_camera = cfg.get_value("camera", "top_down", top_down_camera)
	autosave_minutes = cfg.get_value("general", "autosave_minutes", autosave_minutes)
	grid_visible = cfg.get_value("viewport", "grid_visible", grid_visible)
	grid_snap = cfg.get_value("viewport", "grid_snap", grid_snap)

## Remember the city of the race being worked on, so the next new race (and the next start) uses it.
## Writes only this key and does not emit `changed` (that would reload the city data).
func remember_city(city: String) -> void:
	if city == "" or city == last_city:
		return
	last_city = city
	var cfg := ConfigFile.new()
	cfg.load(PATH) # keeps the other values; a missing file is fine
	cfg.set_value("general", "last_city", city)
	cfg.save(PATH)

## Set and persist only the UI scale (Ctrl + Plus / Minus). Like remember_city it does not
## emit `changed`, which would rebuild the renderers.
func set_ui_scale(value: float) -> void:
	ui_scale = value
	var cfg := ConfigFile.new()
	cfg.load(PATH) # keeps the other values; a missing file is fine
	cfg.set_value("general", "ui_scale", ui_scale)
	cfg.save(PATH)
	ui_scale_changed.emit()

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("general", "game_path", game_path)
	cfg.set_value("general", "last_city", last_city)
	cfg.set_value("viewport", "show_intersections", show_intersections)
	cfg.set_value("viewport", "show_bound_collision", show_bound_collision)
	cfg.set_value("viewport", "show_bound_roads", show_bound_roads)
	cfg.set_value("viewport", "bound_overlay_migrated", true)
	cfg.set_value("viewport", "show_routes", show_routes)
	cfg.set_value("viewport", "show_road_graph", show_road_graph)
	cfg.set_value("viewport", "show_lanes", show_lanes)
	cfg.set_value("viewport", "apply_overrides", apply_overrides)
	cfg.set_value("viewport", "checkpoint_height", checkpoint_height)
	cfg.set_value("viewport", "snap_to_bound", snap_to_bound)
	cfg.set_value("viewport", "gizmo_depth_test", gizmo_depth_test)
	cfg.set_value("viewport", "bound_opacity", bound_opacity)
	cfg.set_value("general", "show_welcome", show_welcome)
	cfg.set_value("general", "ui_scale", ui_scale)
	cfg.set_value("general", "recent_files", recent_files)
	cfg.set_value("general", "autosave_minutes", autosave_minutes)
	cfg.set_value("camera", "speed", camera_speed)
	cfg.set_value("camera", "fast_multiplier", camera_fast_multiplier)
	cfg.set_value("camera", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("camera", "invert_y", invert_y)
	cfg.set_value("camera", "move_damping", camera_move_damping)
	cfg.set_value("camera", "rotate_damping", camera_rotate_damping)
	cfg.set_value("camera", "top_down", top_down_camera)
	cfg.set_value("viewport", "grid_visible", grid_visible)
	cfg.set_value("viewport", "grid_snap", grid_snap)
	cfg.save(PATH)
	changed.emit()

func add_recent(path: String) -> void:
	var idx := recent_files.find(path)
	if idx != -1:
		recent_files.remove_at(idx)
	recent_files.insert(0, path)
	while recent_files.size() > MAX_RECENT:
		recent_files.remove_at(recent_files.size() - 1)
	save_settings()

func clear_recent() -> void:
	recent_files = PackedStringArray()
	save_settings()
