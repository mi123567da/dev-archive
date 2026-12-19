shader_type canvas_item;
render_mode unshaded;
void fragment(){
	vec4 tex=texture(TEXTURE,UV);
	float d=dot(tex.rgb, vec3(0.23,0.53,0.24));
	vec3 jade=mix(vec3(.012,.076,.098),vec3(.23,.64,.64),smoothstep(.018,.56,d));
	float shaft=1.0-smoothstep(.016,.112,abs(UV.x-.49+.054*(UV.y-.3)));
	float side=1.0-smoothstep(.11,.32,abs(UV.x-.49));
	vec3 hue=jade*(.77+.23*side)+vec3(.077,.128,.084)*shaft*(.28+smoothstep(.10,.36,UV.y));
	COLOR=vec4(hue,tex.a);
}
