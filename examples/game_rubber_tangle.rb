# frozen_string_literal: true

# ==============================================================================
# RUBBER TANGLE — 3D Rope Untangle Puzzle
# ==============================================================================
# Pure Ruby 3D XPBD Rope & Capsule Collision Physics + Glossy 2.5D Tube Renderer
#
# 【操作方法】
#   - マウスドラッグ / タッチドラッグ : 下側のピンを持ち上げて空きソケット穴へ移動
#   - [SPACE] / [ENTER]             : クリア時に次のステージへ進む
#   - [R]                           : 現在のステージを最初の絡まりからやり直す
#   - [N]                           : 同じステージ設定で別の絡まりを新生成
#   - [ [ ] / [ ] ] (PageUp/Down)   : ステージ切り替え
#   - [M]                           : サウンド ON / OFF
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/sound_effect"
require "zenoo/ext/particle"

require_relative "rubber_tangle/constants"
require_relative "rubber_tangle/rope"
require_relative "rubber_tangle/physics_world"
require_relative "rubber_tangle/audio"
require_relative "rubber_tangle/game"
require_relative "rubber_tangle/renderer"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

audio    = RubberTangle::SoundBank.new(muted: test_mode)
game     = RubberTangle::GameState.new(audio)
renderer = RubberTangle::Renderer.new

Window.loop(RubberTangle::SCREEN_W, RubberTangle::SCREEN_H, "RUBBER TANGLE — 3D Rope Untangle Puzzle", msaa: 4) do
  game.update
  renderer.render(game)
end
