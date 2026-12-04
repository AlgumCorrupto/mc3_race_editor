shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Thick outlined line segments for the gizmos (see scripts/viewport/stroke.gd), replacing 1 px PRIMITIVE_LINES.
// Every segment is a quad of 4 vertices. Per vertex (written by Stroke.segment):
//   VERTEX  the vertex's own end of the segment
//   UV      (other end - own end).xy
//   UV2.x   (other end - own end).z
//   UV2.y   +-1 for end A, +-2 for end B (the sign is the side of the quad)
//   COLOR   line colour (alpha = how strong it is)
// The quad is widened in SCREEN space, so the line keeps the same width in pixels at any distance: a
// coloured core of `width_px` plus a dark outline of `outline_px` on each side, round ends, anti-aliased.
// The core's colour alone vanishes on ground of a similar colour; the outline keeps it readable.

uniform float width_px = 3.0;    // thickness of the coloured core, in pixels
uniform float outline_px = 1.5;  // thickness of the dark outline on each side, in pixels
uniform float min_alpha : hint_range(0.0, 1.0) = 0.8; // faint lines (colour alpha < this) are drawn at least this strong
uniform vec4 outline_color : source_color = vec4(0.02, 0.02, 0.05, 0.95);
uniform float near_eps = 0.01;   // clip-space w below which an end is behind the camera

varying vec4 v_attr; // (across, along, length, 1) * w: perspective-corrected by hand so pixel distances stay linear on screen

void vertex() {
	vec3 p = VERTEX;
	vec3 q = p + vec3(UV, UV2.x);
	float side = sign(UV2.y);
	bool is_b = abs(UV2.y) > 1.5;
	mat4 mvp = PROJECTION_MATRIX * MODELVIEW_MATRIX;
	vec4 cp = mvp * vec4(p, 1.0);
	vec4 cq = mvp * vec4(q, 1.0);
	if (cp.w < near_eps && cq.w < near_eps) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0); // wholly behind the camera: outside the clip volume
		v_attr = vec4(0.0, 0.0, 0.0, 1.0);
	} else {
		// cut the end that is behind the camera off at the near plane
		if (cp.w < near_eps) {
			cp = mix(cp, cq, (near_eps - cp.w) / (cq.w - cp.w));
		}
		if (cq.w < near_eps) {
			cq = mix(cq, cp, (near_eps - cq.w) / (cp.w - cq.w));
		}
		vec2 half_vp = VIEWPORT_SIZE * 0.5;
		vec2 sp = cp.xy / cp.w * half_vp;
		vec2 sq = cq.xy / cq.w * half_vp;
		vec2 d = sq - sp;
		float len = length(d);
		vec2 dir = len > 0.0001 ? d / len : vec2(1.0, 0.0);
		if (is_b) {
			dir = -dir; // both ends of a segment must agree on one direction: A -> B
		}
		vec2 nrm = vec2(-dir.y, dir.x);
		float half_w = width_px * 0.5 + outline_px + 1.0; // +1 px: room for the anti-aliasing
		float e = is_b ? 1.0 : -1.0; // the round cap sticks out past its own end
		vec2 off = nrm * side * half_w + dir * e * half_w;
		POSITION = vec4(cp.xy + off / half_vp * cp.w, cp.z, cp.w);
		float along = is_b ? len + half_w : -half_w;
		v_attr = vec4(side * half_w, along, len, 1.0) * cp.w;
	}
}

void fragment() {
	vec3 a = v_attr.xyz / v_attr.w;
	float outside = max(max(-a.y, a.y - a.z), 0.0); // distance past the ends (round caps)
	float dist = length(vec2(outside, a.x));
	float hw = width_px * 0.5;
	float fill = 1.0 - smoothstep(hw - 0.5, hw + 0.5, dist);
	float ring = 1.0 - smoothstep(hw + outline_px - 0.5, hw + outline_px + 0.5, dist);
	float ca = max(COLOR.a, min_alpha);
	float af = fill * ca;
	float ao = ring * (1.0 - fill) * outline_color.a * ca;
	float total = af + ao * (1.0 - af);
	if (total < 0.003) {
		discard;
	}
	ALBEDO = (COLOR.rgb * af + outline_color.rgb * ao * (1.0 - af)) / max(total, 0.00001);
	ALPHA = total;
}
