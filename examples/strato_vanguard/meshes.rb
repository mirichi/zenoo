# frozen_string_literal: true

module StratoVanguard
  # プロシージャル・テクスチャ & 3D メッシュ一式 (外部アセット不要)
  class MeshBank
    def hull_tex; @hull_tex; end
    def gate_tex; @gate_tex; end
    def rock_tex; @rock_tex; end
    def shadow_tex; @shadow_tex; end
    def glow_tex; @glow_tex; end
    def ring_tex; @ring_tex; end
    def white_tex; @white_tex; end

    def ground_plane; @ground_plane; end
    def player_ship; @player_ship; end
    def player_thruster; @player_thruster; end
    def enemy_fighter; @enemy_fighter; end
    def enemy_turret_base; @enemy_turret_base; end
    def enemy_turret_head; @enemy_turret_head; end
    def enemy_cruiser; @enemy_cruiser; end
    def boss_core_hull; @boss_core_hull; end
    def boss_core_orb; @boss_core_orb; end
    def boss_wing; @boss_wing; end
    def boss_ring; @boss_ring; end
    def arch_pillar; @arch_pillar; end
    def arch_beam; @arch_beam; end
    def rock_pillar; @rock_pillar; end
    def canyon_mesa; @canyon_mesa; end
    def energy_ring; @energy_ring; end
    def laser_mesh; @laser_mesh; end
    def enemy_bolt; @enemy_bolt; end
    def missile_mesh; @missile_mesh; end
    def debris_box; @debris_box; end
    def streak_mesh; @streak_mesh; end
    def billboard_quad; @billboard_quad; end
    def shadow_quad; @shadow_quad; end

    def initialize
      @white_tex  = build_white_texture
      @hull_tex   = build_hull_texture
      @gate_tex   = build_gate_texture
      @rock_tex   = build_rock_texture
      @shadow_tex = build_shadow_texture
      @glow_tex   = build_glow_texture
      @ring_tex   = build_ring_texture

      @ground_plane      = Simple3D::Mesh3D.plane(540.0, 420.0, cols: 2, rows: 2, color: :white, image: @white_tex)
      @player_ship       = build_player_ship
      @player_thruster   = Simple3D::Mesh3D.cylinder(0.28, 0.9, slices: 10, radius_top: 0.08, color: [120, 235, 255, 255], image: @white_tex)
      @enemy_fighter     = build_enemy_fighter
      @enemy_turret_base = Simple3D::Mesh3D.cylinder(2.2, 1.8, slices: 8, radius_top: 1.5, color: [120, 126, 140, 255], image: @gate_tex)
      @enemy_turret_head = build_turret_head
      @enemy_cruiser     = build_enemy_cruiser
      @boss_core_hull    = build_boss_core_hull
      @boss_core_orb     = Simple3D::Mesh3D.sphere(2.8, slices: 14, stacks: 10, color: [255, 92, 130, 255], image: @white_tex)
      @boss_wing         = build_boss_wing
      @boss_ring         = build_torus_ring(5.2, 0.42, 16, 6, [120, 220, 255, 255])
      @arch_pillar       = Simple3D::Mesh3D.box(2.8, 17.0, 3.2, color: [215, 222, 235, 255], image: @gate_tex)
      @arch_beam         = Simple3D::Mesh3D.box(26.0, 2.2, 3.4, color: [228, 234, 244, 255], image: @gate_tex)
      @rock_pillar       = build_rock_pillar(2.8, 16.0, 7)
      @canyon_mesa       = build_canyon_mesa
      @energy_ring       = build_torus_ring(3.2, 0.28, 14, 6, [92, 248, 255, 255])
      @laser_mesh        = Simple3D::Mesh3D.box(0.24, 0.24, 5.2, color: :white, image: @white_tex)
      @enemy_bolt        = Simple3D::Mesh3D.sphere(0.62, slices: 8, stacks: 6, color: :white, image: @white_tex)
      @missile_mesh      = build_missile_mesh
      @debris_box        = Simple3D::Mesh3D.box(0.75, 0.35, 1.0, color: [255, 210, 140, 255], image: @white_tex)
      @streak_mesh       = Simple3D::Mesh3D.box(0.08, 0.08, 9.0, color: :white, image: @white_tex)
      @billboard_quad    = Simple3D::Mesh3D.quad(1.0, 1.0, anchor: :center, y_down: false, color: :white, image: @glow_tex)
      @shadow_quad       = Simple3D::Mesh3D.quad(1.0, 1.0, anchor: :center, y_down: false, color: :white, image: @shadow_tex)
    end

    # ------------------------------------------------------------------
    # プロシージャル・テクスチャ生成
    # ------------------------------------------------------------------
    def build_white_texture
      img = Zenoo::Image.new(4, 4, filter: :linear)
      img.clear([255, 255, 255, 255])
      img
    end

    def build_hull_texture
      img = Zenoo::Image.new(128, 128, filter: :linear, wrap: :repeat)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([238, 242, 248, 255])
        # パネルライン
        Zenoo::Window.draw_line(0, 32, 128, 32, width: 2, color: [175, 186, 204, 255])
        Zenoo::Window.draw_line(0, 64, 128, 64, width: 2, color: [160, 172, 192, 255])
        Zenoo::Window.draw_line(0, 96, 128, 96, width: 2, color: [175, 186, 204, 255])
        Zenoo::Window.draw_line(64, 0, 64, 128, width: 2, color: [170, 182, 200, 255])
        Zenoo::Window.draw_line(32, 32, 32, 96, width: 1, color: [190, 200, 215, 255])
        Zenoo::Window.draw_line(96, 32, 96, 96, width: 1, color: [190, 200, 215, 255])
        # 微細なリベット・メンテナンスハッチ
        Zenoo::Window.draw_rect(12, 42, 14, 14, color: [224, 230, 240, 255], border_width: 1, border_color: [165, 178, 196, 255])
        Zenoo::Window.draw_rect(102, 74, 14, 14, color: [224, 230, 240, 255], border_width: 1, border_color: [165, 178, 196, 255])
      end
      img
    end

    def build_gate_texture
      img = Zenoo::Image.new(128, 128, filter: :linear, wrap: :repeat)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([204, 212, 224, 255])
        # 上下パネル分割
        y = 0
        while y < 128
          Zenoo::Window.draw_rect(4, y + 4, 120, 24, color: [188, 196, 210, 255], border_width: 2, border_color: [120, 130, 148, 255])
          y += 32
        end
        # 警告ストライプ帯 (下段)
        sx = -32
        while sx < 160
          Zenoo::Window.draw_line(sx, 128, sx + 18, 102, width: 8, color: [248, 178, 42, 255])
          sx += 24
        end
        Zenoo::Window.draw_rect(0, 96, 128, 6, color: [52, 58, 72, 255])
      end
      img
    end

    def build_rock_texture
      img = Zenoo::Image.new(128, 128, filter: :linear, wrap: :repeat)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([218, 212, 206, 255])
        # 地層ストライプ
        bands = [
          [0,   18, [202, 194, 186, 255]],
          [18,  14, [232, 224, 214, 255]],
          [32,  26, [186, 176, 168, 255]],
          [58,  16, [224, 216, 206, 255]],
          [74,  28, [176, 166, 158, 255]],
          [102, 26, [198, 190, 182, 255]]
        ]
        i = 0
        while i < bands.length
          b = bands[i]
          Zenoo::Window.draw_rect(0, b[0], 128, b[1], color: b[2])
          i += 1
        end
      end
      img
    end

    def build_shadow_texture
      img = Zenoo::Image.new(64, 64, filter: :linear)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        r = 28
        while r >= 4
          t = 1.0 - (r.to_f / 28.0)
          alpha = (18 + t * 44).to_i
          Zenoo::Window.draw_circle(32, 32, r, color: [8, 12, 22, alpha])
          r -= 4
        end
      end
      img
    end

    def build_glow_texture
      img = Zenoo::Image.new(64, 64, filter: :linear)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        r = 30
        while r >= 2
          t = 1.0 - (r.to_f / 30.0)
          alpha = (t * t * 145).to_i.clamp(0, 255)
          Zenoo::Window.draw_circle(32, 32, r, color: [255, 255, 255, alpha])
          r -= 3
        end
        Zenoo::Window.draw_circle(32, 32, 8, color: [255, 255, 255, 255])
      end
      img
    end

    def build_ring_texture
      img = Zenoo::Image.new(128, 128, filter: :linear)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_circle(64, 64, 54, color: [0, 0, 0, 0], border_width: 10, border_color: [255, 255, 255, 85])
        Zenoo::Window.draw_circle(64, 64, 54, color: [0, 0, 0, 0], border_width: 5,  border_color: [255, 255, 255, 220])
        Zenoo::Window.draw_circle(64, 64, 54, color: [0, 0, 0, 0], border_width: 2,  border_color: [255, 255, 255, 255])
      end
      img
    end

    # ------------------------------------------------------------------
    # 三角形 / 四角形ビルダヘルパー (CCW 外向き法線自動計算, 色は 0..255)
    # ------------------------------------------------------------------
    def push_tri(verts, idxs, p0, p1, p2, col, uv0 = [0.0, 0.0], uv1 = [1.0, 0.0], uv2 = [0.5, 1.0])
      ux = p1[0] - p0[0]; uy = p1[1] - p0[1]; uz = p1[2] - p0[2]
      vx = p2[0] - p0[0]; vy = p2[1] - p0[1]; vz = p2[2] - p0[2]
      nx = uy * vz - uz * vy
      ny = uz * vx - ux * vz
      nz = ux * vy - uy * vx
      len = Math.sqrt(nx * nx + ny * ny + nz * nz)
      if len > 1.0e-8
        nx /= len; ny /= len; nz /= len
      else
        nx = 0.0; ny = 1.0; nz = 0.0
      end

      base = verts.length / 12
      r = col[0].to_f; g = col[1].to_f; b = col[2].to_f; a = (col[3] || 255).to_f
      verts << p0[0] << p0[1] << p0[2] << nx << ny << nz << uv0[0] << uv0[1] << r << g << b << a
      verts << p1[0] << p1[1] << p1[2] << nx << ny << nz << uv1[0] << uv1[1] << r << g << b << a
      verts << p2[0] << p2[1] << p2[2] << nx << ny << nz << uv2[0] << uv2[1] << r << g << b << a
      idxs << base << base + 1 << base + 2
    end

    def push_quad(verts, idxs, p0, p1, p2, p3, col)
      push_tri(verts, idxs, p0, p1, p2, col, [0.0, 1.0], [1.0, 1.0], [1.0, 0.0])
      push_tri(verts, idxs, p0, p2, p3, col, [0.0, 1.0], [1.0, 0.0], [0.0, 0.0])
    end

    # 左右対称パーツを自動生成するヘルパー (sx = 1.0 右, -1.0 左は巻き順反転で外向き維持)
    def push_sym_tri(verts, idxs, p0, p1, p2, col)
      push_tri(verts, idxs, p0, p1, p2, col)
      m0 = [-p0[0], p0[1], p0[2]]
      m1 = [-p1[0], p1[1], p1[2]]
      m2 = [-p2[0], p2[1], p2[2]]
      push_tri(verts, idxs, m0, m2, m1, col)
    end

    # ------------------------------------------------------------------
    # 自機 STRATO-01 (前方向 = -Z, 右 = +X, 上 = +Y)
    # ------------------------------------------------------------------
    def build_player_ship
      verts = []
      idxs = []

      hull_w  = [236, 242, 250, 255]
      hull_lt = [196, 210, 228, 255]
      hull_dk = [88,  104, 134, 255]
      wing_bl = [38,  108, 224, 255]
      wing_or = [255, 132, 42,  255]
      canopy  = [44,  204, 255, 255]

      # 主要座標
      nose     = [0.0,  0.04, -3.15]
      top_f    = [0.0,  0.52, -0.85]
      top_r    = [0.0,  0.46,  1.25]
      bot_f    = [0.0, -0.34, -0.95]
      bot_r    = [0.0, -0.26,  1.30]
      side_f   = [0.56, 0.04, -0.90]
      side_r   = [0.72, 0.02,  1.32]

      # ノーズ & 胴体 (外向き CCW 法線)
      push_sym_tri(verts, idxs, nose, top_f, side_f, hull_w)
      push_sym_tri(verts, idxs, nose, side_f, bot_f, hull_lt)
      push_sym_tri(verts, idxs, top_f, side_r, side_f, hull_w)
      push_sym_tri(verts, idxs, top_f, top_r, side_r, hull_w)
      push_sym_tri(verts, idxs, bot_f, side_r, bot_r, hull_dk)
      push_sym_tri(verts, idxs, bot_f, side_f, side_r, hull_dk)

      # キャノピー (前方ガラス)
      c_front = [0.0, 0.44, -1.25]
      c_top   = [0.0, 0.80, -0.25]
      c_rear  = [0.0, 0.48,  0.65]
      c_side  = [0.36, 0.36, -0.22]
      push_sym_tri(verts, idxs, c_front, c_top, c_side, canopy)
      push_sym_tri(verts, idxs, c_top, c_rear, c_side, canopy)

      # 主翼 (アーウィン風・シャープに後退するロングウイング, 上面 +Y CCW)
      w_rf = [0.56,  0.08, -0.60]
      w_rr = [0.72,  0.08,  1.28]
      w_tip_f = [3.15, -0.18,  1.05]
      w_tip_r = [2.85, -0.22,  1.88]
      w_bot_r = [0.70, -0.14,  1.28]
      w_bot_f = [0.56, -0.10, -0.60]
      push_sym_tri(verts, idxs, w_rf, w_tip_r, w_tip_f, wing_bl)
      push_sym_tri(verts, idxs, w_rf, w_rr, w_tip_r, hull_w)
      push_sym_tri(verts, idxs, w_bot_f, w_tip_f, w_tip_r, hull_dk)
      push_sym_tri(verts, idxs, w_bot_f, w_tip_r, w_bot_r, hull_dk)
      # 翼後端の厚み面 (+Z 向き)
      push_sym_tri(verts, idxs, w_rr, w_bot_r, w_tip_r, wing_bl)
      push_sym_tri(verts, idxs, w_tip_r, w_bot_r, [2.85, -0.28, 1.88], wing_bl)

      # ウイングチップのオレンジアクセント・垂直フィン (両面)
      f_top = [3.08, 0.86, 1.55]
      push_sym_tri(verts, idxs, w_tip_f, f_top, w_tip_r, wing_or)
      push_sym_tri(verts, idxs, w_tip_f, w_tip_r, f_top, wing_or)

      # 胴体両脇のエアインテーク＆ナセル (Gディフューザー風フィン)
      g_f = [0.95,  0.14, -0.45]
      g_t = [1.22,  0.76,  1.15]
      g_r = [0.98,  0.10,  1.45]
      g_b = [1.02, -0.24,  1.25]
      push_sym_tri(verts, idxs, g_f, g_t, g_r, wing_bl)
      push_sym_tri(verts, idxs, g_f, g_r, g_t, hull_w)
      push_sym_tri(verts, idxs, g_f, g_r, g_b, hull_dk)

      # 背面キャップ (+Z 向き CCW)
      push_sym_tri(verts, idxs, top_r, bot_r, side_r, [48, 58, 78, 255])

      Simple3D::Mesh3D.from_data(verts, idxs, image: @hull_tex)
    end

    # ------------------------------------------------------------------
    # 敵迎撃機 (鋭利なデルタ翼, 前方向 = +Z にしてプレイヤー側を向く)
    # ------------------------------------------------------------------
    def build_enemy_fighter
      verts = []
      idxs = []
      body_dk = [52,  54,  68,  255]
      wing_rd = [226, 52,  66,  255]
      wing_or = [255, 148, 52,  255]
      eye     = [255, 224, 92,  255]

      nose = [0.0,  0.0,   2.8]
      top  = [0.0,  0.65, -0.2]
      bot  = [0.0, -0.45, -0.2]
      rear = [0.0,  0.12, -2.0]
      wtip = [2.6, -0.18, -1.6]
      wf   = [0.8,  0.1,   0.4]

      push_sym_tri(verts, idxs, nose, top, wf, body_dk)
      push_sym_tri(verts, idxs, nose, wf, bot, body_dk)
      push_sym_tri(verts, idxs, wf, top, wtip, wing_rd)
      push_sym_tri(verts, idxs, wf, wtip, bot, wing_rd)
      push_sym_tri(verts, idxs, top, rear, wtip, wing_or)
      push_sym_tri(verts, idxs, wtip, rear, bot, body_dk)
      push_sym_tri(verts, idxs, top, [0.42, 0.36, 0.65], nose, eye)

      Simple3D::Mesh3D.from_data(verts, idxs, image: @hull_tex)
    end

    # 地上砲台の砲塔部
    def build_turret_head
      verts = []
      idxs = []
      c_main = [188, 72, 68, 255]
      c_bar  = [76,  84, 98, 255]
      # 箱型砲塔
      push_quad(verts, idxs, [-1.1, 0.0,  1.1], [ 1.1, 0.0,  1.1], [ 0.9, 1.3,  0.9], [-0.9, 1.3,  0.9], c_main)
      push_quad(verts, idxs, [ 1.1, 0.0, -1.1], [-1.1, 0.0, -1.1], [-0.9, 1.3, -0.9], [ 0.9, 1.3, -0.9], c_main)
      push_quad(verts, idxs, [ 1.1, 0.0,  1.1], [ 1.1, 0.0, -1.1], [ 0.9, 1.3, -0.9], [ 0.9, 1.3,  0.9], c_main)
      push_quad(verts, idxs, [-1.1, 0.0, -1.1], [-1.1, 0.0,  1.1], [-0.9, 1.3,  0.9], [-0.9, 1.3, -0.9], c_main)
      push_quad(verts, idxs, [-0.9, 1.3,  0.9], [ 0.9, 1.3,  0.9], [ 0.9, 1.3, -0.9], [-0.9, 1.3, -0.9], [230, 120, 82, 255])
      # 連装砲身 (+Z 向き)
      push_quad(verts, idxs, [-0.55, 0.55, 1.0], [-0.25, 0.55, 1.0], [-0.25, 0.9, 1.0], [-0.55, 0.9, 1.0], c_bar)
      push_quad(verts, idxs, [-0.55, 0.9,  3.2], [-0.25, 0.9,  3.2], [-0.25, 0.9, 1.0], [-0.55, 0.9, 1.0], c_bar)
      push_quad(verts, idxs, [ 0.25, 0.9,  3.2], [ 0.55, 0.9,  3.2], [ 0.55, 0.9, 1.0], [ 0.25, 0.9, 1.0], c_bar)
      Simple3D::Mesh3D.from_data(verts, idxs, image: @gate_tex)
    end

    # 中型戦艦
    def build_enemy_cruiser
      verts = []
      idxs = []
      hull_a = [96,  106, 128, 255]
      hull_b = [62,  68,  86,  255]
      stripe = [235, 86,  62,  255]

      # 中央艦体
      push_sym_tri(verts, idxs, [0.0,  0.2,  6.0], [2.2,  0.8,  1.2], [0.0,  1.6,  0.8], hull_a)
      push_sym_tri(verts, idxs, [0.0,  0.2,  6.0], [0.0, -1.2,  1.0], [2.2,  0.8,  1.2], hull_b)
      push_sym_tri(verts, idxs, [2.2,  0.8,  1.2], [2.6,  0.4, -4.8], [0.0,  1.4, -4.2], hull_a)
      push_sym_tri(verts, idxs, [2.2,  0.8,  1.2], [0.0,  1.4, -4.2], [0.0,  1.6,  0.8], hull_a)
      push_sym_tri(verts, idxs, [2.2,  0.8,  1.2], [0.0, -1.2,  1.0], [2.6,  0.4, -4.8], hull_b)
      # 左右の張り出しウイング
      push_sym_tri(verts, idxs, [2.1,  0.4,  0.6], [6.2, -0.3, -1.8], [2.5,  0.3, -3.8], stripe)
      push_sym_tri(verts, idxs, [2.1,  0.2,  0.6], [2.5,  0.1, -3.8], [6.2, -0.5, -1.8], hull_b)
      # 艦橋
      push_sym_tri(verts, idxs, [0.0, 2.9, -1.8], [0.9, 1.5, -1.2], [0.9, 1.5, -3.6], stripe)
      push_sym_tri(verts, idxs, [0.0, 2.9, -1.8], [0.0, 1.5, -0.8], [0.9, 1.5, -1.2], hull_a)

      Simple3D::Mesh3D.from_data(verts, idxs, image: @hull_tex)
    end

    # ボス本体 (SKY FORTRESS VALKYRIE)
    def build_boss_core_hull
      verts = []
      idxs = []
      arm_a = [88,  98,  124, 255]
      arm_b = [52,  58,  78,  255]
      gold  = [246, 178, 56,  255]
      red   = [224, 62,  76,  255]

      # 六角形の巨大装甲フレーム
      push_sym_tri(verts, idxs, [0.0,  4.8,  1.2], [5.8,  2.6,  0.8], [4.2,  4.4, -2.5], arm_a)
      push_sym_tri(verts, idxs, [0.0,  4.8,  1.2], [4.2,  4.4, -2.5], [0.0,  5.2, -3.5], arm_a)
      push_sym_tri(verts, idxs, [5.8,  2.6,  0.8], [6.4, -2.2,  0.8], [5.0, -2.8, -3.2], arm_b)
      push_sym_tri(verts, idxs, [5.8,  2.6,  0.8], [5.0, -2.8, -3.2], [4.2,  4.4, -2.5], arm_a)
      push_sym_tri(verts, idxs, [6.4, -2.2,  0.8], [0.0, -4.4,  1.2], [0.0, -4.8, -3.2], arm_b)
      push_sym_tri(verts, idxs, [6.4, -2.2,  0.8], [0.0, -4.8, -3.2], [5.0, -2.8, -3.2], arm_b)

      # 前面ブレードクラウン
      push_sym_tri(verts, idxs, [0.0,  6.2,  2.4], [3.6,  3.2,  2.2], [1.4,  3.4,  0.2], gold)
      push_sym_tri(verts, idxs, [0.0, -5.6,  2.2], [1.6, -3.2,  0.2], [3.4, -2.8,  2.0], red)

      # 背面閉じ
      push_sym_tri(verts, idxs, [0.0,  5.2, -3.5], [4.2,  4.4, -2.5], [5.0, -2.8, -3.2], arm_b)
      push_sym_tri(verts, idxs, [0.0,  5.2, -3.5], [5.0, -2.8, -3.2], [0.0, -4.8, -3.2], arm_b)

      Simple3D::Mesh3D.from_data(verts, idxs, image: @gate_tex)
    end

    # ボス左右ウイング砲台 (片側形状、右はそのまま・左は sx: -1.0 または ry 反転で使用)
    def build_boss_wing
      verts = []
      idxs = []
      w_main = [110, 122, 152, 255]
      w_red  = [232, 68,  78,  255]
      w_dk   = [54,  62,  82,  255]

      push_quad(verts, idxs, [-5.2, -0.9,  2.0], [ 5.2, -0.9,  2.0], [ 4.2,  1.2,  1.2], [-4.2,  1.2,  1.2], w_main)
      push_quad(verts, idxs, [ 5.2, -0.9, -2.4], [-5.2, -0.9, -2.4], [-4.2,  1.2, -1.8], [ 4.2,  1.2, -1.8], w_dk)
      push_quad(verts, idxs, [-4.2,  1.2,  1.2], [ 4.2,  1.2,  1.2], [ 4.2,  1.2, -1.8], [-4.2,  1.2, -1.8], w_red)
      push_quad(verts, idxs, [-5.2, -0.9, -2.4], [ 5.2, -0.9, -2.4], [ 5.2, -0.9,  2.0], [-5.2, -0.9,  2.0], w_dk)
      push_quad(verts, idxs, [ 5.2, -0.9,  2.0], [ 5.2, -0.9, -2.4], [ 4.2,  1.2, -1.8], [ 4.2,  1.2,  1.2], w_red)
      push_quad(verts, idxs, [-5.2, -0.9, -2.4], [-5.2, -0.9,  2.0], [-4.2,  1.2,  1.2], [-4.2,  1.2, -1.8], w_red)

      Simple3D::Mesh3D.from_data(verts, idxs, image: @gate_tex)
    end

    # 岩柱 (障害物)
    def build_rock_pillar(radius, height, sides)
      verts = []
      idxs = []
      c_bot = [164, 152, 144, 255]
      c_top = [228, 218, 206, 255]
      rng = Random.new(421)

      ring_b = []
      ring_m = []
      ring_t = []
      i = 0
      while i < sides
        ang = (i.to_f / sides.to_f) * TWO_PI
        rb = radius * (0.85 + rng.rand * 0.35)
        rm = radius * (0.72 + rng.rand * 0.28)
        rt = radius * (0.28 + rng.rand * 0.22)
        ring_b << [Math.cos(ang) * rb, 0.0, Math.sin(ang) * rb]
        ring_m << [Math.cos(ang) * rm, height * 0.58, Math.sin(ang) * rm]
        ring_t << [Math.cos(ang) * rt, height, Math.sin(ang) * rt]
        i += 1
      end

      apex = [0.0, height + 1.2, 0.0]
      i = 0
      while i < sides
        j = (i + 1) % sides
        push_quad(verts, idxs, ring_b[j], ring_b[i], ring_m[i], ring_m[j], c_bot)
        push_quad(verts, idxs, ring_m[j], ring_m[i], ring_t[i], ring_t[j], c_top)
        push_tri(verts, idxs, ring_t[j], ring_t[i], apex, c_top)
        i += 1
      end

      Simple3D::Mesh3D.from_data(verts, idxs, image: @rock_tex)
    end

    # 左右の渓谷メサ (高速で後ろへ流れる巨大岩壁)
    def build_canyon_mesa
      verts = []
      idxs = []
      c_low  = [150, 142, 134, 255]
      c_mid  = [192, 182, 172, 255]
      c_high = [226, 218, 208, 255]
      sides = 6
      ring_b = []
      ring_t = []
      rng = Random.new(907)
      i = 0
      while i < sides
        ang = (i.to_f / sides.to_f) * TWO_PI
        rb = 16.0 * (0.8 + rng.rand * 0.4)
        rt = 10.5 * (0.7 + rng.rand * 0.35)
        ring_b << [Math.cos(ang) * rb, 0.0, Math.sin(ang) * rb]
        ring_t << [Math.cos(ang) * rt, 22.0, Math.sin(ang) * rt]
        i += 1
      end
      i = 0
      while i < sides
        j = (i + 1) % sides
        col = (i % 2 == 0) ? c_low : c_mid
        push_quad(verts, idxs, ring_b[j], ring_b[i], ring_t[i], ring_t[j], col)
        push_tri(verts, idxs, ring_t[j], ring_t[i], [0.0, 23.0, 0.0], c_high)
        i += 1
      end
      Simple3D::Mesh3D.from_data(verts, idxs, image: @rock_tex)
    end

    # トーラスリング (エネルギーリング / ボス周回リング)
    def build_torus_ring(major_r, minor_r, segs, tube_segs, col)
      verts = []
      idxs = []
      ring_pts = []
      i = 0
      while i < segs
        u = (i.to_f / segs.to_f) * TWO_PI
        cu = Math.cos(u); su = Math.sin(u)
        loop_pts = []
        j = 0
        while j < tube_segs
          v = (j.to_f / tube_segs.to_f) * TWO_PI
          cv = Math.cos(v); sv = Math.sin(v)
          rr = major_r + minor_r * cv
          loop_pts << [rr * cu, rr * su, minor_r * sv]
          j += 1
        end
        ring_pts << loop_pts
        i += 1
      end

      i = 0
      while i < segs
        ni = (i + 1) % segs
        j = 0
        while j < tube_segs
          nj = (j + 1) % tube_segs
          push_quad(verts, idxs, ring_pts[i][j], ring_pts[ni][j], ring_pts[ni][nj], ring_pts[i][nj], col)
          j += 1
        end
        i += 1
      end

      Simple3D::Mesh3D.from_data(verts, idxs, image: @white_tex)
    end

    # ホーミングミサイル弾体
    def build_missile_mesh
      verts = []
      idxs = []
      c_body = [242, 246, 255, 255]
      c_tip  = [255, 118, 42,  255]
      push_sym_tri(verts, idxs, [0.0, 0.0, -1.5], [0.22, 0.22, -0.6], [0.0, 0.28, -0.6], c_tip)
      push_sym_tri(verts, idxs, [0.0, 0.0, -1.5], [0.0, -0.28, -0.6], [0.22, 0.22, -0.6], c_tip)
      push_sym_tri(verts, idxs, [0.22, 0.22, -0.6], [0.22, 0.22, 1.0], [0.0, 0.28, 1.0], c_body)
      push_sym_tri(verts, idxs, [0.22, 0.22, -0.6], [0.0, 0.28, 1.0], [0.0, 0.28, -0.6], c_body)
      push_sym_tri(verts, idxs, [0.22, -0.22, -0.6], [0.0, -0.28, 1.0], [0.22, -0.22, 1.0], c_body)
      push_sym_tri(verts, idxs, [0.22, 0.0, 0.3], [0.72, 0.0, 1.05], [0.22, 0.0, 1.05], c_tip)
      Simple3D::Mesh3D.from_data(verts, idxs, image: @white_tex)
    end
  end
end
