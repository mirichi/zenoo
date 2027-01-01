# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ext/sound_effect'
require 'zenoo/ext/ui'
require 'zenoo/ext/particle'
require 'zenoo/ext/virtual_pad'
require 'zenoo/ext/scene'
require 'zenoo/ext/profiler'
require 'zenoo/ext/spatial_hash'

# 衝撃波 (Shockwave / Ripple Distortion) シェーダー
# ボス撃破地点から同心円状に空間が歪み、RGB分散と波面ハイライトが発生
SHOCKWAVE_FRAGMENT_SHADER = <<~'GLSL'
#version 330 core
in vec4 v_color;
in vec2 v_uv;
uniform sampler2D u_texture;
uniform vec2 u_center;  // 衝撃波の中心座標 (0.0〜1.0)
uniform float u_radius; // 波面の現在半径 (0.0〜1.5)
uniform float u_force;  // 歪みの強さ (0.0〜0.1)
out vec4 fragColor;

void main() {
    if (u_force <= 0.0001 || u_radius <= 0.0) {
        fragColor = texture(u_texture, v_uv);
        return;
    }

    vec2 aspect = vec2(1280.0 / 720.0, 1.0);
    vec2 diff = (v_uv - u_center) * aspect;
    float dist = length(diff);

    // 波面の幅
    float thickness = 0.12;

    if (dist >= u_radius - thickness && dist <= u_radius + thickness) {
        // -1.0 〜 +1.0
        float edge = (dist - u_radius) / thickness;
        // コサイン波による滑らかな山型
        float diff_factor = cos(edge * 1.5707963);
        diff_factor = diff_factor * diff_factor;

        vec2 dir = normalize(diff) / aspect;
        vec2 offset = dir * diff_factor * u_force;

        // 色収差 (RGB波長ごとの屈折率分散)
        float r = texture(u_texture, v_uv - offset * 1.15).r;
        float g = texture(u_texture, v_uv - offset).g;
        float b = texture(u_texture, v_uv - offset * 0.85).b;
        vec3 col = vec3(r, g, b);

        // 波面リングのハイライト発光
        col += vec3(0.12, 0.15, 0.20) * diff_factor;

        fragColor = vec4(col, 1.0);
    } else {
        fragColor = texture(u_texture, v_uv);
    }
}
GLSL

# レトロCRTブラウン管シェーダー (スキャンライン・樽型歪み・色収差・ビネット・受信障害グリッチ)
CRT_FRAGMENT_SHADER = <<~'GLSL'
#version 330 core
in vec4 v_color;
in vec2 v_uv;
uniform sampler2D u_texture;
uniform float u_time;
uniform float u_glitch; // 0.0 (通常) 〜 1.0 (最大グリッチ)
out vec4 fragColor;

// 樽型歪み (CRTブラウン管の曲面ガラス)
vec2 crt_curve(vec2 uv) {
    vec2 cc = uv - 0.5;
    float dist = dot(cc, cc);
    return 0.5 + cc * (1.0 + 0.12 * dist + 0.06 * dist * dist);
}

// 疑似乱数 (砂嵐ノイズ用)
float hash(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void main() {
    vec2 uv = crt_curve(v_uv);

    // 画面外は黒 (ベゼル枠)
    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
        fragColor = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }

    // --- 受信障害グリッチ演出 ---
    vec2 glitch_uv = uv;
    float chroma_offset = 0.0012;

    if (u_glitch > 0.001) {
        // 1. 水平テアリング (スキャンラインのブロック横ズレ)
        float tear_line = sin(uv.y * 35.0 + u_time * 18.0) * sin(uv.y * 80.0 - u_time * 25.0);
        float tear_trigger = step(0.60, abs(tear_line));
        float tear_shift = sin(u_time * 40.0 + uv.y * 100.0) * 0.035 * u_glitch;
        glitch_uv.x += tear_trigger * tear_shift;

        // 2. 水平ジッター (同期の乱れ)
        glitch_uv.x += (sin(u_time * 50.0 + uv.y * 200.0) * 0.004) * u_glitch;

        // 3. 垂直同期の乱れ (上下の微小揺れ)
        float v_jump = step(0.85, sin(u_time * 12.0)) * (sin(u_time * 30.0) * 0.02 * u_glitch);
        glitch_uv.y += v_jump;

        // 4. 色収差 (RGB分離) の大幅増大
        chroma_offset += u_glitch * 0.015;
    }

    // 色収差 (RGBチャンネル微小ズレ)
    float r = texture(u_texture, glitch_uv - vec2(chroma_offset, 0.0)).r;
    float g = texture(u_texture, glitch_uv).g;
    float b = texture(u_texture, glitch_uv + vec2(chroma_offset, 0.0)).b;
    vec3 col = vec3(r, g, b);

    // 砂嵐ノイズ (Static snow)
    if (u_glitch > 0.001) {
        float snow = hash(uv * 3.0 + vec2(u_time * 15.0, u_time * 37.0));
        col = mix(col, vec3(snow), u_glitch * 0.22);
    }

    // スキャンライン (黒い横走査線)
    // 240本の走査線 (レトロアーケード/CRTスタイル)
    float scan = sin(uv.y * 240.0 * 6.2831853);
    float scan_weight = clamp(0.5 + 0.5 * scan, 0.0, 1.0);
    float scan_dark = 0.20;
    if (u_glitch > 0.001) {
        scan_dark = mix(0.20, 0.05, u_glitch * abs(sin(u_time * 30.0)));
    }
    col *= mix(scan_dark, 1.15, pow(scan_weight, 0.75));

    // ブラウン管の微小発光 (黒い背景でも走査線の存在感が微かにわかる)
    col += vec3(0.010) * scan_weight;

    // ビネット (四隅の周辺減光)
    vec2 vig_uv = uv * (1.0 - uv.yx);
    float vig = vig_uv.x * vig_uv.y * 15.0;
    vig = clamp(pow(vig, 0.22), 0.0, 1.0);
    col *= vig;

    fragColor = vec4(col, 1.0);
}
GLSL


# 事前定義カラー定数
COLOR_ORANGE       = Color.new(255, 161, 0)
COLOR_HP_GRAY      = Color.new(130, 130, 130)
COLOR_GRID_DARK    = Color.new(50, 50, 60)
COLOR_MENU_BG      = Color.new(0, 0, 0, 180)
COLOR_BUTTON_HOVER = Color.new(70, 70, 80)

# ゲームデモ固有のプロファイラ表示色パレット
Zenoo::Profiler.set_colors(
  player:     Color.new(100, 220, 180), # ターコイズ (自機処理)
  missile:    Color.new(230, 110, 190), # ピンク/マゼンタ (ミサイル追尾)
  enemy_move: Color.new(255, 190, 60),  # ウォーム・イエロー (敵移動)
  separate:   Color.new(255, 95, 95),   # コーラル・レッド (敵押し出し)
  gc:         Color.new(160, 165, 175), # シルバーグレー (GC/クリーンアップ)
  hud:        Color.new(120, 220, 240), # スカイシアン (HUD描画)
  gui_text:   Color.new(235, 150, 255)  # 明るいパープル (GUIテキスト描画)
)
COLOR_TEXT_GRAY    = Color.new(140, 140, 140)
COLOR_PURPLE       = Color.new(210, 60, 255)
COLOR_EXP_GREEN    = Color.new(50, 255, 130)
COLOR_HEART_RED    = Color.new(255, 70, 90)
COLOR_EXP_BAR_BG      = Color.new(30, 40, 35)
COLOR_BOSS_HP         = Color.new(255, 60, 100)
COLOR_GOLD            = Color.new(255, 215, 60)
COLOR_MAGENTA         = Color.new(255, 70, 210)
COLOR_OVERDRIVE_BG    = Color.new(58, 42, 16, 235)
COLOR_OVERDRIVE_HOVER = Color.new(100, 70, 22, 245)
COLOR_CRIMSON         = Color.new(185, 18, 48)
COLOR_DARK_CORE       = Color.new(45, 5, 20)

# 画面 (タイトル / プレイ / ポーズ / レベルアップ / リザルト) は Zenoo::Scene で管理
# → 末尾の「7. シーン」を参照

# アップグレード種別数 (0..7)
UPGRADE_COUNT = 8

# オブジェクト上限 (描画キュー・メモリ保護)
MAX_DAMAGE_TEXTS = 60

# ==========================================
# 0. 効果音 (SoundEffect で起動時に波形生成)
# ==========================================
class Sfx
  SHOT      = 0
  HIT       = 1
  KILL      = 2
  EXPLODE   = 3
  GEM       = 4
  LEVELUP   = 5
  DAMAGE    = 6
  BOSS_KILL = 7
  HEAL      = 8
  SELECT    = 9
  LIGHTNING = 10
  OVERDRIVE = 11

  def initialize
    @sounds = [
      SoundEffect.sweep(1500, 700, 0.04, wave: :square, volume: 0.10),
      SoundEffect.tone(180, 0.03, wave: :square, volume: 0.12),
      SoundEffect.sweep(600, 120, 0.12, wave: :square, volume: 0.22),
      SoundEffect.noise(0.30, volume: 0.40, release: 0.25),
      SoundEffect.tone(1320, 0.05, wave: :triangle, volume: 0.22),
      SoundEffect.sweep(400, 1300, 0.35, wave: :square, volume: 0.25),
      SoundEffect.sweep(320, 50, 0.30, wave: :sawtooth, volume: 0.50),
      SoundEffect.noise(0.90, volume: 0.70, release: 0.70),
      SoundEffect.sweep(600, 1000, 0.20, wave: :triangle, volume: 0.35),
      SoundEffect.tone(880, 0.04, wave: :square, volume: 0.15),
      SoundEffect.sweep(2400, 420, 0.09, wave: :sawtooth, volume: 0.20),
      SoundEffect.sweep(300, 1800, 0.50, wave: :square, volume: 0.35)
    ]
    # 同一フレームでの多重再生を防ぐクールダウン (フレーム数)
    @cooldowns = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  end

  def tick
    i = 0
    while i < @cooldowns.size
      @cooldowns[i] -= 1 if @cooldowns[i] > 0
      i += 1
    end
  end

  def play(id, cooldown = 2)
    return if @cooldowns[id] > 0
    @cooldowns[id] = cooldown
    snd = @sounds[id]
    case id
    when SHOT
      # ショット音のピッチをわずかにランダム変化 (0.90 〜 1.10)
      snd.pitch = 1.0 + (rand(21) - 10).to_f * 0.01
    when KILL
      # 敵撃破音のピッチをわずかにランダム変化 (0.88 〜 1.12)
      snd.pitch = 1.0 + (rand(25) - 12).to_f * 0.01
    when EXPLODE
      # 爆発・エリート撃破音のピッチをわずかにランダム変化 (0.90 〜 1.10)
      snd.pitch = 1.0 + (rand(21) - 10).to_f * 0.01
    when GEM
      # スコア・ジェム取得音のピッチをわずかにランダム変化 (0.92 〜 1.12)
      snd.pitch = 1.0 + (rand(21) - 8).to_f * 0.01
    end
    snd.play
  end
end

