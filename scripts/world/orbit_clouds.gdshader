shader_type spatial;
render_mode unshaded, cull_back, depth_draw_always;
#include "res://scripts/world/cloud_opacity.gdshaderinc"
#include "res://scripts/world/cloud_lighting.gdshaderinc"
uniform vec2 drift;
uniform float bank_scale;
varying vec3 world;

void vertex() {
	vec3 scale = vec3(bank_scale, 1.14, bank_scale);
	VERTEX *= scale;
	NORMAL = normalize(NORMAL / scale);
	vec2 shift = mod(MODEL_MATRIX[3].xz + drift * (TIME / 3600.0) + 42.0,84.0) - 42.0;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * vec3(shift.x - MODEL_MATRIX[3].x,0.,shift.y - MODEL_MATRIX[3].z);
	world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	vec3 facing = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	ALPHA = cloud_opacity(dot(facing, INV_VIEW_MATRIX[2].xyz));
	float distance_fog = smoothstep(11.,30.,length(world.xz)) * mix(.12,.72,smoothstep(-8.,12.,-world.x-world.z));
	ALBEDO = cloud_radiance(facing,INV_VIEW_MATRIX[2].xyz,world,drift*(TIME/3600.),distance_fog);
}
