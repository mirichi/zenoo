# frozen_string_literal: true

require "zenoo/ext/particle"

module RallyDrift
  class Renderer
    def initialize(course)
      @look_x = 0.0
      @look_y = 0.0
      @cam_offset_x = SCREEN_W * 0.42

      # 舗装白煙パーティクル
      @smoke_emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 600,
        emitting: false,
        blend: :alpha,
        lifetime: 32.0,
        lifetime_var: 10.0,
        speed: 0.7,
        speed_var: 0.5,
        spread: 360.0,
        drag: 0.06,
        start_size: 10.0,
        end_size: 32.0,
        size_var: 0.35,
        start_color: [236, 240, 248, 155],
        mid_color: [220, 226, 234, 95],
        end_color: [200, 206, 216, 0],
        fade_in: 0.08,
        fade_out: 0.85,
        shape: :soft
      )

      # ダート砂埃パーティクル
      @dust_emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 800,
        emitting: false,
        blend: :alpha,
        lifetime: 40.0,
        lifetime_var: 14.0,
        speed: 1.0,
        speed_var: 0.65,
        spread: 360.0,
        drag: 0.05,
        start_size: 12.0,
        end_size: 38.0,
        size_var: 0.40,
        start_color: [202, 158, 106, 175],
        mid_color: [185, 142, 94, 115],
        end_color: [164, 124, 80, 0],
        fade_in: 0.06,
        fade_out: 0.88,
        shape: :soft
      )

      # ミニマップ用キャッシュ
      @map_pts_x = []
      @map_pts_y = []
      @map_surf  = []
      samples = course.samples
      i = 0
      while i < samples.length
        @map_pts_x << (samples[i].x / WORLD_W)
        @map_pts_y << (samples[i].y / WORLD_H)
        @map_surf  << samples[i].surface
        i += 2
      end

      @hud_font = Font.default
    end

    def reset_camera(camera, car, panel_visible)
      @look_x = 0.0
      @look_y = 0.0
      @cam_offset_x = panel_visible ? SCREEN_W * 0.40 : SCREEN_W * 0.50
      camera.offset_x = @cam_offset_x
      camera.offset_y = SCREEN_H * 0.50
      camera.x = car.x
      camera.y = car.y
      camera.zoom = 1.02
    end

    def update(camera, car, cpus, config, panel_visible)
      # 速度先読み＋パネル表示時の左寄せオフセット
      target_look_x = car.vx * 0.27
      target_look_y = car.vy * 0.27
      @look_x = RallyDrift.lerp(@look_x, target_look_x, 0.08)
      @look_y = RallyDrift.lerp(@look_y, target_look_y, 0.08)

      target_ox = panel_visible ? SCREEN_W * 0.40 : SCREEN_W * 0.50
      @cam_offset_x = RallyDrift.lerp(@cam_offset_x, target_ox, 0.12)
      camera.offset_x = @cam_offset_x
      camera.offset_y = SCREEN_H * 0.50

      target_cx = car.x + @look_x
      target_cy = car.y + @look_y
      camera.x = RallyDrift.lerp(camera.x, target_cx, 0.14)
      camera.y = RallyDrift.lerp(camera.y, target_cy, 0.14)

      spd_n = RallyDrift.clamp(car.speed / config.max_speed, 0.0, 1.05)
      target_zoom = RallyDrift.clamp(1.06 - spd_n * 0.24, 0.80, 1.06)
      camera.zoom = RallyDrift.lerp(camera.zoom, target_zoom, 0.05)
      camera.update

      # パーティクル放出（舗装白煙 / ダート砂埃）
      emit_wheel_particles(car, 2)
      if config.show_cpus
        i = 0
        while i < cpus.length
          emit_wheel_particles(cpus[i].car, 1)
          i += 1
        end
      end
      @smoke_emitter.update
      @dust_emitter.update
    end

    def render(course, car, cpus, ghost, config, camera, panel_visible)
      Window.camera(camera) do
        draw_background(course, camera)
        draw_course_meshes(course)
        draw_skid_marks(car, camera)
        if config.show_cpus
          i = 0
          while i < cpus.length
            draw_skid_marks(cpus[i].car, camera)
            i += 1
          end
        end
        draw_gates(course)
        @dust_emitter.draw(z: 16.0, camera: true)
        @smoke_emitter.draw(z: 17.0, camera: true)

        if config.show_ghost && ghost.play_active?
          draw_car_body(
            ghost.play_x, ghost.play_y, ghost.play_h, ghost.play_w,
            [80, 225, 255], [220, 252, 255], [140, 240, 255],
            false, 115, 19.2, true, "GHOST"
          )
        end

        if config.show_cpus
          i = 0
          while i < cpus.length
            r = cpus[i]
            prof = r.profile
            cc = r.car
            draw_car_body(
              cc.x, cc.y, cc.heading, cc.front_wheel_angle,
              prof.body_color, prof.stripe_color, prof.wing_color,
              (cc.brake > 0.1 || cc.handbrake), 255, 19.6, false, prof.name
            )
            i += 1
          end
        end

        draw_car_body(
          car.x, car.y, car.heading, car.front_wheel_angle,
          [32, 92, 205], [250, 208, 48], [250, 208, 48],
          (car.brake > 0.1 || car.handbrake), 255, 20.0, false, nil
        )
        draw_props(course, camera)
        draw_vectors(car) if config.show_vectors
      end

      Window.flush
      Window.without_camera do
        draw_hud(course, car, cpus, ghost, config, panel_visible)
      end
    end

    private

    def emit_wheel_particles(car, max_cnt)
      return if car.speed < 75.0
      w = car.rear_wheel_positions
      rl_x = w[0]
      rl_y = w[1]
      rr_x = w[2]
      rr_y = w[3]

      drift_intensity = RallyDrift.clamp(car.drift_amount * 0.8 + (car.slip_angle.abs - 0.14) * 1.1, 0.0, 1.0)
      rear_ang = car.heading * RAD2DEG + 180.0

      if car.surface == :tarmac
        if drift_intensity > 0.22 || (car.brake > 0.65 && car.speed > 140.0)
          cnt = drift_intensity > 0.6 ? max_cnt : 1
          @smoke_emitter.burst(cnt, x: rl_x, y: rl_y, angle: rear_ang, spread: 50.0, speed: 0.9)
          @smoke_emitter.burst(cnt, x: rr_x, y: rr_y, angle: rear_ang, spread: 50.0, speed: 0.9)
        end
      else
        cnt = drift_intensity > 0.35 ? max_cnt : 1
        spd = 0.8 + drift_intensity * 1.6
        if car.surface == :gravel || car.surface == :offroad
          @dust_emitter.burst(cnt, x: rl_x, y: rl_y, angle: rear_ang, spread: 60.0, speed: spd)
          @dust_emitter.burst(cnt, x: rr_x, y: rr_y, angle: rear_ang, spread: 60.0, speed: spd)
        end
      end
    end

    def draw_background(course, camera)
      rect = camera.visible_rect
      vl = rect[0] - 140.0
      vt = rect[1] - 140.0
      vr = rect[2] + 140.0
      vb = rect[3] + 140.0

      # 草原の色むらパッチ
      patches = course.grass_patches
      i = 0
      while i < patches.length
        p = patches[i]
        px = p[0]
        py = p[1]
        pr = p[2]
        if px + pr >= vl && px - pr <= vr && py + pr >= vt && py - pr <= vb
          col = case p[3]
                when 0 then [66, 98, 60]
                when 1 then [52, 82, 50]
                else        [74, 104, 62]
                end
          Window.draw_circle(px, py, pr, color: col, alpha: 110, camera: true, z: 0.2)
        end
        i += 1
      end

      # 速度感把握用の控えめなグリッドライン
      step = 200.0
      gx = (vl / step).floor * step
      while gx <= vr
        Window.draw_line(gx, vt, gx, vb, color: [96, 128, 88], alpha: 36, width: 1.0, camera: true, z: 0.4)
        gx += step
      end
      gy = (vt / step).floor * step
      while gy <= vb
        Window.draw_line(vl, gy, vr, gy, color: [96, 128, 88], alpha: 36, width: 1.0, camera: true, z: 0.4)
        gy += step
      end
    end

    def draw_course_meshes(course)
      Window.draw(0.0, 0.0, course.verge_mesh, anchor: :top_left, camera: true, z: 1.0)
      Window.draw(0.0, 0.0, course.road_mesh, anchor: :top_left, camera: true, z: 2.0)
      Window.draw(0.0, 0.0, course.detail_mesh, anchor: :top_left, camera: true, z: 3.0)
      Window.draw(0.0, 0.0, course.barrier_mesh, anchor: :top_left, camera: true, z: 4.0)
    end

    def draw_skid_marks(car, camera)
      count = car.skid_count
      return if count == 0
      rect = camera.visible_rect
      vl = rect[0] - 40.0
      vt = rect[1] - 40.0
      vr = rect[2] + 40.0
      vb = rect[3] + 40.0

      x1s = car.skid_x1
      y1s = car.skid_y1
      x2s = car.skid_x2
      y2s = car.skid_y2
      sfs = car.skid_surf
      als = car.skid_alp

      i = 0
      while i < count
        ax = x1s[i]
        ay = y1s[i]
        if ax >= vl && ax <= vr && ay >= vt && ay <= vb
          sf = sfs[i]
          col = case sf
                when 0 then [20, 22, 26]
                when 1 then [92, 64, 38]
                else        [62, 54, 36]
                end
          w = sf == 0 ? 5.0 : 6.5
          Window.draw_line(ax, ay, x2s[i], y2s[i], color: col, alpha: als[i], width: w, cap: :round, camera: true, z: 6.0)
        end
        i += 1
      end
    end

    def draw_gates(course)
      gates = course.gates
      i = 0
      while i < gates.length
        g = gates[i]
        hw = g.half_width + 18.0
        px0 = g.x - g.nx * hw
        py0 = g.y - g.ny * hw
        px1 = g.x + g.nx * hw
        py1 = g.y + g.ny * hw
        col = g.to_gravel ? [225, 148, 52] : [90, 175, 245]
        Window.draw_circle(px0, py0, 9.0, color: col, border_color: :white, border_width: 2.0, camera: true, z: 26.0)
        Window.draw_circle(px1, py1, 9.0, color: col, border_color: :white, border_width: 2.0, camera: true, z: 26.0)
        Window.draw_text(
          g.x, g.y - 26.0, g.label,
          size: 16, color: col, align: :center, valign: :center,
          outline_width: 2.0, outline_color: [18, 20, 24], camera: true, z: 27.0
        )
        i += 1
      end
    end

    def draw_props(course, camera)
      rect = camera.visible_rect
      vl = rect[0] - 80.0
      vt = rect[1] - 80.0
      vr = rect[2] + 80.0
      vb = rect[3] + 80.0

      props = course.props
      i = 0
      while i < props.length
        p = props[i]
        px = p.x
        py = p.y
        if px >= vl && px <= vr && py >= vt && py <= vb
          case p.kind
          when :tree
            r = 26.0 * p.scale
            Window.draw_circle(px + 8.0, py + 10.0, r * 0.95, color: [16, 28, 18], alpha: 90, camera: true, z: 22.0)
            outer_c = p.color_idx == 0 ? [38, 86, 46] : (p.color_idx == 1 ? [46, 98, 48] : [54, 92, 42])
            inner_c = p.color_idx == 0 ? [58, 122, 62] : [68, 132, 64]
            Window.draw_circle(px, py, r, color: outer_c, border_color: [28, 60, 34], border_width: 1.5, camera: true, z: 24.0)
            Window.draw_circle(px - r * 0.18, py - r * 0.18, r * 0.56, color: inner_c, camera: true, z: 25.0)
          when :rock
            r = 16.0 * p.scale
            Window.draw_circle(px + 4.0, py + 5.0, r * 0.9, color: [18, 22, 20], alpha: 80, camera: true, z: 12.0)
            Window.draw_circle(px, py, r, color: [130, 126, 118], border_color: [86, 82, 76], border_width: 1.5, camera: true, z: 13.0)
            Window.draw_circle(px - r * 0.2, py - r * 0.2, r * 0.45, color: [162, 158, 148], camera: true, z: 14.0)
          when :chevron
            # コーナー誘導シェブロン標識
            Window.draw_rect(
              px - 14.0, py - 8.0, 28.0, 16.0,
              color: [250, 205, 42], border_color: [28, 28, 30], border_width: 1.5,
              radius: 2.0, angle: p.angle, pivot: :center, camera: true, z: 23.0
            )
            rad = p.angle * DEG2RAD
            dx = Math.cos(rad) * 5.0
            dy = Math.sin(rad) * 5.0
            nx = -Math.sin(rad) * 5.0
            ny =  Math.cos(rad) * 5.0
            Window.draw_line(px - dx - nx, py - dy - ny, px + dx, py + dy, color: [24, 24, 28], width: 2.5, camera: true, z: 24.0)
            Window.draw_line(px - dx + nx, py - dy + ny, px + dx, py + dy, color: [24, 24, 28], width: 2.5, camera: true, z: 24.0)
          end
        end
        i += 1
      end
    end

    def draw_car_body(cx, cy, heading, front_wheel_angle, body_col, stripe_col, wing_col, brk_on, alpha, base_z, is_ghost, label)
      ang_deg = heading * RAD2DEG
      cos_h = Math.cos(heading)
      sin_h = Math.sin(heading)
      rx = -sin_h
      ry =  cos_h

      # ドロップシャドウ（ゴースト時は描画しない）
      unless is_ghost
        Window.draw_rect(
          cx - 24.0 + 4.0, cy - 13.0 + 5.0, 50.0, 26.0,
          color: [10, 12, 16], alpha: (110 * alpha / 255).to_i, radius: 6.0,
          angle: ang_deg, pivot: :center, camera: true, z: base_z - 0.5
        )
      end

      # 4輪（前輪2本はリアルタイムに舵角表示）
      front_deg = (heading + front_wheel_angle) * RAD2DEG
      wheels = [
        [ 14.0, -12.5, front_deg],
        [ 14.0,  12.5, front_deg],
        [-14.0, -12.5, ang_deg],
        [-14.0,  12.5, ang_deg]
      ]
      w_col = is_ghost ? [130, 235, 255] : [24, 26, 30]
      w_brd = is_ghost ? [210, 250, 255] : [65, 70, 78]
      i = 0
      while i < wheels.length
        wh = wheels[i]
        wx = cx + cos_h * wh[0] + rx * wh[1]
        wy = cy + sin_h * wh[0] + ry * wh[1]
        Window.draw_rect(
          wx - 6.0, wy - 3.0, 12.0, 6.0,
          color: w_col, alpha: alpha, border_color: w_brd, border_width: 0.8,
          radius: 1.8, angle: wh[2], pivot: :center, camera: true, z: base_z - 0.1
        )
        i += 1
      end

      # ボディ
      border_c = is_ghost ? [220, 252, 255] : [235, 242, 255]
      Window.draw_rect(
        cx - 24.0, cy - 12.0, 48.0, 24.0,
        color: body_col, alpha: alpha, border_color: border_c, border_width: 1.5,
        radius: 6.0, angle: ang_deg, pivot: :center, camera: true, z: base_z
      )

      # センターレーシングストライプ
      Window.draw_rect(
        cx - 23.0, cy - 2.6, 46.0, 5.2,
        color: stripe_col, alpha: (alpha * 0.96).to_i, radius: 1.0,
        angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.05
      )

      # ボンネットダクト
      dx = cx + cos_h * 11.0
      dy = cy + sin_h * 11.0
      duct_c = is_ghost ? [40, 165, 200] : [(body_col[0] * 0.7).to_i, (body_col[1] * 0.7).to_i, (body_col[2] * 0.7).to_i]
      Window.draw_rect(
        dx - 5.0, dy - 5.0, 10.0, 10.0,
        color: duct_c, alpha: alpha, radius: 2.0,
        angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.08
      )

      # ルーフ・キャビン
      rcx = cx - cos_h * 2.0
      rcy = cy - sin_h * 2.0
      roof_c = is_ghost ? [185, 245, 255] : [238, 244, 252]
      Window.draw_rect(
        rcx - 10.0, rcy - 9.0, 20.0, 18.0,
        color: roof_c, alpha: alpha, border_color: duct_c, border_width: 1.0,
        radius: 3.5, angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.1
      )

      # フロントガラス
      glass_c = is_ghost ? [70, 180, 215] : [24, 42, 68]
      wfx = cx + cos_h * 6.5
      wfy = cy + sin_h * 6.5
      Window.draw_rect(
        wfx - 3.5, wfy - 8.0, 7.0, 16.0,
        color: glass_c, alpha: alpha, radius: 2.0,
        angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.12
      )

      # リアガラス
      wrx = cx - cos_h * 11.5
      wry = cy - sin_h * 11.5
      Window.draw_rect(
        wrx - 2.2, wry - 7.0, 4.4, 14.0,
        color: glass_c, alpha: alpha, radius: 1.5,
        angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.12
      )

      # 大型リアウイング
      wgx = cx - cos_h * 21.0
      wgy = cy - sin_h * 21.0
      Window.draw_rect(
        wgx - 3.2, wgy - 11.5, 6.4, 23.0,
        color: wing_col, alpha: alpha, border_color: duct_c, border_width: 1.2,
        radius: 1.5, angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.15
      )

      unless is_ghost
        # ヘッドライト
        [-7.5, 7.5].each do |side|
          hx = cx + cos_h * 22.5 + rx * side
          hy = cy + sin_h * 22.5 + ry * side
          Window.draw_circle(hx, hy, 2.8, color: [255, 250, 205], alpha: alpha, camera: true, z: base_z + 0.18)
        end

        # ブレーキランプ
        brk_col = brk_on ? [255, 42, 42] : [135, 28, 32]
        [-7.5, 7.5].each do |side|
          bx = cx - cos_h * 23.2 + rx * side
          by = cy - sin_h * 23.2 + ry * side
          Window.draw_circle(bx, by, brk_on ? 3.5 : 2.3, color: brk_col, alpha: alpha, camera: true, z: base_z + 0.18)
        end
      end

      if label
        lbl_col = is_ghost ? [140, 240, 255] : [245, 248, 252]
        lbl_alp = is_ghost ? 185 : 205
        Window.draw_text(
          cx, cy - 30.0, label,
          size: 11, color: lbl_col, alpha: lbl_alp, align: :center, valign: :center,
          outline_width: 1.8, outline_color: [16, 18, 24], camera: true, z: base_z + 1.0
        )
      end
    end

    def state_color(state)
      case state
      when :counter     then [105, 245, 115]
      when :over_rotate then [255,  72,  72]
      when :drift       then [255, 185,  55]
      else                   [225, 232, 245]
      end
    end

    def draw_arrow(x1, y1, x2, y2, color, width, alpha, z)
      Window.draw_line(x1, y1, x2, y2, color: color, alpha: alpha, width: width, cap: :round, camera: true, z: z)
      ang = Math.atan2(y2 - y1, x2 - x1)
      head = 10.0
      a1 = ang + 2.55
      a2 = ang - 2.55
      Window.draw_line(x2, y2, x2 + Math.cos(a1) * head, y2 + Math.sin(a1) * head, color: color, alpha: alpha, width: width, cap: :round, camera: true, z: z)
      Window.draw_line(x2, y2, x2 + Math.cos(a2) * head, y2 + Math.sin(a2) * head, color: color, alpha: alpha, width: width, cap: :round, camera: true, z: z)
    end

    def draw_vectors(car)
      cx = car.x
      cy = car.y
      scol = state_color(car.drift_state)

      # 車体向きライン（白/状態色）
      hx = cx + Math.cos(car.heading) * 68.0
      hy = cy + Math.sin(car.heading) * 68.0
      Window.draw_line(cx, cy, hx, hy, color: scol, alpha: 220, width: 2.5, cap: :round, camera: true, z: 34.0)

      # 速度ベクトル（緑）
      if car.speed > 20.0
        vlen = RallyDrift.clamp(car.speed * 0.22, 28.0, 125.0)
        vang = Math.atan2(car.vy, car.vx)
        vx_e = cx + Math.cos(vang) * vlen
        vy_e = cy + Math.sin(vang) * vlen
        draw_arrow(cx, cy, vx_e, vy_e, [72, 238, 122], 3.0, 225, 35.0)

        # スリップ角アーク
        if car.slip_angle.abs > 0.08
          steps = 10
          r_arc = 42.0
          diff = RallyDrift.wrap_angle(car.heading - vang)
          s_i = 0
          prev_ax = cx + Math.cos(vang) * r_arc
          prev_ay = cy + Math.sin(vang) * r_arc
          while s_i < steps
            s_i += 1
            a = vang + diff * (s_i.to_f / steps.to_f)
            ax = cx + Math.cos(a) * r_arc
            ay = cy + Math.sin(a) * r_arc
            Window.draw_line(prev_ax, prev_ay, ax, ay, color: scol, alpha: 210, width: 3.0, camera: true, z: 34.5)
            prev_ax = ax
            prev_ay = ay
          end
        end
      end

      # スティック入力方向（シアン）
      if car.stick_active
        slen = 38.0 + car.stick_mag * 56.0
        sx_e = cx + Math.cos(car.stick_angle) * slen
        sy_e = cy + Math.sin(car.stick_angle) * slen
        draw_arrow(cx, cy, sx_e, sy_e, [64, 218, 255], 3.2, 240, 36.0)
      end

      # 状態バッジ
      badge = case car.drift_state
              when :counter     then "COUNTER!"
              when :over_rotate then "OVER-ROTATE!"
              when :drift       then "DRIFT"
              else nil
              end
      if badge
        Window.draw_text(
          cx, cy - 48.0, badge,
          size: 14, color: scol, align: :center, valign: :center,
          outline_width: 2.0, outline_color: [16, 18, 24], camera: true, z: 37.0
        )
      end
    end

    def draw_hud(course, car, cpus, ghost, config, panel_visible)
      # 左上: ラップタイム & 順位・ゴースト・路面・スリップステータス
      hud_h = 158.0
      Window.draw_rect(
        14.0, 14.0, 268.0, hud_h,
        color: [18, 22, 30], alpha: 215, border_color: [72, 86, 108], border_width: 1.5,
        radius: 8.0, camera: false, z: 50.0
      )

      pos_str = ""
      if config.show_cpus
        player_prog = (course.lap_count - 1).to_f + car.track_progress
        rank = 1
        i = 0
        while i < cpus.length
          rank += 1 if cpus[i].total_progress > player_prog
          i += 1
        end
        pos_str = "  POS #{rank}/#{cpus.length + 1}"
      end

      Window.draw_text(
        26.0, 21.0, "LAP #{course.lap_count}   #{RallyDrift.format_time(course.lap_frames)}",
        size: 19, color: :white, camera: false, z: 51.0
      )
      if pos_str != ""
        Window.draw_text(
          270.0, 24.0, pos_str,
          size: 14, color: [255, 220, 88], align: :right, camera: false, z: 51.0
        )
      end

      best_str = course.best_lap_frames ? RallyDrift.format_time(course.best_lap_frames) : "--:--.--"
      last_str = course.last_lap_frames ? RallyDrift.format_time(course.last_lap_frames) : "--:--.--"
      Window.draw_text(26.0, 46.0, "BEST #{best_str}   LAST #{last_str}", size: 12, color: [185, 200, 220], camera: false, z: 51.0)

      ghost_str = if !config.show_ghost
                    "GHOST: OFF"
                  elsif ghost.has_best?
                    "GHOST: BEST #{RallyDrift.format_time(ghost.best_lap_frames)}"
                  else
                    "GHOST: Finish 1 lap"
                  end
      ghost_col = (config.show_ghost && ghost.has_best?) ? [100, 232, 255] : [150, 165, 185]
      Window.draw_text(26.0, 64.0, ghost_str, size: 11, color: ghost_col, camera: false, z: 51.0)

      # 路面バッジ
      surf_col, surf_txt = case car.surface
                           when :tarmac  then [[90, 160, 235], "TARMAC"]
                           when :gravel  then [[225, 160, 72], "GRAVEL"]
                           else               [[195, 95, 65],  "OFFROAD"]
                           end
      Window.draw_rect(26.0, 86.0, 84.0, 22.0, color: surf_col, radius: 4.0, camera: false, z: 51.0)
      Window.draw_text(68.0, 97.0, surf_txt, size: 12, color: [18, 20, 26], align: :center, valign: :center, camera: false, z: 52.0)

      # 状態バッジ
      st_col = state_color(car.drift_state)
      st_txt = case car.drift_state
               when :counter     then "COUNTER"
               when :over_rotate then "OVER-ROTATE"
               when :drift       then "DRIFT"
               else                   "GRIP"
               end
      Window.draw_rect(118.0, 86.0, 150.0, 22.0, color: [34, 40, 52], border_color: st_col, border_width: 1.5, radius: 4.0, camera: false, z: 51.0)
      Window.draw_text(193.0, 97.0, st_txt, size: 12, color: st_col, align: :center, valign: :center, camera: false, z: 52.0)

      # スリップ角バー
      slip_deg = car.slip_angle_deg
      Window.draw_text(26.0, 118.0, format("SLIP %+5.1f deg", slip_deg), size: 13, color: [220, 230, 244], camera: false, z: 51.0)
      bar_x = 26.0
      bar_y = 140.0
      bar_w = 242.0
      Window.draw_rect(bar_x, bar_y, bar_w, 10.0, color: [32, 38, 48], radius: 4.0, camera: false, z: 51.0)
      mid_x = bar_x + bar_w * 0.5
      fill_r = RallyDrift.clamp(slip_deg / 75.0, -1.0, 1.0)
      if fill_r.abs > 0.02
        fw = fill_r.abs * bar_w * 0.5
        fx = fill_r > 0.0 ? mid_x : mid_x - fw
        Window.draw_rect(fx, bar_y + 1.0, fw, 8.0, color: st_col, radius: 3.0, camera: false, z: 52.0)
      end
      Window.draw_line(mid_x, bar_y - 1.0, mid_x, bar_y + 11.0, color: :white, width: 1.5, camera: false, z: 53.0)

      # セクター / ラップフラッシュ通知
      if course.sector_flash > 0
        fcol = course.lap_flash_best ? [255, 224, 72] : [130, 235, 255]
        cx = panel_visible ? SCREEN_W * 0.40 : SCREEN_W * 0.50
        Window.draw_text(
          cx, 54.0, course.sector_flash_text,
          size: 24, color: fcol, align: :center, valign: :center,
          outline_width: 3.0, outline_color: [14, 16, 22], camera: false, z: 55.0
        )
      end

      # 左下: ミニマップ
      draw_minimap(course, car, cpus, ghost, config)

      # 右下計器（パネル表示時は干渉しないよう左へスライド）
      gauge_right = panel_visible ? (SCREEN_W - 310.0) : (SCREEN_W - 16.0)
      draw_gauges(car, gauge_right)

      # ベクトル凡例（左上パネル下）
      if config.show_vectors
        Window.draw_text(20.0, 178.0, "CYAN: Stick   GREEN: Velocity   ARC: Slip Angle", size: 11, color: [200, 215, 230], outline_width: 1.5, outline_color: [15, 18, 22], camera: false, z: 51.0)
      end

      # 下部操作ガイド
      pad_hint = Input.gamepad_connected?(0) ? "PAD: Stick/RT(A)/LT(B)/RB(X)/Start" : "KB READY"
      Window.draw_text(
        18.0, SCREEN_H - 22.0,
        "WASD:Dir  Space/Z:Gas  Shift/X:Brk  C:HB  R:Reset  Bksp:Track  V:Vec  G:Ghost  T:Tune  M:Mute  |  #{pad_hint}",
        size: 11, color: [215, 225, 238], outline_width: 1.5, outline_color: [14, 18, 24], camera: false, z: 52.0
      )
    end

    def draw_minimap(course, car, cpus, ghost, config)
      mx = 14.0
      my = SCREEN_H - 180.0
      mw = 210.0
      mh = 148.0
      Window.draw_rect(
        mx, my, mw, mh,
        color: [16, 20, 26], alpha: 205, border_color: [68, 82, 102], border_width: 1.5,
        radius: 8.0, camera: false, z: 50.0
      )

      pad = 12.0
      iw = mw - pad * 2.0
      ih = mh - pad * 2.0
      pxs = @map_pts_x
      pys = @map_pts_y
      sfs = @map_surf
      n = pxs.length
      i = 0
      while i < n
        nxt = (i + 1) % n
        x0 = mx + pad + pxs[i] * iw
        y0 = my + pad + pys[i] * ih
        x1 = mx + pad + pxs[nxt] * iw
        y1 = my + pad + pys[nxt] * ih
        col = sfs[i] == :gravel ? [206, 152, 86] : [132, 146, 168]
        Window.draw_line(x0, y0, x1, y1, color: col, width: 4.0, cap: :round, camera: false, z: 51.0)
        i += 1
      end

      # スタート点
      st = course.samples[0]
      sx = mx + pad + (st.x / WORLD_W) * iw
      sy = my + pad + (st.y / WORLD_H) * ih
      Window.draw_circle(sx, sy, 3.5, color: :white, camera: false, z: 52.0)

      # ゴーストマーカー
      if config.show_ghost && ghost.play_active?
        gx = mx + pad + (ghost.play_x / WORLD_W) * iw
        gy = my + pad + (ghost.play_y / WORLD_H) * ih
        Window.draw_circle(gx, gy, 3.8, color: [80, 225, 255], alpha: 175, camera: false, z: 52.4)
      end

      # CPU マーカー
      if config.show_cpus
        i = 0
        while i < cpus.length
          r = cpus[i]
          rx = mx + pad + (r.car.x / WORLD_W) * iw
          ry = my + pad + (r.car.y / WORLD_H) * ih
          Window.draw_circle(rx, ry, 3.8, color: r.profile.body_color, border_color: [20, 24, 30], border_width: 0.9, camera: false, z: 52.6)
          i += 1
        end
      end

      # 自車マーカー
      cx = mx + pad + (car.x / WORLD_W) * iw
      cy = my + pad + (car.y / WORLD_H) * ih
      Window.draw_circle(cx, cy, 4.5, color: [255, 215, 48], border_color: [20, 24, 30], border_width: 1.0, camera: false, z: 53.0)
    end

    def draw_gauges(car, right_edge)
      box_w = 242.0
      box_h = 104.0
      bx = right_edge - box_w
      by = SCREEN_H - 134.0

      Window.draw_rect(
        bx, by, box_w, box_h,
        color: [18, 22, 30], alpha: 215, border_color: [72, 86, 108], border_width: 1.5,
        radius: 8.0, camera: false, z: 50.0
      )

      # スピード表示
      kmh = (car.speed * 0.30).round
      Window.draw_text(bx + 16.0, by + 10.0, format("%3d", kmh), size: 36, color: :white, camera: false, z: 51.0)
      Window.draw_text(bx + 86.0, by + 26.0, "km/h", size: 13, color: [165, 180, 200], camera: false, z: 51.0)

      # スロットル / ブレーキ / サイドバー
      Window.draw_text(bx + 16.0, by + 56.0, "GAS", size: 10, color: [140, 225, 155], camera: false, z: 51.0)
      Window.draw_rect(bx + 44.0, by + 57.0, 82.0, 8.0, color: [34, 40, 50], radius: 3.0, camera: false, z: 51.0)
      if car.throttle > 0.01
        Window.draw_rect(bx + 44.0, by + 57.0, 82.0 * car.throttle, 8.0, color: [68, 228, 122], radius: 3.0, camera: false, z: 52.0)
      end

      Window.draw_text(bx + 16.0, by + 72.0, "BRK", size: 10, color: [245, 130, 130], camera: false, z: 51.0)
      Window.draw_rect(bx + 44.0, by + 73.0, 82.0, 8.0, color: [34, 40, 50], radius: 3.0, camera: false, z: 51.0)
      if car.brake > 0.01
        Window.draw_rect(bx + 44.0, by + 73.0, 82.0 * car.brake, 8.0, color: [245, 78, 72], radius: 3.0, camera: false, z: 52.0)
      end

      if car.handbrake
        Window.draw_rect(bx + 16.0, by + 86.0, 110.0, 13.0, color: [245, 180, 48], radius: 3.0, camera: false, z: 51.0)
        Window.draw_text(bx + 71.0, by + 92.5, "HANDBRAKE", size: 9, color: [18, 20, 26], align: :center, valign: :center, camera: false, z: 52.0)
      end

      # ステア＆ドリフトコンパスダイヤル
      dcx = bx + 188.0
      dcy = by + 52.0
      dr  = 38.0
      st_col = state_color(car.drift_state)
      Window.draw_circle(dcx, dcy, dr, color: [24, 30, 40], border_color: [86, 102, 128], border_width: 1.5, camera: false, z: 51.0)
      Window.draw_circle(dcx, dcy, 3.0, color: [180, 195, 215], camera: false, z: 54.0)

      # 進行方向（緑）
      if car.speed > 20.0
        va = Math.atan2(car.vy, car.vx)
        Window.draw_line(dcx, dcy, dcx + Math.cos(va) * (dr - 5.0), dcy + Math.sin(va) * (dr - 5.0), color: [72, 238, 122], width: 2.5, cap: :round, camera: false, z: 52.0)
      end
      # 車体向き（状態色）
      Window.draw_line(dcx, dcy, dcx + Math.cos(car.heading) * (dr - 8.0), dcy + Math.sin(car.heading) * (dr - 8.0), color: st_col, width: 3.0, cap: :round, camera: false, z: 53.0)
      # スティック方向（シアン）
      if car.stick_active
        sr = dr * RallyDrift.clamp(car.stick_mag, 0.3, 1.0) - 3.0
        sx = dcx + Math.cos(car.stick_angle) * sr
        sy = dcy + Math.sin(car.stick_angle) * sr
        Window.draw_circle(sx, sy, 4.5, color: [64, 218, 255], camera: false, z: 55.0)
      end
    end
  end
end
