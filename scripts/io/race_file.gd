class_name RaceFile
extends RefCounted
## Reads/writes a race: <name>.rac (the race itself) + <name>.rinf (its info).
##
## The format is a loose, line based "keyword values" text format with
## `{ }` blocks. Sections we model are parsed into typed objects; anything else
## is kept as raw text and written back untouched (see RaceData.raw_entries).

const EOL := "\n" ## sample files mix LF/CRLF; the game tolerates both.

static var last_error: String = ""

# ---------------------------------------------------------------- scanning

## Split text into top-level entries:
##   { key: String, line: String, has_block: bool, block: Array[String] }
static func scan(text: String) -> Array[Dictionary]:
	var lines: Array[String] = []
	for l in text.split("\n"):
		lines.append(l.trim_suffix("\r"))
	var entries: Array[Dictionary] = []
	var i := 0
	while i < lines.size():
		var line := lines[i]
		var t := TextUtil.tokens(line)
		if t.is_empty():
			i += 1
			continue
		var e := {"key": t[0], "line": line, "has_block": false, "block": [] as Array[String]}
		var next := i + 1
		if next < lines.size() and lines[next].strip_edges() == "{":
			var block := TextUtil.take_block(lines, next)
			e["has_block"] = true
			e["block"] = block
			i = next + block.size() + 2
		else:
			i += 1
		entries.append(e)
	return entries

static func _entry_raw_lines(e: Dictionary) -> PackedStringArray:
	var out := PackedStringArray([e["line"]])
	if e["has_block"]:
		out.append("{")
		out.append_array(PackedStringArray(e["block"]))
		out.append("}")
	return out

# ----------------------------------------------------------------- loading

static func load_race(rac_path: String) -> RaceData:
	last_error = ""
	if not FileAccess.file_exists(rac_path):
		last_error = "File not found: %s" % rac_path
		return null
	var text := FileAccess.get_file_as_string(rac_path)
	if text == "" and FileAccess.get_open_error() != OK:
		last_error = "Could not read %s (error %d)" % [rac_path, FileAccess.get_open_error()]
		return null

	var race := RaceData.new()
	race.import_name = rac_path.get_file().get_basename()
	race.export_path = rac_path
	var file_race_type := "cp_ordered"
	var group := "triggers" # which Trigger list the next "Trigger" entries fill
	var props_left := 0 # prop ("banger") lines still to read after `numBangers N`

	for e in scan(text):
		var key: String = e["key"]
		var t := TextUtil.tokens(e["line"])
		if props_left > 0:
			var prop := PropData.parse(e["line"])
			if prop != null and not e["has_block"]:
				race.props.append(prop)
				props_left -= 1
				continue
			props_left = 0 # not a prop line: the block is shorter than announced, read this as a normal entry
		match key:
			"RaceType":
				file_race_type = t[1] if t.size() > 1 else file_race_type
				_layout_once(race, "type")
			"NumOfLaps":
				race.laps = int(t[1]) if t.size() > 1 else 1
				_layout_once(race, "laps")
			"PlayerPosDir":
				if t.size() >= 7:
					race.player_position = Vector3(float(t[1]), float(t[2]), float(t[3]))
					race.player_direction = Vector3(float(t[4]), float(t[5]), float(t[6]))
				_layout_once(race, "player")
			"RaceSpecificParams":
				# Frenzy's header block: `Key value` lines, kept as text in file order (RaceData.specific_params).
				if e["has_block"]:
					for bl in e["block"]:
						var bt := TextUtil.tokens(str(bl))
						if bt.is_empty():
							continue
						race.specific_params[bt[0]] = str(bl).strip_edges().substr(bt[0].length()).strip_edges()
					_layout_once(race, "specific")
				else:
					race.layout.append("raw:%d" % race.raw_entries.size()) # no block: keep the line as it was
					race.raw_entries.append(_entry_raw_lines(e))
			"numCheckpoints":
				_layout_once(race, "checkpoints")
			"Checkpoint":
				race.checkpoints.append(CheckpointData.parse(e["line"]))
			"numOpponents":
				_layout_once(race, "opponents")
			"Opponent":
				race.opponents.append(OpponentData.parse(e["block"]))
			"NumTimerTriggers":
				group = "timer_triggers"
				_layout_once(race, "timer_triggers")
			"NumTriggers":
				group = "triggers"
				_layout_once(race, "triggers")
			"Trigger":
				var trg := TriggerData.parse(e["block"])
				if group == "timer_triggers":
					trg.kind = TriggerData.Kind.TIMER
					race.timer_triggers.append(trg)
				else:
					race.triggers.append(trg)
			"numBangers":
				# The race props. N lines follow (other sections come after them, so read by count).
				props_left = int(t[1]) if t.size() > 1 else 0
				race.props_in_file = true
				_layout_once(race, "props")
			"numControlledAmbients":
				race.ambients_in_file = true
				_layout_once(race, "ambients")
			"ControlledAmbient":
				var amb: ControlledAmbient = null
				if e["has_block"]:
					amb = ControlledAmbient.parse(e["block"])
				if amb != null:
					amb.keep_source(_entry_raw_lines(e)) # untouched ambients are written back byte for byte
					race.ambients.append(amb)
					_layout_once(race, "ambients")
				else:
					race.layout.append("raw:%d" % race.raw_entries.size()) # not understood: keep it as it was
					race.raw_entries.append(_entry_raw_lines(e))
			"numControlledTrains":
				race.trains_in_file = true
				_layout_once(race, "trains")
			"ControlledTrain":
				var tram: ControlledTrain = null
				if e["has_block"]:
					tram = ControlledTrain.parse(e["block"])
				if tram != null:
					tram.keep_source(_entry_raw_lines(e)) # untouched trams are written back byte for byte
					race.trains.append(tram)
					_layout_once(race, "trains")
				else:
					race.layout.append("raw:%d" % race.raw_entries.size()) # not understood: keep it as it was
					race.raw_entries.append(_entry_raw_lines(e))
			"NumShortcut":
				_layout_once(race, "shortcuts") # may appear more than once (e.g. balboa)
			"Shortcut":
				race.shortcuts.append(ShortcutData.parse(e["block"]))
			"NumPowerUps":
				_layout_once(race, "powerups") # paint races: the collectables, `PowerUp` blocks follow
			"PowerUp":
				if e["has_block"]:
					race.power_ups.append(PowerUpData.parse(e["block"]))
				else:
					race.layout.append("raw:%d" % race.raw_entries.size()) # not a block: keep the line as it was
					race.raw_entries.append(_entry_raw_lines(e))
			_:
				if key in RaceData.SCALAR_KEYS and not e["has_block"]:
					race.scalars[key] = e["line"].substr(key.length()).strip_edges()
					race.layout.append("scalar:" + key)
				else:
					race.layout.append("raw:%d" % race.raw_entries.size())
					race.raw_entries.append(_entry_raw_lines(e))

	# Make sure every structural section has a slot even if the file omitted it.
	for token in ["type", "laps", "player", "checkpoints", "opponents",
			"timer_triggers", "triggers", "shortcuts"]:
		_layout_once(race, token)
	# A race without `numBangers`: the props block goes right after the shortcuts, where the sample races
	# have it, not at the very end of the file (after numSounds).
	if not race.layout.has("props"):
		race.layout.insert(race.layout.find("shortcuts") + 1, "props")

	race.ensure_ambients_slot()
	race.ensure_trains_slot()
	race.mode_id = RaceMode.detect(file_race_type, race.laps).id
	RouteMerge.split(race) # per-opponent routes -> shared route + ramifications
	_load_info(race, rac_path)
	race.derive_cops()
	return race

