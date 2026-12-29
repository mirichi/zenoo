# frozen_string_literal: true

module RallyDrift
  class PaceNote
    def initialize(kind, dist, end_dist, direction, severity, label, surface, turn_deg)
      @kind      = kind      # :corner, :surface, :finish
      @dist      = dist.to_f
      @end_dist  = end_dist.to_f
      @direction = direction # :left, :right, :none
      @severity  = severity  # 1 (hairpin) .. 5 (fast)
      @label     = label
      @surface   = surface
      @turn_deg  = turn_deg.to_f
    end

    def kind; @kind; end
    def dist; @dist; end
    def end_dist; @end_dist; end
    def direction; @direction; end
    def severity; @severity; end
    def label; @label; end
    def surface; @surface; end
    def turn_deg; @turn_deg; end
  end

  class PaceNoteSystem
    LOOKAHEAD_DIST = 1100.0
    SURFACE_LOOK   = 800.0

    def initialize(course)
      @corner_notes   = []
      @surface_notes  = []
      @finish_note    = nil
      @primary_note   = nil
      @primary_dist   = 0.0
      @secondary_note = nil
      @secondary_dist = 0.0
      @surface_note   = nil
      @surface_dist   = 0.0

      build_notes(course)
    end

    def corner_notes; @corner_notes; end
    def surface_notes; @surface_notes; end
    def finish_note; @finish_note; end

    def primary_note; @primary_note; end
    def primary_dist; @primary_dist; end
    def secondary_note; @secondary_note; end
    def secondary_dist; @secondary_dist; end
    def surface_note; @surface_note; end
    def surface_dist; @surface_dist; end

    def update(cur_dist, course_len, is_circuit)
      @primary_note   = nil
      @primary_dist   = 0.0
      @secondary_note = nil
      @secondary_dist = 0.0
      @surface_note   = nil
      @surface_dist   = 0.0

      # 1. コーナー＋ゴール候補を距離順に2件まで取得
      n = @corner_notes.length
      i = 0
      while i < n
        note = @corner_notes[i]
        d_start = ahead_dist(cur_dist, note.dist, course_len, is_circuit)
        d_end   = ahead_dist(cur_dist, note.end_dist, course_len, is_circuit)
        in_corner = (note.dist <= cur_dist && cur_dist <= note.end_dist)
        if in_corner || (d_start >= 0.0 && d_start <= LOOKAHEAD_DIST)
          disp_d = in_corner ? 0.0 : d_start
          if @primary_note.nil?
            @primary_note = note
            @primary_dist = disp_d
          elsif @secondary_note.nil? && d_end > 0.0
            @secondary_note = note
            @secondary_dist = disp_d
            break
          end
        end
        i += 1
      end

      # サーキットで周回跨ぎになった場合、先頭側のノートも補完
      if is_circuit && @secondary_note.nil? && n > 0
        i = 0
        while i < n
          note = @corner_notes[i]
          if !note.equal?(@primary_note)
            d_start = ahead_dist(cur_dist, note.dist, course_len, true)
            if d_start >= 0.0 && d_start <= LOOKAHEAD_DIST
              if @primary_note.nil?
                @primary_note = note
                @primary_dist = d_start
              elsif d_start >= @primary_dist
                @secondary_note = note
                @secondary_dist = d_start
                break
              end
            end
          end
          i += 1
        end
      end

      # ステージモードでゴールが近ければ優先表示または次予告に挿入
      if @finish_note
        fd = @finish_note.dist - cur_dist
        if fd >= -40.0 && fd <= LOOKAHEAD_DIST
          disp_fd = fd < 0.0 ? 0.0 : fd
          if @primary_note.nil? || disp_fd <= @primary_dist + 40.0
            if @primary_note && disp_fd > @primary_dist
              @secondary_note = @finish_note
              @secondary_dist = disp_fd
            else
              @secondary_note = @primary_note
              @secondary_dist = @primary_dist
              @primary_note   = @finish_note
              @primary_dist   = disp_fd
            end
          elsif @secondary_note.nil? || disp_fd < @secondary_dist
            @secondary_note = @finish_note
            @secondary_dist = disp_fd
          end
        end
      end

      # 2. 直近の路面変化ノート
      sn = @surface_notes.length
      best_sd = SURFACE_LOOK + 1.0
      j = 0
      while j < sn
        snote = @surface_notes[j]
        sd = ahead_dist(cur_dist, snote.dist, course_len, is_circuit)
        if sd >= 0.0 && sd <= SURFACE_LOOK && sd < best_sd
          best_sd       = sd
          @surface_note = snote
          @surface_dist = sd
        end
        j += 1
      end
    end

    private

    def ahead_dist(cur_dist, target_dist, course_len, is_circuit)
      d = target_dist - cur_dist
      if is_circuit && d < -course_len * 0.5
        d += course_len
      end
      d
    end

    def build_notes(course)
      samples = course.samples
      n = samples.length
      return if n < 4

      # 1. コーナー抽出
      curv_th = 0.075
      start_i = course.stage? ? course.start_idx : 0
      end_i   = course.stage? ? course.finish_idx : (n - 1)

      i = start_i
      while i <= end_i
        c = samples[i].curvature
        if c.abs >= curv_th
          sign = c > 0.0 ? 1.0 : -1.0
          grp_start = i
          grp_end   = i
          peak_c    = c.abs
          sum_c     = 0.0
          gap       = 0

          j = i
          while j <= end_i
            cj = samples[j].curvature
            if cj * sign >= curv_th * 0.55
              grp_end = j
              gap = 0
              peak_c = cj.abs if cj.abs > peak_c
              sum_c += cj.abs
            else
              gap += 1
              break if gap > 2
            end
            j += 1
          end

          # 各サンプルの curvature は前後2サンプル(計4区間)の角度差なので 4.0 で割って積算
          turn_deg = (sum_c * 0.25) * RAD2DEG
          if turn_deg >= 18.0 || peak_c >= 0.28
            sev, lbl = classify_corner(turn_deg, peak_c)
            dir = sign > 0.0 ? :right : :left
            @corner_notes << PaceNote.new(
              :corner,
              samples[grp_start].dist,
              samples[grp_end].dist,
              dir, sev, lbl,
              samples[grp_start].surface,
              turn_deg
            )
          end
          i = grp_end + 1
        else
          i += 1
        end
      end

      # 2. 路面変化ノート抽出
      s_start = course.stage? ? 1 : 0
      i = s_start
      while i < n
        prev_s = course.stage? ? samples[i - 1] : samples[(i - 1) % n]
        cur_s  = samples[i]
        if prev_s.surface != cur_s.surface
          vis = SURFACE_VISUALS[cur_s.surface]
          @surface_notes << PaceNote.new(
            :surface,
            cur_s.dist, cur_s.dist,
            :none, 0, vis[:label],
            cur_s.surface, 0.0
          )
        end
        i += 1
      end

      # 3. ゴールノート（A-to-B ステージのみ）
      if course.stage?
        f_dist = samples[course.finish_idx].dist
        @finish_note = PaceNote.new(:finish, f_dist, f_dist, :none, 0, "FINISH", samples[course.finish_idx].surface, 0.0)
      end
    end

    def classify_corner(turn_deg, peak_curv)
      if peak_curv >= 0.56 && turn_deg >= 120.0
        [1, "HAIRPIN"]
      elsif peak_curv >= 0.54
        [2, "2"]
      elsif peak_curv >= 0.42
        [3, turn_deg >= 115.0 ? "3 LONG" : "3"]
      elsif peak_curv >= 0.28
        [4, turn_deg >= 115.0 ? "4 LONG" : "4"]
      else
        [5, turn_deg >= 115.0 ? "5 LONG" : "5"]
      end
    end
  end
end
