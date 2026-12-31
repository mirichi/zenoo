# frozen_string_literal: true

# ==============================================================================
# RALLY DRIFT — Top-Down Counter-Steer Rally Championship
# ==============================================================================
# 3 車種（MILD / RALLY / WILD）と 2 モード（CHAMPIONSHIP 5戦勝ち抜き / FREE RUN）
# を備えた見下ろし型ラリードリフトレースゲームです。
#
# 【操作方法】
#   - 左スティック / WASD / 矢印 : 方向指定 / メニュー選択
#   - RT / A / Space / Z / K     : アクセル
#   - LT / B / Shift / X / J     : ブレーキ / バック
#   - RB / X / C / L             : サイドブレーキ（瞬間ドリフト誘発）
#   - Y / Back / R               : リスタート / スタート位置へリセット
#   - Backspace                  : 最寄りコース上へ復帰
#   - V                          : ベクトル可視化 ON/OFF
#   - G                          : ゴースト車体表示 ON/OFF
#   - B                          : 最速ゴースト操作色分けライン ON/OFF
#   - P                          : ペースノート表示 ON/OFF
#   - O                          : フリーラン時 CPU ライバル ON/OFF
#   - 1〜5                       : フリーラン時コース切替
#   - M                          : サウンドミュート
#   - Esc                        : タイトルメニューへ戻る
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/virtual_pad"
require "zenoo/ext/ui"
require_relative "rally_drift/constants"
require_relative "rally_drift/courses"
require_relative "rally_drift/course"
require_relative "rally_drift/pace_notes"
require_relative "rally_drift/car"
require_relative "rally_drift/cpu_driver"
require_relative "rally_drift/ghost"
require_relative "rally_drift/online"
require_relative "rally_drift/audio"
require_relative "rally_drift/renderer"
require_relative "rally_drift/menu_ui"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

config      = RallyDrift::TuningConfig.new
ghost       = RallyDrift::GhostSystem.new
rival_ghost = RallyDrift::GhostSystem.new
champ_ghost = RallyDrift::GhostSystem.new
online      = RallyDrift::OnlineClient.new
# シングルスレッド Wasm (GitHub Pages 等) でのリアルタイム FM BGM 音飛び対策
Audio.buffer_frames = 4096
Profiler.enabled = false
audio       = RallyDrift::AudioBank.new(silent: test_mode)
menu_ui     = RallyDrift::MenuUI.new

rival_course_key = nil
pending_rival_labels = {}

# 起動時に全 5 コースのプレビューと車種別ベストタイム（3 車種 x 5 コース）を収集
previews = []
best_times_by_car = []
mi = 0
while mi < RallyDrift::CAR_TYPES.length
  best_times_by_car << Array.new(RallyDrift::COURSES.length, nil)
  mi += 1
end

course_idx = 0
while course_idx < RallyDrift::COURSES.length
  tmp_c = RallyDrift::Course.new(RallyDrift::COURSES[course_idx])
  previews << RallyDrift::CoursePreview.new(tmp_c)
  unless test_mode
    mi = 0
    while mi < RallyDrift::CAR_TYPES.length
      key = "#{tmp_c.id}_#{RallyDrift::CAR_TYPES[mi].id}"
      best_times_by_car[mi][course_idx] = RallyDrift::GhostSystem.peek_best_frames(key)
      mi += 1
    end
  end
  course_idx += 1
end
ghost.clear_best

save_key_for = lambda do |c, cfg|
  "#{c.id}_#{cfg.car_spec.id}"
end

champ_save_key_for = lambda do |c, cfg|
  "champ_#{c.id}_#{cfg.car_spec.id}"
end

course     = RallyDrift::Course.new(RallyDrift::COURSES[0])
pace_notes = RallyDrift::PaceNoteSystem.new(course)
sx, sy, sh = course.start_pose
car        = RallyDrift::Car.new(sx, sy, sh, is_player: true)
cpus       = [
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[0], course, 0),
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[1], course, 1),
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[2], course, 2)
]
all_cars   = [car, cpus[0].car, cpus[1].car, cpus[2].car]
renderer   = RallyDrift::Renderer.new(course)
camera     = Camera.new(x: sx, y: sy, zoom: 1.02)

