shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// V4 Octopath-Grade Anti-Crawl HD-2D Layer Shader!
// - STRICTLY OPAQUE CUTOUT (zero ALPHA write -> 100% hardware Z-buffer sorting!)
// - Alpha-weighted Sharp-Bilinear pixel filtering (100% razor-sharp pixel blocks inside texels,
//   1-screen-pixel boundary AA at 1920x1080 -> ZERO rotating pixel-crawling / brick-wall Moire!)
// - Anti-aliased 3-band arcade lighting + smooth-stepped attenuation + organic non-periodic firelight
//   (ZERO rhythmic water-wave pulsing on the firelit brick wall!)
// - Post-lighting Grounded Hero Contact Shadow + Dynamic Swinging Street-Lantern Cast Shadow

uniform sampler2D albedo_tex : filter_nearest, repeat_disable;
uniform sampler2D normal_tex_pixel : filter_nearest, repeat_disable;
uniform sampler2D normal_tex_smooth : filter_linear, repeat_disable;
uniform sampler2D emissive_tex : filter_nearest, repeat_disable;
uniform sampler2D depth_tex : filter_nearest, repeat_disable;
uniform sampler2D noise_tex : filter_linear, repeat_enable;

uniform int u_mode = 2; // 0=Flat, 1=Pitfall#2 Plastic, 2=Final HD-2D, 3=Normal X-Ray, 4=Depth X-Ray
uniform float layer_id = 0.0; // 0=Sky/Mtn/Fjord, 1=Village, 2=Bridge, 3=NearProps, 4=FGBranches
uniform float u_time = 0.0;
uniform float u_haze_amount = 0.0;
uniform vec3 u_haze_color = vec3(0.08, 0.13, 0.25);
uniform float u_frame_alpha = 0.0;
uniform vec3 u_frame_color = vec3(0.24, 0.88, 1.0);
uniform float u_sway_amp = 0.0;

uniform vec3 u_hero_light_pos = vec3(0.0, -0.50, 0.56);
uniform vec3 u_hero_feet_pos = vec3(0.0, -1.07, 0.28);
uniform float u_hero_vis = 1.0;
uniform float u_hero_light_power = 1.45;
uniform vec3 u_lantern_0 = vec3(-2.697, 0.172, 0.22);
uniform vec3 u_lantern_1 = vec3(-0.019, 0.172, 0.22);
uniform vec3 u_lantern_2 = vec3( 2.678, 0.172, 0.22);
uniform vec3 u_brazier_pos = vec3(-3.39, -1.55, 1.05);
uniform float u_lantern_0_str = 1.0;
uniform float u_lantern_1_str = 1.0;
uniform float u_lantern_2_str = 1.0;
uniform float u_brazier_str = 1.0;
uniform float u_water_y = 0.492;
uniform vec2 u_shadow_uv_y = vec2(0.620, 0.680);
uniform float u_ambient_boost = 1.0;
uniform float u_is_custom = 0.0;

varying vec3 v_world_pos;

const vec2 TEX_SIZE = vec2(640.0, 360.0);
const vec2 INV_TEX_SIZE = vec2(1.0 / 640.0, 1.0 / 360.0);

