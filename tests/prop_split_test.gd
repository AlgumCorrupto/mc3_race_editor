extends SceneTree
## Headless check of the city props pack reader (PropPackSplitter), on the hand-made fixture
## tests/fixtures/sd_test_clear_props.pck (made by tests/make_props_fixture.py: two types, 1 and 2 triangles):
##   godot --headless --path . -s tests/prop_split_test.gd
## Optionally pass a real `<city>_<time>_<weather>_props.pck` as user argument to list its types and meshes.

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _initialize() -> void:
	var path := ProjectSettings.globalize_path("res://tests/fixtures/sd_test_clear_props.pck")
	check(PropPackSplitter.is_props_file_name("sd_test_clear_props.pck"), "name is recognised")
	check(not PropPackSplitter.is_props_file_name("sd_test_clear_s_prop_race_flare_01x.pck"), "a single-prop pack is not a props pack")
	check(PropPackSplitter.prefix_of(path) == "sd_test_clear_", "prefix of the file name")

	var types := PropPackSplitter.read_file(path)
	check(types.size() == 2, "two types found (got %d)" % types.size())
	if types.size() == 2:
		check(types[0].type_name == "s_prop_test_a" and types[1].type_name == "s_prop_test_b", "type names, in file order")
		check(types[0].prefix == "sd_test_clear_", "prefix kept")
		check(types[0].path.get_file() == "sd_test_clear_s_prop_test_a.pck", "virtual pack name")
		check(types[0].span_start == 0x90 and types[0].span_end == 0x400 and types[1].span_start == 0x400 and types[1].span_end == 0x800, "spans")
		var a := types[0].get_mesh()
		var b := types[1].get_mesh()
		check(a != null and a.surface_get_array_len(0) == 3, "type a: one triangle")
		check(b != null and b.surface_get_array_len(0) == 6, "type b: two triangles")
		if a != null:
			check(a.get_aabb().size.is_equal_approx(Vector3.ONE), "type a is a unit triangle: %s" % a.get_aabb().size)
		if b != null:
			check(b.get_aabb().size.is_equal_approx(Vector3(2, 2, 0)), "type b is 2 x 2: %s" % b.get_aabb().size)
		var cached := PropCache.try_load(types[0].path, types[0].source_path)
		check(not cached.is_empty() and cached["mesh"] != null, "the split type's mesh is cached")
		types[0].load_details()
		check(types[0].models.is_empty() or not types[0].models.has("s_prop_test_b"), "details only look inside the type's own span")

	var added := PropLibrary.add_file(path)
	check(added != null and added.type_name == "s_prop_test_b", "add_file adds every type of a props pack")
	check(PropLibrary.find("s_prop_test_a") != null, "find() reaches a type of an added props pack")

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		for t in PropPackSplitter.read_file(args[0]):
			var m := t.get_mesh()
			print("%s: %s" % [t.type_name, ("%d triangles" % (m.surface_get_array_len(0) / 3)) if m != null else "no mesh"])

	print("FAILED: %d" % failures if failures > 0 else "prop_split_test: all checks passed")
	quit(1 if failures > 0 else 0)
