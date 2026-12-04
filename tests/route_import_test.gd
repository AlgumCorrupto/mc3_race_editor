extends SceneTree
## Headless check of the importer and of how routes are merged into the shared route:
##   godot --headless --path . -s tests/route_import_test.gd [-- /path/to/races]
## Part 1 is synthetic (needs no files); part 2 imports every .rac of the folder (default res://races).

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		print("FAIL: ", what)
		failures += 1

func _wp(road: int) -> String:
	return "\t\tWaypoint %d 0 -1.000000 -1.000000 -1.000000 -1.000000 " % road

func _op(roads: Array, edges: Array) -> Array[String]:
	var out: Array[String] = [
		"\tCarType vp_test",
		"\tPosDir 1.000000\t2.000000\t3.000000  0.000000\t0.000000\t1.000000 ",
	]
	if roads.is_empty() and edges.is_empty():
		return out # no Route block at all
	out.append("\tRoute")
	out.append("\t{")
	for r in roads:
		out.append(_wp(r))
	for e in edges:
		out.append("\t\tedge %s " % e)
	out.append("\t}")
	return out

func _init() -> void:
	_synthetic()
	_folder()
	print("route_import_test: ", "OK" if failures == 0 else "%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)

func _synthetic() -> void:
	var race := RaceData.new()
	# 0..2: the same route visiting road 10 twice (10, 20, 10), different shortcut / probability on 20 -> 10.
	# 3: shares one waypoint (20) with them but has another (99). 4: an unrelated cop route. 5: no route at all.
	var blocks: Array = [
		_op([10, 20, 10], ["-1 0 1.000000 -1", "0 1 1.000000 -1", "1 2 0.500000 -1", "2 -1 1.000000 -1"]),
		_op([10, 20, 10], ["-1 0 1.000000 -1", "0 1 1.000000 -1", "1 2 0.500000 -1", "2 -1 1.000000 -1"]),
		_op([10, 20, 10], ["-1 0 1.000000 -1", "0 1 1.000000 -1", "1 2 0.250000 -1", "2 -1 1.000000 -1"]),
		_op([20, 99], ["-1 0 1.000000 -1", "0 1 1.000000 -1"]),
		_op([77], ["-1 0 1.000000 -1"]),
		_op([], []),
	]
	var before: Array = []
	for b in blocks:
		var o := OpponentData.parse(b)
		race.opponents.append(o)
		before.append(Array(o.serialize()))
	RouteMerge.split(race)
	var shared := race.shared_opponent.route
	var ops := race.opponents

	check(shared.waypoints.size() == 3, "10, 20 and the SECOND 10 are shared (duplicate roads), got %d" % shared.waypoints.size())
	check(shared.edges.size() == 4, "all four legs shared, got %d" % shared.edges.size())
	check(ops[0].uses_shared and ops[1].uses_shared and ops[2].uses_shared, "members use the shared route")
	check(ops[0].route.waypoints.is_empty() and ops[0].route.edges.is_empty(), "opponent 0 stores nothing of its own")
	check(ops[2].route.edges.size() == 1, "opponent 2 overrides the 0.5 probability (own edges: %d)" % ops[2].route.edges.size())
	# Opponent 3 only has 1 of 2 waypoints in the group's route: 50% overlap joins, but nothing is shared
	# by EVERY member beyond what the full members have, so it must not break the group.
	check(not ops[4].uses_shared, "the unrelated route opts out of the shared route")
	check(not ops[5].uses_shared, "the empty route opts out of the shared route")
	check(ops[4].route.waypoints.size() == 1 and ops[4].route.edges.size() == 1, "the cop keeps its whole route")

	# Everything must export exactly as imported.
	for i in ops.size():
		check(Array(ops[i].serialize(shared)) == before[i], "opponent %d exports byte for byte" % i)
	# Semantically too, after the imported lines are thrown away.
	for i in ops.size():
		var merged := RouteMerge.export_route(shared, ops[i])
		check(RouteMerge.semantic_key(merged) == ops[i].imported_key, "opponent %d: shared + own == imported" % i)

	# Project round trip keeps uses_shared.
	var back := ProjectFile.from_text(ProjectFile.to_text(race))
	check(back != null and not back.opponents[5].uses_shared and back.opponents[0].uses_shared, "uses_shared survives the project file")

func _folder() -> void:
	var args := OS.get_cmdline_user_args()
	var dir_path := args[0] if args.size() > 0 else "res://races"
	var tmp := "user://importer_test"
	var n := 0
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() != "rac":
			continue
		n += 1
		var res := RaceImporter.import_file(dir_path.path_join(f), tmp.path_join(f.get_basename() + ".racep"))
		check(res.ok, "%s imports: %s" % [f, res.error])
		if res.ok:
			check(res.verified, "%s: exporting the project reproduces the .rac/.rinf" % f)
			print(res.summary())
	if n == 0:
		print("(no .rac files in %s: folder part skipped)" % dir_path)
