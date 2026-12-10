# frozen_string_literal: true

module Zenoo
  module Synth
    # 同期 PCM サンプラー音色パッチ (PCM ch 14..17 用)
    # 音声ファイル (WAV / OGG / MP3 / FLAC)、生 PCM 配列、または SoundEffect.synthesize_pcm の波形を
    # そのままシンセサイザの 1 チャンネルへ登録し、シーケンサとサンプル精度で同期再生する。
    class PCMPatch
      def patch_type; :pcm; end
      def name; @name; end
      def name=(v); @name = v.to_s; end
      def base_note; @base_note; end
      def base_note=(v); @base_note = v; end
      def pitch_track; @pitch_track; end
      def pitch_track=(v); @pitch_track = !!v; end
      def loop; @loop; end
      def loop=(v); @loop = !!v; end
      def loop_start; @loop_start; end
      def loop_start=(v); @loop_start = v.to_i; end
      def loop_end; @loop_end; end
      def loop_end=(v); @loop_end = v.to_i; end
      def attack; @attack; end
      def attack=(v); @attack = clamp_min_f(v, 0.0); end
      def release; @release; end
      def release=(v); @release = clamp_min_f(v, 0.0); end
      def one_shot; @one_shot; end
      def one_shot=(v); @one_shot = !!v; end
      def pan; @pan; end
      def pan=(v); @pan = clamp_f(v, -1.0, 1.0); end
      def volume; @volume; end
      def volume=(v); @volume = clamp_min_f(v, 0.0); end
      def native_pcm; @native_pcm; end

      def initialize(
        native_pcm,
        name: "PCM",
        base_note: :c4,
        pitch_track: false,
        loop: false,
        loop_start: 0,
        loop_end: 0,
        attack: 0.0,
        release: 0.02,
        one_shot: nil,
        pan: 0.0,
        volume: 1.0
      )
        @native_pcm  = native_pcm
        @name        = name.to_s
        @base_note   = base_note
        @pitch_track = !!pitch_track
        @loop        = !!loop
        @loop_start  = loop_start.to_i
        @loop_end    = loop_end.to_i
        @attack      = clamp_min_f(attack, 0.0)
        @release     = clamp_min_f(release, 0.0)
        @one_shot    = one_shot.nil? ? (!@loop && !@pitch_track) : !!one_shot
        @pan         = clamp_f(pan, -1.0, 1.0)
        @volume      = clamp_min_f(volume, 0.0)
      end

      class << self
        # 音声ファイル（WAV / OGG / MP3 / FLAC）を読み込んで PCMPatch を生成する
        # OGG の LOOPSTART / LOOPLENGTH / LOOPEND コメントも自動検出する。
        def load(
          path,
          name: nil,
          base_note: :c4,
          pitch_track: false,
          loop: nil,
          loop_start: nil,
          loop_end: nil,
          attack: 0.0,
          release: 0.02,
          one_shot: nil,
          pan: 0.0,
          volume: 1.0
        )
          npcm = Native::SynthPcm.load_file(path.to_s)
          has_file_loop = npcm.has_loop?
          eff_loop = loop.nil? ? has_file_loop : !!loop
          eff_ls = loop_start.nil? ? (has_file_loop ? npcm.loop_start : 0) : loop_start.to_i
          eff_le = loop_end.nil? ? (has_file_loop ? npcm.loop_end : 0) : loop_end.to_i
          eff_name = name.nil? ? File.basename(path.to_s) : name.to_s

          new(
            npcm,
            name: eff_name,
            base_note: base_note,
            pitch_track: pitch_track,
            loop: eff_loop,
            loop_start: eff_ls,
            loop_end: eff_le,
            attack: attack,
            release: release,
            one_shot: one_shot,
            pan: pan,
            volume: volume
          )
        end

        # PCM サンプル配列またはパック済みバイナリから PCMPatch を生成する
        def from_pcm(
          samples,
          channels: 1,
          sample_rate: 44100,
          name: "PCM",
          base_note: :c4,
          pitch_track: false,
          loop: false,
          loop_start: 0,
          loop_end: 0,
          attack: 0.0,
          release: 0.02,
          one_shot: nil,
          pan: 0.0,
          volume: 1.0
        )
          npcm = Native::SynthPcm.from_memory(samples, channels, sample_rate)
          new(
            npcm,
            name: name,
            base_note: base_note,
            pitch_track: pitch_track,
            loop: loop,
            loop_start: loop_start,
            loop_end: loop_end,
            attack: attack,
            release: release,
            one_shot: one_shot,
            pan: pan,
            volume: volume
          )
        end

        # SoundEffect.synthesize_pcm と同じパラメータで効果音波形を生成し PCMPatch 化する
        def from_sound_effect(
          name: "SFX",
          base_note: :c4,
          pitch_track: false,
          loop: false,
          loop_start: 0,
          loop_end: 0,
          attack: 0.0,
          release: 0.02,
          one_shot: true,
          pan: 0.0,
          volume: 1.0,
          wave: :square,
          freq: 440.0,
          min_freq: 20.0,
          slide: 0.0,
          slide_accel: 0.0,
          duty: 0.5,
          duty_sweep: 0.0,
          vib_depth: 0.0,
          vib_speed: 10.0,
          sfx_attack: 0.005,
          sustain: 0.1,
          punch: 0.0,
          decay: 0.15,
          arp_mod: 1.0,
          arp_time: 0.0,
          lpf_cutoff: 20000.0,
          sfx_volume: 0.8,
          sample_rate: 44100
        )
          pcm = SoundEffect.synthesize_pcm(
            wave: wave,
            freq: freq,
            min_freq: min_freq,
            slide: slide,
            slide_accel: slide_accel,
            duty: duty,
            duty_sweep: duty_sweep,
            vib_depth: vib_depth,
            vib_speed: vib_speed,
            attack: sfx_attack,
            sustain: sustain,
            punch: punch,
            decay: decay,
            arp_mod: arp_mod,
            arp_time: arp_time,
            lpf_cutoff: lpf_cutoff,
            volume: sfx_volume,
            sample_rate: sample_rate
          )
          from_pcm(
            pcm,
            channels: 1,
            sample_rate: sample_rate,
            name: name,
            base_note: base_note,
            pitch_track: pitch_track,
            loop: loop,
            loop_start: loop_start,
            loop_end: loop_end,
            attack: attack,
            release: release,
            one_shot: one_shot,
            pan: pan,
            volume: volume
          )
        end
      end

      def frame_count
        @native_pcm.frame_count
      end

      def channels
        @native_pcm.channels
      end

      def sample_rate
        @native_pcm.sample_rate
      end

      def length
        sr = @native_pcm.sample_rate
        sr > 0 ? (@native_pcm.frame_count.to_f / sr.to_f) : 0.0
      end

      def clone_patch
        PCMPatch.new(
          @native_pcm,
          name: @name,
          base_note: @base_note,
          pitch_track: @pitch_track,
          loop: @loop,
          loop_start: @loop_start,
          loop_end: @loop_end,
          attack: @attack,
          release: @release,
          one_shot: @one_shot,
          pan: @pan,
          volume: @volume
        )
      end

      # 内部用: C 側 Native::Synth へこのパッチを登録しパッチ ID を返す
      # @api private
      def __register_to(native_synth)
        base_midi = Synth.note_to_midi(@base_note)
        native_synth.register_pcm_patch(
          @native_pcm,
          base_midi,
          @pitch_track,
          @loop,
          @loop_start,
          @loop_end,
          @attack,
          @release,
          @one_shot,
          @pan,
          @volume
        )
      end

      private

      def clamp_f(v, lo, hi)
        fv = v.to_f
        return lo if fv < lo
        return hi if fv > hi
        fv
      end

      def clamp_min_f(v, lo)
        fv = v.to_f
        fv < lo ? lo : fv
      end
    end
  end
end
