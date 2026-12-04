shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Far-away checkpoint beacon: a vertical ribbon that starts at the top of the checkpoint's
// cylinder and rises (practically) forever. Mesh attributes (GizmoDraw.beacon_faces):
//   VERTEX  centre line of the ribbon (world space)
//   COLOR   colour (alpha = maximum opacity)
//   UV      x = side (-1 / +1), y = height above the beacon's start in world units
// The ribbon always faces the camera and keeps a constant on-screen width.
// Opacity: 0 at its start, full `rise_height` units above it; the whole beacon fades in
// with the camera's HORIZONTAL distance to the checkpoint (invisible when close, full when far).
// Height is ignored on purpose, so raising the camera doesn't make the beacon appear/disappear.

uniform float rise_height = 50.0;      // world units above the start where it is fully opaque
uniform float fade_in_start = 100.0;   // horizontal camera distance where the beacon starts to appear
uniform float fade_in_end = 300.0;     // horizontal camera distance where it is fully visible
uniform float min_half_width = 1.0;    // world units: never thinner than this
uniform float screen_half_width = 0.003; // on-screen half width as a fraction of the distance to the camera
uniform float edge_softness = 0.6;     // 0 = hard edges, 1 = fades from the centre line outwards

varying float v_fade;

void vertex() {
	vec3 centre = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 start = centre - vec3(0.0, UV.y, 0.0);
	v_fade = smoothstep(fade_in_start, fade_in_end, distance(CAMERA_POSITION_WORLD.xz, start.xz));
	float half_w = max(min_half_width, distance(CAMERA_POSITION_WORLD, centre) * screen_half_width);
	vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
	vec3 world = centre + right * UV.x * half_w;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	float rise = smoothstep(0.0, rise_height, UV.y);
	float edge = 1.0 - smoothstep(1.0 - edge_softness, 1.0, abs(UV.x));
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * rise * v_fade * edge;
}
