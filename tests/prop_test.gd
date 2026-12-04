extends SceneTree
## Headless check of the Prop tool's data side:
##   godot --headless --path . -s tests/prop_test.gd -- /path/to/folder/with/prop_race_pcks
## Reads every `*prop_race*.pck` in the folder (the pack name inside must match the file name), then
## checks add / undo / redo of a prop, the project JSON round trip and that props are written to / read from
## the .rac as `numBangers N` + one line each. Runs in _initialize() because it uses the Editor autoload.

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

## Reads a race from .rac text (RaceFile only reads paths).
func _read_text(text: String) -> RaceData:
	var path := "user://prop_test_tmp.rac"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return RaceFile.load_race(path)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		for f in DirAccess.get_files_at(args[0]):
			if f.contains("prop_race") and f.ends_with(".pck"):
				var t := PropTypeFile.read(args[0].path_join(f))
				check(t != null, "%s is read as a prop pack" % f)
				if t != null:
					check(f.ends_with(t.type_name + ".pck"), "%s: pack name %s matches the file name" % [f, t.type_name])
					t.load_details()
					PropCache.clear()
					var mesh := t.get_mesh() # decodes and writes the cache
					var again := PropCache.try_load(t.path)
					check(not again.is_empty() and again["mesh"] != null, "%s: the cache entry is written and valid" % f)
					if not again.is_empty() and again["mesh"] != null and mesh != null:
						check(again["mesh"].get_aabb().is_equal_approx(mesh.get_aabb()) and again["mesh"].surface_get_array_len(0) == mesh.surface_get_array_len(0), "%s: the cached mesh equals the decoded one" % f)
					check(mesh != null and mesh.get_aabb().size.length() > 0.5, "%s: geometry decodes with a sensible size" % f)
					if mesh != null:
						print("  mesh: %d triangles, size %s" % [mesh.surface_get_array_len(0) / 3, mesh.get_aabb().size])
					print("%s -> %s  prefix=%s  models=%s  particles=%s  shaders=%s" % [f, t.type_name, t.prefix, t.models, t.particle_rules, t.shaders])

	Editor.history.clear()
	var race := Editor.race
	var p := PropActions.create("s_prop_race_flare_01x", Vector3(1, 2, 3), deg_to_rad(90.0), 4, 2.0)
	Editor.history.execute(ArrayInsertCommand.new(race.props, p, -1, "Add prop"))
	check(race.props.size() == 1, "prop added")
	Editor.history.execute(SetPropertyCommand.new(p, &"heading", 45.0))
	check(is_equal_approx(p.yaw, deg_to_rad(45.0)), "heading sets yaw")
	Editor.history.undo()
	check(is_equal_approx(p.yaw, deg_to_rad(90.0)), "undo restores the heading")
	Editor.history.undo()
	check(race.props.is_empty(), "undo removes the prop")
	Editor.history.redo()
	check(race.props.size() == 1, "redo restores it")

	var back := ProjectFile.from_text(ProjectFile.to_text(race))
	check(back != null and back.props.size() == 1, "prop survives the project text")
	if back != null and back.props.size() == 1:
		var q := back.props[0]
		check(q.uid == p.uid and q.type_name == p.type_name, "id and type kept")
		check(q.position.is_equal_approx(p.position) and is_equal_approx(q.yaw, p.yaw), "position and yaw kept")
		check(q.cpv_index == 4 and is_equal_approx(q.start_frame, 2.0), "cpvindex / startframe kept")

	var text := RaceFile.serialize_race(race)
	check(text.contains("numBangers 1 "), "the .rac has the numBangers block with the prop")
	check(text.contains("s_prop_race_flare_01x "), "the prop line is in the .rac")
	var reread := _read_text(text)
	check(reread != null and reread.props.size() == 1, "the prop is read back from the exported .rac")
	if reread != null and reread.props.size() == 1:
		var r0 := reread.props[0]
		check(r0.type_name == p.type_name and r0.position.is_equal_approx(p.position), "type and position read back")
		check(is_equal_approx(wrapf(r0.yaw - p.yaw, -PI, PI), 0.0), "heading read back")

	# A real line from the Detroit samples (dt_drag_easy_biggin_race01.rac): read, and written back unchanged.
	var real := "d_prop_race_barrier_01x -670.015076\t-6.761746\t758.026428  0.998180\t-0.001572\t0.060280  0.000000  0.000000  \"\" \"\" \"\" \"\" "
	var rp := PropData.parse(real)
	check(rp != null and rp.type_name == "d_prop_race_barrier_01x", "real banger line parses")
	if rp != null:
		check(rp.serialize() == real, "untouched imported line is written back byte for byte")
		check(is_equal_approx(rp.yaw, atan2(0.998180, 0.060280)), "yaw comes from the direction vector")
		rp.position += Vector3(1, 0, 0)
		var moved := PropData.parse(rp.serialize())
		check(moved != null and moved.position.is_equal_approx(rp.position), "an edited prop still parses")
		check(moved != null and absf(moved.direction().length() - 1.0) < 0.0001 and absf(moved.dir_y + 0.001572) < 0.00001, "tilt kept, direction unit length")
	check(PropData.parse("numBangers 3") == null, "a non prop line is rejected")

	Editor.history.execute(ArrayRemoveCommand.new(race.props, p, "Delete prop"))
	check(race.props.is_empty(), "prop deleted")

	# --- prop splines
	var sp := PropSplineData.new()
	sp.type_name = "s_prop_race_flare_01x"
	sp.spacing = 5.0
	sp.curved = false
	sp.cpv_index = 3
	for v in [Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(10, 0, 10)]:
		sp.points.append(PropSplinePoint.new(v))
	check(is_equal_approx(sp.length(), 20.0), "linear spline length is 20")
	var places := sp.placements()
	check(places.size() == 5, "20 m at 5 m spacing: 5 props (got %d)" % places.size())
	if places.size() == 5:
		check(places[0].origin.is_equal_approx(Vector3(0, 0, 0)), "first prop on the first point")
		check(places[2].origin.is_equal_approx(Vector3(10, 0, 0)), "third prop on the corner")
		check(places[4].origin.is_equal_approx(Vector3(10, 0, 10)), "last prop on the last point")
		check(is_equal_approx(places[0].basis.z.x, 1.0), "props face along the path (+X on the first leg)")
	sp.curved = true
	var cpath := sp.path_segments()
	check((cpath["pts"] as PackedVector3Array).size() == (cpath["seg"] as PackedInt32Array).size() + 1, "one segment owner per polyline segment")
	check((cpath["pts"] as PackedVector3Array)[0].is_equal_approx(Vector3.ZERO), "curve starts on the first point")
	check(sp.placements().size() >= 5, "a curve is at least as long as the chord: %d props" % sp.placements().size())
	sp.spacing = 0.01
	check(sp.placements().is_empty(), "spacing below the minimum places nothing")
	sp.spacing = 5.0
	sp.curved = false
	check(sp.generated_props().size() == 5 and sp.generated_props()[0].cpv_index == 3, "generated props carry the spline's settings")

	Editor.history.execute(ArrayInsertCommand.new(race.prop_splines, sp, -1, "Add prop spline"))
	Editor.select([sp])
	race.touch()
	check(Editor.is_selected(sp), "a selected spline stays selected after a redraw")
	Editor.history.execute(SetPropertyCommand.new(sp, &"spacing", 10.0))
	check(sp.placements().size() == 3, "spacing 10 m: 3 props")
	check(race.all_props().size() == 3, "all_props() holds the spline's props")
	var back2 := ProjectFile.from_text(ProjectFile.to_text(race))
	check(back2 != null and back2.prop_splines.size() == 1, "spline survives the project text")
	if back2 != null and back2.prop_splines.size() == 1:
		var s2 := back2.prop_splines[0]
		check(s2.uid == sp.uid and s2.points.size() == 3 and not s2.curved and is_equal_approx(s2.spacing, 10.0), "spline settings kept")
		check(s2.points[2].position.is_equal_approx(Vector3(10, 0, 10)) and s2.type_name == sp.type_name and s2.cpv_index == 3, "spline points / type / cpv kept")
	Editor.history.undo()
	check(is_equal_approx(sp.spacing, 5.0), "undo restores the spacing")
	Editor.history.undo()
	check(race.prop_splines.is_empty(), "undo removes the spline")

	print("prop_test: %s" % ("OK" if failures == 0 else "%d FAILED" % failures))
	quit(1 if failures > 0 else 0)
