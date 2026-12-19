shader_type canvas_item;
render_mode unshaded;

uniform float phase;
uniform bool quiet_lip = false;

float rolling_noise(vec2 coord, float period) {
	vec2 cell = floor(coord);
	vec2 blend = fract(coord);
	blend = blend * blend * (3.0 - 2.0 * blend);
	vec2 rows = mod(cell.yy + vec2(0.0, 1.0), vec2(period));
	vec4 corners = fract((cell.x + vec4(0.0, 1.0, 0.0, 1.0)) * 0.1031 + rows.xxyy * 0.13787);
	corners *= corners + 33.33;
	corners = fract(corners * corners * 2.0);
	vec2 pair = mix(corners.xz, corners.yw, blend.x);
	return mix(pair.x, pair.y, blend.y);
}

float soft_pool(vec2 offset) {
	return 1.0 - smoothstep(0.08, 1.0, dot(offset, offset));
}

float thread_glow(float offset, float width) {
	float dist = abs(offset) / width;
	return 1.0 - smoothstep(0.0, 1.0, dist) + 0.18 * (1.0 - smoothstep(0.0, 2.8, dist));
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec2 pos = UV * vec2(1920.0, 960.0);
	vec3 lit = base.rgb;
	float cycle = fract(phase);
	float angle = cycle * 6.28318530718;
	float warmth = smoothstep(0.10, 0.38, base.r - base.b);

	if (pos.y < 264.0 && pos.x > 700.0 && pos.x < 1410.0) {
		float arc = (pos.x - 950.0) * 0.0025;
		float height = 246.0 - 46.0 * arc * arc - pos.y;
		float plume = soft_pool((pos - vec2(1055.0, 192.0)) / vec2(350.0, 201.0));
		plume *= warmth * smoothstep(-12.0, 3.0, height);
		if (plume > 0.0) {
			float billow = rolling_noise(vec2(pos.x * 0.014, pos.y * 0.011 + 5.0 * cycle), 5.0);
			float curl = rolling_noise(vec2(pos.x * 0.031 + billow, pos.y * 0.017 + 16.0 * cycle), 16.0);
			float tip = rolling_noise(vec2(pos.x * 0.083 + 1.4 * curl, pos.y * 0.036 + 38.0 * cycle), 38.0);
			float flame = smoothstep(0.68, 0.97, base.r) * (1.0 - smoothstep(45.0, 125.0, height));
			float surge = smoothstep(0.18, 0.86, 0.62 * curl + 0.38 * tip) - 0.43;
			lit += plume * (billow - 0.45) * vec3(0.24, 0.145, 0.056);
			lit += plume * flame * surge * vec3(0.085, 0.37, 0.265);
		}
	}

	float pour = 0.0;
	if (pos.y > 230.0 && pos.y < 745.0 && warmth > 0.0) {
		if (pos.x > 730.0 && pos.x < 842.0) {
			float drop = clamp((pos.y - 235.0) / 465.0, 0.0, 1.0);
			float bend = drop * (2.0 - drop);
			pour = thread_glow(pos.x - 768.5 + 14.0 * bend, 4.7 - 1.6 * drop);
			pour += thread_glow(pos.x - 774.0 + 8.0 * bend, 4.2 - 1.3 * drop);
			pour += 0.58 * thread_glow(pos.x - 787.5, 2.8) * (1.0 - smoothstep(324.0, 385.0, pos.y));
			pour += 0.64 * thread_glow(pos.x - 827.0, 4.6) * (1.0 - smoothstep(268.0, 302.0, pos.y));
			pour *= smoothstep(230.0, 250.0, pos.y) * (1.0 - smoothstep(602.0, 719.0, pos.y));
		} else if (pos.x > 492.0 && pos.x < 590.0) {
			pour = 0.78 * thread_glow(pos.x - 538.0, 15.0) * smoothstep(423.0, 450.0, pos.y);
			pour += 0.5 * thread_glow(pos.x - 509.5, 5.5) * smoothstep(461.0, 490.0, pos.y);
			pour *= 1.0 - smoothstep(580.0, 728.0, pos.y);
		} else if (pos.x > 1460.0 && pos.x < 1620.0) {
			pour = 0.73 * thread_glow(pos.x - 1505.0, 15.0) * smoothstep(429.0, 455.0, pos.y);
			pour += 0.48 * thread_glow(pos.x - 1600.0, 6.0) * smoothstep(521.0, 548.0, pos.y);
			pour *= 1.0 - smoothstep(603.0, 745.0, pos.y);
		}
	}
	if (pour > 0.0) {
		float fall = pos.y - 230.0;
		float travel = fall / (1.0 + 0.0011 * fall);
		float stream = rolling_noise(vec2(pos.x * 0.14, travel * 0.015 - 21.0 * cycle), 21.0);
		float streak = rolling_noise(vec2(pos.x * 0.49, travel * 0.035 - 52.0 * cycle), 52.0);
		float shine = smoothstep(0.26, 0.88, 0.56 * stream + 0.44 * streak) - 0.27;
		pour *= warmth * smoothstep(0.045, 0.21, base.g - base.b);
		lit += pour * shine * vec3(0.245, 0.43, 0.19);
	}

	if (pos.y > 393.0 && pos.y < 765.0 && warmth > 0.0) {
		float haze = soft_pool((pos - vec2(1010.0, 579.0)) / vec2(654.0, 186.0));
		haze *= warmth * smoothstep(0.46, 0.74, base.r);
		if (haze > 0.0) {
			float drift = rolling_noise(vec2(pos.y * 0.012 + pos.x * 0.0017, pos.x * 0.006 - 3.0 * cycle), 3.0);
			float wisp = rolling_noise(vec2(pos.y * 0.026 + 1.25 * drift, pos.x * 0.012 - 5.0 * cycle), 5.0);
			float reflected = 0.66 * drift + 0.34 * wisp - 0.49 + 0.075 * sin(2.0 * angle + pos.x * 0.008);
			lit += haze * reflected * vec3(0.30, 0.179, 0.086);
		}
	}

	if (pos.y > 750.0 && pos.x > 435.0 && pos.x < 1430.0) {
		float depth = pos.y - 750.0;
		float bank = smoothstep(11.0, 104.0, depth) * (1.0 - smoothstep(116.0, 214.0, depth));
		float lake = smoothstep(435.0, 533.0, pos.x - 240.0 * bank);
		lake *= 1.0 - smoothstep(1317.0, 1430.0, pos.x + 246.0 * bank);
		lake *= smoothstep(0.0, 32.0, depth) * warmth * smoothstep(0.045, 0.16, base.g - base.b);
		if (lake > 0.0) {
			vec2 water = vec2(pos.x - 963.0, depth) / (1.0 + depth * 0.0036);
			float swell = rolling_noise(vec2(water.x * 0.012, water.y * 0.074 - 6.0 * cycle), 6.0);
			float ripple = rolling_noise(vec2(water.x * 0.035 + swell, water.y * 0.26 + 1.4 * swell - 23.0 * cycle), 23.0);
			float glint = smoothstep(0.26, 0.87, 0.4 * swell + 0.6 * ripple) - 0.42;
			lit += lake * glint * vec3(0.275, 0.255, 0.075);
		}
	}
	if (quiet_lip) {
		// Remove the false horizontal landing behind the x=659..819 gap.
		vec2 dist = (pos - vec2(1030.0,217.0)) / vec2(425.0,178.0);
		float veil = 1.0 - smoothstep(0.30,1.15,dot(dist,dist));
		vec3 distant = vec3(0.16,0.19,0.23) + lit * vec3(0.23,0.18,0.16);
		lit = mix(lit,distant,0.96*veil);
	}
	COLOR = vec4(clamp(lit, vec3(0.0), vec3(1.0)), base.a);
}
