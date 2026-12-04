class_name TrainDraw
extends RefCounted
## How a controlled tram is drawn: a plain box (the editor has no tram model). Shared by RaceRenderer (the trams of
## the race) and the Scripted Events tool (the one being placed).

const SIZE := Vector3(3.0, 3.6, 20.0) ## width, height, length (metres): a guess, only for orientation and picking

static var _mats: Dictionary = {} ## "<colour>|<alpha>" -> StandardMaterial3D

## The box in the heading frame (+Z = the way it faces), its bottom on y = 0: click target and size.
static func local_box() -> AABB:
	return AABB(Vector3(-SIZE.x * 0.5, 0.0, -SIZE.z * 0.5), SIZE)

## Where the mesh goes: turned to `yaw` (radians around +Y, atan2(x, z)), its bottom on `pos`.
static func transform_for(pos: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), pos + Vector3.UP * (SIZE.y * 0.5))

## A mesh instance of the tram in one colour. `alpha` < 1 = translucent (previews).
static func make_instance(color: Color, alpha: float = 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := BoxMesh.new()
	box.size = SIZE
	mi.mesh = box
	mi.material_override = _material(color, alpha)
	return mi

static func _material(color: Color, alpha: float) -> StandardMaterial3D:
	var key := "%s|%s" % [color.to_html(false), alpha]
	if _mats.has(key):
		return _mats[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color.r, color.g, color.b, alpha)
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = mat
	return mat
