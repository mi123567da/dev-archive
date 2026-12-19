shader_type canvas_item;
render_mode unshaded;

uniform float phase;

float soft_span(float coord, vec4 bounds) {
	return smoothstep(bounds.x, bounds.y, coord) * (1.0 - smoothstep(bounds.z, bounds.w, coord));
}

float soft_pool(vec2 delta, vec2 radius) {
	vec2 scaled = delta / radius;
	return 1.0 - smoothstep(0.0, 1.0, dot(scaled, scaled));
}

vec3 fleck_seed(vec2 cell) {
	vec3 seed = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	seed += vec3(dot(seed, seed.yxz + vec3(19.19)));
	return fract((seed.xxy + seed.yzz) * seed.zyx);
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec3 paint = base.rgb;
	vec2 pixel = UV * vec2(1920.0, 960.0);
	float turn = fract(phase) * TAU;

	bool west = pixel.x > 232.0 && pixel.x < 418.0 && pixel.y > 209.0 && pixel.y < 568.0;
	bool east = pixel.x > 800.0 && pixel.x < 1340.0 && pixel.y > 271.0 && pixel.y < 697.0;
	if (west || east) {
		float curtain = 0.0;
		float spray = 0.0;
		float drop = pixel.y - 276.0;
		if (west) {
			drop = pixel.y - 211.0;
			float upper = soft_span(pixel.x, vec4(236.0, 250.0, 313.0, 332.0));
			upper *= soft_span(pixel.y, vec4(211.0, 232.0, 494.0, 552.0));
			float lower = soft_span(pixel.x, vec4(338.0, 357.0, 372.0, 391.0));
			lower *= soft_span(pixel.y, vec4(273.0, 296.0, 497.0, 544.0));
			curtain = 0.84 * max(upper, lower);
			spray = 0.78 * soft_pool(pixel - vec2(324.0, 523.0), vec2(91.0, 44.0));
		} else {
			float slope = smoothstep(845.0, 959.0, pixel.x);
			float distant = soft_span(pixel.x, vec4(810.0, 851.0, 950.0, 986.0));
			distant *= soft_span(pixel.y, vec4(331.0 - 35.0 * slope, 358.0 - 35.0 * slope,
					449.0 - 39.0 * slope, 512.0 - 74.0 * slope));
			float taper = smoothstep(493.0, 631.0, pixel.y);
			vec4 banks = mix(vec4(997.0, 1022.0, 1235.0, 1256.0), vec4(1034.0, 1067.0, 1206.0, 1231.0), taper);
			float main_fall = soft_span(pixel.x, banks) * soft_span(pixel.y, vec4(276.0, 298.0, 551.0, 677.0));
			curtain = main_fall + 0.38 * distant;
			spray = soft_pool(pixel - vec2(1124.0, 655.0), vec2(213.0, 80.0));
			spray += 0.55 * soft_pool(pixel - vec2(1046.0, 567.0), vec2(163.0, 54.0));
			spray *= 1.0 - smoothstep(666.0, 697.0, pixel.y);
		}

		curtain *= smoothstep(0.28, 0.64, base.g) * smoothstep(-0.14, -0.025, base.b - base.g);
		if (curtain > 0.0) {
			float travel = drop / (1.0 + 0.00135 * drop);
			float strand = pixel.x + 1.4 * sin(0.044 * travel - 5.0 * turn + 0.073 * pixel.x);
			float channel = sin(0.151 * strand + 1.7 * sin(0.061 * strand));
			float thread_wave = sin(0.524 * strand + 2.2 * channel);
			float rush = sin(0.112 * travel - 15.0 * turn + 3.3 * channel);
			float lace = sin(0.201 * travel - 26.0 * turn + 2.8 * thread_wave + 1.6 * rush);
			vec2 slip = vec2(0.64 * rush + 0.31 * lace, 2.9 * rush + 1.5 * lace);
			vec3 stream = texture(TEXTURE, UV + slip * TEXTURE_PIXEL_SIZE).rgb;
			paint = mix(paint, stream, 0.72 * curtain);
			float sheen = 0.058 * rush + 0.034 * lace + 0.096 * smoothstep(1.08, 1.96, rush + lace);
			paint += vec3(0.83, 1.0, 0.98) * (curtain * sheen);
		}
		if (spray > 0.0) {
			float breeze = sin(0.034 * pixel.x + 0.052 * pixel.y - 2.0 * turn);
			float wisp = sin(0.051 * pixel.x - 0.104 * pixel.y - 3.0 * turn + 1.25 * breeze);
			paint = mix(paint, vec3(0.73, 0.97, 0.93), spray * (0.11 + 0.066 * breeze + 0.043 * wisp));
		}
	}

	if (pixel.y > 696.0 && pixel.x > 310.0 && pixel.x < 1610.0) {
		float reach = pixel.y - 696.0;
		float water = soft_span(pixel.x, vec4(310.0, 634.0, 1170.0, 1610.0));
		water *= smoothstep(0.0, 17.0, reach) * (1.0 - 0.82 * smoothstep(127.0, 264.0, reach));
		float depth = reach / (1.0 + 0.0028 * reach);
		float swell = sin(0.224 * depth + 0.021 * pixel.x - 3.0 * turn + 1.4 * sin(0.033 * pixel.x + turn));
		float eddy = sin(0.091 * pixel.x - 0.115 * depth + 2.0 * turn + 0.95 * swell);
		float ripple = sin(0.653 * depth - 0.037 * pixel.x + 5.0 * turn + 1.35 * swell + 0.83 * eddy);
		vec2 drift = vec2(1.6 * swell + 0.7 * eddy, 1.05 * ripple + 0.78 * swell);
		drift *= smoothstep(0.0, 5.0, 960.0 - pixel.y);
		vec3 reflection = texture(TEXTURE, UV + drift * TEXTURE_PIXEL_SIZE).rgb;
		paint = mix(paint, reflection, 0.83 * water);
		paint += vec3(0.52, 0.94, 1.0) * (water * (0.017 * swell + 0.013 * ripple));

		vec2 field = vec2(0.024 * pixel.x + 0.13 * swell, 0.154 * depth + 0.075 * eddy + 0.04 * ripple);
		vec3 scatter = fleck_seed(floor(field));
		vec2 local_point = fract(field) - vec2(0.5) + (scatter.xy - vec2(0.5)) * vec2(0.45, 0.58);
		float fleck = soft_pool(local_point, vec2(0.085 + 0.18 * scatter.z, 0.19 - 0.00031 * reach));
		float gleam = sin(2.0 * turn + TAU * scatter.y + 0.82 * swell + 0.42 * ripple);
		fleck *= smoothstep(0.27, 0.99, gleam);
		float sun = soft_pool(pixel - vec2(812.0, 728.0), vec2(204.0, 109.0));
		float lotus = soft_pool(pixel - vec2(742.0, 832.0), vec2(101.0, 65.0));
		float gold = max(sun, lotus);
		vec3 glint = mix(vec3(0.69, 0.98, 0.99), vec3(1.0, 0.84, 0.38), smoothstep(0.08, 0.84, gold));
		paint = mix(paint, glint, water * fleck * (0.35 + 0.46 * gold));
		paint += vec3(1.0, 0.66, 0.19) * (water * gold * 0.092 * smoothstep(1.02, 1.98, ripple + eddy));
	}

	COLOR = vec4(clamp(paint, vec3(0.0), vec3(1.0)), base.a);
}