static func _layout_once(race: RaceData, token: String) -> void:
	if not race.layout.has(token):
		race.layout.append(token)

static func _load_info(race: RaceData, rac_path: String) -> void:
	var inf_path := rac_path.get_basename() + ".rinf"
	var info := race.info
	# Sensible fallbacks derived from the race itself.
	info.race_type = race.mode().race_type
	info.num_laps = race.laps
	info.opponent_count = race.opponents.size()
	info.start_beacon = race.player_position
	if not FileAccess.file_exists(inf_path):
		return
	for e in scan(FileAccess.get_file_as_string(inf_path)):
		var t := TextUtil.tokens(e["line"])
		var v: String = t[1] if t.size() > 1 else ""
		match e["key"]:
			"City": info.city = v
			"Time": info.time_of_day = v
			"Weather": info.weather = v
			"RaceType": info.race_type = v
			"AmbientDensity": info.ambient_density = float(v)
			"PedDensity": info.ped_density = float(v)
			"ForcedCar": info.forced_car = v
			"StartBeaconPosition":
				if t.size() >= 4:
					info.start_beacon = Vector3(float(t[1]), float(t[2]), float(t[3]))
			"OpponentCount": info.opponent_count = int(v)
			"NumLaps": info.num_laps = int(v)
			"CutSceneBitMask": info.cutscene_bitmask = int(v)
			"NonCopetitorCarTypes": info.non_competitor_car_types = _string_list(e["block"])
			"CopCarTypes": info.cop_car_types = _string_list(e["block"])

