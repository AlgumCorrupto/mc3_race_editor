shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Conveyor-belt arrows along an AI route edge that follows a Shortcut (ShortcutConveyor).
// One MultiMesh instance per arrow. Each instance sits at the START of its edge, with its local -Z
// pointing at the END of the edge (the arrow texture points "up" = -Z), and is slid along that axis here:
//   INSTANCE_CUSTOM.x  length of the edge in world units
//   INSTANCE_CUSTOM.y  phase 0..1 (instances of one edge are spread evenly, so they never bunch up)
//   COLOR              the edge colour (alpha = how strong the edge is drawn)
// The arrow fades in right after the start and out right before the end of the edge.
//
// The arrow is drawn a bit smaller than its quad (arrow_scale) so there is room for a dark OUTLINE
// around it: the coloured fill alone vanishes on surfaces of a similar colour, the outline keeps the
// arrow readable on both light and dark ground.

uniform sampler2D arrow_tex : source_color, filter_linear, repeat_disable;
uniform float speed = 14.0;     // world units per second
uniform float fade_length = 6.0; // world units over which an arrow fades in / out at the ends
uniform float opacity : hint_range(0.0, 1.0) = 1.0; // overall opacity of the arrows
uniform float min_alpha : hint_range(0.0, 1.0) = 0.85; // dim routes (colour alpha 0.45) are drawn at least this strong
uniform float tail_power : hint_range(0.1, 1.0) = 0.45; // < 1 brightens the texture's fade-out towards the tail (1 = as in the svg)
uniform float arrow_scale : hint_range(0.3, 1.0) = 0.8; // size of the arrow inside its quad (the rest is the outline's room)
uniform float outline_width : hint_range(0.0, 0.2) = 0.07; // outline thickness, as a fraction of the quad
uniform vec4 outline_color : source_color = vec4(0.02, 0.02, 0.05, 0.95);

varying float v_fade;

void vertex() {
	float len = max(INSTANCE_CUSTOM.x, 0.001);
	float d = fract(INSTANCE_CUSTOM.y + TIME * speed / len) * len;
	VERTEX.z -= d;
	float f = max(min(fade_length, len * 0.5), 0.001);
	v_fade = smoothstep(0.0, f, d) * (1.0 - smoothstep(len - f, len, d));
}

// Alpha of the arrow texture at `uv`; 0 outside the quad (no clamped-edge smearing).
float arrow_a(vec2 uv) {
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	return textureLod(arrow_tex, clamp(uv, vec2(0.0), vec2(1.0)), 0.0).a * inside;
}

void fragment() {
	vec2 uv = (UV - vec2(0.5)) / arrow_scale + vec2(0.5);
	float fill_a = pow(arrow_a(uv), tail_power);
	float ring_a = 0.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		ring_a = max(ring_a, arrow_a(uv + vec2(cos(a), sin(a)) * outline_width));
	}
	float base = max(COLOR.a, min_alpha) * v_fade * opacity;
	float af = fill_a * base;
	float ao = ring_a * outline_color.a * base;
	float total = af + ao * (1.0 - af);
	vec3 rgb = (COLOR.rgb * af + outline_color.rgb * ao * (1.0 - af)) / max(total, 0.00001);
	ALBEDO = rgb;
	ALPHA = total;
}
