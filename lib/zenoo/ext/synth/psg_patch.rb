# frozen_string_literal: true

module Zenoo
  module Synth
    # ハードウェア制限なし拡張 PSG 音色パッチ (PSG ch 8..13 用)
    # 波形6種、デューティ比/PWM、ADSR+パンチ、ピッチスイープ/ビブラート、高速アルペジオ、1次LPF、連続パンに対応。
    class PSGPatch
      WAVE_MAP = {
        square:         0,
        triangle:       1,
        sawtooth:       2,
        sine:           3,
        noise:          4,
        periodic_noise: 5
      }.freeze

      def patch_type; :psg; end
      def name; @name; end
      def name=(v); @name = v.to_s; end
      def wave; @wave; end
      def duty; @duty; end
      def duty=(v); @duty = clamp_f(v, 0.05, 0.95); end
      def duty_sweep; @duty_sweep; end
      def duty_sweep=(v); @duty_sweep = v.to_f; end
      def pwm_depth; @pwm_depth; end
      def pwm_depth=(v); @pwm_depth = v.to_f; end
      def pwm_speed; @pwm_speed; end
      def pwm_speed=(v); @pwm_speed = clamp_min_f(v, 0.0); end
      def attack; @attack; end
      def attack=(v); @attack = clamp_min_f(v, 0.0); end
      def decay; @decay; end
      def decay=(v); @decay = clamp_min_f(v, 0.0); end
      def sustain; @sustain; end
      def sustain=(v); @sustain = clamp_f(v, 0.0, 1.0); end
      def release; @release; end
      def release=(v); @release = clamp_min_f(v, 0.0); end
      def punch; @punch; end
      def punch=(v); @punch = clamp_min_f(v, 0.0); end
      def pitch_sweep; @pitch_sweep; end
      def pitch_sweep=(v); @pitch_sweep = v.to_f; end
      def pitch_accel; @pitch_accel; end
      def pitch_accel=(v); @pitch_accel = v.to_f; end
      def vib_depth; @vib_depth; end
      def vib_depth=(v); @vib_depth = v.to_f; end
      def vib_speed; @vib_speed; end
      def vib_speed=(v); @vib_speed = clamp_min_f(v, 0.0); end
      def vib_delay; @vib_delay; end
      def vib_delay=(v); @vib_delay = clamp_min_f(v, 0.0); end
      def arp_notes; @arp_notes; end
      def arp_speed; @arp_speed; end
      def arp_speed=(v); @arp_speed = clamp_min_f(v, 0.0); end
      def lpf_cutoff; @lpf_cutoff; end
      def lpf_cutoff=(v); @lpf_cutoff = clamp_f(v, 100.0, 20000.0); end
      def pan; @pan; end
      def pan=(v); @pan = clamp_f(v, -1.0, 1.0); end
      def volume; @volume; end
      def volume=(v); @volume = clamp_min_f(v, 0.0); end

      def wave=(v)
        sym = v.to_sym
        unless WAVE_MAP.key?(sym)
          raise ArgumentError, "Unknown PSG wave: #{v.inspect} (expected :square, :triangle, :sawtooth, :sine, :noise, or :periodic_noise)"
        end
        @wave = sym
      end

      def arp_notes=(arr)
        if arr.nil?
          @arp_notes = []
          return
        end
        unless arr.is_a?(Array)
          raise ArgumentError, "arp_notes must be an Array of semitone offsets"
        end
        lim = arr.length < 8 ? arr.length : 8
        out = Array.new(lim)
        i = 0
        while i < lim
          out[i] = arr[i].to_i
          i += 1
        end
        @arp_notes = out
      end

      def initialize(
        name: "PSG Init",
        wave: :square,
        duty: 0.5,
        duty_sweep: 0.0,
        pwm_depth: 0.0,
        pwm_speed: 4.0,
        attack: 0.002,
        decay: 0.12,
        sustain: 0.7,
        release: 0.06,
        punch: 0.0,
        pitch_sweep: 0.0,
        pitch_accel: 0.0,
        vib_depth: 0.0,
        vib_speed: 6.0,
        vib_delay: 0.0,
        arp_notes: nil,
        arp_speed: 15.0,
        lpf_cutoff: 20000.0,
        pan: 0.0,
        volume: 1.0
      )
        @name        = name.to_s
        self.wave    = wave
        @duty        = clamp_f(duty, 0.05, 0.95)
        @duty_sweep  = duty_sweep.to_f
        @pwm_depth   = pwm_depth.to_f
        @pwm_speed   = clamp_min_f(pwm_speed, 0.0)
        @attack      = clamp_min_f(attack, 0.0)
        @decay       = clamp_min_f(decay, 0.0)
        @sustain     = clamp_f(sustain, 0.0, 1.0)
        @release     = clamp_min_f(release, 0.0)
        @punch       = clamp_min_f(punch, 0.0)
        @pitch_sweep = pitch_sweep.to_f
        @pitch_accel = pitch_accel.to_f
        @vib_depth   = vib_depth.to_f
        @vib_speed   = clamp_min_f(vib_speed, 0.0)
        @vib_delay   = clamp_min_f(vib_delay, 0.0)
        self.arp_notes = arp_notes
        @arp_speed   = clamp_min_f(arp_speed, 0.0)
        @lpf_cutoff  = clamp_f(lpf_cutoff, 100.0, 20000.0)
        @pan         = clamp_f(pan, -1.0, 1.0)
        @volume      = clamp_min_f(volume, 0.0)
      end

      # 音色のディープコピーを返す
      def clone_patch
        PSGPatch.new(
          name: @name,
          wave: @wave,
          duty: @duty,
          duty_sweep: @duty_sweep,
          pwm_depth: @pwm_depth,
          pwm_speed: @pwm_speed,
          attack: @attack,
          decay: @decay,
          sustain: @sustain,
          release: @release,
          punch: @punch,
          pitch_sweep: @pitch_sweep,
          pitch_accel: @pitch_accel,
          vib_depth: @vib_depth,
          vib_speed: @vib_speed,
          vib_delay: @vib_delay,
          arp_notes: @arp_notes.dup,
          arp_speed: @arp_speed,
          lpf_cutoff: @lpf_cutoff,
          pan: @pan,
          volume: @volume
        )
      end

      # Hash へ変換する
      def to_h
        {
          name: @name,
          wave: @wave,
          duty: @duty,
          duty_sweep: @duty_sweep,
          pwm_depth: @pwm_depth,
          pwm_speed: @pwm_speed,
          attack: @attack,
          decay: @decay,
          sustain: @sustain,
          release: @release,
          punch: @punch,
          pitch_sweep: @pitch_sweep,
          pitch_accel: @pitch_accel,
          vib_depth: @vib_depth,
          vib_speed: @vib_speed,
          vib_delay: @vib_delay,
          arp_notes: @arp_notes.dup,
          arp_speed: @arp_speed,
          lpf_cutoff: @lpf_cutoff,
          pan: @pan,
          volume: @volume
        }
      end

      # 内部用: C 側 Native::Synth へこのパッチを登録しパッチ ID を返す
      # @api private
      def __register_to(native_synth)
        wave_id = WAVE_MAP[@wave]
        native_synth.register_psg_patch(
          wave_id, @duty, @duty_sweep, @pwm_depth, @pwm_speed, @lpf_cutoff, @pan, @volume,
          @attack, @decay, @sustain, @release, @punch,
          @pitch_sweep, @pitch_accel, @vib_depth, @vib_speed, @vib_delay, @arp_speed, @arp_notes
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