# ==========================================
# 1. GPU パーティクル & テキストエフェクト
# ==========================================
# InstanceBuffer + GPU ステートレス・シェーダーによる超大量・上限フリーの演出プール
class GameParticleVfx
  def poly_emitter; @poly_emitter; end
  def spark_emitter; @spark_emitter; end
  def ring_emitter; @ring_emitter; end
  def star_emitter; @star_emitter; end

  def initialize
    # 1. ポリゴン破片プール (最大 16,000 個: 敵撃破・ミサイル爆煙・ジェット軌跡など、高速スピンする幾何学四角形)
    @poly_emitter = ParticleEmitter.new(
      0.0, 0.0,
      max_particles: 16_000,
      emitting: false,
      shape: :box,
      blend: :add,
      lifetime: 45.0, lifetime_var: 15.0,
      speed: 4.0, speed_var: 2.33, spread: 360.0,
      drag: 0.053,
      wobble_amp: 10.0, wobble_freq: 0.067,
      spin: 4.33, spin_var: 6.0,
      start_size: 11.0, end_size: 0.0, size_var: 0.35, size_curve: :ease_out,
      fade_in: 0.02, fade_out: 0.35, color_var: 20.0
    )

    # 2. 高速指向性スパークプール (最大 12,000 個: 着弾火花・マズルフラッシュ・大爆発の閃光針)
    @spark_emitter = ParticleEmitter.new(
      0.0, 0.0,
      max_particles: 12_000,
      emitting: false,
      shape: :spark,
      blend: :add,
      lifetime: 27.0, lifetime_var: 10.8,
      speed: 7.0, speed_var: 3.33, spread: 360.0,
      drag: 0.067,
      align_to_velocity: true, stretch: 2.8,
      start_size: 8.0, end_size: 1.0, size_var: 0.3, size_curve: :ease_out,
      fade_in: 0.0, fade_out: 0.3, color_var: 25.0
    )

    # 3. 衝撃波リングプール (最大 512 個: 撃破・爆発・被弾時に広がる幾何学ショックウェーブ)
    @ring_emitter = ParticleEmitter.new(
      0.0, 0.0,
      max_particles: 512,
      emitting: false,
      shape: :ring,
      ring_thickness: 0.14,
      blend: :add,
      lifetime: 22.8, lifetime_var: 2.4,
      speed: 0.0, speed_var: 0.0,
      start_size: 16.0, end_size: 160.0, size_var: 0.1, size_curve: :ease_out,
      fade_in: 0.02, fade_out: 0.5
    )

    # 4. キラキラ星・クリスタルプール (最大 4,000 個: ジェム取得・回復・オービター軌跡・レベルアップ)
    @star_emitter = ParticleEmitter.new(
      0.0, 0.0,
      max_particles: 4_000,
      emitting: false,
      shape: :star,
      blend: :add,
      lifetime: 39.0, lifetime_var: 12.0,
      speed: 2.33, speed_var: 1.17, spread: 360.0,
      drag: 0.042,
      spin: 3.0, spin_var: 3.0,
      start_size: 15.0, end_size: 2.0, size_var: 0.25, size_curve: :sine,
      fade_in: 0.05, fade_out: 0.35, color_var: 20.0
    )
  end

  def clear
    @poly_emitter.clear
    @spark_emitter.clear
    @ring_emitter.clear
    @star_emitter.clear
  end

  def used_count
    @poly_emitter.used_count + @spark_emitter.used_count + @ring_emitter.used_count + @star_emitter.used_count
  end

  def update(frames = 1.0)
    @poly_emitter.update(frames)
    @spark_emitter.update(frames)
    @ring_emitter.update(frames)
    @star_emitter.update(frames)
  end

  def draw
    @ring_emitter.draw
    @poly_emitter.draw
    @spark_emitter.draw
    @star_emitter.draw
  end

  # ショット発射時のマズルフラッシュ
  def emit_muzzle(x, y, angle_rad)
    deg = angle_rad * (180.0 / Math::PI)
    @spark_emitter.burst(3, x: x, y: y, color: Color::YELLOW, speed: 4.33, size: 6.5, angle: deg, spread: 45.0, lifetime: 10.8)
  end

  # 移動時・ミサイル飛翔時の推進スラスター軌跡
  def emit_thruster(x, y, angle_rad, color, size = 7.0)
    deg = angle_rad * (180.0 / Math::PI)
    @poly_emitter.burst(2, x: x, y: y, color: color, speed: 1.58, size: size, angle: deg, spread: 35.0, lifetime: 19.2)
  end

  # オービター旋回刃の光の残像
  def emit_orbiter_trail(x, y, is_super = false)
    if is_super
      @star_emitter.burst(1, x: x, y: y, color: COLOR_MAGENTA, speed: 0.8, size: 12.0, lifetime: 18.0)
    else
      @star_emitter.burst(1, x: x, y: y, color: Color::CYAN, speed: 0.5, size: 9.0, lifetime: 16.8)
    end
  end

  # 敵への弾着弾スパーク
  def emit_hit(x, y, color = Color::WHITE)
    @spark_emitter.burst(8, x: x, y: y, color: color, speed: 5.33, size: 7.0, lifetime: 16.8)
    @poly_emitter.burst(4, x: x, y: y, color: color, speed: 2.67, size: 6.5, lifetime: 21.0)
  end

  # ジェム / ハート取得エフェクト
  def emit_pickup(x, y, color, is_heart = false)
    if is_heart
      @star_emitter.burst(28, x: x, y: y, color: color, speed: 3.33, size: 16.0, lifetime: 42.0)
      @ring_emitter.burst(1, x: x, y: y, color: color, size: 12.0, lifetime: 21.0)
    else
      @star_emitter.burst(8, x: x, y: y, color: color, speed: 2.0, size: 11.0, lifetime: 24.0)
    end
  end

  # ミサイル範囲爆発
  def emit_missile_explosion(x, y)
    @poly_emitter.burst(45, x: x, y: y, color: Color::RED, speed: 5.0, size: 13.0, lifetime: 39.0)
    @spark_emitter.burst(35, x: x, y: y, color: COLOR_ORANGE, speed: 7.67, size: 9.0, lifetime: 27.0)
    @ring_emitter.burst(1, x: x, y: y, color: COLOR_ORANGE, size: 18.0, lifetime: 19.2)
  end

  # 超強化ミサイル広域爆発
  def emit_super_missile_explosion(x, y)
    @poly_emitter.burst(75, x: x, y: y, color: COLOR_MAGENTA, speed: 6.5, size: 16.0, lifetime: 45.0)
    @spark_emitter.burst(60, x: x, y: y, color: COLOR_GOLD, speed: 9.5, size: 11.0, lifetime: 30.0)
    @star_emitter.burst(20, x: x, y: y, color: Color::WHITE, speed: 6.0, size: 18.0, lifetime: 36.0)
    @ring_emitter.burst(2, x: x, y: y, color: COLOR_MAGENTA, size: 28.0, lifetime: 24.0)
  end

  # 速度超強化のファントム衝撃波
  def emit_phantom_pulse(x, y)
    @ring_emitter.burst(2, x: x, y: y, color: Color::CYAN, size: 24.0, lifetime: 22.0)
    @spark_emitter.burst(28, x: x, y: y, color: Color::CYAN, speed: 8.5, size: 9.5, lifetime: 24.0)
    @poly_emitter.burst(18, x: x, y: y, color: Color::GREEN, speed: 5.5, size: 11.0, lifetime: 28.0)
  end

  # 重力シンギュラリティ電撃着弾
  def emit_lightning_hit(x, y)
    @spark_emitter.burst(16, x: x, y: y, color: COLOR_PURPLE, speed: 6.5, size: 8.5, lifetime: 18.0)
    @star_emitter.burst(8, x: x, y: y, color: Color::CYAN, speed: 3.5, size: 14.0, lifetime: 22.0)
  end

  # 超強化 (OVERDRIVE) 解放演出
  def emit_overdrive_unlock(x, y)
    @star_emitter.burst(90, x: x, y: y, color: COLOR_GOLD, speed: 7.0, size: 22.0, lifetime: 60.0)
    @spark_emitter.burst(70, x: x, y: y, color: COLOR_MAGENTA, speed: 9.0, size: 11.0, lifetime: 42.0)
    @ring_emitter.burst(3, x: x, y: y, color: COLOR_GOLD, size: 30.0, lifetime: 30.0)
  end

  # 敵撃破時のポリゴン飛散 (通常 / エリート / ボス)
  def emit_enemy_kill(x, y, type, base_color)
    case type
    when :boss
      @poly_emitter.burst(280, x: x, y: y, color: COLOR_PURPLE, speed: 8.67, size: 18.0, lifetime: 81.0)
      @poly_emitter.burst(120, x: x, y: y, color: Color::CYAN, speed: 6.33, size: 14.0, lifetime: 66.0)
      @spark_emitter.burst(200, x: x, y: y, color: Color::WHITE, speed: 11.67, size: 12.0, lifetime: 54.0)
      @star_emitter.burst(80, x: x, y: y, color: Color::YELLOW, speed: 7.0, size: 22.0, lifetime: 72.0)
      @ring_emitter.burst(3, x: x, y: y, color: COLOR_PURPLE, size: 32.0, lifetime: 33.0)
    when :elite
      @poly_emitter.burst(75, x: x, y: y, color: Color::RED, speed: 5.67, size: 13.0, lifetime: 51.0)
      @spark_emitter.burst(50, x: x, y: y, color: COLOR_ORANGE, speed: 8.0, size: 9.5, lifetime: 33.0)
      @ring_emitter.burst(1, x: x, y: y, color: Color::RED, size: 18.0, lifetime: 22.8)
    else
      @poly_emitter.burst(28, x: x, y: y, color: base_color, speed: 4.0, size: 10.0, lifetime: 36.0)
      @spark_emitter.burst(16, x: x, y: y, color: COLOR_ORANGE, speed: 5.67, size: 7.5, lifetime: 24.0)
    end
  end

  # 自機被弾・撃墜エフェクト
  def emit_player_damage(x, y)
    @poly_emitter.burst(40, x: x, y: y, color: COLOR_HEART_RED, speed: 5.33, size: 12.0, lifetime: 42.0)
    @spark_emitter.burst(35, x: x, y: y, color: Color::WHITE, speed: 8.0, size: 9.0, lifetime: 27.0)
    @ring_emitter.burst(1, x: x, y: y, color: COLOR_HEART_RED, size: 20.0, lifetime: 21.0)
  end

  def emit_player_death(x, y)
    @poly_emitter.burst(220, x: x, y: y, color: Color::GREEN, speed: 8.0, size: 16.0, lifetime: 84.0)
    @spark_emitter.burst(160, x: x, y: y, color: Color::WHITE, speed: 10.33, size: 11.0, lifetime: 60.0)
    @star_emitter.burst(70, x: x, y: y, color: Color::CYAN, speed: 5.83, size: 18.0, lifetime: 72.0)
    @ring_emitter.burst(3, x: x, y: y, color: Color::GREEN, size: 28.0, lifetime: 33.0)
  end

  def emit_levelup(x, y)
    @star_emitter.burst(60, x: x, y: y, color: COLOR_EXP_GREEN, speed: 5.67, size: 20.0, lifetime: 54.0)
    @spark_emitter.burst(45, x: x, y: y, color: Color::CYAN, speed: 7.0, size: 9.0, lifetime: 39.0)
    @ring_emitter.burst(2, x: x, y: y, color: COLOR_EXP_GREEN, size: 24.0, lifetime: 27.0)
  end
end

# 敵頭上に飛び出すダメージ数値ポップアップ
class DamageText
  def x; @x; end
  def y; @y; end

  def initialize(x, y, text, color = Color::WHITE, size = 18)
    @x = x.to_f + (rand(16) - 8).to_f
    @y = y.to_f
    @text = text.to_s
    @color = color
    @size = size
    @life = 25
    @vanished = false
  end

  def vanish
    @vanished = true
  end

  def vanished?
    @vanished
  end

  def update
    @y -= 1.2
    @life -= 1
    vanish if @life <= 0
  end

  def draw
    Window.draw_text(@x, @y, @text, font: Font.sinclair, size: @size, color: @color)
  end
end

# 重力シンギュラリティが放つ連鎖電撃アーク演出
class LightningArc
  def initialize(x1, y1, x2, y2)
    @x1 = x1.to_f
    @y1 = y1.to_f
    @x2 = x2.to_f
    @y2 = y2.to_f

    dx = @x2 - @x1
    dy = @y2 - @y1
    len = Math.sqrt(dx * dx + dy * dy)
    if len > 0.001
      nx = -dy / len
      ny = dx / len
    else
      nx = 0.0
      ny = 0.0
    end

    j1 = (rand(45) - 22).to_f
    j2 = (rand(45) - 22).to_f
    @mx1 = @x1 + dx * 0.33 + nx * j1
    @my1 = @y1 + dy * 0.33 + ny * j1
    @mx2 = @x1 + dx * 0.66 + nx * j2
    @my2 = @y1 + dy * 0.66 + ny * j2
    @life = 10
    @vanished = false
  end

  def vanish
    @vanished = true
  end

  def vanished?
    @vanished
  end

  def update
    @life -= 1
    vanish if @life <= 0
  end

  def draw
    Window.draw_line(@x1, @y1, @mx1, @my1, color: COLOR_PURPLE, width: 6.0)
    Window.draw_line(@mx1, @my1, @mx2, @my2, color: COLOR_PURPLE, width: 6.0)
    Window.draw_line(@mx2, @my2, @x2, @y2, color: COLOR_PURPLE, width: 6.0)
    Window.draw_line(@x1, @y1, @mx1, @my1, color: Color::WHITE, width: 2.0)
    Window.draw_line(@mx1, @my1, @mx2, @my2, color: Color::WHITE, width: 2.0)
    Window.draw_line(@mx2, @my2, @x2, @y2, color: Color::WHITE, width: 2.0)
  end
end

# ==========================================
# 2. 弾 & 近接武器 (Bullet, Missile, Orbiter)
# ==========================================
class Bullet < Sprite
  def vx; @vx; end
  def vx=(v); @vx = v; end
  def vy; @vy; end
  def vy=(v); @vy = v; end
  def damage; @damage; end
  def damage=(v); @damage = v; end
  def pierce; @pierce; end
  def pierce=(v); @pierce = v; end
  def kind; @kind; end
  def kind=(v); @kind = v; end
  def hit_color; @hit_color; end
  def hit_color=(v); @hit_color = v; end

  def initialize(x, y, angle, speed = 16.0, damage = 1, pierce: 0, kind: :normal, max_dist: 1400.0)
    super(x, y, anchor: :center, pivot: :center)
    @dir_x = Math.cos(angle)
    @dir_y = Math.sin(angle)
    @speed = speed
    @vx = speed * @dir_x
    @vy = speed * @dir_y
    @damage = damage
    @pierce = pierce
    @kind = kind
    @max_dist = max_dist
    @traveled = 0.0
    @hit_enemies = nil

    case kind
    when :laser
      @hit_color = Color::CYAN
      set_collider(:circle, radius: 7.0)
    when :plasma
      @hit_color = COLOR_GOLD
      set_collider(:circle, radius: 5.5)
    when :overclock
      @hit_color = COLOR_GOLD
      set_collider(:circle, radius: 3.5)
    else
      @hit_color = Color::YELLOW
      set_collider(:circle, radius: 2.5)
    end
  end

  def already_hit?(e)
    return false unless @hit_enemies
    i = 0
    len = @hit_enemies.length
    while i < len
      return true if @hit_enemies[i] == e
      i += 1
    end
    false
  end

  def record_hit(e)
    @hit_enemies ||= []
    @hit_enemies << e
    @pierce -= 1
  end

  def update
    self.x += @vx
    self.y += @vy
    @traveled += @speed
    vanish if @traveled > @max_dist
  end

  def draw
    case @kind
    when :laser
      x1 = self.x - @dir_x * 18.0
      y1 = self.y - @dir_y * 18.0
      x2 = self.x + @dir_x * 12.0
      y2 = self.y + @dir_y * 12.0
      Window.draw_line(x1, y1, x2, y2, color: Color::CYAN, width: 7.0)
      Window.draw_line(x1, y1, x2, y2, color: Color::WHITE, width: 3.0)
    when :plasma
      Window.draw_rect(self.x - 5.5, self.y - 5.5, 11.0, 11.0, color: COLOR_GOLD)
      Window.draw_rect(self.x - 2.5, self.y - 2.5, 5.0, 5.0, color: Color::WHITE)
    when :overclock
      Window.draw_rect(self.x - 3.5, self.y - 3.5, 7.0, 7.0, color: COLOR_GOLD)
      Window.draw_rect(self.x - 1.5, self.y - 1.5, 3.0, 3.0, color: Color::WHITE)
    else
      Window.draw_rect(self.x - 2.5, self.y - 2.5, 5.0, 5.0, color: Color::CYAN)
    end
  end
end

# 追尾＆着弾範囲爆発ミサイル
class Missile < Sprite
  def vx; @vx; end
  def vx=(v); @vx = v; end
  def vy; @vy; end
  def vy=(v); @vy = v; end
  def damage; @damage; end
  def damage=(v); @damage = v; end
  def exploded; @exploded; end
  def exploded=(v); @exploded = v; end
  def blast_radius; @blast_radius; end
  def blast_radius=(v); @blast_radius = v; end
  def is_super; @is_super; end
  def is_super=(v); @is_super = v; end

  def initialize(x, y, target_x, target_y, is_super: false, launch_angle: nil)
    super(x, y, anchor: :center, pivot: :center)
    dx = target_x - x
    dy = target_y - y
    angle = launch_angle || Math.atan2(dy, dx)
    @is_super = is_super
    if is_super
      @speed = 13.0
      @max_speed = 14.0
      @turn_accel = 1.1
      @damage = 10
      @blast_radius = 95.0
      @life = 100
      col_r = 6.0
    else
      @speed = 10.0
      @max_speed = 11.0
      @turn_accel = 0.7
      @damage = 12
      @blast_radius = 65.0
      @life = 90
      col_r = 4.0
    end
    @vx = @speed * Math.cos(angle)
    @vy = @speed * Math.sin(angle)
    @exploded = false
    set_collider(:circle, radius: col_r)
  end

  def update(enemies, vfx = nil)
    @life -= 1
    if @life <= 0
      vanish
      @exploded = true
      return
    end

    nearest = nil
    min_d2 = 600.0 * 600.0
    enemies.each do |e|
      next if e.vanished?
      dx = e.x - self.x
      dy = e.y - self.y
      d2 = dx * dx + dy * dy
      if d2 < min_d2
        min_d2 = d2
        nearest = e
      end
    end

    if nearest
      angle = Math.atan2(nearest.y - self.y, nearest.x - self.x)
      @vx += Math.cos(angle) * @turn_accel
      @vy += Math.sin(angle) * @turn_accel
      speed = Math.sqrt(@vx * @vx + @vy * @vy)
      if speed > @max_speed
        @vx = (@vx / speed) * @max_speed
        @vy = (@vy / speed) * @max_speed
      end
    end

    self.x += @vx
    self.y += @vy
    if vfx
      trail_color = @is_super ? COLOR_MAGENTA : COLOR_ORANGE
      trail_size = @is_super ? 9.0 : 6.5
      vfx.emit_thruster(self.x, self.y, Math.atan2(-@vy, -@vx), trail_color, trail_size)
    end
  end

  def explode
    vanish
    @exploded = true
  end

  def draw
    if @is_super
      Window.draw_rect(self.x - 6.0, self.y - 6.0, 12.0, 12.0, color: COLOR_MAGENTA)
      Window.draw_rect(self.x - 3.0, self.y - 3.0, 6.0, 6.0, color: COLOR_GOLD)
    else
      Window.draw_rect(self.x - 4.0, self.y - 4.0, 8.0, 8.0, color: Color::RED)
    end
  end
