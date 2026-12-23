# frozen_string_literal: true

module WireRush
  # ==============================================================================
  # 2D ボーン階層 + 2関節 IK サイバーランナー & なびく Ribbon マフラー
  # - ワイヤー接続時／照準時に前腕をアンカー方向へ IK 伸長
  # - 手首先端座標 (hand_x, hand_y) からワイヤーを射出
  # - 遠心力と速度方向に応じて体幹前傾・後ろ腕・両脚がダイナミックに連動
  # ==============================================================================
  class RunnerRig
    def hand_x; @hand_x; end
    def hand_y; @hand_y; end

    def initialize
      @pelvis = Bone.new(START_X, START_Y, name: :pelvis)
      @spine  = Bone.new(0.0, -4.0, angle: -90.0, length: 20.0, parent: @pelvis, name: :spine)
      @head   = Bone.new(20.0, 0.0, angle: 0.0, length: 10.0, parent: @spine, name: :head)

      @shoulder_f = Bone.new(16.0, 2.0, parent: @spine, name: :shoulder_f)
      @arm_f_u, @arm_f_l = Bone.chain(@shoulder_f, [15.0, 16.0], name_prefix: "arm_f")

      @shoulder_b = Bone.new(16.0, -2.0, parent: @spine, name: :shoulder_b)
      @arm_b_u, @arm_b_l = Bone.chain(@shoulder_b, [14.0, 15.0], name_prefix: "arm_b")

      @hip_f = Bone.new(2.0, 3.0, parent: @pelvis, name: :hip_f)
      @thigh_f, @calf_f = Bone.chain(@hip_f, [17.0, 18.0], name_prefix: "leg_f")

      @hip_b = Bone.new(-2.0, 3.0, parent: @pelvis, name: :hip_b)
      @thigh_b, @calf_b = Bone.chain(@hip_b, [17.0, 18.0], name_prefix: "leg_b")

      # 発光マフラー（Ribbon）
      @scarf = Ribbon.new(
        max_points: 26,
        width: 14.0,
        fade: true,
        taper: true,
        start_alpha: 245.0,
        end_alpha: 0.0,
        color: MAGENTA,
        blend: :add
      )

      @hand_x = START_X + 18.0
      @hand_y = START_Y - 12.0
    end

    def reset(x, y)
      @pelvis.x = x
      @pelvis.y = y
      @spine.angle = -70.0
      @head.angle = 12.0
      @hand_x = @arm_f_l.tip_world_x
      @hand_y = @arm_f_l.tip_world_y
      @scarf.width = 12.0
      @scarf.reset(@head.world_x, @head.world_y)
    end

    def update(x, y, vx, vy, spd, attached, ax, ay, has_target, tx, ty, wall_rush, frame)
      @pelvis.x = x
      @pelvis.y = y

      spd_k = (spd - 14.0) / 40.0
      spd_k = 0.0 if spd_k < 0.0
      spd_k = 1.0 if spd_k > 1.0

      # 体幹の傾き（スイング時はアンカーへ体を預け、突進時は鋭く前傾）
      if wall_rush
        body_lean = 58.0
      elsif attached
        dx_a = ax - x
        dy_a = ay - y
        ang_to_a = Math.atan2(dy_a, dx_a) * 57.2957795
        body_lean = (ang_to_a + 90.0) * 0.48 + 18.0
        body_lean = -25.0 if body_lean < -25.0
        body_lean = 62.0 if body_lean > 62.0
      else
        body_lean = 16.0 + spd_k * 36.0 + (vy * 0.85)
        body_lean = -10.0 if body_lean < -10.0
        body_lean = 64.0 if body_lean > 64.0
      end
      @spine.angle = -90.0 + body_lean
      @head.angle = -body_lean * 0.35

      # 進行方向ユニットベクトル
      if spd > 0.5
        vnx = vx / spd
        vny = vy / spd
      else
        vnx = 1.0
        vny = 0.0
      end

      # 1. ワイヤー腕（手前）IK：接続先はアンカー、未接続はターゲット方向へ伸ばす
      sh_fx = @shoulder_f.world_x
      sh_fy = @shoulder_f.world_y
      if attached
        aim_x = ax
        aim_y = ay
      elsif has_target
        aim_x = tx
        aim_y = ty
      elsif wall_rush
        aim_x = sh_fx + 32.0
        aim_y = sh_fy - 4.0
      else
        aim_x = sh_fx + vnx * 24.0 + 10.0
        aim_y = sh_fy + vny * 24.0 - 8.0
      end
      @arm_f_u.solve_two_bone(@arm_f_l, aim_x, aim_y, bend: -1.0)

      # 2. バランス腕（奥）IK：高速時は後方へ流し、壁突進時は前ガード
      sh_bx = @shoulder_b.world_x
      sh_by = @shoulder_b.world_y
      wave_b = Math.sin(frame * 0.28) * 4.0
      if wall_rush
        bx_t = sh_bx + 26.0
        by_t = sh_by + 6.0
      else
        bx_t = sh_bx - vnx * (22.0 + spd_k * 6.0) - 8.0
        by_t = sh_by - vny * 16.0 + 10.0 + wave_b
      end
      @arm_b_u.solve_two_bone(@arm_b_l, bx_t, by_t, bend: 1.0)

      # 3. 両脚 IK：上昇は膝をカッコよく畳み、スイング／疾走時は後ろへたなびく
      hip_fx = @hip_f.world_x
      hip_fy = @hip_f.world_y
      hip_bx = @hip_b.world_x
      hip_by = @hip_b.world_y
      flutter = Math.sin(frame * 0.34) * (3.0 + spd_k * 4.0)

      if wall_rush
        fx_t = hip_fx - 26.0
        fy_t = hip_fy + 16.0
        lx_t = hip_bx - 12.0
        ly_t = hip_by + 28.0
      elsif vy < -2.0 && !attached
        # 上昇ジャンプ：前膝をグッと抱え込む
        fx_t = hip_fx + 14.0
        fy_t = hip_fy + 18.0
        lx_t = hip_bx - 24.0
        ly_t = hip_by + 22.0
      else
        # スイング＆疾走：速度の逆方向へダイナミックに流す
        fx_t = hip_fx - vnx * (18.0 + spd_k * 14.0) + 6.0
        fy_t = hip_fy - vny * 14.0 + 26.0 + flutter
        lx_t = hip_bx - vnx * (26.0 + spd_k * 10.0) - 6.0
        ly_t = hip_by - vny * 12.0 + 20.0 - flutter
      end
      @thigh_f.solve_two_bone(@calf_f, fx_t, fy_t, bend: 1.0)
      @thigh_b.solve_two_bone(@calf_b, lx_t, ly_t, bend: 1.0)

      @hand_x = @arm_f_l.tip_world_x
      @hand_y = @arm_f_l.tip_world_y

      # 首元から発光マフラーをなびかせる
      @scarf.width = 12.0 + spd_k * 10.0
      neck_x = (@shoulder_f.world_x + @head.world_x) * 0.5 - vnx * 3.0
      neck_y = (@shoulder_f.world_y + @head.world_y) * 0.5 - vny * 3.0
      @scarf.push(neck_x, neck_y)
    end

    def draw(spd, wall_rush)
      accent = (spd >= 46.0 || wall_rush) ? MAGENTA : CYAN
      # 発光マフラー（一番奥）
      @scarf.draw

      # 背後オーラ
      Window.draw_circle(@pelvis.world_x, @pelvis.world_y, 26.0, color: [accent[0], accent[1], accent[2], 38], blend: :add)

      # 奥の脚・奥の腕
      draw_bone_limb(@thigh_b, @calf_b, [28, 36, 58, 255], [75, 165, 210, 210], 7.0)
      draw_bone_limb(@arm_b_u, @arm_b_l, [28, 36, 58, 255], [75, 165, 210, 210], 5.5)

      # 胴体（シャープな装甲シルエット）
      px = @pelvis.world_x
      py = @pelvis.world_y
      sx = @spine.tip_world_x
      sy = @spine.tip_world_y
      Window.draw_line(px, py, sx, sy, color: [accent[0], accent[1], accent[2], 70], width: 17.0, cap: :round, blend: :add)
      Window.draw_line(px, py, sx, sy, color: [18, 24, 42, 255], width: 11.0, cap: :round)
      Window.draw_line(px, py, sx, sy, color: WHITE, width: 3.0, cap: :round, blend: :add)

      # 頭部（サイバーヘルメット＋発光バイザー）
      hx = @head.world_x
      hy = @head.world_y
      Window.draw_circle(hx, hy, 12.0, color: [accent[0], accent[1], accent[2], 65], blend: :add)
      Window.draw_circle(hx, hy, 8.5, color: [16, 22, 38, 255], border_color: WHITE, border_width: 2.0)
      Window.draw_line(hx + 1.0, hy - 1.5, hx + 8.5, hy - 0.5, color: accent, width: 3.5, cap: :round, blend: :add)

      # 手前の脚
      draw_bone_limb(@thigh_f, @calf_f, [20, 28, 46, 255], accent, 7.5)

      # ワイヤー射出腕（手前）＋手首のグラップル発射リング光
      draw_bone_limb(@arm_f_u, @arm_f_l, [20, 28, 46, 255], MINT, 6.0)
      Window.draw_circle(@hand_x, @hand_y, 7.5, color: [0, 255, 220, 95], blend: :add)
      Window.draw_circle(@hand_x, @hand_y, 3.8, color: WHITE, blend: :add)
    end

    private

    def draw_bone_limb(upper, lower, fill_col, edge_col, width)
      x0 = upper.world_x
      y0 = upper.world_y
      x1 = lower.world_x
      y1 = lower.world_y
      x2 = lower.tip_world_x
      y2 = lower.tip_world_y

      # 外側ネオン縁取り + 内部ダークボディ
      Window.draw_line(x0, y0, x1, y1, color: edge_col, width: width + 2.6, cap: :round)
      Window.draw_line(x1, y1, x2, y2, color: edge_col, width: width + 1.8, cap: :round)
      Window.draw_line(x0, y0, x1, y1, color: fill_col, width: width, cap: :round)
      Window.draw_line(x1, y1, x2, y2, color: fill_col, width: width - 1.0, cap: :round)
      # 関節アクセント
      Window.draw_circle(x1, y1, 2.8, color: WHITE, blend: :add)
    end
  end
end
