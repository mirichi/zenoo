# frozen_string_literal: true

module SuncoastRun
  # 簡易スモーク・砂煙パーティクル
  class SmokeParticle
    def active; @active; end
    def active=(v); @active = v; end
    def x; @x; end
    def x=(v); @x = v; end
    def y; @y; end
    def y=(v); @y = v; end
    def vx; @vx; end
    def vx=(v); @vx = v; end
    def vy; @vy; end
    def vy=(v); @vy = v; end
    def age; @age; end
    def age=(v); @age = v; end
    def max_age; @max_age; end
    def max_age=(v); @max_age = v; end
    def size; @size; end
    def size=(v); @size = v; end
    def tint; @tint; end
    def tint=(v); @tint = v; end

    def initialize
      @active = false
      @x = 0.0
      @y = 0.0
      @vx = 0.0
      @vy = 0.0
      @age = 0.0
      @max_age = 0.4
      @size = 18.0
      @tint = [245, 245, 242]
    end
  end

  # レース物理・ゲーム進行・ステージ遷移・補間パレット管理
  class GameState
    def mode; @mode; end
    def course; @course; end
    def stage_id; @stage_id; end
    def route_history; @route_history; end
    def z; @z; end
    def player_x; @player_x; end
    def speed; @speed; end
    def kmh; (@speed * KMH_PER_WORLD).round; end
    def speed_norm; @speed / MAX_SPEED_HI; end
    def gear; @gear; end
    def auto_gear; @auto_gear; end
    def rpm_norm; @rpm_norm; end
    def steer_visual; @steer_visual; end
    def drift_amount; @drift_amount; end
    def offroad_amount; @offroad_amount; end
    def braking; @braking; end
    def bounce_y; @bounce_y; end
    def sky_scroll; @sky_scroll; end
    def time_left; @time_left; end
    def elapsed_time; @elapsed_time; end
    def score; @score; end
    def best_score; @best_score; end
    def distance_km; @distance_km; end
    def traffic; @traffic; end
    def particles; @particles; end
    def countdown_timer; @countdown_timer; end
    def countdown_step; @countdown_step; end
    def notice_text; @notice_text; end
    def notice_sub; @notice_sub; end
    def notice_timer; @notice_timer; end
    def notice_color; @notice_color; end
    def hit_flash; @hit_flash; end
    def shake_amount; @shake_amount; end
    def frame; @frame; end
    def palette; @cur_palette; end
    def player_screen_x; @player_screen_x; end
    def player_screen_y; @player_screen_y; end
    def near_miss_count; @near_miss_count; end
    def checkpoint_times; @checkpoint_times; end
    def prev_fork_side; @prev_fork_side; end

    MAX_PARTICLES = 48

    def initialize(audio)
      @audio = audio
      @course = CourseData.new
      @auto_gear = true
      @best_score = 0
      @frame = 0

      @particles = Array.new(MAX_PARTICLES) { SmokeParticle.new }
      @particle_cursor = 0
      @rng = Random.new(202608)

      @from_palette = clone_palette(STAGES[0])
      @to_palette   = clone_palette(STAGES[0])
      @cur_palette  = clone_palette(STAGES[0])
      @palette_t    = 1.0

      reset_to_title
    end

    def reset_to_title
      @mode = :title
      init_run_variables
      @z = 22.0 * SEG_LEN
      @speed = 11800.0
      @gear = 2
      @audio.stop_loops
    end

    def start_countdown
      init_run_variables
      @mode = :countdown
      @countdown_timer = 3.2
      @countdown_step = 4
      @z = 4.0 * SEG_LEN
      @speed = 0.0
      @gear = 1
      @audio.play_bgm(@audio.bgm_index)
    end

    def toggle_transmission
      @auto_gear = !@auto_gear
      @audio.play_select
      show_notice(@auto_gear ? "AUTOMATIC (AT)" : "MANUAL 2-SPEED (MT)",
                  @auto_gear ? "EASY CRUISE" : "SHIFT WITH [SHIFT] OR [X]",
                  [255, 224, 110], 1.5)
    end

    def update
      @frame += 1

      # グローバル操作 (BGM選択 1-3, M ミュート, T ギア切替)
      @audio.select_bgm(0) if Zenoo::Input.key_push?(:"1") || Zenoo::Input.key_push?(:kp_1)
      @audio.select_bgm(1) if Zenoo::Input.key_push?(:"2") || Zenoo::Input.key_push?(:kp_2)
      @audio.select_bgm(2) if Zenoo::Input.key_push?(:"3") || Zenoo::Input.key_push?(:kp_3)
      @audio.toggle_mute   if Zenoo::Input.key_push?(:m)

      if @mode == :title
        update_title
      elsif @mode == :countdown
        update_countdown
      elsif @mode == :racing
        update_racing
      elsif @mode == :goal || @mode == :time_over
        update_ending
      end

      update_palette_blend
      update_particles
      @hit_flash = [@hit_flash - DT * 2.5, 0.0].max
      @shake_amount = [@shake_amount - DT * 28.0, 0.0].max
      @notice_timer = [@notice_timer - DT, 0.0].max
    end

    def current_stage
      STAGES[@stage_id]
    end

    def current_chosen_side
      (@player_x < 0.0) ? -1.0 : 1.0
    end

    # スクリーンショット検証用プリセット配置 (Spinel AOT 安全)
    def setup_capture_scene(scene_idx)
      if scene_idx == 1
        start_countdown
        @mode = :racing
        @z = 325.0 * SEG_LEN
        @player_x = -0.35
        @speed = 15200.0
        @gear = 2
        @rpm_norm = 0.88
        @steer_visual = -0.3
      elsif scene_idx == 2
        @z = 372.0 * SEG_LEN
        @player_x = -1.15
        @steer_visual = -0.5
      elsif scene_idx == 3
        transition_to_stage(1, -1.0, extend_time: true)
        @z = 6.0 * SEG_LEN
        @player_x = 0.0
        @steer_visual = 0.0
      elsif scene_idx == 4
        transition_to_stage(2, 1.0, extend_time: true)
        @palette_t = 1.0
        lerp_palette(@cur_palette, STAGES[2], STAGES[2], 1.0)
        @z = 150.0 * SEG_LEN
        @player_x = 0.15
      elsif scene_idx == 5
        transition_to_stage(5, 1.0, extend_time: true)
        @palette_t = 1.0
        lerp_palette(@cur_palette, STAGES[5], STAGES[5], 1.0)
        @z = 160.0 * SEG_LEN
        @player_x = 0.0
        @braking = true
      end
    end

    private

    def init_run_variables
      @stage_id = 0
      @route_history = [0]
      @prev_fork_side = 0.0
      @z = 0.0
      @player_x = 0.0
      @speed = 0.0
      @gear = 1
      @rpm_norm = 0.12
      @steer_visual = 0.0
      @drift_amount = 0.0
      @offroad_amount = 0.0
      @braking = false
      @bounce_y = 0.0
      @sky_scroll = 0.0
      @time_left = INITIAL_TIME
      @elapsed_time = 0.0
      @stage_lap_time = 0.0
      @score = 0
      @distance_km = 0.0
      @near_miss_count = 0
      @checkpoint_times = []
      @hit_invuln = 0.0
      @hit_flash = 0.0
      @shake_amount = 0.0
      @notice_text = ""
      @notice_sub = ""
      @notice_timer = 0.0
      @notice_color = [255, 255, 255]
      @player_screen_x = SCREEN_W * 0.5
      @player_screen_y = SCREEN_H - 96.0
      @traffic = @course.spawn_traffic_for_stage(0)

      @from_palette = clone_palette(STAGES[0])
      @to_palette   = clone_palette(STAGES[0])
      @cur_palette  = clone_palette(STAGES[0])
      @palette_t    = 1.0
    end

    def update_title
      # オートデモ走行
      if Zenoo::Input.key_push?(:g)
        toggle_transmission
      end
      if Zenoo::Input.key_push?(:space) || Zenoo::Input.key_push?(:enter) || Zenoo::Input.key_push?(:kp_enter)
        @audio.play_select
        start_countdown
        return
      end

      seg = find_segment(@z)
      target_x = (seg.split > 0.05) ? -seg.split : 0.0
      @player_x += (target_x - @player_x) * 0.04
      @speed = 12200.0 + Math.sin(@frame * 0.02) * 1200.0
      @rpm_norm = 0.68
      @steer_visual = clamp_f(seg.curve * 0.45, -1.5, 1.5)
      @sky_scroll += (seg.curve * (@speed / MAX_SPEED_HI)) * 0.008
      @z += @speed * DT
      @prev_fork_side = 0.0 if @prev_fork_side != 0.0 && @z > FORK_DEPART_SEGS * SEG_LEN
      @bounce_y = Math.sin(@frame * 0.65) * 1.6

      advance_traffic(1.0)
      if @z >= @course.stage_length_z
        chosen = current_chosen_side
        next_id = (chosen < 0.0) ? current_stage[:left_next] : current_stage[:right_next]
        if next_id
          transition_to_stage(next_id, chosen, extend_time: false)
        else
          @stage_id = 0
          @z = 0.0
          @player_x = 0.0
          @traffic = @course.spawn_traffic_for_stage(0)
          begin_palette_blend(0)
        end
      end
    end

    def update_countdown
      @audio.stop_loops if @frame == 1
      if Zenoo::Input.key_push?(:g)
        toggle_transmission
      end
      if Zenoo::Input.key_push?(:r)
        start_countdown
        return
      end

      throttle = input_throttle?
      target_rpm = throttle ? (0.82 + Math.sin(@frame * 0.45) * 0.08) : 0.16
      @rpm_norm += (target_rpm - @rpm_norm) * 0.18
      @bounce_y = throttle ? (Math.sin(@frame * 1.4) * 1.4) : (Math.sin(@frame * 0.2) * 0.4)
      @audio.update_vehicle_audio(true, @rpm_norm, throttle, 0.0, 0.0, 0.0)

      @countdown_timer -= DT
      step_now = @countdown_timer.ceil
      step_now = 0 if step_now < 0
      if step_now < @countdown_step
        @countdown_step = step_now
        if step_now >= 1 && step_now <= 3
          @audio.play_countdown(go: false)
        elsif step_now == 0
          @audio.play_countdown(go: true)
          @mode = :racing
          # 空ぶかしスタートダッシュボーナス
          if throttle
            @speed = 3800.0
            spawn_smoke_pair(2)
          end
        end
      end
    end

    def update_racing
      if Zenoo::Input.key_push?(:r)
        start_countdown
        return
      end
      if Zenoo::Input.key_push?(:escape)
        reset_to_title
        return
      end
      if Zenoo::Input.key_push?(:g)
        toggle_transmission
      end

      @elapsed_time += DT
      @stage_lap_time += DT
      @time_left -= DT
      if @time_left <= 0.0
        @time_left = 0.0
        @mode = :time_over
        @best_score = @score if @score > @best_score
        @audio.stop_loops
        show_notice("TIME OVER", "PRESS [SPACE] OR [R] TO RETRY", [255, 110, 90], 99.0)
        return
      end

      throttle = input_throttle?
      brake    = input_brake?
      steer_in = input_steer
      @braking = brake

      # ギア判定 (AT / MT)
      if @auto_gear
        if @gear == 1 && @speed >= MAX_SPEED_LO * 0.94 && throttle
          @gear = 2
          @audio.play_shift
        elsif @gear == 2 && @speed < MAX_SPEED_LO * 0.72
          @gear = 1
        end
      else
        if Zenoo::Input.key_push?(:shift) || Zenoo::Input.key_push?(:x) || Zenoo::Input.key_push?(:z)
          @gear = (@gear == 1) ? 2 : 1
          @audio.play_shift
        end
      end

      seg = find_segment(@z)
      spd_norm = @speed / MAX_SPEED_HI

      # 路面からどれくらい外れているか (分岐考慮)
      lane_dist = road_distance_u(@player_x, seg.split)
      is_offroad = lane_dist > 1.05
      @offroad_amount = is_offroad ? clamp_f((lane_dist - 1.05) * 1.4, 0.0, 1.0) : 0.0

      # 加速・減速
      max_spd = (@gear == 1) ? MAX_SPEED_LO : MAX_SPEED_HI
      accel = (@gear == 1) ? ACCEL_LO : (ACCEL_HI * (0.48 + 0.52 * [spd_norm, 0.25].max))
      if throttle && !brake
        if @speed < max_spd
          @speed += accel * DT
          @speed = max_spd if @speed > max_spd
        else
          @speed -= COAST_DECEL * 1.4 * DT
        end
      elsif brake
        @speed -= BRAKE_DECEL * DT
      else
        @speed -= COAST_DECEL * DT
      end

      # オフロード抵抗
      if is_offroad && @speed > OFFROAD_MAX
        @speed -= OFFROAD_DECEL * DT
        @speed = OFFROAD_MAX if @speed < OFFROAD_MAX
      end
      @speed = 0.0 if @speed < 0.0

      # RPM 計算
      gear_top = (@gear == 1) ? MAX_SPEED_LO : MAX_SPEED_HI
      gear_floor = (@gear == 1) ? 0.0 : (MAX_SPEED_LO * 0.45)
      raw_rpm = (@speed - gear_floor) / [gear_top - gear_floor, 1.0].max
      raw_rpm = clamp_f(raw_rpm, 0.14, 1.0)
      @rpm_norm += (raw_rpm - @rpm_norm) * 0.22

      # ドリフト判定 (高速 + 強ステア + 強カーブ/ブレーキ)
      drift_trig = (spd_norm > 0.52 && steer_in.abs > 0.4 && (seg.curve.abs > 1.3 || brake))
      target_drift = drift_trig ? clamp_f(steer_in.abs * (0.55 + spd_norm * 0.45), 0.0, 1.0) : 0.0
      @drift_amount += (target_drift - @drift_amount) * 0.16

      # 横移動 (ステア + 遠心力)
      dx = DT * STEER_SPEED * spd_norm
      steer_grip = 1.0 + @drift_amount * 0.34
      @player_x += steer_in * dx * steer_grip
      @player_x -= dx * spd_norm * seg.curve * CENTRIFUGAL * (1.0 - @drift_amount * 0.18)
      @player_x = clamp_f(@player_x, -2.95, 2.95)

      # ステア見た目の補間
      target_sv = steer_in * (1.35 + @drift_amount * 0.75)
      @steer_visual += (target_sv - @steer_visual) * 0.20

      # スカイパララックス & 路面振動
      @sky_scroll += (seg.curve * spd_norm) * 0.0085
      road_vib = Math.sin(@frame * 0.8) * (0.6 + spd_norm * 1.1)
      off_vib  = is_offroad ? (Math.sin(@frame * 1.9) * 4.5 * spd_norm) : 0.0
      @bounce_y = road_vib + off_vib

      # スモーク・砂煙パーティクル放出
      if (@drift_amount > 0.32 || (is_offroad && spd_norm > 0.25)) && (@frame % 2) == 0
        spawn_smoke_pair(is_offroad ? 1 : 0)
      end

      # 前進・スコア・距離更新
      dz = @speed * DT
      @z += dz
      @prev_fork_side = 0.0 if @prev_fork_side != 0.0 && @z > FORK_DEPART_SEGS * SEG_LEN
      @distance_km += dz * 0.000045
      @score += ((@speed / MAX_SPEED_HI) * 18.0).to_i

      # 当たり判定 & トラフィック更新
      @hit_invuln = [@hit_invuln - DT, 0.0].max
      check_prop_collisions(seg)
      advance_traffic(1.0)
      check_traffic_interactions

      # 音声更新
      @audio.update_vehicle_audio(true, @rpm_norm, throttle, @drift_amount, @offroad_amount, spd_norm)

      # ステージ終端チェック (分岐 or ゴール)
      st = current_stage
      if st[:left_next].nil?
        if @z >= CHECKPOINT_SEG * SEG_LEN
          trigger_goal
        end
      elsif @z >= @course.stage_length_z
        chosen = current_chosen_side
        next_id = (chosen < 0.0) ? st[:left_next] : st[:right_next]
        transition_to_stage(next_id, chosen, extend_time: true)
      end
    end

    def update_ending
      if Zenoo::Input.key_push?(:r) || Zenoo::Input.key_push?(:space) || Zenoo::Input.key_push?(:enter)
        start_countdown
        return
      end
      if Zenoo::Input.key_push?(:escape)
        reset_to_title
        return
      end

      @speed = [@speed - 3600.0 * DT, 0.0].max
      @z += @speed * DT
      seg = find_segment(@z)
      @player_x += (0.0 - @player_x) * 0.04
      @steer_visual *= 0.90
      @drift_amount = 0.0
      @offroad_amount = 0.0
      @braking = (@mode == :goal && @speed > 200.0)
      @sky_scroll += (seg.curve * (@speed / MAX_SPEED_HI)) * 0.006
      @bounce_y = Math.sin(@frame * 0.5) * (@speed / MAX_SPEED_HI) * 1.2
      advance_traffic(1.0)
    end

    def transition_to_stage(next_id, chosen_side, extend_time:)
      @player_x -= chosen_side * FORK_SPLIT_END
      @player_x = clamp_f(@player_x, -1.6, 1.6)
      @prev_fork_side = -chosen_side
      @z -= @course.stage_length_z
      @stage_id = next_id
      @route_history << next_id

      if extend_time
        @checkpoint_times << @stage_lap_time
        @stage_lap_time = 0.0
        @time_left += EXTEND_TIME
        @score += 5000
        @audio.play_extend
        st = STAGES[next_id]
        show_notice("EXTEND TIME +#{EXTEND_TIME.to_i}s!", "#{st[:code]}: #{st[:name]}", [110, 245, 165], 2.8)
      end

      @traffic = @course.spawn_traffic_for_stage(next_id)
      begin_palette_blend(next_id)
    end

    def trigger_goal
      @mode = :goal
      @checkpoint_times << @stage_lap_time
      time_bonus = (@time_left * 300.0).to_i
      @score += 15000 + time_bonus
      @best_score = @score if @score > @best_score
      @audio.stop_loops
      @audio.play_goal
      show_notice("GOAL!! CONGRATULATIONS!", "TIME BONUS +#{time_bonus} PTS", [255, 222, 92], 99.0)
    end

    def check_prop_collisions(seg)
      return if @hit_invuln > 0.0

      props = seg.props
      i = 0
      while i < props.length
        p = props[i]
        if p.collidable
          # 当たり判定幅
          hit_w = (p.kind == :cottage || p.kind == :windmill || p.kind == :red_rock) ? 0.42 : 0.28
          if (@player_x - p.offset).abs < hit_w
            @speed *= 0.32
            @hit_invuln = 0.95
            @hit_flash = 1.0
            @shake_amount = 14.0
            push_dir = (@player_x < p.offset) ? -0.35 : 0.35
            @player_x = clamp_f(@player_x + push_dir, -1.8, 1.8)
            @audio.play_crash
            show_notice("WATCH OUT!", "STAY ON THE PAVEMENT", [255, 148, 86], 1.1)
            break
          end
        end
        i += 1
      end
    end

    def advance_traffic(mult)
      max_z = @course.stage_length_z - 6.0 * SEG_LEN
      i = 0
      while i < @traffic.length
        car = @traffic[i]
        car.near_miss_cd = [car.near_miss_cd - DT, 0.0].max
        car.z += car.speed * DT * mult
        if car.z > max_z
          car.z = 16.0 * SEG_LEN + (i % 5) * 3.0 * SEG_LEN
          car.near_miss_cd = 0.0
        end
        seg = find_segment(car.z)
        car.x = car.lane_offset + car.fork_side * seg.split
        i += 1
      end
    end

    def check_traffic_interactions
      # プレイヤーとほぼ同じ Z 位置のトラフィック車をチェック
      p_z = @z + PLAYER_Z
      i = 0
      while i < @traffic.length
        car = @traffic[i]
        dz = car.z - p_z
        dx = (car.x - @player_x).abs

        # スリップストリーム (真後ろ 1200 単位以内)
        if dz > 140.0 && dz < 1200.0 && dx < 0.26 && @speed > car.speed
          @speed = [@speed + 950.0 * DT, MAX_SPEED_HI].min
        end

        # 接触判定
        if dz.abs < 180.0 && dx < 0.34
          if @hit_invuln <= 0.0
            @speed = [car.speed * 0.72, @speed * 0.45].max
            @hit_invuln = 0.75
            @hit_flash = 0.8
            @shake_amount = 10.0
            @player_x += (@player_x < car.x) ? -0.18 : 0.18
            @audio.play_bump
          end
        elsif dz.abs < 200.0 && dx >= 0.34 && dx < 0.62 && car.near_miss_cd <= 0.0 && @speed > car.speed + 2400.0
          # ニアミス追い抜きボーナス!
          car.near_miss_cd = 3.0
          @near_miss_count += 1
          @score += 500
          @audio.play_nearmiss
          show_notice("NEAR MISS! +500", "GREAT OVERTAKE", [120, 238, 255], 1.1)
        end

        i += 1
      end
    end

    def spawn_smoke_pair(style)
      tint = (style == 1) ? [222, 198, 154] : [244, 244, 240]
      side = -1.0
      while side <= 1.0
        p = @particles[@particle_cursor]
        @particle_cursor = (@particle_cursor + 1) % MAX_PARTICLES
        p.active = true
        p.x = @player_screen_x + side * 44.0 + (@rng.rand - 0.5) * 14.0
        p.y = @player_screen_y - 6.0 + (@rng.rand - 0.5) * 6.0
        p.vx = side * (25.0 + @rng.rand * 35.0) - @steer_visual * 24.0
        p.vy = -18.0 - @rng.rand * 28.0
        p.age = 0.0
        p.max_age = 0.28 + @rng.rand * 0.16
        p.size = 24.0 + @rng.rand * 16.0
        p.tint = tint
        side += 2.0
      end
    end

    def update_particles
      i = 0
      while i < MAX_PARTICLES
        p = @particles[i]
        if p.active
          p.age += DT
          if p.age >= p.max_age
            p.active = false
          else
            p.x += p.vx * DT
            p.y += p.vy * DT
            p.size += 36.0 * DT
          end
        end
        i += 1
      end
    end

    def find_segment(world_z)
      idx = (world_z / SEG_LEN).floor
      @course.get_segment(@stage_id, idx, current_chosen_side)
    end

    def road_distance_u(px, split)
      if split <= 0.01
        px.abs
      else
        dl = (px + split).abs
        dr = (px - split).abs
        (dl < dr) ? dl : dr
      end
    end

    def show_notice(text, sub, color, duration)
      @notice_text = text
      @notice_sub = sub
      @notice_color = color
      @notice_timer = duration
    end

    def input_throttle?
      Zenoo::Input.key_pressed?(:up) || Zenoo::Input.key_pressed?(:w) || Zenoo::Input.gamepad_button_pressed?(:a)
    end

    def input_brake?
      Zenoo::Input.key_pressed?(:down) || Zenoo::Input.key_pressed?(:s) || Zenoo::Input.gamepad_button_pressed?(:b)
    end

    def input_steer
      s = 0.0
      s -= 1.0 if Zenoo::Input.key_pressed?(:left) || Zenoo::Input.key_pressed?(:a)
      s += 1.0 if Zenoo::Input.key_pressed?(:right) || Zenoo::Input.key_pressed?(:d)
      gp_x = Zenoo::Input.x
      s = gp_x if gp_x.abs > 0.15 && s == 0.0
      clamp_f(s, -1.0, 1.0)
    end

    def begin_palette_blend(next_id)
      @from_palette = clone_palette(@cur_palette)
      @to_palette   = clone_palette(STAGES[next_id])
      @palette_t    = 0.0
    end

    def update_palette_blend
      return if @palette_t >= 1.0

      @palette_t = [@palette_t + DT * 0.75, 1.0].min
      t = @palette_t * @palette_t * (3.0 - 2.0 * @palette_t)
      lerp_palette(@cur_palette, @from_palette, @to_palette, t)
    end

    def clone_palette(src)
      {
        road_style:    src[:road_style],
        coast_mode:    src[:coast_mode],
        headlight:     src[:headlight],
        sun_intensity: src[:sun_intensity],
        sun_pos:       [src[:sun_pos][0], src[:sun_pos][1]],
        sky_top:       src[:sky_top].dup,
        sky_mid:       src[:sky_mid].dup,
        sky_horizon:   src[:sky_horizon].dup,
        sun_color:     src[:sun_color].dup,
        cloud_color:   src[:cloud_color].dup,
        mtn_far:       src[:mtn_far].dup,
        mtn_near:      src[:mtn_near].dup,
        sea_color:     src[:sea_color].dup,
        sea_deep:      src[:sea_deep].dup,
        fog_color:     src[:fog_color].dup,
        grass_a:       src[:grass_a].dup,
        grass_b:       src[:grass_b].dup,
        sand_a:        src[:sand_a].dup,
        sand_b:        src[:sand_b].dup,
        road_a:        src[:road_a].dup,
        road_b:        src[:road_b].dup,
        curb_a:        src[:curb_a].dup,
        curb_b:        src[:curb_b].dup,
        lane_color:    src[:lane_color].dup,
        sun_tint:      src[:sun_tint].dup
      }
    end

    def lerp_palette(dst, a, b, t)
      dst[:road_style]    = lerp_f(a[:road_style], b[:road_style], t)
      dst[:coast_mode]    = lerp_f(a[:coast_mode], b[:coast_mode], t)
      dst[:headlight]     = lerp_f(a[:headlight], b[:headlight], t)
      dst[:sun_intensity] = lerp_f(a[:sun_intensity], b[:sun_intensity], t)
      dst[:sun_pos][0]    = lerp_f(a[:sun_pos][0], b[:sun_pos][0], t)
      dst[:sun_pos][1]    = lerp_f(a[:sun_pos][1], b[:sun_pos][1], t)

      keys = %i[sky_top sky_mid sky_horizon sun_color cloud_color mtn_far mtn_near sea_color sea_deep
                fog_color grass_a grass_b sand_a sand_b road_a road_b curb_a curb_b lane_color sun_tint]
      ki = 0
      while ki < keys.length
        k = keys[ki]
        va = a[k]
        vb = b[k]
        vd = dst[k]
        vd[0] = lerp_f(va[0], vb[0], t)
        vd[1] = lerp_f(va[1], vb[1], t)
        vd[2] = lerp_f(va[2], vb[2], t)
        vd[3] = 1.0
        ki += 1
      end
    end

    def lerp_f(a, b, t)
      a + (b - a) * t
    end

    def clamp_f(v, lo, hi)
      return lo if v < lo
      return hi if v > hi
      v
    end
  end
end
