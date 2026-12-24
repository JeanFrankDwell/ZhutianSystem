shader_type canvas_item;
render_mode unshaded;
uniform sampler2D other : source_color, filter_linear, repeat_disable;
uniform vec2 phase;
uniform bool flip;
uniform vec4 window = vec4(0.,0.,1.,1.);
uniform vec4 season : source_color = vec4(1.);

float field(vec2 p){
	return sin(p.x + phase.x + 0.76*sin(p.y*1.63)) +
		0.74*cos(p.y + phase.y + 0.6*sin(p.x*1.3)) +
		0.38*sin(dot(p,vec2(1.72,1.32))+phase.x);
}
void fragment(){
	vec2 p = window.xy + UV*window.zw;
	if(flip){p.x=1.-p.x;}
	vec2 q = p*vec2(8.,5.);
	vec2 warp = vec2(field(q*.58), field(q.yx*.64+5.3));
	vec2 coord = p*.81+.095 + .038*warp + .04*sin(phase);
	vec2 alt = vec2(1.-p.x,p.y)*.82+.09 - .035*warp.yx + .035*cos(phase);
	float blend = smoothstep(-.48,.52,field(q+warp*.38));
	vec3 a = texture(TEXTURE, clamp(coord,.002,.998)).rgb;
	vec3 b = texture(other,clamp(alt,.002,.998)).rgb;
	vec3 land = mix(a,b,blend)*mix(vec3(1.),season.rgb,.57);
	float edge = smoothstep(.24,.68,length(UV-.5));
	COLOR = vec4(land*(.76-.26*edge),1.);
}
