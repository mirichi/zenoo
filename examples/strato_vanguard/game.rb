# frozen_string_literal: true

module StratoVanguard
  # ゲーム状態・全ロジック (60fps 固定ステップ)
  class GameState
    def state; @state; end
    def frame; @frame; end
    def distance; @distance; end
    def scroll_z; @scroll_z; end
    def speed; @speed; end
    def speed_norm; @speed_norm; end
    def boost_amount; @boost_amount; end
    def boost_energy; @boost_energy; end
    def boosting; @boosting; end
    def score; @score; end
    def high_score; @high_score; end
    def combo; @combo; end
    def combo_timer; @combo_timer; end
    def hp; @hp; end
    def max_hp; @max_hp; end
    def invuln_timer; @invuln_timer; end
    def damage_flash; @damage_flash; end
    def shake_amount; @shake_amount; end
    def roll_cam_enabled; @roll_cam_enabled; end

    def px; @px; end
    def py; @py; end
    def pvx; @pvx; end
    def pvy; @pvy; end
    def bank; @bank; end
    def pitch; @pitch; end
    def roll_timer; @roll_timer; end
    def roll_dir; @roll_dir; end
    def roll_angle; @roll_angle; end

    def cam_x; @cam_x; end
    def cam_y; @cam_y; end
    def cam_z; @cam_z; end
    def cam_tx; @cam_tx; end
    def cam_ty; @cam_ty; end
    def cam_tz; @cam_tz; end
    def cam_fov; @cam_fov; end
    def cam_roll; @cam_roll; end

    def sector_index; @sector_index; end
    def palette; @palette; end
    def enemies; @enemies; end
    def lasers; @lasers; end
    def enemy_bolts; @enemy_bolts; end
    def missiles; @missiles; end
    def props; @props; end
    def rings; @rings; end
    def mesas; @mesas; end
    def explosions; @explosions; end
    def debris; @debris; end
    def smoke; @smoke; end
    def streaks; @streaks; end
    def popups; @popups; end
    def lock_targets; @lock_targets; end
    def boss; @boss; end
    def comm_msg; @comm_msg; end
    def comm_timer; @comm_timer; end
    def warning_timer; @warning_timer; end
    def clear_timer; @clear_timer; end

    def initialize(audio)
      @audio = audio
      @rng = Random.new(1987)
      @high_score = 0
      @roll_cam_enabled = true
      @palette = build_palette_copy(SECTORS[0])
      @streaks = init_streaks
      @mesas = init_mesas
      reset_to_title
    end

    def build_palette_copy(src)
      {
        sky_top:     src[:sky_top].dup,
        sky_mid:     src[:sky_mid].dup,
        sky_horizon: src[:sky_horizon].dup,
        sun_color:   src[:sun_color].dup,
        sun_pos:     src[:sun_pos].dup,
        cloud_color: src[:cloud_color].dup,
        mtn_far:     src[:mtn_far].dup,
        mtn_near:    src[:mtn_near].dup,
        ground_a:    src[:ground_a].dup,
        ground_b:    src[:ground_b].dup,
        river_color: src[:river_color].dup,
        lane_color:  src[:lane_color].dup,
        side_color:  src[:side_color].dup,
        fog_color:   src[:fog_color].dup,
        light_dir:   src[:light_dir].dup,
        light_color: src[:light_color].dup,
        ambient:     src[:ambient].dup,
        rim_color:   src[:rim_color].dup,
        mode:        src[:mode]
      }
    end

    def init_streaks
      arr = []
      i = 0
      while i < 56
        ang = @rng.rand * TWO_PI
        rad = 6.0 + @rng.rand * 26.0
        arr << {
          x: Math.cos(ang) * rad,
          y: 2.0 + @rng.rand * 16.0,
          z: -@rng.rand * 240.0,
          len: 0.7 + @rng.rand * 1.6
        }
        i += 1
      end
      arr
    end

    def init_mesas
      arr = []
      i = 0
      while i < 20
        side = (i % 2 == 0) ? -1.0 : 1.0
        z = -24.0 * i - @rng.rand * 12.0
        arr << {
          x: side * (36.0 + @rng.rand * 30.0),
          y: 0.0,
          z: z,
          sx: 0.8 + @rng.rand * 1.0,
          sy: 0.7 + @rng.rand * 1.9,
          sz: 0.8 + @rng.rand * 1.0,
          ry: @rng.rand * 360.0
        }
        i += 1
      end
      arr
    end

    def reset_to_title
      @state = :title
      @frame = 0
      reset_common
    end

    def start_game
      @state = :playing
      @frame = 0
      reset_common
      @audio.ensure_bgm_playing
      @audio.play_start
      show_comm(:launch, 210)
    end

    def reset_common
      @distance = 0.0
      @scroll_z = 0.0
      @speed = BASE_SPEED
      @speed_norm = 0.45
      @boost_amount = 0.0
      @boost_energy = 100.0
      @boosting = false
      @score = 0
      @combo = 0
      @combo_timer = 0
      @hp = 100
      @max_hp = 100
      @invuln_timer = 0
      @damage_flash = 0.0
      @shake_amount = 0.0

      @px = 0.0
      @py = 4.6
      @pvx = 0.0
      @pvy = 0.0
      @bank = 0.0
      @pitch = 0.0
      @roll_timer = 0
      @roll_dir = 1.0
      @roll_angle = 0.0

      @cam_x = 0.0
      @cam_y = 6.8
      @cam_z = 11.8
      @cam_tx = 0.0
      @cam_ty = 4.6
      @cam_tz = -36.0
      @cam_fov = 62.0
      @cam_roll = 0.0

      @sector_index = 0
      @last_sector = 0
      @boost_comm_shown = false
      @next_wave_dist = 180.0
      @next_prop_dist = 240.0
      @next_ring_dist = 420.0
      @fire_cooldown = 0
      @fire_hold = 0
      @lock_scan_cd = 0
      @next_enemy_id = 1

      @enemies = []
      @lasers = []
      @enemy_bolts = []
      @missiles = []
      @props = []
      @rings = []
      @explosions = []
      @debris = []
      @smoke = []
      @popups = []
      @lock_targets = []
      @boss = nil
      @comm_msg = nil
      @comm_timer = 0
      @warning_timer = 0
      @clear_timer = 0
      @last_cam_proj = nil
    end

    def show_comm(key, frames = 180)
      @comm_msg = COMMS[key]
      @comm_timer = frames
    end

    def add_score(base_pts, wx = nil, wy = nil, wz = nil, label = nil, color = nil)
      @combo += 1
      @combo_timer = 150
      mult = 1 + (@combo / 5)
      mult = 5 if mult > 5
      pts = base_pts * mult
      @score += pts
      @high_score = @score if @score > @high_score
      if wx && wy && wz
        txt = label ? label : "+#{pts}"
        col = color ? color : [255, 240, 128, 255]
        @popups << { x: wx, y: wy, z: wz, text: txt, color: col, life: 44, max_life: 44 }
      end
    end

    def update
      @frame += 1

      if Zenoo::Input.key_push?(:m)
        @audio.toggle_mute
      end
      if Zenoo::Input.key_push?(:k)
        @roll_cam_enabled = !@roll_cam_enabled
      end

      if @state == :title
        update_title
        return
      elsif @state == :gameover || @state == :clear
        update_end_state
        return
      end

      update_playing
    end

    def update_title
      # タイトル背景は美しい低空デモ飛行
      @speed = BASE_SPEED * 1.12
      @speed_norm = 0.56
      @boost_amount = 0.12
      @distance += @speed * DT
      @scroll_z += @speed * DT

      @px = Math.sin(@frame * 0.018) * 7.5
      @py = 4.6 + Math.sin(@frame * 0.031) * 1.4
      @pvx = Math.cos(@frame * 0.018) * 7.5 * 0.018 * 60.0
      @bank = StratoVanguard.clamp_f(-@pvx * 2.2, -32.0, 32.0)
      @pitch = Math.cos(@frame * 0.031) * 7.5
      @roll_angle = 0.0

      update_palette
      update_mesas
      update_streaks
      update_camera

      # タイトル中も背景にゲートアーチを流す
      if @distance >= @next_prop_dist
        spawn_arch(-280.0)
        @next_prop_dist = @distance + 520.0
      end
      update_props_only

      @audio.update_jet(false, 0.0, false)

      if Zenoo::Input.key_push?(:space) || Zenoo::Input.key_push?(:enter) || Zenoo::Input.gamepad_button_push?(:start) || Zenoo::Input.mouse_push?(:left)
        start_game
      end
    end

    def update_end_state
      @speed = StratoVanguard.lerp_f(@speed, 45.0, 0.04)
      @scroll_z += @speed * DT
      @boost_amount = StratoVanguard.lerp_f(@boost_amount, 0.0, 0.08)
      @speed_norm = StratoVanguard.clamp_f((@speed - BRAKE_SPEED) / (BOOST_SPEED - BRAKE_SPEED), 0.0, 1.0)
      @damage_flash = StratoVanguard.lerp_f(@damage_flash, 0.0, 0.08)
      @shake_amount = StratoVanguard.lerp_f(@shake_amount, 0.0, 0.1)
      @clear_timer += 1

      update_explosions
      update_debris
      update_smoke
      update_streaks
      update_mesas
      update_popups
      update_camera
      @audio.update_jet(false, 0.0, false)

      if @comm_timer > 0
        @comm_timer -= 1
      end

      if @clear_timer > 40 && (Zenoo::Input.key_push?(:space) || Zenoo::Input.key_push?(:enter) || Zenoo::Input.key_push?(:r) || Zenoo::Input.mouse_push?(:left))
        start_game
      end
    end

    def update_playing
      if Zenoo::Input.key_push?(:r)
        start_game
        return
      end

      # 入力取得
      dx, dy = Zenoo::Input.vector
      # 画面上は +Y が下なので、3D 上下と合わせる
      in_x = dx
      in_y = -dy

      want_boost = Zenoo::Input.key_pressed?(:shift) || Zenoo::Input.key_pressed?(:x) || Zenoo::Input.action_pressed?(:boost)
      want_brake = Zenoo::Input.key_pressed?(:v) || Zenoo::Input.key_pressed?(:control)
      want_roll  = Zenoo::Input.key_push?(:c) || Zenoo::Input.key_push?(:q) || Zenoo::Input.key_push?(:e) || Zenoo::Input.mouse_push?(:right) || Zenoo::Input.action_push?(:roll)
      want_fire  = Zenoo::Input.key_pressed?(:space) || Zenoo::Input.key_pressed?(:z) || Zenoo::Input.mouse_pressed?(:left) || Zenoo::Input.action_pressed?(:fire)

      # バレルロール開始
      if want_roll && @roll_timer <= 0
        @roll_timer = 28
        @roll_dir = (in_x < -0.1) ? 1.0 : -1.0
        @audio.play_roll
      end

      # アフターバーナー / エアブレーキ
      was_boosting = @boosting
      if want_boost && @boost_energy > 4.0
        @boosting = true
        @boost_energy -= 0.72
        @boost_energy = 0.0 if @boost_energy < 0.0
        if !was_boosting
          @audio.play_boost
          @shake_amount = 0.55 if @shake_amount < 0.55
          unless @boost_comm_shown
            @boost_comm_shown = true
            show_comm(:boost, 160)
          end
        end
      else
        @boosting = false
        @boost_energy += 0.34
        @boost_energy = 100.0 if @boost_energy > 100.0
      end

      target_speed = if @boosting
                       BOOST_SPEED
                     elsif want_brake
                       BRAKE_SPEED
                     else
                       BASE_SPEED + @sector_index * 10.0
                     end
      @speed = StratoVanguard.lerp_f(@speed, target_speed, @boosting ? 0.14 : 0.08)
      @speed_norm = StratoVanguard.clamp_f((@speed - BRAKE_SPEED) / (BOOST_SPEED - BRAKE_SPEED), 0.0, 1.0)
      @boost_amount = StratoVanguard.lerp_f(@boost_amount, @boosting ? 1.0 : 0.0, 0.14)

      # 進行距離更新 (ボス戦中は地形は超高速のまま距離進行を止める)
      @scroll_z += @speed * DT
      if @boss.nil?
        @distance += @speed * DT
      end

      # 自機移動物理 (レスポンス良く軽快に)
      move_spd_x = @boosting ? 29.0 : 24.5
      move_spd_y = @boosting ? 21.0 : 18.0
      @pvx = StratoVanguard.lerp_f(@pvx, in_x * move_spd_x, 0.24)
      @pvy = StratoVanguard.lerp_f(@pvy, in_y * move_spd_y, 0.24)
      @px = StratoVanguard.clamp_f(@px + @pvx * DT, -PLAY_X_MAX, PLAY_X_MAX)
      @py = StratoVanguard.clamp_f(@py + @pvy * DT,  PLAY_Y_MIN, PLAY_Y_MAX)

      # バンク・ピッチ・バレルロール角
      target_bank = StratoVanguard.clamp_f(-@pvx * 2.15, -48.0, 48.0)
      target_pitch = StratoVanguard.clamp_f(@pvy * 1.65, -26.0, 26.0)
      @bank = StratoVanguard.lerp_f(@bank, target_bank, 0.22)
      @pitch = StratoVanguard.lerp_f(@pitch, target_pitch, 0.22)

      if @roll_timer > 0
        @roll_timer -= 1
        t = 1.0 - (@roll_timer.to_f / 28.0)
        @roll_angle = t * 360.0 * @roll_dir
      else
        @roll_angle = 0.0
      end

      # 無敵・フラッシュ・コンボタイマー
      @invuln_timer -= 1 if @invuln_timer > 0
      @damage_flash = StratoVanguard.lerp_f(@damage_flash, 0.0, 0.09)
      @shake_amount = StratoVanguard.lerp_f(@shake_amount, 0.0, 0.14)
      @warning_timer -= 1 if @warning_timer > 0
      @comm_timer -= 1 if @comm_timer > 0

      if @combo_timer > 0
        @combo_timer -= 1
        @combo = 0 if @combo_timer == 0
      end

      # 射撃 & マルチロックオンミサイル
      update_weapons(want_fire)

      # セクター進行 & スポーン
      update_palette
      update_spawner

      # 各エンティティ更新
      update_mesas
      update_streaks
      update_props
      update_rings
      update_enemies
      update_boss
      update_lasers
      update_missiles
      update_enemy_bolts
      update_explosions
      update_debris
      update_smoke
      update_popups
      update_camera

      @audio.update_jet(true, @speed_norm, @boosting)

      if @hp <= 0
        @hp = 0
        @state = :gameover
        @clear_timer = 0
        spawn_explosion(@px, @py, PLAYER_Z, 2.2)
        @audio.play_explode
      end
    end

    def update_palette
      raw_idx = (@distance / SECTOR_LENGTH)
      if raw_idx >= 2.0
        @sector_index = 2
        target = SECTORS[2]
        blend = 1.0
        prev = SECTORS[2]
      else
        idx = raw_idx.floor
        @sector_index = idx
        frac = raw_idx - idx
        # セクター末尾 25% で滑らかに次エリアへ色遷移
        t = StratoVanguard.clamp_f((frac - 0.72) / 0.28, 0.0, 1.0)
        prev = SECTORS[idx]
        target = SECTORS[idx + 1]
        blend = t
      end

      if @sector_index > @last_sector && @state == :playing
        @last_sector = @sector_index
        if @sector_index == 1
          show_comm(:sector2, 200)
        elsif @sector_index == 2
          show_comm(:sector3, 200)
        end
      end

      p = @palette
      StratoVanguard.lerp_arr(prev[:sky_top],     target[:sky_top],     blend, p[:sky_top])
      StratoVanguard.lerp_arr(prev[:sky_mid],     target[:sky_mid],     blend, p[:sky_mid])
      StratoVanguard.lerp_arr(prev[:sky_horizon], target[:sky_horizon], blend, p[:sky_horizon])
      StratoVanguard.lerp_arr(prev[:sun_color],   target[:sun_color],   blend, p[:sun_color])
      StratoVanguard.lerp_arr(prev[:sun_pos],     target[:sun_pos],     blend, p[:sun_pos])
      StratoVanguard.lerp_arr(prev[:cloud_color], target[:cloud_color], blend, p[:cloud_color])
      StratoVanguard.lerp_arr(prev[:mtn_far],     target[:mtn_far],     blend, p[:mtn_far])
      StratoVanguard.lerp_arr(prev[:mtn_near],    target[:mtn_near],    blend, p[:mtn_near])
      StratoVanguard.lerp_arr(prev[:ground_a],    target[:ground_a],    blend, p[:ground_a])
      StratoVanguard.lerp_arr(prev[:ground_b],    target[:ground_b],    blend, p[:ground_b])
      StratoVanguard.lerp_arr(prev[:river_color], target[:river_color], blend, p[:river_color])
      StratoVanguard.lerp_arr(prev[:lane_color],  target[:lane_color],  blend, p[:lane_color])
      StratoVanguard.lerp_arr(prev[:side_color],  target[:side_color],  blend, p[:side_color])
      StratoVanguard.lerp_arr(prev[:fog_color],   target[:fog_color],   blend, p[:fog_color])
      StratoVanguard.lerp_arr(prev[:light_dir],   target[:light_dir],   blend, p[:light_dir])
      StratoVanguard.lerp_arr(prev[:light_color], target[:light_color], blend, p[:light_color])
      StratoVanguard.lerp_arr(prev[:ambient],     target[:ambient],     blend, p[:ambient])
      StratoVanguard.lerp_arr(prev[:rim_color],   target[:rim_color],   blend, p[:rim_color])
      p[:mode] = StratoVanguard.lerp_f(prev[:mode], target[:mode], blend)
    end

    def update_camera
      target_cx = @px * 0.62
      target_cy = @py * 0.72 + 2.8
      target_cz = @boosting ? 13.0 : 11.8
      @cam_x = StratoVanguard.lerp_f(@cam_x, target_cx, 0.14)
      @cam_y = StratoVanguard.lerp_f(@cam_y, target_cy, 0.14)
      @cam_z = StratoVanguard.lerp_f(@cam_z, target_cz, 0.10)

      # カメラ注視点 (自機の前方へ少しリード)
      @cam_tx = @px * 0.85 + @pvx * 0.16
      @cam_ty = @py * 0.85 + @pvy * 0.10 - 0.3
      @cam_tz = -42.0

      # ブースト時は FOV を一気に広げて猛烈なスピード感を演出
      target_fov = 60.0 + @speed_norm * 7.0 + @boost_amount * 12.0
      @cam_fov = StratoVanguard.lerp_f(@cam_fov, target_fov, 0.12)

      # アフターバーナー風の地平線ロール
      target_roll = if @roll_cam_enabled
                      StratoVanguard.clamp_f(-@bank * 0.28 + (@roll_timer > 0 ? Math.sin(@roll_angle * DEG2RAD) * 8.0 : 0.0), -18.0, 18.0)
                    else
                      0.0
                    end
      @cam_roll = StratoVanguard.lerp_f(@cam_roll, target_roll, 0.14)
    end

    def update_weapons(want_fire)
      @fire_cooldown -= 1 if @fire_cooldown > 0
      @lock_scan_cd -= 1 if @lock_scan_cd > 0

      if want_fire
        @fire_hold += 1
        # ツインレーザー連射
        if @fire_cooldown <= 0
          @fire_cooldown = @boosting ? 5 : 6
          @lasers << { x: @px - 1.35, y: @py - 0.15, z: -2.0, vx: @pvx * 0.12, vy: @pvy * 0.08, vz: -285.0, life: 48 }
          @lasers << { x: @px + 1.35, y: @py - 0.15, z: -2.0, vx: @pvx * 0.12, vy: @pvy * 0.08, vz: -285.0, life: 48 }
          @audio.play_laser
        end

        # 長押し 10 フレーム以上でマルチロックオン走査 (最大 4 ターゲット)
        if @fire_hold >= 10 && @lock_scan_cd <= 0 && @lock_targets.length < 4
          @lock_scan_cd = 6
          scan_lock_target
        end
      else
        # ボタンを離したときにロックオンがあれば一斉ホーミングミサイル発射！
        if @lock_targets.length > 0
          fire_homing_missiles
          @lock_targets.clear
        end
        @fire_hold = 0
      end

      # 消滅済みロックターゲットの整理
      i = @lock_targets.length - 1
      while i >= 0
        t = @lock_targets[i]
        alive = if t[:kind] == :enemy
                  t[:ref][:hp] > 0 && t[:ref][:z] < 4.0
                elsif t[:kind] == :boss_wing
                  t[:ref][:hp] > 0 && @boss
                elsif t[:kind] == :boss_core
                  @boss && @boss[:core_hp] > 0
                else
                  false
                end
        @lock_targets.delete_at(i) unless alive
        i -= 1
      end
    end

    def scan_lock_target
      best = nil
      best_d = 18.0

      # 通常敵走査
      i = 0
      while i < @enemies.length
        e = @enemies[i]
        if e[:hp] > 0 && e[:z] < -12.0 && e[:z] > -170.0 && !already_locked?(:enemy, e)
          dx = e[:x] - @px
          dy = e[:y] - @py
          d = Math.sqrt(dx * dx + dy * dy)
          if d < best_d
            best_d = d
            best = { kind: :enemy, ref: e }
          end
        end
        i += 1
      end

      # ボス部位走査
      if best.nil? && @boss
        wings = @boss[:wings]
        wi = 0
        while wi < wings.length
          w = wings[wi]
          if w[:hp] > 0 && !already_locked?(:boss_wing, w)
            best = { kind: :boss_wing, ref: w }
            break
          end
          wi += 1
        end
        if best.nil? && !already_locked?(:boss_core, @boss)
          best = { kind: :boss_core, ref: @boss }
        end
      end

      if best
        @lock_targets << best
        @audio.play_lock
      end
    end

    def already_locked?(kind, ref)
      i = 0
      while i < @lock_targets.length
        t = @lock_targets[i]
        return true if t[:kind] == kind && t[:ref].equal?(ref)
        i += 1
      end
      false
    end

    def fire_homing_missiles
      i = 0
      while i < @lock_targets.length
        t = @lock_targets[i]
        side = (i % 2 == 0) ? -1.0 : 1.0
        @missiles << {
          x: @px + side * 2.1,
          y: @py - 0.3,
          z: -1.5,
          vx: side * (16.0 + (i / 2) * 8.0),
          vy: 7.5 + (i % 2) * 4.0,
          vz: -95.0,
          target: t,
          life: 130,
          smoke_cd: 0
        }
        i += 1
      end
      @audio.play_missile
    end

    def update_spawner
      # ボス到達チェック
      if @boss.nil? && @distance >= BOSS_DISTANCE
        spawn_boss
        return
      end

      return if @boss

      # 敵編隊スポーン
      if @distance >= @next_wave_dist
        pattern = @rng.rand(4)
        case pattern
        when 0
          spawn_v_formation
        when 1
          spawn_wave_squad
        when 2
          spawn_ground_turrets
        else
          spawn_cruiser_escort
        end
        base_gap = @sector_index == 0 ? 310.0 : (@sector_index == 1 ? 265.0 : 235.0)
        @next_wave_dist = @distance + base_gap + @rng.rand * 90.0
      end

      # 構造物 (巨大ゲートアーチ / 岩柱)
      if @distance >= @next_prop_dist
        if @rng.rand < 0.42
          spawn_arch(-285.0)
        else
          spawn_rock_cluster(-285.0)
        end
        @next_prop_dist = @distance + 290.0 + @rng.rand * 120.0
      end

      # エネルギー回復リング
      if @distance >= @next_ring_dist
        @rings << {
          x: (@rng.rand * 2.0 - 1.0) * 9.5,
          y: 3.4 + @rng.rand * 5.2,
          z: -265.0,
          passed: false
        }
        @next_ring_dist = @distance + 740.0 + @rng.rand * 240.0
      end
    end

    def spawn_v_formation
      cx = (@rng.rand * 2.0 - 1.0) * 6.5
      cy = 4.2 + @rng.rand * 4.5
      offsets = [[0.0, 0.0, 0.0], [-4.2, 0.8, -14.0], [4.2, 0.8, -14.0], [-8.2, 1.5, -28.0], [8.2, 1.5, -28.0]]
      i = 0
      while i < offsets.length
        o = offsets[i]
        @enemies << {
          id: @next_enemy_id, kind: :fighter,
          x: cx + o[0], y: cy + o[1], z: -220.0 + o[2],
          base_x: cx + o[0], base_y: cy + o[1],
          vx: 0.0, vy: 0.0, vz: 64.0,
          hp: 2, max_hp: 2, radius: 2.3,
          hit_flash: 0.0, fire_cd: 38 + i * 11,
          phase: i * 0.7, score: 250
        }
        @next_enemy_id += 1
        i += 1
      end
    end

    def spawn_wave_squad
      side = (@rng.rand < 0.5) ? -1.0 : 1.0
      i = 0
      while i < 4
        @enemies << {
          id: @next_enemy_id, kind: :fighter,
          x: side * 12.0, y: 4.5 + i * 1.1, z: -210.0 - i * 18.0,
          base_x: 0.0, base_y: 4.5 + i * 0.8,
          vx: -side * 4.0, vy: 0.0, vz: 58.0,
          hp: 2, max_hp: 2, radius: 2.3,
          hit_flash: 0.0, fire_cd: 34 + i * 15,
          phase: i * 1.1, score: 300, weave: true
        }
        @next_enemy_id += 1
        i += 1
      end
    end

    def spawn_ground_turrets
      i = 0
      while i < 3
        tx = (i - 1) * 9.5 + (@rng.rand * 2.0 - 1.0) * 1.8
        @enemies << {
          id: @next_enemy_id, kind: :turret,
          x: tx, y: 1.1, z: -230.0 - i * 24.0,
          base_x: tx, base_y: 1.1,
          vx: 0.0, vy: 0.0, vz: 0.0,
          hp: 4, max_hp: 4, radius: 2.8,
          hit_flash: 0.0, fire_cd: 36 + i * 14,
          phase: 0.0, score: 450
        }
        @next_enemy_id += 1
        i += 1
      end
    end

    def spawn_cruiser_escort
      cx = (@rng.rand * 2.0 - 1.0) * 6.0
      cy = 6.2 + @rng.rand * 2.4
      @enemies << {
        id: @next_enemy_id, kind: :cruiser,
        x: cx, y: cy, z: -245.0,
        base_x: cx, base_y: cy,
        vx: 0.0, vy: 0.0, vz: 32.0,
        hp: 16, max_hp: 16, radius: 4.8,
        hit_flash: 0.0, fire_cd: 42,
        phase: 0.0, score: 1200
      }
      @next_enemy_id += 1

      # 護衛機 2 機
      [-8.0, 8.0].each do |ox|
        @enemies << {
          id: @next_enemy_id, kind: :fighter,
          x: cx + ox, y: cy - 1.2, z: -235.0,
          base_x: cx + ox, base_y: cy - 1.2,
          vx: 0.0, vy: 0.0, vz: 52.0,
          hp: 2, max_hp: 2, radius: 2.3,
          hit_flash: 0.0, fire_cd: 30,
          phase: ox * 0.2, score: 300
        }
        @next_enemy_id += 1
      end
    end

    def spawn_arch(z)
      @props << { kind: :arch, x: 0.0, y: 0.0, z: z, nearmiss: false }
    end

    def spawn_rock_cluster(z)
      count = 1 + @rng.rand(2)
      i = 0
      while i < count
        rx = (@rng.rand * 2.0 - 1.0) * 14.0
        @props << {
          kind: :rock,
          x: rx, y: 0.0, z: z - i * 32.0,
          scale: 0.85 + @rng.rand * 0.55,
          ry: @rng.rand * 360.0,
          nearmiss: false
        }
        i += 1
      end
    end

    def spawn_boss
      @boss = {
        x: 0.0, y: 12.0, z: -185.0,
        target_z: -54.0,
        core_hp: 110, core_max_hp: 110,
        phase: 0.0, hit_flash: 0.0, fire_cd: 80,
        shield_active: true,
        wings: [
          { side: -1.0, ox: -10.5, oy: -0.4, hp: 46, max_hp: 46, hit_flash: 0.0, fire_cd: 62 },
          { side:  1.0, ox:  10.5, oy: -0.4, hp: 46, max_hp: 46, hit_flash: 0.0, fire_cd: 78 }
        ]
      }
      @warning_timer = 180
      show_comm(:boss, 240)
      @audio.play_warning
    end

    def update_mesas
      dz = @speed * DT
      i = 0
      while i < @mesas.length
        m = @mesas[i]
        m[:z] += dz
        if m[:z] > 30.0
          m[:z] -= 480.0
          side = (i % 2 == 0) ? -1.0 : 1.0
          m[:x] = side * (36.0 + @rng.rand * 30.0)
          m[:sy] = 0.7 + @rng.rand * 1.9
        end
        i += 1
      end
    end

    def update_streaks
      dz = @speed * DT * (1.35 + @boost_amount * 0.75)
      i = 0
      while i < @streaks.length
        st = @streaks[i]
        st[:z] += dz
        if st[:z] > 22.0
          ang = @rng.rand * TWO_PI
          rad = 6.0 + @rng.rand * 26.0
          st[:x] = Math.cos(ang) * rad
          st[:y] = 1.6 + @rng.rand * 16.0
          st[:z] = -220.0 - @rng.rand * 40.0
          st[:len] = 0.8 + @rng.rand * 1.7
        end
        i += 1
      end
    end

    def update_props_only
      dz = @speed * DT
      i = @props.length - 1
      while i >= 0
        p = @props[i]
        p[:z] += dz
        @props.delete_at(i) if p[:z] > 26.0
        i -= 1
      end
    end

    def update_props
      dz = @speed * DT
      i = @props.length - 1
      while i >= 0
        p = @props[i]
        p[:z] += dz
        if p[:kind] == :rock && p[:z] > -4.0 && p[:z] < 4.0
          rad = 2.6 * p[:scale]
          h = 15.0 * p[:scale]
          if @py < h
            dist_x = (@px - p[:x]).abs
            if dist_x < rad + 0.9
              take_damage(18, "IMPACT!")
              p[:nearmiss] = true
            elsif !p[:nearmiss] && dist_x < rad + 3.8
              p[:nearmiss] = true
              add_score(400, @px, @py + 1.8, -2.0, "NEAR MISS!", [255, 224, 96, 255])
              @audio.play_nearmiss
              @shake_amount = 0.45 if @shake_amount < 0.45
              show_comm(:nearmiss, 100) if @rng.rand < 0.35
            end
          end
        elsif p[:kind] == :arch && p[:z] > -3.5 && p[:z] < 3.5
          # 左右柱 (±12.2) または上部横梁 (y: 16.5) との衝突
          if (@px.abs > 10.6 && @px.abs < 14.2 && @py < 17.5) || (@px.abs < 13.5 && @py > 14.8 && @py < 18.2)
            take_damage(16, "GRAZE!")
          elsif !p[:nearmiss] && @px.abs < 10.2 && @py < 14.2
            p[:nearmiss] = true
            add_score(200, @px, @py + 1.8, -2.0, "GATE +200", [128, 240, 255, 255])
          end
        end
        @props.delete_at(i) if p[:z] > 26.0
        i -= 1
      end
    end

    def update_rings
      dz = @speed * DT
      i = @rings.length - 1
      while i >= 0
        r = @rings[i]
        r[:z] += dz
        if !r[:passed] && r[:z] > -4.5 && r[:z] < 4.5
          dx = @px - r[:x]
          dy = @py - r[:y]
          if dx * dx + dy * dy < 16.0
            r[:passed] = true
            @hp = [@hp + 20, @max_hp].min
            @boost_energy = [@boost_energy + 40.0, 100.0].min
            add_score(1000, r[:x], r[:y] + 1.5, -2.0, "SHIELD +20", [92, 255, 198, 255])
            @audio.play_ring
          end
        end
        @rings.delete_at(i) if r[:z] > 24.0 || r[:passed]
        i -= 1
      end
    end

    def update_enemies
      i = @enemies.length - 1
      while i >= 0
        e = @enemies[i]
        e[:hit_flash] = StratoVanguard.lerp_f(e[:hit_flash], 0.0, 0.22)
        e[:phase] += DT * 2.6

        if e[:kind] == :turret
          e[:z] += @speed * DT
        elsif e[:weave]
          e[:z] += e[:vz] * DT
          e[:x] = Math.sin(e[:phase]) * 11.5
          e[:y] = e[:base_y] + Math.cos(e[:phase] * 1.4) * 1.8
        else
          e[:z] += e[:vz] * DT
          if e[:kind] == :fighter
            e[:x] = e[:base_x] + Math.sin(e[:phase]) * 2.2
            e[:y] = e[:base_y] + Math.cos(e[:phase] * 0.8) * 1.0
          end
        end

        # 敵射撃
        e[:fire_cd] -= 1
        if e[:fire_cd] <= 0 && e[:z] < -20.0 && e[:z] > -165.0
          spawn_enemy_bolt(e[:x], e[:y] + (e[:kind] == :turret ? 1.2 : 0.0), e[:z] + 1.5, e[:kind] == :cruiser ? 98.0 : 88.0)
          e[:fire_cd] = e[:kind] == :cruiser ? 44 : 68
        end

        if e[:z] > 18.0 || e[:hp] <= 0
          @enemies.delete_at(i)
        end
        i -= 1
      end
    end

    def update_boss
      return unless @boss
      b = @boss
      b[:phase] += DT
      b[:hit_flash] = StratoVanguard.lerp_f(b[:hit_flash], 0.0, 0.2)

      # 登場アプローチ & 8の字ホバリング
      b[:z] = StratoVanguard.lerp_f(b[:z], b[:target_z], 0.025)
      b[:x] = Math.sin(b[:phase] * 0.55) * 9.5
      b[:y] = 6.8 + Math.sin(b[:phase] * 1.1) * 2.2

      alive_wings = 0
      wi = 0
      while wi < b[:wings].length
        w = b[:wings][wi]
        w[:hit_flash] = StratoVanguard.lerp_f(w[:hit_flash], 0.0, 0.2)
        if w[:hp] > 0
          alive_wings += 1
          w[:fire_cd] -= 1
          if w[:fire_cd] <= 0 && b[:z] > -85.0
            wx = b[:x] + w[:ox]
            wy = b[:y] + w[:oy]
            spawn_enemy_bolt(wx, wy, b[:z] + 2.5, 92.0)
            w[:fire_cd] = 64
          end
        end
        wi += 1
      end

      if b[:shield_active] && alive_wings == 0
        b[:shield_active] = false
        show_comm(:wings_down, 190)
        @shake_amount = 1.0
      end

      # コア弾幕
      b[:fire_cd] -= 1
      if b[:fire_cd] <= 0 && b[:z] > -85.0
        if b[:shield_active]
          spawn_enemy_bolt(b[:x] - 2.0, b[:y], b[:z] + 3.0, 96.0)
          spawn_enemy_bolt(b[:x] + 2.0, b[:y], b[:z] + 3.0, 96.0)
          b[:fire_cd] = 68
        else
          # シールド解除後は 3way で激しい攻防
          [-5.5, 0.0, 5.5].each do |spread|
            spawn_enemy_bolt(b[:x], b[:y], b[:z] + 3.0, 102.0, spread, 0.0)
          end
          b[:fire_cd] = 48
        end
      end
    end

    def spawn_enemy_bolt(x, y, z, speed, off_x = 0.0, off_y = 0.0)
      dx = (@px + off_x) - x
      dy = (@py + off_y) - y
      dz = PLAYER_Z - z
      len = Math.sqrt(dx * dx + dy * dy + dz * dz)
      return if len < 1.0e-5
      inv = speed / len
      @enemy_bolts << {
        x: x, y: y, z: z,
        vx: dx * inv, vy: dy * inv, vz: dz * inv,
        life: 160, reflected: false
      }
    end

    def update_lasers
      i = @lasers.length - 1
      while i >= 0
        l = @lasers[i]
        l[:x] += l[:vx] * DT
        l[:y] += l[:vy] * DT
        l[:z] += l[:vz] * DT
        l[:life] -= 1

        hit = check_projectile_hit(l[:x], l[:y], l[:z], 1.6, 1)
        if hit || l[:life] <= 0 || l[:z] < -260.0
          @lasers.delete_at(i)
        end
        i -= 1
      end
    end

    def update_missiles
      i = @missiles.length - 1
      while i >= 0
        m = @missiles[i]
        m[:life] -= 1
        m[:smoke_cd] -= 1

        # ターゲット位置へホーミング誘導
        tx = nil; ty = nil; tz = nil
        tgt = m[:target]
        if tgt && tgt[:kind] == :enemy && tgt[:ref][:hp] > 0
          tx = tgt[:ref][:x]; ty = tgt[:ref][:y]; tz = tgt[:ref][:z]
        elsif tgt && tgt[:kind] == :boss_wing && tgt[:ref][:hp] > 0 && @boss
          tx = @boss[:x] + tgt[:ref][:ox]; ty = @boss[:y] + tgt[:ref][:oy]; tz = @boss[:z]
        elsif tgt && tgt[:kind] == :boss_core && @boss
          tx = @boss[:x]; ty = @boss[:y]; tz = @boss[:z]
        end

        if tx
          dx = tx - m[:x]; dy = ty - m[:y]; dz = tz - m[:z]
          len = Math.sqrt(dx * dx + dy * dy + dz * dz)
          if len > 0.1
            spd = 175.0
            m[:vx] = StratoVanguard.lerp_f(m[:vx], dx / len * spd, 0.18)
            m[:vy] = StratoVanguard.lerp_f(m[:vy], dy / len * spd, 0.18)
            m[:vz] = StratoVanguard.lerp_f(m[:vz], dz / len * spd, 0.18)
          end
        end

        m[:x] += m[:vx] * DT
        m[:y] += m[:vy] * DT
        m[:z] += m[:vz] * DT

        if m[:smoke_cd] <= 0
          m[:smoke_cd] = 1
          @smoke << { x: m[:x], y: m[:y], z: m[:z], size: 0.7, life: 22, max_life: 22, color: [235, 240, 250] }
        end

        hit = check_projectile_hit(m[:x], m[:y], m[:z], 2.8, 5)
        if hit
          spawn_explosion(m[:x], m[:y], m[:z], 1.1)
          @missiles.delete_at(i)
        elsif m[:life] <= 0 || m[:z] < -260.0
          @missiles.delete_at(i)
        end
        i -= 1
      end
    end

    def check_projectile_hit(px, py, pz, radius, dmg)
      # 通常敵
      ei = @enemies.length - 1
      while ei >= 0
        e = @enemies[ei]
        if e[:hp] > 0
          dx = px - e[:x]; dy = py - e[:y]; dz = pz - e[:z]
          rr = radius + e[:radius]
          if dz.abs < 9.0 && (dx * dx + dy * dy) < rr * rr
            e[:hp] -= dmg
            e[:hit_flash] = 1.0
            if e[:hp] <= 0
              add_score(e[:score], e[:x], e[:y] + 1.5, e[:z])
              spawn_explosion(e[:x], e[:y], e[:z], e[:kind] == :cruiser ? 2.4 : 1.2)
              @audio.play_explode
              @shake_amount = 0.55 if e[:kind] == :cruiser && @shake_amount < 0.55
            else
              @audio.play_hit
            end
            return true
          end
        end
        ei -= 1
      end

      # ボス判定
      if @boss
        b = @boss
        wi = 0
        while wi < b[:wings].length
          w = b[:wings][wi]
          if w[:hp] > 0
            wx = b[:x] + w[:ox]; wy = b[:y] + w[:oy]
            dx = px - wx; dy = py - wy; dz = pz - b[:z]
            if dz.abs < 8.5 && dx.abs < 5.6 + radius && dy.abs < 2.2 + radius
              w[:hp] -= dmg
              w[:hit_flash] = 1.0
              if w[:hp] <= 0
                w[:hp] = 0
                add_score(3000, wx, wy + 2.0, b[:z], "WING DESTROYED!", [255, 224, 96, 255])
                spawn_explosion(wx, wy, b[:z], 3.0)
                @audio.play_explode
                @shake_amount = 1.1
              else
                @audio.play_hit
              end
              return true
            end
          end
          wi += 1
        end

        # 中央コア
        dx = px - b[:x]; dy = py - b[:y]; dz = pz - b[:z]
        if dz.abs < 9.0 && (dx * dx + dy * dy) < (4.4 + radius) * (4.4 + radius)
          eff_dmg = b[:shield_active] ? 0 : dmg
          if eff_dmg > 0
            b[:core_hp] -= eff_dmg
            b[:hit_flash] = 1.0
            @audio.play_hit
            if b[:core_hp] <= 0
              defeat_boss
            end
          else
            @audio.play_hit
          end
          return true
        end
      end

      false
    end

    def defeat_boss
      b = @boss
      @boss = nil
      @state = :clear
      @clear_timer = 0
      add_score(10000, b[:x], b[:y] + 2.0, b[:z], "FORTRESS DOWN!", [110, 255, 190, 255])
      i = 0
      while i < 6
        spawn_explosion(
          b[:x] + (@rng.rand * 2.0 - 1.0) * 8.0,
          b[:y] + (@rng.rand * 2.0 - 1.0) * 4.5,
          b[:z] + (@rng.rand * 2.0 - 1.0) * 4.0,
          2.6 + @rng.rand * 1.4
        )
        i += 1
      end
      @audio.play_explode
      @shake_amount = 1.6
      show_comm(:victory, 320)
    end

    def update_enemy_bolts
      i = @enemy_bolts.length - 1
      while i >= 0
        b = @enemy_bolts[i]
        b[:x] += b[:vx] * DT
        b[:y] += b[:vy] * DT
        b[:z] += b[:vz] * DT
        b[:life] -= 1

        if !b[:reflected] && b[:z] > -3.5 && b[:z] < 3.5
          dx = b[:x] - @px; dy = b[:y] - @py
          d2 = dx * dx + dy * dy
          if @roll_timer > 0 && d2 < 10.5
            # バレルロールで跳ね返し！
            b[:reflected] = true
            b[:vx] = -b[:vx] * 1.3 + (@rng.rand - 0.5) * 18.0
            b[:vy] = -b[:vy] * 1.3 + (@rng.rand - 0.5) * 12.0
            b[:vz] = -180.0
            add_score(150, @px, @py + 1.6, -1.5, "REFLECT!", [120, 244, 255, 255])
            @audio.play_hit
          elsif d2 < 2.2
            take_damage(12, "HIT!")
            @enemy_bolts.delete_at(i)
            i -= 1
            next
          end
        elsif b[:reflected]
          if check_projectile_hit(b[:x], b[:y], b[:z], 1.8, 3)
            @enemy_bolts.delete_at(i)
            i -= 1
            next
          end
        end

        if b[:life] <= 0 || b[:z] > 18.0 || b[:z] < -220.0
          @enemy_bolts.delete_at(i)
        end
        i -= 1
      end
    end

    def take_damage(amount, label)
      return if @invuln_timer > 0 || @state != :playing
      eff = (@roll_timer > 0) ? (amount / 2) : amount
      @hp -= eff
      @combo = 0
      @invuln_timer = 46
      @damage_flash = 0.85
      @shake_amount = 1.2
      @popups << { x: @px, y: @py + 1.8, z: -2.0, text: label, color: [255, 110, 120, 255], life: 36, max_life: 36 }
      @audio.play_damage
    end

    def spawn_explosion(x, y, z, scale = 1.0)
      @explosions << { x: x, y: y, z: z, scale: scale, life: 32, max_life: 32 }
      count = (8 * scale).to_i
      count = 6 if count < 6
      count = 16 if count > 16
      i = 0
      while i < count
        ang = @rng.rand * TWO_PI
        elev = (@rng.rand * 2.0 - 0.6) * 1.2
        spd = (10.0 + @rng.rand * 22.0) * scale
        @debris << {
          x: x, y: y, z: z,
          vx: Math.cos(ang) * spd,
          vy: Math.sin(elev) * spd + 6.0,
          vz: Math.sin(ang) * spd * 0.7 + 16.0,
          rx: @rng.rand * 360.0, ry: @rng.rand * 360.0,
          vrx: (@rng.rand * 2.0 - 1.0) * 320.0,
          vry: (@rng.rand * 2.0 - 1.0) * 320.0,
          scale: (0.6 + @rng.rand * 0.8) * scale,
          life: 40 + @rng.rand(24)
        }
        i += 1
      end
    end

    def update_explosions
      i = @explosions.length - 1
      while i >= 0
        ex = @explosions[i]
        ex[:z] += @speed * DT * 0.18
        ex[:life] -= 1
        @explosions.delete_at(i) if ex[:life] <= 0
        i -= 1
      end
    end

    def update_debris
      i = @debris.length - 1
      while i >= 0
        d = @debris[i]
        d[:x] += d[:vx] * DT
        d[:y] += d[:vy] * DT
        d[:z] += d[:vz] * DT
        d[:vy] -= 28.0 * DT
        d[:rx] += d[:vrx] * DT
        d[:ry] += d[:vry] * DT
        d[:life] -= 1
        @debris.delete_at(i) if d[:life] <= 0 || d[:y] < -2.0
        i -= 1
      end
    end

    def update_smoke
      i = @smoke.length - 1
      while i >= 0
        s = @smoke[i]
        s[:size] += DT * 4.2
        s[:z] += @speed * DT * 0.25
        s[:life] -= 1
        @smoke.delete_at(i) if s[:life] <= 0
        i -= 1
      end
    end

    def update_popups
      i = @popups.length - 1
      while i >= 0
        p = @popups[i]
        p[:y] += DT * 2.8
        p[:life] -= 1
        @popups.delete_at(i) if p[:life] <= 0
        i -= 1
      end
    end
  end
end
