# frozen_string_literal: true

require_relative "../lib/zenoo"
require "zenoo/ext/sound_effect"

# ==============================================================================
# Zenoo - Noita-Style 320x240 Pixel Physics & Alchemy Sandbox
#
# 【特徴】
#   - 320x240 (76,800ピクセル) の全ピクセル物理・化学反応シミュレーション
#   - 16x16 Active Chunk スリープ最適化 + 差分ピクセル同期 (公開 API Image#set_pixel)
#   - 物質: 岩盤・木材・砂・水・油・火薬・溶岩・強酸・炎・煙・水蒸気
#   - 化学反応:
#       * 水 + 溶岩 -> 黒曜石(岩) + 水蒸気 (水蒸気は天井で冷えると再び雨になって降る)
#       * 油は水より軽く水面に浮き、火や溶岩で一気に表面延焼 + 黒煙発生
#       * 火薬は火・溶岩・爆風で連鎖大爆発し、周囲のピクセルを弾道飛散粒子として吹き飛ばす
#       * 強酸は岩盤や木材を腐食溶解させながら中和消滅する
#   - 錬金術師プレイヤー (WASD/矢印で移動・浮遊) & 魔法の杖 (爆裂火球 / 高圧水流)
#   - カスタム GLSL フラグメントシェーダーによる溶岩・炎・強酸・魔弾のソフト発光表現
# ==============================================================================

