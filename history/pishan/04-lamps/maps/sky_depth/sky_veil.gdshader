shader_type canvas_item;
render_mode blend_mix;

// Slow, high-altitude cloud veil. The quad follows the camera, while the
// shader coordinate stays world-anchored through `scroll` so the haze keeps a
// stable position relative to the painted mountains at every aspect ratio.
// The veil is deliberately confined to the upper sky, behind the far peaks.

uniform vec2 size_world = vec2(1280.0, 720.0);
uniform vec2 scroll = vec2(0.0);
uniform float phase = 0.0;
uniform vec4 color_low : source_color = vec4(0.16, 0.29, 0.53, 1.0);
uniform vec4 color_high : source_color = vec4(0.62, 0.81, 1.0, 1.0);
uniform float alpha_scale = 0.22;
uniform float coverage = 0.64;
uniform float softness = 0.30;
uniform float scale = 0.0014;
uniform float speed = 0.012;
uniform float stretch = 1.7;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.55;
	for (int i = 0; i < 3; i++) {
		value += amplitude * value_noise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		amplitude *= 0.5;
	}
	return value;
}

// Rasterize only the nonzero vertical band, retaining the original UV space.
void vertex() {
	float band_y = mix(0.0, min(1.0, coverage + softness), UV.y);
	VERTEX.y += (band_y - UV.y) * size_world.y;
	UV.y = band_y;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * size_world + scroll;
	p *= scale;
	// Two slow directions: the bank drifts sideways while its fibers crawl a
	// little faster, which reads as depth even on a still-looking sky.
	p.x += phase * speed;
	p.y += phase * speed * 0.32;
	vec2 cloud_p = vec2(p.x * 0.58, p.y * stretch);
	float n = fbm(cloud_p);
	float fine = value_noise(cloud_p * 4.3 + vec2(-phase * speed * 1.6, 3.1));
	float top_fade = smoothstep(0.0, 0.16, UV.y);
	float bottom_fade = 1.0 - smoothstep(coverage, coverage + softness, UV.y);
	float band = top_fade * bottom_fade;
	float cloud = smoothstep(0.44, 0.70, n) * band;
	// Thin wind-combed streaks across the bank.
	float streaks = smoothstep(0.58, 0.78, fine) * cloud * 0.35;
	vec3 col = mix(color_low.rgb, color_high.rgb, smoothstep(0.34, 0.84, n));
	col += color_high.rgb * streaks * 0.25;
	COLOR = vec4(col, cloud * alpha_scale + streaks * alpha_scale);
}
