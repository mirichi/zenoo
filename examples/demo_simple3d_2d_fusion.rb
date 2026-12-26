# frozen_string_literal: true

require_relative "../lib/zenoo"
require "zenoo/ext/simple3d"

# ====================================================================
# Zenoo Simple3D デモ A: 2D ピクセル座標融合 3D (Camera.screen_2d)
# --------------------------------------------------------------------
# ・Camera.screen_2d により z = 0 平面が Zenoo の 2D 座標 (0..960, 0..600)
#   と 1 ピクセルのズレもなく完全一致 (Y 下向き / 右手系維持 / カリング正常)
# ・2D 背景グリッドや 2D 影・ガイド枠と、3D 回転キューブ＆表裏3Dカードを
#   同一座標系でシームレスに合成
#
# 操作方法:
#   - マウスホバー : カードが手前へポップアップ＆ 3D チルト
#   - 左クリック   : カードを 180° 裏返し
#   - [SPACE]      : 全カード一斉ウェーブめくり
#   - [G]          : z = 0 座標一致確認用 2D ガイド枠 ON/OFF
# ====================================================================

SCREEN_W = 960
SCREEN_H = 600
CARD_W = 152.0
CARD_H = 212.0

def build_card_back
  img = Image.new(CARD_W.to_i, CARD_H.to_i, filter: :linear)
  Image.render_to(img) do
    Window.clear([24, 30, 56, 255])
    Window.draw_rect(4, 4, CARD_W - 8, CARD_H - 8, radius: 12, color: [34, 46, 88, 255], border_width: 4, border_color: [232, 198, 108, 255])
    Window.draw_rect(14, 14, CARD_W - 28, CARD_H - 28, radius: 8, color: [42, 56, 106, 255], border_width: 2, border_color: [148, 178, 238, 200])
    Window.draw_circle(CARD_W * 0.5, CARD_H * 0.5, 44, color: [24, 34, 68, 255], border_width: 3, border_color: [242, 208, 114, 255])
    Window.draw_circle(CARD_W * 0.5, CARD_H * 0.5, 22, color: [76, 118, 214, 255], border_width: 2, border_color: [200, 232, 255, 255])
    Window.draw_text(CARD_W * 0.5, CARD_H * 0.5 - 10, "ZENOO", size: 20, color: [255, 240, 180, 255], align: :center)
    Window.draw_text(CARD_W * 0.5, 32, "SCREEN 2D + 3D", size: 11, color: [198, 216, 255, 220], align: :center)
    Window.draw_text(CARD_W * 0.5, CARD_H - 44, "CLICK TO FLIP", size: 11, color: [232, 204, 128, 220], align: :center)
  end
  img
end

def build_card_front(title, sub, main_col, accent_col)
  img = Image.new(CARD_W.to_i, CARD_H.to_i, filter: :linear)
  Image.render_to(img) do
    Window.clear([246, 248, 255, 255])
    Window.draw_rect(4, 4, CARD_W - 8, CARD_H - 8, radius: 12, color: main_col, border_width: 4, border_color: [255, 255, 255, 255])
    Window.draw_rect(12, 12, CARD_W - 24, 116, radius: 8, color: [22, 28, 44, 220], border_width: 2, border_color: accent_col)
    Window.draw_circle(CARD_W * 0.5, 70, 34, color: accent_col)
    Window.draw_circle(CARD_W * 0.5, 70, 20, color: [255, 255, 255, 220])
    Window.draw_rect(14, 138, CARD_W - 28, 56, radius: 6, color: [255, 255, 255, 215])
    Window.draw_text(CARD_W * 0.5, 146, title, size: 22, color: [22, 30, 48, 255], align: :center)
    Window.draw_text(CARD_W * 0.5, 173, sub, size: 12, color: [72, 86, 116, 255], align: :center)
  end
  img
end

cam = Simple3D::Camera.screen_2d(width: SCREEN_W, height: SCREEN_H, fov: 60.0)
card_mesh = Simple3D::Mesh3D.quad(CARD_W, CARD_H, anchor: :center, y_down: true)
cube_mesh = Simple3D::Mesh3D.box(46.0, 46.0, 46.0, color: :white)
back_tex = build_card_back

