extends SceneTree
## Command line importer: .rac (+ .rinf) -> .racep
##
##   godot --headless --path . -s tools/import_race.gd -- <race.rac | folder> [--out <folder>] [--quiet]
##
## A folder imports every .rac in it (not recursive). The .rinf is read from next to each .rac. The .racep
## goes next to the .rac unless --out is given. Use absolute paths. Exit code = number of failures.

func _init() -> void:
	var inputs: Array[String] = []
	var out_dir := ""
	var quiet := false
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				out_dir = args[i] if i < args.size() else ""
			"--quiet":
				quiet = true
			_:
				inputs.append(args[i])
		i += 1
	if inputs.is_empty():
		print("usage: godot --headless --path . -s tools/import_race.gd -- <race.rac | folder> [--out <folder>] [--quiet]")
		quit(1)
		return

	var racs: Array[String] = []
	for p in inputs:
		if DirAccess.dir_exists_absolute(p):
			var names := Array(DirAccess.get_files_at(p))
			names.sort()
			for f in names:
				if String(f).get_extension().to_lower() == "rac":
					racs.append(p.path_join(f))
		else:
			racs.append(p)

	var failures := 0
	for rac in racs:
		var out := ""
		if out_dir != "":
			out = out_dir.path_join(rac.get_file().get_basename() + "." + ProjectFile.EXTENSION)
		var res := RaceImporter.import_file(rac, out)
		if not res.ok or not res.verified:
			failures += 1
		print(res.summary() if not quiet or not res.ok or not res.verified else "OK    " + rac.get_file())
	print("imported %d race(s), %d problem(s)" % [racs.size(), failures])
	quit(failures)
