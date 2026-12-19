shader_type canvas_item;
render_mode blend_mix;

// Valley mist between the far and mid mountain plates. It rides just above
// the cloud sea, hides the seam where far peaks meet the valley, and carries
// the local tint of each region. Deliberately soft and low contrast so it
// reads as depth, never as a sheet covering the player or foreground terrain.

uniform vec2 size_world = vec2(1280.0, 720.0);
uniform vec2 scroll = vec2(0.0);
uniform float phase = 0.0;
uniform vec4 color_low : source_color = vec4(0.26, 0.43, 0.68, 1.0);
uniform vec4 color_high : source_color = vec4(0.78, 0.90, 1.0, 1.0);
uniform float alpha_scale = 0.20;
uniform float band_center = 0.62;
uniform float band_height = 0.20;
uniform float scale = 0.0020;
uniform float speed = 0.018;
uniform float stretch = 2.35;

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
		p = p * 2.07 + vec2(11.3, 23.7);
		amplitude *= 0.5;
	}
	return value;
}

// Rasterize only the nonzero vertical band, retaining the original UV space.
void vertex() {
	float band_y = mix(max(0.0, band_center - band_height), min(1.0, band_center + band_height), UV.y);
	VERTEX.y += (band_y - UV.y) * size_world.y;
	UV.y = band_y;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * size_world + scroll;
	p *= scale;
	p.x += phase * speed;
	p.y += sin(phase * 0.14 + UV.x * 2.4) * 0.05;
	vec2 mist_p = vec2(p.x * 0.52, p.y * stretch);
	float n = fbm(mist_p);
	float wisps = smoothstep(0.38, 0.66, n);
	// A second, faster fiber pass makes some strands visibly travel through the
	// slower bank.
	float fibers = smoothstep(0.52, 0.74, value_noise(mist_p * 3.1 + vec2(phase * speed * 2.2, -phase * speed * 0.8)));
	float band = 1.0 - smoothstep(0.0, band_height, abs(UV.y - band_center));
	float alpha = (wisps * 0.82 + fibers * 0.35) * band * alpha_scale;
	vec3 col = mix(color_low.rgb, color_high.rgb, smoothstep(0.32, 0.82, n));
	COLOR = vec4(col, alpha);
}
