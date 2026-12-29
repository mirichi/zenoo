# frozen_string_literal: true

module RallyDrift
  class CpuProfile
    def initialize(
      name, body_color, stripe_color, wing_color,
      pace, lookahead_base, lookahead_spd, brake_sensitivity,
      counter_kp, counter_kd, apex_bias, lane_pref, drift_handbrake
    )
      @name              = name
      @body_color        = body_color
      @stripe_color      = stripe_color
      @wing_color        = wing_color
      @pace              = pace.to_f
      @lookahead_base    = lookahead_base.to_f
      @lookahead_spd     = lookahead_spd.to_f
      @brake_sensitivity = brake_sensitivity.to_f
      @counter_kp        = counter_kp.to_f
      @counter_kd        = counter_kd.to_f
      @apex_bias         = apex_bias.to_f
      @lane_pref         = lane_pref.to_f
      @drift_handbrake   = drift_handbrake ? true : false
    end

    def name; @name; end
    def body_color; @body_color; end
    def stripe_color; @stripe_color; end
    def wing_color; @wing_color; end
    def pace; @pace; end
    def lookahead_base; @lookahead_base; end
    def lookahead_spd; @lookahead_spd; end
    def brake_sensitivity; @brake_sensitivity; end
    def counter_kp; @counter_kp; end
    def counter_kd; @counter_kd; end
    def apex_bias; @apex_bias; end
    def lane_pref; @lane_pref; end
    def drift_handbrake; @drift_handbrake; end
  end

  CPU_PROFILES = [
    CpuProfile.new(
      "ACE",
      [215, 42, 48], [248, 248, 250], [248, 248, 250],
      1.00, 100.0, 0.34, 1.02, 0.88, 0.16, 0.58, 0.0, false
    ),
    CpuProfile.new(
      "DRIFTER",
      [238, 126, 26], [30, 32, 38], [30, 32, 38],
      0.94, 92.0, 0.30, 0.90, 0.56, 0.10, 0.42, -0.14, true
    ),
    CpuProfile.new(
      "ROOKIE",
      [54, 178, 78], [242, 246, 232], [242, 246, 232],
      0.85, 112.0, 0.38, 1.24, 0.82, 0.14, 0.28, 0.16, false
    )
  ].freeze

  class CpuRacer
    def initialize(profile, course, grid_slot)
      @profile        = profile
      sx, sy, sh      = course.start_pose
      @car            = Car.new(sx, sy, sh, is_player: false)
      @lap_count      = 1
      @next_sector    = 1
      @total_progress = 0.0
      @avoid_offset   = 0.0
      @stuck_timer    = 0
      @reverse_timer  = 0
      @hb_timer       = 0
      @max_slip_seen  = 0.0
      @stage_finished = false
      reset_to_grid(course, grid_slot)
    end

    def profile; @profile; end
    def car; @car; end
    def lap_count; @lap_count; end
    def next_sector; @next_sector; end
    def total_progress; @total_progress; end
    def max_slip_seen; @max_slip_seen; end
    def stage_finished?; @stage_finished; end

    # 2x2 スタッガードグリッド配置（slot 0: 前列左, 1: 前列右, 2: 後列右）
    def reset_to_grid(course, grid_slot)
      s = course.samples[course.start_idx]
      case grid_slot
      when 0
        along = 68.0
        lat   = -36.0
      when 1
        along = 52.0
        lat   = 36.0
      else
        along = 0.0
        lat   = 36.0
      end
      gx = s.x + s.tx * along + s.nx * lat
      gy = s.y + s.ty * along + s.ny * lat
      gh = Math.atan2(s.ty, s.tx)
      @car.reset(gx, gy, gh, clear_skids: true)
      q = course.query_position(gx, gy, course.start_idx)
      @car.step_with_input(course, TuningConfig.new, 0.0, 0.0, 0.0, 0.0, false) if q.nil?
      @lap_count      = 1
      @next_sector    = 1
      @total_progress = 0.0
      @avoid_offset   = 0.0
      @stuck_timer    = 0
      @reverse_timer  = 0
      @hb_timer       = 0
      @max_slip_seen  = 0.0
      @stage_finished = false
    end

    def update(course, config, all_cars)
      samples  = course.samples
      n        = samples.length
      cur_idx  = @car.track_seg_idx
      is_stage = course.stage?

      # A-to-B ゴール済みならランオフ内で減速停止
      if is_stage && @stage_finished
        @car.step_with_input(course, config, Math.cos(@car.heading), Math.sin(@car.heading), 0.0, @car.speed > 20.0 ? 0.75 : 0.0, false)
        @total_progress = @car.track_progress
        return
      end

      # 1. スタック検知・バック復帰
      if @reverse_timer > 0
        @reverse_timer -= 1
        tgt_i = is_stage ? (cur_idx + 3 < n ? cur_idx + 3 : n - 1) : ((cur_idx + 3) % n)
        cs = samples[tgt_i]
        rev_ang = Math.atan2(cs.y - @car.y, cs.x - @car.x)
        @car.step_with_input(course, config, Math.cos(rev_ang), Math.sin(rev_ang), 0.0, 0.85, false)
        update_lap_progress(course)
        return
      end

      if @car.speed < 30.0
        @stuck_timer += 1
        if @stuck_timer >= 75
          @stuck_timer   = 0
          @reverse_timer = 35
          return
        end
      else
        @stuck_timer = 0
      end

      # 2. 現在位置クエリ & Pure Pursuit 先読み目標サンプル取得
      q = course.query_position(@car.x, @car.y, cur_idx)
      nc_i = is_stage ? (cur_idx + 2 < n ? cur_idx + 2 : n - 1) : ((cur_idx + 2) % n)
      near_curv = samples[nc_i].curvature.abs
      if @car.surface == :offroad
        look_dist = 110.0
      else
        raw_look = RallyDrift.clamp(@profile.lookahead_base + @car.speed * @profile.lookahead_spd, 95.0, 360.0)
        look_dist = raw_look / (1.0 + near_curv * 1.4)
        look_dist = 95.0 if look_dist < 95.0
      end
      ts = sample_ahead(samples, cur_idx, look_dist, is_stage)

      # 3. 追い抜き・回避用の横オフセット計算
      desired_avoid = 0.0
      cos_h = Math.cos(@car.heading)
      sin_h = Math.sin(@car.heading)
      rx = -sin_h
      ry =  cos_h

      i = 0
      while i < all_cars.length
        other = all_cars[i]
        if !other.equal?(@car)
          dx = other.x - @car.x
          dy = other.y - @car.y
          fwd = dx * cos_h + dy * sin_h
          lat = dx * rx + dy * ry
          if fwd > 15.0 && fwd < 145.0 && lat.abs < 46.0
            desired_avoid = lat >= 0.0 ? -0.45 : 0.45
            break
          end
        end
        i += 1
      end
      @avoid_offset = RallyDrift.lerp(@avoid_offset, desired_avoid, 0.12)

      # コース外・路肩ぎりぎりのセーフティ（中央方向へ強く引き戻す）
      if @car.surface == :offroad
        lane_ratio = 0.0
      elsif q.abs_dist > q.half_width * 0.72
        center_pull = q.signed_dist >= 0.0 ? -0.35 : 0.35
        lane_ratio = RallyDrift.clamp(center_pull, -0.55, 0.55)
      else
        apex = RallyDrift.clamp(ts.curvature * 2.4, -1.0, 1.0)
        lane_ratio = RallyDrift.clamp(@profile.lane_pref + @profile.apex_bias * apex + @avoid_offset, -0.68, 0.68)
      end

      lane = lane_ratio * ts.half_width
      tx = ts.x + ts.nx * lane
      ty = ts.y + ts.ny * lane

      # 4. 物理ブレーキ包絡線による目標速度・アクセル/ブレーキ算出
      scan_dist  = RallyDrift.clamp(220.0 + @car.speed * 0.85, 220.0, 780.0)
      base_max   = config.max_speed * @profile.pace
      target_spd = compute_target_speed(samples, cur_idx, scan_dist, base_max, config.max_speed, is_stage)

      throttle  = 0.0
      brake     = 0.0
      handbrake = false

      if @car.speed > target_spd + 18.0
        brake    = RallyDrift.clamp((@car.speed - target_spd) / 110.0, 0.25, 1.0)
        throttle = 0.0
      elsif @car.speed > target_spd - 10.0
        throttle = 0.35
      else
        throttle = RallyDrift.clamp(0.82 + 0.18 * @profile.pace, 0.72, 1.0)
      end

      # コース外にいる間は加速を抑えて確実に復帰
      throttle = 0.65 if @car.surface == :offroad && throttle > 0.65

      # 深いスリップ時はアクセルを落として膨らみ・巻き込みすぎを防ぐ
      if @car.slip_angle.abs > 0.44
        slip_cut = RallyDrift.clamp(1.0 - (@car.slip_angle.abs - 0.44) * 1.5, 0.20, 1.0)
        throttle *= slip_cut
      end

      # DRIFTER の個性: 安全な中速タイトコーナー進入時のみ短くサイドブレーキを引く
      if @hb_timer > 0
        @hb_timer -= 1
        handbrake = true
      elsif @profile.drift_handbrake && near_curv > 0.28 && @car.speed > 260.0 && @car.speed < 430.0 && @car.drift_amount < 0.30 && q.abs_dist < q.half_width * 0.55
        @hb_timer = 5
        handbrake = true
      end

      # 5. スティック方向 + スリップ角/ヨー角速度 PD カウンター補正
      aim_ang = Math.atan2(ty - @car.y, tx - @car.x)
      corr = RallyDrift.clamp((@car.slip_angle * @profile.counter_kp + @car.yaw_rate * @profile.counter_kd) * @car.drift_amount, -0.95, 0.95)
      stick_ang = RallyDrift.wrap_angle(aim_ang - corr)

      @car.step_with_input(course, config, Math.cos(stick_ang), Math.sin(stick_ang), throttle, brake, handbrake)
      s_abs = @car.slip_angle_deg.abs
      @max_slip_seen = s_abs if s_abs > @max_slip_seen
      update_lap_progress(course)
    end

    private

    def sample_ahead(samples, start_idx, dist, is_stage)
      n = samples.length
      acc = 0.0
      idx = start_idx
      prev = samples[idx]
      while acc < dist
        if is_stage
          nxt_idx = idx + 1
          break if nxt_idx >= n
        else
          nxt_idx = (idx + 1) % n
        end
        cur = samples[nxt_idx]
        acc += Math.hypot(cur.x - prev.x, cur.y - prev.y)
        prev = cur
        idx = nxt_idx
      end
      prev
    end

    def compute_target_speed(samples, start_idx, dist, base_max, ref_max_speed, is_stage)
      n = samples.length
      acc = 0.0
      idx = start_idx
      prev = samples[idx]
      brake_decel = ref_max_speed * 1.12 * @profile.brake_sensitivity
      best_safe = base_max

      while acc < dist
        if is_stage
          nxt_idx = idx + 1
          break if nxt_idx >= n
        else
          nxt_idx = (idx + 1) % n
        end
        cur = samples[nxt_idx]
        acc += Math.hypot(cur.x - prev.x, cur.y - prev.y)
        c_abs = cur.curvature.abs
        surf_mul = case cur.surface
                   when :wet    then 0.88
                   when :gravel then 0.80
                   when :mud    then 0.72
                   when :snow   then 0.70
                   else              1.00
                   end
        corner_spd = (660.0 * surf_mul * @profile.pace) / (1.0 + c_abs * 3.3 * @profile.brake_sensitivity)
        corner_spd = RallyDrift.clamp(corner_spd, 200.0 * @profile.pace, base_max)
        avail_dist = acc - 50.0
        avail_dist = 0.0 if avail_dist < 0.0
        safe_now = Math.sqrt(corner_spd * corner_spd + 2.0 * brake_decel * avail_dist)
        best_safe = safe_now if safe_now < best_safe
        prev = cur
        idx = nxt_idx
      end
      best_safe
    end

    def update_lap_progress(course)
      p = @car.track_progress
      if course.stage?
        if p >= course.finish_progress
          @stage_finished = true
        end
        @total_progress = p
      else
        if @next_sector == 1 && p >= 0.25 && p < 0.50
          @next_sector = 2
        elsif @next_sector == 2 && p >= 0.50 && p < 0.75
          @next_sector = 3
        elsif @next_sector == 3 && p >= 0.75
          @next_sector = 4
        elsif @next_sector == 4 && p < 0.15
          @lap_count += 1
          @next_sector = 1
        end
        @total_progress = (@lap_count - 1).to_f + p
      end
    end
  end
end
