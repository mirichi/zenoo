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

      # 自車表示位置 (振動・シェイク込み)
      shake_x = (game.shake_amount > 0.1) ? Math.sin(game.frame * 2.4) * game.shake_amount : 0.0
      shake_y = (game.shake_amount > 0.1) ? Math.cos(game.frame * 3.1) * game.shake_amount * 0.7 : 0.0
      p_scr_x = SCREEN_W * 0.5 + game.steer_visual * 16.0 + shake_x
      p_scr_y = SCREEN_H - 58.0 + game.bounce_y + shake_y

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
        cp_world_z = CHECKPOINT_SEG * SEG_LEN
        @road_mesh.draw(
          0, 0,
          blend: :none,
          z: 10.0,
          uniforms: {
            u_time:         time,
            u_cam_z:        game.z,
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

      draw_hud(game, audio)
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
          gap = 2.0 * FORK_SPLIT_END + 2.0 * fork_diverge(seg_idx)
          eff_split = gap * 0.5
          eff_world_x = x_acc + prev_side * eff_split * ROAD_HALF_W
          prop_world_x = x_acc
        elsif is_next && has_fork
          rem = seg_idx - STAGE_SEGS
          eff_split = FORK_SPLIT_END + fork_diverge(rem)
          eff_world_x = x_acc
          prop_world_x = x_acc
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
        dx += seg.curve * 4.2 unless is_next && has_fork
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
            if is_next && sp > 0.1
              eff_off = (pr.offset < 0.0) ? (pr.offset - sp) : (pr.offset + sp)
              px = cx + eff_off * hw
            elsif !is_next && prev_side != 0.0 && seg.index < FORK_DEPART_SEGS
              if (pr.offset * prev_side) > 0.0 && seg.index < 32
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
            car_cx = @proj_prop_cx[n] + (@proj_prop_cx[n + 1] - @proj_prop_cx[n]) * car_pct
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
      car_tilt = 0.0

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
        pivot: :bottom_center,
        angle: car_tilt,
        color: car_tint,
        z: 60.0
      )

      # 4. 風になびく助手席パッセンジャーの髪 (速度に応じて揺れ速度変化)
      hair_spd = (game.speed_norm > 0.15) ? 5 : 18
      hair_idx = ((game.frame / hair_spd) % 2)
      hair_x = px + 26.0 + sv * 6.5
      hair_y = py - 95.0
      Zenoo::Window.draw(
        hair_x, hair_y, @sprites.player_hair[hair_idx],
        width: 58.0, height: 32.0,
        anchor: :center,
        angle: -4.0,
        color: car_tint,
        z: 61.0
      )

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
          pivot: :bottom_center,
          angle: car_tilt,
          alpha: brake_alpha,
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

      # 1. 左上: TIME & SCORE
      time_sec = game.time_left.ceil
      time_sec = 0 if time_sec < 0
      time_col = (game.time_left <= 10.0 && (game.frame % 16) < 8) ? [255, 108, 92, 255] : [255, 232, 118, 255]

      Zenoo::Window.draw_rect(22.0, 18.0, 276.0, 82.0, radius: 10.0,
                              color: [18, 26, 38, 175], border_color: [245, 240, 224, 110], border_width: 2.0, z: 90.0)
      Zenoo::Window.draw_text(38.0, 28.0, "TIME", size: 15, color: [220, 226, 235, 230], z: 91.0)
      Zenoo::Window.draw_text(38.0, 44.0, format("%02d", time_sec), size: 42, color: time_col,
                              outline_width: 2.5, outline_color: [12, 16, 24, 240], z: 91.0)

      Zenoo::Window.draw_text(138.0, 28.0, "SCORE", size: 15, color: [220, 226, 235, 230], z: 91.0)
      Zenoo::Window.draw_text(138.0, 50.0, format("%07d", game.score), size: 28, color: [252, 250, 240, 255],
                              outline_width: 2.0, outline_color: [12, 16, 24, 240], z: 91.0)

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

      # 5. カウントダウンシグナル
      if game.mode == :countdown
        draw_countdown_signal(game)
      end

      # 6. 通知バナー / エンディングオーバーレイ
      if game.mode == :goal || game.mode == :time_over
        draw_ending_overlay(game)
      elsif game.notice_timer > 0.0
        Zenoo::Window.draw_text(
          SCREEN_W * 0.5, 138.0, game.notice_text,
          size: 34, color: game.notice_color,
          align: :center, valign: :center,
          outline_width: 3.5, outline_color: [14, 18, 28, 240], z: 95.0
        )
        if !game.notice_sub.empty?
          Zenoo::Window.draw_text(
            SCREEN_W * 0.5, 174.0, game.notice_sub,
            size: 18, color: [250, 248, 240, 255],
            align: :center, valign: :center,
            outline_width: 2.0, outline_color: [14, 18, 28, 230], z: 95.0
          )
        end
      end
    end

    def draw_route_pyramid(cx, top_y, game)
      # 6ノード座標 (Tier0: 0 / Tier1: 1,2 / Tier2: 3,4,5)
      nodes = [
        [cx,        top_y],
        [cx - 22.0, top_y + 24.0],
        [cx + 22.0, top_y + 24.0],
        [cx - 44.0, top_y + 48.0],
        [cx,        top_y + 48.0],
        [cx + 44.0, top_y + 48.0]
      ]
      edges = [[0, 1], [0, 2], [1, 3], [1, 4], [2, 4], [2, 5]]
      ei = 0
      while ei < edges.length
        e = edges[ei]
        p0 = nodes[e[0]]
        p1 = nodes[e[1]]
        Zenoo::Window.draw_line(p0[0], p0[1], p1[0], p1[1], color: [140, 155, 175, 180], width: 2.0, z: 91.0)
        ei += 1
      end

      ni = 0
      while ni < nodes.length
        p = nodes[ni]
        visited = game.route_history.include?(ni)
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

      # カーステレオ風セレクトパネル
      Zenoo::Window.draw_rect(cx - 290.0, 254.0, 580.0, 144.0, radius: 14.0,
                              color: [14, 22, 36, 224], border_color: [220, 230, 242, 165], border_width: 2.0, z: 92.0)

      cur_track = BGM_TRACKS[audio.bgm_index]
      trans_lbl = game.auto_gear ? "AUTOMATIC (AT)" : "MANUAL 2-SPEED (MT)"
      Zenoo::Window.draw_text(cx, 278.0, "CAR STEREO FM  [1][2][3]", size: 15, color: [176, 212, 244, 245],
                              align: :center, valign: :center, z: 93.0)
      Zenoo::Window.draw_text(cx, 308.0, "#{cur_track[:title]}  -  #{cur_track[:sub]}", size: 18, color: [255, 232, 140, 255],
                              align: :center, valign: :center, z: 93.0)
      Zenoo::Window.draw_text(cx, 342.0, "TRANSMISSION [G]: #{trans_lbl}", size: 17, color: [144, 242, 186, 255],
                              align: :center, valign: :center, z: 93.0)
      Zenoo::Window.draw_text(cx, 372.0, "STEER: A/D or ARROWS   ACCEL: W/UP   BRAKE: S/DOWN   SHIFT: SHIFT/X", size: 13,
                              color: [215, 222, 232, 230], align: :center, valign: :center, z: 93.0)

      if (game.frame % 44) < 32
        Zenoo::Window.draw_rect(cx - 260.0, 420.0, 520.0, 48.0, radius: 24.0,
                                color: [14, 22, 36, 185], border_color: [255, 232, 140, 160], border_width: 2.0, z: 93.0)
        Zenoo::Window.draw_text(cx, 444.0, "PRESS [SPACE] OR [ENTER] TO START", size: 26, color: [255, 252, 236, 255],
                                align: :center, valign: :center,
                                outline_width: 3.0, outline_color: [14, 22, 36, 240], z: 94.0)
      end
    end

    def draw_ending_overlay(game)
      cx = SCREEN_W * 0.5
      is_goal = (game.mode == :goal)
      title = is_goal ? "STAGE CLEAR - GOAL!!" : "TIME OVER"
      t_col = is_goal ? [255, 228, 102, 255] : [255, 118, 98, 255]

      Zenoo::Window.draw_rect(cx - 290.0, 130.0, 580.0, 290.0, radius: 16.0,
                              color: [16, 24, 38, 205], border_color: [248, 242, 224, 165], border_width: 3.0, z: 94.0)
      Zenoo::Window.draw_text(cx, 174.0, title, size: 42, color: t_col,
                              align: :center, valign: :center, outline_width: 3.0, outline_color: [10, 14, 22, 245], z: 95.0)
      Zenoo::Window.draw_text(cx, 224.0, game.notice_sub, size: 18, color: [242, 246, 252, 255],
                              align: :center, valign: :center, z: 95.0)

      Zenoo::Window.draw_text(cx, 268.0, format("FINAL SCORE : %07d", game.score), size: 24, color: [255, 244, 198, 255],
                              align: :center, valign: :center, z: 95.0)
      Zenoo::Window.draw_text(cx, 304.0, format("DRIVE TIME : %.2f s   DISTANCE : %.1f KM", game.elapsed_time, game.distance_km),
                              size: 16, color: [212, 226, 242, 245], align: :center, valign: :center, z: 95.0)
      Zenoo::Window.draw_text(cx, 334.0, "NEAR MISSES : #{game.near_miss_count}   ROUTE : #{game.current_stage[:name]}",
                              size: 16, color: [148, 236, 188, 245], align: :center, valign: :center, z: 95.0)

      Zenoo::Window.draw_text(cx, 382.0, "[SPACE / R] DRIVE AGAIN    [ESC] TITLE", size: 20, color: [255, 252, 236, 255],
                              align: :center, valign: :center, z: 95.0)
    end

    def clamp_f(v, lo, hi)
      return lo if v < lo
      return hi if v > hi
      v
    end
  end
end
