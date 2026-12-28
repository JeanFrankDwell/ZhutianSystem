shader_type canvas_item;

// V4 Octopath-Grade 1920x1080 Native HD-2D Post-Compositor!
// - Samples native 1920x1080 Sharp-Bilinear SubViewport (100% crisp pixel blocks, ZERO rotating edge crawl!)
// - Smooth warm multi-ring emissive bloom (only true flames/lanterns/windows/moon bloom -> ZERO brick wall pulse!)
// - Silky multi-ribbon slanted crescent moon volumetric god-rays + warm hero lantern glow
// - Crisp 640x360 pixel-locked floating golden fireflies & rising brazier sparks
// - Top/bottom-only Octopath Tilt-Shift DoF + split-screen laser compare

uniform sampler2D vp_main : filter_linear, repeat_disable;
uniform sampler2D vp_alt : filter_linear, repeat_disable;
uniform float u_time = 0.0;
uniform float u_dof_strength = 0.60;
uniform float u_bloom_strength = 0.52;
uniform float u_embers_strength = 1.0;
uniform float u_godrays_strength = 1.0;
uniform float u_split_x = -1.0;
uniform float u_split_tilt = 0.0;
uniform vec3 u_laser_color = vec3(0.28, 0.90, 1.0);
uniform vec2 u_hero_uv = vec2(0.5, 0.62);
uniform float u_hero_aura = 1.0;
uniform vec2 u_sky_light_uv = vec2(0.650, 0.140);
uniform vec3 u_godray_color = vec3(0.48, 0.68, 0.96);

vec3 bright_extract(sampler2D tex, vec2 uv) {
    vec3 c = texture(tex, clamp(uv, vec2(0.0), vec2(1.0))).rgb;
    float lum = dot(c, vec3(0.299, 0.587, 0.114));
    float hi = max(c.r, max(c.g, c.b));
    // Clean threshold (0.82..0.99) extracts real blazing flames, lamps, tavern windows & moon — NEVER pulsing lit bricks!
    float warm_boost = 0.72 + 0.48 * clamp(c.r - c.b, 0.0, 1.0);
    float mask = smoothstep(0.82, 0.99, max(lum, hi * 0.94)) * warm_boost;
    return c * mask;
}

vec3 sample_bloom(sampler2D tex, vec2 uv) {
    vec2 px = vec2(1.0 / 640.0, 1.0 / 360.0);
    vec3 acc = bright_extract(tex, uv) * 0.20;
    acc += bright_extract(tex, uv + vec2( 2.0,  0.0) * px) * 0.085;
    acc += bright_extract(tex, uv + vec2(-2.0,  0.0) * px) * 0.085;
    acc += bright_extract(tex, uv + vec2( 0.0,  2.0) * px) * 0.085;
    acc += bright_extract(tex, uv + vec2( 0.0, -2.0) * px) * 0.085;
    acc += bright_extract(tex, uv + vec2( 2.0,  2.0) * px) * 0.055;
    acc += bright_extract(tex, uv + vec2(-2.0,  2.0) * px) * 0.055;
    acc += bright_extract(tex, uv + vec2( 2.0, -2.0) * px) * 0.055;
    acc += bright_extract(tex, uv + vec2(-2.0, -2.0) * px) * 0.055;
    acc += bright_extract(tex, uv + vec2( 5.0,  0.0) * px) * 0.042;
    acc += bright_extract(tex, uv + vec2(-5.0,  0.0) * px) * 0.042;
    acc += bright_extract(tex, uv + vec2( 0.0,  5.0) * px) * 0.042;
    acc += bright_extract(tex, uv + vec2( 0.0, -5.0) * px) * 0.042;
    acc += bright_extract(tex, uv + vec2( 4.0,  4.0) * px) * 0.028;
    acc += bright_extract(tex, uv + vec2(-4.0,  4.0) * px) * 0.028;
    acc += bright_extract(tex, uv + vec2( 4.0, -4.0) * px) * 0.028;
    acc += bright_extract(tex, uv + vec2(-4.0, -4.0) * px) * 0.028;
    return acc;
}

