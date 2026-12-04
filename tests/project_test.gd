extends SceneTree
## Headless check of the .racep format. For every .rac in a folder:
##   import .rac -> project JSON -> load project -> export must equal the
##   export of the imported race, JSON must be stable (save->load->save), and
##   every object id must be unique.
## Run:  godot --headless --path . -s tests/project_test.gd -- /path/to/races

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var dir_path := args[0] if args.size() > 0 else "res://races"
	var failures := 0
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() != "rac":
			continue
		var a := RaceFile.load_race(dir_path.path_join(f))
		if a == null:
			print("FAIL (import) ", f, ": ", RaceFile.last_error)
			failures += 1
			continue
		var rac_a := RaceFile.serialize_race(a)
		a.info.race_type = a.mode().race_type
		a.info.num_laps = a.laps
		a.info.opponent_count = a.opponents.size()
		var inf_a := RaceFile.serialize_info(a.info)

		var json_a := ProjectFile.to_text(a)
		var b := ProjectFile.from_text(json_a)
		var problems: PackedStringArray = []
		if b == null:
			problems.append("load: " + ProjectFile.last_error)
		else:
			if RaceFile.serialize_race(b) != rac_a:
				problems.append(".rac export differs")
			if RaceFile.serialize_info(b.info) != inf_a:
				problems.append(".rinf export differs")
			if ProjectFile.to_text(b) != json_a:
				problems.append("JSON not stable")
			var ids := {}
			var all: Array = []
			all.append_array(b.checkpoints)
			all.append_array(b.opponents)
			all.append_array(b.triggers)
			all.append_array(b.timer_triggers)
			all.append_array(b.shortcuts)
			for o in all:
				if o.uid == "" or ids.has(o.uid):
					problems.append("bad/duplicate id " + str(o.uid))
					break
				ids[o.uid] = true
		print("OK   " if problems.is_empty() else "FAIL ", f, "  json=", json_a.length(), " bytes  ", ", ".join(problems))
		if not problems.is_empty():
			failures += 1
	quit(failures)
