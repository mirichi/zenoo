// ==========================================
// Zenoo 統合シンセサイザ C ヘッダ (ext/zenoo_synth/zenoo_synth.h)
// ==========================================
#ifndef ZENOO_SYNTH_H
#define ZENOO_SYNTH_H

#include "zenoo_audio_host.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ZenSynthPcm ZenSynthPcm;
typedef struct ZenSynth ZenSynth;

// ホスト API 注入 (CRuby 別 .so ロード時に Init_zenoo_synth から呼び出す)
void zen_synth_set_host_api(const ZenAudioHostApi* api);

// PCM バッファ管理 (参照カウント付き)
ZenSynthPcm* zen_synth_pcm_create_memory(const float* frames, int frame_count, int channels, int sample_rate);
ZenSynthPcm* zen_ffi_synth_pcm_create_memory(const void* pcm_data, int frame_count, int channels, int sample_rate);
ZenSynthPcm* zen_synth_pcm_load_file(const char* filepath);
void         zen_synth_pcm_retain(ZenSynthPcm* pcm);
void         zen_synth_pcm_release(ZenSynthPcm* pcm);
int          zen_synth_pcm_frame_count(const ZenSynthPcm* pcm);
int          zen_synth_pcm_channels(const ZenSynthPcm* pcm);
int          zen_synth_pcm_sample_rate(const ZenSynthPcm* pcm);
int          zen_synth_pcm_has_loop(const ZenSynthPcm* pcm);
int          zen_synth_pcm_loop_start(const ZenSynthPcm* pcm);
int          zen_synth_pcm_loop_end(const ZenSynthPcm* pcm);

// ライフサイクル & 再生制御
ZenSynth* zen_synth_create(int sample_rate, double clock_hz);
void      zen_synth_destroy(ZenSynth* synth);
void      zen_synth_reset(ZenSynth* synth);
void      zen_synth_play(ZenSynth* synth);
void      zen_synth_stop(ZenSynth* synth);
void      zen_synth_pause(ZenSynth* synth);
void      zen_synth_resume(ZenSynth* synth);
int       zen_synth_is_playing(const ZenSynth* synth);
void      zen_synth_set_volume(ZenSynth* synth, float volume);
float     zen_synth_get_volume(const ZenSynth* synth);
void      zen_synth_set_gain(ZenSynth* synth, float gain);
void      zen_synth_set_looping(ZenSynth* synth, int looping);
int       zen_synth_is_looping(const ZenSynth* synth);
void      zen_synth_seek(ZenSynth* synth, double seconds);
double    zen_synth_get_time(const ZenSynth* synth);
double    zen_synth_get_duration(const ZenSynth* synth);
int       zen_synth_get_sample_rate(const ZenSynth* synth);

// 動的コントロール
void   zen_synth_set_tempo_scale(ZenSynth* synth, double scale);
double zen_synth_get_tempo_scale(const ZenSynth* synth);
void   zen_synth_set_transpose(ZenSynth* synth, int semitones);
int    zen_synth_get_transpose(const ZenSynth* synth);
void   zen_synth_set_track_mute(ZenSynth* synth, int ch, int muted);
int    zen_synth_get_track_mute(const ZenSynth* synth, int ch);
void   zen_synth_set_track_volume(ZenSynth* synth, int ch, float volume);
float  zen_synth_get_track_volume(const ZenSynth* synth, int ch);

// パッチステージング & 登録
void zen_synth_clear_patches(ZenSynth* synth);
void zen_synth_stage_fm_header(int alg, int fb, int pan_rl, int pms, int ams, int lfo_freq, int lfo_wave, int pmd, int amd, int noise_en, int noise_freq);
void zen_synth_stage_fm_op(int op_idx, int ar, int d1r, int d2r, int rr, int d1l, int tl, int ks, int mul, int dt1, int dt2, int ams_en);
int  zen_synth_register_fm_patch(ZenSynth* synth);
void zen_synth_stage_psg_wave(int wave, float duty, float duty_sweep, float pwm_depth, float pwm_speed, float lpf_cutoff, float pan, float volume);
void zen_synth_stage_psg_env(float attack, float decay, float sustain, float release, float punch);
void zen_synth_stage_psg_mod(float pitch_sweep, float pitch_accel, float vib_depth, float vib_speed, float vib_delay, float arp_speed);
void zen_synth_stage_psg_arp(int count, int n0, int n1, int n2, int n3, int n4, int n5, int n6, int n7);
int  zen_synth_register_psg_patch(ZenSynth* synth);
int  zen_synth_register_pcm_patch(ZenSynth* synth, ZenSynthPcm* pcm, float base_note, int pitch_track, int loop, int loop_start, int loop_end, float attack, float release, int one_shot, float pan, float volume);

// シーケンサ登録
void zen_synth_seq_clear(ZenSynth* synth);
void zen_synth_seq_add_patch_event(ZenSynth* synth, double time, int ch, int patch_id, float velocity, int apply_global);
void zen_synth_seq_add_note_on(ZenSynth* synth, double time, int ch, float midi_note, float velocity, float detune_cents, int slot_mask);
void zen_synth_seq_add_note_off(ZenSynth* synth, double time, int ch);
void zen_synth_seq_add_pitch(ZenSynth* synth, double time, int ch, float midi_note, float detune_cents);
void zen_synth_seq_add_pan(ZenSynth* synth, double time, int ch, float pan, int mute);
void zen_synth_seq_add_fm_reg(ZenSynth* synth, double time, int addr, int data);
void zen_synth_seq_finalize(ZenSynth* synth, double duration, int has_loop, double loop_start, double loop_end);

// リアルタイム直接演奏
void zen_synth_set_channel_patch(ZenSynth* synth, int ch, int patch_id, float velocity, int apply_global);
void zen_synth_note_on(ZenSynth* synth, int ch, float midi_note, float velocity, float detune_cents, int slot_mask);
void zen_synth_note_off(ZenSynth* synth, int ch);
void zen_synth_set_channel_pitch(ZenSynth* synth, int ch, float midi_note, float detune_cents);
void zen_synth_set_channel_pan(ZenSynth* synth, int ch, float pan, int mute);
void zen_synth_write_fm_reg(ZenSynth* synth, int addr, int data);
void zen_synth_all_notes_off(ZenSynth* synth);

// スコープ & オフライン高速合成
int       zen_synth_scope_size(void);
float     zen_synth_scope_sample(const ZenSynth* synth, int index);
ZenSound* zen_synth_render_to_sound(ZenSynth* synth, int frames, float gain);
int       zen_synth_render_offline(ZenSynth* synth, int frames, float gain);
int       zen_synth_offline_sample_count(const ZenSynth* synth);
float     zen_synth_offline_sample(const ZenSynth* synth, int index);

#ifdef __cplusplus
}
#endif

#endif // ZENOO_SYNTH_H
