shader_type canvas_item;
render_mode unshaded;
uniform vec4 tint:source_color=vec4(0.12,0.17,0.18,1.0);
uniform sampler2D summit_texture;
uniform sampler2D underworld_texture;
uniform sampler2D rim_texture : filter_linear, repeat_enable;
uniform sampler2D summit_rim_texture : filter_linear, repeat_enable;
uniform sampler2D underworld_rim_texture : filter_linear, repeat_enable;
uniform sampler2D global_distance_texture : filter_linear, repeat_disable;
uniform bool use_global_distance=false;
uniform vec4 boundaries[8];
uniform int boundary_count=0;
varying vec2 world_vertex;
void vertex(){world_vertex=VERTEX;}
void fragment(){
 float d=10000.0;
 vec2 outward=vec2(0.0,-1.0);
 if(use_global_distance){
  vec2 geometry_uv=(world_vertex-vec2(0.0,-3400.0))/vec2(12000.0,6804.0);
  vec3 geometry_data=texture(global_distance_texture,geometry_uv).rgb;
  d=geometry_data.r*384.0;
  outward=geometry_data.gb*2.0-1.0;
 }else{
  for(int i=0;i<boundary_count;i++){
   vec2 a=boundaries[i].xy;vec2 v=boundaries[i].zw-a;
   float t=clamp(dot(world_vertex-a,v)/max(dot(v,v),0.001),0.0,1.0);
   d=min(d,length(world_vertex-a-v*t));
  }
 }
 vec2 mirror_uv=mix(vec2(0.035),vec2(0.965),abs(fract(UV*0.5)*2.0-1.0));
 float summit=1.0-smoothstep(-1650.0,-1150.0,world_vertex.y);
 float underworld=smoothstep(750.0,1150.0,world_vertex.y);
 float foothill=max(0.0,1.0-summit-underworld);
 vec3 stone=texture(TEXTURE,mirror_uv).rgb*foothill
  +texture(summit_texture,mirror_uv).rgb*summit
  +texture(underworld_texture,mirror_uv).rgb*underworld;
 float fade=exp(-d/130.0);
 vec3 dark=vec3(0.035,0.059,0.066)*foothill
  +vec3(0.035,0.049,0.073)*summit
  +vec3(0.047,0.035,0.071)*underworld;
 vec3 face=stone*vec3(0.49,0.55,0.59)+tint.rgb*0.18;
 vec3 rock=mix(dark,face,fade);
 // The existing painted rim is sampled only inside collision-bearing rock.
 // No decorative sprite can project into a cave, opening, or bridge gap.
 vec2 rim_uv=vec2(fract((world_vertex.x+world_vertex.y*0.25)/286.0),clamp(0.08+d/40.0,0.0,0.98));
 vec4 rim=texture(rim_texture,rim_uv)*foothill
  +texture(summit_rim_texture,rim_uv)*summit
  +texture(underworld_rim_texture,rim_uv)*underworld;
 float illumination=0.46+0.43*max(-outward.y,0.0);
 float rim_weight=rim.a*(1.0-smoothstep(5.0,25.0,d));
 rock=mix(rock,rim.rgb*illumination,rim_weight);
 COLOR=vec4(rock,1.0);
}
