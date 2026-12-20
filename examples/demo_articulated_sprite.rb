# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ext/bone'
require 'zenoo/ext/penetration'

# ==============================================================================
# Zenoo - 多関節スプライト (Bone 階層 & Sprite 同期・コライダー判定) デモ
#
# 特徴:
#   1. 階層化された Bone 構造:
#      Body (胴体)
#      ├── Head (頭部)
#      ├── Left Arm (肩 -> 肘 -> シールド[Circleコライダー])
#      ├── Right Arm (肩 -> 肘 -> 大剣[Rectコライダー])
#      └── Legs (左右の太もも -> 膝)
#   2. 親の移動・回転・拡縮が Bone 階層経由ですべての関節と武器・防具の Sprite / コライダーへ完全同期
#   3. 各関節はアンカー・ピボット基準で自然に回転 (肘を曲げる、剣を振るなど)
#
# 操作方法:
#   - マウス移動: 胴体 (Body) の移動
#   - [Q] / [E] キー または [A] / [D]: 胴体の全体回転
#   - [W] / [S] キー: 全体の拡大 / 縮小
#   - マウスクリック / [SPACE]: 剣を素早くスイング攻撃！
#   - [C] キー: コライダー枠線の表示 / 非表示
# ==============================================================================

# ----------------------------------------------------
# 各関節パーツ画像の自立生成 (Image.render_to)
# ----------------------------------------------------
def create_body_image
  img = Image.new(64, 80)
  Image.render_to(img) do
    Window.clear([0, 0, 0, 0])
    # 胴体アーマー (サイバーネイビー & ゴールドフレーム)
    Window.draw_rect(6, 6, 52, 68, radius: 12, color: [38, 52, 85, 255], border_width: 2, border_color: [0, 220, 255, 255])
    # コアクリスタル
    Window.draw_circle(32, 40, 10, color: [0, 240, 255, 255], shadow_blur: 8, shadow_color: [0, 200, 255, 180])
    Window.draw_circle(32, 40, 5, color: :white)
  end
  img
end

def create_head_image
  img = Image.new(40, 40)
  Image.render_to(img) do
    Window.clear([0, 0, 0, 0])
    # ヘルメット
    Window.draw_circle(20, 20, 16, color: [48, 64, 105, 255], border_width: 2, border_color: [0, 220, 255, 255])
    # バイザー
    Window.draw_rect(10, 16, 20, 7, radius: 3, color: [0, 255, 200, 255], shadow_blur: 5, shadow_color: [0, 255, 200, 150])
  end
  img
end

def create_limb_image(w, h, color)
  img = Image.new(w, h)
  Image.render_to(img) do
    Window.clear([0, 0, 0, 0])
    # 関節カプセル
    Window.draw_rect(2, 2, w - 4, h - 4, radius: [w, h].min * 0.45, color: color, border_width: 1.5, border_color: [180, 210, 240, 200])
    # 回転軸マーカー (関節ピボット位置の目印)
    Window.draw_circle(w * 0.5, [w, h].min * 0.5, 3, color: [0, 220, 255, 255])
  end
  img
end

def create_sword_image
  img = Image.new(24, 110)
  Image.render_to(img) do
    Window.clear([0, 0, 0, 0])
    # 刀身 (光るビームブレード)
    Window.draw_rect(7, 4, 10, 84, radius: 4, color: [255, 70, 130, 255], border_width: 1.5, border_color: :white, shadow_blur: 10, shadow_color: [255, 50, 120, 200])
    # 鍔 (ツバ)
    Window.draw_rect(2, 86, 20, 6, radius: 2, color: [240, 200, 70, 255])
    # 柄 (グリップ)
    Window.draw_rect(9, 92, 6, 16, radius: 2, color: [70, 75, 90, 255])
  end
  img
end

def create_shield_image
  img = Image.new(56, 56)
  Image.render_to(img) do
    Window.clear([0, 0, 0, 0])
    # エナジーシールド
    Window.draw_circle(28, 28, 24, color: [0, 180, 255, 120], border_width: 2.5, border_color: [100, 240, 255, 255], shadow_blur: 8, shadow_color: [0, 180, 255, 180])
    Window.draw_circle(28, 28, 12, color: [0, 240, 255, 180])
  end
  img
