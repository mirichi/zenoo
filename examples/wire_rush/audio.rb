# frozen_string_literal: true

module WireRush
  # ==============================================================================
  # YM2151 FM シンセ BGM（外部音声ファイル完全ゼロ） + 手続き生成 SE バンク
  # ==============================================================================
  class SoundBank
    ORB_FREQS = [523.25, 587.33, 659.25, 783.99, 880.0]

    # BPM 158 疾走シンセウェーブ風オリジナルループ（FM 4ch + PSG 2ch + PCM 3ch）
    BGM_MML = <<~MML
      FM0:  t158 @lead_saw    pC   v14 q7 o5 l8 e r e g a4 g e | d4 c <b >c4 d4 | e r e g a4 b >c | d4 c <b g4 f#4 L e8. g16 b8 a8 g8. e16 d8 e8 | c8. e16 g8 f#8 e8. d16 c8 d8 | e8. g16 b8 >c8 d8. c16 <b8 a8 | g8. a16 b8 >c8 <b4 a4 | e8. g16 b8 a8 g8. e16 d8 e8 | f8. a16 >c8 <b8 a8. g16 f8 e8 | d8. f#16 a8 >d8 c8. <b16 a8 g8 | b4 a4 g4 f#4
      FM1:  t158 @synth_brass P-26 v11 q6 o4 l8 r1 r1 r1 r1 L e4 r8 e8 r4 e4 | c4 r8 c8 r4 c4 | d4 r8 d8 r4 d4 | <b4 r8 b8 >d4 r4 | e4 r8 e8 r4 e4 | f4 r8 f8 r4 f4 | d4 r8 d8 r4 d4 | e4 r4 f#4 r4
      FM2:  t158 @slap_bass   pC   v14 q6 o2 l8 e r e r e r e r | c r c r d r d r | e r e r e r e r | d r d r <b r b r L [e >e< e >e< e >e< e >e< | c >c< c >c< c >c< c >c< | d >d< d >d< d >d< d >d< | <b >b< b >b< b >b< b >b<]2
      FM3:  t158 @epiano      P26  v10 q7 o4 l8 r1 r1 r1 r1 L [e g b >e<]2 | [c e g >c<]2 | [d f# a >d<]2 | [<b >d f# b]2 | [e g b >e<]2 | [f a >c f<]2 | [d f# a >d<]2 | [e g b >e<]2
      PSG0: t158 @psg_arp     P-55 v9  q7 o5 l2 r1 r1 r1 r1 L e1 | c1 | d1 | <b1 | e1 | f1 | d1 | e1
      PSG1: t158 @psg_pwm     P55  v8  q7 o4 l1 r1 r1 r1 r1 L e | c | d | <b | e | f | d | e
      PCM0: t158 @dr_kick     pC   v15 o4 l4 c c c c | c c c c | c c c c | c c c8 c8 c4 L [c c c c]8
      PCM1: t158 @dr_snare    P-14 v13 o4 l8 r c r c | r c r c | r c r c | r c c16 c16 c4 L [r c r c r c c16 c16]4
      PCM2: t158 @dr_hat      P42  v10 o5 l16 [c r c r c8 c r]8 L [c r c r c8 c r]16
    MML

    def muted; @muted; end
    def muted=(v); @muted = v; end

    def initialize(muted: false)
      @muted = muted
      @ready = false
      @bgm_ready = false
      @bgm = nil
      @shoot = nil
      @attach = nil
      @release = nil
      @miss = nil
      @death_sweep = nil
      @death_noise = nil
      @orb_sounds = nil
      @smash_noise = nil
      @smash_boom = nil
      @smash_glass = nil
      @clang = nil
      @boost = nil
      @sonic_sweep = nil
      @sonic_noise = nil
      @kick = nil
      unless @muted
        build_sounds
        build_bgm
      end
    end

    def toggle_mute!
      @muted = !@muted
      if @muted
        @bgm.stop if @bgm
      else
        build_sounds unless @ready
        build_bgm unless @bgm_ready
        @bgm.play if @bgm && !@bgm.playing?
      end
    end

    def bgm_playing?
      @bgm ? @bgm.playing? : false
    end

    # Web Audio 自動再生ブロック対策：初回操作時に BGM 未再生なら開始
    def ensure_bgm_playing
      return if @muted
      build_bgm unless @bgm_ready
      if @bgm && !@bgm.playing?
        @bgm.volume = 0.72
        @bgm.play
      end
    end

    def play_shoot
      return if @muted
      build_sounds unless @ready
      @shoot.play
    end

    def play_attach
      return if @muted
      build_sounds unless @ready
      @attach.play
    end

    def play_release
      return if @muted
      build_sounds unless @ready
      @release.play
    end

    def play_miss
      return if @muted
      build_sounds unless @ready
      @miss.play
    end

    def play_orb(combo)
      return if @muted
      build_sounds unless @ready
      idx = combo - 1
      idx = 0 if idx < 0
      max_idx = @orb_sounds.length - 1
      idx = max_idx if idx > max_idx
      @orb_sounds[idx].play
    end

    def play_death
      return if @muted
      build_sounds unless @ready
      @death_sweep.play
      @death_noise.play
    end

    def play_smash
      return if @muted
      build_sounds unless @ready
      @smash_noise.play
      @smash_boom.play
      @smash_glass.play
    end

    def play_clang
      return if @muted
      build_sounds unless @ready
      @clang.play
    end

    def play_boost
      return if @muted
      build_sounds unless @ready
      @boost.play
    end

    def play_sonic
      return if @muted
      build_sounds unless @ready
      @sonic_sweep.play
      @sonic_noise.play
    end

    def play_kick
      return if @muted
      build_sounds unless @ready
      @kick.play
    end

    private

    def build_bgm
      patches = {
        dr_kick: Synth::PCMPatch.from_sound_effect(
          name: "WR Kick", wave: :sine, freq: 155.0, min_freq: 38.0, slide: -480.0,
          sfx_attack: 0.001, sustain: 0.03, punch: 0.45, decay: 0.14, sfx_volume: 0.95, volume: 0.95
        ),
        dr_snare: Synth::PCMPatch.from_sound_effect(
          name: "WR Snare", wave: :noise, freq: 240.0,
          sfx_attack: 0.001, sustain: 0.03, punch: 0.5, decay: 0.12, lpf_cutoff: 5200.0, sfx_volume: 0.78, volume: 0.85
        ),
        dr_hat: Synth::PCMPatch.from_sound_effect(
          name: "WR HiHat", wave: :noise, freq: 920.0,
          sfx_attack: 0.001, sustain: 0.01, decay: 0.04, lpf_cutoff: 12000.0, sfx_volume: 0.52, volume: 0.72
        )
      }
      @bgm = Synth.mml(BGM_MML, patches: patches, volume: 0.72, sample_rate: 44100, bus: :bgm)
      @bgm_ready = true
    end

    def build_sounds
      @shoot = SoundEffect.sweep(900.0, 1600.0, 0.06, wave: :triangle, volume: 0.22, attack: 0.002, release: 0.02)
      @shoot.max_polyphony = 2

      @attach = SoundEffect.synthesize(
        wave: :square,
        freq: 1100.0,
        slide: -420.0,
        attack: 0.001,
        sustain: 0.015,
        decay: 0.035,
        lpf_cutoff: 3200.0,
        volume: 0.16
      )
      @attach.max_polyphony = 2

      @release = SoundEffect.noise(0.055, volume: 0.12, attack: 0.002, release: 0.04)
      @release.max_polyphony = 2

      @miss = SoundEffect.sweep(260.0, 130.0, 0.09, wave: :sawtooth, volume: 0.14, attack: 0.003, release: 0.03)
      @miss.max_polyphony = 2

      @death_sweep = SoundEffect.sweep(400.0, 60.0, 0.5, wave: :sawtooth, volume: 0.26, attack: 0.005, release: 0.18)
      @death_noise = SoundEffect.noise(0.32, volume: 0.20, attack: 0.004, release: 0.22)

      @orb_sounds = []
      i = 0
      while i < ORB_FREQS.length
        snd = SoundEffect.tone(ORB_FREQS[i], 0.16, wave: :triangle, volume: 0.24, attack: 0.003, release: 0.09)
        snd.max_polyphony = 3
        @orb_sounds << snd
        i += 1
      end

      @smash_noise = SoundEffect.noise(0.6, volume: 0.42, attack: 0.003, release: 0.35)
      @smash_noise.max_polyphony = 2
      @smash_boom = SoundEffect.sweep(180.0, 40.0, 0.6, wave: :square, volume: 0.30, attack: 0.004, release: 0.30)
      @smash_boom.max_polyphony = 2
      @smash_glass = SoundEffect.tone(3000.0, 0.09, wave: :triangle, volume: 0.16, attack: 0.001, release: 0.07)
      @smash_glass.max_polyphony = 2

      @clang = SoundEffect.synthesize(
        wave: :square,
        freq: 240.0,
        slide: -90.0,
        attack: 0.002,
        sustain: 0.025,
        decay: 0.09,
        lpf_cutoff: 1800.0,
        volume: 0.28
      )
      @clang.max_polyphony = 2

      @boost = SoundEffect.sweep(400.0, 1800.0, 0.18, wave: :triangle, volume: 0.26, attack: 0.003, release: 0.08)
      @boost.max_polyphony = 2

      @sonic_sweep = SoundEffect.sweep(1400.0, 70.0, 0.7, wave: :sawtooth, volume: 0.28, attack: 0.004, release: 0.35)
      @sonic_sweep.max_polyphony = 2
      @sonic_noise = SoundEffect.noise(0.35, volume: 0.24, attack: 0.004, release: 0.22)
      @sonic_noise.max_polyphony = 2

      @kick = SoundEffect.sweep(600.0, 1200.0, 0.07, wave: :triangle, volume: 0.22, attack: 0.002, release: 0.03)
      @kick.max_polyphony = 2

      @ready = true
    end
  end
end
