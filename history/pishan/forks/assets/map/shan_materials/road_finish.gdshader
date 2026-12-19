shader_type canvas_item;
render_mode unshaded;

uniform sampler2D finish : source_color, filter_linear_mipmap, repeat_enable;
uniform bool plank = false;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	// The existing strip still provides coverage and the 28px contact row.
	vec4 strip = texture(TEXTURE, UV);
	float depth = (UV.y - 28.0 / 354.0) / (1.0 - 28.0 / 354.0);
	float contact = 1.0 - smoothstep(0.01, 0.085, abs(depth));
	float falloff = mix(1.18, 0.74, smoothstep(0.03, 0.94, depth));
	if (plank) {
		vec3 wood = texture(finish, vec2(UV.x * 1.21, max(0.0, depth) * 0.53 + 0.02)).rgb;
		float board = fract(UV.x * 6.0);
		float joint = 1.0 - smoothstep(0.013, 0.075, min(board, 1.0 - board));
		vec2 nail_pos = vec2((board - 0.12) * 25.0, (depth - 0.16) * 31.0);
		float nail = 1.0 - smoothstep(0.7, 1.2, length(nail_pos));
		float lower_edge = 0.49 + 0.15 * smoothstep(0.78, 0.99, board);
		float alpha = strip.a * (1.0 - smoothstep(lower_edge - 0.022, lower_edge, depth));
		vec3 color = (wood * 1.35 + vec3(0.05, 0.034, 0.025)) * falloff * (1.0 - 0.45 * joint);
		color += contact * vec3(0.14, 0.10, 0.075) + nail * vec3(0.16, 0.17, 0.18);
		COLOR = vec4(color * tint.rgb, alpha * tint.a);
	} else {
		vec3 stone = texture(finish, vec2(UV.x * 0.94, UV.y * 0.52)).rgb;
		float row = floor(depth * 3.0 + 0.1);
		float block = fract(UV.x * 5.6 + row * 0.39 + 0.08 * strip.r);
		float joint = 1.0 - smoothstep(0.02, 0.09, min(block, 1.0 - block));
		float courses = fract(depth * 3.0 + 0.1 + 0.09 * strip.r);
		float lip = (1.0 - smoothstep(0.04, 0.25, courses)) * smoothstep(-0.02, 0.09, depth);
		vec3 color = mix(stone * vec3(1.06, 1.16, 1.32), strip.rgb, 0.25) * falloff;
		color *= mix(1.0, 0.59, joint);
		color += (contact + lip * (1.0 - joint) * 0.58) * vec3(0.12, 0.145, 0.17);
		COLOR = vec4(color * tint.rgb, strip.a * tint.a);
	}
}
