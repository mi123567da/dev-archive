shader_type canvas_item;

uniform float phase;

float cloud_patch(vec2 delta, vec2 radii) {
	vec2 local_pos = delta / radii;
	return 1.0 - smoothstep(0.12, 1.0, dot(local_pos, local_pos));
}

float cascade(vec2 offset, float width, float height, float angle) {
	float edge = 1.0 - smoothstep(0.32 * width, width, abs(offset.x));
	float depth = offset.y / height;
	float fade = smoothstep(0.0, 0.09, depth) * (1.0 - smoothstep(0.72, 1.0, depth));
	float travel = offset.y * (1.0 - 0.21 * depth);
	float strand = sin(1.32 * offset.x + 0.043 * travel);
	float ripple = sin(0.17 * travel - 9.0 * angle + 1.9 * strand);
	float spray = sin(0.29 * travel - 16.0 * angle + 1.13 * offset.x + ripple);
	return edge * fade * (0.058 * ripple + 0.038 * spray + 0.023 * ripple * spray);
}

float twinkle(vec2 delta, float angle) {
	float dist_sq = dot(delta, delta);
	if (dist_sq >= 144.0) {
		return 0.0;
	}
	float pulse = 0.5 + 0.5 * sin(angle + 0.36 * sin(angle));
	float rays = 1.0 / (1.0 + 2.4 * min(delta.x * delta.x, delta.y * delta.y));
	float halo = 1.0 - smoothstep(0.0, 144.0, dist_sq);
	return (0.20 * pulse * pulse * pulse - 0.045) * halo * (0.42 + 0.95 * rays);
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec2 pixel = UV * vec2(1920.0, 960.0);
	float cycle = fract(phase);
	float angle = TAU * cycle;
	vec3 tint = base.rgb;

	float mist = 0.0;
	if (pixel.y > 530.0) {
		float ridge = 744.0 + 20.0 * smoothstep(575.0, 725.0, pixel.x)
				- 95.0 * smoothstep(1005.0, 1085.0, pixel.x);
		mist = smoothstep(ridge, ridge + 38.0, pixel.y) * (1.0 - smoothstep(855.0, 932.0, pixel.y));
		mist *= smoothstep(0.0, 42.0, min(pixel.x, 1920.0 - pixel.x));
		mist = max(mist, cloud_patch(pixel - vec2(906.0, 597.0), vec2(102.0, 65.0)));
		mist = max(mist, cloud_patch(pixel - vec2(980.0, 639.0), vec2(146.0, 28.0)));
	} else if (pixel.y > 200.0 && pixel.y < 330.0) {
		mist = cloud_patch(pixel - vec2(889.0, 241.0), vec2(84.0, 36.0));
		mist = max(mist, cloud_patch(pixel - vec2(1142.0, 299.0), vec2(82.0, 28.0)));
	}
	if (mist > 0.0) {
		float reach = mix(13.0, 32.0, smoothstep(570.0, 855.0, pixel.y));
		float swell = sin(dot(pixel, vec2(0.016, 0.043)) - angle);
		float curl = sin(dot(pixel, vec2(0.036, -0.071)) - 2.0 * angle + 0.84 * swell);
		vec2 drift = fract(vec2(0.0, 0.5) + cycle + pixel.y * 0.003) - vec2(0.5);
		vec2 wind = vec2(1.0, -0.055) * reach * mist * TEXTURE_PIXEL_SIZE;
		vec2 origin = UV - vec2(3.1 * swell, 1.55 * curl + 0.8 * swell) * mist * TEXTURE_PIXEL_SIZE;
		vec3 first_cloud = texture(TEXTURE, origin - wind * drift.x).rgb;
		vec3 next_cloud = texture(TEXTURE, origin - wind * drift.y).rgb;
		tint = mix(first_cloud, next_cloud, smoothstep(0.0, 0.5, abs(drift.x)));
		tint += vec3(0.76, 0.92, 1.0) * mist * (0.014 * swell + 0.007 * curl);
	}

	float water = 0.0;
	if (pixel.x > 799.0 && pixel.x < 820.0 && pixel.y > 334.0 && pixel.y < 450.0) {
		float axis = 807.0 + 0.052 * (pixel.y - 334.0);
		water = cascade(pixel - vec2(axis, 334.0), 4.8, 116.0, angle + 0.7);
	} else if (pixel.x > 1224.0 && pixel.x < 1264.0 && pixel.y > 344.0 && pixel.y < 561.0) {
		float axis = 1243.5 - 0.021 * (pixel.y - 400.0) + 4.0 * (1.0 - smoothstep(344.0, 383.0, pixel.y));
		water = cascade(pixel - vec2(axis, 344.0), 13.0, 217.0, angle);
	} else if (pixel.x > 1492.0 && pixel.x < 1518.0 && pixel.y > 198.0 && pixel.y < 375.0) {
		float axis = 1503.6 - 0.022 * (pixel.y - 280.0) + 5.0 * (1.0 - smoothstep(198.0, 226.0, pixel.y));
		float width = mix(3.6, 6.8, smoothstep(218.0, 295.0, pixel.y));
		water = cascade(pixel - vec2(axis, 198.0), width, 177.0, angle + 1.9);
	}
	tint += vec3(0.82, 1.0, 1.0) * water * smoothstep(0.53, 0.74, base.g);

	vec2 moon = pixel - vec2(1154.5, 196.0);
	float radius = length(moon);
	if (radius > 72.0 && radius < 119.0) {
		vec2 radial = moon / radius;
		float breath = sin(angle + dot(radial, vec2(0.93, -0.62)));
		float arc = sin(2.0 * angle + 3.2 * radial.x + 1.6 * radial.y);
		float halo = smoothstep(72.0, 82.0, radius) * (1.0 - smoothstep(82.0, 114.0 + 4.0 * breath, radius));
		tint += vec3(1.0, 0.77, 0.43) * halo * (0.076 * breath + 0.024 * arc);
	}

	if (pixel.y < 356.0) {
		float glint = 0.0;
		if (pixel.x < 370.0) {
			glint = twinkle(pixel - vec2(45.5, 163.5), angle * 3.0 + 0.8);
			glint += twinkle(pixel - vec2(193.5, 165.5), angle * 2.0 + 3.0);
			glint += twinkle(pixel - vec2(138.5, 298.5), angle * 4.0 + 1.9);
			glint += twinkle(pixel - vec2(273.5, 342.5), angle * 3.0 + 4.4);
			glint += twinkle(pixel - vec2(315.5, 269.5), angle * 2.0 + 5.6);
		} else if (pixel.x < 940.0) {
			glint = twinkle(pixel - vec2(490.5, 243.5), angle * 3.0 + 2.4);
			glint += twinkle(pixel - vec2(534.5, 103.5), angle * 4.0 + 4.8);
			glint += twinkle(pixel - vec2(641.5, 117.5), angle * 2.0 + 0.4);
			glint += twinkle(pixel - vec2(890.5, 36.5), angle * 3.0 + 5.5);
		} else if (pixel.y < 162.0) {
			glint = twinkle(pixel - vec2(1104.5, 50.5), angle * 2.0 + 1.7);
			glint += twinkle(pixel - vec2(1118.5, 26.5), angle * 3.0 + 3.8);
			glint += twinkle(pixel - vec2(1802.5, 147.5), angle * 4.0 + 0.2);
		}
		tint += vec3(0.77, 0.91, 1.0) * glint;
	}
	COLOR = vec4(clamp(tint, vec3(0.0), vec3(1.0)), base.a);
}
