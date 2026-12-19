shader_type canvas_item;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	vec2 light = TEXTURE_PIXEL_SIZE * vec2(-5.0, -8.0);
	float rim = max(0.0, art.a - texture(TEXTURE, UV + light).a);
	vec3 night = art.rgb * vec3(0.91, 0.95, 1.0);
	COLOR = vec4(mix(night, vec3(0.69, 0.82, 0.90), rim * 0.65), art.a) * tint;
}
