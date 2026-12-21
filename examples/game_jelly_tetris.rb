# frozen_string_literal: true

# ==============================================================================
# JELLY TETRIS — Soft-Body Tetris Prototype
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

require_relative "jelly_tetris/constants"
require_relative "jelly_tetris/soft_body"
require_relative "jelly_tetris/physics_world"
require_relative "jelly_tetris/audio"
require_relative "jelly_tetris/game"
require_relative "jelly_tetris/renderer"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

audio    = JellyTetris::SoundBank.new(muted: test_mode)
game     = JellyTetris::GameState.new(audio)
renderer = JellyTetris::Renderer.new

Window.loop(JellyTetris::SCREEN_W, JellyTetris::SCREEN_H, "JELLY TETRIS — Soft-Body Puzzle", vsync: false) do
  game.update
  renderer.render(game)
end
