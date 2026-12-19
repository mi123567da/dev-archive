shader_type canvas_item;

uniform bool on_trail = false;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	vec2 light = TEXTURE_PIXEL_SIZE * vec2(-5.0, -8.0);
	float rim = max(0.0, art.a - texture(TEXTURE, UV + light).a);
	vec3 night = art.rgb * vec3(0.91, 0.95, 1.0);
	vec3 base = mix(night, vec3(0.69, 0.82, 0.90), rim * 0.65);
	if (on_trail) {
		vec2 px = max(fwidth(UV), TEXTURE_PIXEL_SIZE);
		vec2 dx = vec2(1.55*px.x,0.0);
		vec2 dy = vec2(0.0,1.55*px.y);
		float edge = max(max(texture(TEXTURE, UV-dx).a,texture(TEXTURE, UV+dx).a),
			max(texture(TEXTURE, UV-dy).a,texture(TEXTURE, UV+dy).a));
		float line = smoothstep(0.11,0.79,edge)*(1.0-smoothstep(0.03,0.69,art.a));
		base = mix(base*vec3(1.15,1.12,1.07),vec3(1.0,0.908,0.667),line);
		art.a = max(art.a,line*0.92);
	}
	COLOR = vec4(base,art.a)*tint;
}
