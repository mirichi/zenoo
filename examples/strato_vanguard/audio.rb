# frozen_string_literal: true

module StratoVanguard
  # YM2151 FM 高速ロック BGM + ジェットエンジン音 + SE 一式
  class AudioBank
    def muted; @muted; end

    SAMPLE_RATE = 44100

    def initialize(silent: false)
      @muted = silent
      @bgm = nil
      @jet_sound = nil
      @jet_playing = false

      if silent
        @se_laser = nil
        @se_lock = nil
        @se_missile = nil
        @se_roll = nil
        @se_boost = nil
        @se_hit = nil
        @se_explode = nil
        @se_ring = nil
        @se_damage = nil
        @se_warning = nil
        @se_nearmiss = nil
        @se_start = nil
        return
      end

      @se_laser    = Zenoo::SoundEffect.synthesize(wave: :saw,      freq: 920.0,  slide: -620.0, attack: 0.002, sustain: 0.025, decay: 0.06, lpf_cutoff: 5200.0, volume: 0.24)
      @se_lock     = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 1480.0, arp_mod: 1.33, arp_time: 0.028, attack: 0.001, sustain: 0.03, decay: 0.05, lpf_cutoff: 6400.0, volume: 0.22)
      @se_missile  = Zenoo::SoundEffect.synthesize(wave: :noise,    freq: 420.0,  slide: 260.0,  attack: 0.005, sustain: 0.14,  decay: 0.24, lpf_cutoff: 3200.0, volume: 0.34)
      @se_roll     = Zenoo::SoundEffect.synthesize(wave: :triangle, freq: 380.0,  slide: 520.0,  attack: 0.01,  sustain: 0.08,  decay: 0.18, lpf_cutoff: 3600.0, volume: 0.28)
      @se_boost    = Zenoo::SoundEffect.synthesize(wave: :saw,      freq: 160.0,  slide: 580.0,  attack: 0.015, sustain: 0.18,  decay: 0.28, lpf_cutoff: 2800.0, volume: 0.34)
      @se_hit      = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 340.0,  slide: -180.0, attack: 0.001, sustain: 0.02,  decay: 0.06, lpf_cutoff: 2600.0, volume: 0.22)
      @se_explode  = Zenoo::SoundEffect.synthesize(wave: :noise,    freq: 130.0,  slide: -70.0,  attack: 0.002, sustain: 0.14,  punch: 0.45, decay: 0.38, lpf_cutoff: 1400.0, volume: 0.46)
      @se_ring     = Zenoo::SoundEffect.synthesize(wave: :triangle, freq: 784.0,  arp_mod: 1.5,  arp_time: 0.045, attack: 0.004, sustain: 0.08, decay: 0.18, volume: 0.34)
      @se_damage   = Zenoo::SoundEffect.synthesize(wave: :saw,      freq: 140.0,  slide: -90.0,  attack: 0.002, sustain: 0.08,  decay: 0.22, lpf_cutoff: 1000.0, volume: 0.44)
      @se_warning  = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 622.25, arp_mod: 0.75, arp_time: 0.14,  attack: 0.004, sustain: 0.26, decay: 0.16, lpf_cutoff: 2800.0, volume: 0.36)
      @se_nearmiss = Zenoo::SoundEffect.synthesize(wave: :noise,    freq: 760.0,  slide: -420.0, attack: 0.004, sustain: 0.06,  decay: 0.14, lpf_cutoff: 4400.0, volume: 0.28)
      @se_start    = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 523.25, arp_mod: 1.5,  arp_time: 0.055, attack: 0.004, sustain: 0.08, decay: 0.24, lpf_cutoff: 4800.0, volume: 0.32)

      @jet_sound = build_jet_loop
      @bgm = build_bgm
    end

    def toggle_mute
      @muted = !@muted
      if @muted
        @bgm.stop if @bgm
        stop_jet
      else
        play_bgm
      end
    end

    def play_bgm
      return if @muted || @bgm.nil?
      @bgm.volume = 0.78
      @bgm.play unless @bgm.playing?
    end

    def ensure_bgm_playing
      return if @muted || @bgm.nil?
      play_bgm unless @bgm.playing?
    end

    def update_jet(active, speed_norm, boosting)
      return if @muted || @jet_sound.nil?
      if !active
        stop_jet
        return
      end
      unless @jet_playing
        @jet_sound.play
        @jet_playing = true
      end
      pitch = 0.78 + speed_norm * 0.62 + (boosting ? 0.32 : 0.0)
      vol = 0.10 + speed_norm * 0.12 + (boosting ? 0.14 : 0.0)
      @jet_sound.pitch = pitch
      @jet_sound.volume = vol
    end

    def stop_jet
      return unless @jet_playing && @jet_sound
      @jet_sound.stop
      @jet_playing = false
    end

    def play_laser;    play_se(@se_laser); end
    def play_lock;     play_se(@se_lock); end
    def play_missile;  play_se(@se_missile); end
    def play_roll;     play_se(@se_roll); end
    def play_boost;    play_se(@se_boost); end
    def play_hit;      play_se(@se_hit); end
    def play_explode;  play_se(@se_explode); end
    def play_ring;     play_se(@se_ring); end
    def play_damage;   play_se(@se_damage); end
    def play_warning;  play_se(@se_warning); end
    def play_nearmiss; play_se(@se_nearmiss); end
    def play_start;    play_se(@se_start); end

    def play_se(snd)
      return if @muted || snd.nil?
      snd.play
    end

    # シームレス・アフターバーナー風ジェットノイズループ
    def build_jet_loop
      n = (SAMPLE_RATE * 0.5).to_i
      raw = Array.new(n, 0.0)
      rng = Random.new(2049)
      lp = 0.0
      i = 0
      while i < n
        t = i.to_f / SAMPLE_RATE.to_f
        nz = rng.rand * 2.0 - 1.0
        lp = lp * 0.86 + nz * 0.14
        hum = Math.sin(TWO_PI * 110.0 * t) * 0.22 + Math.sin(TWO_PI * 220.0 * t) * 0.12
        raw[i] = (lp * 0.72 + hum) * 0.55
        i += 1
      end
      fade = 1500
      samples = raw.dup
      k = 0
      while k < fade
        a = k.to_f / fade.to_f
        samples[k] = raw[k] * a + raw[n - fade + k] * (1.0 - a)
        k += 1
      end
      snd = Zenoo::Sound.from_pcm(samples, channels: 1, sample_rate: SAMPLE_RATE, bus: :se, max_polyphony: 1)
      snd.looping = true
      snd
    end

    # YM2151 FM 168BPM ハイスピード・スカイロック BGM
    def build_bgm
      patches = {
        lead: Zenoo::Synth::FMPatch.new(
          name: "Vanguard Lead", alg: 4, fb: 7, pan: :center, pms: 2, lfo_freq: 196, lfo_wave: 2, pmd: 16,
          operators: [
            { ar: 31, d1r: 8,  d2r: 1, rr: 8, d1l: 2, tl: 10, ks: 1, mul: 1, dt1: 2, dt2: 0 },
            { ar: 31, d1r: 4,  d2r: 1, rr: 7, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 1, dt2: 0 },
            { ar: 31, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 18, ks: 1, mul: 2, dt1: 6, dt2: 0 },
            { ar: 31, d1r: 4,  d2r: 1, rr: 7, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 5, dt2: 0 }
          ]
        ),
        brass: Zenoo::Synth::FMPatch.new(
          name: "Vanguard Brass", alg: 4, fb: 6, pan: :center,
          operators: [
            { ar: 27, d1r: 9,  d2r: 2, rr: 8, d1l: 2, tl: 14, ks: 1, mul: 1, dt1: 2, dt2: 0 },
            { ar: 31, d1r: 5,  d2r: 1, rr: 8, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
            { ar: 26, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 18, ks: 1, mul: 2, dt1: 6, dt2: 0 },
            { ar: 30, d1r: 5,  d2r: 1, rr: 8, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
          ]
        ),
        bass: Zenoo::Synth::FMPatch.new(
          name: "Vanguard Bass", alg: 4, fb: 6, pan: :center,
          operators: [
            { ar: 31, d1r: 18, d2r: 6, rr: 9, d1l: 9,  tl: 10, ks: 2, mul: 2, dt1: 0, dt2: 0 },
            { ar: 31, d1r: 8,  d2r: 2, rr: 8, d1l: 2,  tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
            { ar: 31, d1r: 22, d2r: 8, rr: 9, d1l: 12, tl: 16, ks: 2, mul: 5, dt1: 1, dt2: 0 },
            { ar: 31, d1r: 9,  d2r: 3, rr: 8, d1l: 3,  tl: 3,  ks: 1, mul: 1, dt1: 5, dt2: 0 }
          ]
        ),
        kick: Zenoo::Synth::PCMPatch.from_sound_effect(
          name: "Kick", wave: :sine, freq: 175.0, min_freq: 38.0, slide: -560.0,
          sfx_attack: 0.001, sustain: 0.028, punch: 0.60, decay: 0.12, sfx_volume: 0.95, volume: 0.90
        ),
        snare: Zenoo::Synth::PCMPatch.from_sound_effect(
          name: "Snare", wave: :noise, freq: 270.0,
          sfx_attack: 0.001, sustain: 0.036, punch: 0.62, decay: 0.13, lpf_cutoff: 7200.0, sfx_volume: 0.88, volume: 0.84
        ),
        hat: Zenoo::Synth::PCMPatch.from_sound_effect(
          name: "Hat", wave: :noise, freq: 1180.0,
          sfx_attack: 0.001, sustain: 0.008, decay: 0.032, lpf_cutoff: 13000.0, sfx_volume: 0.52, volume: 0.62
        )
      }

      mml = <<~MML
        // --- FM0: Main Synth Lead (Intro 2 bars + Loop 16 bars) ---
        FM0: t168 @lead pC v14 q7 o4 l8
        FM0: r1 | r2 r8 o4 g8 a8 b8
        FM0: L o5 e4. g8 a4 b4 | >c8 <b8 a8 g8 e4 d4 | c4. e8 g4 a4 | b4. a8 g4 f#4
        FM0: o5 e4. g8 a4 >c4 | d8 c8 <b8 a8 b4 >d4 | e2 d4 c4 | <b2 r4 o4 b8 >c8
        FM0: o5 e4. d8 c8 <b8 a8 g8 | a4. >c8 <b4 a4 | g4. a8 b4 >d4 | e2. r8 d8
        FM0: o5 c4. e8 d4 c4 | <b4. >c8 d4 e4 | f#4 e8 d8 c4 <b4 | a2 r8 o4 g8 a8 b8

        // --- FM1: Backing Brass ---
        FM1: t168 @brass P-22 v11 q7 o4 l4
        FM1: e2 e2 | d2 e4 r4
        FM1: L o4 e2 e2 | a2 g2 | c2 c2 | d2 <b2
        FM1: o4 e2 a2 | g2 f#2 | c2 d2 | e2 e2
        FM1: o4 c2 d2 | e2 c2 | d2 g2 | e2 d2
        FM1: o4 c2 d2 | e2 f#2 | g2 d2 | e2 e2

        // --- FM2: Driving Bass ---
        FM2: t168 @bass pC v14 q6 o2 l8
        FM2: e8 e8 e8 e8 e8 e8 e8 e8 | e8 e8 e8 e8 e8 g8 f#8 d8
        FM2: L o2 e e e e e e g e | a a a a g g g g | c c c c c c e c | d d d d <b b b b
        FM2: o2 e e e e a a a a | g g g g f# f# f# f# | c c c c d d d d | e e e e e g f# d
        FM2: o2 c c c c d d d d | e e e e c c c c | d d d d g g g g | e e e e d d d d
        FM2: o2 c c c c d d d d | e e e e f# f# f# f# | g g g g d d d d | e e e e e g f# d

        // --- PCM0: Kick ---
        PCM0: t168 @kick pC v14 o4 l8
        PCM0: c r r c r r c r | c r r c r c c r
        PCM0: L [c r r c r r c r | c r r c r c r r | c r r c r r c r | c r c r c r r r]4

        // --- PCM1: Snare ---
        PCM1: t168 @snare pC v12 o4 l8
        PCM1: r r c r r r c r | r r c r r c16 c16 c c
        PCM1: L [r r c r r r c r | r r c r r r c c | r r c r r r c r | r r c r r c16 c16 c c]4

        // --- PCM2: Hi-Hat ---
        PCM2: t168 @hat pC v10 o4 l8
        PCM2: c c c c c c c c | c c c c c c c c
        PCM2: L [c c c c c c c c]16
      MML

      Zenoo::Synth.mml(mml, patches: patches, volume: 0.30, sample_rate: SAMPLE_RATE, bus: :bgm)
    end
  end
end
