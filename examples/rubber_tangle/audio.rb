# frozen_string_literal: true

module RubberTangle
  # 外部音声ファイル不要のプロシージャルゴム効果音バンク
  class SoundBank
    CHIME_FREQS = [
      523.25, # C5
      587.33, # D5
      659.25, # E5
      783.99, # G5
      880.00, # A5
      1046.50 # C6
    ]

    def muted; @muted; end
    def muted=(v); @muted = v; end

    def initialize(muted: false)
      @muted = muted
      @sounds = nil
      @chimes = nil
      @all_sounds = []
      return if @muted
      build_sounds
    end

    def toggle_mute!
      @muted = !@muted
      if @muted
        stop_all
      elsif @sounds.nil?
        build_sounds
      end
    end

    def stop_all
      i = 0
      while i < @all_sounds.length
        @all_sounds[i].stop
        i += 1
      end
    end

    def play(name, step: 0, pitch: 1.0)
      return if @muted
      build_sounds if @sounds.nil?

      if name == :untangle_step
        idx = step
        idx = 0 if idx < 0
        idx = @chimes.length - 1 if idx >= @chimes.length
        @chimes[idx].play
        return
      end

      snd = @sounds[name]
      if snd
        snd.pitch = pitch
        snd.play
      end
    end

    private

    def build_sounds
      # ピンを抜く「スポン！」音
      pickup_snd = SoundEffect.synthesize(
        wave: :sine,
        freq: 250.0,
        slide: 420.0,
        attack: 0.003,
        sustain: 0.035,
        decay: 0.075,
        volume: 0.34
      )
      pickup_snd.max_polyphony = 2

      # ソケットに挿す「カポッ＋ビヨン」音
      plug_snd = SoundEffect.synthesize(
        wave: :triangle,
        freq: 320.0,
        slide: -130.0,
        vib_depth: 0.14,
        vib_speed: 26.0,
        attack: 0.002,
        sustain: 0.04,
        decay: 0.11,
        volume: 0.38
      )
      plug_snd.max_polyphony = 3

      # 元の穴に戻るキャンセル音
      cancel_snd = SoundEffect.sweep(260.0, 150.0, 0.09, wave: :sine, volume: 0.24, attack: 0.004, release: 0.03)
      cancel_snd.max_polyphony = 2

      # ゴムが引っ張られる「ギュッ / ビヨン」音
      twang_snd = SoundEffect.synthesize(
        wave: :sine,
        freq: 145.0,
        slide: 65.0,
        vib_depth: 0.18,
        vib_speed: 22.0,
        attack: 0.005,
        sustain: 0.03,
        decay: 0.10,
        volume: 0.22
      )
      twang_snd.max_polyphony = 2
      twang_snd.min_interval = 0.14

      # UIボタン操作音
      ui_snd = SoundEffect.tone(620.0, 0.055, wave: :triangle, volume: 0.20, attack: 0.003, release: 0.02)
      ui_snd.max_polyphony = 2

      # ステージクリア祝福ファンファーレ
      clear_snd = SoundEffect.synthesize(
        wave: :triangle,
        freq: 523.25,
        arp_mod: 1.5,
        arp_time: 0.085,
        slide: 40.0,
        vib_depth: 0.04,
        vib_speed: 14.0,
        attack: 0.008,
        sustain: 0.18,
        decay: 0.42,
        volume: 0.38
      )
      clear_snd.max_polyphony = 2

      @sounds = {
        pickup: pickup_snd,
        plug: plug_snd,
        cancel: cancel_snd,
        twang: twang_snd,
        ui: ui_snd,
        clear: clear_snd
      }

      @all_sounds = [pickup_snd, plug_snd, cancel_snd, twang_snd, ui_snd, clear_snd]

      @chimes = []
      i = 0
      while i < CHIME_FREQS.length
        f = CHIME_FREQS[i]
        s = SoundEffect.synthesize(
          wave: :sine,
          freq: f,
          arp_mod: 1.25,
          arp_time: 0.045,
          attack: 0.004,
          sustain: 0.045,
          decay: 0.16,
          volume: 0.26
        )
        s.max_polyphony = 3
        s.min_interval = 0.05
        @chimes << s
        @all_sounds << s
        i += 1
      end
    end
  end
end