end

# 自機周囲を旋回する近接シールド刃
class Orbiter < Sprite
  def damage; @damage; end
  def damage=(v); @damage = v; end
  def is_super; @is_super; end
  def is_super=(v); @is_super = v; end

  def initialize(index, total, radius: 125.0, speed: 0.08, damage: 2, hit_radius: 6.0, is_super: false)
    super(0.0, 0.0, anchor: :center, pivot: :center)
    @index = index
    @total = total
    @radius = radius
    @angle_rad = index * (2.0 * Math::PI / total)
    @speed = speed
    @damage = damage
    @is_super = is_super
    set_collider(:circle, radius: hit_radius)
  end

  def update(px, py)
    @angle_rad += @speed
    self.x = px + @radius * Math.cos(@angle_rad)
    self.y = py + @radius * Math.sin(@angle_rad)
  end

  def draw
    if @is_super
      Window.draw_rect(self.x - 11.0, self.y - 4.0, 22.0, 8.0, color: COLOR_MAGENTA)
      Window.draw_rect(self.x - 4.0, self.y - 11.0, 8.0, 22.0, color: COLOR_MAGENTA)
      Window.draw_rect(self.x - 6.0, self.y - 6.0, 12.0, 12.0, color: Color::CYAN)
      Window.draw_rect(self.x - 3.0, self.y - 3.0, 6.0, 6.0, color: Color::WHITE)
    else
      Window.draw_rect(self.x - 6.0, self.y - 6.0, 12.0, 12.0, color: Color::CYAN)
      Window.draw_rect(self.x - 3.0, self.y - 3.0, 6.0, 6.0, color: Color::WHITE)
    end
  end
end

# ==========================================
# 3. ドロップアイテム (EXPジェム / 回復ハート)
# ==========================================
class Item < Sprite
  def value; @value; end
  def value=(v); @value = v; end
  def kind; @kind; end
  def kind=(v); @kind = v; end

  # kind: 0 = EXPジェム, 1 = 回復ハート
  def initialize(x, y, value = 10, kind = 0)
    super(x, y, anchor: :center, pivot: :center)
    @value = value
    @kind = kind
    @life = kind == 1 ? 900 : 600
    set_collider(:circle, radius: 28.0) # 自機(12.0) + アイテム(28.0) = 40.0 で取得
  end

  def update(px, py, magnet_radius, magnet_overdrive = false)
    @life -= 1
    if @life <= 0
      vanish
      return
    end

    dx = px - self.x
    dy = py - self.y
    dist_sq = dx * dx + dy * dy
    if dist_sq < magnet_radius * magnet_radius
      dist = Math.sqrt(dist_sq)
      if dist > 0.1
        speed = magnet_overdrive ? 28.0 : 14.0
        self.x += (dx / dist) * speed
        self.y += (dy / dist) * speed
      end
    end
  end

  def draw
    return if @life < 100 && (@life % 10) < 5
    if @kind == 1
      # 十字型のハート (回復)
      Window.draw_rect(self.x - 9.0, self.y - 3.0, 18.0, 6.0, color: COLOR_HEART_RED)
      Window.draw_rect(self.x - 3.0, self.y - 9.0, 6.0, 18.0, color: COLOR_HEART_RED)
      return
    end
    c = @value > 10 ? COLOR_EXP_GREEN : Color::YELLOW
    s = @value > 10 ? 12.0 : 8.0
    Window.draw_rect(self.x - s * 0.5, self.y - s * 0.5, s, s, color: c)
  end
end

# ==========================================
# 4. 敵キャラクター (Enemy)
# ==========================================
class Enemy < Sprite
  def radius; @radius; end
  def radius=(v); @radius = v; end
  def hp; @hp; end
  def hp=(v); @hp = v; end
  def max_hp; @max_hp; end
  def max_hp=(v); @max_hp = v; end
  def speed; @speed; end
  def speed=(v); @speed = v; end
  def sides; @sides; end
  def sides=(v); @sides = v; end
  def color; @color; end
  def color=(v); @color = v; end
  def score_value; @score_value; end
  def score_value=(v); @score_value = v; end
  def is_boss; @is_boss; end
  def is_boss=(v); @is_boss = v; end
  def flash; @flash; end
  def type; @type; end
  def type=(v); @type = v; end
  def hit_radius; @hit_radius; end
  def hit_radius=(v); @hit_radius = v; end

  @atlas = nil
  @sprites = nil

  def self.atlas
    @atlas
  end

  def self.sprites
    @sprites
  end

  def self.init_atlas
    return if @atlas

    @atlas = Image.new(1024, 1024)
    @sprites = {}

    configs = {
      fast:   { sides: 3, radius: 18.0,  color: Color::YELLOW, is_boss: false, size: 72,  x0: 0,   y: 0 },
      normal: { sides: 4, radius: 27.0,  color: Color::BLUE,   is_boss: false, size: 72,  x0: 144, y: 0 },
      elite:  { sides: 5, radius: 48.0,  color: Color::RED,    is_boss: false, size: 120, x0: 0,   y: 72 },
      boss:   { sides: 8, radius: 105.0, color: COLOR_PURPLE,  is_boss: true,  size: 240, x0: 0,   y: 192 }
    }

    configs.each do |type, cfg|
      sz = cfg[:size]
      y = cfg[:y]
      line_w = cfg[:is_boss] ? 3.0 : 1.5

      # 通常スロット
      s_normal = @atlas.sub_image(cfg[:x0], y, sz, sz)
      bake_enemy_poly(s_normal, cfg[:sides], cfg[:radius], cfg[:color], line_w)

      # 白フラッシュスロット
      s_flash = @atlas.sub_image(cfg[:x0] + sz, y, sz, sz)
      bake_enemy_poly(s_flash, cfg[:sides], cfg[:radius], Color::WHITE, line_w)

      @sprites[type] = { false => s_normal, true => s_flash }
    end

    # 5分専用ボス: 12芒星スパイク型 (:overlord)
    ov_size = 280
    ov_y = 432
    ov_normal = @atlas.sub_image(0, ov_y, ov_size, ov_size)
    bake_overlord_star(ov_normal, COLOR_CRIMSON, COLOR_DARK_CORE, COLOR_GOLD, COLOR_GOLD, COLOR_ORANGE)

    ov_flash = @atlas.sub_image(ov_size, ov_y, ov_size, ov_size)
    bake_overlord_star(ov_flash, Color::WHITE, Color::WHITE, Color::WHITE, Color::WHITE, Color::WHITE)

    @sprites[:overlord] = { false => ov_normal, true => ov_flash }
  end

  def self.bake_overlord_star(slot, fill_color, inner_color, core_color, edge_color, accent_color)
    Image.render_to(slot) do
      Window.clear(Color.new(0, 0, 0, 0))
      cx = slot.width * 0.5
      cy = slot.height * 0.5

      # 1. 12芒星 (24頂点: 外半径 130 / 内半径 82)
      spikes = 12
      total_v = spikes * 2
      step = 2.0 * Math::PI / total_v
      verts = []
      total_v.times do |i|
        a = i * step
        r = (i % 2 == 0) ? 130.0 : 82.0
        verts << [cx + r * Math.cos(a), cy + r * Math.sin(a)]
      end
      total_v.times do |i|
        v1 = verts[i]
        v2 = verts[(i + 1) % total_v]
        Window.draw_triangle(cx, cy, v2[0], v2[1], v1[0], v1[1], color: fill_color)
      end

      # 2. 内側12角形フレーム (半径 62)
      inner_step = 2.0 * Math::PI / spikes
      inner_verts = []
      spikes.times do |i|
        a = i * inner_step
        inner_verts << [cx + 62.0 * Math.cos(a), cy + 62.0 * Math.sin(a)]
      end
      spikes.times do |i|
        v1 = inner_verts[i]
        v2 = inner_verts[(i + 1) % spikes]
        Window.draw_triangle(cx, cy, v2[0], v2[1], v1[0], v1[1], color: inner_color)
      end

      # 3. 中心6角形コア (半径 32)
      core_sides = 6
      core_step = 2.0 * Math::PI / core_sides
      core_verts = []
      core_sides.times do |i|
        a = i * core_step
        core_verts << [cx + 32.0 * Math.cos(a), cy + 32.0 * Math.sin(a)]
      end
      core_sides.times do |i|
        v1 = core_verts[i]
        v2 = core_verts[(i + 1) % core_sides]
        Window.draw_triangle(cx, cy, v2[0], v2[1], v1[0], v1[1], color: core_color)
      end

      # 4. 中心核 (半径 13)
      nuc_sides = 8
      nuc_step = 2.0 * Math::PI / nuc_sides
      nuc_verts = []
      nuc_sides.times do |i|
        a = i * nuc_step
        nuc_verts << [cx + 13.0 * Math.cos(a), cy + 13.0 * Math.sin(a)]
      end
      nuc_sides.times do |i|
        v1 = nuc_verts[i]
        v2 = nuc_verts[(i + 1) % nuc_sides]
        Window.draw_triangle(cx, cy, v2[0], v2[1], v1[0], v1[1], color: Color::WHITE)
      end

      # 5. 外周24辺の縁取り
      total_v.times do |i|
        v1 = verts[i]
        v2 = verts[(i + 1) % total_v]
        Window.draw_line(v1[0], v1[1], v2[0], v2[1], color: edge_color, width: 3.5)
      end

      # 6. 内側の12個の谷頂点同士を結ぶ幾何学ライン
      spikes.times do |i|
        v1 = verts[i * 2 + 1]
        v2 = verts[((i + 1) % spikes) * 2 + 1]
        Window.draw_line(v1[0], v1[1], v2[0], v2[1], color: accent_color, width: 1.5)
      end
    end
  end

  def self.bake_enemy_poly(slot, sides, radius, fill_color, line_w)
    Image.render_to(slot) do
      Window.clear(Color.new(0, 0, 0, 0))
      cx = slot.width * 0.5
      cy = slot.height * 0.5
      step = 2.0 * Math::PI / sides
      verts = []
      sides.times do |i|
        a = i * step
        verts << [cx + radius * Math.cos(a), cy + radius * Math.sin(a)]
      end

      # 1. 三角形描画 (塗りつぶし)
      sides.times do |i|
        v1 = verts[i]
        v2 = verts[(i + 1) % sides]
        Window.draw_triangle(cx, cy, v2[0], v2[1], v1[0], v1[1], color: fill_color)
      end

      # 2. 外周線描画 (白枠)
      sides.times do |i|
        v1 = verts[i]
        v2 = verts[(i + 1) % sides]
        Window.draw_line(v1[0], v1[1], v2[0], v2[1], color: Color::WHITE, width: line_w)
      end
    end
  end

  def initialize(px, py, type = :normal, hp_mult = 1.0, spawn_ang = nil, speed_mult = 1.0)
    # 全方位楕円リングスポーン (カメラ外周 360 度から包囲進軍)
    spawn_ang ||= rand(360) * (Math::PI / 180.0)
    rx = 750.0 + rand(120).to_f
    ry = 480.0 + rand(90).to_f
    ix = px + rx * Math.cos(spawn_ang)
    iy = py + ry * Math.sin(spawn_ang)

    super(ix, iy, Enemy.sprites[type][false], anchor: :center, pivot: :center)

    @rotation = 0.0
    @is_boss = false
    @flash = 0 # 被弾時の白フラッシュ残りフレーム
    @type = type

    case type
    when :fast
      @sides = 3
      @radius = 18.0
      base_hp = 1
      @hp = [1, (base_hp * hp_mult).round, hp_mult.to_i].max
      @max_hp = @hp
      @base_speed = 3.4
      @color = Color::YELLOW
      @score_value = 10
      @hit_radius = 15.0
    when :elite
      @sides = 5
      @radius = 48.0
      base_hp = 20
      @hp = [(base_hp * hp_mult).round, 20].max
      @max_hp = @hp
      @base_speed = 1.4
      @color = Color::RED
      @score_value = 50
      @hit_radius = @radius * Math.cos(Math::PI / @sides)
    when :boss
      @sides = 8
      @radius = 105.0
      base_hp = 160
      @hp = [(base_hp * hp_mult).round, 160].max
      @max_hp = @hp
      @base_speed = 0.85
      @color = COLOR_PURPLE
      @score_value = 300
      @is_boss = true
      @hit_radius = @radius * Math.cos(Math::PI / @sides)
    when :overlord
      @sides = 12
      @radius = 130.0
      base_hp = 320
      @hp = [(base_hp * hp_mult).round, 320].max
      @max_hp = @hp
      @base_speed = 1.65
      @color = COLOR_CRIMSON
      @score_value = 1000
      @is_boss = true
      @hit_radius = 96.0
    else
      @sides = 4
      @radius = 27.0
      base_hp = 3
      @hp = [(base_hp * hp_mult).round, 3].max
      @max_hp = @hp
      @base_speed = 2.0
      @color = Color::BLUE
      @score_value = 20
      @hit_radius = @radius * Math.cos(Math::PI / @sides)
    end

    # 速度の個体差 (±15% のゆらぎ: 前後の重なり分散)
    @speed = @is_boss ? (@base_speed * speed_mult) : (@base_speed * speed_mult * (0.85 + rand(31) * 0.01))

    set_collider(:circle, radius: @hit_radius)
  end

  def flash=(v)
    @flash = v
    self.image = Enemy.sprites[@type][@flash > 0]
  end

  # 画面外遠方に置き去りにされた敵を、回収位置と自機から計算して逆方向（逃げ先の前方）に即座に再配置
  def relocate_opposite(px, py, hp_mult = 1.0, speed_mult = 1.0)
    # 敵から自機へ向かうベクトル（自機から見て敵の真逆方向）
    opposite_ang = Math.atan2(py - self.y, px - self.x)
    ang = opposite_ang + (rand(91) - 45) * (Math::PI / 180.0)
    rx = 760.0 + rand(120).to_f
    ry = 480.0 + rand(90).to_f
    self.x = px + rx * Math.cos(ang)
    self.y = py + ry * Math.sin(ang)

    base_hp = case @type
              when :fast  then 1
              when :elite then 20
              else 3
              end
    @hp = [base_hp, (base_hp * hp_mult).round, hp_mult.to_i].max
    @max_hp = @hp
    @speed = @base_speed * speed_mult * (0.85 + rand(31) * 0.01)
    @flash = 0
    self.image = Enemy.sprites[@type][false]
  end

  def update(px, py)
    angle_rad = Math.atan2(py - self.y, px - self.x)
    self.x += @speed * Math.cos(angle_rad)
    self.y += @speed * Math.sin(angle_rad)
    @rotation += (@type == :overlord ? 0.045 : 0.03)
    self.angle = @rotation * (180.0 / Math::PI)
    if @flash > 0
      @flash -= 1
      self.image = Enemy.sprites[@type][false] if @flash == 0
    end
  end

  def draw
    super

    if (@max_hp > 1 && @hp < @max_hp) || @is_boss
      bar_w = @radius * 2.0
      bar_h = if @type == :overlord
                12.0
              elsif @is_boss
                10.0
              else
                6.0
              end
      bar_y = self.y - @radius - (@is_boss ? 24.0 : 16.0)
      hp_ratio = @hp.to_f / @max_hp
      hp_ratio = 0.0 if hp_ratio < 0.0
      Window.draw_rect(self.x - bar_w * 0.5, bar_y, bar_w, bar_h, color: COLOR_HP_GRAY, z: 1.0)
      hp_color = if @type == :overlord
                   COLOR_GOLD
                 elsif @is_boss
                   COLOR_BOSS_HP
                 else
                   Color::GREEN
                 end
      Window.draw_rect(self.x - bar_w * 0.5, bar_y, bar_w * hp_ratio, bar_h, color: hp_color, z: 1.0)
    end
  end
