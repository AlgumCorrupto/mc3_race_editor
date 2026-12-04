extends SceneTree
## PROVISIONAL (docs/VA_PROVISIONAL.md). Headless check of the ambient vehicle (VA) reader and the lane index.
## Run:  godot --headless --path . -s tests/va_test.gd
## Uses tests/fixtures/va_synthetic_traffic.pck (made by tests/make_va_fixture.py: one hand-built vehicle in the layout
## mc3_traffic.py documents), so it needs no game files. It checks the PARSER against that layout; it cannot say the
## layout matches a retail <city>_traffic.pck. With a real one:  godot --headless --path . -s tests/va_test.gd -- /path/to/sd_traffic.pck
## (prints what the reader found: vehicles, piece kinds, how many decode to geometry).
## If the new class names are not found, open the project in the editor once (or run `godot --headless --path . --import`).

const FIXTURE := "res://tests/fixtures/va_synthetic_traffic.pck"

var _fails := 0

func _check(ok: bool, what: String) -> void:
	print(("OK   " if ok else "FAIL ") + what)
	if not ok:
		_fails += 1

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_report(args[0])
	else:
		_test_pack()
		_test_lanes()
	quit(_fails)

func _test_pack() -> void:
	var pack := VaPack.load_file(FIXTURE)
	_check(pack != null, "fixture loads (%s)" % VaPack.last_error)
	if pack == null:
		return
	_check(pack.vehicle_names() == PackedStringArray(["va_test_a"]), "one vehicle, va_test_a: %s" % str(pack.vehicle_names()))
	var v := pack.find_vehicle("va_test_a")
	var kinds: Array = []
	for p in v["pieces"]:
		kinds.append(p["kind"])
	_check(kinds == ["body", "wheel"], "pieces are body + wheel: %s" % str(kinds))
	var wheel: Dictionary = v["pieces"][1]
	_check((wheel["anchor"] as Vector3).is_equal_approx(Vector3(1.0, 0.3, 1.5)), "wheel anchor is (1, 0.3, 1.5): %s" % str(wheel["anchor"]))
	_check((wheel["anchor_sum"] as Vector3).is_equal_approx(Vector3(1.0, 0.3, 1.5)), "summed anchor adds the body's zero anchor")
	var m := pack.model("va_test_a", VaPack.Wheels.ANCHOR)
	_check(m != null and m.mesh.get_surface_count() == 2, "model with wheels has 2 surfaces")
	if m != null:
		_check(m.kinds == PackedStringArray(["body", "wheel"]), "surface kinds: %s" % str(m.kinds))
		_check(m.bounds.size.is_equal_approx(Vector3(2.0, 0.3, 2.5)), "bounds span body + shifted wheel: %s" % str(m.bounds))
	var bare := pack.model("va_test_a", VaPack.Wheels.NONE)
	_check(bare != null and bare.mesh.get_surface_count() == 1, "wheel mode None leaves only the body")
	_check(pack.model("nope") == null, "an unknown vehicle has no model")
	_check(VaPack.load_file("res://project.godot") == null, "a text file is refused")

func _test_lanes() -> void:
	var aib := AibData.new()
	aib.node_pos = PackedVector3Array([Vector3(0, 0, 0), Vector3(100, 0, 0), Vector3(0, 0, 50), Vector3(100, 0, 50)])
	aib.node_dir = PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	aib.rail_from = PackedInt32Array([0, 2])
	aib.rail_to = PackedInt32Array([1, 3])
	aib.rail_road = PackedInt32Array([0, 1])
	aib.rail_flags = PackedInt32Array([0, AibData.FLAG_CLOSED])
	aib.rail_length_dm = PackedInt32Array([1000, 1000])
	for i in 2:
		var r := AibRoad.new()
		r.index = i
		r.road_type = 0
		aib.roads.append(r)
	var lanes := VaLanes.build(aib)
	_check(lanes.rails.size() == 1, "closed rails are not indexed: %d rail(s)" % lanes.rails.size())
	var hit := lanes.nearest(Vector3(50, 0, 5), 15.0)
	_check(not hit.is_empty() and hit["rail"] == 0, "nearest finds the open lane")
	if not hit.is_empty():
		_check((hit["position"] as Vector3).is_equal_approx(Vector3(50, 0, 0)), "position is the projection on the lane: %s" % str(hit["position"]))
		_check((hit["dir"] as Vector3).is_equal_approx(Vector3.RIGHT), "heading follows from -> to")
	_check(lanes.nearest(Vector3(50, 0, 48), 15.0).is_empty(), "the closed lane 48 m away is not found")
	_check(lanes.nearest(Vector3(50, 40, 0), 15.0).is_empty(), "a lane 40 m above the cursor is too far")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pts := lanes.scatter(Vector3(50, 0, 0), 60.0, 6, 10.0, rng)
	_check(pts.size() >= 3 and pts.size() <= 6, "scatter returns some points: %d" % pts.size())
	var spaced := true
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			if (pts[i]["position"] as Vector3).distance_to(pts[j]["position"]) < 10.0:
				spaced = false
	_check(spaced, "scattered points keep their spacing")

## Against a real pack: what did the reader make of it?
func _report(path: String) -> void:
	var pack := VaPack.load_file(path)
	if pack == null:
		print("FAIL ", VaPack.last_error)
		_fails += 1
		return
	var decoded := 0
	for v in pack.vehicles:
		var kinds := PackedStringArray()
		for p in v["pieces"]:
			kinds.append("%s(%s)" % [p["kind"], p["bone"]])
		var m := pack.model(v["name"], VaPack.Wheels.ANCHOR)
		if m != null:
			decoded += 1
		print("  %-28s %s  %s" % [v["name"], ("mesh " + str(m.bounds.size)) if m != null else "NO GEOMETRY", ", ".join(kinds)])
	print("%d vehicles, %d with geometry" % [pack.vehicles.size(), decoded])
