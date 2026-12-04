extends SceneTree
## Headless check of the ambient vehicle reader (docs/AMBIENT_VEHICLES.md).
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
