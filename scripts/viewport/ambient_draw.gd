class_name AmbientDraw
extends RefCounted
## How a controlled ambient's vehicle is drawn: the real `va_*` geometry of the city's traffic pack when it is loaded
## (VaLibrary / VaPack), else a plain box. Shared by RaceRenderer (the ambients of the
## race) and the Scripted Events tool (the one being placed), so both look the same.

const PLACEHOLDER_SIZE := Vector3(1.9, 1.5, 4.5)

static var _mats: Dictionary = {} ## "<colour>|<kind>|<alpha>" -> StandardMaterial3D

## The vehicle's model, or null (no pack loaded / the pack has no geometry for it).
static func model(vehicle: String) -> VaPack.Model:
	var loose := VaLoose.model(vehicle, VaLibrary.wheel_mode != VaPack.Wheels.NONE)
	if loose != null:
		return loose
	var p := VaLibrary.pack_for(Editor.race.info.city)
	return p.model(vehicle, VaLibrary.wheel_mode) if p != null else null

## Turn (degrees) that puts the model's front on +Z: loose folders are already fixed, packs use VaLibrary.yaw_deg.
static func _fix_deg(m: VaPack.Model) -> float:
	return 0.0 if m.is_loose else VaLibrary.yaw_deg

## "" when `vehicle` has a model, else a short reason it is drawn as a box (the full story is `model_tip`).
static func model_note(vehicle: String) -> String:
	return "" if model(vehicle) != null else "drawn as a box: no model found"

static func model_tip(vehicle: String) -> String:
	if model(vehicle) != null:
		return ""
	var why := VaLibrary.status
	if VaLoose.last_error != "":
		why = "Loose folder: %s\n%s" % [VaLoose.last_error, why]
	if why == "":
		why = "Not in <game path>/assets/vehicle/%s/ and not in a <city>_traffic.pck." % vehicle
	return "%s has no model, so it is drawn as a box.\n%s\nSet the game path in Options > Settings, or use Load .pck...." % [vehicle, why]

## Names the model pickers offer: the pack's vehicles, the ones the race already uses, and the common ones.
static func vehicle_names() -> PackedStringArray:
	var out := PackedStringArray()
	out.append_array(VaLoose.vehicle_names())
	var p := VaLibrary.pack_for(Editor.race.info.city)
	if p != null:
		for n in p.vehicle_names():
			if not out.has(n):
				out.append(n)
	for a in Editor.race.ambients:
		if not out.has(a.vehicle):
			out.append(a.vehicle)
	if p == null and VaLoose.vehicle_names().is_empty():
		for n in ControlledAmbient.COMMON_MODELS:
			if not out.has(n):
				out.append(n)
	out.sort()
	return out

## The vehicle's box in the heading frame (+Z = the way it faces), its bottom on y = 0: click target and size.
static func local_box(vehicle: String) -> AABB:
	var m := model(vehicle)
	if m != null:
		var fix := Basis(Vector3.UP, deg_to_rad(_fix_deg(m)))
		var b := Transform3D(fix, Vector3.ZERO) * m.bounds
		return AABB(Vector3(b.position.x, 0.0, b.position.z), b.size)
	return AABB(Vector3(-PLACEHOLDER_SIZE.x * 0.5, 0.0, -PLACEHOLDER_SIZE.z * 0.5), PLACEHOLDER_SIZE)

## Where the mesh goes: turned to `yaw` (radians around +Y, atan2(x, z)), its lowest point on `pos`.
static func transform_for(vehicle: String, pos: Vector3, yaw: float) -> Transform3D:
	var heading := Basis(Vector3.UP, yaw)
	var lift := PLACEHOLDER_SIZE.y * 0.5
	var m := model(vehicle)
	var fix := Basis(Vector3.UP, deg_to_rad(VaLibrary.yaw_deg))
	if m != null:
		fix = Basis(Vector3.UP, deg_to_rad(_fix_deg(m)))
		lift = -m.bounds.position.y
	return Transform3D(heading * fix, pos + Vector3.UP * lift)

## A mesh instance of the vehicle in one colour (wheels darker). `alpha` < 1 = translucent (previews).
static func make_instance(vehicle: String, color: Color, alpha: float = 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := model(vehicle)
	if m != null:
		mi.mesh = m.mesh
		for s in mini(m.kinds.size(), m.mesh.get_surface_count()):
			mi.set_surface_override_material(s, _material(color, m.kinds[s], alpha))
	else:
		var box := BoxMesh.new()
		box.size = PLACEHOLDER_SIZE
		mi.mesh = box
		mi.material_override = _material(color, "placeholder", alpha)
	return mi

static func _material(color: Color, kind: String, alpha: float) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [color.to_html(false), kind, alpha]
	if _mats.has(key):
		return _mats[key]
	var c := color
	match kind:
		"wheel":
			c = Color(0.10, 0.10, 0.11)
		"part":
			c = Color(0.45, 0.45, 0.48)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(c.r, c.g, c.b, alpha)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED # the strip winding of the packs is not trusted
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = mat
	return mat
