shader_type canvas_item;
render_mode blend_add;

// Thin horizontal ribbons of warm light, like distant temple glow carried by
// the mist. The layer sits just in front of the mid mountain plate, so the
// light visibly crosses the nearer peaks while remaining behind the player and
// HUD. Alpha is kept low so it accents the picture instead of veiling it.

uniform vec2 size_world = vec2(1280.0, 720.0);
uniform vec2 scroll = vec2(0.0);
uniform float phase = 0.0;
uniform vec4 color_a : source_color = vec4(1.0, 0.61, 0.23, 1.0);
uniform vec4 color_b : source_color = vec4(1.0, 0.87, 0.55, 1.0);
uniform float alpha_scale = 0.13;
uniform float band_center = 0.57;
uniform float band_height = 0.16;
uniform float scale = 0.0015;
uniform float speed = 0.030;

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
	for (int i = 0; i < 2; i++) {
		value += amplitude * value_noise(p);
		p = p * 2.11 + vec2(7.7, 19.3);
		amplitude *= 0.5;
	}
	return value;
}

// Rasterize only the nonzero vertical band, retaining the original UV space.
void vertex() {
	float band_y = mix(max(0.0, band_center - band_height), min(1.0, band_center + max(band_height, 0.105 + band_height * 0.62)), UV.y);
	VERTEX.y += (band_y - UV.y) * size_world.y;
	UV.y = band_y;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * size_world + scroll;
	p *= scale;
	p.x += phase * speed;
	p.y += phase * speed * 0.06;
	float n = fbm(vec2(p.x * 0.38, p.y * 4.2));
	float ribbon = smoothstep(0.52, 0.67, n) * (1.0 - smoothstep(0.72, 0.90, n));
	// Two parallel bands read as separate light sheets at different heights.
	float band_main = 1.0 - smoothstep(0.0, band_height, abs(UV.y - band_center));
	float band_low = 1.0 - smoothstep(0.0, band_height * 0.62, abs(UV.y - band_center - 0.105));
	float band = max(band_main, band_low * 0.55);
	float alpha = ribbon * band * alpha_scale;
	vec3 col = mix(color_a.rgb, color_b.rgb, smoothstep(0.48, 0.84, n));
	// A faint moving highlight on the crest of the brightest ribbon.
	col += color_b.rgb * smoothstep(0.66, 0.78, n) * 0.18;
	COLOR = vec4(col, alpha);
}
