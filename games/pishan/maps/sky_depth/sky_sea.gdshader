shader_type canvas_item;
render_mode blend_mix, unshaded;
uniform sampler2D silver_banks : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 size_world = vec2(1280.,720.);
uniform vec2 scroll = vec2(0.);
uniform float phase = 0.;
uniform float speed = .013;
uniform vec4 tint : source_color = vec4(.68,.84,1.,1.);
uniform float alpha_scale = .36;
void vertex() {
    float y = mix(.15, .435, UV.y);
    VERTEX.y += (y-UV.y)*size_world.y;
    UV.y = y;
}
float bank(vec2 uv, vec2 center, vec2 extent, vec2 rows) {
    vec2 s = vec2(fract(uv.x - center.x + 0.5) - 0.5, uv.y - center.y) / extent + 0.5;
    if (s.x < 0. || s.x > 1. || s.y < 0. || s.y > 1.) return 0.;
    vec3 cloud = texture(silver_banks, vec2(s.x, mix(rows.x, rows.y, s.y))).rgb;
    float l = dot(cloud,vec3(.24,.59,.17));
    float fade = smoothstep(0.,.095,min(s.y,1.-s.y));
    return max(0.,l-.035)*fade;
}
float wisps(vec2 uv, float t) {
    float a = bank(uv, vec2(.287+t*.0037, .237), vec2(.47,.14), vec2(.04,.294));
    float b = bank(uv, vec2(.837+t*.0053, .335), vec2(.36,.132), vec2(.309,.644));
    float c = bank(uv, vec2(.557+t*.0024, .137), vec2(.265,.093), vec2(.65,.965));
    return max(a,max(b,c));
}

void fragment() {
    vec2 coord = (UV-vec2(.5))*1.22 + vec2(.5);
    coord.x += scroll.x/max(size_world.x,1.)*.18;
    float a = wisps(coord,phase*(speed/.013));
    vec3 col = mix(tint.rgb*.85,vec3(.97,.98,1.),clamp(a*.85,0.,1.));
    COLOR = vec4(col, clamp(a*alpha_scale*1.43,0.,.73));
}
