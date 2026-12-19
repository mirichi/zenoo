# frozen_string_literal: true

# ====================================================
# 統合シンセサイザ拡張 ネイティブバインダのロード
# ====================================================
if RUBY_ENGINE == "spinel"
  require_relative '../../../../ext/spinel/zenoo_synth_ffi'
else
  send(:require_relative, '../../../../ext/zenoo_synth/zenoo_synth')
end

module Zenoo
  module SynthNative
    # @api private
    def self.make_synth_finalizer(box)
      proc do
        p = box[0]
        if p
          box[0] = nil
          C.zen_synth_destroy(p)
        end
      end
    end

    # @api private
    def self.make_pcm_finalizer(box)
      proc do
        p = box[0]
        if p
          box[0] = nil
          C.zen_synth_pcm_release(p)
        end
      end
    end
  end

  module Native
    # ==========================================
    # Native::SynthPcm & Native::Synth
    # ==========================================
    class SynthPcm
      def __ptr
        @ptr
      end

      def initialize(ptr)
        raise RuntimeError, "Failed to create SynthPcm" unless ptr
        @ptr = ptr
        @box = [ptr]
        ObjectSpace.define_finalizer(self, SynthNative.make_pcm_finalizer(@box))
      end

      def self.load_file(path)
        p_str = path.to_s
        ptr = SynthNative::C.zen_synth_pcm_load_file(p_str)
        raise RuntimeError, "Failed to load synth PCM file: #{p_str}" unless ptr
        new(ptr)
      end

      def self.from_memory(samples_or_binary, channels, sample_rate)
        ch = channels.to_i
        sr = sample_rate.to_i
        raise ArgumentError, "Invalid channels or sample_rate" if ch <= 0 || ch > 2 || sr <= 0

        str = samples_or_binary.is_a?(Array) ? samples_or_binary.pack("e*") : samples_or_binary.to_s
        frame_count = str.bytesize / (4 * ch)
        raise ArgumentError, "Empty PCM samples data" if frame_count <= 0

        ptr = SynthNative::C.zen_ffi_synth_pcm_create_memory(str, frame_count, ch, sr)
        raise RuntimeError, "Failed to create SynthPcm from memory" unless ptr
        new(ptr)
      end

      def frame_count
        SynthNative::C.zen_synth_pcm_frame_count(@ptr)
      end

      def channels
        SynthNative::C.zen_synth_pcm_channels(@ptr)
      end

      def sample_rate
        SynthNative::C.zen_synth_pcm_sample_rate(@ptr)
      end

      def has_loop?
        SynthNative::C.zen_synth_pcm_has_loop(@ptr) != 0
      end

      def loop_start
        SynthNative::C.zen_synth_pcm_loop_start(@ptr)
      end

      def loop_end
        SynthNative::C.zen_synth_pcm_loop_end(@ptr)
      end
    end

    class Synth
      def __ptr
        @ptr
      end

      def initialize(sample_rate = 44100, clock_hz = 3_579_545.0)
        ptr = SynthNative::C.zen_synth_create(sample_rate.to_i, clock_hz.to_f)
        raise RuntimeError, "Failed to create Synth engine" unless ptr
        @ptr = ptr
        @box = [ptr]
        ObjectSpace.define_finalizer(self, SynthNative.make_synth_finalizer(@box))
      end

      def reset
        SynthNative::C.zen_synth_reset(@ptr)
        nil
      end

      def play
        SynthNative::C.zen_synth_play(@ptr)
        nil
      end

      def stop
        SynthNative::C.zen_synth_stop(@ptr)
        nil
      end

      def pause
        SynthNative::C.zen_synth_pause(@ptr)
        nil
      end

      def resume
        SynthNative::C.zen_synth_resume(@ptr)
        nil
      end

      def playing?
        SynthNative::C.zen_synth_is_playing(@ptr) != 0
      end

      def volume=(vol)
        SynthNative::C.zen_synth_set_volume(@ptr, vol.to_f)
      end

      def volume
        SynthNative::C.zen_synth_get_volume(@ptr)
      end

      def gain=(g)
        SynthNative::C.zen_synth_set_gain(@ptr, g.to_f)
      end

      def looping=(flag)
        SynthNative::C.zen_synth_set_looping(@ptr, flag ? 1 : 0)
      end

      def looping?
        SynthNative::C.zen_synth_is_looping(@ptr) != 0
      end

      def seek(seconds)
        SynthNative::C.zen_synth_seek(@ptr, seconds.to_f)
        nil
      end

      def time
        SynthNative::C.zen_synth_get_time(@ptr)
      end

      def duration
        SynthNative::C.zen_synth_get_duration(@ptr)
      end

      def sample_rate
        SynthNative::C.zen_synth_get_sample_rate(@ptr)
      end

      def tempo_scale=(scale)
        SynthNative::C.zen_synth_set_tempo_scale(@ptr, scale.to_f)
      end

      def tempo_scale
        SynthNative::C.zen_synth_get_tempo_scale(@ptr)
      end

      def transpose=(semi)
        SynthNative::C.zen_synth_set_transpose(@ptr, semi.to_i)
      end

      def transpose
        SynthNative::C.zen_synth_get_transpose(@ptr)
      end

      def set_track_mute(ch, muted)
        SynthNative::C.zen_synth_set_track_mute(@ptr, ch.to_i, muted ? 1 : 0)
        nil
      end

      def track_muted?(ch)
        SynthNative::C.zen_synth_get_track_mute(@ptr, ch.to_i) != 0
      end

      def set_track_volume(ch, vol)
        SynthNative::C.zen_synth_set_track_volume(@ptr, ch.to_i, vol.to_f)
        nil
      end

      def track_volume(ch)
        SynthNative::C.zen_synth_get_track_volume(@ptr, ch.to_i)
      end

      def clear_patches
        SynthNative::C.zen_synth_clear_patches(@ptr)
        nil
      end

      def register_fm_patch(alg, fb, pan_rl, pms, ams, lfo_freq, lfo_wave, pmd, amd, noise_en, noise_freq, ops)
        SynthNative::C.zen_synth_stage_fm_header(alg, fb, pan_rl, pms, ams, lfo_freq, lfo_wave, pmd, amd, noise_en ? 1 : 0, noise_freq)
        i = 0
        while i < 4
          o = ops[i]
          SynthNative::C.zen_synth_stage_fm_op(i, o.ar, o.d1r, o.d2r, o.rr, o.d1l, o.tl, o.ks, o.mul, o.dt1, o.dt2, o.ams_en)
          i += 1
        end
        SynthNative::C.zen_synth_register_fm_patch(@ptr)
      end

      def register_psg_patch(wave, duty, duty_sweep, pwm_depth, pwm_speed, lpf_cutoff, pan, volume,
                             attack, decay, sustain, release, punch,
                             pitch_sweep, pitch_accel, vib_depth, vib_speed, vib_delay, arp_speed, arp_notes)
        SynthNative::C.zen_synth_stage_psg_wave(wave, duty, duty_sweep, pwm_depth, pwm_speed, lpf_cutoff, pan, volume)
        SynthNative::C.zen_synth_stage_psg_env(attack, decay, sustain, release, punch)
        SynthNative::C.zen_synth_stage_psg_mod(pitch_sweep, pitch_accel, vib_depth, vib_speed, vib_delay, arp_speed)
        cnt = arp_notes.length
        cnt = 8 if cnt > 8
        SynthNative::C.zen_synth_stage_psg_arp(
          cnt,
          arp_notes[0] || 0, arp_notes[1] || 0, arp_notes[2] || 0, arp_notes[3] || 0,
          arp_notes[4] || 0, arp_notes[5] || 0, arp_notes[6] || 0, arp_notes[7] || 0
        )
        SynthNative::C.zen_synth_register_psg_patch(@ptr)
      end

      def register_pcm_patch(native_pcm, base_note, pitch_track, loop_flag, loop_start, loop_end, attack, release, one_shot, pan, volume)
        SynthNative::C.zen_synth_register_pcm_patch(
          @ptr,
          native_pcm.__ptr,
          base_note.to_f,
          pitch_track ? 1 : 0,
          loop_flag ? 1 : 0,
          loop_start.to_i,
          loop_end.to_i,
          attack.to_f,
          release.to_f,
          one_shot ? 1 : 0,
          pan.to_f,
          volume.to_f
        )
      end

      def seq_clear
        SynthNative::C.zen_synth_seq_clear(@ptr)
        nil
      end

      def seq_add_patch(time, ch, patch_id, velocity, apply_global)
        SynthNative::C.zen_synth_seq_add_patch_event(@ptr, time.to_f, ch.to_i, patch_id.to_i, velocity.to_f, apply_global ? 1 : 0)
        nil
      end

      def seq_add_note_on(time, ch, midi_note, velocity, detune_cents, slot_mask)
        SynthNative::C.zen_synth_seq_add_note_on(@ptr, time.to_f, ch.to_i, midi_note.to_f, velocity.to_f, detune_cents.to_f, slot_mask.to_i)
        nil
      end

      def seq_add_note_off(time, ch)
        SynthNative::C.zen_synth_seq_add_note_off(@ptr, time.to_f, ch.to_i)
        nil
      end

      def seq_add_pitch(time, ch, midi_note, detune_cents)
        SynthNative::C.zen_synth_seq_add_pitch(@ptr, time.to_f, ch.to_i, midi_note.to_f, detune_cents.to_f)
        nil
      end

      def seq_add_pan(time, ch, pan, mute)
        SynthNative::C.zen_synth_seq_add_pan(@ptr, time.to_f, ch.to_i, pan.to_f, mute ? 1 : 0)
        nil
      end

      def seq_add_fm_reg(time, addr, data)
        SynthNative::C.zen_synth_seq_add_fm_reg(@ptr, time.to_f, addr.to_i, data.to_i)
        nil
      end

      def seq_finalize(duration, has_loop, loop_start, loop_end)
        SynthNative::C.zen_synth_seq_finalize(@ptr, duration.to_f, has_loop ? 1 : 0, loop_start.to_f, loop_end.to_f)
        nil
      end

      def set_channel_patch(ch, patch_id, velocity, apply_global)
        SynthNative::C.zen_synth_set_channel_patch(@ptr, ch.to_i, patch_id.to_i, velocity.to_f, apply_global ? 1 : 0)
        nil
      end

      def note_on(ch, midi_note, velocity, detune_cents, slot_mask)
        SynthNative::C.zen_synth_note_on(@ptr, ch.to_i, midi_note.to_f, velocity.to_f, detune_cents.to_f, slot_mask.to_i)
        nil
      end

      def note_off(ch)
        SynthNative::C.zen_synth_note_off(@ptr, ch.to_i)
        nil
      end

      def set_channel_pitch(ch, midi_note, detune_cents)
        SynthNative::C.zen_synth_set_channel_pitch(@ptr, ch.to_i, midi_note.to_f, detune_cents.to_f)
        nil
      end

      def set_channel_pan(ch, pan, mute)
        SynthNative::C.zen_synth_set_channel_pan(@ptr, ch.to_i, pan.to_f, mute ? 1 : 0)
        nil
      end

      def write_fm_reg(addr, data)
        SynthNative::C.zen_synth_write_fm_reg(@ptr, addr.to_i, data.to_i)
        nil
      end

      def all_notes_off
        SynthNative::C.zen_synth_all_notes_off(@ptr)
        nil
      end

      def scope_samples
        n = SynthNative::C.zen_synth_scope_size
        out = Array.new(n, 0.0)
        i = 0
        while i < n
          out[i] = SynthNative::C.zen_synth_scope_sample(@ptr, i)
          i += 1
        end
        out
      end

      def render_to_sound(frames, gain)
        ptr = SynthNative::C.zen_synth_render_to_sound(@ptr, frames.to_i, gain.to_f)
        raise RuntimeError, "Failed to render synth to Sound" unless ptr
        Native::Sound.new(RAW_PTR, ptr)
      end

      def render_offline_pcm(frames, gain)
        cnt = SynthNative::C.zen_synth_render_offline(@ptr, frames.to_i, gain.to_f)
        out = Array.new(cnt, 0.0)
        i = 0
        while i < cnt
          out[i] = SynthNative::C.zen_synth_offline_sample(@ptr, i)
          i += 1
        end
        out
      end
    end
  end
end
