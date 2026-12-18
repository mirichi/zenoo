# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ext/ui'
require 'zenoo/ext/synth'

# ==============================================================================
# YM2151 (8ch FM) + 拡張 PSG (4ch) + 同期 PCM (4ch) = 16ch FM音源風フュージョンアレンジ
# 構成: 全36小節 / BPM 160 / 4/4拍子 / Key: Eb minor / 全長 54.00秒
# 原曲: Gemini（Lyria）で生成した楽曲
# https://share.gemini.google/P9OoXPPmlHk6
# ==============================================================================

# ------------------------------------------------------------------
# 1. カスタム音色パッチ定義 (FM 7種 + PSG 5種 + PCM 6種)
# ------------------------------------------------------------------
CUSTOM_PATCHES = {
  # --- YM2151 FM パッチ (グローバル LFO: lfo_freq: 196, lfo_wave: 2, pmd: 18) ---
  fm_dist_gtr: Synth::FMPatch.new(
    name: "FM Dist Guitar",
    alg: 4, fb: 7, pan: :center,
    pms: 2, lfo_freq: 196, lfo_wave: 2, pmd: 18,
    operators: [
      { ar: 31, d1r: 9,  d2r: 2, rr: 8, d1l: 2, tl: 11, ks: 1, mul: 1, dt1: 2, dt2: 0 },
      { ar: 31, d1r: 4,  d2r: 1, rr: 7, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 1, dt2: 0 },
      { ar: 31, d1r: 12, d2r: 3, rr: 8, d1l: 3, tl: 16, ks: 1, mul: 3, dt1: 6, dt2: 0 },
      { ar: 31, d1r: 5,  d2r: 1, rr: 7, d1l: 1, tl: 3,  ks: 0, mul: 1, dt1: 5, dt2: 0 }
    ]
  ),
  fm_solo_shred: Synth::FMPatch.new(
    name: "FM Solo Shred",
    alg: 4, fb: 7, pan: :center,
    pms: 3, lfo_freq: 196, lfo_wave: 2, pmd: 18,
    operators: [
      { ar: 31, d1r: 7, d2r: 1, rr: 7, d1l: 1, tl: 9,  ks: 1, mul: 1, dt1: 2, dt2: 0 },
      { ar: 31, d1r: 3, d2r: 1, rr: 7, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 1, dt2: 0 },
      { ar: 31, d1r: 9, d2r: 2, rr: 7, d1l: 2, tl: 14, ks: 1, mul: 3, dt1: 6, dt2: 0 },
      { ar: 31, d1r: 4, d2r: 1, rr: 7, d1l: 1, tl: 2,  ks: 0, mul: 2, dt1: 5, dt2: 0 }
    ]
  ),
  fm_lead_harm: Synth::FMPatch.new(
    name: "FM Lead Harmony",
    alg: 4, fb: 6, pan: :center,
    pms: 1, lfo_freq: 196, lfo_wave: 2, pmd: 18,
    operators: [
      { ar: 31, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 16, ks: 1, mul: 2, dt1: 3, dt2: 0 },
      { ar: 31, d1r: 5,  d2r: 1, rr: 7, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
      { ar: 31, d1r: 14, d2r: 3, rr: 8, d1l: 4, tl: 22, ks: 1, mul: 1, dt1: 5, dt2: 0 },
      { ar: 31, d1r: 5,  d2r: 1, rr: 7, d1l: 1, tl: 4,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
    ]
  ),
  fm_horn_brass: Synth::FMPatch.new(
    name: "FM Fusion Brass",
    alg: 4, fb: 6, pan: :center,
    pms: 0,
    operators: [
      { ar: 26, d1r: 9,  d2r: 2, rr: 8, d1l: 2, tl: 15, ks: 1, mul: 1, dt1: 2, dt2: 0 },
      { ar: 30, d1r: 5,  d2r: 1, rr: 8, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
      { ar: 25, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 19, ks: 1, mul: 2, dt1: 6, dt2: 0 },
      { ar: 29, d1r: 5,  d2r: 1, rr: 8, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
    ]
  ),
  fm_rock_bass: Synth::FMPatch.new(
    name: "FM Rock Bass",
    alg: 4, fb: 6, pan: :center,
    pms: 0,
    operators: [
      { ar: 31, d1r: 18, d2r: 5, rr: 9, d1l: 8,  tl: 14, ks: 2, mul: 2, dt1: 0, dt2: 0 },
      { ar: 31, d1r: 8,  d2r: 2, rr: 8, d1l: 2,  tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
      { ar: 31, d1r: 21, d2r: 7, rr: 9, d1l: 11, tl: 20, ks: 2, mul: 4, dt1: 1, dt2: 0 },
      { ar: 31, d1r: 9,  d2r: 3, rr: 8, d1l: 3,  tl: 4,  ks: 1, mul: 1, dt1: 5, dt2: 0 }
    ]
  ),
  fm_rhythm_gtr: Synth::FMPatch.new(
    name: "FM Rhythm Crunch",
    alg: 4, fb: 7, pan: :center,
    pms: 0,
    operators: [
      { ar: 31, d1r: 15, d2r: 5, rr: 10, d1l: 6, tl: 10, ks: 1, mul: 1, dt1: 2, dt2: 0 },
      { ar: 31, d1r: 11, d2r: 4, rr: 10, d1l: 4, tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
      { ar: 31, d1r: 18, d2r: 6, rr: 10, d1l: 7, tl: 18, ks: 1, mul: 3, dt1: 6, dt2: 0 },
      { ar: 31, d1r: 12, d2r: 4, rr: 10, d1l: 5, tl: 4,  ks: 1, mul: 2, dt1: 5, dt2: 0 }
    ]
  ),
  fm_fusion_ep: Synth::FMPatch.new(
    name: "FM Fusion E.Piano",
    alg: 4, fb: 3, pan: :center,
    pms: 0,
    operators: [
      { ar: 31, d1r: 16, d2r: 6, rr: 7, d1l: 12, tl: 32, ks: 2, mul: 14, dt1: 0, dt2: 0 },
      { ar: 31, d1r: 7,  d2r: 3, rr: 7, d1l: 3,  tl: 6,  ks: 1, mul: 1,  dt1: 2, dt2: 0 },
      { ar: 31, d1r: 12, d2r: 5, rr: 7, d1l: 5,  tl: 22, ks: 1, mul: 2,  dt1: 0, dt2: 0 },
      { ar: 31, d1r: 6,  d2r: 3, rr: 7, d1l: 2,  tl: 0,  ks: 1, mul: 1,  dt1: 6, dt2: 0 }
    ]
  ),

  # --- 拡張 PSG パッチ ---
  psg_dive_up: Synth::PSGPatch.new(
    name: "PSG Sweep Up",
    wave: :sawtooth, pitch_sweep: 28.0, pitch_accel: 24.0,
    attack: 0.02, decay: 0.65, sustain: 0.8, release: 0.15,
    lpf_cutoff: 9000.0, volume: 0.72
  ),
  psg_dive_dn: Synth::PSGPatch.new(
    name: "PSG Dive Down",
    wave: :sawtooth, pitch_sweep: -32.0, pitch_accel: -18.0,
    attack: 0.005, decay: 0.7, sustain: 0.4, release: 0.25,
    lpf_cutoff: 8000.0, volume: 0.75
  ),
  psg_sparkle: Synth::PSGPatch.new(
    name: "PSG Sparkle Arp",
    wave: :square, duty: 0.25,
    attack: 0.002, decay: 0.12, sustain: 0.55, release: 0.05, punch: 0.25,
    lpf_cutoff: 9500.0, volume: 0.58
  ),
  psg_sub_bass: Synth::PSGPatch.new(
    name: "PSG Sub Bass",
    wave: :triangle,
    attack: 0.002, decay: 0.14, sustain: 0.75, release: 0.04, punch: 0.35,
    lpf_cutoff: 1800.0, volume: 0.85
  ),
  psg_pad: Synth::PSGPatch.new(
    name: "PSG PWM Pad",
    wave: :square, duty: 0.5, pwm_depth: 0.26, pwm_speed: 3.5,
    attack: 0.04, decay: 0.2, sustain: 0.7, release: 0.18,
    lpf_cutoff: 4800.0, volume: 0.45
  ),

  # --- 同期 PCM ドラムパッチ ---
  dr_kick: Synth::PCMPatch.from_sound_effect(
    name: "Rock Kick", wave: :sine, freq: 165.0, min_freq: 38.0, slide: -520.0,
    sfx_attack: 0.001, sustain: 0.028, punch: 0.55, decay: 0.13, sfx_volume: 0.95, volume: 0.88
  ),
  dr_snare: Synth::PCMPatch.from_sound_effect(
    name: "Rock Snare", wave: :noise, freq: 260.0,
    sfx_attack: 0.001, sustain: 0.035, punch: 0.6, decay: 0.13, lpf_cutoff: 6800.0, sfx_volume: 0.85, volume: 0.80
  ),
  dr_hat: Synth::PCMPatch.from_sound_effect(
    name: "Closed HiHat", wave: :noise, freq: 1100.0,
    sfx_attack: 0.001, sustain: 0.008, decay: 0.035, lpf_cutoff: 13500.0, sfx_volume: 0.55, volume: 0.68
  ),
  dr_ohat: Synth::PCMPatch.from_sound_effect(
    name: "Open HiHat", wave: :noise, freq: 980.0,
    sfx_attack: 0.001, sustain: 0.03, decay: 0.16, lpf_cutoff: 12500.0, sfx_volume: 0.6, volume: 0.72
  ),
  dr_crash: Synth::PCMPatch.from_sound_effect(
    name: "Crash Cymbal", wave: :noise, freq: 620.0,
    sfx_attack: 0.002, sustain: 0.08, punch: 0.3, decay: 0.65, lpf_cutoff: 11500.0, sfx_volume: 0.75, volume: 0.68
  ),
  dr_tom: Synth::PCMPatch.from_sound_effect(
    name: "Rock Tom", pitch_track: true, base_note: :c4, wave: :sine, freq: 210.0, min_freq: 70.0, slide: -240.0,
    sfx_attack: 0.001, sustain: 0.03, punch: 0.45, decay: 0.18, sfx_volume: 0.9, volume: 0.88
  )
}.freeze

# ------------------------------------------------------------------
# 2. 16ch MML スコア (全36小節 = 54.000秒 / BPM 160 / Key: Eb minor)
# ------------------------------------------------------------------
SONG_MML = <<~MML
  // ============================================================================
  // FM Fusion Arrange (BPM 160, 36 Bars = 54.00s, Key: Eb minor)
  // ============================================================================

  // --- FM0: Main Lead Guitar ---
  FM0:  t160 @fm_dist_gtr P-10 v14 q7
  // Intro (Bars 1-2)
  FM0:  r1 | r2 r8 o4 b-8 >d-8 e-8
  // Section A: Main Theme (Bars 3-11)
  FM0:  o4 q7 g-8. e-16 r8 g-8 a-8 b-8 >d-8< b-8 | a-8. g-16 e-8 g-8&g-8 f8 e-8 d-8 | e-8. g-16 a-8 b-8 >d-8. e-16 d-8< b-8 | >d-4 c8 <b-8 a-8 g-8 f8 g-8
  FM0:  g-8. e-16 r8 g-8 a-8 b-8 >d-8< b-8 | a-8. g-16 e-8 b-8&b-8 a-8 g-8 f8 | g-8. a-16 b-8 >d-8 e-8. g-16 a-8 g-8 | b-4 a-8 g-8 a-8 b-8 >d-8< b-8 | >e-2.&e-8 r8
  // Section B: Funky Hard-Rock Riff (Bars 12-19)
  FM0:  o3 v13 q6 e-8 e-16 r16 g-8 a-8 b-16 r16 a-8 g-8 f8 | e-8 e-16 r16 d-8 e-8 g-8 a-8 b-8 a-8 | e-8 e-16 r16 g-8 a-8 b-16 r16 >d-8 c8 <b-8 | q7 >d-4 <b4 b-4 a-4
  FM0:  q6 e-8 e-16 r16 g-8 a-8 b-16 r16 a-8 g-8 f8 | e-8 e-16 r16 d-8 e-8 g-8 a-8 b-8 >d-8 | q7 e-8. d-16 e-8 g-8 a-8. g-16 a-8 b-8 | >d-8 r8 d-8 r8 d-8 e-8 d-8 <b-8
  // Section C: Blazing FM Guitar Solo (Bars 20-27)
  FM0:  @fm_solo_shred v15 q8 o5 a-16&b-4.. a-8 g-8 e-8 d-8 | e-8. g-16 a-8 b-8 a-16 b-16 a-16 g-16 f8 d-8 | e-8. g-16 a-16 b-16 a-16 g-16 e-8 g-8 b-8 >d-8 | c16 <b-16 a-16 g-16 f16 g-16 a-16 b-16 >d-16 c16 <b-16 a-16 b-8 >d-8
  FM0:  <b16 >d-16 e-16 g-16 d-16 e-16 g-16 a-16 e-16 g-16 a-16 b-16 g-16 a-16 b-16 >d-16 | <a-16 b-16 >d-16 e-16 <b-16 >d-16 e-16 g-16 d-16 e-16 g-16 a-16 e-16 g-16 a-16 b-16 | >d-16 c16 <b-16 a-16 b-16 >d-16 e-16 d-16 g-16 e-16 d-16 <b-16 >e-16 d-16 <b-16 a-16 | b-16 >d-16 e-16 g-16 a-16&b-4..&b-4
  // Section D: Final Theme & Grand Outro (Bars 28-36)
  FM0:  @fm_dist_gtr v15 q7 o4 g-8. e-16 r8 g-8 a-8 b-8 >d-8< b-8 | a-8. g-16 e-8 g-8&g-8 f8 e-8 d-8 | e-8. g-16 a-8 b-8 >d-8. e-16 d-8< b-8 | >d-4 c8 <b-8 a-8 b-8 >d-8 e-8
  FM0:  q5 b-8 r8 b8 r8 >d-8 r8 e-8 r8 | q8 g-2 a-2 | o4 e-16 g-16 a-16 b-16 >d-16 e-16 g-16 a-16 b-16 >d-16 e-16 g-16 a-16 b-16 >d-8 | q6 e-8 r8 d-8 r8 q8 e-2& | e-2. r4

  // --- FM1: Harmony Lead / Stereo Double ---
  FM1:  t160 @fm_lead_harm P22 D+6 v11 q7
  // Intro (Bars 1-2)
  FM1:  r1 | r2 r8 o4 g-8 a-8 b-8
  // Section A (Bars 3-11)
  FM1:  o4 e-8. <b-16 r8 >e-8 g-8 g-8 b-8 g-8 | e-8. e-16 <b8 >e-8&e-8 d-8 <b8 a-8 | b-8. >e-16 g-8 g-8 b-8. >d-16 <b-8 g-8 | b-4 a-8 g-8 f8 e-8 d-8 e-8
  FM1:  e-8. <b-16 r8 >e-8 g-8 g-8 b-8 g-8 | e-8. e-16 <b8 >g-8&g-8 f8 e-8 d-8 | e-8. g-16 g-8 b-8 b-8. >e-16 g-8 e-8 | g-4 f8 e-8 g-8 g-8 b-8 g-8 | >b-2.&b-8 r8
  // Section B (Bars 12-19)
  FM1:  o4 r1 | r2 r8 d-8 e-8 g-8 | r1 | >b-4 g-4 f4 e-4
  FM1:  r1 | r2 r8 e-8 g-8 b-8 | q7 <b-8. a-16 b-8 >e-8 g-8. e-16 g-8 g-8 | b-8 r8 b-8 r8 b-8 >d-8 <b-8 a-8
  // Section C (Bars 20-27)
  FM1:  r1 | r2 r4 o5 <b-8 a-8 | r1 | r2 r4 g-8 b-8
  FM1:  r1 | r2 r4 o5 e-8 g-8 | v12 q8 b-16 a-16 g-16 f16 g-16 b-16 >d-16 <b-16 >e-16 d-16 <b-16 a-16 >d-16 <b-16 a-16 g-16 | g-16 b-16 >d-16 e-16 g-16&g-4..&g-4
  // Section D (Bars 28-36)
  FM1:  v12 q7 o4 e-8. <b-16 r8 >e-8 g-8 g-8 b-8 g-8 | e-8. e-16 <b8 >e-8&e-8 d-8 <b8 a-8 | b-8. >e-16 g-8 g-8 b-8. >d-16 <b-8 g-8 | b-4 a-8 g-8 f8 g-8 b-8 >d-8
  FM1:  q5 g-8 r8 g-8 r8 b-8 r8 >d-8 r8 | q8 e-2 f2 | o4 <b-16 >e-16 g-16 g-16 b-16 >d-16 e-16 g-16 g-16 b-16 >d-16 e-16 g-16 g-16 b-8 | q6 b-8 r8 a-8 r8 q8 b-2& | b-2. r4

  // --- FM2: Rock / Slap Bass ---
  FM2:  t160 @fm_rock_bass pC v14 q6
  // Intro (Bars 1-2)
  FM2:  r1 | r2 r8 o2 d-8 e-8 g-8
  // Section A (Bars 3-11)
  FM2:  o2 e-8. e-16 >e-8< e-8 e-8 >e-16< r16 e-8 >e-8< | <b8. b16 >b8< b8 >d-8. d-16 >d-8< d-8 | g-8. g-16 >g-8< g-8 a-8. a-16 >a-8< a-8 | b-8. b-16 >b-8< b-8 >d-8. d-16 >d-8< d-8
  FM2:  e-8. e-16 >e-8< e-8 e-8 >e-16< r16 e-8 >e-8< | <b8. b16 >b8< b8 >d-8. d-16 >d-8< d-8 | g-8. g-16 >g-8< g-8 a-8. a-16 >a-8< a-8 | b-8 b-8 c8 c8 d-8 d-8 e-8 f8 | e-8 r8 e-8 r8 r2
  // Section B (Bars 12-19)
  FM2:  o2 e-8 e-16 r16 g-8 a-8 b-16 r16 a-8 g-8 f8 | e-8 e-16 r16 d-8 e-8 g-8 a-8 b-8 a-8 | e-8 e-16 r16 g-8 a-8 b-16 r16 >d-8 c8 <b-8 | q7 >d-4 <b4 b-4 a-4
  FM2:  q6 e-8 e-16 r16 g-8 a-8 b-16 r16 a-8 g-8 f8 | e-8 e-16 r16 d-8 e-8 g-8 a-8 b-8 >d-8 | e-8. d-16 e-8 g-8 a-8. g-16 a-8 b-8 | >d-8 r8 d-8 r8 d-8 e-8 d-8 <b-8
  // Section C (Bars 20-27)
  FM2:  o2 e-8 e-8 >e-8< e-8 e-8 e-8 >e-8< e-8 | d-8 d-8 >d-8< d-8 d-8 d-8 >d-8< d-8 | <b8 b8 >b8< b8 b8 b8 >b8< b8 | b-8 b-8 >b-8< b-8 b-8 b-8 >b-8< b-8
  FM2:  b8 b8 >b8< b8 b8 b8 >b8< b8 | >d-8 d-8 >d-8< d-8 d-8 d-8 >d-8< d-8 | e-8 e-8 e-8 e-8 g-8 g-8 g-8 g-8 | a-8 a-8 a-8 a-8 b-8 b-8 b-8 b-8
  // Section D (Bars 28-36)
  FM2:  o2 e-8. e-16 >e-8< e-8 e-8 >e-16< r16 e-8 >e-8< | <b8. b16 >b8< b8 >d-8. d-16 >d-8< d-8 | g-8. g-16 >g-8< g-8 a-8. a-16 >a-8< a-8 | b-8 b-8 c8 c8 d-8 d-8 e-8 d-8
  FM2:  q5 b-8 r8 b8 r8 >d-8 r8 e-8 r8 | q7 <a-8 a-8 a-8 a-8 b-8 b-8 b-8 b-8 | o2 e-16 g-16 a-16 b-16 >d-16 e-16 g-16 a-16 b-16 >d-16 e-16 g-16 a-16 b-16 >d-8 | q6 e-8 r8 d-8 r8 q8 e-2& | e-2. r4

  // --- FM3: Fusion Brass High ---
  FM3:  t160 @fm_horn_brass P-45 v11 q6
  // Intro (Bars 1-2)
  FM3:  r1 | r1
  // Section A (Bars 3-11)
  FM3:  o5 e-8. e-16 r8 e-8 r2 | d-4 r8 d-8 f4 r4 | g-8. g-16 r8 g-8 a-4 r4 | b-4 r8 b-8 >d-4 r4
  FM3:  e-8. e-16 r8 e-8 r2 | d-4 r8 d-8 f4 r4 | g-8. g-16 r8 g-8 a-4 r4 | q7 b-4 a-4 g-4 f4 | g-8 r8 g-8 r8 r2
  // Section B (Bars 12-19)
  FM3:  o5 r2. r8 d-8 | r1 | r2. r8 e-8 | q6 f4 e-4 d-4 c4
  FM3:  r2 r8 e-8 g-8 r8 | r2 r8 f8 a-8 r8 | r4 e-8 r8 r4 a-8 r8 | b-8 r8 b-8 r8 r2
  // Section C (Bars 20-27)
  FM3:  o5 e-4 r2. | d-4 r2. | <b4 r2. | b-4 r2.
  FM3:  b4 r4 r8 b8 r4 | >d-4 r4 r8 d-8 r4 | e-4 r4 g-4 r4 | a-4 r4 b-4 r4
  // Section D (Bars 28-36)
  FM3:  v12 o5 e-8. e-16 r8 e-8 r2 | d-4 r8 d-8 f4 r4 | g-8. g-16 r8 g-8 a-4 r4 | q7 b-4 a-4 g-4 f4
  FM3:  q5 d-8 r8 e-8 r8 f8 r8 g-8 r8 | q8 a-2 b-2 | o4 e-16 g-16 a-16 b-16 >d-16 e-16 g-16 a-16 b-16 >d-16 e-16 g-16 a-16 b-16 >d-8 | q6 g-8 r8 f8 r8 q8 g-2& | g-2. r4

  // --- FM4: Fusion Brass Mid ---
  FM4:  t160 @fm_horn_brass P45 D-5 v10 q6
  // Intro (Bars 1-2)
  FM4:  r1 | r1
  // Section A (Bars 3-11)
  FM4:  o4 b-8. b-16 r8 b-8 r2 | b4 r8 b8 >d-4 r4 | d-8. d-16 r8 d-8 e-4 r4 | f4 r8 f8 a-4 r4
  FM4:  b-8. b-16 r8 b-8 r2 | b4 r8 b8 >d-4 r4 | d-8. d-16 r8 d-8 e-4 r4 | q7 f4 e-4 d-4 d-4 | e-8 r8 e-8 r8 r2
  // Section B (Bars 12-19)
  FM4:  o4 r2. r8 b-8 | r1 | r2. r8 b-8 | q6 d-4 <b4 b-4 a-4
  FM4:  r2 r8 b-8 >e-8 r8 | r2 r8 d-8 f8 r8 | r4 <b-8 r8 r4 >e-8 r8 | f8 r8 f8 r8 r2
  // Section C (Bars 20-27)
  FM4:  o4 b-4 r2. | a-4 r2. | g-4 r2. | f4 r2.
  FM4:  g-4 r4 r8 g-8 r4 | a-4 r4 r8 a-8 r4 | b-4 r4 >d-4 r4 | e-4 r4 f4 r4
  // Section D (Bars 28-36)
  FM4:  v11 o4 b-8. b-16 r8 b-8 r2 | b4 r8 b8 >d-4 r4 | d-8. d-16 r8 d-8 e-4 r4 | q7 f4 e-4 d-4 d-4
  FM4:  q5 b-8 r8 b8 r8 >d-8 r8 e-8 r8 | q8 e-2 f2 | o4 <b-16 >e-16 g-16 g-16 b-16 >d-16 e-16 g-16 g-16 b-16 >d-16 e-16 g-16 g-16 b-8 | q6 e-8 r8 d-8 r8 q8 e-2& | e-2. r4

  // --- FM5: Crunch Rhythm Guitar ---
  FM5:  t160 @fm_rhythm_gtr P58 v9 q5
  // Intro (Bars 1-2)
  FM5:  r1 | r1
  // Section A (Bars 3-11)
  FM5:  o3 [e-8 e-8 r8 e-8 r8 e-8 e-8 r8]1 | <b8 b8 r8 b8 >d-8 d-8 r8 d-8 | g-8 g-8 r8 g-8 a-8 a-8 r8 a-8 | b-8 b-8 r8 b-8 >d-8 d-8 r8 d-8
  FM5:  e-8 e-8 r8 e-8 r8 e-8 e-8 r8 | <b8 b8 r8 b8 >d-8 d-8 r8 d-8 | g-8 g-8 r8 g-8 a-8 a-8 r8 a-8 | b-8 b-8 c8 c8 d-8 d-8 e-8 f8 | e-8 r8 e-8 r8 r2
  // Section B (Bars 12-19)
  FM5:  o3 e-8 e-16 r16 g-8 a-8 b-16 r16 a-8 g-8 f8 | e-8 e-16 r16 d-8 e-8 g-8 a-8 b-8 a-8 | e-8 e-16 r16 g-8 a-8 b-16 r16 >d-8 c8 <b-8 | q7 >d-4 <b4 b-4 a-4
  FM5:  q5 e-8 e-16 r16 g-8 a-8 b-16 r16 a-8 g-8 f8 | e-8 e-16 r16 d-8 e-8 g-8 a-8 b-8 >d-8 | e-8. d-16 e-8 g-8 a-8. g-16 a-8 b-8 | >d-8 r8 d-8 r8 r2
  // Section C (Bars 20-27)
  FM5:  o3 [e-8 e-8 e-8 e-8 e-8 e-8 e-8 e-8]1 | [d-8 d-8 d-8 d-8 d-8 d-8 d-8 d-8]1 | [<b8 b8 b8 b8 b8 b8 b8 b8]1 | [b-8 b-8 b-8 b-8 b-8 b-8 b-8 b-8]1
  FM5:  [b8 b8 b8 b8 b8 b8 b8 b8]1 | [>d-8 d-8 d-8 d-8 d-8 d-8 d-8 d-8]1 | e-8 e-8 e-8 e-8 g-8 g-8 g-8 g-8 | a-8 a-8 a-8 a-8 b-8 b-8 b-8 b-8
  // Section D (Bars 28-36)
  FM5:  o3 e-8 e-8 r8 e-8 r8 e-8 e-8 r8 | <b8 b8 r8 b8 >d-8 d-8 r8 d-8 | g-8 g-8 r8 g-8 a-8 a-8 r8 a-8 | b-8 b-8 c8 c8 d-8 d-8 e-8 d-8
  FM5:  b-8 r8 b8 r8 >d-8 r8 e-8 r8 | q7 <a-8 a-8 a-8 a-8 b-8 b-8 b-8 b-8 | r1 | q6 e-8 r8 d-8 r8 q8 e-2& | e-2. r4

  // --- FM6: Fusion E.Piano Comping ---
  FM6:  t160 @fm_fusion_ep P-55 v9 q6
  // Intro (Bars 1-2)
  FM6:  r1 | r1
  // Section A (Bars 3-11)
  FM6:  o4 r8 g-8 r8 b-8 r8 >d-8 r4 | r8 g-8 r8 b8 r8 a-8 r4 | r8 b-8 r8 >d-8 r8 e-8 r4 | r8 d-8 r8 f8 r8 f8 r4
  FM6:  r8 g-8 r8 b-8 r8 >d-8 r4 | r8 g-8 r8 b8 r8 a-8 r4 | r8 b-8 r8 >d-8 r8 e-8 r4 | r8 d-8 r8 f8 r8 f8 r4 | g-8 r8 g-8 r8 r2
  // Section B (Bars 12-19)
  FM6:  r1 | r1 | r1 | o4 a-4 g-4 f4 e-4
  FM6:  o4 r8 g-8 r8 b-8 r4 g-8 r8 | r8 g-8 r8 b-8 r4 a-8 r8 | r8 g-8 r8 b-8 r8 c8 r8 e-8 | f8 r8 f8 r8 r2
  // Section C (Bars 20-27)
  FM6:  o4 r8 g-8 r8 b-8 r8 >d-8 r4 | r8 f8 r8 a-8 r8 >d-8 r4 | r8 g-8 r8 b8 r8 >e-8 r4 | r8 d-8 r8 f8 r8 a-8 r4
  FM6:  r8 g-8 r8 b8 r8 >e-8 r4 | r8 a-8 r8 >d-8 r8 f8 r4 | r8 g-8 r8 b-8 r8 b-8 r8 >d-8 | r8 c8 r8 e-8 r8 d-8 r8 f8
  // Section D (Bars 28-36)
  FM6:  o4 r8 g-8 r8 b-8 r8 >d-8 r4 | r8 g-8 r8 b8 r8 a-8 r4 | r8 b-8 r8 >d-8 r8 e-8 r4 | r8 d-8 r8 f8 r8 a-8 r4
  FM6:  b-8 r8 b8 r8 >d-8 r8 e-8 r8 | q7 c2 d-2 | r1 | q6 b-8 r8 a-8 r8 q8 b-2& | b-2. r4

  // --- FM7: Brass 3rd Voice & Bell Accent ---
  FM7:  t160 @fm_horn_brass pC v9 q6
  // Intro (Bars 1-2)
  FM7:  r1 | r1
  // Section A (Bars 3-11)
  FM7:  r1 | r1 | r1 | r1
  FM7:  @bell o5 e-8 r8 b-8 r8 >d-8 r4. | <b8 r8 g-8 r8 >d-8 r4. | <g-8 r8 >d-8 r8 e-8 r4. | d-4 c4 <b-4 a-4 | @fm_horn_brass o4 b-8 r8 b-8 r8 r2
  // Section B (Bars 12-19)
  FM7:  r1 | r1 | r1 | o4 f4 e-4 d-4 c4
  FM7:  r1 | r1 | r1 | o4 b-8 r8 b-8 r8 r2
  // Section C (Bars 20-27)
  FM7:  r1 | r1 | r1 | r1 | r1 | r1 | r1 | r1
  // Section D (Bars 28-36)
  FM7:  @bell o5 e-8 r8 b-8 r8 >d-8 r4. | <b8 r8 g-8 r8 >d-8 r4. | <g-8 r8 >d-8 r8 e-8 r4. | @fm_horn_brass o4 f4 e-4 d-4 c4
  FM7:  q5 d-8 r8 e-8 r8 f8 r8 g-8 r8 | q8 c2 d-2 | r1 | q6 <b-8 r8 a-8 r8 q8 b-2& | b-2. r4

  // --- PSG0: Sweep FX & Sparkle Arpeggio ---
  PSG0: t160 @psg_dive_up P-30 v12 q7
  // Intro (Bars 1-2)
  PSG0: o3 e-1 | r1
  // Section A (Bars 3-11)
  PSG0: @psg_sparkle v8 q6 o5 e-16 g-16 b-16 >d-16 e-16 d-16 <b-16 g-16 e-16 g-16 b-16 >d-16 e-16 d-16 <b-16 g-16
  PSG0: <b16 >e-16 g-16 b16 >e-16 <b16 g-16 e-16 >d-16 f16 a-16 >d-16 f16 d-16 <a-16 f16
  PSG0: g-16 b-16 >d-16 g-16 b-16 g-16 d-16 <b-16 a-16 >c16 e-16 a-16 >c16 <a-16 e-16 c16
  PSG0: b-16 >d-16 f16 b-16 >d-16 <b-16 f16 d-16 >d-16 f16 a-16 >d-16 f16 d-16 <a-16 f16
  PSG0: e-16 g-16 b-16 >d-16 e-16 d-16 <b-16 g-16 e-16 g-16 b-16 >d-16 e-16 d-16 <b-16 g-16
  PSG0: <b16 >e-16 g-16 b16 >e-16 <b16 g-16 e-16 >d-16 f16 a-16 >d-16 f16 d-16 <a-16 f16
  PSG0: g-16 b-16 >d-16 g-16 b-16 g-16 d-16 <b-16 a-16 >c16 e-16 a-16 >c16 <a-16 e-16 c16
  PSG0: b-16 >d-16 f16 a-16 b-16 a-16 f16 d-16 b-16 >d-16 f16 a-16 b-16 >d-16 f16 d-16
  PSG0: e-8 r8 e-8 r8 r2
  // Section B (Bars 12-19)
  PSG0: r1 | r1 | r1 | r1
  PSG0: o5 e-16 r16 g-16 r16 b-16 r16 >d-16 r16 <e-16 r16 g-16 r16 b-16 r16 >d-16 r16
  PSG0: <e-16 r16 g-16 r16 b-16 r16 >d-16 r16 <e-16 r16 g-16 r16 b-16 r16 >d-16 r16
  PSG0: <e-16 g-16 b-16 >e-16 <e-16 g-16 b-16 >e-16 <a-16 >c16 e-16 a-16 <a-16 >c16 e-16 a-16
  PSG0: b-8 r8 b-8 r8 r2
  // Section C (Bars 20-27)
  PSG0: r1 | r1 | r1 | r1
  PSG0: o5 b16 >e-16 g-16 b16 >e-16 <b16 g-16 e-16 b16 >e-16 g-16 b16 >e-16 <b16 g-16 e-16
  PSG0: >d-16 f16 a-16 >d-16 f16 d-16 <a-16 f16 >d-16 f16 a-16 >d-16 f16 d-16 <a-16 f16
  PSG0: e-16 g-16 b-16 >e-16 g-16 e-16 <b-16 g-16 g-16 b-16 >d-16 g-16 b-16 g-16 d-16 <b-16
  PSG0: a-16 >c16 e-16 a-16 >c16 <a-16 e-16 c16 b-16 >d-16 f16 b-16 >d-16 <b-16 f16 d-16
  // Section D (Bars 28-36)
  PSG0: o5 e-16 g-16 b-16 >d-16 e-16 d-16 <b-16 g-16 e-16 g-16 b-16 >d-16 e-16 d-16 <b-16 g-16
  PSG0: <b16 >e-16 g-16 b16 >e-16 <b16 g-16 e-16 >d-16 f16 a-16 >d-16 f16 d-16 <a-16 f16
  PSG0: g-16 b-16 >d-16 g-16 b-16 g-16 d-16 <b-16 a-16 >c16 e-16 a-16 >c16 <a-16 e-16 c16
  PSG0: b-16 >d-16 f16 a-16 b-16 a-16 f16 d-16 b-16 >d-16 f16 a-16 b-16 >d-16 f16 d-16
  PSG0: q5 b-8 r8 b8 r8 >d-8 r8 e-8 r8 | q6 [a-16 >c16 e-16 a-16]2 [b-16 >d-16 f16 b-16]2 | r1 | r1 | r4 @psg_dive_dn v12 q8 o5 e-2.

  // --- PSG1: Sub Bass ---
  PSG1: t160 @psg_sub_bass pC v9 q7
  // Intro (Bars 1-2)
  PSG1: r1 | r1
  // Section A (Bars 3-11)
  PSG1: o2 e-1 | <b2 >d-2 | g-2 a-2 | b-2 >d-2 | e-1 | <b2 >d-2 | g-2 a-2 | b-4 c4 d-4 f4 | e-8 r8 e-8 r8 r2
  // Section B (Bars 12-19)
  PSG1: o2 e-4. g-8 b-4 a-4 | e-4. d-8 g-4 a-4 | e-4. g-8 b-4 >c4 | d-4 <b4 b-4 a-4
  PSG1: e-4. g-8 b-4 a-4 | e-4. d-8 g-4 b-4 | e-4. g-8 a-4 b-4 | >d-8 r8 d-8 r8 r2
  // Section C (Bars 20-27)
  PSG1: o2 e-1 | d-1 | <b1 | b-1 | b1 | >d-1 | e-2 g-2 | a-2 b-2
  // Section D (Bars 28-36)
  PSG1: o2 e-1 | <b2 >d-2 | g-2 a-2 | b-4 c4 d-4 f4 | b-8 r8 b8 r8 >d-8 r8 e-8 r8 | <a-2 b-2 | r1 | e-8 r8 d-8 r8 e-2& | e-2. r4

  // --- PSG2: Stereo PWM Pad ---
  PSG2: t160 @psg_pad P35 v6 q7
  // Intro (Bars 1-2)
  PSG2: r1 | r1
  // Section A (Bars 3-11)
  PSG2: o4 b-1 | g-2 a-2 | b-2 >c2 | d-2 f2 | <b-1 | g-2 a-2 | b-2 >c2 | d-1 | e-8 r8 e-8 r8 r2
  // Section B (Bars 12-19)
  PSG2: r1 | r1 | r1 | r1 | r1 | r1 | r1 | r1
  // Section C (Bars 20-27)
  PSG2: o4 b-1 | a-1 | g-1 | f1 | g-1 | a-1 | b-2 >d-2 | e-2 f2
  // Section D (Bars 28-36)
  PSG2: o4 b-1 | g-2 a-2 | b-2 >c2 | d-1 | r1 | e-2 f2 | r1 | r2 g-2& | g-2. r4

  // --- PSG3: 16th Ghost Percussion ---
  PSG3: t160 @psg_noise_hihat P-35 v6 q4
  // Intro (Bars 1-2)
  PSG3: r1 | r1
  // Section A (Bars 3-11)
  PSG3: o5 [c16 r16 c16 c16]32 | c8 r8 c8 r8 r2
  // Section B (Bars 12-19)
  PSG3: [c16 r16 c16 c16]12 | r1 | [c16 r16 c16 c16]12 | c8 r8 c8 r8 r2
  // Section C (Bars 20-27)
  PSG3: [c16 r16 c16 c16]32
  // Section D (Bars 28-36)
  PSG3: [c16 r16 c16 c16]16 | r1 | [c16 r16 c16 c16]4 | r1 | r1 | r1

  // --- PCM0: Rock Kick ---
  PCM0: t160 @dr_kick pC v14 o4
  // Intro (Bars 1-2)
  PCM0: r1 | r2. c8 c8
  // Section A (Bars 3-11)
  PCM0: [c8. c16 r8 c8 r8 c16 r16 c8 r8]7 | c8 c8 r8 c8 c8 c16 r16 c8 r8 | c8 r8 c8 r8 r4 c8 c8
  // Section B (Bars 12-19)
  PCM0: [c8 c16 r16 r4 c8. c16 r8 c8]3 | c4 c4 c4 c4
  PCM0: [c8 c16 r16 r4 c8. c16 r8 c8]2 | c8. c16 r8 c8 c8. c16 r8 c8 | c8 r8 c8 r8 r4 c8 c8
  // Section C (Bars 20-27)
  PCM0: [c8. c16 r8 c8 r8 c16 c16 r8 c8]6 | [c8 c16 c16 c8 c8]4
  // Section D (Bars 28-36)
  PCM0: [c8. c16 r8 c8 r8 c16 r16 c8 r8]4 | c8 r8 c8 r8 c8 r8 c8 r8 | c8 c8 c8 c8 c8 c8 c8 c8 | c8 r8 r4 r4 c8 c8 | c8 r8 c8 r8 c2 | r1

  // --- PCM1: Rock Snare ---
  PCM1: t160 @dr_snare P8 v13 o4
  // Intro (Bars 1-2)
  PCM1: r1 | r2 c16 c16 r8 c16 c16 c16 c16
  // Section A (Bars 3-11)
  PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c8 c8 | [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c16 c16 c8 | c8 r8 c8 r8 r2
  // Section B (Bars 12-19)
  PCM1: [r4 c4 r4 c4]3 | c4 c4 c4 c4
  PCM1: [r4 c4 r4 c4]2 | r4 c4 r8 c8 c8 c8 | c8 r8 c8 r8 r8 c16 c16 c16 c16 c8
  // Section C (Bars 20-27)
  PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c16 c16 c8 | [r4 c4 r4 c4]3 | r4 c4 c16 c16 c16 c16 c16 c16 c8
  // Section D (Bars 28-36)
  PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c8 c16 c16 c8
  PCM1: c8 r8 c8 r8 c8 r8 c8 r8 | v7 c16 c16 v8 c16 c16 v10 c16 c16 v11 c16 c16 v12 c16 c16 v13 c16 c16 v14 c16 c16 v15 c16 c16 | v13 r2. c8 c8 | c8 r8 c8 r8 c2 | r1

  // --- PCM2: Hi-Hat (Closed / Open) ---
  PCM2: t160 @dr_hat P-28 v10 o4
  // Intro (Bars 1-2)
  PCM2: r1 | r1
  // Section A (Bars 3-11)
  PCM2: [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]8 | c8 r8 c8 r8 r2
  // Section B (Bars 12-19)
  PCM2: [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]3 | r1
  PCM2: [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]3 | c8 r8 c8 r8 r2
  // Section C (Bars 20-27)
  PCM2: [c16 c16 c8 c16 c16 c8 c16 c16 c8 c16 c16 @dr_ohat c8 @dr_hat ]8
  // Section D (Bars 28-36)
  PCM2: [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]4 | r1 | [c8 c8 c8 c8]2 | r1 | @dr_ohat c8 r8 c8 r8 c2 | r1

  // --- PCM3: Crash Cymbal & Toms ---
  PCM3: t160 @dr_crash P32 v12 o4
  // Intro (Bars 1-2)
  PCM3: r2 @dr_tom o4 g8 e8 c8 <a8 | @dr_tom o4 g16 g16 e16 e16 c16 c16 <a16 a16 r2
  // Section A (Bars 3-11)
  PCM3: @dr_crash o4 c1 | r1 | r1 | r1 | c1 | r1 | r1 | r1 | c8 r8 c8 r8 r2
  // Section B (Bars 12-19)
  PCM3: c1 | r1 | r1 | c4 c4 c4 c4 | c1 | r1 | r1 | c8 r8 c8 r8 r2
  // Section C (Bars 20-27)
  PCM3: c1 | r1 | r1 | r1 | c1 | r1 | r1 | r1
  // Section D (Bars 28-36)
  PCM3: c1 | r1 | r1 | r1 | c8 r8 c8 r8 c8 r8 c8 r8 | r1 | c1 | c8 r8 c8 r8 c2 | r1
MML

# ------------------------------------------------------------------
# 3. 初期化＆WAV書き出しヘルパー
# ------------------------------------------------------------------
SAMPLE_RATE = 44100
MASTER_VOLUME = 0.38
TOTAL_DURATION = 54.0
DEFAULT_WAV_PATH = "fm_fusion_arrange.wav"

def write_wav_file(filepath, pcm, sample_rate: SAMPLE_RATE, channels: 2)
  n = pcm.length
  samples = Array.new(n)
  i = 0
  while i < n
    v = pcm[i]
    v = 1.0 if v > 1.0
    v = -1.0 if v < -1.0
    samples[i] = (v * 32767.0).round
    i += 1
  end
  pcm_bytes = samples.pack("s<*")
  data_size = pcm_bytes.bytesize
  byte_rate = sample_rate * channels * 2
  block_align = channels * 2
  header = [
    "RIFF", 36 + data_size, "WAVE",
    "fmt ", 16, 1, channels, sample_rate, byte_rate, block_align, 16,
    "data", data_size
  ].pack("a4Va4a4VvvVVvva4V")
  File.binwrite(filepath, header + pcm_bytes)
  filepath
end

def export_song_wav(filepath = DEFAULT_WAV_PATH)
  pcm, _, _ = Synth.render_mml_pcm(
    SONG_MML,
    patches: CUSTOM_PATCHES,
    tempo: 160,
    volume: MASTER_VOLUME,
    sample_rate: SAMPLE_RATE
  )
  write_wav_file(filepath, pcm, sample_rate: SAMPLE_RATE, channels: 2)
end

# CLI からの直接 WAV 出力モード: ruby examples/demo_fm_fusion_arrange.rb --wav [out.wav]
if ARGV.include?("--wav")
  idx = ARGV.index("--wav")
  out_path = ARGV[idx + 1]
  out_path = DEFAULT_WAV_PATH if out_path.nil? || out_path.start_with?("-")
  puts "Rendering MML to #{out_path} (#{SAMPLE_RATE}Hz 16-bit Stereo)..."
  export_song_wav(out_path)
  puts "Done! Saved: #{File.expand_path(out_path)}"
  exit 0
end

player = Synth.mml(
  SONG_MML,
  patches: CUSTOM_PATCHES,
  tempo: 160,
  volume: MASTER_VOLUME,
  sample_rate: SAMPLE_RATE,
  bus: :bgm
)
player.looping = false

SECTIONS = [
  { name: "INTRO",               start: 0.0,  finish: 3.0  },
  { name: "MAIN THEME",          start: 3.0,  finish: 16.5 },
  { name: "ROCK RIFF",           start: 16.5, finish: 28.5 },
  { name: "FM GUITAR SOLO",      start: 28.5, finish: 40.5 },
  { name: "FINAL THEME & OUTRO", start: 40.5, finish: 54.0 }
].freeze

CHANNEL_DEFS = [
  { ch: 0,  label: "FM0: Lead Gtr",   group: :fm  },
  { ch: 1,  label: "FM1: Harm Gtr",   group: :fm  },
  { ch: 2,  label: "FM2: Rock Bass",  group: :fm  },
  { ch: 3,  label: "FM3: Brass Hi",   group: :fm  },
  { ch: 4,  label: "FM4: Brass Mid",  group: :fm  },
  { ch: 5,  label: "FM5: Crunch Gtr", group: :fm  },
  { ch: 6,  label: "FM6: Fusion EP",  group: :fm  },
  { ch: 7,  label: "FM7: Bell/3rd",   group: :fm  },
  { ch: 8,  label: "PSG0: FX / Arp",  group: :psg },
  { ch: 9,  label: "PSG1: Sub Bass",  group: :psg },
  { ch: 10, label: "PSG2: PWM Pad",   group: :psg },
  { ch: 11, label: "PSG3: Ghost HH",  group: :psg },
  { ch: 14, label: "PCM0: Kick",      group: :pcm },
  { ch: 15, label: "PCM1: Snare",     group: :pcm },
  { ch: 16, label: "PCM2: Hi-Hat",    group: :pcm },
  { ch: 17, label: "PCM3: Crash/Tom", group: :pcm }
].freeze

# ------------------------------------------------------------------
# 4. UI 構築 (1000x640, 60fps フレームベース)
# ------------------------------------------------------------------
stage = UI::Stage.new(width: 1000, height: 640, theme: UI::Theme.new(:compact, padding: 8, gap: 5))

bgm_loop         = false
status_text      = "Auto-playing FM Fusion Arrange (YM2151 8ch + PSG 4ch + PCM 4ch)"
lbl_state        = nil
bar_progress     = nil
btn_loop         = nil
mute_btns        = {}

format_time = lambda do |sec|
  s = sec < 0.0 ? 0.0 : sec
  mins = (s / 60.0).to_i
  rem  = s - mins * 60.0
  format("%02d:%04.1f", mins, rem)
end

toggle_play_pause = lambda do
  if player.playing?
    player.pause
    status_text = "Paused at #{format_time.call(player.time)}"
  elsif player.paused?
    player.resume
    status_text = "Resumed playback"
  else
    player.seek(0.0)
    player.play
    status_text = "Playing FM Fusion Arrange"
  end
end

restart_song = lambda do
  player.stop
  player.seek(0.0)
  player.play
  status_text = "Restarted from 00:00.0"
end

toggle_loop = lambda do
  bgm_loop = !bgm_loop
  player.looping = bgm_loop
  btn_loop.label = bgm_loop ? "Loop: ON" : "Loop: OFF"
  btn_loop.active = bgm_loop
  status_text = "Loop #{bgm_loop ? 'enabled' : 'disabled'}"
end

# --- 左パネル: トランスポート・リアルタイム制御・オシロスコープ ---
stage.panel(16, 94, width: 472, height: 506, title: "Transport & Real-Time Oscilloscope") do |w|
  lbl_state = w.label("", size: 12, color: [250, 200, 115])
  bar_progress = w.progress_bar(0.0, 0.0, player.length, height: 18)

  w.hbox(padding: 0, gap: 6, height: 28) do |row|
    row.button("Play / Restart", flex: 1) { restart_song.call }
    row.button("Pause / Resume", flex: 1) { toggle_play_pause.call }
    row.button("Stop", flex: 1) do
      player.stop
      player.seek(0.0)
      status_text = "Stopped"
    end
    btn_loop = row.button("Loop: OFF", flex: 1) { toggle_loop.call }
  end

  w.slider("Tempo Scale", 1.0, 0.5, 1.5, step: 0.05, format: "%.2fx", height: 20) do |v|
    player.tempo_scale = v
  end
  w.slider("Transpose", 0, -6, 6, step: 1, format: "%+.0f st", height: 20) do |v|
    player.transpose = v.to_i
  end
  w.slider("BGM Volume", Audio.bus_volume(:bgm), 0.0, 1.5, step: 0.05, format: "%.2f", height: 20) do |v|
    Audio.set_bus_volume(:bgm, v)
  end

  w.button("Export WAV (#{DEFAULT_WAV_PATH})", height: 26) do
    export_song_wav(DEFAULT_WAV_PATH)
    status_text = "Exported WAV: #{File.expand_path(DEFAULT_WAV_PATH)}"
  end

  w.divider
  w.label("Real-Time YM2151 + PSG + PCM Waveform Scope:", size: 12, color: [165, 205, 235])

  w.custom(height: 158) do |cw|
    sx = cw.screen_left
    sy = cw.screen_top
    sw = cw.screen_width
    sh = cw.screen_height
    Window.draw_rect(sx, sy, sw, sh, radius: 5.0, color: [12, 16, 24], border_color: [64, 78, 102], border_width: 1.0, camera: false)
    mid_y = sy + sh * 0.5
    Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [38, 48, 66], camera: false)
    Window.draw_line(sx, sy + sh * 0.25, sx + sw, sy + sh * 0.25, color: [24, 30, 42], camera: false)
    Window.draw_line(sx, sy + sh * 0.75, sx + sw, sy + sh * 0.75, color: [24, 30, 42], camera: false)

    scope = player.waveform_scope
    n = scope.length
    if n > 1 && sw > 2.0
      step = sw / (n - 1).to_f
      i = 1
      prev_x = sx
      prev_y = mid_y - scope[0] * (sh * 0.44)
      while i < n
        px = sx + i * step
        py = mid_y - scope[i] * (sh * 0.44)
        Window.draw_line(prev_x, prev_y, px, py, color: [85, 230, 175], camera: false)
        prev_x = px
        prev_y = py
        i += 1
      end
    end
  end

  w.divider
  w.label("Shortcuts: [SPACE] Play/Pause  |  [R] Restart  |  [L] Loop  |  [ESC] Quit", size: 11, color: [155, 175, 200])
  w.label("Original Fusion Rock Arrangement (36 Bars / Key: Eb minor / BPM 160)", size: 11, color: [125, 195, 160])
end

# --- 右パネル: 16ch 個別ミュートマトリクス ---
stage.panel(504, 94, width: 480, height: 506, title: "16-Channel Mixer & Track Mute (Click to Mute/Unmute)") do |w|
  w.hbox(padding: 0, gap: 6, height: 24) do |row|
    row.button("Unmute All", flex: 1) do
      CHANNEL_DEFS.each do |cdef|
        player.set_track_mute(cdef[:ch], false)
        mute_btns[cdef[:ch]].active = false
      end
      status_text = "All 16 channels unmuted"
    end
    row.button("FM Only", flex: 1) do
      CHANNEL_DEFS.each do |cdef|
        muted = (cdef[:group] != :fm)
        player.set_track_mute(cdef[:ch], muted)
        mute_btns[cdef[:ch]].active = muted
      end
      status_text = "Soloing YM2151 FM 8ch"
    end
    row.button("Lead + Bass + Drums", flex: 1) do
      keep = [0, 1, 2, 14, 15, 16, 17]
      CHANNEL_DEFS.each do |cdef|
        muted = !keep.include?(cdef[:ch])
        player.set_track_mute(cdef[:ch], muted)
        mute_btns[cdef[:ch]].active = muted
      end
      status_text = "Band core mix (Lead + Bass + Drums)"
    end
  end

  w.label("YM2151 FM Channels (ch 0..7):", size: 11, color: [130, 210, 255])
  0.upto(3) do |row_idx|
    w.hbox(padding: 0, gap: 6, height: 23) do |row|
      2.times do |col_idx|
        cdef = CHANNEL_DEFS[row_idx * 2 + col_idx]
        ch = cdef[:ch]
        btn = row.button(cdef[:label], flex: 1) do
          muted = !btn.active
          btn.active = muted
          player.set_track_mute(ch, muted)
          status_text = "#{cdef[:label]} #{muted ? 'MUTED' : 'ACTIVE'}"
        end
        mute_btns[ch] = btn
      end
    end
  end

  w.label("Extended PSG Channels (ch 8..11):", size: 11, color: [140, 230, 170])
  0.upto(1) do |row_idx|
    w.hbox(padding: 0, gap: 6, height: 23) do |row|
      2.times do |col_idx|
        cdef = CHANNEL_DEFS[8 + row_idx * 2 + col_idx]
        ch = cdef[:ch]
        btn = row.button(cdef[:label], flex: 1) do
          muted = !btn.active
          btn.active = muted
          player.set_track_mute(ch, muted)
          status_text = "#{cdef[:label]} #{muted ? 'MUTED' : 'ACTIVE'}"
        end
        mute_btns[ch] = btn
      end
    end
  end

  w.label("Synchronized PCM Drum Channels (ch 14..17):", size: 11, color: [255, 190, 125])
  0.upto(1) do |row_idx|
    w.hbox(padding: 0, gap: 6, height: 23) do |row|
      2.times do |col_idx|
        cdef = CHANNEL_DEFS[12 + row_idx * 2 + col_idx]
        ch = cdef[:ch]
        btn = row.button(cdef[:label], flex: 1) do
          muted = !btn.active
          btn.active = muted
          player.set_track_mute(ch, muted)
          status_text = "#{cdef[:label]} #{muted ? 'MUTED' : 'ACTIVE'}"
        end
        mute_btns[ch] = btn
      end
    end
  end

  w.divider
  w.label("Arrange Highlights:", size: 11, color: [195, 205, 220])
  w.label(" - 00:00..03.0 INTRO: PSG Sweep + Tom & Snare Roll", size: 10, color: [165, 178, 198])
  w.label(" - 03.0..16.5 MAIN THEME: FM Dist Guitar & Fusion Brass", size: 10, color: [165, 178, 198])
  w.label(" - 16.5..28.5 ROCK RIFF: 16th Funk Riff & 4-Hit Break", size: 10, color: [165, 178, 198])
  w.label(" - 28.5..40.5 GUITAR SOLO: Shred Lead + Twin Harmony", size: 10, color: [165, 178, 198])
  w.label(" - 40.5..54.0 FINALE: Full Unison Run & Dive-Bomb Outro", size: 10, color: [165, 178, 198])
end

# 起動即再生
player.play

# ------------------------------------------------------------------
# 5. メインループ (60fps フレームベース)
# ------------------------------------------------------------------
Window.loop(1000, 640, "Zenoo::Synth - FM Fusion Arrange (16ch YM2151 + PSG + PCM)") do
  Window.clear([16, 20, 28])

  if Input.key_push?(:escape)
    player.stop
    exit
  elsif Input.key_push?(:space)
    toggle_play_pause.call
  elsif Input.key_push?(:r)
    restart_song.call
  elsif Input.key_push?(:l)
    toggle_loop.call
  end

  cur_t = player.time
  state_str = player.playing? ? "PLAYING" : (player.paused? ? "PAUSED" : "STOPPED")
  lbl_state.text = "#{state_str}  |  #{format_time.call(cur_t)} / #{format_time.call(player.length)}  |  Loop: #{bgm_loop ? 'ON' : 'OFF'}"
  bar_progress.value = cur_t

  # ヘッダーバー
  Window.draw_rect(0, 0, 1000, 48, color: [24, 30, 42])
  Window.draw_text(18, 10, "FM Fusion Arrange - YM2151 Real-Time Synth", size: 22, color: [105, 205, 255])
  Window.draw_text(530, 16, "Key: Eb minor | BPM: 160 | 16ch Active (YM2151 FM 8ch + PSG 4ch + PCM 4ch)", size: 12, color: [175, 190, 215])

  # セクション表示バー (y: 52..86)
  sec_x = 16
  sec_w = (968 - 4 * 6) / 5.0
  SECTIONS.each_with_index do |sec, idx|
    bx = sec_x + idx * (sec_w + 6)
    active_sec = if idx == SECTIONS.length - 1
                   cur_t >= sec[:start]
                 else
                   cur_t >= sec[:start] && cur_t < sec[:finish]
                 end
    bg_col = active_sec ? [42, 95, 148] : [26, 32, 44]
    bd_col = active_sec ? [115, 210, 255] : [55, 65, 84]
    tx_col = active_sec ? [255, 255, 255] : [145, 158, 180]
    Window.draw_rect(bx, 52, sec_w, 34, radius: 4.0, color: bg_col, border_color: bd_col, border_width: 1.0)
    Window.draw_text(bx + 10, 62, sec[:name], size: 12, color: tx_col)
  end

  # フッターステータスバー
  Window.draw_rect(0, 608, 1000, 32, color: [22, 26, 36])
  Window.draw_text(18, 616, "Status: #{status_text}", size: 13, color: [140, 225, 145])

  stage.update
  stage.draw
end
