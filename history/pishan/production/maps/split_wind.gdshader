shader_type canvas_item;
render_mode unshaded, blend_add;

// World units keep the silver threads stable when the camera moves.
// The split's own clock stops on the map and in menus.
uniform vec2 extent;
uniform float phase;

float soft(float x) {
	return exp2(-x * x);
}

// One drifting fleck per cell, with its own offset, glint and short wake.
float flecks(float x, float travel, float cell_size, float spread) {
	float cell = floor(travel / cell_size);
	float r = fract(52.982 * fract(cell * 0.06711));
	float s = fract(38.29 * fract(cell * 0.1732));
	float y = mod(travel, cell_size) - cell_size * (0.42 + 0.29 * r);
	x -= (s - 0.5) * spread + 2.5 * sin(phase * 1.8 + cell);
	float light = soft(x / (0.45 + 0.65 * r)) * soft(y / (0.9 + r));
	light += 0.23 * soft(x / 2.8) * soft(y / 3.5);
	light += 0.25 * soft(x / 0.55) * soft((y + 3.0) / 4.2);
	return light * (0.64 + 0.36 * sin(phase * 3.2 + 11.0 * s));
}

void fragment() {
	vec2 p = (UV - vec2(0.5, 0.0)) * extent;
	// Left rises, right descends. Leave the path between them clear.
	float side = sign(p.x);
	float u = p.y * side + 37.0;
	float travel = u - phase * (94.0 - side * 7.0);
	float edge = min(p.y, extent.y - p.y);
	float fade = smoothstep(0.0, 54.0, edge) * smoothstep(2.0, 16.0, abs(p.x));
	fade *= smoothstep(0.0, 15.0, extent.x * 0.5 - abs(p.x));

	float bend = 8.7 * sin(u * 0.023 - phase * 0.75) + 4.5 * sin(u * 0.039 - phase * 0.54);
	float x = abs(p.x) - 33.0 - bend - 8.0 * soft(edge / 62.0);
	float swirl = sin(u * 0.038 - phase * 1.24 + side);
	float wave = 0.5 + 0.5 * sin(travel * 0.026 + 1.6 * swirl);
	float mist = soft(x / (15.0 + 4.0 * swirl)) * (0.048 + 0.09 * wave);
	float thread = soft(x / 0.79) * (0.025 + 0.30 * wave);
	thread += soft((x + 10.0 * swirl + 2.0) / 0.68) * (0.21 - 0.20 * wave);
	thread += soft((x - 6.0 * swirl - 5.0) / 1.55) * (0.12 * wave);
	mist += soft((x + 4.5 * swirl) / 5.5) * (0.075 + 0.07 * swirl);

	// A bright leading seed opens into two fainter, tapering brush strokes.
	float tail = mod(32.0 - travel, 189.0 + side * 12.0) - 32.0;
	float fan = max(tail, 0.0);
	float glow = soft(x / 6.0) * soft(tail / 8.0);
	float glint = soft(x / 1.38) * soft(tail / 2.0);
	float wake = smoothstep(-1.0, 2.0, tail) * soft(fan / 28.0);
	float curl = 10.0 * sin(fan * 0.047);
	thread += wake * (0.61 * soft((x - curl) / 1.09) + 0.48 * soft((x + curl * 0.74) / 0.97));
	glint += 0.87 * flecks(x, u - phase * 74.0, 31.5, 39.0);
	glint += 0.63 * flecks(x, u - phase * 132.0, 44.0, 26.0);

	vec3 light = vec3(0.26, 0.91, 0.69) * (mist + 0.24 * glow);
	light += vec3(0.74, 0.99, 0.90) * thread + vec3(0.91, 1.0, 0.95) * glint;
	COLOR = vec4(light, fade);
}