end

def create_target_image
  img = Image.new(48, 48)
  Image.render_to(img) do
    Window.clear([0, 0, 0, 0])
    # 浮遊ターゲット (オーブ)
    Window.draw_circle(24, 24, 20, color: [255, 160, 40, 230], border_width: 2, border_color: :white, shadow_blur: 6, shadow_color: [255, 140, 20, 180])
    Window.draw_circle(18, 18, 5, color: :white)
  end
  img
end

# ----------------------------------------------------
# 多関節キャラクターの構築
# ----------------------------------------------------
@body_img      = create_body_image
@head_img      = create_head_image
@upper_arm_img = create_limb_image(16, 46, [60, 80, 120, 255])
@forearm_img   = create_limb_image(14, 42, [80, 105, 150, 255])
@thigh_img     = create_limb_image(18, 50, [50, 65, 100, 255])
@shin_img      = create_limb_image(16, 48, [70, 90, 135, 255])
@sword_img     = create_sword_image
@shield_img    = create_shield_image
@target_img    = create_target_image

# 1. 胴体 (ルートボーン & スプライト)
@body_bone = Bone.new(640, 380, name: :body)
@body      = Sprite.new(640, 380, @body_img, anchor: :center, pivot: :center, z: 0)

# 2. 頭部 (胴体の上端に接続)
@head_bone = Bone.new(0, -38, parent: @body_bone, name: :head)
@head      = Sprite.new(0, 0, @head_img, anchor: :bottom_center, pivot: :bottom_center, z: 1)

# 3. 左腕 (シールド装備腕)
# 肩関節: 胴体左肩(-22, -18)
@arm_l1_bone = Bone.new(-22, -18, parent: @body_bone, name: :arm_l1)
@arm_l1      = Sprite.new(0, 0, @upper_arm_img, anchor: :top_center, pivot: :top_center, z: 2)
# 肘関節: 上腕先端(0, 38)
@arm_l2_bone = Bone.new(0, 38, parent: @arm_l1_bone, name: :arm_l2)
@arm_l2      = Sprite.new(0, 0, @forearm_img, anchor: :top_center, pivot: :top_center, z: 4)
# シールド: 前腕下部(0, 36)
@shield_bone = Bone.new(0, 36, parent: @arm_l2_bone, name: :shield)
@shield      = Sprite.new(0, 0, @shield_img, anchor: :center, pivot: :center, z: 7)
@shield.set_collider(:circle, radius: 24)

# 4. 右腕 (大剣装備腕)
# 肩関節: 胴体右肩(22, -18)
@arm_r1_bone = Bone.new(22, -18, parent: @body_bone, name: :arm_r1)
@arm_r1      = Sprite.new(0, 0, @upper_arm_img, anchor: :top_center, pivot: :top_center, z: 2)
# 肘関節: 上腕先端(0, 38)
@arm_r2_bone = Bone.new(0, 38, parent: @arm_r1_bone, name: :arm_r2)
@arm_r2      = Sprite.new(0, 0, @forearm_img, anchor: :top_center, pivot: :top_center, z: 4)
# 刀剣: 前腕手首(0, 36) に柄の部分(anchor: [0.5, 0.9])で配置
@sword_bone = Bone.new(0, 36, parent: @arm_r2_bone, name: :sword)
@sword      = Sprite.new(0, 0, @sword_img, anchor: [0.5, 0.9], pivot: [0.5, 0.9], z: 7)
# 刀身部分に矩形コライダーを設定 (オフセットで刀身の重心に配置)
@sword.set_collider(:rect, width: 14, height: 86, offset_y: -42)

# 5. 脚部 (左右: 胴体の奥に描画)
@leg_l1_bone = Bone.new(-16, 32, parent: @body_bone, name: :leg_l1)
@leg_l1      = Sprite.new(0, 0, @thigh_img, anchor: :top_center, pivot: :top_center, z: -1)
@leg_l2_bone = Bone.new(0, 42, parent: @leg_l1_bone, name: :leg_l2)
@leg_l2      = Sprite.new(0, 0, @shin_img, anchor: :top_center, pivot: :top_center, z: -2)

