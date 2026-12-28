# frozen_string_literal: true

module RallyDrift
  # ============================================================================
  # YM2151 (FM 8ch) + 同期 PCM ドラム (4ch) = 12ch
  # 多層 FM ベース (4ch 重ね) + タイトなブレイクビーツ・ドラム主体のラリー BGM
  # 効果音（エンジン・スキール・砂利・衝突）を邪魔しない帯域・隙間設計
  # ============================================================================
  def self.build_bgm_patches
    {
      # --- FM ベース 4層レイヤー (FM0..FM3) ---

      # FM0: 重低音の芯（C1=0.5x サブオクターブ + C2=1x 基音で圧倒的ローエンド）
      fm_bass_sub: Zenoo::Synth::FMPatch.new(
        name: "Rally Sub Punch Bass",
        alg: 4, fb: 5, pan: :center,
        operators: [
          { ar: 31, d1r: 14, d2r: 4, rr: 9, d1l: 6, tl: 22, ks: 1, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 6,  d2r: 2, rr: 9, d1l: 2, tl: 2,  ks: 0, mul: 0, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 16, d2r: 4, rr: 9, d1l: 7, tl: 18, ks: 1, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 7,  d2r: 2, rr: 9, d1l: 2, tl: 0,  ks: 0, mul: 1, dt1: 0, dt2: 0 }
        ]
      ),

      # FM1: 歪み＆スラップアタック層（左寄り配置・高倍音高速ディケイでゴリッと抜ける）
      fm_bass_growl: Zenoo::Synth::FMPatch.new(
        name: "Rally Growl Slap Bass",
        alg: 4, fb: 7, pan: :center,
        operators: [
          { ar: 31, d1r: 18, d2r: 5, rr: 9, d1l: 8,  tl: 10, ks: 2, mul: 2, dt1: 1, dt2: 0 },
          { ar: 31, d1r: 8,  d2r: 2, rr: 9, d1l: 2,  tl: 0,  ks: 1, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 22, d2r: 7, rr: 9, d1l: 12, tl: 14, ks: 2, mul: 5, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 9,  d2r: 3, rr: 9, d1l: 3,  tl: 3,  ks: 1, mul: 1, dt1: 5, dt2: 0 }
        ]
      ),

      # FM2: ワイド・デチューン FM リース層（右寄り配置・FM1 と左右に広げて図太いユニゾンに）
      fm_bass_reese: Zenoo::Synth::FMPatch.new(
        name: "Rally Wide Reese Bass",
        alg: 4, fb: 7, pan: :center,
        operators: [
          { ar: 31, d1r: 12, d2r: 3, rr: 8, d1l: 4, tl: 12, ks: 1, mul: 1, dt1: 3, dt2: 0 },
          { ar: 31, d1r: 6,  d2r: 1, rr: 8, d1l: 1, tl: 1,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 16, d2r: 4, rr: 8, d1l: 6, tl: 18, ks: 1, mul: 3, dt1: 7, dt2: 0 },
          { ar: 31, d1r: 8,  d2r: 2, rr: 8, d1l: 3, tl: 4,  ks: 0, mul: 2, dt1: 6, dt2: 0 }
        ]
      ),

      # FM3: 16分アシッド＆スラッププル補強層（パーカッシブな中低域エッジ）
      fm_bass_acid: Zenoo::Synth::FMPatch.new(
        name: "Rally Acid Slap Edge",
        alg: 4, fb: 6, pan: :center,
        operators: [
          { ar: 31, d1r: 21, d2r: 7, rr: 10, d1l: 11, tl: 9,  ks: 2, mul: 3, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 11, d2r: 4, rr: 10, d1l: 4,  tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 24, d2r: 9, rr: 10, d1l: 14, tl: 18, ks: 2, mul: 7, dt1: 1, dt2: 0 },
          { ar: 31, d1r: 12, d2r: 5, rr: 10, d1l: 5,  tl: 4,  ks: 1, mul: 1, dt1: 6, dt2: 0 }
        ]
      ),

      # --- 控えめでキレのある上モノ FM (FM4..FM6) ---

      # FM4: ダーク FM クラビ・カッティング（裏拍の隙間を埋める短めスタブ）
      fm_clav_stab: Zenoo::Synth::FMPatch.new(
        name: "Rally Funk Clav",
        alg: 4, fb: 5, pan: :center,
        operators: [
          { ar: 31, d1r: 19, d2r: 7, rr: 11, d1l: 9,  tl: 14, ks: 1, mul: 2, dt1: 1, dt2: 0 },
          { ar: 31, d1r: 13, d2r: 5, rr: 10, d1l: 6,  tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 21, d2r: 8, rr: 11, d1l: 11, tl: 20, ks: 1, mul: 4, dt1: 5, dt2: 0 },
          { ar: 31, d1r: 14, d2r: 5, rr: 10, d1l: 7,  tl: 4,  ks: 1, mul: 1, dt1: 2, dt2: 0 }
        ]
      ),

      # FM5: セクション頭・キメ用シャープ FM ブラススタブ
      fm_brass_hit: Zenoo::Synth::FMPatch.new(
        name: "Rally Brass Hit",
        alg: 4, fb: 6, pan: :center,
        operators: [
          { ar: 28, d1r: 11, d2r: 3, rr: 9, d1l: 3, tl: 14, ks: 1, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 7,  d2r: 2, rr: 9, d1l: 2, tl: 0,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
          { ar: 27, d1r: 12, d2r: 3, rr: 9, d1l: 4, tl: 18, ks: 1, mul: 2, dt1: 6, dt2: 0 },
          { ar: 30, d1r: 7,  d2r: 2, rr: 9, d1l: 2, tl: 2,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
        ]
      ),

      # FM6: 硬派なマイナーリフ用クール FM リード
      fm_dark_lead: Zenoo::Synth::FMPatch.new(
        name: "Rally Dark Lead",
        alg: 4, fb: 7, pan: :center,
        pms: 2, lfo_freq: 194, lfo_wave: 2, pmd: 16,
        operators: [
          { ar: 31, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 13, ks: 1, mul: 1, dt1: 2, dt2: 0 },
          { ar: 31, d1r: 5,  d2r: 1, rr: 8, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 1, dt2: 0 },
          { ar: 31, d1r: 13, d2r: 3, rr: 8, d1l: 4, tl: 19, ks: 1, mul: 3, dt1: 6, dt2: 0 },
          { ar: 31, d1r: 6,  d2r: 1, rr: 8, d1l: 2, tl: 3,  ks: 0, mul: 1, dt1: 5, dt2: 0 }
        ]
      ),

      # --- YM2151 ハードウェアノイズ活用 FM パーカッション (FM7 専用) ---

      # FM7a: スネアの金属スナッピー補強（YM2151 ch7 ノイズ出力）
      fm_snare_snap: Zenoo::Synth::FMPatch.new(
        name: "OPM Snare Snap",
        alg: 6, fb: 5, pan: :center,
        noise_enable: true, noise_freq: 22,
        operators: [
          { ar: 31, d1r: 24, d2r: 16, rr: 12, d1l: 14, tl: 14,  ks: 0, mul: 3, dt1: 0, dt2: 1 },
          { ar: 31, d1r: 20, d2r: 15, rr: 12, d1l: 13, tl: 10,  ks: 0, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 22, d2r: 16, rr: 12, d1l: 15, tl: 127, ks: 0, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 19, d2r: 14, rr: 11, d1l: 11, tl: 4,   ks: 0, mul: 1, dt1: 0, dt2: 0 }
        ]
      ),

      # FM7b: タイトな FM リムショット / メタリック・パーカッション
      fm_rim_hit: Zenoo::Synth::FMPatch.new(
        name: "OPM Tight Rim",
        alg: 6, fb: 6, pan: :center,
        noise_enable: true, noise_freq: 15,
        operators: [
          { ar: 31, d1r: 26, d2r: 18, rr: 13, d1l: 15, tl: 10,  ks: 0, mul: 5, dt1: 1, dt2: 2 },
          { ar: 31, d1r: 23, d2r: 17, rr: 13, d1l: 14, tl: 2,   ks: 0, mul: 2, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 25, d2r: 18, rr: 13, d1l: 15, tl: 127, ks: 0, mul: 1, dt1: 0, dt2: 0 },
          { ar: 31, d1r: 24, d2r: 18, rr: 13, d1l: 14, tl: 12,  ks: 0, mul: 1, dt1: 0, dt2: 0 }
        ]
      ),

      # --- 同期 PCM ドラムキット (PCM0..PCM3) ---
      dr_kick: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Rally Tight Kick", wave: :sine, freq: 185.0, min_freq: 36.0, slide: -610.0,
        sfx_attack: 0.001, sustain: 0.024, punch: 0.65, decay: 0.125, sfx_volume: 0.96, volume: 0.95
      ),
      dr_snare: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Rally Crack Snare", wave: :noise, freq: 280.0,
        sfx_attack: 0.001, sustain: 0.032, punch: 0.68, decay: 0.135, lpf_cutoff: 7600.0, sfx_volume: 0.90, volume: 0.88
      ),
      dr_hat: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Rally Tight Hat", wave: :noise, freq: 1240.0,
        sfx_attack: 0.001, sustain: 0.006, decay: 0.028, lpf_cutoff: 14200.0, sfx_volume: 0.60, volume: 0.72
      ),
      dr_ohat: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Rally Open Hat", wave: :noise, freq: 1020.0,
        sfx_attack: 0.001, sustain: 0.025, decay: 0.145, lpf_cutoff: 13000.0, sfx_volume: 0.64, volume: 0.76
      ),
      dr_crash: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Rally Crash", wave: :noise, freq: 650.0,
        sfx_attack: 0.002, sustain: 0.075, punch: 0.34, decay: 0.62, lpf_cutoff: 12000.0, sfx_volume: 0.78, volume: 0.70
      ),
      dr_tom: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Rally Punch Tom", pitch_track: true, base_note: :c4, wave: :sine, freq: 225.0, min_freq: 68.0, slide: -275.0,
        sfx_attack: 0.001, sustain: 0.028, punch: 0.52, decay: 0.165, sfx_volume: 0.92, volume: 0.90
      ),
      dr_clap: Zenoo::Synth::PCMPatch.from_sound_effect(
        name: "Rally Dry Clap", wave: :noise, freq: 560.0,
        sfx_attack: 0.001, sustain: 0.020, punch: 0.54, decay: 0.10, lpf_cutoff: 5600.0, sfx_volume: 0.78, volume: 0.74
      )
    }
  end

  # ============================================================================
  # "GRAVEL PULSE" — BPM 138 / Key: E minor / Intro 2小節 + Loop 24小節 (全26小節)
  # FM0..FM3 の 4ch 重ね強力ベース + PCM 4ch & FM7 のキレあるドラムが主役
  # ============================================================================
  BGM_MML = <<~MML
    // =========================================================================
    // FM0: Layer 1 - Deep Sub Punch FM Bass (Center, 0.5x Sub + 1x Root)
    // =========================================================================
    FM0: t138 @fm_bass_sub pC v15 q7 o2
    // Intro (Bars 1-2)
    FM0: e8. e16 r8 e8 r8 e16 r16 g8 a8 | b8 r8 e16 r16 e8 g8 a8 b8 d8
    // Section A: Gravel Groove (Bars 3-10)
    FM0: L e8. e16 r8 e8 r8 g16 r16 e8 d8 | e8. e16 r8 g8 r8 a16 r16 g8 e8
    FM0: g8. g16 r8 g8 r8 b16 r16 g8 f#8 | a8. a16 r8 a8 r8 g16 r16 f#8 d8
    FM0: e8. e16 r8 e8 r8 g16 r16 e8 d8 | e8. e16 r8 g8 a8 b8 a8 g8
    FM0: c8. c16 r8 c8 r8 e16 r16 d8 c8 | d8. d16 r8 d8 <b8 >d8 <b8 a8
    // Section B: Counter-Steer Tension (Bars 11-18)
    FM0: >c4. c16 r16 r8 c8 e8 c8 | d4. d16 r16 r8 d8 f#8 d8
    FM0: e4. e16 r16 r8 e8 g8 e8 | <b4. b16 r16 r8 b8 >d8 <b8
    FM0: >c8. c16 r8 c8 c16 r16 c8 d8 e8 | d8. d16 r8 d8 d16 r16 d8 e8 f#8
    FM0: e8. e16 r8 e8 g8. g16 r8 a8 | <b8 r8 b8 r8 b8 >d8 <b8 a8
    // Section C: Full-Throttle Drift (Bars 19-26)
    FM0: >e8. e16 r8 e8 g16 r16 e8 d8 e8 | g8. g16 r8 g8 b16 r16 g8 f#8 g8
    FM0: a8. a16 r8 a8 b16 r16 a8 g8 e8 | c8. c16 r8 c8 d8. d16 r8 d8
    FM0: e8. e16 r8 e8 g16 r16 e8 d8 e8 | g8. g16 r8 g8 a16 r16 g8 f#8 g8
    FM0: a8. a16 r8 a8 c8. c16 r8 a8 | <b8 r8 b8 r8 b16 r16 >d8 <b8 a8

    // =========================================================================
    // FM1: Layer 2 - Growl Slap Attack FM Bass (Left -22, Detune -8c)
    // =========================================================================
    FM1: t138 @fm_bass_growl P-22 D-8 v14 q6 o2
    // Intro (Bars 1-2)
    FM1: e8. e16 r8 e8 r8 e16 r16 g8 a8 | b8 r8 e16 r16 e8 g8 a8 b8 >d8<
    // Section A (Bars 3-10)
    FM1: L e8. e16 >e8< e8 r8 g16 r16 e8 d8 | e8. e16 >e8< g8 r8 a16 r16 g8 e8
    FM1: g8. g16 >g8< g8 r8 b16 r16 g8 f#8 | a8. a16 >a8< a8 r8 g16 r16 f#8 d8
    FM1: e8. e16 >e8< e8 r8 g16 r16 e8 d8 | e8. e16 >e8< g8 a8 b8 a8 g8
    FM1: c8. c16 >c8< c8 r8 e16 r16 d8 c8 | d8. d16 >d8< d8 <b8 >d8 <b8 a8
    // Section B (Bars 11-18)
    FM1: >c8. c16 >c8< c8 r8 c8 e8 c8 | d8. d16 >d8< d8 r8 d8 f#8 d8
    FM1: e8. e16 >e8< e8 r8 e8 g8 e8 | <b8. b16 >b8< b8 r8 b8 >d8 <b8
    FM1: >c8. c16 >c8< c8 c16 r16 c8 d8 e8 | d8. d16 >d8< d8 d16 r16 d8 e8 f#8
    FM1: e8. e16 >e8< e8 g8. g16 >g8< a8 | <b8 r8 b8 r8 b8 >d8 <b8 a8
    // Section C (Bars 19-26)
    FM1: >e8. e16 >e8< e8 g16 r16 e8 d8 e8 | g8. g16 >g8< g8 b16 r16 g8 f#8 g8
    FM1: a8. a16 >a8< a8 b16 r16 a8 g8 e8 | c8. c16 >c8< c8 d8. d16 >d8< d8
    FM1: e8. e16 >e8< e8 g16 r16 e8 d8 e8 | g8. g16 >g8< g8 a16 r16 g8 f#8 g8
    FM1: a8. a16 >a8< a8 c8. c16 >c8< a8 | <b8 r8 b8 r8 b16 r16 >d8 <b8 a8

    // =========================================================================
    // FM2: Layer 3 - Wide Detuned Reese FM Bass (Right +22, Detune +9c)
    // =========================================================================
    FM2: t138 @fm_bass_reese P22 D+9 v15 q7 o2
    // Intro (Bars 1-2)
    FM2: e4. e8 r8 e8 g8 a8 | b8 r8 e16 r16 e8 g8 a8 b8 d8
    // Section A (Bars 3-10)
    FM2: L e8. e16 r8 e8 r8 g16 r16 e8 d8 | e8. e16 r8 g8 r8 a16 r16 g8 e8
    FM2: g8. g16 r8 g8 r8 b16 r16 g8 f#8 | a8. a16 r8 a8 r8 g16 r16 f#8 d8
    FM2: e8. e16 r8 e8 r8 g16 r16 e8 d8 | e8. e16 r8 g8 a8 b8 a8 g8
    FM2: c8. c16 r8 c8 r8 e16 r16 d8 c8 | d8. d16 r8 d8 <b8 >d8 <b8 a8
    // Section B (Bars 11-18)
    FM2: >c4. c8 r8 c8 e8 c8 | d4. d8 r8 d8 f#8 d8
    FM2: e4. e8 r8 e8 g8 e8 | <b4. b8 r8 b8 >d8 <b8
    FM2: >c8. c16 r8 c8 c16 r16 c8 d8 e8 | d8. d16 r8 d8 d16 r16 d8 e8 f#8
    FM2: e8. e16 r8 e8 g8. g16 r8 a8 | <b8 r8 b8 r8 b8 >d8 <b8 a8
    // Section C (Bars 19-26)
    FM2: >e8. e16 r8 e8 g16 r16 e8 d8 e8 | g8. g16 r8 g8 b16 r16 g8 f#8 g8
    FM2: a8. a16 r8 a8 b16 r16 a8 g8 e8 | c8. c16 r8 c8 d8. d16 r8 d8
    FM2: e8. e16 r8 e8 g16 r16 e8 d8 e8 | g8. g16 r8 g8 a16 r16 g8 f#8 g8
    FM2: a8. a16 r8 a8 c8. c16 r8 a8 | <b8 r8 b8 r8 b16 r16 >d8 <b8 a8

    // =========================================================================
    // FM3: Layer 4 - Acid Slap Edge & Octave Pull (Center, Percussive 16th)
    // =========================================================================
    FM3: t138 @fm_bass_acid pC v12 q5 o3
    // Intro (Bars 1-2)
    FM3: r4 r8 e16 r16 r8 e16 r16 g8 a8 | b8 r8 r8 e16 r16 g8 a8 b8 >d8<
    // Section A (Bars 3-10)
    FM3: L r8 e16 r16 e8 r16 e16 r8 g16 r16 e8 d8 | r8 e16 r16 e8 g16 r16 r8 a16 r16 g8 e8
    FM3: r8 g16 r16 g8 r16 g16 r8 b16 r16 g8 f#8 | r8 a16 r16 a8 r16 a16 r8 g16 r16 f#8 d8
    FM3: r8 e16 r16 e8 r16 e16 r8 g16 r16 e8 d8 | r8 e16 r16 e8 g8 a8 b8 a8 g8
    FM3: r8 c16 r16 c8 r16 c16 r8 e16 r16 d8 c8 | r8 d16 r16 d8 r16 d16 <b8 >d8 <b8 a8
    // Section B (Bars 11-18)
    FM3: r8 >c16 r16 c8 r8 r8 c16 r16 e8 c8 | r8 d16 r16 d8 r8 r8 d16 r16 f#8 d8
    FM3: r8 e16 r16 e8 r8 r8 e16 r16 g8 e8 | r8 <b16 r16 b8 r8 r8 b16 r16 >d8 <b8
    FM3: r8 >c16 r16 c8 r16 c16 c16 r16 c8 d8 e8 | r8 d16 r16 d8 r16 d16 d16 r16 d8 e8 f#8
    FM3: r8 e16 r16 e8 r16 e16 r8 g16 r16 g8 a8 | <b8 r8 b8 r8 b8 >d8 <b8 a8
    // Section C (Bars 19-26)
    FM3: >e16 r16 e8 e8 r16 e16 g16 r16 e8 d8 e8 | g16 r16 g8 g8 r16 g16 b16 r16 g8 f#8 g8
    FM3: a16 r16 a8 a8 r16 a16 b16 r16 a8 g8 e8 | c16 r16 c8 c8 r16 c16 d16 r16 d8 d8 r8
    FM3: e16 r16 e8 e8 r16 e16 g16 r16 e8 d8 e8 | g16 r16 g8 g8 r16 g16 a16 r16 g8 f#8 g8
    FM3: a16 r16 a8 a8 r16 a16 c16 r16 c8 c8 a8 | <b8 r8 b8 r8 b16 r16 >d8 <b8 a8

    // =========================================================================
    // FM4: Funk Clav Rhythmic Comping (Left -46, Low Volume & Spacious)
    // =========================================================================
    FM4: t138 @fm_clav_stab P-46 v8 q4 o4
    // Intro (Bars 1-2)
    FM4: r1 | r2 r8 e16 r16 g8 b8
    // Section A (Bars 3-10)
    FM4: L r8 e8 r16 g16 r8 r8 b8 r4 | r8 e8 r16 g16 r8 a8 r8 g8 r8
    FM4: r8 g8 r16 b16 r8 r8 >d8< r4 | r8 a8 r16 >c16< r8 r8 a8 g8 r8
    FM4: r8 e8 r16 g16 r8 r8 b8 r4 | r8 e8 r16 g16 r8 a8 b8 a8 r8
    FM4: r8 c8 r16 e16 r8 r8 g8 r4 | r8 d8 r16 f#16 r8 <b8 r8 b8 r8
    // Section B (Bars 11-18)
    FM4: >r4 c8. c16 r8 e8 r4 | r4 d8. d16 r8 f#8 r4
    FM4: r4 e8. e16 r8 g8 r4 | r4 <b8. b16 r8 >d8 r4
    FM4: r8 c16 r16 e8 r8 r8 c16 r16 e8 g8 | r8 d16 r16 f#8 r8 r8 d16 r16 f#8 a8
    FM4: r8 e16 r16 g8 r8 r8 g16 r16 b8 r8 | <b8 r8 b8 r8 r2
    // Section C (Bars 19-26)
    FM4: >r8 e16 r16 g8 b8 r8 g16 r16 e8 r8 | r8 g16 r16 b8 >d8< r8 b16 r16 g8 r8
    FM4: r8 a16 r16 >c8 e8< r8 a16 r16 g8 r8 | r8 c16 r16 e8 r8 r8 d16 r16 f#8 r8
    FM4: r8 e16 r16 g8 b8 r8 g16 r16 e8 r8 | r8 g16 r16 b8 >d8< r8 a16 r16 g8 r8
    FM4: r8 a16 r16 >c8 e8 c8 r8< a8 r8 | <b8 r8 b8 r8 r2

    // =========================================================================
    // FM5: Sharp Brass Hit Stabs (Right +46, Accents Only)
    // =========================================================================
    FM5: t138 @fm_brass_hit P46 v9 q5 o4
    // Intro (Bars 1-2)
    FM5: e8 r8 r2. | r2. b8 r8
    // Section A (Bars 3-10)
    FM5: L e8. e16 r2. | r1 | g8. g16 r2. | r2 r8 a8 g8 r8
    FM5: e8. e16 r2. | r1 | c8. c16 r2. | d8. d16 r8 r8 <b8 r8 r4
    // Section B (Bars 11-18)
    FM5: >e4 r2. | f#4 r2. | g4 r2. | f#4 r2.
    FM5: g8. g16 r8 g8 r2 | a8. a16 r8 a8 r2 | b8. b16 r8 b8 >d8. d16 r8 r8< | f#8 r8 f#8 r8 r2
    // Section C (Bars 19-26)
    FM5: g8. g16 r8 g8 r2 | b8. b16 r8 b8 r2 | >c8. c16 r8 c8 r2< | g4 r4 a4 r4
    FM5: g8. g16 r8 g8 r2 | b8. b16 r8 b8 r2 | >c4 r8 <b8 a4 r8 g8 | f#8 r8 f#8 r8 r2

    // =========================================================================
    // FM6: Cool Dark FM Riff (Left -10, Enters in B & C)
    // =========================================================================
    FM6: t138 @fm_dark_lead P-10 v9 q6 o4
    // Intro (Bars 1-2)
    FM6: r1 | r1
    // Section A (Bars 3-10): Let Bass & Drums shine! Subtle call on bar 6 & 10
    FM6: L r1 | r1 | r1 | r1
    FM6: r1 | r2 o4 e8 g8 a8 b8 | g2 r2 | r2 <b8 >d8 e8 f#8
    // Section B (Bars 11-18): Tense minimal riff
    FM6: g4. e8 r4 g8 a8 | f#4. d8 r2 | e4. <b8 r4 >e8 g8 | f#2 r2
    FM6: g4. e8 g8 a8 b8 g8 | a4. f#8 a8 b8 >d8< a8 | b4. g8 >d4. c8 | <b8 r8 b8 r8 r2
    // Section C (Bars 19-26): Punchy Rally Minor Pentatonic Riff
    FM6: v10 o5 e8. d16 <b8 a8 g8. a16 b8 >d8 | <b8. a16 g8 e8 g8. a16 b8 >d8
    FM6: e8. d16 c8 <b8 a8 g8 e8 g8 | a4. g8 f#4. d8
    FM6: e8. g16 b8 a8 g8. e16 d8 e8 | g8. a16 b8 >d8 <b8. a16 g8 e8
    FM6: a8. b16 >c8 d8 e8. d16 c8 <a8 | b8 r8 b8 r8 r2

    // =========================================================================
    // FM7: YM2151 Hardware Noise Percussion (Snare Snap & Metallic Rim)
    // =========================================================================
    FM7: t138 @fm_snare_snap P18 v13 q4 o4
    // Intro (Bars 1-2)
    FM7: r4 c4 r4 c4 | r4 c4 c16 c16 c16 c16 c8 c8
    // Section A (Bars 3-10): Snare snap on 2 & 4 + Rim syncopation
    FM7: L [r4 c4 @fm_rim_hit r8 c16 r16 @fm_snare_snap c4]3 | r4 c4 r8 c16 c16 c8 c8
    FM7: [r4 c4 @fm_rim_hit r8 c16 r16 @fm_snare_snap c4]3 | r4 c4 c16 c16 c16 c16 c8 c8
    // Section B (Bars 11-18)
    FM7: [r2 c4 @fm_rim_hit r8 c8 @fm_snare_snap ]4
    FM7: [r4 c4 r4 c4]3 | c8 r8 c8 r8 c16 c16 c16 c16 c16 c16 c16 c16
    // Section C (Bars 19-26)
    FM7: [r4 c4 @fm_rim_hit r8 c16 r16 @fm_snare_snap c4]3 | r4 c4 r8 c16 c16 c8 c8
    FM7: [r4 c4 @fm_rim_hit r8 c16 r16 @fm_snare_snap c4]3 | c8 r8 c8 r8 c16 c16 c16 c16 c8 c8

    // =========================================================================
    // PCM0: Tight Breakbeat Kick (Center, Heavy Punch)
    // =========================================================================
    PCM0: t138 @dr_kick pC v15 o4
    // Intro (Bars 1-2)
    PCM0: c4 r8 c8 r8 c16 r16 c8 r8 | c8 r8 c16 r16 c8 r4 c8 c8
    // Section A (Bars 3-10): Syncopated Breakbeat Kick
    PCM0: L [c8. c16 r8 c8 r8 c16 r16 c8 r8 | c8. c16 r8 c8 r8 c16 c16 r8 c8]3
    PCM0: c8. c16 r8 c8 r8 c16 r16 c8 r8 | c8. c16 r8 c8 r4 c8 c8
    // Section B (Bars 11-18): Heavy Half-Time Drop -> Driving Build
    PCM0: [c4. c16 r16 r4 c8. c16]4
    PCM0: [c8. c16 r8 c8 r8 c16 c16 r8 c8]3 | c8 r8 c8 r8 r8 c16 c16 c8 c8
    // Section C (Bars 19-26): Full-Throttle Double Kick Drive
    PCM0: [c8. c16 r8 c8 r8 c16 c16 r8 c8]3 | c8. c16 r8 c8 c8. c16 r8 c8
    PCM0: [c8. c16 r8 c8 r8 c16 c16 r8 c8]3 | c8 r8 c8 r8 c16 c16 r8 c8 c8

    // =========================================================================
    // PCM1: Crack Snare + 16th Ghost Notes + Rolls (Slightly Right +6)
    // =========================================================================
    PCM1: t138 @dr_snare P6 v14 o4
    // Intro (Bars 1-2)
    PCM1: r4 c4 r4 c4 | r4 c4 v9 c16 v10 c16 v12 c16 v13 c16 v14 c8 c8
    // Section A (Bars 3-10): Ghost-note groove!
    PCM1: L [r4 v14 c4 r16 v6 c16 r8 v14 c8 r16 v7 c16 | r4 v14 c4 r16 v6 c16 r16 v7 c16 v14 c8 r8]1
    PCM1: r4 v14 c4 r16 v6 c16 r8 v14 c8 r16 v7 c16 | r4 v14 c4 r8 v12 c16 c16 v14 c8 c8
    PCM1: [r4 v14 c4 r16 v6 c16 r8 v14 c8 r16 v7 c16 | r4 v14 c4 r16 v6 c16 r16 v7 c16 v14 c8 r8]1
    PCM1: r4 v14 c4 r16 v6 c16 r8 v14 c8 r16 v7 c16 | r4 v14 c4 v10 c16 v11 c16 v13 c16 v14 c16 c8 c8
    // Section B (Bars 11-18): Half-time crack -> Tight 16th build-up
    PCM1: [r2 v14 c4 r8 r16 v6 c16]3 | r2 v14 c4 v10 c16 v12 c16 v14 c8
    PCM1: [r4 v14 c4 r16 v6 c16 r8 v14 c8 r16 v7 c16]3 | v14 c8 r8 c8 r8 v8 c16 v9 c16 v11 c16 v12 c16 v13 c16 v14 c16 v15 c16 c16
    // Section C (Bars 19-26): High-energy backbeat & explosive fills
    PCM1: [r4 v14 c4 r16 v7 c16 r8 v14 c8 r16 v7 c16 | r4 v14 c4 r16 v7 c16 r16 v8 c16 v14 c8 r8]1
    PCM1: r4 v14 c4 r16 v7 c16 r8 v14 c8 r16 v7 c16 | r4 v14 c4 r8 v13 c16 c16 v14 c8 c8
    PCM1: [r4 v14 c4 r16 v7 c16 r8 v14 c8 r16 v7 c16 | r4 v14 c4 r16 v7 c16 r16 v8 c16 v14 c8 r8]1
    PCM1: r4 v14 c4 r16 v7 c16 r8 v14 c8 r16 v7 c16 | v14 c8 r8 c8 r8 v11 c16 v12 c16 v14 c16 v15 c16 c8 c8

    // =========================================================================
    // PCM2: Dynamic 16th Hi-Hat & Open Hat Groove (Left -28)
    // =========================================================================
    PCM2: t138 @dr_hat P-28 v10 o4
    // Intro (Bars 1-2)
    PCM2: v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 @dr_ohat v10 c8 @dr_hat
    PCM2: v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 r2
    // Section A (Bars 3-10): Accented 16th hats + offbeat open hats
    PCM2: L [v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 @dr_ohat v10 c8 @dr_hat ]7
    PCM2: v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 r2
    // Section B (Bars 11-18): 8th hats -> 16th drive
    PCM2: [v11 c8 v7 c8 v10 c8 v7 c8 v11 c8 v7 c8 v10 c8 @dr_ohat v10 c8 @dr_hat ]4
    PCM2: [v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 v9 c16 v6 c16 v11 c16 v5 c16 @dr_ohat v10 c8 @dr_hat ]3
    PCM2: @dr_ohat v11 c8 r8 c8 r8 @dr_hat r2
    // Section C (Bars 19-26): Relentless 16th hats with double open-hat lift
    PCM2: [v12 c16 v6 c16 v10 c16 v6 c16 v12 c16 v6 c16 @dr_ohat v10 c8 @dr_hat v12 c16 v6 c16 v10 c16 v6 c16 v12 c16 v6 c16 @dr_ohat v11 c8 @dr_hat ]7
    PCM2: @dr_ohat v12 c8 r8 c8 r8 @dr_hat r2

    // =========================================================================
    // PCM3: Crash Cymbal, Pitch-Tracked Tom Fills & Dry Clap (Right +28)
    // =========================================================================
    PCM3: t138 @dr_crash P28 v12 o4
    // Intro (Bars 1-2)
    PCM3: c1 | r2 @dr_tom P20 v13 o4 g16 g16 e16 e16 c16 c16 <a16 a16
    // Section A (Bars 3-10)
    PCM3: L @dr_crash P28 v12 o4 c1 | r1 | r1 | r2. @dr_tom P20 v12 o4 g16 e16 c16 <a16
    PCM3: @dr_crash P28 v12 o4 c1 | r1 | r1 | r2 @dr_tom P20 v13 o4 g16 g16 e16 e16 c16 c16 <a16 a16
    // Section B (Bars 11-18)
    PCM3: @dr_crash P28 v12 o4 c1 | r1 | r1 | r2. @dr_tom P20 v12 o4 e8 c8
    PCM3: @dr_crash P28 v12 o4 c1 | r1 | @dr_clap P-18 v11 o4 r4 c4 r4 c4 | @dr_crash P28 v12 o4 c8 r8 c8 r8 @dr_tom P20 v13 o4 g16 e16 d16 c16 <b16 a16 g16 e16
    // Section C (Bars 19-26)
    PCM3: @dr_crash P28 v13 o4 c1 | @dr_clap P-18 v11 o4 r4 c4 r4 c4 | r4 c4 r4 c4 | r4 c4 @dr_tom P20 v12 o4 g16 e16 c16 <a16 r4
    PCM3: @dr_crash P28 v13 o4 c1 | @dr_clap P-18 v11 o4 r4 c4 r4 c4 | r4 c4 r4 c4 | @dr_crash P28 v13 o4 c8 r8 c8 r8 @dr_tom P20 v13 o4 g16 g16 e16 e16 c16 c16 <a16 a16
  MML
end
