# frozen_string_literal: true

module StratoVanguard
  # マルチパス描画:
  #   Pass 1: @scene_fbo (MSAA + Depth) -> Roll-linked Sky -> Fast 3D Terrain -> Specular/Rim Models -> Additive FX
  #   Pass 2: Bloom (Bright -> HBlur -> VBlur)
  #   Pass 3: Composite (Radial Blur + Speed Lines + Bloom + Damage Vignette)
  #   Pass 4: 2D Arcade HUD (Dual Reticle, Lock-on Diamond, Gauges, Comms, Boss Bar)
  class Renderer
    def initialize(shaders, meshes)
      @shaders = shaders
      @meshes = meshes

      @scene_fbo    = Zenoo::Image.new(SCREEN_W, SCREEN_H, filter: :linear, msaa: 4, depth: true)
      @bloom_bright = Zenoo::Image.new(BLOOM_W, BLOOM_H, filter: :linear)
      @bloom_h      = Zenoo::Image.new(BLOOM_W, BLOOM_H, filter: :linear)
      @bloom_v      = Zenoo::Image.new(BLOOM_W, BLOOM_H, filter: :linear)

      @cam = Simple3D::Camera.new(fov: 62.0, near: 0.8, far: 460.0, aspect: SCREEN_W.to_f / SCREEN_H.to_f)
      @fog_near = 75.0
      @fog_far  = 295.0
    end

    def render(game)
      time = game.frame * DT
      pal = game.palette

      # カメラ更新 (シェイク + ロール付き up ベクトル)
      shk_x = (game.shake_amount > 0.05) ? Math.sin(game.frame * 2.7) * game.shake_amount * 0.55 : 0.0
      shk_y = (game.shake_amount > 0.05) ? Math.cos(game.frame * 3.3) * game.shake_amount * 0.42 : 0.0
      roll_rad = game.cam_roll * DEG2RAD

      @cam.set_position(game.cam_x + shk_x, game.cam_y + shk_y, game.cam_z)
      @cam.set_target(game.cam_tx, game.cam_ty, game.cam_tz)
      @cam.up_x = Math.sin(roll_rad)
      @cam.up_y = Math.cos(roll_rad)
      @cam.up_z = 0.0
      @cam.fov = game.cam_fov

      cam_pos_vec = [@cam.x, @cam.y, @cam.z]
      fog_rgb_255 = [
        (pal[:fog_color][0] * 255.0).to_i,
        (pal[:fog_color][1] * 255.0).to_i,
        (pal[:fog_color][2] * 255.0).to_i
      ]
      light_rgb_255 = [
        (pal[:light_color][0] * 255.0).to_i,
        (pal[:light_color][1] * 255.0).to_i,
        (pal[:light_color][2] * 255.0).to_i
      ]
      amb_rgb_255 = [
        (pal[:ambient][0] * 255.0).to_i,
        (pal[:ambient][1] * 255.0).to_i,
        (pal[:ambient][2] * 255.0).to_i
      ]

      pitch_y = StratoVanguard.clamp_f((game.cam_ty - game.cam_y) * 0.008, -0.14, 0.14)
      yaw_x   = game.cam_x * 0.015

      # ========================================================================
      # Pass 1: メインシーン FBO (MSAA + Depth)
      # ========================================================================
      Zenoo::Image.render_to(@scene_fbo) do
        Zenoo::Window.clear([fog_rgb_255[0], fog_rgb_255[1], fog_rgb_255[2], 255])

        # 1a. ロール連動プロシージャル大気・太陽・雲・遠景山脈
        Zenoo::Window.draw(
          0, 0, @meshes.white_tex,
          width: SCREEN_W, height: SCREEN_H,
          anchor: :top_left,
          shader: @shaders.sky,
          blend: :none,
          uniforms: {
            u_time:        time,
            u_roll_rad:    roll_rad,
            u_pitch_y:     pitch_y,
            u_yaw_x:       yaw_x,
            u_sector_mode: pal[:mode],
            u_sun_pos:     pal[:sun_pos],
            u_sky_top:     pal[:sky_top],
            u_sky_mid:     pal[:sky_mid],
            u_sky_horizon: pal[:sky_horizon],
            u_sun_color:   pal[:sun_color],
            u_cloud_color: pal[:cloud_color],
            u_mtn_far:     pal[:mtn_far],
            u_mtn_near:    pal[:mtn_near],
            u_fog_color:   pal[:fog_color]
          }
        )

        # 1b. 3D シーン本体
        Simple3D.render(
          @cam,
          light_dir: pal[:light_dir],
          light_color: light_rgb_255,
          ambient: amb_rgb_255,
          fog_color: fog_rgb_255,
          fog_near: @fog_near,
          fog_far: @fog_far,
          cull: :back,
          clear_depth: true
        ) do |r|
          draw_terrain(r, game, pal, time)
          draw_shadows(r, game)
          draw_world_geometry(r, game, pal, cam_pos_vec)
          draw_enemies(r, game, pal, cam_pos_vec)
          draw_boss(r, game, pal, cam_pos_vec, time) if game.boss
          draw_player(r, game, pal, cam_pos_vec, time)
          draw_additive_fx(r, game, time)
        end
      end

      # ========================================================================
      # Pass 2: ソフトブルーム (Bright -> HBlur -> VBlur)
      # ========================================================================
      Zenoo::Image.render_to(@bloom_bright) do
        Zenoo::Window.clear([0, 0, 0, 255])
        Zenoo::Window.draw(
          0, 0, @scene_fbo,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @shaders.bloom_bright,
          blend: :none,
          uniforms: { u_threshold: 0.72 }
        )
      end

      Zenoo::Image.render_to(@bloom_h) do
        Zenoo::Window.clear([0, 0, 0, 255])
        Zenoo::Window.draw(
          0, 0, @bloom_bright,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @shaders.bloom_blur,
          blend: :none,
          uniforms: { u_texel_step: [1.0 / BLOOM_W.to_f, 0.0] }
        )
      end

      Zenoo::Image.render_to(@bloom_v) do
        Zenoo::Window.clear([0, 0, 0, 255])
        Zenoo::Window.draw(
          0, 0, @bloom_h,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @shaders.bloom_blur,
          blend: :none,
          uniforms: { u_texel_step: [0.0, 1.0 / BLOOM_H.to_f] }
        )
      end

      # ========================================================================
      # Pass 3: 最終画面コンポジット (ラジアルブラー + スピードライン + ブルーム)
      # ========================================================================
      Zenoo::Window.draw(
        0, 0, @scene_fbo,
        width: SCREEN_W, height: SCREEN_H,
        anchor: :top_left,
        shader: @shaders.composite,
        blend: :none,
        uniforms: {
          u_bloom_tex:      @bloom_v,
          u_speed_norm:     game.speed_norm,
          u_boost_amount:   game.boost_amount,
          u_damage_flash:   game.damage_flash,
          u_time:           time,
          u_bloom_strength: 0.62 + game.boost_amount * 0.28
        }
      )

      # ========================================================================
      # Pass 4: 2D アーケード HUD
      # ========================================================================
      draw_hud(game, time)
    end

    def model_uniforms(cam_pos, pal, spec_pow = 36.0, spec_str = 0.52, emissive = 0.0, flash = 0.0, flash_col = [1.0, 1.0, 1.0])
      {
        u_cam_pos:       cam_pos,
        u_rim_color:     pal[:rim_color],
        u_spec_power:    spec_pow,
        u_spec_strength: spec_str,
        u_emissive:      emissive,
        u_flash_color:   flash_col,
        u_flash_amount:  flash
      }
    end

    def draw_terrain(r, game, pal, time)
      r.draw(
        @meshes.ground_plane,
        x: 0.0, y: 0.0, z: -185.0,
        shader: @shaders.terrain,
        cull: :none,
        uniforms: {
          u_scroll_z:    game.scroll_z,
          u_time:        time,
          u_sector_mode: pal[:mode],
          u_fog_near:    @fog_near,
          u_fog_far:     @fog_far,
          u_fog_color:   [pal[:fog_color][0], pal[:fog_color][1], pal[:fog_color][2]],
          u_ground_a:    [pal[:ground_a][0], pal[:ground_a][1], pal[:ground_a][2]],
          u_ground_b:    [pal[:ground_b][0], pal[:ground_b][1], pal[:ground_b][2]],
          u_river_color: [pal[:river_color][0], pal[:river_color][1], pal[:river_color][2]],
          u_lane_color:  [pal[:lane_color][0], pal[:lane_color][1], pal[:lane_color][2]],
          u_side_color:  [pal[:side_color][0], pal[:side_color][1], pal[:side_color][2]],
          u_sun_color:   [pal[:sun_color][0], pal[:sun_color][1], pal[:sun_color][2]]
        }
      )
    end

    def draw_shadows(r, game)
      # 自機の丸影 (高度が高いほど小さく薄く)
      if game.state != :gameover
        alt_t = StratoVanguard.clamp_f((game.py - 1.2) / 14.0, 0.0, 1.0)
        sc = 6.2 - alt_t * 2.4
        al = (170 - alt_t * 95).to_i
        r.draw(@meshes.shadow_quad, x: game.px, y: 0.08, z: PLAYER_Z, rx: -90.0, scale: sc, alpha: al, depth_write: false, cull: :none, unlit: true)
      end

      # 敵の丸影
      i = 0
      while i < game.enemies.length
        e = game.enemies[i]
        if e[:kind] != :turret
          sc = e[:kind] == :cruiser ? 9.5 : 4.2
          r.draw(@meshes.shadow_quad, x: e[:x], y: 0.08, z: e[:z], rx: -90.0, scale: sc, alpha: 110, depth_write: false, cull: :none, unlit: true)
        end
        i += 1
      end
    end

    def draw_world_geometry(r, game, pal, cam_pos)
      rock_col = [
        (pal[:side_color][0] * 255.0 * 1.15).to_i.clamp(40, 255),
        (pal[:side_color][1] * 255.0 * 1.15).to_i.clamp(40, 255),
        (pal[:side_color][2] * 255.0 * 1.15).to_i.clamp(40, 255)
      ]
      u_rock = model_uniforms(cam_pos, pal, 16.0, 0.16, 0.0)
      u_gate = model_uniforms(cam_pos, pal, 32.0, 0.42, 0.05)

      # 左右に高速で流れる渓谷メサ
      i = 0
      while i < game.mesas.length
        m = game.mesas[i]
        r.draw(
          @meshes.canyon_mesa,
          x: m[:x], y: m[:y], z: m[:z],
          ry: m[:ry], sx: m[:sx], sy: m[:sy], sz: m[:sz],
          color: rock_col,
          shader: @shaders.model,
          uniforms: u_rock
        )
        i += 1
      end

      # コース構造物 (巨大ゲートアーチ / 岩柱)
      i = 0
      while i < game.props.length
        p = game.props[i]
        if p[:kind] == :arch
          r.draw(@meshes.arch_pillar, x: -12.4, y: 8.5, z: p[:z], shader: @shaders.model, uniforms: u_gate)
          r.draw(@meshes.arch_pillar, x:  12.4, y: 8.5, z: p[:z], shader: @shaders.model, uniforms: u_gate)
          r.draw(@meshes.arch_beam,   x:   0.0, y: 16.5, z: p[:z], shader: @shaders.model, uniforms: u_gate)
        elsif p[:kind] == :rock
          r.draw(
            @meshes.rock_pillar,
            x: p[:x], y: 0.0, z: p[:z],
            ry: p[:ry], scale: p[:scale],
            color: rock_col,
            shader: @shaders.model,
            uniforms: u_rock
          )
        end
        i += 1
      end
    end

    def draw_enemies(r, game, pal, cam_pos)
      i = 0
      while i < game.enemies.length
        e = game.enemies[i]
        u = model_uniforms(cam_pos, pal, 42.0, 0.62, 0.08, e[:hit_flash], [1.0, 0.95, 0.85])
        if e[:kind] == :fighter
          rz = Math.sin(e[:phase]) * 26.0
          r.draw(@meshes.enemy_fighter, x: e[:x], y: e[:y], z: e[:z], rz: rz, shader: @shaders.model, uniforms: u)
        elsif e[:kind] == :turret
          yaw = Math.atan2(game.px - e[:x], PLAYER_Z - e[:z]) / DEG2RAD
          r.draw(@meshes.enemy_turret_base, x: e[:x], y: 0.9, z: e[:z], shader: @shaders.model, uniforms: u)
          r.draw(@meshes.enemy_turret_head, x: e[:x], y: 1.5, z: e[:z], ry: yaw, shader: @shaders.model, uniforms: u)
        elsif e[:kind] == :cruiser
          r.draw(@meshes.enemy_cruiser, x: e[:x], y: e[:y], z: e[:z], scale: 1.15, shader: @shaders.model, uniforms: u)
        end
        i += 1
      end
    end

    def draw_boss(r, game, pal, cam_pos, time)
      b = game.boss
      u_hull = model_uniforms(cam_pos, pal, 48.0, 0.72, 0.08, b[:hit_flash], [1.0, 0.92, 0.82])
      r.draw(@meshes.boss_core_hull, x: b[:x], y: b[:y], z: b[:z], shader: @shaders.model, uniforms: u_hull)

      # コア発光オーブ
      pulse = 1.0 + Math.sin(time * 9.0) * 0.12
      orb_col = b[:shield_active] ? [90, 210, 255] : [255, 76, 128]
      u_orb = model_uniforms(cam_pos, pal, 64.0, 0.9, 0.85, b[:hit_flash], [1.0, 1.0, 1.0])
      r.draw(@meshes.boss_core_orb, x: b[:x], y: b[:y], z: b[:z] + 1.2, scale: pulse, color: orb_col, shader: @shaders.model, uniforms: u_orb)

      # 回転エネルギーリング
      r.draw(@meshes.boss_ring, x: b[:x], y: b[:y], z: b[:z] + 0.6, rz: time * 95.0, shader: @shaders.model, uniforms: u_orb)

      # 左右ウイング砲台
      wi = 0
      while wi < b[:wings].length
        w = b[:wings][wi]
        if w[:hp] > 0
          uw = model_uniforms(cam_pos, pal, 40.0, 0.62, 0.06, w[:hit_flash], [1.0, 0.95, 0.85])
          r.draw(@meshes.boss_wing, x: b[:x] + w[:ox], y: b[:y] + w[:oy], z: b[:z], shader: @shaders.model, uniforms: uw)
        end
        wi += 1
      end
    end

    def draw_player(r, game, pal, cam_pos, time)
      return if game.state == :gameover
      # 被弾無敵点滅
      return if game.invuln_timer > 0 && (game.invuln_timer / 3) % 2 == 0

      total_rz = game.bank + game.roll_angle
      u = model_uniforms(cam_pos, pal, 58.0, 0.85, 0.05)
      r.draw(
        @meshes.player_ship,
        x: game.px, y: game.py, z: PLAYER_Z,
        rx: game.pitch, rz: total_rz,
        shader: @shaders.model,
        uniforms: u
      )

      # エンジン噴射炎コーン (ブースト時に伸長 & 高輝度)
      flicker = 0.88 + Math.sin(time * 48.0) * 0.14
      jet_len = (0.72 + game.boost_amount * 1.25) * flicker
      jet_col = game.boosting ? [255, 198, 96] : [80, 214, 255]
      r.draw(
        @meshes.player_thruster,
        x: game.px, y: game.py + 0.02, z: PLAYER_Z + 1.48 + jet_len * 0.32,
        rx: -90.0 + game.pitch, rz: total_rz,
        sx: 0.78 + game.boost_amount * 0.32,
        sy: jet_len,
        sz: 0.78 + game.boost_amount * 0.32,
        color: jet_col,
        alpha: 220,
        unlit: true,
        blend: :add,
        depth_write: false,
        cull: :none
      )
    end

    def draw_additive_fx(r, game, time)
      # 3D 空間スピードストリーク (高速感の肝)
      streak_alpha = (75 + game.speed_norm * 85 + game.boost_amount * 95).to_i.clamp(0, 255)
      streak_col = game.boosting ? [180, 240, 255] : [220, 240, 255]
      i = 0
      while i < game.streaks.length
        st = game.streaks[i]
        r.draw(
          @meshes.streak_mesh,
          x: st[:x], y: st[:y], z: st[:z],
          sz: st[:len] * (1.0 + game.boost_amount * 1.4),
          color: streak_col,
          alpha: streak_alpha,
          unlit: true,
          blend: :add,
          depth_write: false
        )
        i += 1
      end

      # エネルギー回復リング
      i = 0
      while i < game.rings.length
        rg = game.rings[i]
        r.draw(
          @meshes.energy_ring,
          x: rg[:x], y: rg[:y], z: rg[:z],
          rz: time * 120.0,
          color: [96, 255, 210],
          unlit: true,
          blend: :add,
          depth_write: false,
          cull: :none
        )
        i += 1
      end

      # エンジン後部グロースプライト
      if game.state != :gameover
        gs = (1.35 + game.boost_amount * 1.05) * (0.92 + Math.sin(time * 52.0) * 0.10)
        gc = game.boosting ? [255, 190, 84] : [70, 206, 255]
        r.draw(
          @meshes.billboard_quad,
          x: game.px, y: game.py, z: PLAYER_Z + 1.58,
          scale: gs,
          color: gc,
          alpha: 195,
          billboard: :spherical,
          unlit: true,
          blend: :add,
          depth_write: false,
          cull: :none
        )

        # バレルロール中の回転バリアリング
        if game.roll_timer > 0
          r.draw(
            @meshes.billboard_quad,
            x: game.px, y: game.py, z: PLAYER_Z,
            scale: 5.8,
            image: @meshes.ring_tex,
            color: [110, 236, 255],
            alpha: 200,
            billboard: :spherical,
            unlit: true,
            blend: :add,
            depth_write: false,
            cull: :none
          )
        end
      end

      # 自機ツインレーザー
      i = 0
      while i < game.lasers.length
        l = game.lasers[i]
        r.draw(@meshes.laser_mesh, x: l[:x], y: l[:y], z: l[:z], color: [92, 248, 255], unlit: true, blend: :add, depth_write: false)
        r.draw(@meshes.billboard_quad, x: l[:x], y: l[:y], z: l[:z] + 1.2, scale: 1.5, color: [160, 255, 255], alpha: 180, billboard: :spherical, unlit: true, blend: :add, depth_write: false, cull: :none)
        i += 1
      end

      # ホーミングミサイル
      i = 0
      while i < game.missiles.length
        m = game.missiles[i]
        r.draw(@meshes.missile_mesh, x: m[:x], y: m[:y], z: m[:z], scale: 1.2, unlit: true)
        r.draw(@meshes.billboard_quad, x: m[:x], y: m[:y], z: m[:z] + 1.1, scale: 2.0, color: [255, 200, 96], alpha: 220, billboard: :spherical, unlit: true, blend: :add, depth_write: false, cull: :none)
        i += 1
      end

      # ミサイル白煙トレイル
      i = 0
      while i < game.smoke.length
        s = game.smoke[i]
        t = s[:life].to_f / s[:max_life].to_f
        al = (t * 140).to_i
        r.draw(@meshes.billboard_quad, x: s[:x], y: s[:y], z: s[:z], scale: s[:size], color: s[:color], alpha: al, billboard: :spherical, unlit: true, blend: :alpha, depth_write: false, cull: :none)
        i += 1
      end

      # 敵プラズマ弾
      i = 0
      while i < game.enemy_bolts.length
        b = game.enemy_bolts[i]
        col = b[:reflected] ? [96, 255, 232] : [255, 86, 148]
        r.draw(@meshes.enemy_bolt, x: b[:x], y: b[:y], z: b[:z], color: [255, 240, 255], unlit: true, blend: :add, depth_write: false)
        r.draw(@meshes.billboard_quad, x: b[:x], y: b[:y], z: b[:z], scale: 3.4, color: col, alpha: 220, billboard: :spherical, unlit: true, blend: :add, depth_write: false, cull: :none)
        i += 1
      end

      # 爆発火球 & 衝撃波リング
      i = 0
      while i < game.explosions.length
        ex = game.explosions[i]
        t = 1.0 - (ex[:life].to_f / ex[:max_life].to_f)
        fire_sc = ex[:scale] * (2.6 + t * 7.8)
        fire_al = ((1.0 - t) * 255).to_i.clamp(0, 255)
        r.draw(@meshes.billboard_quad, x: ex[:x], y: ex[:y], z: ex[:z], scale: fire_sc, color: [255, 180 - (t * 90).to_i, 70], alpha: fire_al, billboard: :spherical, unlit: true, blend: :add, depth_write: false, cull: :none)

        ring_sc = ex[:scale] * (2.0 + t * 14.0)
        r.draw(@meshes.billboard_quad, x: ex[:x], y: ex[:y], z: ex[:z], scale: ring_sc, image: @meshes.ring_tex, color: [255, 230, 150], alpha: fire_al, billboard: :spherical, unlit: true, blend: :add, depth_write: false, cull: :none)
        i += 1
      end

      # 3D 破片
      i = 0
      while i < game.debris.length
        d = game.debris[i]
        r.draw(@meshes.debris_box, x: d[:x], y: d[:y], z: d[:z], rx: d[:rx], ry: d[:ry], scale: d[:scale], color: [255, 198, 120], unlit: true)
        i += 1
      end
    end

    # ==========================================================================
    # 2D アーケード HUD
    # ==========================================================================
    def draw_hud(game, time)
      if game.state == :title
        draw_title_overlay(game, time)
        return
      end

      # 二重照準レティクル (スターフォックス風: 近・遠を 3D 投影)
      draw_dual_reticle(game)

      # マルチロックオンサイト
      draw_lock_markers(game, time)

      # 3D ポップアップスコア
      draw_popups(game)

      # 左上: SCORE / COMBO / SECTOR
      Zenoo::Window.draw_rect(18, 16, 260, 74, radius: 6, color: [10, 18, 34, 165], border_width: 1, border_color: [96, 214, 255, 175])
      Zenoo::Window.draw_text(32, 23, "SCORE", size: 12, color: [148, 224, 255, 230])
      Zenoo::Window.draw_text(32, 37, sprintf("%08d", game.score), size: 24, color: [255, 255, 255, 255])
      if game.combo > 1
        Zenoo::Window.draw_text(196, 42, "x#{game.combo}", size: 20, color: [255, 224, 92, 255])
      end
      sec_name = SECTORS[game.sector_index][:short_name]
      Zenoo::Window.draw_text(32, 68, "SEC #{game.sector_index + 1}: #{sec_name}", size: 11, color: [188, 220, 245, 220])

      # 右上: SPEED (MACH) / ALT / 進行度バー
      mach = game.speed / 82.0
      Zenoo::Window.draw_rect(SCREEN_W - 234, 16, 216, 74, radius: 6, color: [10, 18, 34, 165], border_width: 1, border_color: [96, 214, 255, 175])
      spd_col = game.boosting ? [255, 208, 88, 255] : [132, 244, 255, 255]
      Zenoo::Window.draw_text(SCREEN_W - 220, 24, sprintf("MACH %.2f", mach), size: 22, color: spd_col)
      Zenoo::Window.draw_text(SCREEN_W - 220, 50, sprintf("ALT %03dm", (game.py * 12).to_i), size: 12, color: [204, 230, 250, 230])
      prog = StratoVanguard.clamp_f(game.distance / BOSS_DISTANCE, 0.0, 1.0)
      Zenoo::Window.draw_rect(SCREEN_W - 220, 70, 188, 8, radius: 3, color: [28, 42, 64, 220])
      Zenoo::Window.draw_rect(SCREEN_W - 219, 71, 186 * prog, 6, radius: 2, color: game.boss ? [255, 86, 110, 255] : [96, 228, 255, 255])

      # 左下: SHIELD & BOOST ゲージ
      Zenoo::Window.draw_rect(18, SCREEN_H - 86, 276, 68, radius: 6, color: [10, 18, 34, 165], border_width: 1, border_color: [96, 214, 255, 175])
      hp_ratio = StratoVanguard.clamp_f(game.hp.to_f / game.max_hp.to_f, 0.0, 1.0)
      hp_col = hp_ratio > 0.45 ? [88, 240, 152, 255] : (hp_ratio > 0.25 ? [255, 208, 76, 255] : [255, 84, 96, 255])
      Zenoo::Window.draw_text(32, SCREEN_H - 76, "SHIELD", size: 12, color: [216, 238, 255, 235])
      Zenoo::Window.draw_rect(92, SCREEN_H - 74, 186, 12, radius: 3, color: [26, 38, 56, 230])
      Zenoo::Window.draw_rect(93, SCREEN_H - 73, 184 * hp_ratio, 10, radius: 2, color: hp_col)

      boost_ratio = StratoVanguard.clamp_f(game.boost_energy / 100.0, 0.0, 1.0)
      Zenoo::Window.draw_text(32, SCREEN_H - 52, "BOOST", size: 12, color: [216, 238, 255, 235])
      Zenoo::Window.draw_rect(92, SCREEN_H - 50, 186, 12, radius: 3, color: [26, 38, 56, 230])
      Zenoo::Window.draw_rect(93, SCREEN_H - 49, 184 * boost_ratio, 10, radius: 2, color: game.boosting ? [255, 184, 62, 255] : [76, 208, 255, 255])
      Zenoo::Window.draw_text(32, SCREEN_H - 34, "ROLL [C]  BOOST [SHIFT]  CAM [K]", size: 10, color: [164, 198, 226, 200])

      # ロック数表示 (右下)
      if game.lock_targets.length > 0
        Zenoo::Window.draw_rect(SCREEN_W - 196, SCREEN_H - 56, 178, 36, radius: 6, color: [48, 24, 12, 185], border_width: 1, border_color: [255, 198, 72, 230])
        Zenoo::Window.draw_text(SCREEN_W - 107, SCREEN_H - 47, "LOCK ON: #{game.lock_targets.length} / 4", size: 16, color: [255, 228, 110, 255], align: :center)
      end

      # ボス戦 HP バー
      if game.boss
        b = game.boss
        bw = 540
        bx = (SCREEN_W - bw) * 0.5
        Zenoo::Window.draw_rect(bx - 12, 18, bw + 24, 48, radius: 6, color: [28, 10, 18, 190], border_width: 1, border_color: [255, 92, 118, 220])
        title_txt = b[:shield_active] ? "SKY FORTRESS VALKYRIE  [SHIELD ACTIVE]" : "SKY FORTRESS VALKYRIE  [CORE EXPOSED!]"
        Zenoo::Window.draw_text(SCREEN_W * 0.5, 24, title_txt, size: 13, color: [255, 212, 216, 255], align: :center)
        total_hp = b[:core_hp] + b[:wings][0][:hp] + b[:wings][1][:hp]
        total_max = b[:core_max_hp] + b[:wings][0][:max_hp] + b[:wings][1][:max_hp]
        br = StratoVanguard.clamp_f(total_hp.to_f / total_max.to_f, 0.0, 1.0)
        Zenoo::Window.draw_rect(bx, 44, bw, 12, radius: 3, color: [46, 18, 28, 230])
        Zenoo::Window.draw_rect(bx + 1, 45, (bw - 2) * br, 10, radius: 2, color: b[:shield_active] ? [102, 212, 255, 255] : [255, 84, 112, 255])
      end

      # WARNING 点滅バナー
      if game.warning_timer > 0 && ((game.warning_timer / 10) % 2 == 0)
        Zenoo::Window.draw_rect(0, SCREEN_H * 0.36 - 28, SCREEN_W, 56, color: [190, 24, 38, 145])
        Zenoo::Window.draw_text(SCREEN_W * 0.5, SCREEN_H * 0.36 - 16, "WARNING  —  HOSTILE FORTRESS APPROACHING", size: 28, color: [255, 246, 220, 255], align: :center)
      end

      # コックピット通信ウィンドウ (下部中央)
      if game.comm_msg && game.comm_timer > 0
        m = game.comm_msg
        cw = 520
        cx = (SCREEN_W - cw) * 0.5
        cy = SCREEN_H - 92
        Zenoo::Window.draw_rect(cx, cy, cw, 66, radius: 8, color: [8, 18, 34, 215], border_width: 2, border_color: m[:color])
        Zenoo::Window.draw_rect(cx + 10, cy + 10, 46, 46, radius: 6, color: [20, 38, 66, 230], border_width: 1, border_color: m[:color])
        Zenoo::Window.draw_circle(cx + 33, cy + 28, 10, color: m[:color])
        Zenoo::Window.draw_rect(cx + 21, cy + 40, 24, 12, radius: 4, color: m[:color])
        Zenoo::Window.draw_text(cx + 68, cy + 14, m[:sender], size: 12, color: m[:color])
        Zenoo::Window.draw_text(cx + 68, cy + 34, m[:text], size: 15, color: [240, 248, 255, 255])
      end

      # クリア / ゲームオーバー表示
      if game.state == :clear || game.state == :gameover
        draw_end_overlay(game, time)
      end
    end

    def draw_dual_reticle(game)
      near_pt = @cam.project(game.px, game.py, -34.0, width: SCREEN_W, height: SCREEN_H)
      far_pt  = @cam.project(game.px, game.py, -74.0, width: SCREEN_W, height: SCREEN_H)

      if near_pt
        x = near_pt[0]; y = near_pt[1]
        col = [110, 248, 255, 210]
        Zenoo::Window.draw_rect(x - 16, y - 16, 32, 32, color: [0, 0, 0, 0], border_width: 2, border_color: col)
        Zenoo::Window.draw_line(x - 24, y, x - 10, y, width: 2, color: col)
        Zenoo::Window.draw_line(x + 10, y, x + 24, y, width: 2, color: col)
        Zenoo::Window.draw_line(x, y - 24, x, y - 10, width: 2, color: col)
        Zenoo::Window.draw_line(x, y + 10, x, y + 24, width: 2, color: col)
      end

      if far_pt
        x = far_pt[0]; y = far_pt[1]
        col = [255, 232, 112, 195]
        Zenoo::Window.draw_rect(x - 9, y - 9, 18, 18, color: [0, 0, 0, 0], border_width: 2, border_color: col)
        Zenoo::Window.draw_circle(x, y, 2, color: col)
      end
    end

    def draw_lock_markers(game, time)
      i = 0
      while i < game.lock_targets.length
        t = game.lock_targets[i]
        wx = nil; wy = nil; wz = nil
        if t[:kind] == :enemy
          wx = t[:ref][:x]; wy = t[:ref][:y]; wz = t[:ref][:z]
        elsif t[:kind] == :boss_wing && game.boss
          wx = game.boss[:x] + t[:ref][:ox]; wy = game.boss[:y] + t[:ref][:oy]; wz = game.boss[:z]
        elsif t[:kind] == :boss_core && game.boss
          wx = game.boss[:x]; wy = game.boss[:y]; wz = game.boss[:z]
        end

        if wx
          pt = @cam.project(wx, wy, wz, width: SCREEN_W, height: SCREEN_H)
          if pt
            sx = pt[0]; sy = pt[1]
            r = 22.0 + Math.sin(time * 18.0 + i) * 3.0
            col = [255, 92, 68, 240]
            Zenoo::Window.draw_line(sx, sy - r, sx + r, sy, width: 2, color: col)
            Zenoo::Window.draw_line(sx + r, sy, sx, sy + r, width: 2, color: col)
            Zenoo::Window.draw_line(sx, sy + r, sx - r, sy, width: 2, color: col)
            Zenoo::Window.draw_line(sx - r, sy, sx, sy - r, width: 2, color: col)
            Zenoo::Window.draw_text(sx, sy - r - 14, "LOCK", size: 11, color: [255, 224, 96, 255], align: :center)
          end
        end
        i += 1
      end
    end

    def draw_popups(game)
      i = 0
      while i < game.popups.length
        p = game.popups[i]
        pt = @cam.project(p[:x], p[:y], p[:z], width: SCREEN_W, height: SCREEN_H)
        if pt
          al = ((p[:life].to_f / p[:max_life].to_f) * 255).to_i.clamp(0, 255)
          col = [p[:color][0], p[:color][1], p[:color][2], al]
          Zenoo::Window.draw_text(pt[0], pt[1], p[:text], size: 18, color: col, align: :center, outline_width: 2, outline_color: [10, 14, 24, al])
        end
        i += 1
      end
    end

    def draw_title_overlay(game, time)
      pulse = (160 + Math.sin(time * 5.0) * 90).to_i.clamp(60, 255)
      Zenoo::Window.draw_rect(0, 108, SCREEN_W, 134, color: [6, 14, 28, 120])
      Zenoo::Window.draw_text(SCREEN_W * 0.5, 126, "STRATO VANGUARD", size: 64, color: [242, 250, 255, 255], align: :center, outline_width: 4, outline_color: [18, 68, 148, 255])
      Zenoo::Window.draw_text(SCREEN_W * 0.5, 202, "HIGH-SPEED 3D SURFACE RAIL SHOOTER", size: 18, color: [120, 232, 255, 245], align: :center)

      Zenoo::Window.draw_text(SCREEN_W * 0.5, 500, "PRESS SPACE / CLICK TO LAUNCH", size: 26, color: [255, 240, 132, pulse], align: :center, outline_width: 2, outline_color: [12, 18, 32, 230])

      Zenoo::Window.draw_rect(SCREEN_W * 0.5 - 390, SCREEN_H - 96, 780, 62, radius: 8, color: [8, 16, 32, 180], border_width: 1, border_color: [102, 214, 255, 180])
      Zenoo::Window.draw_text(SCREEN_W * 0.5, SCREEN_H - 80, "MOVE: WASD / ARROWS    FIRE & HOLD LOCK-ON: SPACE / LMB", size: 15, color: [232, 244, 255, 245], align: :center)
      Zenoo::Window.draw_text(SCREEN_W * 0.5, SCREEN_H - 56, "BARREL ROLL: C / Q / E / RMB    AFTERBURNER: SHIFT    BRAKE: V    CAM ROLL: K    MUTE: M", size: 13, color: [168, 212, 245, 225], align: :center)
    end

    def draw_end_overlay(game, time)
      is_clear = (game.state == :clear)
      title = is_clear ? "MISSION ACCOMPLISHED" : "SHIP DESTROYED"
      tcol = is_clear ? [110, 255, 188, 255] : [255, 102, 118, 255]
      Zenoo::Window.draw_rect(SCREEN_W * 0.5 - 290, 210, 580, 210, radius: 10, color: [8, 14, 28, 210], border_width: 2, border_color: tcol)
      Zenoo::Window.draw_text(SCREEN_W * 0.5, 242, title, size: 36, color: tcol, align: :center)
      Zenoo::Window.draw_text(SCREEN_W * 0.5, 304, sprintf("SCORE: %08d    HIGH: %08d", game.score, game.high_score), size: 22, color: [255, 255, 255, 255], align: :center)
      pulse = (150 + Math.sin(time * 5.0) * 100).to_i.clamp(60, 255)
      Zenoo::Window.draw_text(SCREEN_W * 0.5, 362, "PRESS SPACE / R TO RETRY", size: 20, color: [255, 232, 120, pulse], align: :center)
    end
  end
end
