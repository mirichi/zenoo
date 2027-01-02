# frozen_string_literal: true

module RubberTangle
  # 立体ゴム紐・交差コンタクトシャドウ・ピン・ソケット穴・UIのレンダラー
  class Renderer
    # テクスチャ全幅(接触影ハロー込み)の基準半幅: 実チューブ部分は中央 62.5% (約23px幅)
    QUAD_HALF_WIDTH = 18.6
    TEX_W = 64
    TEX_BAND_H = 64
    ATLAS_H = TEX_BAND_H * ROPE_PALETTE.length
    # 各物理セグメントを 2 分割 Catmull-Rom スプライン描画して滑らかな曲線・厳密Z前後・高フレームレートを両立
    SUBDIV = 2
    RENDER_SEGS  = SEGMENTS_COUNT * SUBDIV
    RENDER_NODES = RENDER_SEGS + 1
    MAX_RENDER_SEGS = PhysicsWorld::MAX_ROPES * RENDER_SEGS

    def initialize
      Font.default = Font.mplus

      @emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 900,
        emitting: false,
        lifetime: 30.0,
        lifetime_var: 10.0,
        speed: 3.8,
        speed_var: 2.2,
        spread: 360.0,
        gravity_y: 0.14,
        drag: 0.045,
        start_size: 11.0,
        end_size: 2.0,
        size_var: 0.35,
        shape: :circle,
        blend: :alpha,
        fade_out: 0.45
      )

      # 全8色を1枚の 64x512 アトラスに統合（1ドローコール描画で WebGL オーバーヘッドを激減）
      @tube_atlas = build_tube_atlas

      # ロープ本数ごとの単一動的統合メッシュキャッシュ（毎フレーム1回のVBO更新＋1回の描画のみ）
      @rope_meshes_by_count = Array.new(PhysicsWorld::MAX_ROPES + 1)

      # Catmull-Rom 補間 & マイターリボン計算用ワーク配列
      @rx3_buf = Array.new(RENDER_NODES, 0.0)
      @ry3_buf = Array.new(RENDER_NODES, 0.0)
      @rz3_buf = Array.new(RENDER_NODES, 0.0)
      @sx_buf  = Array.new(RENDER_NODES, 0.0)
      @sy_buf  = Array.new(RENDER_NODES, 0.0)
      @hw_buf  = Array.new(RENDER_NODES, 0.0)
      @tx_buf  = Array.new(RENDER_SEGS, 0.0)
      @ty_buf  = Array.new(RENDER_SEGS, 1.0)
      @lx_buf  = Array.new(RENDER_NODES, 0.0)
      @ly_buf  = Array.new(RENDER_NODES, 0.0)
      @rx_buf  = Array.new(RENDER_NODES, 0.0)
      @ry_buf  = Array.new(RENDER_NODES, 0.0)

      # 全ロープの全サブセグメントをZソートして1メッシュに書き込む事前確保フラット配列
      @q_lx0   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_ly0   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_lx1   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_ly1   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_rx0   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_ry0   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_rx1   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_ry1   = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_u0    = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_u1    = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_v0    = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_v1    = Array.new(MAX_RENDER_SEGS, 0.0)
      @q_shade = Array.new(MAX_RENDER_SEGS, 1.0)
      @q_zkey  = Array.new(MAX_RENDER_SEGS, 0.0)
      @sort_order = Array.new(MAX_RENDER_SEGS, 0)
      @last_total_segs = 0
    end

    def render(game)
      consume_events(game.events)
      @emitter.update

      want_hand = (game.drag_rope_idx >= 0 || game.hover_rope_idx >= 0 || game.hover_btn_id != :none)
      Window.cursor = want_hand ? :hand : :arrow

      Window.clear([18, 23, 36])
      draw_background(game.frame)
      draw_board(game)
      draw_sockets_and_top_clamps(game)
      draw_ropes_and_pins(game) unless game.mode == :generating

      # パーティクルとUIは最前面パスへ分離
      Window.flush
      @emitter.draw(z: 10.0)
      draw_left_panel(game)
      draw_right_panel(game)
      draw_generating_overlay(game) if game.mode == :generating
      draw_clear_banner(game) if game.mode == :cleared
    end

    private

    # 8色分の立体ゴムチューブテクスチャ (64x64, U方向リピート) をプロシージャル生成
    # V方向断面構造:
    #   y = 0..1, 62..63   : 完全透明 (GL_REPEAT 境界にじみ防止)
    #   y = 2..11          : 上側コンタクトシャドウ（下の紐へ落ちる柔らかい黒影）
    #   y = 12..16         : くっきり濃いダークリム（輪郭線）
    #   y = 17..46         : 3D 円柱ライティング + ゴム編み目リブ + 純白スペキュラハイライト
    #   y = 47..51         : 下側ダークリム（輪郭線）
    #   y = 52..61         : 下側コンタクトシャドウ（光源反対側なのでより濃い影を下の紐へ落とす）
    def build_tube_atlas
      bytes = Array.new(TEX_W * ATLAS_H * 4, 0)
      pi = 0
      while pi < ROPE_PALETTE.length
        pal = ROPE_PALETTE[pi]
        write_tube_band(bytes, pi, pal[0], pal[1], pal[2], pal[3])
        pi += 1
      end
      Image.from_pixels(TEX_W, ATLAS_H, bytes.pack("C*"), filter: :linear, wrap: :repeat)
    end

    def write_tube_band(bytes, band_idx, base_c, rim_c, core_c, spec_c)
      y_offset = band_idx * TEX_BAND_H

      dark_rim_r = (rim_c[0] * 0.42).to_i
      dark_rim_g = (rim_c[1] * 0.42).to_i
      dark_rim_b = (rim_c[2] * 0.42).to_i

      y = 0
      while y < TEX_BAND_H
        row_base = (y_offset + y) * TEX_W
        x = 0
        while x < TEX_W
          idx = (row_base + x) * 4
          if y <= 1 || y >= 62
            # 境界2pxは完全透明 (初期値0のまま)
          elsif y < 12
            # 上側コンタクトシャドウ (y=2..11 -> 0.0..1.0)
            t = (y - 2).to_f / 10.0
            a = (t * t * 135.0).to_i
            bytes[idx]     = 4
            bytes[idx + 1] = 6
            bytes[idx + 2] = 12
            bytes[idx + 3] = a
          elsif y > 51
            # 下側コンタクトシャドウ (光源の反対側でより濃く下の紐を暗く落とす)
            t = (61 - y).to_f / 10.0
            a = (t * t * 175.0).to_i
            bytes[idx]     = 4
            bytes[idx + 1] = 6
            bytes[idx + 2] = 12
            bytes[idx + 3] = a
          elsif y < 17 || y > 46
            # 太く明瞭なダーク輪郭リム（上下の紐の境界をスパッと切り分ける）
            bytes[idx]     = dark_rim_r
            bytes[idx + 1] = dark_rim_g
            bytes[idx + 2] = dark_rim_b
            bytes[idx + 3] = 255
          else
            # 3D 円柱法線 (ny: -1.0..+1.0, nz: 0.0..1.0)
            ny = (y.to_f - 31.5) / 15.2
            ny_sq = ny * ny
            nz = ny_sq < 1.0 ? Math.sqrt(1.0 - ny_sq) : 0.0

            # 左上前方からの平行光源
            ndotl = ny * -0.46 + nz * 0.888
            ndotl = 0.0 if ndotl < 0.0

            # ゴム紐特有の細かい編み目リブ模様（引っ張ると伸び縮みして方向も一目でわかる）
            rib_angle = ((x.to_f / TEX_W.to_f) + ny * 0.12) * (Math::PI * 2.0 * 3.0)
            rib = Math.cos(rib_angle)
            rib_mod = 1.0 + rib * 0.10

            # ベース色シェーディング (暗部 rim_c -> 中間 base_c -> 明部 core_c)
            r = 0.0
            g = 0.0
            b = 0.0
            if ndotl < 0.55
              k = ndotl / 0.55
              r = rim_c[0] + (base_c[0] - rim_c[0]) * k
              g = rim_c[1] + (base_c[1] - rim_c[1]) * k
              b = rim_c[2] + (base_c[2] - rim_c[2]) * k
            else
              k = (ndotl - 0.55) / 0.45
              r = base_c[0] + (core_c[0] - base_c[0]) * k
              g = base_c[1] + (core_c[1] - base_c[1]) * k
              b = base_c[2] + (core_c[2] - base_c[2]) * k
            end

            r *= rib_mod
            g *= rib_mod
            b *= rib_mod

            # 艶やかなスペキュラハイライト帯
            spec_d = (ny + 0.42).abs
            if spec_d < 0.24
              sp = (1.0 - spec_d / 0.24)
              sp = sp * sp * (0.68 + rib * 0.10)
              r = r + (spec_c[0] - r) * sp
              g = g + (spec_c[1] - g) * sp
              b = b + (spec_c[2] - b) * sp
            end

            # リム直近のエッジ減光（丸みを強調）
            edge_ao = 0.72 + 0.28 * nz
            ri = (r * edge_ao).to_i
            gi = (g * edge_ao).to_i
            bi = (b * edge_ao).to_i
            ri = 0 if ri < 0; ri = 255 if ri > 255
            gi = 0 if gi < 0; gi = 255 if gi > 255
            bi = 0 if bi < 0; bi = 255 if bi > 255

            bytes[idx]     = ri
            bytes[idx + 1] = gi
            bytes[idx + 2] = bi
            bytes[idx + 3] = 255
          end
          x += 1
        end
        y += 1
      end
    end

    def get_or_create_ropes_mesh(n_ropes)
      cached = @rope_meshes_by_count[n_ropes]
      return cached if cached

      total_segs = n_ropes * RENDER_SEGS
      verts = Array.new(total_segs * 4 * 8, 0.0)
      idxs = Array.new(total_segs * 6, 0)

      qi = 0
      while qi < total_segs
        vi = qi * 32
        verts[vi + 4]  = 255.0; verts[vi + 5]  = 255.0; verts[vi + 6]  = 255.0; verts[vi + 7]  = 255.0
        verts[vi + 12] = 255.0; verts[vi + 13] = 255.0; verts[vi + 14] = 255.0; verts[vi + 15] = 255.0
        verts[vi + 20] = 255.0; verts[vi + 21] = 255.0; verts[vi + 22] = 255.0; verts[vi + 23] = 255.0
        verts[vi + 28] = 255.0; verts[vi + 29] = 255.0; verts[vi + 30] = 255.0; verts[vi + 31] = 255.0

        vb = qi * 4
        ii = qi * 6
        idxs[ii]     = vb
        idxs[ii + 1] = vb + 2
        idxs[ii + 2] = vb + 1
        idxs[ii + 3] = vb + 1
        idxs[ii + 4] = vb + 2
        idxs[ii + 5] = vb + 3
        qi += 1
      end

      mesh = Mesh.from_vertices(
        verts, idxs,
        width: SCREEN_W.to_f,
        height: SCREEN_H.to_f,
        image: @tube_atlas,
        blend: :alpha
      )
      @rope_meshes_by_count[n_ropes] = mesh
      mesh
    end

    def consume_events(events)
      i = 0
      while i < events.length
        ev = events[i]
        pal = ROPE_PALETTE[ev.color_index % ROPE_PALETTE.length]
        c = pal[2]
        col = [c[0], c[1], c[2], 245]
        @emitter.start_color = col
        @emitter.end_color = [c[0], c[1], c[2], 0]
        @emitter.burst(ev.count, x: ev.x, y: ev.y, color: col)
        i += 1
      end
    end

    def draw_background(frame)
      Window.draw_rect(0, 0, SCREEN_W, SCREEN_H, color: [19, 25, 39, 255])
      Window.draw_rect(0, 0, SCREEN_W, 240, color: [28, 36, 58, 130])
      Window.draw_rect(0, 500, SCREEN_W, 220, color: [12, 16, 26, 160])

      step = 56
      x = 0
      while x <= SCREEN_W
        Window.draw_line(x, 0, x, SCREEN_H, color: [58, 74, 108, 22], width: 1.0)
        x += step
      end
      y = 0
      while y <= SCREEN_H
        Window.draw_line(0, y, SCREEN_W, y, color: [58, 74, 108, 22], width: 1.0)
        y += step
      end

      pulse = Math.sin(frame * 0.02) * 8.0
      Window.draw_circle(135.0, 120.0, 88.0 + pulse, color: [72, 118, 200, 10], border_color: [110, 165, 245, 20], border_width: 1.5)
      Window.draw_circle(1145.0, 600.0, 104.0 - pulse, color: [64, 195, 175, 10], border_color: [100, 230, 210, 20], border_width: 1.5)
    end

    def draw_board(game)
      Window.draw_rect(
        BOARD_X + 6.0, BOARD_Y + 12.0, BOARD_W, BOARD_H,
        radius: 28.0, color: [6, 9, 16, 175], shadow_blur: 22.0, shadow_color: [0, 0, 0, 160], z: 1.0
      )
      Window.draw_rect(
        BOARD_X, BOARD_Y + 8.0, BOARD_W, BOARD_H,
        radius: 26.0, color: [34, 42, 62, 255], z: 2.0
      )
      Window.draw_rect(
        BOARD_X, BOARD_Y, BOARD_W, BOARD_H,
        radius: 26.0,
        color: [47, 57, 82, 255],
        border_color: [86, 104, 142, 255],
        border_width: 2.5,
        z: 3.0
      )
      Window.draw_rect(
        BOARD_X + 20.0, BOARD_Y + 20.0, BOARD_W - 40.0, BOARD_H - 40.0,
        radius: 18.0,
        color: [38, 47, 68, 255],
        border_color: [62, 76, 108, 180],
        border_width: 1.5,
        z: 4.0
      )
      Window.draw_rect(
        BOARD_X + 40.0, TOP_RAIL_Y - 30.0, BOARD_W - 80.0, 60.0,
        radius: 30.0,
        color: [27, 34, 50, 255],
        border_color: [66, 80, 114, 200],
        border_width: 2.0,
        z: 5.0
      )
      Window.draw_rect(
        BOARD_X + 34.0, BOTTOM_RAIL_Y - 34.0, BOARD_W - 68.0, 68.0,
        radius: 34.0,
        color: [25, 31, 47, 255],
        border_color: [72, 88, 126, 220],
        border_width: 2.0,
        z: 5.0
      )
    end

    def draw_sockets_and_top_clamps(game)
      ropes = game.ropes
      i = 0
      while i < ropes.length
        r = ropes[i]
        tx = r.top_x
        ty = r.top_y
        pal = ROPE_PALETTE[r.color_index % ROPE_PALETTE.length]
        base_c = pal[0]

        if r.free
          Window.draw_circle(
            tx, ty, 23.0,
            color: [56, 224, 152, 46],
            border_color: [92, 248, 178, 220],
            border_width: 2.5,
            z: 6.0
          )
        else
          Window.draw_circle(
            tx, ty, 21.0,
            color: [16, 20, 32, 220],
            border_color: [74, 88, 122, 180],
            border_width: 2.0,
            z: 6.0
          )
        end

        Window.draw_circle(tx, ty, 13.5, color: [12, 15, 24, 255], z: 7.0)
        Window.draw_circle(
          tx, ty - 2.0, 15.0,
          color: base_c,
          border_color: pal[1],
          border_width: 2.5,
          z: 600.0
        )
        Window.draw_circle(tx - 4.0, ty - 6.0, 4.2, color: pal[3], alpha: 210, z: 601.0)
        i += 1
      end

      s_xs = game.socket_xs
      s_occ = game.socket_occ
      is_dragging = (game.drag_rope_idx >= 0)
      pulse = (Math.sin(game.frame * 0.12) + 1.0) * 0.5

      s = 0
      while s < game.num_sockets
        sx = s_xs[s]
        sy = BOTTOM_RAIL_Y
        empty = (s_occ[s] == -1)
        is_snap_target = (is_dragging && game.hover_socket_idx == s)

        if is_snap_target
          Window.draw_circle(
            sx, sy, 29.0 + pulse * 3.0,
            color: [96, 238, 188, 70],
            border_color: [140, 255, 214, 255],
            border_width: 3.0,
            z: 6.0
          )
        elsif empty && is_dragging
          Window.draw_circle(
            sx, sy, 24.5 + pulse * 2.0,
            color: [86, 176, 255, 36],
            border_color: [120, 200, 255, 190],
            border_width: 2.2,
            z: 6.0
          )
        else
          Window.draw_circle(
            sx, sy, 22.5,
            color: [18, 23, 35, 255],
            border_color: empty ? [92, 112, 156, 210] : [58, 72, 104, 180],
            border_width: 2.0,
            z: 6.0
          )
        end

        Window.draw_circle(
          sx, sy + 1.5, 15.0,
          color: [10, 13, 21, 255],
          border_color: [34, 42, 64, 220],
          border_width: 1.5,
          z: 7.0
        )

        if empty
          dot_a = is_dragging ? 200 : 95
          Window.draw_circle(sx, sy + 1.0, 4.0, color: [130, 175, 240, dot_a], z: 8.0)
        end

        s += 1
      end
    end

    def draw_ropes_and_pins(game)
      ropes = game.ropes
      n_ropes = ropes.length

      # パス1: ボード面へのドロップシャドウ（浮いている高さ Z に応じて影が離れる）
      ri = 0
      while ri < n_ropes
        r = ropes[ri]
        px = r.px
        py = r.py
        pz = r.pz

        stretch = r.tension
        stretch = 0.85 if stretch < 0.85
        stretch = 1.60 if stretch > 1.60
        thin = 1.0 / Math.sqrt(stretch)
        w_shadow_base = 19.0 * thin

        i = 0
        while i < SEGMENTS_COUNT
          z0 = pz[i] - FLOOR_Z
          z1 = pz[i + 1] - FLOOR_Z
          z0 = 0.0 if z0 < 0.0
          z1 = 0.0 if z1 < 0.0
          zm = (z0 + z1) * 0.5

          sh_x0 = px[i]     + z0 * SHADOW_DX_PER_Z + 4.0
          sh_y0 = py[i]     + z0 * SHADOW_DY_PER_Z + 5.0
          sh_x1 = px[i + 1] + z1 * SHADOW_DX_PER_Z + 4.0
          sh_y1 = py[i + 1] + z1 * SHADOW_DY_PER_Z + 5.0

          sh_alpha = (110.0 - zm * 0.45).to_i
          sh_alpha = 26 if sh_alpha < 26
          sh_w = w_shadow_base + 3.5 + zm * 0.07

          Window.draw_line(
            sh_x0, sh_y0, sh_x1, sh_y1,
            color: [7, 10, 18, sh_alpha],
            width: sh_w,
            cap: :round,
            z: 20.0
          )
          i += 1
        end
        ri += 1
      end

      # パス2: 2倍 Catmull-Rom 細分化 × マイター接続クアッドを単一メッシュに統合し1ドローコール描画
      n_colors = ROPE_PALETTE.length
      inv_atlas_h = 1.0 / ATLAS_H.to_f
      u_step = 0.85 / SUBDIV.to_f
      inv_255 = 1.0 / 255.0

      q_lx0 = @q_lx0; q_ly0 = @q_ly0; q_lx1 = @q_lx1; q_ly1 = @q_ly1
      q_rx0 = @q_rx0; q_ry0 = @q_ry0; q_rx1 = @q_rx1; q_ry1 = @q_ry1
      q_u0 = @q_u0; q_u1 = @q_u1; q_v0 = @q_v0; q_v1 = @q_v1
      q_shade = @q_shade; q_zkey = @q_zkey

      ri = 0
      while ri < n_ropes
        r = ropes[ri]
        c_idx = r.color_index % n_colors
        band_v0 = (c_idx * TEX_BAND_H + 1.0) * inv_atlas_h
        band_v1 = ((c_idx + 1) * TEX_BAND_H - 1.0) * inv_atlas_h

        px = r.px
        py = r.py
        pz = r.pz
        nn = r.n_nodes
        last_n = nn - 1

        stretch = r.tension
        stretch = 0.85 if stretch < 0.85
        stretch = 1.65 if stretch > 1.65
        thin = 1.0 / Math.sqrt(stretch)

        # 1. Catmull-Rom 補間で 3D 曲線点列 (RENDER_NODES 点) を生成
        #    ※ Z はオーバーシュート防止のため線形補間を使い、物理上の厳密な高さを100%忠実に維持する
        seg_i = 0
        while seg_i < SEGMENTS_COUNT
          i0 = seg_i > 0 ? (seg_i - 1) : 0
          i1 = seg_i
          i2 = seg_i + 1
          i3 = (seg_i + 2) <= last_n ? (seg_i + 2) : last_n

          x0 = px[i0]; x1 = px[i1]; x2 = px[i2]; x3 = px[i3]
          y0 = py[i0]; y1 = py[i1]; y2 = py[i2]; y3 = py[i3]
          z1 = pz[i1]; z2 = pz[i2]

          sub = 0
          while sub < SUBDIV
            k = seg_i * SUBDIV + sub
            if sub == 0
              @rx3_buf[k] = x1
              @ry3_buf[k] = y1
              @rz3_buf[k] = z1
            else
              t = sub.to_f / SUBDIV.to_f
              t2 = t * t
              t3 = t2 * t
              @rx3_buf[k] = 0.5 * ((2.0 * x1) + (-x0 + x2) * t + (2.0 * x0 - 5.0 * x1 + 4.0 * x2 - x3) * t2 + (-x0 + 3.0 * x1 - 3.0 * x2 + x3) * t3)
              @ry3_buf[k] = 0.5 * ((2.0 * y1) + (-y0 + y2) * t + (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * t2 + (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * t3)
              @rz3_buf[k] = z1 + (z2 - z1) * t
            end
            sub += 1
          end
          seg_i += 1
        end
        @rx3_buf[RENDER_SEGS] = px[last_n]
        @ry3_buf[RENDER_SEGS] = py[last_n]
        @rz3_buf[RENDER_SEGS] = pz[last_n]

        # 2. 各補間ノードのスクリーン座標と遠近半幅を計算
        i = 0
        while i < RENDER_NODES
          lift = @rz3_buf[i] - FLOOR_Z
          lift = 0.0 if lift < 0.0
          @sx_buf[i] = @rx3_buf[i]
          @sy_buf[i] = @ry3_buf[i] - lift * PROJ_Y_PER_Z
          persp = 1.0 + lift * 0.0028
          @hw_buf[i] = QUAD_HALF_WIDTH * thin * persp
          i += 1
        end

        # 3. 各サブセグメントの単位接線ベクトルを計算
        i = 0
        while i < RENDER_SEGS
          dx = @sx_buf[i + 1] - @sx_buf[i]
          dy = @sy_buf[i + 1] - @sy_buf[i]
          len = Math.sqrt(dx * dx + dy * dy)
          if len > 1.0e-4
            inv_l = 1.0 / len
            @tx_buf[i] = dx * inv_l
            @ty_buf[i] = dy * inv_l
          else
            @tx_buf[i] = 0.0
            @ty_buf[i] = 1.0
          end
          i += 1
        end

        # 4. 各関節のマイター法線から左右エッジ頂点 (lx, ly) / (rx, ry) を算出
        i = 0
        while i < RENDER_NODES
          tx = 0.0
          ty = 1.0
          n0x = -1.0
          n0y = 0.0
          if i == 0
            tx = @tx_buf[0]
            ty = @ty_buf[0]
            n0x = -ty
            n0y = tx
          elsif i == RENDER_SEGS
            tx = @tx_buf[RENDER_SEGS - 1]
            ty = @ty_buf[RENDER_SEGS - 1]
            n0x = -ty
            n0y = tx
          else
            t0x = @tx_buf[i - 1]
            t0y = @ty_buf[i - 1]
            t1x = @tx_buf[i]
            t1y = @ty_buf[i]
            n0x = -t0y
            n0y = t0x
            tx = t0x + t1x
            ty = t0y + t1y
            tl = Math.sqrt(tx * tx + ty * ty)
            if tl > 1.0e-4
              tx /= tl
              ty /= tl
            else
              tx = t1x
              ty = t1y
            end
          end

          nx = -ty
          ny = tx
          dot = nx * n0x + ny * n0y
          miter = dot > 0.72 ? (1.0 / dot) : (1.0 / 0.72)
          hw = @hw_buf[i] * miter

          cx = @sx_buf[i]
          cy = @sy_buf[i]
          @lx_buf[i] = cx + nx * hw
          @ly_buf[i] = cy + ny * hw
          @rx_buf[i] = cx - nx * hw
          @ry_buf[i] = cy - ny * hw
          i += 1
        end

        # 5. 各サブセグメント情報をフラットバッファへ書き込み
        slot_base = ri * RENDER_SEGS
        i = 0
        while i < RENDER_SEGS
          slot = slot_base + i
          q_lx0[slot] = @lx_buf[i]
          q_ly0[slot] = @ly_buf[i]
          q_lx1[slot] = @lx_buf[i + 1]
          q_ly1[slot] = @ly_buf[i + 1]
          q_rx0[slot] = @rx_buf[i]
          q_ry0[slot] = @ry_buf[i]
          q_rx1[slot] = @rx_buf[i + 1]
          q_ry1[slot] = @ry_buf[i + 1]

          q_u0[slot] = i.to_f * u_step
          q_u1[slot] = (i + 1).to_f * u_step
          q_v0[slot] = band_v0
          q_v1[slot] = band_v1

          zm = (@rz3_buf[i] + @rz3_buf[i + 1]) * 0.5
          lift_m = zm - FLOOR_Z
          lift_m = 0.0 if lift_m < 0.0

          shade_t = lift_m / 22.0
          shade_t = 1.0 if shade_t > 1.0
          q_shade[slot] = (192.0 + 63.0 * shade_t) * inv_255
          q_zkey[slot] = zm + ri * 0.002 + i * 0.00002
          i += 1
        end

        draw_movable_pin(game, r, ri)
        ri += 1
      end

      total_segs = n_ropes * RENDER_SEGS
      return if total_segs == 0

      order = @sort_order
      if total_segs != @last_total_segs
        k = 0
        while k < total_segs
          order[k] = k
          k += 1
        end
        @last_total_segs = total_segs
      end

      # 前フレームの並び順を引き継いだ挿入ソート（ほぼ整列済みのため実質 O(N)）
      k = 1
      while k < total_segs
        key_idx = order[k]
        key_z = q_zkey[key_idx]
        m = k - 1
        while m >= 0 && q_zkey[order[m]] > key_z
          order[m + 1] = order[m]
          m -= 1
        end
        order[m + 1] = key_idx
        k += 1
      end

      # 奥→手前順に単一メッシュの頂点配列へ直接書き込んで1ドローコールで描画
      mesh = get_or_create_ropes_mesh(n_ropes)
      verts = mesh.vertices
      k = 0
      while k < total_segs
        s = order[k]
        vi = k * 32
        u0 = q_u0[s]
        u1 = q_u1[s]
        v0 = q_v0[s]
        v1 = q_v1[s]
        sh = q_shade[s]

        # 0: 左始点
        verts[vi]      = q_lx0[s]
        verts[vi + 1]  = q_ly0[s]
        verts[vi + 2]  = u0
        verts[vi + 3]  = v0
        verts[vi + 4]  = sh
        verts[vi + 5]  = sh
        verts[vi + 6]  = sh
        verts[vi + 7]  = 1.0

        # 1: 左終点
        verts[vi + 8]  = q_lx1[s]
        verts[vi + 9]  = q_ly1[s]
        verts[vi + 10] = u1
        verts[vi + 11] = v0
        verts[vi + 12] = sh
        verts[vi + 13] = sh
        verts[vi + 14] = sh
        verts[vi + 15] = 1.0

        # 2: 右始点
        verts[vi + 16] = q_rx0[s]
        verts[vi + 17] = q_ry0[s]
        verts[vi + 18] = u0
        verts[vi + 19] = v1
        verts[vi + 20] = sh
        verts[vi + 21] = sh
        verts[vi + 22] = sh
        verts[vi + 23] = 1.0

        # 3: 右終点
        verts[vi + 24] = q_rx1[s]
        verts[vi + 25] = q_ry1[s]
        verts[vi + 26] = u1
        verts[vi + 27] = v1
        verts[vi + 28] = sh
        verts[vi + 29] = sh
        verts[vi + 30] = sh
        verts[vi + 31] = 1.0

        k += 1
      end

      mesh.mark_dirty!
      mesh.draw(0.0, 0.0, anchor: :top_left, z: 150.0)
    end

    def draw_movable_pin(game, rope, rope_idx)
      pal = ROPE_PALETTE[rope.color_index % ROPE_PALETTE.length]
      is_dragged = (game.drag_rope_idx == rope_idx)
      is_hovered = (!is_dragged && game.drag_rope_idx < 0 && game.hover_rope_idx == rope_idx)

      lift = rope.pin_z - FLOOR_Z
      lift = 0.0 if lift < 0.0

      px = rope.pin_x
      py = rope.pin_y - lift * PROJ_Y_PER_Z

      scale = is_dragged ? 1.16 : (is_hovered ? 1.07 : 1.0)
      z_pin = 160.0 + rope.pin_z + (is_dragged ? 120.0 : 25.0)

      sh_x = rope.pin_x + lift * SHADOW_DX_PER_Z + 4.0
      sh_y = rope.pin_y + lift * SHADOW_DY_PER_Z + 6.0
      sh_r = 18.0 + lift * 0.08
      sh_a = (135.0 - lift * 0.55).to_i
      sh_a = 35 if sh_a < 35
      Window.draw_circle(sh_x, sh_y, sh_r, color: [6, 8, 15, sh_a], z: 22.0)

      if is_hovered
        Window.draw_circle(
          px, py - 3.0, 26.0,
          color: [255, 255, 255, 28],
          border_color: [255, 255, 255, 195],
          border_width: 2.2,
          z: z_pin - 2.0
        )
      end

      if lift > 4.0
        Window.draw_line(
          px, py + 4.0, px, py + 15.0 * scale,
          color: [168, 182, 210, 255],
          border_color: [52, 62, 86, 255],
          border_width: 2.0,
          width: 10.0 * scale,
          cap: :round,
          z: z_pin - 1.0
        )
      end

      Window.draw_circle(
        px, py + 2.0, 18.5 * scale,
        color: pal[1],
        border_color: [22, 26, 38, 240],
        border_width: 2.5,
        z: z_pin
      )

      Window.draw_circle(
        px, py - 4.0 * scale, 16.5 * scale,
        color: pal[0],
        border_color: pal[1],
        border_width: 2.2,
        z: z_pin + 1.0
      )
      Window.draw_circle(
        px - 1.5 * scale, py - 6.0 * scale, 10.2 * scale,
        color: pal[2],
        alpha: 215,
        z: z_pin + 2.0
      )
      Window.draw_circle(
        px - 5.0 * scale, py - 9.5 * scale, 4.4 * scale,
        color: pal[3],
        alpha: 235,
        z: z_pin + 3.0
      )

      Window.draw_text(
        px, py - 4.0 * scale, (rope.id + 1).to_s,
        size: (14.0 * scale).to_i,
        color: [255, 255, 255, 245],
        outline_width: 1.6,
        outline_color: pal[1],
        align: :center,
        valign: :center,
        z: z_pin + 4.0
      )
    end

    def draw_left_panel(game)
      px = 22.0
      py = 58.0
      pw = 222.0
      ph = 604.0

      Window.draw_rect(
        px, py, pw, ph,
        radius: 20.0,
        color: [25, 32, 49, 236],
        border_color: [66, 84, 122, 210],
        border_width: 2.0,
        z: 50.0
      )

      Window.draw_text(
        px + pw * 0.5, py + 24.0, "RUBBER TANGLE",
        size: 21, color: [255, 218, 108, 255],
        outline_width: 2.5, outline_color: [28, 20, 10, 255],
        align: :center, z: 52.0
      )
      Window.draw_text(
        px + pw * 0.5, py + 52.0, "3D ゴム紐ほどきパズル",
        size: 13, color: [168, 192, 232, 235],
        align: :center, z: 52.0
      )

      Window.draw_text(
        px + pw * 0.5, py + 86.0, "STAGE",
        size: 13, color: [138, 160, 202, 230],
        align: :center, z: 52.0
      )

      draw_ui_button(
        GameState::BTN_PREV_10, "-10",
        hovered: game.hover_btn_id == :prev_10,
        disabled: game.stage <= 1,
        font_size: 13
      )
      draw_ui_button(
        GameState::BTN_PREV_STAGE, "◀",
        hovered: game.hover_btn_id == :prev_stage,
        disabled: game.stage <= 1,
        font_size: 13
      )
      Window.draw_rect(
        106.0, 166.0, 54.0, 42.0,
        radius: 10.0,
        color: [16, 21, 34, 240],
        border_color: [74, 96, 140, 200],
        border_width: 1.5,
        z: 52.0
      )
      Window.draw_text(
        133.0, 187.0, game.stage.to_s,
        size: 22, color: [255, 255, 255, 255],
        align: :center, valign: :center, z: 53.0
      )
      draw_ui_button(
        GameState::BTN_NEXT_STAGE, "▶",
        hovered: game.hover_btn_id == :next_stage,
        disabled: false,
        font_size: 13
      )
      draw_ui_button(
        GameState::BTN_NEXT_10, "+10",
        hovered: game.hover_btn_id == :next_10,
        disabled: false,
        font_size: 13
      )

      draw_stat_card(px + 14.0, 228.0, pw - 28.0, 66.0, "ピン構成", "上 #{game.num_ropes}本 / 下 #{game.num_sockets}穴", [122, 210, 255, 255])

      cross = game.world.total_crossings
      cross_col = if game.mode == :generating
                    [156, 184, 224, 255]
                  elsif cross == 0
                    [98, 246, 174, 255]
                  else
                    [255, 164, 112, 255]
                  end
      cross_label = if game.mode == :generating
                      "生成中..."
                    elsif cross == 0
                      "0（解消！）"
                    else
                      "#{cross} 箇所"
                    end
      draw_stat_card(px + 14.0, 306.0, pw - 28.0, 66.0, "残りの絡まり", cross_label, cross_col)

      draw_stat_card(px + 14.0, 384.0, pw - 28.0, 66.0, "移動回数（制限なし）", "#{game.moves} 回", [230, 238, 255, 255])

      draw_ui_button(
        GameState::BTN_RESET, "やり直す [R]",
        hovered: game.hover_btn_id == :reset,
        accent: [46, 78, 140]
      )
      draw_ui_button(
        GameState::BTN_SHUFFLE, "別の絡まりを生成 [N]",
        hovered: game.hover_btn_id == :shuffle,
        accent: [34, 108, 104]
      )
      mute_label = game.audio.muted ? "サウンド: OFF [M]" : "サウンド: ON [M]"
      draw_ui_button(
        GameState::BTN_MUTE, mute_label,
        hovered: game.hover_btn_id == :mute,
        accent: game.audio.muted ? [54, 60, 76] : [58, 70, 104]
      )
    end

    def draw_right_panel(game)
      px = 1036.0
      py = 58.0
      pw = 222.0
      ph = 604.0

      Window.draw_rect(
        px, py, pw, ph,
        radius: 20.0,
        color: [25, 32, 49, 236],
        border_color: [66, 84, 122, 210],
        border_width: 2.0,
        z: 50.0
      )

      Window.draw_text(
        px + pw * 0.5, py + 24.0, "HOW TO PLAY",
        size: 18, color: [150, 216, 255, 255],
        align: :center, z: 52.0
      )

      tips = "1. 下側のピンをドラッグ\n   して持ち上げます\n\n2. 他の紐の上を跨いで\n   空いている穴へ挿します\n\n3. すべての紐の交差を\n   ほどけばクリア！\n   （手数制限はありません）"
      Window.draw_text(
        px + 18.0, py + 62.0, tips,
        size: 14, color: [214, 226, 248, 240],
        line_spacing: 1.42, z: 52.0
      )

      Window.draw_line(px + 18.0, py + 278.0, px + pw - 18.0, py + 278.0, color: [68, 86, 124, 160], width: 1.5, z: 52.0)
      Window.draw_text(
        px + pw * 0.5, py + 292.0, "紐の状態モニター",
        size: 15, color: [168, 192, 232, 245],
        align: :center, z: 52.0
      )

      ropes = game.ropes
      i = 0
      while i < ropes.length
        r = ropes[i]
        ry = py + 328.0 + i * 32.0
        pal = ROPE_PALETTE[r.color_index % ROPE_PALETTE.length]

        Window.draw_rect(
          px + 16.0, ry, pw - 32.0, 26.0,
          radius: 8.0,
          color: r.free ? [32, 62, 56, 190] : [20, 26, 40, 190],
          border_color: r.free ? [76, 214, 156, 190] : [58, 72, 102, 150],
          border_width: 1.2,
          z: 52.0
        )
        Window.draw_circle(px + 32.0, ry + 13.0, 7.5, color: pal[0], border_color: pal[3], border_width: 1.2, z: 53.0)
        Window.draw_text(
          px + 48.0, ry + 13.0, "##{r.id + 1}",
          size: 13, color: [235, 242, 255, 245],
          valign: :center, z: 53.0
        )

        st_text = r.free ? "FREE!" : "絡まり ×#{r.crossing_count}"
        st_col  = r.free ? [106, 248, 180, 255] : [255, 178, 130, 240]
        Window.draw_text(
          px + pw - 26.0, ry + 13.0, st_text,
          size: 13, color: st_col,
          align: :right, valign: :center, z: 53.0
        )
        i += 1
      end
    end

    def draw_stat_card(x, y, w, h, label, value, val_color)
      Window.draw_rect(
        x, y, w, h,
        radius: 12.0,
        color: [17, 22, 35, 235],
        border_color: [58, 76, 112, 190],
        border_width: 1.5,
        z: 52.0
      )
      Window.draw_text(
        x + w * 0.5, y + 11.0, label,
        size: 12, color: [144, 166, 206, 230],
        align: :center, z: 53.0
      )
      Window.draw_text(
        x + w * 0.5, y + 36.0, value,
        size: 19, color: val_color,
        align: :center, z: 53.0
      )
    end

    def draw_ui_button(rect, text, hovered: false, disabled: false, accent: [46, 78, 140], font_size: 15)
      x = rect[0]
      y = rect[1]
      w = rect[2]
      h = rect[3]

      bg = if disabled
             [30, 36, 50, 160]
           elsif hovered
             [accent[0] + 28, accent[1] + 28, accent[2] + 28, 250]
           else
             [accent[0], accent[1], accent[2], 242]
           end
      bd = if disabled
             [56, 66, 86, 130]
           elsif hovered
             [215, 238, 255, 255]
           else
             [122, 158, 214, 215]
           end
      tc = disabled ? [110, 122, 148, 160] : [248, 251, 255, 255]

      Window.draw_rect(
        x, y, w, h,
        radius: 10.0,
        color: bg,
        border_color: bd,
        border_width: hovered ? 2.2 : 1.5,
        z: 52.0
      )
      Window.draw_text(
        x + w * 0.5, y + h * 0.5, text,
        size: font_size, color: tc,
        align: :center, valign: :center,
        z: 53.0
      )
    end

    def draw_generating_overlay(game)
      bx = 440.0
      by = 300.0
      bw = 400.0
      bh = 120.0

      Window.draw_rect(
        bx, by, bw, bh,
        radius: 18.0,
        color: [18, 25, 42, 232],
        border_color: [96, 164, 238, 220],
        border_width: 2.0,
        z: 88.0
      )

      Window.draw_text(
        640.0, by + 36.0, "STAGE #{game.stage} の絡まりを生成中...",
        size: 18, color: [232, 242, 255, 255],
        align: :center, valign: :center, z: 90.0
      )

      bar_x = bx + 36.0
      bar_y = by + 72.0
      bar_w = bw - 72.0
      bar_h = 16.0
      Window.draw_rect(
        bar_x, bar_y, bar_w, bar_h,
        radius: 8.0,
        color: [10, 14, 24, 255],
        border_color: [66, 86, 126, 200],
        border_width: 1.5,
        z: 90.0
      )

      fill_w = bar_w * game.gen_progress
      fill_w = 16.0 if fill_w < 16.0
      fill_w = bar_w if fill_w > bar_w
      Window.draw_rect(
        bar_x, bar_y, fill_w, bar_h,
        radius: 8.0,
        color: [46, 204, 178, 255],
        z: 91.0
      )
    end

    def draw_clear_banner(game)
      t = game.clear_timer
      fade = t * 14
      fade = 235 if fade > 235

      bx = 420.0
      by = 232.0
      bw = 440.0
      bh = 252.0

      Window.draw_rect(
        bx, by, bw, bh,
        radius: 24.0,
        color: [18, 26, 44, fade],
        border_color: [110, 245, 190, 245],
        border_width: 3.0,
        shadow_blur: 24.0,
        shadow_color: [0, 0, 0, 180],
        z: 90.0
      )

      Window.draw_text(
        640.0, by + 44.0, "UNTANGLED!",
        size: 38, color: [118, 255, 196, 255],
        outline_width: 2.8, outline_color: [12, 36, 28, 255],
        align: :center, valign: :center, z: 92.0
      )
      Window.draw_text(
        640.0, by + 92.0, "STAGE #{game.stage} クリア！（移動 #{game.moves} 回）",
        size: 18, color: [232, 242, 255, 255],
        align: :center, valign: :center, z: 92.0
      )

      next_stage = game.stage + 1
      sp_idx = next_stage - 1
      next_ropes = sp_idx < STAGE_SPECS.length ? STAGE_SPECS[sp_idx][0] : 8
      next_socks = sp_idx < STAGE_SPECS.length ? STAGE_SPECS[sp_idx][1] : ((next_stage % 2 == 0) ? 10 : 9)
      Window.draw_text(
        640.0, by + 128.0, "次ステージ: 上 #{next_ropes}本 / 下 #{next_socks}穴",
        size: 14, color: [172, 206, 250, 240],
        align: :center, valign: :center, z: 92.0
      )

      hov = (game.hover_btn_id == :clear_next)
      rect = GameState::BTN_CLEAR_NEXT
      Window.draw_rect(
        rect[0], rect[1], rect[2], rect[3],
        radius: 16.0,
        color: hov ? [54, 182, 130, 255] : [36, 148, 104, 250],
        border_color: [190, 255, 226, 255],
        border_width: hov ? 3.0 : 2.0,
        z: 92.0
      )
      Window.draw_text(
        rect[0] + rect[2] * 0.5, rect[1] + rect[3] * 0.5,
        "次のステージへ ▶ [SPACE]",
        size: 19, color: [255, 255, 255, 255],
        align: :center, valign: :center, z: 93.0
      )
    end
  end
end
