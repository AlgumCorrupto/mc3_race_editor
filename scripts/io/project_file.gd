class_name ProjectFile
extends RefCounted
## Race project (.racep): the editor's own, standalone, versioned JSON format.
## The game's .rac/.rinf are produced from it by File > Export (RaceFile).
##
## - Every checkpoint/trigger/shortcut/opponent has a stable "id".
## - Sections the editor doesn't model yet are kept verbatim in "raw_sections"
##   and referenced from "layout" (so export reproduces the original file order).
## - Editor-only data lives under "editor" and is never exported.
## - Derived values (RaceType, NumLaps, OpponentCount) are not stored.
##
## Compatibility is not guaranteed yet (work in progress); bump VERSION and add
## a step to _migrate() when the layout changes.

const FORMAT := "race-editor-project"
const VERSION := 2
const EXTENSION := "racep"

static var last_error: String = ""

# ------------------------------------------------------------------ files

static func save(race: RaceData, path: String) -> bool:
	last_error = ""
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		last_error = "Could not write %s (error %d)" % [path, FileAccess.get_open_error()]
		return false
	f.store_string(to_text(race))
	f.close()
	race.file_path = path
	return true

static func load_file(path: String) -> RaceData:
	last_error = ""
	if not FileAccess.file_exists(path):
		last_error = "File not found: %s" % path
		return null
	var race := from_text(FileAccess.get_file_as_string(path))
	if race != null:
		race.file_path = path
	return race

# ------------------------------------------------------------------- write

static func to_text(race: RaceData) -> String:
	return JsonPretty.stringify(to_dict(race)) + "\n"

## Shortest decimal for the 6-decimal values the game uses (keeps files tidy).
static func _r(x: float) -> float:
	return ("%.6f" % x).to_float()

static func _v3(v: Vector3) -> Array:
	return [_r(v.x), _r(v.y), _r(v.z)]

static func to_dict(race: RaceData) -> Dictionary:
	race.sync_cop_types()
	var info := race.info
	var raw: Array = []
	for lines in race.raw_entries:
		raw.append(Array(lines))
	var d := {
		"format": FORMAT,
		"version": VERSION,
		"mode": race.mode_id,
		"laps": race.laps,
		"info": {
			"city": info.city, "time_of_day": info.time_of_day, "weather": info.weather,
			"ambient_density": _r(info.ambient_density), "ped_density": _r(info.ped_density),
			"forced_car": info.forced_car, "start_beacon": _v3(info.start_beacon),
			"cutscene_bitmask": info.cutscene_bitmask,
			"non_competitor_car_types": Array(info.non_competitor_car_types),
			"cop_car_types": Array(info.cop_car_types),
		},
		"player": {"pos": _v3(race.player_position), "dir": _v3(race.player_direction)},
		"scalars": race.scalars,
		"specific_params": race.specific_params,
		"checkpoints": race.checkpoints.map(_checkpoint_to_dict),
		"shared_route": _route_to_dict(race.shared_opponent.route),
		"opponents": race.opponents.map(_opponent_to_dict.bind(race.shared_opponent.route)),
		"timer_triggers": race.timer_triggers.map(_trigger_to_dict),
		"triggers": race.triggers.map(_trigger_to_dict),
		"shortcuts": race.shortcuts.map(_shortcut_to_dict),
		"power_ups": race.power_ups.map(_power_up_to_dict),
		"props": race.props.map(_prop_to_dict),
		"props_in_file": race.props_in_file,
		"prop_splines": race.prop_splines.map(_prop_spline_to_dict),
		"ambients": race.ambients.map(func(a: ControlledAmbient) -> Dictionary: return a.to_dict()),
		"ambients_in_file": race.ambients_in_file,
		"trains": race.trains.map(func(t: ControlledTrain) -> Dictionary: return t.to_dict()),
		"trains_in_file": race.trains_in_file,
		"layout": Array(race.layout),
		"raw_sections": raw,
		"editor": {"notes": race.notes},
	}
	return d