// Alpha-weighted Sharp-Bilinear pixel-art sampler (Octopath / t3ssel8r anti-crawl standard):
// Keeps 100% razor-sharp integer blocks inside every texel, smooths ONLY the 1-screen-pixel border
// when the 3D card rotates -> ZERO staircase crawling on bridge edges & mortar lines, ZERO dark halos!
vec4 sample_sharp_rgba(sampler2D tex, vec2 uv) {
    vec2 tc = uv * TEX_SIZE - 0.5;
    vec2 i = floor(tc);
    vec2 f = tc - i;
    vec2 fw = max(fwidth(tc), vec2(0.001));
    vec2 w = clamp((f - 0.5) / fw + 0.5, 0.0, 1.0);

    vec2 uv00 = clamp((i + vec2(0.5, 0.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));
    vec2 uv10 = clamp((i + vec2(1.5, 0.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));
    vec2 uv01 = clamp((i + vec2(0.5, 1.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));
    vec2 uv11 = clamp((i + vec2(1.5, 1.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));

    vec4 c00 = texture(tex, uv00);
    vec4 c10 = texture(tex, uv10);
    vec4 c01 = texture(tex, uv01);
    vec4 c11 = texture(tex, uv11);

    float w00 = (1.0 - w.x) * (1.0 - w.y);
    float w10 = w.x * (1.0 - w.y);
    float w01 = (1.0 - w.x) * w.y;
    float w11 = w.x * w.y;

    float a_out = c00.a * w00 + c10.a * w10 + c01.a * w01 + c11.a * w11;
    vec3 rgb_sum = c00.rgb * (c00.a * w00) + c10.rgb * (c10.a * w10)
                 + c01.rgb * (c01.a * w01) + c11.rgb * (c11.a * w11);
    vec3 rgb_out = (a_out > 0.001) ? (rgb_sum / a_out) : c00.rgb;
    return vec4(rgb_out, a_out);
}

vec3 sample_sharp_rgb(sampler2D tex, vec2 uv) {
    vec2 tc = uv * TEX_SIZE - 0.5;
    vec2 i = floor(tc);
    vec2 f = tc - i;
    vec2 fw = max(fwidth(tc), vec2(0.001));
    vec2 w = clamp((f - 0.5) / fw + 0.5, 0.0, 1.0);

    vec2 uv00 = clamp((i + vec2(0.5, 0.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));
    vec2 uv10 = clamp((i + vec2(1.5, 0.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));
    vec2 uv01 = clamp((i + vec2(0.5, 1.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));
    vec2 uv11 = clamp((i + vec2(1.5, 1.5)) * INV_TEX_SIZE, vec2(0.0005), vec2(0.9995));

    vec3 c00 = texture(tex, uv00).rgb;
    vec3 c10 = texture(tex, uv10).rgb;
    vec3 c01 = texture(tex, uv01).rgb;
    vec3 c11 = texture(tex, uv11).rgb;
    return mix(mix(c00, c10, w.x), mix(c01, c11, w.x), w.y);
}

// Crisp 3-band arcade diffuse with micro-AA transition (preserves blocky look, kills 1px pop on orbit!)
float quantize_3band(float ndl) {
    return 0.08 + 0.42 * smoothstep(0.19, 0.25, ndl) + 0.50 * smoothstep(0.53, 0.59, ndl);
}

// Smooth-stepped 6-band attenuation (crisp retro bands without hard ring strobe on light flicker!)
float smooth_step_bands(float x, float bands) {
    float s = clamp(x, 0.0, 1.0) * bands;
    return (floor(s) + smoothstep(0.32, 0.68, fract(s))) / bands;
}

vec3 calc_point_3band(vec3 wp, vec3 N, vec3 lp, vec3 col, float radius, float power) {
    vec3 delta = lp - wp;
    vec3 d_scaled = vec3(delta.x, delta.y, delta.z * 0.65);
    float dist = length(d_scaled);
    float atten = clamp(1.0 - dist / radius, 0.0, 1.0);
    float atten_q = smooth_step_bands(atten * atten, 6.0);
    vec3 L = normalize(vec3(delta.x, delta.y, max(delta.z, 0.32)));
    float ndl = max(dot(N, L), 0.0);
    return col * quantize_3band(ndl) * atten_q * power;
}

vec3 calc_point_plastic(vec3 wp, vec3 N, vec3 V, vec3 lp, vec3 col, float radius, float power) {
    vec3 delta = lp - wp;
    float atten = pow(clamp(1.0 - length(delta) / radius, 0.0, 1.0), 1.45);
    vec3 L = normalize(vec3(delta.x, delta.y, max(delta.z, 0.28)));
    float diff = max(dot(N, L), 0.0);
    vec3 H = normalize(L + V);
    float spec = pow(max(dot(N, H), 0.0), 10.0) * 1.40;
    return (col * diff * 0.78 + vec3(0.95, 0.90, 0.85) * spec) * atten * power;
}

uniform int profile=0;
uniform float waterway=0.;
void vertex() {
    vec3 pos = VERTEX;
    if (u_sway_amp > 0.0001) {
        pos.x += sin(u_time * 1.8 + UV.x * 6.5) * u_sway_amp * (1.0 - UV.y);
        pos.y += cos(u_time * 1.4 + UV.x * 4.8) * u_sway_amp * 0.32 * (1.0 - UV.y);
    }
    if(abs(layer_id-2.)<.1){
        float side=abs(UV.x-.5);
        float roof=smoothstep(.22,.55,UV.y)*smoothstep(.06,.31,side);
        float ridge=1.-abs(fract(UV.x*8.)*2.-1.);
        float z=-.58*(1.-smoothstep(.35,.76,UV.y));
        if(profile==1)z+=roof*(.36+.16*ridge)-.08;
        if(profile==2)z+=.34*(1.-smoothstep(.08,.28,side))*(1.-smoothstep(.5,.75,UV.y));
        if(profile==3)z+=.14*(sin(UV.x*26.)+sin(UV.y*12.))*smoothstep(.2,.55,UV.y);
        pos.xy*=1.-z*.1;
        pos.y+=.022*z;
        pos.z+=min(.07,z);
    }
    VERTEX = pos;
    v_world_pos = (MODEL_MATRIX * vec4(pos, 1.0)).xyz;
}

void fragment() {
    vec2 uv = UV;
    float fjord_blend = (layer_id < 0.5 && u_water_y < 0.99) ? smoothstep(u_water_y, u_water_y + 0.086, uv.y) : 0.0;
    vec4 alb = sample_sharp_rgba(albedo_tex, uv);

    float border_d = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y) * (9.0 / 16.0));
    bool is_frame = (u_frame_alpha > 0.01) && (border_d < 0.0046);
    if (alb.a < 0.5 && !is_frame) {
        discard;
    }

    if (u_mode == 3) {
        vec3 n_vis = sample_sharp_rgb(normal_tex_pixel, uv);
        ALBEDO = is_frame ? mix(n_vis, u_frame_color, u_frame_alpha) : n_vis;
    } else if (u_mode == 4) {
        float d_val = sample_sharp_rgb(depth_tex, uv).r;
        vec3 d_col = mix(vec3(0.05, 0.08, 0.16), vec3(0.88, 0.96, 1.0), d_val);
        ALBEDO = is_frame ? mix(d_col, u_frame_color, u_frame_alpha) : d_col;
    } else if (u_mode == 0) {
        ALBEDO = is_frame ? mix(alb.rgb, u_frame_color, u_frame_alpha) : alb.rgb;
    } else if (u_mode == 1) {
        vec3 n_raw = texture(normal_tex_smooth, uv).rgb * 2.0 - 1.0;
        vec3 N = normalize(vec3(n_raw.x, n_raw.y, max(n_raw.z, 0.18)));
        vec3 V = normalize(CAMERA_POSITION_WORLD - v_world_pos);
        float flick = 0.96 + 0.04 * sin(u_time * 7.3);
        vec3 lit = alb.rgb * vec3(0.32, 0.34, 0.42);
        vec3 moon_dir = normalize(vec3(0.42, 0.74, 0.52));
        vec3 H_m = normalize(moon_dir + V);
        lit += alb.rgb * vec3(0.46, 0.56, 0.78) * max(dot(N, moon_dir), 0.0) * 0.65
             + vec3(0.78, 0.86, 0.98) * pow(max(dot(N, H_m), 0.0), 9.0) * 0.72;
        lit += calc_point_plastic(v_world_pos, N, V, u_hero_light_pos, alb.rgb * vec3(1.15, 0.82, 0.44), 4.0, u_hero_light_power * flick);
        lit += calc_point_plastic(v_world_pos, N, V, u_lantern_0, alb.rgb * vec3(1.0, 0.72, 0.36), 2.8, 0.95 * flick);
        lit += calc_point_plastic(v_world_pos, N, V, u_lantern_1, alb.rgb * vec3(1.0, 0.72, 0.36), 2.8, 0.95 * flick);
        lit += calc_point_plastic(v_world_pos, N, V, u_lantern_2, alb.rgb * vec3(1.0, 0.72, 0.36), 2.8, 0.95 * flick);
        lit += calc_point_plastic(v_world_pos, N, V, u_brazier_pos, alb.rgb * vec3(1.0, 0.58, 0.25), 2.4, 0.95);
        lit = mix(lit, vec3(dot(lit, vec3(0.299, 0.587, 0.114))), 0.18);
        ALBEDO = is_frame ? mix(clamp(lit, 0.0, 1.0), u_frame_color, u_frame_alpha) : clamp(lit, 0.0, 1.0);
    } else {
        vec3 n_raw = sample_sharp_rgb(normal_tex_pixel, uv) * 2.0 - 1.0;
        vec3 N = normalize(vec3(n_raw.x, n_raw.y, max(n_raw.z, 0.20)));
        float emi = sample_sharp_rgb(emissive_tex, uv).r;

        // Subtle, organic, multi-frequency warm flame breath (ZERO rhythmic water-wave pulsing on bricks!)
        float flick_h  = 0.96 + 0.024 * sin(u_time * 7.1) + 0.014 * sin(u_time * 13.7 + 1.3);
        float flick_l0 = 0.97 + 0.018 * sin(u_time * 4.3 + 0.2) + 0.010 * sin(u_time * 9.7);
        float flick_l1 = 0.97 + 0.018 * sin(u_time * 4.9 + 2.1) + 0.010 * sin(u_time * 8.9);
        float flick_l2 = 0.97 + 0.018 * sin(u_time * 4.1 + 4.0) + 0.010 * sin(u_time * 10.3);
        float flick_b  = 0.94 + 0.030 * sin(u_time * 7.9 + 0.6) + 0.018 * sin(u_time * 14.3 + 2.1) + 0.012 * sin(u_time * 22.1);

        vec3 base = alb.rgb;
        vec3 col = base;
        bool is_sky = (layer_id < 0.5) && (uv.y < 0.36) && (texture(depth_tex, uv).r < 0.06);

        if (!is_sky) {
            if (u_is_custom > 0.5) {
                // Artist-faithful custom scene relighting (preserves painted sunset/day/twilight harmony, ZERO navy blotches or white wall burnout!)
                vec3 c_amb = vec3(0.74, 0.76, 0.84);
                if (layer_id < 0.5) c_amb = vec3(0.96, 0.96, 0.98);
                else if (layer_id > 2.5) c_amb = vec3(0.68, 0.70, 0.78);
                vec3 c_dir = normalize(vec3(0.45, 0.72, 0.58));
                vec3 c_rim = vec3(0.24, 0.22, 0.20) * mix(0.25, 1.0, quantize_3band(max(dot(N, c_dir), 0.0)));
                vec3 c_hero = vec3(0.0);
                if (u_hero_vis > 0.5) {
                    vec3 dh = u_hero_light_pos - v_world_pos;
                    float ah = clamp(1.0 - length(vec3(dh.x, dh.y, dh.z * 0.65)) / 2.65, 0.0, 1.0);
                    float nlh = max(dot(N, normalize(vec3(dh.x, dh.y, max(dh.z, 0.40)))), 0.0);
                    c_hero = vec3(1.05, 0.72, 0.32) * (ah * ah) * mix(0.45, 1.0, quantize_3band(nlh)) * (u_hero_light_power * 0.42 * flick_h);
                }
                vec3 c_lan = vec3(0.0);
                if (layer_id >= 1.5) {
                    if (u_lantern_0_str > 0.05) { float a = clamp(1.0 - length(u_lantern_0 - v_world_pos)/1.65, 0.0, 1.0); c_lan += vec3(1.05, 0.68, 0.28) * (a*a) * 0.36 * u_lantern_0_str * flick_l0; }
                    if (u_lantern_1_str > 0.05) { float a = clamp(1.0 - length(u_lantern_1 - v_world_pos)/1.65, 0.0, 1.0); c_lan += vec3(1.05, 0.68, 0.28) * (a*a) * 0.36 * u_lantern_1_str * flick_l1; }
                    if (u_lantern_2_str > 0.05) { float a = clamp(1.0 - length(u_lantern_2 - v_world_pos)/1.65, 0.0, 1.0); c_lan += vec3(1.05, 0.68, 0.28) * (a*a) * 0.36 * u_lantern_2_str * flick_l2; }
                }
                vec3 raw_c = base * (c_amb + c_rim + c_hero + c_lan);
                col = raw_c / (1.0 + max(raw_c - vec3(0.84), vec3(0.0)) * 1.45);
            } else {
                vec3 ambient = vec3(0.19, 0.25, 0.42);
                if (layer_id < 0.5) ambient = vec3(0.32, 0.40, 0.62);
                else if (layer_id < 1.5) ambient = vec3(0.24, 0.30, 0.48);
                else if (layer_id > 3.5) ambient = vec3(0.16, 0.22, 0.36);

                // 1) Crisp Silver-Blue Crescent Moonlight (from upper-right)
                vec3 moon_dir = normalize(vec3(0.46, 0.76, 0.46));
                float m_ndl = max(dot(N, moon_dir), 0.0);
                vec3 moon_term = vec3(0.34, 0.50, 0.82) * quantize_3band(m_ndl)
                               + vec3(0.18, 0.28, 0.46) * smoothstep(0.67, 0.73, m_ndl);

                // 2) Dynamic Hero Handheld Lantern
                vec3 hero_term = vec3(0.0);
                if (u_hero_vis > 0.5) {
                    hero_term = calc_point_3band(
                        v_world_pos, N, u_hero_light_pos,
                        vec3(1.22, 0.78, 0.28), 3.10, u_hero_light_power * flick_h
                    );
                }

                // 3) 3 Bridge Street Lanterns + Left Blazing Brazier
                vec3 lan_term = vec3(0.0);
                if (layer_id >= 1.5) {
                    if (u_lantern_0_str > 0.01) lan_term += calc_point_3band(v_world_pos, N, u_lantern_0, vec3(1.38, 0.86, 0.28), 2.50, 1.15 * u_lantern_0_str * flick_l0);
                    if (u_lantern_1_str > 0.01) lan_term += calc_point_3band(v_world_pos, N, u_lantern_1, vec3(1.38, 0.86, 0.28), 2.50, 1.15 * u_lantern_1_str * flick_l1);
                    if (u_lantern_2_str > 0.01) lan_term += calc_point_3band(v_world_pos, N, u_lantern_2, vec3(1.38, 0.86, 0.28), 2.50, 1.15 * u_lantern_2_str * flick_l2);
                    if (u_brazier_str > 0.01) lan_term += calc_point_3band(v_world_pos, N, u_brazier_pos, vec3(1.42, 0.62, 0.18), 2.70, 1.24 * u_brazier_str * flick_b);
                }

                // 4) Harbor Tavern & Cottage Warm Window Spill onto surrounding timber & stone quay (Twilight Bridge L1)
                if (layer_id > 0.5 && layer_id < 1.5) {
                    vec2 w_pts[5] = vec2[5](vec2(0.185, 0.420), vec2(0.125, 0.440), vec2(0.360, 0.425), vec2(0.472, 0.442), vec2(0.775, 0.375));
                    for (int i = 0; i < 5; i++) {
                        vec2 dw = (uv - w_pts[i]) * vec2(16.0 / 9.0, 1.0);
                        float wg = exp(-dot(dw, dw) * 34.0);
                        lan_term += vec3(1.05, 0.64, 0.24) * smooth_step_bands(wg, 5.0) * 0.62;
                    }
                }

                vec3 light_sum = (ambient * u_ambient_boost) + moon_term + hero_term + lan_term;
                vec3 light_shaped = light_sum / (1.0 + max(light_sum - vec3(1.20), vec3(0.0)) * 0.68);
                col = base * light_shaped;
            }

            // POST-LIGHTING GROUNDED HERO CONTACT SHADOW + DYNAMIC SWINGING CAST SHADOW on walkable L2 deck!
            if (layer_id > 1.5 && layer_id < 2.5 && u_hero_vis > 0.5 && uv.y > u_shadow_uv_y.x && uv.y < u_shadow_uv_y.y) {
                vec2 d_foot = vec2((v_world_pos.x - u_hero_feet_pos.x) / 0.46, (v_world_pos.y - (u_hero_feet_pos.y + 0.045)) / 0.115);
                float c_sh = 1.0 - smoothstep(0.35, 1.0, length(d_foot));

                float near_lx = u_lantern_1.x;
                if (abs(u_hero_feet_pos.x - u_lantern_0.x) < abs(u_hero_feet_pos.x - near_lx)) near_lx = u_lantern_0.x;
                if (abs(u_hero_feet_pos.x - u_lantern_2.x) < abs(u_hero_feet_pos.x - near_lx)) near_lx = u_lantern_2.x;
                float push_x = clamp((u_hero_feet_pos.x - near_lx) * 0.42, -0.95, 0.95);
                vec2 sh_ctr = vec2(u_hero_feet_pos.x + push_x * 0.75, u_hero_feet_pos.y + 0.075);
                vec2 d_cast = vec2((v_world_pos.x - sh_ctr.x) / (0.52 + abs(push_x) * 0.72), (v_world_pos.y - sh_ctr.y) / 0.145);
                float d_sh = 1.0 - smoothstep(0.22, 1.0, length(d_cast));

                float sh_raw = clamp(max(c_sh * 0.92, d_sh * 0.68), 0.0, 0.92);
                float sh_q = smooth_step_bands(sh_raw, 3.0);
                col = mix(col, vec3(0.05, 0.08, 0.18), sh_q * 0.78);
            }

            // Atmospheric Depth Haze with keep_shade silhouette protection!
            if (u_haze_amount > 0.001) {
                float lum = dot(col, vec3(0.299, 0.587, 0.114));
                float shade_prot = mix(0.55, 1.0, smoothstep(0.06, 0.36, lum));
                float h_grad = clamp((1.0 - uv.y) * 0.55 + 0.45, 0.0, 1.0);
                float hz = u_haze_amount * h_grad * shade_prot;
                col = mix(col, u_haze_color, hz);
            }

            // Seamless cross-fade into deep glassy twilight fjord water on L0 (ZERO horizontal horizon seam!)
            if (fjord_blend > 0.001) {
                float tw = u_time * 0.90;
                vec2 nuv1 = vec2(uv.x * 2.4 + tw * 0.045, uv.y * 6.5 - tw * 0.090);
                vec2 nuv2 = vec2(uv.x * 4.2 - tw * 0.032, uv.y * 10.5 + tw * 0.065);
                vec3 ns1 = texture(noise_tex, nuv1).rgb;
                vec3 ns2 = texture(noise_tex, nuv2).rgb;
                float wave_n = ns1.r * 0.58 + ns2.g * 0.42;
                float dx_uv = ((ns1.g - 0.5) * 1.3 + (ns2.r - 0.5) * 0.9) * (2.6 / 640.0) * fjord_blend;
                vec2 wuv = clamp(uv + vec2(dx_uv, 0.0), vec2(0.002), vec2(0.998));

                // Smooth vertical depth tint: misty lighter horizon transitioning organically into deep foreground canal!
                float depth_grad = smoothstep(0.50, 0.80, uv.y);
                vec3 water_tint = mix(vec3(0.54, 0.64, 0.86), vec3(0.38, 0.46, 0.70), depth_grad);
                vec3 water = sample_sharp_rgb(albedo_tex, wuv) * water_tint;
                float trough = smoothstep(0.45, 0.20, wave_n);
                water *= mix(1.0, 0.78, trough * depth_grad);
                float glint = smoothstep(0.60, 0.78, wave_n);
                water += vec3(0.20, 0.34, 0.56) * glint * 0.32 * fjord_blend;

                // Organic broken silver crescent-moon shimmer track across open fjord bay (x ~ 0.65)
                float dx_m = abs(uv.x - 0.648 + (ns1.g - 0.5) * 0.024);
                float m_track = exp(-dx_m * dx_m * 185.0) * smoothstep(0.50, 0.72, uv.y) * smoothstep(0.98, 0.72, uv.y);
                float m_sparkle = smoothstep(0.42, 0.74, wave_n);
                water += vec3(0.78, 0.90, 1.0) * m_track * (0.24 + 0.76 * m_sparkle) * 0.68;

                col = mix(col, water, fjord_blend);
            }
        }

        // Preserve & boost blazing warm emissives (lantern flames, tavern windows, brazier fire, moon!)
        if (emi > 0.05) {
            vec3 glow_col = max(base * 1.55, vec3(1.0, 0.84, 0.44) * (0.90 + 0.30 * emi));
            col = mix(col, glow_col, clamp(emi * 1.25, 0.0, 1.0));
        }

        // Sky Crescent Moon luminous halo on L0!
        if (is_sky) {
            vec2 dm = (uv - vec2(0.650, 0.142)) * vec2(16.0 / 9.0, 1.0);
            float mh = exp(-dot(dm, dm) * 24.0);
            col += vec3(0.54, 0.70, 0.96) * mh * 0.36;
        }

        if (is_frame) {
            col = mix(col, u_frame_color, u_frame_alpha);
            if (alb.a < 0.5) {
                col = u_frame_color * (0.75 + 0.25 * sin(u_time * 4.0 + uv.x * 12.0));
            }
        }

        col=mix(col,alb.rgb,.66)*vec3(1.02,.978,.966);
        if(waterway>.5 && layer_id==2. && uv.y>.42 && uv.x>.40 && uv.x<.91 && alb.g>alb.r*1.32 && alb.b>alb.r*1.34){
            vec2 ripple=texture(noise_tex,uv*vec2(4.,11.)+u_time*vec2(.06,.16)).rg-.5;
            vec2 reflected=vec2(uv.x, .88-uv.y*.82)+ripple*vec2(.026,.096);
            col=mix(col,texture(albedo_tex,reflected).rgb,.18)+vec3(.93,.61,.21)*smoothstep(.26,.41,ripple.x);
        }
        ALBEDO=clamp(col,0.,1.);
    }
    if (!OUTPUT_IS_SRGB) ALBEDO = pow(max(ALBEDO, vec3(0.0)), vec3(2.2));
}
