// Shared by city_map.gdshader (opaque / cut-out) and city_map_blend.gdshader (alpha blended).
// The city map (CityFile / CityMap): PS2 geometry with baked vertex colours, drawn unlit.
//
// Mesh attributes:
//   UV      texture coordinates (12-bit fixed point, can exceed 1 for tiled textures: the samplers repeat)
//   COLOR   baked lighting colour / vcol_scale (halved so values up to 2.0 survive 8-bit colour)
//
// kind:  0 plain   texture * tint * vertex colour
//        1 road    like plain, times (1 - alpha of the detail texture tex1 tiled by detail_scale)
//        2 window  interior seen through a window: texture * tint, self-lit (no baked lighting)
//        3 none    no texture: tint * vertex colour
// This follows the materials of the Blender city importer (Import_City_Blender.py): colours are combined as linear values.

uniform sampler2D tex0 : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex1 : source_color, filter_linear_mipmap, repeat_enable; // road detail
uniform int kind = 0;
uniform int alpha_mode = 0;          // opaque shader: 0 opaque, 1 cut by alpha, 2 cut by inverted alpha; blend shader: 0 alpha, 1 luminance
uniform vec3 tint = vec3(1.0);       // "basecolor" of template shaders / window tint
uniform vec2 detail_scale = vec2(4.0);
uniform float vcol_scale = 2.0;      // undoes the halving of COLOR done when the mesh is built
uniform float vcol_strength : hint_range(0.0, 1.0) = 1.0; // 0 = ignore the baked lighting

// rgb = lit colour, a = the texture's alpha (the shader decides what it means)
vec4 city_shade(vec2 uv, vec4 vertex_color) {
	vec3 vc = mix(vec3(1.0), vertex_color.rgb * vcol_scale, vcol_strength);
	if (kind == 3) {
		return vec4(tint * vc, 1.0);
	}
	vec4 t = texture(tex0, uv);
	if (kind == 2) {
		return vec4(t.rgb * tint, t.a);
	}
	vec3 rgb = t.rgb * tint * vc;
	if (kind == 1) {
		rgb *= 1.0 - texture(tex1, uv * detail_scale).a;
	}
	return vec4(rgb, t.a);
}