static func _checkpoint_to_dict(c: CheckpointData) -> Dictionary:
	var d := {
		"id": c.uid, "pos": _v3(c.position),
		"params": [_r(c.param_a), _r(c.param_b), _r(c.param_c), _r(c.param_d)],
		"marker": c.marker, "marker_size": _r(c.marker_size), "flags": c.flags, "type": c.cp_type,
	}
	if c.raw_line != "":
		d["raw_line"] = c.raw_line
	return d

static func _power_up_to_dict(p: PowerUpData) -> Dictionary:
	return {
		"id": p.uid, "pos": _v3(p.position), "radius": _r(p.radius), "radius_b": _r(p.radius_b), "height": _r(p.height),
		"pickup_type": p.pickup_type, "reset_on_lap": p.reset_on_lap, "mystery": p.mystery,
		"disable_in_ai": p.disable_in_ai_game, "spawn_interval": _r(p.spawn_interval),
		"types": Array(p.types), "extra": Array(p.extra_lines),
	}

static func _power_up_from_dict(pd: Dictionary) -> PowerUpData:
	var p := PowerUpData.new()
	p.uid = str(pd.get("id", IdUtil.make("pu")))
	p.position = _vec(pd.get("pos"))
	p.radius = float(pd.get("radius", PowerUpData.DEFAULT_RADIUS))
	p.radius_b = float(pd.get("radius_b", p.radius))
	p.height = float(pd.get("height", PowerUpData.DEFAULT_HEIGHT))
	p.pickup_type = str(pd.get("pickup_type", p.pickup_type))
	p.reset_on_lap = int(pd.get("reset_on_lap", 1))
	p.mystery = int(pd.get("mystery", 0))
	p.disable_in_ai_game = int(pd.get("disable_in_ai", 0))
	p.spawn_interval = float(pd.get("spawn_interval", PowerUpData.DEFAULT_SPAWN_INTERVAL))
	if pd.has("types"):
		p.types = PackedStringArray(_strings(pd["types"]))
	p.extra_lines = PackedStringArray(_strings(pd.get("extra")))
	return p

static func _prop_to_dict(p: PropData) -> Dictionary:
	var d := {
		"id": p.uid, "type": p.type_name, "pos": _v3(p.position), "yaw": _r(p.yaw),
		"diry": _r(p.dir_y), "pa": _r(p.param_a), "pb": _r(p.param_b), "tail": Array(p.tail),
		"cpvindex": p.cpv_index, "startframe": _r(p.start_frame),
	}
	if p.source_line() != "":
		d["raw_line"] = p.source_line()
	return d

static func _prop_spline_to_dict(sp: PropSplineData) -> Dictionary:
	var pts: Array = []
	for pt in sp.points:
		pts.append(_v3(pt.position))
	return {
		"id": sp.uid, "type": sp.type_name, "spacing": _r(sp.spacing), "curved": sp.curved,
		"cpvindex": sp.cpv_index, "startframe": _r(sp.start_frame), "points": pts,
	}

static func _opponent_to_dict(o: OpponentData, shared: RouteData) -> Dictionary:
	var d := {
		"id": o.uid, "car_type": o.car_type, "pos": _v3(o.position), "dir": _v3(o.direction),
		"other_lines": Array(o.other_lines), "uses_shared": o.uses_shared, "cop": o.is_cop,
		"route": _ramification_to_dict(o.route, shared),
	}
	if o.imported_route != null:
		d["imported"] = {"route": _route_to_dict(o.imported_route), "key": o.imported_key}
	return d

## Own waypoints + edges; edge ends index [shared waypoints..., own waypoints...].
static func _ramification_to_dict(r: RouteData, shared: RouteData) -> Dictionary:
	var wps: Array = []
	for w in r.waypoints:
		var wd := {"road": w.road_id, "flag": w.flag, "tail": Array(w.tail)}
		if w.raw_line != "" and w.raw_sig == w.signature():
			wd["raw"] = w.raw_line
		wps.append(wd)
	var eds: Array = []
	for e in r.edges:
		eds.append({"from": _combined_index(e.from, r, shared), "to": _combined_index(e.to, r, shared),
			"p": _r(e.probability), "shortcut": e.shortcut})
	return {"waypoints": wps, "edges": eds}

