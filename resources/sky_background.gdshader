shader_type canvas_item;
// 主世界星空 / 云海背景（程序化绘制，原创，不依赖外部美术素材）

uniform vec4 color_top : source_color = vec4(0.04, 0.04, 0.14, 1.0);
uniform vec4 color_mid : source_color = vec4(0.10, 0.08, 0.26, 1.0);
uniform vec4 color_bottom : source_color = vec4(0.07, 0.16, 0.27, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void fragment() {
	vec2 uv = UV;
	// 夜空渐变：深靛蓝 -> 星紫 -> 青蓝云海
	vec3 col = mix(color_top.rgb, color_mid.rgb, smoothstep(0.0, 0.58, uv.y));
	col = mix(col, color_bottom.rgb, smoothstep(0.55, 1.0, uv.y));

	// 星云带
	float nebula = sin(uv.x * 4.0 + TIME * 0.03) * sin(uv.y * 6.0 - TIME * 0.02);
	col += vec3(0.10, 0.07, 0.20) * (nebula * 0.5 + 0.5) * 0.45;

	// 星星（网格化随机散点 + 闪烁）
	vec2 grid = uv * vec2(84.0, 48.0);
	vec2 cell = floor(grid);
	vec2 f = fract(grid) - 0.5;
	float rnd = hash(cell);
	if (rnd > 0.87) {
		vec2 offset = vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5;
		float d = length(f - offset * 0.6);
		float twinkle = 0.55 + 0.45 * sin(TIME * (1.0 + rnd * 3.0) + rnd * 40.0);
		float star = smoothstep(0.11, 0.0, d) * twinkle;
		col += vec3(0.86, 0.90, 1.0) * star;
	}

	// 云海：底部缓慢流动的淡云层
	float cloud_wave = sin(uv.x * 7.0 + TIME * 0.05 + sin(uv.y * 5.0) * 1.5) * 0.5 + 0.5;
	float cloud_mask = smoothstep(0.62, 1.0, uv.y);
	col += vec3(0.16, 0.22, 0.36) * cloud_wave * cloud_mask * 0.42;

	COLOR = vec4(col, 1.0);
}
