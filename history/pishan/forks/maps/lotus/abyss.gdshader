shader_type canvas_item;
render_mode unshaded;

uniform float phase;

float oval(vec2 local_px, vec2 radii) {
	vec2 scaled = local_px / radii;
	return 1.0 - smoothstep(0.0, 1.0, dot(scaled, scaled));
}

float curtain(vec2 pos, float axis, float radius, float lip, float foot) {
	float edges = 1.0 - smoothstep(0.42, 1.0, abs(pos.x - axis) / radius);
	return edges * smoothstep(lip, lip + 14.0, pos.y) * (1.0 - smoothstep(foot - 16.0, foot, pos.y));
}

float ripple(vec2 local_px, vec2 radii, float travel) {
	float radius = length(local_px / radii);
	float fade = smoothstep(0.08, 0.36, radius) * (1.0 - smoothstep(0.42, 1.0, radius));
	return fade * smoothstep(0.38, 1.0, sin(13.0 * radius - travel));
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec3 paint = base.rgb;
	vec2 canvas_px = vec2(1920.0, 960.0);
	vec2 pos = UV * canvas_px;
	float cycle = 6.28318530718 * fract(phase);

	if (pos.y > 663.0) {
		float shore = 669.0 - 6.0 * oval(pos - vec2(840.0, 665.0), vec2(535.0, 350.0));
		float depth_px = max(pos.y - shore, 0.0);
		float reach = depth_px / 297.0;
		float path = depth_px / (1.0 + 0.0027 * depth_px);
		float drift = sin(0.014 * pos.x + 0.103 * path - 2.0 * cycle);
		float crosswind = sin(0.027 * pos.x - 0.157 * path + 3.0 * cycle);
		float swell = sin(0.43 * path + 0.018 * pos.x + 1.65 * drift - 5.0 * cycle);
		float chop = sin(0.79 * path - 0.042 * pos.x + 1.28 * crosswind - 8.0 * cycle);
		float fine = sin(1.32 * path + 0.071 * pos.x + 1.15 * swell + crosswind - 11.0 * cycle);
		vec2 bend = vec2(2.7 * swell + 1.6 * chop + 0.75 * fine, 0.88 * chop + 0.48 * swell + 0.29 * fine);
		vec2 reflected_px = clamp(pos + bend * (0.64 + 0.79 * reach), vec2(0.5), canvas_px - vec2(0.5));
		vec3 water = texture(TEXTURE, reflected_px / canvas_px).rgb;

		float slope = 0.39 * swell + 0.34 * chop + 0.27 * fine;
		float glint = smoothstep(0.51, 0.97, slope);
		vec2 facet = pos - vec2(12.0 * chop + 8.0 * drift, 2.0 * swell);
		float lamps = oval(facet - vec2(929.0, 703.0), vec2(57.0, 72.0));
		lamps += oval(facet - vec2(1097.0, 725.0), vec2(53.0, 75.0));
		lamps += oval(facet - vec2(786.0, 739.0), vec2(74.0, 84.0));
		lamps += oval(facet - vec2(660.0, 844.0), vec2(85.0, 124.0));
		float amber = smoothstep(-0.18, 0.03, water.r - water.g);
		water += vec3(0.055, 0.117, 0.148) * (0.32 + water.g) * (glint + 0.18 * slope);
		water += vec3(0.29, 0.155, 0.035) * lamps * (0.76 * glint + amber * (0.27 + 0.52 * slope));

		float rings = 0.0;
		if (pos.y < 708.0) {
			rings = ripple(pos - vec2(400.0, 685.0), vec2(93.0, 13.0), 4.0 * cycle);
			rings += ripple(pos - vec2(1152.0, 690.0), vec2(96.0, 14.0), 3.0 * cycle + 1.7);
		} else if (pos.y > 822.0 && pos.y < 864.0 && abs(pos.x - 850.0) < 150.0) {
			rings = ripple(pos - vec2(850.0, 843.0), vec2(149.0, 19.0), 2.0 * cycle + 0.6);
		}
		water += vec3(0.078, 0.153, 0.172) * rings * (0.68 + 0.32 * drift);
		paint = mix(paint, water, smoothstep(0.0, 15.0, depth_px));
	}

	if (pos.y > 392.0 && pos.y < 670.0) {
		float falls = 0.0;
		if (pos.x > 330.0 && pos.x < 608.0) {
			falls = 0.65 * curtain(pos, 343.0, 10.0, 422.0, 552.0);
			falls += curtain(pos, 391.0, 24.0, 394.0, 577.0);
			falls += 0.76 * curtain(pos, 431.0, 7.0, 407.0, 587.0);
			falls += 0.72 * curtain(pos, 385.0, 11.0, 572.0, 667.0);
			falls += 0.93 * curtain(pos, 510.0, 20.0, 518.0, 658.0);
			falls += 0.72 * curtain(pos, 533.0, 6.0, 532.0, 654.0);
			falls += 0.46 * curtain(pos, 592.0, 8.0, 593.0, 661.0);
		} else if (pos.x > 1128.0 && pos.x < 1663.0 && pos.y > 545.0) {
			falls = 0.51 * curtain(pos, 1155.0, 20.0, 570.0, 664.0);
			falls += 0.79 * curtain(pos, 1549.0, 25.0, 549.0, 670.0);
			falls += 0.56 * curtain(pos, 1644.0, 14.0, 604.0, 670.0);
		}
		if (falls > 0.0) {
			float clear_water = smoothstep(0.34, 0.59, base.g) * smoothstep(0.055, 0.20, base.g - base.r);
			float strand = sin(1.57 * pos.x + 0.73 * sin(0.045 * pos.y - 5.0 * cycle));
			float stream = pos.y + 12.0 * sin(0.49 * pos.x) + 4.0 * strand;
			float rush = 0.61 * sin(0.142 * stream - 18.0 * cycle) + 0.39 * sin(0.256 * stream + strand - 29.0 * cycle);
			float spray = smoothstep(0.12, 0.99, rush) * (0.61 + 0.36 * strand);
			paint += vec3(0.127, 0.197, 0.225) * falls * clear_water * (spray + 0.25 * rush);
		}
	}

	if (pos.y > 594.0 && pos.y < 705.0) {
		float wind = sin(0.018 * pos.x + 0.051 * pos.y - cycle);
		float wisp = sin(0.039 * pos.x + 0.153 * pos.y + 1.45 * wind - 2.0 * cycle);
		vec2 air = pos - vec2(19.0 * wind, 5.0 * wind + 2.4 * wisp);
		float mist = oval(air - vec2(465.0, 649.0), vec2(222.0, 43.0));
		mist += 0.56 * oval(air - vec2(842.0, 652.0), vec2(374.0, 29.0));
		mist += 0.72 * oval(air - vec2(1160.0, 649.0), vec2(127.0, 35.0));
		mist += oval(air - vec2(1564.0, 657.0), vec2(178.0, 34.0));
		paint += vec3(0.084, 0.131, 0.152) * mist * (0.47 + 0.28 * wind + 0.23 * wisp);
	}

	COLOR = vec4(clamp(paint, vec3(0.0), vec3(1.0)), base.a);
}
