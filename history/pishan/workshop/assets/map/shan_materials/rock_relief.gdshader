shader_type canvas_item;
render_mode unshaded;

uniform sampler2D detail : source_color, filter_linear, repeat_enable;
uniform int relief_mode = 0;
varying vec2 rock_position;
varying vec4 tint;

void vertex() {
	rock_position = VERTEX;
	tint = COLOR;
}

void fragment() {
	vec2 p = rock_position / 7.5;
	vec3 slate = texture(TEXTURE, UV).rgb;
	vec3 chips = texture(detail, (rock_position + vec2(0.2 * rock_position.y, 0.0)) * vec2(0.00132, 0.00165)).rgb;
	vec3 stone = mix(chips * 1.16, slate * 0.89 + vec3(0.045, 0.052, 0.060), 0.25);
	float roughness = chips.r;
	float shade = 1.0;
	float opacity = tint.a;
	vec3 bounce = vec3(0.0);
	if (relief_mode > 0 && relief_mode < 4) {
		float strata = p.y + 0.26 * p.x + 3.2 * sin(p.x * 0.18) + 11.0 * roughness;
		float facet = fract(strata / 20.0);
		shade = mix(0.80, 1.21, smoothstep(0.04, 0.44, facet));
	}
	if (relief_mode == 2) {
		// The wall to the right of the summit notch has a cold, broken top bevel.
		float top = p.y - (104.1 + 0.65 * sin((p.x - 1008.0) * 0.19));
		float cap = 1.0 - smoothstep(1.2, 6.5 + 2.2 * sin(p.x * 0.76), top);
		float notch = 1.0 - smoothstep(0.3, 6.0, p.x - 1008.0 + 1.2 * sin(p.y * 0.9));
		float right = 1.0 - smoothstep(0.0, 6.8, 1042.0 - p.x - 0.074 * max(p.y - 104.0, 0.0));
		shade *= 1.0 - 0.42 * max(notch * smoothstep(106.0, 110.0, p.y), right);
		bounce = vec3(0.12, 0.17, 0.23) * cap * (0.55 + 1.6 * roughness);
	} else if (relief_mode == 1) {
		// A bevel of varying depth breaks the long straight seal into three faces.
		// This is shading on the original fill, including at the base of the seal.
		float x = p.x - 779.0;
		float fold = x + 3.0 * sin(p.y * 0.13) - 1.4 * sin(p.y * 0.33);
		float side = smoothstep(-15.0, -8.0, fold) * (1.0 - smoothstep(7.0, 16.0, fold));
		float heel = smoothstep(491.0, 501.0, p.y + 3.1 * sin(x * 0.27) + 1.9 * sin(x * 0.50));
		shade *= mix(0.63, 1.27, side) * mix(1.0, 0.61, heel);
		bounce = vec3(0.024, 0.035, 0.050) * side * (1.0 - heel);
	} else if (relief_mode == 3) {
		float ledge_top = p.y - (103.2 + 0.6 * sin(p.x * 0.42));
		bounce = vec3(0.060, 0.078, 0.095) * (1.0 - smoothstep(0.4, 3.3, ledge_top));
	} else if (relief_mode == 4) {
		// Loam at the cut edges gives way to blue haze behind the stepping stone.
		float recess = 1.0 - smoothstep(2.0, 11.0, abs(p.x - 1190.0 + 1.6 * sin(p.y * 0.42)));
		vec3 loam = vec3(0.15, 0.105, 0.078) + roughness * vec3(0.56, 0.38, 0.24);
		vec3 shadow = vec3(0.13, 0.18, 0.26) + stone * 0.30;
		float haze = smoothstep(388.0, 402.0, p.y + sin(p.x * 0.31));
		stone = mix(loam, shadow, max(recess, haze * 0.75));
		opacity *= 1.0 - haze * 0.78;
	}
	if (relief_mode == 5) {
		// Cool granite under the moss, with the original textured roots retained.
		float soil = smoothstep(0.12, 0.50, slate.r);
		stone = mix(chips, vec3(0.14, 0.18, 0.24), 0.24) * vec3(0.82, 0.92, 1.0);
		stone *= mix(0.78, 1.10, soil);
	} else if (relief_mode == 1 || relief_mode == 6) {
		// Silver haze recedes into the low, suspended toe above the courtyard.
		float mist_line = p.y + 2.4 * sin(p.x * 0.24) + 1.5 * sin(p.x * 0.65);
		float haze = smoothstep(456.0, 508.0, mist_line);
		stone = mix(stone, vec3(0.34, 0.45, 0.62), haze * 0.65);
		opacity *= 1.0 - 0.88 * haze;
	}
	COLOR = vec4((stone * shade + bounce) * tint.rgb, opacity);
}
