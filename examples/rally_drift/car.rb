# frozen_string_literal: true

module RallyDrift
  MAX_SKIDS = 640

  class Car
    def initialize(x, y, heading_rad, is_player: true)
      @is_player = is_player ? true : false
      @x = x.to_f
      @y = y.to_f
      @vx = 0.0
      @vy = 0.0
      @heading = heading_rad.to_f
      @yaw_rate = 0.0
      @drift_amount = 0.0
      @slip_angle = 0.0
      @steer_cmd = 0.0
      @front_wheel_angle = 0.0

      @stick_active = false
      @stick_angle  = heading_rad.to_f
      @stick_prev_angle = heading_rad.to_f
      @stick_mag = 0.0
      @stick_x = 0.0
      @stick_y = 0.0
      @stick_turn_rate = 0.0

      @throttle  = 0.0
      @brake     = 0.0
      @handbrake = false

      @speed = 0.0
      @v_fwd = 0.0
      @v_lat = 0.0

      @surface        = :tarmac
      @drift_state    = :grip
      @track_seg_idx  = 0
      @track_progress = 0.0
      @wall_hit_power = 0.0
      @wall_hit_count = 0
      @rumble_timer   = 0

      # タイヤ痕リングバッファ（フラット配列: GCゼロ）
      @skid_x1   = Array.new(MAX_SKIDS, 0.0)
      @skid_y1   = Array.new(MAX_SKIDS, 0.0)
      @skid_x2   = Array.new(MAX_SKIDS, 0.0)
      @skid_y2   = Array.new(MAX_SKIDS, 0.0)
      @skid_surf = Array.new(MAX_SKIDS, 0) # 0: tarmac, 1: gravel, 2: offroad
      @skid_alp  = Array.new(MAX_SKIDS, 0.0)
      @skid_head = 0
      @skid_count = 0

      @prev_rl_x = @x
      @prev_rl_y = @y
      @prev_rr_x = @x
      @prev_rr_y = @y
      @skid_active = false

      sync_rear_wheels
    end

    def is_player?; @is_player; end
    def x; @x; end
    def x=(v); @x = v.to_f; end
    def y; @y; end
    def y=(v); @y = v.to_f; end
    def vx; @vx; end
    def vx=(v); @vx = v.to_f; end
    def vy; @vy; end
    def vy=(v); @vy = v.to_f; end
    def heading; @heading; end
    def heading_deg; @heading * RAD2DEG; end
    def yaw_rate; @yaw_rate; end
    def drift_amount; @drift_amount; end
    def slip_angle; @slip_angle; end
    def slip_angle_deg; @slip_angle * RAD2DEG; end
    def steer_cmd; @steer_cmd; end
    def front_wheel_angle; @front_wheel_angle; end

    def stick_active; @stick_active; end
    def stick_angle; @stick_angle; end
    def stick_mag; @stick_mag; end
    def stick_x; @stick_x; end
    def stick_y; @stick_y; end

    def throttle; @throttle; end
    def brake; @brake; end
    def handbrake; @handbrake; end
    def speed; @speed; end
    def v_fwd; @v_fwd; end
    def v_lat; @v_lat; end

    def surface; @surface; end
    def drift_state; @drift_state; end
    def track_seg_idx; @track_seg_idx; end
    def track_progress; @track_progress; end
    def wall_hit_power; @wall_hit_power; end
    def wall_hit_count; @wall_hit_count; end

    def skid_x1; @skid_x1; end
    def skid_y1; @skid_y1; end
    def skid_x2; @skid_x2; end
    def skid_y2; @skid_y2; end
    def skid_surf; @skid_surf; end
    def skid_alp; @skid_alp; end
    def skid_count; @skid_count; end

    def reset(x, y, heading_rad, clear_skids: true)
      @x = x.to_f
      @y = y.to_f
      @vx = 0.0
      @vy = 0.0
      @heading = heading_rad.to_f
      @yaw_rate = 0.0
      @drift_amount = 0.0
      @slip_angle = 0.0
      @steer_cmd = 0.0
      @front_wheel_angle = 0.0
      @stick_active = false
      @stick_angle = @heading
      @stick_prev_angle = @heading
      @stick_mag = 0.0
      @stick_turn_rate = 0.0
      @speed = 0.0
      @v_fwd = 0.0
      @v_lat = 0.0
      @drift_state = :grip
      @track_seg_idx  = 0
      @track_progress = 0.0
      @wall_hit_power = 0.0
      @wall_hit_count = 0
      @skid_active = false
      if clear_skids
        @skid_head  = 0
        @skid_count = 0
      end
      sync_rear_wheels
    end

    def sync_track(course)
      q = course.query_position(@x, @y, nil)
      @track_seg_idx  = q.seg_idx
      @track_progress = q.progress
      @surface        = q.surface
    end

    def recover_to_track(course)
      q = course.query_position(@x, @y, @track_seg_idx)
      ang = Math.atan2(q.ty, q.tx)
      reset(q.cx, q.cy, ang, clear_skids: false)
      @track_seg_idx  = q.seg_idx
      @track_progress = q.progress
      @surface        = course.samples[q.seg_idx].surface
    end

    def update(course, config, audio, camera)
      read_inputs
      step_physics(course, config, audio, camera)
    end

    # 入力を外部から直接与えて1ステップ進める（ヘッドレス物理検証でも利用）
    def step_with_input(course, config, sx, sy, throttle, brake, handbrake, audio = nil, camera = nil)
      mag = Math.hypot(sx, sy)
      @stick_prev_angle = @stick_angle
      if mag > 0.05
        clamped_mag = mag > 1.0 ? 1.0 : mag
        @stick_active = true
        @stick_mag    = clamped_mag
        @stick_x      = sx / mag * clamped_mag
        @stick_y      = sy / mag * clamped_mag
        new_ang       = Math.atan2(@stick_y, @stick_x)
        @stick_turn_rate = @stick_active ? RallyDrift.wrap_angle(new_ang - @stick_prev_angle) / DT : 0.0
        @stick_angle  = new_ang
      else
        @stick_active    = false
        @stick_mag       = 0.0
        @stick_x         = 0.0
        @stick_y         = 0.0
        @stick_turn_rate = 0.0
      end

      @throttle  = RallyDrift.clamp(throttle.to_f, 0.0, 1.0)
      @brake     = RallyDrift.clamp(brake.to_f, 0.0, 1.0)
      @handbrake = handbrake ? true : false

      step_physics(course, config, audio, camera)
    end

    def rear_wheel_positions
      cos_h = Math.cos(@heading)
      sin_h = Math.sin(@heading)
      rx = -sin_h
      ry =  cos_h
      rear_x = @x - cos_h * 15.0
      rear_y = @y - sin_h * 15.0
      half_track = 11.5
      [
        rear_x - rx * half_track, rear_y - ry * half_track,
        rear_x + rx * half_track, rear_y + ry * half_track
      ]
    end

    private

    def read_inputs
      # 1. スティック方向入力（ゲームパッド左スティック優先、タッチ時は VirtualPad、それ以外はキーボード8方向）
      gx, gy = Input.left_stick(0, 0.16)
      g_mag = Math.hypot(gx, gy)

      sx = 0.0
      sy = 0.0
      if g_mag > 0.01
        sx = gx
        sy = gy
      elsif Input.using_touch?
        vx, vy = Input.vector
        sx = vx
        sy = vy
      elsif !Input.keyboard_consumed?
        sx -= 1.0 if Input.key_pressed?(:left)  || Input.key_pressed?(:a)
        sx += 1.0 if Input.key_pressed?(:right) || Input.key_pressed?(:d)
        sy -= 1.0 if Input.key_pressed?(:up)    || Input.key_pressed?(:w)
        sy += 1.0 if Input.key_pressed?(:down)  || Input.key_pressed?(:s)
        km = Math.hypot(sx, sy)
        if km > 1.0
          sx /= km
          sy /= km
        end
      end

      was_active = @stick_active
      @stick_prev_angle = @stick_angle
      mag = Math.hypot(sx, sy)
      if mag > 0.05
        clamped_mag = mag > 1.0 ? 1.0 : mag
        @stick_active = true
        @stick_mag    = clamped_mag
        @stick_x      = sx / mag * clamped_mag
        @stick_y      = sy / mag * clamped_mag
        new_ang       = Math.atan2(@stick_y, @stick_x)
        @stick_turn_rate = was_active ? RallyDrift.wrap_angle(new_ang - @stick_prev_angle) / DT : 0.0
        @stick_angle  = new_ang
      else
        @stick_active    = false
        @stick_mag       = 0.0
        @stick_x         = 0.0
        @stick_y         = 0.0
        @stick_turn_rate = 0.0
      end

      # 2. アクセル・ブレーキ・サイドブレーキ（ゲームパッド / キーボード / VirtualPad）
      rt = Input.gamepad_connected?(0) ? RallyDrift.clamp(Input.gamepad_axis(:rt, 0), 0.0, 1.0) : 0.0
      lt = Input.gamepad_connected?(0) ? RallyDrift.clamp(Input.gamepad_axis(:lt, 0), 0.0, 1.0) : 0.0
      btn_a = Input.gamepad_button_pressed?(:a, 0) ? 1.0 : 0.0
      btn_b = Input.gamepad_button_pressed?(:b, 0) ? 1.0 : 0.0

      kb_ok = !Input.keyboard_consumed?
      kb_gas = kb_ok && (Input.key_pressed?(:space) || Input.key_pressed?(:z) || Input.key_pressed?(:k)) ? 1.0 : 0.0
      kb_brk = kb_ok && (Input.key_pressed?(:shift) || Input.key_pressed?(:x) || Input.key_pressed?(:j)) ? 1.0 : 0.0
      kb_hb  = kb_ok && (Input.key_pressed?(:c) || Input.key_pressed?(:l))

      @throttle  = [rt, btn_a, kb_gas, Input.action_strength(:accel, 0)].max
      @brake     = [lt, btn_b, kb_brk, Input.action_strength(:brake, 0)].max
      @handbrake = Input.gamepad_button_pressed?(:rb, 0) || Input.gamepad_button_pressed?(:x, 0) || kb_hb || Input.action_pressed?(:handbrake, 0)
    end

    def step_physics(course, config, audio, camera)
      @wall_hit_power = 0.0

      # 1. 路面クエリ
      q = course.query_position(@x, @y, @track_seg_idx)
      @track_seg_idx  = q.seg_idx
      @track_progress = q.progress
      @surface        = q.surface
      sp              = SURFACE_PARAMS[@surface]

      # 2. 車体ローカル速度・スリップ角
      cos_h = Math.cos(@heading)
      sin_h = Math.sin(@heading)
      rx = -sin_h
      ry =  cos_h

      v_fwd = @vx * cos_h + @vy * sin_h
      v_lat = @vx * rx + @vy * ry
      speed = Math.hypot(@vx, @vy)

      # 進行方向が東(0°)、車体鼻先が時計回り(+30°)のとき v_lat < 0 -> slip > 0 (+30°)
      slip = if speed > 22.0 && v_fwd > -10.0
               Math.atan2(-v_lat, v_fwd > 12.0 ? v_fwd : 12.0)
             else
               0.0
             end

      # 3. スティック誤差角とステア入力（ドリフト中はアナログ微調整幅を拡大）
      angle_err  = @stick_active ? RallyDrift.wrap_angle(@stick_angle - @heading) : 0.0
      steer_full = RallyDrift.lerp(36.0 * DEG2RAD, 64.0 * DEG2RAD, @drift_amount)
      steer_cmd  = @stick_active ? RallyDrift.clamp(angle_err / steer_full, -1.0, 1.0) * @stick_mag : 0.0
      @steer_cmd = steer_cmd

      # 4. ドリフト開始・維持判定（スリップが収まったら速やかにグリップ復帰しておつりを防ぐ）
      trigger_rad = config.drift_trigger_deg * DEG2RAD * sp[:trigger_mul]
      can_drift   = speed > 140.0 && v_fwd > 50.0

      sharp_steer = can_drift && @stick_active && angle_err.abs > trigger_rad
      flick_steer = can_drift && @stick_active && @stick_turn_rate.abs > 4.2 && angle_err.abs > trigger_rad * 0.55
      hb_drift    = can_drift && @handbrake && (angle_err.abs > 0.12 || slip.abs > 0.12)
      brk_drift   = can_drift && @brake > 0.4 && angle_err.abs > trigger_rad * 0.72
      maintain_th = case @surface
                    when :gravel, :mud, :snow then 0.14
                    when :wet                 then 0.16
                    else                           0.18
                    end
      maintaining = can_drift && (slip.abs > maintain_th)

      if hb_drift
        @drift_amount += 9.5 * DT
      elsif sharp_steer || flick_steer || brk_drift
        @drift_amount += 5.2 * DT
      elsif maintaining
        @drift_amount += 0.8 * DT
      else
        decay_rate = case @surface
                     when :gravel, :mud, :snow then 2.6
                     when :wet                 then 3.1
                     else                           3.8
                     end
        decay_rate *= 1.6 if slip.abs < 0.14 && (@yaw_rate * slip < 0.0)
        @drift_amount -= decay_rate * DT
      end
      @drift_amount = RallyDrift.clamp(@drift_amount, 0.0, 1.0)

      # 5. ヨー角速度更新（飽和型オーバーステア & おつり防止の戻り減衰 & ニュートラルキャスター）
      speed_steer = RallyDrift.clamp(speed / 95.0, 0.0, 1.0)
      # カウンター判定: スティックの向き自体が進行方向より外側にある場合のみ「真のカウンター」とみなす。
      vel_ang = speed > 20.0 ? Math.atan2(@vy, @vx) : @heading
      stick_vs_vel = @stick_active ? RallyDrift.wrap_angle(@stick_angle - vel_ang) : 0.0
      countering = @drift_amount > 0.20 && slip.abs > 0.12 && @stick_active && (stick_vs_vel * slip < -0.04)
      steer_opposing = @drift_amount > 0.20 && slip.abs > 0.12 && (steer_cmd * slip < -0.04)

      if !@stick_active && speed > 40.0 && v_fwd > 20.0
        # スティック中立時は実車のキャスター効果で進行方向へ穏やかに戻す
        caster_err = RallyDrift.wrap_angle(vel_ang - @heading)
        tau_steer  = RallyDrift.clamp(caster_err / (60.0 * DEG2RAD), -1.0, 1.0) * config.steer_power * 0.45 * speed_steer
      elsif v_fwd < -15.0
        # バック時は逆操舵の破綻を防ぐ
        tau_steer = steer_cmd * config.steer_power * -0.55 * speed_steer
      else
        eff_counter = steer_opposing ? config.counter_gain : 1.0
        tau_steer   = steer_cmd * config.steer_power * eff_counter * speed_steer
      end

      tau_oversteer = 0.0
      if @drift_amount > 0.02 && v_fwd > 35.0
        slip_sign = if slip.abs > 0.04
                      slip > 0.0 ? 1.0 : -1.0
                    elsif steer_cmd.abs > 0.05
                      steer_cmd > 0.0 ? 1.0 : -1.0
                    else
                      0.0
                    end

        # 飽和型オーバーステア曲線: 大スリップ域でフラットになり局所安定な平衡点を作る
        onset      = RallyDrift.clamp((slip.abs - 0.07) / 0.21, 0.0, 1.0)
        onset      = onset * onset * (3.0 - 2.0 * onset)
        sat_curve  = Math.tanh(slip.abs / 0.28)
        slip_curve = onset * sat_curve

        # ドリフト突入直後のみスッと斜めに入る初期キック
        if @stick_active && angle_err.abs > trigger_rad * 0.9 && slip.abs < 0.30
          slip_curve += 0.22
        end

        throttle_boost = 0.70 + 0.45 * @throttle + (@handbrake ? 0.30 : 0.0)
        spd_factor     = RallyDrift.clamp(v_fwd / 320.0, 0.0, 1.15)
        tau_oversteer  = slip_sign * slip_curve * @drift_amount * config.oversteer_gain * sp[:oversteer_mul] * throttle_boost * spd_factor
      end

      damping = RallyDrift.lerp(11.5, config.yaw_damping_drift, @drift_amount)
      # 真っ直ぐへ戻る方向へ回転中は追加減衰を掛けておつり（跳ね返り）を吸収
      if @drift_amount > 0.10 && (@yaw_rate * slip < 0.0)
        damping += 3.8
      end
      @yaw_rate += (tau_steer + tau_oversteer - @yaw_rate * damping) * DT
      @yaw_rate  = RallyDrift.clamp(@yaw_rate, -4.2, 4.2)
      @heading   = RallyDrift.wrap_angle(@heading + @yaw_rate * DT)

      # 視覚用フロントタイヤ切れ角（カウンターが一目でわかる）
      target_wheel = steer_cmd * 34.0 * DEG2RAD
      @front_wheel_angle = RallyDrift.lerp(@front_wheel_angle, target_wheel, 0.35)

      # 6. 並進速度更新
      # 回転後の最新ローカル基底で再分解しつつ慣性維持
      cos_h = Math.cos(@heading)
      sin_h = Math.sin(@heading)
      rx = -sin_h
      ry =  cos_h

      v_fwd = @vx * cos_h + @vy * sin_h
      v_lat = @vx * rx + @vy * ry

      max_spd = config.max_speed * sp[:speed_mul]
      if @throttle > 0.01
        accel_base   = config.max_speed * 1.08
        accel_factor = RallyDrift.clamp(1.08 - v_fwd / max_spd, 0.0, 1.0)
        v_fwd += accel_base * sp[:accel_mul] * @throttle * accel_factor * DT
      end

      if @brake > 0.01
        if v_fwd > 22.0
          brake_base = config.max_speed * 1.45
          v_fwd -= brake_base * @brake * DT
          v_fwd = 0.0 if v_fwd < 0.0 && @brake < 0.8
        else
          rev_factor = RallyDrift.clamp(1.0 + v_fwd / 160.0, 0.0, 1.0)
          v_fwd -= 260.0 * @brake * rev_factor * DT
        end
      end

      if @handbrake && v_fwd > 10.0
        v_fwd -= config.max_speed * 0.38 * DT
      end

      # 過大なスリップ角（スピン域）では自然に減速して立て直しやすくする
      if slip.abs > 1.15 && v_fwd > 40.0
        v_fwd -= (slip.abs - 1.15) * 180.0 * DT
      end

      # 走行抵抗・空気抵抗（高速域までしっかり伸びる係数）
      drag_mul = Math.exp(-(sp[:drag] + v_fwd.abs * 0.00024) * DT)
      v_fwd *= drag_mul

      # 横方向グリップ
      drift_lat = case @surface
                  when :tarmac  then config.tarmac_drift_lat
                  when :wet     then config.tarmac_drift_lat * 0.78
                  when :gravel  then config.gravel_drift_lat
                  when :mud     then config.gravel_drift_lat * 0.88
                  when :snow    then config.gravel_drift_lat * 0.74
                  else               config.gravel_drift_lat * 0.85
                  end
      lat_grip = RallyDrift.lerp(sp[:grip_lat], drift_lat, @drift_amount)
      lat_grip *= 0.35 if @handbrake
      v_lat *= Math.exp(-lat_grip * DT)

      # ワールド速度へ再合成
      @vx = cos_h * v_fwd + rx * v_lat
      @vy = sin_h * v_fwd + ry * v_lat

      @x += @vx * DT
      @y += @vy * DT

      @v_fwd = v_fwd
      @v_lat = v_lat
      @speed = Math.hypot(@vx, @vy)
      @slip_angle = if @speed > 22.0 && v_fwd > -10.0
                      Math.atan2(-v_lat, v_fwd > 12.0 ? v_fwd : 12.0)
                    else
                      0.0
                    end

      # 7. 外壁衝突
      q2 = course.query_position(@x, @y, @track_seg_idx)
      @track_seg_idx  = q2.seg_idx
      @track_progress = q2.progress
      @surface        = q2.surface

      if q2.wall_penetration > 0.0
        sign = q2.signed_dist >= 0.0 ? 1.0 : -1.0
        nx = q2.nx * sign
        ny = q2.ny * sign
        @x -= nx * q2.wall_penetration
        @y -= ny * q2.wall_penetration

        vn = @vx * nx + @vy * ny
        if vn > 0.0
          @wall_hit_power = RallyDrift.clamp(vn / 280.0, 0.15, 1.0)
          @wall_hit_count += 1
          tx = -ny
          ty =  nx
          vt = @vx * tx + @vy * ty
          vn_new = -vn * 0.35
          vt_new =  vt * 0.84
          @vx = tx * vt_new + nx * vn_new
          @vy = ty * vt_new + ny * vn_new
          @yaw_rate *= 0.45

          if @is_player
            camera.shake(@wall_hit_power * 10.0, 12) if camera
            audio.play_wall_hit(@wall_hit_power) if audio
            if config.rumble_enabled && Input.gamepad_connected?(0)
              Input.vibrate_gamepad(@wall_hit_power * 0.85, @wall_hit_power * 0.55, 8, 0)
            end
          end
        end
      end

      if q2.end_penetration > 0.0
        nx = q2.end_nx
        ny = q2.end_ny
        @x -= nx * q2.end_penetration
        @y -= ny * q2.end_penetration
        vn = @vx * nx + @vy * ny
        if vn > 0.0
          pwr = RallyDrift.clamp(vn / 280.0, 0.15, 1.0)
          @wall_hit_power = pwr if pwr > @wall_hit_power
          @wall_hit_count += 1
          tx = -ny
          ty =  nx
          vt = @vx * tx + @vy * ty
          vn_new = -vn * 0.30
          vt_new =  vt * 0.80
          @vx = tx * vt_new + nx * vn_new
          @vy = ty * vt_new + ny * vn_new
          @yaw_rate *= 0.45
          if @is_player
            camera.shake(pwr * 8.0, 10) if camera
            audio.play_wall_hit(pwr) if audio
          end
        end
      end

      # 8. ドリフト状態分類
      if @drift_amount < 0.18 || @slip_angle.abs < 0.12
        @drift_state = :grip
      elsif countering
        @drift_state = :counter
      elsif @stick_active && (RallyDrift.wrap_angle(@heading - @stick_angle) * @slip_angle > 0.10)
        @drift_state = :over_rotate
      else
        @drift_state = :drift
      end

      # 9. タイヤ痕記録
      update_skid_marks

      # 10. 走行中の控えめなゲームパッド振動
      update_rumble(config) if @is_player
    end

    def sync_rear_wheels
      w = rear_wheel_positions
      @prev_rl_x = w[0]
      @prev_rl_y = w[1]
      @prev_rr_x = w[2]
      @prev_rr_y = w[3]
    end

    def push_skid(x1, y1, x2, y2, surf_id, alpha)
      idx = @skid_head
      @skid_x1[idx]   = x1
      @skid_y1[idx]   = y1
      @skid_x2[idx]   = x2
      @skid_y2[idx]   = y2
      @skid_surf[idx] = surf_id
      @skid_alp[idx]  = alpha
      @skid_head = (idx + 1) % MAX_SKIDS
      @skid_count += 1 if @skid_count < MAX_SKIDS
    end

    def update_skid_marks
      w = rear_wheel_positions
      rl_x = w[0]
      rl_y = w[1]
      rr_x = w[2]
      rr_y = w[3]

      soft_rut   = (@surface == :snow || @surface == :mud) && @speed > 55.0
      leave_mark = soft_rut ||
                   (@speed > 80.0 && (@drift_amount > 0.25 || @slip_angle.abs > 0.18 || @handbrake)) ||
                   (@brake > 0.65 && @speed > 130.0)

      if leave_mark
        if @skid_active
          dist = Math.hypot(rl_x - @prev_rl_x, rl_y - @prev_rl_y)
          if dist >= 6.0 && dist < 80.0
            surf_id = case @surface
                      when :tarmac then 0
                      when :gravel then 1
                      when :wet    then 3
                      when :mud    then 4
                      when :snow   then 5
                      else              2
                      end
            base_alp = case surf_id
                       when 0 then 115.0
                       when 3 then 82.0
                       when 4 then 138.0
                       when 5 then 105.0
                       else        128.0
                       end
            min_s = soft_rut ? 0.42 : 0.30
            strength = RallyDrift.clamp(@drift_amount * 0.7 + @slip_angle.abs * 0.8 + (@handbrake ? 0.5 : 0.0), min_s, 1.0)
            alp = base_alp * strength
            push_skid(@prev_rl_x, @prev_rl_y, rl_x, rl_y, surf_id, alp)
            push_skid(@prev_rr_x, @prev_rr_y, rr_x, rr_y, surf_id, alp)
            @prev_rl_x = rl_x
            @prev_rl_y = rl_y
            @prev_rr_x = rr_x
            @prev_rr_y = rr_y
          end
        else
          @prev_rl_x = rl_x
          @prev_rl_y = rl_y
          @prev_rr_x = rr_x
          @prev_rr_y = rr_y
          @skid_active = true
        end
      else
        @skid_active = false
        @prev_rl_x = rl_x
        @prev_rl_y = rl_y
        @prev_rr_x = rr_x
        @prev_rr_y = rr_y
      end
    end

    def update_rumble(config)
      return unless config.rumble_enabled && @wall_hit_power <= 0.0
      return unless Input.gamepad_connected?(0)

      @rumble_timer += 1
      return if @rumble_timer < 4
      @rumble_timer = 0

      drift_rumble = @drift_amount * RallyDrift.clamp(@speed / 420.0, 0.0, 1.0)
      gravel_rumble = (@surface == :gravel || @surface == :offroad) ? RallyDrift.clamp(@speed / 500.0, 0.0, 0.5) * 0.25 : 0.0
      strong = RallyDrift.clamp(drift_rumble * 0.28 + gravel_rumble, 0.0, 0.55)
      weak   = RallyDrift.clamp(drift_rumble * 0.45 + gravel_rumble * 1.4, 0.0, 0.65)
      if strong > 0.05 || weak > 0.05
        Input.vibrate_gamepad(strong, weak, 5, 0)
      end
    end
  end

  # 車同士のソフト衝突（半径 18px の円判定・反発係数 0.35）
  def self.resolve_car_collisions(cars, audio, camera, config)
    n = cars.length
    min_dist = 36.0
    min_d2   = min_dist * min_dist
    i = 0
    while i < n
      a = cars[i]
      j = i + 1
      while j < n
        b = cars[j]
        dx = b.x - a.x
        dy = b.y - a.y
        d2 = dx * dx + dy * dy
        if d2 < min_d2 && d2 > 1.0e-4
          dist = Math.sqrt(d2)
          nx = dx / dist
          ny = dy / dist
          overlap = (min_dist - dist) * 0.5
          a.x = a.x - nx * overlap
          a.y = a.y - ny * overlap
          b.x = b.x + nx * overlap
          b.y = b.y + ny * overlap

          rvx = b.vx - a.vx
          rvy = b.vy - a.vy
          vn  = rvx * nx + rvy * ny
          if vn < 0.0
            imp = -vn * (1.0 + 0.35) * 0.5
            ix = nx * imp
            iy = ny * imp
            a.vx = a.vx - ix
            a.vy = a.vy - iy
            b.vx = b.vx + ix
            b.vy = b.vy + iy

            if a.is_player? || b.is_player?
              pwr = clamp((-vn) / 260.0, 0.12, 0.85)
              camera.shake(pwr * 6.5, 8) if camera
              audio.play_wall_hit(pwr * 0.75) if audio
              if config.rumble_enabled && Input.gamepad_connected?(0)
                Input.vibrate_gamepad(pwr * 0.55, pwr * 0.35, 6, 0)
              end
            end
          end
        end
        j += 1
      end
      i += 1
    end
  end
end
