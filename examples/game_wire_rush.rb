# frozen_string_literal: true

# ==============================================================================
# WIRE RUSH — Zenoo Showcase (One-Finger Wire Action)
# ==============================================================================
# FBO Bloom＆空間歪みポストプロセス × GPU Instancing 4,096破片物理
# × 2D Bone IK サイバーランナー × YM2151 FM シンセ BGM
#
# 【操作方法】
#   - 画面長押し / 左クリック長押し / [SPACE] : ワイヤー接続・スイング
#   - 離す                                    : ワイヤー解放・加速（壁を粉砕！）
#   - [M]                                     : BGM / SE ミュート切替
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/ribbon"
require "zenoo/ext/particle"
require "zenoo/ext/sound_effect"
require "zenoo/ext/synth"
require "zenoo/ext/bone"
require "zenoo/ext/instance_buffer"

require_relative "wire_rush/constants"
require_relative "wire_rush/shaders"
require_relative "wire_rush/audio"
require_relative "wire_rush/debris_gpu"
require_relative "wire_rush/runner_rig"
require_relative "wire_rush/game"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?
# シングルスレッド Wasm (GitHub Pages 等) でのリアルタイム FM BGM 音飛び対策
Audio.buffer_frames = 4096
sound_bank = WireRush::SoundBank.new(muted: test_mode)
game = WireRush::Game.new(sound_bank)

Window.loop(WireRush::SCREEN_W, WireRush::SCREEN_H, "WIRE RUSH — Zenoo Showcase", vsync: false) do
  game.update
  game.draw
end
