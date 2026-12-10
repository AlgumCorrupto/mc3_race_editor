shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
// Soft transparency of the city map: decals and glowing hdr surfaces (spotlight beams, glowing pictures on black).
// See city_map_common.gdshaderinc.
#include "res://resources/shaders/city_map_common.gdshaderinc"

void fragment() {
	vec4 c = city_shade(UV, COLOR);
	ALBEDO = c.rgb;
	if (alpha_mode == 1) {
		// a picture on a black background: alpha from luminance (of the display colour, like the importer)
		float lum = dot(pow(texture(tex0, UV).rgb, vec3(1.0 / 2.2)), vec3(0.299, 0.587, 0.114));
		ALPHA = clamp(lum * 1.6, 0.0, 1.0);
	} else {
		ALPHA = c.a;
	}
}
