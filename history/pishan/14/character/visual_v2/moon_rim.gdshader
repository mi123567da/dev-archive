shader_type canvas_item;

uniform bool on_trail = false;
uniform vec2 hearth = vec2(0.0);
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	vec2 light = TEXTURE_PIXEL_SIZE * vec2(-5.0, -8.0);
	float rim = max(0.0, art.a - texture(TEXTURE, UV + light).a);
	// Keep warm fabric distinct from the blue distant haze at small screen sizes.
	vec2 texel = max(fwidth(UV), TEXTURE_PIXEL_SIZE);
	vec4 top = texture(TEXTURE,UV-vec2(0.0,texel.y));
	vec4 lower = texture(TEXTURE,UV+vec2(0.0,texel.y));
	vec4 left = texture(TEXTURE,UV-vec2(texel.x,0.0));
	vec4 right = texture(TEXTURE,UV+vec2(texel.x,0.0));
	vec3 detail = art.rgb - (top.rgb + lower.rgb + left.rgb + right.rgb)*0.25;
	float Y = dot(art.rgb,vec3(0.2126,0.7152,0.0722));
	vec3 night = mix(vec3(Y),art.rgb,1.13)*vec3(1.095,1.07,1.04) + detail * 0.19 * art.a;
	if(!on_trail && hearth.y<=0.0){
		float contour = max(max(top.a,lower.a),max(left.a,right.a));
		float outline = smoothstep(.2,.78,contour)*(1.0-smoothstep(.03,.67,art.a));
		float glint = max(0.,art.a-min(top.a,right.a));
		night=mix(night,vec3(1.,.83,.49),glint*.73);
		night=mix(night,vec3(.035,.065,.13),outline);
		art.a=max(art.a,outline*.76);
	}
	vec3 base = mix(night, vec3(0.69, 0.82, 0.90), rim * 0.30);
	if (on_trail) {
		vec2 px = max(fwidth(UV), TEXTURE_PIXEL_SIZE);
		vec2 dx = vec2(1.55*px.x,0.0);
		vec2 dy = vec2(0.0,1.55*px.y);
		float edge = max(max(texture(TEXTURE, UV-dx).a,texture(TEXTURE, UV+dx).a),
			max(texture(TEXTURE, UV-dy).a,texture(TEXTURE, UV+dy).a));
		float line = smoothstep(0.11,0.79,edge)*(1.0-smoothstep(0.03,0.69,art.a));
		base = mix(base*vec3(1.085,1.06,1.02),vec3(1.0,0.908,0.667),line);
		art.a = max(art.a,line*0.92);
	}
	if (hearth.y > 0.0) {
		vec2 pixel = max(fwidth(UV), TEXTURE_PIXEL_SIZE);
		vec2 side = pixel * vec2(2.2 * hearth.x, -0.5);
		float fire = max(0.0, art.a - texture(TEXTURE, UV+side).a);
		float edge = max(texture(TEXTURE,UV+pixel*vec2(1.1,0.0)).a,texture(TEXTURE,UV-pixel*vec2(1.1,0.0)).a);
		edge = max(edge,max(texture(TEXTURE, UV+pixel*vec2(0.0,1.1)).a,texture(TEXTURE,UV-pixel*vec2(0.0,1.1)).a));
		float line = smoothstep(0.12,0.76,edge)*(1.0-smoothstep(0.03,0.64,art.a));
		base = mix(base * vec3(1.17,1.14,1.08), vec3(1.0,0.70,0.32), fire * hearth.y * 0.92);
		base = mix(base,vec3(0.81,0.96,1.0),line * smoothstep(0.0,0.14,hearth.y));
		art.a = max(art.a,line*0.97*smoothstep(0.0,0.14,hearth.y));
	}
	COLOR = vec4(base,art.a)*tint;
}
