shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Trigger line: a vertical plane standing on the segment line_a -> line_b.
// Mesh attributes (GizmoDraw.trigger_plane_faces):
//   COLOR  line colour; its alpha is the opacity of the fill at the bottom
//   UV     x = 0 at line_a .. 1 at line_b, y = 0 at the bottom .. 1 at the top
//   UV2    (length of the line, height of the plane), in world units, so the stroke has a constant width
// Look: the alpha is 100% at the bottom and 0% at the top, and a "U" stroke runs along the bottom, left
// and right edges (the top edge has none).

uniform float stroke_width = 0.18;   // world units
uniform float stroke_softness = 0.04; // world units: anti-aliased edge of the stroke
uniform float fill_alpha = 0.45;     // multiplies COLOR.a: opacity of the fill at the bottom
uniform float stroke_alpha = 1.0;    // opacity of the stroke at the bottom
uniform float stroke_fade = 1.0;     // 0: the side strokes stay fully opaque to the top, 1: they fade out like the fill
uniform float gradient_power = 1.0;  // >1: the fill fades out quicker near the bottom

void fragment() {
	float len = UV2.x;
	float h = UV2.y;
	float t = clamp(UV.y, 0.0, 1.0);

	// Distance to the three stroked edges, in world units.
	float d_left = UV.x * len;
	float d_right = (1.0 - UV.x) * len;
	float d_bottom = UV.y * h;
	float d = min(d_bottom, min(d_left, d_right));
	float stroke = 1.0 - smoothstep(stroke_width - stroke_softness, stroke_width, d);

	float fade = pow(1.0 - t, gradient_power);               // 1 at the bottom -> 0 at the top
	float fill = fade * fill_alpha * COLOR.a;
	float edge = stroke * stroke_alpha * mix(1.0, fade, stroke_fade);

	ALBEDO = COLOR.rgb;
	ALPHA = clamp(max(fill, edge), 0.0, 1.0);
}
