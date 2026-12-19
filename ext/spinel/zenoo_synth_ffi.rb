# frozen_string_literal: true

# Spinel AOT FFI バインディング宣言 (統合シンセサイザ拡張)
# 兼 CRuby C 拡張 (tools/generate_cruby_ext.rb -> ext/zenoo_synth/zenoo_synth_ext.c) 生成用マスター宣言ファイル

module Zenoo
  module SynthNative
    module C
      ffi_lib ""

      # ==========================================
      # Integrated Synthesizer (FM 8ch + PSG 6ch + PCM 4ch)
      # ==========================================
      ffi_func :zen_ffi_synth_pcm_create_memory, [:binstr, :int, :int, :int], :ptr
      ffi_func :zen_synth_pcm_load_file, [:str], :ptr
      ffi_func :zen_synth_pcm_release, [:ptr], :void
      ffi_func :zen_synth_pcm_frame_count, [:ptr], :int
      ffi_func :zen_synth_pcm_channels, [:ptr], :int
      ffi_func :zen_synth_pcm_sample_rate, [:ptr], :int
      ffi_func :zen_synth_pcm_has_loop, [:ptr], :int
      ffi_func :zen_synth_pcm_loop_start, [:ptr], :int
      ffi_func :zen_synth_pcm_loop_end, [:ptr], :int

      ffi_func :zen_synth_create, [:int, :double], :ptr
      ffi_func :zen_synth_destroy, [:ptr], :void
      ffi_func :zen_synth_reset, [:ptr], :void
      ffi_func :zen_synth_play, [:ptr], :void
      ffi_func :zen_synth_stop, [:ptr], :void
      ffi_func :zen_synth_pause, [:ptr], :void
      ffi_func :zen_synth_resume, [:ptr], :void
      ffi_func :zen_synth_is_playing, [:ptr], :int
      ffi_func :zen_synth_set_volume, [:ptr, :float], :void
      ffi_func :zen_synth_get_volume, [:ptr], :float
      ffi_func :zen_synth_set_gain, [:ptr, :float], :void
      ffi_func :zen_synth_set_looping, [:ptr, :int], :void
      ffi_func :zen_synth_is_looping, [:ptr], :int
      ffi_func :zen_synth_seek, [:ptr, :double], :void
      ffi_func :zen_synth_get_time, [:ptr], :double
      ffi_func :zen_synth_get_duration, [:ptr], :double
      ffi_func :zen_synth_get_sample_rate, [:ptr], :int

      ffi_func :zen_synth_set_tempo_scale, [:ptr, :double], :void
      ffi_func :zen_synth_get_tempo_scale, [:ptr], :double
      ffi_func :zen_synth_set_transpose, [:ptr, :int], :void
      ffi_func :zen_synth_get_transpose, [:ptr], :int
      ffi_func :zen_synth_set_track_mute, [:ptr, :int, :int], :void
      ffi_func :zen_synth_get_track_mute, [:ptr, :int], :int
      ffi_func :zen_synth_set_track_volume, [:ptr, :int, :float], :void
      ffi_func :zen_synth_get_track_volume, [:ptr, :int], :float

      ffi_func :zen_synth_clear_patches, [:ptr], :void
      ffi_func :zen_synth_stage_fm_header, [:int, :int, :int, :int, :int, :int, :int, :int, :int, :int, :int], :void
      ffi_func :zen_synth_stage_fm_op, [:int, :int, :int, :int, :int, :int, :int, :int, :int, :int, :int, :int], :void
      ffi_func :zen_synth_register_fm_patch, [:ptr], :int
      ffi_func :zen_synth_stage_psg_wave, [:int, :float, :float, :float, :float, :float, :float, :float], :void
      ffi_func :zen_synth_stage_psg_env, [:float, :float, :float, :float, :float], :void
      ffi_func :zen_synth_stage_psg_mod, [:float, :float, :float, :float, :float, :float], :void
      ffi_func :zen_synth_stage_psg_arp, [:int, :int, :int, :int, :int, :int, :int, :int, :int], :void
      ffi_func :zen_synth_register_psg_patch, [:ptr], :int
      ffi_func :zen_synth_register_pcm_patch, [:ptr, :ptr, :float, :int, :int, :int, :int, :float, :float, :int, :float, :float], :int

      ffi_func :zen_synth_seq_clear, [:ptr], :void
      ffi_func :zen_synth_seq_add_patch_event, [:ptr, :double, :int, :int, :float, :int], :void
      ffi_func :zen_synth_seq_add_note_on, [:ptr, :double, :int, :float, :float, :float, :int], :void
      ffi_func :zen_synth_seq_add_note_off, [:ptr, :double, :int], :void
      ffi_func :zen_synth_seq_add_pitch, [:ptr, :double, :int, :float, :float], :void
      ffi_func :zen_synth_seq_add_pan, [:ptr, :double, :int, :float, :int], :void
      ffi_func :zen_synth_seq_add_fm_reg, [:ptr, :double, :int, :int], :void
      ffi_func :zen_synth_seq_finalize, [:ptr, :double, :int, :double, :double], :void

      ffi_func :zen_synth_set_channel_patch, [:ptr, :int, :int, :float, :int], :void
      ffi_func :zen_synth_note_on, [:ptr, :int, :float, :float, :float, :int], :void
      ffi_func :zen_synth_note_off, [:ptr, :int], :void
      ffi_func :zen_synth_set_channel_pitch, [:ptr, :int, :float, :float], :void
      ffi_func :zen_synth_set_channel_pan, [:ptr, :int, :float, :int], :void
      ffi_func :zen_synth_write_fm_reg, [:ptr, :int, :int], :void
      ffi_func :zen_synth_all_notes_off, [:ptr], :void

      ffi_func :zen_synth_scope_size, [], :int
      ffi_func :zen_synth_scope_sample, [:ptr, :int], :float
      ffi_func :zen_synth_render_to_sound, [:ptr, :int, :float], :ptr
      ffi_func :zen_synth_render_offline, [:ptr, :int, :float], :int
      ffi_func :zen_synth_offline_sample_count, [:ptr], :int
      ffi_func :zen_synth_offline_sample, [:ptr, :int], :float
    end
  end
end
