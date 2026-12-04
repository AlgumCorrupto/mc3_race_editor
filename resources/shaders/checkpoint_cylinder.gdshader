shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Checkpoint beam. Mesh attributes (GizmoDraw.beam_faces):
//   COLOR  role colour; its alpha is the intensity (selected checkpoints are brighter)
//   UV     x = angle around the cylinder (0..1), y = height (0 base .. 1 top)
//   UV2    x = 0 for the wall, 1 for the bottom disc
// Opacity: fully opaque at the base, falling off with height, with animated Perlin noise
// added to the falloff so the beam looks like it is flowing upwards.

uniform float intensity_scale = 2.2;   // COLOR.a * this = opacity of the wall's body
uniform float height_falloff = 1.4;    // >1: fades out quicker near the base
uniform float bottom_band = 0.03;      // height fraction at the base that is fully opaque
uniform float top_fade = 0.12;         // height fraction at the top that fades to nothing
uniform float noise_strength = 0.35;   // how much the noise adds to / removes from the opacity
uniform float noise_scale = 0.09;      // noise cells per world unit (horizontal)
uniform float noise_stretch = 0.3;     // vertical frequency relative to horizontal (<1: tall streaks)
uniform float noise_speed = 0.7;       // noise cells per second, scrolling upwards
uniform float floor_gain = 1.6;        // COLOR.a * this = opacity of the bottom disc (>= 1/COLOR.a: opaque)

varying vec3 wpos;

vec3 hash33(vec3 p) {
	p = mod(p, 289.0);
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)),
			dot(p, vec3(269.5, 183.3, 246.1)),
			dot(p, vec3(113.5, 271.9, 124.6)));
	return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
}

// Classic 3D Perlin gradient noise, roughly in [-1, 1].
float perlin(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float n000 = dot(hash33(i + vec3(0.0, 0.0, 0.0)), f - vec3(0.0, 0.0, 0.0));
	float n100 = dot(hash33(i + vec3(1.0, 0.0, 0.0)), f - vec3(1.0, 0.0, 0.0));
	float n010 = dot(hash33(i + vec3(0.0, 1.0, 0.0)), f - vec3(0.0, 1.0, 0.0));
	float n110 = dot(hash33(i + vec3(1.0, 1.0, 0.0)), f - vec3(1.0, 1.0, 0.0));
	float n001 = dot(hash33(i + vec3(0.0, 0.0, 1.0)), f - vec3(0.0, 0.0, 1.0));
	float n101 = dot(hash33(i + vec3(1.0, 0.0, 1.0)), f - vec3(1.0, 0.0, 1.0));
	float n011 = dot(hash33(i + vec3(0.0, 1.0, 1.0)), f - vec3(0.0, 1.0, 1.0));
	float n111 = dot(hash33(i + vec3(1.0, 1.0, 1.0)), f - vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
			mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = clamp(UV.y, 0.0, 1.0);
	vec3 np = vec3(wpos.x * noise_scale, wpos.y * noise_scale * noise_stretch - TIME * noise_speed, wpos.z * noise_scale);
	float n = clamp(perlin(np) * 1.4, -1.0, 1.0); // Perlin rarely reaches +-1: stretch it a bit

	float alpha;
	if (UV2.x > 0.5) {
		// Bottom disc: a translucent floor, with a little noise.
		alpha = clamp(COLOR.a * floor_gain + n * 0.08, 0.0, 1.0);
	} else {
		float body = clamp(COLOR.a * intensity_scale, 0.0, 1.0);
		float profile = pow(1.0 - t, height_falloff);          // 1 at the base -> 0 at the top
		alpha = clamp(profile + n * noise_strength, 0.0, 1.0) * body;
		alpha *= 1.0 - smoothstep(1.0 - top_fade, 1.0, t);     // no hard edge at the top
		float bottom = 1.0 - smoothstep(0.0, bottom_band, t);  // opaque base, no noise
		alpha = max(alpha, bottom);
	}
	ALBEDO = COLOR.rgb * (0.85 + 0.3 * (n * 0.5 + 0.5));
	ALPHA = alpha;
}
