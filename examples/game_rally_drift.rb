# frozen_string_literal: true

# ==============================================================================
# RALLY DRIFT LAB — Top-Down Counter-Steer Drift Racing Prototype
# ==============================================================================
# スティックで画面上の絶対方向を指定し、グイッと大きく切るとリアがブレイクして
# 自発的に内側へ巻き込むオーバーステア挙動（カウンターステア必須）を検証・調整できる
# ラリー（舗装＋グラベル混在）テストコースです。
#
# 【操作方法】
#   - 左スティック / WASD / 矢印 : 方向指定
#   - RT / A / Space / Z / K     : アクセル
#   - LT / B / Shift / X / J     : ブレーキ / バック
#   - RB / X / C / L             : サイドブレーキ（瞬間ドリフト誘発）
#   - Y / Back / R               : スタート位置へリセット
#   - Backspace                  : 最寄りコース上へ復帰
#   - V                          : ベクトル可視化 ON/OFF
#   - G                          : ゴースト表示 ON/OFF
#   - Start / T / Tab            : チューニングパネル ON/OFF
#   - M                          : サウンドミュート
# ==============================================================================

require_relative "../lib/zenoo"
require_relative "rally_drift/constants"
require_relative "rally_drift/course"
require_relative "rally_drift/car"
require_relative "rally_drift/cpu_driver"
require_relative "rally_drift/ghost"
require_relative "rally_drift/audio"
require_relative "rally_drift/renderer"
require_relative "rally_drift/tuning_ui"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

config   = RallyDrift::TuningConfig.new
course   = RallyDrift::Course.new
sx, sy, sh = course.start_pose
car      = RallyDrift::Car.new(sx, sy, sh, is_player: true)
cpus     = [
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[0], course, 0),
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[1], course, 1),
  RallyDrift::CpuRacer.new(RallyDrift::CPU_PROFILES[2], course, 2)
]
all_cars = [car, cpus[0].car, cpus[1].car, cpus[2].car]
ghost    = RallyDrift::GhostSystem.new
audio    = RallyDrift::AudioBank.new(silent: test_mode)
renderer = RallyDrift::Renderer.new(course)
camera   = Camera.new(x: sx, y: sy, zoom: 1.02)

place_grid = lambda do
  st = course.samples[0]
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
  course.reset_lap
  ghost.reset_recording
  renderer.reset_camera(camera, car, config.show_cpus ? true : false)
end

tuning_ui = RallyDrift::TuningUI.new(config) do
  place_grid.call
end

place_grid.call
renderer.reset_camera(camera, car, tuning_ui.panel_visible?)
Window.bg_color = [58, 88, 56]

audio.start unless test_mode

Window.loop(RallyDrift::SCREEN_W, RallyDrift::SCREEN_H, "RALLY DRIFT LAB — Top-Down Counter-Steer Racer", msaa: 4) do
  # ショートカット操作
  if Input.key_push?(:t) || Input.key_push?(:tab) || Input.gamepad_button_push?(:start, 0)
    tuning_ui.toggle_panel
  end
  if Input.key_push?(:v)
    config.show_vectors = !config.show_vectors
    tuning_ui.sync_from_config
  end
  if Input.key_push?(:g)
    config.show_ghost = !config.show_ghost
    tuning_ui.sync_from_config
  end
  if Input.key_push?(:m)
    config.sound_enabled = !config.sound_enabled
    tuning_ui.sync_from_config
  end
  if Input.key_push?(:r) || Input.gamepad_button_push?(:y, 0) || Input.gamepad_button_push?(:back, 0)
    place_grid.call
    renderer.reset_camera(camera, car, tuning_ui.panel_visible?)
  end
  if Input.key_push?(:backspace)
    car.recover_to_track(course)
  end

  tuning_ui.update
  car.update(course, config, audio, camera)

  if config.show_cpus
    i = 0
    while i < cpus.length
      cpus[i].update(course, config, all_cars)
      i += 1
    end
    RallyDrift.resolve_car_collisions(all_cars, audio, camera, config)
  end

  ghost.record_frame(car)
  course.update_lap(car)

  lap_ev = course.consume_lap_event
  if lap_ev == :sector
    audio.play_sector
  elsif lap_ev == :lap
    ghost.on_lap_complete(course.last_lap_frames, course.lap_flash_best)
    audio.play_lap
  end

  ghost.update_playback(course.lap_frames, config.show_ghost)

  renderer.update(camera, car, cpus, config, tuning_ui.panel_visible?)
  audio.update(car, config)

  renderer.render(course, car, cpus, ghost, config, camera, tuning_ui.panel_visible?)
  Window.flush
  tuning_ui.draw
end
