# frozen_string_literal: true

module RallyDrift
  class CourseSample
    def initialize(x, y, half_width, surface)
      @x            = x.to_f
      @y            = y.to_f
      @tx           = 1.0
      @ty           = 0.0
      @nx           = 0.0
      @ny           = 1.0
      @half_width   = half_width.to_f
      @surface      = surface
      @dist         = 0.0
      @blend_gravel = surface == :gravel ? 1.0 : 0.0
      @curvature    = 0.0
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
    def blend_gravel; @blend_gravel; end
    def blend_gravel=(v); @blend_gravel = v.to_f; end
    def curvature; @curvature; end
    def curvature=(v); @curvature = v.to_f; end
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
    def initialize(x, y, nx, ny, angle_deg, half_width, label, to_gravel)
      @x          = x.to_f
      @y          = y.to_f
      @nx         = nx.to_f
      @ny         = ny.to_f
      @angle_deg  = angle_deg.to_f
      @half_width = half_width.to_f
      @label      = label
      @to_gravel  = to_gravel
    end

    def x; @x; end
    def y; @y; end
    def nx; @nx; end
    def ny; @ny; end
    def angle_deg; @angle_deg; end
    def half_width; @half_width; end
    def label; @label; end
    def to_gravel; @to_gravel; end
  end

  class Course
    # 20点の閉ループ制御点 [x, y, half_width, surface]
    # 時計回りレイアウト（4200 x 3000 内に十分な余白と自己交差ゼロ）
    CONTROL_POINTS = [
      [1300.0,  500.0, 118.0, :tarmac], # 0: スタート/フィニッシュ直線
      [1950.0,  490.0, 116.0, :tarmac], # 1: 舗装高速ストレート
      [2680.0,  500.0, 118.0, :tarmac], # 2: 舗装高速右コーナー進入
      [3300.0,  580.0, 122.0, :tarmac], # 3: 舗装高速右スイーパー
      [3680.0,  900.0, 126.0, :gravel], # 4: ダート進入！
      [3660.0, 1400.0, 132.0, :gravel], # 5: ダート外周ストレート
      [3450.0, 1860.0, 138.0, :gravel], # 6: 広大ダートヘアピン進入
      [3100.0, 2240.0, 140.0, :gravel], # 7: ダートヘアピン最深部
      [2720.0, 1980.0, 132.0, :gravel], # 8: 振り返し左ベンド
      [2520.0, 1540.0, 126.0, :gravel], # 9: 連続ダートS字北上
      [2120.0, 1440.0, 128.0, :gravel], # 10: ダートS字頂点
      [1940.0, 1860.0, 130.0, :gravel], # 11: ダートS字南下
      [1720.0, 2320.0, 136.0, :gravel], # 12: 南西ダートボウル進入
      [1200.0, 2500.0, 138.0, :gravel], # 13: 南西ダートボウル最深部
      [ 700.0, 2280.0, 132.0, :gravel], # 14: ボウル脱出
      [ 490.0, 1780.0, 126.0, :tarmac], # 15: 舗装復帰！
      [ 660.0, 1320.0, 118.0, :tarmac], # 16: テクニカルS字右
      [ 500.0,  890.0, 120.0, :tarmac], # 17: テクニカルS字左
      [ 660.0,  560.0, 118.0, :tarmac], # 18: 最終コーナー
      [ 960.0,  510.0, 118.0, :tarmac]  # 19: 最終立ち上がり
    ].freeze

    SUBDIVISIONS = 12

    def initialize
      @samples      = []
      @total_length = 0.0
      @props        = []
      @gates        = []
      @grass_patches = []
      @query_buf    = TrackQuery.new

      @lap_count         = 1
      @lap_frames        = 0
      @best_lap_frames   = nil
      @last_lap_frames   = nil
      @next_sector       = 1
      @sector_flash      = 0
      @sector_flash_text = ""
      @lap_flash_best    = false
      @lap_event         = :none

      build_samples
      build_meshes
      build_gates
      build_props
      build_grass_patches
    end

    def samples; @samples; end
    def total_length; @total_length; end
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
    def last_lap_frames; @last_lap_frames; end
    def next_sector; @next_sector; end
    def sector_flash; @sector_flash; end
    def sector_flash_text; @sector_flash_text; end
    def lap_flash_best; @lap_flash_best; end

    def consume_lap_event
      ev = @lap_event
      @lap_event = :none
      ev
    end

    def reset_lap
      @lap_count         = 1
      @lap_frames        = 0
      @next_sector       = 1
      @sector_flash      = 0
      @sector_flash_text = ""
      @lap_flash_best    = false
      @lap_event         = :none
    end

    def start_pose
      s = @samples[0]
      [s.x, s.y, Math.atan2(s.ty, s.tx)]
    end

    def update_lap(car)
      @lap_frames += 1
      @sector_flash -= 1 if @sector_flash > 0

      p = car.track_progress
      if @next_sector == 1 && p >= 0.25 && p < 0.50
        @next_sector = 2
        @sector_flash = 75
        @sector_flash_text = "SECTOR 1  #{RallyDrift.format_time(@lap_frames)}"
        @lap_flash_best = false
        @lap_event = :sector
      elsif @next_sector == 2 && p >= 0.50 && p < 0.75
        @next_sector = 3
        @sector_flash = 75
        @sector_flash_text = "SECTOR 2  #{RallyDrift.format_time(@lap_frames)}"
        @lap_flash_best = false
        @lap_event = :sector
      elsif @next_sector == 3 && p >= 0.75
        @next_sector = 4
        @sector_flash = 75
        @sector_flash_text = "SECTOR 3  #{RallyDrift.format_time(@lap_frames)}"
        @lap_flash_best = false
        @lap_event = :sector
      elsif @next_sector == 4 && p < 0.15
        @last_lap_frames = @lap_frames
        is_best = @best_lap_frames.nil? || @lap_frames < @best_lap_frames
        @best_lap_frames = @lap_frames if is_best
        @lap_flash_best = is_best
        @sector_flash = 150
        prefix = is_best ? "NEW BEST LAP!  " : "LAP #{@lap_count}  "
        @sector_flash_text = "#{prefix}#{RallyDrift.format_time(@lap_frames)}"
        @lap_count += 1
        @lap_frames = 0
        @next_sector = 1
        @lap_event = :lap
      end
    end

    # GCゼロの再利用 TrackQuery を返す
    def query_position(x, y, hint_idx = nil)
      n = @samples.length
      best_idx = 0
      best_d2  = 1.0e18
      best_cx  = 0.0
      best_cy  = 0.0
      best_t   = 0.0

      if hint_idx
        i = -16
        while i <= 16
          idx = (hint_idx + i) % n
          nxt = (idx + 1) % n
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
        while idx < n
          nxt = (idx + 1) % n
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

      s0  = @samples[best_idx]
      s1  = @samples[(best_idx + 1) % n]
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
      progress = (d0 + (d1 - d0) * best_t) / @total_length
      surface  = abs_d <= hw ? s0.surface : :offroad
      wall_pen = abs_d - (hw + BARRIER_MARGIN)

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
      q
    end

    private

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
      cp = CONTROL_POINTS
      m  = cp.length
      i  = 0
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

      n = @samples.length
      dist = 0.0
      i = 0
      while i < n
        prev_s = @samples[(i - 1) % n]
        cur_s  = @samples[i]
        next_s = @samples[(i + 1) % n]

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
          dist += Math.hypot(cur_s.x - prev_s.x, cur_s.y - prev_s.y)
        end
        cur_s.dist = dist
        i += 1
      end
      last_s  = @samples[n - 1]
      first_s = @samples[0]
      @total_length = dist + Math.hypot(first_s.x - last_s.x, first_s.y - last_s.y)

      # 曲率とグラベルブレンド比率の平滑化
      i = 0
      while i < n
        prev_s = @samples[(i - 2) % n]
        next_s = @samples[(i + 2) % n]
        a0 = Math.atan2(prev_s.ty, prev_s.tx)
        a1 = Math.atan2(next_s.ty, next_s.tx)
        @samples[i].curvature = RallyDrift.wrap_angle(a1 - a0)

        sum = 0.0
        w   = -4
        while w <= 4
          nb = @samples[(i + w) % n]
          sum += (nb.surface == :gravel ? 1.0 : 0.0)
          w += 1
        end
        @samples[i].blend_gravel = sum / 9.0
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
        bg = s.blend_gravel

        case mode
        when :verge
          r = RallyDrift.lerp(106.0, 128.0, bg)
          g = RallyDrift.lerp(108.0,  96.0, bg)
          b = RallyDrift.lerp( 82.0,  64.0, bg)
          push_vertex(verts, s.x - s.nx * hw, s.y - s.ny * hw, r, g, b, 225.0)
          push_vertex(verts, s.x + s.nx * hw, s.y + s.ny * hw, r, g, b, 225.0)
        when :road
          # 端をわずかに暗く・中央を明るくして立体感を与える
          er = RallyDrift.lerp(48.0, 138.0, bg)
          eg = RallyDrift.lerp(52.0, 102.0, bg)
          eb = RallyDrift.lerp(60.0,  66.0, bg)
          cr = RallyDrift.lerp(68.0, 178.0, bg)
          cg = RallyDrift.lerp(72.0, 136.0, bg)
          cb = RallyDrift.lerp(80.0,  88.0, bg)
          push_vertex(verts, s.x - s.nx * hw, s.y - s.ny * hw, er, eg, eb, 255.0)
          push_vertex(verts, s.x,             s.y,             cr, cg, cb, 255.0)
          push_vertex(verts, s.x + s.nx * hw, s.y + s.ny * hw, er, eg, eb, 255.0)
        end
        i += 1
      end

      if mode == :verge
        i = 0
        while i < n
          nxt = (i + 1) % n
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
        while i < n
          nxt = (i + 1) % n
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

      Mesh.from_vertices(verts, indices, width: WORLD_W, height: WORLD_H)
    end

    def build_detail_mesh
      n = @samples.length
      verts   = []
      indices = []
      i = 0
      while i < n
        s0 = @samples[i]
        s1 = @samples[(i + 1) % n]
        hw0 = s0.half_width
        hw1 = s1.half_width

        if s0.surface == :tarmac && s1.surface == :tarmac
          # 白エッジライン
          ew = 4.5
          [-1.0, 1.0].each do |side|
            off0 = side * (hw0 - 8.0)
            off1 = side * (hw1 - 8.0)
            push_quad(
              verts, indices,
              s0.x + s0.nx * (off0 - ew * 0.5), s0.y + s0.ny * (off0 - ew * 0.5),
              s0.x + s0.nx * (off0 + ew * 0.5), s0.y + s0.ny * (off0 + ew * 0.5),
              s1.x + s1.nx * (off1 + ew * 0.5), s1.y + s1.ny * (off1 + ew * 0.5),
              s1.x + s1.nx * (off1 - ew * 0.5), s1.y + s1.ny * (off1 - ew * 0.5),
              232.0, 236.0, 240.0, 200.0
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
              240.0, 232.0, 195.0, 175.0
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
      st = @samples[0]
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
          cr = is_w ? 245.0 : 28.0
          cg = is_w ? 245.0 : 32.0
          cb = is_w ? 248.0 : 38.0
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

      Mesh.from_vertices(verts, indices, width: WORLD_W, height: WORLD_H)
    end

    def build_barrier_mesh
      n = @samples.length
      verts   = []
      indices = []
      bw = 4.0
      i = 0
      while i < n
        s0 = @samples[i]
        s1 = @samples[(i + 1) % n]
        [-1.0, 1.0].each do |side|
          d0 = side * (s0.half_width + BARRIER_MARGIN)
          d1 = side * (s1.half_width + BARRIER_MARGIN)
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

      Mesh.from_vertices(verts, indices, width: WORLD_W, height: WORLD_H)
    end

    def build_meshes
      @verge_mesh   = build_strip_mesh(38.0, :verge)
      @road_mesh    = build_strip_mesh(0.0, :road)
      @detail_mesh  = build_detail_mesh
      @barrier_mesh = build_barrier_mesh
    end

    def build_gates
      n = @samples.length
      i = 0
      while i < n
        prev_s = @samples[(i - 1) % n]
        cur_s  = @samples[i]
        if prev_s.surface != cur_s.surface
          to_gravel = cur_s.surface == :gravel
          label     = to_gravel ? "GRAVEL" : "TARMAC"
          ang_deg   = Math.atan2(cur_s.ty, cur_s.tx) * RAD2DEG
          @gates << SurfaceGate.new(cur_s.x, cur_s.y, cur_s.nx, cur_s.ny, ang_deg, cur_s.half_width, label, to_gravel)
        end
        i += 1
      end
    end

    def build_props
      rng = Random.new(4219)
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

            offset = s.half_width + BARRIER_MARGIN + 42.0 + r1 * 170.0
            px = s.x + s.nx * side * offset
            py = s.y + s.ny * side * offset
            next if px < 60.0 || px > WORLD_W - 60.0 || py < 60.0 || py > WORLD_H - 60.0

            # 他のコース区間から十分離れているか確認
            too_close = false
            j = 0
            while j < n
              os = @samples[j]
              min_d = os.half_width + BARRIER_MARGIN + 26.0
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
            @props << CourseProp.new(kind, px, py, r1 * 360.0, 0.8 + r2 * 0.65, rng.rand(3))
          end
        end

        i += 1
      end
    end

    def build_grass_patches
      rng = Random.new(9187)
      i = 0
      while i < 160
        x = 80.0 + rng.rand(4040)
        y = 80.0 + rng.rand(2840)
        r = 55.0 + rng.rand(110)
        @grass_patches << [x.to_f, y.to_f, r.to_f, rng.rand(3)]
        i += 1
      end
    end
  end
end
