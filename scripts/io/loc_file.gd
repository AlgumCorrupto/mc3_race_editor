class_name LocFile
extends RefCounted
## The two per-city race lists of the game, next to the race folders in assets/tune/race:
##
##   <city>.loc     the race list.   `Race { Name <mode>\<difficulty>\<name>  [Purpose ..]  [DifficultyModifier ..] }`
##                  followed by other blocks (Movies, CareerOrder).
##   <city>.locinf  the world settings of every listed race, one block per race:
##                  `<mode>\<difficulty>\<name> { Time .. Weather .. RaceType .. }` (a .rinf without the City line).
##
## A race is identified by its path "<mode>\<difficulty>\<name>" (case-insensitive). Exporting an entry
## whose path already exists edits that entry in place; otherwise it is appended -- to the end of the
## race list in the .loc (right after the last `Race` block, so Movies / CareerOrder stay behind it)
## and to the end of the .locinf.
##
## Both files are edited as text: every line the export does not touch keeps its exact bytes
## (including mixed CRLF / LF endings). The first time a file is changed a copy is kept as <file>.bak.

const CRLF := "\r\n"

## Game modes (folder names) offered when a city's .loc does not list them yet.
const DEFAULT_MODES: PackedStringArray = [
	"ordered", "circuit", "unordered", "blitz", "cruise", "ctf", "follow", "frenzy",
	"tag", "paint", "autox", "drag", "detonate",
]
const DEFAULT_DIFFICULTIES: PackedStringArray = ["easy", "med", "hard"]

static var last_error: String = ""

# ------------------------------------------------------------------ paths

## "<mode>\<difficulty>\<name>"
static func race_path(mode: String, difficulty: String, race_name: String) -> String:
	return "%s\\%s\\%s" % [mode, difficulty, race_name]

## Lower case, backslashes: the comparison key of a race path.
static func key_of_path(path: String) -> String:
	return path.strip_edges().replace("/", "\\").to_lower()

## File `file_name` inside `dir`, matched case-insensitively. "" if there is none.
static func find_file(dir: String, file_name: String) -> String:
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		return ""
	var want := file_name.to_lower()
	for f in DirAccess.get_files_at(dir):
		if f.to_lower() == want:
			return dir.path_join(f)
	return ""

## `base` + `parts`, reusing the spelling of folders that already exist (case-insensitive).
static func resolve_dir(base: String, parts: Array) -> String:
	var dir := base
	for p in parts:
		var found := ""
		if DirAccess.dir_exists_absolute(dir):
			for d in DirAccess.get_directories_at(dir):
				if d.to_lower() == str(p).to_lower():
					found = d
					break
		dir = dir.path_join(found if found != "" else str(p))
	return dir

static func loc_path(race_dir: String, city: String) -> String:
	return find_file(race_dir, city + ".loc")

static func locinf_path(race_dir: String, city: String) -> String:
	return find_file(race_dir, city + ".locinf")

# ------------------------------------------------------------------ text helpers

## Lines WITH their terminator ("\r\n", "\n", or nothing for an unterminated last line).
static func read_lines(path: String) -> Array[String]:
	var text := FileAccess.get_file_as_string(path)
	var out: Array[String] = []
	var start := 0
	while start < text.length():
		var nl := text.find("\n", start)
		if nl == -1:
			out.append(text.substr(start))
			break
		out.append(text.substr(start, nl - start + 1))
		start = nl + 1
	return out

static func detect_eol(lines: Array[String]) -> String:
	for l in lines:
		if l.ends_with("\r\n"):
			return CRLF
		if l.ends_with("\n"):
			return "\n"
	return CRLF

static func _eol_of(line: String, fallback: String) -> String:
	if line.ends_with("\r\n"):
		return CRLF
	if line.ends_with("\n"):
		return "\n"
	return fallback

## First word of the line (lower case), ignoring a `;` comment. "" for blank lines.
static func _key(line: String) -> String:
	var t := TextUtil.tokens(line.split(";")[0])
	return t[0].to_lower() if t.size() > 0 else ""

## Everything after the first word, ignoring a `;` comment.
static func _value(line: String) -> String:
	var t := TextUtil.tokens(line.split(";")[0])
	return " ".join(t.slice(1)) if t.size() > 1 else ""

