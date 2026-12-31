# frozen_string_literal: true

module RallyDrift
  class CoursePreview
    def initialize(course)
      @name  = course.name
      @short = course.short_name
      @stage = course.stage?
      @pts_x = []
      @pts_y = []
      @surfs = []

      samples = course.samples
      n = samples.length
      return if n == 0

      min_x = samples[0].x
      max_x = min_x
      min_y = samples[0].y
      max_y = min_y
      i = 1
      while i < n
        sx = samples[i].x
        sy = samples[i].y
        min_x = sx if sx < min_x
        max_x = sx if sx > max_x
        min_y = sy if sy < min_y
        max_y = sy if sy > max_y
        i += 1
      end
      span_x = max_x - min_x
      span_y = max_y - min_y
      span_x = 1.0 if span_x < 1.0
      span_y = 1.0 if span_y < 1.0
      sc = span_x > span_y ? (1.0 / span_x) : (1.0 / span_y)
      ox = (1.0 - span_x * sc) * 0.5 - min_x * sc
      oy = (1.0 - span_y * sc) * 0.5 - min_y * sc

      i = 0
      while i < n
        @pts_x << (samples[i].x * sc + ox)
        @pts_y << (samples[i].y * sc + oy)
        @surfs << samples[i].surface
        i += 4
      end
      if @stage && ((n - 1) % 4) != 0
        last_s = samples[n - 1]
        @pts_x << (last_s.x * sc + ox)
        @pts_y << (last_s.y * sc + oy)
        @surfs << last_s.surface
      end
    end

    def name; @name; end
    def short; @short; end
    def stage?; @stage; end
    def pts_x; @pts_x; end
    def pts_y; @pts_y; end
    def surfs; @surfs; end
  end

  class MenuUI
    def initialize
      @anim_tick           = 0
      @focus_section       = 0 # 0: mode, 1: car, 2: course, 3: start
      @result_cursor       = 0
      @clear_cursor        = 0
      @delete_modal_open   = false
      @delete_cursor       = 0
      @delete_confirm_idx  = -1
      @delete_notice_timer = 0
      @delete_notice_text  = ""
      @ranking_modal_open    = false
      @ranking_cursor        = 0
      @selected_online_entry = nil
      @selected_online_rank  = 0
      @name_modal_open       = false
      @name_submitted        = false
      @edited_player_name    = ""
      build_name_modal
    end

    def delete_modal_open?; @delete_modal_open; end
    def ranking_modal_open?; @ranking_modal_open; end
    def name_modal_open?; @name_modal_open; end
    def edited_player_name; @edited_player_name; end
    def selected_online_entry; @selected_online_entry; end
    def selected_online_rank; @selected_online_rank; end

    def open_name_modal(current_name)
      @name_modal_open    = true
      @name_submitted     = false
      @edited_player_name = current_name.to_s
      @name_textbox.text  = current_name.to_s
      @name_stage.visible = true
      @name_stage.set_focus(@name_textbox)
    end

    def close_name_modal
      @name_stage.set_focus(nil)
      @name_stage.visible = false
      @name_modal_open    = false
      @name_submitted     = false
    end

    def open_ranking_modal
      @ranking_modal_open = true
      @ranking_cursor     = 0
    end

    def close_ranking_modal
      @ranking_modal_open = false
    end

    def show_delete_notice(text)
      @delete_notice_text  = text
      @delete_notice_timer = 150
    end

    def reset_result_cursor
      @result_cursor = 0
    end

    def reset_clear_cursor
      @clear_cursor = 0
    end

    def update_menu(config, online: nil, rival_ghost: nil, audio: nil)
      @anim_tick += 1
      @delete_notice_timer -= 1 if @delete_notice_timer > 0
      mx = Input.mouse_x
      my = Input.mouse_y
      clicked = Input.mouse_push?(:left)

      # 削除確認モーダル表示中は通常操作をブロック
      if @delete_modal_open
        return update_delete_modal(mx, my, clicked, audio)
      end

      # 名前入力モーダル表示中は通常操作をブロック
      if @name_modal_open
        return update_name_modal(mx, my, clicked, audio)
      end

      # オンラインランキングモーダル表示中は通常操作をブロック
      if @ranking_modal_open
        return update_ranking_modal(mx, my, clicked, online, audio)
      end

      # 1. マウス / タッチ操作
      if clicked
        # ドライバー名設定ボタン（ヘッダ左上）
        if hit_rect?(mx, my, 24.0, 32.0, 224.0, 36.0)
          audio.play_menu_decide if audio
          open_name_modal(online ? online.player_name : "")
          return :none
        end

        # ランキングボタン（ヘッダ右上・CLEAR DATA の左隣、Free Run 時のみ有効）
        if config.game_mode == :free_run && hit_rect?(mx, my, 916.0, 32.0, 166.0, 36.0)
          audio.play_menu_decide if audio
          open_ranking_modal
          return :open_ranking
        end

        # 記録削除ボタン（ヘッダ右上）
        if hit_rect?(mx, my, 1094.0, 32.0, 162.0, 36.0)
          audio.play_menu_decide if audio
          open_delete_modal
          return :none
        end

        # モードボタン
        if hit_rect?(mx, my, 360.0, 124.0, 268.0, 56.0)
          if config.game_mode != :championship || @focus_section != 0
            audio.play_menu_move if audio
          end
          config.game_mode = :championship
          @focus_section = 0
        elsif hit_rect?(mx, my, 652.0, 124.0, 268.0, 56.0)
          if config.game_mode != :free_run || @focus_section != 0
            audio.play_menu_move if audio
          end
          config.game_mode = :free_run
          @focus_section = 0
        end

        # 3 車種カード
        i = 0
        while i < CAR_TYPES.length
          cx = 110.0 + i * 360.0
          if hit_rect?(mx, my, cx, 218.0, 340.0, 200.0)
            if config.car_type_index != i || @focus_section != 1
              audio.play_menu_move if audio
            end
            config.apply_car_type(i)
            @focus_section = 1
          end
          i += 1
        end

        # コースカード（Free Run 時のみ選択切替）
        if config.game_mode == :free_run
          i = 0
          while i < COURSES.length
            kx = 110.0 + i * 172.0
            if hit_rect?(mx, my, kx, 460.0, 160.0, 142.0)
              if config.course_index != i || @focus_section != 2
                audio.play_menu_move if audio
              end
              config.course_index = i
              @focus_section = 2
            end
            i += 1
          end
        end

        # START ボタン
        if hit_rect?(mx, my, 976.0, 466.0, 210.0, 120.0)
          audio.play_menu_decide if audio
          return :start_game
        end
      end

      # 2. キーボード / ゲームパッド操作
      prev_focus = @focus_section
      if Input.key_push?(:up) || Input.key_push?(:w) || Input.gamepad_button_push?(:up, 0)
        @focus_section -= 1
        @focus_section = 2 if @focus_section == 2 && config.game_mode == :championship
        @focus_section = 1 if @focus_section == 2 && config.game_mode == :championship
        @focus_section = 0 if @focus_section < 0
      elsif Input.key_push?(:down) || Input.key_push?(:s) || Input.key_push?(:tab) || Input.gamepad_button_push?(:down, 0)
        @focus_section += 1
        @focus_section = 3 if @focus_section == 2 && config.game_mode == :championship
        @focus_section = 3 if @focus_section > 3
      end
      audio.play_menu_move if audio && @focus_section != prev_focus

      dx = 0
      dx -= 1 if Input.key_push?(:left) || Input.key_push?(:a) || Input.gamepad_button_push?(:left, 0)
      dx += 1 if Input.key_push?(:right) || Input.key_push?(:d) || Input.gamepad_button_push?(:right, 0)
      if dx != 0
        case @focus_section
        when 0
          config.game_mode = config.game_mode == :championship ? :free_run : :championship
          audio.play_menu_move if audio
        when 1
          ni = (config.car_type_index + dx) % CAR_TYPES.length
          config.apply_car_type(ni)
          audio.play_menu_move if audio
        when 2
          if config.game_mode == :free_run
            config.course_index = (config.course_index + dx) % COURSES.length
            audio.play_menu_move if audio
          end
        end
      end

      if Input.key_push?(:n)
        audio.play_menu_decide if audio
        open_name_modal(online ? online.player_name : "")
        return :none
      end

      if config.game_mode == :free_run && Input.key_push?(:l)
        audio.play_menu_decide if audio
        open_ranking_modal
        return :open_ranking
      end

      if Input.key_push?(:delete) || Input.key_push?(:backspace)
        audio.play_menu_decide if audio
        open_delete_modal
        return :none
      end

      if Input.key_push?(:enter) || Input.key_push?(:space) || Input.gamepad_button_push?(:a, 0) || Input.gamepad_button_push?(:start, 0)
        audio.play_menu_decide if audio
        return :start_game
      end

      :none
    end

    def draw_menu(config, best_times, previews, online: nil, rival_ghost: nil)
      # 背景グラデーション風レイアウト
      Window.draw_rect(0.0, 0.0, SCREEN_W, SCREEN_H, color: [16, 22, 32], camera: false, z: 0.0)

      # 斜めレーシングストライプ装飾
      stripe_off = ((@anim_tick * 1.4) % 120.0)
      gx = -120.0 + stripe_off
      while gx < SCREEN_W + 240.0
        Window.draw_line(gx, 0.0, gx - 260.0, SCREEN_H, color: [28, 38, 56], width: 22.0, camera: false, z: 0.5)
        gx += 120.0
      end

      # タイトルヘッダ
      Window.draw_rect(0.0, 0.0, SCREEN_W, 102.0, color: [12, 16, 24], alpha: 220, camera: false, z: 1.0)
      Window.draw_line(0.0, 102.0, SCREEN_W, 102.0, color: [250, 208, 48], width: 3.0, camera: false, z: 1.5)
      Window.draw_text(
        SCREEN_W * 0.5, 42.0, "RALLY DRIFT",
        size: 46, color: [250, 214, 58], align: :center, valign: :center,
        outline_width: 4.0, outline_color: [10, 12, 18], camera: false, z: 2.0
      )
      Window.draw_text(
        SCREEN_W * 0.5, 80.0, "TOP-DOWN COUNTER-STEER RALLY CHAMPIONSHIP",
        size: 13, color: [185, 205, 228], align: :center, valign: :center, camera: false, z: 2.0
      )

      # ヘッダ左上: ドライバー名設定ボタン
      nm_hov = !@delete_modal_open && !@ranking_modal_open && !@name_modal_open && hit_rect?(Input.mouse_x, Input.mouse_y, 24.0, 32.0, 224.0, 36.0)
      nm_on  = online && online.has_player_name?
      nm_lbl = nm_on ? "DRIVER: #{online.player_name} [N]" : "NAME: OFF [N]"
      nm_bg  = nm_hov ? [42, 66, 98] : (nm_on ? [22, 32, 48] : [26, 28, 36])
      nm_brd = nm_hov ? [120, 224, 255] : (nm_on ? [68, 108, 148] : [78, 86, 102])
      nm_col = nm_hov ? [232, 248, 255] : (nm_on ? [188, 224, 248] : [168, 178, 196])
      Window.draw_rect(
        24.0, 32.0, 224.0, 36.0,
        color: nm_bg, alpha: 230,
        border_color: nm_brd, border_width: 1.5,
        radius: 8.0, camera: false, z: 2.5
      )
      Window.draw_text(
        136.0, 50.0, nm_lbl,
        size: 12, color: nm_col, align: :center, valign: :center,
        camera: false, z: 3.0
      )

      # ヘッダ右上: オンラインランキングボタン（Free Run 選択時のみ有効）
      rk_enabled = (config.game_mode == :free_run)
      rk_hov = rk_enabled && !@delete_modal_open && !@ranking_modal_open && !@name_modal_open && hit_rect?(Input.mouse_x, Input.mouse_y, 916.0, 32.0, 166.0, 36.0)
      rk_active = rk_enabled && rival_ghost && rival_ghost.online_rival?
      if rk_enabled
        rk_bg    = rk_hov ? [58, 72, 32] : (rk_active ? [54, 46, 22] : [24, 34, 46])
        rk_alpha = 230
        rk_brd   = rk_hov ? [255, 224, 92] : (rk_active ? [255, 196, 72] : [86, 128, 162])
        rk_col   = (rk_hov || rk_active) ? [255, 234, 132] : [182, 220, 248]
      else
        rk_bg    = [22, 26, 34]
        rk_alpha = 155
        rk_brd   = [56, 64, 78]
        rk_col   = [104, 116, 134]
      end
      Window.draw_rect(
        916.0, 32.0, 166.0, 36.0,
        color: rk_bg, alpha: rk_alpha,
        border_color: rk_brd, border_width: 1.5,
        radius: 8.0, camera: false, z: 2.5
      )
      Window.draw_text(
        999.0, 50.0, "RANKING [L]",
        size: 12, color: rk_col, align: :center, valign: :center,
        camera: false, z: 3.0
      )
      if rk_active
        Window.draw_text(
          999.0, 81.0, "VS #{rival_ghost.rival_label}",
          size: 10, color: [255, 196, 92], align: :center, valign: :center,
          camera: false, z: 3.0
        )
      elsif !rk_enabled
        Window.draw_text(
          999.0, 81.0, "FREE RUN ONLY",
          size: 9, color: [112, 126, 146], align: :center, valign: :center,
          camera: false, z: 3.0
        )
      end

      # ヘッダ右上: 記録削除ボタン
      cd_hov = !@delete_modal_open && !@ranking_modal_open && !@name_modal_open && hit_rect?(Input.mouse_x, Input.mouse_y, 1094.0, 32.0, 162.0, 36.0)
      Window.draw_rect(
        1094.0, 32.0, 162.0, 36.0,
        color: cd_hov ? [118, 40, 44] : [36, 24, 30], alpha: 230,
        border_color: cd_hov ? [255, 118, 108] : [132, 68, 72], border_width: 1.5,
        radius: 8.0, camera: false, z: 2.5
      )
      Window.draw_text(
        1175.0, 50.0, "CLEAR DATA [Del]",
        size: 12, color: cd_hov ? [255, 224, 218] : [235, 168, 164], align: :center, valign: :center,
        camera: false, z: 3.0
      )

      if @delete_notice_timer > 0
        Window.draw_text(
          SCREEN_W - 24.0, 118.0, @delete_notice_text,
          size: 12, color: [105, 240, 148], align: :right, valign: :center,
          outline_width: 2.0, outline_color: [12, 18, 14], camera: false, z: 3.0
        )
      elsif online && online.upload_notice_timer > 0
        Window.draw_text(
          SCREEN_W - 24.0, 118.0, online.upload_notice_text,
          size: 12, color: online.upload_notice_color, align: :right, valign: :center,
          outline_width: 2.0, outline_color: [12, 18, 14], camera: false, z: 3.0
        )
      end

      # フォーカス段ハイライト（矢印カーソル + セクション枠 + 操作ヒント）
      mx = Input.mouse_x
      my = Input.mouse_y
      pulse_f = Math.sin(@anim_tick * 0.14)
      mode_foc   = (@focus_section == 0)
      car_foc    = (@focus_section == 1)
      course_foc = (@focus_section == 2)
      start_foc  = (@focus_section == 3)

      if mode_foc
        draw_section_highlight(342.0, 114.0, 596.0, 76.0, "◀ ▶ SWITCH MODE", pulse_f)
      end

      # モード選択ボタン 2 枚
      draw_mode_button(360.0, 124.0, 268.0, 56.0, "CHAMPIONSHIP", "5 STAGES / BEAT ACE TO WIN", config.game_mode == :championship, mode_foc, hit_rect?(mx, my, 360.0, 124.0, 268.0, 56.0), pulse_f)
      draw_mode_button(652.0, 124.0, 268.0, 56.0, "FREE RUN", "ENDLESS / GHOST & DELTA", config.game_mode == :free_run, mode_foc, hit_rect?(mx, my, 652.0, 124.0, 268.0, 56.0), pulse_f)

      # 車種セクション
      if car_foc
        draw_section_highlight(94.0, 194.0, 1094.0, 236.0, "◀ ▶ CHANGE MACHINE", pulse_f)
      end
      Window.draw_text(112.0, 199.0, "SELECT MACHINE", size: 13, color: car_foc ? [255, 226, 92] : [148, 166, 188], camera: false, z: 2.0)

      i = 0
      while i < CAR_TYPES.length
        spec = CAR_TYPES[i]
        cx = 110.0 + i * 360.0
        selected = (config.car_type_index == i)
        hovered  = hit_rect?(mx, my, cx, 218.0, 340.0, 200.0)
        draw_car_card(cx, 218.0, 340.0, 200.0, spec, selected, car_foc, hovered && !selected, pulse_f)
        i += 1
      end

      # コースセクション
      if course_foc
        draw_section_highlight(94.0, 438.0, 864.0, 176.0, "◀ ▶ CHANGE COURSE", pulse_f)
      end
      c_label = config.game_mode == :championship ? "CHAMPIONSHIP SCHEDULE (3 LAPS / A-B STAGE)  [#{config.car_spec.name} BEST]" : "SELECT COURSE  [#{config.car_spec.name} BEST]"
      Window.draw_text(112.0, 443.0, c_label, size: 13, color: course_foc ? [255, 226, 92] : [148, 166, 188], camera: false, z: 2.0)

      i = 0
      while i < COURSES.length
        kx = 110.0 + i * 172.0
        cdef = COURSES[i]
        is_sel = config.game_mode == :free_run ? (config.course_index == i) : (i == 0)
        hovered = (config.game_mode == :free_run) && hit_rect?(mx, my, kx, 460.0, 160.0, 142.0)
        draw_course_card(kx, 460.0, 160.0, 142.0, cdef, previews[i], best_times[i], is_sel, course_foc, config.game_mode == :championship, hovered, i + 1, pulse_f)
        i += 1
      end

      # START ボタン
      s_hov = hit_rect?(mx, my, 976.0, 466.0, 210.0, 120.0)
      s_act = s_hov || start_foc
      if start_foc
        draw_cursor_arrow(956.0 + pulse_f * 5.0, 526.0, 16.0, [255, 226, 82])
        Window.draw_rect(970.0, 460.0, 222.0, 132.0, color: [255, 220, 72], alpha: (52 + (pulse_f * 26.0).to_i), border_color: [255, 240, 150], border_width: 3.0, radius: 16.0, camera: false, z: 1.6)
      end
      sb_col = s_act ? [255, 212 + (pulse_f > 0.0 ? 16 : 0), 58] : [188, 152, 42]
      Window.draw_rect(976.0, 466.0, 210.0, 120.0, color: sb_col, border_color: s_act ? :white : [128, 108, 42], border_width: s_act ? 3.2 : 1.5, radius: 12.0, camera: false, z: 2.0)
      Window.draw_text(1081.0, 506.0, "START", size: 32, color: [18, 22, 30], align: :center, valign: :center, camera: false, z: 3.0)
      sub_txt = config.game_mode == :championship ? "CHAMPIONSHIP" : "FREE RUN"
      Window.draw_text(1081.0, 540.0, sub_txt, size: 12, color: [36, 40, 48], align: :center, valign: :center, camera: false, z: 3.0)
      if start_foc
        Window.draw_text(1081.0, 566.0, "ENTER / A", size: 11, color: [32, 24, 8], align: :center, valign: :center, camera: false, z: 3.0)
      end

      # 操作ガイド
      Window.draw_text(
        SCREEN_W * 0.5, SCREEN_H - 28.0,
        "Up/Down: Move Row   Left/Right: Change   Enter/Space/Click: Start   N: Name   L: Ranking   Del: Clear Data   |   In Race: Space/Z Gas  Shift/X Brk  C/L HB  V Vec  G Ghost  B Line  P Notes  O CPU  Esc Menu",
        size: 11, color: [178, 194, 216], align: :center, valign: :center, camera: false, z: 2.0
      )

      draw_delete_modal(config) if @delete_modal_open
      draw_ranking_modal(config, online, rival_ghost) if @ranking_modal_open
      draw_name_modal if @name_modal_open
    end

    def update_race_result(is_win, guard_frames, audio: nil)
      return :none if guard_frames > 0
      mx = Input.mouse_x
      my = Input.mouse_y

      if Input.mouse_push?(:left)
        if hit_rect?(mx, my, 400.0, 520.0, 230.0, 54.0)
          audio.play_menu_decide if audio
          return is_win ? :next : :retry
        elsif hit_rect?(mx, my, 650.0, 520.0, 230.0, 54.0)
          audio.play_menu_cancel if audio
          return :menu
        end
      end

      if Input.key_push?(:left) || Input.key_push?(:right) || Input.key_push?(:a) || Input.key_push?(:d) || Input.gamepad_button_push?(:left, 0) || Input.gamepad_button_push?(:right, 0)
        @result_cursor = 1 - @result_cursor
        audio.play_menu_move if audio
      end

      if Input.key_push?(:enter) || Input.key_push?(:space) || Input.gamepad_button_push?(:a, 0)
        if @result_cursor == 0
          audio.play_menu_decide if audio
          return is_win ? :next : :retry
        else
          audio.play_menu_cancel if audio
          return :menu
        end
      end
      if Input.key_push?(:escape)
        audio.play_menu_cancel if audio
        return :menu
      end
      :none
    end

    def draw_race_result(course, standings, player_rank, stage_idx, total_stages, is_win, is_final)
      Window.draw_rect(0.0, 0.0, SCREEN_W, SCREEN_H, color: [10, 14, 22], alpha: 185, camera: false, z: 70.0)
      bx = 310.0
      by = 110.0
      bw = 660.0
      bh = 490.0
      brd = is_win ? [255, 212, 68] : [235, 92, 82]
      Window.draw_rect(bx, by, bw, bh, color: [18, 24, 34], alpha: 242, border_color: brd, border_width: 3.0, radius: 14.0, camera: false, z: 71.0)

      head = if is_win
               is_final ? "STAGE 5 WINNER!" : "VICTORY!"
             else
               "FINISH — #{rank_label(player_rank)}"
             end
      Window.draw_text(SCREEN_W * 0.5, by + 44.0, head, size: 34, color: brd, align: :center, valign: :center, camera: false, z: 72.0)
      Window.draw_text(SCREEN_W * 0.5, by + 78.0, "STAGE #{stage_idx + 1}/#{total_stages}  —  #{course.name}", size: 15, color: [195, 212, 232], align: :center, valign: :center, camera: false, z: 72.0)

      # 順位テーブル（4台）
      row_y = by + 118.0
      i = 0
      while i < standings.length
        entry = standings[i]
        is_p = entry[0]
        r_col = i == 0 ? [255, 214, 68] : (i == 1 ? [208, 218, 232] : (i == 2 ? [214, 150, 96] : [145, 158, 178]))
        bg_c = is_p ? [36, 56, 86] : [24, 30, 42]
        bg_b = is_p ? [110, 210, 255] : [48, 60, 78]
        Window.draw_rect(bx + 44.0, row_y, bw - 88.0, 56.0, color: bg_c, border_color: bg_b, border_width: is_p ? 2.0 : 1.0, radius: 8.0, camera: false, z: 72.0)
        Window.draw_text(bx + 68.0, row_y + 28.0, rank_label(i + 1), size: 22, color: r_col, valign: :center, camera: false, z: 73.0)
        Window.draw_rect(bx + 148.0, row_y + 18.0, 22.0, 20.0, color: entry[2], border_color: :white, border_width: 1.0, radius: 4.0, camera: false, z: 73.0)
        Window.draw_text(bx + 182.0, row_y + 28.0, entry[1], size: 19, color: is_p ? [255, 240, 170] : :white, valign: :center, camera: false, z: 73.0)
        Window.draw_text(bx + bw - 68.0, row_y + 28.0, entry[3], size: 18, color: [210, 225, 242], align: :right, valign: :center, camera: false, z: 73.0)
        row_y += 66.0
        i += 1
      end

      msg = if is_win
              is_final ? "You conquered all 5 stages!" : "1st Place! Advance to the next stage."
            else
              "Finish 1st to advance to the next stage."
            end
      Window.draw_text(SCREEN_W * 0.5, by + 392.0, msg, size: 13, color: [185, 202, 224], align: :center, valign: :center, camera: false, z: 72.0)

      # ボタン
      primary_lbl = is_win ? (is_final ? "RESULTS" : "NEXT STAGE") : "RETRY RACE"
      draw_action_button(400.0, 520.0, 230.0, 54.0, primary_lbl, is_win ? [245, 198, 46] : [64, 182, 245], @result_cursor == 0 || hit_rect?(Input.mouse_x, Input.mouse_y, 400.0, 520.0, 230.0, 54.0))
      draw_action_button(650.0, 520.0, 230.0, 54.0, "TITLE MENU", [76, 92, 114], @result_cursor == 1 || hit_rect?(Input.mouse_x, Input.mouse_y, 650.0, 520.0, 230.0, 54.0))
    end

    def update_championship_clear(guard_frames, audio: nil)
      return :none if guard_frames > 0
      mx = Input.mouse_x
      my = Input.mouse_y

      if Input.mouse_push?(:left)
        if hit_rect?(mx, my, 400.0, 560.0, 230.0, 54.0)
          audio.play_menu_decide if audio
          return :replay
        elsif hit_rect?(mx, my, 650.0, 560.0, 230.0, 54.0)
          audio.play_menu_cancel if audio
          return :menu
        end
      end

      if Input.key_push?(:left) || Input.key_push?(:right) || Input.key_push?(:a) || Input.key_push?(:d) || Input.gamepad_button_push?(:left, 0) || Input.gamepad_button_push?(:right, 0)
        @clear_cursor = 1 - @clear_cursor
        audio.play_menu_move if audio
      end

      if Input.key_push?(:enter) || Input.key_push?(:space) || Input.gamepad_button_push?(:a, 0)
        if @clear_cursor == 0
          audio.play_menu_decide if audio
          return :replay
        else
          audio.play_menu_cancel if audio
          return :menu
        end
      end
      if Input.key_push?(:escape)
        audio.play_menu_cancel if audio
        return :menu
      end
      :none
    end

    def draw_championship_clear(config, stage_times, total_frames)
      Window.draw_rect(0.0, 0.0, SCREEN_W, SCREEN_H, color: [10, 14, 24], alpha: 205, camera: false, z: 70.0)
      bx = 290.0
      by = 86.0
      bw = 700.0
      bh = 550.0
      Window.draw_rect(bx, by, bw, bh, color: [18, 24, 36], alpha: 245, border_color: [255, 214, 62], border_width: 3.5, radius: 14.0, camera: false, z: 71.0)

      Window.draw_text(SCREEN_W * 0.5, by + 48.0, "CHAMPION!", size: 42, color: [255, 218, 68], align: :center, valign: :center, outline_width: 3.0, outline_color: [20, 18, 12], camera: false, z: 72.0)
      Window.draw_text(SCREEN_W * 0.5, by + 88.0, "ALL 5 STAGES CLEARED  —  MACHINE: #{config.car_spec.name}", size: 15, color: [195, 218, 242], align: :center, valign: :center, camera: false, z: 72.0)

      row_y = by + 126.0
      i = 0
      while i < COURSES.length
        t_str = stage_times[i] ? RallyDrift.format_time(stage_times[i]) : "--:--.--"
        Window.draw_rect(bx + 54.0, row_y, bw - 108.0, 44.0, color: [26, 34, 48], border_color: [62, 78, 102], border_width: 1.0, radius: 7.0, camera: false, z: 72.0)
        Window.draw_text(bx + 76.0, row_y + 22.0, "STAGE #{i + 1}", size: 13, color: [255, 210, 72], valign: :center, camera: false, z: 73.0)
        Window.draw_text(bx + 170.0, row_y + 22.0, COURSES[i].name, size: 16, color: :white, valign: :center, camera: false, z: 73.0)
        Window.draw_text(bx + bw - 76.0, row_y + 22.0, t_str, size: 18, color: [120, 238, 152], align: :right, valign: :center, camera: false, z: 73.0)
        row_y += 52.0
        i += 1
      end

      Window.draw_line(bx + 54.0, row_y + 6.0, bx + bw - 54.0, row_y + 6.0, color: [255, 214, 62], width: 2.0, camera: false, z: 72.0)
      Window.draw_text(bx + 76.0, row_y + 34.0, "TOTAL TIME", size: 20, color: [255, 218, 72], valign: :center, camera: false, z: 73.0)
      Window.draw_text(bx + bw - 76.0, row_y + 34.0, RallyDrift.format_time(total_frames), size: 26, color: :white, align: :right, valign: :center, camera: false, z: 73.0)

      draw_action_button(400.0, 560.0, 230.0, 54.0, "PLAY AGAIN", [245, 198, 46], @clear_cursor == 0 || hit_rect?(Input.mouse_x, Input.mouse_y, 400.0, 560.0, 230.0, 54.0))
      draw_action_button(650.0, 560.0, 230.0, 54.0, "TITLE MENU", [76, 92, 114], @clear_cursor == 1 || hit_rect?(Input.mouse_x, Input.mouse_y, 650.0, 560.0, 230.0, 54.0))
    end

    def update_hud_menu_button
      return false unless Input.mouse_push?(:left)
      hit_rect?(Input.mouse_x, Input.mouse_y, SCREEN_W - 104.0, 14.0, 90.0, 28.0)
    end

    def draw_hud_menu_button
      hov = hit_rect?(Input.mouse_x, Input.mouse_y, SCREEN_W - 104.0, 14.0, 90.0, 28.0)
      Window.draw_rect(
        SCREEN_W - 104.0, 14.0, 90.0, 28.0,
        color: hov ? [48, 62, 86] : [18, 22, 30], alpha: 220,
        border_color: hov ? [250, 208, 48] : [72, 86, 108], border_width: 1.5,
        radius: 6.0, camera: false, z: 54.0
      )
      Window.draw_text(
        SCREEN_W - 59.0, 28.0, "MENU [Esc]",
        size: 11, color: hov ? [255, 224, 96] : [215, 226, 240], align: :center, valign: :center,
        camera: false, z: 55.0
      )
    end

    def rank_label(rank)
      case rank
      when 1 then "1ST"
      when 2 then "2ND"
      when 3 then "3RD"
      else        "#{rank}TH"
      end
    end

    private

    def hit_rect?(mx, my, x, y, w, h)
      mx >= x && mx <= x + w && my >= y && my <= y + h
    end

    def open_delete_modal
      @delete_modal_open  = true
      @delete_cursor      = 0
      @delete_confirm_idx = -1
    end

    def close_delete_modal
      @delete_modal_open  = false
      @delete_confirm_idx = -1
    end

    def confirm_delete_option(idx, audio = nil)
      if idx == 3
        audio.play_menu_cancel if audio
        close_delete_modal
        return :none
      end
      if @delete_confirm_idx == idx
        audio.play_menu_decide if audio
        close_delete_modal
        return :delete_selected if idx == 0
        return :delete_car      if idx == 1
        return :delete_all
      else
        audio.play_menu_move if audio
        @delete_confirm_idx = idx
        return :none
      end
    end

    def update_delete_modal(mx, my, clicked, audio = nil)
      if Input.key_push?(:escape) || Input.gamepad_button_push?(:b, 0)
        audio.play_menu_cancel if audio
        close_delete_modal
        return :none
      end

      if Input.key_push?(:up) || Input.key_push?(:w) || Input.gamepad_button_push?(:up, 0)
        @delete_cursor = (@delete_cursor - 1) % 4
        @delete_confirm_idx = -1
        audio.play_menu_move if audio
      elsif Input.key_push?(:down) || Input.key_push?(:s) || Input.key_push?(:tab) || Input.gamepad_button_push?(:down, 0)
        @delete_cursor = (@delete_cursor + 1) % 4
        @delete_confirm_idx = -1
        audio.play_menu_move if audio
      end

      if clicked
        bx = 380.0
        bw = 520.0
        by = 190.0
        i = 0
        while i < 4
          ry = by + 98.0 + i * 58.0
          if hit_rect?(mx, my, bx + 44.0, ry, bw - 88.0, 46.0)
            @delete_cursor = i
            return confirm_delete_option(i, audio)
          end
          i += 1
        end
        # モーダル外クリックでキャンセル
        unless hit_rect?(mx, my, bx, by, bw, 356.0)
          audio.play_menu_cancel if audio
          close_delete_modal
        end
      end

      if Input.key_push?(:enter) || Input.key_push?(:space) || Input.gamepad_button_push?(:a, 0)
        return confirm_delete_option(@delete_cursor, audio)
      end

      :none
    end

    def build_name_modal
      @name_stage = UI::Stage.new(width: SCREEN_W, height: SCREEN_H, theme: :relaxed, camera: false)
      @name_stage.z = 65.0
      @name_stage.visible = false

      @name_panel = @name_stage.add(
        UI::Panel.new(
          390.0, 210.0,
          width: 500.0, height: 248.0,
          padding: 22.0, gap: 12.0,
          bg_color: [18, 24, 36, 248],
          border_color: [250, 208, 48],
          border_width: 2.5,
          radius: 14.0
        )
      )
      @name_panel.add(UI::Label.new("EDIT DRIVER NAME", size: 20, color: [255, 222, 78]))
      @name_panel.add(UI::Label.new("Set name to auto-upload best laps (empty = OFF, max 12)", size: 12, color: [178, 196, 218]))
      @name_textbox = @name_panel.add(
        UI::TextBox.new(
          "",
          width: 456.0, height: 42.0,
          placeholder: "Enter driver name...",
          max_length: 12
        )
      )
      @name_textbox.on_submit { |_txt| @name_submitted = true }

      btn_row = @name_panel.add(UI::HBox.new(padding: 0.0, height: 42.0, gap: 12.0))
      @name_btn_save   = btn_row.add(UI::Button.new("SAVE [Enter]", flex: 1))
      @name_btn_cancel = btn_row.add(UI::Button.new("CANCEL [Esc]", flex: 1))
    end

    def update_name_modal(mx, my, clicked, audio = nil)
      # TextBox#on_focused_update が Esc 押下時に Input.consume_keyboard! を呼ぶため先に判定
      esc_pushed = Input.key_push?(:escape) && !Input.ime_composing?

      @name_stage.update

      if @name_submitted || @name_btn_save.clicked?
        audio.play_menu_decide if audio
        @edited_player_name = @name_textbox.text.dup
        close_name_modal
        return :save_name
      end

      if @name_btn_cancel.clicked? || esc_pushed
        audio.play_menu_cancel if audio
        close_name_modal
        return :none
      end

      if clicked && !hit_rect?(mx, my, 390.0, 210.0, 500.0, 248.0)
        audio.play_menu_cancel if audio
        close_name_modal
        return :none
      end

      :none
    end

    def draw_name_modal
      Window.draw_rect(0.0, 0.0, SCREEN_W, SCREEN_H, color: [8, 12, 20], alpha: 190, camera: false, z: 60.0)
      @name_stage.draw
    end

    def update_ranking_modal(mx, my, clicked, online, audio = nil)
      if Input.key_push?(:escape) || Input.gamepad_button_push?(:b, 0)
        audio.play_menu_cancel if audio
        close_ranking_modal
        return :none
      end

      entries = (online && online.lb_entries) ? online.lb_entries : []
      count = entries.length

      if count > 0
        prev_rk = @ranking_cursor
        if Input.key_push?(:up) || Input.key_push?(:w) || Input.gamepad_button_push?(:up, 0)
          @ranking_cursor = (@ranking_cursor - 1) % count
        elsif Input.key_push?(:down) || Input.key_push?(:s) || Input.gamepad_button_push?(:down, 0)
          @ranking_cursor = (@ranking_cursor + 1) % count
        end
        @ranking_cursor = count - 1 if @ranking_cursor >= count
        @ranking_cursor = 0 if @ranking_cursor < 0
        audio.play_menu_move if audio && @ranking_cursor != prev_rk
      else
        @ranking_cursor = 0
      end

      bx = 270.0
      by = 76.0
      bw = 740.0
      bh = 568.0
      list_x = bx + 42.0
      list_w = bw - 84.0
      list_y0 = by + 110.0
      row_h = 34.0
      row_gap = 38.0
      btn_y = by + bh - 68.0

      if clicked
        # 下部 3 ボタン
        if hit_rect?(mx, my, bx + 42.0, btn_y, 218.0, 44.0)
          audio.play_menu_decide if audio
          close_ranking_modal
          return :use_my_ghost
        elsif hit_rect?(mx, my, bx + 278.0, btn_y, 184.0, 44.0)
          audio.play_menu_decide if audio
          return :refresh_ranking
        elsif hit_rect?(mx, my, bx + 480.0, btn_y, 218.0, 44.0)
          audio.play_menu_cancel if audio
          close_ranking_modal
          return :none
        end

        # ランキング行クリック
        i = 0
        while i < count && i < 10
          ry = list_y0 + i * row_gap
          if hit_rect?(mx, my, list_x, ry, list_w, row_h)
            audio.play_menu_decide if audio
            @ranking_cursor = i
            @selected_online_entry = entries[i]
            @selected_online_rank  = i + 1
            return :select_online_ghost
          end
          i += 1
        end

        # モーダル外クリックで閉じる
        unless hit_rect?(mx, my, bx, by, bw, bh)
          audio.play_menu_cancel if audio
          close_ranking_modal
          return :none
        end
      end

      if Input.key_push?(:r)
        audio.play_menu_decide if audio
        return :refresh_ranking
      end

      if count > 0 && (Input.key_push?(:enter) || Input.key_push?(:space) || Input.gamepad_button_push?(:a, 0))
        if @ranking_cursor >= 0 && @ranking_cursor < count
          audio.play_menu_decide if audio
          @selected_online_entry = entries[@ranking_cursor]
          @selected_online_rank  = @ranking_cursor + 1
          return :select_online_ghost
        end
      end

      :none
    end

    def draw_ranking_modal(config, online, rival_ghost)
      Window.draw_rect(0.0, 0.0, SCREEN_W, SCREEN_H, color: [8, 12, 20], alpha: 196, camera: false, z: 60.0)
      bx = 270.0
      by = 76.0
      bw = 740.0
      bh = 568.0
      Window.draw_rect(bx, by, bw, bh, color: [18, 24, 36], alpha: 248, border_color: [250, 208, 48], border_width: 2.5, radius: 14.0, camera: false, z: 61.0)

      cdef = COURSES[config.course_index]
      spec = config.car_spec
      Window.draw_text(SCREEN_W * 0.5, by + 32.0, "ONLINE RANKING & GHOST", size: 24, color: [255, 222, 78], align: :center, valign: :center, camera: false, z: 62.0)
      Window.draw_text(SCREEN_W * 0.5, by + 60.0, "#{cdef.name}   [#{spec.name}]   FREE RUN", size: 13, color: [195, 214, 236], align: :center, valign: :center, camera: false, z: 62.0)

      target_txt = (rival_ghost && rival_ghost.online_rival?) ? "CURRENT TARGET: #{rival_ghost.rival_label}" : "CURRENT TARGET: MY BEST GHOST"
      target_col = (rival_ghost && rival_ghost.online_rival?) ? [255, 196, 86] : [118, 232, 255]
      my_rank_txt = if online && online.lb_my_rank > 0
                      "  |  YOUR RANK: ##{online.lb_my_rank} (#{RallyDrift.format_time(online.lb_my_lap_frames)})"
                    elsif online && online.enabled? && !online.has_player_name?
                      "  |  SET NAME [N] TO UPLOAD"
                    else
                      ""
                    end
      Window.draw_text(SCREEN_W * 0.5, by + 84.0, "#{target_txt}#{my_rank_txt}", size: 11, color: target_col, align: :center, valign: :center, camera: false, z: 62.0)

      list_x  = bx + 42.0
      list_w  = bw - 84.0
      list_y0 = by + 110.0
      row_h   = 34.0
      row_gap = 38.0
      mx = Input.mouse_x
      my = Input.mouse_y

      if online.nil? || !online.wasm?
        Window.draw_text(SCREEN_W * 0.5, by + 265.0, "WEB (WASM) VERSION ONLY", size: 20, color: [220, 230, 244], align: :center, valign: :center, camera: false, z: 62.0)
        Window.draw_text(SCREEN_W * 0.5, by + 298.0, "Online ranking and ghost sharing run in the browser build.", size: 12, color: [158, 174, 196], align: :center, valign: :center, camera: false, z: 62.0)
      elsif !online.enabled?
        Window.draw_text(SCREEN_W * 0.5, by + 265.0, "SERVER URL NOT CONFIGURED", size: 20, color: [255, 206, 98], align: :center, valign: :center, camera: false, z: 62.0)
        Window.draw_text(SCREEN_W * 0.5, by + 298.0, "Set ONLINE_API_URL in examples/rally_drift/online.rb", size: 12, color: [175, 192, 212], align: :center, valign: :center, camera: false, z: 62.0)
        Window.draw_text(SCREEN_W * 0.5, by + 320.0, "(or open with ?api=https://your-worker.workers.dev)", size: 11, color: [140, 158, 180], align: :center, valign: :center, camera: false, z: 62.0)
      elsif online.lb_state == :loading
        Window.draw_text(SCREEN_W * 0.5, by + 286.0, "LOADING RANKING...", size: 18, color: [120, 224, 255], align: :center, valign: :center, camera: false, z: 62.0)
      elsif online.lb_state == :error
        Window.draw_text(SCREEN_W * 0.5, by + 268.0, "FAILED TO LOAD RANKING", size: 18, color: [255, 118, 108], align: :center, valign: :center, camera: false, z: 62.0)
        Window.draw_text(SCREEN_W * 0.5, by + 298.0, online.lb_error, size: 12, color: [215, 178, 174], align: :center, valign: :center, camera: false, z: 62.0)
      elsif online.lb_entries.empty?
        Window.draw_text(SCREEN_W * 0.5, by + 268.0, "NO ONLINE RECORDS YET", size: 18, color: [195, 212, 232], align: :center, valign: :center, camera: false, z: 62.0)
        Window.draw_text(SCREEN_W * 0.5, by + 298.0, "Beat a Free Run lap to register the first ghost!", size: 12, color: [152, 168, 192], align: :center, valign: :center, camera: false, z: 62.0)
      else
        entries = online.lb_entries
        i = 0
        while i < entries.length && i < 10
          e = entries[i]
          ry = list_y0 + i * row_gap
          hov = hit_rect?(mx, my, list_x, ry, list_w, row_h)
          sel = (@ranking_cursor == i) || hov
          bg_c = if sel
                   [48, 72, 108]
                 elsif e.is_me?
                   [30, 56, 62]
                 else
                   [24, 32, 46]
                 end
          brd_c = if sel
                    [255, 224, 82]
                  elsif e.is_me?
                    [88, 226, 164]
                  else
                    [52, 66, 88]
                  end
          Window.draw_rect(list_x, ry, list_w, row_h, color: bg_c, border_color: brd_c, border_width: sel ? 2.0 : 1.0, radius: 6.0, camera: false, z: 62.0)
          r_col = i == 0 ? [255, 218, 68] : (i == 1 ? [216, 226, 240] : (i == 2 ? [222, 158, 96] : [160, 174, 196]))
          Window.draw_text(list_x + 18.0, ry + row_h * 0.5, "##{i + 1}", size: 15, color: r_col, valign: :center, camera: false, z: 63.0)
          name_s = e.is_me? ? "#{e.player_name} (YOU)" : e.player_name
          Window.draw_text(list_x + 76.0, ry + row_h * 0.5, name_s, size: 15, color: e.is_me? ? [132, 248, 178] : :white, valign: :center, camera: false, z: 63.0)
          Window.draw_text(list_x + list_w - 146.0, ry + row_h * 0.5, RallyDrift.format_time(e.lap_frames), size: 16, color: [232, 242, 255], align: :right, valign: :center, camera: false, z: 63.0)
          Window.draw_text(list_x + list_w - 18.0, ry + row_h * 0.5, sel ? "RACE GHOST ▶" : "CLICK TO RACE", size: 10, color: sel ? [255, 224, 92] : [132, 158, 186], align: :right, valign: :center, camera: false, z: 63.0)
          i += 1
        end
      end

      if online && online.gh_state == :loading
        Window.draw_text(SCREEN_W * 0.5, by + bh - 84.0, "DOWNLOADING GHOST...", size: 12, color: [255, 212, 72], align: :center, valign: :center, camera: false, z: 63.0)
      elsif online && online.gh_state == :error
        Window.draw_text(SCREEN_W * 0.5, by + bh - 84.0, "GHOST ERROR: #{online.gh_error}", size: 12, color: [255, 118, 108], align: :center, valign: :center, camera: false, z: 63.0)
      end

      btn_y = by + bh - 68.0
      draw_modal_button(bx + 42.0,  btn_y, 218.0, 44.0, "MY BEST GHOST", [44, 72, 102], hit_rect?(mx, my, bx + 42.0, btn_y, 218.0, 44.0))
      draw_modal_button(bx + 278.0, btn_y, 184.0, 44.0, "REFRESH [R]",   [52, 68, 92],  hit_rect?(mx, my, bx + 278.0, btn_y, 184.0, 44.0))
      draw_modal_button(bx + 480.0, btn_y, 218.0, 44.0, "CLOSE [Esc]",   [68, 78, 96],  hit_rect?(mx, my, bx + 480.0, btn_y, 218.0, 44.0))
    end

    def draw_modal_button(x, y, w, h, label, bg_col, hovered)
      Window.draw_rect(
        x, y, w, h,
        color: bg_col, border_color: hovered ? [255, 224, 92] : [118, 138, 168],
        border_width: hovered ? 2.2 : 1.2, radius: 8.0, camera: false, z: 62.0
      )
      Window.draw_text(x + w * 0.5, y + h * 0.5, label, size: 13, color: :white, align: :center, valign: :center, camera: false, z: 63.0)
    end

    def draw_delete_modal(config)
      Window.draw_rect(0.0, 0.0, SCREEN_W, SCREEN_H, color: [8, 12, 20], alpha: 190, camera: false, z: 60.0)
      bx = 380.0
      by = 190.0
      bw = 520.0
      bh = 356.0
      Window.draw_rect(bx, by, bw, bh, color: [20, 24, 34], alpha: 248, border_color: [235, 92, 86], border_width: 2.5, radius: 12.0, camera: false, z: 61.0)
      Window.draw_text(SCREEN_W * 0.5, by + 38.0, "DELETE SAVED RECORDS", size: 22, color: [255, 132, 124], align: :center, valign: :center, camera: false, z: 62.0)
      Window.draw_text(SCREEN_W * 0.5, by + 68.0, "Press twice to confirm deletion (best times & ghost lines)", size: 11, color: [188, 200, 218], align: :center, valign: :center, camera: false, z: 62.0)

      labels = [
        "CLEAR #{COURSES[config.course_index].short_name} (#{config.car_spec.name})",
        "CLEAR ALL #{config.car_spec.name} RECORDS",
        "CLEAR ALL RECORDS (ALL CARS)",
        "CANCEL"
      ]
      mx = Input.mouse_x
      my = Input.mouse_y
      i = 0
      while i < 4
        ry = by + 98.0 + i * 58.0
        rx = bx + 44.0
        rw = bw - 88.0
        rh = 46.0
        is_confirm = (@delete_confirm_idx == i)
        is_foc     = (@delete_cursor == i) || hit_rect?(mx, my, rx, ry, rw, rh)
        if i == 3
          bg_c  = is_foc ? [66, 82, 106] : [42, 52, 68]
          brd_c = is_foc ? :white : [88, 104, 128]
          lbl   = labels[i]
        elsif is_confirm
          bg_c  = [210, 48, 48]
          brd_c = [255, 224, 120]
          lbl   = "CONFIRM? PRESS AGAIN"
        else
          bg_c  = is_foc ? [86, 36, 42] : [44, 28, 34]
          brd_c = is_foc ? [255, 128, 118] : [118, 62, 68]
          lbl   = labels[i]
        end
        Window.draw_rect(rx, ry, rw, rh, color: bg_c, border_color: brd_c, border_width: is_foc || is_confirm ? 2.2 : 1.2, radius: 8.0, camera: false, z: 62.0)
        Window.draw_text(rx + rw * 0.5, ry + rh * 0.5, lbl, size: 15, color: :white, align: :center, valign: :center, camera: false, z: 63.0)
        i += 1
      end
    end

    def draw_cursor_arrow(tip_x, cy, size, col)
      Window.draw_triangle(
        tip_x + 2.5, cy,
        tip_x - size * 1.15 - 2.0, cy - size * 0.72 - 2.5,
        tip_x - size * 1.15 - 2.0, cy + size * 0.72 + 2.5,
        color: :white, camera: false, z: 3.9
      )
      Window.draw_triangle(
        tip_x, cy,
        tip_x - size * 1.15, cy - size * 0.72,
        tip_x - size * 1.15, cy + size * 0.72,
        color: col, camera: false, z: 4.0
      )
    end

    def draw_section_highlight(x, y, w, h, hint_text, pulse_f)
      brd_a = 205 + (pulse_f * 45.0).to_i
      Window.draw_rect(x, y, w, h, color: [52, 168, 235], alpha: 24, border_color: [110, 218, 255], border_width: 2.2, radius: 12.0, camera: false, z: 1.2)
      # 左端アニメーション矢印カーソル
      draw_cursor_arrow(x - 10.0 + pulse_f * 5.0, y + h * 0.5, 16.0, [255, 224, 72])
      # 右上操作ヒントバッジ
      bw = 166.0
      bx = x + w - bw - 10.0
      by = y - 10.0
      Window.draw_rect(bx, by, bw, 20.0, color: [18, 34, 52], alpha: 240, border_color: [110, 218, 255], border_width: 1.4, radius: 6.0, camera: false, z: 3.6)
      Window.draw_text(bx + bw * 0.5, by + 10.0, hint_text, size: 10, color: [220, 245, 255], align: :center, valign: :center, camera: false, z: 3.8)
    end

    def draw_mode_button(x, y, w, h, title, sub, active, focused, hovered, pulse_f)
      if active && focused
        bg  = [44, 72, 112]
        brd = [255, 224, 72]
        bw  = 3.4
        Window.draw_rect(x - 3.0, y - 3.0, w + 6.0, h + 6.0, border_color: :white, border_width: 1.8, radius: 11.0, camera: false, z: 1.8)
      elsif active
        bg  = [32, 48, 72]
        brd = [172, 146, 72]
        bw  = 1.8
      elsif hovered
        bg  = [28, 38, 56]
        brd = [120, 152, 195]
        bw  = 1.6
      else
        bg  = [20, 26, 38]
        brd = focused ? [92, 128, 172] : [50, 62, 82]
        bw  = 1.4
      end
      Window.draw_rect(x, y, w, h, color: bg, border_color: brd, border_width: bw, radius: 9.0, camera: false, z: 2.0)
      Window.draw_text(x + w * 0.5, y + 21.0, title, size: 19, color: active ? (focused ? [255, 232, 98] : [224, 200, 128]) : [192, 206, 226], align: :center, valign: :center, camera: false, z: 3.0)
      Window.draw_text(x + w * 0.5, y + 41.0, sub, size: 10, color: active ? [210, 228, 245] : [136, 152, 174], align: :center, valign: :center, camera: false, z: 3.0)
      if active && focused
        draw_cursor_arrow(x + 20.0 + pulse_f * 2.5, y + h * 0.5, 7.0, [255, 224, 72])
      end
    end

    def draw_car_card(x, y, w, h, spec, selected, focused, hovered, pulse_f)
      if selected && focused
        bg  = [34, 54, 86]
        brd = [255, 224, 72]
        bw  = 3.4
        Window.draw_rect(x - 3.0, y - 3.0, w + 6.0, h + 6.0, border_color: :white, border_width: 1.8, radius: 12.0, camera: false, z: 1.8)
      elsif selected
        bg  = [24, 36, 56]
        brd = [172, 146, 72]
        bw  = 1.8
      elsif hovered
        bg  = [24, 34, 52]
        brd = [118, 148, 188]
        bw  = 1.6
      else
        bg  = [18, 24, 36]
        brd = focused ? [82, 114, 156] : [50, 62, 82]
        bw  = 1.4
      end
      Window.draw_rect(x, y, w, h, color: bg, border_color: brd, border_width: bw, radius: 10.0, camera: false, z: 2.0)

      # ヘッダ
      Window.draw_text(x + 20.0, y + 18.0, spec.name, size: 22, color: selected ? (focused ? [255, 232, 98] : [224, 200, 128]) : :white, camera: false, z: 3.0)
      Window.draw_text(x + w - 20.0, y + 24.0, spec.subtitle, size: 11, color: spec.body_color, align: :right, camera: false, z: 3.0)

      # ミニマシンプレビュー
      pcx = x + w * 0.5
      pcy = y + 74.0
      Window.draw_rect(pcx - 54.0, pcy - 25.0, 108.0, 50.0, color: [14, 18, 26], radius: 8.0, camera: false, z: 2.5)
      if selected && focused
        Window.draw_text(pcx - 76.0 - pulse_f * 2.5, pcy, "◀", size: 16, color: [255, 224, 72], align: :center, valign: :center, camera: false, z: 3.5)
        Window.draw_text(pcx + 76.0 + pulse_f * 2.5, pcy, "▶", size: 16, color: [255, 224, 72], align: :center, valign: :center, camera: false, z: 3.5)
      end
      # 4輪
      Window.draw_rect(pcx + 18.0, pcy - 18.0, 16.0, 8.0, color: [24, 26, 30], radius: 2.0, camera: false, z: 3.0)
      Window.draw_rect(pcx + 18.0, pcy + 10.0, 16.0, 8.0, color: [24, 26, 30], radius: 2.0, camera: false, z: 3.0)
      Window.draw_rect(pcx - 32.0, pcy - 18.0, 16.0, 8.0, color: [24, 26, 30], radius: 2.0, camera: false, z: 3.0)
      Window.draw_rect(pcx - 32.0, pcy + 10.0, 16.0, 8.0, color: [24, 26, 30], radius: 2.0, camera: false, z: 3.0)
      # ボディ
      Window.draw_rect(pcx - 40.0, pcy - 16.0, 80.0, 32.0, color: spec.body_color, border_color: [235, 242, 255], border_width: 1.5, radius: 7.0, camera: false, z: 3.2)
      Window.draw_rect(pcx - 38.0, pcy - 4.0, 76.0, 8.0, color: spec.stripe_color, radius: 1.5, camera: false, z: 3.3)
      Window.draw_rect(pcx - 16.0, pcy - 12.0, 28.0, 24.0, color: [238, 244, 252], radius: 4.0, camera: false, z: 3.4)
      Window.draw_rect(pcx + 6.0, pcy - 10.0, 9.0, 20.0, color: [24, 42, 68], radius: 2.0, camera: false, z: 3.5)
      Window.draw_rect(pcx - 38.0, pcy - 15.0, 9.0, 30.0, color: spec.wing_color, radius: 2.0, camera: false, z: 3.5)

      # 性能バー 3 本
      draw_stat_bar(x + 22.0, y + 116.0, w - 44.0, "SPEED", spec.stat_speed, [82, 212, 250])
      draw_stat_bar(x + 22.0, y + 142.0, w - 44.0, "DRIFT", spec.stat_drift, [255, 192, 56])
      draw_stat_bar(x + 22.0, y + 168.0, w - 44.0, "STABILITY", spec.stat_stability, [92, 232, 134])
    end

    def draw_stat_bar(x, y, w, label, val, col)
      Window.draw_text(x, y + 2.0, label, size: 11, color: [195, 210, 230], camera: false, z: 3.0)
      bx = x + 78.0
      bw = w - 78.0
      Window.draw_rect(bx, y + 3.0, bw, 10.0, color: [14, 18, 26], radius: 4.0, camera: false, z: 3.0)
      fw = bw * RallyDrift.clamp(val.to_f / 100.0, 0.0, 1.0)
      Window.draw_rect(bx, y + 3.0, fw, 10.0, color: col, radius: 4.0, camera: false, z: 3.2) if fw > 1.0
    end

    def draw_course_card(x, y, w, h, cdef, preview, best_frames, selected, focused, is_champ, hovered, stage_no, pulse_f)
      if selected && focused
        bg  = [36, 60, 92]
        brd = [255, 224, 72]
        bw  = 3.2
        Window.draw_rect(x - 3.0, y - 3.0, w + 6.0, h + 6.0, border_color: :white, border_width: 1.8, radius: 10.0, camera: false, z: 1.8)
      elsif selected
        bg  = [26, 40, 62]
        brd = [172, 146, 72]
        bw  = 1.8
      elsif hovered
        bg  = [24, 34, 52]
        brd = [120, 152, 195]
        bw  = 1.6
      else
        bg  = [18, 24, 36]
        brd = is_champ ? [74, 96, 126] : (focused ? [82, 114, 156] : [50, 62, 82])
        bw  = 1.3
      end
      Window.draw_rect(x, y, w, h, color: bg, border_color: brd, border_width: bw, radius: 8.0, camera: false, z: 2.0)

      tag = is_champ ? "STG #{stage_no}" : (cdef.mode == :stage ? "A-B" : "3 LAP")
      tcol = cdef.mode == :stage ? [255, 198, 72] : [120, 200, 245]
      Window.draw_text(x + 10.0, y + 8.0, tag, size: 10, color: tcol, camera: false, z: 3.0)
      Window.draw_text(x + w - 10.0, y + 8.0, cdef.short_name, size: 10, color: :white, align: :right, camera: false, z: 3.0)

      # ミニコースプレビュー
      px0 = x + 18.0
      py0 = y + 28.0
      ps  = 124.0
      ph  = 78.0
      pxs = preview.pts_x
      pys = preview.pts_y
      sfs = preview.surfs
      n = pxs.length
      if n > 1
        seg = preview.stage? ? (n - 1) : n
        i = 0
        while i < seg
          nxt = preview.stage? ? (i + 1) : ((i + 1) % n)
          col = SURFACE_VISUALS[sfs[i]][:map]
          Window.draw_line(
            px0 + pxs[i] * ps, py0 + pys[i] * ph,
            px0 + pxs[nxt] * ps, py0 + pys[nxt] * ph,
            color: col, width: 3.2, cap: :round, camera: false, z: 3.0
          )
          i += 1
        end
      end

      b_str = best_frames ? "BEST #{RallyDrift.format_time(best_frames)}" : "NO RECORD"
      b_col = best_frames ? [112, 232, 165] : [128, 142, 164]
      Window.draw_text(x + w * 0.5, y + h - 18.0, b_str, size: 11, color: b_col, align: :center, valign: :center, camera: false, z: 3.0)
    end

    def draw_action_button(x, y, w, h, label, bg_col, active)
      Window.draw_rect(
        x, y, w, h,
        color: bg_col, border_color: active ? :white : [200, 212, 228],
        border_width: active ? 2.8 : 1.2, radius: 10.0, camera: false, z: 72.0
      )
      txt_col = (bg_col[0] + bg_col[1] + bg_col[2]) > 420 ? [18, 22, 30] : :white
      Window.draw_text(x + w * 0.5, y + h * 0.5, label, size: 19, color: txt_col, align: :center, valign: :center, camera: false, z: 73.0)
    end
  end
end