static func _combined_index(w: RouteWaypoint, own: RouteData, shared: RouteData) -> int:
	if w == null:
		return -1
	var i := shared.waypoints.find(w)
	if i >= 0:
		return i
	var j := own.waypoints.find(w)
	return shared.waypoints.size() + j if j >= 0 else -1

static func _ramification_from_dict(d: Dictionary, shared: RouteData) -> RouteData:
	var r := RouteData.new()
	r.present = true
	for wd in d.get("waypoints", []):
		var w := RouteWaypoint.new()
		w.road_id = int(wd.get("road", 0))
		w.flag = str(wd.get("flag", "0"))
		w.tail = PackedStringArray(_strings(wd.get("tail")))
		w.raw_line = str(wd.get("raw", ""))
		if w.raw_line != "":
			w.raw_sig = w.signature()
		r.waypoints.append(w)
	var n := shared.waypoints.size()
	for ed in d.get("edges", []):
		var e := RouteEdge.new()
		e.from = _combined_wp(int(ed.get("from", -1)), r, shared, n)
		e.to = _combined_wp(int(ed.get("to", -1)), r, shared, n)
		e.probability = float(ed.get("p", 1.0))
		e.shortcut = int(ed.get("shortcut", -1))
		r.edges.append(e)
	return r

static func _combined_wp(i: int, own: RouteData, shared: RouteData, n: int) -> RouteWaypoint:
	if i < 0:
		return null
	if i < n:
		return shared.waypoints[i]
	return own.waypoints[i - n] if i - n < own.waypoints.size() else null

static func _route_to_dict(r: RouteData) -> Dictionary:
	var wps: Array = []
	for w in r.waypoints:
		var wd := {"road": w.road_id, "flag": w.flag, "tail": Array(w.tail)}
		if w.raw_line != "" and w.raw_sig == w.signature():
			wd["raw"] = w.raw_line # untouched lines are kept byte for byte
		wps.append(wd)
	var eds: Array = []
	for e in r.edges:
		var fi := r.waypoint_index(e.from)
		var ti := r.waypoint_index(e.to)
		var ed := {"from": fi, "to": ti, "p": _r(e.probability), "shortcut": e.shortcut}
		if e.raw_line != "" and e.raw_sig == RouteData.sig(fi, ti, e.probability, e.shortcut):
			ed["raw"] = e.raw_line
		eds.append(ed)
	var rd := {
		"present": r.present, "at": r.at, "head": Array(r.head), "close": r.close_line,
		"waypoints": wps, "edges": eds, "extra": Array(r.extra_lines),
		"header": r.header_present, "redo": r.redo_start_cut, "laps": r.laps,
	}
	if not r.raw_body.is_empty() and r.state_key() == r.raw_state:
		rd["raw_body"] = Array(r.raw_body) # untouched block: kept byte for byte
	return rd

static func _route_from_dict(d: Dictionary) -> RouteData:
	var r := RouteData.new()
	r.present = bool(d.get("present", true))
	r.at = int(d.get("at", -1))
	var head := _strings(d.get("head"))
	if head.size() >= 2:
		r.head = head
	r.close_line = str(d.get("close", r.close_line))
	for l in _strings(d.get("extra")):
		if not r.take_header_line(l): # older projects kept the header lines in "extra"
			r.extra_lines.append(l)
	if d.has("header"):
		r.header_present = bool(d["header"])
		r.redo_start_cut = str(d.get("redo", r.redo_start_cut))
		r.laps = int(d.get("laps", r.laps))
	for wd in d.get("waypoints", []):
		var w := RouteWaypoint.new()
		w.road_id = int(wd.get("road", 0))
		w.flag = str(wd.get("flag", "0"))
		w.tail = PackedStringArray(_strings(wd.get("tail")))
		w.raw_line = str(wd.get("raw", ""))
		if w.raw_line != "":
			w.raw_sig = w.signature()
		r.waypoints.append(w)
	for ed in d.get("edges", []):
		var e := RouteEdge.new()
		var fi := int(ed.get("from", -1))
		var ti := int(ed.get("to", -1))
		e.from = r.waypoints[fi] if fi >= 0 and fi < r.waypoints.size() else null
		e.to = r.waypoints[ti] if ti >= 0 and ti < r.waypoints.size() else null
		e.probability = float(ed.get("p", 1.0))
		e.shortcut = int(ed.get("shortcut", -1))
		e.raw_line = str(ed.get("raw", ""))
		if e.raw_line != "":
			e.raw_sig = RouteData.sig(fi, ti, e.probability, e.shortcut)
		r.edges.append(e)
	if d.has("raw_body"):
		r.raw_body.assign(_strings(d["raw_body"]))
		r.raw_state = r.state_key()
	return r