@leg_r1_bone = Bone.new(16, 32, parent: @body_bone, name: :leg_r1)
@leg_r1      = Sprite.new(0, 0, @thigh_img, anchor: :top_center, pivot: :top_center, z: -1)
@leg_r2_bone = Bone.new(0, 42, parent: @leg_r1_bone, name: :leg_r2)
@leg_r2      = Sprite.new(0, 0, @shin_img, anchor: :top_center, pivot: :top_center, z: -2)

# 全パーツの一括描画用配列
@parts = [@leg_l2, @leg_l1, @leg_r2, @leg_r1, @body, @head, @arm_l1, @arm_l2, @arm_r1, @arm_r2, @shield, @sword]
@bone_bindings = [
  [@body_bone,   @body],
  [@head_bone,   @head],
  [@arm_l1_bone, @arm_l1],
  [@arm_l2_bone, @arm_l2],
  [@shield_bone, @shield],
  [@arm_r1_bone, @arm_r1],
  [@arm_r2_bone, @arm_r2],
  [@sword_bone,  @sword],
  [@leg_l1_bone, @leg_l1],
  [@leg_l2_bone, @leg_l2],
  [@leg_r1_bone, @leg_r1],
  [@leg_r2_bone, @leg_r2]
]

# 浮遊ターゲット群
@targets = []
reset_targets = lambda do
  @targets.clear
  8.times do |i|
    ang = i * (Math::PI * 2.0 / 8.0)
    dist = rand(220..320)
    tx = 640 + Math.cos(ang) * dist
    ty = 360 + Math.sin(ang) * dist
    t = Sprite.new(tx, ty, @target_img, anchor: :center, pivot: :center)
    t.set_collider(:circle, radius: 20)
    @targets << t
  end
end
reset_targets.call

@show_colliders = true
@sword_swing = 0.0
@time = 0.0

