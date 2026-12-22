# frozen_string_literal: true

module JellySlice
  # ゼリースライス描画レンダラー（動的メッシュ・艶エッジ・ガラス水槽・充填ゲージ・UI）
  class Renderer
    def initialize
      @camera = Camera.new(
        x: SCREEN_W * 0.5,
        y: SCREEN_H * 0.5,
        width: SCREEN_W,
        height: SCREEN_H
      )

      @emitter = ParticleEmitter.new(
        0.0, 0.0,
        max_particles: 1200,
        emitting: false,
        lifetime: 34.0,
        lifetime_var: 14.0,
        speed: 3.4,
        speed_var: 2.2,
        spread: 360.0,
        gravity_y: 0.22,
        drag: 0.04,
        wobble_amp: 0.0,
        start_size: 13.0,
        end_size: 2.0,
        size_var: 0.35,
        shape: :circle,
        blend: :alpha,
        fade_out: 0.45
      )

      @highlight_color = [255, 255, 255, 130]
    end

    def render(game)
      consume_events(game.events)
      @camera.update
      @emitter.update

      Window.clear([14, 18, 30])
      draw_background(game.frame)

      Window.camera(@camera) do
        draw_board_interior(game)
        draw_drop_guide(game)
        draw_bodies(game)
        draw_clear_flashes(game)
        draw_board_frame(game)
        @emitter.draw
        draw_floating_texts(game)
      end

      Window.without_camera do
        draw_left_panel(game)
        draw_right_panel(game)
        draw_gameover_overlay(game) if game.mode == :gameover
      end
    end

    private

    def consume_events(events)
      i = 0
      while i < events.length
        ev = events[i]
        type = ev[:type]
        if type == :shake
          @camera.shake(ev[:intensity], ev[:duration])
        elsif type == :burst
          c = ev[:color]
          col = [c[0], c[1], c[2], 245]
          @emitter.start_color = col
          @emitter.end_color   = [c[0], c[1], c[2], 0]
          @emitter.burst(ev[:count], x: ev[:x], y: ev[:y], color: col)
        end
        i += 1
      end
    end

    def draw_background(frame)
      # 奥行き感のあるグラデーション風バンド
      Window.draw_rect(0, 0, SCREEN_W, SCREEN_H, color: [15, 20, 34, 255])
      Window.draw_rect(0, 0, SCREEN_W, 240, color: [24, 30, 52, 160])
      Window.draw_rect(0, 460, SCREEN_W, 260, color: [10, 12, 22, 180])

      # うっすら漂う背景のグリッド線
      step = 48
      x = 0
      while x <= SCREEN_W
        Window.draw_line(x, 0, x, SCREEN_H, color: [48, 62, 95, 26], width: 1.0)
        x += step
      end
      y = 0
      while y <= SCREEN_H
        Window.draw_line(0, y, SCREEN_W, y, color: [48, 62, 95, 26], width: 1.0)
        y += step
      end

      # 淡い背景の泡オーナメント
      i = 0
      while i < 6
        bx = 90.0 + ((i * 163) % 780)
        by = (SCREEN_H - ((frame * (0.35 + i * 0.08) + i * 130) % (SCREEN_H + 120))) + 40.0
        br = 22.0 + (i % 3) * 14.0
        Window.draw_circle(bx, by, br, color: [95, 145, 220, 14], border_color: [160, 210, 255, 22], border_width: 1.5)
        i += 1
      end
    end

    def draw_board_interior(game)
      # ガラス水槽の半透明インナー背景
      Window.draw_rect(BOARD_X, BOARD_Y, BOARD_W, BOARD_H, radius: 6.0, color: [8, 12, 22, 225])

      # 薄いグリッド目盛り
      c = 1
      while c < BOARD_COLS
        gx = BOARD_X + c * CELL_SIZE
        Window.draw_line(gx, BOARD_Y, gx, BOARD_Y + BOARD_H, color: [75, 95, 130, 32], width: 1.0)
        c += 1
      end

      # 行ごとの充填率帯＆右端ゲージ
      fills = game.line_fill
      holds = game.line_hold
      pulse = 0.5 + 0.5 * Math.sin(game.frame * 0.25)

      r = 0
      while r < BOARD_ROWS
        ry = BOARD_Y + r * CELL_SIZE
        Window.draw_line(BOARD_X, ry, BOARD_X + BOARD_W, ry, color: [75, 95, 130, 32], width: 1.0) if r > 0

        ratio = fills[r]
        hold  = holds[r]
        if ratio >= 0.65
          band_a = if ratio >= LINE_CLEAR_THRESHOLD
                     (35.0 + pulse * 50.0 + (hold.to_f / LINE_CLEAR_HOLD_FRAMES.to_f) * 60.0).to_i
                   else
                     ((ratio - 0.65) * 90.0).to_i
                   end
          band_col = ratio >= LINE_CLEAR_THRESHOLD ? [255, 230, 120, band_a] : [130, 210, 255, band_a]
          Window.draw_rect(BOARD_X + 2.0, ry + 1.0, BOARD_W - 4.0, CELL_SIZE - 2.0, color: band_col)
        end

        # 右端の充填バー
        if ratio > 0.02
          bar_h = (CELL_SIZE - 6.0) * [ratio, 1.0].min
          bar_col = if ratio >= LINE_CLEAR_THRESHOLD
                      [255, 230, 95, 255]
                    elsif ratio >= 0.65
                      [110, 225, 255, 220]
                    else
                      [80, 130, 185, 160]
                    end
          Window.draw_rect(BOARD_X + BOARD_W + 8.0, ry + CELL_SIZE - 3.0 - bar_h, 6.0, bar_h, radius: 2.0, color: bar_col)
        end
        r += 1
      end

      # デッドライン（破線）
      danger_ratio = game.danger_timer.to_f / DANGER_FRAMES_LIMIT.to_f
      line_col = danger_ratio > 0.01 ? [255, 70, 90, (140 + pulse * 115).to_i] : [255, 95, 115, 115]
      dx = BOARD_X + 6.0
      while dx < BOARD_X + BOARD_W - 10.0
        Window.draw_line(dx, DANGER_Y, dx + 10.0, DANGER_Y, color: line_col, width: 2.0)
        dx += 18.0
      end
      if danger_ratio > 0.01
        gw = BOARD_W * [danger_ratio, 1.0].min
        Window.draw_rect(BOARD_X, DANGER_Y - 5.0, gw, 5.0, color: [255, 65, 85, 150])
      end
    end

    def draw_drop_guide(game)
      act = game.active_body
      return unless act && game.mode == :playing

      gx = act.min_x
      gw = act.max_x - act.min_x
      return if gw <= 2.0

      c = act.color
      top_y = act.max_y < BOARD_Y ? BOARD_Y : act.max_y
      if top_y < BOARD_Y + BOARD_H
        Window.draw_rect(gx, top_y, gw, BOARD_Y + BOARD_H - top_y, color: [c[0], c[1], c[2], 16])
        Window.draw_line(gx, top_y, gx, BOARD_Y + BOARD_H, color: [c[0], c[1], c[2], 42], width: 1.0)
        Window.draw_line(gx + gw, top_y, gx + gw, BOARD_Y + BOARD_H, color: [c[0], c[1], c[2], 42], width: 1.0)
      end
    end

    def draw_bodies(game)
      bodies = game.bodies
      n = bodies.length
      bi = 0
      while bi < n
        b = bodies[bi]
        b.sync_mesh!
        b.mesh.draw(0.0, 0.0, anchor: :top_left)

        # 外周のプルプル輪郭線 & 上向きエッジの艶ハイライト
        px = b.px
        py = b.py
        ba = b.border_a
        bb = b.border_b
        nb = b.n_border
        c  = b.color

        edge_col = (b == game.active_body) ? b.active_edge_color : b.edge_color
        hi_col = @highlight_color

        e = 0
        while e < nb
          ia = ba[e]; ib = bb[e]
          x0 = px[ia]; y0 = py[ia]
          x1 = px[ib]; y1 = py[ib]
          Window.draw_line(x0, y0, x1, y1, color: edge_col, width: 2.8, cap: :round)

          ex = x1 - x0
          ey = y1 - y0
          elen = Math.sqrt(ex * ex + ey * ey)
          if elen > 1e-3
            nx = ey / elen
            ny = -ex / elen
            if ny < -0.25
              ox = -nx * 2.5
              oy = -ny * 2.5
              Window.draw_line(x0 + ox, y0 + oy, x1 + ox, y1 + oy, color: hi_col, width: 2.2, cap: :round)
            end
          end
          e += 1
        end

        bi += 1
      end
    end

    def draw_clear_flashes(game)
      flashes = game.clear_flashes
      i = 0
      while i < flashes.length
        fl = flashes[i]
        t = fl[:timer].to_f / fl[:max_timer].to_f
        a = (t * 210.0).to_i
        expand = (1.0 - t) * 10.0
        Window.draw_rect(
          BOARD_X - 4.0,
          fl[:y] - expand * 0.5,
          BOARD_W + 8.0,
          CELL_SIZE + expand,
          radius: 4.0,
          color: [255, 250, 200, a]
        )
        i += 1
      end
    end

    def draw_board_frame(game)
      # 外枠ガラスフレーム
      Window.draw_rect(
        BOARD_X - 4.0, BOARD_Y - 4.0,
        BOARD_W + 8.0, BOARD_H + 8.0,
        radius: 10.0,
        color: [0, 0, 0, 0],
        border_color: [145, 195, 255, 200],
        border_width: 3.5,
        shadow_blur: 14.0,
        shadow_color: [40, 95, 180, 90]
      )
      # 右端充填バーの枠
      Window.draw_rect(
        BOARD_X + BOARD_W + 6.0, BOARD_Y,
        10.0, BOARD_H,
        radius: 3.0,
        color: [12, 16, 28, 180],
        border_color: [100, 130, 180, 100],
        border_width: 1.0
      )
      # ガラス反射ハイライト（左上）
      Window.draw_line(BOARD_X + 10.0, BOARD_Y + 12.0, BOARD_X + 10.0, BOARD_Y + 180.0, color: [255, 255, 255, 34], width: 3.0, cap: :round)
      Window.draw_line(BOARD_X + 18.0, BOARD_Y + 26.0, BOARD_X + 18.0, BOARD_Y + 95.0, color: [255, 255, 255, 20], width: 2.0, cap: :round)
    end

    def draw_floating_texts(game)
      fts = game.floating_texts
      i = 0
      while i < fts.length
        ft = fts[i]
        alpha = ((ft[:life].to_f / ft[:max_life].to_f) * 255.0).to_i
        alpha = 255 if alpha > 255
        c = ft[:color]
        Window.draw_text(
          ft[:x], ft[:y], ft[:text],
          size: 20,
          align: :center,
          valign: :center,
          color: [c[0], c[1], c[2], alpha],
          outline_width: 3.0,
          outline_color: [10, 15, 28, alpha]
        )
        i += 1
      end
    end

    def draw_left_panel(game)
      px = 30.0
      pw = 240.0

      # タイトル
      Window.draw_text(px, 60.0, "JELLY", size: 36, color: [95, 235, 255, 255], outline_width: 3.0, outline_color: [12, 35, 65, 255])
      Window.draw_text(px + 2.0, 96.0, "SLICE", size: 34, color: [255, 195, 95, 255], outline_width: 3.0, outline_color: [65, 30, 12, 255])
      Window.draw_text(px + 2.0, 136.0, "SOFT-BODY PUZZLE", size: 13, color: [165, 190, 230, 220])

      # HOLD ボックス
      draw_panel_box(px, 174.0, pw, 122.0, "HOLD  [C / SHIFT]")
      if game.hold_kind
        dim = game.hold_used ? 120 : 255
        draw_mini_piece(game.hold_kind, game.hold_color, px + pw * 0.5, 246.0, 20.0, dim)
      else
        Window.draw_text(px + pw * 0.5, 242.0, "EMPTY", size: 14, align: :center, color: [110, 130, 165, 160])
      end

      # 硬さプリセット
      draw_panel_box(px, 316.0, pw, 136.0, "PHYSICS  [1 / 2 / 3]")
      idx = 0
      while idx < PRESETS.length
        pr = PRESETS[idx]
        active = (idx == game.preset_index)
        by = 348.0 + idx * 32.0
        bg_col = active ? [65, 145, 225, 190] : [25, 35, 58, 160]
        bd_col = active ? [150, 230, 255, 255] : [80, 105, 145, 100]
        Window.draw_rect(px + 14.0, by, pw - 28.0, 26.0, radius: 5.0, color: bg_col, border_color: bd_col, border_width: 1.5)
        Window.draw_text(px + 24.0, by + 5.0, "[#{idx + 1}] #{pr.label}", size: 14, color: active ? [255, 255, 255, 255] : [170, 190, 220, 210])
        idx += 1
      end

      # 操作ガイド
      draw_panel_box(px, 472.0, pw, 204.0, "CONTROLS")
      lines = [
        "← / → (A/D) : 移動 / 押込",
        "↑ / X / Z   : 回転 / ねじる",
        "↓ (S)       : ソフトドロップ",
        "SPACE       : 叩きつけ落下",
        "C / SHIFT   : ホールド",
        "1 / 2 / 3   : 硬さ切替",
        "R / M       : リセット / 消音",
        "TOUCH: ドラッグ/タップ/下フリック"
      ]
      li = 0
      while li < lines.length
        sz = (li == 7) ? 11 : 13
        col = (li == 7) ? [145, 225, 255, 235] : [195, 215, 240, 230]
        Window.draw_text(px + 14.0, 504.0 + li * 20.5, lines[li], size: sz, color: col)
        li += 1
      end
    end

    def draw_right_panel(game)
      px = BOARD_X + BOARD_W + 36.0
      pw = 240.0

      # NEXT ボックス
      draw_panel_box(px, 64.0, pw, 276.0, "NEXT")
      nq = game.next_queue
      nc = game.next_colors
      ni = 0
      while ni < 3 && ni < nq.length
        kind = nq[ni]
        sc = ni == 0 ? 22.0 : 17.0
        cy = 132.0 + ni * 80.0
        draw_mini_piece(kind, nc[ni], px + pw * 0.5, cy, sc, 255)
        ni += 1
      end

      # SCORE ボックス
      draw_panel_box(px, 360.0, pw, 210.0, "SCORE")
      Window.draw_text(px + 18.0, 392.0, "#{game.score}", size: 32, color: [255, 240, 145, 255])

      Window.draw_text(px + 18.0, 440.0, "HIGH", size: 12, color: [150, 175, 215, 210])
      Window.draw_text(px + 18.0, 456.0, "#{game.high_score}", size: 20, color: [215, 230, 250, 240])

      Window.draw_text(px + 130.0, 440.0, "LINES", size: 12, color: [150, 175, 215, 210])
      Window.draw_text(px + 130.0, 456.0, "#{game.lines}", size: 20, color: [120, 235, 255, 240])

      Window.draw_text(px + 18.0, 496.0, "COMBO", size: 12, color: [150, 175, 215, 210])
      combo_col = game.combo >= 2 ? [255, 195, 85, 255] : [180, 195, 220, 200]
      Window.draw_text(px + 18.0, 512.0, "x#{game.combo}", size: 22, color: combo_col)

      pct = (game.max_fill * 100.0).to_i
      Window.draw_text(px + 130.0, 496.0, "MAX FILL", size: 12, color: [150, 175, 215, 210])
      fill_col = pct >= (LINE_CLEAR_THRESHOLD * 100).to_i ? [255, 230, 95, 255] : [195, 220, 245, 230]
      Window.draw_text(px + 130.0, 512.0, "#{pct}%", size: 22, color: fill_col)

      # ヒント / リトライボタン
      draw_panel_box(px, 590.0, pw, 86.0, "HINT")
      Window.draw_text(px + 14.0, 616.0, "SPACE/下フリックで叩き込み!", size: 12, color: [255, 220, 120, 240])
      Window.draw_rect(
        px + 14.0, 636.0, pw - 28.0, 30.0,
        radius: 6.0,
        color: [45, 80, 130, 215],
        border_color: [130, 205, 255, 210],
        border_width: 1.5
      )
      Window.draw_text(px + pw * 0.5, 651.0, "RETRY [R]", size: 14, align: :center, valign: :center, color: [240, 250, 255, 255])
    end

    def draw_panel_box(x, y, w, h, title)
      Window.draw_rect(
        x, y, w, h,
        radius: 10.0,
        color: [16, 23, 39, 210],
        border_color: [105, 145, 205, 115],
        border_width: 1.5
      )
      Window.draw_text(x + 14.0, y + 9.0, title, size: 12, color: [145, 185, 235, 225])
    end

    def draw_mini_piece(kind, color_idx, center_x, center_y, cell_sz, alpha)
      data  = SHAPES[kind]
      cells = data[:cells]
      c     = JELLY_COLORS[color_idx.to_i]

      min_x = 99; min_y = 99; max_x = -99; max_y = -99
      i = 0
      while i < cells.length
        cx = cells[i][0]; cy = cells[i][1]
        min_x = cx if cx < min_x
        min_y = cy if cy < min_y
        max_x = cx if cx > max_x
        max_y = cy if cy > max_y
        i += 1
      end

      span_x = max_x - min_x + 1
      span_y = max_y - min_y + 1
      max_span = span_x > span_y ? span_x : span_y
      sz = max_span >= 3 ? (cell_sz * 0.78) : cell_sz

      ox = center_x - (min_x + max_x + 1) * 0.5 * sz
      oy = center_y - (min_y + max_y + 1) * 0.5 * sz

      i = 0
      while i < cells.length
        rx = ox + cells[i][0] * sz
        ry = oy + cells[i][1] * sz
        Window.draw_rect(
          rx + 1.0, ry + 1.0, sz - 2.0, sz - 2.0,
          radius: 5.0,
          color: [c[0], c[1], c[2], alpha],
          border_color: [255, 255, 255, (alpha * 0.55).to_i],
          border_width: 1.5
        )
        Window.draw_circle(rx + sz * 0.32, ry + sz * 0.32, sz * 0.14, color: [255, 255, 255, (alpha * 0.65).to_i])
        i += 1
      end
    end

    def draw_gameover_overlay(game)
      Window.draw_rect(0, 0, SCREEN_W, SCREEN_H, color: [8, 10, 18, 170])
      bx = SCREEN_W * 0.5 - 190.0
      by = SCREEN_H * 0.5 - 110.0
      Window.draw_rect(
        bx, by, 380.0, 220.0,
        radius: 14.0,
        color: [20, 26, 46, 245],
        border_color: [255, 115, 130, 230],
        border_width: 2.5
      )
      Window.draw_text(SCREEN_W * 0.5, by + 40.0, "OVERFLOW!", size: 38, align: :center, valign: :center, color: [255, 105, 125, 255])
      Window.draw_text(SCREEN_W * 0.5, by + 100.0, "SCORE : #{game.score}", size: 24, align: :center, valign: :center, color: [255, 240, 150, 255])
      Window.draw_text(SCREEN_W * 0.5, by + 134.0, "LINES : #{game.lines}", size: 18, align: :center, valign: :center, color: [130, 230, 255, 240])
      Window.draw_text(SCREEN_W * 0.5, by + 180.0, "SPACE / R / TAP TO RETRY", size: 15, align: :center, valign: :center, color: [220, 230, 245, 235])
    end
  end
end
