class_name RaceImporter
extends RefCounted
## Imports a game race (<name>.rac + the <name>.rinf next to it) into a race project (.racep).
##
## RaceFile.load_race reads both files and merges similar AI routes into the shared route "all" (see
## RouteMerge.split: the sharing group, uses_shared, overrides). ProjectFile then writes the project.
## Afterwards the project is read back and exported again; if that does not reproduce the original
## .rac / .rinf text byte for byte the result is flagged `verified = false`.
##
## Headless use: tools/import_race.gd. Does not use the Editor / Settings autoloads.

class Result extends RefCounted:
	var ok: bool = false
	var verified: bool = false ## re-exporting the written project gives the same .rac + .rinf text
	var rac_path: String = ""
	var out_path: String = ""
	var error: String = ""
	var warnings: PackedStringArray = PackedStringArray()
	var race: RaceData = null
	var stats: Dictionary = {}

	func summary() -> String:
		var name := rac_path.get_file()
		if not ok:
			return "FAIL  %s: %s" % [name, error]
		var s := stats
		var lines := PackedStringArray()
		lines.append("%s  %s -> %s  [%s]" % ["OK  " if verified else "WARN", name, out_path.get_file(),
			"round trip verified" if verified else "round trip DIFFERS"])
		lines.append("      mode=%s checkpoints=%d shortcuts=%d opponents=%d" % [
			race.mode_id, s["checkpoints"], s["shortcuts"], s["opponents"]])
		lines.append("      routes: %d of %d opponents share \"all\" (%d waypoints, %d edges); stored %d waypoints / %d edges instead of %d / %d" % [
			s["sharing"], s["opponents"], s["shared_waypoints"], s["shared_edges"],
			s["shared_waypoints"] + s["own_waypoints"], s["shared_edges"] + s["own_edges"],
			s["original_waypoints"], s["original_edges"]])
		for o in s["per_opponent"]:
			lines.append("      #%d %s: %s, own %d waypoints / %d edges (%d probability overrides)" % [
				o["index"], o["car"], "shares all" if o["uses_shared"] else "own route only",
				o["own_waypoints"], o["own_edges"], o["overrides"]])
		for w in warnings:
			lines.append("      warning: " + w)
		return "\n".join(lines)

## `rac_path`: the .rac. `out_path`: the .racep to write (default: next to the .rac).
static func import_file(rac_path: String, out_path: String = "") -> Result:
	var res := Result.new()
	res.rac_path = rac_path
	if out_path == "":
		out_path = rac_path.get_basename() + "." + ProjectFile.EXTENSION
	elif out_path.get_extension().to_lower() != ProjectFile.EXTENSION:
		out_path += "." + ProjectFile.EXTENSION
	res.out_path = out_path

	var race := RaceFile.load_race(rac_path)
	if race == null:
		res.error = RaceFile.last_error
		return res
	res.race = race
	if not FileAccess.file_exists(rac_path.get_basename() + ".rinf"):
		res.warnings.append("no .rinf next to the .rac: city, time of day, weather... are empty / defaulted")
	elif race.info.city == "":
		res.warnings.append("the .rinf has no City line; the city's .aib/.override data cannot be found")

	# What a plain re-export of the imported race gives (the .rinf copies a few values from the race).
	var rac_before := RaceFile.serialize_race(race)
	race.info.race_type = race.mode().race_type
	race.info.num_laps = race.laps
	race.info.opponent_count = race.opponents.size()
	var rinf_before := RaceFile.serialize_info(race.info)

	var dir := out_path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	if not ProjectFile.save(race, out_path):
		res.error = ProjectFile.last_error
		return res

	var back := ProjectFile.load_file(out_path)
	res.verified = back != null and RaceFile.serialize_race(back) == rac_before \
		and RaceFile.serialize_info(back.info) == rinf_before
	if back == null:
		res.warnings.append("the written project could not be read back: " + ProjectFile.last_error)
	res.stats = stats_of(race)
	res.ok = true
	return res

## Numbers about how well the routes were merged.
static func stats_of(race: RaceData) -> Dictionary:
	var shared := race.shared_opponent.route
	var per: Array = []
	var own_w := 0
	var own_e := 0
	var orig_w := 0
	var orig_e := 0
	var sharing := 0
	for i in race.opponents.size():
		var o := race.opponents[i]
		var overrides := 0
		if o.uses_shared:
			for e in o.route.edges:
				for s in shared.edges:
					if e.from == s.from and e.to == s.to and e.shortcut == s.shortcut:
						overrides += 1
						break
		if o.uses_shared and not (shared.waypoints.is_empty() and shared.edges.is_empty()):
			sharing += 1
		own_w += o.route.waypoints.size()
		own_e += o.route.edges.size()
		if o.imported_route != null:
			orig_w += o.imported_route.waypoints.size()
			orig_e += o.imported_route.edges.size()
		per.append({"index": i, "car": o.car_type, "uses_shared": o.uses_shared,
			"own_waypoints": o.route.waypoints.size(), "own_edges": o.route.edges.size(), "overrides": overrides})
	return {
		"checkpoints": race.checkpoints.size(), "shortcuts": race.shortcuts.size(),
		"opponents": race.opponents.size(), "sharing": sharing,
		"shared_waypoints": shared.waypoints.size(), "shared_edges": shared.edges.size(),
		"own_waypoints": own_w, "own_edges": own_e,
		"original_waypoints": orig_w, "original_edges": orig_e, "per_opponent": per,
	}