# ==============================================================================
# メインゲームループ
# ==============================================================================
Window.loop(1280, 720, "Zenoo - Articulated Sprite & Hierarchical Collision Demo") do
  @time += 0.035

  # 入力処理
  mx = Input.mouse_x
  my = Input.mouse_y

  # 胴体位置をマウスへスムーズに追従
  @body_bone.x += (mx - @body_bone.x) * 0.08
  @body_bone.y += (my - @body_bone.y) * 0.08

  # [Q] / [E] または [A] / [D] でキャラクター全体の自転
  @body_bone.angle += 2.5 if Input.key_pressed?(:e) || Input.key_pressed?(:d)
  @body_bone.angle -= 2.5 if Input.key_pressed?(:q) || Input.key_pressed?(:a)

  # [W] / [S] でキャラクター全体のスケール変更 (すべての関節が正しく拡大縮小)
  @body_bone.scale_x = [@body_bone.scale_x + 0.02, 2.5].min if Input.key_pressed?(:w)
  @body_bone.scale_x = [@body_bone.scale_x - 0.02, 0.5].max if Input.key_pressed?(:s)
  @body_bone.scale_y = @body_bone.scale_x

  # 剣のスイング攻撃 (クリック / SPACE)
  if Input.mouse_push?(:left) || Input.key_push?(:space)
    @sword_swing = 1.0
  end

  if @sword_swing > 0.0
    @sword_swing = [@sword_swing - 0.06, 0.0].max
    swing_ratio = Math.sin(@sword_swing * Math::PI)
    # 斬撃モーション: 肩と肘と手首が連動して大きく前方に一閃！
    @arm_r1_bone.angle = -40.0 + swing_ratio * 110.0
    @arm_r2_bone.angle = 20.0 + swing_ratio * 50.0
    @sword_bone.angle  = -20.0 + swing_ratio * 70.0
  else
    # 通常のアイドルモーション (呼吸・構えの揺れ)
    idle_wave = Math.sin(@time * 2.0)
    @arm_r1_bone.angle = -25.0 + idle_wave * 8.0
    @arm_r2_bone.angle = 45.0  + idle_wave * 12.0
    @sword_bone.angle  = 15.0  + idle_wave * 5.0
  end

  # 左腕 (シールド側): ゆらゆらと防御姿勢を維持
  shield_wave = Math.cos(@time * 2.0)
  @arm_l1_bone.angle = 30.0 + shield_wave * 6.0
  @arm_l2_bone.angle = -35.0 - shield_wave * 8.0
  @shield_bone.angle = -shield_wave * 15.0

  # 頭部: わずかに上下に頷く
  @head_bone.angle = Math.sin(@time * 1.5) * 4.0

  # 脚部: 待機歩行ステップ (左右交互)
  walk_l = Math.sin(@time * 3.0)
  walk_r = Math.sin(@time * 3.0 + Math::PI)
  @leg_l1_bone.angle = walk_l * 12.0
  @leg_l2_bone.angle = [walk_l * 15.0, 0.0].max # 膝は後ろ向きにのみ曲がる
  @leg_r1_bone.angle = walk_r * 12.0
  @leg_r2_bone.angle = [walk_r * 15.0, 0.0].max

  # Bone 階層のワールド姿勢を各パーツの Sprite へ同期
  @bone_bindings.each do |bone, sprite|
    bone.apply_to(sprite)
  end

  # コライダー表示切り替え & ターゲット再配置
  @show_colliders = !@show_colliders if Input.key_push?(:c)
  reset_targets.call if Input.key_push?(:r)

  # ターゲットの浮遊アニメーション
  @targets.each_with_index do |t, i|
    t.y += Math.sin(@time * 2.5 + i) * 0.4
    t.angle += 0.5
  end

  # 衝突判定 (同期済みの各パーツ Sprite コライダーとターゲットを直接判定)
  sword_hit_count = 0
  shield_hit_count = 0

  @targets.each do |target|
    if @sword.collide?(target)
      # 剣で斬撃中: 赤く激しく発光 & 弾き飛ばし
      target.color = [255, 60, 80, 255]
      sword_hit_count += 1
      target.push_out_of(@sword)
    elsif @shield.collide?(target)
      # シールドで防御中: シアンに発光
      target.color = [0, 240, 255, 255]
      shield_hit_count += 1
      target.push_out_of(@shield)
    else
      target.color = :white
    end
  end

  # 描画処理
  Window.clear([16, 20, 32, 255])

  # 背景グリッド
  (0..1280).step(80) { |gx| Window.draw_line(gx, 0, gx, 720, color: [24, 32, 50, 255], width: 1.0) }
  (0..720).step(80)  { |gy| Window.draw_line(0, gy, 1280, gy, color: [24, 32, 50, 255], width: 1.0) }

  # ターゲットスプライト描画
  Sprite.draw(@targets)

  # 多関節キャラの描画 (全パーツを一括描画)
  Sprite.draw(@parts)

  # コライダー幾何形状の可視化デバッグ描画 (トグル [C])
  if @show_colliders
    Sprite.draw_colliders(@targets, color: [255, 160, 40, 30], border_color: [255, 180, 50, 200])
    @sword.draw_collider(color: [255, 50, 100, 40], border_color: [255, 80, 140, 240])
    @shield.draw_collider(color: [0, 200, 255, 40], border_color: [0, 240, 255, 240])
  end

  # UI / ガイド表示
  Window.draw_text(24, 20, "Zenoo 2D Articulated Sprite & Bone Hierarchy", font: Font.mplus, size: 26, color: :white)
  Window.draw_text(24, 56, "Sword Hits: #{sword_hit_count}  |  Shield Blocks: #{shield_hit_count}", font: Font.sinclair, size: 16, color: (sword_hit_count > 0 ? [255, 90, 120, 255] : [100, 240, 180, 255]))
  Window.draw_text(24, 80, "Scale: #{@body_bone.scale_x.round(2)}x | Angle: #{@body_bone.angle.round(1)} deg | Colliders: #{@show_colliders ? 'ON' : 'OFF'}", font: Font.sinclair, size: 14, color: [170, 185, 210, 255])
  Window.draw_text(24, 656, "Controls: Mouse Move | Click / [SPACE]: Sword Slash | [R]: Reset Targets", font: Font.sinclair, size: 14, color: [130, 145, 170, 255])
  Window.draw_text(24, 680, "[Q][E] / [A][D]: Rotate Body | [W][S]: Scale Body | [C]: Toggle Colliders", font: Font.sinclair, size: 14, color: [130, 145, 170, 255])
end