end

# ==========================================
# 5. プレイヤー (Player)
# ==========================================
class Player < Sprite
  def radius; @radius; end
  def radius=(v); @radius = v; end
  def sides; @sides; end
  def sides=(v); @sides = v; end
  def rotation; @rotation; end
  def rotation=(v); @rotation = v; end
  def speed; @speed; end
  def speed=(v); @speed = v; end
  def fire_timer; @fire_timer; end
  def fire_timer=(v); @fire_timer = v; end
  def fire_rate; @fire_rate; end
  def fire_rate=(v); @fire_rate = v; end
  def score; @score; end
  def score=(v); @score = v; end
  def magnet_radius; @magnet_radius; end
  def magnet_radius=(v); @magnet_radius = v; end
  def shot_level; @shot_level; end
  def shot_level=(v); @shot_level = v; end
  def orbiter_count; @orbiter_count; end
  def orbiter_count=(v); @orbiter_count = v; end
  def missile_level; @missile_level; end
  def missile_level=(v); @missile_level = v; end
  def missile_timer; @missile_timer; end
  def missile_timer=(v); @missile_timer = v; end
  def orbiters; @orbiters; end
  def orbiters=(v); @orbiters = v; end
  def hp; @hp; end
  def hp=(v); @hp = v; end
  def max_hp; @max_hp; end
  def max_hp=(v); @max_hp = v; end
  def invincible; @invincible; end
  def invincible=(v); @invincible = v; end
  def exp; @exp; end
  def exp=(v); @exp = v; end
  def level; @level; end
  def level=(v); @level = v; end
  def fired; @fired; end
  def fired=(v); @fired = v; end
  def hit_radius; @hit_radius; end
  def hit_radius=(v); @hit_radius = v; end
  def shape_overdrive; @shape_overdrive; end
  def shape_overdrive=(v); @shape_overdrive = v; end
  def speed_overdrive; @speed_overdrive; end
  def speed_overdrive=(v); @speed_overdrive = v; end
  def fire_rate_overdrive; @fire_rate_overdrive; end
  def fire_rate_overdrive=(v); @fire_rate_overdrive = v; end
  def magnet_overdrive; @magnet_overdrive; end
  def magnet_overdrive=(v); @magnet_overdrive = v; end
  def phantom_pulse_ready; @phantom_pulse_ready; end
  def phantom_pulse_ready=(v); @phantom_pulse_ready = v; end

  def rebuild_shape
    # 正三角形 (外接半径 42.0) の内接円 (21.0) 程度のコンパクトな当たり判定
    @hit_radius = 18.0
    set_collider(:circle, radius: @hit_radius)
  end

  def initialize(x, y)
    super(x, y, nil, anchor: :center, pivot: :center)
    @radius = 42.0
    @sides = 3
    @rotation = 0.0
    @speed = 5.0
    @fire_timer = 0
    @fire_rate = 10
    @score = 0
    @magnet_radius = 200.0
    @shot_level = 1
    @orbiter_count = 0
    @missile_level = 0
    @missile_timer = 0
    @orbiters = []
    @hp = 3
    @max_hp = 3
    @invincible = 0 # 被弾後の無敵残りフレーム
    @exp = 0
    @level = 1
    @fired = false  # このフレームにメインショットを撃ったか (効果音用)
    @shape_overdrive = false
    @speed_overdrive = false
    @fire_rate_overdrive = false
    @magnet_overdrive = false
    @phantom_pulse_ready = false
    @phantom_dist = 0.0
    @afterimages = []
    @afterimage_timer = 0
    @omega_rot = 0.0
    @input_mode = Input.gamepad_connected?(0) ? :gamepad : :mouse
    @last_mouse_x = Input.mouse_x
    @last_mouse_y = Input.mouse_y
    rebuild_shape
  end

  # 次のレベルに必要な経験値 (レベルが上がるにつれて段階的に増加)
  def exp_to_next
    # 序盤(Lv1〜8)は立ち上がりやすく、中盤以降は必要量を大きく増やして連続中断と早期カンストを防ぐ
    lv = @level - 1
    req = 70 + lv * 70 + (lv * lv * 8)
    if @level > 8
      extra = @level - 8
      req += extra * 220 + (extra * extra * 22)
    end
    req
  end

  # ダメージを受けたら true を返す (無敵中は false)
  def take_damage(amount)
    return false if @invincible > 0
    @hp -= amount
    @hp = 0 if @hp < 0
    @invincible = @speed_overdrive ? 55 : 45
    true
  end

  def rebuild_orbiters
    @orbiters = []
    if @orbiter_count >= 5
      # 超強化: 内周3枚 (逆回転) + 外周5枚 (正回転) の二重ブレード旋回
      3.times do |i|
        @orbiters << Orbiter.new(i, 3, radius: 115.0, speed: -0.08, damage: 1, hit_radius: 8.0, is_super: true)
      end
      5.times do |i|
        @orbiters << Orbiter.new(i, 5, radius: 170.0, speed: 0.09, damage: 2, hit_radius: 9.0, is_super: true)
      end
    else
      @orbiter_count.times do |i|
        @orbiters << Orbiter.new(i, @orbiter_count)
      end
    end
  end

  # 周囲の最も近い敵を探索 (AOT 最適化されたインデックス走査)
  def find_nearest_enemy(enemies, max_dist = 800.0)
    nearest = nil
    min_dist_sq = max_dist * max_dist
    i = 0
    len = enemies.length
    while i < len
      e = enemies[i]
      if e && !e.vanished?
        edx = e.x - self.x
        edy = e.y - self.y
        d2 = edx * edx + edy * edy
        if d2 < min_dist_sq
          min_dist_sq = d2
          nearest = e
        end
      end
      i += 1
    end
    nearest
  end

  def update(bullets, missiles, enemies, vfx, camera = nil)
    @fired = false
    @invincible -= 1 if @invincible > 0
    prev_x = self.x
    prev_y = self.y

    # 入力デバイス (ゲームパッド vs マウス/キーボード) の自動検出
    cur_mx = Input.mouse_x
    cur_my = Input.mouse_y
    mouse_moved = (cur_mx - @last_mouse_x).abs > 3.0 || (cur_my - @last_mouse_y).abs > 3.0
    @last_mouse_x = cur_mx
    @last_mouse_y = cur_my

    if mouse_moved || Input.mouse_pressed?(:left) || Input.mouse_pressed?(:right) ||
       Input.key_pressed?(:w) || Input.key_pressed?(:a) || Input.key_pressed?(:s) || Input.key_pressed?(:d) ||
       Input.key_pressed?(:up) || Input.key_pressed?(:down) || Input.key_pressed?(:left) || Input.key_pressed?(:right)
      @input_mode = :mouse
    end

    if Input.gamepad_connected?(0)
      if Input.gamepad_axis(:left_x).abs > 0.25 || Input.gamepad_axis(:left_y).abs > 0.25 ||
         Input.gamepad_axis(:right_x).abs > 0.25 || Input.gamepad_axis(:right_y).abs > 0.25 ||
         Input.gamepad_button_pressed?(:a) || Input.gamepad_button_pressed?(:b) ||
         Input.gamepad_button_pressed?(:x) || Input.gamepad_button_pressed?(:y) ||
         Input.gamepad_button_pressed?(:rb) || Input.gamepad_button_pressed?(:lb)
        @input_mode = :gamepad
      end
    end

    # 移動
    move_x, move_y = Input.vector
    self.x += move_x * @speed
    self.y += move_y * @speed

    if camera
      mx, my = camera.screen_to_world(Input.mouse_x, Input.mouse_y)
    else
      cx = self.x - 1280.0 / 2.0
      cy = self.y - 720.0 / 2.0
      mx = Input.mouse_x + cx
      my = Input.mouse_y + cy
    end

    # マウス追従 (PC環境でマウスクリック押しっぱなし移動。タッチ操作時はツインスティックを優先)
    if Input.mouse_pressed?(:left) && !Input.using_touch?
      dx = mx - self.x
      dy = my - self.y
      dist = Math.sqrt(dx * dx + dy * dy)
      if dist > 0.001
        ratio = dist / 150.0
        ratio = 1.0 if ratio > 1.0
        move_speed = @speed * ratio
        if dist > move_speed
          self.x += (dx / dist) * move_speed
          self.y += (dy / dist) * move_speed
        else
          self.x = mx
          self.y = my
        end
      end
    end

    # 照準 (Aiming)
    rx = Input.rx
    ry = Input.ry
    if rx != 0.0 || ry != 0.0
      # 右スティック入力時は常に手動照準 (スティック優先)
      @rotation = Math.atan2(ry, rx)
    elsif Input.using_touch? || @input_mode == :gamepad
      # タッチ操作 または ゲームパッド操作時 (右スティック中立):
      # 周囲に敵がいれば最寄りの敵へ自動照準、いなければ移動方向を向く
      nearest_enemy = find_nearest_enemy(enemies, 800.0)
      if nearest_enemy
        @rotation = Math.atan2(nearest_enemy.y - self.y, nearest_enemy.x - self.x)
      elsif move_x != 0.0 || move_y != 0.0
        @rotation = Math.atan2(move_y, move_x)
      end
    else
      # キーボード＆マウス操作時: マウスカーソル方向へ手動照準
      @rotation = Math.atan2(my - self.y, mx - self.x)
    end
    self.angle = @rotation * (180.0 / Math::PI)

    @rotation_prev = @rotation
    @omega_rot -= 0.04

    # 移動時のジェット推進パーティクル
    move_dx = self.x - prev_x
    move_dy = self.y - prev_y
    if move_dx.abs > 0.1 || move_dy.abs > 0.1
      rear_ang = @rotation + Math::PI
      tx = self.x + (@radius * 0.45) * Math.cos(rear_ang)
      ty = self.y + (@radius * 0.45) * Math.sin(rear_ang)
      vfx.emit_thruster(tx, ty, rear_ang, Color::CYAN, 6.0)
    end

    # 速度超強化: 残像記録 & 一定距離ごとのファントム衝撃波チャージ
    if @speed_overdrive
      move_dist = Math.sqrt(move_dx * move_dx + move_dy * move_dy)
      if move_dist > 0.1
        @phantom_dist += move_dist
        if @phantom_dist >= 260.0
          @phantom_dist -= 260.0
          @phantom_pulse_ready = true
        end
        @afterimage_timer += 1
        if @afterimage_timer >= 2
          @afterimage_timer = 0
          @afterimages.shift if @afterimages.size >= 5
          @afterimages << [prev_x, prev_y, @rotation, 12]
        end
      end

      kept = []
      i = 0
      len = @afterimages.length
      while i < len
        img = @afterimages[i]
        img[3] -= 1
        kept << img if img[3] > 0
        i += 1
      end
      @afterimages = kept
    end

    # メインショット発射
    if @fire_timer > 0
      @fire_timer -= 1
    else
      @fire_timer = @fire_rate
      fire_shots(bullets, vfx)
      @fired = true
    end

    # ミサイル自動発射
    if @missile_level > 0
      @missile_timer -= 1
      if @missile_timer <= 0
        nearest_enemy = nil
        min_dist_sq = 1_000_000_000.0
        enemies.each do |e|
          next if e.vanished?
          dx = e.x - self.x
          dy = e.y - self.y
          d2 = dx * dx + dy * dy
          if d2 < min_dist_sq
            min_dist_sq = d2
            nearest_enemy = e
          end
        end
        if @missile_level >= 4
          @missile_timer = 34
          if nearest_enemy
            base_ang = Math.atan2(nearest_enemy.y - self.y, nearest_enemy.x - self.x)
            offsets = [-0.45, 0.0, 0.45]
            offsets.each do |off|
              missiles << Missile.new(self.x, self.y, nearest_enemy.x, nearest_enemy.y, is_super: true, launch_angle: base_ang + off)
            end
          end
        else
          @missile_timer = 45 - (@missile_level * 5)
          if nearest_enemy
            missiles << Missile.new(self.x, self.y, nearest_enemy.x, nearest_enemy.y)
          end
        end
      end
    end

    # オービター更新 & 軌跡パーティクル
    @orbiters.each do |orb|
      orb.update(self.x, self.y)
      vfx.emit_orbiter_trail(orb.x, orb.y, orb.is_super)
    end
  end

  def fire_shots(bullets, vfx)
    spd_bonus = @fire_rate_overdrive ? 5.0 : 0.0
    max_dist = @fire_rate_overdrive ? 1150.0 : 1400.0

    # 1. 正面頂点からのショット (shot_level に応じた WAY 拡散)
    front_ang = @rotation
    front_vx = self.x + @radius * Math.cos(front_ang)
    front_vy = self.y + @radius * Math.sin(front_ang)

    if @shot_level >= 6
      # 超強化: HYPER NOVA 7-WAY (中央1本は貫通レーザー、中間2本は貫通プラズマ、外側4本は通常/オーバークロック弾)
      bullets << Bullet.new(front_vx, front_vy, front_ang, 22.0 + spd_bonus, 2, pierce: 2, kind: :laser, max_dist: max_dist)
      vfx.emit_muzzle(front_vx, front_vy, front_ang)

      plasma_angles = [front_ang - 0.14, front_ang + 0.14]
      plasma_angles.each do |ang|
        bullets << Bullet.new(front_vx, front_vy, ang, 20.0 + spd_bonus, 1, pierce: 1, kind: :plasma, max_dist: max_dist)
        vfx.emit_muzzle(front_vx, front_vy, ang)
      end

      outer_kind = @fire_rate_overdrive ? :overclock : :normal
      outer_angles = [front_ang - 0.38, front_ang - 0.26, front_ang + 0.26, front_ang + 0.38]
      outer_angles.each do |ang|
        bullets << Bullet.new(front_vx, front_vy, ang, 18.0 + spd_bonus, 1, pierce: 0, kind: outer_kind, max_dist: max_dist)
        vfx.emit_muzzle(front_vx, front_vy, ang)
      end
    else
      front_angles = []
      case @shot_level
      when 1
        front_angles << front_ang
      when 2
        front_angles << (front_ang - 0.15)
        front_angles << (front_ang + 0.15)
      when 3
        front_angles << (front_ang - 0.25)
        front_angles << front_ang
        front_angles << (front_ang + 0.25)
      when 4
        front_angles << (front_ang - 0.35)
        front_angles << (front_ang - 0.15)
        front_angles << (front_ang + 0.15)
        front_angles << (front_ang + 0.35)
      else # 5
        front_angles << (front_ang - 0.4)
        front_angles << (front_ang - 0.2)
        front_angles << front_ang
        front_angles << (front_ang + 0.2)
        front_angles << (front_ang + 0.4)
      end

      front_kind = @fire_rate_overdrive ? :overclock : :normal
      front_angles.each do |ang|
        bullets << Bullet.new(front_vx, front_vy, ang, 16.0 + spd_bonus, 1, kind: front_kind, max_dist: max_dist)
        vfx.emit_muzzle(front_vx, front_vy, ang)
      end
    end

    # 2. 正面以外の各頂点からも発射 (三角形なら残り2頂点、四角形なら残り3頂点...)
    if @sides > 1
      (@sides - 1).times do |t|
        i = t + 1
        ang = @rotation + i.to_f * (2.0 * Math::PI / @sides.to_f)
        vx = self.x + @radius * Math.cos(ang)
        vy = self.y + @radius * Math.sin(ang)
        if @shape_overdrive
          bullets << Bullet.new(vx, vy, ang, 18.0 + spd_bonus, 1, pierce: 1, kind: :plasma, max_dist: max_dist)
        elsif @fire_rate_overdrive
          bullets << Bullet.new(vx, vy, ang, 16.0 + spd_bonus, 1, kind: :overclock, max_dist: max_dist)
        else
          bullets << Bullet.new(vx, vy, ang)
        end
        vfx.emit_muzzle(vx, vy, ang)
      end
    end
  end

  def draw
    # 速度超強化の残像描画
    if @speed_overdrive && @afterimages.size > 0
      @afterimages.each do |img|
        ax = img[0]
        ay = img[1]
        arot = img[2]
        alpha = img[3] * 14
        alpha = 200 if alpha > 200
        ghost_color = Color.new(60, 240, 255, alpha)
        @sides.times do |i|
          a1 = arot + i * (2.0 * Math::PI / @sides)
          a2 = arot + ((i + 1) % @sides) * (2.0 * Math::PI / @sides)
          x1 = ax + @radius * Math.cos(a1)
          y1 = ay + @radius * Math.sin(a1)
          x2 = ax + @radius * Math.cos(a2)
          y2 = ay + @radius * Math.sin(a2)
          Window.draw_line(x1, y1, x2, y2, color: ghost_color, width: 2.0)
        end
      end
    end

    # オービター超強化時の二重プラズマ軌道リング
    if @orbiter_count >= 5
      inner_col = Color.new(120, 40, 140, 100)
      outer_col = Color.new(40, 140, 160, 100)
      segs = 24
      step = 2.0 * Math::PI / segs
      segs.times do |i|
        a1 = i * step
        a2 = (i + 1) * step
        Window.draw_line(self.x + 115.0 * Math.cos(a1), self.y + 115.0 * Math.sin(a1),
                         self.x + 115.0 * Math.cos(a2), self.y + 115.0 * Math.sin(a2),
                         color: inner_col, width: 1.5)
        Window.draw_line(self.x + 170.0 * Math.cos(a1), self.y + 170.0 * Math.sin(a1),
                         self.x + 170.0 * Math.cos(a2), self.y + 170.0 * Math.sin(a2),
                         color: outer_col, width: 1.5)
      end
    end

    # 無敵中は点滅 (本体のみ。オービターは常に描画)
    visible = @invincible <= 0 || ((@invincible / 4) % 2) == 0
    if visible
      body_color = @hp <= 1 ? COLOR_HEART_RED : Color::GREEN
      @sides.times do |i|
        angle1 = @rotation + i * (2.0 * Math::PI / @sides)
        vx1 = self.x + @radius * Math.cos(angle1)
        vy1 = self.y + @radius * Math.sin(angle1)

        angle2 = @rotation + ((i + 1) % @sides) * (2.0 * Math::PI / @sides)
        vx2 = self.x + @radius * Math.cos(angle2)
        vy2 = self.y + @radius * Math.sin(angle2)

        Window.draw_triangle(self.x, self.y, vx2, vy2, vx1, vy1, color: body_color)
        Window.draw_line(vx1, vy1, vx2, vy2, color: Color::WHITE, width: 1.5)
        Window.draw_rect(vx1 - 3.0, vy1 - 3.0, 6.0, 6.0, color: Color::WHITE)
      end

      # 形状超強化: 逆回転する黄金12角形オーラ枠 & 中心コア
      if @shape_overdrive
        outer_r = @radius * 1.18
        12.times do |i|
          a1 = @omega_rot + i * (2.0 * Math::PI / 12.0)
          a2 = @omega_rot + ((i + 1) % 12) * (2.0 * Math::PI / 12.0)
          ox1 = self.x + outer_r * Math.cos(a1)
          oy1 = self.y + outer_r * Math.sin(a1)
          ox2 = self.x + outer_r * Math.cos(a2)
          oy2 = self.y + outer_r * Math.sin(a2)
          Window.draw_line(ox1, oy1, ox2, oy2, color: COLOR_GOLD, width: 2.0)
        end
        Window.draw_rect(self.x - 5.0, self.y - 5.0, 10.0, 10.0, color: COLOR_GOLD)
      end
    end

    @orbiters.each(&:draw)
  end