static func _next_nonblank(lines: Array[String], from: int) -> int:
	var j := from
	while j < lines.size() and lines[j].strip_edges() == "":
		j += 1
	return j

## `lines` with `new_lines` inserted at `idx` (an unterminated line before it gets a terminator).
static func _insert(lines: Array[String], idx: int, new_lines: Array[String], eol: String) -> Array[String]:
	var out: Array[String] = []
	out.append_array(lines.slice(0, idx))
	if not out.is_empty() and not out[-1].ends_with("\n"):
		out[-1] += eol
	out.append_array(new_lines)
	out.append_array(lines.slice(idx))
	return out

## `lines` with lines [from, to] (inclusive) replaced by `new_lines`.
static func _replace(lines: Array[String], from: int, to: int, new_lines: Array[String]) -> Array[String]:
	var out: Array[String] = []
	out.append_array(lines.slice(0, from))
	out.append_array(new_lines)
	out.append_array(lines.slice(to + 1))
	return out

static func _write(path: String, lines: Array[String]) -> bool:
	if not FileAccess.file_exists(path + ".bak") and FileAccess.file_exists(path):
		DirAccess.copy_absolute(path, path + ".bak")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		last_error = "Could not write %s (error %d)" % [path, FileAccess.get_open_error()]
		return false
	f.store_string("".join(lines))
	f.close()
	return true

# ------------------------------------------------------------------ .loc

