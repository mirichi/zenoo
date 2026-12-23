# frozen_string_literal: true

module SuncoastRun
  # ============================================================================
  # YM2151 (FM 8ch) + 拡張 PSG (3ch) + 同期 PCM ドラム (4ch) = 15ch
  # セガ・アーケード (System 16 / OutRun / S.S.T. BAND) 風カスタム音色パッチ集
  # ============================================================================
  def self.build_bgm_patches
    {
      # --- YM2151 FM パッチ (8種) ---
      sega_lead: Zenoo::Synth::FMPatch.new(
        name: "Sega Arcade Lead",
        alg: 4, fb: 7, pan: :center,
        pms: 2, lfo_freq: 196, lfo_wave: 2, pmd: 18,
        operators: [
          { ar: 31, d1r: 8,  d2r: 1, rr: 8, d1l: 2, tl: 12, ks: 1, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 4,  d2r: 1, rr: 7, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 1, dt2: 0 },
          { ar: 31, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 20, ks: 1, mul: 2, dt1: 6, dt2: 0 },
          { ar: 31, d1r: 4,  d2r: 1, rr: 7, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 5, dt2: 0 }
        ]
      ),
      sega_guitar: Zenoo::Synth::FMPatch.new(
        name: "Sega Dist Guitar",
        alg: 4, fb: 7, pan: :center,
        pms: 3, lfo_freq: 196, lfo_wave: 2, pmd: 18,
        operators: [
          { ar: 31, d1r: 8,  d2r: 2, rr: 8, d1l: 2, tl: 10, ks: 1, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 3,  d2r: 1, rr: 7, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 1, dt2: 0 },
          { ar: 31, d1r: 11, d2r: 3, rr: 8, d1l: 3, tl: 14, ks: 1, mul: 3, dt1: 6, dt2: 0 },
          { ar: 31, d1r: 4,  d2r: 1, rr: 7, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 5, dt2: 0 }
        ]
      ),
      sega_harm: Zenoo::Synth::FMPatch.new(
        name: "Sega Lead Harmony",
        alg: 4, fb: 6, pan: :center,
        pms: 1, lfo_freq: 196, lfo_wave: 2, pmd: 18,
        operators: [
          { ar: 31, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 16, ks: 1, mul: 2, dt1: 3, dt2: 0 },
          { ar: 31, d1r: 5,  d2r: 1, rr: 7, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 13, d2r: 3, rr: 8, d1l: 4, tl: 22, ks: 1, mul: 1, dt1: 5, dt2: 0 },
          { ar: 31, d1r: 5,  d2r: 1, rr: 7, d1l: 1, tl: 4,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
        ]
      ),
      sega_brass: Zenoo::Synth::FMPatch.new(
        name: "Sega Fusion Brass",
        alg: 4, fb: 6, pan: :center,
        pms: 0,
        operators: [
          { ar: 27, d1r: 9,  d2r: 2, rr: 8, d1l: 2, tl: 14, ks: 1, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 5,  d2r: 1, rr: 8, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
          { ar: 26, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 18, ks: 1, mul: 2, dt1: 6, dt2: 0 },
          { ar: 30, d1r: 5,  d2r: 1, rr: 8, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
        ]
      ),
      sega_slap: Zenoo::Synth::FMPatch.new(
        name: "Sega Slap Bass",
        alg: 4, fb: 6, pan: :center,
        pms: 0,
        operators: [
          { ar: 31, d1r: 19, d2r: 6, rr: 9, d1l: 9,  tl: 11, ks: 2, mul: 2, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 8,  d2r: 2, rr: 8, d1l: 2,  tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 22, d2r: 8, rr: 9, d1l: 12, tl: 17, ks: 2, mul: 5, dt1: 1, dt2: 0 },
          { ar: 31, d1r: 9,  d2r: 3, rr: 8, d1l: 3,  tl: 3,  ks: 1, mul: 1, dt1: 5, dt2: 0 }
        ]
      ),
      sega_ep: Zenoo::Synth::FMPatch.new(
        name: "Sega FM E.Piano",
        alg: 4, fb: 3, pan: :center,
        pms: 0,
        operators: [
          { ar: 31, d1r: 16, d2r: 6, rr: 7, d1l: 12, tl: 30, ks: 2, mul: 14, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 7,  d2r: 3, rr: 7, d1l: 3,  tl: 5,  ks: 1, mul: 1,  dt1: 2, dt2: 0 },
          { ar: 31, d1r: 12, d2r: 5, rr: 7, d1l: 5,  tl: 22, ks: 1, mul: 2,  dt1: 0, dt2: 0 },
          { ar: 31, d1r: 6,  d2r: 3, rr: 7, d1l: 2,  tl: 0,  ks: 1, mul: 1,  dt1: 6, dt2: 0 }
        ]
      ),
      sega_crunch: Zenoo::Synth::FMPatch.new(
        name: "Sega Rhythm Crunch",
        alg: 4, fb: 7, pan: :center,
        pms: 0,
        operators: [
          { ar: 31, d1r: 15, d2r: 5, rr: 10, d1l: 6, tl: 10, ks: 1, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 11, d2r: 4, rr: 10, d1l: 4, tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 18, d2r: 6, rr: 10, d1l: 7, tl: 18, ks: 1, mul: 3, dt1: 6, dt2: 0 },
          { ar: 31, d1r: 12, d2r: 4, rr: 10, d1l: 5, tl: 4,  ks: 1, mul: 2, dt1: 5, dt2: 0 }
        ]
      ),
      sega_bell: Zenoo::Synth::FMPatch.new(
        name: "Sega Resort Bell",
        alg: 4, fb: 2, pan: :center,
        operators: [
          { ar: 31, d1r: 18, d2r: 10, rr: 9, d1l: 12, tl: 18, ks: 1, mul: 4, dt1: 1, dt2: 1 },
          { ar: 31, d1r: 11, d2r: 7,  rr: 8, d1l: 8,  tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 20, d2r: 12, rr: 9, d1l: 14, tl: 26, ks: 1, mul: 6, dt1: 5, dt2: 0 },
          { ar: 31, d1r: 12, d2r: 8,  rr: 8, d1l: 9,  tl: 4,  ks: 1, mul: 2, dt1: 2, dt2: 0 }
        ]
      ),

      # --- 拡張 PSG パッチ (4種) ---
      psg_sub: Zenoo::Synth::PSGPatch.new(
        name: "PSG Sub Bass",
        wave: :triangle,
        attack: 0.002, decay: 0.14, sustain: 0.78, release: 0.04, punch: 0.35,
        lpf_cutoff: 1800.0, volume: 0.88
      ),
      psg_arp: Zenoo::Synth::PSGPatch.new(
        name: "PSG Sparkle Arp",
        wave: :square, duty: 0.25,
        attack: 0.002, decay: 0.12, sustain: 0.55, release: 0.05, punch: 0.25,
        lpf_cutoff: 9500.0, volume: 0.58
      ),
      psg_pad: Zenoo::Synth::PSGPatch.new(
        name: "PSG PWM Pad",
        wave: :square, duty: 0.5, pwm_depth: 0.26, pwm_speed: 3.5,
        attack: 0.03, decay: 0.2, sustain: 0.72, release: 0.18,
        lpf_cutoff: 5200.0, volume: 0.44
      ),
      psg_sweep: Zenoo::Synth::PSGPatch.new(
        name: "PSG Sweep Up",
        wave: :sawtooth, pitch_sweep: 28.0, pitch_accel: 24.0,
        attack: 0.015, decay: 0.65, sustain: 0.8, release: 0.15,
        lpf_cutoff: 9000.0, volume: 0.70
      ),

      # --- 同期 PCM ドラムパッチ (7種) ---
      dr_kick: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Arcade Kick", wave: :sine, freq: 170.0, min_freq: 38.0, slide: -540.0,
        sfx_attack: 0.001, sustain: 0.028, punch: 0.58, decay: 0.13, sfx_volume: 0.95, volume: 0.90
      ),
      dr_snare: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Arcade Snare", wave: :noise, freq: 265.0,
        sfx_attack: 0.001, sustain: 0.036, punch: 0.62, decay: 0.14, lpf_cutoff: 7200.0, sfx_volume: 0.88, volume: 0.84
      ),
      dr_hat: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Closed HiHat", wave: :noise, freq: 1120.0,
        sfx_attack: 0.001, sustain: 0.008, decay: 0.034, lpf_cutoff: 13500.0, sfx_volume: 0.56, volume: 0.68
      ),
      dr_ohat: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Open HiHat", wave: :noise, freq: 980.0,
        sfx_attack: 0.001, sustain: 0.03, decay: 0.16, lpf_cutoff: 12500.0, sfx_volume: 0.62, volume: 0.72
      ),
      dr_crash: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Crash Cymbal", wave: :noise, freq: 620.0,
        sfx_attack: 0.002, sustain: 0.08, punch: 0.30, decay: 0.65, lpf_cutoff: 11500.0, sfx_volume: 0.76, volume: 0.70
      ),
      dr_tom: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Arcade Tom", pitch_track: true, base_note: :c4, wave: :sine, freq: 215.0, min_freq: 72.0, slide: -245.0,
        sfx_attack: 0.001, sustain: 0.03, punch: 0.45, decay: 0.18, sfx_volume: 0.90, volume: 0.88
      ),
      dr_clap: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Fusion Clap", wave: :noise, freq: 540.0,
        sfx_attack: 0.001, sustain: 0.022, punch: 0.50, decay: 0.11, lpf_cutoff: 5200.0, sfx_volume: 0.76, volume: 0.72
      )
    }
  end

  # ============================================================================
  # YM2151 フルアレンジ BGM 3曲 (各曲 Intro 2小節 + Loop 24小節 = 全26小節)
  # ============================================================================
  BGM_TRACKS = [
    # --------------------------------------------------------------------------
    # 1. BREEZE HIGHWAY (BPM 144, Key: C major / A minor) — 爽快セガ・フュージョン
    # --------------------------------------------------------------------------
    {
      title: "1. BREEZE HIGHWAY",
      sub: "SUNNY SEGA FUSION",
      mml: <<~MML
        // --- FM0: Main Synth Lead ---
        FM0:  t144 @sega_lead P-12 v14 q7
        FM0:  r1 | r2 r8 o4 g8 a8 b8
        FM0:  L o5 c4. <g8 >c8 d8 e8 g8 | a4 g8 e8 d4 c8 d8 | e4. d8 c8 <a8 g8 a8 | b2. r8 g8
        FM0:  >c4. <g8 >c8 d8 e8 g8 | a4 g8 e8 d4. c8 | d4. e8 g8 a8 g8 e8 | c2. r4
        // Section B: Soaring Modulation Feel (Bars 11-18)
        FM0:  o4 q7 a4. b8 >c4 e4 | d4. c8 <b4 g4 | a4. >c8 d4 f4 | e2. r8 e8
        FM0:  f4. g8 a4 >c4 | <b4. a8 g4 e4 | d4 e8 g8 a4 g8 e8 | d2 r8 o4 g8 a8 b8
        // Section C: Full-Throttle Chorus (Bars 19-26)
        FM0:  v15 o5 g4. f8 e8 d8 c8 d8 | e4. g8 a4 g4 | f4. e8 d8 c8 <b8 a8 | g2 r8 g8 a8 b8
        FM0:  >c4. <b8 a8 g8 f8 e8 | f4 g8 a8 b4 >d4 | e4. d8 c8 <b8 a8 g8 | >c2. r4

        // --- FM1: Stereo Harmony & Double ---
        FM1:  t144 @sega_harm P24 D+7 v10 q7
        FM1:  r1 | r2 r8 o4 e8 f8 g8
        FM1:  L o4 g4. e8 g8 b8 >c8 e8 | f4 e8 c8 <b4 a8 b8 | >c4. <b8 a8 f8 e8 f8 | g2. r8 d8
        FM1:  g4. e8 g8 b8 >c8 e8 | f4 e8 c8 <b4. a8 | b4. >c8 d8 f8 e8 c8 | <g2. r4
        // Section B
        FM1:  o4 f4. g8 a4 >c4 | <b4. a8 g4 d4 | f4. a8 b4 >d4 | c2. r8 c8
        FM1:  c4. e8 f4 a4 | g4. f8 e4 c4 | <b4 >c8 e8 f4 e8 c8 | <b2 r8 e8 f8 g8
        // Section C
        FM1:  v12 o5 e4. d8 c8 <b8 a8 b8 | >c4. e8 f4 e4 | d4. c8 <b8 a8 g8 f8 | e2 r8 e8 f8 g8
        FM1:  a4. g8 f8 e8 d8 c8 | d4 e8 f8 g4 b4 | >c4. <b8 a8 g8 f8 e8 | g2. r4

        // --- FM2: 16th Syncopated Slap Bass ---
        FM2:  t144 @sega_slap pC v14 q6
        FM2:  r1 | r2 r8 o2 g8 a8 b8
        FM2:  L o2 c8. c16 >c8< c8 r8 c16 r16 >c8< c8 | <a8. a16 >a8< a8 r8 a16 r16 >a8< a8 | f8. f16 >f8< f8 r8 f16 r16 >f8< f8 | g8. g16 >g8< g8 g8 f8 e8 d8
        FM2:  c8. c16 >c8< c8 r8 c16 r16 >c8< c8 | <a8. a16 >a8< a8 r8 a16 r16 >a8< a8 | f8. f16 >f8< f8 g8. g16 >g8< g8 | c8. c16 >c8< c8 g8 f8 e8 d8
        // Section B
        FM2:  o2 f8. f16 >f8< f8 f8 >f8< e8 f8 | g8. g16 >g8< g8 g8 >g8< f8 g8 | a8. a16 >a8< a8 a8 >a8< g8 a8 | e8. e16 >e8< e8 e8 f8 g8 e8
        FM2:  d8. d16 >d8< d8 f8. f16 >f8< f8 | e8. e16 >e8< e8 a8. a16 >a8< a8 | d8. d16 >d8< d8 g8. g16 >g8< g8 | g8 g8 a8 a8 b8 b8 g8 f8
        // Section C
        FM2:  o2 c8. c16 >c8< c8 c8 >c8< <b8 b8 | a8. a16 >a8< a8 g8. g16 >g8< g8 | f8. f16 >f8< f8 e8. e16 >e8< e8 | d8. d16 >d8< d8 g8 g8 a8 b8
        FM2:  c8. c16 >c8< c8 e8. e16 >e8< e8 | f8. f16 >f8< f8 g8. g16 >g8< g8 | a8. a16 >a8< a8 g8. g16 >g8< g8 | c8 r8 g8 r8 c4 r4

        // --- FM3: Fusion Brass High ---
        FM3:  t144 @sega_brass P-46 v11 q6
        FM3:  o5 c4 r4 c8 c8 r4 | g4 r4 g8 f8 e8 d8
        FM3:  L o5 e8. e16 r8 e8 r2 | c4 r8 c8 e4 r4 | c8. c16 r8 c8 r2 | d4 r8 d8 g4 r4
        FM3:  e8. e16 r8 e8 r2 | c4 r8 c8 e4 r4 | c8. c16 r8 d8 d4 r4 | e8 r8 e8 r8 r2
        // Section B
        FM3:  o5 f4 r4 r8 f8 r4 | g4 r4 r8 g8 r4 | a4 r4 r8 a8 r4 | g4 r4 r2
        FM3:  a4 r4 f4 r4 | g4 r4 e4 r4 | f4 r4 g4 r4 | g8 r8 g8 r8 r2
        // Section C
        FM3:  v12 o5 g8. g16 r8 g8 r2 | e8. e16 r8 g8 r2 | f8. f16 r8 f8 r2 | g4 f4 e4 d4
        FM3:  e8. e16 r8 e8 g8. g16 r8 g8 | a8. a16 r8 a8 b8. b16 r8 b8 | >c4 r8 <b8 a4 r8 g8 | >c8 r8 <g8 r8 >c4 r4

        // --- FM4: Fusion Brass Mid ---
        FM4:  t144 @sega_brass P46 D-5 v10 q6
        FM4:  o4 g4 r4 g8 g8 r4 | b4 r4 b8 a8 g8 f8
        FM4:  L o4 g8. g16 r8 g8 r2 | a4 r8 a8 >c4 r4 | <a8. a16 r8 a8 r2 | b4 r8 b8 >d4 r4
        FM4:  <g8. g16 r8 g8 r2 | a4 r8 a8 >c4 r4 | <a8. a16 r8 b8 b4 r4 | >c8 r8 c8 r8 r2
        // Section B
        FM4:  o4 c4 r4 r8 c8 r4 | d4 r4 r8 d8 r4 | e4 r4 r8 e8 r4 | d4 r4 r2
        FM4:  f4 r4 c4 r4 | e4 r4 <b4 r4 | >c4 r4 d4 r4 | d8 r8 d8 r8 r2
        // Section C
        FM4:  v11 o4 >c8. c16 r8 c8 r2 | <b8. b16 r8 >c8 r2 | <a8. a16 r8 a8 r2 | b4 a4 g4 f4
        FM4:  g8. g16 r8 g8 >c8. c16 r8 c8 | d8. d16 r8 d8 f8. f16 r8 f8 | e4 r8 d8 c4 r8 <b8 | >e8 r8 d8 r8 e4 r4

        // --- FM5: Funky Crunch Guitar ---
        FM5:  t144 @sega_crunch P54 v9 q5
        FM5:  r1 | r1
        FM5:  L o3 [c8 c8 r8 c8 r8 c8 c8 r8]1 | <a8 a8 r8 a8 r8 a8 a8 r8 | f8 f8 r8 f8 r8 f8 f8 r8 | g8 g8 r8 g8 g8 f8 e8 d8
        FM5:  c8 c8 r8 c8 r8 c8 c8 r8 | <a8 a8 r8 a8 r8 a8 a8 r8 | f8 f8 r8 f8 g8 g8 r8 g8 | c8 c8 r8 c8 g8 r8 r4
        // Section B
        FM5:  o3 [f8 f8 f8 f8 r8 f8 f8 r8]1 | [g8 g8 g8 g8 r8 g8 g8 r8]1 | [a8 a8 a8 a8 r8 a8 a8 r8]1 | [e8 e8 e8 e8 r8 e8 e8 r8]1
        FM5:  d8 d8 r8 d8 f8 f8 r8 f8 | e8 e8 r8 e8 a8 a8 r8 a8 | d8 d8 r8 d8 g8 g8 r8 g8 | g8 r8 g8 r8 g8 r8 r4
        // Section C
        FM5:  o3 c8 c8 c8 c8 c8 c8 c8 c8 | <a8 a8 a8 a8 g8 g8 g8 g8 | f8 f8 f8 f8 e8 e8 e8 e8 | d8 d8 d8 d8 g8 g8 g8 g8
        FM5:  c8 c8 c8 c8 e8 e8 e8 e8 | f8 f8 f8 f8 g8 g8 g8 g8 | a8 a8 a8 a8 g8 g8 g8 g8 | c8 r8 g8 r8 c4 r4

        // --- FM6: Crystal FM E.Piano Comping ---
        FM6:  t144 @sega_ep P-52 v9 q6
        FM6:  r1 | r1
        FM6:  L o4 r8 e8 r8 g8 r8 b8 r4 | r8 e8 r8 a8 r8 >c8 r4 | r8 <f8 r8 a8 r8 >c8 r4 | r8 <g8 r8 b8 r8 >d8 r4
        FM6:  r8 e8 r8 g8 r8 b8 r4 | r8 e8 r8 a8 r8 >c8 r4 | r8 <f8 r8 a8 r8 b8 r4 | >c8 r8 c8 r8 r2
        // Section B
        FM6:  o4 r8 a8 r8 >c8 r8 e8 r4 | r8 <b8 r8 >d8 r8 g8 r4 | r8 <a8 r8 >c8 r8 f8 r4 | r8 <g8 r8 b8 r8 >e8 r4
        FM6:  r8 f8 r8 a8 r8 >c8 r4 | r8 <g8 r8 b8 r8 >e8 r4 | r8 <f8 r8 a8 r8 b8 r4 | >d8 r8 d8 r8 r2
        // Section C
        FM6:  o4 r8 e8 r8 g8 r8 b8 r4 | r8 e8 r8 g8 r8 >c8 r4 | r8 <f8 r8 a8 r8 >c8 r4 | r8 <g8 r8 b8 r8 >d8 r4
        FM6:  r8 e8 r8 g8 r8 b8 r4 | r8 <a8 r8 >c8 r8 d8 r4 | r8 e8 r8 g8 r8 b8 r4 | >c8 r8 <b8 r8 >c4 r4

        // --- FM7: Resort Bell Accent ---
        FM7:  t144 @sega_bell pC v9 q6
        FM7:  r1 | r1
        FM7:  L r1 | r1 | r1 | r1
        FM7:  o5 e8 r8 g8 r8 b8 r4. | c8 r8 e8 r8 g8 r4. | <a8 r8 >c8 r8 d8 r4. | e8 r8 g8 r8 r2
        // Section B
        FM7:  r1 | r1 | r1 | r1 | r1 | r1 | r1 | r1
        // Section C
        FM7:  o5 g8 r8 e8 r8 g8 r4. | c8 r8 e8 r8 a8 r4. | f8 r8 d8 r8 f8 r4. | g8 r8 d8 r8 g4 r4
        FM7:  e8 r8 g8 r8 >c8 r4. | <a8 r8 >c8 r8 d8 r4. | e8 r8 g8 r8 >c8 r4. | c8 r8 g8 r8 c4 r4

        // --- PSG0: Sweep FX & Sparkle Arpeggio ---
        PSG0: t144 @psg_sweep P-32 v11 q7
        PSG0: o3 c1 | r1
        PSG0: L @psg_arp v8 q6 o5 c16 e16 g16 b16 >c16 <b16 g16 e16 c16 e16 g16 b16 >c16 <b16 g16 e16
        PSG0: <a16 >c16 e16 a16 >c16 <a16 e16 c16 <a16 >c16 e16 a16 >c16 <a16 e16 c16
        PSG0: <f16 a16 >c16 f16 a16 f16 c16 <a16 f16 a16 >c16 f16 a16 f16 c16 <a16
        PSG0: g16 b16 >d16 g16 b16 g16 d16 <b16 g16 b16 >d16 g16 b16 >d16 <b16 g16
        PSG0: c16 e16 g16 b16 >c16 <b16 g16 e16 c16 e16 g16 b16 >c16 <b16 g16 e16
        PSG0: <a16 >c16 e16 a16 >c16 <a16 e16 c16 <a16 >c16 e16 a16 >c16 <a16 e16 c16
        PSG0: <f16 a16 >c16 f16 a16 f16 c16 <a16 g16 b16 >d16 g16 b16 g16 d16 <b16
        PSG0: c8 r8 g8 r8 r2
        // Section B
        PSG0: r1 | r1 | r1 | r1
        PSG0: o5 d16 f16 a16 >d16 f16 d16 <a16 f16 f16 a16 >c16 f16 a16 f16 c16 <a16
        PSG0: e16 g16 b16 >e16 g16 e16 <b16 g16 a16 >c16 e16 a16 >c16 <a16 e16 c16
        PSG0: d16 f16 a16 >d16 f16 d16 <a16 f16 g16 b16 >d16 g16 b16 g16 d16 <b16
        PSG0: g8 r8 g8 r8 r2
        // Section C
        PSG0: o5 c16 e16 g16 >c16 e16 c16 <g16 e16 c16 e16 g16 >c16 e16 c16 <g16 e16
        PSG0: <a16 >c16 e16 a16 >c16 <a16 e16 c16 g16 b16 >d16 g16 b16 g16 d16 <b16
        PSG0: f16 a16 >c16 f16 a16 f16 c16 <a16 e16 g16 b16 >e16 g16 e16 <b16 g16
        PSG0: d16 f16 a16 >d16 f16 d16 <a16 f16 g16 b16 >d16 g16 b16 g16 d16 <b16
        PSG0: c16 e16 g16 >c16 e16 c16 <g16 e16 e16 g16 b16 >e16 g16 e16 <b16 g16
        PSG0: f16 a16 >c16 f16 a16 f16 c16 <a16 g16 b16 >d16 g16 b16 g16 d16 <b16
        PSG0: a16 >c16 e16 a16 >c16 <a16 e16 c16 g16 b16 >d16 g16 b16 g16 d16 <b16
        PSG0: c8 r8 g8 r8 c4 r4

        // --- PSG1: Sub Bass ---
        PSG1: t144 @psg_sub pC v10 q7
        PSG1: r1 | r1
        PSG1: L o2 c1 | <a1 | f1 | g1 | c1 | <a1 | f2 g2 | c8 r8 g8 r8 r2
        PSG1: o2 f1 | g1 | a1 | e1 | d2 f2 | e2 a2 | d2 g2 | g8 r8 g8 r8 r2
        PSG1: o2 c1 | <a2 g2 | f2 e2 | d2 g2 | c2 e2 | f2 g2 | a2 g2 | c8 r8 g8 r8 c4 r4

        // --- PSG2: Stereo PWM Pad ---
        PSG2: t144 @psg_pad P34 v6 q7
        PSG2: r1 | r1
        PSG2: L o4 e1 | e1 | c1 | d1 | e1 | e1 | c2 d2 | e8 r8 e8 r8 r2
        PSG2: o4 f1 | g1 | a1 | g1 | f2 a2 | g2 e2 | f2 g2 | g8 r8 g8 r8 r2
        PSG2: o4 g1 | e2 d2 | c2 <b2 | a2 b2 | >c2 e2 | d2 g2 | e2 d2 | e8 r8 d8 r8 e4 r4

        // --- PCM0: Rock Kick ---
        PCM0: t144 @dr_kick pC v15 o4
        PCM0: r1 | r2. c8 c8
        PCM0: L [c8. c16 r8 c8 r8 c16 r16 c8 r8]7 | c8 r8 c8 r8 r4 c8 c8
        PCM0: [c8. c16 r8 c8 r8 c16 r16 c8 r8]7 | c8 r8 c8 r8 r4 c8 c8
        PCM0: [c8. c16 r8 c8 r8 c16 c16 r8 c8]6 | c8 c8 r8 c8 c8 c8 c8 c8 | c8 r8 c8 r8 c4 r4

        // --- PCM1: Snare ---
        PCM1: t144 @dr_snare P8 v14 o4
        PCM1: r1 | r2 c16 c16 r8 c16 c16 c16 c16
        PCM1: L [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c8 c8 | [r4 c4 r4 c4]3 | c8 r8 c8 r8 r8 c16 c16 c8 c8
        PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c16 c16 c8 | [r4 c4 r4 c4]3 | c8 r8 c8 r8 c16 c16 c16 c16 c8 c8
        PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c8 c8 | [r4 c4 r4 c4]2 | r4 c4 c16 c16 c16 c16 c8 c8 | c8 r8 c8 r8 c4 r4

        // --- PCM2: 16th Hi-Hat & Open Hat ---
        PCM2: t144 @dr_hat P-28 v10 o4
        PCM2: r1 | r1
        PCM2: L [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]7 | c8 r8 c8 r8 r2
        PCM2: [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]7 | c8 r8 c8 r8 r2
        PCM2: [c16 c16 c8 c16 c16 c8 c16 c16 c8 c16 c16 @dr_ohat c8 @dr_hat ]7 | @dr_ohat c8 r8 c8 r8 c4 r4

        // --- PCM3: Crash, Toms & Clap ---
        PCM3: t144 @dr_crash P30 v12 o4
        PCM3: r2 @dr_tom o4 g8 e8 c8 <a8 | @dr_tom o4 g16 g16 e16 e16 c16 c16 <a16 a16 r2
        PCM3: L @dr_crash o4 c1 | r1 | r1 | r1 | c1 | r1 | r1 | c8 r8 c8 r8 r2
        PCM3: @dr_crash c1 | r1 | r1 | r1 | c1 | r1 | r1 | @dr_tom o4 g8 e8 c8 <a8 g16 g16 e16 e16 r4
        PCM3: @dr_crash c1 | r1 | r1 | r1 | c1 | r1 | @dr_clap r4 c4 r4 c4 | @dr_crash c8 r8 c8 r8 c4 r4
      MML
    },

    # --------------------------------------------------------------------------
    # 2. SUNSET BOULEVARD (BPM 134, Key: D minor / F major) — アーバン・ナイト・フュージョン
    # --------------------------------------------------------------------------
    {
      title: "2. SUNSET BOULEVARD",
      sub: "URBAN NIGHT FUSION",
      mml: <<~MML
        // --- FM0: Urban Lead ---
        FM0:  t134 @sega_lead P-10 v14 q7
        FM0:  r1 | r2 r8 o4 a8 >c8 d8
        FM0:  L o5 f4. e8 d4 c8 d8 | e4. d8 c4 <a4 | b-4. a8 g4 f8 g8 | a2. r8 >d8
        FM0:  f4. e8 d4 c8 d8 | e4. d8 c4 <a4 | b-4. >c8 d4 e4 | d2. r4
        // Section B: Emotional Sunset Bridge
        FM0:  o4 q7 b-4. >c8 d4 f4 | e4. d8 c4 <a4 | g4. a8 b-4 >d4 | c#2 r8 c#8 d8 e8
        FM0:  f4. e8 d4 c4 | <b-4. a8 g4 f4 | g4 a8 >c8 d4 c8 <a8 | a2 r8 a8 >c8 d8
        // Section C: High-Octane Chorus
        FM0:  v15 o5 a4. g8 f8 e8 d8 e8 | f4. g8 a4 g4 | f4. e8 d8 c8 <b-8 a8 | g2 r8 g8 a8 >c8
        FM0:  d4. c8 <b-8 a8 g8 f8 | g4 a8 b-8 >c4 e4 | f4. e8 d8 c8 <b-8 a8 | >d2. r4

        // --- FM1: Stereo Harmony ---
        FM1:  t134 @sega_harm P22 D+6 v10 q7
        FM1:  r1 | r2 r8 o4 f8 a8 b-8
        FM1:  L o5 d4. c8 <b-4 a8 b-8 | >c4. <b-8 a4 f4 | g4. f8 e4 d8 e8 | f2. r8 a8
        FM1:  >d4. c8 <b-4 a8 b-8 | >c4. <b-8 a4 f4 | g4. a8 b-4 >c4 | <a2. r4
        // Section B
        FM1:  o4 g4. a8 b-4 >d4 | c4. <b-8 a4 f4 | e4. f8 g4 b-4 | a2 r8 a8 b-8 >c#8
        FM1:  d4. c8 <b-4 a4 | g4. f8 e4 d4 | e4 f8 a8 b-4 a8 f8 | e2 r8 f8 a8 b-8
        // Section C
        FM1:  v12 o5 f4. e8 d8 c8 <b-8 >c8 | d4. e8 f4 e4 | d4. c8 <b-8 a8 g8 f8 | e2 r8 e8 f8 a8
        FM1:  b-4. a8 g8 f8 e8 d8 | e4 f8 g8 a4 >c4 | d4. c8 <b-8 a8 g8 f8 | a2. r4

        // --- FM2: Groovy 16th Slap Bass ---
        FM2:  t134 @sega_slap pC v14 q6
        FM2:  r1 | r2 r8 o2 d8 f8 g8
        FM2:  L o2 d8. d16 >d8< d8 r8 d16 r16 >d8< d8 | c8. c16 >c8< c8 r8 c16 r16 >c8< c8 | <b-8. b-16 >b-8< b-8 r8 b-16 r16 >b-8< b-8 | a8. a16 >a8< a8 a8 g8 f8 e8
        FM2:  d8. d16 >d8< d8 r8 d16 r16 >d8< d8 | c8. c16 >c8< c8 r8 c16 r16 >c8< c8 | <b-8. b-16 >b-8< b-8 c8. c16 >c8< c8 | d8. d16 >d8< d8 a8 g8 f8 e8
        // Section B
        FM2:  o2 <b-8. b-16 >b-8< b-8 b-8 >b-8< a8 b-8 | c8. c16 >c8< c8 c8 >c8< b-8 c8 | g8. g16 >g8< g8 g8 >g8< f8 g8 | a8. a16 >a8< a8 a8 >a8< g8 a8
        FM2:  d8. d16 >d8< d8 c8. c16 >c8< c8 | <b-8. b-16 >b-8< b-8 g8. g16 >g8< g8 | a8. a16 >a8< a8 a8. a16 >a8< a8 | a8 a8 b-8 b-8 c8 c8 c#8 c#8
        // Section C
        FM2:  o2 d8. d16 >d8< d8 d8 >d8< c8 c8 | <b-8. b-16 >b-8< b-8 c8. c16 >c8< c8 | d8. d16 >d8< d8 c8. c16 >c8< c8 | <b-8. b-16 >b-8< b-8 a8. a16 >a8< a8
        FM2:  g8. g16 >g8< g8 b-8. b-16 >b-8< b-8 | c8. c16 >c8< c8 e8. e16 >e8< e8 | f8. f16 >f8< f8 a8. a16 >a8< a8 | d8 r8 a8 r8 d4 r4

        // --- FM3: Brass High ---
        FM3:  t134 @sega_brass P-44 v10 q6
        FM3:  o5 d4 r4 d8 d8 r4 | c#4 r4 c#8 c8 <b-8 a8
        FM3:  L o5 d8. d16 r8 d8 r2 | c4 r8 c8 e4 r4 | <b-8. b-16 r8 b-8 r2 | >c#4 r8 c#8 e4 r4
        FM3:  d8. d16 r8 d8 r2 | c4 r8 c8 e4 r4 | <b-8. b-16 r8 >c8 c4 r4 | d8 r8 d8 r8 r2
        // Section B
        FM3:  o5 d4 r4 r8 d8 r4 | e4 r4 r8 e8 r4 | d4 r4 r8 d8 r4 | e4 r4 r2
        FM3:  f4 r4 e4 r4 | d4 r4 <b-4 r4 | >c#4 r4 e4 r4 | e8 r8 e8 r8 r2
        // Section C
        FM3:  v12 o5 f8. f16 r8 f8 r2 | d8. d16 r8 e8 r2 | f8. f16 r8 e8 r2 | d4 c4 <b-4 a4
        FM3:  b-8. b-16 r8 b-8 >d8. d16 r8 d8 | e8. e16 r8 e8 g8. g16 r8 g8 | a4 r8 g8 f4 r8 e8 | f8 r8 e8 r8 f4 r4

        // --- FM4: Brass Mid ---
        FM4:  t134 @sega_brass P44 D-5 v9 q6
        FM4:  o4 a4 r4 a8 a8 r4 | a4 r4 a8 g8 f8 e8
        FM4:  L o4 a8. a16 r8 a8 r2 | g4 r8 g8 >c4 r4 | <f8. f16 r8 f8 r2 | a4 r8 a8 >c#4 r4
        FM4:  <a8. a16 r8 a8 r2 | g4 r8 g8 >c4 r4 | <f8. f16 r8 g8 g4 r4 | a8 r8 a8 r8 r2
        // Section B
        FM4:  o4 b-4 r4 r8 b-8 r4 | >c4 r4 r8 c8 r4 | <b-4 r4 r8 b-8 r4 | >c#4 r4 r2
        FM4:  d4 r4 c4 r4 | <b-4 r4 g4 r4 | a4 r4 >c#4 r4 | c#8 r8 c#8 r8 r2
        // Section C
        FM4:  v11 o4 d8. d16 r8 d8 r2 | <b-8. b-16 r8 >c8 r2 | d8. d16 r8 c8 r2 | <b-4 a4 g4 f4
        FM4:  g8. g16 r8 g8 b-8. b-16 r8 b-8 | >c8. c16 r8 c8 e8. e16 r8 e8 | f4 r8 e8 d4 r8 c#8 | d8 r8 c#8 r8 d4 r4

        // --- FM5: DX-Style EP Comping ---
        FM5:  t134 @sega_ep P-50 v10 q7
        FM5:  o4 r8 f8 a8 >d8 r2 | r8 e8 a8 >c#8 r2
        FM5:  L o4 r8 f8 r8 a8 r8 >c8 r4 | r8 <e8 r8 g8 r8 b-8 r4 | r8 d8 r8 f8 r8 a8 r4 | r8 e8 r8 g8 r8 c#8 r4
        FM5:  r8 f8 r8 a8 r8 >c8 r4 | r8 <e8 r8 g8 r8 b-8 r4 | r8 d8 r8 f8 r8 g8 r4 | a8 r8 a8 r8 r2
        // Section B
        FM5:  o4 r8 f8 r8 b-8 r8 >d8 r4 | r8 <g8 r8 >c8 r8 e8 r4 | r8 <d8 r8 g8 r8 b-8 r4 | r8 e8 r8 a8 r8 >c#8 r4
        FM5:  r8 <f8 r8 a8 r8 >d8 r4 | r8 <d8 r8 g8 r8 b-8 r4 | r8 e8 r8 g8 r8 a8 r4 | a8 r8 a8 r8 r2
        // Section C
        FM5:  o4 r8 f8 r8 a8 r8 >d8 r4 | r8 <f8 r8 b-8 r8 >c8 r4 | r8 <f8 r8 a8 r8 >c8 r4 | r8 <d8 r8 f8 r8 g8 r4
        FM5:  r8 d8 r8 g8 r8 b-8 r4 | r8 e8 r8 g8 r8 >c8 r4 | r8 <f8 r8 a8 r8 >d8 r4 | d8 r8 c#8 r8 d4 r4

        // --- FM6: Funky Mute Crunch ---
        FM6:  t134 @sega_crunch P52 v8 q5
        FM6:  r1 | r1
        FM6:  L o3 d8 d8 r8 d8 r8 d8 d8 r8 | c8 c8 r8 c8 r8 c8 c8 r8 | <b-8 b-8 r8 b-8 r8 b-8 b-8 r8 | a8 a8 r8 a8 a8 g8 f8 e8
        FM6:  d8 d8 r8 d8 r8 d8 d8 r8 | c8 c8 r8 c8 r8 c8 c8 r8 | <b-8 b-8 r8 b-8 >c8 c8 r8 c8 | d8 r8 a8 r8 r2
        // Section B
        FM6:  o3 <b-8 b-8 r8 b-8 r8 b-8 b-8 r8 | >c8 c8 r8 c8 r8 c8 c8 r8 | <g8 g8 r8 g8 r8 g8 g8 r8 | a8 a8 r8 a8 r8 a8 a8 r8
        FM6:  d8 d8 r8 d8 c8 c8 r8 c8 | <b-8 b-8 r8 b-8 g8 g8 r8 g8 | a8 a8 r8 a8 a8 a8 r8 a8 | a8 r8 a8 r8 r2
        // Section C
        FM6:  o3 d8 d8 d8 d8 d8 d8 d8 d8 | <b-8 b-8 b-8 b-8 >c8 c8 c8 c8 | d8 d8 d8 d8 c8 c8 c8 c8 | <b-8 b-8 b-8 b-8 a8 a8 a8 a8
        FM6:  g8 g8 g8 g8 b-8 b-8 b-8 b-8 | >c8 c8 c8 c8 e8 e8 e8 e8 | f8 f8 f8 f8 a8 a8 a8 a8 | d8 r8 a8 r8 d4 r4

        // --- PSG0: Sweep FX & Sparkle Arp ---
        PSG0: t134 @psg_sweep P-30 v10 q7
        PSG0: o3 d1 | r1
        PSG0: L @psg_arp v7 q6 o5 d16 f16 a16 >c16 d16 c16 <a16 f16 d16 f16 a16 >c16 d16 c16 <a16 f16
        PSG0: c16 e16 g16 b-16 >c16 <b-16 g16 e16 c16 e16 g16 b-16 >c16 <b-16 g16 e16
        PSG0: <b-16 >d16 f16 a16 b-16 a16 f16 d16 <b-16 >d16 f16 a16 b-16 a16 f16 d16
        PSG0: a16 >c#16 e16 g16 a16 g16 e16 c#16 <a16 >c#16 e16 g16 a16 >c#16 e16 g16
        PSG0: d16 f16 a16 >c16 d16 c16 <a16 f16 d16 f16 a16 >c16 d16 c16 <a16 f16
        PSG0: c16 e16 g16 b-16 >c16 <b-16 g16 e16 c16 e16 g16 b-16 >c16 <b-16 g16 e16
        PSG0: <b-16 >d16 f16 a16 b-16 a16 f16 d16 >c16 e16 g16 b-16 >c16 <b-16 g16 e16
        PSG0: d8 r8 a8 r8 r2
        // Section B
        PSG0: r1 | r1 | r1 | r1 | r1 | r1 | r1 | r1
        // Section C
        PSG0: o5 d16 f16 a16 >d16 f16 d16 <a16 f16 d16 f16 a16 >d16 f16 d16 <a16 f16
        PSG0: <b-16 >d16 f16 b-16 >d16 <b-16 f16 d16 >c16 e16 g16 >c16 e16 c16 <g16 e16
        PSG0: d16 f16 a16 >d16 f16 d16 <a16 f16 c16 e16 g16 >c16 e16 c16 <g16 e16
        PSG0: <b-16 >d16 f16 b-16 >d16 <b-16 f16 d16 a16 >c#16 e16 a16 >c#16 <a16 e16 c#16
        PSG0: g16 b-16 >d16 g16 b-16 g16 d16 <b-16 b-16 >d16 f16 b-16 >d16 <b-16 f16 d16
        PSG0: c16 e16 g16 >c16 e16 c16 <g16 e16 e16 g16 b-16 >e16 g16 e16 <b-16 g16
        PSG0: f16 a16 >c16 f16 a16 f16 c16 <a16 a16 >c#16 e16 a16 >c#16 <a16 e16 c#16
        PSG0: d8 r8 a8 r8 d4 r4

        // --- PSG1: Sub Bass ---
        PSG1: t134 @psg_sub pC v10 q7
        PSG1: r1 | r1
        PSG1: L o2 d1 | c1 | <b-1 | a1 | >d1 | c1 | <b-2 >c2 | d8 r8 a8 r8 r2
        PSG1: o2 <b-1 | >c1 | <g1 | a1 | >d2 c2 | <b-2 g2 | a1 | a8 r8 a8 r8 r2
        PSG1: o2 d1 | <b-2 >c2 | d2 c2 | <b-2 a2 | g2 b-2 | >c2 e2 | f2 a2 | d8 r8 a8 r8 d4 r4

        // --- PSG2: Stereo PWM Pad ---
        PSG2: t134 @psg_pad P36 v6 q7
        PSG2: r1 | r1
        PSG2: L o4 f1 | e1 | d1 | e1 | f1 | e1 | d2 e2 | f8 r8 f8 r8 r2
        PSG2: o4 d1 | e1 | d1 | e1 | f2 e2 | d2 <b-2 | >c#1 | c#8 r8 c#8 r8 r2
        PSG2: o4 f1 | d2 e2 | f2 e2 | d2 c#2 | d2 f2 | e2 g2 | a2 g2 | f8 r8 e8 r8 f4 r4

        // --- PCM0: Kick ---
        PCM0: t134 @dr_kick pC v15 o4
        PCM0: r1 | r2. c8 c8
        PCM0: L [c8. c16 r8 c8 r8 c16 r16 c8 r8]7 | c8 r8 c8 r8 r4 c8 c8
        PCM0: [c8. c16 r8 c8 r8 c16 r16 c8 r8]7 | c8 r8 c8 r8 r4 c8 c8
        PCM0: [c8. c16 r8 c8 r8 c16 c16 r8 c8]6 | c8 c8 r8 c8 c8 c8 c8 c8 | c8 r8 c8 r8 c4 r4

        // --- PCM1: Snare ---
        PCM1: t134 @dr_snare P8 v13 o4
        PCM1: r1 | r2 c16 c16 r8 c16 c16 c16 c16
        PCM1: L [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c8 c8 | [r4 c4 r4 c4]3 | c8 r8 c8 r8 r8 c16 c16 c8 c8
        PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c16 c16 c8 | [r4 c4 r4 c4]3 | c8 r8 c8 r8 c16 c16 c16 c16 c8 c8
        PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c8 c8 | [r4 c4 r4 c4]2 | r4 c4 c16 c16 c16 c16 c8 c8 | c8 r8 c8 r8 c4 r4

        // --- PCM2: Hi-Hat ---
        PCM2: t134 @dr_hat P-28 v10 o4
        PCM2: r1 | r1
        PCM2: L [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]7 | c8 r8 c8 r8 r2
        PCM2: [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]7 | c8 r8 c8 r8 r2
        PCM2: [c16 c16 c8 c16 c16 c8 c16 c16 c8 c16 c16 @dr_ohat c8 @dr_hat ]7 | @dr_ohat c8 r8 c8 r8 c4 r4

        // --- PCM3: Crash, Tom & Clap ---
        PCM3: t134 @dr_crash P30 v12 o4
        PCM3: r2 @dr_tom o4 g8 e8 c8 <a8 | @dr_tom o4 g16 g16 e16 e16 c16 c16 <a16 a16 r2
        PCM3: L @dr_crash o4 c1 | r1 | r1 | r1 | c1 | r1 | r1 | c8 r8 c8 r8 r2
        PCM3: @dr_crash c1 | r1 | r1 | r1 | c1 | r1 | r1 | @dr_tom o4 g8 e8 c8 <a8 g16 g16 e16 e16 r4
        PCM3: @dr_crash c1 | r1 | r1 | r1 | c1 | r1 | @dr_clap r4 c4 r4 c4 | @dr_crash c8 r8 c8 r8 c4 r4
      MML
    },

    # --------------------------------------------------------------------------
    # 3. COASTLINE EXPRESS (BPM 158, Key: E minor) — 高速 S.S.T. BAND 系アーケードロック
    # --------------------------------------------------------------------------
    {
      title: "3. COASTLINE EXPRESS",
      sub: "TURBO ARCADE ROCK",
      mml: <<~MML
        // --- FM0: Blazing FM Dist Guitar ---
        FM0:  t158 @sega_guitar P-10 v14 q7
        FM0:  r1 | r2 r8 o4 b8 >d8 e8
        FM0:  L o4 g8. e16 r8 g8 a8 b8 >d8 <b8 | a8. g16 e8 g8&g8 f#8 e8 d8 | e8. g16 a8 b8 >d8. e16 d8 <b8 | >d4 c8 <b8 a8 g8 f#8 g8
        FM0:  g8. e16 r8 g8 a8 b8 >d8 <b8 | a8. g16 e8 b8&b8 a8 g8 f#8 | g8. a16 b8 >d8 e8. g16 a8 g8 | b4 a8 g8 f#8 e8 d8 <b8
        // Section B: 4-Hit Power Riff
        FM0:  v13 q6 o3 e8 e16 r16 g8 a8 b16 r16 a8 g8 f#8 | e8 e16 r16 d8 e8 g8 a8 b8 a8 | e8 e16 r16 g8 a8 b16 r16 >d8 c8 <b8 | q7 >d4 c4 <b4 a4
        FM0:  q6 e8 e16 r16 g8 a8 b16 r16 a8 g8 f#8 | e8 e16 r16 d8 e8 g8 a8 b8 >d8 | q7 e8. d16 e8 g8 a8. g16 a8 b8 | >d8 r8 d8 r8 d8 e8 d8 <b8
        // Section C: Blazing FM Solo
        FM0:  v15 q8 o5 e16 g16 a16 b16 >d16 <b16 a16 g16 e16 g16 a16 b16 >d16 e16 d16 <b16 | >c16 <b16 a16 g16 a16 b16 >c16 d16 c16 <b16 a16 g16 f#16 e16 d16 e16
        FM0:  g16 a16 b16 >d16 e16 d16 <b16 g16 a16 b16 >c16 e16 d16 c16 <b16 a16 | b16 >c16 d16 f#16 g16 f#16 d16 <b16 >d16 c16 <b16 a16 g8 f#8
        FM0:  e16 g16 a16 b16 >d16 e16 g16 e16 d16 <b16 a16 g16 e16 g16 a16 b16 | >c16 d16 e16 g16 a16 g16 e16 c16 d16 e16 f#16 a16 b16 a16 f#16 d16
        FM0:  e16 g16 a16 b16 >d16 e16 g16 a16 b16 a16 g16 e16 d16 <b16 a16 g16 | >e8 r8 d8 r8 e4 r4

        // --- FM1: Twin Harmony Guitar ---
        FM1:  t158 @sega_harm P24 D+7 v11 q7
        FM1:  r1 | r2 r8 o4 g8 a8 b8
        FM1:  L o4 e8. <b16 r8 >e8 g8 g8 b8 g8 | e8. e16 <b8 >e8&e8 d8 <b8 a8 | b8. >e16 g8 g8 b8. >d16 <b8 g8 | b4 a8 g8 f#8 e8 d8 e8
        FM1:  e8. <b16 r8 >e8 g8 g8 b8 g8 | e8. e16 <b8 >g8&g8 f#8 e8 d8 | e8. g16 g8 b8 b8. >e16 g8 e8 | g4 f#8 e8 d8 c8 <b8 a8
        // Section B
        FM1:  r1 | r2 r8 o4 d8 e8 g8 | r1 | >b4 a4 g4 f#4
        FM1:  r1 | r2 r8 e8 g8 b8 | q7 <b8. a16 b8 >e8 g8. e16 g8 g8 | b8 r8 b8 r8 b8 >d8 <b8 a8
        // Section C: Twin Harmony
        FM1:  v12 q8 o5 <b16 >e16 g16 g16 b16 g16 g16 e16 <b16 >e16 g16 g16 b16 >c16 <b16 g16 | a16 g16 f#16 e16 f#16 g16 a16 b16 a16 g16 f#16 e16 d16 c16 <b16 >c16
        FM1:  e16 g16 g16 b16 >c16 <b16 g16 e16 g16 g16 a16 >c16 <b16 a16 g16 f#16 | g16 a16 b16 >d16 e16 d16 <b16 g16 b16 a16 g16 f#16 e8 d8
        FM1:  <b16 >e16 g16 g16 b16 >c16 e16 c16 <b16 g16 g16 e16 <b16 >e16 g16 g16 | a16 b16 >c16 e16 f#16 e16 c16 <a16 b16 >c16 d16 f#16 g16 f#16 d16 <b16
        FM1:  b16 >e16 g16 g16 b16 >c16 e16 f#16 g16 f#16 e16 c16 <b16 g16 g16 e16 | >b8 r8 a8 r8 b4 r4

        // --- FM2: Driving Rock Slap Bass ---
        FM2:  t158 @sega_slap pC v14 q6
        FM2:  r1 | r2 r8 o2 d8 e8 g8
        FM2:  L o2 e8. e16 >e8< e8 e8 >e16< r16 e8 >e8< | c8. c16 >c8< c8 d8. d16 >d8< d8 | g8. g16 >g8< g8 a8. a16 >a8< a8 | b8. b16 >b8< b8 d8. d16 >d8< d8
        FM2:  e8. e16 >e8< e8 e8 >e16< r16 e8 >e8< | c8. c16 >c8< c8 d8. d16 >d8< d8 | g8. g16 >g8< g8 a8. a16 >a8< a8 | b8 b8 c8 c8 d8 d8 e8 f#8
        // Section B
        FM2:  o2 e8 e16 r16 g8 a8 b16 r16 a8 g8 f#8 | e8 e16 r16 d8 e8 g8 a8 b8 a8 | e8 e16 r16 g8 a8 b16 r16 >d8 c8 <b8 | q7 >d4 c4 <b4 a4
        FM2:  q6 e8 e16 r16 g8 a8 b16 r16 a8 g8 f#8 | e8 e16 r16 d8 e8 g8 a8 b8 >d8 | e8. d16 e8 g8 a8. g16 a8 b8 | >d8 r8 d8 r8 d8 e8 d8 <b8
        // Section C
        FM2:  o2 e8 e8 >e8< e8 e8 e8 >e8< e8 | c8 c8 >c8< c8 c8 c8 >c8< c8 | d8 d8 >d8< d8 d8 d8 >d8< d8 | b8 b8 >b8< b8 b8 b8 >b8< b8
        FM2:  e8 e8 >e8< e8 e8 e8 >e8< e8 | c8 c8 >c8< c8 d8 d8 >d8< d8 | e8 e8 >e8< e8 g8 g8 >g8< g8 | e8 r8 d8 r8 e4 r4

        // --- FM3: Brass High ---
        FM3:  t158 @sega_brass P-45 v11 q6
        FM3:  o5 e4 r4 e8 e8 r4 | b4 r4 b8 a8 g8 f#8
        FM3:  L o5 e8. e16 r8 e8 r2 | d4 r8 d8 f#4 r4 | g8. g16 r8 g8 a4 r4 | b4 r8 b8 >d4 r4
        FM3:  e8. e16 r8 e8 r2 | d4 r8 d8 f#4 r4 | g8. g16 r8 g8 a4 r4 | b4 a4 g4 f#4
        // Section B
        FM3:  o5 r2. r8 d8 | r1 | r2. r8 e8 | f#4 e4 d4 c4
        FM3:  r2 r8 e8 g8 r8 | r2 r8 f#8 a8 r8 | r4 e8 r8 r4 a8 r8 | b8 r8 b8 r8 r2
        // Section C
        FM3:  v12 o5 e4 r2. | c4 r2. | d4 r2. | f#4 r2.
        FM3:  e4 r4 r8 e8 r4 | c4 r4 d4 r4 | e4 r4 g4 r4 | g8 r8 f#8 r8 g4 r4

        // --- FM4: Brass Mid ---
        FM4:  t158 @sega_brass P45 D-5 v10 q6
        FM4:  o4 b4 r4 b8 b8 r4 | g4 r4 g8 f#8 e8 d8
        FM4:  L o4 b8. b16 r8 b8 r2 | c4 r8 c8 d4 r4 | d8. d16 r8 d8 e4 r4 | f#4 r8 f#8 a4 r4
        FM4:  b8. b16 r8 b8 r2 | c4 r8 c8 d4 r4 | d8. d16 r8 d8 e4 r4 | f#4 e4 d4 d4
        // Section B
        FM4:  o4 r2. r8 b8 | r1 | r2. r8 b8 | d4 c4 <b4 a4
        FM4:  r2 r8 b8 >e8 r8 | r2 r8 d8 f#8 r8 | r4 <b8 r8 r4 >e8 r8 | f#8 r8 f#8 r8 r2
        // Section C
        FM4:  v11 o4 b4 r2. | g4 r2. | a4 r2. | b4 r2.
        FM4:  b4 r4 r8 b8 r4 | g4 r4 a4 r4 | b4 r4 >d4 r4 | e8 r8 d8 r8 e4 r4

        // --- FM5: Heavy Crunch Rhythm ---
        FM5:  t158 @sega_crunch P56 v9 q5
        FM5:  r1 | r1
        FM5:  L o3 [e8 e8 r8 e8 r8 e8 e8 r8]1 | c8 c8 r8 c8 d8 d8 r8 d8 | g8 g8 r8 g8 a8 a8 r8 a8 | b8 b8 r8 b8 d8 d8 r8 d8
        FM5:  e8 e8 r8 e8 r8 e8 e8 r8 | c8 c8 r8 c8 d8 d8 r8 d8 | g8 g8 r8 g8 a8 a8 r8 a8 | b8 b8 c8 c8 d8 d8 e8 f#8
        // Section B
        FM5:  o3 e8 e16 r16 g8 a8 b16 r16 a8 g8 f#8 | e8 e16 r16 d8 e8 g8 a8 b8 a8 | e8 e16 r16 g8 a8 b16 r16 >d8 c8 <b8 | q7 >d4 c4 <b4 a4
        FM5:  q5 e8 e16 r16 g8 a8 b16 r16 a8 g8 f#8 | e8 e16 r16 d8 e8 g8 a8 b8 >d8 | e8. d16 e8 g8 a8. g16 a8 b8 | >d8 r8 d8 r8 r2
        // Section C
        FM5:  o3 e8 e8 e8 e8 e8 e8 e8 e8 | c8 c8 c8 c8 c8 c8 c8 c8 | d8 d8 d8 d8 d8 d8 d8 d8 | b8 b8 b8 b8 b8 b8 b8 b8
        FM5:  e8 e8 e8 e8 e8 e8 e8 e8 | c8 c8 c8 c8 d8 d8 d8 d8 | e8 e8 e8 e8 g8 g8 g8 g8 | e8 r8 d8 r8 e4 r4

        // --- PSG0: Sweep FX & Arp ---
        PSG0: t158 @psg_sweep P-30 v12 q7
        PSG0: o3 e1 | r1
        PSG0: L @psg_arp v8 q6 o5 e16 g16 b16 >d16 e16 d16 <b16 g16 e16 g16 b16 >d16 e16 d16 <b16 g16
        PSG0: c16 e16 g16 c16 e16 c16 <g16 e16 >d16 f#16 a16 >d16 f#16 d16 <a16 f#16
        PSG0: g16 b16 >d16 g16 b16 g16 d16 <b16 a16 >c16 e16 a16 >c16 <a16 e16 c16
        PSG0: b16 >d16 f#16 b16 >d16 <b16 f#16 d16 >d16 f#16 a16 >d16 f#16 d16 <a16 f#16
        PSG0: e16 g16 b16 >d16 e16 d16 <b16 g16 e16 g16 b16 >d16 e16 d16 <b16 g16
        PSG0: c16 e16 g16 c16 e16 c16 <g16 e16 >d16 f#16 a16 >d16 f#16 d16 <a16 f#16
        PSG0: g16 b16 >d16 g16 b16 g16 d16 <b16 a16 >c16 e16 a16 >c16 <a16 e16 c16
        PSG0: b8 r8 b8 r8 r2
        // Section B
        PSG0: r1 | r1 | r1 | r1 | r1 | r1 | r1 | r1
        // Section C
        PSG0: o5 e16 g16 b16 >e16 g16 e16 <b16 g16 e16 g16 b16 >e16 g16 e16 <b16 g16
        PSG0: c16 e16 g16 >c16 e16 c16 <g16 e16 c16 e16 g16 >c16 e16 c16 <g16 e16
        PSG0: d16 f#16 a16 >d16 f#16 d16 <a16 f#16 d16 f#16 a16 >d16 f#16 d16 <a16 f#16
        PSG0: <b16 >d16 f#16 b16 >d16 <b16 f#16 d16 <b16 >d16 f#16 b16 >d16 <b16 f#16 d16
        PSG0: e16 g16 b16 >e16 g16 e16 <b16 g16 e16 g16 b16 >e16 g16 e16 <b16 g16
        PSG0: c16 e16 g16 >c16 e16 c16 <g16 e16 d16 f#16 a16 >d16 f#16 d16 <a16 f#16
        PSG0: e16 g16 b16 >e16 g16 e16 <b16 g16 g16 b16 >d16 g16 b16 g16 d16 <b16
        PSG0: e8 r8 d8 r8 e4 r4

        // --- PSG1: Sub Bass ---
        PSG1: t158 @psg_sub pC v10 q7
        PSG1: r1 | r1
        PSG1: L o2 e1 | c2 d2 | g2 a2 | b2 >d2 | e1 | c2 d2 | g2 a2 | b4 c4 d4 f#4
        PSG1: o2 e4. g8 b4 a4 | e4. d8 g4 a4 | e4. g8 b4 >c4 | d4 c4 <b4 a4
        PSG1: e4. g8 b4 a4 | e4. d8 g4 b4 | e4. g8 a4 b4 | >d8 r8 d8 r8 r2
        PSG1: o2 e1 | c1 | d1 | <b1 | >e1 | c2 d2 | e2 g2 | e8 r8 d8 r8 e4 r4

        // --- PSG2: Stereo PWM Pad ---
        PSG2: t158 @psg_pad P35 v6 q7
        PSG2: r1 | r1
        PSG2: L o4 g1 | e2 f#2 | g2 a2 | b2 a2 | g1 | e2 f#2 | g2 a2 | b1
        PSG2: r1 | r1 | r1 | r1 | r1 | r1 | r1 | r1
        PSG2: o4 b1 | g1 | a1 | f#1 | g1 | g2 a2 | b2 >d2 | <b8 r8 a8 r8 b4 r4

        // --- PCM0: Rock Kick ---
        PCM0: t158 @dr_kick pC v15 o4
        PCM0: r1 | r2. c8 c8
        PCM0: L [c8. c16 r8 c8 r8 c16 r16 c8 r8]7 | c8 c8 r8 c8 c8 c8 c8 c8
        PCM0: [c8 c16 r16 r4 c8. c16 r8 c8]3 | c4 c4 c4 c4 | [c8 c16 r16 r4 c8. c16 r8 c8]2 | c8. c16 r8 c8 c8. c16 r8 c8 | c8 r8 c8 r8 r4 c8 c8
        PCM0: [c8. c16 r8 c8 r8 c16 c16 r8 c8]6 | c8 c8 c8 c8 c8 c8 c8 c8 | c8 r8 c8 r8 c4 r4

        // --- PCM1: Rock Snare ---
        PCM1: t158 @dr_snare P8 v14 o4
        PCM1: r1 | r2 c16 c16 r8 c16 c16 c16 c16
        PCM1: L [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c8 c8 | [r4 c4 r4 c4]3 | r4 c4 c16 c16 c16 c16 c8 c8
        PCM1: [r4 c4 r4 c4]3 | c4 c4 c4 c4 | [r4 c4 r4 c4]2 | r4 c4 r8 c8 c8 c8 | c8 r8 c8 r8 c16 c16 c16 c16 c8 c8
        PCM1: [r4 c4 r4 c4]3 | r4 c4 r8 c16 c16 c16 c16 c8 | [r4 c4 r4 c4]2 | v8 c16 c16 v10 c16 c16 v12 c16 c16 v13 c16 c16 v14 c16 c16 v15 c16 c16 c8 c8 | v14 c8 r8 c8 r8 c4 r4

        // --- PCM2: Hi-Hat ---
        PCM2: t158 @dr_hat P-28 v10 o4
        PCM2: r1 | r1
        PCM2: L [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]8
        PCM2: [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]3 | r1 | [c8 c8 c8 c8 c8 c8 c8 @dr_ohat c8 @dr_hat ]3 | c8 r8 c8 r8 r2
        PCM2: [c16 c16 c8 c16 c16 c8 c16 c16 c8 c16 c16 @dr_ohat c8 @dr_hat ]7 | @dr_ohat c8 r8 c8 r8 c4 r4

        // --- PCM3: Crash, Tom & Clap ---
        PCM3: t158 @dr_crash P32 v12 o4
        PCM3: r2 @dr_tom o4 g8 e8 c8 <a8 | @dr_tom o4 g16 g16 e16 e16 c16 c16 <a16 a16 r2
        PCM3: L @dr_crash o4 c1 | r1 | r1 | r1 | c1 | r1 | r1 | r1
        PCM3: c1 | r1 | r1 | c4 c4 c4 c4 | c1 | r1 | r1 | c8 r8 c8 r8 r2
        PCM3: c1 | r1 | r1 | r1 | c1 | r1 | @dr_clap r4 c4 r4 c4 | @dr_crash c8 r8 c8 r8 c4 r4
      MML
    }
  ].freeze
end
