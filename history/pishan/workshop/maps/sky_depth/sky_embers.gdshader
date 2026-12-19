shader_type canvas_item;
render_mode blend_add;

// Sparse warm gold motes rising through the valley band. This is the local
// flowing light that contrasts with the indigo scenery; it is additive and
// sits just in front of the mid mountain plate but far behind gameplay.

uniform vec2 size_world = vec2(1280.0, 720.0);
uniform vec2 scroll = vec2(0.0);
uniform float phase = 0.0;
uniform float cell_size = 124.0;
uniform vec4 color_a : source_color = vec4(1.0, 0.70, 0.28, 1.0);
uniform vec4 color_b : source_color = vec4(1.0, 0.91, 0.62, 1.0);
uniform float alpha_scale = 0.66;
uniform float band_center = 0.62;
uniform float band_height = 0.30;
uniform float rise_speed = 0.022;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

// Rasterize only the nonzero vertical band, retaining the original UV space.
void vertex() {
	float band_y = mix(max(0.0, band_center - band_height), min(1.0, band_center + band_height), UV.y);
	VERTEX.y += (band_y - UV.y) * size_world.y;
	UV.y = band_y;
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * size_world + scroll;
	vec2 grid = p / cell_size;
	vec2 cell = floor(grid);
	vec2 local = fract(grid);

	float h1 = hash21(cell);
	float h2 = hash21(cell + vec2(17.3, 5.1));
	float h3 = hash21(cell + vec2(41.7, 29.3));

	// Sideways sway plus a slow rise; each cell wraps at the top of its column.
	vec2 point = vec2(
		0.16 + 0.68 * h1 + sin(phase * (0.20 + 0.16 * h2) + h3 * 6.283) * 0.045,
		fract(0.10 + 0.80 * h2 + phase * rise_speed * (0.45 + h3))
	);
	vec2 delta = local - point;
	delta.x *= 2.0;
	delta.y *= 0.95;
	float radius = 0.050 + 0.085 * h3;
	float mote = smoothstep(radius, 0.0, length(delta));
	float core = smoothstep(radius * 0.45, 0.0, length(delta));

	float vertical_fade = smoothstep(0.02, 0.13, local.y) * (1.0 - smoothstep(0.85, 0.99, local.y));
	float flicker = 0.52 + 0.48 * sin(phase * (0.8 + h1 * 2.4) + h2 * 6.283);
	float band = 1.0 - smoothstep(0.0, band_height, abs(UV.y - band_center));
	float alpha = (mote * 0.75 + core * 0.55) * vertical_fade * flicker * band * alpha_scale;
	vec3 col = mix(color_a.rgb, color_b.rgb, h3);
	COLOR = vec4(col * (0.75 + 0.55 * flicker), alpha);
}
