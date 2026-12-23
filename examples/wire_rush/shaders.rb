# frozen_string_literal: true

module WireRush
  # ==============================================================================
  # 1. GPU Instancing 解析物理瓦礫シェーダー（1 ドローコールで最大 4,096 破片）
  #    毎フレームの CPU 物理更新・配列走査ゼロで、床バウンド＆転がりまで GPU で完結
  # ==============================================================================
  DEBRIS_VERT = <<~'GLSL'
    #version 330 core
    layout (location = 0) in vec4 in_pos_vel; // x0, y0, vx (px/s), vy (px/s)
    layout (location = 1) in vec4 in_motion;  // t0 (s), life (s), ang0 (rad), av (rad/s)
    layout (location = 2) in vec4 in_style;   // w, h, color_id (0..3), glow (0..1)

    uniform vec2  u_resolution;
    uniform float u_flip_y;
    uniform float u_time;
    uniform vec4  u_view; // zoom, cam_ox, cam_oy, unused

    out vec2  v_local;
    out float v_color_id;
    out float v_glow;
    out float v_alpha;

    void main() {
        float t0   = in_motion.x;
        float life = in_motion.y;
        float age  = u_time - t0;

        if (age < 0.0 || age > life || life <= 0.01) {
            gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
            v_local = vec2(0.0);
            v_color_id = 0.0;
            v_glow = 0.0;
            v_alpha = 0.0;
            return;
        }

        float g = 1550.0;
        float ground_y = 712.0;

        vec2 p0  = in_pos_vel.xy;
        vec2 vel = in_pos_vel.zw;
        float w  = in_style.x;
        float h  = in_style.y;
        float ang0 = in_motion.z;
        float av   = in_motion.w;

        // 初回床衝突時刻を 2 次方程式で解析的に算出
        float floor_y = ground_y - h * 0.35;
        float dy = max(floor_y - p0.y, 0.0);
        float disc = vel.y * vel.y + 2.0 * g * dy;
        float t_hit = (-vel.y + sqrt(max(disc, 0.0))) / g;
        if (p0.y >= floor_y) {
            t_hit = 0.0;
        }

        vec2 pos;
        float ang;
        if (age <= t_hit) {
            pos = p0 + vel * age + vec2(0.0, 0.5 * g * age * age);
            ang = ang0 + av * age;
        } else {
            float hit_x = p0.x + vel.x * t_hit;
            float vy_hit = vel.y + g * t_hit;
            float t1 = age - t_hit;

            // 1 回目バウンド
            float vy1 = -abs(vy_hit) * 0.42;
            float vx1 = vel.x * 0.68;
            float t_b1 = max(-2.0 * vy1 / g, 0.001);

            if (t1 <= t_b1) {
                pos.x = hit_x + vx1 * t1;
                pos.y = floor_y + vy1 * t1 + 0.5 * g * t1 * t1;
                ang = ang0 + av * t_hit + av * 0.55 * t1;
            } else {
                // 2 回目小バウンド後に床滑り減速
                float hit_x2 = hit_x + vx1 * t_b1;
                float t2 = t1 - t_b1;
                float vy2 = -abs(vy1) * 0.36;
                float vx2 = vx1 * 0.58;
                float t_b2 = max(-2.0 * vy2 / g, 0.001);

                if (t2 <= t_b2) {
                    pos.x = hit_x2 + vx2 * t2;
                    pos.y = floor_y + vy2 * t2 + 0.5 * g * t2 * t2;
                    ang = ang0 + av * t_hit + av * 0.55 * t_b1 + av * 0.28 * t2;
                } else {
                    float t3 = t2 - t_b2;
                    float slide = (1.0 - exp(-3.8 * t3)) / 3.8;
                    pos.x = hit_x2 + vx2 * t_b2 + vx2 * 0.55 * slide;
                    pos.y = floor_y;
                    ang = ang0 + av * t_hit + av * 0.55 * t_b1 + av * 0.28 * t_b2;
                }
            }
        }

        // 寿命終盤 25% でフェードアウト＆縮小
        float prog = age / life;
        float fade = 1.0 - smoothstep(0.75, 1.0, prog);
        float sz_scale = mix(1.0, 0.35, smoothstep(0.78, 1.0, prog));

        // ワールド座標 -> スクリーン座標
        vec2 screen_pos = pos * u_view.x + u_view.yz;

        // gl_VertexID (0..3) による回転クアッド展開
        vec2 corner = vec2(float(gl_VertexID & 1), float((gl_VertexID >> 1) & 1)) - vec2(0.5);
        vec2 local_px = corner * vec2(w, h) * u_view.x * sz_scale;
        float ca = cos(ang);
        float sa = sin(ang);
        vec2 rotated = vec2(
            local_px.x * ca - local_px.y * sa,
            local_px.x * sa + local_px.y * ca
        );

        vec2 final_pos = screen_pos + rotated;
        vec2 ndc = (final_pos / u_resolution) * 2.0 - 1.0;
        ndc.y *= (u_flip_y == 0.0) ? -1.0 : u_flip_y;
        gl_Position = vec4(ndc, 0.0, 1.0);

        v_local = corner * 2.0; // -1..1
        v_color_id = in_style.z;
        v_glow = in_style.w;
        v_alpha = fade;
    }
  GLSL

  DEBRIS_FRAG = <<~'GLSL'
    #version 330 core
    in vec2  v_local;
    in float v_color_id;
    in float v_glow;
    in float v_alpha;
    out vec4 fragColor;

    void main() {
        float ex = abs(v_local.x);
        float ey = abs(v_local.y);
        float edge = max(ex, ey);

        // パレット: 0=オレンジ鋼鉄, 1=マゼンタコア, 2=シアン電撃片, 3=白熱スパーク
        vec3 base_col;
        vec3 rim_col;
        if (v_color_id < 0.5) {
            base_col = vec3(0.18, 0.21, 0.30);
            rim_col  = vec3(1.00, 0.48, 0.16);
        } else if (v_color_id < 1.5) {
            base_col = vec3(0.28, 0.16, 0.30);
            rim_col  = vec3(1.00, 0.26, 0.72);
        } else if (v_color_id < 2.5) {
            base_col = vec3(0.12, 0.26, 0.38);
            rim_col  = vec3(0.15, 0.96, 1.00);
        } else {
            base_col = vec3(1.00, 0.92, 0.72);
            rim_col  = vec3(1.00, 1.00, 1.00);
        }

        // 高輝度スパーク片は丸みのある白熱コアとしてブルームで強烈に発光
        if (v_glow > 0.75) {
            float d2 = dot(v_local, v_local);
            if (d2 >= 1.0) {
                fragColor = vec4(0.0);
                return;
            }
            float core = exp(-d2 * 4.5);
            vec3 c = mix(rim_col, vec3(1.0), core * 0.85) * (1.25 + core * 0.9);
            float a = (1.0 - d2) * v_alpha;
            fragColor = vec4(c, a);
            return;
        }

        // 立体メタリック鋼鉄プレート＋発光リムエッジ
        float rim = smoothstep(0.58, 0.92, edge);
        float bevel = 1.0 - (v_local.x * 0.18 + v_local.y * 0.28);
        vec3 col = base_col * bevel;
        col = mix(col, rim_col * (1.15 + v_glow * 0.75), rim);
        // 内側ハイライト筋
        float spec = exp(-pow((v_local.x + v_local.y) * 1.8, 2.0)) * 0.22;
        col += rim_col * spec * (1.0 - rim);

        fragColor = vec4(col, v_alpha);
    }
  GLSL

  # ==============================================================================
  # 2. マルチパス FBO ブルーム抽出（1/4スケール）
  # ==============================================================================
  BLOOM_BRIGHT_FRAG = <<~'GLSL'
    #version 330 core
    in vec4 v_color;
    in vec2 v_uv;
    uniform sampler2D u_texture;
    uniform float u_threshold;
    out vec4 fragColor;

    void main() {
        vec3 c = texture(u_texture, v_uv).rgb;
        float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
        float soft = clamp((lum - u_threshold) / max(0.32, u_threshold), 0.0, 1.0);
        float contrib = max(lum - u_threshold, 0.0) + soft * soft * 0.28;
        vec3 bright = c * (contrib / max(lum, 0.0001));
        fragColor = vec4(bright, 1.0);
    }
  GLSL

  # ==============================================================================
  # 3. 9 タップ・セパラブルガウスブラー
  # ==============================================================================
  BLOOM_BLUR_FRAG = <<~'GLSL'
    #version 330 core
    in vec4 v_color;
    in vec2 v_uv;
    uniform sampler2D u_texture;
    uniform vec2 u_texel_step;
    out vec4 fragColor;

    void main() {
        vec3 sum = texture(u_texture, v_uv).rgb * 0.227027;
        sum += texture(u_texture, v_uv + u_texel_step * 1.384615).rgb * 0.316216;
        sum += texture(u_texture, v_uv - u_texel_step * 1.384615).rgb * 0.316216;
        sum += texture(u_texture, v_uv + u_texel_step * 3.230769).rgb * 0.070270;
        sum += texture(u_texture, v_uv - u_texel_step * 3.230769).rgb * 0.070270;
        fragColor = vec4(sum, 1.0);
    }
  GLSL

  # ==============================================================================
  # 4. 最終コンポジットポストプロセス
  #    衝撃波の画面空間屈折 + 放射状モーションブラー + RGB色収差 + 多層Bloom + ACES
  # ==============================================================================
  COMPOSITE_FRAG = <<~'GLSL'
    #version 330 core
    in vec4 v_color;
    in vec2 v_uv;
    uniform sampler2D u_texture;     // scene_fbo
    uniform sampler2D u_bloom_tex;   // bloom_v2
    uniform vec4 u_shockwaves[4];    // uv_x, uv_y, radius_uv, strength
    uniform vec4 u_fx;               // speed_k (0..1), flash (0..1), bloom_strength, time
    uniform vec2 u_vel_dir;          // 正規化速度方向
    out vec4 fragColor;

    vec3 aces_tonemap(vec3 x) {
        const float a = 2.51;
        const float b = 0.03;
        const float c = 2.43;
        const float d = 0.59;
        const float e = 0.14;
        return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
    }

    vec3 sample_scene_bloom(vec2 uv, float bloom_str) {
        vec2 suv = clamp(uv, vec2(0.001), vec2(0.999));
        return texture(u_texture, suv).rgb + texture(u_bloom_tex, suv).rgb * bloom_str;
    }

    void main() {
        float speed_k   = u_fx.x;
        float flash     = u_fx.y;
        float bloom_str = u_fx.z;
        float time      = u_fx.w;

        vec2 uv = v_uv;
        vec2 aspect = vec2(1.7777778, 1.0);

        // 1. 衝撃波リングによる画面空間屈折（最大4本同時）
        vec2 dist_off = vec2(0.0);
        float sw_chroma = 0.0;
        for (int i = 0; i < 4; i++) {
            vec4 sw = u_shockwaves[i];
            if (sw.w > 0.01) {
                vec2 d = (uv - sw.xy) * aspect;
                float dist = length(d);
                float ring = exp(-pow((dist - sw.z) / 0.055, 2.0)) * sw.w;
                if (dist > 0.001) {
                    vec2 dir = (uv - sw.xy) / dist;
                    dist_off -= dir * ring * 0.026;
                    sw_chroma += ring * 0.012;
                }
            }
        }

        vec2 base_uv = clamp(uv + dist_off, vec2(0.001), vec2(0.999));

        // 2. 速度連動の放射状モーションブラー（5タップ）
        vec2 center = vec2(0.5) - u_vel_dir * (0.08 * speed_k);
        vec2 to_edge = base_uv - center;
        float edge_dist = length(to_edge * aspect);
        float blur_amp = speed_k * 0.018 * smoothstep(0.18, 0.95, edge_dist);

        // 3. RGB 色収差（高速時 + 衝撃波通過時に強烈にズレる）
        float ca_amp = speed_k * 0.0065 + sw_chroma;
        vec2 ca_dir = (length(to_edge) > 0.001) ? normalize(to_edge) : vec2(1.0, 0.0);
        vec2 ca_off = ca_dir * ca_amp * (0.45 + 0.55 * clamp(edge_dist, 0.0, 1.0));

        vec3 color;
        if (blur_amp > 0.0005) {
            vec3 acc = vec3(0.0);
            for (int k = 0; k < 5; k++) {
                float s = float(k) * 0.25;
                vec2 suv = base_uv - to_edge * (blur_amp * s);
                float r = sample_scene_bloom(suv + ca_off, bloom_str).r;
                float g = sample_scene_bloom(suv, bloom_str).g;
                float b = sample_scene_bloom(suv - ca_off, bloom_str).b;
                acc += vec3(r, g, b);
            }
            color = acc * 0.2;
        } else if (ca_amp > 0.0003) {
            float r = sample_scene_bloom(base_uv + ca_off, bloom_str).r;
            float g = sample_scene_bloom(base_uv, bloom_str).g;
            float b = sample_scene_bloom(base_uv - ca_off, bloom_str).b;
            color = vec3(r, g, b);
        } else {
            color = sample_scene_bloom(base_uv, bloom_str);
        }

        // 4. 高速時のエッジネオングロウ（マゼンタ＆シアン）
        vec2 vig_uv = (uv - 0.5) * vec2(1.22, 1.05);
        float vig_r2 = dot(vig_uv, vig_uv);
        float edge_glow = smoothstep(0.28, 0.92, vig_r2) * speed_k;
        float pulse = 0.85 + 0.15 * sin(time * 12.0);
        color += mix(vec3(0.0, 0.75, 1.0), vec3(1.0, 0.15, 0.68), smoothstep(0.0, 1.0, uv.x)) * (edge_glow * 0.22 * pulse);

        // 5. 壁粉砕・ソニックブームの白熱フラッシュ
        color += vec3(1.0, 0.97, 0.92) * (flash * 0.85);

        // 6. ACES Filmic トーンマッピング + 上品なビネット
        color = aces_tonemap(color * 1.12);
        float vig = 1.0 - vig_r2 * 0.24;
        color *= clamp(vig, 0.60, 1.0);

        fragColor = vec4(color, 1.0);
    }
  GLSL
end
