shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled;
// The sky dome of the city map (CityFile.sky_mesh, unit radius). It is drawn around the CAMERA, whatever the camera
// does: only the view rotation is applied to the dome, never the view translation, so it neither moves nor scales as the
// camera travels. Its depth is pushed to the far plane (reverse Z: depth ~ 0), so the depth test hides it behind every
// other surface and it never needs to be sorted against the map.

uniform sampler2D tex0 : source_color, filter_linear_mipmap, repeat_enable;
uniform int alpha_mode = 0;      // 0 opaque, 1 blended by the texture's alpha (clouds)
uniform float radius = 1000.0;   // only has to lie between the camera's near and far planes

void vertex() {
	vec4 p = PROJECTION_MATRIX * vec4(mat3(VIEW_MATRIX) * (VERTEX * radius), 1.0);
	POSITION = vec4(p.xy, p.w * 1e-7, p.w);
}

void fragment() {
	vec4 t = texture(tex0, UV);
	ALBEDO = t.rgb;
	ALPHA = alpha_mode == 1 ? t.a : 1.0;
}
