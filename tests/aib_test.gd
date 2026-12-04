extends SceneTree
## Headless check of the .aib loader against counts from the retail files.
## Run:  godot --headless --path . -s tests/aib_test.gd -- /path/to/folder_with_city_aib_files

# city: [nodes, rails, roads]
const EXPECTED := {
	"sd": [3525, 3766, 382],
	"atlanta": [4396, 4713, 395],
	"detroit": [3253, 3541, 459],
	"tokyo": [3990, 4354, 717],
}

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[0] if args.size() > 0 else "."
	var failures := 0
	for city in EXPECTED:
		var a := AibFile.load_file(dir.path_join(city + "_city.aib"))
		if a == null:
			print("FAIL ", city, ": ", AibFile.last_error)
			failures += 1
			continue
		var want: Array = EXPECTED[city]
		var problems: PackedStringArray = []
		if a.node_pos.size() != want[0]: problems.append("nodes %d" % a.node_pos.size())
		if a.rail_from.size() != want[1]: problems.append("rails %d" % a.rail_from.size())
		if a.roads.size() != want[2]: problems.append("roads %d" % a.roads.size())
		# Cross-checks: ids in range, rail/road ownership consistent, pack/unpack round trip.
		for i in a.rail_from.size():
			if a.rail_from[i] >= a.node_pos.size() or a.rail_to[i] >= a.node_pos.size() or a.rail_road[i] >= a.roads.size():
				problems.append("rail %d out of range" % i)
				break
		for r in a.roads:
			for n in r.neighbors:
				if n >= a.roads.size():
					problems.append("road %d bad neighbour" % r.index)
					break
		var b := AibData.unpack(a.pack())
		if b.roads.size() != a.roads.size() or b.roads[5].name != a.roads[5].name or b.roads[5].neighbors != a.roads[5].neighbors \
				or b.roads[5].position != a.roads[5].position or b.node_pos != a.node_pos:
			problems.append("pack/unpack mismatch")
		print("OK   " if problems.is_empty() else "FAIL ", city, " nodes=", a.node_pos.size(), " rails=", a.rail_from.size(),
			" roads=", a.roads.size(), " ", ", ".join(problems))
		if not problems.is_empty():
			failures += 1
	quit(failures)