module PixelAlchemy
  SIM_W = 320
  SIM_H = 240
  PIXEL_SCALE = 3
  SCREEN_W = SIM_W * PIXEL_SCALE # 960
  SCREEN_H = SIM_H * PIXEL_SCALE # 720
  TOTAL_CELLS = SIM_W * SIM_H

  CHUNK_SIZE = 16
  CHUNK_SHIFT = 4
  CHUNKS_X = SIM_W / CHUNK_SIZE # 20
  CHUNKS_Y = SIM_H / CHUNK_SIZE # 15
  TOTAL_CHUNKS = CHUNKS_X * CHUNKS_Y # 300

  # マテリアル ID
  MAT_EMPTY     = 0
  MAT_STONE     = 1
  MAT_WOOD      = 2
  MAT_SAND      = 3
  MAT_WATER     = 4
  MAT_OIL       = 5
  MAT_GUNPOWDER = 6
  MAT_LAVA      = 7
  MAT_ACID      = 8
  MAT_FIRE      = 9
  MAT_SMOKE     = 10
  MAT_STEAM     = 11

  # ツール ID
  TOOL_WAND_FIRE  = 0
  TOOL_WAND_WATER = 1
  TOOL_SAND       = 2
  TOOL_WATER      = 3
  TOOL_OIL        = 4
  TOOL_GUNPOWDER  = 5
  TOOL_LAVA       = 6
  TOOL_ACID       = 7
  TOOL_WOOD       = 8
  TOOL_STONE      = 9

  MAX_FLYING = 1200
  MAX_PROJ   = 64

  # 溶岩・炎・強酸の発光成分を抽出して周辺へソフトブルームを加算するシェーダー
  GLOW_FRAGMENT_SHADER = <<~'GLSL'
    #version 330 core
    in vec4 v_color;
    in vec2 v_uv;
    uniform sampler2D u_texture;
    uniform vec2 u_texel;
    uniform float u_time;
    out vec4 fragColor;

    vec3 extract_glow(vec3 c) {
        // 赤熱 (溶岩・炎: B成分が低い高彩度赤橙、または R>0.98 の白熱炎コアのみ抽出し、砂の誤発光を防ぐ)
        float lava_mask = step(0.83, c.r) * step(c.b, 0.25);
        float core_mask = step(0.98, c.r) * step(0.90, c.g);
        float warm = lava_mask * (c.r * 1.15) + core_mask * 1.35;
        vec3 fire_glow = c * warm;

        // ネオン緑発光 (強酸)
        float acid = max(0.0, c.g - max(c.r, c.b) - 0.25) * 2.1;
        vec3 acid_glow = vec3(0.25, 1.0, 0.35) * acid;

        return fire_glow + acid_glow;
    }

    void main() {
        vec4 base = texture(u_texture, v_uv);
        vec3 glow = extract_glow(base.rgb) * 0.35;

        // 軽量 12 タップ 2 リング周辺サンプリング
        vec2 t1 = u_texel * 1.5;
        vec2 t2 = u_texel * 3.5;

        glow += extract_glow(texture(u_texture, v_uv + vec2( t1.x,  0.0)).rgb) * 0.16;
        glow += extract_glow(texture(u_texture, v_uv + vec2(-t1.x,  0.0)).rgb) * 0.16;
        glow += extract_glow(texture(u_texture, v_uv + vec2( 0.0,  t1.y)).rgb) * 0.16;
        glow += extract_glow(texture(u_texture, v_uv + vec2( 0.0, -t1.y)).rgb) * 0.16;

        glow += extract_glow(texture(u_texture, v_uv + vec2( t1.x,  t1.y)).rgb) * 0.11;
        glow += extract_glow(texture(u_texture, v_uv + vec2(-t1.x,  t1.y)).rgb) * 0.11;
        glow += extract_glow(texture(u_texture, v_uv + vec2( t1.x, -t1.y)).rgb) * 0.11;
        glow += extract_glow(texture(u_texture, v_uv + vec2(-t1.x, -t1.y)).rgb) * 0.11;

        glow += extract_glow(texture(u_texture, v_uv + vec2( t2.x,  0.0)).rgb) * 0.08;
        glow += extract_glow(texture(u_texture, v_uv + vec2(-t2.x,  0.0)).rgb) * 0.08;
        glow += extract_glow(texture(u_texture, v_uv + vec2( 0.0,  t2.y)).rgb) * 0.08;
        glow += extract_glow(texture(u_texture, v_uv + vec2( 0.0, -t2.y)).rgb) * 0.08;

        float pulse = 0.94 + 0.06 * sin(u_time * 7.0);
        vec3 col = min(vec3(1.0), base.rgb + glow * pulse);
        fragColor = vec4(col, 1.0) * v_color;
    }
  GLSL

  class SoundBank
    def initialize(muted: false)
      @muted = muted
      if @muted
        @se_fire = nil
        @se_boom = nil
        @se_jet  = nil
        @se_sizzle = nil
      else
        @se_fire = SoundEffect.synthesize(
          wave: :noise, freq: 520.0, slide: -0.35, attack: 0.004,
          sustain: 0.04, decay: 0.09, lpf_cutoff: 2400.0, volume: 0.28
        )
        @se_fire.min_interval = 0.06

        @se_boom = SoundEffect.synthesize(
          wave: :noise, freq: 180.0, slide: -0.25, attack: 0.002,
          sustain: 0.10, punch: 0.45, decay: 0.32, lpf_cutoff: 1400.0, volume: 0.50
        )
        @se_boom.min_interval = 0.05

        @se_jet = SoundEffect.synthesize(
          wave: :noise, freq: 900.0, slide: 0.05, attack: 0.005,
          sustain: 0.03, decay: 0.05, lpf_cutoff: 3200.0, volume: 0.16
        )
        @se_jet.min_interval = 0.05

        @se_sizzle = SoundEffect.synthesize(
          wave: :noise, freq: 1600.0, slide: 0.1, attack: 0.003,
          sustain: 0.02, decay: 0.07, lpf_cutoff: 4500.0, volume: 0.15
        )
        @se_sizzle.min_interval = 0.08
      end
    end

    def play_fire
      @se_fire.play if @se_fire
    end

    def play_boom
      @se_boom.play if @se_boom
    end

    def play_jet
      @se_jet.play if @se_jet
    end

    def play_sizzle
      @se_sizzle.play if @se_sizzle
    end
  end

  class Simulator
    def world_img; @world_img; end
    def glow_enabled; @glow_enabled; end
    def glow_enabled=(v); @glow_enabled = v; end
    def hud_visible; @hud_visible; end
    def hud_visible=(v); @hud_visible = v; end
    def paused; @paused; end
    def paused=(v); @paused = v; end
    def tool; @tool; end
    def tool=(v); @tool = v; end
    def brush_radius; @brush_radius; end
    def brush_radius=(v); @brush_radius = v; end
    def active_chunk_count; @active_chunk_count; end
    def moved_pixels; @moved_pixels; end
    def sim_ms; @sim_ms; end
    def frame; @frame; end
    def shake_x; @shake_x; end
    def shake_y; @shake_y; end

    def initialize(sounds)
      @sounds = sounds
      @frame = 0
      @tick = 1
      @rng = 0x13579BDF

      @glow_enabled = true
      @hud_visible = true
      @paused = false
      @tool = TOOL_WAND_FIRE
      @brush_radius = 4

      @active_chunk_count = 0
      @moved_pixels = 0
      @sim_ms = 0.0

      @shake_timer = 0
      @shake_x = 0.0
      @shake_y = 0.0
      @wand_cooldown = 0

      # セル状態配列 (320x240 = 76,800)
      @mat   = Array.new(TOTAL_CELLS, MAT_EMPTY)
      @life  = Array.new(TOTAL_CELLS, 0)
      @tone  = Array.new(TOTAL_CELLS, 0)
      @stamp = Array.new(TOTAL_CELLS, 0)

      # Active Chunk 管理 (20x15 = 300)
      @chunk_active = Array.new(TOTAL_CHUNKS, 1)
      @chunk_next   = Array.new(TOTAL_CHUNKS, 1)

      # マテリアル比重テーブル (大きいほど下に沈む)
      @density = [
        0,   # EMPTY
        100, # STONE
        100, # WOOD
        80,  # SAND
        50,  # WATER
        35,  # OIL (水に浮く)
        78,  # GUNPOWDER
        90,  # LAVA
        55,  # ACID
        -20, # FIRE
        -15, # SMOKE
        -25  # STEAM
      ]
      @acid_dx = [0, -1, 1, 0]
      @acid_dy = [1, 0, 0, -1]
      @burnt_wood_col = Color.new(95, 42, 20, 255)

      # 弾道飛散ピクセル (爆発・噴射時に空を飛んで再定着する粒子)
      @fp_count = 0
      @fp_x    = Array.new(MAX_FLYING, 0.0)
      @fp_y    = Array.new(MAX_FLYING, 0.0)
      @fp_vx   = Array.new(MAX_FLYING, 0.0)
      @fp_vy   = Array.new(MAX_FLYING, 0.0)
      @fp_mat  = Array.new(MAX_FLYING, 0)
      @fp_tone = Array.new(MAX_FLYING, 0)
      @fp_life = Array.new(MAX_FLYING, 0)

      # 魔法弾配列
      @pr_count = 0
      @pr_x    = Array.new(MAX_PROJ, 0.0)
      @pr_y    = Array.new(MAX_PROJ, 0.0)
      @pr_vx   = Array.new(MAX_PROJ, 0.0)
      @pr_vy   = Array.new(MAX_PROJ, 0.0)
      @pr_kind = Array.new(MAX_PROJ, 0)
      @pr_life = Array.new(MAX_PROJ, 0)

      # 爆発キュー (同フレーム連鎖用)
      @exp_x = []
      @exp_y = []
      @exp_r = []

      # プレイヤー (錬金術師) 状態
      @px = 46.0
      @py = 70.0
      @pvx = 0.0
      @pvy = 0.0
      @pfacing = 1
      @pgrounded = false
      @pjet_fuel = 100.0
      @phurt_timer = 0

      build_palettes
      @world_img = Image.new(SIM_W, SIM_H, [14, 15, 23, 255], filter: :nearest)
      @glow_shader = Shader.new(GLOW_FRAGMENT_SHADER)
      @glow_uniforms = {
        u_texel: [1.0 / SIM_W.to_f, 1.0 / SIM_H.to_f],
        u_time: 0.0
      }

      @seed_index = 0
      generate_cavern(@seed_index)
    end

    # 軽量 Xorshift 乱数 (32bit Wasm 環境でも左シフトがオーバーフローしないようシフト前にマスク)
    def fast_rand(mod)
      x = @rng
      x ^= ((x & 0x3FFFF) << 13)
      x ^= (x >> 17)
      x ^= ((x & 0x3FFFFFF) << 5)
      x = 0x13579BDF if x == 0
      @rng = x
      x % mod
    end

    def build_palettes
      # 各マテリアル x 4トーンの事前生成 Color パレット (毎フレームの Color 生成ゼロ)
      @palette = Array.new(12 * 4)

      # 0: EMPTY (洞窟奥壁の微細トーン)
      @palette[0] = Color.new(13, 14, 22, 255)
      @palette[1] = Color.new(15, 16, 25, 255)
      @palette[2] = Color.new(17, 18, 28, 255)
      @palette[3] = Color.new(14, 15, 24, 255)

      # 1: STONE (洞窟岩盤)
      @palette[4] = Color.new(74, 78, 92, 255)
      @palette[5] = Color.new(64, 68, 82, 255)
      @palette[6] = Color.new(86, 90, 105, 255)
      @palette[7] = Color.new(56, 60, 73, 255)

      # 2: WOOD (木材・足場・樽)
      @palette[8]  = Color.new(138, 88, 46, 255)
      @palette[9]  = Color.new(122, 76, 38, 255)
      @palette[10] = Color.new(152, 98, 54, 255)
      @palette[11] = Color.new(108, 66, 34, 255)

      # 3: SAND (黄金色の砂)
      @palette[12] = Color.new(228, 194, 105, 255)
      @palette[13] = Color.new(214, 178, 92, 255)
      @palette[14] = Color.new(240, 208, 120, 255)
      @palette[15] = Color.new(198, 162, 80, 255)

      # 4: WATER (透き通る地下水)
      @palette[16] = Color.new(45, 135, 235, 255)
      @palette[17] = Color.new(55, 150, 245, 255)
      @palette[18] = Color.new(38, 120, 220, 255)
      @palette[19] = Color.new(72, 168, 252, 255)

      # 5: OIL (琥珀〜黒褐色の重油)
      @palette[20] = Color.new(96, 68, 36, 255)
      @palette[21] = Color.new(84, 58, 30, 255)
      @palette[22] = Color.new(112, 80, 42, 255)
      @palette[23] = Color.new(74, 50, 26, 255)

      # 6: GUNPOWDER (赤みがかった黒色火薬)
      @palette[24] = Color.new(92, 52, 56, 255)
      @palette[25] = Color.new(76, 44, 48, 255)
      @palette[26] = Color.new(115, 62, 64, 255)
      @palette[27] = Color.new(66, 38, 42, 255)

      # 7: LAVA (赤熱マグマ)
      @palette[28] = Color.new(255, 110, 20, 255)
      @palette[29] = Color.new(255, 155, 30, 255)
      @palette[30] = Color.new(240, 75, 15, 255)
      @palette[31] = Color.new(255, 200, 55, 255)

      # 8: ACID (強酸ネオングリーン)
      @palette[32] = Color.new(80, 250, 75, 255)
      @palette[33] = Color.new(115, 255, 95, 255)
      @palette[34] = Color.new(60, 225, 65, 255)
      @palette[35] = Color.new(150, 255, 120, 255)

      # 9: FIRE (トーン0:深紅 -> 1:橙 -> 2:黄橙 -> 3:白黄)
      @palette[36] = Color.new(215, 50, 18, 255)
      @palette[37] = Color.new(255, 115, 22, 255)
      @palette[38] = Color.new(255, 190, 45, 255)
      @palette[39] = Color.new(255, 242, 150, 255)

      # 10: SMOKE (煙)
      @palette[40] = Color.new(58, 60, 68, 255)
      @palette[41] = Color.new(70, 72, 80, 255)
      @palette[42] = Color.new(48, 50, 58, 255)
      @palette[43] = Color.new(82, 84, 94, 255)

      # 11: STEAM (水蒸気)
      @palette[44] = Color.new(175, 205, 232, 255)
      @palette[45] = Color.new(195, 222, 245, 255)
      @palette[46] = Color.new(155, 188, 218, 255)
      @palette[47] = Color.new(210, 235, 252, 255)
    end

    def wake_cell(x, y)
      cx = x >> CHUNK_SHIFT
      cy = y >> CHUNK_SHIFT
      @chunk_next[cy * CHUNKS_X + cx] = 1

      lx = x & 15
      ly = y & 15
      if lx <= 4 && cx > 0
        @chunk_next[cy * CHUNKS_X + (cx - 1)] = 1
      elsif lx >= 11 && cx < CHUNKS_X - 1
        @chunk_next[cy * CHUNKS_X + (cx + 1)] = 1
      end

      if ly <= 2 && cy > 0
        @chunk_next[(cy - 1) * CHUNKS_X + cx] = 1
      elsif ly >= 13 && cy < CHUNKS_Y - 1
        @chunk_next[(cy + 1) * CHUNKS_X + cx] = 1
      end
    end

    def wake_all_chunks
      i = 0
      while i < TOTAL_CHUNKS
        @chunk_active[i] = 1
        @chunk_next[i] = 1
        i += 1
      end
    end

    def set_cell(x, y, mat, life = 0, tone = -1)
      return if x < 0 || x >= SIM_W || y < 0 || y >= SIM_H

      idx = y * SIM_W + x
      t = if tone >= 0
            tone & 3
          elsif mat == MAT_EMPTY
            ((x * 7 + y * 13) & 3)
          elsif mat == MAT_FIRE
            3
          else
            fast_rand(4)
          end

      @mat[idx]   = mat
      @life[idx]  = life
      @tone[idx]  = t
      @stamp[idx] = @tick
      @world_img.set_pixel(x, y, @palette[(mat << 2) + t])
      wake_cell(x, y)
      @moved_pixels += 1
    end

    def swap_cells(x1, y1, idx1, x2, y2, idx2)
      m1 = @mat[idx1]
      l1 = @life[idx1]
      t1 = @tone[idx1]

      m2 = @mat[idx2]
      l2 = @life[idx2]
      t2 = @tone[idx2]

      if m2 == MAT_EMPTY
        t2 = ((x1 * 7 + y1 * 13) & 3)
      end

      @mat[idx1]   = m2
      @life[idx1]  = l2
      @tone[idx1]  = t2
      @stamp[idx1] = @tick

      @mat[idx2]   = m1
      @life[idx2]  = l1
      @tone[idx2]  = t1
      @stamp[idx2] = @tick

      @world_img.set_pixel(x1, y1, @palette[(m2 << 2) + t2])
      @world_img.set_pixel(x2, y2, @palette[(m1 << 2) + t1])

      wake_cell(x1, y1)
      wake_cell(x2, y2)
      @moved_pixels += 2
    end

    def clear_world
      @fp_count = 0
      @pr_count = 0
      y = 0
      while y < SIM_H
        x = 0
        while x < SIM_W
          idx = y * SIM_W + x
          if x <= 2 || x >= SIM_W - 3 || y <= 2 || y >= SIM_H - 4
            m = MAT_STONE
            t = fast_rand(4)
          else
            m = MAT_EMPTY
            t = ((x * 7 + y * 13) & 3)
          end
          @mat[idx] = m
          @life[idx] = 0
          @tone[idx] = t
          @stamp[idx] = 0
          @world_img.set_pixel(x, y, @palette[(m << 2) + t])
          x += 1
        end
        y += 1
      end
      @px = 160.0
      @py = 190.0
      @pvx = 0.0
      @pvy = 0.0
      wake_all_chunks
    end

    def fill_rect_mat(x0, y0, w, h, mat, life = 0)
      y = y0
      y_end = y0 + h
      x_end = x0 + w
      while y < y_end
        if y >= 0 && y < SIM_H
          x = x0
          while x < x_end
            if x >= 0 && x < SIM_W
              set_cell(x, y, mat, life)
            end
            x += 1
          end
        end
        y += 1
      end
    end

    def fill_circle_mat(cx, cy, r, mat, overwrite_solid: true)
      r2 = r * r
      dy = -r
      while dy <= r
        py = cy + dy
        if py > 1 && py < SIM_H - 2
          dx = -r
          while dx <= r
            if dx * dx + dy * dy <= r2
              px = cx + dx
              if px > 1 && px < SIM_W - 2
                cur = @mat[py * SIM_W + px]
                if overwrite_solid || cur == MAT_EMPTY || cur >= MAT_FIRE
                  life = (mat == MAT_FIRE) ? (22 + fast_rand(25)) : 0
                  set_cell(px, py, mat, life)
                end
              end
            end
            dx += 1
          end
        end
        dy += 1
      end
    end

    # Noita 風の仕掛け満載な地下錬金術洞窟を自動生成
    def generate_cavern(seed_offset = 0)
      @rng = (0x2468ACE1 + (seed_offset & 1023) * 97531) & 0x7FFFFFFF
      @fp_count = 0
      @pr_count = 0
      ph1 = seed_offset * 1.1
      ph2 = seed_offset * 0.7

      # 1. 洞窟の岩盤シルエットと鍾乳石・地面を生成
      y = 0
      while y < SIM_H
        x = 0
        while x < SIM_W
          fx = x.to_f
          ceil_h = 16.0 + Math.sin(fx * 0.045 + ph1) * 7.0 + Math.cos(fx * 0.13 - ph2) * 4.5
          floor_y = 206.0 + Math.sin(fx * 0.032 + ph2) * 14.0 + Math.cos(fx * 0.09 + ph1) * 5.0

          # 中央〜右に地下湖の窪みを作る
          if x > 135 && x < 290
            lake_dip = Math.sin((fx - 135.0) / 155.0 * Math::PI) * 18.0
            floor_y += lake_dip
          end

          is_rock = (x <= 3 || x >= SIM_W - 4 || y <= ceil_h.to_i || y >= floor_y.to_i || y >= SIM_H - 4)

          # 中段の岩棚 (左側と右側)
          if !is_rock && x >= 12 && x <= 105
            ledge_y = 105 + (Math.sin(fx * 0.08 + ph1) * 4.0).to_i
            is_rock = true if y >= ledge_y && y <= ledge_y + 8
          end
          if !is_rock && x >= 215 && x <= 308
            ledge2_y = 96 + (Math.cos(fx * 0.07) * 4.0).to_i
            is_rock = true if y >= ledge2_y && y <= ledge2_y + 8
          end

          idx = y * SIM_W + x
          if is_rock
            m = MAT_STONE
            t = fast_rand(4)
          else
            m = MAT_EMPTY
            t = ((x * 7 + y * 13) & 3)
          end
          @mat[idx] = m
          @life[idx] = 0
          @tone[idx] = t
          @stamp[idx] = 0
          @world_img.set_pixel(x, y, @palette[(m << 2) + t])
          x += 1
        end
        y += 1
      end

      # 2. 左上の溶岩だまり + 木製の堰 (木を燃やすか撃ち抜くと溶岩が滝のように流れ落ちる！)
      fill_rect_mat(68, 66, 36, 36, MAT_EMPTY)
      fill_rect_mat(64, 68, 4, 34, MAT_STONE)
      fill_rect_mat(104, 72, 4, 30, MAT_WOOD) # 燃える木のゲート！
      fill_rect_mat(68, 98, 40, 5, MAT_WOOD)  # 燃える木の底板！
      fill_rect_mat(69, 76, 34, 21, MAT_LAVA)

      # 3. 右上の高所貯水タンク (木の床・堰を撃ち抜くと大洪水が流れ落ちて消火＆溶岩を黒曜石に固める！)
      fill_rect_mat(232, 62, 42, 30, MAT_EMPTY)
      fill_rect_mat(228, 66, 4, 26, MAT_WOOD) # 燃える・壊せる木のゲート！
      fill_rect_mat(274, 64, 4, 28, MAT_STONE)
      fill_rect_mat(228, 92, 50, 4, MAT_WOOD)
      fill_rect_mat(233, 70, 40, 21, MAT_WATER)

      # 4. 中央の木製吊り橋 & 火薬樽 + 砂山
      fill_rect_mat(108, 138, 96, 4, MAT_WOOD)
      fill_rect_mat(116, 142, 3, 22, MAT_WOOD)
      fill_rect_mat(192, 142, 3, 22, MAT_WOOD)

      # 橋の上の火薬樽 2 基
      fill_rect_mat(132, 124, 14, 14, MAT_WOOD)
      fill_rect_mat(134, 126, 10, 10, MAT_GUNPOWDER)

      fill_rect_mat(168, 124, 16, 14, MAT_WOOD)
      fill_rect_mat(170, 126, 12, 10, MAT_GUNPOWDER)

      # 左下スロープの砂の堆積
      fill_circle_mat(64, 182, 18, MAT_SAND, overwrite_solid: false)
      fill_circle_mat(92, 188, 14, MAT_SAND, overwrite_solid: false)

      # 5. 地下湖 (下層に水、その水面に浮く油の層！)
      y = 194
      while y < 232
        x = 138
        while x < 288
          if @mat[y * SIM_W + x] == MAT_EMPTY
            if y < 201
              set_cell(x, y, MAT_OIL)
            else
              set_cell(x, y, MAT_WATER)
            end
          end
          x += 1
        end
        y += 1
      end

      # プレイヤー初期配置 (左側岩棚の安全なスタート地点)
      @px = 34.0
      @py = 92.0
      @pvx = 0.0
      @pvy = 0.0
      @pjet_fuel = 100.0
      @moved_pixels = 0
      wake_all_chunks
    end

    def regenerate_next
      @seed_index += 1
      generate_cavern(@seed_index)
    end

    # 弾道飛散ピクセルの追加
    def spawn_flying(x, y, vx, vy, mat, tone, life = 90)
      return if @fp_count >= MAX_FLYING

      i = @fp_count
      @fp_x[i] = x.to_f
      @fp_y[i] = y.to_f
      @fp_vx[i] = vx
      @fp_vy[i] = vy
      @fp_mat[i] = mat
      @fp_tone[i] = tone & 3
      @fp_life[i] = life
      @fp_count = i + 1
    end

    # 魔法弾の追加
    def spawn_projectile(x, y, vx, vy, kind, life = 120)
      return if @pr_count >= MAX_PROJ

      i = @pr_count
      @pr_x[i] = x
      @pr_y[i] = y
      @pr_vx[i] = vx
      @pr_vy[i] = vy
      @pr_kind[i] = kind
      @pr_life[i] = life
      @pr_count = i + 1
    end

    def queue_explosion(cx, cy, radius)
      @exp_x << cx
      @exp_y << cy
      @exp_r << radius
    end

    def process_explosions
      idx_e = 0
      while idx_e < @exp_x.length
        cx = @exp_x[idx_e]
        cy = @exp_y[idx_e]
        r  = @exp_r[idx_e]
        idx_e += 1

        @sounds.play_boom
        @shake_timer = 12 if @shake_timer < 12

        r2 = r * r
        core_r2 = (r * 0.58) * (r * 0.58)
        dy = -r
        while dy <= r
          py = cy + dy
          if py > 2 && py < SIM_H - 3
            dx = -r
            while dx <= r
              d2 = dx * dx + dy * dy
              if d2 <= r2
                px = cx + dx
                if px > 2 && px < SIM_W - 3
                  cidx = py * SIM_W + px
                  m = @mat[cidx]
                  t = @tone[cidx]

                  if m == MAT_GUNPOWDER
                    # 連鎖誘爆！
                    set_cell(px, py, MAT_FIRE, 28 + fast_rand(20))
                    if fast_rand(3) == 0 && @exp_x.length < 24
                      queue_explosion(px, py, 10 + fast_rand(5))
                    end
                  elsif m == MAT_STONE
                    # 中心部の強い爆風のみ岩盤を削り、破片を飛ばす
                    if d2 <= core_r2 && fast_rand(100) < 65
                      set_cell(px, py, MAT_FIRE, 16 + fast_rand(14))
                      if fast_rand(4) == 0
                        ang = Math.atan2(dy.to_f, dx.to_f) + (fast_rand(40) - 20) * 0.02
                        spd = 1.4 + fast_rand(25) * 0.1
                        spawn_flying(px, py, Math.cos(ang) * spd, Math.sin(ang) * spd - 0.8, MAT_SAND, t, 80)
                      end
                    end
                  elsif m != MAT_EMPTY
                    # 砂・水・油・溶岩・木材などを外向きに弾き飛ばす！
                    if fast_rand(100) < 42 && m != MAT_FIRE && m != MAT_SMOKE
                      ang = Math.atan2(dy.to_f, dx.to_f) + (fast_rand(50) - 25) * 0.02
                      spd = 1.5 + fast_rand(30) * 0.12
                      fly_mat = (m == MAT_WOOD) ? MAT_FIRE : m
                      spawn_flying(px, py, Math.cos(ang) * spd, Math.sin(ang) * spd - 1.0, fly_mat, t, 95)
                    end
                    if fast_rand(3) == 0
                      set_cell(px, py, MAT_SMOKE, 35 + fast_rand(30))
                    else
                      set_cell(px, py, MAT_FIRE, 20 + fast_rand(25))
                    end
                  elsif fast_rand(100) < 55
                    set_cell(px, py, MAT_FIRE, 15 + fast_rand(20))
                  end
                end
              end
              dx += 1
            end
          end
          dy += 1
        end
      end

      @exp_x.clear
      @exp_y.clear
      @exp_r.clear
    end

    # ==========================================================================
    # マテリアル別セル物理・化学反応更新
    # ==========================================================================
    def update_powder(x, y, idx, m)
      # 火薬の引火チェック (隣接4方向)
      if m == MAT_GUNPOWDER
        if (y > 0 && (@mat[idx - SIM_W] == MAT_FIRE || @mat[idx - SIM_W] == MAT_LAVA)) ||
           (y < SIM_H - 1 && (@mat[idx + SIM_W] == MAT_FIRE || @mat[idx + SIM_W] == MAT_LAVA)) ||
           (x > 0 && (@mat[idx - 1] == MAT_FIRE || @mat[idx - 1] == MAT_LAVA)) ||
           (x < SIM_W - 1 && (@mat[idx + 1] == MAT_FIRE || @mat[idx + 1] == MAT_LAVA))
          set_cell(x, y, MAT_FIRE, 30)
          queue_explosion(x, y, 13) if @exp_x.length < 24
          return
        end
      end

      return if y >= SIM_H - 1

      my_d = @density[m]
      below_idx = idx + SIM_W
      bm = @mat[below_idx]
      if bm == MAT_EMPTY || (@density[bm] < my_d && bm != MAT_STONE && bm != MAT_WOOD)
        swap_cells(x, y, idx, x, y + 1, below_idx)
        return
      end

      # 斜め下へ崩れ落ちる (安息角)
      dir = (fast_rand(2) == 0) ? -1 : 1
      nx1 = x + dir
      if nx1 >= 0 && nx1 < SIM_W
        d1_idx = below_idx + dir
        dm1 = @mat[d1_idx]
        if dm1 == MAT_EMPTY || (@density[dm1] < my_d && dm1 != MAT_STONE && dm1 != MAT_WOOD)
          swap_cells(x, y, idx, nx1, y + 1, d1_idx)
          return
        end
      end

      nx2 = x - dir
      if nx2 >= 0 && nx2 < SIM_W
        d2_idx = below_idx - dir
        dm2 = @mat[d2_idx]
        if dm2 == MAT_EMPTY || (@density[dm2] < my_d && dm2 != MAT_STONE && dm2 != MAT_WOOD)
          swap_cells(x, y, idx, nx2, y + 1, d2_idx)
        end
      end
    end

    def update_liquid(x, y, idx, m, spread)
      # 1. 液体固有の化学反応チェック (4近傍インライン判定で高速処理)
      if m == MAT_OIL
        # 火・溶岩に触れると急速引火！
        if (y > 0 && (@mat[idx - SIM_W] == MAT_FIRE || @mat[idx - SIM_W] == MAT_LAVA)) ||
           (y < SIM_H - 1 && (@mat[idx + SIM_W] == MAT_FIRE || @mat[idx + SIM_W] == MAT_LAVA)) ||
           (x > 0 && (@mat[idx - 1] == MAT_FIRE || @mat[idx - 1] == MAT_LAVA)) ||
           (x < SIM_W - 1 && (@mat[idx + 1] == MAT_FIRE || @mat[idx + 1] == MAT_LAVA))
          set_cell(x, y, MAT_FIRE, 36 + fast_rand(25))
          if y > 0 && @mat[idx - SIM_W] == MAT_EMPTY && fast_rand(2) == 0
            set_cell(x, y - 1, MAT_SMOKE, 45 + fast_rand(30))
          end
          return
        end
      elsif m == MAT_LAVA
        # 表面に空気に触れている溶岩のみ火の粉・ゆらめきを出す
        exposed = (y > 0 && @mat[idx - SIM_W] == MAT_EMPTY)
        if exposed && fast_rand(90) == 0
          set_cell(x, y - 1, MAT_FIRE, 14 + fast_rand(12))
        end

        # 4近傍の水・木材・油・火薬との反応
        di = 0
        while di < 4
          nx = x + @acid_dx[di]
          ny = y + @acid_dy[di]
          if nx >= 0 && nx < SIM_W && ny >= 0 && ny < SIM_H
            nidx = ny * SIM_W + nx
            nm = @mat[nidx]
            if nm == MAT_WATER
              set_cell(x, y, MAT_STONE)
              set_cell(nx, ny, MAT_STEAM, 75 + fast_rand(40))
              @sounds.play_sizzle
              return
            elsif nm == MAT_WOOD && @life[nidx] == 0 && fast_rand(6) == 0
              @life[nidx] = 1
              @world_img.set_pixel(nx, ny, @burnt_wood_col)
              wake_cell(nx, ny)
            elsif nm == MAT_OIL
              set_cell(nx, ny, MAT_FIRE, 38 + fast_rand(20))
            elsif nm == MAT_GUNPOWDER
              set_cell(nx, ny, MAT_FIRE, 30)
              queue_explosion(nx, ny, 13) if @exp_x.length < 24
            end
          end
          di += 1
        end
      elsif m == MAT_ACID
        # 強酸: 隣接する岩・木・砂・火薬を腐食溶解させる
        di = 0
        while di < 4
          nx = x + @acid_dx[di]
          ny = y + @acid_dy[di]
          if nx > 2 && nx < SIM_W - 3 && ny > 2 && ny < SIM_H - 3
            nidx = ny * SIM_W + nx
            nm = @mat[nidx]
            if (nm == MAT_STONE || nm == MAT_WOOD || nm == MAT_SAND || nm == MAT_GUNPOWDER) && fast_rand(6) == 0
              set_cell(nx, ny, MAT_SMOKE, 28 + fast_rand(20))
              @sounds.play_sizzle if fast_rand(4) == 0
              if fast_rand(2) == 0
                set_cell(x, y, MAT_EMPTY)
                return
              end
            end
          end
          di += 1
        end
      end

      # 溶岩の高粘度ウェイト: 動ける隙間が周囲にある場合のみ次フレームへ持ち越す
      my_d = @density[m]
      if m == MAT_LAVA && (((@frame + x + y) & 1) == 1)
        can_flow = (y < SIM_H - 1 && (@mat[idx + SIM_W] == MAT_EMPTY || @density[@mat[idx + SIM_W]] < my_d)) ||
                   (x > 0 && @mat[idx - 1] == MAT_EMPTY) ||
                   (x < SIM_W - 1 && @mat[idx + 1] == MAT_EMPTY)
        wake_cell(x, y) if can_flow
        return
      end

      # 2. 重力落下 & 密度差置換 (水は油の下に潜る)
      if y < SIM_H - 1
        below_idx = idx + SIM_W
        bm = @mat[below_idx]
        if bm == MAT_EMPTY || (@density[bm] < my_d && bm != MAT_STONE && bm != MAT_WOOD)
          @life[idx] = 0
          swap_cells(x, y, idx, x, y + 1, below_idx)
          return
        end

        dir = (fast_rand(2) == 0) ? -1 : 1
        nx1 = x + dir
        if nx1 >= 0 && nx1 < SIM_W
          d1_idx = below_idx + dir
          dm1 = @mat[d1_idx]
          if dm1 == MAT_EMPTY || (@density[dm1] < my_d && dm1 != MAT_STONE && dm1 != MAT_WOOD)
            @life[idx] = 0
            swap_cells(x, y, idx, nx1, y + 1, d1_idx)
            return
          end
        end

        nx2 = x - dir
        if nx2 >= 0 && nx2 < SIM_W
          d2_idx = below_idx - dir
          dm2 = @mat[d2_idx]
          if dm2 == MAT_EMPTY || (@density[dm2] < my_d && dm2 != MAT_STONE && dm2 != MAT_WOOD)
            @life[idx] = 0
            swap_cells(x, y, idx, nx2, y + 1, d2_idx)
            return
          end
        end
      end

      # 左右どちらも空いていなければ内部埋没セルなので即終了 (チャンクスリープに入る)
      left_open  = (x > 0 && @mat[idx - 1] == MAT_EMPTY)
      right_open = (x < SIM_W - 1 && @mat[idx + 1] == MAT_EMPTY)
      if !left_open && !right_open
        @life[idx] = 0
        return
      end

      # 水面の1px端数セルが器の中で永久に往復し続けないよう、同一段での連続横滑りを減衰鎮静化する
      state = @life[idx]
      h_steps = state >> 2
      return if h_steps >= 14

      dir_hint = state & 3
      dir = if left_open && !right_open
              -1
            elsif right_open && !left_open
              1
            elsif dir_hint == 1
              -1
            elsif dir_hint == 2
              1
            else
              (fast_rand(2) == 0) ? -1 : 1
            end

      best_x = x + dir
      step = 2
      while step <= spread
        tx = x + dir * step
        break if tx < 0 || tx >= SIM_W || @mat[y * SIM_W + tx] != MAT_EMPTY

        best_x = tx
        step += 1
      end

      new_hint = (dir < 0) ? 1 : 2
      @life[idx] = ((h_steps + 1) << 2) | new_hint
      swap_cells(x, y, idx, best_x, y, y * SIM_W + best_x)
    end

    def update_wood(x, y, idx)
      burn = @life[idx]
      if burn == 0
        # 隣接に炎か溶岩があれば着火
        if (y > 0 && (@mat[idx - SIM_W] == MAT_FIRE || @mat[idx - SIM_W] == MAT_LAVA)) ||
           (y < SIM_H - 1 && (@mat[idx + SIM_W] == MAT_FIRE || @mat[idx + SIM_W] == MAT_LAVA)) ||
           (x > 0 && (@mat[idx - 1] == MAT_FIRE || @mat[idx - 1] == MAT_LAVA)) ||
           (x < SIM_W - 1 && (@mat[idx + 1] == MAT_FIRE || @mat[idx + 1] == MAT_LAVA))
          if fast_rand(10) == 0
            @life[idx] = 1
            @tone[idx] = 3 # 焦げ色へ
            @world_img.set_pixel(x, y, @burnt_wood_col)
            wake_cell(x, y)
          end
        end
        return
      end

      # 燃焼中: 水に触れたら消火、それ以外は炎を吹き出しながら燃え尽きる
      if (y > 0 && @mat[idx - SIM_W] == MAT_WATER) ||
         (y < SIM_H - 1 && @mat[idx + SIM_W] == MAT_WATER) ||
         (x > 0 && @mat[idx - 1] == MAT_WATER) ||
         (x < SIM_W - 1 && @mat[idx + 1] == MAT_WATER)
        @life[idx] = 0
        return
      end

      burn += 1
      @life[idx] = burn
      wake_cell(x, y)

      if y > 0 && @mat[idx - SIM_W] == MAT_EMPTY && fast_rand(3) == 0
        set_cell(x, y - 1, MAT_FIRE, 18 + fast_rand(18))
      end

      # 隣の木材へ延焼
      if (burn & 15) == 0
        nx = x + fast_rand(3) - 1
        ny = y + fast_rand(3) - 1
        if nx >= 0 && nx < SIM_W && ny >= 0 && ny < SIM_H
          nidx = ny * SIM_W + nx
          if @mat[nidx] == MAT_WOOD && @life[nidx] == 0 && fast_rand(3) == 0
            @life[nidx] = 1
            @world_img.set_pixel(nx, ny, @burnt_wood_col)
            wake_cell(nx, ny)
          end
        end
      end

      if burn > 85 + fast_rand(40)
        set_cell(x, y, MAT_FIRE, 18)
      end
    end

    def update_fire(x, y, idx)
      life = @life[idx] - 1
      if life <= 0
        if fast_rand(4) == 0
          set_cell(x, y, MAT_SMOKE, 26 + fast_rand(20))
        else
          set_cell(x, y, MAT_EMPTY)
        end
        return
      end

      @life[idx] = life
      # 残り寿命に応じた色温度グラデーション (白黄 -> 黄橙 -> 橙 -> 深紅)
      new_tone = if life > 26
                   3
                 elsif life > 16
                   2
                 elsif life > 8
                   1
                 else
                   0
                 end
      if @tone[idx] != new_tone
        @tone[idx] = new_tone
        @world_img.set_pixel(x, y, @palette[(MAT_FIRE << 2) + new_tone])
      end
      wake_cell(x, y)

      # 周囲への引火 & 水による消火
      nx = x + fast_rand(3) - 1
      ny = y + fast_rand(3) - 1
      if nx >= 0 && nx < SIM_W && ny >= 0 && ny < SIM_H
        nidx = ny * SIM_W + nx
        nm = @mat[nidx]
        if nm == MAT_WATER
          set_cell(x, y, MAT_STEAM, 45 + fast_rand(25))
          return
        elsif nm == MAT_OIL
          set_cell(nx, ny, MAT_FIRE, 38 + fast_rand(22))
        elsif nm == MAT_WOOD && @life[nidx] == 0 && fast_rand(5) == 0
          @life[nidx] = 1
          @world_img.set_pixel(nx, ny, @burnt_wood_col)
          wake_cell(nx, ny)
        elsif nm == MAT_GUNPOWDER
          set_cell(nx, ny, MAT_FIRE, 28)
          queue_explosion(nx, ny, 13) if @exp_x.length < 24
          return
        end
      end

      # ゆらめき上昇
      if y > 0 && fast_rand(3) != 0
        dx = fast_rand(3) - 1
        tx = x + dx
        if tx >= 0 && tx < SIM_W
          up_idx = (y - 1) * SIM_W + tx
          if @mat[up_idx] == MAT_EMPTY
            swap_cells(x, y, idx, tx, y - 1, up_idx)
          end
        end
      end
    end

    def update_gas(x, y, idx, m)
      life = @life[idx] - 1
      if life <= 0
        # 水蒸気は冷えると一定確率で水滴に凝結して雨のように戻る！
        if m == MAT_STEAM && fast_rand(5) == 0
          set_cell(x, y, MAT_WATER)
        else
          set_cell(x, y, MAT_EMPTY)
        end
        return
      end

      @life[idx] = life
      wake_cell(x, y)

      # 上昇または横拡散
      if y > 0 && fast_rand(3) != 0
        dx = fast_rand(3) - 1
        tx = x + dx
        if tx >= 0 && tx < SIM_W
          up_idx = (y - 1) * SIM_W + tx
          um = @mat[up_idx]
          if um == MAT_EMPTY || (um == MAT_WATER && fast_rand(2) == 0)
            swap_cells(x, y, idx, tx, y - 1, up_idx)
            return
          end
        end
      end

      dx = (fast_rand(2) == 0) ? -1 : 1
      tx = x + dx
      if tx >= 0 && tx < SIM_W
        sidx = y * SIM_W + tx
        if @mat[sidx] == MAT_EMPTY
          swap_cells(x, y, idx, tx, y, sidx)
        end
      end
    end

    # ==========================================================================
    # 弾道飛散ピクセル & 魔法弾 & プレイヤー物理
    # ==========================================================================
    def update_flying_pixels
      i = 0
      while i < @fp_count
        ox = @fp_x[i]
        oy = @fp_y[i]
        vx = @fp_vx[i] * 0.99
        vy = @fp_vy[i] + 0.14
        nx = ox + vx
        ny = oy + vy
        life = @fp_life[i] - 1

        ix = nx.to_i
        iy = ny.to_i
        settled = false

        if life <= 0 || ix <= 1 || ix >= SIM_W - 2 || iy <= 1 || iy >= SIM_H - 2
          settled = true
        else
           hit_m = @mat[iy * SIM_W + ix]
          if hit_m != MAT_EMPTY && hit_m != MAT_SMOKE && hit_m != MAT_STEAM
            settled = true
          end
        end

        if settled
          # 直前の空き座標に元のマテリアルピクセルとして再定着する
          sx = ox.to_i.clamp(2, SIM_W - 3)
          sy = oy.to_i.clamp(2, SIM_H - 3)
          if @mat[sy * SIM_W + sx] == MAT_EMPTY
            fm = @fp_mat[i]
            flife = (fm == MAT_FIRE) ? 20 : 0
            set_cell(sx, sy, fm, flife, @fp_tone[i])
          end
          last = @fp_count - 1
          if i < last
            @fp_x[i]    = @fp_x[last]
            @fp_y[i]    = @fp_y[last]
            @fp_vx[i]   = @fp_vx[last]
            @fp_vy[i]   = @fp_vy[last]
            @fp_mat[i]  = @fp_mat[last]
            @fp_tone[i] = @fp_tone[last]
            @fp_life[i] = @fp_life[last]
          end
          @fp_count = last
        else
          @fp_x[i] = nx
          @fp_y[i] = ny
          @fp_vx[i] = vx
          @fp_vy[i] = vy
          @fp_life[i] = life
          i += 1
        end
      end
    end

    def update_projectiles
      i = 0
      while i < @pr_count
        x = @pr_x[i]
        y = @pr_y[i]
        vx = @pr_vx[i]
        vy = @pr_vy[i] + 0.04
        kind = @pr_kind[i]
        life = @pr_life[i] - 1

        # 2サブステップで高速魔弾の壁すり抜けを防ぐ
        hit = false
        step = 0
        while step < 2
          x += vx * 0.5
          y += vy * 0.5
          ix = x.to_i
          iy = y.to_i

          if ix <= 2 || ix >= SIM_W - 3 || iy <= 2 || iy >= SIM_H - 3
            hit = true
            break
          end

          m = @mat[iy * SIM_W + ix]
          if m != MAT_EMPTY && m != MAT_FIRE && m != MAT_SMOKE && m != MAT_STEAM
            hit = true
            break
          end

          # 飛翔軌跡の火花
          if kind == TOOL_WAND_FIRE && fast_rand(2) == 0 && @mat[iy * SIM_W + ix] == MAT_EMPTY
            set_cell(ix, iy, MAT_FIRE, 10 + fast_rand(10))
          end
          step += 1
        end

        if hit || life <= 0
          ix = x.to_i.clamp(4, SIM_W - 5)
          iy = y.to_i.clamp(4, SIM_H - 5)
          if kind == TOOL_WAND_FIRE
            queue_explosion(ix, iy, 11)
          end
          last = @pr_count - 1
          if i < last
            @pr_x[i]    = @pr_x[last]
            @pr_y[i]    = @pr_y[last]
            @pr_vx[i]   = @pr_vx[last]
            @pr_vy[i]   = @pr_vy[last]
            @pr_kind[i] = @pr_kind[last]
            @pr_life[i] = @pr_life[last]
          end
          @pr_count = last
        else
          @pr_x[i] = x
          @pr_y[i] = y
          @pr_vx[i] = vx
          @pr_vy[i] = vy
          @pr_life[i] = life
          i += 1
        end
      end
    end

    def solid_for_player?(ix, iy)
      return true if ix < 2 || ix >= SIM_W - 2 || iy < 2 || iy >= SIM_H - 2

      m = @mat[iy * SIM_W + ix]
      m == MAT_STONE || m == MAT_WOOD || m == MAT_SAND || m == MAT_GUNPOWDER
    end

    # プレイヤーAABB: 横 [cx - 1.35, cx + 1.35), 縦 [cy - 7.8, cy) (cy が足裏の正確な連続Y座標)
    def player_box_blocked?(cx, cy)
      x0 = (cx - 1.35).floor
      x1 = (cx + 1.349).floor
      y0 = (cy - 7.8).floor
      y1 = (cy - 0.001).floor
      py = y0
      while py <= y1
        px = x0
        while px <= x1
          return true if solid_for_player?(px, py)
          px += 1
        end
        py += 1
      end
      false
    end

    # 描画と発射で完全共有する杖の根元・先端・角度 (シミュレーション座標系)
    def compute_wand_pose(mx_sim_f, my_sim_f)
      base_x = @px + @pfacing * 1.2
      base_y = @py - 4.2
      ang = Math.atan2(my_sim_f - base_y, mx_sim_f - base_x)
      cos_a = Math.cos(ang)
      sin_a = Math.sin(ang)

      # 杖先端が壁にめり込まないよう手元から先端(4.6セル先)までステップ確認
      dist = 1.0
      safe_d = 0.6
      while dist <= 4.6
        tx = (base_x + cos_a * dist).floor
        ty = (base_y + sin_a * dist).floor
        break if solid_for_player?(tx, ty)

        safe_d = dist
        dist += 0.9
      end

      tip_x = base_x + cos_a * safe_d
      tip_y = base_y + sin_a * safe_d
      [base_x, base_y, tip_x, tip_y, cos_a, sin_a]
    end

    def update_player(mx_sim_f)
      @pfacing = (mx_sim_f >= @px) ? 1 : -1
      @phurt_timer -= 1 if @phurt_timer > 0

      # 上から砂などが降ってきて足元が埋まった場合の軽い押し出し救済
      if player_box_blocked?(@px, @py)
        lift = 1
        while lift <= 3
          if !player_box_blocked?(@px, @py - lift.to_f)
            @py -= lift.to_f
            break
          end
          lift += 1
        end
      end

      move_x = 0.0
      move_x -= 1.0 if Input.key_pressed?(:a) || Input.key_pressed?(:left)
      move_x += 1.0 if Input.key_pressed?(:d) || Input.key_pressed?(:right)

      jet = Input.key_pressed?(:w) || Input.key_pressed?(:up) || Input.key_pressed?(:space)

      # 足元の液体・危険物判定
      foot_x = @px.floor.clamp(2, SIM_W - 3)
      foot_y = (@py - 1.5).floor.clamp(2, SIM_H - 3)
      in_mat = @mat[foot_y * SIM_W + foot_x]
      under_mat = @mat[@py.floor.clamp(2, SIM_H - 3) * SIM_W + foot_x]
      in_liquid = (in_mat == MAT_WATER || in_mat == MAT_OIL || in_mat == MAT_LAVA || in_mat == MAT_ACID)

      if (in_mat == MAT_LAVA || in_mat == MAT_ACID || in_mat == MAT_FIRE ||
          under_mat == MAT_LAVA || under_mat == MAT_ACID) && @phurt_timer == 0
        @phurt_timer = 22
        @pvy = -1.8
      end

      accel = in_liquid ? 0.14 : 0.24
      max_vx = in_liquid ? 0.85 : 1.35
      if move_x != 0.0
        @pvx = (@pvx + move_x * accel).clamp(-max_vx, max_vx)
      else
        @pvx *= 0.72
        @pvx = 0.0 if @pvx.abs < 0.03
      end

      # 浮遊レビテーション (ジェットパック)
      if jet && @pjet_fuel > 0.0
        @pvy = (@pvy - 0.26).clamp(-1.85, 2.5)
        @pjet_fuel = (@pjet_fuel - 0.85).clamp(0.0, 100.0)
        if (@frame & 1) == 0
          jx = (@px + fast_rand(3) - 1).floor.clamp(2, SIM_W - 3)
          jy = @py.floor.clamp(2, SIM_H - 3)
          if @mat[jy * SIM_W + jx] == MAT_EMPTY
            spawn_flying(jx, jy, (fast_rand(20) - 10) * 0.03, 0.7 + fast_rand(10) * 0.05, MAT_SMOKE, 3, 14)
          end
        end
      else
        grav = in_liquid ? 0.05 : 0.13
        max_fall = in_liquid ? 0.9 : 2.6
        @pvy = (@pvy + grav).clamp(-2.5, max_fall)
        if @pgrounded
          @pjet_fuel = (@pjet_fuel + 2.5).clamp(0.0, 100.0)
        elsif !jet
          @pjet_fuel = (@pjet_fuel + 0.45).clamp(0.0, 100.0)
        end
      end

      # 水平移動 + 最大3px段差オートステップ (Noitaらしい滑らかな洞窟歩行)
      nx = (@px + @pvx).clamp(4.0, SIM_W - 5.0)
      if !player_box_blocked?(nx, @py)
        @px = nx
      else
        stepped = false
        step_h = 1
        while step_h <= 3
          if !player_box_blocked?(nx, @py - step_h.to_f)
            @px = nx
            @py -= step_h.to_f
            stepped = true
            break
          end
          step_h += 1
        end
        @pvx = 0.0 unless stepped
      end

      # 垂直移動 (0.1セル精度で足場の上端へピタッと接地させる)
      @pgrounded = false
      ny = (@py + @pvy).clamp(10.0, SIM_H - 3.0)
      if !player_box_blocked?(@px, ny)
        @py = ny
      else
        step_dir = (@pvy >= 0.0) ? 0.1 : -0.1
        steps = 0
        while steps < 30 && !player_box_blocked?(@px, @py + step_dir)
          @py += step_dir
          steps += 1
        end
        if @pvy > 0.0
          # セル境界(整数)に近ければピタッとスナップして描画抖動を防ぐ
          snap_y = @py.round.to_f
          @py = snap_y if (snap_y - @py).abs < 0.15 && !player_box_blocked?(@px, snap_y)
          @pgrounded = true
        end
        @pvy = 0.0
      end

      # 液体中を動いたときの水しぶき
      if in_liquid && (@pvx.abs > 0.5 || @pvy.abs > 0.7) && fast_rand(3) == 0
        sy = (foot_y - 3).clamp(2, SIM_H - 3)
        if @mat[sy * SIM_W + foot_x] == MAT_EMPTY
          spawn_flying(foot_x, sy, -@pvx * 0.6 + (fast_rand(10) - 5) * 0.08, -1.1, in_mat, fast_rand(4), 35)
        end
      end
    end

    def apply_tool_input(mx_sim_f, my_sim_f, mx_sim, my_sim)
      @wand_cooldown -= 1 if @wand_cooldown > 0

      # 上部 HUD パレット上のクリック判定
      if @hud_visible && Input.mouse_y < 40
        if Input.mouse_push?(:left)
          bx = ((Input.mouse_x - 12.0) / 76.0).floor
          if bx >= 0 && bx < 10
            @tool = bx
          end
        end
        return
      end

      # 右クリック: 掘削イレーサー (空間削り取り)
      if Input.mouse_pressed?(:right)
        fill_circle_mat(mx_sim, my_sim, @brush_radius, MAT_EMPTY, overwrite_solid: true)
        return
      end

      return unless Input.mouse_pressed?(:left)

      if @tool == TOOL_WAND_FIRE
        if @wand_cooldown <= 0
          _bx, _by, tip_x, tip_y, cos_a, sin_a = compute_wand_pose(mx_sim_f, my_sim_f)
          spd = 3.6
          spawn_projectile(tip_x, tip_y, cos_a * spd, sin_a * spd, TOOL_WAND_FIRE, 110)
          @pvx -= cos_a * 0.25
          @wand_cooldown = 10
          @sounds.play_fire
        end
      elsif @tool == TOOL_WAND_WATER
        _bx, _by, tip_x, tip_y, cos_a, sin_a = compute_wand_pose(mx_sim_f, my_sim_f)
        base_ang = Math.atan2(sin_a, cos_a)
        n = 0
        while n < 4
          sang = base_ang + (fast_rand(30) - 15) * 0.008
          spd = 2.4 + fast_rand(16) * 0.08
          spawn_flying(tip_x, tip_y, Math.cos(sang) * spd, Math.sin(sang) * spd - 0.12, MAT_WATER, fast_rand(4), 100)
          n += 1
        end
        @sounds.play_jet
      else
        # ブラシ直接配置モード
        mat = case @tool
              when TOOL_SAND      then MAT_SAND
              when TOOL_WATER     then MAT_WATER
              when TOOL_OIL       then MAT_OIL
              when TOOL_GUNPOWDER then MAT_GUNPOWDER
              when TOOL_LAVA      then MAT_LAVA
              when TOOL_ACID      then MAT_ACID
              when TOOL_WOOD      then MAT_WOOD
              when TOOL_STONE     then MAT_STONE
              else MAT_SAND
              end
        solid_brush = (mat == MAT_WOOD || mat == MAT_STONE)
        if solid_brush
          fill_circle_mat(mx_sim, my_sim, @brush_radius, mat, overwrite_solid: true)
        else
          # 粉体・液体はサラサラと気持ちよく散布する
          r = @brush_radius
          r2 = r * r
          dy = -r
          while dy <= r
            py = my_sim + dy
            if py > 2 && py < SIM_H - 3
              dx = -r
              while dx <= r
                if dx * dx + dy * dy <= r2 && fast_rand(100) < 55
                  px = mx_sim + dx
                  if px > 2 && px < SIM_W - 3 && @mat[py * SIM_W + px] == MAT_EMPTY
                    set_cell(px, py, mat, 0)
                  end
                end
                dx += 1
              end
            end
            dy += 1
          end
        end
      end
    end

    # ==========================================================================
    # フレーム更新メイン
    # ==========================================================================
    def update
      @frame += 1

      # キーボードショートカット
      @tool = TOOL_WAND_FIRE  if Input.key_push?(:num1)
      @tool = TOOL_WAND_WATER if Input.key_push?(:num2)
      @tool = TOOL_SAND       if Input.key_push?(:num3)
      @tool = TOOL_WATER      if Input.key_push?(:num4)
      @tool = TOOL_OIL        if Input.key_push?(:num5)
      @tool = TOOL_GUNPOWDER  if Input.key_push?(:num6)
      @tool = TOOL_LAVA       if Input.key_push?(:num7)
      @tool = TOOL_ACID       if Input.key_push?(:num8)
      @tool = TOOL_WOOD       if Input.key_push?(:num9)
      @tool = TOOL_STONE      if Input.key_push?(:num0)

      @glow_enabled = !@glow_enabled if Input.key_push?(:g)
      @hud_visible  = !@hud_visible  if Input.key_push?(:h)
      @paused       = !@paused       if Input.key_push?(:p)
      regenerate_next if Input.key_push?(:r)
      clear_world     if Input.key_push?(:c)

      wheel = Input.mouse_wheel
      if wheel > 0 || Input.key_push?(:right_bracket)
        @brush_radius = (@brush_radius + 1).clamp(1, 14)
      elsif wheel < 0 || Input.key_push?(:left_bracket)
        @brush_radius = (@brush_radius - 1).clamp(1, 14)
      end

      mx_sim_f = Input.mouse_x / PIXEL_SCALE.to_f
      my_sim_f = Input.mouse_y / PIXEL_SCALE.to_f
      mx_sim = mx_sim_f.floor.clamp(2, SIM_W - 3)
      my_sim = my_sim_f.floor.clamp(2, SIM_H - 3)

      apply_tool_input(mx_sim_f, my_sim_f, mx_sim, my_sim)
      return if @paused

      t0 = Window.real_time
      @tick += 1
      @moved_pixels = 0

      update_player(mx_sim_f)
      update_projectiles
      process_explosions if @exp_x.length > 0
      update_flying_pixels

      # チャンク状態スワップ
      active_cnt = 0
      ci = 0
      while ci < TOTAL_CHUNKS
        a = @chunk_next[ci]
        @chunk_active[ci] = a
        @chunk_next[ci] = 0
        active_cnt += 1 if a != 0
        ci += 1
      end
      @active_chunk_count = active_cnt

      # 下チャンクから上チャンクへ、左右交互走査 (対称な崩落・水流を実現)
      flip_x = ((@frame & 1) == 1)
      cy = CHUNKS_Y - 1
      while cy >= 0
        cx_step = 0
        while cx_step < CHUNKS_X
          cx = flip_x ? (CHUNKS_X - 1 - cx_step) : cx_step
          if @chunk_active[cy * CHUNKS_X + cx] != 0
            y_start = cy * CHUNK_SIZE + (CHUNK_SIZE - 1)
            y_end   = cy * CHUNK_SIZE
            x_base  = cx * CHUNK_SIZE

            y = y_start
            while y >= y_end
              lx = 0
              while lx < CHUNK_SIZE
                x = flip_x ? (x_base + 15 - lx) : (x_base + lx)
                idx = y * SIM_W + x
                if @stamp[idx] != @tick
                  m = @mat[idx]
                  if m >= MAT_SAND
                    if m == MAT_SAND || m == MAT_GUNPOWDER
                      update_powder(x, y, idx, m)
                    elsif m == MAT_WATER
                      update_liquid(x, y, idx, m, 5)
                    elsif m == MAT_OIL
                      update_liquid(x, y, idx, m, 4)
                    elsif m == MAT_LAVA
                      update_liquid(x, y, idx, m, 2)
                    elsif m == MAT_ACID
                      update_liquid(x, y, idx, m, 4)
                    elsif m == MAT_FIRE
                      update_fire(x, y, idx)
                    else
                      update_gas(x, y, idx, m)
                    end
                  elsif m == MAT_WOOD && @life[idx] > 0
                    update_wood(x, y, idx)
                  end
                end
                lx += 1
              end
              y -= 1
            end
          end
          cx_step += 1
        end
        cy -= 1
      end

      process_explosions if @exp_x.length > 0

      if @shake_timer > 0
        @shake_timer -= 1
        amp = @shake_timer * 0.7
        @shake_x = (fast_rand(200) - 100) * 0.01 * amp
        @shake_y = (fast_rand(200) - 100) * 0.01 * amp
      else
        @shake_x = 0.0
        @shake_y = 0.0
      end

      @sim_ms = (Window.real_time - t0) * 1000.0
    end

    # ==========================================================================
    # 描画
    # ==========================================================================
    def draw
      Window.clear([10, 11, 18, 255])

      ox = @shake_x
      oy = @shake_y

      # 1. 320x240 ワールドテクスチャを左上支点(pivot: :top_left)で 3x 拡大描画
      if @glow_enabled
        @glow_uniforms[:u_time] = @frame / 60.0
        Window.draw(ox, oy, @world_img, scale: PIXEL_SCALE.to_f, anchor: :top_left, pivot: :top_left,
                    shader: @glow_shader, uniforms: @glow_uniforms)
      else
        Window.draw(ox, oy, @world_img, scale: PIXEL_SCALE.to_f, anchor: :top_left, pivot: :top_left)
      end

      # 2. 空中の弾道飛散ピクセル (GPU バッチ矩形)
      i = 0
      while i < @fp_count
        sx = (@fp_x[i].floor * PIXEL_SCALE) + ox
        sy = (@fp_y[i].floor * PIXEL_SCALE) + oy
        col = @palette[(@fp_mat[i] << 2) + @fp_tone[i]]
        Window.draw_rect(sx, sy, PIXEL_SCALE, PIXEL_SCALE, color: col)
        i += 1
      end

      # 3. 飛翔中の魔弾
      i = 0
      while i < @pr_count
        sx = (@pr_x[i] * PIXEL_SCALE) + ox
        sy = (@pr_y[i] * PIXEL_SCALE) + oy
        Window.draw_circle(sx, sy, 9.0, color: [255, 130, 20, 110], blend: :add)
        Window.draw_circle(sx, sy, 4.5, color: [255, 240, 160, 255])
        i += 1
      end

      # 4. 錬金術師プレイヤー描画 (320x240 ドットに馴染むミニピクセルスプライト構成)
      draw_player(ox, oy)

      # 5. マウス照準 / ブラシプレビュー
      draw_cursor(ox, oy)

      # 6. HUD ツールバー & パフォーマンス統計
      draw_hud if @hud_visible
    end

    def draw_player(ox, oy)
      bx = (@px * PIXEL_SCALE).round + ox
      by = (@py * PIXEL_SCALE).round + oy
      s = PIXEL_SCALE

      robe_main = (@phurt_timer > 0 && ((@phurt_timer & 2) == 0)) ? [255, 90, 90, 255] : [132, 68, 185, 255]
      robe_dark = [88, 42, 132, 255]

      # ローブ胴体・裾 (足裏がちょうど by に一致)
      Window.draw_rect(bx - s * 1.5, by - s * 4, s * 3, s * 4, color: robe_main)
      Window.draw_rect(bx - s * 2.0, by - s * 1, s * 4, s * 1, color: robe_dark)
      # フード頭部
      Window.draw_rect(bx - s * 1.5, by - s * 7, s * 3, s * 3, color: robe_dark)
      Window.draw_rect(bx - s * 1.0, by - s * 8, s * 2, s * 1, color: robe_main)
      # 光る目
      eye_x = (@pfacing > 0) ? (bx + s * 0.2) : (bx - s * 1.0)
      Window.draw_rect(eye_x, by - s * 5.8, s * 0.8, s * 0.8, color: [255, 235, 110, 255])

      # マウス方向を向く魔法の杖 (発射処理と同一の compute_wand_pose 座標を使用)
      mx_sim_f = Input.mouse_x / PIXEL_SCALE.to_f
      my_sim_f = Input.mouse_y / PIXEL_SCALE.to_f
      wbx, wby, wtx, wty, _ca, _sa = compute_wand_pose(mx_sim_f, my_sim_f)
      wx = wbx * PIXEL_SCALE + ox
      wy = wby * PIXEL_SCALE + oy
      tip_x = wtx * PIXEL_SCALE + ox
      tip_y = wty * PIXEL_SCALE + oy
      Window.draw_line(wx, wy, tip_x, tip_y, color: [200, 150, 70, 255], width: 2.5)
      tip_col = (@tool == TOOL_WAND_WATER) ? [70, 200, 255, 255] : [255, 160, 40, 255]
      Window.draw_circle(tip_x, tip_y, 3.0, color: tip_col)

      # 頭上の浮遊マナゲージ (使用中のみ表示)
      if @pjet_fuel < 99.5
        gw = 22.0
        Window.draw_rect(bx - gw * 0.5, by - s * 10.0, gw, 3.5, color: [20, 24, 36, 200])
        Window.draw_rect(bx - gw * 0.5, by - s * 10.0, gw * (@pjet_fuel / 100.0), 3.5, color: [90, 210, 255, 240])
      end
    end

    def draw_cursor(ox, oy)
      return if @hud_visible && Input.mouse_y < 40

      mx_sim = (Input.mouse_x / PIXEL_SCALE.to_f).to_i
      my_sim = (Input.mouse_y / PIXEL_SCALE.to_f).to_i
      cx = mx_sim * PIXEL_SCALE + PIXEL_SCALE * 0.5 + ox
      cy = my_sim * PIXEL_SCALE + PIXEL_SCALE * 0.5 + oy

      if (@tool == TOOL_WAND_FIRE || @tool == TOOL_WAND_WATER) && !Input.mouse_pressed?(:right)
        # 杖のレティクル
        col = (@tool == TOOL_WAND_FIRE) ? [255, 160, 60, 210] : [80, 200, 255, 210]
        Window.draw_circle(cx, cy, 8.0, border_color: col, border_width: 1.5)
        Window.draw_line(cx - 12, cy, cx - 5, cy, color: col, width: 1.5)
        Window.draw_line(cx + 5, cy, cx + 12, cy, color: col, width: 1.5)
        Window.draw_line(cx, cy - 12, cx, cy - 5, color: col, width: 1.5)
        Window.draw_line(cx, cy + 5, cx, cy + 12, color: col, width: 1.5)
      else
        # ブラシ範囲サークル
        r_scr = (@brush_radius + 0.5) * PIXEL_SCALE
        bcol = Input.mouse_pressed?(:right) ? [255, 95, 95, 220] : [230, 240, 255, 180]
        Window.draw_circle(cx, cy, r_scr, border_color: bcol, border_width: 1.5)
      end
    end

    TOOL_LABELS = [
      "1:爆炎杖", "2:水流杖", "3:砂", "4:水", "5:油",
      "6:火薬", "7:溶岩", "8:強酸", "9:木材", "0:岩盤"
    ].freeze

    TOOL_SWATCHES = [
      [255, 130, 35, 255],  # 1:爆炎杖
      [70, 195, 255, 255],  # 2:水流杖
      [228, 194, 105, 255], # 3:砂
      [45, 135, 235, 255],  # 4:水
      [105, 75, 40, 255],   # 5:油
      [135, 65, 70, 255],   # 6:火薬
      [255, 110, 20, 255],  # 7:溶岩
      [80, 250, 75, 255],   # 8:強酸
      [138, 88, 46, 255],   # 9:木材
      [82, 86, 102, 255]    # 0:岩盤
    ].freeze

    def draw_hud
      # 上部パレットバー
      Window.draw_rect(0, 0, SCREEN_W, 40, color: [12, 14, 24, 215])
      Window.draw_line(0, 40, SCREEN_W, 40, color: [55, 68, 98, 200], width: 1.0)

      i = 0
      while i < 10
        bx = 12 + i * 76
        by = 6
        selected = (@tool == i)
        bg = selected ? [46, 62, 98, 245] : [22, 26, 40, 210]
        bd = selected ? [120, 215, 255, 255] : [55, 65, 90, 200]
        Window.draw_rect(bx, by, 72, 28, radius: 5.0, color: bg, border_color: bd, border_width: selected ? 1.8 : 1.0)
        Window.draw_rect(bx + 6, by + 7, 10, 14, radius: 2.0, color: TOOL_SWATCHES[i])
        Window.draw_text(bx + 19, by + 6, TOOL_LABELS[i], size: 12,
                         color: selected ? :white : [185, 198, 220, 255], font: Font.mplus)
        i += 1
      end

      # 右上パフォーマンスパネル
      stat_txt = "FPS:#{Window.fps.round(1)} | Sim:#{@sim_ms.round(2)}ms | Chunks:#{@active_chunk_count}/#{TOTAL_CHUNKS}"
      Window.draw_text(780, 7, "320x240 PIXEL PHYSICS", size: 11, color: [120, 210, 255, 255], font: Font.mplus)
      Window.draw_text(776, 21, stat_txt, size: 10, color: [165, 245, 185, 255], font: Font.mplus)

      # 下部コンパクト操作ガイド
      Window.draw_rect(10, SCREEN_H - 30, SCREEN_W - 20, 24, radius: 6.0, color: [12, 14, 24, 185])
      guide = "移動/浮遊:[WASD/矢印/Space]  左クリック:使用  右クリック:掘削  ホイール:サイズ(#{@brush_radius})  [R]:洞窟再生成  [C]:クリア  [G]:発光(#{@glow_enabled ? 'ON' : 'OFF'})  [P]:一時停止  [H]:HUD"
      Window.draw_text(20, SCREEN_H - 25, guide, size: 12, color: [200, 212, 235, 240], font: Font.mplus)
    end
  end
end

test_mode = !ENV["ZENOO_TEST_FRAMES"].nil? && !ENV["ZENOO_TEST_FRAMES"].empty?
sounds = PixelAlchemy::SoundBank.new(muted: test_mode)
sim    = PixelAlchemy::Simulator.new(sounds)

Window.loop(PixelAlchemy::SCREEN_W, PixelAlchemy::SCREEN_H,
            "Zenoo - Noita-Style 320x240 Pixel Physics Sandbox") do
  sim.update
  sim.draw
end
