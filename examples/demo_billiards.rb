# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ext/sound_effect'

# ==============================================================================
# Zenoo Billiards & 3D Rolling Shader Demo (TOI Continuous Collision Physics)
# - 2:1 比率の 6 ポケットテーブル + 15 球三角ラック
# - 解析的 TOI (Time of Impact) 連続衝突判定 + 同時接触 Jacobi 反復ソルバー
# - 3D クオータニオン球体シェーダー & ナンバーテクスチャアトラス
# - 左ドラッグで狙ってショット (エイム予測線付き)
# - [SPACE]: オートブレイク  |  [R]: リラック  |  [S]: 全ボール停止
# ==============================================================================

# ------------------------------------------------------------------------------
# 定数定義 (テーブル幾何・物理パラメータ)
# ------------------------------------------------------------------------------
SCREEN_W = 1280
SCREEN_H = 720

TABLE_LEFT   = 140.0
TABLE_RIGHT  = 1140.0
TABLE_TOP    = 148.0
TABLE_BOTTOM = 648.0
TABLE_W      = TABLE_RIGHT - TABLE_LEFT # 1000.0
TABLE_H      = TABLE_BOTTOM - TABLE_TOP # 500.0
TABLE_CX     = (TABLE_LEFT + TABLE_RIGHT) * 0.5 # 640.0
TABLE_CY     = (TABLE_TOP + TABLE_BOTTOM) * 0.5 # 398.0

CUSHION_DEPTH = 22.0
FRAME_WIDTH   = 28.0

BALL_RADIUS = 15.0
BALL_DIAM   = BALL_RADIUS * 2.0
CORNER_GAP  = 40.0
SIDE_GAP    = 29.0

NO_HIT           = 1.0e9
MAX_TOI_ITERS    = 64
MAX_JACOBI_ITERS = 16
MAX_WAVE_ITERS   = 24
CONTACT_EPS      = 0.03
SEP_EPS          = 0.0001
RESTITUTION_BALL      = 0.96
RESTITUTION_WALL      = 0.84
WALL_SPIN_RESTITUTION = 0.5
SLIDE_ACCEL           = 0.16
INIT_SPIN_RATIO       = 0.0
MAX_SHOT_SPEED        = 44.0
MAX_DRAG_DIST    = 220.0
AIM_MAX_DIST     = 1200.0

HEAD_STRING_X = TABLE_LEFT + 250.0 # 390.0
FOOT_SPOT_X   = TABLE_LEFT + 730.0 # 870.0

# 1〜15番の三角ラック配置順 (1番先頭・8番中央・ソリッド/ストライプをバランス配置)
RACK_ORDER = [1, 9, 2, 10, 8, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15].freeze

# ------------------------------------------------------------------------------
# 1. 衝突スパーク・パーティクル
# ------------------------------------------------------------------------------
class Spark
  def x; @x; end
  def x=(v); @x = v; end
  def y; @y; end
  def y=(v); @y = v; end
  def vx; @vx; end
  def vx=(v); @vx = v; end
  def vy; @vy; end
  def vy=(v); @vy = v; end
  def life; @life; end
  def life=(v); @life = v; end
  def max_life; @max_life; end
  def max_life=(v); @max_life = v; end
  def color; @color; end
  def color=(v); @color = v; end
  def size; @size; end
  def size=(v); @size = v; end

  def initialize(x, y, vx, vy, life, color, size = 3.0)
    @x = x.to_f
    @y = y.to_f
    @vx = vx.to_f
    @vy = vy.to_f
    @life = life
    @max_life = life
    @color = color
    @size = size
    @vanished = false
  end

  def update
    @x += @vx
    @y += @vy
    @vx *= 0.90
    @vy *= 0.90
    @life -= 1
    vanish if @life <= 0
  end

  def vanish
    @vanished = true
  end

  def vanished?
    @vanished
  end

  def draw
    ratio = @life.to_f / @max_life
    alpha = (ratio * 255).to_i
    c = [@color[0], @color[1], @color[2], alpha]
    sz = @size * ratio
    Window.draw_circle(@x, @y, sz, color: c)
  end
end

# ------------------------------------------------------------------------------
# 2. テーブル要素 (Pocket / Cushion / WallSegment / WallPin)
# ------------------------------------------------------------------------------
class Pocket
  def x; @x; end
  def x=(v); @x = v; end
  def y; @y; end
  def y=(v); @y = v; end
  def draw_r; @draw_r; end
  def draw_r=(v); @draw_r = v; end
  def capture_r; @capture_r; end
  def capture_r=(v); @capture_r = v; end
  def capture_r_sq; @capture_r_sq; end
  def capture_r_sq=(v); @capture_r_sq = v; end

  def initialize(x, y, draw_r, capture_r)
    @x = x.to_f
    @y = y.to_f
    @draw_r = draw_r.to_f
    @capture_r = capture_r.to_f
    @capture_r_sq = @capture_r * @capture_r
  end

  def draw
    Window.draw_circle(@x, @y, @draw_r + 3.0, color: [10, 14, 12, 255])
    Window.draw_circle(@x, @y, @draw_r, color: [4, 5, 6, 255])
    Window.draw_circle(@x, @y, @draw_r - 5.0, color: [0, 0, 0, 255])
  end
end

class WallSegment
  def ax; @ax; end
  def ax=(v); @ax = v; end
  def ay; @ay; end
  def ay=(v); @ay = v; end
  def bx; @bx; end
  def bx=(v); @bx = v; end
  def by; @by; end
  def by=(v); @by = v; end
  def dx; @dx; end
  def dx=(v); @dx = v; end
  def dy; @dy; end
  def dy=(v); @dy = v; end
  def len; @len; end
  def len=(v); @len = v; end
  def nx; @nx; end
  def nx=(v); @nx = v; end
  def ny; @ny; end
  def ny=(v); @ny = v; end

  # ref_gx, ref_gy は台形クッションの重心。法線はその反対側（ボール側）を向くように決定する。
  def initialize(ax, ay, bx, by, ref_gx, ref_gy)
    @ax = ax.to_f
    @ay = ay.to_f
    @bx = bx.to_f
    @by = by.to_f
    ex = @bx - @ax
    ey = @by - @ay
    @len = Math.sqrt(ex * ex + ey * ey)
    if @len > 1.0e-9
      @dx = ex / @len
      @dy = ey / @len
    else
      @dx = 1.0
      @dy = 0.0
    end
    cand_nx = -@dy
    cand_ny = @dx
    mid_x = (@ax + @bx) * 0.5
    mid_y = (@ay + @by) * 0.5
    out_x = mid_x - ref_gx.to_f
    out_y = mid_y - ref_gy.to_f
    if (out_x * cand_nx + out_y * cand_ny) < 0.0
      @nx = -cand_nx
      @ny = -cand_ny
    else
      @nx = cand_nx
      @ny = cand_ny
    end
  end
end

class WallPin
  def x; @x; end
  def x=(v); @x = v; end
  def y; @y; end
  def y=(v); @y = v; end

  def initialize(x, y)
    @x = x.to_f
    @y = y.to_f
  end
end

class Cushion
  def pts; @pts; end
  def pts=(v); @pts = v; end
  def fill_color; @fill_color; end
  def fill_color=(v); @fill_color = v; end
  def edge_color; @edge_color; end
  def edge_color=(v); @edge_color = v; end

  # 頂点順: [p0(内辺A), p1(内辺B), p2(外辺B), p3(外辺A)]
  def initialize(p0, p1, p2, p3)
    @pts = [p0, p1, p2, p3]
    @fill_color = [26, 112, 74, 255]
    @edge_color = [78, 178, 126, 255]
  end

  def center_x
    (@pts[0][0] + @pts[1][0] + @pts[2][0] + @pts[3][0]) * 0.25
  end

  def center_y
    (@pts[0][1] + @pts[1][1] + @pts[2][1] + @pts[3][1]) * 0.25
  end

  def append_geometry(segments, pins)
    gx = center_x
    gy = center_y
    p0 = @pts[0]
    p1 = @pts[1]
    p2 = @pts[2]
    p3 = @pts[3]

    # 内辺 (p0-p1) + 右ジョー (p1-p2) + 左ジョー (p3-p0) の 3 本
    segments << WallSegment.new(p0[0], p0[1], p1[0], p1[1], gx, gy)
    segments << WallSegment.new(p1[0], p1[1], p2[0], p2[1], gx, gy)
    segments << WallSegment.new(p3[0], p3[1], p0[0], p0[1], gx, gy)

    # 4 頂点を点円ピンとして登録
    pins << WallPin.new(p0[0], p0[1])
    pins << WallPin.new(p1[0], p1[1])
    pins << WallPin.new(p2[0], p2[1])
    pins << WallPin.new(p3[0], p3[1])
  end

  def draw
    p0 = @pts[0]
    p1 = @pts[1]
    p2 = @pts[2]
    p3 = @pts[3]

    # 台形を三角形 2 枚で塗りつぶす
    Window.draw_triangle(p0[0], p0[1], p1[0], p1[1], p2[0], p2[1], color: @fill_color)
    Window.draw_triangle(p0[0], p0[1], p2[0], p2[1], p3[0], p3[1], color: @fill_color)

    # 内辺とジョーにハイライトライン
    Window.draw_line(p0[0], p0[1], p1[0], p1[1], color: @edge_color, width: 2.0)
    Window.draw_line(p1[0], p1[1], p2[0], p2[1], color: [48, 138, 96, 255], width: 1.5)
    Window.draw_line(p3[0], p3[1], p0[0], p0[1], color: [48, 138, 96, 255], width: 1.5)
  end