static func _string_list(block: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for l in block:
		var s: String = str(l).strip_edges()
		if s != "":
			out.append(s)
	return out

# ------------------------------------------------------------------ saving

static func save_race(race: RaceData, rac_path: String) -> bool:
	last_error = ""
	var f := FileAccess.open(rac_path, FileAccess.WRITE)
	if f == null:
		last_error = "Could not write %s (error %d)" % [rac_path, FileAccess.get_open_error()]
		return false
	f.store_string(serialize_race(race))
	f.close()

	# Keep the .rinf in sync with the values it duplicates from the race.
	var info := race.info
	info.race_type = race.mode().race_type
	info.num_laps = race.laps
	info.opponent_count = race.opponents.size()
	info.start_beacon = race.player_position
	race.sync_cop_types()
	var fi := FileAccess.open(rac_path.get_basename() + ".rinf", FileAccess.WRITE)
	if fi == null:
		last_error = "Race saved, but the .rinf could not be written (error %d)" % FileAccess.get_open_error()
		return false
	fi.store_string(serialize_info(info))
	fi.close()

	race.export_path = rac_path
	return true

static func serialize_race(race: RaceData) -> String:
	if race.mode().writes_specific_params:
		race.ensure_specific_slot() # a race that became frenzy in the editor has no block slot yet
	if race.mode().has_power_ups:
		race.ensure_power_ups_slot() # same for a race that became paint
	var out := PackedStringArray()
	for token in race.layout:
		if token == "type":
			out.append("RaceType %s" % race.mode().race_type)
		elif token == "laps":
			out.append("NumOfLaps %d " % race.laps)
		elif token == "specific":
			if race.mode().writes_specific_params: # frenzy only; the project keeps the block for the other modes
				out.append_array(race.specific_lines())
		elif token == "player":
			out.append("PlayerPosDir %s  %s " % [TextUtil.v3(race.player_position), TextUtil.v3(race.player_direction)])
		elif token == "checkpoints":
			# A mode without checkpoints (follow) writes none; the ones the project holds are kept there, not lost.
			var cps: Array = race.checkpoints if race.mode().has_checkpoints else []
			out.append("numCheckpoints %d " % cps.size())
			out.append("")
			var bonus: bool = race.mode().checkpoint_time_bonus # only frenzy has time bonuses; the rest write 0
			for c in cps:
				out.append(c.serialize(bonus))
		elif token == "opponents":
			out.append("numOpponents %d " % race.opponents.size())
			out.append("")
			for o in race.opponents:
				out.append_array(o.serialize(race.shared_opponent.route, race.laps))
		elif token == "timer_triggers":
			out.append("NumTimerTriggers %d " % race.timer_triggers.size())
			for tr_ in race.timer_triggers:
				out.append_array(tr_.serialize())
		elif token == "triggers":
			out.append("NumTriggers %d " % race.triggers.size())
			for tr_ in race.triggers:
				out.append_array(tr_.serialize())
		elif token == "shortcuts":
			out.append("NumShortcut %d " % race.shortcuts.size())
			for s in race.shortcuts:
				out.append_array(s.serialize())
		elif token == "powerups":
			# `NumPowerUps N`, a blank line, then the blocks: paint only (the project keeps them in the other modes).
			if race.mode().has_power_ups:
				out.append_array(PowerUpData.rac_lines(race.power_ups))
		elif token == "props":
			# Placed props + the ones the splines generate. A file that had `numBangers 0` keeps it.
			var all_props := race.all_props()
			if not all_props.is_empty() or race.props_in_file:
				out.append_array(PropData.rac_lines(all_props))
		elif token == "ambients":
			# `numControlledAmbients N`, a blank line, then the blocks. A race without the block gets it once it has one.
			if not race.ambients.is_empty() or race.ambients_in_file:
				out.append("numControlledAmbients %d " % race.ambients.size())
				out.append("")
				for a in race.ambients:
					# the "needs trigger" flag follows the triggers: 1 when one starts the ambient, else 0
					out.append_array(a.serialize_for(TriggerLinks.is_started(a, race)))
		elif token == "trains":
			# `numControlledTrains N`, a blank line, then the blocks (only once the race has a tram or had the line).
			if not race.trains.is_empty() or race.trains_in_file:
				out.append("numControlledTrains %d " % race.trains.size())
				out.append("")
				for tr in race.trains:
					out.append_array(tr.serialize())
		elif token.begins_with("scalar:"):
			var k := token.substr(7)
			out.append("%s %s " % [k, race.scalars.get(k, "")])
		elif token.begins_with("raw:"):
			out.append_array(race.raw_entries[int(token.substr(4))])
	return EOL.join(out) + EOL

static func serialize_info(info: RaceInfo) -> String:
	var out := PackedStringArray()
	out.append("City %s" % info.city)
	out.append("Time %s" % info.time_of_day)
	out.append("Weather %s" % info.weather)
	out.append("RaceType %s" % info.race_type)
	out.append("AmbientDensity %s " % TextUtil.f(info.ambient_density))
	out.append("PedDensity %s " % TextUtil.f(info.ped_density))
	out.append("ForcedCar %s" % info.forced_car)
	out.append("StartBeaconPosition %s  " % TextUtil.v3(info.start_beacon))
	out.append("OpponentCount %d" % info.opponent_count)
	out.append("NumLaps %d" % info.num_laps)
	if info.cutscene_bitmask >= 0:
		out.append("CutSceneBitMask %d" % info.cutscene_bitmask)
	out.append("NonCopetitorCarTypes %d" % info.non_competitor_car_types.size())
	out.append("{")
	for s in info.non_competitor_car_types:
		out.append("\t" + s)
	out.append("}")
	out.append("CopCarTypes %d" % info.cop_car_types.size())
	out.append("{")
	for s in info.cop_car_types:
		out.append("\t" + s)
	out.append("}")
	return EOL.join(out) + EOL
