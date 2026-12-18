# frozen_string_literal: true

# ==============================================================================
# SUNCOAST RUN — Classic Open-Top Pseudo-3D Highway Racer
# ==============================================================================
# Pure Ruby + Custom GLSL Shaders + Synth (YM2151 FM / PSG / PCM) Sound
# (CRuby / Spinel AOT / WebAssembly 対応)
#
# 【操作方法】
#   - [SPACE] / [ENTER] : スタート (タイトル時) / リトライ (リザルト時)
#   - [W] / [↑]         : アクセル
#   - [S] / [↓]         : ブレーキ (高速コーナー中に入力でドリフト)
#   - [A][D] / [←][→]   : ステアリング
#   - [G]               : トランスミッション切替 (AT <-> MT 2速)
#   - [SHIFT] / [X]     : シフトチェンジ (LO <-> HI, MT時)
#   - [1][2][3]         : カーステレオ FM BGM 切替
#   - [M]               : サウンドミュート   [R] : リスタート   [ESC] : タイトルへ
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/synth"

require_relative "suncoast_run/constants"
require_relative "suncoast_run/shaders"
require_relative "suncoast_run/sprites"
require_relative "suncoast_run/course"
require_relative "suncoast_run/audio"
require_relative "suncoast_run/game"
require_relative "suncoast_run/renderer"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?
cap_dir   = ENV["SUNCOAST_CAPTURE_DIR"]
has_cap   = !cap_dir.nil? && !cap_dir.empty?

shaders  = SuncoastRun::ShaderBank.new
sprites  = SuncoastRun::SpriteAtlas.new
audio    = SuncoastRun::AudioBank.new(silent: (test_mode || has_cap))
game     = SuncoastRun::GameState.new(audio)
renderer = SuncoastRun::Renderer.new(shaders, sprites)

audio.play_bgm(0) unless test_mode || has_cap

# 視覚検証用のシナリオ別ショット (SUNCOAST_CAPTURE_DIR 指定時のみ稼働)
cap_frame = 0

Zenoo::Window.loop(SuncoastRun::SCREEN_W, SuncoastRun::SCREEN_H, "SUNCOAST RUN — Coastal Highway Racer", vsync: false) do
  cap_path = nil
  if has_cap
    cap_frame += 1
    if cap_frame == 2
      cap_path = "#{cap_dir}/01_title.png"
    elsif cap_frame == 3
      game.setup_capture_scene(1)
    elsif cap_frame == 4
      cap_path = "#{cap_dir}/02_fork_approach.png"
    elsif cap_frame == 5
      game.setup_capture_scene(2)
    elsif cap_frame == 6
      cap_path = "#{cap_dir}/03_fork_gate.png"
    elsif cap_frame == 7
      game.setup_capture_scene(3)
    elsif cap_frame == 8
      cap_path = "#{cap_dir}/04_fork_after.png"
    elsif cap_frame == 9
      game.setup_capture_scene(4)
    elsif cap_frame == 10
      cap_path = "#{cap_dir}/05_sunset_bay.png"
    elsif cap_frame == 11
      game.setup_capture_scene(5)
    elsif cap_frame == 12
      cap_path = "#{cap_dir}/06_harbor_twilight.png"
    end
  end

  game.update
  renderer.render(game, audio, capture_path: cap_path)
end
