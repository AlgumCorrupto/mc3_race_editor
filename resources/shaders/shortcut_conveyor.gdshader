shader_type spatial;
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never;
// Conveyor-belt arrows along an AI route edge that follows a Shortcut (ShortcutConveyor).
// One MultiMesh instance per arrow. Each instance sits at the START of its edge, with its local -Z
// pointing at the END of the edge (the arrow texture points "up" = -Z), and is slid along that axis here:
//   INSTANCE_CUSTOM.x  length of the edge in world units
//   INSTANCE_CUSTOM.y  phase 0..1 (instances of one edge are spread evenly, so they never bunch up)
//   COLOR              the edge colour (alpha = how strong the edge is drawn)
// The arrow fades in right after the start and out right before the end of the edge.

uniform sampler2D arrow_tex : source_color, filter_linear, repeat_disable;
uniform float speed = 14.0;     // world units per second
uniform float fade_length = 6.0; // world units over which an arrow fades in / out at the ends
uniform float opacity : hint_range(0.0, 1.0) = 1.0; // overall opacity of the arrows
uniform float min_alpha : hint_range(0.0, 1.0) = 0.85; // dim routes (colour alpha 0.45) are drawn at least this strong
uniform float tail_power : hint_range(0.1, 1.0) = 0.45; // < 1 brightens the texture's fade-out towards the tail (1 = as in the svg)

varying float v_fade;

void vertex() {
	float len = max(INSTANCE_CUSTOM.x, 0.001);
	float d = fract(INSTANCE_CUSTOM.y + TIME * speed / len) * len;
	VERTEX.z -= d;
	float f = max(min(fade_length, len * 0.5), 0.001);
	v_fade = smoothstep(0.0, f, d) * (1.0 - smoothstep(len - f, len, d));
}

void fragment() {
	vec4 t = texture(arrow_tex, UV);
	ALBEDO = COLOR.rgb * t.rgb;
	ALPHA = max(COLOR.a, min_alpha) * pow(t.a, tail_power) * v_fade * opacity;
}
