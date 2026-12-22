# frozen_string_literal: true

# ==============================================================================
# JELLY SLICE — Soft-Body Puzzle
# ==============================================================================
# Pure Ruby XPBD Soft-Body Physics + Dynamic Zenoo::Mesh + Procedural SE
#
# 【操作方法】
#   - [←][→] / [A][D]   : 移動・横押し込み
#   - [↑][X][E] / [Z][Q]: 回転・ねじり
#   - [↓] / [S]         : ソフトドロップ
#   - [SPACE]           : ハードドロップ（上から叩きつけて隙間にねじ込む！）
#   - [C] / [SHIFT]     : ホールド
#   - [1][2][3]         : ゼリーの硬さ切替 (SOFT / JELLY / GUMMY)
#   - [R]               : リスタート
#   - [M]               : ミュート
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/sound_effect"
require "zenoo/ext/particle"

require_relative "jelly_slice/constants"
require_relative "jelly_slice/soft_body"
require_relative "jelly_slice/physics_world"
require_relative "jelly_slice/audio"
require_relative "jelly_slice/game"
require_relative "jelly_slice/renderer"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

audio    = JellySlice::SoundBank.new(muted: test_mode)
game     = JellySlice::GameState.new(audio)
renderer = JellySlice::Renderer.new

Window.loop(JellySlice::SCREEN_W, JellySlice::SCREEN_H, "JELLY SLICE — Soft-Body Puzzle", vsync: false) do
  game.update
  renderer.render(game)
end
