shader_type canvas_item;
render_mode unshaded;

uniform float phase;

float soft_region(vec2 pixel, vec2 center, vec2 radii) {
	vec2 delta = (pixel - center) / radii;
	return 1.0 - smoothstep(0.08, 1.0, dot(delta, delta));
}

float cloud_noise(vec2 coord, float period) {
	vec2 cell = floor(coord);
	vec2 blend = fract(coord);
	blend = blend * blend * (3.0 - 2.0 * blend);
	vec2 columns = mod(cell.xx + vec2(0.0, 1.0), vec2(period));
	vec4 rows = cell.y + vec4(0.0, 0.0, 1.0, 1.0);
	vec4 seeds = fract(vec4(columns, columns) * 0.1031 + rows * 0.1197);
	seeds *= seeds + 33.33;
	vec4 values = fract(2.0 * seeds * seeds);
	vec2 sides = mix(values.xz, values.yw, blend.x);
	return mix(sides.x, sides.y, blend.y);
}

float sunbeam(vec2 delta, vec2 axis, float reach, float sway, float shimmer) {
	float along = dot(delta, axis);
	float across = dot(delta, vec2(-axis.y, axis.x)) - along * sway;
	float width = 8.0 + max(along, 0.0) * 0.16;
	float lateral = across / width;
	float veil = 1.0 - smoothstep(0.0, 1.0, abs(lateral));
	float core = 1.0 - smoothstep(0.0, 0.32, abs(lateral + 0.12));
	float thread = 1.0 - smoothstep(0.0, 0.095, abs(lateral - 0.31 - 0.08 * shimmer));
	float fade = smoothstep(16.0, 100.0, along) * (1.0 - smoothstep(0.48 * reach, reach, along));
	return fade * (0.76 + 0.24 * shimmer) * (0.28 * veil + 0.33 * core + 0.24 * thread);
}

float gold_dust(vec2 pixel, float cycle) {
	vec2 spacing = vec2(126.0, 92.0);
	vec2 grid = pixel / spacing;
	vec2 cell = floor(grid);
	vec3 seed = fract(cell.xyx * vec3(0.1031, 0.11369, 0.13787));
	seed += dot(seed, seed.yzx + 33.33);
	vec3 jitter = fract((seed.xxy + seed.yzz) * seed.zyx);
	float age = fract(cycle + jitter.z);
	vec2 offset = (fract(grid) - 0.5) * spacing - (jitter.xy - 0.5) * vec2(56.0, 42.0);
	offset -= vec2(46.0, -28.0) * (age - 0.5);
	float radius_sq = dot(offset, offset);
	float glow = 0.22 * (1.0 - smoothstep(0.0, 42.0, radius_sq));
	glow += 1.0 - smoothstep(0.0, 3.2, radius_sq);
	return glow * (1.0 - smoothstep(0.04, 0.5, abs(age - 0.5)));
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec3 rgb = base.rgb;
	vec2 pixel = UV * vec2(1920.0, 960.0);
	float cycle = fract(phase);
	float angle = 6.28318530718 * cycle;
	vec2 breeze = vec2(sin(angle), cos(angle));

	float valley = soft_region(pixel, vec2(935.0, 548.0), vec2(340.0, 209.0));
	float west = soft_region(pixel, vec2(641.0, 414.0), vec2(137.0, 83.0));
	float east = soft_region(pixel, vec2(1437.0, 459.0), vec2(246.0, 154.0));
	float lower = soft_region(pixel, vec2(1010.0, 764.0), vec2(313.0, 126.0));
	float spire = soft_region(pixel, vec2(1212.0, 530.0), vec2(88.0, 165.0));
	float warm = max(valley, max(west, east)) * smoothstep(0.49, 0.78, base.g);
	float mist = max(warm, lower * 0.82) * (1.0 - spire);

	if (mist > 0.0) {
		float height = pixel.y + 6.0 * sin(pixel.x * 0.009 - angle);
		vec2 wind = vec2(pixel.x + height * 0.38, height);
		float swell = cloud_noise(wind / vec2(93.0, 41.0) - vec2(3.0 * cycle, 0.0), 3.0);
		wind.y += (swell - 0.5) * 27.0;
		float folds = cloud_noise(wind / vec2(43.0, 18.0) - vec2(5.0 * cycle, 7.0), 5.0);
		wind.y += (folds - 0.5) * 9.0;
		float wisps = cloud_noise(wind / vec2(19.0, 8.0) - vec2(13.0 * cycle, 2.0), 13.0);
		float density = smoothstep(0.23, 0.77, 0.47 * swell + 0.34 * folds + 0.19 * wisps);
		vec3 haze = mix(vec3(1.0, 0.947, 0.797), vec3(0.78, 0.836, 0.85), smoothstep(648.0, 814.0, pixel.y));
		rgb *= 1.0 - 0.042 * mist * (1.0 - density);
		rgb = mix(rgb, haze, 0.36 * mist * density);
		rgb += vec3(0.36, 0.235, 0.105) * gold_dust(pixel, cycle) * mist;
	}

	if (pixel.y > 160.0 && pixel.y < 680.0 && pixel.x > 510.0 && pixel.x < 1380.0) {
		vec2 origin = pixel - vec2(962.0, 222.0);
		float rays = sunbeam(origin, vec2(-0.889, 0.458), 454.0, 0.046 * breeze.x, breeze.y);
		rays += sunbeam(origin, vec2(0.208, 0.978), 432.0, 0.055 * breeze.y, -breeze.x);
		rays += 0.73 * sunbeam(origin - vec2(22.0, 0.0), vec2(0.661, 0.750), 349.0,
				0.034 * (breeze.x - breeze.y), 0.7 * (breeze.x + breeze.y));
		rgb += (vec3(1.0) - rgb) * vec3(1.0, 0.82, 0.43) * rays;
	}
	COLOR = vec4(clamp(rgb, vec3(0.0), vec3(1.0)), base.a);
}
