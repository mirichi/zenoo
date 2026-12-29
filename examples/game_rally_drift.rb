# frozen_string_literal: true

# ==============================================================================
# RALLY DRIFT LAB — Top-Down Counter-Steer Drift Racing Prototype
# ==============================================================================
# スティックで画面上の絶対方向を指定し、グイッと大きく切るとリアがブレイクして
# 自発的に内側へ巻き込むオーバーステア挙動（カウンターステア必須）を検証・調整できる
# マルチラリー＆A-to-Bステージ・テストコースです。
#
# 【操作方法】
#   - 左スティック / WASD / 矢印 : 方向指定
#   - RT / A / Space / Z / K     : アクセル
#   - LT / B / Shift / X / J     : ブレーキ / バック
#   - RB / X / C / L             : サイドブレーキ（瞬間ドリフト誘発）
#   - Y / Back / R               : スタート位置へリセット
#   - Enter                      : A-to-B ゴール後にリスタート
#   - Backspace                  : 最寄りコース上へ復帰
#   - V                          : ベクトル可視化 ON/OFF
#   - G                          : ゴースト車体表示 ON/OFF
#   - B                          : 最速ゴースト操作色分けライン ON/OFF
#   - P                          : ペースノート表示 ON/OFF
#   - 1〜5                       : コース切替
#   - Start / T / Tab            : チューニングパネル ON/OFF
#   - M                          : サウンドミュート
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/virtual_pad"
require_relative "rally_drift/constants"
require_relative "rally_drift/courses"
require_relative "rally_drift/course"
require_relative "rally_drift/pace_notes"
require_relative "rally_drift/car"
require_relative "rally_drift/cpu_driver"
require_relative "rally_drift/ghost"
require_relative "rally_drift/audio"
require_relative "rally_drift/renderer"
require_relative "rally_drift/tuning_ui"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

config     = RallyDrift::TuningConfig.new
course     = RallyDrift::Course.new(RallyDrift::COURSES[0])
pace_notes = RallyDrift::PaceNoteSystem.new(course)
sx, sy, sh = course.start_pose
car        = RallyDrift::Car.new(sx, sy, sh, is_player: true)
cpus       = [
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[0], course, 0),
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[1], course, 1),
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[2], course, 2)
]
all_cars = [car, cpus[0].car, cpus[1].car, cpus[2].car]
ghost    = RallyDrift::GhostSystem.new
audio    = RallyDrift::AudioBank.new(silent: test_mode)
renderer = RallyDrift::Renderer.new(course)
camera   = Camera.new(x: sx, y: sy, zoom: 1.02)
tuning_ui = RallyDrift::TuningUI.new(config, RallyDrift::COURSES)

place_grid = lambda do
  st = course.samples[course.start_idx]
  if config.show_cpus
    # プレイヤーは後列左、CPU 3台は前方・横にスタッガード配置
    px = st.x + st.tx * -16.0 + st.nx * -36.0
    py = st.y + st.ty * -16.0 + st.ny * -36.0
    car.reset(px, py, Math.atan2(st.ty, st.tx), clear_skids: true)
    cpus[0].reset_to_grid(course, 0)
    cpus[1].reset_to_grid(course, 1)
    cpus[2].reset_to_grid(course, 2)
  else
    car.reset(st.x, st.y, Math.atan2(st.ty, st.tx), clear_skids: true)
  end
  q = course.query_position(car.x, car.y, course.start_idx)
  car.recover_to_track(course) if q.nil?
  course.reset_lap
  ghost.reset_recording
  pace_notes.update(car.track_progress * course.total_length, course.total_length, course.circuit?)
  renderer.reset_camera(camera, car, tuning_ui.panel_visible?)
end

switch_course = lambda do |idx|
  return if idx < 0 || idx >= RallyDrift::COURSES.length
  config.course_index = idx
  course     = RallyDrift::Course.new(RallyDrift::COURSES[idx])
  pace_notes = RallyDrift::PaceNoteSystem.new(course)
  config.show_pace_notes = course.stage?
  renderer.rebuild_course_cache(course)
  Window.bg_color = course.bg_color
  if !test_mode
    ghost.load_for_course(course.id, course.world_w, course.world_h)
  else
    ghost.clear_best
  end
  course.best_lap_frames = ghost.best_lap_frames
  place_grid.call
  tuning_ui.sync_from_config
