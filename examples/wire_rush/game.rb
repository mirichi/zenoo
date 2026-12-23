# frozen_string_literal: true

module WireRush
  # ==============================================================================
  # ゲーム本体（状態・物理・ワールド生成・マルチパスFBO描画）
  # ==============================================================================
  class Game
    def initialize(sound_bank)
      @sound = sound_bank
      @frame = 0
      @time = 0.0
      @mode = :title
      @over_timer = 0
      @new_record = false

      # カメラ設定
      @camera = Camera.new(
        x: START_X + 240.0,
        y: 360.0,
        width: SCREEN_W,
        height: SCREEN_H
      )
      Window.camera = @camera
      @zoom = 1.0
      @zoom_punch = 0.0

      # マルチパス FBO（シーン + 2ラウンド・セパラブルブルーム）
      @scene_fbo    = Image.new(SCREEN_W, SCREEN_H)
      @bloom_bright = Image.new(BLOOM_W, BLOOM_H)
      @bloom_h1     = Image.new(BLOOM_W, BLOOM_H)
      @bloom_v1     = Image.new(BLOOM_W, BLOOM_H)
      @bloom_h2     = Image.new(BLOOM_W, BLOOM_H)
      @bloom_v2     = Image.new(BLOOM_W, BLOOM_H)

      # カスタム GLSL シェーダー
      @debris_shader       = Shader.new(DEBRIS_VERT, DEBRIS_FRAG)
      @bloom_bright_shader = Shader.new(BLOOM_BRIGHT_FRAG)
      @bloom_blur_shader   = Shader.new(BLOOM_BLUR_FRAG)
      @composite_shader    = Shader.new(COMPOSITE_FRAG)

      # GPU Instancing 大量破片プール（1 ドローコール・最大 4,096 破片）
      @debris = GpuDebrisPool.new(@debris_shader)

      # 2D ボーン階層 + 2関節 IK サイバーランナー
      @runner = RunnerRig.new

      # 衝撃波 UV uniform 用固定長配列（vec4 x 4 = 16 floats）
      @sw_uv_arr = Array.new(16, 0.0)
      @vel_dir_vec = [1.0, 0.0]

      # プレイヤー軌跡リボン
      @ribbon = Ribbon.new(
        max_points: 28,
        width: 18.0,
        fade: true,
        taper: true,
        start_alpha: 205.0,
        end_alpha: 0.0,
        color: MINT,
        blend: :add
      )

      # 火花・オーブ取得・壁粉砕・死亡爆発用 GPU パーティクル
      @spark_emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 1200,
        emitting: false,
        lifetime: 22.0,
        lifetime_var: 10.0,
        speed: 4.5,
        speed_var: 2.8,
        spread: 360.0,
        gravity_y: 0.18,
        drag: 0.05,
        start_size: 8.0,
        end_size: 1.5,
        size_var: 0.4,
        shape: :circle,
        blend: :add,
        fade_out: 0.4
      )

      @burst_emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 1800,
        emitting: false,
        lifetime: 38.0,
        lifetime_var: 18.0,
        speed: 7.5,
        speed_var: 4.5,
        spread: 360.0,
        gravity_y: 0.14,
        drag: 0.04,
        start_size: 14.0,
        end_size: 2.0,
        size_var: 0.45,
        shape: :circle,
        blend: :add,
        fade_out: 0.45
      )

      # ベストスコア読込
      saved = Browser.storage_get(BEST_STORAGE_KEY)
      @best_score = saved.nil? ? 0 : saved.to_i
      @best_score = 0 if @best_score < 0

      # 視差背景ビルの固定シルエット
      @far_bldg_h = []
      @far_bldg_w = []
      @near_bldg_h = []
      @near_bldg_w = []
      @near_bldg_lit = []
      init_city_silhouette

      # スピードライン（スクリーン座標・並列配列）
      @sl_x = []
      @sl_y = []
      @sl_mul = []
      @sl_len = []
      init_speed_lines

      # ワールド配列の初期化
      @anc_x = []
      @anc_y = []
      @orb_x = []
      @orb_y = []
      @orb_alive = []
      @gate_x = []
      @gate_y1 = []
      @gate_y2 = []
      @gate_base_y1 = []
      @gate_len = []
      @gate_phase = []
      @gate_moving = []

      # 破壊可能ウォール配列
      @wall_x = []
      @wall_crack = []
      @wall_alive = []

      # ブーストリング配列
      @ring_x = []
      @ring_y = []
      @ring_alive = []

      # 衝撃波リング配列（ワールド描画 + 画面空間屈折の共通ソース）
      @sw_x = []
      @sw_y = []
      @sw_r = []
      @sw_vr = []
      @sw_life = []
      @sw_max = []
      @sw_col = []

      # ポップアップ文字配列
      @pop_x = []
      @pop_y = []
      @pop_vy = []
      @pop_life = []
      @pop_max = []
      @pop_text = []
      @pop_color = []

      # プレイヤー状態
      @x = START_X
      @y = START_Y
      @ox = START_X - START_VX
      @oy = START_Y - START_VY
      @px = START_X
      @py = START_Y
      @attached = false
      @ax = 0.0
      @ay = 0.0
      @rope_len = 0.0
      @target_idx = -1
      @max_x = START_X
      @orb_score = 0
      @dist_m = 0
      @combo = 0
      @combo_timer = 0
      @chain = 0
      @smash_count = 0
      @max_kmh = 0
      @sonic_armed = true
      @hitstop = 0
      @flash = 0.0
      @banner_text = ""
      @banner_life = 0
      @banner_color = WHITE
      @anchor_count = 0
      @anc_since_wall = 0
      @next_wall_gap = 5
      @last_anc_x = 0.0
      @last_anc_y = 0.0
      @spd = 0.0
      @kmh = 0

      reset_game(false)
    end

    def update
      @frame += 1
      @time += FIXED_DT

      if Input.key_push?(:m)
        @sound.toggle_mute!
      end

      # ヒットストップ中はシェイク更新のみ行い、他は停止
      if @hitstop > 0
        @hitstop -= 1
        @camera.update
        return
      end

      if @mode == :title
        update_title
      elsif @mode == :play
        update_play
      else
        update_over
      end

      @spark_emitter.update
      @burst_emitter.update
      update_shockwaves
      update_popups
      update_speed_lines
      update_fx_timers
      update_camera
    end

    def draw
      spd_k = (@spd - 16.0) / 42.0
      spd_k = 0.0 if spd_k < 0.0
      spd_k = 1.0 if spd_k > 1.0

      # [Pass 1] メインシーンを scene_fbo へ描画
      Image.render_to(@scene_fbo) do
        Window.clear([6, 8, 22, 255])

        draw_sky
        draw_city_layer(@far_bldg_w, @far_bldg_h, nil, 0.14, [16, 20, 44, 255], [40, 85, 150, 90])
        draw_city_layer(@near_bldg_w, @near_bldg_h, @near_bldg_lit, 0.32, [9, 12, 28, 255], [200, 55, 190, 85])

        Window.camera(@camera) do
          draw_ceiling_line
          draw_abyss_line
          draw_gates
          draw_walls
          draw_rings
          draw_orbs
          draw_anchors
          draw_aim_and_wire
          @debris.draw(@time, @camera)
          @ribbon.draw
          @runner.draw(@spd, wall_rush?) if @mode != :over
          draw_shockwaves
          @spark_emitter.draw
          @burst_emitter.draw
          draw_popups
        end
      end

      # [Pass 2..6] 2ラウンド・セパラブルガウスブルーム (320x180)
      Image.render_to(@bloom_bright) do
        Window.clear([0, 0, 0, 255])
        Window.draw(
          0, 0, @scene_fbo,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @bloom_bright_shader,
          blend: :none,
          camera: false,
          uniforms: { u_threshold: 0.44 }
        )
      end
      Image.render_to(@bloom_h1) do
        Window.clear([0, 0, 0, 255])
        Window.draw(
          0, 0, @bloom_bright,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @bloom_blur_shader,
          blend: :none,
          camera: false,
          uniforms: { u_texel_step: [1.0 / BLOOM_W.to_f, 0.0] }
        )
      end
      Image.render_to(@bloom_v1) do
        Window.clear([0, 0, 0, 255])
        Window.draw(
          0, 0, @bloom_h1,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @bloom_blur_shader,
          blend: :none,
          camera: false,
          uniforms: { u_texel_step: [0.0, 1.0 / BLOOM_H.to_f] }
        )
      end
      Image.render_to(@bloom_h2) do
        Window.clear([0, 0, 0, 255])
        Window.draw(
          0, 0, @bloom_v1,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @bloom_blur_shader,
          blend: :none,
          camera: false,
          uniforms: { u_texel_step: [2.2 / BLOOM_W.to_f, 0.0] }
        )
      end
      Image.render_to(@bloom_v2) do
        Window.clear([0, 0, 0, 255])
        Window.draw(
          0, 0, @bloom_h2,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @bloom_blur_shader,
          blend: :none,
          camera: false,
          uniforms: { u_texel_step: [0.0, 2.2 / BLOOM_H.to_f] }
        )
      end

      # 衝撃波を UV 空間へ投影（最大 4 本）
      pack_shockwave_uniforms
      vx = @x - @ox
      vy = @y - @oy
      if @spd > 0.5
        @vel_dir_vec[0] = vx / @spd
        @vel_dir_vec[1] = vy / @spd
      else
        @vel_dir_vec[0] = 1.0
        @vel_dir_vec[1] = 0.0
      end

      flash_norm = @flash / 255.0
      flash_norm = 0.0 if flash_norm < 0.0
      flash_norm = 1.0 if flash_norm > 1.0
      bloom_str = 0.68 + spd_k * 0.28 + flash_norm * 0.30

      # [Pass 7] 最終コンポジット（衝撃波屈折 + 放射状ブラー + 色収差 + Bloom + ACES）
      Window.without_camera do
        Window.clear([4, 6, 16, 255])
        Window.draw(
          0, 0, @scene_fbo,
          width: SCREEN_W, height: SCREEN_H,
          anchor: :top_left,
          shader: @composite_shader,
          blend: :none,
          camera: false,
          uniforms: {
            u_bloom_tex:  @bloom_v2,
            u_shockwaves: @sw_uv_arr.pack("f*"),
            u_fx:         [spd_k, flash_norm, bloom_str, @time],
            u_vel_dir:    @vel_dir_vec
          }
        )

        # [Pass 8] クッキリ描画するスピードライン・バナー・HUD・オーバーレイ
        draw_speed_lines_overlay
        draw_banner
        draw_hud
        draw_title_overlay if @mode == :title
        draw_over_overlay if @mode == :over
      end
    end

    private

    def pack_shockwave_uniforms
      cz, cam_ox, cam_oy = @camera.view
      arr = @sw_uv_arr
      k = 0
      while k < 16
        arr[k] = 0.0
        k += 1
      end

      len = @sw_life.length
      cnt = 0
      i = len - 1
      while i >= 0 && cnt < 4
        ratio = @sw_life[i].to_f / @sw_max[i].to_f
        sx = @sw_x[i] * cz + cam_ox
        sy = @sw_y[i] * cz + cam_oy
        uv_x = sx / SCREEN_WF
        uv_y = sy / SCREEN_HF
        rad_uv = (@sw_r[i] * cz) / SCREEN_HF
        base = cnt * 4
        arr[base]     = uv_x
        arr[base + 1] = uv_y
        arr[base + 2] = rad_uv
        arr[base + 3] = ratio * 0.95
        cnt += 1
        i -= 1
      end
    end

    def init_city_silhouette
      # 決定的な擬似乱数（Random 固定シード）で再現可能なビル群を生成
      rng = Random.new(1234567)
      i = 0
      while i < 20
        w = 70.0 + rng.rand * 90.0
        h = 120.0 + rng.rand * 240.0
        @far_bldg_w << w
        @far_bldg_h << h
        i += 1
      end

      i = 0
      while i < 18
        w = 85.0 + rng.rand * 105.0
        h = 75.0 + rng.rand * 175.0
        lit = (rng.rand * 3.0).to_i
        lit = 2 if lit > 2
        @near_bldg_w << w
        @near_bldg_h << h
        @near_bldg_lit << lit
        i += 1
      end
    end

    def init_speed_lines
      rng = Random.new(7654321)
      i = 0
      while i < SPEED_LINE_COUNT
        @sl_x << (rng.rand * SCREEN_WF)
        @sl_y << (rng.rand * SCREEN_HF)
        @sl_mul << (0.65 + rng.rand * 0.95)
        @sl_len << (40.0 + rng.rand * 80.0)
        i += 1
      end
    end

    def reset_game(save_score_check)
      if save_score_check
        check_and_save_best
      end

      @x = START_X
      @y = START_Y
      @ox = START_X - START_VX
      @oy = START_Y - START_VY
      @px = START_X
      @py = START_Y
      @attached = false
      @ax = 0.0
      @ay = 0.0
      @rope_len = 0.0
      @target_idx = -1
      @max_x = START_X
      @orb_score = 0
      @dist_m = 0
      @combo = 0
      @combo_timer = 0
      @chain = 0
      @smash_count = 0
      @max_kmh = 0
      @sonic_armed = true
      @hitstop = 0
      @flash = 0.0
      @banner_text = ""
      @banner_life = 0
      @banner_color = WHITE
      @over_timer = 0
      @new_record = false
      @zoom = 1.0
      @zoom_punch = 0.0

      @anc_x.clear
      @anc_y.clear
      @orb_x.clear
      @orb_y.clear
      @orb_alive.clear
      @gate_x.clear
      @gate_y1.clear
      @gate_y2.clear
      @gate_base_y1.clear
      @gate_len.clear
      @gate_phase.clear
      @gate_moving.clear
      @wall_x.clear
      @wall_crack.clear
      @wall_alive.clear
      @ring_x.clear
      @ring_y.clear
      @ring_alive.clear
      @sw_x.clear
      @sw_y.clear
      @sw_r.clear
      @sw_vr.clear
      @sw_life.clear
      @sw_max.clear
      @sw_col.clear
      @pop_x.clear
      @pop_y.clear
      @pop_vy.clear
      @pop_life.clear
      @pop_max.clear
      @pop_text.clear
      @pop_color.clear

      @debris.reset
      @spark_emitter.clear
      @burst_emitter.clear

      # 最初のアンカーを固定配置
      @anc_x << 420.0
      @anc_y << 200.0
      @last_anc_x = 420.0
      @last_anc_y = 200.0
      @anchor_count = 1
      @anc_since_wall = 0
      @next_wall_gap = 5 + rand(3)

      @camera.x = @x + 240.0
      @camera.y = 360.0
      @camera.zoom = 1.0
      @camera.update

      ensure_world_generated
      update_target
      @runner.reset(@x, @y)
      @ribbon.width = 18.0
      @ribbon.reset(@x, @y)
    end

    def update_title
      # タップまたは Space で即スタート（Web Audio BGM 自動再生解除も兼ねる）
      if Input.mouse_push?(:left) || Input.key_push?(:space)
        @mode = :play
        reset_game(false)
        @sound.ensure_bgm_playing
        @sound.play_shoot
        return
      end

      # 背景のオートパイロット
      update_target
      vx = @x - @ox
      vy = @y - @oy
      if !@attached
        if @target_idx >= 0 && (vy > -1.0 || @y > 410.0)
          press_wire(true)
        end
      else
        if @x > @ax + @rope_len * 0.35 && vy < 0.5
          release_wire(true)
        elsif vx < 0.5 && vy > 2.0
          release_wire(true)
        end
      end

      step_physics
      update_speed_metrics(false)
      update_gates
      update_walls(true)
      update_rings(true)
      update_orbs(false)
      ensure_world_generated
      cull_world
      update_runner_and_ribbon

      if @y > DEATH_Y || hit_gate?
        reset_game(false)
      end
    end

    def update_play
      update_target

      if Input.mouse_push?(:left) || Input.key_push?(:space)
        @sound.ensure_bgm_playing
        press_wire(false)
      elsif Input.mouse_release?(:left) || Input.key_release?(:space)
        release_wire(false)
      end

      # マウスとキー併用時・ヒットストップ後の解放漏れ防止
      if @attached && !Input.mouse_pressed?(:left) && !Input.key_pressed?(:space)
        release_wire(false)
      end

      step_physics
      update_speed_metrics(true)

      if @x > @max_x
        @max_x = @x
      end
      @dist_m = ((@max_x - START_X) * METERS_PER_PX).to_i
      @dist_m = 0 if @dist_m < 0

      if @combo > 0
        @combo_timer -= 1
        if @combo_timer <= 0
          @combo = 0
          @combo_timer = 0
        end
      end

      update_gates
      update_walls(false)
      update_rings(false)
      update_orbs(true)
      ensure_world_generated
      cull_world
      update_runner_and_ribbon

      if @y > DEATH_Y || hit_gate?
        trigger_death
      end
    end

    def update_over
      @over_timer += 1
      if @over_timer >= OVER_LOCK_FRAMES
        if Input.mouse_push?(:left) || Input.key_push?(:space)
          @mode = :play
          reset_game(false)
          @sound.ensure_bgm_playing
          @sound.play_shoot
        end
      end
    end

    def current_speed
      vx = @x - @ox
      vy = @y - @oy
      Math.sqrt(vx * vx + vy * vy)
    end

    def current_rope_max
      spd = current_speed
      s = spd > 50.0 ? 50.0 : spd
      ROPE_MAX + s * 5.0
    end

    def press_wire(silent)
      return if @attached
      if @target_idx >= 0
        @attached = true
        @ax = @anc_x[@target_idx]
        @ay = @anc_y[@target_idx]
        dx = @x - @ax
        dy = @y - @ay
        dist = Math.sqrt(dx * dx + dy * dy)
        rmax = current_rope_max
        dist = rmax if dist > rmax
        dist = ROPE_MIN if dist < ROPE_MIN
        @rope_len = dist
        unless silent
          @sound.play_shoot
          @sound.play_attach
          spawn_sparks(@ax, @ay, 16, CYAN)
        end
      else
        @sound.play_miss unless silent
      end
    end

    def release_wire(silent)
      return unless @attached
      @attached = false

      # 前方かつ上向き寄りで離したときにリリースキック加速
      vx = @x - @ox
      vy = @y - @oy
      if vx > 1.0 && vy < 1.0
        c = @chain > CHAIN_MAX ? CHAIN_MAX : @chain
        k = 1.0 + RELEASE_KICK_BASE + RELEASE_KICK_PER_CHAIN * c.to_f
        nvx = vx * k
        nvy = vy * k
        nspd = Math.sqrt(nvx * nvx + nvy * nvy)
        if nspd > MAX_SPEED
          sc = MAX_SPEED / nspd
          nvx *= sc
          nvy *= sc
        end
        @ox = @x - nvx
        @oy = @y - nvy
        @chain += 1
        unless silent
          if @chain >= 3
            spawn_popup(@x, @y - 26.0, "NICE x#{@chain}", CYAN)
            @sound.play_kick
          end
        end
      end

      unless silent
        @sound.play_release
        spawn_sparks(@runner.hand_x, @runner.hand_y, 8, MINT)
      end
    end

    def step_physics
      @px = @x
      @py = @y

      vx = @x - @ox
      vy = @y - @oy
      spd = Math.sqrt(vx * vx + vy * vy)
      damp = DAMP - spd * SPEED_DRAG
      damp = 0.95 if damp < 0.95
      vx *= damp
      vy *= damp

      spd = Math.sqrt(vx * vx + vy * vy)
      if spd > MAX_SPEED
        scale = MAX_SPEED / spd
        vx *= scale
        vy *= scale
      end

      @ox = @x
      @oy = @y
      @x += vx
      @y += vy + GRAVITY

      # 天井バウンス
      ceil_limit = CEILING_Y + PLAYER_RADIUS
      if @y < ceil_limit
        vy_old = @y - @oy
        @y = ceil_limit
        @oy = @y + vy_old * 0.3
      end

      if @attached
        @rope_len -= REEL
        @rope_len = ROPE_MIN if @rope_len < ROPE_MIN
        dx = @x - @ax
        dy = @y - @ay
        d = Math.sqrt(dx * dx + dy * dy)
        if d > @rope_len && d > 0.0001
          ratio = @rope_len / d
          @x = @ax + dx * ratio
          @y = @ay + dy * ratio
        end
      end
    end

    def update_speed_metrics(is_play)
      @spd = current_speed
      @kmh = (@spd * KMH_PER_SPEED).to_i

      if is_play && @kmh > @max_kmh
        @max_kmh = @kmh
      end

      if @kmh >= SONIC_KMH && @sonic_armed
        @sonic_armed = false
        trigger_banner("SONIC BOOM!!", MAGENTA)
        spawn_shockwave(@x, @y, 24.0, 26.0, 34, MAGENTA)
        spawn_shockwave(@x, @y, 12.0, 18.0, 26, WHITE)
        @flash = 95.0
        @camera.shake(12.0, 16)
        @sound.play_sonic if is_play
      elsif @kmh < SONIC_REARM_KMH
        @sonic_armed = true
      end
    end

    def update_runner_and_ribbon
      vx = @x - @ox
      vy = @y - @oy
      has_t = (@target_idx >= 0)
      tx = has_t ? @anc_x[@target_idx] : 0.0
      ty = has_t ? @anc_y[@target_idx] : 0.0
      @runner.update(@x, @y, vx, vy, @spd, @attached, @ax, @ay, has_t, tx, ty, wall_rush?, @frame)

      k = (@spd - 18.0) / 40.0
      k = 0.0 if k < 0.0
      k = 1.0 if k > 1.0
      @ribbon.width = 16.0 + k * 14.0
      @ribbon.push(@x, @y)
    end

    def wall_rush?
      return false if @spd < BREAK_SPEED
      i = 0
      len = @wall_x.length
      while i < len
        if @wall_alive[i]
          dist = @wall_x[i] - @x
          return true if dist > 0.0 && dist < 520.0
        end
        i += 1
      end
      false
    end

    def update_target
      spd = current_speed
      rmax = current_rope_max
      fwd_range = 560.0 + spd * 10.0
      best_idx = -1
      best_score = 9999999.0
      i = 0
      len = @anc_x.length
      while i < len
        ax = @anc_x[i]
        ay = @anc_y[i]
        rel_x = ax - @x
        if rel_x > -40.0 && rel_x < fwd_range && ay < @y + 60.0
          dx = rel_x
          dy = ay - @y
          dist = Math.sqrt(dx * dx + dy * dy)
          if dist <= rmax
            score = dist - rel_x * 0.6
            if score < best_score
              best_score = score
              best_idx = i
            end
          end
        end
        i += 1
      end
      @target_idx = best_idx
    end

    def current_difficulty
      d = @dist_m / 600.0
      d = 1.0 if d > 1.0
      d = 0.0 if d < 0.0
      d
    end

    def visible_half_w
      z = @camera.zoom
      z = 0.4 if z < 0.4
      SCREEN_WF * 0.5 / z
    end

    def ensure_world_generated
      limit_x = @camera.x + visible_half_w + ANCHOR_LOOKAHEAD
      while @last_anc_x < limit_x
        diff = current_difficulty
        is_wall_span = (@last_anc_x > WALL_START_X && @anc_since_wall >= @next_wall_gap)

        if is_wall_span
          gap_x = 520.0 + diff * 120.0
          nx = @last_anc_x + gap_x
          ny = 110.0 + rand * 260.0

          wx = @last_anc_x + gap_x * 0.62
          @wall_x << wx
          @wall_crack << 0
          @wall_alive << true

          # 壁の手前に加速用のブーストリングを配置
          rx = @last_anc_x + gap_x * 0.30
          ry = @last_anc_y + 230.0
          ry = 260.0 if ry < 260.0
          ry = 600.0 if ry > 600.0
          @ring_x << rx
          @ring_y << ry
          @ring_alive << true

          @anc_since_wall = 0
          @next_wall_gap = 5 + rand(3)
        else
          gap_x = 240.0 + rand * 100.0 + diff * 80.0
          nx = @last_anc_x + gap_x
          ny = 110.0 + rand * 290.0

          # オーブを連続する2つのアンカーの中点下に放物線状に3個配置
          mid_x = (@last_anc_x + nx) * 0.5
          mid_y = (@last_anc_y + ny) * 0.5 + 110.0
          mid_y = 560.0 if mid_y > 560.0
          mid_y = 200.0 if mid_y < 200.0
          k = -1
          while k <= 1
            ox = mid_x + k * 42.0
            oy = mid_y + (1.0 - (k * k).to_f) * 24.0
            @orb_x << ox
            @orb_y << oy
            @orb_alive << true
            k += 1
          end

          # 通常区間のブーストリング（確率配置）
          if rand < (0.20 + diff * 0.20)
            ry = mid_y + 45.0
            ry = 580.0 if ry > 580.0
            @ring_x << mid_x
            @ring_y << ry
            @ring_alive << true
          end

          # レーザーゲート（1500px以降、アンカー3本ごとに確率配置）
          if nx > GATE_START_X && (@anchor_count % 3) == 0
            prob = 0.45 + diff * 0.35
            if rand < prob
              gx = (@last_anc_x + nx) * 0.5 + (rand - 0.5) * 40.0
              glen = 120.0 + rand * 90.0 + diff * 50.0
              base_y1 = 150.0 + rand * (420.0 - glen)
              base_y1 = 130.0 if base_y1 < 130.0
              moving = diff > 0.5
              @gate_x << gx
              @gate_y1 << base_y1
              @gate_y2 << (base_y1 + glen)
              @gate_base_y1 << base_y1
              @gate_len << glen
              @gate_phase << (rand * 6.2831853)
              @gate_moving << moving
            end
          end

          @anc_since_wall += 1
        end

        @anc_x << nx
        @anc_y << ny
        @last_anc_x = nx
        @last_anc_y = ny
        @anchor_count += 1
      end
    end

    def cull_world
      left_limit = @camera.x - visible_half_w - ANCHOR_CULL

      while @anc_x.length > 0 && @anc_x[0] < left_limit
        @anc_x.shift
        @anc_y.shift
        @target_idx -= 1 if @target_idx >= 0
      end

      while @orb_x.length > 0 && @orb_x[0] < left_limit
        if @orb_alive[0] && @mode == :play
          # オーブ取り逃しでコンボリセット
          @combo = 0
          @combo_timer = 0
        end
        @orb_x.shift
        @orb_y.shift
        @orb_alive.shift
      end

      while @gate_x.length > 0 && @gate_x[0] < left_limit
        @gate_x.shift
        @gate_y1.shift
        @gate_y2.shift
        @gate_base_y1.shift
        @gate_len.shift
        @gate_phase.shift
        @gate_moving.shift
      end

      while @wall_x.length > 0 && @wall_x[0] + WALL_W < left_limit
        @wall_x.shift
        @wall_crack.shift
        @wall_alive.shift
      end

      while @ring_x.length > 0 && @ring_x[0] + RING_R < left_limit
        @ring_x.shift
        @ring_y.shift
        @ring_alive.shift
      end
    end

    def update_gates
      t = @frame * 0.04
      i = 0
      len = @gate_x.length
      while i < len
        if @gate_moving[i]
          amp = 55.0
          y1 = @gate_base_y1[i] + Math.sin(t + @gate_phase[i]) * amp
          y1 = 90.0 if y1 < 90.0
          max_y1 = 620.0 - @gate_len[i]
          y1 = max_y1 if y1 > max_y1
          @gate_y1[i] = y1
          @gate_y2[i] = y1 + @gate_len[i]
        end
        i += 1
      end
    end

    def hit_gate?
      i = 0
      len = @gate_x.length
      hit_r = PLAYER_RADIUS + GATE_HALF_W
      dx_move = @x - @px
      while i < len
        gx = @gate_x[i]
        gy1 = @gate_y1[i] - PLAYER_RADIUS
        gy2 = @gate_y2[i] + PLAYER_RADIUS

        # 掃引判定（高速移動のすり抜け対策）
        if dx_move != 0.0
          crossed = (@px <= gx && @x >= gx) || (@px >= gx && @x <= gx)
          if crossed
            t = (gx - @px) / dx_move
            iy = @py + (@y - @py) * t
            return true if iy > gy1 && iy < gy2
          end
        end

        # 近接判定
        dx = @x - gx
        dx = -dx if dx < 0.0
        if dx < hit_r && @y > gy1 && @y < gy2
          return true
        end
        i += 1
      end
      false
    end

    def update_walls(silent)
      i = 0
      len = @wall_x.length
      while i < len
        if @wall_alive[i]
          wx = @wall_x[i]
          swept = (@px + PLAYER_RADIUS <= wx + 2.0) && (@x + PLAYER_RADIUS > wx)
          overlap = (@x + PLAYER_RADIUS > wx) && (@x - PLAYER_RADIUS < wx + WALL_W)
          if swept || overlap
            vx = @x - @ox
            vy = @y - @oy
            spd = Math.sqrt(vx * vx + vy * vy)
            kmh = (spd * KMH_PER_SPEED).to_i
            if spd >= BREAK_SPEED || @wall_crack[i] >= 2
              smash_wall(i, wx, vx, vy, kmh, silent)
            else
              bounce_wall(i, wx, vx, kmh, silent)
            end
          end
        end
        i += 1
      end
    end

    def smash_wall(idx, wx, vx, vy, kmh, silent)
      @wall_alive[idx] = false

      # 突き抜けて少し減速
      @ox = @x - vx * 0.85
      @oy = @y - vy * 0.85

      @hitstop = 6
      @flash = 200.0
      @camera.shake(28.0, 30)
      @zoom_punch = 0.14

      cx = wx + WALL_W * 0.5
      cy = @y
      spawn_shockwave(cx, cy, 22.0, 26.0, 32, WHITE)
      spawn_shockwave(cx, cy, 12.0, 18.0, 38, ORANGE)
      spawn_burst(cx, cy, 42, WHITE)
      spawn_burst(cx, cy, 56, ORANGE)
      spawn_burst(cx, cy, 40, MAGENTA)

      # GPU Instancing で 600 個の破片を一括生成・1 ドローコール描画
      @debris.spawn_wall_smash(wx, @x, @y, vx, vy, @time)

      trigger_banner("SMASH!!", ORANGE)
      unless silent
        bonus = 100 + (kmh / 5).to_i
        @orb_score += bonus
        @smash_count += 1
        spawn_popup(cx, cy - 30.0, "+#{bonus}  #{kmh} km/h", AMBER)
        @sound.play_smash
      end
    end

    def bounce_wall(idx, wx, vx, kmh, silent)
      @x = wx - PLAYER_RADIUS - 1.0
      vx_new = -vx * 0.35
      @ox = @x - vx_new
      @attached = false
      @chain = 0
      @wall_crack[idx] += 1

      @camera.shake(8.0, 10)
      spawn_sparks(wx, @y, 20, ORANGE)
      unless silent
        break_kmh = (BREAK_SPEED * KMH_PER_SPEED).to_i
        spawn_popup(wx - 20.0, @y - 26.0, "TOO SLOW! #{kmh}/#{break_kmh} km/h", ORANGE)
        @sound.play_clang
      end
    end

    def update_rings(silent)
      hit_r = RING_R + PLAYER_RADIUS
      hit_r2 = hit_r * hit_r
      i = 0
      len = @ring_x.length
      while i < len
        if @ring_alive[i]
          rx = @ring_x[i]
          ry = @ring_y[i]
          dx1 = @x - rx
          dy1 = @y - ry
          dx2 = @px - rx
          dy2 = @py - ry
          if (dx1 * dx1 + dy1 * dy1 <= hit_r2) || (dx2 * dx2 + dy2 * dy2 <= hit_r2)
            @ring_alive[i] = false
            vx = @x - @ox
            vy = @y - @oy
            spd = Math.sqrt(vx * vx + vy * vy)
            new_spd = spd + 10.0
            new_spd = 28.0 if new_spd < 28.0
            new_spd = MAX_SPEED if new_spd > MAX_SPEED
            if spd > 0.001
              nx = vx / spd
              ny = vy / spd
            else
              nx = 1.0
              ny = 0.0
            end
            @ox = @x - nx * new_spd
            @oy = @y - ny * new_spd

            spawn_shockwave(rx, ry, 28.0, 14.0, 22, CYAN)
            spawn_sparks(rx, ry, 18, CYAN)
            unless silent
              spawn_popup(rx, ry - 32.0, "BOOST!", CYAN)
              @sound.play_boost
            end
          end
        end
        i += 1
      end
    end

    def update_orbs(can_score)
      pickup_r = PLAYER_RADIUS + 18.0
      pickup_r2 = pickup_r * pickup_r
      i = 0
      len = @orb_x.length
      while i < len
        if @orb_alive[i]
          ox = @orb_x[i]
          oy = @orb_y[i]
          dx = @x - ox
          dy = @y - oy
          if dx * dx + dy * dy <= pickup_r2
            @orb_alive[i] = false
            if can_score
              @combo += 1
              @combo_timer = COMBO_TIMEOUT
              gain = 10 * @combo
              @orb_score += gain
              @sound.play_orb(@combo)
              spawn_burst(ox, oy, 14, AMBER)
              label = @combo > 1 ? "+#{gain} x#{@combo}" : "+#{gain}"
              spawn_popup(ox, oy - 16.0, label, AMBER)
            end
          end
        end
        i += 1
      end
    end

    def trigger_death
      @mode = :over
      @attached = false
      @chain = 0
      @over_timer = 0
      @sound.play_death
      @camera.shake(14.0, 20)
      spawn_shockwave(@x, @y, 18.0, 22.0, 28, MAGENTA)
      spawn_burst(@x, @y, 64, MAGENTA)
      spawn_burst(@x, @y, 40, CYAN)
      check_and_save_best
    end

    def check_and_save_best
      total = total_score
      if total > @best_score
        @best_score = total
        @new_record = true
        Browser.storage_set(BEST_STORAGE_KEY, @best_score.to_s)
      end
    end

    def total_score
      @dist_m + @orb_score
    end

    def update_camera
      vx = @x - @ox
      vy = @y - @oy
      spd = Math.sqrt(vx * vx + vy * vy)

      zt = (spd - 14.0) / 40.0
      zt = 0.0 if zt < 0.0
      zt = 1.0 if zt > 1.0
      zoom_target = 1.0 - zt * 0.42
      @zoom = @zoom + (zoom_target - @zoom) * 0.04
      @zoom_punch *= 0.85
      @camera.zoom = @zoom + @zoom_punch

      lookahead = 200.0 + vx * 9.0
      lookahead = -100.0 if lookahead < -100.0
      lookahead = 600.0 if lookahead > 600.0
      target_cx = @x + lookahead
      @camera.x = @camera.x + (target_cx - @camera.x) * 0.20

      target_cy = 360.0
      if @y < 60.0
        target_cy = 360.0 + (@y - 60.0) * 0.45
      end
      @camera.y = @camera.y + (target_cy - @camera.y) * 0.12
      @camera.update
    end

    def update_fx_timers
      if @flash > 0.0
        @flash -= 14.0
        @flash = 0.0 if @flash < 0.0
      end
      @banner_life -= 1 if @banner_life > 0
    end

    def trigger_banner(text, color)
      @banner_text = text
      @banner_life = BANNER_LIFE
      @banner_color = color
    end

    def spawn_shockwave(x, y, r, vr, life, color)
      @sw_x << x
      @sw_y << y
      @sw_r << r
      @sw_vr << vr
      @sw_life << life
      @sw_max << life
      @sw_col << color
    end

    def update_shockwaves
      i = @sw_life.length - 1
      while i >= 0
        @sw_r[i] += @sw_vr[i]
        @sw_life[i] -= 1
        if @sw_life[i] <= 0
          @sw_x.delete_at(i)
          @sw_y.delete_at(i)
          @sw_r.delete_at(i)
          @sw_vr.delete_at(i)
          @sw_life.delete_at(i)
          @sw_max.delete_at(i)
          @sw_col.delete_at(i)
        end
        i -= 1
      end
    end

    def update_speed_lines
      return if @spd <= 18.0
      vx = @x - @ox
      vy = @y - @oy
      if @spd > 0.001
        dx = -vx / @spd
        dy = -vy / @spd
      else
        dx = -1.0
        dy = 0.0
      end
      step = @spd * 2.2
      i = 0
      while i < SPEED_LINE_COUNT
        mul = @sl_mul[i]
        nx = @sl_x[i] + dx * step * mul
        ny = @sl_y[i] + dy * step * mul
        if nx < -140.0 || nx > SCREEN_WF + 140.0 || ny < -140.0 || ny > SCREEN_HF + 140.0
          if rand < 0.75
            nx = dx < 0.0 ? (SCREEN_WF + rand * 80.0) : (-rand * 80.0)
            ny = rand * SCREEN_HF
          else
            nx = rand * SCREEN_WF
            ny = dy < 0.0 ? (SCREEN_HF + rand * 80.0) : (-rand * 80.0)
          end
        end
        @sl_x[i] = nx
        @sl_y[i] = ny
        i += 1
      end
    end

    def spawn_sparks(x, y, count, color)
      @spark_emitter.start_color = [color[0], color[1], color[2], 255]
      @spark_emitter.end_color = [color[0], color[1], color[2], 0]
      @spark_emitter.burst(count, x: x, y: y, color: [color[0], color[1], color[2], 255])
    end

    def spawn_burst(x, y, count, color)
      @burst_emitter.start_color = [color[0], color[1], color[2], 255]
      @burst_emitter.end_color = [color[0], color[1], color[2], 0]
      @burst_emitter.burst(count, x: x, y: y, color: [color[0], color[1], color[2], 255])
    end

    def spawn_popup(x, y, text, color)
      @pop_x << x
      @pop_y << y
      @pop_vy << -1.6
      @pop_life << 42
      @pop_max << 42
      @pop_text << text
      @pop_color << color
    end

    def update_popups
      i = @pop_life.length - 1
      while i >= 0
        @pop_y[i] += @pop_vy[i]
        @pop_vy[i] *= 0.96
        @pop_life[i] -= 1
        if @pop_life[i] <= 0
          @pop_x.delete_at(i)
          @pop_y.delete_at(i)
          @pop_vy.delete_at(i)
          @pop_life.delete_at(i)
          @pop_max.delete_at(i)
          @pop_text.delete_at(i)
          @pop_color.delete_at(i)
        end
        i -= 1
      end
    end

    def format_int(n)
      neg = n < 0
      v = neg ? -n : n
      s = v.to_i.to_s
      out = ""
      len = s.length
      i = 0
      while i < len
        rem = len - i
        if i > 0 && (rem % 3) == 0
          out = "#{out},"
        end
        out = "#{out}#{s[i]}"
        i += 1
      end
      neg ? "-#{out}" : out
    end

    # ======================== 描画処理 ========================

    def draw_sky
      # 夜空グラデーション帯（camera: false）
      Window.draw_rect(0, 0, SCREEN_W, 180, color: [8, 10, 30, 255], camera: false)
      Window.draw_rect(0, 180, SCREEN_W, 170, color: [16, 14, 46, 255], camera: false)
      Window.draw_rect(0, 350, SCREEN_W, 160, color: [28, 16, 56, 255], camera: false)
      Window.draw_rect(0, 510, SCREEN_W, 120, color: [48, 18, 68, 255], camera: false)
      Window.draw_rect(0, 630, SCREEN_W, 90, color: [14, 10, 34, 255], camera: false)

      # 地平線のにじむネオン帯
      Window.draw_rect(0, 535, SCREEN_W, 85, color: [0, 195, 240, 26], blend: :add, camera: false)
      Window.draw_rect(0, 578, SCREEN_W, 58, color: [255, 50, 175, 32], blend: :add, camera: false)

      # 遠景のグリッドライン
      step = 80
      gx = -((@camera.x * 0.08).to_i % step)
      while gx < SCREEN_W
        Window.draw_line(gx.to_f, 0.0, gx.to_f, SCREEN_HF, color: [70, 120, 220, 22], width: 1.0, camera: false)
        gx += step
      end
      gy = 80
      while gy < SCREEN_H
        Window.draw_line(0.0, gy.to_f, SCREEN_WF, gy.to_f, color: [70, 120, 220, 20], width: 1.0, camera: false)
        gy += 90
      end
    end

    def draw_city_layer(widths, heights, lits, parallax, body_color, rim_color)
      total_w = 0.0
      i = 0
      n = widths.length
      while i < n
        total_w += widths[i] + 10.0
        i += 1
      end

      scroll = (@camera.x * parallax) % total_w
      scroll += total_w if scroll < 0.0

      # 画面を覆うため最大2周ぶん描画
      pass = 0
      while pass < 2
        cur_x = -scroll + pass * total_w
        i = 0
        while i < n
          w = widths[i]
          h = heights[i]
          if cur_x + w > -10.0 && cur_x < SCREEN_WF + 10.0
            top_y = SCREEN_HF - h
            Window.draw_rect(cur_x, top_y, w, h, color: body_color, camera: false)
            Window.draw_rect(cur_x, top_y, w, 2.5, color: rim_color, blend: :add, camera: false)

            unless lits.nil?
              lit_mode = lits[i]
              if lit_mode > 0
                win_col = lit_mode == 1 ? [0, 235, 255, 85] : [255, 95, 205, 80]
                wx = cur_x + 14.0
                while wx + 8.0 < cur_x + w - 10.0
                  wy = top_y + 20.0
                  while wy + 10.0 < SCREEN_HF - 40.0
                    Window.draw_rect(wx, wy, 7.0, 9.0, color: win_col, blend: :add, camera: false)
                    wy += 26.0
                  end
                  wx += 22.0
                end
              end
            end
          end
          cur_x += w + 10.0
          i += 1
        end
        pass += 1
      end
    end

    def draw_ceiling_line
      hw = visible_half_w + 160.0
      left_x = @camera.x - hw
      right_x = @camera.x + hw
      Window.draw_rect(left_x, CEILING_Y - 120.0, right_x - left_x, 120.0, color: [16, 26, 52, 160])
      Window.draw_line(left_x, CEILING_Y, right_x, CEILING_Y, color: [0, 225, 255, 160], width: 7.0, blend: :add)
      Window.draw_line(left_x, CEILING_Y, right_x, CEILING_Y, color: [220, 252, 255, 255], width: 2.0, blend: :add)
    end

    def draw_abyss_line
      hw = visible_half_w + 160.0
      left_x = @camera.x - hw
      right_x = @camera.x + hw
      pulse = 145 + (Math.sin(@frame * 0.12) * 60.0).to_i
      pulse = 255 if pulse > 255
      Window.draw_rect(left_x, 704.0, right_x - left_x, 260.0, color: [255, 40, 140, 52], blend: :add)
      Window.draw_line(left_x, 718.0, right_x, 718.0, color: [255, 75, 185, pulse], width: 6.0, blend: :add)
      Window.draw_line(left_x, 718.0, right_x, 718.0, color: [255, 235, 250, 240], width: 2.0, blend: :add)
    end

    def draw_gates
      pulse = (Math.sin(@frame * 0.25) * 35.0).to_i
      i = 0
      len = @gate_x.length
      while i < len
        gx = @gate_x[i]
        gy1 = @gate_y1[i]
        gy2 = @gate_y2[i]

        # グロー + コア（ブルーム対象）
        Window.draw_line(gx, gy1, gx, gy2, color: [255, 40, 120, 95 + pulse], width: 24.0, blend: :add)
        Window.draw_line(gx, gy1, gx, gy2, color: [255, 75, 165, 240], width: 8.5, blend: :add)
        Window.draw_line(gx, gy1, gx, gy2, color: [255, 245, 252, 255], width: 3.5, blend: :add)

        # 上下の端子
        Window.draw_circle(gx, gy1, 10.0, color: [35, 20, 45, 255], border_color: [255, 100, 190, 255], border_width: 2.5)
        Window.draw_circle(gx, gy2, 10.0, color: [35, 20, 45, 255], border_color: [255, 100, 190, 255], border_width: 2.5)
        i += 1
      end
    end

    def draw_walls
      z = @camera.zoom
      z = 0.4 if z < 0.4
      label_y = @camera.y - 360.0 / z + 90.0
      label_y = CEILING_Y + 50.0 if label_y < CEILING_Y + 50.0
      break_kmh = (BREAK_SPEED * KMH_PER_SPEED).to_i

      i = 0
      len = @wall_x.length
      while i < len
        if @wall_alive[i]
          wx = @wall_x[i]
          crack = @wall_crack[i]
          top_y = CEILING_Y
          wall_h = 720.0 - CEILING_Y

          # 外側グロー
          Window.draw_rect(wx - 12.0, top_y, WALL_W + 24.0, wall_h, color: [255, 110, 30, 50], blend: :add)
          # 本体
          Window.draw_rect(wx, top_y, WALL_W, wall_h, color: [32, 38, 54, 255], border_color: ORANGE, border_width: 3.5)

          # ブロック格子
          by = top_y
          while by < 720.0
            Window.draw_line(wx, by, wx + WALL_W, by, color: [95, 108, 138, 200], width: 2.0)
            by += WALL_BLOCK_H
          end
          Window.draw_line(wx + WALL_W * 0.5, top_y, wx + WALL_W * 0.5, 720.0, color: [95, 108, 138, 200], width: 2.0)

          # 斜めの警告ストライプ（両端）
          sy = top_y + 18.0
          while sy < 710.0
            Window.draw_line(wx + 2.0, sy, wx + 22.0, sy - 16.0, color: [255, 185, 50, 210], width: 5.0)
            Window.draw_line(wx + WALL_W - 22.0, sy, wx + WALL_W - 2.0, sy - 16.0, color: [255, 185, 50, 210], width: 5.0)
            sy += 48.0
          end

          # ひび割れ描画
          if crack >= 1
            Window.draw_line(wx + 6.0, 260.0, wx + 38.0, 310.0, color: [255, 240, 190, 255], width: 3.0, blend: :add)
            Window.draw_line(wx + 38.0, 310.0, wx + 18.0, 370.0, color: [255, 240, 190, 255], width: 2.5, blend: :add)
            Window.draw_line(wx + 38.0, 310.0, wx + 66.0, 355.0, color: [255, 210, 130, 240], width: 2.5, blend: :add)
          end
          if crack >= 2
            Window.draw_line(wx + 68.0, 180.0, wx + 32.0, 245.0, color: [255, 250, 225, 255], width: 3.5, blend: :add)
            Window.draw_line(wx + 32.0, 245.0, wx + 54.0, 420.0, color: [255, 230, 170, 255], width: 3.0, blend: :add)
            Window.draw_line(wx + 12.0, 460.0, wx + 62.0, 520.0, color: [255, 230, 170, 255], width: 3.0, blend: :add)
          end

          # 必要速度ラベル（可視域上部付近）
          tag_col = (@spd >= BREAK_SPEED || crack >= 2) ? GREEN : ORANGE
          Window.draw_text(
            wx + WALL_W * 0.5, label_y,
            "BREAK #{break_kmh} km/h",
            size: 20,
            color: tag_col,
            align: :center,
            valign: :middle,
            outline_width: 2.0,
            outline_color: [10, 10, 20]
          )
        end
        i += 1
      end
    end

    def draw_rings
      ang = @frame * 4.5
      i = 0
      len = @ring_x.length
      while i < len
        if @ring_alive[i]
          rx = @ring_x[i]
          ry = @ring_y[i]
          Window.draw_circle(rx, ry, RING_R + 10.0, color: [0, 235, 255, 52], blend: :add)
          Window.draw_circle(rx, ry, RING_R, border_color: [0, 255, 235, 255], border_width: 4.5, blend: :add)
          Window.draw_circle(rx, ry, RING_R * 0.68, border_color: [230, 255, 255, 230], border_width: 2.5, blend: :add)

          # 回転する補助ドット（4点）
          k = 0
          while k < 4
            rad = (ang + k * 90.0) * 0.01745329
            dx = Math.cos(rad) * RING_R
            dy = Math.sin(rad) * RING_R
            Window.draw_circle(rx + dx, ry + dy, 5.0, color: WHITE, blend: :add)
            k += 1
          end

          # 中央の「> >」加速矢印
          Window.draw_line(rx - 14.0, ry - 12.0, rx - 2.0, ry, color: WHITE, width: 3.5, blend: :add)
          Window.draw_line(rx - 14.0, ry + 12.0, rx - 2.0, ry, color: WHITE, width: 3.5, blend: :add)
          Window.draw_line(rx + 2.0, ry - 12.0, rx + 14.0, ry, color: CYAN, width: 3.5, blend: :add)
          Window.draw_line(rx + 2.0, ry + 12.0, rx + 14.0, ry, color: CYAN, width: 3.5, blend: :add)
        end
        i += 1
      end
    end

    def draw_orbs
      pulse = Math.sin(@frame * 0.14) * 3.0
      i = 0
      len = @orb_x.length
      while i < len
        if @orb_alive[i]
          ox = @orb_x[i]
          oy = @orb_y[i] + Math.sin(@frame * 0.08 + i * 0.9) * 5.0
          Window.draw_circle(ox, oy, 20.0 + pulse, color: [255, 195, 45, 72], blend: :add)
          Window.draw_circle(ox, oy, 11.0, color: [255, 220, 70, 255], border_color: [255, 252, 225, 255], border_width: 2.0)
          Window.draw_circle(ox - 2.0, oy - 2.0, 4.5, color: [255, 255, 255, 255])
        end
        i += 1
      end
    end

    def draw_anchors
      pulse = Math.sin(@frame * 0.18) * 5.0
      i = 0
      len = @anc_x.length
      while i < len
        ax = @anc_x[i]
        ay = @anc_y[i]
        is_target = (!@attached && i == @target_idx)
        is_hooked = (@attached && (@ax - ax).abs < 1.0 && (@ay - ay).abs < 1.0)

        if is_hooked
          Window.draw_circle(ax, ay, 26.0, color: [0, 255, 225, 95], blend: :add)
          Window.draw_circle(ax, ay, 13.0, color: [18, 40, 55, 255], border_color: WHITE, border_width: 3.0)
          Window.draw_circle(ax, ay, 5.5, color: MINT)
        elsif is_target
          # オートエイム対象：脈動リング
          Window.draw_circle(ax, ay, 32.0 + pulse, color: [0, 240, 255, 62], blend: :add)
          Window.draw_circle(ax, ay, 23.0 + pulse * 0.5, border_color: [0, 255, 235, 255], border_width: 3.0, blend: :add)
          Window.draw_circle(ax, ay, 11.0, color: [15, 34, 52, 255], border_color: CYAN, border_width: 2.5)
          Window.draw_circle(ax, ay, 4.5, color: WHITE)
        else
          Window.draw_circle(ax, ay, 17.0, color: [0, 180, 255, 38], blend: :add)
          Window.draw_circle(ax, ay, 9.0, color: [16, 28, 46, 255], border_color: [100, 185, 235, 225], border_width: 2.0)
          Window.draw_circle(ax, ay, 3.0, color: [140, 230, 255, 220])
        end
        i += 1
      end
    end

    def draw_aim_and_wire
      hx = @runner.hand_x
      hy = @runner.hand_y
      if @attached
        # 接続中ワイヤー：IK の手首先端から発射（外グロー + 芯線）
        Window.draw_line(hx, hy, @ax, @ay, color: [0, 240, 255, 95], width: 12.0, blend: :add)
        Window.draw_line(hx, hy, @ax, @ay, color: [0, 255, 225, 255], width: 4.0, blend: :add)
        Window.draw_line(hx, hy, @ax, @ay, color: [240, 255, 255, 255], width: 1.8, blend: :add)
      elsif @target_idx >= 0 && @mode != :over
        # 未接続の照準ガイド線
        tx = @anc_x[@target_idx]
        ty = @anc_y[@target_idx]
        Window.draw_line(hx, hy, tx, ty, color: [0, 240, 255, 85], width: 2.0, blend: :add)
      end
    end

    def draw_shockwaves
      i = 0
      len = @sw_life.length
      while i < len
        ratio = @sw_life[i].to_f / @sw_max[i].to_f
        alpha = (ratio * 255.0).to_i
        alpha = 0 if alpha < 0
        alpha = 255 if alpha > 255
        bw = 2.0 + ratio * 12.0
        Window.draw_circle(
          @sw_x[i], @sw_y[i],
          @sw_r[i],
          border_color: @sw_col[i],
          border_width: bw,
          alpha: alpha,
          blend: :add
        )
        i += 1
      end
    end

    def draw_popups
      i = 0
      len = @pop_text.length
      while i < len
        ratio = @pop_life[i].to_f / @pop_max[i].to_f
        alpha = (ratio * 255.0).to_i
        alpha = 0 if alpha < 0
        alpha = 255 if alpha > 255
        c = @pop_color[i]
        Window.draw_text(
          @pop_x[i], @pop_y[i],
          @pop_text[i],
          size: 22,
          color: c,
          alpha: alpha,
          align: :center,
          valign: :middle,
          outline_width: 2.0,
          outline_color: [10, 10, 24]
        )
        i += 1
      end
    end

    def draw_speed_lines_overlay
      return if @spd <= 18.0
      k = (@spd - 18.0) / 40.0
      k = 0.0 if k < 0.0
      k = 1.0 if k > 1.0

      vx = @x - @ox
      vy = @y - @oy
      if @spd > 0.001
        dx = -vx / @spd
        dy = -vy / @spd
      else
        dx = -1.0
        dy = 0.0
      end
      alpha = (35.0 + k * 145.0).to_i
      alpha = 255 if alpha > 255
      i = 0
      while i < SPEED_LINE_COUNT
        sx = @sl_x[i]
        sy = @sl_y[i]
        slen = @sl_len[i] * (0.5 + k * 1.45)
        col = (i % 3) == 0 ? [255, 110, 220] : [180, 245, 255]
        Window.draw_line(sx, sy, sx + dx * slen, sy + dy * slen, color: col, alpha: alpha, width: 1.5 + k * 1.5, blend: :add, camera: false)
        i += 1
      end
    end

    def draw_banner
      if @banner_life > 0
        ratio = @banner_life.to_f / BANNER_LIFE.to_f
        alpha = ratio < 0.35 ? ((ratio / 0.35) * 255.0).to_i : 255
        pop = 1.0 - ratio
        sz = (96.0 + (1.0 - pop) * 26.0).to_i
        sz = 96 if pop > 0.25
        Window.draw_text(
          SCREEN_WF * 0.5, 220.0,
          @banner_text,
          size: sz,
          color: @banner_color,
          alpha: alpha,
          align: :center,
          valign: :middle,
          outline_width: 5.0,
          outline_color: [10, 8, 22]
        )
      end
    end

    def wall_ahead?
      i = 0
      len = @wall_x.length
      while i < len
        if @wall_alive[i]
          dist = @wall_x[i] - @x
          return true if dist > 0.0 && dist < 1500.0
        end
        i += 1
      end
      false
    end

    def draw_hud
      # 左上：距離 & スコア & 粉砕数
      if @mode == :play || @mode == :over
        Window.draw_text(28, 22, "#{format_int(@dist_m)} m", size: 38, color: WHITE, outline_width: 2.0, outline_color: [8, 12, 30])
        Window.draw_text(28, 66, "ORB +#{format_int(@orb_score)}", size: 20, color: AMBER, outline_width: 1.5, outline_color: [8, 12, 30])
        Window.draw_text(28, 92, "SMASH x#{@smash_count}", size: 20, color: ORANGE, outline_width: 1.5, outline_color: [8, 12, 30])
        if @combo > 1 && @mode == :play
          combo_alpha = @combo_timer < 25 ? (@combo_timer * 10) : 255
          Window.draw_text(28, 118, "COMBO x#{@combo}", size: 22, color: MINT, alpha: combo_alpha, outline_width: 1.5, outline_color: [8, 12, 30])
        end
      end

      # 右上：BEST & ミュート状態
      Window.draw_text(SCREEN_WF - 28.0, 22, "BEST #{format_int(@best_score)}", size: 24, color: CYAN, align: :right, outline_width: 1.5, outline_color: [8, 12, 30])
      mute_label = @sound.muted ? "[M] BGM/SE OFF" : "[M] YM2151 FM + SE ON"
      mute_col = @sound.muted ? [170, 175, 200] : [130, 245, 225]
      Window.draw_text(SCREEN_WF - 28.0, 52, mute_label, size: 15, color: mute_col, align: :right)

      # 左下：スピードメーター & 破壊可能ゲージ
      if @mode == :play
        if @kmh >= SONIC_KMH
          spd_col = MAGENTA
        elsif @spd >= BREAK_SPEED
          spd_col = AMBER
        else
          spd_col = WHITE
        end
        Window.draw_text(28, SCREEN_HF - 110.0, "#{format_int(@kmh)} km/h", size: 52, color: spd_col, outline_width: 2.5, outline_color: [8, 10, 24])

        bar_x = 28.0
        bar_y = SCREEN_HF - 46.0
        bar_w = 360.0
        bar_h = 16.0
        ratio = @spd / MAX_SPEED
        ratio = 0.0 if ratio < 0.0
        ratio = 1.0 if ratio > 1.0

        Window.draw_rect(bar_x, bar_y, bar_w, bar_h, color: [16, 22, 42, 220], border_color: [90, 120, 165, 200], border_width: 1.5, radius: 4.0)
        fill_col = @spd >= BREAK_SPEED ? GREEN : CYAN
        fill_col = MAGENTA if @kmh >= SONIC_KMH
        Window.draw_rect(bar_x + 2.0, bar_y + 2.0, (bar_w - 4.0) * ratio, bar_h - 4.0, color: fill_col, radius: 3.0)

        # BREAK_SPEED マーカー
        mk_x = bar_x + bar_w * (BREAK_SPEED / MAX_SPEED)
        mk_col = @spd >= BREAK_SPEED ? GREEN : ORANGE
        Window.draw_line(mk_x, bar_y - 5.0, mk_x, bar_y + bar_h + 5.0, color: mk_col, width: 3.0)

        if wall_ahead?
          if @spd >= BREAK_SPEED
            Window.draw_text(bar_x + bar_w + 14.0, bar_y - 4.0, "CAN BREAK!", size: 22, color: GREEN, outline_width: 1.5, outline_color: [8, 12, 24])
          else
            blink = 135 + (Math.sin(@frame * 0.28) * 120.0).to_i
            Window.draw_text(bar_x + bar_w + 14.0, bar_y - 4.0, "WALL AHEAD", size: 22, color: ORANGE, alpha: blink, outline_width: 1.5, outline_color: [8, 12, 24])
          end
        end
      end

      # 右下：Zenoo 技術ステータス（控えめに表示）
      deb_n = @debris.active_count(@time)
      tech = "GPU DEBRIS: #{deb_n} (1 DRAW)  |  FBO BLOOM + DISTORT  |  BONE IK  |  YM2151 FM"
      Window.draw_text(SCREEN_WF - 24.0, SCREEN_HF - 26.0, tech, size: 13, color: [170, 210, 240], alpha: 195, align: :right, outline_width: 1.0, outline_color: [6, 8, 20])
    end

    def draw_title_overlay
      Window.draw_rect(0, 0, SCREEN_W, SCREEN_H, color: [6, 8, 20, 75], camera: false)

      Window.draw_text(
        SCREEN_WF * 0.5, 205,
        "WIRE RUSH",
        size: 90,
        color: WHITE,
        align: :center,
        valign: :middle,
        outline_width: 4.5,
        outline_color: [0, 195, 240]
      )
      Window.draw_text(
        SCREEN_WF * 0.5, 286,
        "長押しでワイヤー / 離して加速・壁を粉々にぶち破れ",
        font: Font.mplus,
        size: 26,
        color: MINT,
        align: :center,
        valign: :middle,
        outline_width: 2.0,
        outline_color: [10, 14, 34]
      )

      blink = 135 + (Math.sin(@frame * 0.12) * 120.0).to_i
      Window.draw_text(
        SCREEN_WF * 0.5, 428,
        "TAP TO START",
        size: 36,
        color: AMBER,
        alpha: blink,
        align: :center,
        valign: :middle,
        outline_width: 2.5,
        outline_color: [10, 12, 26]
      )

      Window.draw_text(
        SCREEN_WF * 0.5, 486,
        "BEST #{format_int(@best_score)}",
        size: 22,
        color: CYAN,
        align: :center,
        valign: :middle
      )
    end

    def draw_over_overlay
      Window.draw_rect(0, 0, SCREEN_W, SCREEN_H, color: [6, 8, 22, 165], camera: false)

      Window.draw_text(
        SCREEN_WF * 0.5, 190,
        "GAME OVER",
        size: 64,
        color: MAGENTA,
        align: :center,
        valign: :middle,
        outline_width: 3.0,
        outline_color: [20, 8, 28]
      )

      if @new_record
        Window.draw_text(
          SCREEN_WF * 0.5, 250,
          "NEW RECORD!",
          size: 28,
          color: AMBER,
          align: :center,
          valign: :middle,
          outline_width: 2.0,
          outline_color: [20, 14, 8]
        )
      end

      Window.draw_text(
        SCREEN_WF * 0.5, 316,
        "SCORE #{format_int(total_score)}",
        size: 46,
        color: WHITE,
        align: :center,
        valign: :middle,
        outline_width: 2.5,
        outline_color: [10, 14, 30]
      )
      Window.draw_text(
        SCREEN_WF * 0.5, 372,
        "距離 #{format_int(@dist_m)} m   /   オーブ +#{format_int(@orb_score)}",
        font: Font.mplus,
        size: 22,
        color: [210, 225, 245],
        align: :center,
        valign: :middle
      )
      Window.draw_text(
        SCREEN_WF * 0.5, 408,
        "最高速度 #{format_int(@max_kmh)} km/h   /   粉砕 #{@smash_count}",
        font: Font.mplus,
        size: 22,
        color: AMBER,
        align: :center,
        valign: :middle
      )
      Window.draw_text(
        SCREEN_WF * 0.5, 446,
        "BEST #{format_int(@best_score)}",
        size: 24,
        color: CYAN,
        align: :center,
        valign: :middle
      )

      if @over_timer >= OVER_LOCK_FRAMES
        blink = 135 + (Math.sin(@frame * 0.14) * 120.0).to_i
        Window.draw_text(
          SCREEN_WF * 0.5, 525,
          "TAP TO RETRY",
          size: 30,
          color: MINT,
          alpha: blink,
          align: :center,
          valign: :middle,
          outline_width: 2.0,
          outline_color: [8, 12, 26]
        )
      end
    end
  end
end
