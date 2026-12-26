# frozen_string_literal: true

require_relative "../lib/zenoo"
require "zenoo/ext/simple3d"

# ====================================================================
# Zenoo Simple3D デモ B: RO 風 2.5D プロンテラ風ローポリ広場
# --------------------------------------------------------------------
# ・3D 地形 (石畳 wrap: :repeat + 噴水 + 石柱 + 街灯 + 城門 + 木々 + フォグ)
# ・2D ドット絵ビルボード (Y 軸回転 billboad: :cylindrical + alpha_cutoff)
# ・カメラ相対角で 4 方向 (正面 / 左 / 背面 / 右) スプライト自動切替
# ・地面クリック移動 (Camera#screen_to_plane_y) & スライム攻撃
# ・Camera#project で頭上に 2D 名前 / HP バー / ダメージ数字 / 吹き出し
#
# 操作方法:
#   - 左クリック        : 地面へ移動 / スライム付近で攻撃
#   - [SPACE]           : 近くのスライムへ攻撃
#   - 右ドラッグ / Q,E / 左右キー : カメラ水平回転
#   - ホイール / W,S / 上下キー   : ズーム
#   - [R]               : カメラリセット
# ====================================================================

SCREEN_W = 960
SCREEN_H = 600
ARENA_LIMIT = 17.5

# --------------------------------------------------------------------
# プロシージャル・テクスチャ生成 (石畳 / プレイヤー / スライム / 影)
# --------------------------------------------------------------------
def build_cobble_texture
  img = Image.new(64, 64, wrap: :repeat, filter: :nearest)
  Image.render_to(img) do
    Window.clear([178, 170, 152, 255])
    # 十字目地 & 石タイル明暗バリエーション
    tiles = [
      [1, 1, 30, 14, [196, 188, 170, 255]],
      [33, 1, 30, 14, [186, 178, 160, 255]],
      [1, 17, 14, 14, [188, 180, 162, 255]],
      [17, 17, 30, 14, [202, 194, 176, 255]],
      [49, 17, 14, 14, [190, 182, 164, 255]],
      [1, 33, 30, 14, [192, 184, 166, 255]],
      [33, 33, 30, 14, [200, 192, 174, 255]],
      [1, 49, 14, 14, [182, 174, 156, 255]],
      [17, 49, 30, 14, [194, 186, 168, 255]],
      [49, 49, 14, 14, [184, 176, 158, 255]]
    ]
    tiles.each do |t|
      Window.draw_rect(t[0], t[1], t[2], t[3], color: t[4])
      Window.draw_line(t[0], t[1], t[0] + t[2] - 1, t[1], width: 1, color: [216, 209, 193, 255])
    end
    # わずかな苔・汚れドット
    Window.draw_rect(14, 14, 3, 2, color: [132, 152, 118, 255])
    Window.draw_rect(46, 46, 3, 2, color: [136, 156, 122, 255])
    Window.draw_rect(28, 30, 2, 2, color: [152, 144, 128, 255])
  end
  img
end

def build_shadow_texture
  img = Image.new(32, 32, filter: :linear)
  Image.render_to(img) do
    Window.clear([0, 0, 0, 0])
    Window.draw_circle(16, 16, 13, color: [18, 22, 32, 125])
    Window.draw_circle(16, 16, 9, color: [12, 16, 24, 140])
  end
  img
end

