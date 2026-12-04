extends SceneTree
## Headless check that every .rac in a folder survives load -> save -> load.
## Run:  godot --headless --path . -s tests/roundtrip_test.gd -- /path/to/races

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var dir_path := args[0] if args.size() > 0 else "res://races"
	var failures := 0
	for f in DirAccess.get_files_at(dir_path):
		if f.get_extension() != "rac":
			continue
		var path := dir_path.path_join(f)
		var a := RaceFile.load_race(path)
		if a == null:
			print("FAIL (load) ", f, ": ", RaceFile.last_error)
			failures += 1
			continue
		var text_a := RaceFile.serialize_race(a)
		var tmp := "user://_rt.rac"
		var fh := FileAccess.open(tmp, FileAccess.WRITE)
		fh.store_string(text_a)
		fh.close()
		var b := RaceFile.load_race(tmp)
		var ok := b != null and RaceFile.serialize_race(b) == text_a \
			and a.checkpoints.size() == b.checkpoints.size() \
			and a.triggers.size() == b.triggers.size() \
			and a.timer_triggers.size() == b.timer_triggers.size() \
			and a.shortcuts.size() == b.shortcuts.size() \
			and a.opponents.size() == b.opponents.size() \
			and a.mode_id == b.mode_id
		print("OK   " if ok else "FAIL ", f, "  mode=", a.mode_id, " cps=", a.checkpoints.size(),
			" trig=", a.triggers.size(), " timers=", a.timer_triggers.size(), " shortcuts=", a.shortcuts.size())
		if not ok:
			failures += 1
	quit(failures)
