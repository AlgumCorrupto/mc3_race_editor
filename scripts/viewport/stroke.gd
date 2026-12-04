class_name Stroke
extends RefCounted
## Thick, outlined lines for the gizmos: replaces the 1 px PRIMITIVE_LINES surfaces, which vanish on
## surfaces of a similar colour. A segment is a quad (4 vertices, 2 triangles) that
## resources/shaders/stroke_line.gdshader widens in screen space, so it keeps the same width in pixels
## at any distance and gets a dark outline.
##
## Usage, where an ImmediateMesh was used with PRIMITIVE_LINES before:
##   var mat := Stroke.make_material(12)           # once; render priority as before
##   Stroke.sync(mat)                              # before drawing: follows Settings.gizmo_depth_test
##   m.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)  # TRIANGLES now
##   Stroke.line(m, a, b, color)                   # as many as needed
##   m.surface_end()
## or, with parallel arrays of segment end points (pairs: 0-1, 2-3, ...) and colours:
##   Stroke.emit(m, pos, col, mat)                 # begin + segments + end
## Width, outline and minimum opacity are uniforms of the shader.
##
## NOT USED at the moment: the gizmos are back to 1 px PRIMITIVE_LINES. The class and
## resources/shaders/stroke_line.gdshader are kept so the thick outlined lines can be switched back on.

const SHADER_PATH := "res://resources/shaders/stroke_line.gdshader"

static var _shader: Shader
static var _shader_no_depth: Shader ## same code with depth_test_disabled (Settings.gizmo_depth_test off)

static func _load() -> void:
	if _shader != null:
		return
	_shader = load(SHADER_PATH)
	_shader_no_depth = Shader.new()
	_shader_no_depth.code = _shader.code.replace("render_mode unshaded,", "render_mode unshaded, depth_test_disabled,")

static func make_material(priority: int) -> ShaderMaterial:
	_load()
	var m := ShaderMaterial.new()
	m.render_priority = priority
	m.shader = _shader
	sync(m)
	return m

## Swaps in the depth-test or the no-depth variant of the shader to match View > Gizmos Respect Depth.
static func sync(m: ShaderMaterial) -> void:
	_load()
	var s := _shader if Settings.gizmo_depth_test else _shader_no_depth
	if m.shader != s:
		m.shader = s

## One line inside an open PRIMITIVE_TRIANGLES surface.
static func line(m: ImmediateMesh, a: Vector3, b: Vector3, c: Color) -> void:
	segment(m, a, b, c, c)

## Same, with a colour per end (the colour is interpolated along the line).
static func segment(m: ImmediateMesh, a: Vector3, b: Vector3, ca: Color, cb: Color) -> void:
	_vertex(m, a, b, -1.0, ca) # A-
	_vertex(m, a, b, 1.0, ca) # A+
	_vertex(m, b, a, -2.0, cb) # B-
	_vertex(m, a, b, 1.0, ca) # A+
	_vertex(m, b, a, 2.0, cb) # B+
	_vertex(m, b, a, -2.0, cb) # B-

## A whole surface from segment end points: pos[0]-pos[1], pos[2]-pos[3], ... coloured by col (per end point).
static func emit(m: ImmediateMesh, pos: PackedVector3Array, col: PackedColorArray, mat: Material) -> void:
	if pos.size() < 2:
		return
	m.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	for i in range(0, pos.size() - 1, 2):
		segment(m, pos[i], pos[i + 1], col[i], col[i + 1])
	m.surface_end()

## One vertex at `p`, the other end of its segment is `other`. `flag`: +-1 = end A, +-2 = end B; the sign is the side.
static func _vertex(m: ImmediateMesh, p: Vector3, other: Vector3, flag: float, c: Color) -> void:
	var d := other - p
	m.surface_set_color(c)
	m.surface_set_uv(Vector2(d.x, d.y))
	m.surface_set_uv2(Vector2(d.z, flag))
	m.surface_add_vertex(p)