# 4方向 (0: 正面, 1: 左向き, 2: 背面, 3: 右向き) × 3状態 (0: 立ち, 1: 歩1, 2: 歩2)
# 1キャラ 16x24 px のスプライトシート (48x96 px) を生成して slice_tiles(3, 4) で返す
def build_player_sheet
  cw = 16
  ch = 24
  sheet = Image.new(cw * 3, ch * 4, filter: :nearest)
  sheet.clear(:clear)

  plot = lambda do |ox, oy, x, y, col|
    return if x < 0 || x >= cw || y < 0 || y >= ch
    sheet.set_pixel(ox + x, oy + y, col)
  end

  fill = lambda do |ox, oy, x, y, w, h, col|
    dy = 0
    while dy < h
      dx = 0
      while dx < w
        plot.call(ox, oy, x + dx, y + dy, col)
        dx += 1
      end
      dy += 1
    end
  end

  outline  = [32, 24, 42, 255]
  hair     = [66, 118, 212, 255]
  hair_hi  = [124, 174, 248, 255]
  skin     = [252, 218, 186, 255]
  eye_col  = [34, 40, 72, 255]
  tunic    = [236, 242, 250, 255]
  cape     = [212, 62, 72, 255]
  cape_dk  = [154, 38, 48, 255]
  armor    = [118, 148, 198, 255]
  gold     = [246, 206, 84, 255]
  boot     = [102, 68, 48, 255]
  blade    = [224, 240, 255, 255]

  dir = 0
  while dir < 4
    step = 0
    while step < 3
      ox = step * cw
      oy = dir * ch
      bob = (step == 0) ? 0 : -1
      leg_l = (step == 1) ? -1 : ((step == 2) ? 1 : 0)
      leg_r = -leg_l

      # 足・ブーツ
      fill.call(ox, oy, 5, 19 + bob + (leg_l > 0 ? 1 : 0), 3, 4, outline)
      fill.call(ox, oy, 5, 20 + bob + (leg_l > 0 ? 1 : 0), 2, 2, boot)
      fill.call(ox, oy, 9, 19 + bob + (leg_r > 0 ? 1 : 0), 3, 4, outline)
      fill.call(ox, oy, 9, 20 + bob + (leg_r > 0 ? 1 : 0), 2, 2, boot)

      # マント・胴体アウトライン
      fill.call(ox, oy, 3, 11 + bob, 10, 9, outline)
      if dir == 2
        # 背面：赤いマントが大きく見える
        fill.call(ox, oy, 4, 12 + bob, 8, 7, cape)
        fill.call(ox, oy, 4, 17 + bob, 8, 2, cape_dk)
        fill.call(ox, oy, 7, 12 + bob, 2, 2, gold)
      else
        fill.call(ox, oy, 4, 12 + bob, 8, 6, tunic)
        fill.call(ox, oy, 4, 12 + bob, 8, 2, armor)
        fill.call(ox, oy, 4, 16 + bob, 8, 1, gold)
        fill.call(ox, oy, 5, 17 + bob, 6, 2, cape)
      end

      # 剣 (横持ちアクセント)
      if dir == 0
        fill.call(ox, oy, 13, 10 + bob, 2, 8, blade)
        fill.call(ox, oy, 12, 14 + bob, 4, 1, gold)
      elsif dir == 1
        fill.call(ox, oy, 1, 11 + bob, 2, 7, blade)
        fill.call(ox, oy, 1, 15 + bob, 3, 1, gold)
      elsif dir == 3
        fill.call(ox, oy, 13, 11 + bob, 2, 7, blade)
        fill.call(ox, oy, 12, 15 + bob, 3, 1, gold)
      else
        fill.call(ox, oy, 1, 10 + bob, 2, 8, blade)
        fill.call(ox, oy, 1, 14 + bob, 4, 1, gold)
      end

      # 頭部アウトライン
      fill.call(ox, oy, 3, 2 + bob, 10, 10, outline)
      fill.call(ox, oy, 4, 3 + bob, 8, 8, hair)
      fill.call(ox, oy, 5, 3 + bob, 6, 2, hair_hi)
      # ヘッドバンド
      fill.call(ox, oy, 4, 6 + bob, 8, 1, gold)

      if dir == 0
        # 正面
        fill.call(ox, oy, 4, 7 + bob, 8, 4, skin)
        plot.call(ox, oy, 6, 8 + bob, eye_col)
        plot.call(ox, oy, 6, 9 + bob, eye_col)
        plot.call(ox, oy, 10, 8 + bob, eye_col)
        plot.call(ox, oy, 10, 9 + bob, eye_col)
      elsif dir == 1
        # 左向き
        fill.call(ox, oy, 4, 7 + bob, 4, 4, skin)
        plot.call(ox, oy, 5, 8 + bob, eye_col)
        plot.call(ox, oy, 5, 9 + bob, eye_col)
      elsif dir == 3
        # 右向き
        fill.call(ox, oy, 8, 7 + bob, 4, 4, skin)
        plot.call(ox, oy, 10, 8 + bob, eye_col)
        plot.call(ox, oy, 10, 9 + bob, eye_col)
      end

      step += 1
    end
    dir += 1
  end

  sheet.sync
  sheet.slice_tiles(3, 4)
end

