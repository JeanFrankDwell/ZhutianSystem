shader_type canvas_item;
render_mode unshaded;

uniform bool shade;
uniform float shape;
uniform vec2 center;
uniform vec2 extent;
uniform float sun_x;

float bank(vec2 p) {
	p.y += 0.038 * sin(6.0 * p.x + shape * 2.3);
	p.x *= 1.0 - 0.055 * shape;
	float d = length(p - vec2(-0.14,-0.07)) - 0.30;
	d = min(d, length(p - vec2(0.16,0.02)) - 0.265);
	d = min(d, length(p - vec2(-0.48,0.07)) - 0.19);
	d = min(d, length(p - vec2(0.47,0.08)) - 0.15);
	d = min(d, length((p-vec2(-0.05,0.17))*vec2(0.23,1.0)) - 0.14);
	return d + 0.007 * sin(p.x*31.0+p.y*18.0) + 0.005 * sin(p.y*45.0-p.x*16.0);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(1.86,1.0);
	float d = bank(p);
	if (shade) {
		vec2 ground = center + (UV - 0.5) * extent;
		float land = 1.0 - smoothstep(332.,435.,length(ground * vec2(1.0,2.0)));
		COLOR = vec4(0.08,0.14,0.29,COLOR.a * land * (1.0-smoothstep(-0.18,0.17,d)));
	} else {
		float rim = bank(p + vec2(sun_x,-1.0)*0.055) - d;
		float light = smoothstep(-0.046,0.022,rim - p.y*0.15);
		vec3 body = mix(vec3(0.71,0.82,0.96),vec3(1.0),light);
		COLOR *= vec4(body, 1.0-smoothstep(-0.055,0.055,d));
	}
}