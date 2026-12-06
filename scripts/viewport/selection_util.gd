class_name SelectionUtil
extends RefCounted
## World position of any selectable item (null if it has none).

static func position_of(item: Object) -> Variant:
	if item is CheckpointData: return item.position
	if item is OpponentData: return item.position
	if item is PropData: return item.position
	if item is PowerUpData: return item.position
	if item is PropSplineData and not item.points.is_empty(): return item.points[0].position
	if item is ControlledTrain: return item.position
	if item is ControlledAmbient: return item.position
	if item is IntersectionData: return item.position
	if item is AibRoad: return item.effective_position()
	if item is RaceData: return item.player_position
	if item is TriggerData and item.kind == TriggerData.Kind.LINE:
		return (item.line_a + item.line_b) * 0.5
	if item is ShortcutData and not item.nodes.is_empty():
		return item.nodes[0].position
	if item is RouteWaypoint:
		return item.world_position()
	if item is RouteEdge:
		var a: Variant = item.from.world_position() if item.from != null else null
		var b: Variant = item.to.world_position() if item.to != null else null
		if a != null and b != null:
			return (a + b) * 0.5
		return a if a != null else b
	return null

static func label_of(item: Object) -> String:
	if item is CheckpointData: return "Checkpoint %d" % Editor.race.checkpoints.find(item)
	if item is OpponentData: return "Opponent %d (%s)" % [Editor.race.opponents.find(item), item.car_type]
	if item is PropData: return "Prop %d (%s)" % [Editor.race.props.find(item), item.type_name]
	if item is PowerUpData: return "Power-up %d (%s)" % [Editor.race.power_ups.find(item), item.types_summary()]
	if item is PropSplineData: return "Prop spline %d (%s, %d points)" % [Editor.race.prop_splines.find(item), item.type_name, item.points.size()]
	if item is ControlledTrain: return "Tram %d (speed %.1f)" % [Editor.race.trains.find(item), item.speed]
	if item is ControlledAmbient: return "Ambient %d (%s, %d nodes)" % [Editor.race.ambients.find(item), item.vehicle, item.nodes.size()]
	if item is IntersectionData: return "Road override %d" % item.id
	if item is AibRoad: return "Road %d  %s" % [item.index, item.name]
	if item is RaceData: return "Player start"
	if item is TriggerData:
		if item.kind == TriggerData.Kind.TIMER:
			return "Timer trigger %d" % Editor.race.timer_triggers.find(item)
		return "Trigger %d" % Editor.race.triggers.find(item)
	if item is ShortcutData: return "Shortcut %d" % Editor.race.shortcuts.find(item)
	if item is RouteWaypoint:
		var o := Editor.route_owner(item)
		return "Waypoint %d (road #%d)%s" % [RouteView.waypoints(o).find(item) if o != null else -1, item.road_id,
			"  [all]" if o != null and RouteView.is_shared(o) else ""]
	if item is RouteEdge:
		var o2 := Editor.route_owner(item)
		if o2 == null:
			return "Route edge"
		var fi := RouteView.waypoint_index(o2, item.from)
		var ti := RouteView.waypoint_index(o2, item.to)
		return "Edge %s -> %s  p=%.2f" % ["start" if fi < 0 else "wp%d" % fi, "end" if ti < 0 else "wp%d" % ti, item.probability]
	return str(item)