# ポリン風スライム 16x16 x 2フレーム (通常 / ぷにっと潰れ)
def build_slime_frames(main_col, dark_col, hi_col)
  sheet = Image.new(32, 16, filter: :nearest)
  sheet.clear(:clear)

  plot = lambda do |ox, x, y, col|
    return if x < 0 || x >= 16 || y < 0 || y >= 16
    sheet.set_pixel(ox + x, y, col)
  end

  outline = [52, 28, 48, 255]
  eye = [36, 26, 44, 255]

  2.times do |fi|
    ox = fi * 16
    squish = (fi == 1) ? 1 : 0
    cy = 9.0 + squish * 1.2
    rx = 6.0 + squish * 1.0
    ry = 5.0 - squish * 0.8

    y = 0
    while y < 16
      x = 0
      while x < 16
        dx = (x - 7.5) / rx
        dy = (y - cy) / ry
        d2 = dx * dx + dy * dy
        if y <= 14 && d2 <= 1.0
          if d2 >= 0.72 || y == 14
            plot.call(ox, x, y, outline)
          elsif y > 11
            plot.call(ox, x, y, dark_col)
          elsif dx < -0.15 && dy < -0.2
            plot.call(ox, x, y, hi_col)
          else
            plot.call(ox, x, y, main_col)
          end
        end
        x += 1
      end
      y += 1
    end

    # くりくり目
    plot.call(ox, 5, 9 + squish, eye)
    plot.call(ox, 10, 9 + squish, eye)
    plot.call(ox, 6, 7 + squish, [255, 255, 255, 255])
  end

  sheet.sync
  sheet.slice_tiles(2, 1)
end

# --------------------------------------------------------------------
# ワールド構築
# --------------------------------------------------------------------
cobble_tex = build_cobble_texture
shadow_tex = build_shadow_texture
player_tiles = build_player_sheet
slime_sets = [
  build_slime_frames([255, 148, 178, 255], [220, 92, 132, 255], [255, 212, 226, 255]), # ピンク
  build_slime_frames([128, 216, 255, 255], [72, 162, 224, 255], [214, 246, 255, 255]),  # 水色
  build_slime_frames([255, 222, 108, 255], [224, 170, 62, 255], [255, 248, 198, 255])   # イエロー
]

ground_mesh   = Simple3D::Mesh3D.plane(46.0, 46.0, cols: 6, rows: 6, uv_scale: 15.0, image: cobble_tex)
outer_grass   = Simple3D::Mesh3D.plane(120.0, 120.0, cols: 1, rows: 1, color: [104, 152, 92])
fount_base    = Simple3D::Mesh3D.cylinder(3.4, 0.7, slices: 16, radius_top: 3.2, color: [220, 216, 206])
fount_water   = Simple3D::Mesh3D.cylinder(2.75, 0.14, slices: 16, color: [72, 178, 238], image: nil)
fount_pillar  = Simple3D::Mesh3D.cylinder(0.6, 2.2, slices: 12, radius_top: 0.42, color: [232, 228, 220])
fount_bowl    = Simple3D::Mesh3D.cylinder(1.4, 0.35, slices: 12, radius_top: 1.65, color: [226, 222, 214])
fount_jet     = Simple3D::Mesh3D.cylinder(0.18, 1.3, slices: 8, radius_top: 0.32, color: [170, 232, 255])
droplet_mesh  = Simple3D::Mesh3D.sphere(0.16, slices: 6, stacks: 5, color: [195, 240, 255])

pillar_mesh   = Simple3D::Mesh3D.box(1.1, 4.4, 1.1, color: [226, 218, 202])
pillar_cap    = Simple3D::Mesh3D.box(1.45, 0.4, 1.45, color: [204, 194, 176])
lamp_pole     = Simple3D::Mesh3D.cylinder(0.12, 3.2, slices: 8, color: [68, 72, 86])
lamp_orb      = Simple3D::Mesh3D.sphere(0.32, slices: 8, stacks: 6, color: [255, 232, 140])

gate_tower    = Simple3D::Mesh3D.box(3.4, 8.2, 3.2, color: [218, 208, 190])
gate_roof     = Simple3D::Mesh3D.cylinder(2.6, 2.4, slices: 4, radius_top: 0.1, color: [72, 108, 168])
gate_arch_top = Simple3D::Mesh3D.box(7.8, 2.0, 2.4, color: [210, 200, 182])
wall_mesh     = Simple3D::Mesh3D.box(14.0, 3.2, 1.2, color: [206, 198, 182])

trunk_mesh    = Simple3D::Mesh3D.cylinder(0.32, 1.8, slices: 8, radius_top: 0.24, color: [122, 84, 52])
leaf_mesh_a   = Simple3D::Mesh3D.sphere(1.55, slices: 9, stacks: 6, color: [78, 152, 74])
leaf_mesh_b   = Simple3D::Mesh3D.sphere(1.15, slices: 8, stacks: 5, color: [98, 178, 86])

