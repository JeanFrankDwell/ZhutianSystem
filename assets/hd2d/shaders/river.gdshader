shader_type spatial;
render_mode unshaded,cull_disabled;
uniform sampler2D scene : hint_screen_texture,filter_linear,repeat_disable;
uniform sampler2D grain : repeat_enable,filter_linear;
uniform vec3 dye=vec3(.025,.23,.29);
void fragment(){
 vec2 uv=SCREEN_UV;
 vec2 p=floor(uv*vec2(640.,360.))/vec2(640.,360.);
 vec2 n=texture(grain,p*vec2(2.4,6.5)+vec2(.045,-.09)*TIME).rg+texture(grain,p*vec2(4.2,10.5)+vec2(-.032,.065)*TIME).gr-1.;
 vec2 refl=vec2(uv.x,1.69-uv.y*1.24)+n*vec2(.023,.137);
 vec3 c=texture(scene,refl).rgb;
 ALBEDO=mix(OUTPUT_IS_SRGB ? dye : pow(dye, vec3(2.2)),c,.62)+vec3(.99,.71,.34)*smoothstep(.43,.66,n.y)*.78;
 ALPHA=.91;
}
