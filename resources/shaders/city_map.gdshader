shader_type spatial;
render_mode unshaded, cull_disabled;
// The city map (CityFile / CityMap): PS2 geometry with baked vertex colours, so it is drawn unlit.
// PS2 geometry is often single-sided, hence cull_disabled.
//
// Mesh attributes:
//   UV      texture coordinates (12-bit fixed point, can exceed 1 for tiled textures: the samplers repeat)
//   COLOR   baked vertex colour / vcol_scale (halved so values up to 2.0 survive 8-bit colour)
//
// kind:  0 plain   texture * vertex colour, alpha-cut
//        1 tint    like plain, multiplied by the shader's RGBA parameter (tint_rgba)
//        2 window  tex0 = window mask (black glass, transparent around it), tex1 = lit interior seen through it,
//                  tint_rgba = light colour: the lit interior is added on top, so windows glow
//        3 road    tex0 = lane markings (alpha) over a flat dark asphalt colour
//        4 water   flat dark blue
//        5 untextured: grey * vertex colour
// This follows the Blender city importer (mc3_city_importer.py): colours are combined as linear values.

uniform sampler2D tex0 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D tex1 : source_color, filter_nearest_mipmap, repeat_enable;
uniform int kind = 0;
uniform vec4 tint_rgba = vec4(1.0);          // tint: multiplier (rgb) and opacity (a); window: light colour
uniform vec3 base_mul = vec3(1.0);           // extra multiplier (ground tiles with a pale thumbnail are darkened)
uniform bool use_alpha = false;              // cut the texture's alpha (fences, trusses, window frames, ...)
uniform float glow = 2.0;                    // brightness of lit windows
uniform float vcol_scale = 2.0;              // undoes the halving of COLOR done when the mesh is built
uniform float vcol_strength : hint_range(0.0, 1.0) = 1.0; // 0 = ignore the vertex colours
uniform vec3 asphalt = vec3(0.12, 0.12, 0.13);
uniform vec3 water = vec3(0.06, 0.16, 0.26);
uniform vec3 untextured = vec3(0.6, 0.6, 0.6);

void fragment() {
	vec3 vc = mix(vec3(1.0), COLOR.rgb * vcol_scale, vcol_strength);
	vec4 t = texture(tex0, UV);
	vec3 rgb;
	float a = 1.0;

	if (kind == 4) {
		rgb = water;
	} else if (kind == 5) {
		rgb = untextured * vc;
	} else if (kind == 3) {
		rgb = mix(asphalt, t.rgb, t.a) * vc;
	} else {
		rgb = t.rgb * base_mul * vc;
		a = use_alpha ? t.a : 1.0;
		if (kind == 1) {
			rgb *= tint_rgba.rgb;
			a *= tint_rgba.a;
		} else if (kind == 2) {
			rgb += texture(tex1, UV).rgb * tint_rgba.rgb * glow;
		}
	}
	ALBEDO = rgb;
	ALPHA = a;
	// Scissor keeps the material in the opaque pass (depth writes, no sorting); opaque materials have a = 1.
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
