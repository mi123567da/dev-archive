shader_type canvas_item;
render_mode unshaded, blend_add;

uniform sampler2D water_plate : source_color, filter_linear_mipmap, repeat_disable;
uniform float phase;
uniform float strength = 0.78;

void fragment() {
	vec2 uv = UV;
	float pool = smoothstep(0.65, 0.78, uv.y);
	uv.y += (1.0 - pool) * 0.006 * sin(uv.y * 48.0 - phase * 5.0);
	uv.x += pool * 0.004 * sin(uv.x * 25.0 - phase * 1.8);
	vec3 paint = texture(water_plate, uv).rgb;
	COLOR = vec4(paint, strength);
}
