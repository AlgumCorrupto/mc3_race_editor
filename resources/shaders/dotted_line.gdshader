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
//
// Each dot is drawn smaller than its tile (dot_scale) to leave room for a dark OUTLINE, so the dots
// stay readable on surfaces of a similar colour.

uniform sampler2D line_tex : source_color, filter_linear, repeat_enable;
uniform float period = 5.6;   // world units per dot (2 x DottedPath.WIDTH)
uniform float speed = 6.0;    // world units per second
uniform float opacity : hint_range(0.0, 1.0) = 0.95;
uniform float dot_scale : hint_range(0.3, 1.0) = 0.75; // size of the dot inside its tile
uniform float outline_width : hint_range(0.0, 0.2) = 0.13; // outline thickness, as a fraction of the tile width
uniform vec4 outline_color : source_color = vec4(0.02, 0.02, 0.05, 0.95);

// Alpha of the dot texture at tile coordinate `tc`; 0 outside the tile. The sampler repeats, so without
// this mask the samples that fall past one edge of the tile (the dot is drawn smaller than its tile)
// would wrap round and show a sliver of the dot on the opposite side.
float dot_a(vec2 tc) {
	float inside = step(0.0, tc.x) * step(tc.x, 1.0) * step(0.0, tc.y) * step(tc.y, 1.0);
	return textureLod(line_tex, clamp(tc, vec2(0.0), vec2(1.0)), 0.0).a * inside;
}

void fragment() {
	// scroll, keep only the position inside the tile (so scaling the dot never changes the period)
	float vy = fract((UV.y - TIME * speed) / period);
	vec2 tc = (vec2(UV.x, vy) - vec2(0.5)) / dot_scale + vec2(0.5);
	float fill_a = dot_a(tc);
	float ring_a = 0.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		// the tile is twice as long as it is wide (128 x 256), so the same texel offset is half of it in y
		ring_a = max(ring_a, dot_a(tc + vec2(cos(a), sin(a) * 0.5) * outline_width));
	}
	float af = fill_a * COLOR.a * opacity;
	float ao = ring_a * outline_color.a * COLOR.a * opacity;
	float total = af + ao * (1.0 - af);
	vec3 rgb = (COLOR.rgb * af + outline_color.rgb * ao * (1.0 - af)) / max(total, 0.00001);
	ALBEDO = rgb;
	ALPHA = total;
}
