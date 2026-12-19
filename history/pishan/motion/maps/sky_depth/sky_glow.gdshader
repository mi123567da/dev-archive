shader_type canvas_item;
render_mode blend_add;

// Soft pulse around the painted moon. The offset is supplied by sky_depth.gd
// from the sky plate's authored moon position (72% width, 20% height). The
// halo is intentionally large and very transparent so it lifts the moon from
// the indigo sky without tinting the foreground.

uniform vec4 glow_color : source_color = vec4(1.0, 0.89, 0.66, 1.0);
uniform float alpha_scale = 0.20;
uniform float phase = 0.0;

void fragment() {
	vec2 d = UV - vec2(0.5);
	float r = length(d) * 2.0;
	float core = exp(-r * r * 22.0);
	float inner = exp(-r * r * 7.5);
	float halo = exp(-r * r * 3.1);
	float pulse = 0.82 + 0.18 * sin(phase * 0.6);
	float ring = smoothstep(0.40, 0.46, r) * (1.0 - smoothstep(0.46, 0.58, r)) * 0.10;
	float edge = 1.0 - smoothstep(0.86, 1.0, r);
	float alpha = (core * 0.50 + inner * 0.30 + halo * 0.62 + ring) * pulse * edge * alpha_scale;
	COLOR = vec4(glow_color.rgb, alpha);
}
