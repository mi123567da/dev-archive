shader_type canvas_item;
render_mode blend_mix;

// Drifting cloud sea cut from the lower band of an existing painted plate.
// Reusing the authored clouds keeps the motion inside the established palette
// instead of introducing a visibly different procedural texture. The sampled
// band is mirror-wrapped (ping-pong) so the source image does not need to be
// horizontally seamless, and the luminance gates the alpha so only the pale
// cloud tops show over the far peaks.

uniform sampler2D source_texture : source_color, filter_linear;
uniform vec2 size_world = vec2(1280.0, 720.0);
uniform vec2 scroll = vec2(0.0);
uniform float phase = 0.0;
uniform float speed = 0.013;
uniform float band_top = 0.36;
uniform float band_bottom = 0.74;
uniform float source_top = 0.68;
uniform float source_bottom = 0.99;
uniform float source_world_width = 1350.982;
uniform vec4 tint : source_color = vec4(0.68, 0.84, 1.0, 1.0);
uniform float alpha_scale = 0.38;

// Rasterize only the nonzero vertical band, retaining the original UV space.
void vertex() {
	float band_y = mix(band_top, band_bottom, UV.y);
	VERTEX.y += (band_y - UV.y) * size_world.y;
	UV.y = band_y;
}

void fragment() {
	float x = ((UV.x - 0.5) * size_world.x + scroll.x) / source_world_width;
	x += phase * speed;
	// Ping-pong wrap: 0..1..0, continuous at both edges.
	float folded = fract(x * 0.5);
	x = 1.0 - abs(folded * 2.0 - 1.0);

	float t = clamp((UV.y - band_top) / max(0.001, band_bottom - band_top), 0.0, 1.0);
	float source_y = mix(source_top, source_bottom, t);
	// A very slow vertical swell keeps the band from reading as a rigid strip.
	source_y += sin(UV.x * 5.4 + phase * 0.07) * 0.0045;
	source_y = clamp(source_y, 0.0, 1.0);

	vec4 sampled = texture(source_texture, vec2(x, source_y));
	float lum = dot(sampled.rgb, vec3(0.299, 0.587, 0.114));
	// Dark sky/peaks become transparent; pale cloud tops carry the motion.
	float cloud_gate = smoothstep(0.16, 0.55, lum);
	float top_fade = smoothstep(0.0, 0.22, t);
	float bottom_fade = 1.0 - smoothstep(0.78, 1.0, t);
	float edge = top_fade * bottom_fade;
	// Slow breathing of the bank, on top of the horizontal drift.
	float breathe = 0.86 + 0.14 * sin(phase * 0.09 + UV.x * 3.7);
	vec3 col = sampled.rgb * tint.rgb;
	col += tint.rgb * 0.10 * smoothstep(0.45, 0.9, lum);
	float alpha = sampled.a * cloud_gate * edge * alpha_scale * breathe;
	COLOR = vec4(col, alpha);
}
