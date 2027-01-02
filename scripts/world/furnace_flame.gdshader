shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float night = 0.0;
instance uniform float selected = 0.0;
instance uniform float glow_strength = 0.0;
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	// 炉口是局部原点。顶点色中的绿通道区分原模型的内外焰。
	float height = clamp(local_pos.y / 0.85, 0.0, 1.0);
	float core = 1.0 - smoothstep(0.02, 0.42, length(local_pos.xz));
	float heat = clamp(0.73 - height * 0.68 + 0.22 * core + 0.55 * (COLOR.g - 0.55), 0.0, 1.0);
	vec3 ember = vec3(0.65, 0.042, 0.008);
	vec3 amber = vec3(1.0, 0.22, 0.022);
	vec3 flame = mix(ember, amber, smoothstep(0.0, 0.65, heat));
	flame = mix(flame, vec3(1.0, 0.77, 0.29), smoothstep(0.57, 1.0, heat));
	ALBEDO = flame * glow_strength * mix(1.38, 1.0, night) + selected * vec3(0.22, 0.1, 0.015);
}
