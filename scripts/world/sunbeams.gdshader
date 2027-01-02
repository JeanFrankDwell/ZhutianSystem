shader_type canvas_item;
render_mode unshaded, blend_add;

uniform vec2 direction;
uniform float strength;
uniform vec4 radiance : source_color;

float band(float x, float width) {
	return 1.0 - smoothstep(width * 0.24, width, abs(x));
}

void fragment() {
	vec2 p = (UV - 0.5) * 4.0;
	vec2 axis = vec2(-direction.x, max(direction.y, 0.28));
	axis = normalize(axis);
	float along = dot(p, axis);
	float across = dot(p, vec2(axis.y, -axis.x));
	// Slowly drifting gaps in a high cloud bank. The ribbons widen downrange.
	float x = across / max(0.5, 1.0 + 0.32 * along) + 0.045 * sin(TIME * 0.13);
	float beams = band(x + 0.32, 0.18) * 0.53 + band(x + 0.235, 0.045)
		+ band(x + 0.16, 0.016) * 0.56 + band(x - 0.11, 0.082) * 0.68
		+ band(x - 0.21, 0.026) * 0.34 + band(x - 0.54, 0.14) * 0.59;
	float dust = 0.84 + 0.1 * sin(x * 105.0 + TIME * 0.21) + 0.06 * sin(x * 251.0 - TIME * 0.31);
	float fade = 1.0 - smoothstep(-0.52, 0.63, along + 0.11 * sin(x * 24.0));
	COLOR = vec4(radiance.rgb, strength * beams * dust * fade * smoothstep(-1.65, -0.64, along));
}