state              = :menu # :menu, :countdown, :racing, :race_result, :championship_clear
countdown_frames   = 0
go_flash_frames    = 0
guard_frames       = 0
champ_stage_idx    = 0
champ_stage_times  = Array.new(RallyDrift::COURSES.length, nil)
champ_total_frames = 0
champ_lap_breaks   = [nil, nil, nil]
last_standings     = []
last_player_rank   = 1
last_is_win        = false

place_grid = lambda do |race_laps|
  st = course.samples[course.start_idx]
  if config.show_cpus
    px = st.x + st.tx * -16.0 + st.nx * -28.0
    py = st.y + st.ty * -16.0 + st.ny * -28.0
    car.reset(px, py, Math.atan2(st.ty, st.tx), clear_skids: true)
    car.sync_track(course)
    cpus[0].reset_to_grid(course, 0, race_total_laps: race_laps, car_type_index: config.car_type_index)
    cpus[1].reset_to_grid(course, 1, race_total_laps: race_laps, car_type_index: config.car_type_index)
    cpus[2].reset_to_grid(course, 2, race_total_laps: race_laps, car_type_index: config.car_type_index)
  else
    car.reset(st.x, st.y, Math.atan2(st.ty, st.tx), clear_skids: true)
    car.sync_track(course)
  end
  course.reset_lap(race_total_laps: race_laps)
  ghost.reset_recording
  rival_ghost.reset_recording
  champ_ghost.reset_recording
  champ_lap_breaks[0] = nil
  champ_lap_breaks[1] = nil
  champ_lap_breaks[2] = nil
  pace_notes.update(car.track_progress * course.total_length, course.total_length, course.circuit?)
  renderer.reset_camera(camera, car)
end

load_course = lambda do |idx, is_champ|
  config.course_index = idx
  course     = RallyDrift::Course.new(RallyDrift::COURSES[idx])
  pace_notes = RallyDrift::PaceNoteSystem.new(course)
  config.show_pace_notes = course.stage?
  config.show_cpus = is_champ ? true : config.show_cpus
  renderer.rebuild_course_cache(course)
  Window.bg_color = course.bg_color
  car_i = config.car_type_index
  if is_champ
    # チャンピオンシップではゴースト車体は非表示、ラインは「優勝済みなら自己最速3周分 / 未優勝ならACE」を表示
    ghost.clear_best
    rival_ghost.clear_best
    rival_course_key = nil
    course.best_lap_frames = best_times_by_car[car_i][idx]
    ckey = champ_save_key_for.call(course, config)
    loaded = !test_mode && champ_ghost.load_for_course(ckey, course.world_w, course.world_h, multi_lap: course.circuit?)
    champ_ghost.build_ace_reference_line(course, car_i) unless loaded
  elsif !test_mode
    champ_ghost.clear_best
    key = save_key_for.call(course, config)
    if rival_course_key != key
      rival_ghost.clear_best
      rival_course_key = nil
    end
    ghost.load_for_course(key, course.world_w, course.world_h)
    best_times_by_car[car_i][idx] = ghost.best_lap_frames
    course.best_lap_frames = ghost.best_lap_frames
  else
    champ_ghost.clear_best
    ghost.clear_best
    rival_ghost.clear_best
    rival_course_key = nil
    course.best_lap_frames = nil
  end
  race_laps = is_champ ? (course.stage? ? 1 : RallyDrift::RACE_LAPS) : nil
  place_grid.call(race_laps)
end

start_championship = lambda do |stage_idx|
  config.game_mode = :championship
  champ_stage_idx  = stage_idx
  if stage_idx == 0
    k = 0
    while k < champ_stage_times.length
      champ_stage_times[k] = nil
      k += 1
    end
    champ_total_frames = 0
  end
  load_course.call(stage_idx, true)
  countdown_frames = 180
  go_flash_frames  = 0
  state = :countdown
end

start_free_run = lambda do |idx|
  config.game_mode = :free_run
  config.show_cpus = false
  load_course.call(idx, false)
  countdown_frames = 0
  go_flash_frames  = 0
  state = :racing
end

