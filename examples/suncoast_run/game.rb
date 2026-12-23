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
    def total_z; @total_z; end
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

    def crash_timer; @crash_timer; end
    def crash_spin_angle; @crash_spin_angle; end
    def hit_invuln; @hit_invuln; end
    def drift_charge; @drift_charge; end
    def boost_timer; @boost_timer; end
    def slipstream_amount; @slipstream_amount; end
    def near_miss_combo; @near_miss_combo; end
    def near_miss_combo_timer; @near_miss_combo_timer; end
    def upcoming_curve; @upcoming_curve; end
    def upcoming_curve_dist; @upcoming_curve_dist; end
    def fork_guide_alpha; @fork_guide_alpha; end
    def last_warn_sec; @last_warn_sec; end
    def stage_score_mult; STAGES[@stage_id][:score_mult]; end
    def best_rank; @best_rank; end
    def result_rank; @result_rank; end
    def road_slope; @road_slope; end

    def route_names
      names = []
      i = 0
      while i < @route_history.length
        names << STAGES[@route_history[i]][:name]
        i += 1
      end
      names
    end

    MAX_PARTICLES = 64
    STORAGE_KEY_BEST = "suncoast_run_best_score"
    NEAR_MISS_COMBO_MAX = 8
    NEAR_MISS_COMBO_TIME = 4.5
    LANES = [-0.68, -0.24, 0.24, 0.68].freeze
    TRAFFIC_Z_GAP = 16.0 * SEG_LEN
    MAX_CARS_PER_BAND = 2

    def initialize(audio)
      @audio = audio
      @course = CourseData.new
      @auto_gear = true
      @best_score = load_best_score
      @best_rank = "-"
      @result_rank = "-"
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
      @total_z = @z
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
      @total_z = @z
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

      # グローバル操作 (BGM選択 1-3, M ミュート)
      if Zenoo::Input.key_push?(:"1") || Zenoo::Input.key_push?(:kp_1)
        @audio.select_bgm(0)
      end
      if Zenoo::Input.key_push?(:"2") || Zenoo::Input.key_push?(:kp_2)
        @audio.select_bgm(1)
      end
      if Zenoo::Input.key_push?(:"3") || Zenoo::Input.key_push?(:kp_3)
        @audio.select_bgm(2)
      end
      if Zenoo::Input.key_push?(:m)
        @audio.toggle_mute
      end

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
      @shake_amount = [@shake_amount - DT * 30.0, 0.0].max
      @notice_timer = [@notice_timer - DT, 0.0].max
    end

    def current_stage
      STAGES[@stage_id]
    end

    def current_chosen_side
      (@player_x < 0.0) ? -1.0 : 1.0
    end

    private

    def load_best_score
      saved = Zenoo::Browser.storage_get(STORAGE_KEY_BEST)
      if !saved.nil? && !saved.empty?
        val = saved.to_i
        return val if val > 0
      end
      0
    end

    def save_best_score
      Zenoo::Browser.storage_set(STORAGE_KEY_BEST, @best_score.to_s)
    end

    def compute_rank(is_goal)
      if is_goal
        return "S" if @score >= 110000 || (@stage_id == 5 && @time_left >= 12.0)
        return "A" if @score >= 82000 || @time_left >= 10.0
        return "B" if @score >= 58000 || @time_left >= 4.0
        return "C"
      else
        return "B" if @route_history.length >= 3
        return "C"
      end
    end

    def init_run_variables
      @stage_id = 0
      @route_history = [0]
      @prev_fork_side = 0.0
      @z = 0.0
      @total_z = 0.0
      @player_x = 0.0
      @speed = 0.0
      @gear = 1
      @rpm_norm = 0.12
      @steer_visual = 0.0
      @drift_amount = 0.0
      @drift_charge = 0.0
      @boost_timer = 0.0
      @slipstream_amount = 0.0
      @offroad_amount = 0.0
      @braking = false
      @bounce_y = 0.0
      @sky_scroll = 0.0
      @time_left = INITIAL_TIME
      @last_warn_sec = 99
      @elapsed_time = 0.0
      @stage_lap_time = 0.0
      @score = 0
      @distance_km = 0.0
      @near_miss_count = 0
      @near_miss_combo = 0
      @near_miss_combo_timer = 0.0
      @checkpoint_times = []
      @hit_invuln = 0.0
      @crash_timer = 0.0
      @crash_spin_angle = 0.0
      @crash_spin_dir = 1.0
      @hit_flash = 0.0
      @shake_amount = 0.0
      @upcoming_curve = 0.0
      @upcoming_curve_dist = 999
      @fork_guide_alpha = 0.0
      @road_slope = 0.0
      @result_rank = "-"
      @notice_text = ""
      @notice_sub = ""
      @notice_timer = 0.0
      @notice_color = [255, 255, 255]
      @player_screen_x = SCREEN_W * 0.5
      @player_screen_y = SCREEN_H - 58.0
      @traffic = @course.spawn_traffic_for_stage(0)

      @from_palette = clone_palette(STAGES[0])
      @to_palette   = clone_palette(STAGES[0])
      @cur_palette  = clone_palette(STAGES[0])
      @palette_t    = 1.0
    end

    def point_in_rect?(px, py, rect)
      px >= rect[0] && px <= rect[0] + rect[2] && py >= rect[1] && py <= rect[1] + rect[3]
    end

    def update_title
      if Zenoo::Input.key_push?(:g)
        @audio.ensure_bgm_playing
        toggle_transmission
      end

      # マウス/タップによるタイトル画面操作 (BGM切替 / AT-MT切替 / スタート)
      if Zenoo::Input.mouse_push?(:left)
        mx = Zenoo::Input.mouse_x
        my = Zenoo::Input.mouse_y
        @audio.ensure_bgm_playing
        if point_in_rect?(mx, my, TITLE_BGM_RECT)
          @audio.select_bgm((@audio.bgm_index + 1) % BGM_TRACKS.length)
          return
        elsif point_in_rect?(mx, my, TITLE_TRANS_RECT)
          toggle_transmission
          return
        else
          @audio.play_select
          start_countdown
          return
        end
      end

      if input_start_push?
        @audio.ensure_bgm_playing
        @audio.play_select
        start_countdown
        return
      end

      seg = find_segment(@z + PLAYER_Z)
      target_x = (seg.split > 0.05) ? -seg.split : 0.0
      @player_x += (target_x - @player_x) * 0.05
      @speed = 12200.0 + Math.sin(@frame * 0.02) * 1200.0
      @rpm_norm = 0.68
      @steer_visual = clamp_f(seg.curve * 0.42, -1.5, 1.5)
      @sky_scroll += (seg.curve * (@speed / MAX_SPEED_HI)) * 0.008
      dz = @speed * DT
      @z += dz
      @total_z += dz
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
      if Zenoo::Input.key_push?(:g)
        toggle_transmission
      end
      if Zenoo::Input.key_push?(:r)
        start_countdown
        return
      end
      if Zenoo::Input.key_push?(:escape)
        reset_to_title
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
          # 空ぶかしロケットスタートボーナス
          if throttle
            @speed = 4600.0
            @boost_timer = 0.55
            spawn_smoke_pair(0)
            spawn_smoke_pair(0)
            show_notice("ROCKET START!", "NICE LAUNCH", [255, 224, 96], 0.9)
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
      if @time_left <= 10.0 && @time_left > 0.0
        sec_ceil = @time_left.ceil
        if sec_ceil < @last_warn_sec
          @last_warn_sec = sec_ceil
          @audio.play_time_warn(urgent: sec_ceil <= 3)
        end
      end

      if @time_left <= 0.0
        @time_left = 0.0
        @mode = :time_over
        @result_rank = compute_rank(false)
        if @score > @best_score
          @best_score = @score
          @best_rank = @result_rank
          save_best_score
        end
        @audio.stop_loops
        show_notice("TIME OVER", "PRESS [SPACE] OR [R] TO RETRY", [255, 110, 90], 99.0)
        return
      end

      # 各種タイマー更新
      @hit_invuln = [@hit_invuln - DT, 0.0].max
      @boost_timer = [@boost_timer - DT, 0.0].max
      @slipstream_amount = [@slipstream_amount - DT * 2.2, 0.0].max
      if @near_miss_combo_timer > 0.0
        @near_miss_combo_timer -= DT
        if @near_miss_combo_timer <= 0.0
          @near_miss_combo = 0
          @near_miss_combo_timer = 0.0
        end
      end

      # スピンクラッシュ中は操作不能で減速＆回転しながら道路中央側へ滑る
      if @crash_timer > 0.0
        update_racing_crash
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
        if input_shift_push?
          old_gear = @gear
          @gear = (@gear == 1) ? 2 : 1
          @audio.play_shift
          # MT パーフェクトシフトボーナス (LO -> HI, 高回転域)
          if old_gear == 1 && @gear == 2 && @rpm_norm >= 0.84 && @rpm_norm <= 0.99 && @speed > MAX_SPEED_LO * 0.75
            @boost_timer = 0.65 if @boost_timer < 0.65
            @audio.play_boost
            @score += (800 * stage_score_mult).to_i
            show_notice("PERFECT SHIFT!", "SPEED BOOST", [120, 245, 195], 0.8)
          end
        end
      end

      # 自車位置基準のセグメントと坂道勾配 (分岐終端の4セグメントでも次ステージ split=0.0 を誤参照しない)
      p_z_cur = @z + PLAYER_Z
      seg = find_stage_segment(p_z_cur)
      seg_ahead = find_stage_segment(p_z_cur + SEG_LEN)
      slope_dy = (seg_ahead.y - seg.y) / SEG_LEN
      @road_slope = clamp_f(slope_dy, -0.40, 0.40)
      spd_norm = @speed / MAX_SPEED_HI

      # 路面からどれくらい外れているか (分岐考慮)
      lane_dist = road_distance_u(@player_x, seg.split)
      is_offroad = lane_dist > 1.05
      @offroad_amount = is_offroad ? clamp_f((lane_dist - 1.05) * 1.4, 0.0, 1.0) : 0.0

      # 加速・減速 (スリップストリーム & ブースト & 勾配考慮)
      base_max = (@gear == 1) ? MAX_SPEED_LO : MAX_SPEED_HI
      max_spd = base_max
      accel_mult = 1.0
      if !is_offroad
        # 長い登りで重み、長い下りで伸びを感じられるように実効最高速を調整
        slope_spd_mod = -@road_slope * 2600.0
        max_spd = [max_spd + slope_spd_mod, MAX_SPEED_LO * 0.75].max if @gear == 2
        if @gear == 2
          if @slipstream_amount > 0.1
            slip_cap = (MAX_SPEED_HI + (MAX_SPEED_SLIP - MAX_SPEED_HI) * @slipstream_amount) + slope_spd_mod
            max_spd = slip_cap if slip_cap > max_spd
            accel_mult += 0.25 * @slipstream_amount
          end
          if @boost_timer > 0.0
            boost_cap = MAX_SPEED_BOOST + slope_spd_mod
            max_spd = boost_cap if boost_cap > max_spd
            accel_mult += 0.30
          end
        elsif @boost_timer > 0.0
          accel_mult += 0.28
        end
      end

      accel = (@gear == 1) ? ACCEL_LO : (ACCEL_HI * (0.48 + 0.52 * [spd_norm, 0.25].max))
      accel *= accel_mult
      if throttle && !brake
        if @speed < max_spd
          @speed += accel * DT
          @speed = max_spd if @speed > max_spd
        else
          @speed -= COAST_DECEL * 1.35 * DT
        end
      elsif brake
        @speed -= BRAKE_DECEL * DT
      else
        @speed -= COAST_DECEL * DT
      end

      # 坂道による自然な加減速 (上りで微減速、下りで微加速)
      @speed -= @road_slope * 1850.0 * DT

      # オフロード抵抗
      if is_offroad && @speed > OFFROAD_MAX
        @speed -= OFFROAD_DECEL * DT
        @speed = OFFROAD_MAX if @speed < OFFROAD_MAX
      end
      @speed = 0.0 if @speed < 0.0
      spd_norm = @speed / MAX_SPEED_HI

      # RPM 計算
      gear_top = (@gear == 1) ? MAX_SPEED_LO : MAX_SPEED_SLIP
      gear_floor = (@gear == 1) ? 0.0 : (MAX_SPEED_LO * 0.45)
      raw_rpm = (@speed - gear_floor) / [gear_top - gear_floor, 1.0].max
      raw_rpm = clamp_f(raw_rpm, 0.14, 1.0)
      @rpm_norm += (raw_rpm - @rpm_norm) * 0.22

      # ドリフト判定 & ドリフトブーストチャージ
      prev_drift = @drift_amount
      drift_trig = (spd_norm > 0.52 && steer_in.abs > 0.4 && (seg.curve.abs > 1.3 || brake))
      target_drift = drift_trig ? clamp_f(steer_in.abs * (0.55 + spd_norm * 0.45), 0.0, 1.0) : 0.0
      @drift_amount += (target_drift - @drift_amount) * 0.16

      if @drift_amount > 0.45 && !is_offroad
        @drift_charge += DT
      elsif prev_drift > 0.35 && @drift_amount <= 0.35
        if @drift_charge >= 0.45 && !is_offroad
          @boost_timer = 0.85 if @boost_timer < 0.85
          @audio.play_boost
          @score += (600 * stage_score_mult).to_i
          show_notice("DRIFT BOOST!", "CORNER EXIT ACCEL", [255, 218, 86], 0.9)
        end
        @drift_charge = 0.0
      elsif @drift_amount <= 0.25 && @drift_charge > 0.0
        @drift_charge = [@drift_charge - DT * 1.5, 0.0].max
      end

      # 横移動 (ステア + 遠心力)
      dx = DT * STEER_SPEED * spd_norm
      steer_grip = 1.0 + @drift_amount * 0.36
      @player_x += steer_in * dx * steer_grip
      @player_x -= dx * spd_norm * seg.curve * CENTRIFUGAL * (1.0 - @drift_amount * 0.20)
      max_x = 2.45 + seg.split
      @player_x = clamp_f(@player_x, -max_x, max_x)

      # ステア見た目の補間
      target_sv = steer_in * (1.35 + @drift_amount * 0.75)
      @steer_visual += (target_sv - @steer_visual) * 0.20

      # スカイパララックス & 路面振動
      @sky_scroll += (seg.curve * spd_norm) * 0.0085
      road_vib = Math.sin(@frame * 0.8) * (0.6 + spd_norm * 1.1)
      off_vib  = is_offroad ? (Math.sin(@frame * 1.9) * 4.8 * spd_norm) : 0.0
      @bounce_y = road_vib + off_vib

      # スモーク・砂煙パーティクル放出
      if (@drift_amount > 0.30 || (is_offroad && spd_norm > 0.22) || @boost_timer > 0.0) && (@frame % 2) == 0
        spawn_smoke_pair(is_offroad ? 1 : 0)
      end

      # 前進・スコア・距離更新
      dz = @speed * DT
      prev_p_z = @z + PLAYER_Z
      @z += dz
      @total_z += dz
      next_p_z = @z + PLAYER_Z
      @prev_fork_side = 0.0 if @prev_fork_side != 0.0 && @z > FORK_DEPART_SEGS * SEG_LEN
      @distance_km += dz * 0.000045
      @score += ((@speed / MAX_SPEED_HI) * 18.0 * stage_score_mult).to_i

      # 当たり判定 (全通過セグメントを走査) & トラフィック更新
      check_prop_collisions_range(prev_p_z, next_p_z, spd_norm)
      advance_traffic(1.0)
      check_traffic_interactions(is_offroad)
      update_upcoming_curve
      update_fork_guide

      # 音声更新
      @audio.update_vehicle_audio(true, @rpm_norm, throttle, @drift_amount, @offroad_amount, spd_norm)

      # ステージ終端チェック (分岐 or ゴール)
      check_stage_end
    end

    def update_racing_crash
      @crash_timer -= DT
      @braking = true
      @drift_amount = 0.0
      @drift_charge = 0.0
      @boost_timer = 0.0
      @slipstream_amount = 0.0

      @speed = [@speed - 9200.0 * DT, 0.0].max
      @rpm_norm += (0.15 - @rpm_norm) * 0.20

      seg = find_stage_segment(@z + PLAYER_Z)
      road_center = (seg.split > 0.05) ? ((@player_x < 0.0) ? -seg.split : seg.split) : 0.0
      @player_x += (road_center - @player_x) * 0.035
      @crash_spin_angle += @crash_spin_dir * 720.0 * DT
      @bounce_y = Math.sin(@frame * 1.8) * 3.5

      if (@frame % 2) == 0
        spawn_smoke_pair(1)
      end

      dz = @speed * DT
      @z += dz
      @total_z += dz
      @distance_km += dz * 0.000045
      @sky_scroll += (seg.curve * (@speed / MAX_SPEED_HI)) * 0.006

      advance_traffic(1.0)
      update_upcoming_curve
      update_fork_guide
      @audio.update_vehicle_audio(true, @rpm_norm, false, 0.65, 0.5, @speed / MAX_SPEED_HI)

      if @crash_timer <= 0.0
        @crash_timer = 0.0
        @crash_spin_angle = 0.0
        @steer_visual = 0.0
      end

      check_stage_end
    end

    def check_stage_end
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
      if Zenoo::Input.key_push?(:r) || input_start_push? || Zenoo::Input.mouse_push?(:left)
        start_countdown
        return
      end
      if Zenoo::Input.key_push?(:escape)
        reset_to_title
        return
      end

      @speed = [@speed - 3600.0 * DT, 0.0].max
      dz = @speed * DT
      @z += dz
      @total_z += dz
      seg = find_segment(@z + PLAYER_Z)
      @player_x += (0.0 - @player_x) * 0.04
      @steer_visual *= 0.90
      @drift_amount = 0.0
      @offroad_amount = 0.0
      @slipstream_amount = 0.0
      @boost_timer = 0.0
      @crash_timer = 0.0
      @crash_spin_angle = 0.0
      @braking = (@mode == :goal && @speed > 200.0)
      @sky_scroll += (seg.curve * (@speed / MAX_SPEED_HI)) * 0.006
      @bounce_y = Math.sin(@frame * 0.5) * (@speed / MAX_SPEED_HI) * 1.2
      advance_traffic(1.0)
    end

    def transition_to_stage(next_id, chosen_side, extend_time:)
      old_z = @z
      @player_x -= chosen_side * FORK_SPLIT_END
      @player_x = clamp_f(@player_x, -1.6, 1.6)
      @prev_fork_side = -chosen_side
      @z -= @course.stage_length_z
      prev_tier = STAGES[@stage_id][:tier]
      @stage_id = next_id
      @route_history << next_id

      if extend_time
        lap = @stage_lap_time
        @checkpoint_times << lap
        @stage_lap_time = 0.0
        ext = (prev_tier == 0) ? EXTEND_TIME_1 : EXTEND_TIME_2
        @time_left += ext
        @last_warn_sec = 99
        bonus = (5000 * STAGES[next_id][:score_mult]).to_i
        @score += bonus
        @audio.play_extend
        st = STAGES[next_id]
        show_notice(
          "EXTEND TIME +#{ext.to_i}s!",
          format("%s: %s  (SPLIT %.2fs)", st[:code], st[:name], lap),
          [110, 245, 165],
          2.8
        )
      end

      carry = []
      i = 0
      while i < @traffic.length
        car = @traffic[i]
        if car.z > old_z && (car.fork_side * chosen_side) > 0.0
          car.z -= @course.stage_length_z
          if car.z >= -4.0 * SEG_LEN
            car.x = car.lane_offset
            car.near_miss_cd = 0.0
            carry << car
          end
        end
        i += 1
      end

      @traffic = carry
      target_count = STAGES[next_id][:traffic_count]
      needed = target_count - @traffic.length
      if needed > 0
        max_z = (CHECKPOINT_SEG - 16) * SEG_LEN
        si = 0
        while si < needed
          base_z = (DRAW_DISTANCE - 10 + (si * 96.0 / needed.to_f) + @rng.rand * 6.0) * SEG_LEN
          spawn_z, lane = find_open_lane_and_z(@traffic, -1, base_z, max_z)
          spd = 5800.0 + @rng.rand * 2400.0 + next_id * 150.0
          variant = @rng.rand(4)
          side = (lane < 0.0) ? -1.0 : 1.0
          nc = TrafficCar.new(next_id, spawn_z, lane, spd, variant, side)
          nc.lane_change_cd = 2.0 + @rng.rand * 4.0
          @traffic << nc
          si += 1
        end
      end

      begin_palette_blend(next_id)
    end

    def trigger_goal
      @mode = :goal
      @checkpoint_times << @stage_lap_time
      time_bonus = (@time_left * 350.0 * stage_score_mult).to_i
      @score += (15000 * stage_score_mult).to_i + time_bonus
      @result_rank = compute_rank(true)
      if @score > @best_score
        @best_score = @score
        @best_rank = @result_rank
        save_best_score
      end
      @audio.stop_loops
      @audio.play_goal
      show_notice("GOAL!! CONGRATULATIONS!", "TIME BONUS +#{time_bonus} PTS", [255, 222, 92], 99.0)
    end

    # 自車位置の通過全セグメントを走査してプロップ衝突を判定 (トンネリング・位置ズレ解消)
    def check_prop_collisions_range(prev_p_z, next_p_z, spd_norm)
      return if @hit_invuln > 0.0

      seg_start = (prev_p_z / SEG_LEN).floor
      seg_end   = (next_p_z / SEG_LEN).floor
      segs = @course.stages_segments[@stage_id]

      seg_idx = seg_start
      while seg_idx <= seg_end
        if seg_idx >= 0 && seg_idx < STAGE_SEGS
          seg = segs[seg_idx]
          props = seg.props
          i = 0
          while i < props.length
            p = props[i]
            if p.collidable
              hit_w = (p.kind == :cottage || p.kind == :windmill || p.kind == :red_rock) ? 0.44 : 0.30
              if (@player_x - p.offset).abs < hit_w
                road_center = (seg.split > 0.05) ? ((@player_x < 0.0) ? -seg.split : seg.split) : 0.0
                push_dir = (@player_x < p.offset) ? -0.40 : 0.40
                @player_x = clamp_f(@player_x + push_dir, road_center - 1.9, road_center + 1.9)

                if spd_norm > 0.45
                  # 高速域: スピンクラッシュ
                  @crash_timer = 1.05
                  @crash_spin_dir = (@player_x < p.offset) ? -1.0 : 1.0
                  @crash_spin_angle = 0.0
                  @speed *= 0.22
                  @hit_invuln = 2.2
                  @hit_flash = 1.0
                  @shake_amount = 18.0
                  @near_miss_combo = 0
                  @near_miss_combo_timer = 0.0
                  spawn_smoke_pair(1)
                  spawn_smoke_pair(1)
                  @audio.play_crash
                  show_notice("CRASH!!", "BIG TIME LOSS!", [255, 92, 74], 1.3)
                else
                  # 低速域: 軽い接触
                  @speed *= 0.55
                  @hit_invuln = 0.7
                  @hit_flash = 0.65
                  @shake_amount = 9.0
                  @audio.play_bump
                  show_notice("WATCH OUT!", "STAY ON THE PAVEMENT", [255, 148, 86], 1.0)
                end
                return
              end
            end
            i += 1
          end
        end
        seg_idx += 1
      end
    end

    # 指定の Z 帯に重複や過密（最大 2 台＝常に最低 2 車線空き）がないか判定
    def can_place_traffic?(cars, skip_idx, z, lane)
      band_count = 0
      j = 0
      len = cars.length
      while j < len
        if j != skip_idx
          other = cars[j]
          if (other.z - z).abs < TRAFFIC_Z_GAP
            return false if (other.target_lane - lane).abs < 0.25 || (other.lane_offset - lane).abs < 0.25
            band_count += 1
            return false if band_count >= MAX_CARS_PER_BAND
          end
        end
        j += 1
      end
      true
    end

    # 空いている車線と Z 座標を探索（全車線封鎖・同レーン重複を回避）
    def find_open_lane_and_z(cars, skip_idx, base_z, max_z)
      z = base_z
      start_idx = @rng.rand(4)
      attempt = 0
      while attempt < 6
        z_cand = (z > max_z) ? max_z : z
        k = 0
        while k < 4
          lane = LANES[(start_idx + k) % 4]
          return [z_cand, lane] if can_place_traffic?(cars, skip_idx, z_cand, lane)
          k += 1
        end
        break if z >= max_z
        z += 12.0 * SEG_LEN
        attempt += 1
      end
      fallback_z = (base_z > max_z) ? max_z : base_z
      [fallback_z, LANES[start_idx]]
    end

    # ローリングリスポーン + 車線確保・車線変更 AI
    def advance_traffic(mult)
      behind_limit = @z - 12.0 * SEG_LEN
      max_spawn_z = (CHECKPOINT_SEG - 16) * SEG_LEN
      cars = @traffic
      i = 0
      while i < cars.length
        car = cars[i]
        car.near_miss_cd = [car.near_miss_cd - DT, 0.0].max
        car.bump_cd = [car.bump_cd - DT, 0.0].max
        step_z = car.speed * DT * mult

        # 走行中の団子・横並び封鎖防止（前方の同一 Z 帯に 2 台以上、または直前同レーンが塞がれている場合は減速して縦にバラけさせる）
        front_band_count = 0
        blocked_ahead = false
        j = 0
        while j < cars.length
          if j != i
            other = cars[j]
            odz = other.z - car.z
            if odz > 0.0 && odz < TRAFFIC_Z_GAP
              front_band_count += 1
              if odz < 14.0 * SEG_LEN && (other.target_lane - car.target_lane).abs < 0.25 && other.speed <= car.speed
                blocked_ahead = true
              end
            end
          end
          j += 1
        end
        if front_band_count >= MAX_CARS_PER_BAND || blocked_ahead
          step_z *= 0.55
        end
        car.z += step_z

        if car.z < behind_limit
          # プレイヤー前方の可視外奥へ再配置 (常に最低 2 車線空き・重複回避)
          base_z = @z + (DRAW_DISTANCE - 8 + @rng.rand * 28) * SEG_LEN
          if base_z <= max_spawn_z
            new_z, lane = find_open_lane_and_z(cars, i, base_z, max_spawn_z)
            car.z = new_z
            car.lane_offset = lane
            car.target_lane = lane
            car.near_miss_cd = 0.0
            car.lane_change_cd = 2.0 + @rng.rand * 3.5
            seg_new = find_segment(new_z)
            if seg_new.split > 0.1
              car.fork_side = (@rng.rand < 0.5) ? -1.0 : 1.0
            else
              car.fork_side = (lane < 0.0) ? -1.0 : 1.0
            end
          end
        end

        seg = find_segment(car.z)
        dz_from_cam = car.z - @z

        # 簡易車線変更 AI (前方 60..145 セグメント・非分岐区間、全車線封鎖になる車線変更は禁止)
        if dz_from_cam > 60.0 * SEG_LEN && dz_from_cam < 145.0 * SEG_LEN && seg.split < 0.05
          car.lane_change_cd -= DT
          need_change = false
          if car.lane_change_cd <= 0.0
            j = 0
            while j < cars.length
              if j != i
                other = cars[j]
                odz = other.z - car.z
                if odz > 0.0 && odz < 18.0 * SEG_LEN && (other.target_lane - car.target_lane).abs < 0.25 && other.speed < car.speed
                  need_change = true
                  break
                end
              end
              j += 1
            end
            if need_change || @rng.rand < 0.12
              cand = LANES[@rng.rand(4)]
              if (cand - car.lane_offset).abs <= 0.55 && can_place_traffic?(cars, i, car.z, cand)
                car.target_lane = cand
              end
            end
            car.lane_change_cd = 2.5 + @rng.rand * 4.0
          end
        end

        # target_lane へ滑らかに寄せる
        car.lane_offset += (car.target_lane - car.lane_offset) * (DT * 1.4)
        car.x = car.lane_offset + car.fork_side * seg.split
        i += 1
      end
    end

    def check_traffic_interactions(is_offroad)
      p_z = @z + PLAYER_Z
      slip_hit = 0.0
      i = 0
      while i < @traffic.length
        car = @traffic[i]
        dz = car.z - p_z
        dx = (car.x - @player_x).abs

        # スリップストリーム (真後ろ 180..1850 単位)
        if dz > 180.0 && dz < 1850.0 && dx < 0.34 && @speed > car.speed * 0.9 && !is_offroad
          strength = 1.0 - (dz - 180.0) / 1670.0
          strength = clamp_f(strength * 1.25, 0.25, 1.0)
          slip_hit = strength if strength > slip_hit
        end

        # 接触判定 (真後ろ追突 vs 側面かすり)
        if dz > 35.0 && dz < 195.0 && dx < 0.28
          # 真後ろからの追突
          if @hit_invuln <= 0.0 && car.bump_cd <= 0.0
            @speed = [car.speed * 0.78, @speed * 0.48].max
            @hit_invuln = 0.75
            car.bump_cd = 0.6
            car.z += 120.0
            @hit_flash = 0.85
            @shake_amount = 13.0
            @player_x += (@player_x < car.x) ? -0.22 : 0.22
            @near_miss_combo = 0
            @near_miss_combo_timer = 0.0
            spawn_smoke_pair(0)
            @audio.play_bump
          end
        elsif dz.abs < 185.0 && dx < 0.32
          # 側面接触
          if @hit_invuln <= 0.0 && car.bump_cd <= 0.0
            @speed *= 0.78
            @hit_invuln = 0.45
            car.bump_cd = 0.5
            @hit_flash = 0.55
            @shake_amount = 7.5
            @player_x += (@player_x < car.x) ? -0.20 : 0.20
            @audio.play_bump
          end
        elsif dz.abs < 210.0 && dx >= 0.32 && dx < 0.74 && car.near_miss_cd <= 0.0 && @speed > car.speed + 2000.0 && @crash_timer <= 0.0
          # ニアミス追い抜きコンボボーナス!
          car.near_miss_cd = 3.0
          @near_miss_count += 1
          @near_miss_combo = (@near_miss_combo < NEAR_MISS_COMBO_MAX) ? (@near_miss_combo + 1) : NEAR_MISS_COMBO_MAX
          @near_miss_combo_timer = NEAR_MISS_COMBO_TIME
          pts = (500 * @near_miss_combo * stage_score_mult).to_i
          @score += pts
          @audio.play_nearmiss(@near_miss_combo)
          if @near_miss_combo >= 2
            show_notice("NEAR MISS x#{@near_miss_combo}! +#{pts}", "COMBO OVERTAKE", [120, 238, 255], 1.1)
          else
            show_notice("NEAR MISS! +#{pts}", "GREAT OVERTAKE", [120, 238, 255], 1.0)
          end
        end

        i += 1
      end

      if slip_hit > 0.0
        @slipstream_amount += (slip_hit - @slipstream_amount) * 0.18
      end
    end

    # 前方 18..58 セグメントを先読みして最大カーブを予告
    def update_upcoming_curve
      base_idx = ((@z + PLAYER_Z) / SEG_LEN).floor
      best_c = 0.0
      best_dist = 999
      d = 18
      while d <= 58
        seg = @course.get_segment(@stage_id, base_idx + d, current_chosen_side)
        if seg.split < 0.05 && seg.curve.abs > best_c.abs
          best_c = seg.curve
          best_dist = d
        end
        d += 2
      end
      @upcoming_curve = best_c
      @upcoming_curve_dist = best_dist
    end

    def update_fork_guide
      st = current_stage
      if st[:left_next].nil?
        @fork_guide_alpha = 0.0
        return
      end
      guide_start = (FORK_START_SEG - 120) * SEG_LEN
      if @z >= guide_start
        t = (@z - guide_start) / (40.0 * SEG_LEN)
        @fork_guide_alpha = clamp_f(t, 0.0, 1.0)
      else
        @fork_guide_alpha = 0.0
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

    def find_stage_segment(world_z)
      idx = (world_z / SEG_LEN).floor
      idx = 0 if idx < 0
      idx = STAGE_SEGS - 1 if idx >= STAGE_SEGS
      @course.stages_segments[@stage_id][idx]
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

    def input_start_push?
      Zenoo::Input.key_push?(:space) ||
        Zenoo::Input.key_push?(:enter) ||
        Zenoo::Input.key_push?(:kp_enter) ||
        Zenoo::Input.gamepad_button_push?(:a) ||
        Zenoo::Input.gamepad_button_push?(:start)
    end

    def input_throttle?
      Zenoo::Input.key_pressed?(:up) ||
        Zenoo::Input.key_pressed?(:w) ||
        Zenoo::Input.action_pressed?(:accel) ||
        Zenoo::Input.gamepad_button_pressed?(:a) ||
        Zenoo::Input.gamepad_axis(:rt) > 0.25
    end

    def input_brake?
      Zenoo::Input.key_pressed?(:down) ||
        Zenoo::Input.key_pressed?(:s) ||
        Zenoo::Input.action_pressed?(:brake) ||
        Zenoo::Input.gamepad_button_pressed?(:b) ||
        Zenoo::Input.gamepad_axis(:lt) > 0.25
    end

    def input_shift_push?
      Zenoo::Input.key_push?(:shift) ||
        Zenoo::Input.key_push?(:x) ||
        Zenoo::Input.key_push?(:z) ||
        Zenoo::Input.action_push?(:shift) ||
        Zenoo::Input.gamepad_button_push?(:x)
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
