shader_type spatial;
render_mode unshaded, cull_disabled;
// Opaque and cut-out surfaces of the city map (walls, roads, ground, foliage, window walls, window interiors, hdr
// surfaces that glow without transparency). See city_map_common.gdshaderinc. PS2 geometry is often single-sided, hence
// cull_disabled.
#include "res://resources/shaders/city_map_common.gdshaderinc"

void fragment() {
	vec4 c = city_shade(UV, COLOR);
	ALBEDO = c.rgb;
	float a = 1.0;
	if (alpha_mode == 1) {
		a = c.a;
	} else if (alpha_mode == 2) {
		a = 1.0 - c.a; // window shader wall: alpha is 1 in the glass
	}
	ALPHA = a;
	// Scissor keeps the material in the opaque pass (depth writes, no sorting); opaque materials have a = 1.
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
