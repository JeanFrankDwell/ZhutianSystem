uniform sampler2D cloud_normal : repeat_enable, filter_linear_mipmap;
uniform vec3 cloud_light;
uniform vec3 shadow;
uniform vec3 mist;
uniform vec3 crest;
uniform vec3 horizon;
uniform float night;

vec3 cloud_radiance(vec3 normal, vec3 eye, vec3 point, vec2 offset, float fog) {
	vec3 uv = (point - vec3(offset.x,0.,offset.y)) / 14.0;
	vec3 weights = normal * normal;
	weights *= weights;
	weights /= dot(weights, vec3(1.0));
	vec2 side = texture(cloud_normal, uv.zy).rg * 2.0 - 1.0;
	vec2 top = texture(cloud_normal, uv.xz).rg * 2.0 - 1.0;
	vec2 front = texture(cloud_normal, uv.xy).rg * 2.0 - 1.0;
	vec3 relief = vec3(0.0,side.yx)*weights.x + vec3(top.x,0.0,top.y)*weights.y + vec3(front,0.0)*weights.z;
	vec3 facing = normalize(normal + 0.09 * (relief - normal * dot(relief, normal)));
	float altitude = smoothstep(-6.0, 0.0, point.y);
	vec3 band_light = normalize(cloud_light + vec3(-0.32, 0.82, 0.47) * 0.6);
	float diffuse = dot(facing, band_light);
	float height_edge = max(fwidth(altitude) * 0.75, 0.002);
	float height_band = smoothstep(0.34 - height_edge, 0.34 + height_edge, altitude);
	float tone = diffuse + 0.10 * height_band;
	// Narrow transitions anti-alias the two cel boundaries without softening the bands.
	float edge = clamp(fwidth(tone) * 0.75, 0.045, 0.11);
	float shade_band = smoothstep(0.08 - edge, 0.08 + edge, tone);
	float light_band = smoothstep(0.72 - edge, 0.72 + edge, tone);
	vec3 shade = mix(shadow, mist, mix(0.58, 0.56, night));
	vec3 glow = mix(mist, crest, 0.48);
	vec3 body = mix(shade, mist, shade_band);
	body = mix(body, glow, light_band);
	return mix(body, horizon, fog);
}
