# frozen_string_literal: true

module JellySlice
  # ゼリースライスのゲーム状態・入力・ライン判定・スライス分裂を管理
  class GameState
    def mode; @mode; end
    def bodies; @bodies; end
    def active_body; @active_body; end
    def world; @world; end
    def jelly_texture; @jelly_texture; end

    def preset_index; @preset_index; end
    def preset; PRESETS[@preset_index]; end

    def score; @score; end
    def high_score; @high_score; end
    def lines; @lines; end
    def combo; @combo; end
    def hold_kind; @hold_kind; end
    def hold_color; @hold_color; end
    def hold_used; @hold_used; end
    def next_queue; @next_queue; end
    def next_colors; @next_colors; end

    def line_fill; @line_fill; end
    def line_hold; @line_hold; end
    def max_fill; @max_fill; end
    def danger_timer; @danger_timer; end
    def frame; @frame; end

    def events; @events; end
    def floating_texts; @floating_texts; end
    def clear_flashes; @clear_flashes; end

    def initialize(audio, create_texture: true)
      @audio          = audio
      @world          = JellyWorld.new
      @jelly_texture  = create_texture ? build_jelly_texture : nil
      @high_score     = 0
      @preset_index   = DEFAULT_PRESET_INDEX
      @events         = []
      @floating_texts = []
      @clear_flashes  = []
      @ctrl_move_x    = 0
      @ctrl_rot_dir   = 0
      @ctrl_soft_drop = false
      @ctrl_hard_drop = false
      @ctrl_hold      = false
      @touch_id           = -1
      @touch_start_x      = 0.0
      @touch_start_y      = 0.0
      @touch_ref_x        = 0.0
      @touch_prev_x       = 0.0
      @touch_prev_y       = 0.0
      @touch_duration     = 0
      @touch_max_dist     = 0.0
      @touch_drag_mode    = 0
      @touch_hard_dropped = false
      @touch_rot_pulse    = 0
      reset
    end

    def reset
      @mode           = :playing
      @bodies         = []
      @active_body    = nil
      @next_id        = 1
      @bag            = []
      @color_bag      = Array.new(0, 0)
      @next_queue     = []
      @next_colors    = Array.new(0, 0)
      @hold_kind      = nil
      @hold_color     = 0
      @hold_used      = false

      @score          = 0
      @lines          = 0
      @combo          = 0
      @combo_timer    = 0
      @lock_timer     = 0
      @lock_age       = 0
      @danger_timer   = 0
      @frame          = 0
      @squish_cd      = 0

      @line_fill      = Array.new(BOARD_ROWS, 0.0)
      @line_hold      = Array.new(BOARD_ROWS, 0)
      @max_fill       = 0.0

      @floating_texts = []
      @clear_flashes  = []
      @events         = []

      @touch_id           = -1
      @touch_start_x      = 0.0
      @touch_start_y      = 0.0
      @touch_ref_x        = 0.0
      @touch_prev_x       = 0.0
      @touch_prev_y       = 0.0
      @touch_duration     = 0
      @touch_max_dist     = 0.0
      @touch_drag_mode    = 0
      @touch_hard_dropped = false
      @touch_rot_pulse    = 0

      @sample_hits = Array.new(BOARD_ROWS * SAMPLE_ROWS_PER_LINE * SAMPLE_COLS, false)

      refill_next_queue
      spawn_next_piece
    end

    def set_preset(idx)
      return if idx < 0 || idx >= PRESETS.length
      @preset_index = idx
      @audio.play(:preset)
      add_floating_text(BOARD_X + BOARD_W * 0.5, BOARD_Y + 80.0, PRESETS[idx].label, [255, 240, 140], 55)
    end

    # 1フレーム進行（通常ゲームループ用 — 毎フレームの Hash 生成ゼロ）
    def update
      @events.clear

      if Input.key_push?(:m)
        @audio.toggle_mute!
      end
      if Input.key_push?(:num1)
        set_preset(0)
      elsif Input.key_push?(:num2)
        set_preset(1)
      elsif Input.key_push?(:num3)
        set_preset(2)
      end

      if @mode == :gameover
        update_effects
        if Input.key_push?(:space) || Input.key_push?(:enter) || Input.key_push?(:r)
          reset
          return
        end
        if gameover_tap_or_click?
          reset
        end
        return
      end

      if Input.key_push?(:r)
        reset
        return
      end

      if !Input.using_touch? && Input.mouse_push?(:left)
        if handle_ui_tap(Input.mouse_x.to_f, Input.mouse_y.to_f)
          return if @mode == :gameover
        end
      end

      read_controls
      apply_touch_controls
      step_sim(@ctrl_move_x, @ctrl_rot_dir, @ctrl_soft_drop, @ctrl_hard_drop, @ctrl_hold)
    end

    # 外部（テスト・リプレイ等）からも直接呼べる1フレーム進行
    def step_frame(controls = nil)
      if controls
        step_sim(
          controls[:move_x] ? controls[:move_x].to_i : 0,
          controls[:rot_dir] ? controls[:rot_dir].to_i : 0,
          controls[:soft_drop] ? true : false,
          controls[:hard_drop_impulse] ? true : false,
          controls[:hold] ? true : false
        )
      else
        step_sim(0, 0, false, false, false)
      end
    end

    def step_sim(move_x, rot_dir, soft_drop, hard_drop, hold)
      @frame += 1
      @squish_cd -= 1 if @squish_cd > 0
      if @combo_timer > 0
        @combo_timer -= 1
        @combo = 0 if @combo_timer == 0
      end

      update_effects

      if @mode == :gameover
        return
      end

      if hold
        do_hold
      end
      if hard_drop && @active_body && !@active_body.hard_dropped
        @active_body.hard_dropped = true
        @audio.play(:drop)
        @events << { type: :shake, intensity: 4.0, duration: 6 }
      end
      if rot_dir != 0 && @frame % 10 == 1
        @audio.play(:rotate)
      end

      # 1. XPBD 軟体物理ステップ
      @world.step(@bodies, @active_body, move_x, rot_dir, soft_drop, hard_drop, preset)

      # 2. 接触・衝撃フィードバック
      bi = 0
      while bi < @bodies.length
        b = @bodies[bi]
        b.age_frames = b.age_frames + 1
        b.flash_timer = b.flash_timer - 1 if b.flash_timer > 0
        bi += 1
      end

      if @active_body && @active_body.impact_speed > 260.0 && @squish_cd == 0
        @audio.play(:squish)
        @squish_cd = 7
        if @active_body.hard_dropped && @active_body.impact_speed > 420.0
          @events << { type: :shake, intensity: 8.5, duration: 10 }
          @active_body.flash_timer = 8
        end
      end

      # 3. アクティブピースのロック判定
      update_lock(move_x, rot_dir, soft_drop)

      # 4. ライン充填率測定（間引き実行で負荷1/3）& スライス消去
      if @frame % LINE_FILL_INTERVAL == 0
        measure_line_fill
        check_and_clear_lines
      end

      # 5. ゲームオーバー判定
      update_danger
    end

    def add_body_direct(body)
      @bodies << body
      body.update_bounds
      body
    end

    def clear_active_body!
      if @active_body
        @bodies.delete(@active_body)
        @active_body = nil
      end
    end

    private

    def read_controls
      mx = 0
      mx -= 1 if Input.key_pressed?(:left) || Input.key_pressed?(:a)
      mx += 1 if Input.key_pressed?(:right) || Input.key_pressed?(:d)

      rd = 0
      rd += 1 if Input.key_pressed?(:up) || Input.key_pressed?(:x) || Input.key_pressed?(:e)
      rd -= 1 if Input.key_pressed?(:z) || Input.key_pressed?(:q)

      @ctrl_move_x    = mx
      @ctrl_rot_dir   = rd
      @ctrl_soft_drop = Input.key_pressed?(:down) || Input.key_pressed?(:s)
      @ctrl_hard_drop = Input.key_push?(:space)
      @ctrl_hold      = Input.key_push?(:c) || Input.key_push?(:left_shift) || Input.key_push?(:right_shift)
    end

    def gameover_tap_or_click?
      touches = Input.touches
      i = 0
      while i < touches.length
        t = touches[i]
        return true if t && t.released?
        i += 1
      end
      !Input.using_touch? && Input.mouse_push?(:left)
    end

    def handle_ui_tap(tx, ty)
      # 左パネル HOLD 枠 (x: 30..270, y: 174..296)
      if tx >= 30.0 && tx <= 270.0 && ty >= 174.0 && ty <= 296.0
        do_hold
        return true
      end

      # 左パネル 硬さプリセットボタン [1] / [2] / [3]
      if tx >= 44.0 && tx <= 256.0
        idx = 0
        while idx < PRESETS.length
          by0 = 348.0 + idx * 32.0
          by1 = by0 + 26.0
          if ty >= by0 && ty <= by1
            set_preset(idx)
            return true
          end
          idx += 1
        end
      end

      # 右パネル RETRY ボタン (x: 710..922, y: 636..666)
      if tx >= 710.0 && tx <= 922.0 && ty >= 636.0 && ty <= 666.0
        reset
        return true
      end

      false
    end

    def apply_touch_controls
      touches = Input.touches
      n = touches.length
      touch_mx = 0
      touch_rd = 0
      touch_sd = false

      if @touch_id == -1
        i = 0
        while i < n
          t = touches[i]
          if t && t.active?
            @touch_id           = t.id
            @touch_start_x      = t.x.to_f
            @touch_start_y      = t.y.to_f
            @touch_ref_x        = @touch_start_x
            @touch_prev_x       = @touch_start_x
            @touch_prev_y       = @touch_start_y
            @touch_duration     = 0
            @touch_max_dist     = 0.0
            @touch_hard_dropped = false
            if handle_ui_tap(@touch_start_x, @touch_start_y)
              @touch_drag_mode = 4
            else
              @touch_drag_mode = 0
            end
            break
          end
          i += 1
        end
      end

      if @touch_id != -1
        cur = nil
        i = 0
        while i < n
          t = touches[i]
          if t && t.id == @touch_id
            cur = t
            break
          end
          i += 1
        end

        if cur.nil? || cur.cancelled?
          @touch_id = -1
        elsif @touch_drag_mode == 4
          @touch_id = -1 if cur.released?
        else
          tx = cur.x.to_f
          ty = cur.y.to_f
          dx_step  = tx - @touch_prev_x
          dy_step  = ty - @touch_prev_y
          total_dx = tx - @touch_start_x
          total_dy = ty - @touch_start_y
          dist = Math.sqrt(total_dx * total_dx + total_dy * total_dy)
          @touch_max_dist = dist if dist > @touch_max_dist
          @touch_duration += 1

          if cur.released?
            if @touch_max_dist < 18.0 && @touch_duration <= 16 && !@touch_hard_dropped
              @touch_rot_pulse = 10
            elsif !@touch_hard_dropped && total_dy > 38.0 && total_dy > total_dx.abs * 1.25 && @touch_duration <= 16
              @ctrl_hard_drop = true
              @touch_hard_dropped = true
            end
            @touch_id = -1
          else
            # 素早い下フリック -> ハードドロップ
            if !@touch_hard_dropped &&
               ((dy_step > 15.0 && total_dy > 28.0) || (total_dy > 52.0 && @touch_duration <= 12)) &&
               total_dy > total_dx.abs * 1.35
              @ctrl_hard_drop = true
              @touch_hard_dropped = true
              @touch_drag_mode = 3
            end

            # 横ドラッグ -> 左右移動 & 押し込み
            if @touch_drag_mode != 3
              if @touch_drag_mode == 1 || (total_dx.abs > 12.0 && total_dx.abs >= total_dy.abs * 0.75)
                @touch_drag_mode = 1
                off_x = tx - @touch_ref_x
                if off_x > 0.0 && dx_step < -2.0
                  @touch_ref_x = tx + 4.0
                elsif off_x < 0.0 && dx_step > 2.0
                  @touch_ref_x = tx - 4.0
                elsif off_x > 28.0
                  @touch_ref_x = tx - 28.0
                elsif off_x < -28.0
                  @touch_ref_x = tx + 28.0
                end
                off_x = tx - @touch_ref_x
                if off_x > 6.0
                  touch_mx = 1
                elsif off_x < -6.0
                  touch_mx = -1
                end
              end

              # ゆっくり下ドラッグ -> ソフトドロップ
              if total_dy > 44.0 && total_dy > total_dx.abs * 1.4 && @touch_duration > 12
                @touch_drag_mode = 2
                touch_sd = true
              end

              # その場長押し -> 連続ねじり回転
              if @touch_drag_mode == 0 && @touch_max_dist < 18.0 && @touch_duration > 16
                touch_rd = 1
              end
            end
          end

          @touch_prev_x = tx
          @touch_prev_y = ty
        end
      end

      if @touch_rot_pulse > 0
        touch_rd = 1 if touch_rd == 0
        @touch_rot_pulse -= 1
      end

      @ctrl_move_x = touch_mx if @ctrl_move_x == 0 && touch_mx != 0
      @ctrl_rot_dir = touch_rd if @ctrl_rot_dir == 0 && touch_rd != 0
      @ctrl_soft_drop = true if touch_sd
    end

    def update_lock(move_x, rot_dir, soft_drop)
      act = @active_body
      return unless act

      pushing = (move_x != 0 || rot_dir != 0 || soft_drop)

      if act.contact_count > 0 && act.age_frames > 12
        @lock_age += 1
        sp_sq = act.max_vertex_speed_sq
        if act.hard_dropped
          @lock_timer += 1
        elsif sp_sq < 260.0 * 260.0
          @lock_timer += pushing ? 1 : 2
        end

        limit = act.hard_dropped ? LOCK_FRAMES_HARD_DROP : LOCK_FRAMES_NORMAL
        if @lock_timer >= limit || @lock_age >= LOCK_FRAMES_MAX
          lock_active_piece
        end
      elsif @lock_timer > 0 && !act.hard_dropped
        @lock_timer -= 1
      end
    end

    def lock_active_piece
      act = @active_body
      return unless act

      act.locked = true
      act.flash_timer = 10
      @audio.play(:land)
      if act.hard_dropped
        @events << { type: :shake, intensity: 6.5, duration: 9 }
      else
        @events << { type: :shake, intensity: 2.5, duration: 4 }
      end

      @active_body = nil
      @hold_used   = false
      @lock_timer  = 0
      @lock_age    = 0

      spawn_next_piece
    end

    def do_hold
      return if @hold_used || !@active_body

      old_kind  = @active_body.kind
      old_color = @active_body.color_index
      @bodies.delete(@active_body)
      @active_body = nil
      @lock_timer  = 0
      @lock_age    = 0
      @hold_used   = true
      @audio.play(:hold)

      if @hold_kind
        swap_kind  = @hold_kind
        swap_color = @hold_color
        @hold_kind  = old_kind
        @hold_color = old_color
        spawn_piece(swap_kind, swap_color)
      else
        @hold_kind  = old_kind
        @hold_color = old_color
        spawn_next_piece
      end
    end

    def refill_next_queue
      while @next_queue.length < 4
        if @bag.empty?
          @bag = SHAPE_KINDS.dup
          i = @bag.length - 1
          while i > 0
            j = rand(i + 1)
            tmp = @bag[i]
            @bag[i] = @bag[j]
            @bag[j] = tmp
            i -= 1
          end
        end
        if @color_bag.empty?
          ci = 0
          while ci < JELLY_COLORS.length
            @color_bag << ci
            ci += 1
          end
          i = @color_bag.length - 1
          while i > 0
            j = rand(i + 1)
            tmp = @color_bag[i]
            @color_bag[i] = @color_bag[j]
            @color_bag[j] = tmp
            i -= 1
          end
        end
        @next_queue << @bag.pop
        @next_colors << @color_bag.pop
      end
    end

    def spawn_next_piece
      refill_next_queue
      kind = @next_queue.shift
      cidx = @next_colors.shift
      refill_next_queue
      spawn_piece(kind, cidx)
    end

    def spawn_piece(kind, color_index)
      sx = BOARD_X + BOARD_W * 0.5
      sy = BOARD_Y + CELL_SIZE * 0.9
      body = JellyBody.create_piece(@next_id, kind, color_index, sx, sy, @jelly_texture)

      margin = 4.0
      min_allowed_y = BOARD_Y - CELL_SIZE * 1.4
      blocked = false

      while overlaps_any_locked?(body, margin)
        if body.min_y - 8.0 < min_allowed_y
          blocked = true
          break
        end
        body.translate!(0.0, -8.0)
      end

      if blocked
        @mode = :gameover
        @audio.play(:gameover)
        @events << { type: :shake, intensity: 14.0, duration: 22 }
        return
      end

      @next_id += 1
      @bodies << body
      @active_body = body
      @lock_timer  = 0
      @lock_age    = 0
    end

    def overlaps_any_locked?(body, margin)
      m = margin.to_f
      a_min_x = body.min_x - m
      a_max_x = body.max_x + m
      a_min_y = body.min_y - m
      a_max_y = body.max_y + m
      n = @bodies.length
      i = 0
      while i < n
        b = @bodies[i]
        if b.locked
          if a_max_x > b.min_x && a_min_x < b.max_x &&
             a_max_y > b.min_y && a_min_y < b.max_y
            return true
          end
        end
        i += 1
      end
      false
    end

    # 全18行についてサンプル点グリッドの三角形包含判定で充填率を測定
    def measure_line_fill
      total_sr = BOARD_ROWS * SAMPLE_ROWS_PER_LINE
      hits = @sample_hits
      total_samples = total_sr * SAMPLE_COLS

      i = 0
      while i < total_samples
        hits[i] = false
        i += 1
      end

      sub_row_h = CELL_SIZE / SAMPLE_ROWS_PER_LINE.to_f
      col_w     = BOARD_W / SAMPLE_COLS.to_f
      inv_sr_h  = 1.0 / sub_row_h
      inv_col_w = 1.0 / col_w

      n_bodies = @bodies.length
      bi = 0
      while bi < n_bodies
        b = @bodies[bi]
        unless b.locked
          bi += 1
          next
        end

        px = b.px
        py = b.py
        t0 = b.tri_i0
        t1 = b.tri_i1
        t2 = b.tri_i2
        nt = b.n_tris

        ti = 0
        while ti < nt
          i0 = t0[ti]; i1 = t1[ti]; i2 = t2[ti]
          x0 = px[i0]; y0 = py[i0]
          x1 = px[i1]; y1 = py[i1]
          x2 = px[i2]; y2 = py[i2]

          denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
          if denom.abs > 1e-4
            inv_denom = 1.0 / denom

            mnx = x0
            mnx = x1 if x1 < mnx
            mnx = x2 if x2 < mnx
            mxx = x0
            mxx = x1 if x1 > mxx
            mxx = x2 if x2 > mxx

            mny = y0
            mny = y1 if y1 < mny
            mny = y2 if y2 < mny
            mxy = y0
            mxy = y1 if y1 > mxy
            mxy = y2 if y2 > mxy

            sr0 = ((mny - BOARD_Y) * inv_sr_h).floor
            sr1 = ((mxy - BOARD_Y) * inv_sr_h).ceil
            sr0 = 0 if sr0 < 0
            sr1 = total_sr - 1 if sr1 >= total_sr

            c0 = ((mnx - BOARD_X) * inv_col_w).floor
            c1 = ((mxx - BOARD_X) * inv_col_w).ceil
            c0 = 0 if c0 < 0
            c1 = SAMPLE_COLS - 1 if c1 >= SAMPLE_COLS

            sr = sr0
            while sr <= sr1
              sy = BOARD_Y + (sr + 0.5) * sub_row_h
              row_off = sr * SAMPLE_COLS
              c = c0
              while c <= c1
                hidx = row_off + c
                unless hits[hidx]
                  sx = BOARD_X + (c + 0.5) * col_w
                  wa = ((y1 - y2) * (sx - x2) + (x2 - x1) * (sy - y2)) * inv_denom
                  if wa >= -0.02
                    wb = ((y2 - y0) * (sx - x2) + (x0 - x2) * (sy - y2)) * inv_denom
                    if wb >= -0.02
                      wc = 1.0 - wa - wb
                      hits[hidx] = true if wc >= -0.02
                    end
                  end
                end
                c += 1
              end
              sr += 1
            end
          end

          ti += 1
        end
        bi += 1
      end

      per_line = (SAMPLE_ROWS_PER_LINE * SAMPLE_COLS).to_f
      max_f = 0.0
      r = 0
      while r < BOARD_ROWS
        cnt = 0
        sub_r = 0
        while sub_r < SAMPLE_ROWS_PER_LINE
          row_off = (r * SAMPLE_ROWS_PER_LINE + sub_r) * SAMPLE_COLS
          c = 0
          while c < SAMPLE_COLS
            cnt += 1 if hits[row_off + c]
            c += 1
          end
          sub_r += 1
        end

        ratio = cnt.to_f / per_line
        @line_fill[r] = ratio
        max_f = ratio if ratio > max_f

        if ratio >= LINE_CLEAR_THRESHOLD
          @line_hold[r] = @line_hold[r] + LINE_FILL_INTERVAL
        elsif @line_hold[r] > 0
          nh = @line_hold[r] - LINE_FILL_INTERVAL * 2
          @line_hold[r] = nh > 0 ? nh : 0
        end
        r += 1
      end
      @max_fill = max_f
    end

    def check_and_clear_lines
      cleared_rows = Array.new(0, 0)
      r = 0
      while r < BOARD_ROWS
        if @line_hold[r] >= LINE_CLEAR_HOLD_FRAMES
          cleared_rows << r
        end
        r += 1
      end
      return if cleared_rows.empty?

      execute_line_clear(cleared_rows)
    end

    # 消去帯に重心が落ちるサブセルをスライスし、残存連結成分を新しい JellyBody に分裂再構築
    def execute_line_clear(cleared_rows)
      band_y0 = Array.new(0, 0.0)
      band_y1 = Array.new(0, 0.0)
      ci = 0
      while ci < cleared_rows.length
        r = cleared_rows[ci]
        band_y0 << (BOARD_Y + r * CELL_SIZE - 2.5)
        band_y1 << (BOARD_Y + (r + 1) * CELL_SIZE + 2.5)
        @line_hold[r] = 0
        @line_fill[r] = 0.0
        @clear_flashes << { y: BOARD_Y + r * CELL_SIZE, timer: 18, max_timer: 18 }
        ci += 1
      end
      n_bands = band_y0.length

      new_bodies   = []
      popped_count = 0
      scraps_bonus = 0

      bi = 0
      while bi < @bodies.length
        b = @bodies[bi]
        unless b.locked
          new_bodies << b
          bi += 1
          next
        end

        px = b.px
        py = b.py
        sc_qx  = b.sc_qx
        sc_qy  = b.sc_qy
        sc_v00 = b.sc_v00
        sc_v10 = b.sc_v10
        sc_v11 = b.sc_v11
        sc_v01 = b.sc_v01
        n_sc   = b.n_subcells

        kept_qx = Array.new(0, 0)
        kept_qy = Array.new(0, 0)
        removed_any = false

        si = 0
        while si < n_sc
          v00 = sc_v00[si]; v10 = sc_v10[si]; v11 = sc_v11[si]; v01 = sc_v01[si]
          cy = (py[v00] + py[v10] + py[v11] + py[v01]) * 0.25
          cx = (px[v00] + px[v10] + px[v11] + px[v01]) * 0.25

          hit_band = false
          ki = 0
          while ki < n_bands
            if cy >= band_y0[ki] && cy <= band_y1[ki]
              hit_band = true
              break
            end
            ki += 1
          end

          if hit_band
            removed_any = true
            popped_count += 1
            @events << { type: :burst, x: cx, y: cy, color: b.color, count: 6 }
          else
            kept_qx << sc_qx[si]
            kept_qy << sc_qy[si]
          end
          si += 1
        end

        if !removed_any
          new_bodies << b
        elsif !kept_qx.empty?
          px_map = b.build_px_map
          py_map = b.build_py_map
          vx_map = b.build_vx_map
          vy_map = b.build_vy_map
          comp_ids = label_connected_subcells(kept_qx, kept_qy)

          # 各連結成分ごとに IntArray へ振り分けて生成
          max_cid = 0
          k = 0
          while k < comp_ids.length
            max_cid = comp_ids[k] if comp_ids[k] > max_cid
            k += 1
          end

          cid = 1
          while cid <= max_cid
            c_qx = Array.new(0, 0)
            c_qy = Array.new(0, 0)
            k = 0
            while k < comp_ids.length
              if comp_ids[k] == cid
                c_qx << kept_qx[k]
                c_qy << kept_qy[k]
              end
              k += 1
            end

            if c_qx.length == 1
              scraps_bonus += 15
              gkey = JellyBody.grid_key(c_qx[0], c_qy[0])
              if px_map[gkey]
                @events << { type: :burst, x: px_map[gkey].to_f, y: py_map[gkey].to_f, color: b.color, count: 5 }
              end
            elsif c_qx.length >= 2
              nb = JellyBody.from_subcells(@next_id, b.kind, b.color_index, b.color, c_qx, c_qy, px_map, py_map, vx_map, vy_map, @jelly_texture)
              @next_id += 1
              nb.flash_timer = 14
              new_bodies << nb
            end
            cid += 1
          end
        end

        bi += 1
      end

      @bodies = new_bodies

      n_lines = cleared_rows.length
      @lines += n_lines
      @combo += 1
      @combo_timer = 240
      pts = n_lines * n_lines * 150 * @combo + popped_count * 5 + scraps_bonus
      @score += pts
      @high_score = @score if @score > @high_score

      @audio.play(:clear, combo: @combo - 1)
      @events << { type: :shake, intensity: [12.0 + n_lines * 3.0, 22.0].min, duration: 16 }

      mid_y = BOARD_Y + (cleared_rows[0] + 0.5) * CELL_SIZE
      msg = if n_lines >= 3
              "JELLY BURST x#{n_lines}! +#{pts}"
            elsif n_lines == 2
              "DOUBLE SLICE! +#{pts}"
            else
              @combo >= 2 ? "COMBO x#{@combo}! +#{pts}" : "SLICE! +#{pts}"
            end
      add_floating_text(BOARD_X + BOARD_W * 0.5, mid_y, msg, [255, 245, 130], 75)
    end

    # 4近傍 BFS で連結成分 ID（1..K）の IntArray を返す
    def label_connected_subcells(kept_qx, kept_qy)
      n = kept_qx.length
      coord_map = {}
      i = 0
      while i < n
        coord_map[JellyBody.grid_key(kept_qx[i], kept_qy[i])] = i
        i += 1
      end

      labels = Array.new(n, 0)
      queue  = Array.new(0, 0)
      cur_id = 0

      i = 0
      while i < n
        if labels[i] == 0
          cur_id += 1
          labels[i] = cur_id
          queue.clear
          queue << i
          head = 0
          while head < queue.length
            idx = queue[head]
            head += 1
            qx = kept_qx[idx]
            qy = kept_qy[idx]

            n0 = coord_map[JellyBody.grid_key(qx + 1, qy)]
            if n0 && labels[n0.to_i] == 0; ni = n0.to_i; labels[ni] = cur_id; queue << ni; end
            n1 = coord_map[JellyBody.grid_key(qx - 1, qy)]
            if n1 && labels[n1.to_i] == 0; ni = n1.to_i; labels[ni] = cur_id; queue << ni; end
            n2 = coord_map[JellyBody.grid_key(qx, qy + 1)]
            if n2 && labels[n2.to_i] == 0; ni = n2.to_i; labels[ni] = cur_id; queue << ni; end
            n3 = coord_map[JellyBody.grid_key(qx, qy - 1)]
            if n3 && labels[n3.to_i] == 0; ni = n3.to_i; labels[ni] = cur_id; queue << ni; end
          end
        end
        i += 1
      end

      labels
    end

    def update_danger
      overflow = false
      bi = 0
      while bi < @bodies.length
        b = @bodies[bi]
        if b.locked && b.age_frames > 30 && b.min_y < DANGER_Y
          overflow = true
          break
        end
        bi += 1
      end

      if overflow
        @danger_timer += 1
        if @danger_timer >= DANGER_FRAMES_LIMIT
          @mode = :gameover
          @audio.play(:gameover)
          @events << { type: :shake, intensity: 14.0, duration: 22 }
        end
      elsif @danger_timer > 0
        @danger_timer -= 2
        @danger_timer = 0 if @danger_timer < 0
      end
    end

    def add_floating_text(x, y, text, color, life)
      @floating_texts << { x: x, y: y, text: text, color: color, life: life, max_life: life }
    end

    def update_effects
      kept_ft = []
      i = 0
      while i < @floating_texts.length
        ft = @floating_texts[i]
        ft[:life] -= 1
        ft[:y] -= 0.75
        kept_ft << ft if ft[:life] > 0
        i += 1
      end
      @floating_texts = kept_ft

      kept_fl = []
      i = 0
      while i < @clear_flashes.length
        fl = @clear_flashes[i]
        fl[:timer] -= 1
        kept_fl << fl if fl[:timer] > 0
        i += 1
      end
      @clear_flashes = kept_fl
    end

    # 1セル分のツヤツヤ・ゼリー質感ベーステクスチャ（白ベースで頂点カラー乗算）
    def build_jelly_texture
      img = Image.new(64, 64)
      Image.render_to(img) do
        Window.clear(:clear)
        Window.draw_rect(0, 0, 64, 64, color: [222, 222, 232, 245])
        Window.draw_rect(4, 4, 56, 56, radius: 10, color: [248, 248, 255, 255])
        Window.draw_circle(28, 26, 20, color: [255, 255, 255, 70])
        Window.draw_circle(19, 17, 7, color: [255, 255, 255, 195])
        Window.draw_circle(15, 26, 3, color: [255, 255, 255, 130])
        Window.draw_circle(44, 42, 4, color: [255, 255, 255, 115])
        Window.draw_circle(36, 48, 2.2, color: [255, 255, 255, 95])
        Window.draw_circle(48, 49, 2.5, color: [255, 255, 255, 75])
      end
      img
    end
  end
end