end

# ------------------------------------------------------------------------------
# 3. ボール3D回転シェーダー (球体法線復元 + クオータニオン逆回転 + 表面模様 + 固定スペキュラ)
# ------------------------------------------------------------------------------
SPHERE_BALL_FRAG = <<~'GLSL'
#version 330 core
in vec4 v_color;
in vec2 v_uv;
uniform sampler2D u_texture;
uniform vec4 u_quat;       // ボール姿勢クオータニオン (qx, qy, qz, qw)
uniform vec4 u_ball_color; // ボール固有カラー (r, g, b, a)
uniform int  u_ball_num;   // ボール番号 (0: 手球, 1-8: ソリッド, 9-15: ストライプ)

out vec4 fragColor;

// クオータニオンによるベクトル回転
vec3 quat_rotate(vec4 q, vec3 v) {
    return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

void main() {
    // 1. UV (0..1) から 中心基準の正規化ローカル座標 (-1..1) へ変換
    vec2 p = v_uv * 2.0 - 1.0;
    float r2 = dot(p, p);
    if (r2 > 1.0) {
        discard; // 球の外側は完全透過
    }

    // 2. 画面上のワールド法線 N_world を復元 (画面右手系: x右, y下, z手前)
    float z = sqrt(max(0.0, 1.0 - r2));
    vec3 n_world = vec3(p.x, p.y, z);

    // 3. ボールローカル法線 N_local へ逆回転 (共役クオータニオン Q*)
    vec4 q_conj = vec4(-u_quat.xyz, u_quat.w);
    vec3 n_local = quat_rotate(q_conj, n_world);

    // 4. ボール表面の模様決定
    vec3 base_col = u_ball_color.rgb;
    vec3 white_col = vec3(0.97, 0.97, 0.95);

    // (A) ストライプボール (9-15番): 上下の極は白、中央の帯がカラー
    if (u_ball_num >= 9) {
        float stripe = smoothstep(0.48, 0.44, abs(n_local.y));
        base_col = mix(white_col, u_ball_color.rgb, stripe);
    } else if (u_ball_num == 0) {
        // 手球: 全体オフホワイト
        base_col = white_col;
    }

    // (B) 手球の6極赤ドット (Aramith Pro-Cup 風)
    if (u_ball_num == 0) {
        float d_x = min(length(n_local - vec3(1.0, 0.0, 0.0)), length(n_local - vec3(-1.0, 0.0, 0.0)));
        float d_y = min(length(n_local - vec3(0.0, 1.0, 0.0)), length(n_local - vec3(0.0, -1.0, 0.0)));
        float d_z = min(length(n_local - vec3(0.0, 0.0, 1.0)), length(n_local - vec3(0.0, 0.0, -1.0)));
        float min_d = min(d_x, min(d_y, d_z));
        float dot_mask = smoothstep(0.18, 0.15, min_d);
        base_col = mix(base_col, vec3(0.85, 0.15, 0.15), dot_mask);
    } else {
        // (C) 1〜15番: ローカル +X と -X の2極に白丸と数字を配置
        float dist_p = length(n_local - vec3(1.0, 0.0, 0.0));
        float dist_m = length(n_local - vec3(-1.0, 0.0, 0.0));
        float circle_r = 0.58; // 白丸サークルを拡大 (視認性大幅アップ)
        float min_dist = min(dist_p, dist_m);
        float circle_factor = smoothstep(circle_r, circle_r - 0.025, min_dist);

        // 白丸の縁取りシャドウ (背景色との境界をシャープにして白丸と数字を際立たせる)
        float border_mask = smoothstep(circle_r + 0.025, circle_r, min_dist) * (1.0 - circle_factor);
        base_col = mix(base_col, vec3(0.04, 0.04, 0.08), border_mask * 0.7);
        base_col = mix(base_col, white_col, circle_factor);

        // 数字テクスチャのサンプリング
        bool is_pos_circle = (dist_p < circle_r);
        bool is_neg_circle = (dist_m < circle_r);
        if (is_pos_circle || is_neg_circle) {
            // 文字を白丸の中央で大きくサンプリング (拡大マッピング)
            float map_scale = circle_r * 1.55;
            vec2 local_uv;
            if (is_pos_circle) {
                local_uv = vec2(-n_local.z, n_local.y) / map_scale + 0.5;
            } else {
                local_uv = vec2(n_local.z, n_local.y) / map_scale + 0.5;
            }

            if (local_uv.x >= 0.0 && local_uv.x <= 1.0 && local_uv.y >= 0.0 && local_uv.y <= 1.0) {
                float col_idx = float(u_ball_num % 4);
                float row_idx = float(u_ball_num / 4);
                vec2 atlas_uv = (vec2(col_idx, row_idx) + local_uv) * 0.25;
                vec4 tex_sample = texture(u_texture, atlas_uv);

                // テクスチャサンプルの文字コントラスト強調 (縮小ボケを完全解消してクッキリ純黒化)
                float raw_text = 1.0 - tex_sample.r;
                float text_mask = smoothstep(0.18, 0.48, raw_text);
                base_col = mix(base_col, vec3(0.02, 0.02, 0.04), text_mask * circle_factor);
            }
        }
    }

    // 5. 3D球体のライティング (光沢・陰影・スペキュラ) - ワールド法線に対して固定
    vec3 light_dir = normalize(vec3(-0.45, -0.55, 0.70)); // 左斜め上・手前からのライト
    float diff = max(dot(n_world, light_dir), 0.0) * 0.35 + 0.68;

    // スペキュラ光沢ハイライト
    vec3 view_dir = vec3(0.0, 0.0, 1.0);
    vec3 half_v = normalize(light_dir + view_dir);
    float spec = pow(max(dot(n_world, half_v), 0.0), 32.0) * 0.90;

    // 縁のフレネル/影
    float edge_darkening = pow(1.0 - n_world.z, 2.5) * 0.35;

    vec3 final_rgb = (base_col * diff) * (1.0 - edge_darkening) + vec3(spec);

    fragColor = vec4(final_rgb, 1.0);
}
GLSL

# ------------------------------------------------------------------------------
# 4. ボール (Ball) & ポケット落下アニメーション (FallingBall)
# ------------------------------------------------------------------------------
class Ball
  def x; @x; end
  def x=(v); @x = v; end
  def y; @y; end
  def y=(v); @y = v; end
  def vx; @vx; end
  def vx=(v); @vx = v; end
  def vy; @vy; end
  def vy=(v); @vy = v; end
  def sx; @sx; end
  def sx=(v); @sx = v; end
  def sy; @sy; end
  def sy=(v); @sy = v; end
  def radius; @radius; end
  def radius=(v); @radius = v; end
  def color; @color; end
  def color=(v); @color = v; end
  def number; @number; end
  def number=(v); @number = v; end
  def is_cue; @is_cue; end
  def is_cue=(v); @is_cue = v; end
  def pocketed; @pocketed; end
  def pocketed=(v); @pocketed = v; end
  def highlight; @highlight; end
  def highlight=(v); @highlight = v; end
  def quat; @quat; end
  def quat=(v); @quat = v; end

  BALL_COLORS = [
    [255, 215, 0, 255],   # 1: 黄
    [30, 120, 240, 255],  # 2: 青
    [230, 45, 45, 255],   # 3: 赤
    [155, 60, 200, 255],  # 4: 紫
    [255, 125, 30, 255],  # 5: オレンジ
    [35, 175, 80, 255],   # 6: 緑
    [150, 40, 40, 255],   # 7: えんじ
    [20, 20, 25, 255],    # 8: 黒
    [255, 215, 0, 255],   # 9: 黄ストライプ
    [30, 120, 240, 255],  # 10: 青ストライプ
    [230, 45, 45, 255],   # 11: 赤ストライプ
    [155, 60, 200, 255],  # 12: 紫ストライプ
    [255, 125, 30, 255],  # 13: オレンジストライプ
    [35, 175, 80, 255],   # 14: 緑ストライプ
    [150, 40, 40, 255]    # 15: えんじストライプ
  ].freeze

  def initialize(x, y, number = 0, radius = BALL_RADIUS)
    @x = x.to_f
    @y = y.to_f
    @vx = 0.0
    @vy = 0.0
    @sx = 0.0
    @sy = 0.0
    @radius = radius.to_f
    @number = number
    @is_cue = (number == 0)
    @color = @is_cue ? [250, 250, 252, 255] : BALL_COLORS[(number - 1) % BALL_COLORS.length]
    @pocketed = false
    @highlight = false
    init_quaternion
  end

  def init_quaternion
    if @is_cue
      # 手球は赤ドットが斜めに見える自然な姿勢
      q0 = 0.25
      q1 = 0.50
      q2 = 0.25
      q3 = 0.79
      len = Math.sqrt(q0 * q0 + q1 * q1 + q2 * q2 + q3 * q3)
      @quat = [q0 / len, q1 / len, q2 / len, q3 / len]
    else
      # ナンバーボールは手前 (Z軸方向) に白丸が向くよう初期化 (Y軸90度回転)
      @quat = [0.0, 0.7071068, 0.0, 0.7071068]
    end
  end

  def speed
    Math.sqrt(@vx * @vx + @vy * @vy)
  end

  def spin_speed
    Math.sqrt(@sx * @sx + @sy * @sy)
  end

  def moving?
    !@pocketed && (@vx.abs > 0.02 || @vy.abs > 0.02 || @sx.abs > 0.02 || @sy.abs > 0.02)
  end

  # 転がり運動に応じたクオータニオンの回転合成
  def roll(dx, dy)
    dist = Math.sqrt(dx * dx + dy * dy)
    return if dist < 0.0001

    angle = dist / @radius
    inv_len = 1.0 / dist
    ax = -dy * inv_len
    ay = dx * inv_len

    half = angle * 0.5
    s = Math.sin(half)
    c = Math.cos(half)
    dq_x = ax * s
    dq_y = ay * s
    dq_z = 0.0
    dq_w = c

    # クオータニオン積: new_Q = dQ * old_Q
    x1 = dq_x
    y1 = dq_y
    z1 = dq_z
    w1 = dq_w
    x2 = @quat[0]
    y2 = @quat[1]
    z2 = @quat[2]
    w2 = @quat[3]

    nx = w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2
    ny = w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2
    nz = w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2
    nw = w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2

    len = Math.sqrt(nx * nx + ny * ny + nz * nz + nw * nw)
    if len > 0.0
      @quat[0] = nx / len
      @quat[1] = ny / len
      @quat[2] = nz / len
      @quat[3] = nw / len
    end
  end

  def render(shader, atlas, draw_x = @x, draw_y = @y, draw_r = @radius, alpha = 255)
    # 接地シャドウ
    sh_alpha = (78 * alpha / 255).to_i
    Window.draw_circle(draw_x + 2.5, draw_y + 3.5, draw_r, color: [0, 0, 0, sh_alpha]) if sh_alpha > 0

    # ショット可能 / ホバー時の発光リング
    if @highlight && alpha == 255
      Window.draw_circle(draw_x, draw_y, draw_r + 5.0, color: [255, 240, 120, 95])
      Window.draw_circle(draw_x, draw_y, draw_r + 2.0, color: [255, 255, 255, 185])
    end

    if shader && atlas
      diam = draw_r * 2.0
      scale = diam / atlas.width
      c_f4 = [@color[0] / 255.0, @color[1] / 255.0, @color[2] / 255.0, 1.0]
      Window.draw(
        draw_x, draw_y, atlas,
        scale: scale,
        anchor: :center,
        alpha: alpha,
        shader: shader,
        uniforms: {
          u_quat: @quat,
          u_ball_color: c_f4,
          u_ball_num: @number
        }
      )
    else
      border_col = @is_cue ? [200, 200, 210, alpha] : [40, 40, 45, alpha]
      Window.draw_circle(draw_x, draw_y, draw_r, color: [@color[0], @color[1], @color[2], alpha], border_width: 1.5, border_color: border_col)
    end
  end
end

class FallingBall
  def ball; @ball; end
  def ball=(v); @ball = v; end
  def start_x; @start_x; end
  def start_x=(v); @start_x = v; end
  def start_y; @start_y; end
  def start_y=(v); @start_y = v; end
  def target_x; @target_x; end
  def target_x=(v); @target_x = v; end
  def target_y; @target_y; end
  def target_y=(v); @target_y = v; end
  def age; @age; end
  def age=(v); @age = v; end
  def max_age; @max_age; end
  def max_age=(v); @max_age = v; end

  def initialize(ball, pocket)
    @ball = ball
    @start_x = ball.x
    @start_y = ball.y
    @target_x = pocket.x
    @target_y = pocket.y
    @age = 0
    @max_age = 16
  end

  def update
    @age += 1
  end

  def finished?
    @age >= @max_age
  end

  def draw(shader, atlas)
    t = @age.to_f / @max_age
    ease = 1.0 - (1.0 - t) * (1.0 - t)
    cx = @start_x + (@target_x - @start_x) * ease
    cy = @start_y + (@target_y - @start_y) * ease
    r = @ball.radius * (1.0 - 0.55 * t)
    alpha = ((1.0 - t) * 255).to_i
    alpha = 0 if alpha < 0
    @ball.render(shader, atlas, cx, cy, r, alpha)
  end
end

# ------------------------------------------------------------------------------
# 5. 同時接触エントリ (Jacobi 反復ソルバー用)
# ------------------------------------------------------------------------------
class ContactEntry
  def kind; @kind; end           # 0: ball-ball, 1: ball-wall/pin
  def kind=(v); @kind = v; end
  def idx_a; @idx_a; end
  def idx_a=(v); @idx_a = v; end
  def idx_b; @idx_b; end
  def idx_b=(v); @idx_b = v; end
  def nx; @nx; end
  def nx=(v); @nx = v; end
  def ny; @ny; end
  def ny=(v); @ny = v; end
  def v_target; @v_target; end
  def v_target=(v); @v_target = v; end
  def j_acc; @j_acc; end
  def j_acc=(v); @j_acc = v; end
  def impact; @impact; end
  def impact=(v); @impact = v; end
  def cx; @cx; end
  def cx=(v); @cx = v; end
  def cy; @cy; end
  def cy=(v); @cy = v; end

  def initialize(kind, idx_a, idx_b, nx, ny, v_target, impact, cx, cy)
    @kind = kind
    @idx_a = idx_a
    @idx_b = idx_b
    @nx = nx.to_f
    @ny = ny.to_f
    @v_target = v_target.to_f
    @j_acc = 0.0
    @impact = impact.to_f
    @cx = cx.to_f
    @cy = cy.to_f
  end
end

# ------------------------------------------------------------------------------
# 6. ビリヤード・シミュレーター (BilliardsPlayground)
# ------------------------------------------------------------------------------
class BilliardsPlayground
  def balls; @balls; end
  def balls=(v); @balls = v; end
  def cushions; @cushions; end
  def cushions=(v); @cushions = v; end
  def pockets; @pockets; end
  def pockets=(v); @pockets = v; end
  def segments; @segments; end
  def segments=(v); @segments = v; end
  def pins; @pins; end
  def pins=(v); @pins = v; end
  def sparks; @sparks; end
  def sparks=(v); @sparks = v; end
  def falling_balls; @falling_balls; end
  def falling_balls=(v); @falling_balls = v; end
  def pocketed_order; @pocketed_order; end
  def pocketed_order=(v); @pocketed_order = v; end
  def dragging; @dragging; end
  def dragging=(v); @dragging = v; end
  def current_mouse_x; @current_mouse_x; end
  def current_mouse_x=(v); @current_mouse_x = v; end
  def current_mouse_y; @current_mouse_y; end
  def current_mouse_y=(v); @current_mouse_y = v; end
  def shots; @shots; end
  def shots=(v); @shots = v; end
  def combo; @combo; end
  def combo=(v); @combo = v; end
  def toast_text; @toast_text; end
  def toast_text=(v); @toast_text = v; end
  def toast_timer; @toast_timer; end
  def toast_timer=(v); @toast_timer = v; end
  def toast_color; @toast_color; end
  def toast_color=(v); @toast_color = v; end
  def cue_respawn_timer; @cue_respawn_timer; end
  def cue_respawn_timer=(v); @cue_respawn_timer = v; end
  def cleared; @cleared; end
  def cleared=(v); @cleared = v; end
  def shot_in_progress; @shot_in_progress; end
  def shot_in_progress=(v); @shot_in_progress = v; end
  def shot_potted_count; @shot_potted_count; end
  def shot_potted_count=(v); @shot_potted_count = v; end

  def initialize
    @cushions = []
    @pockets = []
    @segments = []
    @pins = []
    @balls = []
    @sparks = []
    @falling_balls = []
    @pocketed_order = []

    @dragging = false
    @current_mouse_x = 0.0
    @current_mouse_y = 0.0

    @shots = 0
    @combo = 0
    @shot_in_progress = false
    @shot_potted_count = 0
    @cleared = false
    @cue_respawn_timer = 0
    @toast_text = ""
    @toast_timer = 0
    @toast_color = [255, 240, 160, 255]

    @frame_ball_sfx_count = 0
    @frame_wall_sfx_count = 0
    @frame_ball_sfx_max = 0.0
    @frame_wall_sfx_max = 0.0

    build_table!

    # 3D球体シェーダーとナンバーアトラスの初期化
    @ball_shader = Shader.new(SPHERE_BALL_FRAG)
    @ball_atlas = create_ball_atlas

    init_sounds
    reset_rack!
  end

  # --------------------------------------------------------------------------
  # テーブル幾何・6ポケット・台形クッションの構築
  # --------------------------------------------------------------------------
  def build_table!
    l = TABLE_LEFT
    r = TABLE_RIGHT
    t = TABLE_TOP
    b = TABLE_BOTTOM
    cx = TABLE_CX
    d = CUSHION_DEPTH
    cg = CORNER_GAP
    sg = SIDE_GAP

    @pockets = [
      Pocket.new(l - 6.0,  t - 6.0,  28.0, 28.0), # 左上
      Pocket.new(r + 6.0,  t - 6.0,  28.0, 28.0), # 右上
      Pocket.new(l - 6.0,  b + 6.0,  28.0, 28.0), # 左下
      Pocket.new(r + 6.0,  b + 6.0,  28.0, 28.0), # 右下
      Pocket.new(cx,       t - 15.0, 26.0, 26.0), # 上中央
      Pocket.new(cx,       b + 15.0, 26.0, 26.0)  # 下中央
    ]

    # 台形クッション 6 本 (p0, p1 = 内辺、p2, p3 = 奥辺)
    @cushions = [
      # 上左
      Cushion.new([l + cg, t], [cx - sg, t], [cx - 35.0, t - d], [l + 18.0, t - d]),
      # 上右
      Cushion.new([cx + sg, t], [r - cg, t], [r - 18.0, t - d], [cx + 35.0, t - d]),
      # 下左
      Cushion.new([l + cg, b], [cx - sg, b], [cx - 35.0, b + d], [l + 18.0, b + d]),
      # 下右
      Cushion.new([cx + sg, b], [r - cg, b], [r - 18.0, b + d], [cx + 35.0, b + d]),
      # 左
      Cushion.new([l, t + cg], [l, b - cg], [l - d, b - 18.0], [l - d, t + 18.0]),
      # 右
      Cushion.new([r, t + cg], [r, b - cg], [r + d, b - 18.0], [r + d, t + 18.0])
    ]

    @segments = []
    @pins = []
    i = 0
    while i < @cushions.length
      @cushions[i].append_geometry(@segments, @pins)
      i += 1
    end
  end

  # 16球のナンバーテクスチャアトラス動的生成 (512x512, 各セル 128x128)
  def create_ball_atlas
    atlas = Image.new(512, 512)
    Image.render_to(atlas) do
      Window.clear([255, 255, 255, 255])
      16.times do |num|
        col = num % 4
        row = num / 4
        cx = col * 128 + 64
        cy = row * 128 + 64

        if num == 0
          Window.draw_circle(cx, cy, 22, color: [225, 30, 30, 255])
        else
          str = num.to_s
          Window.draw_text(
            cx, cy - 2, str,
            size: 156,
            align: :center,
            valign: :center,
            weight: 0.68,
            color: [0, 0, 0, 255]
          )

          # 6と9の識別用アンダーバー
          if num == 6 || num == 9
            Window.draw_rect(cx - 18, cy + 60, 36, 7, color: [0, 0, 0, 255])
          end
        end
      end
    end
    atlas
  end

  def init_sounds
    @snd_ball_hit = SoundEffect.tone(920, 0.03, wave: :triangle, volume: 0.6)
    @snd_wall_hit = SoundEffect.tone(360, 0.05, wave: :sine, volume: 0.5)
    @snd_shoot    = SoundEffect.sweep(300, 740, 0.08, wave: :sine, volume: 0.7)
    @snd_pocket   = SoundEffect.sweep(240, 95, 0.14, wave: :sine, volume: 0.7)
  rescue StandardError => e
    puts "Sound init note: #{e.message}"
    @snd_ball_hit = nil
    @snd_wall_hit = nil
    @snd_shoot = nil
    @snd_pocket = nil
  end

  def play_sfx(type, intensity = 1.0)
    clamped = intensity
    clamped = 0.0 if clamped < 0.0
    clamped = 1.0 if clamped > 1.0

    case type
    when :ball
      return unless @snd_ball_hit
      @snd_ball_hit.volume = 0.12 + clamped * 0.48
      @snd_ball_hit.pitch = 0.85 + rand * 0.30
      @snd_ball_hit.play
    when :wall
      return unless @snd_wall_hit
      @snd_wall_hit.volume = 0.10 + clamped * 0.40
      @snd_wall_hit.pitch = 0.90 + rand * 0.20
      @snd_wall_hit.play
    when :shoot
      return unless @snd_shoot
      @snd_shoot.volume = 0.28 + clamped * 0.48
      @snd_shoot.play
    when :pocket
      return unless @snd_pocket
      @snd_pocket.volume = 0.65
      @snd_pocket.play
    end
  rescue StandardError
    # サウンド再生例外を安全に吸収
  end

  # --------------------------------------------------------------------------
  # ラック初期化 & ユーティリティ
  # --------------------------------------------------------------------------
  def reset_rack!
    @balls.clear
    @sparks.clear
    @falling_balls.clear
    @pocketed_order.clear
    @dragging = false
    @shots = 0
    @combo = 0
    @shot_in_progress = false
    @shot_potted_count = 0
    @cleared = false
    @cue_respawn_timer = 0
    show_toast("Drag anywhere to aim & shoot!  [SPACE]: Auto Break", [140, 235, 195, 255], 150)

    # 0番: 手球
    @balls << Ball.new(HEAD_STRING_X, TABLE_CY, 0, BALL_RADIUS)

    # 1〜15番: 正三角形 5 段ラック (1-2-3-4-5、密着クラスター)
    spacing = BALL_DIAM + 0.002
    col_dx = spacing * Math.sqrt(3.0) * 0.5
    idx = 0
    row = 0
    while row < 5
      cx = FOOT_SPOT_X + row * col_dx
      start_y = TABLE_CY - row * spacing * 0.5
      col = 0
      while col <= row
        cy = start_y + col * spacing
        @balls << Ball.new(cx, cy, RACK_ORDER[idx], BALL_RADIUS)
        idx += 1
        col += 1
      end
      row += 1
    end
  end

  def cue_ball
    @balls[0]
  end

  def active_object_ball_count
    count = 0
    i = 1
    len = @balls.length
    while i < len
      count += 1 unless @balls[i].pocketed
      i += 1
    end
    count
  end

  def moving_ball_count
    count = 0
    i = 0
    len = @balls.length
    while i < len
      count += 1 if @balls[i].moving?
      i += 1
    end
    count
  end

  def any_ball_moving?
    i = 0
    len = @balls.length
    while i < len
      return true if @balls[i].moving?
      i += 1
    end
    false
  end

  def can_shoot?
    cue = cue_ball
    return false unless cue && !cue.pocketed && !@cleared
    cue.speed < 0.35 && cue.spin_speed < 0.35
  end

  def show_toast(text, color = [255, 240, 160, 255], duration = 110)
    @toast_text = text
    @toast_color = color
    @toast_timer = duration
  end

  def stop_balls!
    i = 0
    len = @balls.length
    while i < len
      b = @balls[i]
      b.vx = 0.0
      b.vy = 0.0
      b.sx = 0.0
      b.sy = 0.0
      i += 1
    end
  end

  def auto_break!
    cue = cue_ball
    return unless cue && !cue.pocketed && !@cleared
    stop_balls!

    # 先頭ボール (1番) に向けてわずかなランダム揺らぎを加えた全力ブレイク
    target = @balls[1]
    if target && !target.pocketed
      dx = target.x - cue.x
      dy = target.y - cue.y
      ang = Math.atan2(dy, dx) + (rand - 0.5) * 0.04
    else
      ang = (rand - 0.5) * 0.25
    end
    fire_cue_shot(Math.cos(ang), Math.sin(ang), MAX_SHOT_SPEED)
  end

  def fire_cue_shot(dir_x, dir_y, power)
    cue = cue_ball
    return unless cue && !cue.pocketed
    cue.vx = dir_x * power
    cue.vy = dir_y * power
    cue.sx = cue.vx * INIT_SPIN_RATIO
    cue.sy = cue.vy * INIT_SPIN_RATIO
    @shots += 1
    @shot_in_progress = true
    @shot_potted_count = 0
    spawn_sparks(cue.x, cue.y, 7, [255, 255, 210])
    play_sfx(:shoot, power / MAX_SHOT_SPEED)
  end

  # スクラッチ後に手球を左側空き位置へ復帰させる
  def respawn_cue_ball!
    cue = cue_ball
    return unless cue

    base_x = HEAD_STRING_X
    base_y = TABLE_CY
    found_x = base_x
    found_y = base_y
    found = false

    # 中心から同心円状に空き位置を探索
    ring = 0
    while ring < 14 && !found
      if ring == 0
        if position_clear?(base_x, base_y, BALL_RADIUS + 2.0)
          found_x = base_x
          found_y = base_y
          found = true
        end
      else
        dist = ring * 18.0
        steps = 12
        s = 0
        while s < steps && !found
          ang = s * (Math::PI * 2.0 / steps)
          cx = base_x + Math.cos(ang) * dist
          cy = base_y + Math.sin(ang) * dist
          if cx >= TABLE_LEFT + BALL_RADIUS + 4.0 &&
             cx <= TABLE_RIGHT - BALL_RADIUS - 4.0 &&
             cy >= TABLE_TOP + BALL_RADIUS + 4.0 &&
             cy <= TABLE_BOTTOM - BALL_RADIUS - 4.0 &&
             position_clear?(cx, cy, BALL_RADIUS + 2.0)
            found_x = cx
            found_y = cy
            found = true
          end
          s += 1
        end
      end
      ring += 1
    end

    cue.x = found_x
    cue.y = found_y
    cue.vx = 0.0
    cue.vy = 0.0
    cue.sx = 0.0
    cue.sy = 0.0
    cue.pocketed = false
    cue.init_quaternion
    show_toast("SCRATCH - Cue ball returned", [255, 195, 120, 255], 95)
  end

  def position_clear?(px, py, pad_r)
    min_d = BALL_RADIUS + pad_r
    min_d_sq = min_d * min_d
    i = 1
    len = @balls.length
    while i < len
      b = @balls[i]
      unless b.pocketed
        dx = b.x - px
        dy = b.y - py
        return false if (dx * dx + dy * dy) < min_d_sq
      end
      i += 1
    end
    true
  end

  def spawn_sparks(x, y, count = 4, color = [255, 240, 180])
    i = 0
    while i < count
      ang = rand * Math::PI * 2.0
      spd = 1.0 + rand * 3.8
      life = 8 + rand(9)
      @sparks << Spark.new(x, y, Math.cos(ang) * spd, Math.sin(ang) * spd, life, color, 2.8)
      i += 1
    end
  end

  # --------------------------------------------------------------------------
  # 解析的 TOI (Time of Impact) 判定関数 (衝突なし時は NO_HIT = 2.0)
  # --------------------------------------------------------------------------
  def toi_ball_ball(x1, y1, vx1, vy1, x2, y2, vx2, vy2, r_sum, max_t)
    px = x2 - x1
    py = y2 - y1
    vx = vx2 - vx1
    vy = vy2 - vy1
    b = px * vx + py * vy
    return NO_HIT if b >= 0.0

    c = px * px + py * py - r_sum * r_sum
    return 0.0 if c <= 0.0

    a = vx * vx + vy * vy
    return NO_HIT if a < 1.0e-12

    disc = b * b - a * c
    return NO_HIT if disc < 0.0

    t = (-b - Math.sqrt(disc)) / a
    (t >= 0.0 && t <= max_t) ? t : NO_HIT
  end

  def toi_ball_segment(bx, by, vx, vy, radius, seg, max_t)
    vn = vx * seg.nx + vy * seg.ny
    return NO_HIT if vn >= 0.0

    dist = (bx - seg.ax) * seg.nx + (by - seg.ay) * seg.ny
    if dist <= radius
      return NO_HIT if dist < -radius
      proj = (bx - seg.ax) * seg.dx + (by - seg.ay) * seg.dy
      return (proj >= 0.0 && proj <= seg.len) ? 0.0 : NO_HIT
    end

    t = (radius - dist) / vn
    return NO_HIT if t < 0.0 || t > max_t

    cx = bx + vx * t
    cy = by + vy * t
    proj = (cx - seg.ax) * seg.dx + (cy - seg.ay) * seg.dy
    (proj >= 0.0 && proj <= seg.len) ? t : NO_HIT
  end

  def toi_ball_pin(bx, by, vx, vy, radius, pin_x, pin_y, max_t)
    toi_ball_ball(bx, by, vx, vy, pin_x, pin_y, 0.0, 0.0, radius, max_t)
  end

  # 移動線分 (x0,y0)->(x1,y1) とポケット中心の最短距離でポケットイン判定
  def check_pocket_capture(ball, x0, y0, x1, y1)
    dx = x1 - x0
    dy = y1 - y0
    seg_len_sq = dx * dx + dy * dy
    pi = 0
    plen = @pockets.length
    while pi < plen
      pk = @pockets[pi]
      if seg_len_sq > 1.0e-12
        u = ((pk.x - x0) * dx + (pk.y - y0) * dy) / seg_len_sq
        u = 0.0 if u < 0.0
        u = 1.0 if u > 1.0
        cx = x0 + dx * u
        cy = y0 + dy * u
      else
        cx = x1
        cy = y1
      end
      ddx = pk.x - cx
      ddy = pk.y - cy
      if (ddx * ddx + ddy * ddy) <= pk.capture_r_sq
        handle_ball_pocketed(ball, pk)
        return true
      end
      pi += 1
    end
    false
  end

  def handle_ball_pocketed(ball, pocket)
    ball.pocketed = true
    ball.vx = 0.0
    ball.vy = 0.0
    ball.sx = 0.0
    ball.sy = 0.0
    @falling_balls << FallingBall.new(ball, pocket)
    spawn_sparks(pocket.x, pocket.y, 10, ball.is_cue ? [255, 160, 140] : [255, 240, 150])
    play_sfx(:pocket, 1.0)

    if ball.is_cue
      @cue_respawn_timer = 26
    else
      @pocketed_order << ball.number
      @shot_potted_count += 1
      if active_object_ball_count == 0
        @cleared = true
        show_toast("ALL BALLS CLEARED! (#{@shots} Shots)  -  Press [R] to Re-Rack", [120, 255, 185, 255], 999999)
      end
    end
  end

  def advance_balls(dt)
    return if dt <= 0.0
    i = 0
    len = @balls.length
    while i < len
      b = @balls[i]
      unless b.pocketed
        if b.vx != 0.0 || b.vy != 0.0
          x0 = b.x
          y0 = b.y
          b.x = x0 + b.vx * dt
          b.y = y0 + b.vy * dt
          check_pocket_capture(b, x0, y0, b.x, b.y)
        end
        if !b.pocketed && (b.sx != 0.0 || b.sy != 0.0)
          b.roll(b.sx * dt, b.sy * dt)
        end
      end
      i += 1
    end
  end

  # --------------------------------------------------------------------------
  # 同時接触・密着クラスターの波面弾性伝播ソルバー (Wavefront Elastic + Projected Jacobi)
  # --------------------------------------------------------------------------
  def resolve_contacts!
    len = @balls.length
    candidates = []
    pair_thresh = BALL_DIAM + CONTACT_EPS
    pair_thresh_sq = pair_thresh * pair_thresh
    wall_thresh = BALL_RADIUS + CONTACT_EPS

    # 1. 接触候補の一括収集 (波面ループ中は座標不変のため1回のみ)
    i = 0
    while i < len
      b1 = @balls[i]
      unless b1.pocketed
        j = i + 1
        while j < len
          b2 = @balls[j]
          unless b2.pocketed
            dx = b2.x - b1.x
            dy = b2.y - b1.y
            dist_sq = dx * dx + dy * dy
            if dist_sq <= pair_thresh_sq
              dist = Math.sqrt(dist_sq)
              if dist > 1.0e-8
                nx = dx / dist
                ny = dy / dist
              else
                nx = 1.0
                ny = 0.0
              end
              mid_x = (b1.x + b2.x) * 0.5
              mid_y = (b1.y + b2.y) * 0.5
              candidates << ContactEntry.new(0, i, j, nx, ny, 0.0, 0.0, mid_x, mid_y)
            end
          end
          j += 1
        end
      end
      i += 1
    end

    seg_len = @segments.length
    pin_len = @pins.length
    i = 0
    while i < len
      b = @balls[i]
      unless b.pocketed
        si = 0
        while si < seg_len
          seg = @segments[si]
          dist = (b.x - seg.ax) * seg.nx + (b.y - seg.ay) * seg.ny
          if dist >= -BALL_RADIUS && dist <= wall_thresh
            proj = (b.x - seg.ax) * seg.dx + (b.y - seg.ay) * seg.dy
            if proj >= -0.001 && proj <= seg.len + 0.001
              cx = b.x - seg.nx * BALL_RADIUS
              cy = b.y - seg.ny * BALL_RADIUS
              candidates << ContactEntry.new(1, i, -1, seg.nx, seg.ny, 0.0, 0.0, cx, cy)
            end
          end
          si += 1
        end

        pi = 0
        while pi < pin_len
          pin = @pins[pi]
          dx = b.x - pin.x
          dy = b.y - pin.y
          dist_sq = dx * dx + dy * dy
          if dist_sq <= wall_thresh * wall_thresh
            dist = Math.sqrt(dist_sq)
            if dist > 1.0e-8
              nx = dx / dist
              ny = dy / dist
            else
              nx = 1.0
              ny = 0.0
            end
            candidates << ContactEntry.new(1, i, -1, nx, ny, 0.0, 0.0, pin.x, pin.y)
          end
          pi += 1
        end
      end
      i += 1
    end

    cand_len = candidates.length
    return if cand_len == 0

    # 2. 波面弾性伝播ループ: 各ウェーブで「現在接近中 (vn0 < -1e-4)」の接触のみを弾性解決
    dvx = Array.new(len, 0.0)
    dvy = Array.new(len, 0.0)
    spark_contacts = 0

    wave = 0
    while wave < MAX_WAVE_ITERS
      active = []
      deg = Array.new(len, 0)

      ci = 0
      while ci < cand_len
        ct = candidates[ci]
        ia = ct.idx_a
        ba = @balls[ia]
        if ct.kind == 0
          ib = ct.idx_b
          bb = @balls[ib]
          vn0 = (bb.vx - ba.vx) * ct.nx + (bb.vy - ba.vy) * ct.ny
          if vn0 < -1.0e-4
            ct.v_target = -RESTITUTION_BALL * vn0
            ct.impact = -vn0
            ct.j_acc = 0.0
            active << ct
            deg[ia] += 1
            deg[ib] += 1
          end
        else
          vn0 = ba.vx * ct.nx + ba.vy * ct.ny
          if vn0 < -1.0e-4
            if wave == 0
              sn = ba.sx * ct.nx + ba.sy * ct.ny
              if sn < 0.0
                ba.sx -= (1.0 + WALL_SPIN_RESTITUTION) * sn * ct.nx
                ba.sy -= (1.0 + WALL_SPIN_RESTITUTION) * sn * ct.ny
              end
            end
            ct.v_target = -RESTITUTION_WALL * vn0
            ct.impact = -vn0
            ct.j_acc = 0.0
            active << ct
            deg[ia] += 1
          end
        end
        ci += 1
      end

      a_len = active.length
      break if a_len == 0

      # このウェーブの同時接近接触だけを対称 Projected Jacobi で解決
      iter = 0
      while iter < MAX_JACOBI_ITERS
        k = 0
        while k < len
          dvx[k] = 0.0
          dvy[k] = 0.0
          k += 1
        end

        max_dj = 0.0
        ai = 0
        while ai < a_len
          ct = active[ai]
          ia = ct.idx_a
          ba = @balls[ia]
          if ct.kind == 0
            ib = ct.idx_b
            bb = @balls[ib]
            vn = (bb.vx - ba.vx) * ct.nx + (bb.vy - ba.vy) * ct.ny
            da = deg[ia]
            db = deg[ib]
            max_d = da > db ? da : db
            omega = max_d > 0 ? (1.0 / max_d) : 1.0
            j_raw = (ct.v_target - vn) * 0.5
            new_j = ct.j_acc + omega * j_raw
            new_j = 0.0 if new_j < 0.0
            dj = new_j - ct.j_acc
            ct.j_acc = new_j
            if dj != 0.0
              dvx[ia] -= dj * ct.nx
              dvy[ia] -= dj * ct.ny
              dvx[ib] += dj * ct.nx
              dvy[ib] += dj * ct.ny
              abs_dj = dj.abs
              max_dj = abs_dj if abs_dj > max_dj
            end
          else
            vn = ba.vx * ct.nx + ba.vy * ct.ny
            da = deg[ia]
            omega = da > 0 ? (1.0 / da) : 1.0
            j_raw = ct.v_target - vn
            new_j = ct.j_acc + omega * j_raw
            new_j = 0.0 if new_j < 0.0
            dj = new_j - ct.j_acc
            ct.j_acc = new_j
            if dj != 0.0
              dvx[ia] += dj * ct.nx
              dvy[ia] += dj * ct.ny
              abs_dj = dj.abs
              max_dj = abs_dj if abs_dj > max_dj
            end
          end
          ai += 1
        end

        k = 0
        while k < len
          if dvx[k] != 0.0 || dvy[k] != 0.0
            bk = @balls[k]
            bk.vx += dvx[k]
            bk.vy += dvy[k]
          end
          k += 1
        end

        break if max_dj < 1.0e-5
        iter += 1
      end

      # ウェーブ内のスパークと効果音集約 (過剰発生防止のため上限6接触)
      ai = 0
      while ai < a_len
        ct = active[ai]
        imp = ct.impact
        if imp > 1.2
          if ct.kind == 0
            if spark_contacts < 6
              spawn_sparks(ct.cx, ct.cy, 2, [255, 240, 175])
              spark_contacts += 1
            end
            @frame_ball_sfx_max = imp if imp > @frame_ball_sfx_max
            @frame_ball_sfx_count += 1
          else
            if spark_contacts < 6
              spawn_sparks(ct.cx, ct.cy, 3, [160, 245, 205])
              spark_contacts += 1
            end
            @frame_wall_sfx_max = imp if imp > @frame_wall_sfx_max
            @frame_wall_sfx_count += 1
          end
        end
        ai += 1
      end

      wave += 1
    end

    # 3. 微小めり込みの安全分離
    min_pair = BALL_DIAM - SEP_EPS
    i = 0
    while i < len
      b1 = @balls[i]
      unless b1.pocketed
        j = i + 1
        while j < len
          b2 = @balls[j]
          unless b2.pocketed
            dx = b2.x - b1.x
            dy = b2.y - b1.y
            dist_sq = dx * dx + dy * dy
            if dist_sq < min_pair * min_pair
              dist = Math.sqrt(dist_sq)
              if dist > 1.0e-8
                nx = dx / dist
                ny = dy / dist
              else
                nx = 1.0
                ny = 0.0
              end
              push = (BALL_DIAM + SEP_EPS - dist) * 0.5
              b1.x -= nx * push
              b1.y -= ny * push
              b2.x += nx * push
              b2.y += ny * push
            end
          end
          j += 1
        end
      end
      i += 1
    end

    min_wall = BALL_RADIUS - SEP_EPS
    i = 0
    while i < len
      b = @balls[i]
      unless b.pocketed
        si = 0
        while si < seg_len
          seg = @segments[si]
          dist = (b.x - seg.ax) * seg.nx + (b.y - seg.ay) * seg.ny
          if dist >= -BALL_RADIUS && dist < min_wall
            proj = (b.x - seg.ax) * seg.dx + (b.y - seg.ay) * seg.dy
            if proj >= 0.0 && proj <= seg.len
              push = (BALL_RADIUS + SEP_EPS) - dist
              b.x += seg.nx * push
              b.y += seg.ny * push
            end
          end
          si += 1
        end

        pi = 0
        while pi < pin_len
          pin = @pins[pi]
          dx = b.x - pin.x
          dy = b.y - pin.y
          dist_sq = dx * dx + dy * dy
          if dist_sq < min_wall * min_wall
            dist = Math.sqrt(dist_sq)
            if dist > 1.0e-8
              nx = dx / dist
              ny = dy / dist
            else
              nx = 1.0
              ny = 0.0
            end
            push = (BALL_RADIUS + SEP_EPS) - dist
            b.x += nx * push
            b.y += ny * push
          end
          pi += 1
        end
      end
      i += 1
    end
  end

  # --------------------------------------------------------------------------
  # 1 フレーム分の TOI 物理更新
  # --------------------------------------------------------------------------
  def update_physics
    @frame_ball_sfx_count = 0
    @frame_wall_sfx_count = 0
    @frame_ball_sfx_max = 0.0
    @frame_wall_sfx_max = 0.0

    len = @balls.length
    seg_len = @segments.length
    pin_len = @pins.length

    rem = 1.0
    iter = 0
    while rem > 1.0e-6 && iter < MAX_TOI_ITERS
      min_t = NO_HIT

      # 1. ボール対ボール最短 TOI
      i = 0
      while i < len
        b1 = @balls[i]
        unless b1.pocketed
          j = i + 1
          while j < len
            b2 = @balls[j]
            unless b2.pocketed
              if b1.vx != 0.0 || b1.vy != 0.0 || b2.vx != 0.0 || b2.vy != 0.0
                t = toi_ball_ball(b1.x, b1.y, b1.vx, b1.vy, b2.x, b2.y, b2.vx, b2.vy, BALL_DIAM, rem)
                min_t = t if t < min_t
              end
            end
            j += 1
          end
        end
        i += 1
      end

      # 2. ボール対線分 / ピン最短 TOI
      i = 0
      while i < len
        b = @balls[i]
        if !b.pocketed && (b.vx != 0.0 || b.vy != 0.0)
          si = 0
          while si < seg_len
            t = toi_ball_segment(b.x, b.y, b.vx, b.vy, BALL_RADIUS, @segments[si], rem)
            min_t = t if t < min_t
            si += 1
          end

          pi = 0
          while pi < pin_len
            pin = @pins[pi]
            t = toi_ball_pin(b.x, b.y, b.vx, b.vy, BALL_RADIUS, pin.x, pin.y, rem)
            min_t = t if t < min_t
            pi += 1
          end
        end
        i += 1
      end

      if min_t > rem
        advance_balls(rem)
        break
      else
        if min_t > 0.0
          advance_balls(min_t)
          rem -= min_t
        end
        resolve_contacts!
      end

      iter += 1
    end

    # テーブルとの滑り摩擦 -> 純粋転がり遷移 (中実球モデル) + 転がり抵抗
    i = 0
    while i < len
      b = @balls[i]
      unless b.pocketed
        # 1. 滑り摩擦: 底面の滑り速度 v_slip = v - s をゼロへ収束させる
        #    中実球なので dv = -a * u, ds = +2.5 * a * u (a <= (2/7) * |v_slip|)
        slip_x = b.vx - b.sx
        slip_y = b.vy - b.sy
        slip_spd = Math.sqrt(slip_x * slip_x + slip_y * slip_y)
        if slip_spd > 0.01
          max_a = (2.0 / 7.0) * slip_spd
          a = SLIDE_ACCEL < max_a ? SLIDE_ACCEL : max_a
          inv_slip = 1.0 / slip_spd
          ux = slip_x * inv_slip
          uy = slip_y * inv_slip
          b.vx -= a * ux
          b.vy -= a * uy
          b.sx += 2.5 * a * ux
          b.sy += 2.5 * a * uy
        else
          b.sx = b.vx
          b.sy = b.vy
        end

        # 2. 転がり抵抗 (指数減衰 + 微小クーロン摩擦)
        spd = Math.sqrt(b.vx * b.vx + b.vy * b.vy)
        if spd > 0.0
          new_spd = spd * 0.991 - 0.014
          if new_spd <= 0.0
            b.vx = 0.0
            b.vy = 0.0
            if Math.sqrt(b.sx * b.sx + b.sy * b.sy) < 0.05
              b.sx = 0.0
              b.sy = 0.0
            end
          else
            scale = new_spd / spd
            b.vx *= scale
            b.vy *= scale
            if slip_spd <= 0.01
              b.sx = b.vx
              b.sy = b.vy
            end
          end
        elsif Math.sqrt(b.sx * b.sx + b.sy * b.sy) < 0.05
          b.sx = 0.0
          b.sy = 0.0
        end
      end
      i += 1
    end

    # 1 フレーム内の衝突効果音を最大衝撃でスロットル再生
    play_sfx(:ball, @frame_ball_sfx_max / 18.0) if @frame_ball_sfx_count > 0
    play_sfx(:wall, @frame_wall_sfx_max / 14.0) if @frame_wall_sfx_count > 0

    # ポケット落下アニメ更新
    fi = 0
    while fi < @falling_balls.length
      @falling_balls[fi].update
      fi += 1
    end
    @falling_balls.reject!(&:finished?)

    # スクラッチ後の手球自動復帰タイマー
    if @cue_respawn_timer > 0
      @cue_respawn_timer -= 1
      if @cue_respawn_timer == 0 && cue_ball.pocketed
        respawn_cue_ball!
      end
    end

    # ショット終了時のコンボ判定
    if @shot_in_progress && !any_ball_moving? && @falling_balls.empty?
      @shot_in_progress = false
      if @shot_potted_count > 0 && !@cleared
        @combo += @shot_potted_count
        if @combo >= 2
          show_toast("NICE! #{@combo} IN A ROW!", [255, 225, 100, 255], 95)
        end
      else
        @combo = 0
      end
    end

    # トーストタイマー更新
    @toast_timer -= 1 if @toast_timer > 0

    # スパーク更新
    Sprite.update(@sparks)
    Sprite.clean(@sparks)
  end

  # --------------------------------------------------------------------------
  # 入力処理
  # --------------------------------------------------------------------------
  def handle_input(mx, my)
    @current_mouse_x = mx
    @current_mouse_y = my

    cue = cue_ball
    cue.highlight = false if cue

    if can_shoot?
      cue.highlight = true if @dragging
      if !@dragging && cue
        dx = mx - cue.x
        dy = my - cue.y
        cue.highlight = true if (dx * dx + dy * dy) <= (cue.radius + 14.0) * (cue.radius + 14.0)
      end
    else
      @dragging = false
    end

    # 右クリックでドラッグキャンセル
    if Input.mouse_push?(:right)
      @dragging = false
    end

    # 左クリック押下: どこからでも手球基準で狙い始められる
    if Input.mouse_push?(:left) && can_shoot?
      @dragging = true
    end

    # 左クリック解放: ショット発射
    if Input.mouse_release?(:left) && @dragging
      if can_shoot? && cue
        dx = cue.x - mx
        dy = cue.y - my
        drag_dist = Math.sqrt(dx * dx + dy * dy)
        if drag_dist >= 8.0
          dist_clamped = drag_dist < MAX_DRAG_DIST ? drag_dist : MAX_DRAG_DIST
          ratio = dist_clamped / MAX_DRAG_DIST
          power = (ratio ** 1.15) * MAX_SHOT_SPEED
          fire_cue_shot(dx / drag_dist, dy / drag_dist, power)
        end
      end
      @dragging = false
    end

    reset_rack! if Input.key_push?(:r)
    auto_break! if Input.key_push?(:space)
    stop_balls! if Input.key_push?(:s)
  end

  # --------------------------------------------------------------------------
  # TOI を流用したエイム予測線
  # --------------------------------------------------------------------------
  def cast_aim_ray(dir_x, dir_y)
    cue = cue_ball
    return nil unless cue && !cue.pocketed

    best_t = AIM_MAX_DIST + 1.0
    hit_kind = 0 # 0: none, 1: ball, 2: segment, 3: pin
    hit_ball = nil
    hit_nx = 0.0
    hit_ny = 0.0

    # 1. 的球
    i = 1
    len = @balls.length
    while i < len
      b = @balls[i]
      unless b.pocketed
        t = toi_ball_ball(cue.x, cue.y, dir_x, dir_y, b.x, b.y, 0.0, 0.0, BALL_DIAM, AIM_MAX_DIST)
        if t < best_t
          best_t = t
          hit_kind = 1
          hit_ball = b
        end
      end
      i += 1
    end

    # 2. クッション線分
    si = 0
    seg_len = @segments.length
    while si < seg_len
      seg = @segments[si]
      t = toi_ball_segment(cue.x, cue.y, dir_x, dir_y, BALL_RADIUS, seg, AIM_MAX_DIST)
      if t < best_t
        best_t = t
        hit_kind = 2
        hit_nx = seg.nx
        hit_ny = seg.ny
      end
      si += 1
    end

    # 3. クッション端点ピン
    pi = 0
    pin_len = @pins.length
    while pi < pin_len
      pin = @pins[pi]
      t = toi_ball_pin(cue.x, cue.y, dir_x, dir_y, BALL_RADIUS, pin.x, pin.y, AIM_MAX_DIST)
      if t < best_t
        best_t = t
        hit_kind = 3
        gx = cue.x + dir_x * t
        gy = cue.y + dir_y * t
        nx = gx - pin.x
        ny = gy - pin.y
        n_len = Math.sqrt(nx * nx + ny * ny)
        if n_len > 1.0e-8
          hit_nx = nx / n_len
          hit_ny = ny / n_len
        else
          hit_nx = -dir_x
          hit_ny = -dir_y
        end
      end
      pi += 1
    end

    return nil if hit_kind == 0

    gx = cue.x + dir_x * best_t
    gy = cue.y + dir_y * best_t
    [hit_kind, best_t, gx, gy, hit_ball, hit_nx, hit_ny]
  end

  def draw_aim_guide
    return unless @dragging && can_shoot?
    cue = cue_ball
    return unless cue

    bx = cue.x
    by = cue.y
    mx = @current_mouse_x
    my = @current_mouse_y

    dx = bx - mx
    dy = by - my
    dist = Math.sqrt(dx * dx + dy * dy)
    return if dist < 4.0

    clamped_dist = dist < MAX_DRAG_DIST ? dist : MAX_DRAG_DIST
    ratio = clamped_dist / MAX_DRAG_DIST
    dir_x = dx / dist
    dir_y = dy / dist

    # パワー色 (水色 -> 黄 -> 赤)
    if ratio < 0.5
      r_val = (ratio * 2.0 * 255).to_i
      guide_color = [r_val, 230, 255, 225]
    else
      g_val = ((1.0 - (ratio - 0.5) * 2.0) * 225).to_i
      guide_color = [255, g_val, 60, 225]
    end

    # 引っ張り線 (キューの後ろ側)
    Window.draw_line(bx, by, mx, my, color: [255, 255, 255, 110], width: 1.5)
    Window.draw_circle(mx, my, 4.0, color: [255, 210, 90, 210])

    # TOI レイキャストで最初のヒット先を予測
    res = cast_aim_ray(dir_x, dir_y)
    if res
      hit_kind = res[0]
      gx = res[2]
      gy = res[3]
      hit_ball = res[4]
      hit_nx = res[5]
      hit_ny = res[6]

      # 手球 -> ゴーストボール
      Window.draw_line(bx, by, gx, gy, color: guide_color, width: 2.5)
      Window.draw_circle(gx, gy, BALL_RADIUS, color: [guide_color[0], guide_color[1], guide_color[2], 35], border_width: 1.5, border_color: guide_color)

      if hit_kind == 1 && hit_ball
        # 的球の進行方向
        ox = hit_ball.x - gx
        oy = hit_ball.y - gy
        olen = Math.sqrt(ox * ox + oy * oy)
        if olen > 1.0e-6
          onx = ox / olen
          ony = oy / olen
          obj_len = 55.0 + ratio * 110.0
          Window.draw_line(
            hit_ball.x, hit_ball.y,
            hit_ball.x + onx * obj_len, hit_ball.y + ony * obj_len,
            color: [255, 250, 175, 220], width: 2.5
          )

          # 手球の接線方向 (弾かれ予測)
          dot = dir_x * onx + dir_y * ony
          tx = dir_x - dot * onx
          ty = dir_y - dot * ony
          tlen = Math.sqrt(tx * tx + ty * ty)
          if tlen > 0.08
            cue_len = 36.0 + ratio * 54.0
            Window.draw_line(
              gx, gy,
              gx + tx * cue_len, gy + ty * cue_len,
              color: [220, 240, 255, 130], width: 1.5
            )
          end
        end
      elsif hit_kind == 2 || hit_kind == 3
        # クッション反射予測線
        dot = dir_x * hit_nx + dir_y * hit_ny
        rx = dir_x - 2.0 * dot * hit_nx
        ry = dir_y - 2.0 * dot * hit_ny
        ref_len = 50.0 + ratio * 80.0
        Window.draw_line(
          gx, gy,
          gx + rx * ref_len, gy + ry * ref_len,
          color: [160, 245, 210, 180], width: 2.0
        )
      end

      power_pct = (ratio * 100).to_i
      Window.draw_text(gx + 18, gy - 10, "#{power_pct}%", size: 13, color: guide_color)
    end
  end

  # --------------------------------------------------------------------------
  # 描画
  # --------------------------------------------------------------------------
  def draw_table
    # 1. ルーム背景
    Window.clear([18, 22, 26, 255])

    fx = TABLE_LEFT - CUSHION_DEPTH - FRAME_WIDTH
    fy = TABLE_TOP - CUSHION_DEPTH - FRAME_WIDTH
    fw = TABLE_W + (CUSHION_DEPTH + FRAME_WIDTH) * 2.0
    fh = TABLE_H + (CUSHION_DEPTH + FRAME_WIDTH) * 2.0

    # 2. 外枠ウッドフレーム
    Window.draw_rect(
      fx, fy, fw, fh,
      radius: 22,
      color: [66, 38, 20, 255],
      border_width: 3,
      border_color: [122, 78, 42, 255],
      shadow_blur: 22,
      shadow_color: [0, 0, 0, 180]
    )

    # コーナー真鍮風アクセント
    acc_r = 7.0
    Window.draw_circle(fx + 14, fy + 14, acc_r, color: [195, 160, 88, 255])
    Window.draw_circle(fx + fw - 14, fy + 14, acc_r, color: [195, 160, 88, 255])
    Window.draw_circle(fx + 14, fy + fh - 14, acc_r, color: [195, 160, 88, 255])
    Window.draw_circle(fx + fw - 14, fy + fh - 14, acc_r, color: [195, 160, 88, 255])

    # 3. プレイエリア フェルト面
    felt_x = TABLE_LEFT - CUSHION_DEPTH
    felt_y = TABLE_TOP - CUSHION_DEPTH
    felt_w = TABLE_W + CUSHION_DEPTH * 2.0
    felt_h = TABLE_H + CUSHION_DEPTH * 2.0
    Window.draw_rect(felt_x, felt_y, felt_w, felt_h, radius: 6, color: [18, 82, 54, 255])

    # 薄いセンター・内縁ライン & ヘッドライン
    Window.draw_rect(TABLE_LEFT, TABLE_TOP, TABLE_W, TABLE_H, color: [20, 92, 60, 255])
    Window.draw_line(HEAD_STRING_X, TABLE_TOP, HEAD_STRING_X, TABLE_BOTTOM, color: [255, 255, 255, 34], width: 1.5)
    Window.draw_circle(HEAD_STRING_X, TABLE_CY, 3.5, color: [255, 255, 255, 80])
    Window.draw_circle(FOOT_SPOT_X, TABLE_CY, 3.5, color: [255, 255, 255, 80])

    # 4. 6 本の台形クッション
    i = 0
    while i < @cushions.length
      @cushions[i].draw
      i += 1
    end

    # 5. 6 つのポケット
    i = 0
    while i < @pockets.length
      @pockets[i].draw
      i += 1
    end

    # 6. ダイヤモンドポイント (レール上の目印)
    dx_step = TABLE_W / 8.0
    k = 1
    while k < 8
      if k != 4
        px = TABLE_LEFT + k * dx_step
        Window.draw_circle(px, TABLE_TOP - CUSHION_DEPTH - 14.0, 2.5, color: [220, 200, 150, 190])
        Window.draw_circle(px, TABLE_BOTTOM + CUSHION_DEPTH + 14.0, 2.5, color: [220, 200, 150, 190])
      end
      k += 1
    end
    dy_step = TABLE_H / 4.0
    k = 1
    while k < 4
      py = TABLE_TOP + k * dy_step
      Window.draw_circle(TABLE_LEFT - CUSHION_DEPTH - 14.0, py, 2.5, color: [220, 200, 150, 190])
      Window.draw_circle(TABLE_RIGHT + CUSHION_DEPTH + 14.0, py, 2.5, color: [220, 200, 150, 190])
      k += 1
    end
  end

  def draw_hud
    # 左上コントロールパネル
    Window.draw_rect(
      24, 10, 560, 74,
      radius: 10,
      color: [14, 24, 20, 230],
      border_width: 1,
      border_color: [56, 104, 80, 255]
    )
    Window.draw_text(40, 17, "Zenoo Billiards  (TOI Physics + 3D Quat Shader)", size: 17, color: [105, 250, 182, 255])
    Window.draw_text(40, 41, "Drag: Aim & Shoot  |  [SPACE]: Auto Break  |  [R]: Re-Rack  |  [S]: Stop", size: 12, color: [215, 232, 222, 255])

    left = active_object_ball_count
    status = if @cleared
               "Cleared!"
             elsif any_ball_moving?
               "Rolling: #{moving_ball_count}"
             else
               "Ready"
             end
    Window.draw_text(40, 60, "Shots: #{@shots}  |  Left: #{left}/15  |  #{status}  |  FPS: #{Window.fps.round(1)}", size: 12, color: [255, 222, 120, 255])

    # 右上ポケット済みボールトレイ (1〜15番)
    tray_x = 610
    tray_y = 10
    tray_w = 646
    tray_h = 74
    Window.draw_rect(
      tray_x, tray_y, tray_w, tray_h,
      radius: 10,
      color: [14, 24, 20, 230],
      border_width: 1,
      border_color: [56, 104, 80, 255]
    )
    Window.draw_text(tray_x + 14, tray_y + 8, "POCKETED (#{@pocketed_order.length}/15)", size: 12, color: [165, 205, 185, 255])

    slot_start_x = tray_x + 28
    slot_y = tray_y + 46
    slot_step = 42.0
    s = 0
    while s < 15
      sx = slot_start_x + s * slot_step
      if s < @pocketed_order.length
        num = @pocketed_order[s]
        col = Ball::BALL_COLORS[(num - 1) % Ball::BALL_COLORS.length]
        Window.draw_circle(sx, slot_y, 15.0, color: col, border_width: 1.5, border_color: [20, 24, 22, 220])
        if num >= 9
          Window.draw_rect(sx - 12, slot_y - 6, 24, 12, color: [248, 248, 245, 235])
        end
        Window.draw_circle(sx, slot_y, 8.5, color: [248, 248, 245, 245])
        num_str = num.to_s
        ox = num_str.length > 1 ? -6.5 : -3.5
        Window.draw_text(sx + ox, slot_y - 6.5, num_str, size: 11, color: [20, 20, 24, 255])
      else
        Window.draw_circle(sx, slot_y, 13.0, color: [24, 38, 32, 200], border_width: 1.0, border_color: [52, 82, 68, 255])
      end
      s += 1
    end

    # トーストバナー
    if @toast_timer > 0 && @toast_text.length > 0
      bw = @toast_text.length * 9.5 + 48.0
      bw = 260.0 if bw < 260.0
      bx = TABLE_CX - bw * 0.5
      by = TABLE_TOP + 12.0
      alpha = @toast_timer < 25 ? (@toast_timer.to_f / 25.0 * 230).to_i : 230
      Window.draw_rect(bx, by, bw, 34, radius: 17, color: [10, 18, 15, alpha], border_width: 1.5, border_color: [@toast_color[0], @toast_color[1], @toast_color[2], alpha])
      Window.draw_text(TABLE_CX, by + 17, @toast_text, size: 14, align: :center, valign: :center, color: [@toast_color[0], @toast_color[1], @toast_color[2], alpha])
    end
  end

  def draw
    draw_table

    # ポケット落下アニメーション中のボール
    fi = 0
    while fi < @falling_balls.length
      @falling_balls[fi].draw(@ball_shader, @ball_atlas)
      fi += 1
    end

    # エイム予測線 (ボールの下に重ねると見やすい)
    draw_aim_guide

    # 盤上のボール (3D球体シェーダー描画)
    i = 0
    len = @balls.length
    while i < len
      b = @balls[i]
      b.render(@ball_shader, @ball_atlas) unless b.pocketed
      i += 1
    end

    # スパーク
    @sparks.each(&:draw)

    # HUD
    draw_hud
  end

  def step_frame
    mx, my = Input.mouse_pos
    handle_input(mx, my)
    update_physics
    draw
  end
end

# ------------------------------------------------------------------------------
# メインループ
# ------------------------------------------------------------------------------
playground = BilliardsPlayground.new

Window.loop(SCREEN_W, SCREEN_H, "Zenoo Billiards (TOI Physics + 3D Quat Shader)") do
  playground.step_frame
end