static func _trigger_to_dict(t: TriggerData) -> Dictionary:
	var d := {"id": t.uid, "kind": "timer" if t.kind == TriggerData.Kind.TIMER else "line"}
	if t.kind == TriggerData.Kind.TIMER:
		d["timer"] = _r(t.timer)
	else:
		d["line_a"] = _v3(t.line_a)
		d["line_b"] = _v3(t.line_b)
		d["line_flag"] = t.line_flag
		d["trigger_by"] = t.trigger_by
		if t.shape_raw != "":
			d["shape_raw"] = t.shape_raw
	d["randomness"] = _r(t.randomness)
	d["min_triggered"] = t.min_triggered
	d["max_triggered"] = t.max_triggered
	var evs: Array = []
	for e in t.events:
		evs.append({"type": e.type_id, "args": Array(e.args)})
	d["events"] = evs
	d["laps_active"] = Array(t.laps_active)
	return d

static func _shortcut_to_dict(s: ShortcutData) -> Dictionary:
	var nodes: Array = []
	for n in s.nodes:
		nodes.append({"pos": _v3(n.position), "width": _r(n.width), "rest": n.rest})
	return {
		"id": s.uid, "source": s.source_intersection, "destination": s.destination_intersection,
		"nodes": nodes,
	}

# -------------------------------------------------------------------- read

static func from_text(text: String) -> RaceData:
	last_error = ""
	var json := JSON.new()
	if json.parse(text) != OK:
		last_error = "Invalid project file (line %d): %s" % [json.get_error_line(), json.get_error_message()]
		return null
	if not json.data is Dictionary:
		last_error = "Invalid project file: top level is not an object"
		return null
	var d: Dictionary = json.data
	if d.get("format", "") != FORMAT:
		last_error = "Not a race project file (missing format \"%s\")" % FORMAT
		return null
	var migrated := _migrate(d)
	if migrated.is_empty():
		return null
	return from_dict(migrated)

## Upgrade older versions step by step. Returns {} (and sets last_error) if the
## file is newer than this editor understands.
static func _migrate(d: Dictionary) -> Dictionary:
	var v := int(d.get("version", 1))
	if v > VERSION:
		last_error = "Project version %d is newer than this editor supports (%d)" % [v, VERSION]
		return {}
	# while v < VERSION:
	#     match v:
	#         1: d = _v1_to_v2(d)
	#     v += 1
	return d

