shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Moving dotted line (DottedPath): a flat ribbon along a polyline with the dotted_line.svg tile repeated
// along it, scrolled with TIME so the dots flow from the start of the path to its end.
// Mesh attributes:
//   UV.x   0 / 1 across the ribbon
//   UV.y   distance from the start of the path, in world units (continuous over the joints)
//   COLOR  line colour (alpha = how strong it is)
// One tile is `period` world units long, so tile width : height of the texture should match the
// ribbon's width : period (DottedPath.WIDTH : period) for round dots.

uniform sampler2D line_tex : source_color, filter_linear, repeat_enable;
uniform float period = 4.0;   // world units per dot
uniform float speed = 6.0;    // world units per second
uniform float opacity : hint_range(0.0, 1.0) = 0.9;

void fragment() {
	vec2 uv = vec2(UV.x, (UV.y - TIME * speed) / period);
	vec4 t = texture(line_tex, uv);
	ALBEDO = COLOR.rgb * t.rgb;
	ALPHA = COLOR.a * t.a * opacity;
}