player_quad   = Simple3D::Mesh3D.quad(1.55, 2.32, anchor: :bottom_center)
slime_quad    = Simple3D::Mesh3D.quad(1.3, 1.3, anchor: :bottom_center)
shadow_quad   = Simple3D::Mesh3D.quad(1.4, 1.4, anchor: :center)
marker_ring   = Simple3D::Mesh3D.cylinder(0.55, 0.08, slices: 12, radius_top: 0.55, color: [96, 244, 255])

pillars = [
  [-6.5, -6.5], [6.5, -6.5], [-6.5, 6.5], [6.5, 6.5],
  [-12.0, -10.5], [12.0, -10.5], [-12.0, 10.5], [12.0, 10.5]
]
lamps = [
  [-4.6, -4.6], [4.6, -4.6], [-4.6, 4.6], [4.6, 4.6],
  [-6.0, -13.5], [6.0, -13.5]
]
trees = [
  [-15.5, -13.0, 1.15], [15.5, -12.5, 1.05],
  [-16.0, 0.0, 1.25],   [16.2, 2.0, 1.1],
  [-15.0, 13.5, 1.15],  [14.8, 14.0, 1.2],
  [-10.5, 16.0, 0.95],  [10.2, 16.5, 1.0]
]

# --------------------------------------------------------------------
# キャラクター & スライム状態
# --------------------------------------------------------------------
player = {
  x: 0.0, z: 6.5,
  tx: 0.0, tz: 6.5,
  moving: false,
  facing_x: 0.0, facing_z: -1.0,
  walk_phase: 0.0,
  attack_timer: 0,
  hp: 100, max_hp: 100,
  name: "Novice",
  chat: "Prontera Fountain!",
  chat_timer: 260
}

slimes = [
  { name: "Poring",  kind: 0, x: -7.5, z:  4.5, hx: -7.5, hz:  4.5, tx: -7.5, tz:  4.5, wait: 35,  jump: 0.0, hp: 30, max_hp: 30, hit_timer: 0, respawn: 0 },
  { name: "Poring",  kind: 0, x:  7.8, z:  5.2, hx:  7.8, hz:  5.2, tx:  7.8, tz:  5.2, wait: 50,  jump: 1.5, hp: 30, max_hp: 30, hit_timer: 0, respawn: 0 },
  { name: "Poporing", kind: 1, x: -9.0, z: -4.2, hx: -9.0, hz: -4.2, tx: -9.0, tz: -4.2, wait: 60, jump: 2.2, hp: 40, max_hp: 40, hit_timer: 0, respawn: 0 },
  { name: "Drops",   kind: 2, x:  8.5, z: -5.0, hx:  8.5, hz: -5.0, tx:  8.5, tz: -5.0, wait: 25,  jump: 0.7, hp: 35, max_hp: 35, hit_timer: 0, respawn: 0 },
  { name: "Poring",  kind: 0, x:  0.0, z: -8.5, hx:  0.0, hz: -8.5, tx:  0.0, tz: -8.5, wait: 40,  jump: 3.1, hp: 30, max_hp: 30, hit_timer: 0, respawn: 0 },
  { name: "Drops",   kind: 2, x:  2.8, z: 11.2, hx:  2.8, hz: 11.2, tx:  2.8, tz: 11.2, wait: 55,  jump: 4.0, hp: 35, max_hp: 35, hit_timer: 0, respawn: 0 }
]

popups = []
kills = 0
marker_timer = 0
marker_x = 0.0
marker_z = 0.0

cam = Simple3D::Camera.new(fov: 48.0, near: 0.5, far: 180.0)
cam_yaw = 28.0
cam_pitch = 32.0
cam_dist = 18.5
dragging = false
prev_mx = 0.0

frame = 0

