# frozen_string_literal: true

module SuncoastRun
  # マルチパス描画 (Sky -> Road Mesh 1DrawCall -> Clipped Sprites -> Bloom -> Composite -> Arcade HUD)
  class Renderer
    MAX_SEGS      = DRAW_DISTANCE
    VERTS_PER_SEG = 4
    FLOATS_PER_V  = 8
    TOTAL_VERTS   = MAX_SEGS * VERTS_PER_SEG
    TOTAL_FLOATS  = TOTAL_VERTS * FLOATS_PER_V

    def initialize(shaders, sprites)
      @shaders = shaders
      @sprites = sprites

      # FBO パイプライン構築
      @scene_fbo    = Zenoo::Image.new(SCREEN_W, SCREEN_H)
      @bloom_bright = Zenoo::Image.new(BLOOM_W, BLOOM_H)
      @bloom_h      = Zenoo::Image.new(BLOOM_W, BLOOM_H)
      @bloom_v      = Zenoo::Image.new(BLOOM_W, BLOOM_H)

      @scene_fbo.texture_filter    = :linear
      @bloom_bright.texture_filter = :linear
      @bloom_h.texture_filter      = :linear
      @bloom_v.texture_filter      = :linear

      # 道路メッシュ用バッファ (POS2_UV2_COLOR4 = 8 floats/vertex)
      @road_verts = Array.new(TOTAL_FLOATS, 0.0)
      indices = Array.new(MAX_SEGS * 6, 0)
      s = 0
      while s < MAX_SEGS
        vb = s * 4
        ib = s * 6
        indices[ib]     = vb
        indices[ib + 1] = vb + 1
        indices[ib + 2] = vb + 2
        indices[ib + 3] = vb + 1
        indices[ib + 4] = vb + 3
        indices[ib + 5] = vb + 2
        s += 1
      end

      @road_mesh = Zenoo::VertexBuffer.new(
        data: @road_verts.pack("f*"),
        indices: indices,
        count: TOTAL_VERTS,
        pipeline: :textured_triangles,
        image: @sprites.white_tex,
        shader: @shaders.road,
        blend: :none
      )

      # フレーム投影キャッシュ配列 (GC 回避)
      @proj_x     = Array.new(MAX_SEGS + 1, 0.0)
      @proj_y     = Array.new(MAX_SEGS + 1, 0.0)
      @proj_hw    = Array.new(MAX_SEGS + 1, 0.0)
      @proj_scale = Array.new(MAX_SEGS + 1, 0.0)
      @proj_invz  = Array.new(MAX_SEGS + 1, 0.0)
      @proj_split = Array.new(MAX_SEGS + 1, 0.0)
      @proj_slope = Array.new(MAX_SEGS + 1, 1.0)
      @proj_fog   = Array.new(MAX_SEGS + 1, 0.0)
      @proj_is_next = Array.new(MAX_SEGS + 1, false)
      @proj_prop_cx = Array.new(MAX_SEGS + 1, 0.0)
      @clip_y     = Array.new(MAX_SEGS + 1, SCREEN_H.to_f)
      @seg_refs   = Array.new(MAX_SEGS + 1, nil)
      @traffic_buckets = Array.new(MAX_SEGS + 1) { [] }
    end

    def render(game, audio, capture_path: nil)
      time = game.frame * DT
      pal = game.palette
      course = game.course
      stage_id = game.stage_id
      chosen_side = game.current_chosen_side

      # 1. 擬似3D投影 & 道路頂点構築
      horizon_y_px = compute_road_projection(game, course, stage_id, chosen_side)
      horizon_uv = horizon_y_px / SCREEN_H.to_f

      # 自車表示位置 (振動・シェイク・坂道ピッチ込み)
      shake_x = (game.shake_amount > 0.1) ? Math.sin(game.frame * 2.4) * game.shake_amount : 0.0
      shake_y = (game.shake_amount > 0.1) ? Math.cos(game.frame * 3.1) * game.shake_amount * 0.7 : 0.0
      slope_off_y = clamp_f(game.road_slope * 22.0, -8.0, 8.0)
      p_scr_x = SCREEN_W * 0.5 + game.steer_visual * 16.0 + shake_x
      p_scr_y = SCREEN_H - 58.0 + game.bounce_y + shake_y - slope_off_y

      # 2. [Pass 1] メインシーン FBO へ描画
      Zenoo::Image.render_to(@scene_fbo) do
        Zenoo::Window.clear([24, 36, 54, 255])

        # 2a. 空・太陽・雲・遠景山並み・水平線
        Zenoo::Window.draw(
          0, 0, @sprites.white_tex,
          width: SCREEN_W, height: SCREEN_H,
          anchor: :top_left,
          shader: @shaders.sky,
          blend: :none,
          z: 0.0,
          uniforms: {
            u_time:          time,
            u_horizon_y:     horizon_uv,
            u_sky_scroll:    game.sky_scroll,
            u_coast_mode:    pal[:coast_mode],
            u_headlight:     pal[:headlight],
            u_sun_pos:       pal[:sun_pos],
            u_sun_intensity: pal[:sun_intensity],
            u_sky_top:       pal[:sky_top],
            u_sky_mid:       pal[:sky_mid],
            u_sky_horizon:   pal[:sky_horizon],
            u_sun_color:     pal[:sun_color],
            u_cloud_color:   pal[:cloud_color],
            u_mtn_far:       pal[:mtn_far],
            u_mtn_near:      pal[:mtn_near],
            u_sea_color:     pal[:sea_color],
            u_sea_deep:      pal[:sea_deep],
            u_fog_color:     pal[:fog_color]
          }
        )

        # 2b. 道路 + 路肩 + 砂浜・波・海 (1ドローコール)
        cp_world_z = game.total_z + (CHECKPOINT_SEG * SEG_LEN - game.z)
        @road_mesh.draw(
          0, 0,
          blend: :none,
          z: 10.0,
          uniforms: {
            u_time:         time,
            u_cam_z:        game.total_z,
            u_seg_len:      SEG_LEN,
            u_road_style:   pal[:road_style],
            u_coast_mode:   pal[:coast_mode],
            u_headlight:    pal[:headlight],
            u_player_scr_x: p_scr_x,
            u_checkpoint_z: cp_world_z,
            u_sun_pos:      pal[:sun_pos],
            u_grass_a:      pal[:grass_a],
            u_grass_b:      pal[:grass_b],
            u_sand_a:       pal[:sand_a],
            u_sand_b:       pal[:sand_b],
            u_sea_color:    pal[:sea_color],
            u_sea_deep:     pal[:sea_deep],
            u_road_a:       pal[:road_a],
            u_road_b:       pal[:road_b],
            u_curb_a:       pal[:curb_a],
            u_curb_b:       pal[:curb_b],
            u_lane_color:   pal[:lane_color],
            u_fog_color:    pal[:fog_color],
            u_sun_color:    pal[:sun_color]
          }
        )

        # 2c. 沿道プロップ＆トラフィック車を奥から手前へ描画 (丘クリッピング付き)
        draw_world_sprites(game, pal)

        # 2d. 自車＆スモークパーティクル描画
        draw_player_and_particles(game, pal, p_scr_x, p_scr_y)
      end

      # 3. [Pass 2..4] ソフトブルーム (320x180)
      Zenoo::Image.render_to(@bloom_bright) do
        Zenoo::Window.clear([0, 0, 0, 255])
        Zenoo::Window.draw(
          0, 0, @scene_fbo,
          width: BLOOM_W, height: BLOOM_H,
          anchor: :top_left,
          shader: @shaders.bloom_bright,
          blend: :none,
          uniforms: { u_threshold: 0.78 }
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
          uniforms: { u_texel_step: [1.3 / BLOOM_W, 0.0] }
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
          uniforms: { u_texel_step: [0.0, 1.3 / BLOOM_H] }
        )
      end

      # 4. キャプチャ要求時はオフスクリーンへ保存
      if capture_path
        cap_fbo = Zenoo::Image.new(SCREEN_W, SCREEN_H)
        Zenoo::Image.render_to(cap_fbo) do
          draw_final_and_hud(game, audio, pal, horizon_uv)
        end
        Zenoo::Backend.flush_image(cap_fbo)
        cap_fbo.save(capture_path)
      end

      # 5. 最終画面出力 & HUD
      draw_final_and_hud(game, audio, pal, horizon_uv)
    end

    private

    def draw_final_and_hud(game, audio, pal, horizon_uv)
      Zenoo::Window.clear([0, 0, 0, 255])
      Zenoo::Window.draw(
        0, 0, @scene_fbo,
        width: SCREEN_W, height: SCREEN_H,
        anchor: :top_left,
        shader: @shaders.composite,
        blend: :none,
        z: 0.0,
        uniforms: {
          u_bloom_tex:      @bloom_v,
          u_speed_norm:     game.speed_norm,
          u_drift_amount:   game.drift_amount,
          u_bloom_strength: 0.42 + pal[:headlight] * 0.25,
          u_sun_pos:        pal[:sun_pos],
          u_sun_color:      pal[:sun_color],
          u_horizon_y:      horizon_uv
        }
      )

      # 衝突時の一瞬の赤み/衝撃フラッシュ
      if game.hit_flash > 0.02
        Zenoo::Window.draw_rect(
          0.0, 0.0, SCREEN_W.to_f, SCREEN_H.to_f,
          color: [255, 110, 72], alpha: (game.hit_flash * 68.0).to_i, z: 85.0
        )
      end

      # スリップストリーム / ブースト時の高速スピードライン
      if game.mode == :racing && (game.slipstream_amount > 0.15 || game.boost_timer > 0.0)
        draw_speed_lines(game)
      end

      draw_hud(game, audio)
    end

    def draw_speed_lines(game)
      boost_on = game.boost_timer > 0.0
      strength = boost_on ? 0.95 : game.slipstream_amount
      col = boost_on ? [255, 232, 128] : [168, 238, 255]
      alpha = (strength * 140.0).to_i
      alpha = 0 if alpha < 0
      alpha = 180 if alpha > 180
      cx = SCREEN_W * 0.5
      cy = SCREEN_H * 0.44
      i = 0
      while i < 12
        phase = ((game.frame * 0.22 + i * 0.37) % 1.0)
        r_in = 280.0 + phase * 260.0
        r_out = r_in + 95.0 + strength * 70.0
        ang = (i * 30.0 + (i.even? ? 12.0 : -8.0)) * DEG_RAD
        x0 = cx + Math.cos(ang) * r_in
        y0 = cy + Math.sin(ang) * r_in * 0.62
        x1 = cx + Math.cos(ang) * r_out
        y1 = cy + Math.sin(ang) * r_out * 0.62
        Zenoo::Window.draw_line(x0, y0, x1, y1, color: col, alpha: alpha, width: 2.5, z: 86.0)
        i += 1
      end
    end

    def fork_diverge(rem)
      return 0.0 if rem <= 14

      d = (rem - 14).to_f
      d * 0.045 + d * d * 0.0018
    end

    def compute_road_projection(game, course, stage_id, chosen_side)
      base_idx = (game.z / SEG_LEN).floor
      player_pct = (game.z - base_idx * SEG_LEN) / SEG_LEN
      seg0 = course.get_segment(stage_id, base_idx, chosen_side)
      seg1 = course.get_segment(stage_id, base_idx + 1, chosen_side)

      cur_segs = course.stages_segments[stage_id]
      end_y = cur_segs[STAGE_SEGS - 1].y
      st = STAGES[stage_id]
      has_fork = !st[:left_next].nil?
      next_id = has_fork ? ((chosen_side < 0.0) ? st[:left_next] : st[:right_next]) : nil
      next_start_y = next_id ? course.stages_segments[next_id][0].y : 0.0

      seg0_y = (base_idx >= STAGE_SEGS) ? (has_fork ? (end_y + (seg0.y - next_start_y)) : end_y) : seg0.y
      seg1_y = (base_idx + 1 >= STAGE_SEGS) ? (has_fork ? (end_y + (seg1.y - next_start_y)) : end_y) : seg1.y
      base_y = seg0_y + (seg1_y - seg0_y) * player_pct
      cam_y = base_y + CAMERA_HEIGHT
      cam_x = game.player_x * ROAD_HALF_W

      # 高速走行時のわずかな FOV ダイナミクス
      eff_depth = CAMERA_DEPTH * (1.0 - game.speed_norm * 0.08)

      x_acc = 0.0
      dx = -(seg0.curve * 4.2 * player_pct)
      prev_side = game.prev_fork_side
      prev_seg_y = seg0_y

      n = 0
      while n <= MAX_SEGS
        seg_idx = base_idx + n
        seg = course.get_segment(stage_id, seg_idx, chosen_side)
        @seg_refs[n] = seg
        @traffic_buckets[n].clear

        is_next = (seg_idx >= STAGE_SEGS)
        @proj_is_next[n] = is_next

        seg_y = if is_next
                  has_fork ? (end_y + (seg.y - next_start_y)) : end_y
                else
                  seg.y
                end

        if !is_next && prev_side != 0.0 && seg_idx < FORK_DEPART_SEGS
          gap_half = FORK_SPLIT_END + fork_diverge(seg_idx)
          eff_split = gap_half
          eff_world_x = x_acc + prev_side * gap_half * ROAD_HALF_W
          prop_world_x = x_acc
        elsif is_next && has_fork
          rem = seg_idx - STAGE_SEGS
          my_road_offset = chosen_side * FORK_SPLIT_END * ROAD_HALF_W
          other_side = -chosen_side
          if rem < FORK_DEPART_SEGS
            div = fork_diverge(rem)
            eff_split = FORK_SPLIT_END + div
            eff_world_x = x_acc + other_side * div * ROAD_HALF_W
          else
            eff_split = 0.0
            eff_world_x = x_acc + my_road_offset
          end
          prop_world_x = x_acc + my_road_offset
        else
          eff_split = is_next ? 0.0 : seg.split
          eff_world_x = x_acc
          prop_world_x = x_acc
        end

        rel_z = (seg_idx * SEG_LEN) - game.z
        rz = (rel_z < 24.0) ? 24.0 : rel_z
        scale = eff_depth / rz

        @proj_x[n]       = SCREEN_W * 0.5 + scale * (eff_world_x - cam_x) * (SCREEN_W * 0.5)
        @proj_prop_cx[n] = SCREEN_W * 0.5 + scale * (prop_world_x - cam_x) * (SCREEN_W * 0.5)
        @proj_y[n]       = HORIZON_BASE - scale * (seg_y - cam_y) * (SCREEN_H * 0.5)
        @proj_hw[n]      = scale * ROAD_HALF_W * (SCREEN_W * 0.5)
        @proj_scale[n]   = scale
        @proj_invz[n]    = 1.0 / rz
        @proj_split[n]   = eff_split

        # 坂の傾きによる簡易太陽光陰影
        slope_dy = (seg_y - prev_seg_y) / SEG_LEN
        @proj_slope[n] = 1.0 + clamp_f(slope_dy * 0.65, -0.22, 0.22)
        prev_seg_y = seg_y

        dist_t = n.to_f / MAX_SEGS.to_f
        @proj_fog[n] = dist_t * dist_t * 0.96

        x_acc += dx
        dx += seg.curve * 4.2
        n += 1
      end

      # トラフィック車をセグメントバケットへ割り当て
      cars = game.traffic
      ci = 0
      while ci < cars.length
        car = cars[ci]
        dz = car.z - game.z
        if dz >= 20.0 && dz < MAX_SEGS * SEG_LEN
          b_idx = (dz / SEG_LEN).floor
          b_idx = 0 if b_idx < 0
          b_idx = MAX_SEGS - 1 if b_idx >= MAX_SEGS
          @traffic_buckets[b_idx] << car
        end
        ci += 1
      end

      # 道路メッシュ頂点書き込み (手前 -> 奥、max_y による丘オクルージョン)
      max_y = SCREEN_H.to_f
      n = 0
      while n < MAX_SEGS
        @clip_y[n] = max_y

        y1 = @proj_y[n]
        y2 = @proj_y[n + 1]

        if y2 >= max_y || y1 <= y2
          # 完全に丘の裏に隠れている -> 退化クアッド
          write_degenerate_quad(n)
        else
          cx1 = @proj_x[n]
          hw1 = @proj_hw[n]
          iz1 = @proj_invz[n]
          sp1 = @proj_split[n]
          sl1 = @proj_slope[n]
          fg1 = @proj_fog[n]

          cx2 = @proj_x[n + 1]
          hw2 = @proj_hw[n + 1]
          iz2 = @proj_invz[n + 1]
          sp2 = @proj_split[n + 1]
          sl2 = @proj_slope[n + 1]
          fg2 = @proj_fog[n + 1]

          # 下辺が max_y を下回る場合は正確にクリップ補間
          if y1 > max_y
            t = (max_y - y2) / (y1 - y2)
            y1  = max_y
            cx1 = cx2 + (cx1 - cx2) * t
            hw1 = hw2 + (hw1 - hw2) * t
            iz1 = iz2 + (iz1 - iz2) * t
            sp1 = sp2 + (sp1 - sp2) * t
            sl1 = sl2 + (sl1 - sl2) * t
            fg1 = fg2 + (fg1 - fg2) * t
          end

          write_road_quad(n, y1, cx1, hw1, iz1, sp1, sl1, fg1, y2, cx2, hw2, iz2, sp2, sl2, fg2)
          max_y = y2
        end
        n += 1
      end
      @clip_y[MAX_SEGS] = max_y

      @road_mesh.update(@road_verts.pack("f*"), offset: 0, count: TOTAL_VERTS)
      # 最遠セグメントの投影Yを地平線Yに一致させ、空・海・道路の継ぎ目を完全ゼロにする
      hy = @proj_y[MAX_SEGS]
      hy = 140.0 if hy < 140.0
      hy = 490.0 if hy > 490.0
      hy
    end

    def write_degenerate_quad(seg_i)
      base = seg_i * 32
      k = 0
      while k < 32
        @road_verts[base + k] = 0.0
        k += 1
      end
    end

    def write_road_quad(seg_i, y1, cx1, hw1, iz1, sp1, sl1, fg1, y2, cx2, hw2, iz2, sp2, sl2, fg2)
      base = seg_i * 32
      sw = SCREEN_W.to_f

      # v0: bottom-left (y1, x=0)
      @road_verts[base]      = 0.0
      @road_verts[base + 1]  = y1
      @road_verts[base + 2]  = cx1
      @road_verts[base + 3]  = hw1
      @road_verts[base + 4]  = iz1
      @road_verts[base + 5]  = sp1
      @road_verts[base + 6]  = sl1
      @road_verts[base + 7]  = fg1

      # v1: bottom-right (y1, x=SCREEN_W)
      @road_verts[base + 8]  = sw
      @road_verts[base + 9]  = y1
      @road_verts[base + 10] = cx1
      @road_verts[base + 11] = hw1
      @road_verts[base + 12] = iz1
      @road_verts[base + 13] = sp1
      @road_verts[base + 14] = sl1
      @road_verts[base + 15] = fg1

      # v2: top-left (y2, x=0)
      @road_verts[base + 16] = 0.0
      @road_verts[base + 17] = y2
      @road_verts[base + 18] = cx2
      @road_verts[base + 19] = hw2
      @road_verts[base + 20] = iz2
      @road_verts[base + 21] = sp2
      @road_verts[base + 22] = sl2
      @road_verts[base + 23] = fg2

      # v3: top-right (y2, x=SCREEN_W)
      @road_verts[base + 24] = sw
      @road_verts[base + 25] = y2
      @road_verts[base + 26] = cx2
      @road_verts[base + 27] = hw2
      @road_verts[base + 28] = iz2
      @road_verts[base + 29] = sp2
      @road_verts[base + 30] = sl2
      @road_verts[base + 31] = fg2
    end

    # 奥から手前へ沿道プロップとトラフィック車を描画
    def draw_world_sprites(game, pal)
      fog_col = pal[:fog_color]
      sun_tint = pal[:sun_tint]
      clip_shader = @shaders.sprite_clip
      prev_side = game.prev_fork_side
      has_fork = !STAGES[game.stage_id][:left_next].nil?
      other_side = -game.current_chosen_side

      n = MAX_SEGS - 1
      while n >= 1
        c_y = @clip_y[n]
        scr_y = @proj_y[n]
        if scr_y < c_y + 120.0
          cx = @proj_x[n]
          prop_cx = @proj_prop_cx[n]
          hw = @proj_hw[n]
          fog_t = @proj_fog[n]
          seg = @seg_refs[n]
          is_next = @proj_is_next[n]
          sp = @proj_split[n]
          z_order = 20.0 + (MAX_SEGS - n) * 0.15

          # 道路幅に対するスケール基準 (手前 hw≈600 で実寸付近)
          base_scale = hw / 360.0

          # 1. 沿道プロップ
          props = seg.props
          pi = 0
          while pi < props.length
            pr = props[pi]
            if is_next && has_fork
              if (pr.offset * other_side) > 0.0 && seg.index < 36
                pi += 1
                next
              end
              px = prop_cx + pr.offset * hw
            elsif !is_next && prev_side != 0.0 && seg.index < FORK_DEPART_SEGS
              if (pr.offset * prev_side) > 0.0 && seg.index < 36
                pi += 1
                next
              end
              px = prop_cx + pr.offset * hw
            else
              px = cx + pr.offset * hw
            end
            if pr.kind == :gate
              img = case pr.gate_kind
                    when :start then @sprites.gate_start
                    when :goal  then @sprites.gate_goal
                    else @sprites.gate_checkpoint
                    end
              gate_w = hw * 2.45
              gate_h = gate_w * (img.height.to_f / img.width.to_f)
              Zenoo::Window.draw(
                px, scr_y + 4.0, img,
                width: gate_w, height: gate_h,
                anchor: :bottom_center,
                pivot: :bottom_center,
                shader: clip_shader,
                z: z_order + 0.04,
                uniforms: {
                  u_clip_y:    c_y,
                  u_fog_t:     fog_t,
                  u_fog_color: fog_col,
                  u_sun_tint:  sun_tint
                }
              )
            elsif pr.kind == :fork_sign
              img = @sprites.get_fork_sign(pr.fork_stage_id)
              if img
                sc = base_scale * pr.scale
                Zenoo::Window.draw(
                  px, scr_y + 2.0, img,
                  scale: sc,
                  anchor: :bottom_center,
                  pivot: :bottom_center,
                  shader: clip_shader,
                  z: z_order + 0.03,
                  uniforms: {
                    u_clip_y:    c_y,
                    u_fog_t:     fog_t,
                    u_fog_color: fog_col,
                    u_sun_tint:  sun_tint
                  }
                )
              end
            else
              img = @sprites.get_prop(pr.kind)
              if img
                sc = base_scale * pr.scale
                if px > -320.0 && px < SCREEN_W + 320.0 && sc > 0.02
                  Zenoo::Window.draw(
                    px, scr_y + 2.0, img,
                    scale: sc,
                    anchor: :bottom_center,
                    pivot: :bottom_center,
                    shader: clip_shader,
                    z: z_order + 0.01,
                    uniforms: {
                      u_clip_y:    c_y,
                      u_fog_t:     fog_t,
                      u_fog_color: fog_col,
                      u_sun_tint:  sun_tint
                    }
                  )
                end
              end
            end
            pi += 1
          end

          # 2. トラフィック一般車
          bucket = @traffic_buckets[n]
          bi = 0
          while bi < bucket.length
            car = bucket[bi]
            car_pct = ((car.z - game.z) - n * SEG_LEN) / SEG_LEN
            car_pct = 0.0 if car_pct < 0.0
            car_pct = 1.0 if car_pct > 1.0
            if has_fork && !is_next && @proj_is_next[n + 1]
              car_cx = @proj_prop_cx[n]
            else
              car_cx = @proj_prop_cx[n] + (@proj_prop_cx[n + 1] - @proj_prop_cx[n]) * car_pct
            end
            car_hw = @proj_hw[n] + (@proj_hw[n + 1] - @proj_hw[n]) * car_pct
            car_sy = @proj_y[n] + (@proj_y[n + 1] - @proj_y[n]) * car_pct
            car_x = car_cx + car.x * car_hw
            car_sc = (car_hw / 370.0) * 1.12

            if car_x > -240.0 && car_x < SCREEN_W + 240.0 && car_sc > 0.03 && car_sy < c_y + 80.0
              # 接地影
              Zenoo::Window.draw(
                car_x, car_sy + 3.0, @sprites.shadow_car,
                scale_x: car_sc * 1.55, scale_y: car_sc * 0.9,
                anchor: :bottom_center,
                pivot: :bottom_center,
                shader: clip_shader,
                z: z_order + 0.06,
                uniforms: {
                  u_clip_y:    c_y,
                  u_fog_t:     fog_t,
                  u_fog_color: fog_col,
                  u_sun_tint:  sun_tint
                }
              )
              # 車体
              car_img = @sprites.traffic_cars[car.variant]
              Zenoo::Window.draw(
                car_x, car_sy + 2.0, car_img,
                scale: car_sc,
                anchor: :bottom_center,
                pivot: :bottom_center,
                shader: clip_shader,
                z: z_order + 0.08,
                uniforms: {
                  u_clip_y:    c_y,
                  u_fog_t:     fog_t,
                  u_fog_color: fog_col,
                  u_sun_tint:  sun_tint
                }
              )
            end
            bi += 1
          end
        end
        n -= 1
      end
    end

    def draw_player_and_particles(game, pal, px, py)
      # 1. タイヤスモーク / 砂煙パーティクル
      parts = game.particles
      i = 0
      while i < parts.length
        pt = parts[i]
        if pt.active
          life_t = pt.age / pt.max_age
          alpha = ((1.0 - life_t) * 155.0).to_i
          alpha = 0 if alpha < 0
          Zenoo::Window.draw(
            pt.x, pt.y, @sprites.smoke_puff,
            width: pt.size, height: pt.size,
            anchor: :center,
            color: pt.tint,
            alpha: alpha,
            z: 58.0
          )
        end
        i += 1
      end

      # 2. 自車の接地ソフト影
      Zenoo::Window.draw(
        px, py + 7.0, @sprites.shadow_car,
        width: 248.0, height: 42.0,
        anchor: :bottom_center,
        pivot: :bottom_center,
        alpha: 195,
        z: 59.0
      )

      # 3. ステア量に応じた5段階スプライト選択
      sv = game.steer_visual
      car_idx = if sv < -0.95
                  0
                elsif sv < -0.25
                  1
                elsif sv <= 0.25
                  2
                elsif sv <= 0.95
                  3
                else
                  4
                end

      car_img = @sprites.player_cars[car_idx]
      if game.crash_timer > 0.0
        car_tilt = game.crash_spin_angle
      else
        drift_lean = (sv >= 0.0) ? 3.0 : -3.0
        car_tilt = clamp_f(sv * 1.4 + game.drift_amount * drift_lean, -5.5, 5.5)
      end

      # クラッシュ復帰後の無敵時間中は軽く明滅
      blink_alpha = 255
      if game.hit_invuln > 0.0 && game.crash_timer <= 0.0
        blink_alpha = ((game.frame % 6) < 3) ? 165 : 255
      end

      sun_t = pal[:sun_tint]
      car_tint = [
        (sun_t[0] * 255.0).round.clamp(0, 255),
        (sun_t[1] * 255.0).round.clamp(0, 255),
        (sun_t[2] * 255.0).round.clamp(0, 255)
      ]

      Zenoo::Window.draw(
        px, py, car_img,
        width: 246.0, height: 131.0,
        anchor: :bottom_center,
        pivot: :center,
        angle: car_tilt,
        color: car_tint,
        alpha: blink_alpha,
        z: 60.0
      )

      # 4. 風になびく助手席パッセンジャーの髪 (速度に応じて揺れ速度変化)
      if game.crash_timer <= 0.0
        hair_spd = (game.speed_norm > 0.15) ? 5 : 18
        hair_idx = ((game.frame / hair_spd) % 2)
        hair_x = px + 26.0 + sv * 6.5
        hair_y = py - 95.0
        Zenoo::Window.draw(
          hair_x, hair_y, @sprites.player_hair[hair_idx],
          width: 58.0, height: 32.0,
          anchor: :center,
          angle: -4.0 + car_tilt * 0.4,
          color: car_tint,
          alpha: blink_alpha,
          z: 61.0
        )
      end

      # 5. ブレーキランプ / 薄暮テールランプ発光
      brake_alpha = if game.braking
                      235
                    elsif pal[:headlight] > 0.2
                      (pal[:headlight] * 145.0).to_i
                    else
                      0
                    end
      if brake_alpha > 0
        Zenoo::Window.draw(
          px, py, @sprites.player_brake_glow,
          width: 246.0, height: 131.0,
          anchor: :bottom_center,
          pivot: :center,
          angle: car_tilt,
          alpha: (brake_alpha * blink_alpha) / 255,
          blend: :add,
          z: 62.0
        )
      end
    end

    # ==========================================================================
    # HUD & メニュー描画 (素朴で視認性の高いアーケードスタイル)
    # ==========================================================================
    def draw_hud(game, audio)
      if game.mode == :title
        draw_title_overlay(game, audio)
        return
      end

      # 1. 左上: TIME & SCORE + NEAR MISS COMBO
      time_sec = game.time_left.ceil
      time_sec = 0 if time_sec < 0
      time_col = (game.time_left <= 10.0 && (game.frame % 16) < 8) ? [255, 108, 92, 255] : [255, 232, 118, 255]

      Zenoo::Window.draw_rect(22.0, 18.0, 290.0, 82.0, radius: 10.0,
                              color: [18, 26, 38, 175], border_color: [245, 240, 224, 110], border_width: 2.0, z: 90.0)
      Zenoo::Window.draw_text(38.0, 28.0, "TIME", size: 15, color: [220, 226, 235, 230], z: 91.0)
      Zenoo::Window.draw_text(38.0, 44.0, format("%02d", time_sec), size: 42, color: time_col,
                              outline_width: 2.5, outline_color: [12, 16, 24, 240], z: 91.0)

      Zenoo::Window.draw_text(138.0, 28.0, format("SCORE  x%.1f", game.stage_score_mult), size: 14, color: [220, 226, 235, 230], z: 91.0)
      Zenoo::Window.draw_text(138.0, 50.0, format("%07d", game.score), size: 28, color: [252, 250, 240, 255],
                              outline_width: 2.0, outline_color: [12, 16, 24, 240], z: 91.0)

      if game.near_miss_combo > 0
        combo_ratio = clamp_f(game.near_miss_combo_timer / GameState::NEAR_MISS_COMBO_TIME, 0.0, 1.0)
        Zenoo::Window.draw_rect(22.0, 108.0, 214.0, 34.0, radius: 8.0,
                                color: [16, 32, 48, 200], border_color: [110, 236, 255, 190], border_width: 1.5, z: 90.0)
        Zenoo::Window.draw_text(34.0, 114.0, "NEAR MISS x#{game.near_miss_combo}", size: 14, color: [126, 242, 255, 255], z: 91.0)
        Zenoo::Window.draw_rect(34.0, 132.0, 190.0 * combo_ratio, 4.0, radius: 2.0, color: [110, 238, 255, 255], z: 92.0)
      end

      # 2. 右上: ステージ名 & ピラミッドルートマップ
      st = game.current_stage
      Zenoo::Window.draw_rect(SCREEN_W - 318.0, 18.0, 296.0, 96.0, radius: 10.0,
                              color: [18, 26, 38, 175], border_color: [245, 240, 224, 110], border_width: 2.0, z: 90.0)
      Zenoo::Window.draw_text(SCREEN_W - 302.0, 26.0, st[:code], size: 14, color: [255, 214, 108, 255], z: 91.0)
      Zenoo::Window.draw_text(SCREEN_W - 302.0, 44.0, st[:name], size: 20, color: [252, 250, 242, 255],
                              outline_width: 1.5, outline_color: [12, 16, 24, 220], z: 91.0)

      # ステージ進行バー
      prog = clamp_f(game.z / (CHECKPOINT_SEG * SEG_LEN), 0.0, 1.0)
      Zenoo::Window.draw_rect(SCREEN_W - 302.0, 74.0, 160.0, 8.0, radius: 4.0, color: [48, 58, 74, 220], z: 91.0)
      Zenoo::Window.draw_rect(SCREEN_W - 302.0, 74.0, 160.0 * prog, 8.0, radius: 4.0, color: [108, 232, 164, 255], z: 92.0)
      Zenoo::Window.draw_text(SCREEN_W - 302.0, 88.0, format("DIST %.1f KM", game.distance_km), size: 13, color: [204, 214, 226, 230], z: 91.0)

      draw_route_pyramid(SCREEN_W - 92.0, 42.0, game)

      # 3. 左下: アナログ風タコメーター & デジタル速度計 + ギア
      draw_tachometer(game)

      # 4. 右下: BGM & 操作ヒント
      track_title = audio.muted ? "MUTED [M]" : BGM_TRACKS[audio.bgm_index][:title]
      Zenoo::Window.draw_rect(SCREEN_W - 310.0, SCREEN_H - 58.0, 288.0, 40.0, radius: 8.0,
                              color: [18, 26, 38, 165], border_color: [245, 240, 224, 90], border_width: 1.5, z: 90.0)
      Zenoo::Window.draw_text(SCREEN_W - 296.0, SCREEN_H - 49.0, "FM: #{track_title}", size: 13, color: [248, 232, 168, 255], z: 91.0)
      Zenoo::Window.draw_text(SCREEN_W - 296.0, SCREEN_H - 32.0, "[1-3] BGM  [G] AT/MT  [M] MUTE  [R] RETRY", size: 11, color: [196, 206, 218, 220], z: 91.0)

      # 5. コーナー予告 / 分岐ルート事前案内
      if game.mode == :racing
        draw_fork_guide(game) if game.fork_guide_alpha > 0.05
        draw_curve_warning(game) if game.upcoming_curve.abs >= 2.8 && game.fork_guide_alpha <= 0.1
      end

      # 6. カウントダウンシグナル
      if game.mode == :countdown
        draw_countdown_signal(game)
      end

      # 7. 通知バナー / エンディングオーバーレイ
      if game.mode == :goal || game.mode == :time_over
        draw_ending_overlay(game)
      elsif game.notice_timer > 0.0
        Zenoo::Window.draw_text(
          SCREEN_W * 0.5, 168.0, game.notice_text,
          size: 34, color: game.notice_color,
          align: :center, valign: :center,
          outline_width: 3.5, outline_color: [14, 18, 28, 240], z: 95.0
        )
        if !game.notice_sub.empty?
          Zenoo::Window.draw_text(
            SCREEN_W * 0.5, 204.0, game.notice_sub,
            size: 18, color: [250, 248, 240, 255],
            align: :center, valign: :center,
            outline_width: 2.0, outline_color: [14, 18, 28, 230], z: 95.0
          )
        end
      end
    end

    def draw_curve_warning(game)
      c = game.upcoming_curve
      is_hairpin = c.abs >= 4.2
      blink_on = is_hairpin ? ((game.frame % 12) < 8) : ((game.frame % 20) < 14)
      return unless blink_on

      dir_left = (c < 0.0)
      cx = SCREEN_W * 0.5
      cy = 58.0
      accent = is_hairpin ? [255, 88, 62, 255] : [255, 214, 78, 255]
      arrow = dir_left ? (is_hairpin ? "<<<" : "<<") : (is_hairpin ? ">>>" : ">>")
      label = if is_hairpin
                dir_left ? "HAIRPIN LEFT" : "HAIRPIN RIGHT"
              else
                dir_left ? "SHARP LEFT" : "SHARP RIGHT"
              end

      Zenoo::Window.draw_rect(cx - 128.0, cy - 26.0, 256.0, 52.0, radius: 10.0,
                              color: [22, 20, 28, 205], border_color: accent, border_width: 2.5, z: 92.0)
      Zenoo::Window.draw_text(cx, cy - 9.0, arrow, size: 22, color: accent,
                              align: :center, valign: :center, outline_width: 2.0, outline_color: [12, 12, 16, 240], z: 93.0)
      Zenoo::Window.draw_text(cx, cy + 12.0, label, size: 13, color: [252, 248, 236, 255],
                              align: :center, valign: :center, z: 93.0)
    end

    def draw_fork_guide(game)
      st = game.current_stage
      return if st[:left_next].nil?

      a = (game.fork_guide_alpha * 255.0).to_i
      chosen_left = (game.current_chosen_side < 0.0)
      cx = SCREEN_W * 0.5
      top_y = 24.0

      left_next = STAGES[st[:left_next]]
      right_next = STAGES[st[:right_next]]

      # 左ルート案内
      l_bg = chosen_left ? [24, 118, 72] : [22, 30, 44]
      l_bd = chosen_left ? [255, 226, 98] : [160, 175, 195]
      Zenoo::Window.draw_rect(cx - 262.0, top_y, 248.0, 68.0, radius: 10.0,
                              color: l_bg, alpha: (a * (chosen_left ? 0.90 : 0.65)).to_i,
                              border_color: l_bd, border_width: chosen_left ? 3.0 : 1.5, z: 92.0)
      Zenoo::Window.draw_text(cx - 138.0, top_y + 20.0, "<- #{left_next[:name]}", size: 15,
                              color: [252, 250, 240], alpha: a, align: :center, valign: :center, z: 93.0)
      Zenoo::Window.draw_text(cx - 138.0, top_y + 46.0,
                              format("%s   SCORE x%.1f", st[:left_diff], left_next[:score_mult]),
                              size: 13, color: [255, 226, 112], alpha: a, align: :center, valign: :center, z: 93.0)

      # 右ルート案内
      r_bg = !chosen_left ? [24, 118, 72] : [22, 30, 44]
      r_bd = !chosen_left ? [255, 226, 98] : [160, 175, 195]
      Zenoo::Window.draw_rect(cx + 14.0, top_y, 248.0, 68.0, radius: 10.0,
                              color: r_bg, alpha: (a * (!chosen_left ? 0.90 : 0.65)).to_i,
                              border_color: r_bd, border_width: !chosen_left ? 3.0 : 1.5, z: 92.0)
      Zenoo::Window.draw_text(cx + 138.0, top_y + 20.0, "#{right_next[:name]} ->", size: 15,
                              color: [252, 250, 240], alpha: a, align: :center, valign: :center, z: 93.0)
      Zenoo::Window.draw_text(cx + 138.0, top_y + 46.0,
                              format("%s   SCORE x%.1f", st[:right_diff], right_next[:score_mult]),
                              size: 13, color: [255, 226, 112], alpha: a, align: :center, valign: :center, z: 93.0)
    end

    def draw_route_pyramid(cx, top_y, game)
      # 6ノード座標 (下から上へ進行: Tier0=スタート下段 / Tier1=中段 / Tier2=ゴール上段)
      nodes = [
        [cx,        top_y + 48.0],
        [cx - 22.0, top_y + 24.0],
        [cx + 22.0, top_y + 24.0],
        [cx - 44.0, top_y],
        [cx,        top_y],
        [cx + 44.0, top_y]
      ]
      edges = [[0, 1], [0, 2], [1, 3], [1, 4], [2, 4], [2, 5]]
      hist = game.route_history
      ei = 0
      while ei < edges.length
        e = edges[ei]
        p0 = nodes[e[0]]
        p1 = nodes[e[1]]
        traversed = false
        hi = 0
        while hi < hist.length - 1
          if hist[hi] == e[0] && hist[hi + 1] == e[1]
            traversed = true
            break
          end
          hi += 1
        end
        line_col = traversed ? [108, 232, 164, 240] : [140, 155, 175, 165]
        line_w = traversed ? 2.8 : 2.0
        Zenoo::Window.draw_line(p0[0], p0[1], p1[0], p1[1], color: line_col, width: line_w, z: 91.0)
        ei += 1
      end

      ni = 0
      while ni < nodes.length
        p = nodes[ni]
        visited = hist.include?(ni)
        is_cur = (game.stage_id == ni)
        col = if is_cur
                [255, 224, 92, 255]
              elsif visited
                [108, 232, 164, 255]
              else
                [98, 112, 132, 220]
              end
        rad = is_cur ? 6.0 : 4.5
        Zenoo::Window.draw_circle(p[0], p[1], rad, color: col, border_color: [20, 26, 36, 255], border_width: 1.5, z: 92.0)
        ni += 1
      end
    end

    def draw_tachometer(game)
      mx = 114.0
      my = SCREEN_H - 76.0
      Zenoo::Window.draw_circle(mx, my, 58.0, color: [18, 24, 34, 200],
                                border_color: [232, 228, 214, 180], border_width: 3.0, z: 90.0)

      # 目盛り
      tick = 0
      while tick <= 10
        ang_deg = 140.0 + tick * 26.0
        rad = ang_deg * DEG_RAD
        r_in = (tick % 2 == 0) ? 40.0 : 44.0
        r_out = 51.0
        col = (tick >= 8) ? [242, 78, 64, 255] : [232, 234, 238, 220]
        Zenoo::Window.draw_line(
          mx + Math.cos(rad) * r_in, my + Math.sin(rad) * r_in,
          mx + Math.cos(rad) * r_out, my + Math.sin(rad) * r_out,
          color: col, width: (tick % 2 == 0) ? 2.5 : 1.5, z: 91.0
        )
        tick += 1
      end

      # 針
      n_deg = 140.0 + game.rpm_norm * 260.0
      n_rad = n_deg * DEG_RAD
      Zenoo::Window.draw_line(
        mx, my, mx + Math.cos(n_rad) * 45.0, my + Math.sin(n_rad) * 45.0,
        color: [255, 92, 68, 255], width: 3.5, cap: :round, z: 92.0
      )
      Zenoo::Window.draw_circle(mx, my, 7.0, color: [224, 228, 234, 255], z: 93.0)

      # デジタル速度 & ギアパネル
      Zenoo::Window.draw_rect(182.0, SCREEN_H - 114.0, 158.0, 82.0, radius: 10.0,
                              color: [18, 26, 38, 180], border_color: [245, 240, 224, 110], border_width: 2.0, z: 90.0)
      Zenoo::Window.draw_text(196.0, SCREEN_H - 104.0, format("%3d", game.kmh), size: 38, color: [255, 248, 226, 255],
                              outline_width: 2.0, outline_color: [12, 16, 24, 230], z: 91.0)
      Zenoo::Window.draw_text(278.0, SCREEN_H - 86.0, "KM/H", size: 14, color: [200, 212, 226, 230], z: 91.0)

      gear_str = (game.gear == 1) ? "LO" : "HI"
      trans_str = game.auto_gear ? "AT" : "MT"
      gear_col = (game.gear == 1) ? [120, 224, 255, 255] : [255, 206, 98, 255]
      Zenoo::Window.draw_text(196.0, SCREEN_H - 58.0, "#{trans_str} : #{gear_str} GEAR", size: 15, color: gear_col, z: 91.0)

      # ブースト / スリップストリーム / ドリフトチャージ バッジ
      if game.boost_timer > 0.0
        Zenoo::Window.draw_rect(182.0, SCREEN_H - 144.0, 158.0, 24.0, radius: 6.0,
                                color: [232, 118, 24, 230], border_color: [255, 244, 182, 240], border_width: 1.5, z: 91.0)
        Zenoo::Window.draw_text(261.0, SCREEN_H - 132.0, "BOOST!!", size: 13, color: [255, 252, 236, 255],
                                align: :center, valign: :center, z: 92.0)
      elsif game.slipstream_amount > 0.15
        Zenoo::Window.draw_rect(182.0, SCREEN_H - 144.0, 158.0, 24.0, radius: 6.0,
                                color: [24, 128, 178, 220], border_color: [138, 242, 255, 235], border_width: 1.5, z: 91.0)
        Zenoo::Window.draw_text(261.0, SCREEN_H - 132.0, "SLIPSTREAM!", size: 13, color: [232, 252, 255, 255],
                                align: :center, valign: :center, z: 92.0)
      elsif game.drift_charge > 0.08
        chg = clamp_f(game.drift_charge / 0.45, 0.0, 1.0)
        Zenoo::Window.draw_rect(182.0, SCREEN_H - 136.0, 158.0, 14.0, radius: 5.0,
                                color: [24, 30, 42, 200], border_color: [255, 220, 110, 180], border_width: 1.0, z: 91.0)
        Zenoo::Window.draw_rect(184.0, SCREEN_H - 134.0, 154.0 * chg, 10.0, radius: 4.0,
                                color: (chg >= 1.0) ? [255, 234, 88, 255] : [255, 168, 62, 255], z: 92.0)
      end
    end

    def draw_countdown_signal(game)
      step = game.countdown_step
      bx = SCREEN_W * 0.5
      by = 190.0
      Zenoo::Window.draw_rect(bx - 126.0, by - 40.0, 252.0, 80.0, radius: 14.0,
                              color: [22, 26, 34, 220], border_color: [215, 218, 224, 210], border_width: 3.0, z: 94.0)
      # 3つのランプ
      lit = 4 - step # step=3 -> 1, step=2 -> 2, step=1 -> 3, step=0 -> go
      i = 0
      while i < 3
        lx = bx - 72.0 + i * 72.0
        col = if step == 0
                [76, 245, 138, 255]
              elsif i < lit
                [245, 68, 56, 255]
              else
                [64, 52, 54, 255]
              end
        Zenoo::Window.draw_circle(lx, by, 22.0, color: col, border_color: [16, 18, 24, 255], border_width: 2.5, z: 95.0)
        i += 1
      end
      label = (step > 0) ? "GET READY... #{step}" : "GO!!"
      Zenoo::Window.draw_text(bx, by + 64.0, label, size: 32, color: [255, 246, 200, 255],
                              align: :center, valign: :center, outline_width: 3.0, outline_color: [12, 16, 24, 235], z: 95.0)
    end

    def draw_title_overlay(game, audio)
      cx = SCREEN_W * 0.5
      # 爽やかな半透明バナー (背景の海岸ドライブが見えるように上〜中央のみ)
      Zenoo::Window.draw_rect(cx - 340.0, 56.0, 680.0, 178.0, radius: 18.0,
                              color: [16, 26, 44, 212], border_color: [255, 236, 180, 210], border_width: 3.0, z: 92.0)
      Zenoo::Window.draw_text(cx, 114.0, "SUNCOAST RUN", size: 64, color: [255, 226, 108, 255],
                              align: :center, valign: :center,
                              outline_width: 4.5, outline_color: [18, 28, 46, 245], z: 93.0)
      Zenoo::Window.draw_text(cx, 174.0, "CLASSIC OPEN-TOP COASTAL HIGHWAY", size: 20, color: [240, 246, 252, 255],
                              align: :center, valign: :center,
                              outline_width: 2.0, outline_color: [18, 28, 46, 220], z: 93.0)
      if game.best_score > 0
        Zenoo::Window.draw_text(cx, 206.0, format("BEST SCORE: %07d", game.best_score), size: 16, color: [130, 242, 184, 255],
                                align: :center, valign: :center, z: 93.0)
      end

      # カーステレオ風セレクトパネル (クリック/タップ対応)
      Zenoo::Window.draw_rect(cx - 290.0, 254.0, 580.0, 148.0, radius: 14.0,
                              color: [14, 22, 36, 224], border_color: [220, 230, 242, 165], border_width: 2.0, z: 92.0)

      cur_track = BGM_TRACKS[audio.bgm_index]
      trans_lbl = game.auto_gear ? "AUTOMATIC (AT)" : "MANUAL 2-SPEED (MT)"
      Zenoo::Window.draw_rect(TITLE_BGM_RECT[0] + 12.0, TITLE_BGM_RECT[1], TITLE_BGM_RECT[2] - 24.0, TITLE_BGM_RECT[3],
                              radius: 8.0, color: [24, 38, 62, 170], border_color: [142, 186, 232, 120], border_width: 1.5, z: 92.5)
      Zenoo::Window.draw_text(cx, 278.0, "CAR STEREO FM  [1][2][3] / CLICK", size: 14, color: [176, 212, 244, 245],
                              align: :center, valign: :center, z: 93.0)
      Zenoo::Window.draw_text(cx, 306.0, "#{cur_track[:title]}  -  #{cur_track[:sub]}", size: 18, color: [255, 232, 140, 255],
                              align: :center, valign: :center, z: 93.0)

      Zenoo::Window.draw_rect(TITLE_TRANS_RECT[0] + 12.0, TITLE_TRANS_RECT[1], TITLE_TRANS_RECT[2] - 24.0, TITLE_TRANS_RECT[3],
                              radius: 8.0, color: [22, 54, 46, 170], border_color: [120, 224, 174, 130], border_width: 1.5, z: 92.5)
      Zenoo::Window.draw_text(cx, 342.0, "TRANSMISSION [G] / CLICK: #{trans_lbl}", size: 16, color: [144, 242, 186, 255],
                              align: :center, valign: :center, z: 93.0)
      Zenoo::Window.draw_text(cx, 379.0, "STEER: A/D or ARROWS   ACCEL: W/UP   BRAKE: S/DOWN   SHIFT: SHIFT/X", size: 13,
                              color: [215, 222, 232, 230], align: :center, valign: :center, z: 93.0)

      if (game.frame % 44) < 32
        Zenoo::Window.draw_rect(TITLE_START_RECT[0], TITLE_START_RECT[1] + 6.0, TITLE_START_RECT[2], TITLE_START_RECT[3] - 12.0, radius: 26.0,
                                color: [14, 22, 36, 198], border_color: [255, 232, 140, 190], border_width: 2.5, z: 93.0)
        Zenoo::Window.draw_text(cx, 444.0, "PRESS [SPACE] / CLICK TO START", size: 25, color: [255, 252, 236, 255],
                                align: :center, valign: :center,
                                outline_width: 3.0, outline_color: [14, 22, 36, 240], z: 94.0)
      end
    end

    def draw_ending_overlay(game)
      cx = SCREEN_W * 0.5
      is_goal = (game.mode == :goal)
      title = is_goal ? "STAGE CLEAR - GOAL!!" : "TIME OVER"
      t_col = is_goal ? [255, 228, 102, 255] : [255, 118, 98, 255]
      rank = game.result_rank
      rank_col = case rank
                 when "S" then [255, 218, 72, 255]
                 when "A" then [118, 242, 182, 255]
                 when "B" then [126, 214, 255, 255]
                 else [232, 206, 178, 255]
                 end

      Zenoo::Window.draw_rect(cx - 330.0, 108.0, 660.0, 344.0, radius: 16.0,
                              color: [16, 24, 38, 218], border_color: [248, 242, 224, 180], border_width: 3.0, z: 94.0)
      Zenoo::Window.draw_text(cx, 152.0, title, size: 40, color: t_col,
                              align: :center, valign: :center, outline_width: 3.0, outline_color: [10, 14, 22, 245], z: 95.0)
      Zenoo::Window.draw_text(cx, 194.0, game.notice_sub, size: 17, color: [242, 246, 252, 255],
                              align: :center, valign: :center, z: 95.0)

      # ランクバッジ
      Zenoo::Window.draw_rect(cx - 270.0, 218.0, 112.0, 102.0, radius: 12.0,
                              color: [24, 34, 52, 235], border_color: rank_col, border_width: 2.5, z: 95.0)
      Zenoo::Window.draw_text(cx - 214.0, 238.0, "RANK", size: 14, color: [214, 224, 236, 235],
                              align: :center, valign: :center, z: 96.0)
      Zenoo::Window.draw_text(cx - 214.0, 282.0, rank, size: 52, color: rank_col,
                              align: :center, valign: :center, outline_width: 3.0, outline_color: [12, 16, 24, 245], z: 96.0)

      # スコア・記録
      Zenoo::Window.draw_text(cx - 126.0, 236.0, format("FINAL SCORE : %07d", game.score), size: 22, color: [255, 244, 198, 255], z: 95.0)
      Zenoo::Window.draw_text(cx - 126.0, 268.0, format("BEST SCORE  : %07d", game.best_score), size: 15, color: [132, 242, 186, 245], z: 95.0)
      Zenoo::Window.draw_text(cx - 126.0, 294.0, format("DRIVE TIME  : %.2f s   DIST : %.1f KM", game.elapsed_time, game.distance_km),
                              size: 15, color: [212, 226, 242, 245], z: 95.0)
      Zenoo::Window.draw_text(cx - 126.0, 318.0, "NEAR MISSES : #{game.near_miss_count}",
                              size: 15, color: [128, 238, 255, 245], z: 95.0)

      # 走破ルート & スプリットタイム
      route_str = game.route_names.join(" -> ")
      Zenoo::Window.draw_text(cx, 352.0, route_str, size: 14, color: [252, 234, 164, 245],
                              align: :center, valign: :center, z: 95.0)

      if !is_goal
        rem_km = [((CHECKPOINT_SEG * SEG_LEN - game.z) * 0.000045), 0.0].max
        Zenoo::Window.draw_text(cx, 378.0, format("TO NEXT CHECKPOINT : %.1f KM", rem_km), size: 14, color: [255, 164, 138, 245],
                                align: :center, valign: :center, z: 95.0)
      elsif !game.checkpoint_times.empty?
        splits_txt = ""
        si = 0
        while si < game.checkpoint_times.length
          splits_txt += "   " if si > 0
          splits_txt += format("ST%d: %.2fs", si + 1, game.checkpoint_times[si])
          si += 1
        end
        Zenoo::Window.draw_text(cx, 378.0, splits_txt, size: 14, color: [168, 236, 198, 245],
                                align: :center, valign: :center, z: 95.0)
      end

      Zenoo::Window.draw_text(cx, 418.0, "[SPACE / R / CLICK] DRIVE AGAIN    [ESC] TITLE", size: 19, color: [255, 252, 236, 255],
                              align: :center, valign: :center, z: 95.0)
    end

    def clamp_f(v, lo, hi)
      return lo if v < lo
      return hi if v > hi
      v
    end
  end
end
