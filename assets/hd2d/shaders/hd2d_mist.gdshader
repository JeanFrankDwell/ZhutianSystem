shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// V4 Smooth Domain-Warped 3D Drifting Alpine Valley & River Mist (GDQuest clouds2D pattern)!
// Zero UV-space Bayer checkerboard -> glides smoothly through 3D Z-gaps with ZERO Moire on camera orbit!

uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform float u_time = 0.0;
uniform float u_drift_speed = 0.028;
uniform float u_y_top = 0.25;
uniform float u_y_bot = 0.58;
uniform float u_opacity = 0.44;
uniform vec3 u_mist_color = vec3(0.42, 0.58, 0.86);
uniform vec3 u_warm_tint = vec3(1.0, 0.72, 0.34);
uniform float u_warm_boost = 0.0;
uniform float u_seed = 0.0;

void fragment() {
    vec2 suv = UV;
    if (suv.y < u_y_top || suv.y > u_y_bot) {
        discard;
    }

    float vy = (suv.y - u_y_top) / max(0.001, u_y_bot - u_y_top);
    float env_v = pow(clamp(sin(vy * 3.14159265), 0.0, 1.0), 1.15);
    float env_h = smoothstep(0.0, 0.08, suv.x) * smoothstep(1.0, 0.92, suv.x);

    vec2 uv2 = vec2(suv.x * 1.4 - u_time * (u_drift_speed * 0.65) + u_seed, suv.y * 2.2 + u_time * 0.006);
    float n2 = texture(noise_tex, uv2).g;
    vec2 uv1 = vec2(suv.x * 2.1 - u_time * u_drift_speed + n2 * 0.08 + u_seed * 1.7, suv.y * 3.0 + n2 * 0.06);
    float n1 = texture(noise_tex, uv1).r;
    float cloud = n1 * 0.68 + n2 * 0.32;

    float wisp = smoothstep(0.30, 0.78, cloud) * env_v * env_h;
    if (wisp < 0.02) {
        discard;
    }

    float moon_glow = exp(-pow((suv.x - 0.58) * 2.8, 2.0));
    vec3 col = mix(u_mist_color, vec3(0.68, 0.82, 1.0), moon_glow * 0.45);
    if (u_warm_boost > 0.01) {
        float l_near = exp(-pow((suv.x - 0.280) * 8.5, 2.0))
                     + exp(-pow((suv.x - 0.498) * 8.5, 2.0))
                     + exp(-pow((suv.x - 0.719) * 8.5, 2.0));
        col = mix(col, u_warm_tint, clamp(l_near * u_warm_boost, 0.0, 0.55));
    }

    ALBEDO = col;
    ALPHA = wisp * u_opacity;
    if (!OUTPUT_IS_SRGB) ALBEDO = pow(max(ALBEDO, vec3(0.0)), vec3(2.2));
}