# カメラ正面とキャラ進行方向から 4方向インデックス (0:正面, 1:左, 2:背面, 3:右) を計算
pick_player_dir = lambda do |fx, fz, camera_obj|
  cf = camera_obj.forward
  cr = camera_obj.right
  # カメラ水平基底
  cf_len = Math.sqrt(cf.x * cf.x + cf.z * cf.z)
  cfx = cf_len > 1.0e-4 ? cf.x / cf_len : 0.0
  cfz = cf_len > 1.0e-4 ? cf.z / cf_len : -1.0
  cr_len = Math.sqrt(cr.x * cr.x + cr.z * cr.z)
  crx = cr_len > 1.0e-4 ? cr.x / cr_len : 1.0
  crz = cr_len > 1.0e-4 ? cr.z / cr_len : 0.0

  dot_fwd = fx * cfx + fz * cfz
  dot_rgt = fx * crx + fz * crz
  if dot_fwd.abs >= dot_rgt.abs
    dot_fwd > 0.0 ? 2 : 0
  else
    dot_rgt > 0.0 ? 3 : 1
  end
end

do_attack = lambda do
  return if player[:attack_timer] > 0

  player[:attack_timer] = 16
  hit_any = false
  si = 0
  while si < slimes.length
    s = slimes[si]
    if s[:respawn] <= 0
      dx = s[:x] - player[:x]
      dz = s[:z] - player[:z]
      d = Math.sqrt(dx * dx + dz * dz)
      if d < 3.4
        hit_any = true
        dmg = 9 + ((frame + si * 7) % 8)
        s[:hp] -= dmg
        s[:hit_timer] = 10
        player[:facing_x] = d > 1.0e-4 ? dx / d : 0.0
        player[:facing_z] = d > 1.0e-4 ? dz / d : -1.0
        popups << { x: s[:x], y: 1.5, z: s[:z], text: dmg.to_s, color: [255, 240, 110, 255], life: 42 }
        if s[:hp] <= 0
          kills += 1
          s[:respawn] = 180
          popups << { x: s[:x], y: 2.0, z: s[:z], text: "KO!", color: [255, 140, 120, 255], life: 55 }
        end
      end
    end
    si += 1
  end
  if hit_any
    player[:chat] = "Slash!"
    player[:chat_timer] = 65
  end
end

