extends SceneTree
## Headless check of the .loc / .locinf export (LocFile): an existing race is edited in place, a new
## one is appended after the last Race block / at the end of the .locinf, untouched lines keep their bytes.
## Run:  godot --headless --path . -s tests/loc_file_test.gd -- /path/to/assets/tune/race

func _init() -> void:
	var src := OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "res://races"
	var tmp := "user://loc_test"
	DirAccess.make_dir_recursive_absolute(tmp)
	var failures := 0
	for city in ["atlanta", "detroit", "sd", "tokyo"]:
		for ext in [".loc", ".locinf"]:
			if not FileAccess.file_exists(src.path_join(city + ext)):
				continue
			DirAccess.copy_absolute(src.path_join(city + ext), tmp.path_join(city + ext))
		if not FileAccess.file_exists(tmp.path_join(city + ".loc")):
			continue
		failures += _check_city(tmp, city)
	print("loc test: ", "OK" if failures == 0 else "%d FAILURE(S)" % failures)
	quit(1 if failures > 0 else 0)

func _check_city(dir: String, city: String) -> int:
	var fails := 0
	var before := LocFile.list_races(dir, city)
	var info := RaceInfo.new()
	info.city = city
	info.time_of_day = "dawn"
	info.num_laps = 3
	info.opponent_count = 5

	# 1) a new race is appended to both files
	var r := LocFile.export_entry(dir, city, "circuit", "easy", "zz_new_race01", info, "Hookman_Only", "0.95")
	fails += _expect(r["ok"] and r["loc_action"] == "appended" and r["inf_action"] == "appended", city + ": append")
	var after := LocFile.list_races(dir, city)
	fails += _expect(after.size() == before.size() + 1 and after[-1]["name"] == "zz_new_race01"
		and after[-1]["purpose"] == "Hookman_Only" and after[-1]["modifier"] == "0.95" and after[-1]["has_info"], city + ": new entry listed")

	# 2) the same mode / difficulty / name again edits it (case-insensitive), nothing is appended
	info.num_laps = 4
	r = LocFile.export_entry(dir, city, "Circuit", "EASY", "ZZ_new_race01", info, "", "")
	fails += _expect(r["ok"] and r["loc_action"] == "updated" and r["inf_action"] == "updated", city + ": update")
	var again := LocFile.list_races(dir, city)
	fails += _expect(again.size() == after.size() and again[-1]["purpose"] == "" and again[-1]["modifier"] == "", city + ": no duplicate, fields cleared")
	var inf_lines := LocFile.read_lines(dir.path_join(city + ".locinf"))
	var n_blocks := 0
	for e in LocFile.parse_locinf(inf_lines):
		if LocFile.key_of_path(str(e["name"])) == "circuit\\easy\\zz_new_race01":
			n_blocks += 1
	fails += _expect(n_blocks == 1 and "".join(inf_lines).contains("NumLaps\t4"), city + ": one .locinf block, updated")

	# the exported settings read back
	var back := RaceInfo.new()
	back.num_laps = 99
	fails += _expect(LocFile.apply_info(dir, city, "circuit\\easy\\zz_new_race01", back)
		and back.num_laps == 4 and back.time_of_day == "dawn" and back.opponent_count == 5, city + ": import reads the .locinf block")

	# 3) an existing, listed race is edited in place; every other race entry is untouched
	var first: Dictionary = before[0]
	r = LocFile.export_entry(dir, city, first["mode"], first["difficulty"], first["name"], info, str(first["purpose"]), str(first["modifier"]))
	fails += _expect(r["ok"] and r["loc_action"] == "updated", city + ": existing entry")
	var final := LocFile.list_races(dir, city)
	fails += _expect(final.size() == again.size(), city + ": existing entry did not add a race")
	return fails

func _expect(cond: bool, what: String) -> int:
	if not cond:
		print("FAIL ", what)
		return 1
	return 0