end

# ==========================================
# 6. ゲームワールド (Game)
#    自機・敵・弾などの「ステージを跨いで共有されるもの」を一括保持する。
#    どの画面 (シーン) からも同じ Game インスタンスを参照して使う。
# ==========================================
class Game
  def player; @player; end
  def player=(v); @player = v; end
  def camera; @camera; end
  def camera=(v); @camera = v; end
  def bullets; @bullets; end
  def bullets=(v); @bullets = v; end
  def missiles; @missiles; end
  def missiles=(v); @missiles = v; end
  def enemies; @enemies; end
  def enemies=(v); @enemies = v; end
  def items; @items; end
  def items=(v); @items = v; end
  def vfx; @vfx; end
  def vfx=(v); @vfx = v; end
  def damage_texts; @damage_texts; end
  def damage_texts=(v); @damage_texts = v; end
  def crt_enabled; @crt_enabled; end
  def crt_enabled=(v); @crt_enabled = v; end
  def collision_mode; @collision_mode; end
  def collision_mode=(v); @collision_mode = v; end
  def sfx; @sfx; end
  def best_score; @best_score; end
  def new_record; @new_record; end
  def kills; @kills; end
  def max_combo; @max_combo; end
  def frames_alive; @frames_alive; end

  def spawn_damage_text(t)
    @damage_texts.shift if @damage_texts.size >= MAX_DAMAGE_TEXTS
    @damage_texts << t
  end

  def initialize
    # ゲーム固有のアクションマッピング (ポーズ操作)
    Input.define_action(:pause, keys: [:escape, :p], gamepad: [:start, :back], mouse: [:right])
    Input.virtual_pad = VirtualPad.twin_stick

    @sfx = Sfx.new
    @best_score = 0
    @crt_enabled = true
    @crt_shader = nil
    @shockwave_shader = nil
    @collision_mode = :exact # :exact (Collision GJK) または :simple (円判定)
    @show_profiler = false
    @profiler_stage = UI::Stage.new(width: 1280, height: 720)
    @profiler_stage.window("Profiler [F3 / TAB]", 20, 50, width: 320, height: 270) do |w|
      w.profile_graph(width: 296, flex: 1, max_ms: 33.33)
    end
    @crt_time = 0.0
    reset_world
  end

  # 新しいゲームを開始 (ワールドを初期化して開始音を鳴らす)
  def new_game
    reset_world
    @sfx.play(Sfx::LEVELUP, 10)
    self
  end

  # ワールド全体を初期状態に戻す (リトライ時にも使用)
  def reset_world
    @player = Player.new(1280.0 / 2.0, 720.0 / 2.0)
    @camera = Camera.new(target: @player, smooth_speed: 0.8)
    @bullets = []
    @missiles = []
    @enemies = []
    @items = []
    if @vfx
      @vfx.clear
    else
      @vfx = GameParticleVfx.new
    end
    @damage_texts = []
    @lightning_arcs = []
    @gravity_charge = 0
    @gravity_natural_timer = 0
    @gravity_lightning_cd = 0
    @spawn_timer = 0
    @spawn_interval = 50.0
    @enemy_stock = 0
    @wave_minute = 0
    @boss_spawn_timer = 1200 # 20秒ごとに出現
    @warning_timer = 0

    # 演出
    @hitstop = 0         # ヒットストップ残りフレーム
    @damage_flash = 0    # 被弾時の赤フラッシュ残りフレーム

    # ポストエフェクト演出 (衝撃波 & グリッチ)
    @shockwave_timer = 0
    @shockwave_max_timer = 50
    @shockwave_cx = 0.5
    @shockwave_cy = 0.5
    @shockwave_radius = 0.0
    @shockwave_force = 0.0
    @glitch_timer = 0

    # 戦績
    @frames_alive = 0
    @kills = 0
    @combo = 0
    @combo_timer = 0
    @max_combo = 0
    @new_record = false

    # 死亡演出
    @player_dead = false
    @death_timer = 0
  end

  def add_shake(amount)
    @camera.shake([amount * 1.5, 20.0].min, 15)
  end

  def add_hitstop(frames)
    @hitstop = frames if frames > @hitstop
  end

  # 経過時間に応じた敵HP倍率 (4分までは線形、4分以降はサドンデス急上昇)
  def enemy_hp_multiplier
    min = @frames_alive / 3600.0
    if min <= 4.0
      1.0 + min * 0.5
    else
      over = min - 4.0
      3.0 + over * 2.0 + (over * over * 2.5)
    end
  end

  # 経過時間に応じた敵速度倍率 (4分以降は少しずつ加速)
  def enemy_speed_multiplier
    min = @frames_alive / 3600.0
    if min <= 4.0
      1.0
    else
      1.0 + (min - 4.0) * 0.35
    end
  end

  # 経過時間に応じた敵同時上限数 (初期100体、1分=3600フレームごとに+100)
  def max_enemies
    100 + (@frames_alive / 3600) * 100
  end

  def spawn_one_enemy(hp_mult, speed_mult = 1.0)
    px = @player.x
    py = @player.y
    r = rand(100)
    if @frames_alive < 14400
      type = if r < 40
               :fast
             elsif r < 80
               :normal
             else
               :elite
             end
    elsif @frames_alive < 18000
      type = if r < 10
               :fast
             elsif r < 40
               :normal
             else
               :elite
             end
    else
      type = if r < 15
               :normal
             elsif r < 95
               :elite
             else
               :boss
             end
    end
    @enemies << Enemy.new(px, py, type, hp_mult, nil, speed_mult)
  end

  def spawn_enemies
    # スポーン間隔の最短下限を 1.0 (毎フレーム=毎秒60体) まで加速
    if @spawn_interval > 1.0
      @spawn_interval -= 0.02
    end

    px = @player.x
    py = @player.y
    cull_sq = 1200.0 * 1200.0
    hp_mult = enemy_hp_multiplier
    speed_mult = enemy_speed_multiplier
    limit = max_enemies

    # 1分ごとの上限増加ウェーブ (1分: 黄色100体, 2分: 青100体, 3分: 赤100体, 4分: ボス30体, 5分以降: OVERLORD大群)
    current_min = @frames_alive / 3600
    if current_min > @wave_minute
      @wave_minute = current_min
      if current_min == 1
        wave_type = :fast
        count = 100
      elsif current_min == 2
        wave_type = :normal
        count = 100
      elsif current_min == 3
        wave_type = :elite
        count = 100
      elsif current_min == 4
        wave_type = :boss
        count = 30
      elsif current_min == 5
        wave_type = :overlord
        count = 36
        add_shake(12.0)
        @glitch_timer = 90
        @warning_timer = 180
        @sfx.play(Sfx::BOSS_KILL, 20)
      else
        wave_type = :overlord
        count = 40 + (current_min - 5) * 15
        add_shake(12.0)
        @glitch_timer = 90
        @warning_timer = 180
        @sfx.play(Sfx::BOSS_KILL, 20)
      end

      count.times do |i|
        ang = (i.to_f / count.to_f) * (2.0 * Math::PI) + (rand(11) - 5) * (Math::PI / 180.0)
        @enemies << Enemy.new(px, py, wave_type, hp_mult, ang, speed_mult)
      end
    end

    # 画面外遠方 (半径1200px超) に置き去りにされた敵を回収し、逆方向 (逃げ先の前方) に即座に再配置 (ボスは維持)
    @enemies.each do |e|
      next if e.is_boss
      dx = e.x - px
      dy = e.y - py
      if dx * dx + dy * dy > cull_sq
        e.relocate_opposite(px, py, hp_mult, speed_mult)
      end
    end

    # 上限枠に空きがあり、ストックがあるなら即座に補充
    if @enemy_stock > 0 && @enemies.size < limit
      slots = [limit - @enemies.size, @enemy_stock].min
      slots.times { spawn_one_enemy(hp_mult, speed_mult) }
      @enemy_stock -= slots
    end

    @spawn_timer -= 1
    if @spawn_timer <= 0
      @spawn_timer = @spawn_interval.to_i
      batch = if @frames_alive >= 18000
                3
              elsif @frames_alive >= 14400
                2
              else
                1
              end
      batch.times do
        if @enemies.size < limit
          spawn_one_enemy(hp_mult, speed_mult)
        else
          @enemy_stock += 1
        end
      end
    end

    @boss_spawn_timer -= 1
    if @boss_spawn_timer <= 0
      if @frames_alive >= 18000
        @boss_spawn_timer = 300 # 5分以降: 5秒ごとにOVERLORD 2体
        2.times { @enemies << Enemy.new(px, py, :overlord, hp_mult, nil, speed_mult) }
      elsif @frames_alive >= 14400
        @boss_spawn_timer = 600 # 4〜5分: 10秒ごとにボス2体
        2.times { @enemies << Enemy.new(px, py, :boss, hp_mult, nil, speed_mult) }
      else
        @boss_spawn_timer = 1500 # 25秒ごと
        @enemies << Enemy.new(px, py, :boss, hp_mult, nil, speed_mult)
      end
    end
  end

  # 敵同士の重なり防止
  def separate_enemies
    return if @enemies.size < 2

    Sprite.each_pair_spatial(@enemies, cell_size: 96.0) do |e1, e2|
      resolve_enemy_overlap(e1, e2)
    end
  end

  # 敵同士のめり込み解消ヘルパー
  def resolve_enemy_overlap(e1, e2)
    dx = e2.x - e1.x
    r_sum = e1.hit_radius + e2.hit_radius
    return if dx.abs > r_sum
    dy = e2.y - e1.y
    return if dy.abs > r_sum

    d2 = dx * dx + dy * dy
    if d2 < r_sum * r_sum && d2 > 0.0001
      d = Math.sqrt(d2)
      overlap = r_sum - d
      return if overlap <= 0.0
      push = overlap * 0.4
      inv_d = 1.0 / d
      nx = dx * inv_d * push
      ny = dy * inv_d * push

      if e1.is_boss && e2.is_boss
        e1.x -= nx
        e1.y -= ny
        e2.x += nx
        e2.y += ny
      elsif e1.is_boss
        e2.x += nx * 2.0
        e2.y += ny * 2.0
      elsif e2.is_boss
        e1.x -= nx * 2.0
        e1.y -= ny * 2.0
      elsif e1.max_hp > 5 && e2.max_hp <= 5
        e2.x += nx * 2.0
        e2.y += ny * 2.0
      elsif e2.max_hp > 5 && e1.max_hp <= 5
        e1.x -= nx * 2.0
        e1.y -= ny * 2.0
      else
        e1.x -= nx
        e1.y -= ny
        e2.x += nx
        e2.y += ny
      end
    end
  end

  def check_collisions
    contact_damage = 0
    boss_hit = false

    # 1. 通常弾 vs 敵 (Sprite.check: Sweep and Prune による一括高速判定)
    Sprite.check(@bullets, @enemies) do |b, e|
      next if b.already_hit?(e)
      damage_enemy(e, b.damage, b.hit_color, b.x, b.y)
      if b.pierce > 0
        b.record_hit(e)
      else
        b.vanish
      end
    end

    # 2. ミサイル直撃 vs 敵 (Sprite.check)
    Sprite.check(@missiles, @enemies) do |m, e|
      m.explode
    end

    # 3. オービター刃 vs 敵 (Sprite.check)
    Sprite.check(@player.orbiters, @enemies) do |orb, e|
      damage_enemy(e, orb.damage, Color::CYAN, orb.x, orb.y)
    end

    # 4. 自機 vs 敵 (Sprite.check)
    unless @player_dead
      Sprite.check(@player, @enemies) do |p, e|
        if e.is_boss
          boss_hit = true
          contact_damage = 2
        elsif contact_damage < 1
          contact_damage = 1
        end
      end
    end

    # 5. ミサイルの範囲爆発処理
    @missiles.each do |m|
      if m.exploded
        m.exploded = false
        create_explosion(m.x, m.y, m.blast_radius, m.damage, m.is_super)
      end
    end

    # 6. 自機の被弾処理 (無敵時間中は無効)
    if contact_damage > 0 && @player.take_damage(contact_damage)
      on_player_damaged(boss_hit)
    end

    # 7. アイテム取得判定 (自機 vs アイテム: Sprite.check)
    unless @player_dead
      Sprite.check(@player, @items) do |p, item|
        item.vanish
        if item.kind == 1
          pick_heart(item)
        else
          @player.exp += item.value
          @gravity_charge += 1 if @player.magnet_overdrive && @gravity_charge < 16
          @sfx.play(Sfx::GEM, 3)
          # 取得キラキラパーティクル
          gem_col = item.value > 10 ? COLOR_EXP_GREEN : Color::YELLOW
          @vfx.emit_pickup(item.x, item.y, gem_col, false)
        end
      end
    end
  end

  def pick_heart(item)
    if @player.hp < @player.max_hp
      @player.hp += 1
      spawn_damage_text(DamageText.new(@player.x - 30.0, @player.y - 50.0, "+1 HP", COLOR_HEART_RED, 22))
    else
      # HP満タン時はスコアボーナス
      @player.score += 100
      spawn_damage_text(DamageText.new(@player.x - 30.0, @player.y - 50.0, "+100", COLOR_HEART_RED, 22))
    end
    @sfx.play(Sfx::HEAL, 4)
    @vfx.emit_pickup(item.x, item.y, COLOR_HEART_RED, true)
  end

  # 自機被弾時の演出・振動・ノックバック
  def on_player_damaged(boss_hit)
    @combo = 0
    @combo_timer = 0
    @damage_flash = 14
    add_shake(boss_hit ? 8.0 : 5.0)
    add_hitstop(5)
    @sfx.play(Sfx::DAMAGE, 10)

    # 3. 振動フィードバック
    if boss_hit
      Input.vibrate_gamepad(1.0, 1.0, 15, 0) # ボス接触は特大振動
    else
      Input.vibrate_gamepad(0.7, 0.7, 9, 0) # 通常接触
    end
    Input.vibrate(6)

    # 周囲の雑魚を押し返して立て直す余地を作る
    @enemies.each do |e|
      next if e.vanished? || e.is_boss
      dx = e.x - @player.x
      dy = e.y - @player.y
      dist = Math.sqrt(dx * dx + dy * dy)
      if dist < 180.0 && dist > 0.1
        push = 180.0 - dist
        e.x += (dx / dist) * push
        e.y += (dy / dist) * push
      end
    end

    @vfx.emit_player_damage(@player.x, @player.y)

    on_player_death if @player.hp <= 0
  end

  def on_player_death
    @player_dead = true
    @death_timer = 100
    add_shake(10.0)
    add_hitstop(12)
    @sfx.play(Sfx::BOSS_KILL, 30)
    Input.vibrate_gamepad(1.0, 1.0, 36, 0)
    @vfx.emit_player_death(@player.x, @player.y)
  end

  def damage_enemy(e, dmg, text_color, hit_x = e.x, hit_y = e.y)
    e.hp -= dmg
    e.flash = 3
    @sfx.play(Sfx::HIT, 3)
    spawn_damage_text(DamageText.new(e.x, e.y - e.radius, dmg, text_color))
    # 被弾スパーク
    @vfx.emit_hit(hit_x, hit_y, text_color)

    if e.hp <= 0
      e.vanish
      kill_enemy(e)
    end
  end

  def combo_multiplier
    1 + @combo / 10
  end

  def kill_enemy(e)
    # コンボ & スコア加算
    @kills += 1
    @combo += 1
    @combo_timer = 120
    @max_combo = @combo if @combo > @max_combo
    @player.score += e.score_value * combo_multiplier

    @vfx.emit_enemy_kill(e.x, e.y, e.is_boss ? :boss : e.type, e.color)

    if e.is_boss
      # ボス撃破：大爆発＆大量ジェム
      12.times do
        @items << Item.new(e.x + (rand(80) - 40).to_f, e.y + (rand(80) - 40).to_f, 30)
      end
      # 回復ハートドロップ (10% の確率)
      @items << Item.new(e.x, e.y, 0, 1) if rand(100) < 10
      add_shake(9.0)
      add_hitstop(8)
      @sfx.play(Sfx::BOSS_KILL, 20)
      Input.vibrate_gamepad(1.0, 0.6, 18, 0)

      # 画面ポストエフェクト (衝撃波歪み & CRT受信障害グリッチ)
      # ボスのワールド座標をスクリーンUV座標 (0.0〜1.0) に変換
      sx = (e.x - (@camera.x - 640.0)) / 1280.0
      sy = (e.y - (@camera.y - 360.0)) / 720.0
      sx = 0.05 if sx < 0.05
      sx = 0.95 if sx > 0.95
      sy = 0.05 if sy < 0.05
      sy = 0.95 if sy > 0.95
      @shockwave_cx = sx.to_f
      @shockwave_cy = sy.to_f
      @shockwave_max_timer = 50
      @shockwave_timer = @shockwave_max_timer
      @shockwave_radius = 0.0
      @shockwave_force = 0.08
      @glitch_timer = 70
    elsif e.type == :elite
      # エリート撃破
      4.times do
        @items << Item.new(e.x + (rand(40) - 20).to_f, e.y + (rand(40) - 20).to_f, 20)
      end
      # 2% の確率で回復ハートをドロップ
      @items << Item.new(e.x, e.y, 0, 1) if rand(100) < 2
      add_shake(3.0)
      add_hitstop(1)
      @sfx.play(Sfx::EXPLODE, 4)
    else
      # 通常・チビ撃破
      @items << Item.new(e.x, e.y, 10)
      add_shake(0.6)
      @sfx.play(Sfx::KILL, 3)
    end
  end

  def create_explosion(x, y, radius, damage, is_super = false)
    if is_super
      add_shake(4.0)
      @sfx.play(Sfx::EXPLODE, 4)
      @vfx.emit_super_missile_explosion(x, y)
    else
      add_shake(2.5)
      @sfx.play(Sfx::EXPLODE, 4)
      # 爆発パーティクル
      @vfx.emit_missile_explosion(x, y)
    end
    # 範囲内の敵全員にダメージ
    @enemies.each do |e|
      next if e.vanished?
      dx = e.x - x
      dy = e.y - y
      if dx * dx + dy * dy < radius * radius
        damage_enemy(e, damage, is_super ? COLOR_MAGENTA : COLOR_ORANGE)
      end
    end
  end

  # 速度超強化: ファントム衝撃波 (周囲の敵にダメージ＆ノックバック)
  def trigger_phantom_pulse
    px = @player.x
    py = @player.y
    pulse_r = 105.0
    pulse_r2 = pulse_r * pulse_r
    @enemies.each do |e|
      next if e.vanished?
      dx = e.x - px
      dy = e.y - py
      d2 = dx * dx + dy * dy
      if d2 < pulse_r2
        damage_enemy(e, 8, Color::CYAN)
        if !e.vanished? && d2 > 0.01
          d = Math.sqrt(d2)
          push = e.is_boss ? 5.0 : 40.0
          e.x += (dx / d) * push
          e.y += (dy / d) * push
        end
      end
    end
    @vfx.emit_phantom_pulse(px, py)
    @sfx.play(Sfx::EXPLODE, 6)
  end

  # 磁石超強化: 重力シンギュラリティの連鎖電撃 (近い最大3体へ放電)
  def trigger_gravity_lightning
    px = @player.x
    py = @player.y
    max_d2 = 420.0 * 420.0
    targets = []
    dists = []

    i = 0
    len = @enemies.length
    while i < len
      e = @enemies[i]
      if e && !e.vanished?
        dx = e.x - px
        dy = e.y - py
        d2 = dx * dx + dy * dy
        if d2 < max_d2
          if targets.size < 3
            targets << e
            dists << d2
            # 挿入ソートで昇順維持
            j = targets.size - 1
            while j > 0 && dists[j] < dists[j - 1]
              tmp_d = dists[j - 1]
              dists[j - 1] = dists[j]
              dists[j] = tmp_d
              tmp_e = targets[j - 1]
              targets[j - 1] = targets[j]
              targets[j] = tmp_e
              j -= 1
            end
          elsif d2 < dists[2]
            targets[2] = e
            dists[2] = d2
            j = 2
            while j > 0 && dists[j] < dists[j - 1]
              tmp_d = dists[j - 1]
              dists[j - 1] = dists[j]
              dists[j] = tmp_d
              tmp_e = targets[j - 1]
              targets[j - 1] = targets[j]
              targets[j] = tmp_e
              j -= 1
            end
          end
        end
      end
      i += 1
    end

    return if targets.size == 0

    @gravity_charge -= 10
    @gravity_charge = 0 if @gravity_charge < 0
    @gravity_lightning_cd = 36
    @sfx.play(Sfx::LIGHTNING, 6)

    targets.each do |e|
      next if e.vanished?
      @lightning_arcs << LightningArc.new(px, py, e.x, e.y)
      @vfx.emit_lightning_hit(e.x, e.y)
      damage_enemy(e, 14, COLOR_PURPLE)
    end
  end

  # ==========================================
  # フレーム共通更新 & ポストエフェクト描画
  # ==========================================
  def update_frame_common
    # プロファイラ表示トグル ([F3] または [TAB] キー)
    if Input.key_push?(:f3) || Input.key_push?(:tab)
      @show_profiler = !@show_profiler
    end

    @sfx.tick

    # ポストエフェクトタイマー更新 (衝撃波 & CRTグリッチ)
    if @shockwave_timer > 0
      @shockwave_timer -= 1
      progress = 1.0 - (@shockwave_timer.to_f / @shockwave_max_timer.to_f)
      @shockwave_radius = progress * 1.5
      @shockwave_force = (1.0 - progress) * 0.08
    end
    @glitch_timer -= 1 if @glitch_timer > 0
    @crt_time += 0.05

    # CRT エフェクトの初期化とトグル切り替え ([C] キー)
    @crt_shader ||= Shader.new(CRT_FRAGMENT_SHADER)
    if Input.key_push?(:c)
      @crt_enabled = !@crt_enabled
    end

    if Input.key_push?(:m)
      @collision_mode = (@collision_mode == :exact ? :simple : :exact)
    end
  end

  # ポストエフェクト (衝撃波 / CRT) を適用してブロック内の描画を実行 (Profiler.measure(:render) で計測)
  def render_with_post_effects
    Profiler.measure(:render) do
      if @crt_enabled || @shockwave_timer > 0
        @game_screen ||= Image.new(1280, 720)
        Image.render_to(@game_screen) do
          Window.clear(Color::BLACK)
          yield
        end

        current_source = @game_screen

        # 第1段: 衝撃波エフェクト (ボス撃破時の歪み波面)
        if @shockwave_timer > 0
          @shockwave_shader ||= Shader.new(SHOCKWAVE_FRAGMENT_SHADER)
          @shockwave_shader.set_vec2("u_center", @shockwave_cx.to_f, @shockwave_cy.to_f)
          @shockwave_shader.set_float("u_radius", @shockwave_radius.to_f)
          @shockwave_shader.set_float("u_force", @shockwave_force.to_f)

          if @crt_enabled
            @post_screen ||= Image.new(1280, 720)
            Image.render_to(@post_screen) do
              Window.clear(Color::BLACK)
              Window.draw(0, 0, current_source, anchor: :top_left, shader: @shockwave_shader)
            end
            current_source = @post_screen
          else
            Window.clear(Color::BLACK)
            Window.draw(0, 0, current_source, anchor: :top_left, shader: @shockwave_shader)
            current_source = nil
          end
        end

        # 第2段: レトロCRTシェーダー + 受信障害グリッチ
        if @crt_enabled && current_source
          @crt_shader.set_float("u_time", @crt_time.to_f)
          glitch_val = @glitch_timer > 0 ? (@glitch_timer.to_f / 70.0) : 0.0
          @crt_shader.set_float("u_glitch", glitch_val.to_f)

          Window.clear(Color::BLACK)
          Window.draw(0, 0, current_source, anchor: :top_left, shader: @crt_shader)
        end
      else
        Window.clear(Color::BLACK)
        yield
      end
    end
  end

  # プロファイラGUIの描画 (ポストエフェクトの歪みを受けないよう最前面に描画)
  def draw_profiler_gui
    if @show_profiler
      Profiler.measure(:gui) do
        @profiler_stage.update
        @profiler_stage.draw
      end
    end
  end

  # ==========================================
  # プレイ本編の更新と描画
  # ==========================================
  def update_play
    if Input.action_push?(:pause) && !@player_dead
      Scene.push(PauseScene.new(self))
      return
    end

    # デバッグ操作: [B] キーでボスを即座に召喚
    if Input.key_push?(:b)
      @enemies << Enemy.new(@player.x + 200.0, @player.y, :boss, enemy_hp_multiplier)
    end

    @damage_flash -= 1 if @damage_flash > 0
    @warning_timer -= 1 if @warning_timer > 0

    # ヒットストップ中はワールドを止める (カメラ減衰と描画のみ継続)
    if @hitstop > 0
      @hitstop -= 1
      @camera.update
      return
    end

    # コンボ時間切れ
    if @combo_timer > 0
      @combo_timer -= 1
      @combo = 0 if @combo_timer <= 0
    end

    # 1. 敵スポーン
    spawn_enemies unless @player_dead

    # 2. オブジェクト更新 (カテゴリ別にプロファイル計測)
    unless @player_dead
      @frames_alive += 1
      Profiler.measure(:player) do
        @player.update(@bullets, @missiles, @enemies, @vfx, @camera)
        @sfx.play(Sfx::SHOT, 4) if @player.fired
        if @player.phantom_pulse_ready
          @player.phantom_pulse_ready = false
          trigger_phantom_pulse
        end
        if @player.magnet_overdrive
          @gravity_lightning_cd -= 1 if @gravity_lightning_cd > 0
          @gravity_natural_timer += 1
          if @gravity_natural_timer >= 30
            @gravity_natural_timer = 0
            @gravity_charge += 1 if @gravity_charge < 16
          end
          if @gravity_charge >= 10 && @gravity_lightning_cd <= 0 && @enemies.size > 0
            trigger_gravity_lightning
          end
        end
      end
    end

    @bullets.each { |b| b.update }

    Profiler.measure(:missile) do
      @missiles.each { |m| m.update(@enemies, @vfx) }
    end

    Profiler.measure(:enemy_move) do
      @enemies.each { |e| e.update(@player.x, @player.y) }
    end

    Profiler.measure(:separate) do
      separate_enemies
    end

    @items.each { |i| i.update(@player.x, @player.y, @player.magnet_radius, @player.magnet_overdrive) }
    @vfx.update
    @lightning_arcs.each(&:update)
    @damage_texts.each { |t| t.update }

    # 3. 当たり判定 (物理・衝突)
    Profiler.measure(:physics) do
      check_collisions
    end

    # 4. オブジェクトの自然な回収 (Sprite.clean)
    Profiler.measure(:gc) do
      Sprite.clean(@bullets)
      Sprite.clean(@missiles)
      Sprite.clean(@enemies)
      Sprite.clean(@items)
      Sprite.clean(@lightning_arcs)
      Sprite.clean(@damage_texts)

      # 敵を倒して空いた枠へ、ストックから即座にスポーン補充
      limit = max_enemies
      if @enemy_stock > 0 && @enemies.size < limit
        slots = [limit - @enemies.size, @enemy_stock].min
        hp_mult = enemy_hp_multiplier
        speed_mult = enemy_speed_multiplier
        slots.times { spawn_one_enemy(hp_mult, speed_mult) }
        @enemy_stock -= slots
      end
    end

    # カメラ更新 (ターゲット追従 & 画面シェイク減衰)
    @camera.update

    # 5. 死亡演出 → リザルト画面を上に重ねる (背景の戦場はそのまま静止表示)
    if @player_dead
      @death_timer -= 1
      if @death_timer <= 0
        if @player.score > @best_score
          @best_score = @player.score
          @new_record = true
        end
        Scene.push(GameOverScene.new(self))
      end
      return
    end

    # 6. レベルアップ判定 → レベルアップ画面を上に重ねる
    if @player.exp >= @player.exp_to_next
      Scene.push(LevelUpScene.new(self))
    end
  end

  def draw_play
    # 画面外カリング用の可視矩形 (1280x720 + マージン)
    cam_x = @camera.x
    cam_y = @camera.y
    cull_l = cam_x - 720.0
    cull_r = cam_x + 720.0
    cull_t = cam_y - 440.0
    cull_b = cam_y + 440.0

    # ワールド空間描画 (Window.camera ブロック構文)
    Window.camera(@camera) do
      draw_grid
      @items.each { |i| i.draw if i.x >= cull_l && i.x <= cull_r && i.y >= cull_t && i.y <= cull_b }
      @enemies.each { |e| e.draw if e.x >= cull_l && e.x <= cull_r && e.y >= cull_t && e.y <= cull_b }
      @bullets.each { |b| b.draw if b.x >= cull_l && b.x <= cull_r && b.y >= cull_t && b.y <= cull_b }
      @missiles.each(&:draw)
      @lightning_arcs.each(&:draw)
      @player.draw unless @player_dead
      @vfx.draw
      @damage_texts.each { |d| d.draw if d.x >= cull_l && d.x <= cull_r && d.y >= cull_t && d.y <= cull_b }
    end

    # 被弾の赤フラッシュ
    if @damage_flash > 0
      Window.draw_rect(0.0, 0.0, 1280.0, 720.0, color: Color.new(255, 0, 0, @damage_flash * 8), z: 10.0)
    end

    Profiler.measure(:hud) do
      draw_hud
    end
  end

  # ==========================================
  # レベルアップ (ランダム 3 択)
  # ==========================================
  def upgrade_available?(idx)
    case idx
    when 0 then !@player.shape_overdrive
    when 1 then @player.shot_level < 6
    when 2 then @player.orbiter_count < 5
    when 3 then @player.missile_level < 4
    when 4 then !@player.speed_overdrive
    when 5 then !@player.fire_rate_overdrive
    when 6 then !@player.magnet_overdrive
    else true # HP全回復は常に選択可能
    end
  end

  def upgrade_overdrive?(idx)
    case idx
    when 0 then @player.sides >= 10 && !@player.shape_overdrive
    when 1 then @player.shot_level == 5
    when 2 then @player.orbiter_count == 4
    when 3 then @player.missile_level == 3
    when 4 then @player.speed >= 9.0 && !@player.speed_overdrive
    when 5 then @player.fire_rate <= 3 && !@player.fire_rate_overdrive
    when 6 then @player.magnet_radius >= 460.0 && !@player.magnet_overdrive
    else false
    end
  end

  # レベルを 1 上げ、選択可能なアップグレードから最大 3 つ抽選して返す
  def prepare_levelup_choices
    @player.exp -= @player.exp_to_next
    @player.level += 1
    @sfx.play(Sfx::LEVELUP, 10)

    candidates = []
    UPGRADE_COUNT.times do |i|
      candidates << i if upgrade_available?(i)
    end
    choices = []
    while choices.size < 3 && candidates.size > 0
      pick = rand(candidates.size)
      choices << candidates[pick]
      candidates.delete_at(pick)
    end
    choices
  end

  def execute_skill_upgrade(idx)
    is_od = upgrade_overdrive?(idx)
    case idx
    when 0 # 形状強化
      if is_od
        @player.shape_overdrive = true
        @player.sides = 12
        @player.rebuild_shape
      else
        @player.sides += 1
        @player.rebuild_shape
      end
    when 1 # 拡散ショット
      @player.shot_level += 1
    when 2 # 近接回転刃 (オービター)
      @player.orbiter_count += 1
      @player.rebuild_orbiters
    when 3 # 追尾爆発ミサイル
      @player.missile_level += 1
    when 4 # 移動速度
      if is_od
        @player.speed_overdrive = true
        @player.speed = 10.5
      else
        @player.speed += 1.0
      end
    when 5 # 連射速度 (通常下限 3、超強化で 1)
      if is_od
        @player.fire_rate_overdrive = true
        @player.fire_rate = 1
      else
        @player.fire_rate -= 2
        @player.fire_rate = 3 if @player.fire_rate < 3
      end
    when 6 # 磁石範囲
      if is_od
        @player.magnet_overdrive = true
        @player.magnet_radius = 1200.0
      else
        @player.magnet_radius += 60.0
      end
    when 7 # HP全回復
      @player.hp = @player.max_hp
    end

    if is_od
      @vfx.emit_overdrive_unlock(@player.x, @player.y)
      add_shake(6.0)
      @sfx.play(Sfx::OVERDRIVE, 10)
    else
      @vfx.emit_levelup(@player.x, @player.y)
      @sfx.play(Sfx::HEAL, 4)
    end
  end

  def upgrade_title(idx)
    if upgrade_overdrive?(idx)
      return case idx
             when 0 then "* OMEGA SHAPE [OVERDRIVE]"
             when 1 then "* HYPER NOVA [OVERDRIVE]"
             when 2 then "* PLASMA CYCLONE [OVERDRIVE]"
             when 3 then "* CLUSTER SALVO [OVERDRIVE]"
             when 4 then "* PHANTOM OVERDRIVE [OVERDRIVE]"
             when 5 then "* GATLING OVERCLOCK [OVERDRIVE]"
             when 6 then "* GRAVITY SINGULARITY [OVERDRIVE]"
             else "REPAIR"
             end
    end

    case idx
    when 0 then "UPGRADE SHAPE"
    when 1 then "SPREAD SHOT"
    when 2 then "ENERGY ORBITER"
    when 3 then "HOMING MISSILE"
    when 4 then "SPEED UP"
    when 5 then "FIRE RATE UP"
    when 6 then "MAGNET RADIUS"
    else "REPAIR"
    end
  end

  def upgrade_desc(idx)
    if upgrade_overdrive?(idx)
      return case idx
             when 0 then "12-Star Core! ALL 12 vertices fire piercing plasma"
             when 1 then "7-Way Laser Barrage! Center piercing beam + plasma spread"
             when 2 then "8 Dual-Ring Blades! Inner 3 + Outer 5 rotating shredders"
             when 3 then "3x Homing Salvo! Wide blast radius & faster multi-lock"
             when 4 then "Speed 10.5 + Afterimage Shockwaves & longer invincibility"
             when 5 then "2x Fire Rate (2f) + High-Speed Overclocked golden shots"
             when 6 then "Wide Vacuum (1200) + Chain Lightning (3 targets) on pickup!"
             else "Recover HP to full (#{@player.hp} -> #{@player.max_hp})"
             end
    end

    case idx
    when 0 then "Sides #{@player.sides} -> #{@player.sides + 1}  (more shots from every vertex)"
    when 1 then "Way #{@player.shot_level} -> #{@player.shot_level + 1}"
    when 2 then "Blades #{@player.orbiter_count} -> #{@player.orbiter_count + 1}"
    when 3 then "Missile Lv #{@player.missile_level} -> #{@player.missile_level + 1}"
    when 4 then "Speed #{@player.speed.to_i} -> #{@player.speed.to_i + 1}"
    when 5
      next_rate = @player.fire_rate - 2
      next_rate = 3 if next_rate < 3
      "Interval #{@player.fire_rate} -> #{next_rate} frames"
    when 6 then "Range #{@player.magnet_radius.to_i} -> #{@player.magnet_radius.to_i + 60}"
    else "Recover HP to full (#{@player.hp} -> #{@player.max_hp})"
    end
  end

  # ==========================================
  # 描画ヘルパー
  # ==========================================
  def time_str(frames)
    sec = frames / 60
    m = sec / 60
    s = sec % 60
    s_str = s < 10 ? "0#{s}" : "#{s}"
    "#{m}:#{s_str}"
  end

  def draw_centered(y, text, size, color, font = Font.sinclair, z: 0.0)
    Window.draw_text(640.0, y, text, font: font, size: size, color: color, align: :center, z: z)
  end

  # ワールド座標系での背景グリッド描画 (カメラの可視範囲のみ描画)
  def draw_grid
    grid_size = 100.0
    half_w = 1280.0 * 0.5
    half_h = 720.0 * 0.5
    left = ((@camera.x - half_w - grid_size) / grid_size).floor * grid_size
    right = ((@camera.x + half_w + grid_size) / grid_size).ceil * grid_size
    top = ((@camera.y - half_h - grid_size) / grid_size).floor * grid_size
    bottom = ((@camera.y + half_h + grid_size) / grid_size).ceil * grid_size

    x = left
    while x <= right
      Window.draw_line(x, top, x, bottom, color: COLOR_GRID_DARK)
      x += grid_size
    end

    y = top
    while y <= bottom
      Window.draw_line(left, y, right, y, color: COLOR_GRID_DARK)
      y += grid_size
    end
  end

  # スクリーン座標系でのグリッド描画 (タイトル画面用)
  def draw_screen_grid(ox, oy)
    grid_size = 100.0
    x = -(ox.to_i % 100).to_f
    while x < 1280.0
      Window.draw_line(x, 0.0, x, 720.0, color: COLOR_GRID_DARK)
      x += grid_size
    end

    y = -(oy.to_i % 100).to_f
    while y < 720.0
      Window.draw_line(0.0, y, 1280.0, y, color: COLOR_GRID_DARK)
      y += grid_size
    end
  end

  def draw_hud
    # HUD (UI: z: 5.0 でワールドやHPバー(z: 1.0)より手前、メニュー(z: 10.0)より奥に配置)
    hud_str = "SCORE: #{@player.score}   TIME: #{time_str(@frames_alive)}   LV: #{@player.level}"
    Window.draw_text(20.0, 20.0, hud_str, font: Font.sinclair, size: 24, color: Color::WHITE, z: 5.0)

    # HP (ハートブロック)
    @player.max_hp.times do |i|
      hx = 20.0 + i.to_f * 30.0
      c = i < @player.hp ? COLOR_HEART_RED : COLOR_HP_GRAY
      Window.draw_rect(hx, 56.0, 24.0, 18.0, color: c, z: 5.0)
    end

    # コンボ表示 (右揃え align: :right)
    if @combo >= 3
      combo_size = 28 + (@combo > 40 ? 20 : @combo / 2)
      combo_str = "#{@combo} COMBO  x#{combo_multiplier}"
      w = Font.sinclair.text_width(combo_str, combo_size)
      ratio = @combo_timer.to_f / 120.0
      Window.draw_text(1260.0, 20.0, combo_str, font: Font.sinclair, size: combo_size, color: COLOR_ORANGE, align: :right, z: 5.0)
      Window.draw_rect(1260.0 - w, 24.0 + combo_size.to_f, w * ratio, 4.0, color: COLOR_ORANGE, z: 5.0)
    end

    # EXPバー (画面下端)
    exp_ratio = @player.exp.to_f / @player.exp_to_next
    exp_ratio = 1.0 if exp_ratio > 1.0
    Window.draw_rect(0.0, 710.0, 1280.0, 10.0, color: COLOR_EXP_BAR_BG, z: 5.0)
    Window.draw_rect(0.0, 710.0, 1280.0 * exp_ratio, 10.0, color: COLOR_EXP_GREEN, z: 5.0)

    # 5分最終ウェーブ警告バナー
    if @warning_timer > 0 && (@warning_timer / 8) % 2 == 0
      Window.draw_rect(0.0, 88.0, 1280.0, 56.0, color: Color.new(120, 10, 25, 190), z: 6.0)
      draw_centered(96.0, "WARNING!! FINAL SWARM - OVERLORD", 34, COLOR_GOLD, Font.sinclair, z: 6.0)
    end

    # デバッグ情報
    pad_str = Input.gamepad_connected?(0) ? "[PAD: ON]" : "[PAD: OFF]"
    stock_str = @enemy_stock > 0 ? " (+#{@enemy_stock})" : ""
    dbg_str = "FPS: #{Window.fps.to_i}  ENEMY: #{@enemies.size}#{stock_str}  VFX: #{@vfx.used_count}  [F3/TAB: Profiler]  #{pad_str}  [C: CRT #{@crt_enabled ? 'ON' : 'OFF'}]  [B: Boss]"
    Window.draw_text(20.0, 684.0, dbg_str, font: Font.sinclair, size: 14, color: COLOR_TEXT_GRAY, z: 5.0)
  end