Window.loop(SCREEN_W, SCREEN_H, "Zenoo Simple3D - RO Style 2.5D Plaza") do
  frame += 1

  # 1. カメラ操作 (Q/E / 左右キー / 右ドラッグ / ホイール / W,S / R)
  cam_yaw -= 1.8 if Input.key_pressed?(:q) || Input.key_pressed?(:left)
  cam_yaw += 1.8 if Input.key_pressed?(:e) || Input.key_pressed?(:right)
  cam_dist -= 0.35 if Input.key_pressed?(:w) || Input.key_pressed?(:up)
  cam_dist += 0.35 if Input.key_pressed?(:s) || Input.key_pressed?(:down)

  wheel = Input.mouse_wheel_y
  cam_dist -= wheel * 1.4 if wheel != 0.0
  cam_dist = cam_dist.clamp(8.5, 32.0)

  if Input.mouse_push?(:right)
    dragging = true
    prev_mx = Input.mouse_x
  elsif Input.mouse_pressed?(:right) && dragging
    dx = Input.mouse_x - prev_mx
    cam_yaw -= dx * 0.45
    prev_mx = Input.mouse_x
  else
    dragging = false
  end

  if Input.key_push?(:r)
    cam_yaw = 28.0
    cam_pitch = 32.0
    cam_dist = 18.5
  end

  cam.orbit(player[:x], 1.1, player[:z], distance: cam_dist, yaw: cam_yaw, pitch: cam_pitch)

  # 2. 左クリック (地面移動 or スライム攻撃) & Space 攻撃
  if Input.mouse_push?(:left)
    hit = cam.screen_to_plane_y(Input.mouse_x, Input.mouse_y, 0.0)
    if hit
      clicked_slime = nil
      si = 0
      while si < slimes.length
        s = slimes[si]
        if s[:respawn] <= 0
          sdx = hit.x - s[:x]
          sdz = hit.z - s[:z]
          if sdx * sdx + sdz * sdz < 1.6 * 1.6
            clicked_slime = s
            break
          end
        end
        si += 1
      end

      if clicked_slime
        pdx = clicked_slime[:x] - player[:x]
        pdz = clicked_slime[:z] - player[:z]
        if Math.sqrt(pdx * pdx + pdz * pdz) < 3.4
          do_attack.call
        else
          player[:tx] = clicked_slime[:x].clamp(-ARENA_LIMIT, ARENA_LIMIT)
          player[:tz] = clicked_slime[:z].clamp(-ARENA_LIMIT, ARENA_LIMIT)
          player[:moving] = true
          marker_x = player[:tx]
          marker_z = player[:tz]
          marker_timer = 32
        end
      else
        gx = hit.x.clamp(-ARENA_LIMIT, ARENA_LIMIT)
        gz = hit.z.clamp(-ARENA_LIMIT, ARENA_LIMIT)
        # 噴水の内側は外側へ押し出す
        fd = Math.sqrt(gx * gx + gz * gz)
        if fd < 3.85
          scale_f = fd > 0.01 ? (3.85 / fd) : 1.0
          gx = (fd > 0.01 ? gx * scale_f : 0.0)
          gz = (fd > 0.01 ? gz * scale_f : 3.85)
        end
        player[:tx] = gx
        player[:tz] = gz
        player[:moving] = true
        marker_x = gx
        marker_z = gz
        marker_timer = 40
      end
    end
  end
  do_attack.call if Input.key_push?(:space)

  # 3. プレイヤー更新
  player[:attack_timer] -= 1 if player[:attack_timer] > 0
  player[:chat_timer] -= 1 if player[:chat_timer] > 0
  marker_timer -= 1 if marker_timer > 0

  if player[:moving]
    dx = player[:tx] - player[:x]
    dz = player[:tz] - player[:z]
    d = Math.sqrt(dx * dx + dz * dz)
    speed = 0.145
    if d <= speed
      player[:x] = player[:tx]
      player[:z] = player[:tz]
      player[:moving] = false
    else
      nx = dx / d
      nz = dz / d
      next_x = player[:x] + nx * speed
      next_z = player[:z] + nz * speed
      # 噴水の簡易円衝突
      fd = Math.sqrt(next_x * next_x + next_z * next_z)
      if fd < 3.85 && fd > 0.001
        next_x = (next_x / fd) * 3.85
        next_z = (next_z / fd) * 3.85
      end
      player[:x] = next_x
      player[:z] = next_z
      player[:facing_x] = nx
      player[:facing_z] = nz
      player[:walk_phase] += 0.22
    end
  end

  # 4. スライム更新
  si = 0
  while si < slimes.length
    s = slimes[si]
    s[:hit_timer] -= 1 if s[:hit_timer] > 0
    if s[:respawn] > 0
      s[:respawn] -= 1
      if s[:respawn] <= 0
        s[:x] = s[:hx]
        s[:z] = s[:hz]
        s[:tx] = s[:hx]
        s[:tz] = s[:hz]
        s[:hp] = s[:max_hp]
      end
    else
      s[:jump] += 0.085
      dx = s[:tx] - s[:x]
      dz = s[:tz] - s[:z]
      d = Math.sqrt(dx * dx + dz * dz)
      if d < 0.15
        s[:wait] -= 1
        if s[:wait] <= 0
          ang = ((frame * 37 + si * 97) % 360) * (Math::PI / 180.0)
          rad = 1.5 + ((frame + si * 13) % 4) * 0.9
          s[:tx] = (s[:hx] + Math.cos(ang) * rad).clamp(-15.5, 15.5)
          s[:tz] = (s[:hz] + Math.sin(ang) * rad).clamp(-15.5, 15.5)
          s[:wait] = 60 + ((frame + si * 19) % 70)
        end
      else
        spd = 0.032
        s[:x] += (dx / d) * spd
        s[:z] += (dz / d) * spd
      end
    end
    si += 1
  end

  # 5. ポップアップ更新
  pi = popups.length - 1
  while pi >= 0
    p = popups[pi]
    p[:y] += 0.032
    p[:life] -= 1
    popups.delete_at(pi) if p[:life] <= 0
    pi -= 1
  end

  # 6. 3D シーン描画
  Window.clear([126, 178, 224, 255])
  # 空グラデーション (2D 背景)
  Window.draw_rect(0, 0, SCREEN_W, 240, color: [94, 152, 214, 255], camera: false)
  Window.draw_rect(0, 120, SCREEN_W, 180, color: [148, 198, 236, 190], camera: false)

  Simple3D.render(
    cam,
    light_dir: [-0.45, -1.0, -0.35],
    light_color: [255, 248, 230],
    ambient: [108, 118, 136],
    fog_color: [168, 204, 232],
    fog_near: 22.0,
    fog_far: 62.0,
    cull: :back
  ) do |r|
    # 外周草原と石畳広場
    r.draw(outer_grass, y: -0.05)
    r.draw(ground_mesh, y: 0.0)

    # 中央噴水
    r.draw(fount_base, y: 0.35)
    r.draw(fount_water, y: 0.68, unlit: true, alpha: 225)
    r.draw(fount_pillar, y: 1.45)
    r.draw(fount_bowl, y: 2.35)
    jet_h = 0.9 + Math.sin(frame * 0.25) * 0.14
    r.draw(fount_jet, y: 2.85, sy: jet_h, unlit: true, alpha: 220)
    4.times do |di|
      a = frame * 0.09 + di * (Math::PI * 0.5)
      tt = (frame * 0.05 + di * 0.25) % 1.0
      dr = 0.4 + tt * 2.1
      dy = 3.2 - tt * tt * 2.55
      r.draw(droplet_mesh, x: Math.cos(a) * dr, y: dy, z: Math.sin(a) * dr, unlit: true)
    end

    # 四隅の石柱
    pillars.each do |pl|
      r.draw(pillar_mesh, x: pl[0], y: 2.2, z: pl[1])
      r.draw(pillar_cap,  x: pl[0], y: 4.5, z: pl[1])
      r.draw(pillar_cap,  x: pl[0], y: 0.2, z: pl[1])
    end

    # 街灯
    lamps.each do |lm|
      r.draw(lamp_pole, x: lm[0], y: 1.6, z: lm[1])
      r.draw(lamp_orb,  x: lm[0], y: 3.35, z: lm[1], unlit: true)
    end

    # 北側城門 & 外壁
    r.draw(gate_tower,    x: -5.4, y: 4.1, z: -20.0)
    r.draw(gate_roof,     x: -5.4, y: 9.4, z: -20.0, ry: 45.0)
    r.draw(gate_tower,    x:  5.4, y: 4.1, z: -20.0)
    r.draw(gate_roof,     x:  5.4, y: 9.4, z: -20.0, ry: 45.0)
    r.draw(gate_arch_top, x:  0.0, y: 6.2, z: -20.0)
    r.draw(wall_mesh,     x: -14.0, y: 1.6, z: -20.0)
    r.draw(wall_mesh,     x:  14.0, y: 1.6, z: -20.0)

    # ローポリの木々
    trees.each do |tr|
      sc = tr[2]
      r.draw(trunk_mesh,  x: tr[0], y: 0.9 * sc, z: tr[1], scale: sc)
      r.draw(leaf_mesh_a, x: tr[0], y: 2.6 * sc, z: tr[1], scale: sc)
      r.draw(leaf_mesh_b, x: tr[0] + 0.55 * sc, y: 3.4 * sc, z: tr[1] - 0.35 * sc, scale: sc)
    end

    # 地面クリック移動マーカー
    if marker_timer > 0
      msc = 0.65 + (1.0 - marker_timer / 40.0) * 0.7
      r.draw(marker_ring, x: marker_x, y: 0.05, z: marker_z, sx: msc, sz: msc, unlit: true, alpha: (marker_timer * 6).clamp(0, 220))
    end

    # 丸影 (深度書き込みOFFで地面の少し上に描画)
    r.draw(shadow_quad, x: player[:x], y: 0.04, z: player[:z], rx: -90.0, image: shadow_tex, depth_write: false, cull: :none, unlit: true)
    slimes.each do |s|
      next if s[:respawn] > 0
      r.draw(shadow_quad, x: s[:x], y: 0.04, z: s[:z], rx: -90.0, scale: 0.72, image: shadow_tex, depth_write: false, cull: :none, unlit: true)
    end

    # プレイヤー 2D ビルボード
    pdir = pick_player_dir.call(player[:facing_x], player[:facing_z], cam)
    pstep = player[:moving] ? (1 + (player[:walk_phase].to_i & 1)) : 0
    ptile = player_tiles[pdir * 3 + pstep]
    atk_hop = player[:attack_timer] > 0 ? Math.sin((player[:attack_timer] / 16.0) * Math::PI) * 0.45 : 0.0
    p_tint = player[:attack_timer] > 10 ? [255, 240, 180] : :white
    r.draw(
      player_quad,
      x: player[:x], y: atk_hop, z: player[:z],
      image: ptile,
      billboard: :cylindrical,
      alpha_cutoff: 0.5,
      cull: :none,
      unlit: true,
      color: p_tint
    )

    # スライム 2D ビルボード
    slimes.each do |s|
      next if s[:respawn] > 0
      hop = [Math.sin(s[:jump]), 0.0].max
      sf_idx = hop > 0.25 ? 0 : 1
      stex = slime_sets[s[:kind]][sf_idx]
      stint = s[:hit_timer] > 0 ? [255, 110, 110] : :white
      r.draw(
        slime_quad,
        x: s[:x], y: hop * 0.55, z: s[:z],
        image: stex,
        billboard: :cylindrical,
        alpha_cutoff: 0.5,
        cull: :none,
        unlit: true,
        color: stint
      )
    end
  end

  # 7. 2D オーバーレイ (Camera#project で頭上に名前・HPバー・吹き出し・ダメージ数字)
  p_head = cam.project(player[:x], 2.75, player[:z], width: SCREEN_W, height: SCREEN_H)
  if p_head
    px = p_head[0]
    py = p_head[1]
    Window.draw_rect(px - 28, py + 4, 56, 7, color: [20, 26, 40, 200], border_width: 1, border_color: [220, 232, 255, 180], camera: false)
    Window.draw_rect(px - 26, py + 6, 52 * player[:hp] / player[:max_hp], 3, color: [96, 232, 112, 255], camera: false)
    Window.draw_text(px, py - 14, player[:name], size: 13, color: [255, 255, 255, 255], align: :center, outline_width: 1, outline_color: [20, 26, 42, 230], camera: false)

    if player[:chat_timer] > 0
      bw = 138
      Window.draw_rect(px - bw * 0.5, py - 42, bw, 22, radius: 6, color: [255, 255, 255, 232], border_width: 1, border_color: [60, 82, 128, 220], camera: false)
      Window.draw_text(px, py - 37, player[:chat], size: 12, color: [24, 34, 54, 255], align: :center, camera: false)
    end
  end

  slimes.each do |s|
    next if s[:respawn] > 0
    hop = [Math.sin(s[:jump]), 0.0].max
    sh = cam.project(s[:x], 1.55 + hop * 0.55, s[:z], width: SCREEN_W, height: SCREEN_H)
    next unless sh
    sx = sh[0]
    sy = sh[1]
    hp_w = (44.0 * s[:hp] / s[:max_hp]).clamp(0.0, 44.0)
    Window.draw_rect(sx - 23, sy + 2, 46, 6, color: [24, 20, 32, 200], border_width: 1, border_color: [255, 220, 228, 160], camera: false)
    Window.draw_rect(sx - 22, sy + 3, hp_w, 4, color: [255, 96, 122, 255], camera: false)
    Window.draw_text(sx, sy - 14, s[:name], size: 12, color: [255, 240, 246, 255], align: :center, outline_width: 1, outline_color: [40, 18, 32, 220], camera: false)
  end

  popups.each do |p|
    pp = cam.project(p[:x], p[:y], p[:z], width: SCREEN_W, height: SCREEN_H)
    next unless pp
    al = (p[:life] * 8).clamp(0, 255)
    Window.draw_text(pp[0], pp[1], p[:text], size: 22, color: p[:color], alpha: al, align: :center, outline_width: 2, outline_color: [42, 22, 16, al], camera: false)
  end

  # RO 風ステータスウィンドウ (左上) & 操作ガイド (左下)
  Window.draw_rect(14, 14, 232, 82, radius: 6, color: [242, 246, 255, 215], border_width: 2, border_color: [96, 126, 178, 230], camera: false)
  Window.draw_rect(14, 14, 232, 20, radius: 5, color: [86, 118, 176, 235], camera: false)
  Window.draw_text(24, 17, "Basic Info  [RO-Style 2.5D]", size: 12, color: :white, camera: false)
  Window.draw_text(24, 41, "Novice   HP #{player[:hp]}/#{player[:max_hp]}   KO: #{kills}", size: 13, color: [24, 34, 58, 255], camera: false)
  Window.draw_rect(24, 61, 204, 10, radius: 3, color: [186, 198, 220, 255], camera: false)
  Window.draw_rect(25, 62, 202, 8, radius: 2, color: [86, 204, 108, 255], camera: false)
  Window.draw_text(24, 75, "Cam Yaw: #{cam_yaw.round}°  Dist: #{cam_dist.round(1)}", size: 11, color: [64, 78, 108, 255], camera: false)

  Window.draw_rect(14, SCREEN_H - 38, 610, 26, radius: 5, color: [18, 26, 44, 185], camera: false)
  Window.draw_text(24, SCREEN_H - 32, "LMB: Move / Attack   SPACE: Slash   RMB Drag / Q,E: Rotate   Wheel / W,S: Zoom   R: Reset", size: 12, color: [228, 238, 255, 255], camera: false)
end
