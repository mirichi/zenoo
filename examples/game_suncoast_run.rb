# frozen_string_literal: true

# ==============================================================================
# SUNCOAST RUN — Classic Open-Top Pseudo-3D Highway Racer
# ==============================================================================
# Pure Ruby + Custom GLSL Shaders + Synth (YM2151 FM / PSG / PCM) Sound
# (CRuby / Spinel AOT / WebAssembly 対応)
#
# 【操作方法】
#   - [SPACE] / [ENTER] / クリック : スタート (タイトル時) / リトライ (リザルト時)
#   - [W] / [↑] / RT / A           : アクセル
#   - [S] / [↓] / LT / B           : ブレーキ (高速コーナー中に入力でドリフト)
#   - [A][D] / [←][→] / スティック : ステアリング
#   - [G]                          : トランスミッション切替 (AT <-> MT 2速)
#   - [SHIFT] / [X] / [Z]          : シフトチェンジ (LO <-> HI, MT時)
#   - [1][2][3]                    : カーステレオ FM BGM 切替
#   - [M]                          : サウンドミュート   [R] : リスタート   [ESC] : タイトルへ
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/synth"
require "zenoo/ext/virtual_pad"

require_relative "suncoast_run/constants"
require_relative "suncoast_run/bgm_data"
require_relative "suncoast_run/shaders"
require_relative "suncoast_run/sprites"
require_relative "suncoast_run/course"
require_relative "suncoast_run/audio"
require_relative "suncoast_run/game"
require_relative "suncoast_run/renderer"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

# バーチャルパッド用アクション定義 (スマホ / タッチ操作時のみ自動表示)
Zenoo::Input.define_action(:accel, keys: %i[up w], gamepad: :a)
Zenoo::Input.define_action(:brake, keys: %i[down s], gamepad: :b)
Zenoo::Input.define_action(:shift, keys: %i[shift x z], gamepad: :x)

pad = Zenoo::VirtualPad.new(preset_name: :suncoast_racer)
pad.add_stick(zone: :left_half, target: :move, radius: 0.125, knob_radius: 0.055, deadzone: 0.017, follow: true, relative: true)
pad.add_button(
  :accel,
  x: -0.105, y: -0.18, radius: 0.088, hit_radius: 0.16,
  label: "GAS", font_size: 0.030, relative: true,
  color: [40, 185, 110, 95], active_color: [65, 240, 145, 200]
)
pad.add_button(
  :brake,
  x: -0.235, y: -0.15, radius: 0.072, hit_radius: 0.14,
  label: "BRK", font_size: 0.025, relative: true,
  color: [220, 62, 52, 95], active_color: [255, 92, 78, 200]
)
pad.add_button(
  :shift,
  x: -0.155, y: -0.35, radius: 0.055, hit_radius: 0.10,
  label: "SHIFT", font_size: 0.020, relative: true,
  color: [230, 175, 42, 95], active_color: [255, 215, 84, 200]
)
Zenoo::Input.virtual_pad = pad

shaders  = SuncoastRun::ShaderBank.new
sprites  = SuncoastRun::SpriteAtlas.new
# シングルスレッド Wasm (GitHub Pages 等) でのリアルタイム FM BGM 音飛び対策
Zenoo::Audio.buffer_frames = 4096
audio    = SuncoastRun::AudioBank.new(silent: test_mode)
game     = SuncoastRun::GameState.new(audio)
renderer = SuncoastRun::Renderer.new(shaders, sprites)

audio.play_bgm(0) unless test_mode

Zenoo::Window.loop(SuncoastRun::SCREEN_W, SuncoastRun::SCREEN_H, "SUNCOAST RUN — Coastal Highway Racer", vsync: false) do
  game.update
  renderer.render(game, audio)
end