end

# ==========================================
# 7. シーン定義 (Zenoo::Scene)
#    - 各シーンは `call` メソッド 1 個だけ (更新と描画を分けない)
#    - ポーズ / レベルアップ / ゲームオーバーは PlayScene の上に `Scene.push` で重ねる
#      → 下の PlayScene は自動的に停止し、直前の描画キューがそのまま背景として再描画される
#    - 各シーンで更新と描画を Profiler.measure で計測するため、処理負荷の内訳を正確に追跡可能
# ==========================================

# タイトル画面
class TitleScene < Scene
  def initialize(game)
    @game = game
  end

  def call
    t = frames
    @game.draw_screen_grid(t.to_f * 0.6, t.to_f * 0.3)

    # 中央で回転する多角形 (頂点数が徐々に増える)
    sides = 3 + (t / 90) % 6
    rot = t.to_f * 0.02
    radius = 90.0
    sides.times do |i|
      a1 = rot + i * (2.0 * Math::PI / sides)
      a2 = rot + ((i + 1) % sides) * (2.0 * Math::PI / sides)
      x1 = 640.0 + radius * Math.cos(a1)
      y1 = 330.0 + radius * Math.sin(a1)
      x2 = 640.0 + radius * Math.cos(a2)
      y2 = 330.0 + radius * Math.sin(a2)
      Window.draw_triangle(640.0, 330.0, x2, y2, x1, y1, color: Color::GREEN)
      Window.draw_line(x1, y1, x2, y2, color: Color::WHITE, width: 2.0)
    end

    @game.draw_centered(100.0, "ZENOO SURVIVOR", 56, Color::WHITE, Font.mplus)
    @game.draw_centered(180.0, "Grow your shape. Survive the swarm.", 20, COLOR_TEXT_GRAY)

    if (t / 30) % 2 == 0
      @game.draw_centered(470.0, "PRESS ENTER / A / CLICK TO START", 24, Color::CYAN)
    end

    @game.draw_centered(540.0, "MOVE: WASD / Stick / Hold Left Click    AIM: Mouse / Right Stick", 18, Color::WHITE)
    @game.draw_centered(570.0, "PAUSE: ESC / START / Right Click    CRT: [C]", 18, Color::WHITE)
    @game.draw_centered(630.0, "BEST SCORE: #{@game.best_score}", 22, COLOR_ORANGE) if @game.best_score > 0

    Profiler.measure(:update) do
      if frames > 10 && Input.action_push?(:ui_accept)
        Scene.change(PlayScene.new(@game.new_game))
      end
    end
  end