build_standings = lambda do
  entries = []
  p_prog = course.stage? ? car.track_progress : ((course.lap_count - 1).to_f + car.track_progress)
  p_fin  = course.race_total_frames
  entries << [true, "YOU (#{config.car_spec.name})", config.body_color, p_fin, p_prog, true]

  i = 0
  while i < cpus.length
    r = cpus[i]
    fin_t = r.race_finished? ? r.finish_frames : nil
    entries << [false, r.profile.name, r.profile.body_color, fin_t, r.total_progress, r.race_finished?]
    i += 1
  end

  # ゴール済みはタイム昇順、未ゴールは進行度降順でソート（単純選択ソート）
  m = entries.length
  i = 0
  while i < m - 1
    best_i = i
    j = i + 1
    while j < m
      a = entries[best_i]
      b = entries[j]
      swap = false
      if b[5] && !a[5]
        swap = true
      elsif b[5] && a[5]
        swap = b[3] < a[3]
      elsif !b[5] && !a[5]
        swap = b[4] > a[4]
      end
      best_i = j if swap
      j += 1
    end
    if best_i != i
      tmp = entries[i]
      entries[i] = entries[best_i]
      entries[best_i] = tmp
    end
    i += 1
  end

  out = []
  p_rank = 1
  i = 0
  while i < m
    e = entries[i]
    p_rank = i + 1 if e[0]
    t_str = e[5] ? RallyDrift.format_time(e[3]) : "RACING"
    out << [e[0], e[1], e[2], t_str]
    i += 1
  end
  [out, p_rank]
end

# バーチャルパッド用アクション定義 & セットアップ（PCでは非表示、タッチ操作時のみ自動表示）
Input.define_action(:accel, keys: %i[space z k], gamepad: :a)
Input.define_action(:brake, keys: %i[shift x j], gamepad: :b)
Input.define_action(:handbrake, keys: %i[c l], gamepad: %i[rb x])

pad = VirtualPad.new(preset_name: :rally_drift)
pad.add_stick(
  zone: :left_half, target: :move,
  radius: 0.13, knob_radius: 0.056, deadzone: 0.018,
  follow: true, relative: true,
  color: [15, 22, 34, 85],
  border_color: [64, 218, 255, 175],
  knob_color: [64, 218, 255, 210]
)
pad.add_button(
  :accel,
  x: -0.105, y: -0.19, radius: 0.088, hit_radius: 0.16,
  label: "GAS", font_size: 0.030, relative: true,
  color: [40, 185, 110, 95], active_color: [65, 240, 145, 205]
)
pad.add_button(
  :brake,
  x: -0.235, y: -0.16, radius: 0.072, hit_radius: 0.14,
  label: "BRK", font_size: 0.025, relative: true,
  color: [220, 62, 52, 95], active_color: [255, 92, 78, 205]
)
pad.add_button(
  :handbrake,
  x: -0.150, y: -0.36, radius: 0.056, hit_radius: 0.11,
  label: "HB", font_size: 0.022, relative: true,
  color: [235, 175, 42, 95], active_color: [255, 218, 84, 205]
)
Input.virtual_pad = pad

Window.bg_color = [16, 22, 32]
audio.start unless test_mode

