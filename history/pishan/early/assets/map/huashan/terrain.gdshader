shader_type canvas_item;
render_mode unshaded;

uniform vec4 stone_tint : source_color = vec4(0.82, 0.95, 1.0, 1.0);
uniform float depth_darkness = 0.14;

void fragment() {
    vec4 painted_stone = texture(TEXTURE, fract(UV));
    // Compress the generated material's contrast so the real room silhouette reads first.
    vec3 shade = (painted_stone.rgb * 0.68 + vec3(0.034, 0.045, 0.055)) * stone_tint.rgb;
    COLOR = vec4(shade * (1.0 - depth_darkness), painted_stone.a);
}