end

# プレイ本編画面
class PlayScene < Scene
  def initialize(game)
    @game = game
  end

  def call
    Profiler.measure(:update) do
      @game.update_play
    end
    @game.draw_play
  end
end

# ポーズ画面 (PlayScene の上に push して重ねる)
class PauseScene < Scene
  def initialize(game)
    @game = game
  end

  def call
    p = @game.player
    Window.draw_rect(0.0, 0.0, 1280.0, 720.0, color: COLOR_MENU_BG, z: 10.0)
    @game.draw_centered(130.0, "=== PAUSED ===", 40, Color::WHITE, Font.sinclair, z: 10.0)

    shape_str = p.shape_overdrive ? "12 sides [OMEGA]" : "#{p.sides} sides"
    spread_str = p.shot_level >= 6 ? "HYPER 7-WAY [OD]" : "#{p.shot_level} way"
    orbiter_str = p.orbiter_count >= 5 ? "8 blades [CYCLONE]" : "#{p.orbiter_count} blades"
    missile_str = p.missile_level >= 4 ? "Lv 4 [3x SALVO]" : "Lv #{p.missile_level}"
    speed_str = p.speed_overdrive ? "10.5 [PHANTOM]" : "#{p.speed.to_i}"
    rate_str = p.fire_rate_overdrive ? "1 frame [GATLING]" : "#{p.fire_rate} frames"
    magnet_str = p.magnet_overdrive ? "1200 [SINGULARITY]" : "#{p.magnet_radius.to_i}"

    rows = [
      ["LEVEL      : #{p.level}", Color::WHITE],
      ["HP         : #{p.hp} / #{p.max_hp}", Color::WHITE],
      ["SHAPE      : #{shape_str}", p.shape_overdrive ? COLOR_GOLD : Color::WHITE],
      ["SPREAD     : #{spread_str}", p.shot_level >= 6 ? COLOR_GOLD : Color::WHITE],
      ["ORBITER    : #{orbiter_str}", p.orbiter_count >= 5 ? COLOR_GOLD : Color::WHITE],
      ["MISSILE    : #{missile_str}", p.missile_level >= 4 ? COLOR_GOLD : Color::WHITE],
      ["SPEED      : #{speed_str}", p.speed_overdrive ? COLOR_GOLD : Color::WHITE],
      ["FIRE RATE  : #{rate_str}", p.fire_rate_overdrive ? COLOR_GOLD : Color::WHITE],
      ["MAGNET     : #{magnet_str}", p.magnet_overdrive ? COLOR_GOLD : Color::WHITE]
    ]
    rows.each_with_index do |row, i|
      Window.draw_text(420.0, 210.0 + i.to_f * 34.0, row[0], font: Font.sinclair, size: 22, color: row[1], z: 10.0)
    end

    @game.draw_centered(560.0, "ESC / START / Right Click / (B) to Resume", 20, Color::WHITE, Font.sinclair, z: 10.0)
    @game.draw_centered(595.0, "Q / (Y) to Title    [C] CRT: #{@game.crt_enabled ? 'ON' : 'OFF'}    Collision: [Sprite.check / SAP]", 18, COLOR_TEXT_GRAY, Font.sinclair, z: 10.0)

    Profiler.measure(:update) do
      if Input.action_push?(:pause) || Input.action_push?(:ui_cancel)
        Scene.pop
      elsif Input.key_push?(:q) || Input.gamepad_button_push?(:y)
        Scene.change(TitleScene.new(@game))
      end
    end
  end
