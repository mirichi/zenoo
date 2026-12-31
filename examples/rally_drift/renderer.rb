# frozen_string_literal: true

require "zenoo/ext/particle"

module RallyDrift
  class Renderer
    # ホットループ用凍結カラー定数（毎フレームの配列アロケーションを回避）
    SKID_COLORS = [
      [20, 22, 26].freeze,    # 0: tarmac
      [92, 64, 38].freeze,    # 1: gravel
      [62, 54, 36].freeze,    # 2: offroad / fallback
      [24, 34, 48].freeze,    # 3: wet
      [52, 34, 20].freeze,    # 4: mud
      [138, 166, 198].freeze  # 5: snow
    ].freeze

    PROP_SHADOW_TREE  = [16, 28, 18].freeze
    PROP_SNOW_OUTER   = [52, 82, 78].freeze
    PROP_SNOW_BRD     = [34, 56, 56].freeze
    PROP_SNOW_INNER   = [218, 232, 246].freeze
    PROP_TREE_OUTER_0 = [38, 86, 46].freeze
    PROP_TREE_OUTER_1 = [46, 98, 48].freeze
    PROP_TREE_OUTER_2 = [54, 92, 42].freeze
    PROP_TREE_BRD     = [28, 60, 34].freeze
    PROP_TREE_INNER_0 = [58, 122, 62].freeze
    PROP_TREE_INNER_1 = [68, 132, 64].freeze
    PROP_SHADOW_ROCK  = [18, 22, 20].freeze
    PROP_ROCK_OUTER   = [130, 126, 118].freeze
    PROP_ROCK_BRD     = [86, 82, 76].freeze
    PROP_ROCK_INNER   = [162, 158, 148].freeze
    PROP_CHEVRON_BG   = [250, 205, 42].freeze
    PROP_CHEVRON_BRD  = [28, 28, 30].freeze
    PROP_CHEVRON_ARW  = [24, 24, 28].freeze

    CAR_SHADOW_COL    = [10, 12, 16].freeze
    CAR_WHEEL_COL     = [24, 26, 30].freeze
    CAR_WHEEL_BRD     = [65, 70, 78].freeze
    CAR_GHOST_WH_COL  = [130, 235, 255].freeze
    CAR_GHOST_WH_BRD  = [210, 250, 255].freeze
    CAR_BODY_BRD      = [235, 242, 255].freeze
    CAR_GHOST_BRD     = [220, 252, 255].freeze
    CAR_GHOST_DUCT    = [40, 165, 200].freeze
    CAR_ROOF_COL      = [238, 244, 252].freeze
    CAR_GHOST_ROOF    = [185, 245, 255].freeze
    CAR_GLASS_COL     = [24, 42, 68].freeze
    CAR_GHOST_GLASS   = [70, 180, 215].freeze
    CAR_HEADLIGHT_COL = [255, 250, 205].freeze
    CAR_BRAKE_ON_COL  = [255, 42, 42].freeze
    CAR_BRAKE_OFF_COL = [135, 28, 32].freeze
    CAR_LBL_COL       = [245, 248, 252].freeze
    CAR_GHOST_LBL_COL = [140, 240, 255].freeze
    CAR_LBL_OUTLINE   = [16, 18, 24].freeze

    GHOST_RIVAL_BODY   = [255, 168, 62].freeze
    GHOST_RIVAL_STRIPE = [255, 240, 185].freeze
    GHOST_RIVAL_WING   = [255, 198, 92].freeze
    GHOST_LOCAL_BODY   = [80, 225, 255].freeze
    GHOST_LOCAL_STRIPE = [220, 252, 255].freeze
    GHOST_LOCAL_WING   = [140, 240, 255].freeze

    ACTION_LEGEND_ITEMS = [
      [ACTION_ACCEL, "GAS"].freeze,
      [ACTION_DRIFT, "DRIFT"].freeze,
      [ACTION_BRAKE, "BRK"].freeze,
      [ACTION_HANDBRAKE, "HB"].freeze,
      [ACTION_COAST, "COAST"].freeze
    ].freeze

    def initialize(course)
      @look_x = 0.0
      @look_y = 0.0
      @cam_offset_x = SCREEN_W * 0.50
      @duct_col_buf = [0, 0, 0]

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

      # 雪煙パーティクル
      @snow_emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 650,
        emitting: false,
        blend: :alpha,
        lifetime: 38.0,
        lifetime_var: 12.0,
        speed: 1.0,
        speed_var: 0.6,
        spread: 360.0,
        drag: 0.05,
        start_size: 11.0,
        end_size: 36.0,
        size_var: 0.35,
        start_color: [242, 248, 255, 185],
        mid_color: [210, 228, 248, 115],
        end_color: [195, 218, 242, 0],
        fade_in: 0.05,
        fade_out: 0.88,
        shape: :soft
      )

      # 泥しぶきパーティクル
      @mud_emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 600,
        emitting: false,
        blend: :alpha,
        lifetime: 34.0,
        lifetime_var: 12.0,
        speed: 1.1,
        speed_var: 0.7,
        spread: 360.0,
        drag: 0.07,
        start_size: 9.0,
        end_size: 26.0,
        size_var: 0.40,
        start_color: [112, 78, 48, 195],
        mid_color: [86, 58, 36, 120],
        end_color: [68, 46, 28, 0],
        fade_in: 0.04,
        fade_out: 0.84,
        shape: :soft
      )

      # ウェット水しぶきパーティクル
      @spray_emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 550,
        emitting: false,
        blend: :alpha,
        lifetime: 26.0,
        lifetime_var: 8.0,
        speed: 1.1,
        speed_var: 0.65,
        spread: 360.0,
        drag: 0.06,
        start_size: 8.0,
        end_size: 26.0,
        size_var: 0.35,
        start_color: [195, 228, 252, 165],
        mid_color: [152, 200, 238, 95],
        end_color: [120, 175, 220, 0],
        fade_in: 0.04,
        fade_out: 0.82,
        shape: :soft
      )

      # ミニマップ用キャッシュ
      @map_pts_x  = []
      @map_pts_y  = []
      @map_surf   = []
      @map_scale  = 1.0
      @map_off_x  = 0.0
      @map_off_y  = 0.0
      @map_box_w  = 186.0
      @map_box_h  = 124.0
      @hud_font   = Font.default

      rebuild_course_cache(course)
    end

    def rebuild_course_cache(course)
      @map_pts_x = []
      @map_pts_y = []
      @map_surf  = []
      @map_box_w = 186.0
      @map_box_h = 124.0

      samples = course.samples
      n = samples.length
      if n > 0
        min_x = samples[0].x
        max_x = min_x
        min_y = samples[0].y
        max_y = min_y
        i = 1
        while i < n
          sx = samples[i].x
          sy = samples[i].y
          min_x = sx if sx < min_x
          max_x = sx if sx > max_x
          min_y = sy if sy < min_y
          max_y = sy if sy > max_y
          i += 1
        end
        span_x = max_x - min_x
        span_y = max_y - min_y
        span_x = 1.0 if span_x < 1.0
        span_y = 1.0 if span_y < 1.0

        sc_x = @map_box_w / span_x
        sc_y = @map_box_h / span_y
        @map_scale = sc_x < sc_y ? sc_x : sc_y
        @map_off_x = (@map_box_w - span_x * @map_scale) * 0.5 - min_x * @map_scale
        @map_off_y = (@map_box_h - span_y * @map_scale) * 0.5 - min_y * @map_scale

        i = 0
        while i < n
          @map_pts_x << (samples[i].x * @map_scale + @map_off_x)
          @map_pts_y << (samples[i].y * @map_scale + @map_off_y)
          @map_surf  << samples[i].surface
          i += 2
        end
        # ステージモードで末尾が欠けないよう最終点を確実に追加
        if course.stage? && ((n - 1) % 2) != 0
          last_s = samples[n - 1]
          @map_pts_x << (last_s.x * @map_scale + @map_off_x)
          @map_pts_y << (last_s.y * @map_scale + @map_off_y)
          @map_surf  << last_s.surface
        end
      end
    end

    def reset_camera(camera, car)
      @look_x = 0.0
      @look_y = 0.0
      @cam_offset_x = SCREEN_W * 0.50
      camera.offset_x = @cam_offset_x
      camera.offset_y = SCREEN_H * 0.50
      camera.x = car.x
      camera.y = car.y
      camera.zoom = 1.02
    end

    def update(camera, car, cpus, config)
      # 速度先読み（フル画面中央基準）
      target_look_x = car.vx * 0.27
      target_look_y = car.vy * 0.27
      @look_x = RallyDrift.lerp(@look_x, target_look_x, 0.08)
      @look_y = RallyDrift.lerp(@look_y, target_look_y, 0.08)

      @cam_offset_x = SCREEN_W * 0.50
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

      # パーティクル放出（路面別）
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
      @snow_emitter.update
      @mud_emitter.update
      @spray_emitter.update
    end

    def render(course, car, cpus, ghost, pace_notes, config, camera, countdown_frames: 0, go_flash_frames: 0, champ_stage_idx: nil, champ_total: 5, champ_ghost: nil, online: nil)
      is_champ   = !champ_stage_idx.nil?
      line_ghost = is_champ ? champ_ghost : ghost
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

        if config.show_ghost_line && line_ghost
          lmesh = line_ghost.line_mesh_for_lap(course.lap_count)
          Window.draw(0.0, 0.0, lmesh, anchor: :top_left, camera: true, z: 8.0) if lmesh
        end

        draw_gates(course)
        @dust_emitter.draw(z: 15.5, camera: true)
        @mud_emitter.draw(z: 15.8, camera: true)
        @snow_emitter.draw(z: 16.0, camera: true)
        @spray_emitter.draw(z: 16.4, camera: true)
        @smoke_emitter.draw(z: 17.0, camera: true)

        if config.show_ghost && line_ghost && line_ghost.play_active?
          g_brk = (line_ghost.play_action == ACTION_BRAKE || line_ghost.play_action == ACTION_HANDBRAKE)
          if line_ghost.online_rival?
            g_body   = GHOST_RIVAL_BODY
            g_stripe = GHOST_RIVAL_STRIPE
            g_wing   = GHOST_RIVAL_WING
            g_lbl    = line_ghost.rival_label
            g_alpha  = 148
          else
            g_body   = GHOST_LOCAL_BODY
            g_stripe = GHOST_LOCAL_STRIPE
            g_wing   = GHOST_LOCAL_WING
            g_lbl    = (is_champ && line_ghost.reference_line?) ? "ACE GHOST" : "GHOST"
            g_alpha  = 118
          end
          draw_car_body(
            line_ghost.play_x, line_ghost.play_y, line_ghost.play_h, line_ghost.play_w,
            g_body, g_stripe, g_wing,
            g_brk, g_alpha, 19.2, true, g_lbl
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
          config.body_color, config.stripe_color, config.wing_color,
          (car.brake > 0.1 || car.handbrake), 255, 20.0, false, nil
        )
        draw_props(course, camera)
        draw_vectors(car) if config.show_vectors
      end

      Window.flush
      Window.without_camera do
        draw_hud(course, car, cpus, ghost, pace_notes, config, countdown_frames, go_flash_frames, champ_stage_idx, champ_total, champ_ghost, online)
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

      case car.surface
      when :tarmac
        if drift_intensity > 0.22 || (car.brake > 0.65 && car.speed > 140.0)
          cnt = drift_intensity > 0.6 ? max_cnt : 1
          @smoke_emitter.burst(cnt, x: rl_x, y: rl_y, angle: rear_ang, spread: 50.0, speed: 0.9)
          @smoke_emitter.burst(cnt, x: rr_x, y: rr_y, angle: rear_ang, spread: 50.0, speed: 0.9)
        end
      when :wet
        cnt = (car.speed > 260.0 || drift_intensity > 0.25) ? max_cnt : 1
        spd = 0.85 + drift_intensity * 1.4
        @spray_emitter.burst(cnt, x: rl_x, y: rl_y, angle: rear_ang, spread: 55.0, speed: spd)
        @spray_emitter.burst(cnt, x: rr_x, y: rr_y, angle: rear_ang, spread: 55.0, speed: spd)
      when :snow
        cnt = drift_intensity > 0.25 ? max_cnt : 1
        spd = 0.9 + drift_intensity * 1.7
        @snow_emitter.burst(cnt, x: rl_x, y: rl_y, angle: rear_ang, spread: 64.0, speed: spd)
        @snow_emitter.burst(cnt, x: rr_x, y: rr_y, angle: rear_ang, spread: 64.0, speed: spd)
      when :mud
        cnt = drift_intensity > 0.30 ? max_cnt : 1
        spd = 0.8 + drift_intensity * 1.5
        @mud_emitter.burst(cnt, x: rl_x, y: rl_y, angle: rear_ang, spread: 60.0, speed: spd)
        @mud_emitter.burst(cnt, x: rr_x, y: rr_y, angle: rear_ang, spread: 60.0, speed: spd)
      else
        cnt = drift_intensity > 0.35 ? max_cnt : 1
        spd = 0.8 + drift_intensity * 1.6
        @dust_emitter.burst(cnt, x: rl_x, y: rl_y, angle: rear_ang, spread: 60.0, speed: spd)
        @dust_emitter.burst(cnt, x: rr_x, y: rr_y, angle: rear_ang, spread: 60.0, speed: spd)
      end
    end

    def draw_background(course, camera)
      rect = camera.visible_rect
      vl = rect[0] - 140.0
      vt = rect[1] - 140.0
      vr = rect[2] + 140.0
      vb = rect[3] + 140.0

      # 草原・地形の色むらパッチ
      gcols = course.grass_colors
      patches = course.grass_patches
      i = 0
      while i < patches.length
        p = patches[i]
        px = p[0]
        py = p[1]
        pr = p[2]
        if px + pr >= vl && px - pr <= vr && py + pr >= vt && py - pr <= vb
          col = gcols[p[3]]
          Window.draw_circle(px, py, pr, color: col, alpha: 110, camera: true, z: 0.2)
        end
        i += 1
      end

      # 速度感把握用の控えめなグリッドライン
      step = 200.0
      g_col = course.grid_color
      gx = (vl / step).floor * step
      while gx <= vr
        Window.draw_line(gx, vt, gx, vb, color: g_col, alpha: 36, width: 1.0, camera: true, z: 0.4)
        gx += step
      end
      gy = (vt / step).floor * step
      while gy <= vb
        Window.draw_line(vl, gy, vr, gy, color: g_col, alpha: 36, width: 1.0, camera: true, z: 0.4)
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
          col = (sf >= 0 && sf < SKID_COLORS.length) ? SKID_COLORS[sf] : SKID_COLORS[2]
          w = (sf == 0 || sf == 3) ? 5.0 : 6.5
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
        col = g.color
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
            Window.draw_circle(px + 8.0, py + 10.0, r * 0.95, color: PROP_SHADOW_TREE, alpha: 90, camera: true, z: 22.0)
            if p.color_idx == 3
              # 雪化粧の針葉樹
              Window.draw_circle(px, py, r, color: PROP_SNOW_OUTER, border_color: PROP_SNOW_BRD, border_width: 1.5, camera: true, z: 24.0)
              Window.draw_circle(px - r * 0.16, py - r * 0.16, r * 0.62, color: PROP_SNOW_INNER, camera: true, z: 25.0)
            else
              outer_c = p.color_idx == 0 ? PROP_TREE_OUTER_0 : (p.color_idx == 1 ? PROP_TREE_OUTER_1 : PROP_TREE_OUTER_2)
              inner_c = p.color_idx == 0 ? PROP_TREE_INNER_0 : PROP_TREE_INNER_1
              Window.draw_circle(px, py, r, color: outer_c, border_color: PROP_TREE_BRD, border_width: 1.5, camera: true, z: 24.0)
              Window.draw_circle(px - r * 0.18, py - r * 0.18, r * 0.56, color: inner_c, camera: true, z: 25.0)
            end
          when :rock
            r = 16.0 * p.scale
            Window.draw_circle(px + 4.0, py + 5.0, r * 0.9, color: PROP_SHADOW_ROCK, alpha: 80, camera: true, z: 12.0)
            Window.draw_circle(px, py, r, color: PROP_ROCK_OUTER, border_color: PROP_ROCK_BRD, border_width: 1.5, camera: true, z: 13.0)
            Window.draw_circle(px - r * 0.2, py - r * 0.2, r * 0.45, color: PROP_ROCK_INNER, camera: true, z: 14.0)
          when :chevron
            # コーナー誘導シェブロン標識
            Window.draw_rect(
              px - 14.0, py - 8.0, 28.0, 16.0,
              color: PROP_CHEVRON_BG, border_color: PROP_CHEVRON_BRD, border_width: 1.5,
              radius: 2.0, angle: p.angle, pivot: :center, camera: true, z: 23.0
            )
            rad = p.angle * DEG2RAD
            dx = Math.cos(rad) * 5.0
            dy = Math.sin(rad) * 5.0
            nx = -Math.sin(rad) * 5.0
            ny =  Math.cos(rad) * 5.0
            Window.draw_line(px - dx - nx, py - dy - ny, px + dx, py + dy, color: PROP_CHEVRON_ARW, width: 2.5, camera: true, z: 24.0)
            Window.draw_line(px - dx + nx, py - dy + ny, px + dx, py + dy, color: PROP_CHEVRON_ARW, width: 2.5, camera: true, z: 24.0)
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
          color: CAR_SHADOW_COL, alpha: (110 * alpha / 255).to_i, radius: 6.0,
          angle: ang_deg, pivot: :center, camera: true, z: base_z - 0.5
        )
      end

      # 4輪（前輪2本はリアルタイムに舵角表示・配列アロケーションなし）
      front_deg = (heading + front_wheel_angle) * RAD2DEG
      w_col = is_ghost ? CAR_GHOST_WH_COL : CAR_WHEEL_COL
      w_brd = is_ghost ? CAR_GHOST_WH_BRD : CAR_WHEEL_BRD
      wh_z  = base_z - 0.1
      fx = cos_h * 14.0
      fy = sin_h * 14.0
      lx = rx * -12.5
      ly = ry * -12.5
      Window.draw_rect(cx + fx + lx - 6.0, cy + fy + ly - 3.0, 12.0, 6.0, color: w_col, alpha: alpha, border_color: w_brd, border_width: 0.8, radius: 1.8, angle: front_deg, pivot: :center, camera: true, z: wh_z)
      Window.draw_rect(cx + fx - lx - 6.0, cy + fy - ly - 3.0, 12.0, 6.0, color: w_col, alpha: alpha, border_color: w_brd, border_width: 0.8, radius: 1.8, angle: front_deg, pivot: :center, camera: true, z: wh_z)
      Window.draw_rect(cx - fx + lx - 6.0, cy - fy + ly - 3.0, 12.0, 6.0, color: w_col, alpha: alpha, border_color: w_brd, border_width: 0.8, radius: 1.8, angle: ang_deg,   pivot: :center, camera: true, z: wh_z)
      Window.draw_rect(cx - fx - lx - 6.0, cy - fy - ly - 3.0, 12.0, 6.0, color: w_col, alpha: alpha, border_color: w_brd, border_width: 0.8, radius: 1.8, angle: ang_deg,   pivot: :center, camera: true, z: wh_z)

      # ボディ
      border_c = is_ghost ? CAR_GHOST_BRD : CAR_BODY_BRD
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
      if is_ghost
        duct_c = CAR_GHOST_DUCT
      else
        @duct_col_buf[0] = (body_col[0] * 0.7).to_i
        @duct_col_buf[1] = (body_col[1] * 0.7).to_i
        @duct_col_buf[2] = (body_col[2] * 0.7).to_i
        duct_c = @duct_col_buf
      end
      Window.draw_rect(
        dx - 5.0, dy - 5.0, 10.0, 10.0,
        color: duct_c, alpha: alpha, radius: 2.0,
        angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.08
      )

      # ルーフ・キャビン
      rcx = cx - cos_h * 2.0
      rcy = cy - sin_h * 2.0
      roof_c = is_ghost ? CAR_GHOST_ROOF : CAR_ROOF_COL
      Window.draw_rect(
        rcx - 10.0, rcy - 9.0, 20.0, 18.0,
        color: roof_c, alpha: alpha, border_color: duct_c, border_width: 1.0,
        radius: 3.5, angle: ang_deg, pivot: :center, camera: true, z: base_z + 0.1
      )

      # フロントガラス
      glass_c = is_ghost ? CAR_GHOST_GLASS : CAR_GLASS_COL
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

      sx_off = rx * 7.5
      sy_off = ry * 7.5
      unless is_ghost
        # ヘッドライト
        hlx = cx + cos_h * 22.5
        hly = cy + sin_h * 22.5
        Window.draw_circle(hlx - sx_off, hly - sy_off, 2.8, color: CAR_HEADLIGHT_COL, alpha: alpha, camera: true, z: base_z + 0.18)
        Window.draw_circle(hlx + sx_off, hly + sy_off, 2.8, color: CAR_HEADLIGHT_COL, alpha: alpha, camera: true, z: base_z + 0.18)
      end

      # ブレーキランプ（ゴーストでも減速点確認のため点灯表示）
      if !is_ghost || brk_on
        brk_col = brk_on ? CAR_BRAKE_ON_COL : CAR_BRAKE_OFF_COL
        brk_alp = is_ghost ? 225 : alpha
        brk_r   = brk_on ? 3.8 : 2.3
        blx = cx - cos_h * 23.2
        bly = cy - sin_h * 23.2
        Window.draw_circle(blx - sx_off, bly - sy_off, brk_r, color: brk_col, alpha: brk_alp, camera: true, z: base_z + 0.18)
        Window.draw_circle(blx + sx_off, bly + sy_off, brk_r, color: brk_col, alpha: brk_alp, camera: true, z: base_z + 0.18)
      end

      if label
        lbl_col = is_ghost ? CAR_GHOST_LBL_COL : CAR_LBL_COL
        lbl_alp = is_ghost ? 185 : 205
        Window.draw_text(
          cx, cy - 30.0, label,
          size: 11, color: lbl_col, alpha: lbl_alp, align: :center, valign: :center,
          outline_width: 1.8, outline_color: CAR_LBL_OUTLINE, camera: true, z: base_z + 1.0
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

    def draw_hud(course, car, cpus, ghost, pace_notes, config, countdown_frames, go_flash_frames, champ_stage_idx, champ_total, champ_ghost, online = nil)
      # 左上: コース名・ラップタイム・デルタ・ゴースト・路面・スリップステータス
      hud_h = 196.0
      Window.draw_rect(
        14.0, 14.0, 286.0, hud_h,
        color: [18, 22, 30], alpha: 215, border_color: [72, 86, 108], border_width: 1.5,
        radius: 8.0, camera: false, z: 50.0
      )

      # コース名 + モードバッジ
      mode_txt = if champ_stage_idx
                   "STAGE #{champ_stage_idx + 1}/#{champ_total}"
                 elsif course.stage?
                   "A-B STAGE"
                 else
                   "FREE RUN"
                 end
      mode_col = champ_stage_idx ? [255, 214, 68] : (course.stage? ? [255, 198, 76] : [132, 200, 245])
      Window.draw_text(26.0, 19.0, course.name, size: 11, color: [195, 212, 232], camera: false, z: 51.0)
      Window.draw_text(288.0, 19.0, mode_txt, size: 10, color: mode_col, align: :right, camera: false, z: 51.0)

      rank = 1
      if config.show_cpus
        player_prog = course.stage? ? car.track_progress : ((course.lap_count - 1).to_f + car.track_progress)
        i = 0
        while i < cpus.length
          rank += 1 if cpus[i].total_progress > player_prog
          i += 1
        end
      end

      head_lbl = if course.stage?
                   "STAGE"
                 elsif course.race_total_laps
                   "LAP #{course.lap_count}/#{course.race_total_laps}"
                 else
                   "LAP #{course.lap_count}"
                 end
      Window.draw_text(
        26.0, 34.0, "#{head_lbl}  #{RallyDrift.format_time(course.lap_frames)}",
        size: 19, color: :white, camera: false, z: 51.0
      )
      if config.show_cpus
        r_txt = case rank
                when 1 then "1ST"
                when 2 then "2ND"
                when 3 then "3RD"
                else        "#{rank}TH"
                end
        r_col = rank == 1 ? [255, 218, 68] : (rank == 2 ? [210, 220, 235] : (rank == 3 ? [218, 154, 96] : [165, 178, 198]))
        Window.draw_text(
          288.0, 36.0, r_txt,
          size: 18, color: r_col, align: :right, camera: false, z: 51.0
        )
      end

      is_champ = !champ_stage_idx.nil?
      best_str = course.best_lap_frames ? RallyDrift.format_time(course.best_lap_frames) : "--:--.--"
      last_str = course.last_lap_frames ? RallyDrift.format_time(course.last_lap_frames) : "--:--.--"
      Window.draw_text(26.0, 59.0, "BEST #{best_str}   LAST #{last_str}", size: 12, color: [185, 200, 220], camera: false, z: 51.0)

      if is_champ
        Window.draw_text(26.0, 76.0, "TOTAL #{RallyDrift.format_time(course.race_total_frames)}", size: 12, color: [255, 218, 92], camera: false, z: 51.0)
        Window.draw_text(288.0, 76.0, "MACHINE: #{config.car_spec.name}", size: 11, color: config.body_color, align: :right, camera: false, z: 51.0)
      else
        # リアルタイム・デルタタイム表示 + 中央ゼロのデルタバー（フリーラン専用）
        delta_f = ghost.compute_delta(course.lap_frames, car.track_progress, course.next_sector, course.stage?)
        if delta_f
          d_col = delta_f <= 0.0 ? [80, 240, 128] : [255, 92, 86]
          d_lbl = ghost.online_rival? ? "VS #{ghost.rival_label}" : "DELTA"
          Window.draw_text(26.0, 76.0, d_lbl, size: ghost.online_rival? ? 9 : 11, color: ghost.online_rival? ? [255, 196, 86] : [165, 182, 204], camera: false, z: 51.0)
          Window.draw_text(134.0, 75.0, RallyDrift.format_delta(delta_f), size: 13, color: d_col, align: :right, camera: false, z: 51.0)

          dbx = 142.0
          dby = 78.0
          dbw = 136.0
          Window.draw_rect(dbx, dby, dbw, 9.0, color: [30, 36, 46], radius: 3.0, camera: false, z: 51.0)
          dmid = dbx + dbw * 0.5
          dr = RallyDrift.clamp(delta_f / 180.0, -1.0, 1.0) # ±3.0秒でフルスケール
          if dr.abs > 0.02
            fw = dr.abs * dbw * 0.5
            fx = dr < 0.0 ? dmid - fw : dmid
            Window.draw_rect(fx, dby + 1.0, fw, 7.0, color: d_col, radius: 2.0, camera: false, z: 52.0)
          end
          Window.draw_line(dmid, dby - 1.0, dmid, dby + 10.0, color: :white, width: 1.4, camera: false, z: 53.0)
        else
          ghost_str = if !config.show_ghost && !config.show_ghost_line
                        "GHOST: OFF"
                      elsif ghost.online_rival?
                        "VS #{ghost.rival_label} (#{RallyDrift.format_time(ghost.best_lap_frames)})"
                      elsif ghost.has_best?
                        "GHOST BEST: #{RallyDrift.format_time(ghost.best_lap_frames)}"
                      else
                        course.stage? ? "GHOST: Reach FINISH to record" : "GHOST: Finish 1 lap to record"
                      end
          ghost_col = ghost.online_rival? ? [255, 196, 86] : (ghost.has_best? ? [100, 232, 255] : [150, 165, 185])
          Window.draw_text(26.0, 76.0, ghost_str, size: 11, color: ghost_col, camera: false, z: 51.0)
        end
      end

      saved_notice = ghost.save_notice_timer > 0 || (champ_ghost && champ_ghost.save_notice_timer > 0)
      if online && online.upload_notice_timer > 0
        Window.draw_text(288.0, 95.0, online.upload_notice_text, size: 10, color: online.upload_notice_color, align: :right, camera: false, z: 51.0)
      elsif saved_notice
        Window.draw_text(288.0, 95.0, "AUTO-SAVED", size: 10, color: [96, 240, 145], align: :right, camera: false, z: 51.0)
      end

      # 進行度バー（A-to-B ではゴールまでの進捗を一目で把握）
      if course.stage?
        prg = RallyDrift.clamp(car.track_progress / course.finish_progress, 0.0, 1.0)
        Window.draw_text(26.0, 95.0, format("STAGE %3d%%", (prg * 100.0).round), size: 10, color: [200, 215, 235], camera: false, z: 51.0)
        Window.draw_rect(98.0, 98.0, 106.0, 6.0, color: [34, 40, 50], radius: 3.0, camera: false, z: 51.0)
        Window.draw_rect(98.0, 98.0, 106.0 * prg, 6.0, color: [255, 198, 72], radius: 3.0, camera: false, z: 52.0) if prg > 0.01
      end

      # 路面バッジ
      vis = SURFACE_VISUALS[car.surface]
      Window.draw_rect(26.0, 114.0, 88.0, 22.0, color: vis[:accent], radius: 4.0, camera: false, z: 51.0)
      Window.draw_text(70.0, 125.0, vis[:label], size: 12, color: [18, 20, 26], align: :center, valign: :center, camera: false, z: 52.0)

      # 状態バッジ
      st_col = state_color(car.drift_state)
      st_txt = case car.drift_state
               when :counter     then "COUNTER"
               when :over_rotate then "OVER-ROTATE"
               when :drift       then "DRIFT"
               else                   "GRIP"
               end
      Window.draw_rect(122.0, 114.0, 156.0, 22.0, color: [34, 40, 52], border_color: st_col, border_width: 1.5, radius: 4.0, camera: false, z: 51.0)
      Window.draw_text(200.0, 125.0, st_txt, size: 12, color: st_col, align: :center, valign: :center, camera: false, z: 52.0)

      # スリップ角バー
      slip_deg = car.slip_angle_deg
      Window.draw_text(26.0, 146.0, format("SLIP %+5.1f deg", slip_deg), size: 13, color: [220, 230, 244], camera: false, z: 51.0)
      bar_x = 26.0
      bar_y = 168.0
      bar_w = 252.0
      Window.draw_rect(bar_x, bar_y, bar_w, 10.0, color: [32, 38, 48], radius: 4.0, camera: false, z: 51.0)
      mid_x = bar_x + bar_w * 0.5
      fill_r = RallyDrift.clamp(slip_deg / 75.0, -1.0, 1.0)
      if fill_r.abs > 0.02
        fw = fill_r.abs * bar_w * 0.5
        fx = fill_r > 0.0 ? mid_x : mid_x - fw
        Window.draw_rect(fx, bar_y + 1.0, fw, 8.0, color: st_col, radius: 3.0, camera: false, z: 52.0)
      end
      Window.draw_line(mid_x, bar_y - 1.0, mid_x, bar_y + 11.0, color: :white, width: 1.5, camera: false, z: 53.0)

      # 操作色分けライン凡例（チャンピオンシップ: ACE / 3周ベストライン、フリーラン: 1周ベストライン）
      legend_y   = 216.0
      line_ghost = is_champ ? champ_ghost : ghost
      if config.show_ghost_line && line_ghost && line_ghost.has_best?
        if is_champ
          hdr_txt = if line_ghost.reference_line?
                      "ACE GUIDE LINE [B]"
                    elsif course.stage?
                      "YOUR BEST LINE [B]"
                    else
                      "YOUR BEST LINE LAP #{course.lap_count}/#{course.race_total_laps || 3} [B]"
                    end
          hdr_col = line_ghost.reference_line? ? [255, 118, 112] : [255, 218, 88]
          Window.draw_rect(14.0, legend_y, 286.0, 40.0, color: [16, 20, 28], alpha: 195, border_color: [62, 74, 94], border_width: 1.0, radius: 5.0, camera: false, z: 50.0)
          Window.draw_text(22.0, legend_y + 4.0, hdr_txt, size: 10, color: hdr_col, camera: false, z: 51.0)
          row_y = legend_y + 18.0
          legend_y += 44.0
        else
          Window.draw_rect(14.0, legend_y, 286.0, 24.0, color: [16, 20, 28], alpha: 195, border_color: [62, 74, 94], border_width: 1.0, radius: 5.0, camera: false, z: 50.0)
          row_y = legend_y + 2.0
          legend_y += 28.0
        end
        items = ACTION_LEGEND_ITEMS
        lx = 22.0
        i = 0
        while i < items.length
          it = items[i]
          col = RallyDrift.action_color(it[0])
          Window.draw_rect(lx, row_y + 6.0, 10.0, 8.0, color: col, radius: 2.0, camera: false, z: 51.0)
          Window.draw_text(lx + 13.0, row_y + 4.0, it[1], size: 10, color: [220, 232, 245], camera: false, z: 51.0)
          lx += (it[1].length > 3 ? 56.0 : 50.0)
          i += 1
        end
      end

      # ベクトル凡例
      if config.show_vectors
        Window.draw_text(18.0, legend_y, "CYAN: Stick   GREEN: Velocity   ARC: Slip Angle", size: 11, color: [200, 215, 230], outline_width: 1.5, outline_color: [15, 18, 22], camera: false, z: 51.0)
      end

      # プレイ領域の中央 X（フル画面）
      center_x = SCREEN_W * 0.50

      # カウントダウン / GO! 演出
      if countdown_frames > 0
        sec_num = ((countdown_frames - 1) / 60) + 1
        lamp_col = sec_num == 1 ? [255, 198, 52] : [255, 68, 62]
        Window.draw_rect(center_x - 106.0, SCREEN_H * 0.5 - 64.0, 212.0, 118.0, color: [14, 18, 26], alpha: 210, border_color: lamp_col, border_width: 3.0, radius: 14.0, camera: false, z: 60.0)
        Window.draw_text(center_x, SCREEN_H * 0.5 - 12.0, sec_num.to_s, size: 72, color: lamp_col, align: :center, valign: :center, outline_width: 4.0, outline_color: [10, 12, 18], camera: false, z: 61.0)
        Window.draw_text(center_x, SCREEN_H * 0.5 + 38.0, "GET READY!", size: 13, color: [215, 228, 244], align: :center, valign: :center, camera: false, z: 61.0)
      elsif go_flash_frames > 0
        Window.draw_text(center_x, SCREEN_H * 0.5 - 24.0, "GO!", size: 84, color: [82, 245, 132], align: :center, valign: :center, outline_width: 5.0, outline_color: [12, 18, 14], camera: false, z: 61.0)
      end

      # ペースノート（上部中央）
      if config.show_pace_notes && pace_notes
        draw_pace_notes(pace_notes, center_x)
      end

      # セクター / ラップフラッシュ通知（ペースノート表示時は少し下へ避ける）
      if course.sector_flash > 0
        fcol = if course.lap_flash_best
                 [255, 224, 72]
               elsif course.sector_delta_frames && course.sector_delta_frames <= 0
                 [92, 242, 138]
               elsif course.sector_delta_frames && course.sector_delta_frames > 0
                 [255, 118, 102]
               else
                 [130, 235, 255]
               end
        fy = config.show_pace_notes ? 128.0 : 56.0
        Window.draw_text(
          center_x, fy, course.sector_flash_text,
          size: 24, color: fcol, align: :center, valign: :center,
          outline_width: 3.0, outline_color: [14, 16, 22], camera: false, z: 55.0
        )
      end

      # オンライン送信通知（上部中央ピルバッジ）
      if online && online.upload_notice_timer > 0
        ny = config.show_pace_notes ? 156.0 : 88.0
        ntxt = online.upload_notice_text
        nw = RallyDrift.clamp(ntxt.length.to_f * 8.6 + 34.0, 160.0, 460.0)
        ncol = online.upload_notice_color
        Window.draw_rect(
          center_x - nw * 0.5, ny - 13.0, nw, 26.0,
          color: [16, 22, 32], alpha: 230,
          border_color: ncol, border_width: 1.8,
          radius: 13.0, camera: false, z: 56.0
        )
        Window.draw_text(
          center_x, ny, ntxt,
          size: 13, color: ncol, align: :center, valign: :center,
          camera: false, z: 57.0
        )
      end

      # フリーラン用 A-to-B ゴールバナー（チャンピオンシップでは専用リザルト画面が出る）
      if champ_stage_idx.nil? && course.stage? && course.stage_finished?
        bw = 380.0
        bh = 132.0
        bx = center_x - bw * 0.5
        by = SCREEN_H * 0.5 - bh * 0.5 - 24.0
        Window.draw_rect(bx, by, bw, bh, color: [16, 22, 32], alpha: 232, border_color: [255, 212, 72], border_width: 2.5, radius: 12.0, camera: false, z: 58.0)
        title_txt = course.lap_flash_best ? "STAGE CLEAR — NEW BEST!" : "STAGE CLEAR!"
        title_col = course.lap_flash_best ? [255, 224, 72] : [130, 235, 255]
        Window.draw_text(center_x, by + 28.0, title_txt, size: 22, color: title_col, align: :center, valign: :center, camera: false, z: 59.0)
        t_str = course.last_lap_frames ? RallyDrift.format_time(course.last_lap_frames) : "--:--.--"
        b_str = course.best_lap_frames ? RallyDrift.format_time(course.best_lap_frames) : "--:--.--"
        Window.draw_text(center_x, by + 62.0, "TIME #{t_str}    BEST #{b_str}", size: 16, color: :white, align: :center, valign: :center, camera: false, z: 59.0)
        Window.draw_text(center_x, by + 100.0, "Press [R] or [Enter] to Restart   |   [1-5] Switch Course", size: 12, color: [195, 210, 230], align: :center, valign: :center, camera: false, z: 59.0)
      end

      # 左下: ミニマップ
      draw_minimap(course, car, cpus, line_ghost, config, true)

      # 右下計器（フル画面）
      draw_gauges(car, SCREEN_W - 16.0)

      # 下部操作ガイド
      pad_hint = Input.gamepad_connected?(0) ? "PAD: Ready" : "KB"
      guide = if is_champ
                "WASD:Dir  Space/Z:Gas  Shift/X:Brk  C/L:HB  R:Restart  V:Vec  G:Ghost  B:Line  P:Notes  M:Mute  Esc:Menu | #{pad_hint}"
              else
                "WASD:Dir  Space/Z:Gas  Shift/X:Brk  C/L:HB  R:Reset  V:Vec  G:Ghost  B:Line  P:Notes  O:CPU  1-5:Course  M:Mute  Esc:Menu | #{pad_hint}"
              end
      Window.draw_text(
        18.0, SCREEN_H - 22.0,
        guide,
        size: 11, color: [215, 225, 238], outline_width: 1.5, outline_color: [14, 18, 24], camera: false, z: 52.0
      )
    end

    def pace_severity_color(note)
      return [255, 218, 68] if note.kind == :finish
      case note.severity
      when 1 then [255, 62, 62]
      when 2 then [255, 128, 48]
      when 3 then [255, 198, 52]
      when 4 then [136, 226, 92]
      else        [98, 214, 248]
      end
    end

    def draw_pace_arrow(cx, cy, note, col, size)
      r = size * 0.42
      if note.kind == :finish
        # チェッカーフラッグ風マーカー
        sq = size * 0.24
        Window.draw_rect(cx - sq, cy - sq, sq, sq, color: :white, camera: false, z: 56.0)
        Window.draw_rect(cx,      cy - sq, sq, sq, color: [30, 34, 42], camera: false, z: 56.0)
        Window.draw_rect(cx - sq, cy,      sq, sq, color: [30, 34, 42], camera: false, z: 56.0)
        Window.draw_rect(cx,      cy,      sq, sq, color: :white, camera: false, z: 56.0)
        Window.draw_rect(cx - sq, cy - sq, sq * 2.0, sq * 2.0, border_color: col, border_width: 1.8, camera: false, z: 56.5)
        return
      end

      sign = note.direction == :right ? 1.0 : -1.0
      w = size >= 34.0 ? 4.2 : 3.0
      if note.severity == 1
        # ヘアピン（U字折り返し矢印）
        Window.draw_line(cx - sign * r * 0.55, cy + r * 0.72, cx - sign * r * 0.55, cy - r * 0.25, color: col, width: w, cap: :round, camera: false, z: 56.0)
        Window.draw_line(cx - sign * r * 0.55, cy - r * 0.25, cx, cy - r * 0.65, color: col, width: w, cap: :round, camera: false, z: 56.0)
        Window.draw_line(cx, cy - r * 0.65, cx + sign * r * 0.55, cy - r * 0.25, color: col, width: w, cap: :round, camera: false, z: 56.0)
        Window.draw_line(cx + sign * r * 0.55, cy - r * 0.25, cx + sign * r * 0.55, cy + r * 0.68, color: col, width: w, cap: :round, camera: false, z: 56.0)
        Window.draw_line(cx + sign * r * 0.55, cy + r * 0.68, cx + sign * r * 0.15, cy + r * 0.28, color: col, width: w, cap: :round, camera: false, z: 56.0)
        Window.draw_line(cx + sign * r * 0.55, cy + r * 0.68, cx + sign * r * 0.95, cy + r * 0.28, color: col, width: w, cap: :round, camera: false, z: 56.0)
      else
        # 通常コーナー矢印（きつさに応じて曲げ角を強調）
        bend = note.severity == 2 ? 0.85 : (note.severity == 3 ? 0.62 : (note.severity == 4 ? 0.42 : 0.28))
        bx = cx - sign * r * 0.25
        by = cy + r * 0.70
        mx = bx
        my = cy + r * 0.05
        ex = mx + sign * r * bend * 1.15
        ey = my - r * (0.90 - bend * 0.42)
        Window.draw_line(bx, by, mx, my, color: col, width: w, cap: :round, camera: false, z: 56.0)
        Window.draw_line(mx, my, ex, ey, color: col, width: w, cap: :round, camera: false, z: 56.0)
        ang = Math.atan2(ey - my, ex - mx)
        hd = size * 0.24
        Window.draw_line(ex, ey, ex + Math.cos(ang + 2.5) * hd, ey + Math.sin(ang + 2.5) * hd, color: col, width: w, cap: :round, camera: false, z: 56.0)
        Window.draw_line(ex, ey, ex + Math.cos(ang - 2.5) * hd, ey + Math.sin(ang - 2.5) * hd, color: col, width: w, cap: :round, camera: false, z: 56.0)
      end
    end

    def draw_pace_notes(pace_notes, center_x)
      pn = pace_notes.primary_note
      sn = pace_notes.surface_note
      return if pn.nil? && sn.nil?

      top_y = 18.0
      if pn
        col = pace_severity_color(pn)
        card_w = 230.0
        card_h = 68.0
        cx = center_x - (pace_notes.secondary_note ? 56.0 : 0.0)
        x0 = cx - card_w * 0.5
        Window.draw_rect(x0, top_y, card_w, card_h, color: [16, 20, 28], alpha: 222, border_color: col, border_width: 2.2, radius: 10.0, camera: false, z: 54.0)
        draw_pace_arrow(x0 + 36.0, top_y + 32.0, pn, col, 40.0)

        lbl = if pn.kind == :finish
                "FINISH"
              elsif pn.severity == 1
                pn.direction == :right ? "R HAIRPIN" : "L HAIRPIN"
              else
                dir_s = pn.direction == :right ? "RIGHT" : "LEFT"
                "#{dir_s} #{pn.label}"
              end
        Window.draw_text(x0 + 70.0, top_y + 12.0, lbl, size: 16, color: col, camera: false, z: 55.0)
        dist_m = (pace_notes.primary_dist * 0.1).round
        dist_s = dist_m <= 0 ? "NOW" : "#{dist_m}m"
        Window.draw_text(x0 + 70.0, top_y + 34.0, dist_s, size: 18, color: :white, camera: false, z: 55.0)

        # 接近バー
        prog = RallyDrift.clamp(1.0 - pace_notes.primary_dist / PaceNoteSystem::LOOKAHEAD_DIST, 0.0, 1.0)
        Window.draw_rect(x0 + 12.0, top_y + card_h - 10.0, card_w - 24.0, 5.0, color: [34, 40, 52], radius: 2.0, camera: false, z: 55.0)
        Window.draw_rect(x0 + 12.0, top_y + card_h - 10.0, (card_w - 24.0) * prog, 5.0, color: col, radius: 2.0, camera: false, z: 56.0) if prog > 0.01

        # 次コーナーのサブプレビュー
        sec = pace_notes.secondary_note
        if sec
          scol = pace_severity_color(sec)
          sx = x0 + card_w + 10.0
          sw = 104.0
          Window.draw_rect(sx, top_y + 6.0, sw, 56.0, color: [16, 20, 28], alpha: 205, border_color: scol, border_width: 1.5, radius: 8.0, camera: false, z: 54.0)
          draw_pace_arrow(sx + 24.0, top_y + 34.0, sec, scol, 28.0)
          slbl = if sec.kind == :finish
                   "FIN"
                 elsif sec.severity == 1
                   sec.direction == :right ? "R HP" : "L HP"
                 else
                   "#{sec.direction == :right ? 'R' : 'L'}#{sec.severity}"
                 end
          Window.draw_text(sx + 48.0, top_y + 18.0, slbl, size: 13, color: scol, camera: false, z: 55.0)
          sm = (pace_notes.secondary_dist * 0.1).round
          Window.draw_text(sx + 48.0, top_y + 38.0, "#{sm}m", size: 11, color: [215, 226, 240], camera: false, z: 55.0)
        end
      end

      # 路面変化予告ピル
      if sn
        vis = SURFACE_VISUALS[sn.surface]
        scol = vis[:accent]
        sm = (pace_notes.surface_dist * 0.1).round
        pill_txt = "SURFACE -> #{vis[:label]}  (#{sm}m)"
        pw = 224.0
        px = center_x - pw * 0.5
        py = pn ? (top_y + 74.0) : top_y
        Window.draw_rect(px, py, pw, 22.0, color: [18, 22, 30], alpha: 218, border_color: scol, border_width: 1.5, radius: 11.0, camera: false, z: 54.0)
        Window.draw_text(center_x, py + 11.0, pill_txt, size: 11, color: scol, align: :center, valign: :center, camera: false, z: 55.0)
      end
    end

    def draw_minimap(course, car, cpus, ghost, config, show_ghost_dot)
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
      pxs = @map_pts_x
      pys = @map_pts_y
      sfs = @map_surf
      n = pxs.length
      seg_count = course.stage? ? (n - 1) : n
      i = 0
      while i < seg_count
        nxt = course.stage? ? (i + 1) : ((i + 1) % n)
        x0 = mx + pad + pxs[i]
        y0 = my + pad + pys[i]
        x1 = mx + pad + pxs[nxt]
        y1 = my + pad + pys[nxt]
        col = SURFACE_VISUALS[sfs[i]][:map]
        Window.draw_line(x0, y0, x1, y1, color: col, width: 4.0, cap: :round, camera: false, z: 51.0)
        i += 1
      end

      # スタート点
      st = course.samples[course.start_idx]
      sx = mx + pad + st.x * @map_scale + @map_off_x
      sy = my + pad + st.y * @map_scale + @map_off_y
      Window.draw_circle(sx, sy, 3.8, color: course.stage? ? [82, 238, 128] : :white, camera: false, z: 52.0)

      # A-to-B ゴール点
      if course.stage?
        ft = course.samples[course.finish_idx]
        fx = mx + pad + ft.x * @map_scale + @map_off_x
        fy = my + pad + ft.y * @map_scale + @map_off_y
        Window.draw_circle(fx, fy, 4.2, color: [255, 76, 72], border_color: :white, border_width: 1.2, camera: false, z: 52.1)
      end

      # ゴーストマーカー
      if show_ghost_dot && config.show_ghost && ghost && ghost.play_active?
        gx = mx + pad + ghost.play_x * @map_scale + @map_off_x
        gy = my + pad + ghost.play_y * @map_scale + @map_off_y
        Window.draw_circle(gx, gy, 3.8, color: [80, 225, 255], alpha: 175, camera: false, z: 52.4)
      end

      # CPU マーカー
      if config.show_cpus
        i = 0
        while i < cpus.length
          r = cpus[i]
          rx = mx + pad + r.car.x * @map_scale + @map_off_x
          ry = my + pad + r.car.y * @map_scale + @map_off_y
          Window.draw_circle(rx, ry, 3.8, color: r.profile.body_color, border_color: [20, 24, 30], border_width: 0.9, camera: false, z: 52.6)
          i += 1
        end
      end

      # 自車マーカー
      cx = mx + pad + car.x * @map_scale + @map_off_x
      cy = my + pad + car.y * @map_scale + @map_off_y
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
