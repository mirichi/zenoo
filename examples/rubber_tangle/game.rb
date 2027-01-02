# frozen_string_literal: true

module RubberTangle
  # エフェクトイベント（レンダラー側へバースト演出等を伝える軽量オブジェクト）
  class VisualEvent
    def kind; @kind; end
    def x; @x; end
    def y; @y; end
    def color_index; @color_index; end
    def count; @count; end

    def initialize(kind, x, y, color_index, count = 18)
      @kind = kind
      @x = x
      @y = y
      @color_index = color_index
      @count = count
    end
  end

  # ゲーム進行・ステージ生成・ピンドラッグ操作・クリア判定を管理
  class GameState
    # UI ボタン矩形 [x, y, w, h]
    BTN_PREV_10     = [34.0,  166.0, 36.0,  42.0]
    BTN_PREV_STAGE  = [74.0,  166.0, 28.0,  42.0]
    BTN_NEXT_STAGE  = [164.0, 166.0, 28.0,  42.0]
    BTN_NEXT_10     = [196.0, 166.0, 36.0,  42.0]
    BTN_RESET       = [36.0,  486.0, 194.0, 46.0]
    BTN_SHUFFLE     = [36.0,  544.0, 194.0, 46.0]
    BTN_MUTE        = [36.0,  602.0, 194.0, 42.0]
    BTN_CLEAR_NEXT  = [500.0, 396.0, 280.0, 62.0]

    def audio; @audio; end
    def world; @world; end
    def stage; @stage; end
    def max_cleared_stage; @max_cleared_stage; end
    def mode; @mode; end
    def frame; @frame; end

    def ropes; @ropes; end
    def socket_xs; @socket_xs; end
    def socket_occ; @socket_occ; end
    def top_xs; @top_xs; end
    def num_ropes; @num_ropes; end
    def num_sockets; @num_sockets; end

    def drag_rope_idx; @drag_rope_idx; end
    def drag_target_x; @drag_target_x; end
    def drag_target_y; @drag_target_y; end
    def drag_target_z; @drag_target_z; end
    def hover_rope_idx; @hover_rope_idx; end
    def hover_socket_idx; @hover_socket_idx; end
    def hover_btn_id; @hover_btn_id; end

    def moves; @moves; end
    def initial_crossings; @initial_crossings; end
    def min_seen_crossings; @min_seen_crossings; end
    def clear_timer; @clear_timer; end
    def gen_progress; @gen_progress; end
    def events; @events; end

    def initialize(audio)
      @audio = audio
      @world = PhysicsWorld.new
      @rng   = Random.new(20270102)

      @stage = 1
      @max_cleared_stage = 0
      @mode  = :playing
      @frame = 0

      @ropes = []
      @socket_xs  = Array.new(0, 0.0)
      @socket_occ = Array.new(0, -1)
      @top_xs     = Array.new(0, 0.0)
      @num_ropes   = 3
      @num_sockets = 4

      @scramble_ropes = Array.new(0, 0)
      @scramble_dests = Array.new(0, 0)
      @initial_sockets = Array.new(0, 0)

      @gen_new_seed     = true
      @gen_step         = 0
      @gen_target_steps = 3
      @gen_max_attempts = 9
      @gen_min_cross    = 2
      @gen_last_moved   = -1
      @gen_progress     = 1.0

      @drag_rope_idx    = -1
      @drag_origin_sock = -1
      @drag_target_x    = 0.0
      @drag_target_y    = 0.0
      @drag_target_z    = ANCHOR_Z
      @hover_rope_idx   = -1
      @hover_socket_idx = -1
      @hover_btn_id     = :none

      @returning_rope_idx = -1
      @return_target_x    = 0.0
      @return_target_y    = 0.0

      @moves = 0
      @initial_crossings = 0
      @min_seen_crossings = 0
      @untangled_hold_frames = 0
      @clear_timer = 0
      @prev_max_tension = 1.0
      @events = []

      setup_stage(@stage, new_seed: true, blocking: true)
    end

    def setup_stage(stage_num, new_seed: true, blocking: false)
      stage_num = 1 if stage_num < 1
      @audio.stop_all
      @stage = stage_num
      @clear_timer = 0
      @untangled_hold_frames = 0
      @moves = 0
      @drag_rope_idx = -1
      @returning_rope_idx = -1
      @hover_rope_idx = -1
      @hover_socket_idx = -1
      @events.clear

      spec_idx = stage_num - 1
      n_ropes = 3
      n_socks = 4
      scramble_steps = 3
      min_cross = 2

      if spec_idx < STAGE_SPECS.length
        sp = STAGE_SPECS[spec_idx]
        n_ropes        = sp[0]
        n_socks        = sp[1]
        scramble_steps = sp[2]
        min_cross      = sp[3]
      else
        extra = spec_idx - STAGE_SPECS.length + 1
        n_ropes        = 8
        n_socks        = (extra % 2 == 0) ? 10 : 9
        scramble_steps = 18 + (extra * 2)
        scramble_steps = 28 if scramble_steps > 28
        min_cross      = 12
      end

      @num_ropes   = n_ropes
      @num_sockets = n_socks

      # 上側の固定ピン座標と下側のソケット穴座標を均等配置
      top_margin = n_ropes <= 4 ? 140.0 : (115.0 - (n_ropes - 5) * 12.0)
      top_margin = 72.0 if top_margin < 72.0
      @top_xs = Array.new(n_ropes, 0.0)
      i = 0
      while i < n_ropes
        t = n_ropes > 1 ? (i.to_f / (n_ropes - 1).to_f) : 0.5
        @top_xs[i] = BOARD_X + top_margin + (BOARD_W - top_margin * 2.0) * t
        i += 1
      end

      bot_margin = n_socks <= 5 ? 110.0 : (96.0 - (n_socks - 6) * 9.0)
      bot_margin = 58.0 if bot_margin < 58.0
      @socket_xs = Array.new(n_socks, 0.0)
      i = 0
      while i < n_socks
        t = n_socks > 1 ? (i.to_f / (n_socks - 1).to_f) : 0.5
        @socket_xs[i] = BOARD_X + bot_margin + (BOARD_W - bot_margin * 2.0) * t
        i += 1
      end

      if new_seed
        offset = (@num_sockets - @num_ropes) / 2
        @initial_sockets = Array.new(@num_ropes, 0)
        i = 0
        while i < @num_ropes
          @initial_sockets[i] = offset + i
          i += 1
        end
        @scramble_ropes = Array.new(0, 0)
        @scramble_dests = Array.new(0, 0)
      end

      build_untangled_ropes!

      @gen_new_seed     = new_seed
      @gen_step         = 0
      @gen_target_steps = new_seed ? scramble_steps : @scramble_ropes.length
      @gen_max_attempts = scramble_steps + 6
      @gen_min_cross    = min_cross
      @gen_last_moved   = -1
      @gen_progress     = 0.0
      @mode             = :generating

      if blocking
        while @mode == :generating
          step_generation!
        end
      end
    end

    def update
      @frame += 1
      @events.clear

      mx = Input.mouse_x
      my = Input.mouse_y

      # キーボードショートカット
      if Input.key_push?(:m)
        @audio.toggle_mute!
        @audio.play(:ui)
      elsif Input.key_push?(:r)
        if @mode != :generating
          setup_stage(@stage, new_seed: false)
          @audio.play(:ui)
        end
        return
      elsif Input.key_push?(:n)
        setup_stage(@stage, new_seed: true)
        @audio.play(:ui)
        return
      elsif Input.key_push?(:left_bracket) || Input.key_push?(:page_up)
        if @stage > 1
          delta = Input.key_pressed?(:shift) ? 10 : 1
          target = @stage - delta
          target = 1 if target < 1
          setup_stage(target, new_seed: true)
          @audio.play(:ui)
          return
        end
      elsif Input.key_push?(:right_bracket) || Input.key_push?(:page_down)
        delta = Input.key_pressed?(:shift) ? 10 : 1
        setup_stage(@stage + delta, new_seed: true)
        @audio.play(:ui)
        return
      end

      update_hover_ui(mx, my)

      # 非ブロッキング問題生成モード（1フレームあたり最大8ms予算内で進めることで高速生成と音声安定を両立）
      if @mode == :generating
        if Input.mouse_push?(:left)
          return if handle_side_panel_click(mx, my)
        end
        t_start = Window.real_time
        steps_done = 0
        while @mode == :generating && steps_done < 4
          step_generation!
          steps_done += 1
          break if (Window.real_time - t_start) >= 0.008
        end
        return
      end

      if @mode == :cleared
        @clear_timer += 1
        @world.step(@ropes, -1, 0.0, 0.0, 0.0)

        if Input.key_push?(:space) || Input.key_push?(:enter)
          setup_stage(@stage + 1, new_seed: true)
          @audio.play(:ui)
          return
        end

        if Input.mouse_push?(:left)
          if handle_side_panel_click(mx, my)
            return
          elsif point_in_rect?(mx, my, BTN_CLEAR_NEXT)
            setup_stage(@stage + 1, new_seed: true)
            @audio.play(:ui)
            return
          end
        end
        return
      end

      # サイドパネル UI クリック判定（ドラッグ中でないとき）
      if @drag_rope_idx < 0 && @returning_rope_idx < 0 && Input.mouse_push?(:left)
        if handle_side_panel_click(mx, my)
          return
        end
      end

      # キャンセル戻りアニメーション中のピン制御
      if @returning_rope_idx >= 0
        rr = @ropes[@returning_rope_idx]
        dx = @return_target_x - rr.pin_x
        dy = @return_target_y - rr.pin_y
        if dx * dx + dy * dy < 16.0
          # 元の穴の真上に到達したら垂直に差し込む
          dn_subs = ((rr.pin_z - ANCHOR_Z).abs / MAX_PIN_STEP).to_i + 4
          @world.step(@ropes, @returning_rope_idx, @return_target_x, @return_target_y, ANCHOR_Z, substeps: dn_subs, iters: 4, count_cross: true)
          rr.pin_x = @return_target_x
          rr.pin_y = @return_target_y
          rr.pin_z = ANCHOR_Z
          @returning_rope_idx = -1
        else
          @world.step(@ropes, @returning_rope_idx, @return_target_x, @return_target_y, @drag_target_z)
        end
        return
      end

      # ピンのドラッグ操作
      if @drag_rope_idx < 0
        @hover_rope_idx = find_pickable_pin(mx, my)
        @hover_socket_idx = -1

        if @hover_rope_idx >= 0 && Input.mouse_push?(:left)
          start_drag(@hover_rope_idx, mx, my)
        end
        @world.step(@ropes, -1, 0.0, 0.0, 0.0)
      else
        update_active_drag(mx, my)
      end

      # 張力スパイクによるゴム効果音
      cur_max_t = current_max_tension
      if @drag_rope_idx >= 0 && cur_max_t > 1.42 && (cur_max_t - @prev_max_tension) > 0.045
        p = 0.85 + (cur_max_t - 1.3) * 0.45
        p = 1.45 if p > 1.45
        @audio.play(:twang, pitch: p)
      end
      @prev_max_tension = cur_max_t

      # 絡まりが減ったときの心地よいチャイム通知
      cur_cross = @world.total_crossings
      if @drag_rope_idx < 0 && cur_cross < @min_seen_crossings && cur_cross > 0
        step_idx = @initial_crossings - cur_cross
        @audio.play(:untangle_step, step: step_idx)
        @min_seen_crossings = cur_cross
      end

      # クリア判定（手放し状態かつ全ロープ交差 0 が 10 フレーム安定したらクリア！）
      if @drag_rope_idx < 0 && @returning_rope_idx < 0 && cur_cross == 0
        @untangled_hold_frames += 1
        if @untangled_hold_frames >= 10
          trigger_stage_clear!
        end
      else
        @untangled_hold_frames = 0
      end
    end

    private

    # 1フレームにつき1手だけスクランブル物理を実行する非ブロッキング問題生成ステップ
    def step_generation!
      if @gen_new_seed
        need_more = (@gen_step < @gen_max_attempts) &&
                    !(@gen_step >= @gen_target_steps && @world.total_crossings >= @gen_min_cross)
        if need_more
          cand_ropes = Array.new(0, 0)
          cand_dests = Array.new(0, 0)
          fallback_ropes = Array.new(0, 0)
          fallback_dests = Array.new(0, 0)

          ri = 0
          while ri < @num_ropes
            if ri != @gen_last_moved
              cur_s = @ropes[ri].socket_index
              si = 0
              while si < @num_sockets
                if @socket_occ[si] == -1
                  lo = cur_s < si ? cur_s : si
                  hi = cur_s > si ? cur_s : si
                  crossed = 0
                  ms = lo + 1
                  while ms < hi
                    crossed += 1 if @socket_occ[ms] != -1
                    ms += 1
                  end
                  if crossed >= 1
                    cand_ropes << ri
                    cand_dests << si
                  else
                    fallback_ropes << ri
                    fallback_dests << si
                  end
                end
                si += 1
              end
            end
            ri += 1
          end

          chosen_r = -1
          chosen_s = -1
          if cand_ropes.length > 0
            pick = @rng.rand(cand_ropes.length)
            chosen_r = cand_ropes[pick]
            chosen_s = cand_dests[pick]
          elsif fallback_ropes.length > 0
            pick = @rng.rand(fallback_ropes.length)
            chosen_r = fallback_ropes[pick]
            chosen_s = fallback_dests[pick]
          end

          if chosen_r >= 0
            old_s = @ropes[chosen_r].socket_index
            @socket_occ[old_s] = -1
            @socket_occ[chosen_s] = chosen_r
            @world.apply_scramble_move!(@ropes, chosen_r, @socket_xs[chosen_s], BOTTOM_RAIL_Y, chosen_s)

            @scramble_ropes << chosen_r
            @scramble_dests << chosen_s
            @gen_last_moved = chosen_r
            @gen_step += 1

            denom = @gen_target_steps > 0 ? @gen_target_steps.to_f : 1.0
            p = @gen_step.to_f / denom
            p = 0.96 if p > 0.96
            @gen_progress = p
            return
          end
        end
      else
        if @gen_step < @scramble_ropes.length
          ri = @scramble_ropes[@gen_step]
          dest_s = @scramble_dests[@gen_step]
          old_s = @ropes[ri].socket_index
          @socket_occ[old_s] = -1
          @socket_occ[dest_s] = ri
          @world.apply_scramble_move!(@ropes, ri, @socket_xs[dest_s], BOTTOM_RAIL_Y, dest_s)
          @gen_step += 1

          denom = @scramble_ropes.length > 0 ? @scramble_ropes.length.to_f : 1.0
          p = @gen_step.to_f / denom
          p = 0.96 if p > 0.96
          @gen_progress = p
          return
        end
      end

      # 最終落ち着きステップを経てプレイ開始！
      @world.step(@ropes, -1, 0.0, 0.0, 0.0, substeps: 26, iters: 4)
      @initial_crossings  = @world.total_crossings
      @min_seen_crossings = @initial_crossings
      @prev_max_tension   = current_max_tension
      @gen_progress       = 1.0
      @mode               = :playing
    end

    def build_untangled_ropes!
      @ropes = []
      @socket_occ = Array.new(@num_sockets, -1)
      i = 0
      while i < @num_ropes
        sock = @initial_sockets[i]
        col_idx = i % ROPE_PALETTE.length
        r = Rope.new(i, col_idx, @top_xs[i], TOP_RAIL_Y, @socket_xs[sock], BOTTOM_RAIL_Y, sock)
        @ropes << r
        @socket_occ[sock] = i
        i += 1
      end
      @world.step(@ropes, -1, 0.0, 0.0, 0.0, substeps: 6, iters: 4)
    end

    def find_pickable_pin(mx, my)
      best_idx = -1
      best_d2 = PIN_PICK_RADIUS * PIN_PICK_RADIUS
      i = 0
      while i < @num_ropes
        r = @ropes[i]
        sx = r.pin_x
        sy = r.pin_y - (r.pin_z - FLOOR_Z) * PROJ_Y_PER_Z
        dx = mx - sx
        dy = my - sy
        d2 = dx * dx + dy * dy
        if d2 <= best_d2
          best_d2 = d2
          best_idx = i
        end
        i += 1
      end
      best_idx
    end

    def start_drag(rope_idx, mx, my)
      r = @ropes[rope_idx]
      @drag_rope_idx = rope_idx
      @drag_origin_sock = r.socket_index
      @socket_occ[@drag_origin_sock] = -1
      @hover_rope_idx = rope_idx

      # ドラッグ開始時のボード最大高さから浮上高さを1回だけ決定し固定する
      # （毎フレーム max_board_z に追従させると下の紐を引き上げた際に正帰還で暴走・貫通するのを防ぐ）
      lift_z = @world.max_board_z * 1.35 + 42.0
      lift_z = 96.0 if lift_z < 96.0
      lift_z = 175.0 if lift_z > 175.0
      @drag_target_z = lift_z
      clamp_drag_xy(mx, my)

      @audio.play(:pickup)
      @events << VisualEvent.new(:pickup, r.pin_x, r.pin_y, r.color_index, 10)
    end

    def update_active_drag(mx, my)
      clamp_drag_xy(mx, my)

      # スナップ候補の空きソケットを探す（元の穴も含めて空きになっている）
      @hover_socket_idx = find_nearest_empty_socket(@drag_target_x, @drag_target_y)

      if Input.mouse_pressed?(:left)
        r = @ropes[@drag_rope_idx]
        # まずソケット穴から十分真上へ抜き上げてから横移動させる（斜め引き抜きによる隣紐への引っかかり防止）
        if r.pin_z < @drag_target_z - 16.0
          @world.step(@ropes, @drag_rope_idx, r.pin_x, r.pin_y, @drag_target_z)
        else
          @world.step(@ropes, @drag_rope_idx, @drag_target_x, @drag_target_y, @drag_target_z)
        end
      else
        finish_drag!
      end
    end

    def clamp_drag_xy(mx, my)
      tx = mx
      # 画面上では持ち上げ分だけ上に投影されるため、マウス位置にピン頭が合うよう補正
      ty = my + (@drag_target_z - FLOOR_Z) * PROJ_Y_PER_Z

      min_x = BOARD_X + 42.0
      max_x = BOARD_X + BOARD_W - 42.0
      min_y = TOP_RAIL_Y + 95.0
      max_y = BOTTOM_RAIL_Y - 2.0

      tx = min_x if tx < min_x
      tx = max_x if tx > max_x
      ty = min_y if ty < min_y
      ty = max_y if ty > max_y

      @drag_target_x = tx
      @drag_target_y = ty
    end

    def find_nearest_empty_socket(x, y)
      best_s = -1
      # 下レール付近にカーソルがある場合は横距離中心で気持ちよくスナップさせる
      dy = (y - BOTTOM_RAIL_Y).abs
      return -1 if dy > 115.0

      best_d2 = SOCKET_SNAP_R * SOCKET_SNAP_R + 2200.0
      s = 0
      while s < @num_sockets
        if @socket_occ[s] == -1
          dx = x - @socket_xs[s]
          d2 = dx * dx + dy * dy * 0.45
          if d2 <= best_d2
            best_d2 = d2
            best_s = s
          end
        end
        s += 1
      end
      best_s
    end

    def finish_drag!
      ri = @drag_rope_idx
      r = @ropes[ri]
      target_s = @hover_socket_idx

      if target_s >= 0 && @socket_occ[target_s] == -1
        # 空きソケットへ装着！（まず上空で真上へ寄せてから垂直に差し込むことで隣の紐への斜め引っかかりを防止）
        dest_x = @socket_xs[target_s]
        dest_y = BOTTOM_RAIL_Y
        r.socket_index = target_s
        @socket_occ[target_s] = ri
        @drag_rope_idx = -1
        @hover_socket_idx = -1

        lift_z = @drag_target_z
        horiz_d = Math.sqrt((dest_x - r.pin_x) * (dest_x - r.pin_x) + (dest_y - r.pin_y) * (dest_y - r.pin_y))
        h_subs = (horiz_d / MAX_PIN_STEP).to_i + 2
        @world.step(@ropes, ri, dest_x, dest_y, lift_z, substeps: h_subs, iters: 5, count_cross: false)

        dn_subs = ((r.pin_z - ANCHOR_Z).abs / MAX_PIN_STEP).to_i + 6
        @world.step(@ropes, ri, dest_x, dest_y, ANCHOR_Z, substeps: dn_subs, iters: 5, count_cross: true)
        r.pin_x = dest_x
        r.pin_y = dest_y
        r.pin_z = ANCHOR_Z

        if target_s != @drag_origin_sock
          @moves += 1
          pitch = 0.92 + (r.tension - 1.0) * 0.35
          pitch = 0.85 if pitch < 0.85
          pitch = 1.35 if pitch > 1.35
          @audio.play(:plug, pitch: pitch)
          @events << VisualEvent.new(:plug, dest_x, dest_y, r.color_index, 16)
        else
          @audio.play(:cancel)
        end
      else
        # 埋まっている穴や遠い場所で離した場合は元のソケットへ上空経由で戻す
        orig_s = @drag_origin_sock
        r.socket_index = orig_s
        @socket_occ[orig_s] = ri
        @returning_rope_idx = ri
        @return_target_x = @socket_xs[orig_s]
        @return_target_y = BOTTOM_RAIL_Y
        @drag_rope_idx = -1
        @hover_socket_idx = -1
        @audio.play(:cancel)
      end
    end

    def trigger_stage_clear!
      @mode = :cleared
      @clear_timer = 0
      @max_cleared_stage = @stage if @stage > @max_cleared_stage
      @audio.play(:clear)

      i = 0
      while i < @num_ropes
        r = @ropes[i]
        @events << VisualEvent.new(:clear_burst, r.top_x, TOP_RAIL_Y + 80.0, r.color_index, 26)
        @events << VisualEvent.new(:clear_burst, r.pin_x, BOTTOM_RAIL_Y - 60.0, r.color_index, 26)
        i += 1
      end
    end

    def current_max_tension
      mt = 1.0
      i = 0
      while i < @ropes.length
        t = @ropes[i].tension
        mt = t if t > mt
        i += 1
      end
      mt
    end

    def update_hover_ui(mx, my)
      if @mode == :cleared && point_in_rect?(mx, my, BTN_CLEAR_NEXT)
        @hover_btn_id = :clear_next
      elsif point_in_rect?(mx, my, BTN_PREV_10) && @stage > 1
        @hover_btn_id = :prev_10
      elsif point_in_rect?(mx, my, BTN_PREV_STAGE) && @stage > 1
        @hover_btn_id = :prev_stage
      elsif point_in_rect?(mx, my, BTN_NEXT_STAGE)
        @hover_btn_id = :next_stage
      elsif point_in_rect?(mx, my, BTN_NEXT_10)
        @hover_btn_id = :next_10
      elsif point_in_rect?(mx, my, BTN_RESET)
        @hover_btn_id = :reset
      elsif point_in_rect?(mx, my, BTN_SHUFFLE)
        @hover_btn_id = :shuffle
      elsif point_in_rect?(mx, my, BTN_MUTE)
        @hover_btn_id = :mute
      else
        @hover_btn_id = :none
      end
    end

    def handle_side_panel_click(mx, my)
      if point_in_rect?(mx, my, BTN_PREV_10)
        if @stage > 1
          target = @stage - 10
          target = 1 if target < 1
          setup_stage(target, new_seed: true)
          @audio.play(:ui)
        end
        return true
      elsif point_in_rect?(mx, my, BTN_PREV_STAGE)
        if @stage > 1
          setup_stage(@stage - 1, new_seed: true)
          @audio.play(:ui)
        end
        return true
      elsif point_in_rect?(mx, my, BTN_NEXT_STAGE)
        setup_stage(@stage + 1, new_seed: true)
        @audio.play(:ui)
        return true
      elsif point_in_rect?(mx, my, BTN_NEXT_10)
        setup_stage(@stage + 10, new_seed: true)
        @audio.play(:ui)
        return true
      elsif point_in_rect?(mx, my, BTN_RESET)
        if @mode != :generating
          setup_stage(@stage, new_seed: false)
          @audio.play(:ui)
        end
        return true
      elsif point_in_rect?(mx, my, BTN_SHUFFLE)
        setup_stage(@stage, new_seed: true)
        @audio.play(:ui)
        return true
      elsif point_in_rect?(mx, my, BTN_MUTE)
        @audio.toggle_mute!
        @audio.play(:ui)
        return true
      end
      false
    end

    def point_in_rect?(px, py, rect)
      px >= rect[0] && px <= (rect[0] + rect[2]) && py >= rect[1] && py <= (rect[1] + rect[3])
    end
  end
end
