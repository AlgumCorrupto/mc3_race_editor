shader_type spatial;
render_mode unshaded, cull_disabled;
// Bound geometry (collision / road meshes): vertex-coloured, flat-lit by the sun, with a
// bluish tone in the shade instead of plain darkening.
//
// Mesh attributes:
//   COLOR   surface colour (material colour of the polygon)
//   NORMAL  face normal
//
// The lighting is computed here (unshaded) so the tone of the shade is fully controlled:
// shade colour = surface colour * shadow_color, lit colour = surface colour * light_color.
// Everything below is a multiplier on the vertex colour, so 1.0 = the colour as it is stored.

uniform vec3 light_dir = vec3(0.4, 0.75, 0.52);    // world space, pointing TOWARDS the sun (set by BoundRenderer)
uniform vec3 light_color = vec3(1.0, 0.98, 0.93);  // multiplier on sunlit faces (slightly warm)
uniform vec3 shadow_color = vec3(0.30, 0.38, 0.68); // multiplier on faces turned away from the sun (blue)
uniform float light_strength : hint_range(0.0, 2.0) = 1.0;
uniform float shadow_start : hint_range(-1.0, 1.0) = -0.05; // N.L where the blue begins to fade into light
uniform float shadow_end : hint_range(-1.0, 1.0) = 0.45;    // N.L from which a face is fully lit
uniform vec4 tint : source_color = vec4(1.0);               // extra overall tint, rgb only (roads use a slight cyan)

void fragment() {
	vec3 n = normalize(NORMAL);
	if (!FRONT_FACING) {
		n = -n; // double-sided: light the side that is being looked at
	}
	vec3 l = normalize((VIEW_MATRIX * vec4(light_dir, 0.0)).xyz);
	float t = smoothstep(shadow_start, shadow_end, dot(n, l));
	vec3 shade = mix(shadow_color, light_color * light_strength, t);
	ALBEDO = COLOR.rgb * tint.rgb * shade;
	// Do NOT write ALPHA here: that moves the material into the transparent pass (no depth
	// writes, per-object sorting) and breaks the depth ordering of these opaque meshes.
}