## The `Race { ... }` blocks of a .loc: { start, open, end (line indexes), name, purpose, modifier }.
static func parse_loc(lines: Array[String]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var i := 0
	while i < lines.size():
		if _key(lines[i]) == "race" and lines[i].split(";")[0].strip_edges().to_lower() == "race":
			var j := _next_nonblank(lines, i + 1)
			if j < lines.size() and lines[j].strip_edges() == "{":
				var e := {"start": i, "open": j, "end": j, "name": "", "purpose": "", "modifier": ""}
				var k := j + 1
				while k < lines.size() and lines[k].strip_edges() != "}":
					match _key(lines[k]):
						"name": e["name"] = _value(lines[k])
						"purpose": e["purpose"] = _value(lines[k])
						"difficultymodifier": e["modifier"] = _value(lines[k])
					k += 1
				e["end"] = k
				out.append(e)
				i = k
		i += 1
	return out

## Edit the entry `e` (from parse_loc): Purpose / DifficultyModifier are set to the given values
## (empty = line removed). Lines that already match stay untouched.
static func _edit_loc_entry(lines: Array[String], e: Dictionary, purpose: String, modifier: String, eol: String) -> Array[String]:
	var inner: Array[String] = []
	var seen_p := false
	var seen_m := false
	for k in range(int(e["open"]) + 1, int(e["end"])):
		var line := lines[k]
		var key := _key(line)
		if key == "purpose" or key == "difficultymodifier":
			var is_p := key == "purpose"
			if is_p: seen_p = true
			else: seen_m = true
			var want := purpose if is_p else modifier
			var have := str(e["purpose"] if is_p else e["modifier"])
			if want == "":
				continue # remove the line
			if want != have:
				line = "\t%s\t%s%s" % ["Purpose" if is_p else "DifficultyModifier", want, _eol_of(line, eol)]
		inner.append(line)
	if not seen_p and purpose != "":
		inner.append("\tPurpose\t%s%s" % [purpose, eol])
	if not seen_m and modifier != "":
		inner.append("\tDifficultyModifier\t%s%s" % [modifier, eol])
	return _replace(lines, int(e["open"]) + 1, int(e["end"]) - 1, inner)

static func _new_loc_entry(path: String, purpose: String, modifier: String, eol: String) -> Array[String]:
	var out: Array[String] = ["Race" + eol, "{" + eol, "\tName\t%s%s" % [path, eol]]
	if purpose != "":
		out.append("\tPurpose\t%s%s" % [purpose, eol])
	if modifier != "":
		out.append("\tDifficultyModifier\t%s%s" % [modifier, eol])
	out.append("}" + eol)
	return out

## Insert or edit `path` in the .loc lines. Returns "updated" or "appended".
static func upsert_loc(lines: Array[String], path: String, purpose: String, modifier: String) -> Dictionary:
	var eol := detect_eol(lines)
	var entries := parse_loc(lines)
	var want := key_of_path(path)
	for e in entries:
		if key_of_path(str(e["name"])) == want:
			return {"lines": _edit_loc_entry(lines, e, purpose, modifier, eol), "action": "updated"}
	var at := 0
	if not entries.is_empty():
		at = int(entries[-1]["end"]) + 1
	else:
		for i in lines.size(): # empty race list: right after the City line
			if _key(lines[i]) == "city":
				at = i + 1
				break
	return {"lines": _insert(lines, at, _new_loc_entry(path, purpose, modifier, eol), eol), "action": "appended"}

# ------------------------------------------------------------------ .locinf

## The `<path> { ... }` blocks of a .locinf: { start (header line), open, end, name }.
static func parse_locinf(lines: Array[String]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var i := 0
	while i < lines.size():
		var s := lines[i].strip_edges()
		if s == "" or s == "{" or s == "}" or s.begins_with(";"):
			i += 1
			continue
		var j := _next_nonblank(lines, i + 1)
		if j < lines.size() and lines[j].strip_edges() == "{":
			var depth := 0
			var k := j
			while k < lines.size():
				var t := lines[k].strip_edges()
				if t == "{":
					depth += 1
				elif t == "}":
					depth -= 1
					if depth == 0:
						break
				k += 1
			out.append({"start": i, "open": j, "end": mini(k, lines.size() - 1), "name": s})
			i = k
		i += 1
	return out

## The block for `info` (what a .rinf holds, minus the City line, tab indented).
static func serialize_info_block(header: String, info: RaceInfo, eol: String) -> Array[String]:
	var out: Array[String] = [header + eol, "{" + eol]
	out.append("\tTime\t%s%s" % [info.time_of_day, eol])
	out.append("\tWeather\t%s%s" % [info.weather, eol])
	out.append("\tRaceType\t%s%s" % [info.race_type, eol])
	out.append("\tAmbientDensity\t%s%s" % [TextUtil.f(info.ambient_density), eol])
	out.append("\tPedDensity\t%s%s" % [TextUtil.f(info.ped_density), eol])
	if info.forced_car != "" and info.forced_car.to_lower() != "default":
		out.append("\tForcedCar\t%s%s" % [info.forced_car, eol])
	out.append("\tStartBeaconPosition\t%s%s" % [TextUtil.v3(info.start_beacon), eol])
	out.append("\tOpponentCount\t%d%s" % [info.opponent_count, eol])
	out.append("\tNumLaps\t%d%s" % [info.num_laps, eol])
	if info.cutscene_bitmask >= 0:
		out.append("\tCutSceneBitMask\t%d%s" % [info.cutscene_bitmask, eol])
	out.append("\tNonCopetitorCarTypes %d%s" % [info.non_competitor_car_types.size(), eol])
	out.append("\t{" + eol)
	for s in info.non_competitor_car_types:
		out.append("\t\t%s%s" % [s, eol])
	out.append("\t}" + eol)
	out.append("\tCopCarTypes %d%s" % [info.cop_car_types.size(), eol])
	out.append("\t{" + eol)
	for s in info.cop_car_types:
		out.append("\t\t%s%s" % [s, eol])
	out.append("\t}" + eol)
	out.append("}" + eol)
	return out

## Insert or replace the block of `path`. Returns "updated" or "appended".
static func upsert_locinf(lines: Array[String], path: String, info: RaceInfo) -> Dictionary:
	var eol := detect_eol(lines)
	var want := key_of_path(path)
	for e in parse_locinf(lines):
		if key_of_path(str(e["name"])) == want:
			# keep the header line (its spelling and terminator) as it is
			var header := lines[int(e["start"])].strip_edges()
			var block := serialize_info_block(header, info, _eol_of(lines[int(e["start"])], eol))
			return {"lines": _replace(lines, int(e["start"]), int(e["end"]), block), "action": "updated"}
	return {"lines": _insert(lines, lines.size(), serialize_info_block(path, info, eol), eol), "action": "appended"}

# ------------------------------------------------------------------ browsing

## Every race of the city's .loc: [{ path, mode, difficulty, name, purpose, modifier, has_info }],
## in file order. `has_info` = the .locinf has a block for it.
static func list_races(race_dir: String, city: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lp := loc_path(race_dir, city)
	if lp == "":
		return out
	var have_info := {}
	var ip := locinf_path(race_dir, city)
	if ip != "":
		for e in parse_locinf(read_lines(ip)):
			have_info[key_of_path(str(e["name"]))] = true
	for e in parse_loc(read_lines(lp)):
		var path := str(e["name"]).replace("/", "\\")
		var parts := path.split("\\")
		if parts.size() < 3:
			continue
		out.append({
			"path": path, "mode": parts[0], "difficulty": parts[1],
			"name": "\\".join(parts.slice(2)),
			"purpose": e["purpose"], "modifier": e["modifier"],
			"has_info": have_info.has(key_of_path(path)),
		})
	return out

# ------------------------------------------------------------------ import

## Fill `info` from the city's .locinf block of `path`. Keys the block lacks keep their value (the
## CutSceneBitMask is reset: absent = -1). Returns false if the file or the block does not exist.
static func apply_info(race_dir: String, city: String, path: String, info: RaceInfo) -> bool:
	var ip := locinf_path(race_dir, city)
	if ip == "":
		return false
	var lines := read_lines(ip)
	var want := key_of_path(path)
	for e in parse_locinf(lines):
		if key_of_path(str(e["name"])) != want:
			continue
		info.cutscene_bitmask = -1
		var end := int(e["end"])
		var k := int(e["open"]) + 1
		while k < end:
			var t := TextUtil.tokens(lines[k].split(";")[0])
			var key := t[0].to_lower() if t.size() > 0 else ""
			var v := t[1] if t.size() > 1 else ""
			match key:
				"time": info.time_of_day = v
				"weather": info.weather = v
				"racetype": info.race_type = v
				"ambientdensity": info.ambient_density = float(v)
				"peddensity": info.ped_density = float(v)
				"forcedcar": info.forced_car = v
				"startbeaconposition":
					if t.size() >= 4:
						info.start_beacon = Vector3(float(t[1]), float(t[2]), float(t[3]))
				"opponentcount": info.opponent_count = int(v)
				"numlaps": info.num_laps = int(v)
				"cutscenebitmask": info.cutscene_bitmask = int(v)
				"noncopetitorcartypes", "copcartypes":
					var list := PackedStringArray()
					var j := k + 1
					if j < end and lines[j].strip_edges() == "{":
						j += 1
						while j < end and lines[j].strip_edges() != "}":
							var s := lines[j].strip_edges()
							if s != "":
								list.append(s)
							j += 1
						k = j
					if key == "copcartypes":
						info.cop_car_types = list
					else:
						info.non_competitor_car_types = list
			k += 1
		return true
	return false

# ------------------------------------------------------------------ export

## Write the race's entry into <city>.loc and <city>.locinf (see the class comment).
## `info` is the race's RaceInfo as it should be stored. Returns
## { ok, error, loc_action, inf_action, loc_path, inf_path }.
static func export_entry(race_dir: String, city: String, mode: String, difficulty: String,
		race_name: String, info: RaceInfo, purpose: String, modifier: String) -> Dictionary:
	var res := {"ok": false, "error": "", "loc_action": "", "inf_action": "", "loc_path": "", "inf_path": ""}
	var lp := loc_path(race_dir, city)
	var ip := locinf_path(race_dir, city)
	if lp == "" or ip == "":
		res["error"] = "%s not found in %s" % [city + ".loc" if lp == "" else city + ".locinf", race_dir]
		return res
	var path := race_path(mode, difficulty, race_name)

	var loc := upsert_loc(read_lines(lp), path, purpose, modifier)
	var inf := upsert_locinf(read_lines(ip), path, info)
	if not _write(lp, loc["lines"]):
		res["error"] = last_error
		return res
	if not _write(ip, inf["lines"]):
		res["error"] = last_error
		return res
	res["ok"] = true
	res["loc_action"] = loc["action"]
	res["inf_action"] = inf["action"]
	res["loc_path"] = lp
	res["inf_path"] = ip
	return res
