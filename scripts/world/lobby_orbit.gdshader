shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, specular_disabled;

uniform vec3 tint = vec3(1.0);
instance uniform float selected = 0.0;
instance uniform float glow_strength = 0.0;

void fragment() {
	ALBEDO = COLOR.rgb * COLOR.rgb * tint;
	EMISSION = ALBEDO * vec3(0.44,0.49,0.60) + selected * vec3(0.38,0.19,0.025);
	EMISSION += COLOR.rgb * COLOR.rgb * glow_strength;
}

void light() {
	float sun = dot(NORMAL, LIGHT);
	float diffuse = 0.17 * smoothstep(-0.1,0.0,sun) + 0.35 * smoothstep(0.0,0.38,sun)
		+ 0.19 * smoothstep(0.58,0.8,sun);
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += vec3(diffuse * ATTENUATION);
	} else {
		// 火光不应再乘一次月光的蓝色环境色。
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * max(sun, 0.0) / (PI * max(tint, vec3(0.1)));
	}
}
