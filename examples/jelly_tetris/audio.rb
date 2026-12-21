# frozen_string_literal: true

module JellyTetris
  # 手続き生成効果音バンク（外部音声ファイル不要）
  class SoundBank
    COMBO_FREQS = [
      392.0, # G4
      440.0, # A4
      493.88, # B4
      523.25, # C5
      587.33, # D5
      659.25, # E5
      783.99, # G5
      880.0  # A5
    ]

    def muted; @muted; end
    def muted=(v); @muted = v; end

    def initialize(muted: false)
      @muted = muted
      @sounds = nil
      @clear_sounds = nil
      return if @muted
      build_sounds
    end

    def toggle_mute!
      @muted = !@muted
      if !@muted && @sounds.nil?
        build_sounds
      end
    end

    def play(name, combo: 0)
      return if @muted
      build_sounds if @sounds.nil?

      if name == :clear
        idx = combo
        idx = 0 if idx < 0
        idx = @clear_sounds.length - 1 if idx >= @clear_sounds.length
        @clear_sounds[idx].play
        return
      end

      snd = @sounds[name]
      snd.play if snd
    end

    private

    def build_sounds
      drop_snd = SoundEffect.sweep(560.0, 140.0, 0.14, wave: :triangle, volume: 0.32, attack: 0.004, release: 0.04)
      drop_snd.max_polyphony = 2

      # ゼリーの着地「ボヨン」音（ピッチビブラート付きサイン波）
      land_snd = SoundEffect.synthesize(
        wave: :sine,
        freq: 135.0,
        slide: 45.0,
        vib_depth: 0.22,
        vib_speed: 24.0,
        attack: 0.004,
        sustain: 0.05,
        decay: 0.14,
        volume: 0.38
      )
      land_snd.max_polyphony = 3
      land_snd.min_interval = 0.06

      # 押し込み・ぷにゅ音
      squish_snd = SoundEffect.sweep(210.0, 320.0, 0.075, wave: :sine, volume: 0.18, attack: 0.005, release: 0.025)
      squish_snd.max_polyphony = 2
      squish_snd.min_interval = 0.09

      # 回転音
      rot_snd = SoundEffect.sweep(340.0, 480.0, 0.05, wave: :triangle, volume: 0.16, attack: 0.003, release: 0.02)
      rot_snd.max_polyphony = 2
      rot_snd.min_interval = 0.07

      # ホールド切替音
      hold_snd = SoundEffect.sweep(420.0, 620.0, 0.08, wave: :sine, volume: 0.2, attack: 0.004, release: 0.03)

      # プリセット切替音
      preset_snd = SoundEffect.tone(520.0, 0.06, wave: :triangle, volume: 0.18, attack: 0.003, release: 0.025)

      # ゲームオーバー音
      over_snd = SoundEffect.synthesize(
        wave: :sawtooth,
        freq: 280.0,
        slide: -210.0,
        lpf_cutoff: 900.0,
        vib_depth: 0.06,
        vib_speed: 10.0,
        attack: 0.01,
        sustain: 0.15,
        decay: 0.45,
        volume: 0.28
      )

      @sounds = {
        drop: drop_snd,
        land: land_snd,
        squish: squish_snd,
        rotate: rot_snd,
        hold: hold_snd,
        preset: preset_snd,
        gameover: over_snd
      }

      @clear_sounds = []
      i = 0
      while i < COMBO_FREQS.length
        f = COMBO_FREQS[i]
        s = SoundEffect.synthesize(
          wave: :sine,
          freq: f,
          arp_mod: 1.5,
          arp_time: 0.055,
          vib_depth: 0.08,
          vib_speed: 18.0,
          attack: 0.005,
          sustain: 0.09,
          decay: 0.22,
          volume: 0.34
        )
        s.max_polyphony = 3
        @clear_sounds << s
        i += 1
      end
    end
  end
end
