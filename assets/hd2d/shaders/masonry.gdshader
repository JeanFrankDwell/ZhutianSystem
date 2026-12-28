shader_type spatial;
render_mode unshaded,depth_draw_opaque,cull_disabled;
uniform sampler2D grain : filter_nearest,repeat_enable;
uniform sampler2D relief : filter_nearest,repeat_enable;
uniform sampler2D sprite : filter_nearest,repeat_disable;
uniform vec3 tint=vec3(.5);
uniform vec3 lamp;
uniform float face=1.;
uniform float walk=0.;
uniform int kind=0;
varying vec3 pos;
varying vec3 norm;
void vertex(){
 pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 norm=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment(){
 vec3 p=floor(pos*46.)/46.;
 vec2 st=abs(norm.y)>.6?p.xz:vec2(p.x+p.z,p.y);
 vec2 uv=st*vec2(.145,.31);
 if(kind==1)uv*=vec2(.43,2.7);
 vec3 g=texture(grain,uv).rgb;
 vec3 m=texture(relief,uv).rgb*2.-1.;
 vec3 n=normalize(norm+vec3(m.x,m.z-.88,m.y)*.26);
 float sun=dot(n,normalize(vec3(.62,.81,-.13)));
 float band=sun>.62?1.:(sun>.03?.56:.12);
 float shade=smoothstep(.11,.78,texture(grain,p.xz*.14+vec2(.1,.02)).r);
 vec3 col=tint*(.79+g.r*.35+g.g*.19)*(.55+.5*band);
 col*=vec3(.61,.74,1.)+vec3(.76,.49,.14)*band*shade;
 if(kind==1)col*=.9+.11*sin(150.*p.z+g.r*17.)+.09*sin(p.z*70.+p.x);
 float dist=length(vec2(abs(pos.x)-lamp.x,pos.z-lamp.z));
 col+=vec3(1.,.43,.10)*exp(-dist*1.65)*(.45+.05*sin(TIME*4.));
 if(kind==3)col=vec3(1.,.45+.38*g.r,.13+.12*g.g)*(1.+.05*sin(3.*TIME));
 if(kind==4)col*=.8+g.r*.65;
 if(kind==0 || kind==1){
  vec2 d=pos.xz-vec2(walk,.93);
  float ct=exp(-dot(d*vec2(2.9,8.),d*vec2(2.9,8.)));
  vec2 q=vec2(.5+(d.x+1.04*d.y)/1.30,1.-d.y*1.12);
  if(face<0.)q.x=1.-q.x;
  float sh=0.;
  if(q.y>0. && q.y<1. && q.x>0. && q.x<1.){
   for(int i=0;i<12;i++){
    float a=float(i)*2.4;
    sh+=texture(sprite,q+vec2(cos(a),sin(a))*.019*sqrt(float(i))).a/12.;
   }
  }
  col=mix(col,vec3(.055,.045,.105),max(ct*.88,sh*.59));
 }
 ALBEDO=col;
    if (!OUTPUT_IS_SRGB) ALBEDO = pow(max(ALBEDO, vec3(0.0)), vec3(2.2));
}
