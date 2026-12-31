# frozen_string_literal: true

module RallyDrift
  class CpuProfile
    def initialize(
      name, body_color, stripe_color, wing_color,
      pace, lookahead_base, lookahead_spd,
      counter_kp, counter_kd, lane_bias, drift_handbrake
    )
      @name            = name
      @body_color      = body_color
      @stripe_color    = stripe_color
      @wing_color      = wing_color
      @pace            = pace.to_f
      @lookahead_base  = lookahead_base.to_f
      @lookahead_spd   = lookahead_spd.to_f
      @counter_kp      = counter_kp.to_f
      @counter_kd      = counter_kd.to_f
      @lane_bias       = lane_bias.to_f
      @drift_handbrake = drift_handbrake ? true : false
    end

    def name; @name; end
    def body_color; @body_color; end
    def stripe_color; @stripe_color; end
    def wing_color; @wing_color; end
    def pace; @pace; end
    def lookahead_base; @lookahead_base; end
    def lookahead_spd; @lookahead_spd; end
    def counter_kp; @counter_kp; end
    def counter_kd; @counter_kd; end
    def lane_bias; @lane_bias; end
    def drift_handbrake; @drift_handbrake; end
  end

  CPU_PROFILES = [
    CpuProfile.new(
      "ACE",
      [224, 44, 50], [248, 248, 250], [248, 248, 250],
      1.04, 78.0, 0.22, 1.15, 0.20, 0.0, false
    ),
    CpuProfile.new(
      "DRIFTER",
      [242, 132, 28], [28, 30, 36], [28, 30, 36],
      0.95, 75.0, 0.21, 1.06, 0.18, -0.04, true
    ),
    CpuProfile.new(
      "ROOKIE",
      [92, 206, 74], [245, 248, 238], [245, 248, 238],
      0.83, 86.0, 0.24, 1.08, 0.18, 0.06, false
    )
  ].freeze

  class CpuRacer
    def initialize(profile, course, grid_slot)
      @profile        = profile
      @cpu_config     = TuningConfig.new
      @cpu_config.apply_car_type(1) # 常に標準 RALLY 物理を基準に公平なペースで走行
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
      @race_total_laps = nil
      @stage_finished = false
      @race_finished  = false
      @finish_frames  = nil
      reset_to_grid(course, grid_slot)
    end

    def profile; @profile; end
    def car; @car; end
    def lap_count; @lap_count; end
    def next_sector; @next_sector; end
    def total_progress; @total_progress; end
    def max_slip_seen; @max_slip_seen; end
    def stage_finished?; @stage_finished; end
    def race_finished?; @race_finished; end
    def finish_frames; @finish_frames; end

    # 2x2 スタッガードグリッド配置（slot 0: 前列左, 1: 前列右, 2: 後列右）
    def reset_to_grid(course, grid_slot, race_total_laps: nil, car_type_index: 1)
      @cpu_config.apply_car_type(car_type_index)
      s = course.samples[course.start_idx]
      case grid_slot
      when 0
        along = 68.0
        lat   = -28.0
      when 1
        along = 52.0
        lat   = 28.0
      else
        along = 0.0
        lat   = 28.0
      end
      gx = s.x + s.tx * along + s.nx * lat
      gy = s.y + s.ty * along + s.ny * lat
      gh = Math.atan2(s.ty, s.tx)
      @car.reset(gx, gy, gh, clear_skids: true)
      @car.sync_track(course)
      @lap_count       = 1
      @next_sector     = 1
      @total_progress  = 0.0
      @avoid_offset    = 0.0
      @stuck_timer     = 0
      @reverse_timer   = 0
      @hb_timer        = 0
      @max_slip_seen   = 0.0
      @race_total_laps = race_total_laps
      @stage_finished  = false
      @race_finished   = false
      @finish_frames   = nil
    end

    def update(course, _config, all_cars)
      samples  = course.samples
      n        = samples.length
      cur_idx  = @car.track_seg_idx
      cur_idx  = 0 if cur_idx < 0 || cur_idx >= n
      is_stage = course.stage?
      cfg      = @cpu_config

      # レース完走済み / ステージゴール済みなら減速停車
      if @race_finished || (is_stage && @stage_finished)
        @car.step_with_input(course, cfg, Math.cos(@car.heading), Math.sin(@car.heading), 0.0, @car.speed > 20.0 ? 0.78 : 0.0, false)
        return
      end

      # 1. スタック検知・バック復帰
      if @reverse_timer > 0
        @reverse_timer -= 1
        tgt_i = is_stage ? (cur_idx + 3 < n ? cur_idx + 3 : n - 1) : ((cur_idx + 3) % n)
        cs = samples[tgt_i]
        rev_ang = Math.atan2(cs.race_y - @car.y, cs.race_x - @car.x)
        @car.step_with_input(course, cfg, Math.cos(rev_ang), Math.sin(rev_ang), 0.0, 0.85, false)
        update_lap_progress(course)
        return
      end

      if @car.speed < 28.0
        @stuck_timer += 1
        if @stuck_timer >= 60
          @stuck_timer   = 0
          @reverse_timer = 28
          return
        end
      else
        @stuck_timer = 0
      end

      # 2. 現在位置クエリ & シャープな先読みサンプル取得
      q = course.query_position(@car.x, @car.y, cur_idx)
      cur_idx = q.seg_idx
      nc_i = is_stage ? (cur_idx + 2 < n ? cur_idx + 2 : n - 1) : ((cur_idx + 2) % n)
      near_curv = samples[nc_i].curvature.abs
      if @car.surface == :offroad
        look_dist = 95.0
      else
        raw_look  = RallyDrift.clamp(@profile.lookahead_base + @car.speed * @profile.lookahead_spd, 68.0, 230.0)
        look_dist = raw_look / (1.0 + near_curv * 0.9)
        look_dist = 68.0 if look_dist < 68.0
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
          if fwd > 12.0 && fwd < 120.0 && lat.abs < 40.0
            desired_avoid = lat >= 0.0 ? -28.0 : 28.0
            break
          end
        end
        i += 1
      end
      @avoid_offset = RallyDrift.lerp(@avoid_offset, desired_avoid, 0.16)

      # 最適化レーシングライン追従（オフロード時は中央へ即復帰）
      if @car.surface == :offroad
        tx = ts.x
        ty = ts.y
      else
        base_x = ts.race_x + ts.nx * (@profile.lane_bias * ts.half_width + @avoid_offset)
        base_y = ts.race_y + ts.ny * (@profile.lane_bias * ts.half_width + @avoid_offset)
        # 目標点がコース端から 18px 以上外へ出ないようにクランプ
        off = (base_x - ts.x) * ts.nx + (base_y - ts.y) * ts.ny
        max_off = ts.half_width - 18.0
        max_off = 12.0 if max_off < 12.0
        if off > max_off
          base_x -= ts.nx * (off - max_off)
          base_y -= ts.ny * (off - max_off)
        elsif off < -max_off
          base_x -= ts.nx * (off + max_off)
          base_y -= ts.ny * (off + max_off)
        end
        # 路肩ギリギリを走行中は内側へ引き戻す安全バイアス
        if q.abs_dist > q.half_width * 0.86
          pull = q.signed_dist >= 0.0 ? -18.0 : 18.0
          base_x += ts.nx * pull
          base_y += ts.ny * pull
        end
        tx = base_x
        ty = base_y
      end

      # 4. 事前計算レーシングライン速度包絡線によるギリギリ減速 & 脱出全開
      target_spd = compute_target_speed(samples, cur_idx, is_stage)
      throttle   = 0.0
      brake      = 0.0
      handbrake  = false

      if @car.speed > target_spd + 22.0
        brake    = RallyDrift.clamp((@car.speed - target_spd) / 95.0, 0.25, 1.0)
        throttle = 0.0
      elsif @car.speed > target_spd + 4.0
        throttle = 0.55
      else
        throttle = 1.0
      end

      # コース外はやや加速を抑えて確実に復帰
      throttle = 0.72 if @car.surface == :offroad && throttle > 0.72

      # スリップ制御：中スリップ（~28度）まではフル加速でドリフト脱出、大スリップ時はスピン・壁衝突を防止
      s_abs = @car.slip_angle.abs
      if s_abs > 0.65
        throttle *= 0.20
      elsif s_abs > 0.48
        slip_cut = RallyDrift.clamp(1.0 - (s_abs - 0.48) * 2.2, 0.35, 1.0)
        throttle *= slip_cut
      end

      # DRIFTER の個性: タイトコーナー進入時のみ短くサイドブレーキを引いて派手に振る
      if @hb_timer > 0
        @hb_timer -= 1
        handbrake = true
      elsif @profile.drift_handbrake && near_curv > 0.50 && @car.speed > 320.0 && @car.speed < 440.0 && @car.drift_amount < 0.20 && q.abs_dist < q.half_width * 0.42
        @hb_timer = 2
        handbrake = true
      end

      # 5. スティック方向 + スリップ角/ヨー角速度 PD カウンター補正（Wild はオーバーステア強めなので追加補正）
      kp_bonus  = @cpu_config.preset_name == :wild ? 0.16 : 0.0
      aim_ang   = Math.atan2(ty - @car.y, tx - @car.x)
      corr      = RallyDrift.clamp((@car.slip_angle * (@profile.counter_kp + kp_bonus) + @car.yaw_rate * @profile.counter_kd) * @car.drift_amount, -1.0, 1.0)
      stick_ang = RallyDrift.wrap_angle(aim_ang - corr)

      @car.step_with_input(course, cfg, Math.cos(stick_ang), Math.sin(stick_ang), throttle, brake, handbrake)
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
        acc += Math.hypot(cur.race_x - prev.race_x, cur.race_y - prev.race_y)
        prev = cur
        idx = nxt_idx
      end
      prev
    end

    def compute_target_speed(samples, start_idx, is_stage)
      n = samples.length
      best_spd = 9999.0
      k = 1
      while k <= 5
        idx = is_stage ? (start_idx + k) : ((start_idx + k) % n)
        break if is_stage && idx >= n
        v = samples[idx].race_speed
        best_spd = v if v < best_spd
        k += 1
      end
      best_spd = samples[start_idx].race_speed if best_spd > 9000.0
      # 直線域は選択車種の最高速を活かし、コーナー域は車種別の横グリップ特性を反映
      is_straight = best_spd >= 760.0
      car_mul = if @cpu_config.preset_name == :wild
                  if is_straight
                    1.08
                  elsif @car.surface == :snow || @car.surface == :mud
                    0.82
                  elsif @car.surface == :gravel || @car.surface == :wet
                    0.88
                  else
                    0.92
                  end
                else
                  1.0
                end
      surf_cap = (@car.surface == :snow || @car.surface == :mud) ? 0.90 : 1.0
      best_spd * @profile.pace * surf_cap * car_mul
    end

    def update_lap_progress(course)
      p = @car.track_progress
      if course.stage?
        if p >= course.finish_progress && !@stage_finished
          @stage_finished = true
          if @race_total_laps
            @race_finished = true
            @finish_frames = course.race_total_frames
          end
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
          if @race_total_laps && @lap_count >= @race_total_laps
            @race_finished = true
            @finish_frames = course.race_total_frames
            @total_progress = @race_total_laps.to_f + p
            return
          end
          @lap_count += 1
          @next_sector = 1
        end
        @total_progress = (@lap_count - 1).to_f + p
      end
    end
  end
end
