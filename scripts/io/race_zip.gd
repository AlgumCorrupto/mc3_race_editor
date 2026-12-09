class_name RaceZip
extends RefCounted
## Packs the game's race folder (<game>/assets/tune/race) into a .zip for sharing custom races online.
##
## Every peer needs the same race files. The archive holds a top-level `race/` folder, so unzipping it
## into <game>/assets/tune/ recreates assets/tune/race. Editor backups (*.bak) are left out.

const ROOT := "race"

static var last_error: String = ""
## Files written by the last successful pack().
static var last_count: int = 0

## Zip `src_dir` into `zip_path` (overwritten). Returns false and sets last_error on failure.
static func pack(src_dir: String, zip_path: String) -> bool:
	last_error = ""
	last_count = 0
	if src_dir == "" or not DirAccess.dir_exists_absolute(src_dir):
		last_error = "Race folder not found: %s" % src_dir
		return false
	var files := PackedStringArray()
	_collect(src_dir, "", files)
	if files.is_empty():
		last_error = "No race files found in %s" % src_dir
		return false
	files.sort()
	var zip := ZIPPacker.new()
	var err := zip.open(zip_path)
	if err != OK:
		last_error = "Cannot create %s (%s)" % [zip_path, error_string(err)]
		return false
	for rel in files:
		var abs_path := src_dir.path_join(rel)
		if not FileAccess.file_exists(abs_path):
			continue
		var bytes := FileAccess.get_file_as_bytes(abs_path)
		if bytes.is_empty() and FileAccess.get_open_error() != OK:
			last_error = "Cannot read %s (%s)" % [abs_path, error_string(FileAccess.get_open_error())]
			zip.close()
			DirAccess.remove_absolute(zip_path)
			return false
		err = zip.start_file(ROOT + "/" + rel)
		if err == OK:
			err = zip.write_file(bytes)
		if err == OK:
			err = zip.close_file()
		if err != OK:
			last_error = "Failed writing %s to the zip (%s)" % [rel, error_string(err)]
			zip.close()
			DirAccess.remove_absolute(zip_path)
			return false
		last_count += 1
	zip.close()
	return true

## Relative paths (forward slashes) of all files below dir/rel.
static func _collect(dir: String, rel: String, out: PackedStringArray) -> void:
	var here := dir.path_join(rel) if rel != "" else dir
	for f in DirAccess.get_files_at(here):
		if f.get_extension().to_lower() == "bak":
			continue
		out.append(rel.path_join(f) if rel != "" else f)
	for d in DirAccess.get_directories_at(here):
		_collect(dir, rel.path_join(d) if rel != "" else d, out)