static func _vec(a: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback

static func _strings(a: Variant) -> Array[String]:
	var out: Array[String] = []
	if a is Array:
		for x in a:
			out.append(str(x))
	return out

static func from_dict(d: Dictionary) -> RaceData:
	var race := RaceData.new()
	race.mode_id = RaceMode.by_id(str(d.get("mode", "sprint"))).id
	race.laps = int(d.get("laps", 1))

	var inf: Dictionary = d.get("info", {})
	var info := race.info
	info.city = str(inf.get("city", info.city))
	info.time_of_day = str(inf.get("time_of_day", info.time_of_day))
	info.weather = str(inf.get("weather", info.weather))
	info.ambient_density = float(inf.get("ambient_density", info.ambient_density))
	info.ped_density = float(inf.get("ped_density", info.ped_density))
	info.forced_car = str(inf.get("forced_car", info.forced_car))
	info.start_beacon = _vec(inf.get("start_beacon"))
	info.cutscene_bitmask = int(inf.get("cutscene_bitmask", -1))
	info.non_competitor_car_types = PackedStringArray(_strings(inf.get("non_competitor_car_types")))
	info.cop_car_types = PackedStringArray(_strings(inf.get("cop_car_types")))

	var pl: Dictionary = d.get("player", {})
	race.player_position = _vec(pl.get("pos"))
	race.player_direction = _vec(pl.get("dir"), Vector3(-1, 0, 0))

	var sc: Dictionary = d.get("scalars", {})
	for k in sc:
		race.scalars[str(k)] = str(sc[k])
	var sp: Dictionary = d.get("specific_params", {})
	for k in sp:
		race.specific_params[str(k)] = str(sp[k])

	for cd in d.get("checkpoints", []):
		var c := CheckpointData.new()
		c.uid = str(cd.get("id", IdUtil.make("cp")))
		c.position = _vec(cd.get("pos"))
		var p: Array = cd.get("params", [])
		if p.size() >= 4:
			c.param_a = float(p[0]); c.param_b = float(p[1]); c.param_c = float(p[2]); c.param_d = float(p[3])
		c.marker = str(cd.get("marker", c.marker))
		c.marker_size = float(cd.get("marker_size", c.marker_size))
		c.flags = int(cd.get("flags", 0))
		c.cp_type = str(cd.get("type", c.cp_type))
		c.raw_line = str(cd.get("raw_line", ""))
		race.checkpoints.append(c)

	var new_routes := d.has("shared_route")
	if new_routes:
		race.shared_opponent.route = _route_from_dict(d["shared_route"])
	var legacy := false
	var has_cop_flags := false
	for od in d.get("opponents", []):
		var o := OpponentData.new()
		o.uid = str(od.get("id", IdUtil.make("op")))
		o.car_type = str(od.get("car_type", ""))
		o.position = _vec(od.get("pos"))
		o.direction = _vec(od.get("dir"), Vector3.FORWARD)
		o.other_lines = _strings(od.get("other_lines"))
		o.uses_shared = bool(od.get("uses_shared", true))
		o.is_cop = bool(od.get("cop", false))
		has_cop_flags = has_cop_flags or od.has("cop")
		if new_routes:
			o.route = _ramification_from_dict(od.get("route", {}), race.shared_opponent.route)
			if od.has("imported"):
				o.imported_route = _route_from_dict(od["imported"].get("route", {}))
				o.imported_key = str(od["imported"].get("key", ""))
		else:
			# Version 1: a full route per opponent. Kept as the imported route; split below.
			legacy = true
			if od.has("route"):
				o.imported_route = _route_from_dict(od["route"])
			else:
				o.imported_route = RouteData.extract(o.other_lines) # saved before routes were modelled
		race.opponents.append(o)
	if legacy:
		RouteMerge.split(race)
	else:
		RouteMerge.flatten(race)
	if not has_cop_flags:
		race.derive_cops() # projects from before the cop flag: the .rinf list says who is a cop

	for td in d.get("timer_triggers", []):
		var t := _trigger_from_dict(td)
		t.kind = TriggerData.Kind.TIMER
		race.timer_triggers.append(t)
	for td in d.get("triggers", []):
		race.triggers.append(_trigger_from_dict(td))

	for sd in d.get("shortcuts", []):
		var s := ShortcutData.new()
		s.uid = str(sd.get("id", IdUtil.make("sc")))
		s.source_intersection = int(sd.get("source", -1))
		s.destination_intersection = int(sd.get("destination", -1))
		for nd in sd.get("nodes", []):
			var n := ShortcutData.ShortcutNode.new()
			n.position = _vec(nd.get("pos"))
			n.width = float(nd.get("width", n.width))
			n.rest = str(nd.get("rest", n.rest))
			s.nodes.append(n)
		race.shortcuts.append(s)

	for pud in d.get("power_ups", []):
		race.power_ups.append(_power_up_from_dict(pud))

	for pd in d.get("props", []):
		var pr := PropData.new()
		pr.uid = str(pd.get("id", IdUtil.make("pr")))
		pr.type_name = str(pd.get("type", ""))
		pr.position = _vec(pd.get("pos"))
		pr.yaw = float(pd.get("yaw", 0.0))
		pr.dir_y = float(pd.get("diry", 0.0))
		pr.param_a = float(pd.get("pa", 0.0))
		pr.param_b = float(pd.get("pb", 0.0))
		if pd.has("tail"):
			pr.tail = PackedStringArray(_strings(pd["tail"]))
		pr.cpv_index = int(pd.get("cpvindex", -1))
		pr.start_frame = float(pd.get("startframe", 0.0))
		if str(pd.get("raw_line", "")) != "":
			pr.keep_source(str(pd["raw_line"]))
		race.props.append(pr)
	race.props_in_file = bool(d.get("props_in_file", false))

	for sd in d.get("prop_splines", []):
		var spline = PropSplineData.new()
		spline.uid = str(sd.get("id", IdUtil.make("ps")))
		spline.type_name = str(sd.get("type", ""))
		spline.spacing = float(sd.get("spacing", sp.spacing))
		spline.curved = bool(sd.get("curved", true))
		spline.cpv_index = int(sd.get("cpvindex", -1))
		spline.start_frame = float(sd.get("startframe", 0.0))
		for v in sd.get("points", []):
			spline.points.append(PropSplinePoint.new(_vec(v)))
		race.prop_splines.append(spline)

	for ad in d.get("ambients", []):
		race.ambients.append(ControlledAmbient.from_dict(ad))
	race.ambients_in_file = bool(d.get("ambients_in_file", false))
	for td in d.get("trains", []):
		race.trains.append(ControlledTrain.from_dict(td))
	race.trains_in_file = bool(d.get("trains_in_file", false))

	for lines in d.get("raw_sections", []):
		race.raw_entries.append(PackedStringArray(_strings(lines)))
	race.layout = PackedStringArray(_strings(d.get("layout", [])))
	if race.layout.is_empty():
		race.layout = RaceData.create_default().layout
	for token in ["type", "laps", "player", "checkpoints", "opponents",
			"timer_triggers", "triggers", "shortcuts", "props"]:
		if not race.layout.has(token):
			race.layout.append(token)
	# Projects saved before ambients were modelled keep them as raw sections: adopt those (no-op otherwise).
	race.adopt_raw_ambients()

	race.notes = str((d.get("editor", {}) as Dictionary).get("notes", ""))

	# Derived .rinf values.
	info.race_type = race.mode().race_type
	info.num_laps = race.laps
	info.opponent_count = race.opponents.size()
	return race

static func _trigger_from_dict(td: Dictionary) -> TriggerData:
	var t := TriggerData.new()
	t.uid = str(td.get("id", IdUtil.make("tr")))
	t.kind = TriggerData.Kind.TIMER if td.get("kind", "line") == "timer" else TriggerData.Kind.LINE
	t.timer = float(td.get("timer", 0.0))
	t.line_a = _vec(td.get("line_a"))
	t.line_b = _vec(td.get("line_b"))
	t.line_flag = int(td.get("line_flag", 1))
	t.trigger_by = str(td.get("trigger_by", t.trigger_by))
	t.shape_raw = str(td.get("shape_raw", ""))
	t.randomness = float(td.get("randomness", 1.0))
	t.min_triggered = int(td.get("min_triggered", -1))
	t.max_triggered = int(td.get("max_triggered", -1))
	t.events.clear()
	for ed in td.get("events", []):
		var e := EventData.new()
		e.type_id = int(ed.get("type", 0))
		e.args = PackedStringArray(_strings(ed.get("args")))
		t.events.append(e)
	t.laps_active = _strings(td.get("laps_active"))
	return t
