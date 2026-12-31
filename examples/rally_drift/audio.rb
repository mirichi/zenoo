# frozen_string_literal: true

require "zenoo/ext/sound_effect"
require "zenoo/ext/synth"
require_relative "bgm_data"

module RallyDrift
  class AudioBank
    # 効果音（エンジン・スキール・砂利・衝突）と両立するバランスで BGM 音量を設定
    BGM_VOLUME = 0.24

    def initialize(silent: false)
      @silent = silent
      @muted  = false
      @bgm          = nil
      @bgm_patches  = nil
      @engine_sound = nil
      @tarmac_skid  = nil
      @gravel_skid  = nil
      @wall_thud    = nil
      @sector_se    = nil
      @lap_se       = nil
      @started      = false
      return if @silent

      @bgm_patches = RallyDrift.build_bgm_patches
      @bgm = Zenoo::Synth.mml(
        RallyDrift::BGM_MML,
        patches: @bgm_patches,
        volume: BGM_VOLUME,
        sample_rate: 44100,
        bus: :bgm
      )

      # 短いループエンジン音（倍音付きの低い鋸歯＋三角波）
      sr = 22050
      len = (sr * 0.2).to_i
      eng_pcm = Array.new(len, 0.0)
      i = 0
      while i < len
        t = i.to_f / sr.to_f
        p1 = (t * 95.0) % 1.0
        p2 = (t * 190.0) % 1.0
        p3 = (t * 47.5) % 1.0
        s = (p1 * 2.0 - 1.0) * 0.45 + (p2 * 2.0 - 1.0) * 0.22 + Math.sin(p3 * Math::PI * 2.0) * 0.35
        eng_pcm[i] = Math.tanh(s * 1.4) * 0.62
        i += 1
      end
      @engine_sound = Sound.from_pcm(eng_pcm, channels: 1, sample_rate: sr, bus: :se, max_polyphony: 1)
      @engine_sound.looping = true
      @engine_sound.volume  = 0.0

      # 舗装タイヤスキール音（バンドパス風 FM 高周波）
      sk_len = (sr * 0.3).to_i
      sk_pcm = Array.new(sk_len, 0.0)
      rng = Random.new(1337)
      i = 0
      while i < sk_len
        t = i.to_f / sr.to_f
        nz = rng.rand * 2.0 - 1.0
        mod = Math.sin(t * 2.0 * Math::PI * 28.0) * 140.0
        s = Math.sin(t * 2.0 * Math::PI * 1080.0 + mod * 0.01) * 0.45 +
            Math.sin(t * 2.0 * Math::PI * 1560.0) * 0.22 + nz * 0.14
        sk_pcm[i] = s * 0.28
        i += 1
      end
      @tarmac_skid = Sound.from_pcm(sk_pcm, channels: 1, sample_rate: sr, bus: :se, max_polyphony: 1)
      @tarmac_skid.looping = true
      @tarmac_skid.volume  = 0.0

      # ダート砂利スライド音（ローパス風ノイズ）
      gr_len = (sr * 0.35).to_i
      gr_pcm = Array.new(gr_len, 0.0)
      prev = 0.0
      i = 0
      while i < gr_len
        nz = rng.rand * 2.0 - 1.0
        prev = prev * 0.72 + nz * 0.28
        gr_pcm[i] = prev * 0.55
        i += 1
      end
      @gravel_skid = Sound.from_pcm(gr_pcm, channels: 1, sample_rate: sr, bus: :se, max_polyphony: 1)
      @gravel_skid.looping = true
      @gravel_skid.volume  = 0.0

      @wall_thud = SoundEffect.synthesize(
        wave: :triangle, freq: 115.0, min_freq: 36.0, slide: -0.65,
        attack: 0.004, sustain: 0.04, decay: 0.16, volume: 0.48, sample_rate: sr
      )
      @sector_se    = SoundEffect.sweep(660.0, 990.0, 0.14, wave: :triangle, volume: 0.22, sample_rate: sr)
      @lap_se       = SoundEffect.sweep(523.0, 1046.0, 0.28, wave: :triangle, volume: 0.28, sample_rate: sr)
      @cd_tick_se     = SoundEffect.synthesize(wave: :triangle, freq: 520.0, min_freq: 520.0, slide: 0.0, attack: 0.005, sustain: 0.08, decay: 0.08, volume: 0.28, sample_rate: sr)
      @cd_go_se       = SoundEffect.sweep(880.0, 1320.0, 0.22, wave: :triangle, volume: 0.34, sample_rate: sr)
      @victory_se     = SoundEffect.sweep(523.0, 1568.0, 0.42, wave: :triangle, volume: 0.36, sample_rate: sr)
      @menu_move_se   = SoundEffect.synthesize(wave: :triangle, freq: 740.0, min_freq: 640.0, slide: 0.12, attack: 0.002, sustain: 0.020, decay: 0.032, volume: 0.22, sample_rate: sr)
      @menu_decide_se = SoundEffect.sweep(587.0, 1174.0, 0.13, wave: :triangle, volume: 0.28, sample_rate: sr)
      @menu_cancel_se = SoundEffect.sweep(520.0, 310.0, 0.09, wave: :triangle, volume: 0.22, sample_rate: sr)
    end

    def muted?; @muted; end

    def start
      return if @silent || @started
      @started = true
      @bgm.play if @bgm && !@muted && !@bgm.playing?
      @engine_sound.play
      @tarmac_skid.play
      @gravel_skid.play
    end

    def update(car, config)
      return if @silent
      start unless @started

      @muted = !config.sound_enabled
      if @muted
        @bgm.pause if @bgm && @bgm.playing?
        @engine_sound.volume = 0.0
        @tarmac_skid.volume  = 0.0
        @gravel_skid.volume  = 0.0
        return
      end

      if @bgm
        if @bgm.paused?
          @bgm.resume
        elsif !@bgm.playing?
          @bgm.play
        end
      end

      spd_ratio = RallyDrift.clamp(car.speed / config.max_speed, 0.0, 1.15)
      @engine_sound.pitch  = 0.65 + spd_ratio * 1.40 + car.throttle * 0.18
      @engine_sound.volume = 0.16 + car.throttle * 0.16 + spd_ratio * 0.12

      slide = RallyDrift.clamp((car.slip_angle.abs - 0.12) * 1.6, 0.0, 1.0)
      drift_lv = RallyDrift.clamp(car.drift_amount * 0.75 + slide * 0.55, 0.0, 1.0) * RallyDrift.clamp(car.speed / 180.0, 0.0, 1.0)

      if car.surface == :tarmac
        @tarmac_skid.volume = drift_lv * 0.30
        @tarmac_skid.pitch  = 0.90 + drift_lv * 0.25
        @gravel_skid.volume = 0.0
      elsif car.surface == :wet
        @tarmac_skid.volume = drift_lv * 0.18
        @tarmac_skid.pitch  = 0.72 + drift_lv * 0.18
        roll = RallyDrift.clamp(car.speed / 420.0, 0.0, 1.0) * 0.09
        @gravel_skid.volume = RallyDrift.clamp(roll + drift_lv * 0.20, 0.0, 0.28)
        @gravel_skid.pitch  = 1.15 + spd_ratio * 0.35
      elsif car.surface == :snow
        @tarmac_skid.volume = 0.0
        roll = RallyDrift.clamp(car.speed / 420.0, 0.0, 1.0) * 0.10
        @gravel_skid.volume = RallyDrift.clamp(roll + drift_lv * 0.26, 0.0, 0.34)
        @gravel_skid.pitch  = 1.25 + spd_ratio * 0.30
      elsif car.surface == :mud
        @tarmac_skid.volume = 0.0
        roll = RallyDrift.clamp(car.speed / 420.0, 0.0, 1.0) * 0.14
        @gravel_skid.volume = RallyDrift.clamp(roll + drift_lv * 0.34, 0.0, 0.40)
        @gravel_skid.pitch  = 0.58 + spd_ratio * 0.30
      else
        @tarmac_skid.volume = 0.0
        roll = RallyDrift.clamp(car.speed / 420.0, 0.0, 1.0) * 0.12
        @gravel_skid.volume = RallyDrift.clamp(roll + drift_lv * 0.32, 0.0, 0.40)
        @gravel_skid.pitch  = 0.78 + spd_ratio * 0.45
      end
    end

    # メニュー / カウントダウン / リザルト画面用：走行ループ効果音（エンジン・スキール・砂利）を確実に消音
    def silence_driving_loops(config)
      return if @silent
      start unless @started

      @muted = !config.sound_enabled
      @engine_sound.volume = 0.0
      @tarmac_skid.volume  = 0.0
      @gravel_skid.volume  = 0.0

      if @bgm
        if @muted
          @bgm.pause if @bgm.playing?
        elsif @bgm.paused?
          @bgm.resume
        elsif !@bgm.playing?
          @bgm.play
        end
      end
    end

    def play_wall_hit(power)
      return if @silent || @muted
      @wall_thud.volume = 0.20 + power * 0.42
      @wall_thud.play
    end

    def play_sector
      return if @silent || @muted
      @sector_se.play
    end

    def play_lap
      return if @silent || @muted
      @lap_se.play
    end

    def play_countdown_tick
      return if @silent || @muted
      @cd_tick_se.play
    end

    def play_countdown_go
      return if @silent || @muted
      @cd_go_se.play
    end

    def play_victory
      return if @silent || @muted
      @victory_se.play
    end

    def play_menu_move
      return if @silent || @muted
      @menu_move_se.play
    end

    def play_menu_decide
      return if @silent || @muted
      @menu_decide_se.play
    end

    def play_menu_cancel
      return if @silent || @muted
      @menu_cancel_se.play
    end
  end
end
