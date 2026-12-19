shader_type canvas_item;

uniform sampler2D forge_ridge : source_color, filter_linear;
uniform sampler2D furnace : source_color, filter_linear;
varying vec2 world_point;
varying float mountain_layer;
varying float blockout;

void vertex() {
	world_point = VERTEX;
	// The chapter draws its mountain panorama as one quad from y=-50 to 550.
	mountain_layer = float(VERTEX.y == -50.0 || VERTEX.y == 550.0);
	// Only the five flat furnace/anvil primitives use these vertex colours.
	vec3 rgb = round(COLOR.rgb * 255.0);
	blockout = float(rgb == vec3(67,61,57) || rgb == vec3(214,124,61) ||
		rgb == vec3(255,216,142) || rgb == vec3(178,173,160) || rgb == vec3(99,90,80));
}

void fragment() {
	if (blockout > 0.99 && world_point.x >= 930.0 && world_point.x <= 1135.0) { discard; }
	if (mountain_layer > 0.999) {
		vec4 ridge = texture(forge_ridge, vec2(world_point.x / 3000.0, (world_point.y + 175.0) / 695.0));
		COLOR.rgb = mix(COLOR.rgb, ridge.rgb, ridge.a * 0.87);
		COLOR.a = max(COLOR.a, ridge.a);
		vec2 uv = (world_point - vec2(906.0, 371.0)) / vec2(214.0, 149.0);
		if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
			vec4 prop = texture(furnace, uv);
			COLOR.rgb = mix(COLOR.rgb, prop.rgb, prop.a);
			COLOR.a = max(COLOR.a, prop.a);
		}
	}
}
