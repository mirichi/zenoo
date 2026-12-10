# frozen_string_literal: true

module SuncoastRun
  # 全 GLSL 330 core (WebGL2 ES 3.00 互換) シェーダー定義と管理
  class ShaderBank
    def sky; @sky; end
    def road; @road; end
    def sprite_clip; @sprite_clip; end
    def bloom_bright; @bloom_bright; end
    def bloom_blur; @bloom_blur; end
    def composite; @composite; end

    SKY_FRAG = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;
      uniform sampler2D u_texture;
      uniform float u_time;
      uniform float u_horizon_y;   // 0..1 (上から下)
      uniform float u_sky_scroll;  // カーブによる水平視差オフセット
      uniform float u_coast_mode;  // 0.0: 山・陸地, 1.0: 右側に海
      uniform float u_headlight;   // 0.0: 昼, 1.0: トワイライト
      uniform vec2  u_sun_pos;     // 画面UV (0..1)
      uniform float u_sun_intensity;
      uniform vec4  u_sky_top;
      uniform vec4  u_sky_mid;
      uniform vec4  u_sky_horizon;
      uniform vec4  u_sun_color;
      uniform vec4  u_cloud_color;
      uniform vec4  u_mtn_far;
      uniform vec4  u_mtn_near;
      uniform vec4  u_sea_color;
      uniform vec4  u_sea_deep;
      uniform vec4  u_fog_color;
      out vec4 fragColor;

      float hash11(float p) {
          p = fract(p * 0.1031);
          p *= p + 33.33;
          p *= p + p;
          return fract(p);
      }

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
              p = p * 2.07 + vec2(13.1, 7.7);
              a *= 0.5;
          }
          return s;
      }

      // 素朴で大きな入道雲・積雲シルエット
      float cloud_layer(vec2 uv, float scroll, float scale, float seed) {
          float x = uv.x * scale + scroll;
          float y = (uv.y - u_horizon_y) * 5.2;
          float n1 = fbm(vec2(x * 1.4 + seed, y * 1.1 + seed * 0.7));
          float n2 = fbm(vec2(x * 3.1 - seed * 1.3, y * 2.4 + 2.0));
          float band = exp(-pow((uv.y - (u_horizon_y - 0.14)) * 7.0, 2.0));
          float shape = n1 * 0.72 + n2 * 0.28 + band * 0.26;
          return smoothstep(0.58, 0.80, shape);
      }

      void main() {
          vec2 uv = v_uv;
          float aspect = 1280.0 / 720.0;
          float hy = clamp(u_horizon_y, 0.18, 0.82);

          // 1. 基本の空グラデーション
          float sky_t = clamp((hy - uv.y) / max(hy, 0.05), 0.0, 1.0);
          vec3 col = mix(u_sky_horizon.rgb, u_sky_mid.rgb, smoothstep(0.0, 0.42, sky_t));
          col = mix(col, u_sky_top.rgb, smoothstep(0.32, 1.0, sky_t));

          // 2. 太陽と自然な大気散乱ハロー
          vec2 sun_uv = vec2(u_sun_pos.x, clamp(hy - (0.45 - u_sun_pos.y) * 0.65, 0.06, hy + 0.02));
          vec2 ds = (uv - sun_uv) * vec2(aspect, 1.0);
          float d_sun = length(ds);

          float glow_wide = exp(-d_sun * 2.8) * 0.35 * u_sun_intensity;
          float glow_mid  = exp(-d_sun * 11.0) * 0.55 * u_sun_intensity;
          float sun_disc  = smoothstep(0.044, 0.036, d_sun) * (0.95 + 0.35 * u_sun_intensity);
          col += u_sun_color.rgb * (glow_wide + glow_mid);
          if (uv.y <= hy + 0.02) {
              col = mix(col, u_sun_color.rgb * 1.18, clamp(sun_disc, 0.0, 1.0));
          }

          // 3. トワイライト時のわずかな一番星 (上空のみ)
          if (u_headlight > 0.25 && uv.y < hy - 0.06) {
              vec2 star_cell = floor(uv * vec2(180.0, 100.0));
              vec2 star_f = fract(uv * vec2(180.0, 100.0)) - 0.5;
              float sh = hash21(star_cell);
              if (sh > 0.992) {
                  float tw = 0.5 + 0.5 * sin(u_time * 2.5 + sh * 40.0);
                  float sd = smoothstep(0.32, 0.05, length(star_f));
                  col += vec3(0.95, 0.94, 0.88) * sd * tw * (u_headlight * 0.65) * sky_t;
              }
          }

          // 4. 素朴な多層入道雲
          if (uv.y < hy + 0.03) {
              float c_far  = cloud_layer(uv, u_sky_scroll * 0.08 + u_time * 0.0025, 2.2, 1.3);
              float c_near = cloud_layer(vec2(uv.x, uv.y + 0.02), u_sky_scroll * 0.14 + u_time * 0.004, 1.6, 5.7);
              float sun_rim = exp(-d_sun * 3.5);
              vec3 c_col_far  = mix(u_cloud_color.rgb * 0.92, u_sun_color.rgb, sun_rim * 0.28);
              vec3 c_col_near = mix(u_cloud_color.rgb, u_sun_color.rgb, sun_rim * 0.38);
              float h_fade = smoothstep(hy + 0.02, hy - 0.05, uv.y);
              col = mix(col, c_col_far,  c_far  * 0.62 * h_fade);
              col = mix(col, c_col_near, c_near * 0.78 * h_fade);
          }

          // 5. 遠景山並み (2レイヤー・パララックス)
          float sx_far = uv.x * 3.2 + u_sky_scroll * 0.28;
          float h_far = hy - (0.045 + 0.055 * (0.5 + 0.5 * sin(sx_far * 2.1 + 0.4))
                        + 0.028 * sin(sx_far * 5.3 + 1.7)
                        + 0.012 * vnoise(vec2(sx_far * 9.0, 2.0)));
          // 海岸ステージでは右側をなだらかに開けて水平線を見せる
          if (u_coast_mode > 0.01) {
              float open_right = smoothstep(0.32, 0.68, uv.x);
              h_far = mix(h_far, hy + 0.02, open_right * u_coast_mode);
          }
          if (uv.y >= h_far && uv.y <= hy + 0.005) {
              float m_shade = smoothstep(h_far, hy, uv.y);
              vec3 mf = mix(u_mtn_far.rgb, u_fog_color.rgb, m_shade * 0.55);
              col = mf;
          }

          float sx_near = uv.x * 4.5 + u_sky_scroll * 0.52;
          float h_near = hy - (0.020 + 0.034 * (0.5 + 0.5 * sin(sx_near * 2.4 + 2.1))
                         + 0.016 * cos(sx_near * 6.1)
                         + 0.008 * vnoise(vec2(sx_near * 11.0, 7.0)));
          if (u_coast_mode > 0.01) {
              float open_right2 = smoothstep(0.24, 0.55, uv.x);
              h_near = mix(h_near, hy + 0.02, open_right2 * u_coast_mode);
          }
          if (uv.y >= h_near && uv.y <= hy + 0.005) {
              float n_shade = smoothstep(h_near, hy, uv.y);
              vec3 mn = mix(u_mtn_near.rgb, u_fog_color.rgb, n_shade * 0.35);
              // トワイライト時、山の麓に素朴な街の明かり
              if (u_headlight > 0.35 && uv.y > hy - 0.014) {
                  float lh = hash21(floor(vec2(sx_near * 45.0, uv.y * 260.0)));
                  if (lh > 0.86) {
                      mn += vec3(1.0, 0.78, 0.42) * u_headlight * 0.7;
                  }
              }
              col = mn;
          }

          // 6. 地平線より下の遠景ベース (道がない隙間・水平線の海)
          if (uv.y > hy) {
              float depth_t = clamp((uv.y - hy) / max(1.0 - hy, 0.05), 0.0, 1.0);
              vec3 base_sea = mix(u_sea_color.rgb, u_sea_deep.rgb, pow(depth_t, 0.65));
              // 海面の太陽キラメキ (サンロード)
              if (u_coast_mode > 0.05) {
                  float dx_sun = abs(uv.x - sun_uv.x);
                  float spread = 0.015 + depth_t * 0.14;
                  float shimmer = sin(uv.x * 160.0 + u_time * 3.8 + depth_t * 40.0)
                                * cos(uv.y * 260.0 - u_time * 2.6);
                  float glitter = exp(-pow(dx_sun / spread, 2.0)) * smoothstep(-0.1, 0.75, shimmer);
                  base_sea += u_sun_color.rgb * glitter * (0.45 + 0.55 * u_sun_intensity) * u_coast_mode;
              }
              col = mix(u_fog_color.rgb, base_sea, smoothstep(0.0, 0.06, depth_t));
          }

          fragColor = vec4(col, 1.0);
      }
    GLSL

    # ==========================================================================
    # 擬似3D道路 1ドローコール・メッシュシェーダー
    # in_pos:   (screen_x, screen_y)
    # in_uv:    (road_cx, road_hw)
    # in_color: (inv_z, split, slope_light, fog_t)
    # ==========================================================================
    ROAD_VERT = <<~'GLSL'
      #version 330 core
      layout (location = 0) in vec2 in_pos;
      layout (location = 1) in vec2 in_uv;
      layout (location = 2) in vec4 in_color;
      uniform vec2 u_resolution;
      uniform float u_flip_y;
      out vec2 v_screen_pos;
      out vec2 v_road_geom;
      out vec4 v_road_meta;
      void main() {
          vec2 ndc = (in_pos / u_resolution) * 2.0 - 1.0;
          float flip = (u_flip_y == 0.0) ? -1.0 : u_flip_y;
          ndc.y = ndc.y * flip;
          gl_Position = vec4(ndc, 0.0, 1.0);
          v_screen_pos = in_pos;
          v_road_geom = in_uv;
          v_road_meta = in_color;
      }
    GLSL

    ROAD_FRAG = <<~'GLSL'
      #version 330 core
      in vec2 v_screen_pos;
      in vec2 v_road_geom;
      in vec4 v_road_meta;

      uniform sampler2D u_texture;
      uniform float u_time;
      uniform float u_cam_z;
      uniform float u_seg_len;
      uniform float u_road_style;    // 0:海岸, 1:高原, 2:牧草, 3:渓谷, 4:薄暮港湾
      uniform float u_coast_mode;
      uniform float u_headlight;
      uniform float u_player_scr_x;  // 画面上の自車 X (0..1280)
      uniform float u_checkpoint_z;  // 次チェックポイント/ゴール線のワールド Z
      uniform vec2  u_sun_pos;
      uniform vec4  u_grass_a;
      uniform vec4  u_grass_b;
      uniform vec4  u_sand_a;
      uniform vec4  u_sand_b;
      uniform vec4  u_sea_color;
      uniform vec4  u_sea_deep;
      uniform vec4  u_road_a;
      uniform vec4  u_road_b;
      uniform vec4  u_curb_a;
      uniform vec4  u_curb_b;
      uniform vec4  u_lane_color;
      uniform vec4  u_fog_color;
      uniform vec4  u_sun_color;
      out vec4 fragColor;

      float hash21(vec2 p) {
          p = fract(p * vec2(127.1, 311.7));
          p += dot(p, p + 34.5);
          return fract(p.x * p.y);
      }

      // 1本の道路 (正規化横座標 u 中心) を評価して色とマスクを返す
      vec4 eval_single_road(float u, float stripe_a, float stripe_b, float lane_on, float rumble_on,
                            float world_z, float fog_t) {
          float au = abs(u);
          float fw = max(fwidth(u), 0.002);

          // 車道ベース色 (中央とタイヤ跡で自然な明暗)
          vec3 road_base = mix(u_road_b.rgb, u_road_a.rgb, stripe_a);
          float tire_track = exp(-pow((abs(au - 0.25) - 0.10) * 9.0, 2.0))
                           + exp(-pow((abs(au - 0.75) - 0.10) * 9.0, 2.0));
          road_base *= (1.0 - tire_track * 0.065);

          // 路面の細かいアスファルト質感 (近景のみ・エイリアシングしないようにフェード)
          float grain = hash21(floor(vec2(u * 90.0, world_z * 0.12)));
          road_base *= 1.0 + (grain - 0.5) * 0.075 * (1.0 - fog_t);

          // 外側の実線白線 (|u| ≈ 0.92)
          float edge_line = 1.0 - smoothstep(0.022 - fw, 0.022 + fw, abs(au - 0.92));
          road_base = mix(road_base, u_lane_color.rgb * 0.92, edge_line * 0.85);

          // 中央の2重黄/白破線 or 実線 + 4車線用破線 (u ≈ -0.5, 0.0, +0.5)
          float center_dash = 1.0 - smoothstep(0.024 - fw, 0.024 + fw, au);
          float inner_dash  = 1.0 - smoothstep(0.020 - fw, 0.020 + fw, abs(au - 0.50));
          road_base = mix(road_base, u_lane_color.rgb, max(center_dash * 0.85, inner_dash * 0.72) * lane_on);

          // チェックポイント / ゴール チェッカーライン
          float dz_cp = abs(world_z - u_checkpoint_z);
          if (dz_cp < 160.0 && au <= 1.0) {
              float cx_idx = floor((u + 1.0) * 6.0);
              float cz_idx = floor((world_z - u_checkpoint_z + 160.0) / 80.0);
              float chk = mod(cx_idx + cz_idx, 2.0);
              vec3 chk_col = mix(vec3(0.12), vec3(0.97), chk);
              road_base = mix(road_base, chk_col, smoothstep(160.0, 130.0, dz_cp));
          }

          // 縁石 (1.0 < |u| <= 1.13)
          vec3 curb_col = mix(u_curb_b.rgb, u_curb_a.rgb, rumble_on);
          float in_road = 1.0 - smoothstep(1.0 - fw, 1.0 + fw, au);
          float in_curb = 1.0 - smoothstep(1.13 - fw, 1.13 + fw, au);

          vec3 col = mix(curb_col, road_base, in_road);
          return vec4(col, in_curb);
      }

      void main() {
          float cx = v_road_geom.x;
          float hw = max(v_road_geom.y, 1.0);
          float u = (v_screen_pos.x - cx) / hw;

          float inv_z = max(v_road_meta.x, 0.00001);
          float rel_z = 1.0 / inv_z;
          float world_z = u_cam_z + rel_z;
          float split = v_road_meta.y;
          float slope_light = v_road_meta.z;
          float fog_t = clamp(v_road_meta.w, 0.0, 1.0);

          // 厳密な透視投影ベースのセグメント縞位相
          float seg_f = world_z / max(u_seg_len, 1.0);
          float stripe_a = step(0.5, fract(seg_f * 0.25));       // 2セグ周期の路面縞
          float rumble_on = step(0.5, fract(seg_f * 0.5));       // 1セグ周期の縁石
          float lane_on   = step(0.35, fract(seg_f * 0.20));     // 車線破線

          // 1. 路外（草地・砂浜・海）のベースカラー
          vec3 grass = mix(u_grass_b.rgb, u_grass_a.rgb, stripe_a);
          // 自然な草・土の細微テクスチャ
          float g_noise = hash21(floor(vec2(u * 24.0, world_z * 0.06)));
          grass *= 0.96 + g_noise * 0.08;

          vec3 offroad = grass;
          if (u_coast_mode > 0.05) {
              // 右側が砂浜 -> 波打ち際 -> 海
              float right_u = u - split;
              float sand_start = 1.14;
              float wave_edge = 3.25 + 0.14 * sin(world_z * 0.0045 + u_time * 2.3)
                                     + 0.06 * cos(world_z * 0.011 - u_time * 1.7);
              vec3 sand = mix(u_sand_b.rgb, u_sand_a.rgb, stripe_a);
              float sand_mask = smoothstep(sand_start, sand_start + 0.25, right_u);
              offroad = mix(offroad, sand, sand_mask * u_coast_mode);

              // 白い波沫と海
              if (right_u > wave_edge - 0.35) {
                  float wet_sand = smoothstep(wave_edge - 0.35, wave_edge, right_u);
                  vec3 wet_col = sand * 0.72;
                  float foam_band = exp(-pow((right_u - wave_edge) * 7.5, 2.0));
                  float foam_tex = 0.65 + 0.35 * sin(world_z * 0.025 + u_time * 4.5);
                  vec3 sea = mix(u_sea_color.rgb, u_sea_deep.rgb, clamp((right_u - wave_edge) * 0.28, 0.0, 1.0));
                  // 海面の太陽キラメキ
                  float sun_glint = pow(max(0.0, sin(world_z * 0.017 - u_time * 2.2) * cos(right_u * 4.5 + u_time)), 4.0);
                  sea += u_sun_color.rgb * sun_glint * 0.28;

                  vec3 coast_col = mix(wet_col, sea, smoothstep(wave_edge - 0.04, wave_edge + 0.08, right_u));
                  coast_col = mix(coast_col, vec3(0.96, 0.98, 1.0), clamp(foam_band * foam_tex * 0.85, 0.0, 1.0));
                  offroad = mix(offroad, coast_col, wet_sand * u_coast_mode);
              }
          } else {
              // 内陸ステージ: 外側になるほど微かに砂利や岩肌が混じる
              float outer_t = smoothstep(1.15, 2.8, abs(u) - split);
              vec3 outer_ground = mix(u_sand_b.rgb, u_sand_a.rgb, stripe_a);
              offroad = mix(offroad, outer_ground, outer_t * 0.55);
          }

          // 2. 道路 (通常時は 1本、分岐時は u + split と u - split の2本)
          vec3 col = offroad;
          float road_mask = 0.0;
          if (split <= 0.005) {
              vec4 r0 = eval_single_road(u, stripe_a, 1.0 - stripe_a, lane_on, rumble_on, world_z, fog_t);
              col = mix(col, r0.rgb, r0.a);
              road_mask = r0.a;
          } else {
              // Y字分岐: 左道路 (-split) と 右道路 (+split)
              vec4 rl = eval_single_road(u + split, stripe_a, 1.0 - stripe_a, lane_on, rumble_on, world_z, fog_t);
              vec4 rr = eval_single_road(u - split, stripe_a, 1.0 - stripe_a, lane_on, rumble_on, world_z, fog_t);
              float m_tot = max(rl.a, rr.a);
              vec3 r_blend = (rl.a >= rr.a) ? rl.rgb : rr.rgb;
              col = mix(col, r_blend, m_tot);
              road_mask = m_tot;
          }

          // 3. 坂道による太陽光の陰影 (上り坂は明るく、下り坂は少し陰る)
          col *= clamp(slope_light, 0.72, 1.22);

          // 4. トワイライト/夕暮れのヘッドライト照射 (自車の前方扇形)
          if (u_headlight > 0.05) {
              float scr_dx = (v_screen_pos.x - u_player_scr_x) / 1280.0;
              float dist_factor = smoothstep(3200.0, 200.0, rel_z) * smoothstep(30.0, 160.0, rel_z);
              float beam_w = 0.065 + clamp(rel_z / 2600.0, 0.0, 1.0) * 0.16;
              float beam = exp(-pow((scr_dx - 0.045) / beam_w, 2.0))
                         + exp(-pow((scr_dx + 0.045) / beam_w, 2.0));
              col += vec3(1.0, 0.94, 0.78) * beam * dist_factor * (0.28 + 0.15 * road_mask) * u_headlight;
          }

          // 5. 距離フォグ (地平線色へ自然に溶け込む)
          col = mix(col, u_fog_color.rgb, fog_t);

          fragColor = vec4(col, 1.0);
      }
    GLSL

    # ==========================================================================
    # スプライト用・丘陵オクルージョン (u_clip_y) + 距離フォグ + 太陽光ティント
    # ==========================================================================
    SPRITE_CLIP_VERT = <<~'GLSL'
      #version 330 core
      layout (location = 0) in vec2  in_pos;
      layout (location = 1) in vec2  in_uv;
      layout (location = 2) in vec4  in_color;
      layout (location = 3) in vec4  in_inst_mat;
      layout (location = 4) in vec4  in_inst_trans;
      layout (location = 5) in vec4  in_inst_color;
      layout (location = 6) in vec4  in_inst_uv;
      uniform vec2 u_resolution;
      uniform float u_flip_y;
      out vec4 v_color;
      out vec2 v_uv;
      out vec2 v_screen_pos;
      void main() {
          vec2 pos = vec2(
              in_inst_mat.x * in_pos.x + in_inst_mat.y * in_pos.y + in_inst_trans.x,
              in_inst_mat.z * in_pos.x + in_inst_mat.w * in_pos.y + in_inst_trans.y
          );
          vec2 ndc = (pos / u_resolution) * 2.0 - 1.0;
          float flip = (u_flip_y == 0.0) ? -1.0 : u_flip_y;
          ndc.y = ndc.y * flip;
          gl_Position = vec4(ndc, 0.0, 1.0);
          v_color = in_inst_color * in_color;
          v_uv = in_inst_uv.xy + in_uv * in_inst_uv.zw;
          v_screen_pos = pos;
      }
    GLSL

    SPRITE_CLIP_FRAG = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;
      in vec2 v_screen_pos;
      uniform sampler2D u_texture;
      uniform float u_clip_y;
      uniform float u_fog_t;
      uniform vec4  u_fog_color;
      uniform vec4  u_sun_tint;
      out vec4 fragColor;
      void main() {
          if (v_screen_pos.y > u_clip_y) discard;
          vec4 tex = texture(u_texture, v_uv);
          vec4 c = v_color * tex;
          if (c.a <= 0.004) discard;
          vec3 rgb = c.rgb * u_sun_tint.rgb;
          rgb = mix(rgb, u_fog_color.rgb, clamp(u_fog_t, 0.0, 0.92));
          fragColor = vec4(rgb, c.a);
      }
    GLSL

    # ==========================================================================
    # ソフトブルーム (高輝度抽出 & 5タップ分離ガウスブラー)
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
          float soft = clamp((lum - u_threshold) / 0.35, 0.0, 1.0);
          fragColor = vec4(c * soft * 0.85, 1.0);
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
    # 最終ポストコンポジット (速度連動ラジアルブラー + ブルーム + フィルム調色)
    # ==========================================================================
    COMPOSITE_FRAG = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;
      uniform sampler2D u_texture;
      uniform sampler2D u_bloom_tex;
      uniform float u_speed_norm;    // 0.0..1.0
      uniform float u_drift_amount;  // 0.0..1.0
      uniform float u_bloom_strength;
      uniform vec2  u_sun_pos;
      uniform vec4  u_sun_color;
      uniform float u_horizon_y;
      out vec4 fragColor;

      void main() {
          vec2 uv = v_uv;
          vec2 center = vec2(0.5, 0.48);
          vec2 dir = uv - center;
          float rad = length(dir);

          // 高速域の放射状モーションブラー (画面中央・自車付近は鮮明、周辺部ほど疾走ブラー)
          float blur_amt = max(0.0, u_speed_norm - 0.52) / 0.48;
          blur_amt = blur_amt * blur_amt * 0.022 + u_drift_amount * 0.004;
          float edge_weight = smoothstep(0.16, 0.72, rad);
          float step_len = blur_amt * edge_weight;

          vec3 base;
          if (step_len > 0.0004) {
              vec2 d = dir * step_len;
              base  = texture(u_texture, uv).rgb * 0.34;
              base += texture(u_texture, uv - d * 0.35).rgb * 0.26;
              base += texture(u_texture, uv - d * 0.70).rgb * 0.22;
              base += texture(u_texture, uv - d * 1.05).rgb * 0.18;
          } else {
              base = texture(u_texture, uv).rgb;
          }

          // 上品なソフトブルーム加算
          vec3 bloom = texture(u_bloom_tex, uv).rgb;
          vec3 col = base + bloom * u_bloom_strength;

          // 太陽方向のごく控えめな暖色ゴースト・ベール
          vec2 sun_uv = vec2(u_sun_pos.x, clamp(u_horizon_y - (0.45 - u_sun_pos.y) * 0.65, 0.06, u_horizon_y + 0.02));
          float d_sun = length((uv - sun_uv) * vec2(1.777, 1.0));
          col += u_sun_color.rgb * exp(-d_sun * 4.5) * 0.045;

          // ポジフィルム風の素直なコントラスト整理 (白飛び緩和)
          col = col / (vec3(1.0) + col * 0.12);
          col = pow(max(col, vec3(0.0)), vec3(0.98));

          // 極めて軽い周辺減光 (自然光感を壊さない程度)
          float vig = 1.0 - smoothstep(0.55, 1.15, rad) * (0.14 + u_speed_norm * 0.08);
          col *= vig;

          fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
      }
    GLSL

    def initialize
      @sky          = Zenoo::Shader.new(SKY_FRAG)
      @road         = Zenoo::Shader.new(ROAD_VERT, ROAD_FRAG)
      @sprite_clip  = Zenoo::Shader.new(SPRITE_CLIP_VERT, SPRITE_CLIP_FRAG)
      @bloom_bright = Zenoo::Shader.new(BLOOM_BRIGHT_FRAG)
      @bloom_blur   = Zenoo::Shader.new(BLOOM_BLUR_FRAG)
      @composite    = Zenoo::Shader.new(COMPOSITE_FRAG)
    end
  end
end
