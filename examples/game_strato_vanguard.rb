# frozen_string_literal: true

# ==============================================================================
# STRATO VANGUARD — High-Speed 3D Surface Rail Shooter
# ==============================================================================
# Star Fox (3D Ship, Dual Reticle, Barrel Roll, Comms)
#   × Space Harrier & After Burner (Hyper-Speed Terrain, Rolling Horizon,
#     Multi-Lock Homing Missiles, Afterburner Radial Blur)
#
# 【操作方法】
#   - WASD / 矢印 / スティック : 自機移動
#   - SPACE / Z / 左クリック   : ツインレーザー (長押しで最大4体ロックオン→離してミサイル)
#   - C / Q / E / 右クリック   : バレルロール (敵弾リフレクト)
#   - SHIFT / X                : アフターバーナー加速
#   - V / CTRL                 : エアブレーキ
#   - K                        : カメラ地平線ロール ON/OFF
#   - M                        : ミュート切替
#   - R                        : リトライ
# ==============================================================================

require_relative "../lib/zenoo"
require "zenoo/ext/simple3d"
require "zenoo/ext/synth"
require "zenoo/ext/sound_effect"
require "zenoo/ext/virtual_pad"

require_relative "strato_vanguard/constants"
require_relative "strato_vanguard/shaders"
require_relative "strato_vanguard/meshes"
require_relative "strato_vanguard/audio"
require_relative "strato_vanguard/game"
require_relative "strato_vanguard/renderer"

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?

# バーチャルパッド用アクション定義 (タッチ操作時に自動表示)
Zenoo::Input.define_action(:fire,  keys: %i[space z], gamepad: :a)
Zenoo::Input.define_action(:boost, keys: %i[shift x], gamepad: :r1)
Zenoo::Input.define_action(:roll,  keys: %i[c q e],   gamepad: :b)

pad = Zenoo::VirtualPad.new(preset_name: :strato_vanguard)
pad.add_stick(zone: :left_half, target: :move, radius: 0.125, knob_radius: 0.055, deadzone: 0.017, follow: true, relative: true)
pad.add_button(
  :fire,
  x: -0.105, y: -0.18, radius: 0.088, hit_radius: 0.16,
  label: "FIRE", font_size: 0.028, relative: true,
  color: [40, 175, 230, 95], active_color: [80, 230, 255, 210]
)
pad.add_button(
  :boost,
  x: -0.235, y: -0.15, radius: 0.072, hit_radius: 0.14,
  label: "BOOST", font_size: 0.022, relative: true,
  color: [240, 165, 42, 95], active_color: [255, 215, 84, 210]
)
pad.add_button(
  :roll,
  x: -0.155, y: -0.35, radius: 0.058, hit_radius: 0.11,
  label: "ROLL", font_size: 0.020, relative: true,
  color: [82, 220, 168, 95], active_color: [120, 255, 200, 210]
)
Zenoo::Input.virtual_pad = pad

Zenoo::Audio.buffer_frames = 4096

shaders  = StratoVanguard::ShaderBank.new
meshes   = StratoVanguard::MeshBank.new
audio    = StratoVanguard::AudioBank.new(silent: test_mode)
game     = StratoVanguard::GameState.new(audio)
renderer = StratoVanguard::Renderer.new(shaders, meshes)

audio.play_bgm unless test_mode

Zenoo::Window.loop(StratoVanguard::SCREEN_W, StratoVanguard::SCREEN_H, "STRATO VANGUARD — 3D High-Speed Rail Shooter", vsync: false) do
  game.update
  renderer.render(game)
end
