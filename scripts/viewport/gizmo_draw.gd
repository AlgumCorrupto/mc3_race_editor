class_name GizmoDraw
extends RefCounted
## Drawing helpers for gizmos. Filled shapes append triangles (for a translucent
## material with vertex colours); `line` adds to an ImmediateMesh that is inside a
## PRIMITIVE_LINES surface.

static func line(m: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	m.surface_set_color(c)
	m.surface_add_vertex(a)
	m.surface_set_color(c)
	m.surface_add_vertex(b)

static func _tri(pos: PackedVector3Array, col: PackedColorArray, a: Vector3, b: Vector3, c_: Vector3, c: Color) -> void:
	pos.append(a)
	pos.append(b)
	pos.append(c_)
	col.append(c)
	col.append(c)
	col.append(c)

## Flat filled circle (fan) in the horizontal plane at `center`.
static func disc_faces(pos: PackedVector3Array, col: PackedColorArray, center: Vector3, r: float, c: Color, seg: int = 40) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		_tri(pos, col, center, center + Vector3(cos(a0) * r, 0, sin(a0) * r), center + Vector3(cos(a1) * r, 0, sin(a1) * r), c)

## Filled vertical cylinder: side wall plus top and bottom caps (caps a little fainter).
static func cylinder_faces(pos: PackedVector3Array, col: PackedColorArray, base: Vector3, r: float, h: float, c: Color, seg: int = 40) -> void:
	var top := base + Vector3.UP * h
	var cap := Color(c, c.a * 0.7)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var d1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		_tri(pos, col, base + d0, base + d1, top + d1, c)
		_tri(pos, col, base + d0, top + d1, top + d0, c)
		_tri(pos, col, top, top + d0, top + d1, cap)
		_tri(pos, col, base, base + d1, base + d0, cap)

static func _beam_vert(pos: PackedVector3Array, col: PackedColorArray, uv: PackedVector2Array, uv2: PackedVector2Array,
		p: Vector3, c: Color, u: float, v: float, kind: float) -> void:
	pos.append(p)
	col.append(c)
	uv.append(Vector2(u, v))
	uv2.append(Vector2(kind, 0.0))

## Checkpoint cylinder for resources/shaders/checkpoint_cylinder.gdshader: the side wall and
## the bottom disc (no top cap: the beam fades out there). Besides position/colour it fills
## `uv` = (angle 0..1, height 0 at the base .. 1 at the top) and `uv2.x` = 0 wall / 1 bottom disc.
static func beam_faces(pos: PackedVector3Array, col: PackedColorArray, uv: PackedVector2Array, uv2: PackedVector2Array,
		base: Vector3, r: float, h: float, c: Color, seg: int = 40) -> void:
	var top := base + Vector3.UP * h
	for i in seg:
		var u0 := float(i) / seg
		var u1 := float(i + 1) / seg
		var d0 := Vector3(cos(TAU * u0) * r, 0, sin(TAU * u0) * r)
		var d1 := Vector3(cos(TAU * u1) * r, 0, sin(TAU * u1) * r)
		# wall: two triangles
		_beam_vert(pos, col, uv, uv2, base + d0, c, u0, 0.0, 0.0)
		_beam_vert(pos, col, uv, uv2, base + d1, c, u1, 0.0, 0.0)
		_beam_vert(pos, col, uv, uv2, top + d1, c, u1, 1.0, 0.0)
		_beam_vert(pos, col, uv, uv2, base + d0, c, u0, 0.0, 0.0)
		_beam_vert(pos, col, uv, uv2, top + d1, c, u1, 1.0, 0.0)
		_beam_vert(pos, col, uv, uv2, top + d0, c, u0, 1.0, 0.0)
		# bottom disc
		_beam_vert(pos, col, uv, uv2, base, c, 0.5, 0.0, 1.0)
		_beam_vert(pos, col, uv, uv2, base + d1, c, u1, 0.0, 1.0)
		_beam_vert(pos, col, uv, uv2, base + d0, c, u0, 0.0, 1.0)

## Vertical plane on the segment a -> b, `h` tall, for resources/shaders/trigger_line.gdshader.
## uv = (0 at `a` .. 1 at `b`, 0 at the bottom .. 1 at the top); uv2 = (length, height) in world units.
static func trigger_plane_faces(pos: PackedVector3Array, col: PackedColorArray, uv: PackedVector2Array, uv2: PackedVector2Array,
		a: Vector3, b: Vector3, h: float, c: Color) -> void:
	var up := Vector3.UP * h
	var size := Vector2(a.distance_to(b), h)
	var quad := [
		[a, Vector2(0, 0)], [b, Vector2(1, 0)], [b + up, Vector2(1, 1)],
		[a, Vector2(0, 0)], [b + up, Vector2(1, 1)], [a + up, Vector2(0, 1)],
	]
	for q in quad:
		pos.append(q[0])
		col.append(c)
		uv.append(q[1])
		uv2.append(size)

## Vertical ribbon from `base` up by `height` for resources/shaders/checkpoint_beacon.gdshader
## (the shader widens it towards the camera). uv = (side -1/+1, height above `base`).
static func beacon_faces(pos: PackedVector3Array, col: PackedColorArray, uv: PackedVector2Array,
		base: Vector3, height: float, c: Color) -> void:
	var top := base + Vector3.UP * height
	var pts: Array[Vector3] = [base, base, top, base, top, top]
	var uvs: Array[Vector2] = [Vector2(-1, 0), Vector2(1, 0), Vector2(1, height), Vector2(-1, 0), Vector2(1, height), Vector2(-1, height)]
	for i in 6:
		pos.append(pts[i])
		col.append(c)
		uv.append(uvs[i])

## Horizontal circle outline (used by non-checkpoint gizmos).
static func ring(m: ImmediateMesh, center: Vector3, r: float, c: Color, seg: int = 48, lift: float = 0.3) -> void:
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		line(m, center + Vector3(cos(a0) * r, lift, sin(a0) * r), center + Vector3(cos(a1) * r, lift, sin(a1) * r), c)