cards = [
  { x: 180.0, y: 365.0, face: false, ry: 0.0, target_ry: 0.0, rx: 0.0, z: 0.0, delay: 0,
    tex: build_card_front("FIRE",    "ATK 240  /  z=0", [214, 68, 58, 255],   [255, 186, 78, 255]) },
  { x: 380.0, y: 365.0, face: false, ry: 0.0, target_ry: 0.0, rx: 0.0, z: 0.0, delay: 0,
    tex: build_card_front("ICE",     "DEF 210  /  z=0", [58, 128, 224, 255],  [148, 232, 255, 255]) },
  { x: 580.0, y: 365.0, face: false, ry: 0.0, target_ry: 0.0, rx: 0.0, z: 0.0, delay: 0,
    tex: build_card_front("WIND",    "SPD 260  /  z=0", [52, 168, 114, 255],  [164, 255, 198, 255]) },
  { x: 780.0, y: 365.0, face: false, ry: 0.0, target_ry: 0.0, rx: 0.0, z: 0.0, delay: 0,
    tex: build_card_front("THUNDER", "MAG 290  /  z=0", [148, 84, 212, 255],  [255, 236, 98, 255]) }
]

cubes = [
  { x: 150.0, y: 150.0, color: [255, 120, 120], phase: 0.0 },
  { x: 315.0, y: 150.0, color: [108, 206, 255], phase: 0.9 },
  { x: 480.0, y: 150.0, color: [132, 240, 168], phase: 1.8 },
  { x: 645.0, y: 150.0, color: [255, 224, 112], phase: 2.7 },
  { x: 810.0, y: 150.0, color: [204, 148, 255], phase: 3.6 }
]

show_guide = true
wave_flip_target = true
frame = 0

