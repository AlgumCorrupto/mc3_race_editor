shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Power-up beam (paint races): a cylinder around the pickup, opaque at its base and fading to nothing at its top.
// Mesh attributes (GizmoDraw.beam_faces):
//   COLOR  the pickup colour (purple); its alpha scales the whole beam
//   UV     x = angle around the cylinder (0..1), y = height (0 base .. 1 top)
//   UV2    x = 0 for the wall, 1 for the bottom disc

uniform float falloff = 1.0;      // 1 = linear fade from base to top; >1 fades out quicker near the base
uniform float base_opacity = 1.0; // opacity at the base (the bottom disc is always this opaque)

void fragment() {
	float t = clamp(UV.y, 0.0, 1.0);
	float a = base_opacity;
	if (UV2.x < 0.5) {
		a *= pow(1.0 - t, falloff); // wall: opaque at the base, transparent at the top
	}
	ALBEDO = COLOR.rgb;
	ALPHA = clamp(a * COLOR.a, 0.0, 1.0);
}
