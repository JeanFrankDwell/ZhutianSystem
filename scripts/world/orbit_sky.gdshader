shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform sampler2D mountains : filter_linear;
uniform vec3 zenith;
uniform vec3 horizon;
uniform vec3 disc;
uniform vec3 ridge;
uniform float night;
uniform float tilt;
uniform vec3 source;

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.00001, 1.);
}

void fragment() {
	vec2 point = (SCREEN_UV - 0.5) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, -1.) * 25.6;
	point.y -= tilt;
	vec3 sky = mix(horizon, zenith, smoothstep(-1.,14.,point.y));
	vec3 local = mat3(VIEW_MATRIX) * source;
	float radius = length(point - vec2(local.x * 16.0, source.y * 12.0));
	radius += 32.0 * smoothstep(0.0, 0.45, local.z);
	sky = mix(sky,disc,(.49-.28*night)*exp(-radius*.39));
	sky = mix(sky,disc,1.-smoothstep(1.43,1.48,radius));
	sky += disc*.095*(1.-smoothstep(.01,.045,abs(radius-1.75)));
	vec2 cell = point*1.6;
	float seed = fract(sin(dot(floor(cell),vec2(13.81,76.37)))*4278.34);
	float star = length(fract(cell)-.18-.62*fract(vec2(seed*58.,seed*17.)));
	sky += night*step(.81,seed)*smoothstep(1.9,3.,radius)*(1.-smoothstep(.0,.055,star));
	float peak = texture(mountains,vec2(.5+point.x/84.,.5-point.y/25.6)).r;
	ALBEDO = mix(sky,ridge,peak*peak*.56);
}