Window.loop(SCREEN_W, SCREEN_H, "Zenoo Simple3D - Pattern A (2D Coord Fusion)") do
  frame += 1

  show_guide = !show_guide if Input.key_push?(:g)
  if Input.key_push?(:space)
    ci = 0
    while ci < cards.length
      cards[ci][:delay] = ci * 8
      cards[ci][:next_face] = wave_flip_target
      ci += 1
    end
    wave_flip_target = !wave_flip_target
  end

  mx = Input.mouse_x
  my = Input.mouse_y
  clicked = Input.mouse_push?(:left)

  # カード更新 (2D 矩形ヒット判定 → 3D 座標ポップアップ & 裏返し)
  ci = 0
  while ci < cards.length
    c = cards[ci]
    if c[:delay] > 0
      c[:delay] -= 1
      if c[:delay] == 0
        if c[:face] != c[:next_face]
          c[:face] = c[:next_face]
          c[:target_ry] += 180.0
        end
      end
    end

    hover = (mx >= c[:x] - CARD_W * 0.5 && mx <= c[:x] + CARD_W * 0.5 &&
             my >= c[:y] - CARD_H * 0.5 && my <= c[:y] + CARD_H * 0.5)

    if hover && clicked
      c[:face] = !c[:face]
      c[:target_ry] += 180.0
    end

    target_rx = hover ? ((my - c[:y]) / (CARD_H * 0.5)) * 18.0 : 0.0
    tilt_ry   = hover ? -((mx - c[:x]) / (CARD_W * 0.5)) * 20.0 : 0.0
    target_z  = hover ? -72.0 : 0.0

    # 裏返し中は少し手前へ浮かす
    flip_diff = (c[:target_ry] - c[:ry]).abs
    target_z -= [flip_diff * 0.7, 90.0].min

    c[:ry] += ((c[:target_ry] + tilt_ry) - c[:ry]) * 0.16
    c[:rx] += (target_rx - c[:rx]) * 0.18
    c[:z]  += (target_z - c[:z]) * 0.18
    ci += 1
  end

  # 1. 2D 背景グリッド (画面ピクセル座標)
  Window.clear([18, 22, 34, 255])
  gx = 0
  while gx <= SCREEN_W
    col = (gx % 160 == 0) ? [48, 62, 92, 255] : [28, 35, 52, 255]
    Window.draw_line(gx, 0, gx, SCREEN_H, width: 1, color: col, camera: false)
    gx += 40
  end
  gy = 0
  while gy <= SCREEN_H
    col = (gy % 160 == 0) ? [48, 62, 92, 255] : [28, 35, 52, 255]
    Window.draw_line(0, gy, SCREEN_W, gy, width: 1, color: col, camera: false)
    gy += 40
  end

  # タイトルヘッダー (2D)
  Window.draw_text(SCREEN_W * 0.5, 22, "PATTERN A : 2D PIXEL COORD FUSION (z=0 == 2D screen)", size: 22, color: [236, 244, 255, 255], align: :center, camera: false)
  Window.draw_text(SCREEN_W * 0.5, 52, "Hover: Pop & Tilt (z < 0)   Click: Flip 180°   SPACE: Wave Flip   G: 2D Guide Frame", size: 13, color: [152, 182, 224, 255], align: :center, camera: false)

  # カードの 2D 影 (位置は 3D カードと全く同じ (x, y) をそのまま使用)
  cards.each do |c|
    lift = -c[:z]
    sh_off = 6.0 + lift * 0.22
    Window.draw_rect(
      c[:x] - CARD_W * 0.5 + sh_off * 0.5,
      c[:y] - CARD_H * 0.5 + sh_off,
      CARD_W, CARD_H,
      radius: 12,
      color: [0, 0, 0, (125 - lift * 0.45).clamp(40, 125)],
      camera: false
    )
  end

  # 2. 3D 描画パス (Camera.screen_2d で 2D 座標をそのまま渡す!)
  Simple3D.render(
    cam,
    light_dir: [-0.25, 0.35, 0.9],
    light_color: [255, 252, 245],
    ambient: [135, 145, 165],
    cull: :back
  ) do |r|
    # 上部の 3D キューブ群 (2D の x=150..810, y=150 に配置、z 軸で奥/手前へ波打つ)
    cubes.each do |cb|
      cz = Math.sin(frame * 0.05 + cb[:phase]) * 110.0
      r.draw(
        cube_mesh,
        x: cb[:x], y: cb[:y], z: cz,
        rx: frame * 0.9 + cb[:phase] * 30.0,
        ry: frame * 1.3 + cb[:phase] * 25.0,
        color: cb[:color]
      )
    end

    # 表裏のある 3D カード (cull: :back で表面と裏面が自然に切り替わる)
    cards.each do |c|
      r.draw(card_mesh, x: c[:x], y: c[:y], z: c[:z], rx: c[:rx], ry: c[:ry], image: back_tex, unlit: true)
      r.draw(card_mesh, x: c[:x], y: c[:y], z: c[:z], rx: c[:rx], ry: c[:ry] + 180.0, image: c[:tex], unlit: true)
    end
  end

  # 3. 2D ガイド枠 (G キー): 3D カードの z = 0 位置が 2D 矩形と 1px ズレなしなことを可視化
  if show_guide
    cards.each do |c|
      Window.draw_rect(
        c[:x] - CARD_W * 0.5, c[:y] - CARD_H * 0.5,
        CARD_W, CARD_H,
        border_width: 1,
        border_color: [72, 255, 188, 175],
        camera: false
      )
      Window.draw_text(c[:x], c[:y] + CARD_H * 0.5 + 14, "(#{c[:x].to_i}, #{c[:y].to_i}, z=#{c[:z].round})", size: 12, color: [132, 248, 200, 230], align: :center, camera: false)
    end

    cubes.each do |cb|
      Window.draw_circle(cb[:x], cb[:y], 3, color: [255, 220, 96, 200], camera: false)
      Window.draw_text(cb[:x], cb[:y] + 44, "(#{cb[:x].to_i}, #{cb[:y].to_i})", size: 11, color: [216, 228, 255, 180], align: :center, camera: false)
    end
  end

  Window.draw_rect(14, SCREEN_H - 36, 360, 24, radius: 5, color: [14, 18, 30, 195], camera: false)
  Window.draw_text(24, SCREEN_H - 30, "2D Guide: #{show_guide ? 'ON' : 'OFF'} (G)   Up=(0,-1,0)   +Z=Far / -Z=Near", size: 12, color: [198, 222, 255, 255], camera: false)
end
