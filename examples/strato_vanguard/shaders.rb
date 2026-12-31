# frozen_string_literal: true

module StratoVanguard
  # 全 GLSL 330 core (WebGL2 ES 3.00 互換) シェーダー定義
  class ShaderBank
    def sky; @sky; end
    def terrain; @terrain; end
    def model; @model; end
    def bloom_bright; @bloom_bright; end
    def bloom_blur; @bloom_blur; end
    def composite; @composite; end

    # ==========================================================================
    # 1. ロール連動プロシージャル大気・太陽・雲・遠景山脈シェーダー
    # ==========================================================================
    SKY_FRAG = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;

      uniform float u_time;
      uniform float u_roll_rad;
      uniform float u_pitch_y;
      uniform float u_yaw_x;
      uniform float u_sector_mode;
      uniform vec2  u_sun_pos;
      uniform vec4  u_sky_top;
      uniform vec4  u_sky_mid;
      uniform vec4  u_sky_horizon;
      uniform vec4  u_sun_color;
      uniform vec4  u_cloud_color;
      uniform vec4  u_mtn_far;
      uniform vec4  u_mtn_near;
      uniform vec4  u_fog_color;

      out vec4 fragColor;

      float hash21(vec2 p) {
          p = fract(p * vec2(123.34, 456.21));
          p += dot(p, p + 45.32);
          return fract(p.x * p.y);
      }

      float vnoise(vec2 p) {
          vec2 i = floor(p);
          vec2 f = fract(p);
          vec2 u = f * f * (3.0 - 2.0 * f);
          float a = hash21(i);
          float b = hash21(i + vec2(1.0, 0.0));
          float c = hash21(i + vec2(0.0, 1.0));
          float d = hash21(i + vec2(1.0, 1.0));
          return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
      }

      float fbm(vec2 p) {
          float s = 0.0;
          float a = 0.5;
          for (int i = 0; i < 4; i++) {
              s += a * vnoise(p);
              p = p * 2.05 + vec2(13.1, 7.7);
              a *= 0.5;
          }
          return s;
      }

      float cloud_layer(vec2 uv, float hy, float scroll, float scale, float seed) {
          float x = uv.x * scale + scroll;
          float y = (uv.y - hy) * 5.0;
          float n1 = fbm(vec2(x * 1.4 + seed, y * 1.1 + seed * 0.7));
          float n2 = fbm(vec2(x * 3.0 - seed * 1.2, y * 2.2 + 2.0));
          float band = exp(-pow((uv.y - (hy - 0.14)) * 6.5, 2.0));
          float shape = n1 * 0.70 + n2 * 0.30 + band * 0.25;
          return smoothstep(0.57, 0.80, shape);
      }

      void main() {
          float aspect = 1280.0 / 720.0;
          vec2 c = v_uv - vec2(0.5, 0.5);
          vec2 ca = vec2(c.x * aspect, c.y);

          float cr = cos(u_roll_rad);
          float sr = sin(u_roll_rad);
          vec2 ra = vec2(ca.x * cr - ca.y * sr, ca.x * sr + ca.y * cr);
          vec2 uv = vec2(ra.x / aspect + 0.5, ra.y + 0.5);

          float hy = clamp(0.47 + u_pitch_y, 0.22, 0.74);

          // 空グラデーション (地平線より下はフォグ色で繋ぐ)
          float sky_t = clamp((hy - uv.y) / max(hy, 0.08), 0.0, 1.0);
          vec3 col = mix(u_sky_horizon.rgb, u_sky_mid.rgb, smoothstep(0.0, 0.44, sky_t));
          col = mix(col, u_sky_top.rgb, smoothstep(0.32, 1.0, sky_t));

          // 太陽ディスク & コロナ (控えめに調整して前面の機体・ゲートを際立たせる)
          vec2 sun_uv = vec2(u_sun_pos.x - u_yaw_x * 0.18, hy - (0.48 - u_sun_pos.y) * 0.78);
          vec2 ds = (uv - sun_uv) * vec2(aspect, 1.0);
          float d_sun = length(ds);
          float corona = exp(-d_sun * 3.8) * 0.24 + exp(-d_sun * 14.0) * 0.42;
          float disc = smoothstep(0.044, 0.032, d_sun);
          col += u_sun_color.rgb * corona;
          col = mix(col, u_sun_color.rgb * 1.12, disc * step(uv.y, hy + 0.02));

          // トワイライト時の星空
          float star_vis = smoothstep(0.8, 1.8, u_sector_mode);
          if (star_vis > 0.01 && uv.y < hy - 0.05) {
              vec2 sg = uv * vec2(170.0, 96.0);
              vec2 sc = floor(sg);
              vec2 sf = fract(sg) - 0.5;
              float sh = hash21(sc);
              if (sh > 0.990) {
                  float tw = 0.55 + 0.45 * sin(u_time * 2.8 + sh * 40.0);
                  float sd = smoothstep(0.34, 0.06, length(sf));
                  col += vec3(0.88, 0.94, 1.00) * sd * tw * star_vis * sky_t;
              }
          }

          // 2層クラウド
          if (uv.y < hy + 0.05) {
              float c_far  = cloud_layer(uv, hy, u_yaw_x * 0.25 + u_time * 0.010, 2.2, 1.7);
              float c_near = cloud_layer(vec2(uv.x, uv.y + 0.02), hy, u_yaw_x * 0.48 + u_time * 0.018, 1.6, 5.1);
              float sun_rim = exp(-d_sun * 3.4);
              float h_fade = smoothstep(hy + 0.04, hy - 0.06, uv.y);
              vec3 ccol1 = mix(u_cloud_color.rgb * 0.90, u_sun_color.rgb, sun_rim * 0.30);
              vec3 ccol2 = mix(u_cloud_color.rgb, u_sun_color.rgb, sun_rim * 0.42);
              col = mix(col, ccol1, c_far  * 0.58 * h_fade);
              col = mix(col, ccol2, c_near * 0.72 * h_fade);
          }

          // 遠景山脈 2層
          float sx_far = uv.x * 3.4 + u_yaw_x * 0.65;
          float h_far = hy - (0.045 + 0.058 * (0.5 + 0.5 * sin(sx_far * 2.1 + 0.5))
                        + 0.028 * sin(sx_far * 5.2 + 1.4)
                        + 0.014 * vnoise(vec2(sx_far * 8.0, 2.0)));
          if (uv.y >= h_far && uv.y <= hy + 0.08) {
              float ms = smoothstep(h_far, hy, uv.y);
              col = mix(u_mtn_far.rgb, u_fog_color.rgb, ms * 0.55);
          }

          float sx_near = uv.x * 4.8 + u_yaw_x * 1.15;
          float h_near = hy - (0.022 + 0.036 * (0.5 + 0.5 * sin(sx_near * 2.3 + 2.2))
                         + 0.018 * cos(sx_near * 6.0)
                         + 0.010 * vnoise(vec2(sx_near * 10.0, 6.0)));
          if (uv.y >= h_near && uv.y <= hy + 0.08) {
              float ns = smoothstep(h_near, hy, uv.y);
              vec3 mn = mix(u_mtn_near.rgb, u_fog_color.rgb, ns * 0.40);
              if (star_vis > 0.25 && uv.y > hy - 0.018) {
                  float lh = hash21(floor(vec2(sx_near * 42.0, uv.y * 240.0)));
                  if (lh > 0.87) {
                      mn += vec3(0.32, 0.85, 1.00) * star_vis * 0.8;
                  }
              }
              col = mn;
          }

          // 地平線直下の霧つなぎ
          if (uv.y > hy) {
              float gt = smoothstep(hy, hy + 0.14, uv.y);
              col = mix(u_fog_color.rgb, u_fog_color.rgb * 0.82, gt);
          }

          fragColor = vec4(col, 1.0);
      }
    GLSL

    # ==========================================================================
    # 2. 超高速スクロール地表 3D シェーダー (1ドローコールでスペースハリアー風地表)
    # ==========================================================================
    TERRAIN_VERT = <<~'GLSL'
      #version 330 core
      layout (location = 0) in vec3 in_pos;
      layout (location = 1) in vec3 in_normal;
      layout (location = 2) in vec2 in_uv;
      layout (location = 3) in vec4 in_color;

      uniform mat4  u_model;
      uniform mat4  u_view_proj;
      uniform float u_flip_y;

      out vec3  v_world_pos;
      out float v_view_dist;

      void main() {
          vec4 world_pos = u_model * vec4(in_pos, 1.0);
          v_world_pos = world_pos.xyz;
          vec4 clip = u_view_proj * world_pos;
          v_view_dist = max(clip.w, 0.0);
          float flip = (u_flip_y == 0.0) ? -1.0 : u_flip_y;
          clip.y = clip.y * -flip;
          gl_Position = clip;
      }
    GLSL

    TERRAIN_FRAG = <<~'GLSL'
      #version 330 core
      in vec3  v_world_pos;
      in float v_view_dist;

      uniform float u_scroll_z;
      uniform float u_time;
      uniform float u_sector_mode;
      uniform float u_fog_near;
      uniform float u_fog_far;
      uniform vec3  u_fog_color;
      uniform vec3  u_ground_a;
      uniform vec3  u_ground_b;
      uniform vec3  u_river_color;
      uniform vec3  u_lane_color;
      uniform vec3  u_side_color;
      uniform vec3  u_sun_color;

      out vec4 fragColor;

      float hash21(vec2 p) {
          p = fract(p * vec2(127.1, 311.7));
          p += dot(p, p + 34.23);
          return fract(p.x * p.y);
      }

      void main() {
          float wx = v_world_pos.x;
          float wz = v_world_pos.z - u_scroll_z;

          // スペースハリアー風の高速チェッカー + 距離連動アンチエイリアスフェード
          float tile_x = 12.0;
          float tile_z = 16.0;
          vec2 uv_t = vec2(wx / tile_x, wz / tile_z);
          float cx = floor(uv_t.x);
          float cz = floor(uv_t.y);
          float checker = mod(cx + cz, 2.0);
          float stripe_z = mod(cz, 2.0);

          float detail_fade = 1.0 - smoothstep(95.0, 265.0, v_view_dist);
          vec3 col = mix(u_ground_a, u_ground_b, mix(0.5, checker * 0.7 + stripe_z * 0.3, detail_fade));

          // 中央の蛇行する川 / 渓谷ランウェイ / 要塞エネルギーコア水路
          float river_center = sin(wz * 0.008) * 14.0 * (1.0 - smoothstep(1.3, 2.0, u_sector_mode));
          float dist_river = abs(wx - river_center);

          if (dist_river < 7.2) {
              float rt = 1.0 - smoothstep(5.6, 7.2, dist_river);
              float shimmer = 0.5 + 0.5 * sin(wz * 0.25 + u_time * 4.5 + sin(wx * 0.7));
              vec3 rcol = mix(u_river_color * 0.85, u_sun_color, shimmer * 0.28 * detail_fade);
              col = mix(col, rcol, rt);

              // 中央ガイドライン / ダッシュ
              float dash = step(0.45, fract(wz * 0.032));
              float center_line = 1.0 - smoothstep(0.28, 0.55, abs(wx - river_center));
              float edge_line = 1.0 - smoothstep(0.22, 0.52, abs(dist_river - 5.4));
              float line_m = max(center_line * dash, edge_line * 0.85) * detail_fade;
              float glow_boost = mix(0.75, 1.35, smoothstep(1.2, 2.0, u_sector_mode));
              col = mix(col, u_lane_color * glow_boost, line_m);
          } else if (dist_river < 9.0) {
              // 岸辺・護岸縁
              float bank = 1.0 - smoothstep(7.2, 9.0, dist_river);
              col = mix(col, u_side_color * 1.15, bank * 0.85);
          }

          // 左右の渓谷・速度感を強調する横帯ライン
          float band_z = step(0.86, fract(wz / 24.0)) * detail_fade;
          float outer_m = smoothstep(16.0, 26.0, abs(wx));
          if (u_sector_mode > 1.2) {
              // トワイライト要塞グリッド
              float gx = 1.0 - smoothstep(0.03, 0.09, abs(fract(wx / 12.0) - 0.5));
              float gz = 1.0 - smoothstep(0.03, 0.09, abs(fract(wz / 16.0) - 0.5));
              float grid = max(gx, gz) * detail_fade * smoothstep(1.2, 2.0, u_sector_mode);
              col += u_lane_color * grid * 0.55;
          } else {
              col = mix(col, u_ground_b * 1.22, band_z * outer_m * 0.35);
          }

          // 左右の岩盤境界
          float canyon_edge = smoothstep(26.0, 44.0, abs(wx));
          float n = hash21(vec2(floor(wx * 0.14), floor(wz * 0.10)));
          vec3 side_c = u_side_color * (0.85 + 0.30 * n * detail_fade);
          col = mix(col, side_c, canyon_edge * 0.72);

          // 手前〜遠方の大気フォグ (地平線へ滑らかに溶け込む)
          float span = max(u_fog_far - u_fog_near, 1.0);
          float fog_t = clamp((v_view_dist - u_fog_near) / span, 0.0, 1.0);
          fog_t = fog_t * fog_t * 0.92 + fog_t * 0.08;
          col = mix(col, u_fog_color, clamp(fog_t, 0.0, 1.0));

          fragColor = vec4(col, 1.0);
      }
    GLSL

    # ==========================================================================
    # 3. 3D 機体・敵・構造物リッチシェーダー
    #    ディレクショナル + Blinn-Phong スペキュラ + リムライト + フォグ + 自発光
    # ==========================================================================
    MODEL_VERT = <<~'GLSL'
      #version 330 core
      layout (location = 0) in vec3 in_pos;
      layout (location = 1) in vec3 in_normal;
      layout (location = 2) in vec2 in_uv;
      layout (location = 3) in vec4 in_color;

      uniform mat4  u_model;
      uniform mat4  u_view_proj;
      uniform float u_flip_y;
      uniform vec4  u_tint_color;
      uniform vec4  u_uv_rect;

      out vec3  v_world_pos;
      out vec3  v_normal;
      out vec2  v_uv;
      out vec4  v_color;
      out float v_view_dist;

      void main() {
          vec4 world_pos = u_model * vec4(in_pos, 1.0);
          v_world_pos = world_pos.xyz;

          mat3 m3 = mat3(u_model);
          vec3 c0 = cross(m3[1], m3[2]);
          vec3 c1 = cross(m3[2], m3[0]);
          vec3 c2 = cross(m3[0], m3[1]);
          vec3 wn = mat3(c0, c1, c2) * in_normal;
          float nlen = length(wn);
          v_normal = (nlen > 0.00001) ? (wn / nlen) : vec3(0.0, 1.0, 0.0);

          vec4 clip = u_view_proj * world_pos;
          v_view_dist = max(clip.w, 0.0);

          float flip = (u_flip_y == 0.0) ? -1.0 : u_flip_y;
          clip.y = clip.y * -flip;
          gl_Position = clip;

          v_uv = u_uv_rect.xy + in_uv * u_uv_rect.zw;
          v_color = in_color * u_tint_color;
      }
    GLSL

    MODEL_FRAG = <<~'GLSL'
      #version 330 core
      in vec3  v_world_pos;
      in vec3  v_normal;
      in vec2  v_uv;
      in vec4  v_color;
      in float v_view_dist;

      uniform sampler2D u_texture;
      uniform vec3  u_light_dir;
      uniform vec3  u_light_color;
      uniform vec3  u_ambient_color;
      uniform vec3  u_fog_color;
      uniform vec4  u_fog_params;
      uniform float u_unlit;
      uniform float u_alpha_cutoff;

      uniform vec3  u_cam_pos;
      uniform vec3  u_rim_color;
      uniform float u_spec_power;
      uniform float u_spec_strength;
      uniform float u_emissive;
      uniform vec3  u_flash_color;
      uniform float u_flash_amount;

      out vec4 fragColor;

      void main() {
          vec4 base = v_color * texture(u_texture, v_uv);
          if (u_alpha_cutoff > 0.0 && base.a < u_alpha_cutoff) discard;
          vec3 rgb = base.rgb;

          if (u_unlit < 0.5) {
              vec3 n = normalize(v_normal);
              vec3 l = normalize(-u_light_dir);
              vec3 v = normalize(u_cam_pos - v_world_pos);
              vec3 h = normalize(l + v);

              // ラップ拡散で陰影のコントラストを綺麗に保つ
              float ndl = max(dot(n, l), 0.0);
              float hemi = n.y * 0.5 + 0.5;
              vec3 ambient = u_ambient_color * (0.65 + 0.55 * hemi);
              vec3 lit = ambient + u_light_color * ndl;

              // Blinn-Phong スペキュラ
              float spec = pow(max(dot(n, h), 0.0), max(u_spec_power, 4.0)) * u_spec_strength;

              // 逆光リムライト (機体のシルエットをくっきり浮かせ、モダン3D感を出す)
              float rim = pow(1.0 - max(dot(n, v), 0.0), 2.8);
              vec3 rim_rgb = u_rim_color * rim * 0.65;

              rgb = rgb * lit + u_light_color * spec + rim_rgb;
          }

          if (u_emissive > 0.001) {
              rgb += base.rgb * u_emissive;
          }

          if (u_flash_amount > 0.001) {
              rgb = mix(rgb, u_flash_color, clamp(u_flash_amount, 0.0, 1.0));
          }

          if (u_fog_params.z > 0.5) {
              float span = max(u_fog_params.y - u_fog_params.x, 0.0001);
              float f = clamp((v_view_dist - u_fog_params.x) / span, 0.0, 1.0);
              rgb = mix(rgb, u_fog_color, f * f * 0.90 + f * 0.10);
          }

          fragColor = vec4(rgb, base.a);
      }
    GLSL

    # ==========================================================================
    # 4. ソフトブルーム (高輝度抽出 & 5タップ分離ガウスブラー)
    # ==========================================================================
    BLOOM_BRIGHT_FRAG = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;
      uniform sampler2D u_texture;
      uniform float u_threshold;
      out vec4 fragColor;
      void main() {
          vec3 c = texture(u_texture, v_uv).rgb;
          float lum = max(max(c.r, c.g), c.b);
          float soft = clamp((lum - u_threshold) / 0.32, 0.0, 1.0);
          fragColor = vec4(c * soft * 0.90, 1.0);
      }
    GLSL

    BLOOM_BLUR_FRAG = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;
      uniform sampler2D u_texture;
      uniform vec2 u_texel_step;
      out vec4 fragColor;
      void main() {
          vec3 acc = texture(u_texture, v_uv).rgb * 0.227027;
          vec2 d1 = u_texel_step * 1.384615;
          vec2 d2 = u_texel_step * 3.230769;
          acc += texture(u_texture, v_uv + d1).rgb * 0.316216;
          acc += texture(u_texture, v_uv - d1).rgb * 0.316216;
          acc += texture(u_texture, v_uv + d2).rgb * 0.070270;
          acc += texture(u_texture, v_uv - d2).rgb * 0.070270;
          fragColor = vec4(acc, 1.0);
      }
    GLSL

    # ==========================================================================
    # 5. 最終ポストコンポジット
    #    速度・ブースト連動ラジアルブラー + スピードライン + ブルーム + 被弾ビネット
    # ==========================================================================
    COMPOSITE_FRAG = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;

      uniform sampler2D u_texture;
      uniform sampler2D u_bloom_tex;
      uniform float u_speed_norm;      // 0.0 .. 1.0
      uniform float u_boost_amount;    // 0.0 .. 1.0
      uniform float u_damage_flash;    // 0.0 .. 1.0
      uniform float u_time;
      uniform float u_bloom_strength;

      out vec4 fragColor;

      float hash11(float p) {
          p = fract(p * 0.1031);
          p *= p + 33.33;
          p *= p + p;
          return fract(p);
      }

      void main() {
          vec2 uv = v_uv;
          vec2 center = vec2(0.5, 0.49);
          vec2 dir = uv - center;
          float rad = length(dir * vec2(1.15, 1.0));

          // 中央は鮮明・周辺ほど強烈に流れるラジアルブラー
          float speed_amt = max(0.0, u_speed_norm - 0.35) / 0.65;
          float blur_amt = speed_amt * speed_amt * 0.018 + u_boost_amount * 0.026;
          float edge_w = smoothstep(0.16, 0.72, rad);
          vec2 d = dir * (blur_amt * edge_w);

          vec3 base;
          if (blur_amt * edge_w > 0.0005) {
              // わずかな色収差付きブースト感
              vec2 ca = dir * (u_boost_amount * 0.005 * edge_w);
              base.r  = texture(u_texture, uv + ca).r * 0.34;
              base.g  = texture(u_texture, uv).g * 0.34;
              base.b  = texture(u_texture, uv - ca).b * 0.34;
              base   += texture(u_texture, uv - d * 0.35).rgb * 0.25;
              base   += texture(u_texture, uv - d * 0.70).rgb * 0.22;
              base   += texture(u_texture, uv - d * 1.05).rgb * 0.19;
          } else {
              base = texture(u_texture, uv).rgb;
          }

          // ソフトブルーム加算
          vec3 bloom = texture(u_bloom_tex, uv).rgb;
          vec3 col = base + bloom * u_bloom_strength;

          // 高速時の放射状スピードライン (外周のみ)
          float line_gain = clamp(u_speed_norm * 0.32 + u_boost_amount * 0.90 - 0.22, 0.0, 1.0);
          if (line_gain > 0.01 && rad > 0.28) {
              float ang = atan(dir.y, dir.x);
              float seg = floor((ang + 3.1415926) * 18.0);
              float rnd = hash11(seg + floor(u_time * 24.0) * 1.37);
              if (rnd > 0.72) {
                  float phase = fract(rad * 2.2 - u_time * (5.5 + u_boost_amount * 6.0) + rnd * 10.0);
                  float streak = smoothstep(0.15, 0.45, phase) * (1.0 - smoothstep(0.45, 0.92, phase));
                  float mask = smoothstep(0.28, 0.62, rad);
                  col += vec3(0.75, 0.94, 1.0) * streak * mask * line_gain * 0.32;
              }
          }

          // フィルム調トーン整理
          col = col / (vec3(1.0) + col * 0.14);
          col = pow(max(col, vec3(0.0)), vec3(0.96));

          // 周辺減光 + 被弾レッドビネット
          float vig = 1.0 - smoothstep(0.56, 1.18, rad) * (0.14 + u_boost_amount * 0.12);
          col *= vig;
          if (u_damage_flash > 0.01) {
              float red_mask = 0.22 + smoothstep(0.24, 0.78, rad) * 0.78;
              col = mix(col, vec3(1.0, 0.14, 0.16), u_damage_flash * red_mask * 0.62);
          }

          fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
      }
    GLSL

    def initialize
      @sky          = Zenoo::Shader.new(SKY_FRAG)
      @terrain      = Zenoo::Shader.new(TERRAIN_VERT, TERRAIN_FRAG)
      @model        = Zenoo::Shader.new(MODEL_VERT, MODEL_FRAG)
      @bloom_bright = Zenoo::Shader.new(BLOOM_BRIGHT_FRAG)
      @bloom_blur   = Zenoo::Shader.new(BLOOM_BLUR_FRAG)
      @composite    = Zenoo::Shader.new(COMPOSITE_FRAG)
    end
  end
end