end

# レベルアップ 3 択画面 (PlayScene の上に push して重ねる)
class LevelUpScene < Scene
  def initialize(game)
    @game = game
    @choices = @game.prepare_levelup_choices
    @cursor = 0
    @prev_mx = Input.mouse_x
    @prev_my = Input.mouse_y
    @flash = 10
  end

  def row_top(i)
    250.0 + i.to_f * 100.0
  end

  def call
    # レベルアップ瞬間の白フラッシュ
    if @flash > 0
      Window.draw_rect(0.0, 0.0, 1280.0, 720.0, color: Color.new(255, 255, 255, @flash * 10), z: 10.0)
      @flash -= 1
    end

    Window.draw_rect(0.0, 0.0, 1280.0, 720.0, color: COLOR_MENU_BG, z: 10.0)
    @game.draw_centered(130.0, "LEVEL UP!", 56, COLOR_EXP_GREEN, Font.sinclair, z: 10.0)
    @game.draw_centered(200.0, "Choose one upgrade", 20, COLOR_TEXT_GRAY, Font.sinclair, z: 10.0)

    @choices.each_with_index do |idx, i|
      top = row_top(i)
      is_selected = (@cursor == i)
      is_od = @game.upgrade_overdrive?(idx)

      if is_od
        if is_selected
          Window.draw_rect(240.0, top, 800.0, 80.0, color: COLOR_OVERDRIVE_HOVER, z: 10.0)
          Window.draw_rect(236.0, top, 4.0, 80.0, color: COLOR_GOLD, z: 10.0)
        else
          Window.draw_rect(240.0, top, 800.0, 80.0, color: COLOR_OVERDRIVE_BG, z: 10.0)
          Window.draw_rect(236.0, top, 4.0, 80.0, color: COLOR_GOLD, z: 10.0)
        end
        title_color = COLOR_GOLD
        desc_color = Color::WHITE
      else
        if is_selected
          Window.draw_rect(240.0, top, 800.0, 80.0, color: COLOR_BUTTON_HOVER, z: 10.0)
          Window.draw_rect(236.0, top, 4.0, 80.0, color: Color::CYAN, z: 10.0)
        else
          Window.draw_rect(240.0, top, 800.0, 80.0, color: Color.new(30, 30, 38, 220), z: 10.0)
        end
        title_color = is_selected ? Color::CYAN : Color::WHITE
        desc_color = COLOR_TEXT_GRAY
      end

      prefix = is_selected ? "> " : "  "
      Window.draw_text(260.0, top + 14.0, "#{prefix}#{@game.upgrade_title(idx)}", font: Font.sinclair, size: 26, color: title_color, z: 10.0)
      Window.draw_text(300.0, top + 48.0, @game.upgrade_desc(idx), font: Font.sinclair, size: 18, color: desc_color, z: 10.0)
    end

    @game.draw_centered(570.0, "[UP/DOWN/Stick] Select   [A / ENTER / Click] Choose", 20, Color::WHITE, Font.sinclair, z: 10.0)

    Profiler.measure(:update) do
      # 上下選択入力
      count = @choices.size
      if Input.action_push?(:ui_up)
        @cursor = (@cursor - 1) % count
        @game.sfx.play(Sfx::SELECT, 2)
      elsif Input.action_push?(:ui_down)
        @cursor = (@cursor + 1) % count
        @game.sfx.play(Sfx::SELECT, 2)
      end

      # マウスホバー選択 (マウスが動いたときだけカーソルを合わせる)
      mx = Input.mouse_x
      my = Input.mouse_y
      mouse_moved = (mx != @prev_mx || my != @prev_my)
      @prev_mx = mx
      @prev_my = my
      mouse_hover_idx = -1
      count.times do |i|
        top = row_top(i)
        if mx >= 240.0 && mx <= 1040.0 && my >= top && my <= top + 80.0
          mouse_hover_idx = i
          @cursor = i if mouse_moved
          break
        end
      end

      # 画面が開いた直後の誤入力防止も frames で 1 行
      return if frames < 20

      buy_pressed = Input.action_push?(:ui_accept)
      if mouse_hover_idx >= 0 && Input.mouse_push?(:left)
        @cursor = mouse_hover_idx
        buy_pressed = true
      end
      return unless buy_pressed

      @game.execute_skill_upgrade(@choices[@cursor])
      Scene.pop
    end
  end
end

# ゲームオーバー画面 (PlayScene の上に push して重ねる)
class GameOverScene < Scene
  def initialize(game)
    @game = game
  end

  def call
    p = @game.player
    Window.draw_rect(0.0, 0.0, 1280.0, 720.0, color: COLOR_MENU_BG, z: 10.0)
    @game.draw_centered(110.0, "GAME OVER", 64, COLOR_HEART_RED, Font.sinclair, z: 10.0)

    lines = [
      "TIME       : #{@game.time_str(@game.frames_alive)}",
      "LEVEL      : #{p.level}",
      "KILLS      : #{@game.kills}",
      "MAX COMBO  : #{@game.max_combo}",
      "SCORE      : #{p.score}",
      "BEST       : #{@game.best_score}"
    ]
    lines.each_with_index do |line, i|
      Window.draw_text(470.0, 220.0 + i.to_f * 40.0, line, font: Font.sinclair, size: 26, color: Color::WHITE, z: 10.0)
    end

    if @game.new_record && (frames / 15) % 2 == 0
      @game.draw_centered(480.0, "NEW RECORD!", 32, COLOR_ORANGE, Font.sinclair, z: 10.0)
    end

    if frames > 45 && (frames / 30) % 2 == 0
      @game.draw_centered(570.0, "PRESS ENTER / A / CLICK TO RETRY", 26, Color::CYAN, Font.sinclair, z: 10.0)
    end

    Profiler.measure(:update) do
      if frames > 45 && Input.action_push?(:ui_accept)
        Scene.change(PlayScene.new(@game.new_game))
      end
    end
  end
end

# ==========================================
# 8. 初期化 & メインループ
# ==========================================
Enemy.init_atlas
game = Game.new
test_max = ENV['ZENOO_TEST_FRAMES'] ? ENV['ZENOO_TEST_FRAMES'].to_i : 0

# 自動テスト時はタイトルを飛ばしてプレイ画面から開始 (ZENOO_TEST_TITLE 指定時はタイトルをテスト)
if test_max > 0 && ENV['ZENOO_TEST_TITLE'] != '1'
  Scene.change(PlayScene.new(game))
else
  Scene.change(TitleScene.new(game))
end

if ENV['ZENOO_TEST_ENEMIES']
  ENV['ZENOO_TEST_ENEMIES'].to_i.times do
    game.enemies << Enemy.new(game.player.x, game.player.y, :normal)
  end
end

Window.loop(1280, 720, "Zenoo Survival Shooting Game") do
  game.update_frame_common

  game.render_with_post_effects do
    Scene.call
  end

  game.draw_profiler_gui
end

if test_max > 0
  puts "Game test completed successfully! (#{test_max} frames, enemies=#{game.enemies.size})"
  puts "=== Profiler Average Times (ms) over last 60 frames ==="
  times = Zenoo::Profiler.average_times(60)
  times.each do |cat, ms|
    printf("  %-15s: %6.2f ms\n", cat, ms)
  end
  printf("  %-15s: %6.2f ms\n", "TOTAL", times.values.sum)
end
