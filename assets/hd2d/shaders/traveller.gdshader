shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_opaque;
uniform sampler2D art : filter_nearest, repeat_disable;
uniform float facing=1.;
void fragment(){
 vec2 uv=(floor(UV*vec2(70.,64.))+.5)/vec2(70.,64.);
 if(facing<0.)uv.x=1.-uv.x;
 vec4 c=texture(art,uv);
 if(c.a<0.5)discard;
 ALBEDO=c.rgb;
    if (!OUTPUT_IS_SRGB) ALBEDO = pow(max(ALBEDO, vec3(0.0)), vec3(2.2));
}
