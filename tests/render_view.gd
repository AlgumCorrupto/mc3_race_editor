extends SceneTree
## Renders the loaded city from a camera near a named mesh and saves a PNG.
## xvfb-run godot --rendering-driver vulkan --path . -s tests/render_view.gd -- <city.pck> <mesh name part> <out.png> [dist] [elev]
var _frames := 0
var _out := ""
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var path: String = a[0]
	var part: String = a[1]
	_out = a[2]
	var dist := float(a[3]) if a.size() > 3 else 140.0
	var elev := float(a[4]) if a.size() > 4 else 35.0
	var d := FileAccess.get_file_as_bytes(path)
	var cf := CityFile.new()
	cf._ppf_path = PpfTextures.find_pair(path)
	var map := cf._load(d)
	# target: the first placement of a type whose name contains `part`
	var target := Vector3.ZERO
	var found := false
	for pl in cf._placements:
		if String(pl[0]).contains(part):
			target = (pl[1] as Transform3D).origin
			found = true
			break
	print("target ", found, " ", target)
	var root := Node3D.new()
	for me in map.meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = me
		root.add_child(mi)
	if map.sky_mesh != null:
		var sky := MeshInstance3D.new()
		sky.mesh = map.sky_mesh
		sky.custom_aabb = AABB(Vector3(-1e7, -1e7, -1e7), Vector3(2e7, 2e7, 2e7))
		root.add_child(sky)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = map.sky_clear_color if map.has_sky_clear_color else Color(0.12, 0.13, 0.17)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var cam := Camera3D.new()
	cam.far = 3000.0
	cam.fov = 70
	root.add_child(cam)
	get_root().add_child(root)
	get_root().size = Vector2i(1280, 720)
	var ang := deg_to_rad(elev)
	cam.look_at_from_position(target + Vector3(cos(ang), sin(ang), 0.6).normalized() * dist, target, Vector3.UP)
	cam.current = true

func _process(_dt: float) -> bool:
	_frames += 1
	if _frames == 8:
		get_root().get_texture().get_image().save_png(_out)
		print("saved ", _out)
		quit(0)
	return false
