# frozen_string_literal: true

require 'zenoo/ext/sound_effect'

module SuncoastRun
  # FM BGM 3曲 + 連続エンジン音 + スキール音 + 各種アーケード SE 管理
  class AudioBank
    def bgm_index; @bgm_index; end
    def muted; @muted; end

    SAMPLE_RATE = 44100

    def initialize(silent: false)
      @muted = silent
      @bgm_index = 0
      @bgm_cache = [nil, nil, nil]
      @cur_bgm = nil
      @engine_playing = false
      @screech_playing = false

      if silent
        @engine_sound = nil
        @screech_sound = nil
        @se_beep_low = nil
        @se_beep_high = nil
        @se_shift = nil
        @se_nearmiss = nil
        @se_crash = nil
        @se_bump = nil
        @se_extend = nil
        @se_goal = nil
        @se_select = nil
        @se_time_warn_low = nil
        @se_time_warn_high = nil
        @se_boost = nil
        return
      end

      @bgm_patches = SuncoastRun.build_bgm_patches
      @engine_sound = build_engine_loop
      @screech_sound = build_screech_loop

      @se_beep_low       = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 523.25, sustain: 0.08, decay: 0.12, lpf_cutoff: 3200.0, volume: 0.36)
      @se_beep_high      = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 1046.5, sustain: 0.18, decay: 0.28, lpf_cutoff: 5200.0, volume: 0.42)
      @se_shift          = Zenoo::SoundEffect.synthesize(wave: :noise,    freq: 220.0,  slide: -80.0, attack: 0.002, sustain: 0.02, decay: 0.07, lpf_cutoff: 1800.0, volume: 0.30)
      @se_nearmiss       = Zenoo::SoundEffect.synthesize(wave: :triangle, freq: 720.0,  slide: -320.0, attack: 0.005, sustain: 0.05, decay: 0.12, volume: 0.30)
      @se_crash          = Zenoo::SoundEffect.synthesize(wave: :noise,    freq: 140.0,  slide: -60.0, attack: 0.002, sustain: 0.12, punch: 0.4, decay: 0.35, lpf_cutoff: 1200.0, volume: 0.55)
      @se_bump           = Zenoo::SoundEffect.synthesize(wave: :saw,      freq: 165.0,  slide: -95.0, attack: 0.002, sustain: 0.05, decay: 0.16, lpf_cutoff: 900.0,  volume: 0.42)
      @se_time_warn_low  = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 659.25, sustain: 0.04, decay: 0.06, lpf_cutoff: 2800.0, volume: 0.22)
      @se_time_warn_high = Zenoo::SoundEffect.synthesize(wave: :square,   freq: 987.77, sustain: 0.06, decay: 0.09, lpf_cutoff: 3800.0, volume: 0.32)
      @se_boost          = Zenoo::SoundEffect.synthesize(wave: :saw,      freq: 240.0,  slide: 460.0, attack: 0.01, sustain: 0.10, decay: 0.18, lpf_cutoff: 2600.0, volume: 0.28)
      @se_extend         = build_checkpoint_jingle
      @se_goal           = build_goal_fanfare
      @se_select         = Zenoo::SoundEffect.synthesize(wave: :triangle, freq: 660.0,  arp_mod: 1.5, arp_time: 0.04, sustain: 0.05, decay: 0.12, volume: 0.30)

      # 1曲目をロード
      ensure_bgm_loaded(0)
    end

    def toggle_mute
      @muted = !@muted
      if @muted
        stop_bgm
        stop_loops
      else
        play_bgm(@bgm_index)
      end
    end

    def select_bgm(idx, auto_play: true)
      new_idx = idx % BGM_TRACKS.length
      changed = (new_idx != @bgm_index)
      @bgm_index = new_idx
      return if @muted

      ensure_bgm_loaded(@bgm_index)
      if auto_play && (changed || @cur_bgm.nil? || !@cur_bgm.playing?)
        play_bgm(@bgm_index)
      end
      play_se(@se_select)
    end

    def play_bgm(idx = @bgm_index)
      return if @muted

      @bgm_index = idx % BGM_TRACKS.length
      ensure_bgm_loaded(@bgm_index)
      next_bgm = @bgm_cache[@bgm_index]
      if @cur_bgm && !@cur_bgm.equal?(next_bgm)
        @cur_bgm.stop
      end
      @cur_bgm = next_bgm
      if @cur_bgm
        @cur_bgm.volume = 0.85
        @cur_bgm.play unless @cur_bgm.playing?
      end
    end

    def stop_bgm
      @cur_bgm.stop if @cur_bgm
    end

    # Web Audio 自動再生ブロック対策: ユーザー操作時に BGM が未再生なら開始
    def ensure_bgm_playing
      return if @muted

      if @cur_bgm.nil? || !@cur_bgm.playing?
        play_bgm(@bgm_index)
      end
    end

    # 毎フレームのエンジン音・スキール音更新
    def update_vehicle_audio(active, rpm_norm, throttle, drift_amount, offroad_amount, speed_norm)
      return if @muted || @engine_sound.nil?

      if !active
        stop_loops
        return
      end

      unless @engine_playing
        @engine_sound.volume = 0.0
        @engine_sound.play
        @engine_playing = true
      end
      unless @screech_playing
        @screech_sound.volume = 0.0
        @screech_sound.play
        @screech_playing = true
      end

      r = rpm_norm < 0.0 ? 0.0 : (rpm_norm > 1.0 ? 1.0 : rpm_norm)
      @engine_sound.pitch = 0.62 + r * 1.48
      target_eng_vol = 0.14 + r * 0.16 + (throttle ? 0.06 : 0.0)
      @engine_sound.volume = target_eng_vol

      skid = [drift_amount * 0.95, offroad_amount * 0.55].max * [speed_norm * 1.4, 1.0].min
      @screech_sound.pitch = 0.92 + speed_norm * 0.28 + offroad_amount * -0.25
      @screech_sound.volume = skid * 0.24
    end

    def stop_loops
      if @engine_playing && @engine_sound
        @engine_sound.stop
        @engine_playing = false
      end
      if @screech_playing && @screech_sound
        @screech_sound.stop
        @screech_playing = false
      end
    end

    def play_countdown(go: false)
      play_se(go ? @se_beep_high : @se_beep_low)
    end

    def play_shift
      play_se(@se_shift)
    end

    def play_nearmiss(combo = 1)
      return if @muted || @se_nearmiss.nil?

      steps = combo - 1
      steps = 0 if steps < 0
      steps = 6 if steps > 6
      @se_nearmiss.pitch = 1.0 + steps * 0.08
      @se_nearmiss.play
    end

    def play_time_warn(urgent: false)
      play_se(urgent ? @se_time_warn_high : @se_time_warn_low)
    end

    def play_boost
      play_se(@se_boost)
    end

    def play_crash
      play_se(@se_crash)
    end

    def play_bump
      play_se(@se_bump)
    end

    def play_extend
      play_se(@se_extend)
    end

    def play_goal
      play_se(@se_goal)
    end

    def play_select
      play_se(@se_select)
    end

    private

    def play_se(snd)
      return if @muted || snd.nil?

      snd.play
    end

    def ensure_bgm_loaded(idx)
      return if @muted || @bgm_cache[idx]

      track = BGM_TRACKS[idx]
      @bgm_cache[idx] = Zenoo::Synth.mml(track[:mml], patches: @bgm_patches, volume: 0.34, sample_rate: SAMPLE_RATE, bus: :bgm)
    end

    # 完全周期一致の 6気筒スポーツカー・ループPCM (0.4秒 = 17640サンプル, 基本周波数 75Hz = 30周期)
    def build_engine_loop
      n = (SAMPLE_RATE * 0.4).to_i
      samples = Array.new(n, 0.0)
      f0 = 75.0
      i = 0
      while i < n
        t = i.to_f / SAMPLE_RATE.to_f
        ph = TWO_PI * f0 * t
        s = Math.sin(ph) * 0.42 +
            Math.sin(ph * 2.0 + 0.4) * 0.28 +
            Math.sin(ph * 3.0 + 0.9) * 0.16 +
            Math.sin(ph * 4.0) * 0.08 +
            Math.sin(ph * 0.5) * 0.18
        # マイルドなソフトクリッピングで丸みあるサウンドに
        samples[i] = Math.tanh(s * 1.35) * 0.52
        i += 1
      end
      snd = Zenoo::Sound.from_pcm(samples, channels: 1, sample_rate: SAMPLE_RATE, bus: :se, max_polyphony: 1)
      snd.looping = true
      snd
    end

    # タイヤスキール・ループPCM (0.4秒シームレスクロスフェード)
    def build_screech_loop
      n = (SAMPLE_RATE * 0.4).to_i
      raw = Array.new(n, 0.0)
      rng = Random.new(8817)
      prev = 0.0
      i = 0
      while i < n
        t = i.to_f / SAMPLE_RATE.to_f
        nz = (rng.rand * 2.0 - 1.0)
        prev = prev * 0.72 + nz * 0.28
        res = Math.sin(TWO_PI * 980.0 * t) * 0.25 + Math.sin(TWO_PI * 1420.0 * t) * 0.18
        raw[i] = (prev * 0.65 + res * (0.4 + 0.6 * prev.abs)) * 0.45
        i += 1
      end
      # ループ端の滑らかクロスフェード
      fade_n = 1200
      samples = raw.dup
      k = 0
      while k < fade_n
        a = k.to_f / fade_n.to_f
        samples[k] = raw[k] * a + raw[n - fade_n + k] * (1.0 - a)
        k += 1
      end
      snd = Zenoo::Sound.from_pcm(samples, channels: 1, sample_rate: SAMPLE_RATE, bus: :se, max_polyphony: 1)
      snd.looping = true
      snd
    end

    def build_checkpoint_jingle
      mml = <<~MML
        FM0: t172 @sega_brass P-24 v14 q7 o5 l16 c e g >c8. <g16 >c4
        FM1: t172 @sega_brass P24  v12 q7 o4 l16 g >c e g8. e16 g4
        FM2: t172 @sega_bell  pC   v13 q7 o5 l16 e g >c e8. c16 e4
        FM3: t172 @sega_slap  pC   v14 q6 o2 l8  c g >c4
        PCM0: t172 @dr_crash  pC   v12 o4 l2     c
        PCM1: t172 @dr_snare  pC   v11 o4 l16    r4 r8 c16 c16 c4
      MML
      pcm, _ls, _le = Zenoo::Synth.render_mml_pcm(mml, patches: @bgm_patches, volume: 0.38, sample_rate: SAMPLE_RATE)
      Zenoo::Sound.from_pcm(pcm, channels: 2, sample_rate: SAMPLE_RATE, bus: :se, max_polyphony: 2)
    end

    def build_goal_fanfare
      mml = <<~MML
        FM0: t154 @sega_brass P-28 v15 q7 o5 l8 c8. c16 d e4 g4 >c2
        FM1: t154 @sega_brass P28  v13 q7 o4 l8 g8. g16 b >c4 e4 g2
        FM2: t154 @sega_lead  pC   v13 q8 o5 l8 e8. e16 g >c4 <b4 >c2
        FM3: t154 @sega_slap  pC   v14 q6 o2 l8 c8. c16 g c4 g4 >c2
        PCM0: t154 @dr_kick   pC   v15 o4 l8    c8. c16 r8 c4 r8 c2
        PCM1: t154 @dr_snare  pC   v13 o4 l8    r4 c16 c16 c4 c16 c16 c2
        PCM2: t154 @dr_crash  pC   v13 o4 l1    c4 r4 c2
      MML
      pcm, _ls, _le = Zenoo::Synth.render_mml_pcm(mml, patches: @bgm_patches, volume: 0.38, sample_rate: SAMPLE_RATE)
      Zenoo::Sound.from_pcm(pcm, channels: 2, sample_rate: SAMPLE_RATE, bus: :se, max_polyphony: 1)
    end
  end
end
