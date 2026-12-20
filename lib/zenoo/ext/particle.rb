# frozen_string_literal: true

require_relative 'instance_buffer'

module Zenoo
  # ====================================================================
  # GPU ステートレス・パーティクルエミッター (Zenoo::ParticleEmitter)
  # ====================================================================
  # - InstanceBuffer (VRAM常駐リングバッファ) と専用GLSLシェーダーを用い、
  #   数千〜数万個のパーティクルを毎フレームの CPU ループ・配列 pack なしで描画します。
  # - 発生(Spawn / Burst)した瞬間にのみ初期値 16 floats (64 bytes) を VRAM へ転送し、
  #   その後の位置・物理(重力/空気抵抗/引力/渦/乱流)・サイズ・3色補間・ビルボード回転は
  #   すべて頂点シェーダーの解析解 f(t) で一括計算します。
  # - 重力や色などのパラメータは Uniform 変数としてシェーダーに渡されるため、
  #   エディタ等で値を変更すると、すでに飛んでいるパーティクルにもリアルタイムに反映されます。
  # ====================================================================
  class ParticleEmitter < Sprite
    DEG_TO_RAD = Math::PI / 180.0
    FLOATS_PER_PARTICLE = 16
    BYTES_PER_PARTICLE  = FLOATS_PER_PARTICLE * 4

    SHAPES = {
      circle:  0,
      box:     1,
      spark:   2,
      ring:    3,
      star:    4,
      diamond: 5,
      soft:    6
    }.freeze

    SPAWN_SHAPES = {
      point:  0,
      circle: 1,
      ring:   2,
      box:    3,
      line:   4
    }.freeze

    SIZE_CURVES = {
      linear:   0,
      sine:     1,
      ease_out: 2,
      ease_in:  3
    }.freeze

    PARTICLE_VERTEX_SHADER = <<~'GLSL'
      #version 330 core
      layout (location = 0) in vec4 in_origin_vel; // x0, y0, vx0, vy0
      layout (location = 1) in vec4 in_timing;     // t0, life, size_mul, spin
      layout (location = 2) in vec4 in_seeds;      // angle0, wobble_phase, color_var, rand_seed
      layout (location = 3) in vec4 in_tint;       // r, g, b, a (<0.0=use uniform gradient, >=0.0=use per-particle tint)

      uniform vec2  u_resolution;
      uniform float u_flip_y;
      uniform vec4  u_view;        // zoom, ox, oy, local_space (1.0=local, 0.0=world)
      uniform vec4  u_sim;         // time, loop_mode, shape_type, blend_is_add
      uniform vec4  u_emitter;     // emitter_x, emitter_y, align_to_vel, stretch
      uniform vec4  u_forces;      // gravity_x, gravity_y, drag, radial_accel
      uniform vec4  u_turb;        // tangential_accel, wobble_amp, wobble_freq, ring_thickness
      uniform vec4  u_size_fade;   // start_size, end_size, size_curve, fade_in
      uniform vec4  u_fade_uv;     // fade_out, color_mid_pos, has_tex, anim_frames
      uniform vec4  u_uv_rect;     // u0, v0, uw, vh
      uniform vec4  u_start_color; // r, g, b, a
      uniform vec4  u_mid_color;   // r, g, b, a
      uniform vec4  u_end_color;   // r, g, b, a

      out vec4 v_color;
      out vec2 v_uv;
      out vec2 v_local_uv;
      flat out float v_shape;

      vec2 eval_position(float t, vec2 p0, vec2 v0, vec2 g, float drag, float rad_acc, float tan_acc, float wob_amp, float wob_freq, float wob_phase) {
          // 1. 初速と空気抵抗 (指数減衰の解析積分) + 重力
          vec2 pos;
          if (drag > 0.0001) {
              float inv_d = 1.0 / drag;
              float decay = (1.0 - exp(-drag * t)) * inv_d;
              vec2 v_term = v0 * decay;
              vec2 g_term = g * (t * inv_d - decay * inv_d);
              pos = p0 + v_term + g_term;
          } else {
              pos = p0 + v0 * t + 0.5 * g * t * t;
          }

          // 2. 放射加速度 (中心からの拡散 / 中心への集束・引力) & 接線加速度 (渦巻き・Vortex)
          vec2 rel = pos - p0;
          float r_len = length(rel);
          vec2 rad_dir;
          if (r_len > 0.001) {
              rad_dir = rel / r_len;
          } else {
              float v_len = length(v0);
              if (v_len > 0.0001) {
                  rad_dir = v0 / v_len;
              } else {
                  float g_len = length(g);
                  rad_dir = (g_len > 0.00001) ? (g / g_len) : vec2(cos(wob_phase), sin(wob_phase));
              }
          }
          vec2 tan_dir = vec2(-rad_dir.y, rad_dir.x);

          if (abs(rad_acc) > 0.00001) {
              pos += rad_dir * (0.5 * rad_acc * t * t);
          }
          if (abs(tan_acc) > 0.00001) {
              float swirl_angle = 0.5 * tan_acc * t * t * 0.015;
              float cs = cos(swirl_angle);
              float sn = sin(swirl_angle);
              vec2 d = pos - p0;
              pos = p0 + vec2(d.x * cs - d.y * sn, d.x * sn + d.y * cs) + tan_dir * (0.2 * tan_acc * t * t);
          }

          // 3. 乱流・揺らぎ (Wobble / Turbulence)
          if (wob_amp > 0.001) {
              float phase = wob_phase + t * wob_freq * 6.2831853;
              pos += tan_dir * (sin(phase) * wob_amp) + rad_dir * (cos(phase * 0.73) * wob_amp * 0.35);
          }
          return pos;
      }

      void main() {
          float life = in_timing.y;
          if (life <= 0.0) {
              gl_Position = vec4(0.0, 0.0, -2.0, 1.0);
              return;
          }

          float cur_time = u_sim.x;
          float t0 = in_timing.x;
          float age = cur_time - t0;

          if (u_sim.y > 0.5) {
              age = mod(max(age, 0.0), life);
          } else if (age < 0.0 || age > life) {
              gl_Position = vec4(0.0, 0.0, -2.0, 1.0);
              return;
          }

          float progress = clamp(age / life, 0.0, 1.0);

          // 基準原点 (local_space 時は u_emitter.xy = draw_x/y、非ローカル時は draw(x:, y:) の差分を加算)
          vec2 p0 = in_origin_vel.xy + u_emitter.xy;
          vec2 v0 = in_origin_vel.zw;
          vec2 g  = u_forces.xy;
          float drag    = u_forces.z;
          float rad_acc = u_forces.w;
          float tan_acc = u_turb.x;
          float wob_amp = u_turb.y;
          float wob_freq = u_turb.z;
          float wob_phase = in_seeds.y;

          vec2 cur_pos = eval_position(age, p0, v0, g, drag, rad_acc, tan_acc, wob_amp, wob_freq, wob_phase);

          // サイズ補間カーブ
          float s_curve = u_size_fade.z;
          float size_t = progress;
          if (s_curve > 0.5 && s_curve < 1.5) {
              // 1: Sine (山なり: 0 -> 1 -> 0)
              size_t = sin(progress * 3.14159265);
          } else if (s_curve >= 1.5 && s_curve < 2.5) {
              // 2: EaseOut (急変化 -> 緩やか)
              float inv = 1.0 - progress;
              size_t = 1.0 - inv * inv * inv;
          } else if (s_curve >= 2.5) {
              // 3: EaseIn (緩やか -> 急変化)
              size_t = progress * progress * progress;
          }

          float base_size = (s_curve > 0.5 && s_curve < 1.5)
              ? mix(u_size_fade.y, u_size_fade.x, size_t)
              : mix(u_size_fade.x, u_size_fade.y, size_t);
          float cur_size = max(base_size * in_timing.z, 0.0);
          if (cur_size <= 0.05) {
              gl_Position = vec4(0.0, 0.0, -2.0, 1.0);
              return;
          }

          // カラー補間 (in_tint.a > 0.001 なら個別ティントカラーを優先、それ以外は3点グラデーション)
          float mid_pos = clamp(u_fade_uv.y, 0.01, 0.99);
          vec4 grad_col;
          if (progress < mid_pos) {
              grad_col = mix(u_start_color, u_mid_color, progress / mid_pos);
          } else {
              grad_col = mix(u_mid_color, u_end_color, (progress - mid_pos) / (1.0 - mid_pos));
          }

          vec4 col;
          if (in_tint.a >= 0.0) {
              col = vec4(in_tint.rgb, in_tint.a * grad_col.a);
          } else {
              col = grad_col;
          }

          // 個別明度・色相ばらつき (color_var)
          col.rgb = clamp(col.rgb + vec3(in_seeds.z), 0.0, 1.0);

          // フェードイン & フェードアウト
          float fade_in  = u_size_fade.w;
          float fade_out = u_fade_uv.x;
          float alpha_mul = 1.0;
          if (fade_in > 0.001 && progress < fade_in) {
              alpha_mul *= (progress / fade_in);
          }
          if (fade_out > 0.001 && progress > (1.0 - fade_out)) {
              alpha_mul *= ((1.0 - progress) / fade_out);
          }
          col.a *= clamp(alpha_mul, 0.0, 1.0);
          if (col.a <= 0.002) {
              gl_Position = vec4(0.0, 0.0, -2.0, 1.0);
              return;
          }

          // 回転角 & 進行方向整列 (Align to Velocity)
          float rot_rad;
          float stretch_x = 1.0;
          float shape = u_sim.z;
          bool align_vel = (u_emitter.z > 0.5) || (shape > 1.5 && shape < 2.5);
          if (align_vel) {
              float dt_eps = 0.25;
              vec2 next_pos = eval_position(age + dt_eps, p0, v0, g, drag, rad_acc, tan_acc, wob_amp, wob_freq, wob_phase);
              vec2 vel_vec = (next_pos - cur_pos) / dt_eps;
              float spd = length(vel_vec);
              rot_rad = (spd > 0.002) ? atan(vel_vec.y, vel_vec.x) : (in_seeds.x * 0.0174532925);
              stretch_x = max(u_emitter.w, 1.0) + spd * 0.24 * max(u_emitter.w - 1.0, 0.5);
          } else {
              rot_rad = (in_seeds.x + in_timing.w * age) * 0.0174532925;
              stretch_x = max(u_emitter.w, 1.0);
          }

          // gl_VertexID (0..3) によるクアッド展開
          vec2 corner = vec2(float(gl_VertexID & 1), float((gl_VertexID >> 1) & 1));
          vec2 local = (corner - vec2(0.5)) * cur_size;
          local.x *= stretch_x;

          float cs = cos(rot_rad);
          float sn = sin(rot_rad);
          vec2 rotated_offset = vec2(local.x * cs - local.y * sn, local.x * sn + local.y * cs);

          vec2 world_pos = cur_pos + rotated_offset;

          // カメラ変換 (screen = world * zoom + offset)
          float zoom = (u_view.x == 0.0) ? 1.0 : u_view.x;
          vec2 screen_pos = world_pos * zoom + u_view.yz;

          vec2 ndc = (screen_pos / u_resolution) * 2.0 - 1.0;
          ndc.y = ndc.y * ((u_flip_y == 0.0) ? -1.0 : u_flip_y);
          gl_Position = vec4(ndc, 0.0, 1.0);

          v_color = col;
          v_local_uv = corner;
          v_shape = shape;

          // テクスチャ UV (アニメーションフレーム対応)
          float frames = max(u_fade_uv.w, 1.0);
          float frame_idx = floor(progress * frames * 0.9999);
          float frame_uw = u_uv_rect.z / frames;
          v_uv = vec2(u_uv_rect.x + frame_idx * frame_uw + corner.x * frame_uw,
                      u_uv_rect.y + corner.y * u_uv_rect.w);
      }
    GLSL

    PARTICLE_FRAGMENT_SHADER = <<~'GLSL'
      #version 330 core
      in vec4 v_color;
      in vec2 v_uv;
      in vec2 v_local_uv;
      flat in float v_shape;

      uniform sampler2D u_texture;
      uniform vec4 u_sim;     // w: premul_rgb (1.0 when :premultiplied or :multiply)
      uniform vec4 u_fade_uv; // z: has_tex
      uniform vec4 u_turb;    // w: ring_thickness

      out vec4 fragColor;

      void main() {
          if (u_fade_uv.z > 0.5) {
              vec4 t_col = (u_sim.w > 0.5) ? vec4(v_color.rgb * v_color.a, v_color.a) : v_color;
              fragColor = t_col * texture(u_texture, v_uv);
              return;
          }

          vec2 p = (v_local_uv - vec2(0.5)) * 2.0;
          int st = int(v_shape + 0.5);
          float alpha = 1.0;
          float core_glow = 0.0;

          if (st == 0) {
              // 0: Circle (Glow Orb)
              float d2 = dot(p, p);
              if (d2 >= 1.0) {
                  fragColor = vec4(0.0);
                  return;
              }
              float d = sqrt(d2);
              alpha = smoothstep(1.0, 0.15, d);
              core_glow = exp(-d2 * 6.0) * 0.65;
          } else if (st == 1) {
              // 1: Box (Sharp/Rounded Square)
              vec2 b = abs(p);
              float d = max(b.x, b.y);
              if (d >= 1.0) {
                  fragColor = vec4(0.0);
                  return;
              }
              alpha = smoothstep(1.0, 0.82, d);
              core_glow = (1.0 - d) * 0.25;
          } else if (st == 2) {
              // 2: Spark (Needle / Capsule)
              float d2 = p.x * p.x + (p.y * p.y) * 5.0;
              if (d2 >= 1.0) {
                  fragColor = vec4(0.0);
                  return;
              }
              alpha = clamp((1.0 - d2) * 1.8, 0.0, 1.0);
              core_glow = exp(-d2 * 8.0) * 0.9;
          } else if (st == 3) {
              // 3: Ring (Shockwave / Magic Circle)
              float d = length(p);
              if (d >= 1.0) {
                  fragColor = vec4(0.0);
                  return;
              }
              float thick = clamp(u_turb.w, 0.04, 0.8);
              float ring_center = 1.0 - thick * 0.6;
              float dist_ring = abs(d - ring_center);
              alpha = smoothstep(thick, thick * 0.15, dist_ring);
              core_glow = alpha * 0.45;
          } else if (st == 4) {
              // 4: Star (4-Point Kirakira Sparkle)
              vec2 ap = abs(p);
              float star_d = pow(ap.x, 0.55) + pow(ap.y, 0.55);
              float d2 = dot(p, p);
              if (star_d >= 1.25 && d2 >= 1.0) {
                  fragColor = vec4(0.0);
                  return;
              }
              float star_a = smoothstep(1.15, 0.1, star_d);
              float center_a = exp(-d2 * 10.0);
              alpha = clamp(max(star_a, center_a), 0.0, 1.0);
              core_glow = center_a * 0.95;
          } else if (st == 5) {
              // 5: Diamond (Rhombus Crystal)
              float d = abs(p.x) + abs(p.y);
              if (d >= 1.0) {
                  fragColor = vec4(0.0);
                  return;
              }
              alpha = smoothstep(1.0, 0.78, d);
              core_glow = clamp(1.0 - d * 1.5, 0.0, 1.0) * 0.5;
          } else {
              // 6: Soft Smoke / Mist (Gaussian Puff)
              float d2 = dot(p, p);
              if (d2 >= 1.0) {
                  fragColor = vec4(0.0);
                  return;
              }
              alpha = (1.0 - d2) * (1.0 - d2);
              core_glow = 0.0;
          }

          vec3 final_rgb = mix(v_color.rgb, vec3(1.0), core_glow);
          float out_a = v_color.a * alpha;
          fragColor = (u_sim.w > 0.5) ? vec4(final_rgb * out_a, out_a) : vec4(final_rgb, out_a);
      }
    GLSL

    @default_shader = nil
    # パーティクル描画用の標準 GLSL シェーダーを返す
    #
    # - 戻り値: `Zenoo::Shader`
    def self.default_shader
      @default_shader ||= Shader.new(PARTICLE_VERTEX_SHADER, PARTICLE_FRAGMENT_SHADER)
    end

    # 内部用: GL コンテキスト破棄前に標準シェーダーキャッシュを解放する
    def self.__release_default_shader
      sh = @default_shader
      @default_shader = nil
      sh.__release_native if sh
    end

    # --- 座標・空間設定 ---
    def local_space; @local_space; end       # エミッター座標に追従させるかどうか (`Boolean`)
    def local_space=(v); @local_space = v; end # ローカル空間追従の有無を設定します
    def max_particles; @max_particles; end   # リングバッファの最大同時パーティクル数
    def write_cursor; @write_cursor; end     # @api private リングバッファ内の現在の書き込み位置インデックス
    def used_count; @used_count; end         # @api private リングバッファ内の使用済みスロット数
    def time; @time; end                     # エミッターの経過フレーム数

    # --- 放出 (Emission & Spawn Shape) ---
    def emitting; @emitting; end                     # 連続放出中かどうか (`Boolean`)
    def emitting=(v); @emitting = v; end             # 連続放出の有効・無効を設定します
    def loop_mode; @loop_mode; end                   # 寿命切れ後にパーティクルをループ再生するか (`Boolean`)
    def loop_mode=(v); @loop_mode = v; end           # ループ再生モードを設定します
    def emission_rate; @emission_rate; end           # 1フレームあたりの平均放出数
    def emission_rate=(v); @emission_rate = v; end   # 1フレームあたりの平均放出数を設定します
    def burst_count; @burst_count; end               # `burst` 呼び出し時のデフォルト放出数
    def burst_count=(v); @burst_count = v; end       # `burst` のデフォルト放出数を設定します
    def spawn_shape; @spawn_shape; end               # 発生形状 (`:point`, `:circle`, `:ring`, `:rect`, `:line`)
    def spawn_shape=(v); @spawn_shape = v; end       # 発生形状を設定します
    def spawn_radius; @spawn_radius; end             # 円・リング放出時の外半径（ピクセル）
    def spawn_radius=(v); @spawn_radius = v; end     # 円・リング放出時の外半径を設定します
    def spawn_inner_radius; @spawn_inner_radius; end # リング放出時の内半径（ピクセル）
    def spawn_inner_radius=(v); @spawn_inner_radius = v; end # リング放出時の内半径を設定します
    def spawn_width; @spawn_width; end               # 矩形・線分放出時の幅（ピクセル）
    def spawn_width=(v); @spawn_width = v; end       # 矩形・線分放出時の幅を設定します
    def spawn_height; @spawn_height; end             # 矩形放出時の高さ（ピクセル）
    def spawn_height=(v); @spawn_height = v; end     # 矩形放出時の高さを設定します
    def radial_direction; @radial_direction; end     # `true` の場合、放出位置から外側(または内側)へ向かって飛ぶ
    def radial_direction=(v); @radial_direction = v; end # 放射方向放出フラグを設定します

    # --- 寿命・運動 (Lifetime & Motion) ---
    def lifetime; @lifetime; end                     # 基準寿命（フレーム数）
    def lifetime=(v); @lifetime = v; end             # 基準寿命（フレーム数）を設定します
    def lifetime_var; @lifetime_var; end             # 寿命のランダム振れ幅（フレーム数）
    def lifetime_var=(v); @lifetime_var = v; end     # 寿命のランダム振れ幅を設定します
    def speed; @speed; end                           # 基準初速（ピクセル/フレーム）
    def speed=(v); @speed = v; end                   # 基準初速を設定します
    def speed_var; @speed_var; end                   # 初速のランダム振れ幅（ピクセル/フレーム）
    def speed_var=(v); @speed_var = v; end           # 初速のランダム振れ幅を設定します
    def spread; @spread; end                         # 放出角度の拡散範囲（度数法）
    def spread=(v); @spread = v; end                 # 放出角度の拡散範囲（度数法）を設定します
    def gravity_x; @gravity_x; end                   # X 方向加速度（ピクセル/フレーム^2）
    def gravity_x=(v); @gravity_x = v; end           # X 方向加速度を設定します
    def gravity_y; @gravity_y; end                   # Y 方向加速度（ピクセル/フレーム^2）
    def gravity_y=(v); @gravity_y = v; end           # Y 方向加速度を設定します
    def drag; @drag; end                             # 速度減衰係数（空気抵抗）
    def drag=(v); @drag = v; end                     # 速度減衰係数を設定します
    def radial_accel; @radial_accel; end             # 発生点からの放射方向加速度
    def radial_accel=(v); @radial_accel = v; end     # 放射方向加速度を設定します
    def tangential_accel; @tangential_accel; end     # 発生点まわりの接線（渦）方向加速度
    def tangential_accel=(v); @tangential_accel = v; end # 接線方向加速度を設定します
    def wobble_amp; @wobble_amp; end                 # 揺らぎ（ウォブル）振幅（ピクセル）
    def wobble_amp=(v); @wobble_amp = v; end         # 揺らぎ振幅を設定します
    def wobble_freq; @wobble_freq; end               # 揺らぎ周波数
    def wobble_freq=(v); @wobble_freq = v; end       # 揺らぎ周波数を設定します
    def spin; @spin; end                             # 基準スピン角速度（度/フレーム）
    def spin=(v); @spin = v; end                     # 基準スピン角速度を設定します
    def spin_var; @spin_var; end                     # スピン角速度のランダム振れ幅（度/フレーム）
    def spin_var=(v); @spin_var = v; end             # スピン角速度のランダム振れ幅を設定します
    def align_to_velocity; @align_to_velocity; end   # 進行方向に合わせて回転させるかどうか (`Boolean`)
    def align_to_velocity=(v); @align_to_velocity = v; end # 進行方向合わせフラグを設定します
    def stretch; @stretch; end                       # 進行方向への引き伸ばし倍率
    def stretch=(v); @stretch = v; end               # 進行方向への引き伸ばし倍率を設定します

    # --- サイズ遷移 (Size) ---
    def start_size; @start_size; end                 # 発生時のサイズ（ピクセル）
    def start_size=(v); @start_size = v; end         # 発生時のサイズを設定します
    def end_size; @end_size; end                     # 消滅時のサイズ（ピクセル）
    def end_size=(v); @end_size = v; end             # 消滅時のサイズを設定します
    def size_var; @size_var; end                     # サイズ倍率のランダム振れ幅（比率）
    def size_var=(v); @size_var = v; end             # サイズ倍率のランダム振れ幅を設定します
    def size_curve; @size_curve; end                 # サイズ補間カーブ (`:linear`, `:ease_out`, `:pulse`, `:pop` 等)
    def size_curve=(v); @size_curve = v; end         # サイズ補間カーブを設定します

    # --- カラー3点補間 & フェード (Color & Alpha Fade) ---
    def start_color; @start_color; end               # 発生時の色 (`0..255` `[r, g, b, a]` 等)
    def start_color=(v); @start_color = v; end       # 発生時の色を設定します
    def mid_color; @mid_color; end                   # 中間点の色 (`0..255` `[r, g, b, a]` 等)
    def mid_color=(v); @mid_color = v; end           # 中間点の色を設定します
    def end_color; @end_color; end                   # 消滅時の色 (`0..255` `[r, g, b, a]` 等)
    def end_color=(v); @end_color = v; end           # 消滅時の色を設定します
    def color_mid_pos; @color_mid_pos; end           # 中間色の寿命比率位置 (`0.0..1.0`)
    def color_mid_pos=(v); @color_mid_pos = v; end   # 中間色の寿命比率位置を設定します
    def color_var; @color_var; end                   # RGB明度ばらつき (0〜255基準)
    def color_var=(v); @color_var = v; end           # RGB明度ばらつき (0〜255基準) を設定します
    def fade_in; @fade_in; end                       # フェードイン区間の寿命比率 (`0.0..1.0`)
    def fade_in=(v); @fade_in = v; end               # フェードイン区間の寿命比率を設定します
    def fade_out; @fade_out; end                     # フェードアウト区間の寿命比率 (`0.0..1.0`)
    def fade_out=(v); @fade_out = v; end             # フェードアウト区間の寿命比率を設定します

    # --- 見た目・ブレンド・テクスチャ (Visuals) ---
    def shape; @shape; end                           # パーティクル描画形状 (`:circle`, `:soft_glow`, `:ring`, `:star`, `:spark` 等)
    def shape=(v); @shape = v; end                   # パーティクル描画形状を設定します
    def ring_thickness; @ring_thickness; end         # リング描画時の太さ比率 (`0.0..1.0`)
    def ring_thickness=(v); @ring_thickness = v; end # リング描画時の太さ比率を設定します
    def anim_frames; @anim_frames; end               # スプライトシートアニメーションのコマ数
    def anim_frames=(v); @anim_frames = v; end       # アニメーションのコマ数を設定します

    # GPU パーティクルエミッターを生成する
    #
    # - `x` (`Float`): エミッター基準 X 座標（`ParticleSystem` 所属時はシステム基準の相対 X 座標）
    # - `y` (`Float`): エミッター基準 Y 座標（`ParticleSystem` 所属時はシステム基準の相対 Y 座標）
    # - `max_particles:` (`Integer`): リングバッファの最大同時パーティクル数（最小 16）
    # - `opts` (`Hash`): 各種パラメータ（`emission_rate:`, `lifetime:`, `speed:`, `start_color:`, `shape:`, `blend:` 等）の初期設定
    def initialize(x = 0.0, y = 0.0, max_particles: 4000, **opts)
      super(x, y, nil, anchor: :top_left, pivot: :top_left, z: 0.0, blend: :add, camera: true)
      @__ps_owner = nil
      @max_particles = [max_particles.to_i, 16].max
      @rng = Random.new

      reset_defaults
      configure(**opts) unless opts.empty?

      init_gpu_buffer
    end

    # @api private
    def __set_owner(owner)
      @__ps_owner = owner
    end

    # ワールド X 座標を返します（`ParticleSystem` 所属時はシステム位置・回転を合成）。
    def world_x
      o = @__ps_owner
      return x unless o
      if o.angle == 0.0
        o.x + x
      else
        rad = o.angle * DEG_TO_RAD
        c = Math.cos(rad)
        s = Math.sin(rad)
        o.x + x * c - y * s
      end
    end

    # ワールド Y 座標を返します（`ParticleSystem` 所属時はシステム位置・回転を合成）。
    def world_y
      o = @__ps_owner
      return y unless o
      if o.angle == 0.0
        o.y + y
      else
        rad = o.angle * DEG_TO_RAD
        c = Math.cos(rad)
        s = Math.sin(rad)
        o.y + x * s + y * c
      end
    end

    # ワールド角度（度数法）を返します（`ParticleSystem` 所属時はシステム角度を加算）。
    def world_angle
      o = @__ps_owner
      o ? (o.angle + angle) : angle
    end

    # エミッターの各種パラメータと状態（経過時間・放出カウント）を初期値にリセットする
    #
    # - 戻り値: `self`
    def reset_defaults
      @local_space        = false
      self.camera         = true
      @emitting           = true
      @loop_mode          = false
      @emission_rate      = 2.5
      @burst_count        = 80

      @spawn_shape        = :point
      @spawn_radius       = 40.0
      @spawn_inner_radius = 0.0
      @spawn_width        = 120.0
      @spawn_height       = 40.0
      @radial_direction   = false

      @lifetime           = 48.0
      @lifetime_var       = 15.0
      @speed              = 2.6
      @speed_var          = 0.8
      self.angle          = 270.0
      @spread             = 40.0

      @gravity_x          = 0.0
      @gravity_y          = -0.011
      @drag               = 0.02
      @radial_accel       = 0.0
      @tangential_accel   = 0.0
      @wobble_amp         = 15.0
      @wobble_freq        = 0.05
      @spin               = 0.0
      @spin_var           = 1.5
      @align_to_velocity  = false
      @stretch            = 1.0

      @start_size         = 24.0
      @end_size           = 2.0
      @size_var           = 0.25
      @size_curve         = :linear

      @start_color        = [255, 240, 120, 255]
      @mid_color          = [255, 110, 30, 220]
      @end_color          = [200, 20, 10, 0]
      @color_mid_pos      = 0.45
      @color_var          = 12.0
      @fade_in            = 0.08
      @fade_out           = 0.35

      @shape              = :circle
      @ring_thickness     = 0.22
      self.blend          = :add
      self.image          = nil
      @anim_frames        = 1

      @time               = 0.0
      @emit_accumulator   = 0.0
      @write_cursor       = 0
      @used_count         = 0
      @max_expire_time    = 0.0
      @expire_times       = Array.new(@max_particles, -1.0) if @max_particles
      self
    end

    # ハッシュによる一括設定
    #
    # - `opts` (`Hash`): 各属性名（例: `emission_rate:`, `start_color:`, `blend:`）と値のペア
    # - 戻り値: `self`
    def configure(**opts)
      opts.each do |k, v|
        case k
        when :x then self.x = v
        when :y then self.y = v
        when :z then self.z = v || 0.0
        when :alpha then self.alpha = v
        when :color then self.color = v
        when :visible then self.visible = v
        when :local_space then @local_space = v
        when :camera then self.camera = v.nil? ? true : v
        when :emitting then @emitting = v
        when :loop_mode then @loop_mode = v
        when :emission_rate then @emission_rate = v
        when :burst_count then @burst_count = v
        when :spawn_shape then @spawn_shape = v
        when :spawn_radius then @spawn_radius = v
        when :spawn_inner_radius then @spawn_inner_radius = v
        when :spawn_width then @spawn_width = v
        when :spawn_height then @spawn_height = v
        when :radial_direction then @radial_direction = v
        when :lifetime then @lifetime = v
        when :lifetime_var then @lifetime_var = v
        when :speed then @speed = v
        when :speed_var then @speed_var = v
        when :angle then self.angle = v
        when :spread then @spread = v
        when :gravity_x then @gravity_x = v
        when :gravity_y then @gravity_y = v
        when :drag then @drag = v
        when :radial_accel then @radial_accel = v
        when :tangential_accel then @tangential_accel = v
        when :wobble_amp then @wobble_amp = v
        when :wobble_freq then @wobble_freq = v
        when :spin then @spin = v
        when :spin_var then @spin_var = v
        when :align_to_velocity then @align_to_velocity = v
        when :stretch then @stretch = v
        when :start_size then @start_size = v
        when :end_size then @end_size = v
        when :size_var then @size_var = v
        when :size_curve then @size_curve = v
        when :start_color then @start_color = v
        when :mid_color then @mid_color = v
        when :end_color then @end_color = v
        when :color_mid_pos then @color_mid_pos = v
        when :color_var then @color_var = v
        when :fade_in then @fade_in = v
        when :fade_out then @fade_out = v
        when :shape then @shape = v
        when :ring_thickness then @ring_thickness = v
        when :blend then self.blend = v
        when :image then self.image = v
        when :anim_frames then @anim_frames = v
        else
          raise ArgumentError, "Unknown ParticleEmitter option: #{k.inspect}"
        end
      end
      self
    end

    # 設定を Hash としてエクスポート
    #
    # - 戻り値: `Hash`（色は `[r, g, b, alpha]` の `0〜255` 配列）
    def to_h
      {
        local_space:        @local_space,
        emitting:           @emitting,
        loop_mode:          @loop_mode,
        emission_rate:      @emission_rate.round(2),
        burst_count:        @burst_count.to_i,
        spawn_shape:        @spawn_shape,
        spawn_radius:       @spawn_radius.round(2),
        spawn_inner_radius: @spawn_inner_radius.round(2),
        spawn_width:        @spawn_width.round(2),
        spawn_height:       @spawn_height.round(2),
        radial_direction:   @radial_direction,
        lifetime:           @lifetime.round(3),
        lifetime_var:       @lifetime_var.round(3),
        speed:              @speed.round(2),
        speed_var:          @speed_var.round(2),
        angle:              angle.round(2),
        spread:             @spread.round(2),
        gravity_x:          @gravity_x.round(4),
        gravity_y:          @gravity_y.round(4),
        drag:               @drag.round(4),
        radial_accel:       @radial_accel.round(4),
        tangential_accel:   @tangential_accel.round(4),
        wobble_amp:         @wobble_amp.round(2),
        wobble_freq:        @wobble_freq.round(4),
        spin:               @spin.round(2),
        spin_var:           @spin_var.round(2),
        align_to_velocity:  @align_to_velocity,
        stretch:            @stretch.round(2),
        start_size:         @start_size.round(2),
        end_size:           @end_size.round(2),
        size_var:           @size_var.round(3),
        size_curve:         @size_curve,
        start_color:        color_to_rgba_array(@start_color),
        mid_color:          color_to_rgba_array(@mid_color),
        end_color:          color_to_rgba_array(@end_color),
        color_mid_pos:      @color_mid_pos.round(3),
        color_var:          @color_var.round(1),
        fade_in:            @fade_in.round(3),
        fade_out:           @fade_out.round(3),
        shape:              @shape,
        ring_thickness:     @ring_thickness.round(3),
        blend:              blend
      }
    end

    # 現在生存中のパーティクル数 (概算または正確カウント)
    #
    # - 戻り値: `Integer`
    def alive_count
      return @max_particles if @loop_mode
      return 0 if @used_count <= 0 || @time >= @max_expire_time
      c = 0
      i = 0
      t = @time
      len = @used_count
      while i < len
        c += 1 if @expire_times[i] > t
        i += 1
      end
      c
    end

    # 全パーティクルの消去
    #
    # - 戻り値: `self`
    def clear
      @time = 0.0
      @emit_accumulator = 0.0
      @write_cursor = 0
      @used_count = 0
      @max_expire_time = 0.0
      i = 0
      while i < @max_particles
        @expire_times[i] = -1.0
        i += 1
      end
      @instance_buffer&.update("", offset: 0, count: 0)
      self
    end

    # ワンショット一斉放出 (Burst)
    # x, y, color, speed, size, angle, spread, lifetime を一時オーバーライドして放出可能
    #
    # - `count` (`Integer`): 一斉に生成するパーティクル数（省略時は `burst_count`）
    # - `x:` (`Float`, `nil`): 放出基準 X 座標の一時上書き
    # - `y:` (`Float`, `nil`): 放出基準 Y 座標の一時上書き
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): パーティクル個別の色上書き（`[r, g, b, alpha]` は `0〜255`）
    # - `speed:` (`Float`, `nil`): 初速の一時上書き
    # - `size:` (`Float`, `nil`): サイズの一時上書き
    # - `angle:` (`Float`, `nil`): 放出中心角（度数法）の一時上書き
    # - `spread:` (`Float`, `nil`): 拡散角（度数法）の一時上書き
    # - `lifetime:` (`Float`, `nil`): 寿命（フレーム数）の一時上書き
    # - 戻り値: `self`
    def burst(count = @burst_count, x: nil, y: nil, color: nil, speed: nil, size: nil, angle: nil, spread: nil, lifetime: nil)
      n = count.to_i
      return self if n <= 0
      old_speed  = @speed
      old_spread = @spread
      old_life   = @lifetime

      @speed    = speed.to_f if speed
      @spread   = spread.to_f if spread
      @lifetime = lifetime.to_f if lifetime

      size_scale = size ? (size.to_f / [@start_size, 0.1].max) : 1.0
      tint_f4    = color ? Backend.normalize_color(color) : nil

      emit_batch(
        n,
        size_scale: size_scale,
        tint_f4: tint_f4,
        override_x: x ? x.to_f : nil,
        override_y: y ? y.to_f : nil,
        override_angle: angle ? angle.to_f : nil
      )

      @speed    = old_speed
      @spread   = old_spread
      @lifetime = old_life
      self
    end

    # GPU ループモード用に全スロットを一括初期充填 (CPU転送ゼロで無限ループ再生したい場合)
    #
    # - `count` (`Integer`): 充填するパーティクル数（省略時は `max_particles`）
    # - 戻り値: `self`
    # @api private
    def fill_loop_pool!(count = @max_particles)
      clear
      @loop_mode = true
      n = [[count.to_i, 1].max, @max_particles].min
      emit_batch(n, random_time_offset: true)
      self
    end

    # 毎フレーム更新 (新規発生分のみリングバッファへ glBufferSubData 転送)
    #
    # - `frames` (`Numeric`): 進めるフレーム数（デフォルト: `1.0`）
    # - 戻り値: `self`
    def update(frames = 1.0)
      return self if vanished?

      dt = frames.to_f
      @time += dt

      if !@loop_mode && @used_count > 0
        if @time >= @max_expire_time
          @used_count = 0
          @write_cursor = 0
          @instance_buffer.update("", offset: 0, count: 0)
        else
          old_used = @used_count
          while @used_count > 0 && @expire_times[@used_count - 1] <= @time
            @used_count -= 1
          end
          if @used_count < old_used
            @write_cursor = 0 if @write_cursor >= @used_count
            @instance_buffer.update("", offset: 0, count: @used_count)
          end
        end
      end

      if !@loop_mode && @emitting && @emission_rate > 0.0
        @emit_accumulator += @emission_rate * dt
        spawn_n = @emit_accumulator.to_i
        if spawn_n > 0
          @emit_accumulator -= spawn_n.to_f
          spawn_n = @max_particles if spawn_n > @max_particles
          emit_batch(spawn_n)
        end
      end
      super()
      self
    end

    # 描画 (1 ドローコール)
    #
    # - `x:` (`Float`, `nil`): 描画位置 X の一時指定
    # - `y:` (`Float`, `nil`): 描画位置 Y の一時指定
    # - `z:` (`Float`, `nil`): 描画深度 Z の一時指定
    # - `camera:` (`Boolean`, `nil`): カメラ追従有無の一時指定
    # - 戻り値: `self`
    def draw(x: nil, y: nil, z: nil, camera: nil)
      return self if vanished? || !visible || @used_count <= 0

      __ensure_visual_caches
      o = @__ps_owner
      if o
        return self if o.vanished? || !o.visible
        o.__ensure_visual_caches
        eff_cr = o.__cr * __cr
        eff_cg = o.__cg * __cg
        eff_cb = o.__cb * __cb
        eff_ca = (o.__ca * o.__alpha_f) * (__ca * __alpha_f)
        eff_z = o.z + self.z
        eff_cam = o.camera && self.camera
      else
        eff_cr = __cr
        eff_cg = __cg
        eff_cb = __cb
        eff_ca = __ca * __alpha_f
        eff_z = self.z
        eff_cam = self.camera
      end
      eff_blend_id = __blend_id

      wx = world_x
      wy = world_y
      if @local_space
        off_x = x ? x.to_f : wx
        off_y = y ? y.to_f : wy
      else
        off_x = x ? (x.to_f - wx) : 0.0
        off_y = y ? (y.to_f - wy) : 0.0
      end
      draw_z = z ? z.to_f : eff_z
      use_cam = camera.nil? ? eff_cam : camera

      cam = Window.active_camera
      if use_cam && cam
        zoom, ox, oy = cam.view
        ox += Window.__offset_x
        oy += Window.__offset_y
      else
        zoom = 1.0
        ox = Window.__offset_x
        oy = Window.__offset_y
      end

      shape_id = SHAPES[@shape] || @shape.to_i
      curve_id = SIZE_CURVES[@size_curve] || @size_curve.to_i
      b_mode = (eff_blend_id >= 0) ? eff_blend_id : BlendMode::ALPHA
      premul_flag = (b_mode == BlendMode::PREMULTIPLIED || b_mode == BlendMode::MULTIPLY) ? 1.0 : 0.0
      loc_flag = @local_space ? 1.0 : 0.0

      img = image
      has_tex = img ? 1.0 : 0.0
      if img
        u0, v0, uw, vh = img.uv
      else
        u0 = 0.0; v0 = 0.0; uw = 1.0; vh = 1.0
      end

      sc = Backend.normalize_color(@start_color)
      mc = Backend.normalize_color(@mid_color)
      ec = Backend.normalize_color(@end_color)
      if eff_cr != 1.0 || eff_cg != 1.0 || eff_cb != 1.0 || eff_ca != 1.0
        sc = [sc[0] * eff_cr, sc[1] * eff_cg, sc[2] * eff_cb, sc[3] * eff_ca]
        mc = [mc[0] * eff_cr, mc[1] * eff_cg, mc[2] * eff_cb, mc[3] * eff_ca]
        ec = [ec[0] * eff_cr, ec[1] * eff_cg, ec[2] * eff_cb, ec[3] * eff_ca]
      end

      uniforms = {
        u_view:        [zoom, ox, oy, loc_flag],
        u_sim:         [@time, @loop_mode ? 1.0 : 0.0, shape_id.to_f, premul_flag],
        u_emitter:     [off_x, off_y, @align_to_velocity ? 1.0 : 0.0, @stretch.to_f],
        u_forces:      [@gravity_x.to_f, @gravity_y.to_f, @drag.to_f, @radial_accel.to_f],
        u_turb:        [@tangential_accel.to_f, @wobble_amp.to_f, @wobble_freq.to_f, @ring_thickness.to_f],
        u_size_fade:   [@start_size.to_f, @end_size.to_f, curve_id.to_f, @fade_in.to_f],
        u_fade_uv:     [@fade_out.to_f, @color_mid_pos.to_f, has_tex, @anim_frames.to_f],
        u_uv_rect:     [u0, v0, uw, vh],
        u_start_color: sc,
        u_mid_color:   mc,
        u_end_color:   ec
      }

      @instance_buffer.draw(
        z: draw_z,
        image: img,
        blend: b_mode,
        shader: shader,
        uniforms: uniforms
      )
      self
    end

    private

    def init_gpu_buffer
      @expire_times = Array.new(@max_particles, -1.0)
      @staging_floats = []
      @used_count = 0
      @max_expire_time = 0.0
      zero_bin = "\x00" * (@max_particles * BYTES_PER_PARTICLE)
      @instance_buffer = InstanceBuffer.new(
        data: zero_bin,
        count: @max_particles,
        layout: [4, 4, 4, 4],
        shader: ParticleEmitter.default_shader,
        blend: blend,
        retain_data: false
      )
    end

    def find_dead_slot_range(count)
      return nil if count <= 0 || count > @max_particles
      t = @time
      if @write_cursor + count <= @max_particles
        ok = true
        k = 0
        while k < count
          if @expire_times[@write_cursor + k] > t
            ok = false
            break
          end
          k += 1
        end
        return @write_cursor if ok
      end

      run = 0
      limit = @used_count
      i = 0
      while i < limit
        if @expire_times[i] <= t
          run += 1
          return (i - count + 1) if run == count
        else
          run = 0
        end
        i += 1
      end

      return @used_count if @used_count + count <= @max_particles
      nil
    end

    def emit_batch(count, random_time_offset: false, size_scale: 1.0, tint_f4: nil,
                   override_x: nil, override_y: nil, override_angle: nil)
      return if count <= 0
      if !random_time_offset && !@loop_mode && count <= @max_particles
        slot = find_dead_slot_range(count)
        if slot
          write_chunk(slot, count, random_time_offset, size_scale, tint_f4, override_x, override_y, override_angle)
          @write_cursor = (slot + count) % @max_particles
          return
        end
      end

      remaining = count
      while remaining > 0
        chunk = [remaining, @max_particles - @write_cursor].min
        write_chunk(@write_cursor, chunk, random_time_offset, size_scale, tint_f4, override_x, override_y, override_angle)
        @write_cursor = (@write_cursor + chunk) % @max_particles
        remaining -= chunk
      end
    end

    def write_chunk(start_index, count, random_time_offset, size_scale = 1.0, tint_f4 = nil,
                    override_x = nil, override_y = nil, override_angle = nil)
      @staging_floats.clear
      deg_rad = DEG_TO_RAD
      base_x = @local_space ? 0.0 : (override_x || world_x)
      base_y = @local_space ? 0.0 : (override_y || world_y)
      emit_angle = override_angle || world_angle
      s_type = SPAWN_SHAPES[@spawn_shape] || @spawn_shape.to_i
      tr = tint_f4 ? tint_f4[0] : 0.0
      tg = tint_f4 ? tint_f4[1] : 0.0
      tb = tint_f4 ? tint_f4[2] : 0.0
      ta = tint_f4 ? tint_f4[3] : -1.0

      i = 0
      while i < count
        # 1. 放出位置 (Spawn Shape) の計算
        ox = 0.0
        oy = 0.0
        spawn_ang = 0.0

        case s_type
        when 1 # :circle (円内ランダム分布)
          ang = @rng.rand * Math::PI * 2.0
          r_min = [@spawn_inner_radius.to_f, 0.0].max
          r_max = [@spawn_radius.to_f, r_min].max
          t_r = Math.sqrt(@rng.rand)
          r = r_min + (r_max - r_min) * t_r
          ox = Math.cos(ang) * r
          oy = Math.sin(ang) * r
          spawn_ang = ang
        when 2 # :ring (円周上)
          ang = @rng.rand * Math::PI * 2.0
          r = @spawn_radius.to_f + (@rng.rand * 2.0 - 1.0) * @spawn_inner_radius.to_f
          ox = Math.cos(ang) * r
          oy = Math.sin(ang) * r
          spawn_ang = ang
        when 3 # :box (矩形領域)
          ox = (@rng.rand - 0.5) * @spawn_width.to_f
          oy = (@rng.rand - 0.5) * @spawn_height.to_f
          spawn_ang = Math.atan2(oy, ox)
        when 4 # :line (線分)
          t_l = @rng.rand - 0.5
          line_rad = (emit_angle - 90.0) * deg_rad
          ox = Math.cos(line_rad) * (t_l * @spawn_width.to_f)
          oy = Math.sin(line_rad) * (t_l * @spawn_width.to_f)
          spawn_ang = emit_angle * deg_rad
        end

        px = base_x + ox
        py = base_y + oy

        # 2. 初速ベクトル
        spr = (@rng.rand * 2.0 - 1.0) * (@spread * 0.5) * deg_rad
        dir_rad = @radial_direction ? (spawn_ang + spr) : (emit_angle * deg_rad + spr)
        spd = @speed + (@rng.rand * 2.0 - 1.0) * @speed_var
        vx = Math.cos(dir_rad) * spd
        vy = Math.sin(dir_rad) * spd

        # 3. 寿命・発生時刻・サイズ倍率・スピン
        life = [@lifetime + (@rng.rand * 2.0 - 1.0) * @lifetime_var, 1.0].max
        t0 = random_time_offset ? (@time - @rng.rand * life) : @time
        size_mul = [1.0 + (@rng.rand * 2.0 - 1.0) * @size_var, 0.1].max * size_scale
        spin_spd = @spin + (@rng.rand * 2.0 - 1.0) * @spin_var

        # 4. 初期角度・揺らぎ位相・明度ばらつき・乱数シード
        ang0 = @rng.rand * 360.0
        wob_phase = @rng.rand * Math::PI * 2.0
        c_var = (@rng.rand * 2.0 - 1.0) * (@color_var.to_f / 255.0)
        r_seed = @rng.rand

        @staging_floats.push(
          px, py, vx, vy,
          t0, life, size_mul, spin_spd,
          ang0, wob_phase, c_var, r_seed,
          tr, tg, tb, ta
        )

        exp = t0 + life
        @expire_times[start_index + i] = exp
        @max_expire_time = exp if exp > @max_expire_time
        i += 1
      end

      end_idx = start_index + count
      @used_count = end_idx if end_idx > @used_count

      bin = @staging_floats.pack("f*")
      @instance_buffer.update(bin, offset: start_index * BYTES_PER_PARTICLE, count: @used_count)
    end

    def color_to_rgba_array(col)
      f4 = Backend.normalize_color(col)
      [(f4[0] * 255).round, (f4[1] * 255).round, (f4[2] * 255).round, (f4[3] * 255).round]
    end
  end

  # ====================================================================
  # マルチレイヤー・パーティクルシステム (Zenoo::ParticleSystem)
  # ====================================================================
  # - 複数の ParticleEmitter (レイヤー) を束ねて1つのリッチなエフェクトとして管理します。
  #   (例: 「閃光リング + 火花 + 爆炎 + 遅れて立ち昇る黒煙」の4層合成エフェクトなど)
  # - 組み込みプリセット (ParticleSystem.preset(:explosion) 等) も標準搭載しています。
  # ====================================================================
  class ParticleSystem < Sprite
    def emitters; @emitters; end     # 管理中の `ParticleEmitter` 配列

    # 複数エミッターを束ねるパーティクルシステムを生成する
    #
    # - `x` (`Float`): システム基準 X 座標
    # - `y` (`Float`): システム基準 Y 座標
    # - `max_particles:` (`Integer`): 初期エミッターを同時生成する場合の最大パーティクル数
    # - `z:` (`Float`): 描画深度 Z
    # - `camera:` (`Boolean`): カメラ変換の適用有無
    # - `opts` (`Hash`): 初期エミッター設定（指定時のみ1つ目のエミッターを自動追加）
    def initialize(x = 0.0, y = 0.0, max_particles: 4000, z: 0.0, camera: true, **opts)
      super(x, y, nil, anchor: :top_left, pivot: :top_left, z: z, camera: camera)
      @emitters = []

      unless opts.empty?
        add_emitter(max_particles: max_particles, **opts)
      end
    end

    # 新しいエミッターレイヤーを追加する
    #
    # - `max_particles:` (`Integer`): エミッターの最大パーティクル数
    # - `opts` (`Hash`): `ParticleEmitter.new` に渡す設定オプション
    # - 戻り値: `Zenoo::ParticleEmitter`
    def add_emitter(max_particles: 4000, **opts)
      z_off = opts.key?(:z) ? opts[:z] : (@emitters.length * 0.01)
      em = ParticleEmitter.new(0.0, 0.0, max_particles: max_particles, **opts)
      em.__set_owner(self)
      em.z = z_off
      @emitters << em
      em
    end

    # 指定インデックスのエミッターを削除する
    #
    # - `index` (`Integer`): 削除対象インデックス
    def remove_emitter(index)
      em = @emitters.delete_at(index)
      em.__set_owner(nil) if em
      em
    end

    # 指定インデックスのエミッターを取得する
    #
    # - `index` (`Integer`): エミッター番号
    # - 戻り値: `Zenoo::ParticleEmitter` | `nil`
    def [](index)
      @emitters[index]
    end

    # 先頭（プライマリ）のエミッターを返す（未作成時は自動生成）
    #
    # - 戻り値: `Zenoo::ParticleEmitter`
    def primary
      @emitters[0] ||= add_emitter
    end

    # システムを指定座標 `(nx, ny)` へ移動する（配下のエミッターは親子階層により自動追従）
    #
    # - `nx` (`Float`): 移動先 X 座標
    # - `ny` (`Float`): 移動先 Y 座標
    # - 戻り値: `self`
    def move_to(nx, ny)
      self.x = nx.to_f
      self.y = ny.to_f
      self
    end

    # 配下の全エミッターを一斉バースト放出させる
    #
    # - `count` (`Integer`, `nil`): 放出数（省略時は各エミッターの `burst_count`）
    # - `x:` (`Float`, `nil`): 放出先 X 座標（省略時はエミッター自身のワールド座標）
    # - `y:` (`Float`, `nil`): 放出先 Y 座標（省略時はエミッター自身のワールド座標）
    # - 戻り値: `self`
    def burst(count = nil, x: nil, y: nil)
      i = 0
      len = @emitters.length
      if !x.nil? || !y.nil?
        bx = x ? x.to_f : self.x
        by = y ? y.to_f : self.y
        while i < len
          em = @emitters[i]
          em.burst(count || em.burst_count, x: bx, y: by)
          i += 1
        end
      else
        while i < len
          em = @emitters[i]
          em.burst(count || em.burst_count)
          i += 1
        end
      end
      self
    end

    # 配下の全エミッターのパーティクルを消去する
    #
    # - 戻り値: `self`
    def clear
      @emitters.each(&:clear)
      self
    end

    # 配下の全エミッターの合計生存パーティクル数を返す
    #
    # - 戻り値: `Integer`
    def alive_count
      total = 0
      i = 0
      len = @emitters.length
      while i < len
        total += @emitters[i].alive_count
        i += 1
      end
      total
    end

    # 配下の全エミッターの合計最大パーティクル数を返す
    #
    # - 戻り値: `Integer`
    def max_particles
      total = 0
      i = 0
      len = @emitters.length
      while i < len
        total += @emitters[i].max_particles
        i += 1
      end
      total
    end

    # 配下の全エミッターを更新する
    #
    # - `frames` (`Numeric`): 進めるフレーム数（デフォルト: `1.0`）
    # - 戻り値: `self`
    def update(frames = 1.0)
      return self if vanished?

      super()
      i = 0
      len = @emitters.length
      while i < len
        em = @emitters[i]
        em.update(frames) unless em.vanished?
        i += 1
      end
      self
    end

    # 配下の全エミッターを消滅させる
    def vanish!
      return if vanished?
      super
      i = 0
      len = @emitters.length
      while i < len
        em = @emitters[i]
        em.vanish! unless em.vanished?
        i += 1
      end
    end

    # 配下の全エミッターを順に描画する
    #
    # - `x:` (`Float`, `nil`): 描画位置 X の一時指定
    # - `y:` (`Float`, `nil`): 描画位置 Y の一時指定
    # - `z:` (`Float`, `nil`): 基準描画深度 Z の一時指定
    # - `camera:` (`Boolean`, `nil`): カメラ追従有無の一時指定
    # - 戻り値: `self`
    def draw(x: nil, y: nil, z: nil, camera: nil)
      return self if vanished? || !visible

      dz = z ? z.to_f : self.z
      cam = camera.nil? ? self.camera : camera
      has_override = !x.nil? || !y.nil? || !z.nil? || !camera.nil?

      i = 0
      len = @emitters.length
      while i < len
        em = @emitters[i]
        if !em.vanished? && em.visible
          if !has_override
            em.draw
          else
            ez = dz + em.z
            if !x && !y && !em.local_space
              em.draw(z: ez, camera: cam)
            else
              dx = x ? x.to_f : em.world_x
              dy = y ? y.to_f : em.world_y
              em.draw(x: dx, y: dy, z: ez, camera: cam)
            end
          end
        end
        i += 1
      end
      self
    end

    # ------------------------------------------------------------------
    # リッチプリセット定義 (マルチレイヤー構成)
    # ------------------------------------------------------------------
    PRESET_NAMES = [
      :fire, :explosion, :sparks, :magic_galaxy, :charge_aura, :blizzard, :star_fountain, :cyber_portal
    ].freeze

    # 組み込みプリセットからマルチレイヤー `ParticleSystem` を生成する
    #
    # - `name` (`Symbol`): プリセット名（`:fire`, `:explosion`, `:sparks`, `:magic_galaxy`, `:charge_aura`, `:blizzard`, `:star_fountain`, `:cyber_portal`）
    # - `x` (`Float`): 配置 X 座標
    # - `y` (`Float`): 配置 Y 座標
    # - 戻り値: `Zenoo::ParticleSystem`
    def self.preset(name, x = 640.0, y = 360.0)
      ps = new(x, y)
      ps.apply_preset(name)
      ps
    end

    # 指定名の組み込みプリセット設定を自身へ適用する
    #
    # - `name` (`Symbol`, `String`): プリセット名（`PRESET_NAMES` 参照）
    # - 戻り値: `self`
    def apply_preset(name)
      i = 0
      len = @emitters.length
      while i < len
        @emitters[i].__set_owner(nil)
        i += 1
      end
      @emitters.clear
      case name.to_sym
      when :fire
        # Layer 1: 立ち昇る黒煙 (Alpha)
        add_emitter(
          max_particles: 1500,
          emitting: true, emission_rate: 1.2,
          spawn_shape: :circle, spawn_radius: 18.0,
          lifetime: 90.0, lifetime_var: 24.0,
          speed: 1.4, speed_var: 0.5, angle: 270.0, spread: 35.0,
          gravity_y: -0.01, drag: 0.013, wobble_amp: 28.0, wobble_freq: 0.037,
          start_size: 18.0, end_size: 64.0, size_curve: :ease_out,
          start_color: [90, 80, 85, 130], mid_color: [55, 55, 65, 90], end_color: [30, 30, 38, 0],
          color_mid_pos: 0.4, fade_in: 0.15, fade_out: 0.5,
          shape: :soft, blend: :alpha
        )
        # Layer 2: 紅蓮の炎コア (Add)
        add_emitter(
          max_particles: 3000,
          emitting: true, emission_rate: 5.3,
          spawn_shape: :circle, spawn_radius: 16.0,
          lifetime: 45.0, lifetime_var: 15.0,
          speed: 2.5, speed_var: 0.83, angle: 270.0, spread: 32.0,
          gravity_y: -0.017, drag: 0.02, radial_accel: -0.01, wobble_amp: 16.0, wobble_freq: 0.075,
          start_size: 32.0, end_size: 4.0, size_curve: :linear,
          start_color: [255, 250, 180, 240], mid_color: [255, 110, 20, 220], end_color: [200, 15, 5, 0],
          color_mid_pos: 0.35, fade_in: 0.08, fade_out: 0.4,
          shape: :circle, blend: :add
        )
        # Layer 3: 舞い上がる火の粉 (Spark Add)
        add_emitter(
          max_particles: 1000,
          emitting: true, emission_rate: 1.0,
          spawn_shape: :circle, spawn_radius: 22.0,
          lifetime: 78.0, lifetime_var: 30.0,
          speed: 3.67, speed_var: 1.5, angle: 270.0, spread: 50.0,
          gravity_y: -0.022, drag: 0.01, wobble_amp: 35.0, wobble_freq: 0.1,
          align_to_velocity: true, stretch: 2.2,
          start_size: 7.0, end_size: 1.5,
          start_color: [255, 255, 200, 255], mid_color: [255, 160, 40, 240], end_color: [255, 50, 10, 0],
          shape: :spark, blend: :add
        )

      when :explosion
        # Layer 1: 爆煙 (Smoke)
        add_emitter(
          max_particles: 1000,
          emitting: false, burst_count: 120,
          spawn_shape: :circle, spawn_radius: 15.0, radial_direction: true,
          lifetime: 84.0, lifetime_var: 24.0,
          speed: 4.0, speed_var: 2.0, spread: 360.0,
          gravity_y: -0.007, drag: 0.053, wobble_amp: 15.0, wobble_freq: 0.033,
          start_size: 24.0, end_size: 85.0, size_curve: :ease_out,
          start_color: [140, 120, 110, 180], mid_color: [70, 65, 75, 130], end_color: [35, 35, 45, 0],
          fade_in: 0.05, fade_out: 0.5, shape: :soft, blend: :alpha
        )
        # Layer 2: 爆炎 (Fireball)
        add_emitter(
          max_particles: 2500,
          emitting: false, burst_count: 350,
          spawn_shape: :circle, spawn_radius: 10.0, radial_direction: true,
          lifetime: 45.0, lifetime_var: 18.0,
          speed: 7.0, speed_var: 3.67, spread: 360.0,
          gravity_y: 0.011, drag: 0.067, wobble_amp: 12.0, wobble_freq: 0.083,
          start_size: 42.0, end_size: 4.0, size_curve: :ease_out,
          start_color: [255, 255, 220, 255], mid_color: [255, 120, 25, 230], end_color: [200, 20, 10, 0],
          color_mid_pos: 0.3, fade_in: 0.02, fade_out: 0.4,
          shape: :circle, blend: :add
        )
        # Layer 3: 高速飛散スパーク (Sparks)
        add_emitter(
          max_particles: 2000,
          emitting: false, burst_count: 250,
          spawn_shape: :point,
          lifetime: 66.0, lifetime_var: 24.0,
          speed: 10.83, speed_var: 4.67, spread: 360.0,
          gravity_y: 0.106, drag: 0.03,
          align_to_velocity: true, stretch: 3.2,
          start_size: 9.0, end_size: 2.0,
          start_color: [255, 255, 240, 255], mid_color: [255, 190, 60, 255], end_color: [255, 60, 10, 0],
          shape: :spark, blend: :add
        )
        # Layer 4: 衝撃波リング (Shockwave Ring)
        add_emitter(
          max_particles: 128,
          emitting: false, burst_count: 3,
          spawn_shape: :point,
          lifetime: 27.0, lifetime_var: 3.0,
          speed: 0.0, speed_var: 0.0,
          start_size: 16.0, end_size: 360.0, size_curve: :ease_out,
          start_color: [255, 240, 200, 255], mid_color: [255, 150, 50, 180], end_color: [255, 80, 20, 0],
          ring_thickness: 0.12, shape: :ring, blend: :add
        )
        burst

      when :sparks
        add_emitter(
          max_particles: 4000,
          emitting: true, emission_rate: 7.5, burst_count: 250,
          spawn_shape: :point,
          lifetime: 60.0, lifetime_var: 21.0,
          speed: 7.33, speed_var: 3.0, angle: 270.0, spread: 110.0,
          gravity_y: 0.161, drag: 0.013,
          align_to_velocity: true, stretch: 2.8,
          start_size: 8.0, end_size: 2.0,
          start_color: [255, 255, 220, 255], mid_color: [255, 180, 50, 240], end_color: [255, 50, 15, 0],
          color_mid_pos: 0.4, fade_out: 0.3,
          shape: :spark, blend: :add
        )

      when :magic_galaxy
        # Layer 1: 銀河渦巻き星屑 (Star Swirl)
        add_emitter(
          max_particles: 5000,
          emitting: true, emission_rate: 10.0, burst_count: 300,
          spawn_shape: :ring, spawn_radius: 28.0, spawn_inner_radius: 8.0, radial_direction: true,
          lifetime: 108.0, lifetime_var: 24.0,
          speed: 1.83, speed_var: 0.67, spread: 40.0,
          drag: 0.01, radial_accel: 0.0056, tangential_accel: 0.05,
          wobble_amp: 12.0, wobble_freq: 0.05, spin: 3.0, spin_var: 2.0,
          start_size: 20.0, end_size: 3.0, size_curve: :sine,
          start_color: [120, 255, 255, 255], mid_color: [190, 90, 255, 230], end_color: [255, 40, 160, 0],
          color_mid_pos: 0.5, color_var: 30.0, fade_in: 0.15, fade_out: 0.35,
          shape: :star, blend: :add
        )
        # Layer 2: 中心魔力リング脈動
        add_emitter(
          max_particles: 500,
          emitting: true, emission_rate: 0.2,
          spawn_shape: :point,
          lifetime: 66.0, lifetime_var: 6.0,
          speed: 0.0, speed_var: 0.0,
          start_size: 12.0, end_size: 220.0, size_curve: :ease_out,
          start_color: [80, 220, 255, 200], mid_color: [160, 80, 255, 120], end_color: [220, 40, 255, 0],
          ring_thickness: 0.1, shape: :ring, blend: :add
        )

      when :charge_aura
        # 外周リングから中心へ吸い込まれる「溜め / チャージ」エフェクト
        add_emitter(
          max_particles: 4000,
          local_space: true,
          emitting: true, emission_rate: 8.33, burst_count: 200,
          spawn_shape: :ring, spawn_radius: 170.0, spawn_inner_radius: 25.0, radial_direction: true,
          lifetime: 51.0, lifetime_var: 9.0,
          speed: -3.0, speed_var: 0.5, spread: 15.0,
          drag: 0.0033, radial_accel: -0.0333, tangential_accel: 0.0306,
          align_to_velocity: true, stretch: 2.2,
          start_size: 4.0, end_size: 22.0, size_curve: :ease_in,
          start_color: [40, 180, 255, 0], mid_color: [100, 240, 255, 230], end_color: [255, 255, 255, 255],
          color_mid_pos: 0.65, fade_in: 0.25, fade_out: 0.1,
          shape: :spark, blend: :add
        )
        # 中心コアの輝き
        add_emitter(
          max_particles: 1000,
          local_space: true,
          emitting: true, emission_rate: 1.5,
          spawn_shape: :circle, spawn_radius: 12.0,
          lifetime: 24.0, lifetime_var: 6.0,
          speed: 0.42, speed_var: 0.25, spread: 360.0,
          start_size: 38.0, end_size: 5.0, size_curve: :sine,
          start_color: [255, 255, 255, 255], mid_color: [100, 230, 255, 220], end_color: [40, 120, 255, 0],
          shape: :star, blend: :add
        )

      when :blizzard
        # 広範囲ボックスから吹き荒れる吹雪
        add_emitter(
          max_particles: 5000,
          emitting: true, emission_rate: 7.5,
          spawn_shape: :box, spawn_width: 750.0, spawn_height: 40.0,
          lifetime: 192.0, lifetime_var: 48.0,
          speed: 3.17, speed_var: 1.0, angle: 110.0, spread: 20.0,
          gravity_x: -0.01, gravity_y: 0.0125, drag: 0.005,
          wobble_amp: 35.0, wobble_freq: 0.03, spin: 2.0, spin_var: 3.0,
          start_size: 12.0, end_size: 4.0, size_var: 0.45,
          start_color: [240, 250, 255, 230], mid_color: [190, 225, 255, 190], end_color: [140, 190, 245, 0],
          fade_in: 0.1, fade_out: 0.3,
          shape: :diamond, blend: :add
        )

      when :star_fountain
        add_emitter(
          max_particles: 3000,
          emitting: true, emission_rate: 3.67, burst_count: 150,
          spawn_shape: :circle, spawn_radius: 10.0,
          lifetime: 90.0, lifetime_var: 18.0,
          speed: 6.33, speed_var: 1.83, angle: 270.0, spread: 65.0,
          gravity_y: 0.144, drag: 0.0067, spin: 4.0, spin_var: 3.0,
          start_size: 22.0, end_size: 6.0, size_var: 0.3,
          start_color: [255, 250, 120, 255], mid_color: [255, 180, 40, 240], end_color: [255, 80, 120, 0],
          color_var: 25.0, fade_in: 0.05, fade_out: 0.25,
          shape: :star, blend: :add
        )

      when :cyber_portal
        add_emitter(
          max_particles: 4000,
          emitting: true, emission_rate: 6.67,
          spawn_shape: :ring, spawn_radius: 110.0, spawn_inner_radius: 4.0, radial_direction: true,
          lifetime: 72.0, lifetime_var: 12.0,
          speed: 0.33, speed_var: 0.25, spread: 20.0,
          radial_accel: -0.0167, tangential_accel: 0.0722,
          spin: 1.5, spin_var: 1.5,
          start_size: 14.0, end_size: 2.0, size_curve: :sine,
          start_color: [0, 255, 180, 255], mid_color: [0, 160, 255, 220], end_color: [120, 40, 255, 0],
          shape: :box, blend: :add
        )
      end
      self
    end
  end
end

ParticleEmitter = Zenoo::ParticleEmitter
ParticleSystem  = Zenoo::ParticleSystem

Zenoo::Window.__register_native_shutdown_hook(
  -> { Zenoo::ParticleEmitter.__release_default_shader }
)
