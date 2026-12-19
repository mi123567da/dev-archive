shader_type canvas_item;
render_mode unshaded;
// Runtime texture sampling only; the original source PNG stays byte-identical.
varying vec4 vertex_tint;
void vertex() { vertex_tint = COLOR; }
void fragment() {
    vec4 c = texture(TEXTURE, UV);
    float dominance = min(c.r, c.b) - c.g;
    float opacity = 1.0 - smoothstep(0.137, 0.627, dominance);
    vec3 clean = clamp((c.rgb - (1.0 - opacity) * vec3(1.0, 0.0, 1.0)) / max(opacity, 0.001), vec3(0.0), vec3(1.0));
    COLOR = vec4(clean, c.a * opacity) * vertex_tint;
}