vec3 sample_tilt_shift(sampler2D tex, vec2 uv, float strength) {
    vec3 sharp = texture(tex, uv).rgb;
    if (strength <= 0.01) return sharp;
    float b=max(1.-smoothstep(.03,.51,uv.y),smoothstep(.73,.99,uv.y))*strength;
    if(b<.04)return sharp;
    vec3 sum=vec3(0.);
    float total=0.;
    for(int i=0;i<28;i++){
        float a=float(i)*2.39996;
        vec2 r=vec2(cos(a),sin(a))*sqrt(float(i)+.5)*b*2.7/vec2(1920.,1080.);
        vec3 c=texture(tex,uv+r).rgb;
        float w=1.+dot(c,c)*1.25;
        sum+=c*w;total+=w;
    }
    return mix(sharp,sum/total,smoothstep(.0,.56,b));
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
    vec2 uv = UV;
    vec2 px_coord = floor(uv * vec2(640.0, 360.0));

    bool use_alt = false;
    float laser_dist = 999.0;
    if (u_split_x >= 0.0) {
        float split_line = u_split_x + (uv.y - 0.5) * u_split_tilt;
        use_alt = (uv.x < split_line);
        laser_dist = abs(uv.x - split_line);
    }

    vec3 col;
    if (use_alt) {
        col = texture(vp_alt, uv).rgb;
    } else {
        col = sample_tilt_shift(vp_main, uv, u_dof_strength);

        // 1) Smooth Octopath warm emissive bloom
        if (u_bloom_strength > 0.01) {
            col += sample_bloom(vp_main, uv) * u_bloom_strength;
        }

        // 2) Silky Multi-Ribbon Volumetric Moonlight / Sunlight God-Rays slanting from Sky Origin!
        if (u_godrays_strength > 0.01) {
            vec2 m_orig = u_sky_light_uv;
            vec2 rel = uv - m_orig;
            float along = rel.y;
            if (along > -0.02 && along < 0.72) {
                float slant_center = -along * 0.42;
                float half_w = 0.06 + max(0.0, along) * 0.46;
                float dist_x = abs(rel.x - slant_center) / max(0.001, half_w);
                if (dist_x < 1.0) {
                    float edge = pow(clamp(1.0 - dist_x, 0.0, 1.0), 1.15);
                    float v_fade = smoothstep(-0.02, 0.10, along) * smoothstep(0.72, 0.18, along);
                    float u_r = (rel.x - slant_center) / max(0.001, half_w);
                    float rib1 = 0.5 + 0.5 * sin(u_r * 13.5 + sin(u_time * 0.45) * 0.65);
                    float rib2 = 0.5 + 0.5 * sin(u_r * 22.0 - u_time * 0.32 + 1.2);
                    float raw_ray = edge * v_fade * mix(0.45, 1.0, clamp(rib1 * 0.65 + rib2 * 0.35, 0.0, 1.0));
                    col += u_godray_color * raw_ray * 0.62 * u_godrays_strength;
                }
            }
        }

        // 3) Warm smooth atmospheric halo around Hero's hand lantern
        if (u_hero_aura > 0.01) {
            vec2 dv = (uv - u_hero_uv) * vec2(16.0 / 9.0, 1.0);
            float r2 = dot(dv, dv);
            float flick = 0.96 + 0.025 * sin(u_time * 7.1) + 0.015 * sin(u_time * 13.7);
            float aura = exp(-r2 * 56.0) * 0.18 + exp(-r2 * 260.0) * 0.22;
            col += vec3(1.0, 0.72, 0.28) * aura * u_hero_aura * flick;
        }

        // 4) Crisp 640x360 pixel-art floating golden fireflies & rising warm brazier embers!
        if (u_embers_strength > 0.01) {
            float t_step = floor(u_time * 12.0) / 12.0;
            for (int i = 0; i < 24; i++) {
                float fi = float(i);
                float seed_x = hash12(vec2(fi, 1.7));
                float seed_y = hash12(vec2(fi, 4.3));
                float spd = 0.018 + 0.025 * hash12(vec2(fi, 8.1));
                vec2 fpos;
                bool is_brazier_spark = (i < 8);
                if (is_brazier_spark) {
                    float phase = fract(t_step * (0.30 + 0.18 * seed_x) + seed_y);
                    fpos.x = 0.194 + sin(t_step * 3.2 + fi * 2.1) * 0.018 * phase + (seed_x - 0.5) * 0.020;
                    fpos.y = 0.75 - phase * 0.22;
                } else {
                    fpos.x = fract(seed_x + t_step * spd * 0.42 + sin(t_step * 0.9 + fi) * 0.026);
                    fpos.y = 0.34 + seed_y * 0.48 + sin(t_step * 1.4 + fi * 1.7) * 0.024;
                }
                vec2 fpx = floor(fpos * vec2(640.0, 360.0));
                float md = abs(px_coord.x - fpx.x) + abs(px_coord.y - fpx.y);
                float pulse = 0.50 + 0.50 * sin(u_time * (3.5 + seed_x * 4.0) + fi * 3.1);
                if (md < 0.92) {
                    vec3 spark_col = is_brazier_spark ? vec3(1.0, 0.66, 0.22) : vec3(1.0, 0.90, 0.48);
                    col = mix(col, spark_col * 1.15, (.41+.59*pulse) * u_embers_strength);
                } else if (md < 2.6) {
                    vec3 halo_col = is_brazier_spark ? vec3(0.95, 0.42, 0.12) : vec3(0.95, 0.74, 0.28);
                    col += halo_col * 0.38 * pulse * u_embers_strength;
                }
            }
        }

        // Subtle HD-2D twilight edge vignette
        float v = smoothstep(0.42, 0.90, length((uv - 0.5) * vec2(1.0, 0.92)));
        col = mix(col, vec3(0.03, 0.05, 0.10), v * 0.28);
    }

    if (u_split_x >= 0.0) {
        float beam_glow = exp(-laser_dist * 120.0) * 0.55;
        col += u_laser_color * beam_glow;
        if (laser_dist < 0.0018) {
            col = mix(u_laser_color, vec3(1.0, 1.0, 1.0), 0.72);
        }
    }

    col = col*vec3(1.018,.987,0.965)+vec3(.003,.007,.022); vec3 bright=max(col-.81,vec3(0.));
    col=min(col,vec3(.81))+.19*(1.-exp(-bright*5.26));
    COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