end

tuning_ui.on_reset_car do
  place_grid.call
end

tuning_ui.on_course_change do |idx|
  switch_course.call(idx)
end

# 初回ロード＆グリッド配置
if !test_mode
  ghost.load_for_course(course.id, course.world_w, course.world_h)
  course.best_lap_frames = ghost.best_lap_frames
end
place_grid.call
tuning_ui.sync_from_config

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

touch_auto_hid = false
renderer.reset_camera(camera, car, tuning_ui.panel_visible?)
Window.bg_color = course.bg_color

audio.start unless test_mode

Window.loop(RallyDrift::SCREEN_W, RallyDrift::SCREEN_H, "RALLY DRIFT LAB — Top-Down Counter-Steer Racer", msaa: 4) do
  # タッチデバイス検出時は右のチューニングパネルを自動収納してコースを広く表示
  if !touch_auto_hid && Input.using_touch?
    touch_auto_hid = true
    tuning_ui.set_panel_visible(false)
  end

  # ショートカット操作
  if Input.key_push?(:t) || Input.key_push?(:tab) || Input.gamepad_button_push?(:start, 0)
    tuning_ui.toggle_panel
  end
  if !Input.keyboard_consumed?
    if Input.key_push?(:v)
      config.show_vectors = !config.show_vectors
      tuning_ui.sync_from_config
    end
    if Input.key_push?(:g)
      config.show_ghost = !config.show_ghost
      tuning_ui.sync_from_config
    end
    if Input.key_push?(:b)
      config.show_ghost_line = !config.show_ghost_line
      tuning_ui.sync_from_config
    end
    if Input.key_push?(:p)
      config.show_pace_notes = !config.show_pace_notes
      tuning_ui.sync_from_config
    end
    if Input.key_push?(:m)
      config.sound_enabled = !config.sound_enabled
      tuning_ui.sync_from_config
    end
    if Input.key_push?(:"1")
      switch_course.call(0)
    elsif Input.key_push?(:"2")
      switch_course.call(1)
    elsif Input.key_push?(:"3")
      switch_course.call(2)
    elsif Input.key_push?(:"4")
      switch_course.call(3)
    elsif Input.key_push?(:"5")
      switch_course.call(4)
    end
    if Input.key_push?(:enter) && course.stage? && course.stage_finished?
      place_grid.call
    end
    if Input.key_push?(:backspace)
      car.recover_to_track(course)
    end
  end
  if Input.key_push?(:r) || Input.gamepad_button_push?(:y, 0) || Input.gamepad_button_push?(:back, 0)
    place_grid.call
  end

  # タッチ操作中に右パネルを開いている間はバーチャルパッドを無効化して誤爆を防ぐ
  pad_active = !(Input.using_touch? && tuning_ui.panel_visible?)
  pad.enabled = pad_active
  pad.visible = pad_active

  tuning_ui.update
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
  ghost.record_frame(car) unless course.stage? && course.stage_finished?
  course.update_lap(car, ghost)

  lap_ev = course.consume_lap_event
  if lap_ev == :sector
    audio.play_sector
  elsif lap_ev == :lap
    ghost.on_lap_complete(
      course.last_lap_frames,
      course.lap_flash_best,
      course.last_sectors,
      course.world_w,
      course.world_h,
      course.id,
      auto_save: !test_mode
    )
    audio.play_lap
  end

  ghost.update_playback(course.lap_frames, config.show_ghost)
  pace_notes.update(car.track_progress * course.total_length, course.total_length, course.circuit?)

  renderer.update(camera, car, cpus, config, tuning_ui.panel_visible?)
  audio.update(car, config)

  renderer.render(course, car, cpus, ghost, pace_notes, config, camera, tuning_ui.panel_visible?)
  Window.flush
  tuning_ui.draw
end
