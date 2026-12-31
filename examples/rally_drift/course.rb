# frozen_string_literal: true

module RallyDrift
  class CourseSample
    def initialize(x, y, half_width, surface)
      @x          = x.to_f
      @y          = y.to_f
      @tx         = 1.0
      @ty         = 0.0
      @nx         = 0.0
      @ny         = 1.0
      @half_width = half_width.to_f
      @surface    = surface
      @dist       = 0.0
      @curvature  = 0.0

      vis = SURFACE_VISUALS[surface]
      @road_er = vis[:edge][0]
      @road_eg = vis[:edge][1]
      @road_eb = vis[:edge][2]
      @road_cr = vis[:center][0]
      @road_cg = vis[:center][1]
      @road_cb = vis[:center][2]
      @verge_r = vis[:verge][0]
      @verge_g = vis[:verge][1]
      @verge_b = vis[:verge][2]

      # 事前計算レーシングライン（アウト・イン・アウト最適化パス＆速度包絡線）
      @race_x     = x.to_f
      @race_y     = y.to_f
      @race_tx    = 1.0
      @race_ty    = 0.0
      @race_curv  = 0.0
      @race_speed = 600.0
    end

    def x; @x; end
    def y; @y; end
    def tx; @tx; end
    def tx=(v); @tx = v.to_f; end
    def ty; @ty; end
    def ty=(v); @ty = v.to_f; end
    def nx; @nx; end
    def nx=(v); @nx = v.to_f; end
    def ny; @ny; end
    def ny=(v); @ny = v.to_f; end
    def half_width; @half_width; end
    def surface; @surface; end
    def dist; @dist; end
    def dist=(v); @dist = v.to_f; end
    def curvature; @curvature; end
    def curvature=(v); @curvature = v.to_f; end

    def road_er; @road_er; end
    def road_er=(v); @road_er = v.to_f; end
    def road_eg; @road_eg; end
    def road_eg=(v); @road_eg = v.to_f; end
    def road_eb; @road_eb; end
    def road_eb=(v); @road_eb = v.to_f; end

    def road_cr; @road_cr; end
    def road_cr=(v); @road_cr = v.to_f; end
    def road_cg; @road_cg; end
    def road_cg=(v); @road_cg = v.to_f; end
    def road_cb; @road_cb; end
    def road_cb=(v); @road_cb = v.to_f; end

    def verge_r; @verge_r; end
    def verge_r=(v); @verge_r = v.to_f; end
    def verge_g; @verge_g; end
    def verge_g=(v); @verge_g = v.to_f; end
    def verge_b; @verge_b; end
    def verge_b=(v); @verge_b = v.to_f; end

    def race_x; @race_x; end
    def race_x=(v); @race_x = v.to_f; end
    def race_y; @race_y; end
    def race_y=(v); @race_y = v.to_f; end
    def race_tx; @race_tx; end
    def race_tx=(v); @race_tx = v.to_f; end
    def race_ty; @race_ty; end
    def race_ty=(v); @race_ty = v.to_f; end
    def race_curv; @race_curv; end
    def race_curv=(v); @race_curv = v.to_f; end
    def race_speed; @race_speed; end
    def race_speed=(v); @race_speed = v.to_f; end
  end

  class TrackQuery
    def initialize
      @cx               = 0.0
      @cy               = 0.0
      @tx               = 1.0
      @ty               = 0.0
      @nx               = 0.0
      @ny               = 1.0
      @signed_dist      = 0.0
      @abs_dist         = 0.0
      @half_width       = 110.0
      @seg_idx          = 0
      @progress         = 0.0
      @surface          = :tarmac
      @wall_penetration = 0.0
      @end_penetration  = 0.0
      @end_nx           = 0.0
      @end_ny           = 0.0
    end

    def cx; @cx; end
    def cx=(v); @cx = v; end
    def cy; @cy; end
    def cy=(v); @cy = v; end
    def tx; @tx; end
    def tx=(v); @tx = v; end
    def ty; @ty; end
    def ty=(v); @ty = v; end
    def nx; @nx; end
    def nx=(v); @nx = v; end
    def ny; @ny; end
    def ny=(v); @ny = v; end
    def signed_dist; @signed_dist; end
    def signed_dist=(v); @signed_dist = v; end
    def abs_dist; @abs_dist; end
    def abs_dist=(v); @abs_dist = v; end
    def half_width; @half_width; end
    def half_width=(v); @half_width = v; end
    def seg_idx; @seg_idx; end
    def seg_idx=(v); @seg_idx = v; end
    def progress; @progress; end
    def progress=(v); @progress = v; end
    def surface; @surface; end
    def surface=(v); @surface = v; end
    def wall_penetration; @wall_penetration; end
    def wall_penetration=(v); @wall_penetration = v; end
    def end_penetration; @end_penetration; end
    def end_penetration=(v); @end_penetration = v; end
    def end_nx; @end_nx; end
    def end_nx=(v); @end_nx = v; end
    def end_ny; @end_ny; end
    def end_ny=(v); @end_ny = v; end
  end

  class CourseProp
    def initialize(kind, x, y, angle, scale, color_idx)
      @kind      = kind
      @x         = x.to_f
      @y         = y.to_f
      @angle     = angle.to_f
      @scale     = scale.to_f
      @color_idx = color_idx
    end

    def kind; @kind; end
    def x; @x; end
    def y; @y; end
    def angle; @angle; end
    def scale; @scale; end
    def color_idx; @color_idx; end
  end

  class SurfaceGate
    def initialize(x, y, nx, ny, angle_deg, half_width, label, color)
      @x          = x.to_f
      @y          = y.to_f
      @nx         = nx.to_f
      @ny         = ny.to_f
      @angle_deg  = angle_deg.to_f
      @half_width = half_width.to_f
      @label      = label
      @color      = color
    end

    def x; @x; end
    def y; @y; end
    def nx; @nx; end
    def ny; @ny; end
    def angle_deg; @angle_deg; end
    def half_width; @half_width; end
    def label; @label; end
    def color; @color; end
  end

  class Course
    SUBDIVISIONS = 12

    def initialize(course_def = COURSES[0])
      @course_def    = course_def
      @id            = course_def.id
      @name          = course_def.name
      @short_name    = course_def.short_name
      @mode          = course_def.mode
      @world_w       = course_def.world_w
      @world_h       = course_def.world_h
      @bg_color      = course_def.bg_color
      @grass_colors  = course_def.grass_colors
      @grid_color     = course_def.grid_color
      @prop_theme     = course_def.prop_theme
      @barrier_margin = course_def.barrier_margin

      @samples       = []
      @total_length  = 0.0
      @start_idx     = 0
      @finish_idx    = 0
      @finish_progress = 1.0
      @props         = []
      @gates         = []
      @grass_patches = []
      @query_buf     = TrackQuery.new

      @lap_count           = 1
      @lap_frames          = 0
      @best_lap_frames     = nil
      @last_lap_frames     = nil
      @cur_sectors         = [nil, nil, nil]
      @last_sectors        = [nil, nil, nil]
      @sector_delta_frames = nil
      @next_sector         = 1
      @sector_flash        = 0
      @sector_flash_text   = ""
      @lap_flash_best      = false
      @lap_event           = :none
      @stage_finished      = false
      @race_total_laps     = nil
      @race_total_frames   = 0
      @race_finished       = false

      build_samples
      build_racing_line
      build_meshes
      build_gates
      build_props
      build_grass_patches
    end

    def course_def; @course_def; end
    def id; @id; end
    def name; @name; end
    def short_name; @short_name; end
    def mode; @mode; end
    def circuit?; @mode == :circuit; end
    def stage?; @mode == :stage; end
    def world_w; @world_w; end
    def world_h; @world_h; end
    def bg_color; @bg_color; end
    def grass_colors; @grass_colors; end
    def grid_color; @grid_color; end
    def prop_theme; @prop_theme; end
    def barrier_margin; @barrier_margin; end

    def samples; @samples; end
    def total_length; @total_length; end
    def start_idx; @start_idx; end
    def finish_idx; @finish_idx; end
    def finish_progress; @finish_progress; end
    def props; @props; end
    def gates; @gates; end
    def grass_patches; @grass_patches; end

    def verge_mesh; @verge_mesh; end
    def road_mesh; @road_mesh; end
    def detail_mesh; @detail_mesh; end
    def barrier_mesh; @barrier_mesh; end

    def lap_count; @lap_count; end
    def lap_frames; @lap_frames; end
    def best_lap_frames; @best_lap_frames; end
    def best_lap_frames=(v); @best_lap_frames = v; end
    def last_lap_frames; @last_lap_frames; end
    def cur_sectors; @cur_sectors; end
    def last_sectors; @last_sectors; end
    def sector_delta_frames; @sector_delta_frames; end
    def next_sector; @next_sector; end
    def sector_flash; @sector_flash; end
    def sector_flash_text; @sector_flash_text; end
    def lap_flash_best; @lap_flash_best; end
    def stage_finished?; @stage_finished; end
    def race_total_laps; @race_total_laps; end
    def race_total_frames; @race_total_frames; end
    def race_finished?; @race_finished; end

    def consume_lap_event
      ev = @lap_event
      @lap_event = :none
      ev
    end

    def reset_lap(race_total_laps: nil)
      @lap_count           = 1
      @lap_frames          = 0
      @cur_sectors         = [nil, nil, nil]
      @sector_delta_frames = nil
      @next_sector         = 1
      @sector_flash        = 0
      @sector_flash_text   = ""
      @lap_flash_best      = false
      @lap_event           = :none
      @stage_finished      = false
      @race_total_laps     = race_total_laps
      @race_total_frames   = 0
      @race_finished       = false
    end

    def start_pose
      s = @samples[@start_idx]
      [s.x, s.y, Math.atan2(s.ty, s.tx)]
    end

    def update_lap(car, ghost = nil)
      @sector_flash -= 1 if @sector_flash > 0
      return if @race_finished
      return if stage? && @stage_finished

      @lap_frames += 1
      @race_total_frames += 1

      p = car.track_progress
      if stage?
        s1 = @finish_progress * 0.25
        s2 = @finish_progress * 0.50
        s3 = @finish_progress * 0.75
        if @next_sector == 1 && p >= s1 && p < s2
          record_sector(0, "SECTOR 1", ghost)
          @next_sector = 2
        elsif @next_sector == 2 && p >= s2 && p < s3
          record_sector(1, "SECTOR 2", ghost)
          @next_sector = 3
        elsif @next_sector == 3 && p >= s3 && p < @finish_progress
          record_sector(2, "SECTOR 3", ghost)
          @next_sector = 4
        elsif @next_sector == 4 && p >= @finish_progress
          @stage_finished = true
          @last_lap_frames = @lap_frames
          @last_sectors = [@cur_sectors[0], @cur_sectors[1], @cur_sectors[2]]
          is_best = @best_lap_frames.nil? || @lap_frames < @best_lap_frames
          @best_lap_frames = @lap_frames if is_best
          @lap_flash_best = is_best
          @sector_flash = 210
          prefix = is_best ? "NEW BEST!  " : "FINISH!  "
          @sector_flash_text = "#{prefix}#{RallyDrift.format_time(@lap_frames)}"
          if @race_total_laps
            @race_finished = true
            @lap_event = :race_finish
          else
            @lap_event = :lap
          end
        end
      else
        if @next_sector == 1 && p >= 0.25 && p < 0.50
          record_sector(0, "SECTOR 1", ghost)
          @next_sector = 2
        elsif @next_sector == 2 && p >= 0.50 && p < 0.75
          record_sector(1, "SECTOR 2", ghost)
          @next_sector = 3
        elsif @next_sector == 3 && p >= 0.75
          record_sector(2, "SECTOR 3", ghost)
          @next_sector = 4
        elsif @next_sector == 4 && p < 0.15
          @last_lap_frames = @lap_frames
          @last_sectors = [@cur_sectors[0], @cur_sectors[1], @cur_sectors[2]]
          is_best = @best_lap_frames.nil? || @lap_frames < @best_lap_frames
          @best_lap_frames = @lap_frames if is_best
          @lap_flash_best = is_best
          @sector_flash = 150
          prefix = is_best ? "NEW BEST LAP!  " : "LAP #{@lap_count}  "
          @sector_flash_text = "#{prefix}#{RallyDrift.format_time(@lap_frames)}"
          if @race_total_laps && @lap_count >= @race_total_laps
            @race_finished = true
            @lap_event = :race_finish
          else
            @lap_count += 1
            @lap_frames = 0
            @cur_sectors = [nil, nil, nil]
            @next_sector = 1
            @lap_event = :lap
          end
        end
      end
    end

    # GCゼロの再利用 TrackQuery を返す
    def query_position(x, y, hint_idx = nil)
      n = @samples.length
      is_stage = stage?
      max_seg = is_stage ? (n - 2) : (n - 1)
      hint_idx = nil if hint_idx && (hint_idx < 0 || hint_idx > max_seg)
      best_idx = 0
      best_d2  = 1.0e18
      best_cx  = 0.0
      best_cy  = 0.0
      best_t   = 0.0

      if hint_idx
        i = -16
        while i <= 16
          if is_stage
            idx = hint_idx + i
            if idx < 0 || idx > max_seg
              i += 1
              next
            end
            nxt = idx + 1
          else
            idx = (hint_idx + i) % n
            nxt = (idx + 1) % n
          end
          s0 = @samples[idx]
          s1 = @samples[nxt]
          vx = s1.x - s0.x
          vy = s1.y - s0.y
          seg_len2 = vx * vx + vy * vy
          t = seg_len2 > 1.0e-6 ? (((x - s0.x) * vx + (y - s0.y) * vy) / seg_len2) : 0.0
          t = 0.0 if t < 0.0
          t = 1.0 if t > 1.0
          cx = s0.x + vx * t
          cy = s0.y + vy * t
          dx = x - cx
          dy = y - cy
          d2 = dx * dx + dy * dy
          if d2 < best_d2
            best_d2  = d2
            best_idx = idx
            best_cx  = cx
            best_cy  = cy
            best_t   = t
          end
          i += 1
        end
      end

      # hint なし、または大きく外れた場合は全探索
      if hint_idx.nil? || best_d2 > 360.0 * 360.0
        idx = 0
        seg_count = is_stage ? (n - 1) : n
        while idx < seg_count
          nxt = is_stage ? (idx + 1) : ((idx + 1) % n)
          s0 = @samples[idx]
          s1 = @samples[nxt]
          vx = s1.x - s0.x
          vy = s1.y - s0.y
          seg_len2 = vx * vx + vy * vy
          t = seg_len2 > 1.0e-6 ? (((x - s0.x) * vx + (y - s0.y) * vy) / seg_len2) : 0.0
          t = 0.0 if t < 0.0
          t = 1.0 if t > 1.0
          cx = s0.x + vx * t
          cy = s0.y + vy * t
          dx = x - cx
          dy = y - cy
          d2 = dx * dx + dy * dy
          if d2 < best_d2
            best_d2  = d2
            best_idx = idx
            best_cx  = cx
            best_cy  = cy
            best_t   = t
          end
          idx += 1
        end
      end

      nxt_idx = is_stage ? (best_idx + 1) : ((best_idx + 1) % n)
      s0  = @samples[best_idx]
      s1  = @samples[nxt_idx]
      tx  = s0.tx + (s1.tx - s0.tx) * best_t
      ty  = s0.ty + (s1.ty - s0.ty) * best_t
      tl  = Math.hypot(tx, ty)
      if tl > 1.0e-6
        tx /= tl
        ty /= tl
      else
        tx = s0.tx
        ty = s0.ty
      end
      nx = -ty
      ny = tx
      dx = x - best_cx
      dy = y - best_cy
      signed_d = dx * nx + dy * ny
      abs_d    = signed_d.abs
      hw       = s0.half_width + (s1.half_width - s0.half_width) * best_t

      d0 = s0.dist
      d1 = (best_idx + 1 < n) ? s1.dist : @total_length
      progress = @total_length > 1.0e-6 ? ((d0 + (d1 - d0) * best_t) / @total_length) : 0.0
      surface  = abs_d <= hw ? s0.surface : :offroad
      wall_pen = abs_d - (hw + @barrier_margin)

      # A-to-B ステージの始点/終点エンドキャップ押し戻し
      end_pen = 0.0
      end_nx  = 0.0
      end_ny  = 0.0
      if is_stage
        if best_idx == 0 && best_t <= 0.001
          first_s = @samples[0]
          along = (x - first_s.x) * first_s.tx + (y - first_s.y) * first_s.ty
          if along < 24.0
            end_pen = 24.0 - along
            end_nx  = -first_s.tx
            end_ny  = -first_s.ty
          end
        elsif best_idx == max_seg && best_t >= 0.999
          last_s = @samples[n - 1]
          along = (x - last_s.x) * last_s.tx + (y - last_s.y) * last_s.ty
          if along > -24.0
            end_pen = along + 24.0
            end_nx  = last_s.tx
            end_ny  = last_s.ty
          end
        end
      end

      q = @query_buf
      q.cx               = best_cx
      q.cy               = best_cy
      q.tx               = tx
      q.ty               = ty
      q.nx               = nx
      q.ny               = ny
      q.signed_dist      = signed_d
      q.abs_dist         = abs_d
      q.half_width       = hw
      q.seg_idx          = best_idx
      q.progress         = progress
      q.surface          = surface
      q.wall_penetration = wall_pen
      q.end_penetration  = end_pen
      q.end_nx           = end_nx
      q.end_ny           = end_ny
      q
    end

    private

    def record_sector(idx, label, ghost)
      @cur_sectors[idx] = @lap_frames
      delta_str = ""
      @sector_delta_frames = nil
      if ghost && ghost.has_best?
        ref = ghost.best_sector(idx)
        if ref
          d = @lap_frames - ref
          @sector_delta_frames = d
          delta_str = "  (#{RallyDrift.format_delta(d)})"
        end
      end
      @sector_flash = 90
      @sector_flash_text = "#{label}  #{RallyDrift.format_time(@lap_frames)}#{delta_str}"
      @lap_flash_best = false
      @lap_event = :sector
    end

    def catmull_rom(p0, p1, p2, p3, t)
      t2 = t * t
      t3 = t2 * t
      0.5 * (
        (2.0 * p1) +
        (-p0 + p2) * t +
        (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 +
        (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
      )
    end

    def build_samples
      cp = @course_def.control_points
      m  = cp.length

      if stage?
        # 開区間 Catmull-Rom（始点・終点を線形外挿）
        i = 0
        while i < m - 1
          p1 = cp[i]
          p2 = cp[i + 1]
          p0x = i == 0 ? (2.0 * p1[0] - p2[0]) : cp[i - 1][0]
          p0y = i == 0 ? (2.0 * p1[1] - p2[1]) : cp[i - 1][1]
          p3x = (i + 2 >= m) ? (2.0 * p2[0] - p1[0]) : cp[i + 2][0]
          p3y = (i + 2 >= m) ? (2.0 * p2[1] - p1[1]) : cp[i + 2][1]
          k = 0
          while k < SUBDIVISIONS
            t   = k.to_f / SUBDIVISIONS.to_f
            x   = catmull_rom(p0x, p1[0], p2[0], p3x, t)
            y   = catmull_rom(p0y, p1[1], p2[1], p3y, t)
            hw  = p1[2] + (p2[2] - p1[2]) * t
            srf = p1[3]
            @samples << CourseSample.new(x, y, hw, srf)
            k += 1
          end
          i += 1
        end
        last_cp = cp[m - 1]
        @samples << CourseSample.new(last_cp[0], last_cp[1], last_cp[2], last_cp[3])
      else
        # 閉ループ Catmull-Rom
        i = 0
        while i < m
          p0 = cp[(i - 1) % m]
          p1 = cp[i]
          p2 = cp[(i + 1) % m]
          p3 = cp[(i + 2) % m]
          k  = 0
          while k < SUBDIVISIONS
            t   = k.to_f / SUBDIVISIONS.to_f
            x   = catmull_rom(p0[0], p1[0], p2[0], p3[0], t)
            y   = catmull_rom(p0[1], p1[1], p2[1], p3[1], t)
            hw  = p1[2] + (p2[2] - p1[2]) * t
            srf = p1[3]
            @samples << CourseSample.new(x, y, hw, srf)
            k += 1
          end
          i += 1
        end
      end

      n = @samples.length
      dist = 0.0
      i = 0
      while i < n
        prev_idx = stage? ? (i > 0 ? i - 1 : 0) : ((i - 1) % n)
        next_idx = stage? ? (i + 1 < n ? i + 1 : n - 1) : ((i + 1) % n)
        prev_s = @samples[prev_idx]
        cur_s  = @samples[i]
        next_s = @samples[next_idx]

        tx = next_s.x - prev_s.x
        ty = next_s.y - prev_s.y
        tl = Math.hypot(tx, ty)
        tx = tl > 1.0e-6 ? tx / tl : 1.0
        ty = tl > 1.0e-6 ? ty / tl : 0.0
        cur_s.tx = tx
        cur_s.ty = ty
        cur_s.nx = -ty
        cur_s.ny = tx

        if i > 0
          dist += Math.hypot(cur_s.x - @samples[i - 1].x, cur_s.y - @samples[i - 1].y)
        end
        cur_s.dist = dist
        i += 1
      end

      if stage?
        @total_length    = dist
        @start_idx       = n > 20 ? 8 : 0
        @finish_idx      = n > 24 ? (n - 12) : (n - 1)
        @finish_progress = @total_length > 1.0e-6 ? (@samples[@finish_idx].dist / @total_length) : 1.0
      else
        last_s  = @samples[n - 1]
        first_s = @samples[0]
        @total_length    = dist + Math.hypot(first_s.x - last_s.x, first_s.y - last_s.y)
        @start_idx       = 0
        @finish_idx      = 0
        @finish_progress = 1.0
      end

      # 曲率と全路面色ブレンドの平滑化
      i = 0
      while i < n
        pi = stage? ? (i - 2 < 0 ? 0 : i - 2) : ((i - 2) % n)
        ni = stage? ? (i + 2 >= n ? n - 1 : i + 2) : ((i + 2) % n)
        prev_s = @samples[pi]
        next_s = @samples[ni]
        a0 = Math.atan2(prev_s.ty, prev_s.tx)
        a1 = Math.atan2(next_s.ty, next_s.tx)
        @samples[i].curvature = RallyDrift.wrap_angle(a1 - a0)

        er = 0.0
        eg = 0.0
        eb = 0.0
        cr = 0.0
        cg = 0.0
        cb = 0.0
        vr = 0.0
        vg = 0.0
        vb = 0.0
        cnt = 0.0
        w = -4
        while w <= 4
          if stage?
            wi = i + w
            wi = 0 if wi < 0
            wi = n - 1 if wi >= n
          else
            wi = (i + w) % n
          end
          vis = SURFACE_VISUALS[@samples[wi].surface]
          er += vis[:edge][0]
          eg += vis[:edge][1]
          eb += vis[:edge][2]
          cr += vis[:center][0]
          cg += vis[:center][1]
          cb += vis[:center][2]
          vr += vis[:verge][0]
          vg += vis[:verge][1]
          vb += vis[:verge][2]
          cnt += 1.0
          w += 1
        end
        cs = @samples[i]
        cs.road_er = er / cnt
        cs.road_eg = eg / cnt
        cs.road_eb = eb / cnt
        cs.road_cr = cr / cnt
        cs.road_cg = cg / cnt
        cs.road_cb = cb / cnt
        cs.verge_r = vr / cnt
        cs.verge_g = vg / cnt
        cs.verge_b = vb / cnt
        i += 1
      end
    end

    def build_racing_line
      n = @samples.length
      return if n < 4
      is_stage = stage?

      # 1. アウト・イン・アウト最小曲率パスの反復緩和（ガウス・ザイデル風）
      lat = Array.new(n, 0.0)
      px  = Array.new(n, 0.0)
      py  = Array.new(n, 0.0)
      i = 0
      while i < n
        px[i] = @samples[i].x
        py[i] = @samples[i].y
        i += 1
      end

      iter = 0
      while iter < 50
        i = 0
        while i < n
          if is_stage && (i < 6 || i >= n - 6)
            lat[i] = 0.0
            i += 1
            next
          end
          pi = is_stage ? (i - 1) : ((i - 1) % n)
          ni = is_stage ? (i + 1) : ((i + 1) % n)
          mx = (px[pi] + px[ni]) * 0.5
          my = (py[pi] + py[ni]) * 0.5
          s  = @samples[i]
          dx = mx - s.x
          dy = my - s.y
          tgt_lat = dx * s.nx + dy * s.ny
          max_a = s.half_width - 20.0
          max_b = s.half_width * 0.76
          max_l = max_a < max_b ? max_a : max_b
          max_l = 12.0 if max_l < 12.0
          tgt_lat = RallyDrift.clamp(tgt_lat, -max_l, max_l)
          new_lat = lat[i] + (tgt_lat - lat[i]) * 0.58
          lat[i]  = new_lat
          px[i]   = s.x + s.nx * new_lat
          py[i]   = s.y + s.ny * new_lat
          i += 1
        end
        iter += 1
      end

      # 2. 最適化ライン上の接線・セグメント長・曲率 kappa [1/px] 算出
      ds = Array.new(n, 1.0)
      tx = Array.new(n, 1.0)
      ty = Array.new(n, 0.0)
      i = 0
      while i < n
        ni = is_stage ? (i + 1 < n ? i + 1 : n - 1) : ((i + 1) % n)
        dx = px[ni] - px[i]
        dy = py[ni] - py[i]
        d  = Math.hypot(dx, dy)
        ds[i] = d > 1.0 ? d : 1.0
        pi = is_stage ? (i > 0 ? i - 1 : 0) : ((i - 1) % n)
        vx = px[ni] - px[pi]
        vy = py[ni] - py[pi]
        vl = Math.hypot(vx, vy)
        tx[i] = vl > 1.0e-5 ? (vx / vl) : @samples[i].tx
        ty[i] = vl > 1.0e-5 ? (vy / vl) : @samples[i].ty
        i += 1
      end

      kappa = Array.new(n, 0.0)
      i = 0
      while i < n
        pi = is_stage ? (i - 2 < 0 ? 0 : i - 2) : ((i - 2) % n)
        ni = is_stage ? (i + 2 >= n ? n - 1 : i + 2) : ((i + 2) % n)
        a0 = Math.atan2(ty[pi], tx[pi])
        a1 = Math.atan2(ty[ni], tx[ni])
        d_arc = 0.0
        k = pi
        steps = 0
        while steps < 4
          break if is_stage && k >= n - 1
          d_arc += ds[k]
          k = is_stage ? (k + 1) : ((k + 1) % n)
          steps += 1
        end
        kappa[i] = d_arc > 1.0 ? (RallyDrift.wrap_angle(a1 - a0).abs / d_arc) : 0.0
        i += 1
      end

      # 3. 物理限界コーナリング速度 + 後ろ向きブレーキング包絡線
      spd = Array.new(n, 0.0)
      i = 0
      while i < n
        surf = @samples[i].surface
        sp   = SURFACE_PARAMS[surf]
        a_lat_max = case surf
                    when :tarmac then 560.0
                    when :wet    then 380.0
                    when :gravel then 280.0
                    when :mud    then 185.0
                    when :snow   then 155.0
                    else              150.0
                    end
        max_v = 850.0 * sp[:speed_mul]
        v_lim = Math.sqrt(a_lat_max / (kappa[i] + 1.0e-5))
        v_lim = max_v if v_lim > max_v
        v_lim = 165.0 if v_lim < 165.0
        spd[i] = v_lim
        i += 1
      end

      # 後ろ向きブレーキング伝搬（周回は 2 周分でシームレス接続）
      passes = is_stage ? 1 : 2
      pass_i = 0
      while pass_i < passes
        i = is_stage ? (n - 2) : (n - 1)
        while i >= 0
          nxt = is_stage ? (i + 1) : ((i + 1) % n)
          surf = @samples[i].surface
          surf_brk = case surf
                     when :tarmac then 1.00
                     when :wet    then 0.80
                     when :gravel then 0.72
                     when :mud    then 0.62
                     when :snow   then 0.56
                     else              0.52
                     end
          a_brk = 720.0 * surf_brk
          v_safe = Math.sqrt(spd[nxt] * spd[nxt] + 2.0 * a_brk * ds[i])
          spd[i] = v_safe if v_safe < spd[i]
          i -= 1
        end
        pass_i += 1
      end

      # 4. 前後 3 点移動平均で速度ノイズを除去し CourseSample に格納
      i = 0
      while i < n
        pi = is_stage ? (i > 0 ? i - 1 : 0) : ((i - 1) % n)
        ni = is_stage ? (i + 1 < n ? i + 1 : n - 1) : ((i + 1) % n)
        s = @samples[i]
        s.race_x     = px[i]
        s.race_y     = py[i]
        s.race_tx    = tx[i]
        s.race_ty    = ty[i]
        s.race_curv  = kappa[i]
        s.race_speed = (spd[pi] + spd[i] + spd[ni]) / 3.0
        i += 1
      end
    end

    def push_vertex(verts, x, y, r, g, b, a = 255.0)
      verts << x.to_f
      verts << y.to_f
      verts << 0.0
      verts << 0.0
      verts << r.to_f
      verts << g.to_f
      verts << b.to_f
      verts << a.to_f
    end

    def push_quad(verts, indices, x0, y0, x1, y1, x2, y2, x3, y3, r, g, b, a = 255.0)
      base = verts.length / 8
      push_vertex(verts, x0, y0, r, g, b, a)
      push_vertex(verts, x1, y1, r, g, b, a)
      push_vertex(verts, x2, y2, r, g, b, a)
      push_vertex(verts, x3, y3, r, g, b, a)
      indices << base << base + 1 << base + 2
      indices << base << base + 2 << base + 3
    end

    def build_strip_mesh(extra_width, mode)
      n = @samples.length
      verts   = []
      indices = []
      i = 0
      while i < n
        s  = @samples[i]
        hw = s.half_width + extra_width

        case mode
        when :verge
          push_vertex(verts, s.x - s.nx * hw, s.y - s.ny * hw, s.verge_r, s.verge_g, s.verge_b, 225.0)
          push_vertex(verts, s.x + s.nx * hw, s.y + s.ny * hw, s.verge_r, s.verge_g, s.verge_b, 225.0)
        when :road
          push_vertex(verts, s.x - s.nx * hw, s.y - s.ny * hw, s.road_er, s.road_eg, s.road_eb, 255.0)
          push_vertex(verts, s.x,             s.y,             s.road_cr, s.road_cg, s.road_cb, 255.0)
          push_vertex(verts, s.x + s.nx * hw, s.y + s.ny * hw, s.road_er, s.road_eg, s.road_eb, 255.0)
        end
        i += 1
      end

      seg_count = stage? ? (n - 1) : n
      if mode == :verge
        i = 0
        while i < seg_count
          nxt = stage? ? (i + 1) : ((i + 1) % n)
          a = i * 2
          b = a + 1
          c = nxt * 2
          d = c + 1
          indices << a << b << d
          indices << a << d << c
          i += 1
        end
      else
        i = 0
        while i < seg_count
          nxt = stage? ? (i + 1) : ((i + 1) % n)
          a0 = i * 3
          a1 = a0 + 1
          a2 = a0 + 2
          b0 = nxt * 3
          b1 = b0 + 1
          b2 = b0 + 2
          indices << a0 << a1 << b1
          indices << a0 << b1 << b0
          indices << a1 << a2 << b2
          indices << a1 << b2 << b1
          i += 1
        end
      end

      Mesh.from_vertices(verts, indices, width: @world_w, height: @world_h)
    end

    def push_checker_line(verts, indices, st, red_accent)
      rows = 2
      cols = 12
      cell_w = (st.half_width * 2.0) / cols
      cell_l = 14.0
      r_idx = 0
      while r_idx < rows
        c_idx = 0
        while c_idx < cols
          along = (r_idx - 1) * cell_l
          lat0  = -st.half_width + c_idx * cell_w
          lat1  = lat0 + cell_w
          is_w  = ((r_idx + c_idx) % 2) == 0
          if red_accent
            cr = is_w ? 245.0 : 218.0
            cg = is_w ? 245.0 :  52.0
            cb = is_w ? 248.0 :  48.0
          else
            cr = is_w ? 245.0 : 28.0
            cg = is_w ? 245.0 : 32.0
            cb = is_w ? 248.0 : 38.0
          end
          bx0 = st.x + st.tx * along + st.nx * lat0
          by0 = st.y + st.ty * along + st.ny * lat0
          bx1 = st.x + st.tx * along + st.nx * lat1
          by1 = st.y + st.ty * along + st.ny * lat1
          bx2 = st.x + st.tx * (along + cell_l) + st.nx * lat1
          by2 = st.y + st.ty * (along + cell_l) + st.ny * lat1
          bx3 = st.x + st.tx * (along + cell_l) + st.nx * lat0
          by3 = st.y + st.ty * (along + cell_l) + st.ny * lat0
          push_quad(verts, indices, bx0, by0, bx1, by1, bx2, by2, bx3, by3, cr, cg, cb, 245.0)
          c_idx += 1
        end
        r_idx += 1
      end
    end

    def build_detail_mesh
      n = @samples.length
      verts   = []
      indices = []
      seg_count = stage? ? (n - 1) : n
      i = 0
      while i < seg_count
        s0 = @samples[i]
        s1 = @samples[stage? ? (i + 1) : ((i + 1) % n)]
        hw0 = s0.half_width
        hw1 = s1.half_width
        surf = s0.surface

        if surf == :tarmac || surf == :wet
          # エッジライン
          ew = 4.5
          edge_r = surf == :wet ? 175.0 : 232.0
          edge_g = surf == :wet ? 215.0 : 236.0
          edge_b = surf == :wet ? 245.0 : 240.0
          edge_a = surf == :wet ? 165.0 : 200.0
          [-1.0, 1.0].each do |side|
            off0 = side * (hw0 - 8.0)
            off1 = side * (hw1 - 8.0)
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - ew * 0.5), s0.y + s0.ny * (off0 - ew * 0.5),
              s0.x + s0.nx * (off0 + ew * 0.5), s0.y + s0.ny * (off0 + ew * 0.5),
              s1.x + s1.nx * (off1 + ew * 0.5), s1.y + s1.ny * (off1 + ew * 0.5),
              s1.x + s1.nx * (off1 - ew * 0.5), s1.y + s1.ny * (off1 - ew * 0.5),
              edge_r, edge_g, edge_b, edge_a
            )
          end

          # センター破線
          if (i % 4) < 2
            cw = 2.6
            push_quad(
              verts, indices,
              s0.x - s0.nx * cw, s0.y - s0.ny * cw,
              s0.x + s0.nx * cw, s0.y + s0.ny * cw,
              s1.x + s1.nx * cw, s1.y + s1.ny * cw,
              s1.x - s1.nx * cw, s1.y - s1.ny * cw,
              surf == :wet ? 168.0 : 240.0,
              surf == :wet ? 212.0 : 232.0,
              surf == :wet ? 245.0 : 195.0,
              175.0
            )
          end

          # ウェット路面の水光沢ストリーク
          if surf == :wet && (i % 5) < 3
            rw = 11.0
            ratio = ((i % 2) == 0) ? -0.32 : 0.32
            off0 = ratio * hw0
            off1 = ratio * hw1
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - rw * 0.5), s0.y + s0.ny * (off0 - rw * 0.5),
              s0.x + s0.nx * (off0 + rw * 0.5), s0.y + s0.ny * (off0 + rw * 0.5),
              s1.x + s1.nx * (off1 + rw * 0.5), s1.y + s1.ny * (off1 + rw * 0.5),
              s1.x + s1.nx * (off1 - rw * 0.5), s1.y + s1.ny * (off1 - rw * 0.5),
              110.0, 152.0, 198.0, 62.0
            )
          end

          # 曲率の大きい舗装コーナー内側に赤白縁石
          if s0.curvature.abs > 0.14
            side = s0.curvature > 0.0 ? 1.0 : -1.0
            kw = 12.0
            off0 = side * (hw0 + 2.0)
            off1 = side * (hw1 + 2.0)
            is_red = (i % 2) == 0
            cr = is_red ? 215.0 : 240.0
            cg = is_red ?  52.0 : 240.0
            cb = is_red ?  48.0 : 242.0
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - kw * 0.5), s0.y + s0.ny * (off0 - kw * 0.5),
              s0.x + s0.nx * (off0 + kw * 0.5), s0.y + s0.ny * (off0 + kw * 0.5),
              s1.x + s1.nx * (off1 + kw * 0.5), s1.y + s1.ny * (off1 + kw * 0.5),
              s1.x + s1.nx * (off1 - kw * 0.5), s1.y + s1.ny * (off1 - kw * 0.5),
              cr, cg, cb, 240.0
            )
          end
        elsif surf == :snow
          # 雪面のアイスブルー轍ライン＋白い雪バンク境界
          rw = 16.0
          [-0.42, 0.42].each do |ratio|
            off0 = ratio * hw0
            off1 = ratio * hw1
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - rw * 0.5), s0.y + s0.ny * (off0 - rw * 0.5),
              s0.x + s0.nx * (off0 + rw * 0.5), s0.y + s0.ny * (off0 + rw * 0.5),
              s1.x + s1.nx * (off1 + rw * 0.5), s1.y + s1.ny * (off1 + rw * 0.5),
              s1.x + s1.nx * (off1 - rw * 0.5), s1.y + s1.ny * (off1 - rw * 0.5),
              164.0, 192.0, 218.0, 125.0
            )
          end
          [-1.0, 1.0].each do |side|
            off0 = side * (hw0 + 1.5)
            off1 = side * (hw1 + 1.5)
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - 5.0), s0.y + s0.ny * (off0 - 5.0),
              s0.x + s0.nx * (off0 + 5.0), s0.y + s0.ny * (off0 + 5.0),
              s1.x + s1.nx * (off1 + 5.0), s1.y + s1.ny * (off1 + 5.0),
              s1.x + s1.nx * (off1 - 5.0), s1.y + s1.ny * (off1 - 5.0),
              242.0, 248.0, 255.0, 215.0
            )
          end
        elsif surf == :mud
          # 泥の太い濃茶轍ライン＋路肩マーカー
          rw = 20.0
          [-0.40, 0.40].each do |ratio|
            off0 = ratio * hw0
            off1 = ratio * hw1
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - rw * 0.5), s0.y + s0.ny * (off0 - rw * 0.5),
              s0.x + s0.nx * (off0 + rw * 0.5), s0.y + s0.ny * (off0 + rw * 0.5),
              s1.x + s1.nx * (off1 + rw * 0.5), s1.y + s1.ny * (off1 + rw * 0.5),
              s1.x + s1.nx * (off1 - rw * 0.5), s1.y + s1.ny * (off1 - rw * 0.5),
              64.0, 44.0, 26.0, 128.0
            )
          end
          if (i % 3) == 0
            [-1.0, 1.0].each do |side|
              off0 = side * (hw0 + 1.0)
              off1 = side * (hw1 + 1.0)
              push_quad(
                verts, indices,
                s0.x + s0.nx * (off0 - 3.5), s0.y + s0.ny * (off0 - 3.5),
                s0.x + s0.nx * (off0 + 3.5), s0.y + s0.ny * (off0 + 3.5),
                s1.x + s1.nx * (off1 + 3.5), s1.y + s1.ny * (off1 + 3.5),
                s1.x + s1.nx * (off1 - 3.5), s1.y + s1.ny * (off1 - 3.5),
                172.0, 114.0, 58.0, 165.0
              )
            end
          end
        else
          # ダート区間の濃い轍ライン（左右2本）
          rw = 14.0
          [-0.44, 0.44].each do |ratio|
            off0 = ratio * hw0
            off1 = ratio * hw1
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - rw * 0.5), s0.y + s0.ny * (off0 - rw * 0.5),
              s0.x + s0.nx * (off0 + rw * 0.5), s0.y + s0.ny * (off0 + rw * 0.5),
              s1.x + s1.nx * (off1 + rw * 0.5), s1.y + s1.ny * (off1 + rw * 0.5),
              s1.x + s1.nx * (off1 - rw * 0.5), s1.y + s1.ny * (off1 - rw * 0.5),
              124.0, 90.0, 56.0, 95.0
            )
          end

          # ダート路肩の小さなマーカーライン
          if (i % 3) == 0
            [-1.0, 1.0].each do |side|
              off0 = side * (hw0 + 1.0)
              off1 = side * (hw1 + 1.0)
              push_quad(
                verts, indices,
                s0.x + s0.nx * (off0 - 3.5), s0.y + s0.ny * (off0 - 3.5),
                s0.x + s0.nx * (off0 + 3.5), s0.y + s0.ny * (off0 + 3.5),
                s1.x + s1.nx * (off1 + 3.5), s1.y + s1.ny * (off1 + 3.5),
                s1.x + s1.nx * (off1 - 3.5), s1.y + s1.ny * (off1 - 3.5),
                215.0, 150.0, 62.0, 165.0
              )
            end
          end
        end

        i += 1
      end

      # スタート / フィニッシュライン チェッカー模様
      push_checker_line(verts, indices, @samples[@start_idx], false)
      if stage?
        push_checker_line(verts, indices, @samples[@finish_idx], true)
      end

      Mesh.from_vertices(verts, indices, width: @world_w, height: @world_h)
    end

    def build_barrier_mesh
      n = @samples.length
      verts   = []
      indices = []
      bw = 4.0
      seg_count = stage? ? (n - 1) : n
      i = 0
      while i < seg_count
        s0 = @samples[i]
        s1 = @samples[stage? ? (i + 1) : ((i + 1) % n)]
        [-1.0, 1.0].each do |side|
          d0 = side * (s0.half_width + @barrier_margin)
          d1 = side * (s1.half_width + @barrier_margin)
          is_stripe = (i % 3) == 0
          cr = is_stripe ? 228.0 : 236.0
          cg = is_stripe ?  78.0 : 238.0
          cb = is_stripe ?  52.0 : 232.0
          push_quad(
            verts, indices,
            s0.x + s0.nx * (d0 - bw), s0.y + s0.ny * (d0 - bw),
            s0.x + s0.nx * (d0 + bw), s0.y + s0.ny * (d0 + bw),
            s1.x + s1.nx * (d1 + bw), s1.y + s1.ny * (d1 + bw),
            s1.x + s1.nx * (d1 - bw), s1.y + s1.ny * (d1 - bw),
            cr, cg, cb, 195.0
          )
        end
        i += 1
      end

      # A-to-B ステージの始点/終点エンドキャップ・バリア
      if stage?
        [0, n - 1].each do |end_idx|
          s = @samples[end_idx]
          cap_w = s.half_width + @barrier_margin
          push_quad(
            verts, indices,
            s.x - s.nx * cap_w - s.tx * bw, s.y - s.ny * cap_w - s.ty * bw,
            s.x + s.nx * cap_w - s.tx * bw, s.y + s.ny * cap_w - s.ty * bw,
            s.x + s.nx * cap_w + s.tx * bw, s.y + s.ny * cap_w + s.ty * bw,
            s.x - s.nx * cap_w + s.tx * bw, s.y - s.ny * cap_w + s.ty * bw,
            228.0, 78.0, 52.0, 220.0
          )
        end
      end

      Mesh.from_vertices(verts, indices, width: @world_w, height: @world_h)
    end

    def build_meshes
      @verge_mesh   = build_strip_mesh(38.0, :verge)
      @road_mesh    = build_strip_mesh(0.0, :road)
      @detail_mesh  = build_detail_mesh
      @barrier_mesh = build_barrier_mesh
    end

    def build_gates
      n = @samples.length
      i = stage? ? 1 : 0
      while i < n
        prev_s = stage? ? @samples[i - 1] : @samples[(i - 1) % n]
        cur_s  = @samples[i]
        if prev_s.surface != cur_s.surface
          vis     = SURFACE_VISUALS[cur_s.surface]
          ang_deg = Math.atan2(cur_s.ty, cur_s.tx) * RAD2DEG
          @gates << SurfaceGate.new(cur_s.x, cur_s.y, cur_s.nx, cur_s.ny, ang_deg, cur_s.half_width, vis[:label], vis[:accent])
        end
        i += 1
      end
    end

    def build_props
      rng = Random.new(4219 + @id.length * 131)
      n = @samples.length
      i = 0
      while i < n
        s = @samples[i]

        # 急コーナー外側にシェブロン標識
        if s.curvature.abs > 0.22 && (i % 4) == 0
          outer_side = s.curvature > 0.0 ? -1.0 : 1.0
          dist_out   = s.half_width + 44.0
          px = s.x + s.nx * outer_side * dist_out
          py = s.y + s.ny * outer_side * dist_out
          ang = Math.atan2(s.ty, s.tx) * RAD2DEG
          @props << CourseProp.new(:chevron, px, py, ang, 1.0, s.curvature > 0.0 ? 1 : 0)
        end

        # コース外の安全地帯に木・岩を配置（他区間へ被らないよう距離チェック）
        if (i % 3) == 0
          [-1.0, 1.0].each do |side|
            r1 = rng.rand
            r2 = rng.rand

            offset = s.half_width + @barrier_margin + 42.0 + r1 * 170.0
            px = s.x + s.nx * side * offset
            py = s.y + s.ny * side * offset
            next if px < 60.0 || px > @world_w - 60.0 || py < 60.0 || py > @world_h - 60.0

            # 他のコース区間から十分離れているか確認
            too_close = false
            j = 0
            while j < n
              os = @samples[j]
              min_d = os.half_width + @barrier_margin + 26.0
              dx = px - os.x
              dy = py - os.y
              if dx * dx + dy * dy < min_d * min_d
                too_close = true
                break
              end
              j += 2
            end
            next if too_close

            kind = r2 < 0.72 ? :tree : :rock
            c_idx = (kind == :tree && s.surface == :snow) ? 3 : rng.rand(3)
            @props << CourseProp.new(kind, px, py, r1 * 360.0, 0.8 + r2 * 0.65, c_idx)
          end
        end

        i += 1
      end
    end

    def build_grass_patches
      rng = Random.new(9187 + @id.length * 97)
      max_x = (@world_w - 160.0).to_i
      max_y = (@world_h - 160.0).to_i
      count = ((@world_w * @world_h) / 78000.0).to_i
      count = 140 if count < 140
      count = 300 if count > 300
      i = 0
      while i < count
        x = 80.0 + rng.rand(max_x)
        y = 80.0 + rng.rand(max_y)
        r = 55.0 + rng.rand(110)
        @grass_patches << [x.to_f, y.to_f, r.to_f, rng.rand(3)]
        i += 1
      end
    end
  end
end
