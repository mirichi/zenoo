# frozen_string_literal: true

module RallyDrift
  MAX_GHOST_FRAMES = 10800
  DELTA_LUT_SIZE   = 1000
  SAVE_STRIDE      = 2

  class GhostSystem
    def initialize
      @rec_x   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_y   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_h   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_w   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_p   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_act = Array.new(MAX_GHOST_FRAMES, ACTION_COAST)
      @rec_len = 0

      @best_x          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_y          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_h          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_w          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_p          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_act        = Array.new(MAX_GHOST_FRAMES, ACTION_COAST)
      @best_len        = 0
      @best_lap_frames = nil
      @best_sectors    = [nil, nil, nil]

      @play_active = false
      @play_x      = 0.0
      @play_y      = 0.0
      @play_h      = 0.0
      @play_w      = 0.0
      @play_action = ACTION_COAST

      @line_mesh         = nil
      @prog_time_lut     = Array.new(DELTA_LUT_SIZE, -1.0)
      @save_notice_timer = 0
    end

    def has_best?; @best_len > 0; end
    def best_len; @best_len; end
    def best_lap_frames; @best_lap_frames; end
    def rec_len; @rec_len; end
    def line_mesh; @line_mesh; end
    def save_notice_timer; @save_notice_timer; end

    def best_sector(idx)
      return nil if idx < 0 || idx > 2
      @best_sectors[idx]
    end

    def play_active?; @play_active; end
    def play_x; @play_x; end
    def play_y; @play_y; end
    def play_h; @play_h; end
    def play_w; @play_w; end
    def play_action; @play_action; end

    def tick_timers
      @save_notice_timer -= 1 if @save_notice_timer > 0
    end

    def classify_action(car)
      return ACTION_HANDBRAKE if car.handbrake
      return ACTION_BRAKE     if car.brake > 0.15
      return ACTION_DRIFT     if car.drift_state != :grip
      return ACTION_ACCEL     if car.throttle > 0.15
      ACTION_COAST
    end

    def record_frame(car)
      return if @rec_len >= MAX_GHOST_FRAMES
      idx = @rec_len
      @rec_x[idx]   = car.x
      @rec_y[idx]   = car.y
      @rec_h[idx]   = car.heading
      @rec_w[idx]   = car.front_wheel_angle
      @rec_p[idx]   = car.track_progress
      @rec_act[idx] = classify_action(car)
      @rec_len += 1
    end

    def on_lap_complete(lap_frames, is_best, sectors, world_w, world_h, course_id, auto_save: true)
      if (is_best || @best_len == 0) && @rec_len > 0
        len = @rec_len
        i = 0
        while i < len
          @best_x[i]   = @rec_x[i]
          @best_y[i]   = @rec_y[i]
          @best_h[i]   = @rec_h[i]
          @best_w[i]   = @rec_w[i]
          @best_p[i]   = @rec_p[i]
          @best_act[i] = @rec_act[i]
          i += 1
        end
        @best_len        = len
        @best_lap_frames = lap_frames
        if sectors
          @best_sectors[0] = sectors[0]
          @best_sectors[1] = sectors[1]
          @best_sectors[2] = sectors[2]
        else
          @best_sectors[0] = nil
          @best_sectors[1] = nil
          @best_sectors[2] = nil
        end
        rebuild_derived_data(world_w, world_h)
        if auto_save && save_for_course(course_id)
          @save_notice_timer = 150
        end
      end
      reset_recording
    end

    def reset_recording
      @rec_len = 0
    end

    def clear_best
      @best_len          = 0
      @best_lap_frames   = nil
      @best_sectors[0]   = nil
      @best_sectors[1]   = nil
      @best_sectors[2]   = nil
      @play_active       = false
      @play_action       = ACTION_COAST
      @line_mesh         = nil
      @save_notice_timer = 0
      i = 0
      while i < DELTA_LUT_SIZE
        @prog_time_lut[i] = -1.0
        i += 1
      end
    end

    def update_playback(lap_frames, enabled)
      if !enabled || @best_len == 0
        @play_active = false
        return
      end
      idx = lap_frames.to_i
      idx = 0 if idx < 0
      idx = @best_len - 1 if idx >= @best_len
      @play_active = true
      @play_x      = @best_x[idx]
      @play_y      = @best_y[idx]
      @play_h      = @best_h[idx]
      @play_w      = @best_w[idx]
      @play_action = @best_act[idx]
    end

    def expected_frames_at(progress)
      return nil if @best_len == 0
      pos = RallyDrift.clamp(progress.to_f, 0.0, 1.0) * (DELTA_LUT_SIZE - 1)
      i0  = pos.floor
      i1  = i0 + 1
      i1  = DELTA_LUT_SIZE - 1 if i1 >= DELTA_LUT_SIZE
      f   = pos - i0.to_f
      v0  = @prog_time_lut[i0]
      v1  = @prog_time_lut[i1]
      return nil if v0 < 0.0 || v1 < 0.0
      v0 + (v1 - v0) * f
    end

    def compute_delta(lap_frames, progress, next_sector, is_stage)
      return nil if @best_len == 0 || lap_frames < 15
      return nil if !is_stage && next_sector == 1 && progress > 0.85
      ref = expected_frames_at(progress)
      return nil if ref.nil?
      lap_frames.to_f - ref
    end

    def rebuild_derived_data(world_w, world_h)
      rebuild_delta_lut
      rebuild_line_mesh(world_w, world_h)
    end

    def save_for_course(course_id)
      return false if @best_len == 0 || @best_lap_frames.nil?
      text = serialize_best(course_id)
      begin
        if Zenoo::Native::Window.wasm?
          if Dir.exist?("/save")
            File.write("/save/rally_drift_v1_#{course_id}.dat", text)
            Browser.sync_fs
            return true
          else
            return Browser.storage_set("zenoo_rd_ghost_v1_#{course_id}", text)
          end
        else
          dir = File.join(Dir.home, ".zenoo_rally_drift")
          Dir.mkdir(dir) unless Dir.exist?(dir)
          File.write(File.join(dir, "ghost_v1_#{course_id}.dat"), text)
          return true
        end
      rescue => _e
        return false
      end
    end

    def load_for_course(course_id, world_w, world_h)
      clear_best
      reset_recording
      text = nil
      begin
        if Zenoo::Native::Window.wasm?
          path = "/save/rally_drift_v1_#{course_id}.dat"
          if Dir.exist?("/save") && File.exist?(path)
            text = File.read(path)
          else
            text = Browser.storage_get("zenoo_rd_ghost_v1_#{course_id}")
          end
        else
          path = File.join(Dir.home, ".zenoo_rally_drift", "ghost_v1_#{course_id}.dat")
          text = File.read(path) if File.exist?(path)
        end
      rescue => _e
        text = nil
      end
      return false if text.nil? || text.empty?

      if deserialize_best(text, course_id)
        rebuild_derived_data(world_w, world_h)
        return true
      end
      clear_best
      false
    end

    private

    def serialize_best(course_id)
      s0 = @best_sectors[0].nil? ? -1 : @best_sectors[0].to_i
      s1 = @best_sectors[1].nil? ? -1 : @best_sectors[1].to_i
      s2 = @best_sectors[2].nil? ? -1 : @best_sectors[2].to_i
      parts = ["RDG1|#{course_id}|#{@best_lap_frames.to_i}|#{@best_len}|#{SAVE_STRIDE}|#{s0}|#{s1}|#{s2}"]

      samples = []
      i = 0
      last_idx = @best_len - 1
      while i < @best_len
        ix = (@best_x[i] * 10.0).round
        iy = (@best_y[i] * 10.0).round
        ih = (@best_h[i] * 100.0).round
        iw = (@best_w[i] * 100.0).round
        ip = (@best_p[i] * 10000.0).round
        samples << "#{ix},#{iy},#{ih},#{iw},#{ip},#{@best_act[i]}"
        break if i == last_idx
        i += SAVE_STRIDE
        i = last_idx if i > last_idx
      end
      parts << samples.join(";")
      parts.join("\n")
    end

    def deserialize_best(text, expected_course_id)
      lines = text.split("\n")
      return false if lines.length < 2

      hdr = lines[0].split("|")
      return false if hdr.length < 8
      return false if hdr[0] != "RDG1"
      return false if hdr[1] != expected_course_id

      lap_f  = hdr[2].to_i
      len    = hdr[3].to_i
      stride = hdr[4].to_i
      return false if lap_f <= 0 || len <= 1 || len > MAX_GHOST_FRAMES || stride < 1 || stride > 8

      s0 = hdr[5].to_i
      s1 = hdr[6].to_i
      s2 = hdr[7].to_i
      @best_sectors[0] = s0 >= 0 ? s0 : nil
      @best_sectors[1] = s1 >= 0 ? s1 : nil
      @best_sectors[2] = s2 >= 0 ? s2 : nil

      tokens = lines[1].split(";")
      return false if tokens.length < 2

      # 圧縮フレームを展開して 60Hz 配列へ線形補間
      t_len = tokens.length
      k = 0
      prev_idx = 0
      px = 0.0
      py = 0.0
      ph = 0.0
      pw = 0.0
      pp_val = 0.0
      pact = ACTION_COAST

      while k < t_len
        fields = tokens[k].split(",")
        return false if fields.length < 6
        cx = fields[0].to_f * 0.1
        cy = fields[1].to_f * 0.1
        ch = fields[2].to_f * 0.01
        cw = fields[3].to_f * 0.01
        cp = fields[4].to_f * 0.0001
        ca = fields[5].to_i
        ca = ACTION_COAST if ca < 0 || ca > 4

        cur_idx = k * stride
        cur_idx = len - 1 if cur_idx >= len || k == t_len - 1

        if k == 0
          @best_x[0]   = cx
          @best_y[0]   = cy
          @best_h[0]   = ch
          @best_w[0]   = cw
          @best_p[0]   = cp
          @best_act[0] = ca
        else
          span = cur_idx - prev_idx
          if span > 0
            dh = RallyDrift.wrap_angle(ch - ph)
            s = 1
            while s <= span
              t = s.to_f / span.to_f
              di = prev_idx + s
              @best_x[di]   = px + (cx - px) * t
              @best_y[di]   = py + (cy - py) * t
              @best_h[di]   = RallyDrift.wrap_angle(ph + dh * t)
              @best_w[di]   = pw + (cw - pw) * t
              @best_p[di]   = pp_val + (cp - pp_val) * t
              @best_act[di] = s < span ? pact : ca
              s += 1
            end
          end
        end

        prev_idx = cur_idx
        px = cx
        py = cy
        ph = ch
        pw = cw
        pp_val = cp
        pact = ca
        k += 1
      end

      @best_len        = len
      @best_lap_frames = lap_f
      true
    end

    def rebuild_delta_lut
      i = 0
      while i < DELTA_LUT_SIZE
        @prog_time_lut[i] = -1.0
        i += 1
      end
      return if @best_len == 0

      max_bin = DELTA_LUT_SIZE - 1
      i = 0
      while i < @best_len
        p = @best_p[i]
        # 周回跨ぎの外れ値（スタート直後の 0.99、ゴール直前の 0.01）を除外
        if (i < 60 && p > 0.85) || (i > @best_len - 60 && p < 0.15)
          i += 1
          next
        end
        bin = (RallyDrift.clamp(p, 0.0, 1.0) * max_bin).round
        if @prog_time_lut[bin] < 0.0
          @prog_time_lut[bin] = i.to_f
        end
        i += 1
      end

      @prog_time_lut[0] = 0.0 if @prog_time_lut[0] < 0.0

      # 最初の既知ビンを探して未記入ビンを線形補間
      last_known = 0
      i = 1
      while i < DELTA_LUT_SIZE
        if @prog_time_lut[i] >= 0.0
          if i - last_known > 1
            v0 = @prog_time_lut[last_known]
            v1 = @prog_time_lut[i]
            span = (i - last_known).to_f
            j = last_known + 1
            while j < i
              @prog_time_lut[j] = v0 + (v1 - v0) * ((j - last_known).to_f / span)
              j += 1
            end
          end
          last_known = i
        end
        i += 1
      end

      if last_known < max_bin
        tail_v = @prog_time_lut[last_known]
        end_v  = @best_lap_frames ? @best_lap_frames.to_f : @best_len.to_f
        span   = (max_bin - last_known).to_f
        j = last_known + 1
        while j <= max_bin
          @prog_time_lut[j] = tail_v + (end_v - tail_v) * ((j - last_known).to_f / span)
          j += 1
        end
      end
    end

    def push_vertex(verts, x, y, r, g, b, a)
      verts << x.to_f
      verts << y.to_f
      verts << 0.0
      verts << 0.0
      verts << r.to_f
      verts << g.to_f
      verts << b.to_f
      verts << a.to_f
    end

    def push_quad(verts, indices, x0, y0, x1, y1, x2, y2, x3, y3, r, g, b, a)
      base = verts.length / 8
      push_vertex(verts, x0, y0, r, g, b, a)
      push_vertex(verts, x1, y1, r, g, b, a)
      push_vertex(verts, x2, y2, r, g, b, a)
      push_vertex(verts, x3, y3, r, g, b, a)
      indices << base << base + 1 << base + 2
      indices << base << base + 2 << base + 3
    end

    def rebuild_line_mesh(world_w, world_h)
      @line_mesh = nil
      return if @best_len < 2

      # 1. 表示用ポリライン点列の間引き（距離>=10px または操作変化点）
      pts_x = [@best_x[0]]
      pts_y = [@best_y[0]]
      pts_a = [@best_act[0]]
      last_x = @best_x[0]
      last_y = @best_y[0]
      last_a = @best_act[0]

      i = 1
      last_idx = @best_len - 1
      while i < @best_len
        cx = @best_x[i]
        cy = @best_y[i]
        ca = @best_act[i]
        dx = cx - last_x
        dy = cy - last_y
        if i == last_idx || ca != last_a || (dx * dx + dy * dy) >= 100.0
          pts_x << cx
          pts_y << cy
          pts_a << ca
          last_x = cx
          last_y = cy
          last_a = ca
        end
        i += 1
      end

      return if pts_x.length < 2

      bg_verts = []
      bg_idx   = []
      fg_verts = []
      fg_idx   = []

      # 2. 下地ダークリボン + 発色アクションリボン + サイドブレーキ投入ひし形マーカー
      m = pts_x.length
      i = 0
      prev_act = -1
      while i < m - 1
        x0 = pts_x[i]
        y0 = pts_y[i]
        x1 = pts_x[i + 1]
        y1 = pts_y[i + 1]
        dx = x1 - x0
        dy = y1 - y0
        len = Math.hypot(dx, dy)
        if len >= 0.5 && len <= 220.0
          nx = -dy / len
          ny =  dx / len
          act = pts_a[i]
          col = RallyDrift.action_color(act)

          bw = 6.5
          push_quad(
            bg_verts, bg_idx,
            x0 - nx * bw, y0 - ny * bw,
            x0 + nx * bw, y0 + ny * bw,
            x1 + nx * bw, y1 + ny * bw,
            x1 - nx * bw, y1 - ny * bw,
            14.0, 18.0, 24.0, 108.0
          )

          fw = (act == ACTION_BRAKE || act == ACTION_HANDBRAKE) ? 4.8 : 4.0
          push_quad(
            fg_verts, fg_idx,
            x0 - nx * fw, y0 - ny * fw,
            x0 + nx * fw, y0 + ny * fw,
            x1 + nx * fw, y1 + ny * fw,
            x1 - nx * fw, y1 - ny * fw,
            col[0], col[1], col[2], 215.0
          )

          if act == ACTION_HANDBRAKE && prev_act != ACTION_HANDBRAKE
            mr = 11.0
            push_quad(
              fg_verts, fg_idx,
              x0,      y0 - mr,
              x0 + mr, y0,
              x0,      y0 + mr,
              x0 - mr, y0,
              240.0, 130.0, 255.0, 240.0
            )
          end
          prev_act = act
        else
          prev_act = -1
        end
        i += 1
      end

      return if bg_verts.empty? && fg_verts.empty?

      # 下地を先に描くため頂点配列を連結
      verts   = bg_verts
      indices = bg_idx
      offset  = verts.length / 8
      i = 0
      while i < fg_verts.length
        verts << fg_verts[i]
        i += 1
      end
      i = 0
      while i < fg_idx.length
        indices << (fg_idx[i] + offset)
        i += 1
      end

      @line_mesh = Mesh.from_vertices(verts, indices, width: world_w, height: world_h)
    end
  end
end
