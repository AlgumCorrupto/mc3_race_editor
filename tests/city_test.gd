extends SceneTree
## Headless check of the city map reader (CityFile) on the synthetic fixture made by tests/make_city_fixture.py
## (validated against mc3_city_importer.parse_city). Run:
##   godot --headless --path . -s tests/city_test.gd
## Optionally pass a real <city>.pck to print its statistics:
##   godot --headless --path . -s tests/city_test.gd -- /path/to/sd.pck

var _failures := 0

func _check(ok: bool, what: String) -> void:
	print("OK   " if ok else "FAIL ", what)
	if not ok:
		_failures += 1

func _init() -> void:
	var map := CityFile.load_file("res://tests/fixtures/synthetic_city.pck")
	if map == null:
		print("FAIL load: ", CityFile.last_error)
		quit(1)
		return
	_check(map.mesh_count == 1, "1 placed mesh (got %d)" % map.mesh_count)
	_check(map.instance_count == 2, "2 placements (got %d)" % map.instance_count)
	_check(map.vertex_count == 8, "8 baked vertices (got %d)" % map.vertex_count)
	_check(map.triangle_count == 4, "4 triangles (got %d)" % map.triangle_count)
	_check(map.textured_triangles == 4, "4 textured triangles (got %d)" % map.textured_triangles)
	_check(map.mesh.get_surface_count() == 1, "1 surface (got %d)" % map.mesh.get_surface_count())
	var arrays := map.mesh.surface_get_arrays(0)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var col: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	# first placement is translated by (1000, 5, 2000); the quad is 100 x 100 in x/z
	_check(pos[0].is_equal_approx(Vector3(1000, 5, 2000)) and pos[3].is_equal_approx(Vector3(1100, 5, 2100)), "first placement positions")
	_check(pos[4].is_equal_approx(Vector3(-300, 0, 40)), "second placement position")
	_check(uv[1].is_equal_approx(Vector2(1, 0)) and uv[2].is_equal_approx(Vector2(0, 1)), "UVs")
	# palette index 7 = (.25, .5, .75), times VCOL_GAIN (2), stored halved => the palette value itself
	_check(absf(col[0].r - 0.25) < 0.01 and absf(col[0].g - 0.5) < 0.01 and absf(col[0].b - 0.75) < 0.01, "vertex colour from the palette")
	var mat := map.mesh.surface_get_material(0) as ShaderMaterial
	_check(mat != null and mat.get_shader_parameter("tex0") is ImageTexture, "textured material")
	var aabb := map.aabb
	_check(aabb.position.x < -299.0 and aabb.end.x > 1099.0, "aabb spans both placements")

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		var t := Time.get_ticks_msec()
		var real := CityFile.load_file(args[0])
		if real == null:
			print("FAIL ", args[0], ": ", CityFile.last_error)
			_failures += 1
		else:
			print(args[0].get_file(), ": ", real.summary(), ", aabb ", real.aabb, ", ", Time.get_ticks_msec() - t, " ms")
	quit(_failures)