Window.loop(RallyDrift::SCREEN_W, RallyDrift::SCREEN_H, "RALLY DRIFT — Top-Down Counter-Steer Championship", msaa: 4) do
  # 共通ミュート切替（名前入力モーダル表示中は文字入力と競合するため無効化）
  if Input.key_push?(:m) && !(state == :menu && menu_ui.name_modal_open?)
    config.sound_enabled = !config.sound_enabled
  end

  # オンライン通信の毎フレームポーリング＆ダウンロード済みゴースト反映
  online.poll
  dl = online.consume_downloaded_ghost
  if dl
    dl_entry = dl[0]
    dl_key   = dl[1]
    dl_text  = dl[2]
    cur_key  = "#{RallyDrift::COURSES[config.course_index].id}_#{config.car_spec.id}"
    if dl_key == cur_key
      dl_course = RallyDrift::Course.new(RallyDrift::COURSES[config.course_index])
      lbl = pending_rival_labels[dl_entry.id] || dl_entry.player_name
      if rival_ghost.load_from_text(dl_text, dl_key, dl_course.world_w, dl_course.world_h, rival_label: lbl)
        rival_course_key = dl_key
        menu_ui.close_ranking_modal
        online.show_notice("LOADED #{lbl}", color: [255, 196, 86], frames: 180)
        start_free_run.call(config.course_index)
      else
        online.show_notice("INVALID GHOST DATA", color: [255, 112, 102], frames: 180)
      end
    end
  end

  # バーチャルパッドは走行中のみ有効
  pad_on = (state == :racing)
  pad.enabled = pad_on
  pad.visible = pad_on

  if state == :menu
    audio.silence_driving_loops(config)
    action = menu_ui.update_menu(config, online: online, rival_ghost: rival_ghost, audio: audio)
    cur_key = "#{RallyDrift::COURSES[config.course_index].id}_#{config.car_spec.id}"
    if action == :start_game
      if config.game_mode == :championship
        start_championship.call(0)
      else
        start_free_run.call(config.course_index)
      end
    elsif action == :save_name
      online.set_player_name(menu_ui.edited_player_name)
    elsif action == :open_ranking
      online.request_leaderboard(cur_key, force: false)
    elsif action == :refresh_ranking
      online.request_leaderboard(cur_key, force: true)
    elsif action == :select_online_ghost
      ent = menu_ui.selected_online_entry
      if ent && online.enabled?
        rk = menu_ui.selected_online_rank
        pending_rival_labels[ent.id] = rk > 0 ? "##{rk} #{ent.player_name}" : ent.player_name
        online.request_ghost(ent, cur_key)
      end
    elsif action == :use_my_ghost
      rival_ghost.clear_best
      rival_course_key = nil
      menu_ui.show_delete_notice("TARGET: MY BEST GHOST")
    elsif action == :delete_selected
      ci  = config.course_index
      mi  = config.car_type_index
      cid = RallyDrift::COURSES[ci].id
      mid = RallyDrift::CAR_TYPES[mi].id
      unless test_mode
        RallyDrift::GhostSystem.delete_for_course("#{cid}_#{mid}")
        RallyDrift::GhostSystem.delete_for_course("champ_#{cid}_#{mid}")
      end
      best_times_by_car[mi][ci] = nil
      ghost.clear_best
      rival_ghost.clear_best
      rival_course_key = nil
      champ_ghost.clear_best
      menu_ui.show_delete_notice("CLEARED #{RallyDrift::COURSES[ci].short_name} (#{RallyDrift::CAR_TYPES[mi].name})")
    elsif action == :delete_car
      mi  = config.car_type_index
      mid = RallyDrift::CAR_TYPES[mi].id
      ci  = 0
      while ci < RallyDrift::COURSES.length
        cid = RallyDrift::COURSES[ci].id
        unless test_mode
          RallyDrift::GhostSystem.delete_for_course("#{cid}_#{mid}")
          RallyDrift::GhostSystem.delete_for_course("champ_#{cid}_#{mid}")
        end
        best_times_by_car[mi][ci] = nil
        ci += 1
      end
      ghost.clear_best
      rival_ghost.clear_best
      rival_course_key = nil
      champ_ghost.clear_best
      menu_ui.show_delete_notice("CLEARED ALL #{RallyDrift::CAR_TYPES[mi].name} RECORDS")
    elsif action == :delete_all
      mi = 0
      while mi < RallyDrift::CAR_TYPES.length
        mid = RallyDrift::CAR_TYPES[mi].id
        ci = 0
        while ci < RallyDrift::COURSES.length
          cid = RallyDrift::COURSES[ci].id
          unless test_mode
            RallyDrift::GhostSystem.delete_for_course("#{cid}_#{mid}")
            RallyDrift::GhostSystem.delete_for_course("champ_#{cid}_#{mid}")
          end
          best_times_by_car[mi][ci] = nil
          ci += 1
        end
        mi += 1
      end
      ghost.clear_best
      rival_ghost.clear_best
      rival_course_key = nil
      champ_ghost.clear_best
      menu_ui.show_delete_notice("CLEARED ALL SAVED RECORDS")
    end
    menu_ui.draw_menu(config, best_times_by_car[config.car_type_index], previews, online: online, rival_ghost: rival_ghost)
  else
    is_champ = (config.game_mode == :championship)
    champ_idx_disp = is_champ ? champ_stage_idx : nil

    if state == :countdown
      prev_sec = countdown_frames > 0 ? (((countdown_frames - 1) / 60) + 1) : 0
      countdown_frames -= 1
      cur_sec = countdown_frames > 0 ? (((countdown_frames - 1) / 60) + 1) : 0
      if cur_sec != prev_sec && cur_sec > 0
        audio.play_countdown_tick
      end
      if countdown_frames <= 0
        audio.play_countdown_go
        go_flash_frames = 45
        state = :racing
      end
      if Input.key_push?(:escape) || menu_ui.update_hud_menu_button
        audio.play_menu_cancel
        audio.silence_driving_loops(config)
        Window.bg_color = [16, 22, 32]
        state = :menu
      end
      audio.silence_driving_loops(config)
      champ_ghost.update_playback(0, config.show_ghost) if is_champ
      renderer.update(camera, car, cpus, config)
      renderer.render(
        course, car, cpus, ghost, pace_notes, config, camera,
        countdown_frames: countdown_frames, go_flash_frames: go_flash_frames,
        champ_stage_idx: champ_idx_disp, champ_total: RallyDrift::COURSES.length,
        champ_ghost: champ_ghost
      )
      menu_ui.draw_hud_menu_button
    elsif state == :racing
      go_flash_frames -= 1 if go_flash_frames > 0

      if Input.key_push?(:escape) || menu_ui.update_hud_menu_button
        audio.play_menu_cancel
        Window.bg_color = [16, 22, 32]
        state = :menu
      end

      if Input.key_push?(:v)
        config.show_vectors = !config.show_vectors
      end
      if Input.key_push?(:b)
        config.show_ghost_line = !config.show_ghost_line
      end
      if Input.key_push?(:g)
        config.show_ghost = !config.show_ghost
      end
      if Input.key_push?(:p)
        config.show_pace_notes = !config.show_pace_notes
      end
      if Input.key_push?(:backspace)
        car.recover_to_track(course)
      end

      if !is_champ
        if Input.key_push?(:o)
          config.show_cpus = !config.show_cpus
          place_grid.call(nil)
        end
        if Input.key_push?(:"1")
          load_course.call(0, false)
        elsif Input.key_push?(:"2")
          load_course.call(1, false)
        elsif Input.key_push?(:"3")
          load_course.call(2, false)
        elsif Input.key_push?(:"4")
          load_course.call(3, false)
        elsif Input.key_push?(:"5")
          load_course.call(4, false)
        end
        if Input.key_push?(:enter) && course.stage? && course.stage_finished?
          place_grid.call(nil)
        end
      end

      if Input.key_push?(:r) || Input.gamepad_button_push?(:y, 0) || Input.gamepad_button_push?(:back, 0)
        if is_champ
          start_championship.call(champ_stage_idx)
        else
          place_grid.call(nil)
        end
      end

      if course.stage? && course.stage_finished?
        car.step_with_input(course, config, Math.cos(car.heading), Math.sin(car.heading), 0.0, car.speed > 20.0 ? 0.8 : 0.0, false, audio, camera)
      else
        car.update(course, config, audio, camera)
      end

      if config.show_cpus
        i = 0
        while i < cpus.length
          cpus[i].update(course, config, all_cars)
          i += 1
        end
        RallyDrift.resolve_car_collisions(all_cars, audio, camera, config)
      end

      ghost.tick_timers
      rival_ghost.tick_timers
      champ_ghost.tick_timers
      unless course.stage? && course.stage_finished?
        ghost.record_frame(car)
        champ_ghost.record_frame(car) if is_champ
      end
      display_ghost = (!is_champ && rival_ghost.has_best?) ? rival_ghost : ghost
      course.update_lap(car, display_ghost)

      lap_ev = course.consume_lap_event
      if lap_ev == :sector
        audio.play_sector
      elsif lap_ev == :lap
        if is_champ
          # 完了したラップの終了フレーム位置を champ_lap_breaks に記録
          done_lap_idx = course.lap_count - 2
          if done_lap_idx >= 0 && done_lap_idx <= 1
            champ_lap_breaks[done_lap_idx] = champ_ghost.rec_len
          end
        end
        if !is_champ || course.lap_flash_best
          skey = save_key_for.call(course, config)
          ghost.on_lap_complete(
            course.last_lap_frames,
            course.lap_flash_best,
            course.last_sectors,
            course.world_w,
            course.world_h,
            skey,
            auto_save: !test_mode
          )
          if !is_champ && !test_mode && online.enabled? && online.has_player_name? && course.lap_flash_best && ghost.has_best?
            gtext = ghost.export_best_text(skey)
            online.submit_record(skey, course.last_lap_frames, gtext) if gtext
          end
        else
          ghost.reset_recording
        end
        best_times_by_car[config.car_type_index][config.course_index] = course.best_lap_frames if course.best_lap_frames
        audio.play_lap
      elsif lap_ev == :race_finish
        audio.silence_driving_loops(config)
        if !is_champ || course.lap_flash_best
          skey = save_key_for.call(course, config)
          ghost.on_lap_complete(
            course.last_lap_frames,
            course.lap_flash_best,
            course.last_sectors,
            course.world_w,
            course.world_h,
            skey,
            auto_save: !test_mode
          )
        else
          ghost.reset_recording
        end
        best_times_by_car[config.car_type_index][config.course_index] = course.best_lap_frames if course.best_lap_frames
        st_out, p_rank = build_standings.call
        last_standings   = st_out
        last_player_rank = p_rank
        last_is_win      = (p_rank == 1)
        if last_is_win
          if is_champ
            is_champ_best = champ_ghost.reference_line? || champ_ghost.best_lap_frames.nil? || course.race_total_frames < champ_ghost.best_lap_frames
            champ_ghost.on_lap_complete(
              course.race_total_frames,
              is_champ_best,
              champ_lap_breaks,
              course.world_w,
              course.world_h,
              champ_save_key_for.call(course, config),
              auto_save: !test_mode,
              multi_lap: course.circuit?
            )
          end
          champ_stage_times[champ_stage_idx] = course.race_total_frames
          audio.play_victory
        else
          champ_ghost.reset_recording if is_champ
          audio.play_lap
        end
        menu_ui.reset_result_cursor
        guard_frames = 28
        state = :race_result
      end

      if is_champ
        play_f = champ_ghost.reference_line? ? course.lap_frames : course.race_total_frames
        champ_ghost.update_playback(play_f, config.show_ghost)
      else
        display_ghost.update_playback(course.lap_frames, config.show_ghost)
      end
      pace_notes.update(car.track_progress * course.total_length, course.total_length, course.circuit?)
      renderer.update(camera, car, cpus, config)
      if state == :racing
        audio.update(car, config)
      else
        audio.silence_driving_loops(config)
      end

      renderer.render(
        course, car, cpus, display_ghost, pace_notes, config, camera,
        countdown_frames: 0, go_flash_frames: go_flash_frames,
        champ_stage_idx: champ_idx_disp, champ_total: RallyDrift::COURSES.length,
        champ_ghost: champ_ghost, online: online
      )
      menu_ui.draw_hud_menu_button
    elsif state == :race_result
      audio.silence_driving_loops(config)
      guard_frames -= 1 if guard_frames > 0
      renderer.render(
        course, car, cpus, ghost, pace_notes, config, camera,
        countdown_frames: 0, go_flash_frames: 0,
        champ_stage_idx: champ_idx_disp, champ_total: RallyDrift::COURSES.length,
        champ_ghost: champ_ghost
      )
      is_final = (champ_stage_idx >= RallyDrift::COURSES.length - 1)
      menu_ui.draw_race_result(course, last_standings, last_player_rank, champ_stage_idx, RallyDrift::COURSES.length, last_is_win, is_final)
      ev = menu_ui.update_race_result(last_is_win, guard_frames, audio: audio)
      if ev == :next
        if is_final
          champ_total_frames = 0
          k = 0
          while k < champ_stage_times.length
            champ_total_frames += champ_stage_times[k] if champ_stage_times[k]
            k += 1
          end
          menu_ui.reset_clear_cursor
          guard_frames = 28
          state = :championship_clear
        else
          start_championship.call(champ_stage_idx + 1)
        end
      elsif ev == :retry
        start_championship.call(champ_stage_idx)
      elsif ev == :menu
        Window.bg_color = [16, 22, 32]
        state = :menu
      end
    elsif state == :championship_clear
      audio.silence_driving_loops(config)
      guard_frames -= 1 if guard_frames > 0
      renderer.render(
        course, car, cpus, ghost, pace_notes, config, camera,
        countdown_frames: 0, go_flash_frames: 0,
        champ_stage_idx: champ_idx_disp, champ_total: RallyDrift::COURSES.length,
        champ_ghost: champ_ghost
      )
      menu_ui.draw_championship_clear(config, champ_stage_times, champ_total_frames)
      ev = menu_ui.update_championship_clear(guard_frames, audio: audio)
      if ev == :replay
        start_championship.call(0)
      elsif ev == :menu
        Window.bg_color = [16, 22, 32]
        state = :menu
      end
    end
  end
end
