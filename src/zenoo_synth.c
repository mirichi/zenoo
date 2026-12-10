/*
 * Zenoo リアルタイム統合シンセサイザ (YM2151 FM 8ch + 拡張 PSG 6ch + 同期 PCM 4ch)
 *
 * 注意: Unity Build (ext/zenoo/zenoo_all.c) で zenoo_audio.c と同一翻訳単位に
 *       結合されるため、ここでは MINIAUDIO_IMPLEMENTATION を定義しない。
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

#include "miniaudio.h"
#include "zenoo_internal.h"

#define ZEN_SYNTH_FM_CH     8
#define ZEN_SYNTH_PSG_CH    6
#define ZEN_SYNTH_PCM_CH    4
#define ZEN_SYNTH_TOTAL_CH  (ZEN_SYNTH_FM_CH + ZEN_SYNTH_PSG_CH + ZEN_SYNTH_PCM_CH)
#define ZEN_SYNTH_PSG_START 8
#define ZEN_SYNTH_PCM_START 14

#define ZEN_SYNTH_DEFAULT_CLOCK 3579545.0
#define ZEN_SYNTH_TWO_PI        6.28318530717958647692
#define ZEN_SYNTH_SIN_SIZE      1024
#define ZEN_SYNTH_SIN_MASK      1023
#define ZEN_SYNTH_EG_SIZE       2048
#define ZEN_SYNTH_SCOPE_SIZE    512
#define ZEN_SYNTH_ARP_MAX       8

enum {
    FM_EG_OFF     = 0,
    FM_EG_ATTACK  = 1,
    FM_EG_DECAY1  = 2,
    FM_EG_DECAY2  = 3,
    FM_EG_RELEASE = 4
};

enum {
    PSG_WAVE_SQUARE         = 0,
    PSG_WAVE_TRIANGLE       = 1,
    PSG_WAVE_SAWTOOTH       = 2,
    PSG_WAVE_SINE           = 3,
    PSG_WAVE_NOISE          = 4,
    PSG_WAVE_PERIODIC_NOISE = 5
};

enum {
    PSG_EG_OFF     = 0,
    PSG_EG_ATTACK  = 1,
    PSG_EG_DECAY   = 2,
    PSG_EG_SUSTAIN = 3,
    PSG_EG_RELEASE = 4
};

enum {
    PCM_EG_OFF     = 0,
    PCM_EG_ATTACK  = 1,
    PCM_EG_PLAYING = 2,
    PCM_EG_RELEASE = 3
};

enum {
    SYNTH_PATCH_FM  = 0,
    SYNTH_PATCH_PSG = 1,
    SYNTH_PATCH_PCM = 2
};

enum {
    SYNTH_EV_PATCH    = 0,
    SYNTH_EV_NOTE_ON  = 1,
    SYNTH_EV_NOTE_OFF = 2,
    SYNTH_EV_PITCH    = 3,
    SYNTH_EV_PAN      = 4,
    SYNTH_EV_FM_REG   = 5
};

// ==========================================
// 参照カウント付き PCM サンプルバッファ
// ==========================================
struct ZenSynthPcm {
    float*   frames;
    uint32_t frame_count;
    uint32_t channels;
    uint32_t sample_rate;
    uint64_t loop_start;
    uint64_t loop_end;
    int      has_loop;
    int      ref_count;
};

// ==========================================
// パッチ構造体 (FM / PSG / PCM)
// ==========================================
typedef struct {
    int ar, d1r, d2r, rr, d1l, tl, ks, mul, dt1, dt2, ams_en;
} ZenFmOpParam;

typedef struct {
    int alg, fb, pan_rl, pms, ams;
    int lfo_freq, lfo_wave, pmd, amd;
    int noise_en, noise_freq;
    ZenFmOpParam ops[4];
} ZenFmPatchData;

typedef struct {
    int   wave;
    float duty;
    float duty_sweep;
    float pwm_depth;
    float pwm_speed;
    float attack;
    float decay;
    float sustain;
    float release;
    float punch;
    float pitch_sweep;
    float pitch_accel;
    float vib_depth;
    float vib_speed;
    float vib_delay;
    int   arp_count;
    int   arp_notes[ZEN_SYNTH_ARP_MAX];
    float arp_speed;
    float lpf_cutoff;
    float pan;
    float volume;
} ZenPsgPatchData;

typedef struct {
    ZenSynthPcm* pcm;
    float        base_note;
    int          pitch_track;
    int          loop;
    uint32_t     loop_start;
    uint32_t     loop_end;
    float        attack;
    float        release;
    int          one_shot;
    float        pan;
    float        volume;
} ZenPcmPatchData;

typedef struct {
    int kind; // SYNTH_PATCH_FM / PSG / PCM
    union {
        ZenFmPatchData  fm;
        ZenPsgPatchData psg;
        ZenPcmPatchData pcm;
    } u;
} ZenSynthPatchEntry;

typedef struct {
    double   time;
    uint32_t order;
    int      type;
    int      ch;
    int      i0; // patch_id / apply_global / slot_mask / mute / reg_addr
    int      i1; // apply_global / reg_data
    float    f0; // midi_note / velocity / pan
    float    f1; // velocity / detune_cents
    float    f2; // detune_cents
} ZenSynthEvent;

// ==========================================
// 拡張 PSG チャンネルランタイム状態
// ==========================================
typedef struct {
    int    active;
    int    eg_state;
    int    wave;
    double phase;
    double elapsed;
    double base_midi;
    double detune_cents;
    double pitch_offset;
    double pitch_vel;
    double pitch_accel;
    float  duty;
    float  cur_duty;
    float  duty_sweep;
    float  pwm_depth;
    float  pwm_speed;
    float  attack;
    float  decay;
    float  sustain;
    float  release;
    float  punch;
    float  env;
    float  rel_start;
    float  velocity;
    float  vib_depth;
    float  vib_speed;
    float  vib_delay;
    int    arp_count;
    int    arp_notes[ZEN_SYNTH_ARP_MAX];
    float  arp_speed;
    float  lpf_cutoff;
    float  lpf_alpha;
    float  lpf_val;
    float  pan;
    float  patch_vol;
    uint32_t lfsr;
    float  noise_out;
    double noise_phase;
} ZenPsgVoice;

// ==========================================
// 同期 PCM チャンネルランタイム状態
// ==========================================
typedef struct {
    int          active;
    int          eg_state;
    ZenSynthPcm* pcm;
    double       pos;
    double       base_note;
    double       note;
    double       detune_cents;
    int          pitch_track;
    int          loop;
    uint32_t     loop_start;
    uint32_t     loop_end;
    float        attack;
    float        release;
    int          one_shot;
    float        env;
    float        rel_start;
    float        velocity;
    float        pan;
    float        patch_vol;
} ZenPcmVoice;

// ==========================================
// 統合シンセサイザ本体 (ma_data_source 先頭配置)
// ==========================================
struct ZenSynth {
    ma_data_source_base ds_base; // 必ず先頭メンバ
    ma_sound            sound;
    int                 sound_initialized;
    ma_mutex            lock;
    int                 lock_initialized;

    struct ZenSynth*    prev;
    struct ZenSynth*    next;

    int    sample_rate;
    double inv_sr;
    double clock;
    double clock_scale;
    double eg_ticks_per_sample;

    // マスター・シーケンサ状態
    float  volume;
    float  gain;
    int    looping;
    int    paused;
    int    seq_playing;
    int    live_active;
    double song_time;
    double duration;
    int    has_loop;
    double loop_start;
    double loop_end;
    uint32_t loop_event_cursor;
    uint32_t event_cursor;
    double tempo_scale;
    int    transpose;

    // トラック全体設定 (0..17)
    int    track_mute[ZEN_SYNTH_TOTAL_CH];
    float  track_vol[ZEN_SYNTH_TOTAL_CH];
    float  ch_pan_override[ZEN_SYNTH_TOTAL_CH];
    int    ch_has_pan_override[ZEN_SYNTH_TOTAL_CH];

    // YM2151 (FM 8ch) 状態
    int    fm_ch_alg[8];
    int    fm_ch_fb[8];
    int    fm_ch_rl[8];
    int    fm_ch_kc[8];
    int    fm_ch_kf[8];
    int    fm_ch_pms[8];
    int    fm_ch_ams[8];
    double fm_ch_fb_out1[8];
    double fm_ch_fb_out2[8];
    double fm_ch_base_hz[8];
    int    fm_ch_key_code[8];
    int    fm_ch_key_on[8];
    int    fm_ch_active[8];
    int    fm_ch_patch_id[8];
    float  fm_ch_vel[8];

    double fm_op_phase[32];
    double fm_op_phase_inc[32];
    int    fm_op_eg_state[32];
    double fm_op_eg_level[32];
    int    fm_op_ar[32];
    int    fm_op_d1r[32];
    int    fm_op_d2r[32];
    int    fm_op_rr[32];
    int    fm_op_d1l[32];
    double fm_op_d1l_lv[32];
    int    fm_op_tl[32];
    int    fm_op_ks[32];
    int    fm_op_mul[32];
    int    fm_op_dt1[32];
    int    fm_op_dt2[32];
    int    fm_op_ams_en[32];
    double fm_op_ar_k[32];
    double fm_op_d1_step[32];
    double fm_op_d2_step[32];
    double fm_op_rr_step[32];

    int      fm_lfo_freq;
    int      fm_lfo_wave;
    int      fm_pmd;
    int      fm_amd;
    double   fm_lfo_phase;
    double   fm_lfo_inc;
    uint32_t fm_lfo_lfsr;
    int      fm_noise_enable;
    int      fm_noise_freq;
    double   fm_noise_phase;
    double   fm_noise_inc;
    uint32_t fm_noise_lfsr;
    double   fm_noise_out;

    // 拡張 PSG 6ch & 同期 PCM 4ch
    ZenPsgVoice psg[ZEN_SYNTH_PSG_CH];
    int         psg_patch_id[ZEN_SYNTH_PSG_CH];
    float       psg_ch_vel[ZEN_SYNTH_PSG_CH];

    ZenPcmVoice pcm[ZEN_SYNTH_PCM_CH];
    int         pcm_patch_id[ZEN_SYNTH_PCM_CH];
    float       pcm_ch_vel[ZEN_SYNTH_PCM_CH];

    // パッチバンク & イベント列
    ZenSynthPatchEntry* patches;
    uint32_t            patches_count;
    uint32_t            patches_cap;

    ZenSynthEvent*      events;
    uint32_t            events_count;
    uint32_t            events_cap;
    uint32_t            next_event_order;

    // 波形スコープ (リングバッファ)
    float    scope_buf[ZEN_SYNTH_SCOPE_SIZE];
    uint32_t scope_pos;

    // オフライン高速レンダリング出力キャッシュ
    float*   offline_pcm;
    int      offline_sample_count;
};

// ==========================================
// 静的テーブル & グローバルステージング
// ==========================================
static int    s_tables_initialized = 0;
static double s_sin_table[ZEN_SYNTH_SIN_SIZE];
static double s_eg_gain_table[ZEN_SYNTH_EG_SIZE];
static double s_dt2_ratio[4];

static const int    s_reg_slot_to_op[4]  = { 0, 2, 1, 3 };
static const int    s_op_to_reg_off[4]   = { 0x00, 0x10, 0x08, 0x18 };
static const int    s_kc_note_to_semi[16]= { 0, 1, 2, 2, 3, 4, 5, 5, 6, 7, 8, 8, 9, 10, 11, 11 };
static const int    s_semi_to_kc_note[12]= { 0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14 };
static const int    s_carrier_masks[8]   = { 0x08, 0x08, 0x08, 0x08, 0x0A, 0x0E, 0x0E, 0x0F };
static const double s_fb_scale[8]        = { 0.0, 1.0 / 64.0, 1.0 / 32.0, 1.0 / 16.0, 1.0 / 8.0, 0.25, 0.5, 1.0 };
static const double s_pms_cents[8]       = { 0.0, 5.0, 10.0, 20.0, 40.0, 80.0, 240.0, 480.0 };
static const double s_ams_scale[4]       = { 0.0, 0.25, 0.5, 1.0 };
static const double s_dt1_mag[4]         = { 0.0, 0.0012, 0.0026, 0.0044 };

static ZenFmPatchData  s_stage_fm;
static ZenPsgPatchData s_stage_psg;

static ZenSynth* s_synth_head = NULL;

static void synth_init_tables(void) {
    if (s_tables_initialized) return;
    for (int i = 0; i < ZEN_SYNTH_SIN_SIZE; ++i) {
        s_sin_table[i] = sin((double)i * ZEN_SYNTH_TWO_PI / (double)ZEN_SYNTH_SIN_SIZE);
    }
    for (int i = 0; i < ZEN_SYNTH_EG_SIZE; ++i) {
        s_eg_gain_table[i] = (i < 1024) ? pow(2.0, -(double)i / 64.0) : 0.0;
    }
    s_dt2_ratio[0] = 1.0;
    s_dt2_ratio[1] = pow(2.0, 600.0 / 1200.0);
    s_dt2_ratio[2] = pow(2.0, 781.0 / 1200.0);
    s_dt2_ratio[3] = pow(2.0, 950.0 / 1200.0);
    s_tables_initialized = 1;
}

static int clamp_int(int v, int lo, int hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static float clamp_float(float v, float lo, float hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static void synth_lock(ZenSynth* s) {
#ifndef MA_NO_THREADING
    if (s && s->lock_initialized) {
        ma_mutex_lock(&s->lock);
    }
#else
    (void)s;
#endif
}

static void synth_unlock(ZenSynth* s) {
#ifndef MA_NO_THREADING
    if (s && s->lock_initialized) {
        ma_mutex_unlock(&s->lock);
    }
#else
    (void)s;
#endif
}

// ==========================================
// ZenSynthPcm 実装
// ==========================================
ZenSynthPcm* zen_synth_pcm_create_memory(const float* frames, int frame_count, int channels, int sample_rate) {
    if (!frames || frame_count <= 0 || channels <= 0 || channels > 2 || sample_rate <= 0) {
        return NULL;
    }
    size_t total_samples = (size_t)frame_count * (size_t)channels;
    float* copy = (float*)malloc(total_samples * sizeof(float));
    if (!copy) {
        return NULL;
    }
    memcpy(copy, frames, total_samples * sizeof(float));

    ZenSynthPcm* p = (ZenSynthPcm*)calloc(1, sizeof(ZenSynthPcm));
    if (!p) {
        free(copy);
        return NULL;
    }
    p->frames = copy;
    p->frame_count = (uint32_t)frame_count;
    p->channels = (uint32_t)channels;
    p->sample_rate = (uint32_t)sample_rate;
    p->loop_start = 0;
    p->loop_end = (uint64_t)frame_count;
    p->has_loop = 0;
    p->ref_count = 1;
    return p;
}

ZenSynthPcm* zen_synth_pcm_load_file(const char* filepath) {
    if (!filepath || !filepath[0]) {
        return NULL;
    }
    float* frames = NULL;
    uint64_t frame_count = 0;
    uint32_t channels = 0;
    uint32_t sample_rate = 0;
    uint64_t loop_start = 0;
    uint64_t loop_end = 0;
    int has_loop = 0;

    if (!zen__audio_decode_file_f32(filepath, &frames, &frame_count, &channels, &sample_rate, &loop_start, &loop_end, &has_loop)) {
        return NULL;
    }

    ZenSynthPcm* p = (ZenSynthPcm*)calloc(1, sizeof(ZenSynthPcm));
    if (!p) {
        free(frames);
        return NULL;
    }
    p->frames = frames;
    p->frame_count = (uint32_t)frame_count;
    p->channels = channels;
    p->sample_rate = sample_rate;
    p->has_loop = has_loop ? 1 : 0;
    p->loop_start = loop_start;
    p->loop_end = (loop_end > loop_start && loop_end <= frame_count) ? loop_end : frame_count;
    p->ref_count = 1;
    return p;
}

void zen_synth_pcm_retain(ZenSynthPcm* pcm) {
    if (pcm) {
        pcm->ref_count++;
    }
}

void zen_synth_pcm_release(ZenSynthPcm* pcm) {
    if (!pcm) return;
    pcm->ref_count--;
    if (pcm->ref_count <= 0) {
        free(pcm->frames);
        free(pcm);
    }
}

int zen_synth_pcm_frame_count(const ZenSynthPcm* pcm) {
    return pcm ? (int)pcm->frame_count : 0;
}

int zen_synth_pcm_channels(const ZenSynthPcm* pcm) {
    return pcm ? (int)pcm->channels : 0;
}

int zen_synth_pcm_sample_rate(const ZenSynthPcm* pcm) {
    return pcm ? (int)pcm->sample_rate : 0;
}

int zen_synth_pcm_has_loop(const ZenSynthPcm* pcm) {
    return (pcm && pcm->has_loop) ? 1 : 0;
}

int zen_synth_pcm_loop_start(const ZenSynthPcm* pcm) {
    return pcm ? (int)pcm->loop_start : 0;
}

int zen_synth_pcm_loop_end(const ZenSynthPcm* pcm) {
    return pcm ? (int)pcm->loop_end : 0;
}

// ==========================================
// YM2151 (FM 8ch) ヘルパ
// ==========================================
static void fm_update_lfo_inc(ZenSynth* s) {
    double freq_hz = (s->clock / (4096.0 * (16.0 - (double)(s->fm_lfo_freq & 15)) * pow(2.0, (double)(15 - (s->fm_lfo_freq >> 4))))) * 0.125;
    s->fm_lfo_inc = freq_hz * s->inv_sr;
}

static void fm_update_noise_inc(ZenSynth* s) {
    int div = 32 - s->fm_noise_freq;
    if (div < 1) div = 1;
    double freq_hz = s->clock / (64.0 * (double)div);
    s->fm_noise_inc = freq_hz * s->inv_sr;
}

static void fm_update_op_phase_inc(ZenSynth* s, int idx) {
    int ch = idx >> 2;
    int mul = s->fm_op_mul[idx];
    double mul_f = (mul == 0) ? 0.5 : (double)mul;
    double dt2_r = s_dt2_ratio[s->fm_op_dt2[idx] & 3];

    int dt1 = s->fm_op_dt1[idx];
    double dt1_mag = s_dt1_mag[dt1 & 3];
    double dt1_sign = (dt1 >= 4) ? -1.0 : 1.0;
    double dt1_hz = dt1_sign * dt1_mag * s->fm_ch_base_hz[ch] * (double)(s->fm_ch_key_code[ch] + 4) * 0.1;

    double freq = s->fm_ch_base_hz[ch] * mul_f * dt2_r + dt1_hz;
    if (freq < 0.0) freq = 0.0;
    s->fm_op_phase_inc[idx] = freq * s->inv_sr;
}

static double fm_calc_decay_step(ZenSynth* s, int rate, int rks, int is_release) {
    if (rate <= 0) return 0.0;
    int er = is_release ? (rate * 4 + 2 + rks) : (rate * 2 + rks);
    if (er > 63) er = 63;
    int q = er >> 2;
    int r = er & 3;
    double inc_per_tick = (4.0 + (double)r) * pow(2.0, (double)(q - 13));
    return inc_per_tick * s->eg_ticks_per_sample;
}

static void fm_update_op_eg_steps(ZenSynth* s, int idx) {
    int ch = idx >> 2;
    int kc5 = s->fm_ch_key_code[ch];
    int ks = s->fm_op_ks[idx];
    int rks = kc5 >> (3 - ks);

    int ar = s->fm_op_ar[idx];
    if (ar <= 0) {
        s->fm_op_ar_k[idx] = 0.0;
    } else {
        int er = ar * 2 + rks;
        if (er > 63) er = 63;
        if (er >= 62) {
            s->fm_op_ar_k[idx] = 1.0;
        } else {
            int q = er >> 2;
            int r = er & 3;
            double k = (4.0 + (double)r) * pow(2.0, (double)(q - 13)) * 0.015;
            if (k > 0.99) k = 0.99;
            s->fm_op_ar_k[idx] = 1.0 - pow(1.0 - k, s->eg_ticks_per_sample);
        }
    }

    s->fm_op_d1_step[idx] = fm_calc_decay_step(s, s->fm_op_d1r[idx], rks, 0);
    s->fm_op_d2_step[idx] = fm_calc_decay_step(s, s->fm_op_d2r[idx], rks, 0);
    s->fm_op_rr_step[idx] = fm_calc_decay_step(s, s->fm_op_rr[idx], rks, 1);
}

static void fm_update_channel_pitch(ZenSynth* s, int ch) {
    int kc = s->fm_ch_kc[ch];
    int kf = s->fm_ch_kf[ch];
    int oct = (kc >> 4) & 7;
    int note_nibble = kc & 0x0F;
    int semi = s_kc_note_to_semi[note_nibble];

    double midi = 13.0 + (double)oct * 12.0 + (double)semi + ((double)kf / 64.0);
    s->fm_ch_base_hz[ch] = 440.0 * pow(2.0, (midi - 69.0) / 12.0) * s->clock_scale;
    s->fm_ch_key_code[ch] = (oct << 2) | (note_nibble >> 2);

    int base = ch << 2;
    for (int op = 0; op < 4; ++op) {
        fm_update_op_phase_inc(s, base + op);
    }
}

static void fm_update_channel_eg_steps(ZenSynth* s, int ch) {
    int base = ch << 2;
    for (int op = 0; op < 4; ++op) {
        fm_update_op_eg_steps(s, base + op);
    }
}

static void fm_handle_key_on_off(ZenSynth* s, int d) {
    int ch = d & 7;
    int prev_mask = s->fm_ch_key_on[ch];
    int new_mask = (d >> 3) & 0x0F;
    s->fm_ch_key_on[ch] = new_mask;
    int base = ch << 2;

    for (int op = 0; op < 4; ++op) {
        int bit = 1 << op;
        int was_on = (prev_mask & bit) != 0;
        int now_on = (new_mask & bit) != 0;
        int idx = base + op;

        if (now_on && !was_on) {
            s->fm_op_phase[idx] = 0.0;
            if (op == 0) {
                s->fm_ch_fb_out1[ch] = 0.0;
                s->fm_ch_fb_out2[ch] = 0.0;
            }
            if (s->fm_op_ar[idx] <= 0) {
                s->fm_op_eg_state[idx] = FM_EG_OFF;
                s->fm_op_eg_level[idx] = 1024.0;
            } else if (s->fm_op_ar_k[idx] >= 0.999) {
                s->fm_op_eg_level[idx] = 0.0;
                s->fm_op_eg_state[idx] = FM_EG_DECAY1;
            } else {
                s->fm_op_eg_level[idx] = 1023.0;
                s->fm_op_eg_state[idx] = FM_EG_ATTACK;
            }
            s->fm_ch_active[ch] = 1;
        } else if (!now_on && was_on) {
            if (s->fm_op_eg_state[idx] != FM_EG_OFF) {
                s->fm_op_eg_state[idx] = FM_EG_RELEASE;
            }
        }
    }
}

static void fm_write_reg_locked(ZenSynth* s, int addr, int data) {
    int a = addr & 0xFF;
    int d = data & 0xFF;

    if (a == 0x01) {
        if ((d & 0x02) != 0) s->fm_lfo_phase = 0.0;
        return;
    }
    if (a == 0x08) {
        fm_handle_key_on_off(s, d);
        return;
    }
    if (a == 0x0F) {
        s->fm_noise_enable = (d & 0x80) != 0;
        s->fm_noise_freq = d & 0x1F;
        fm_update_noise_inc(s);
        return;
    }
    if (a == 0x18) {
        s->fm_lfo_freq = d;
        fm_update_lfo_inc(s);
        return;
    }
    if (a == 0x19) {
        if ((d & 0x80) != 0) s->fm_pmd = d & 0x7F;
        else s->fm_amd = d & 0x7F;
        return;
    }
    if (a == 0x1B) {
        s->fm_lfo_wave = d & 0x03;
        return;
    }
    if (a >= 0x20 && a <= 0x27) {
        int ch = a & 7;
        s->fm_ch_rl[ch]  = (d >> 6) & 3;
        s->fm_ch_fb[ch]  = (d >> 3) & 7;
        s->fm_ch_alg[ch] = d & 7;
        return;
    }
    if (a >= 0x28 && a <= 0x2F) {
        int ch = a & 7;
        s->fm_ch_kc[ch] = d & 0x7F;
        fm_update_channel_pitch(s, ch);
        fm_update_channel_eg_steps(s, ch);
        return;
    }
    if (a >= 0x30 && a <= 0x37) {
        int ch = a & 7;
        s->fm_ch_kf[ch] = (d >> 2) & 0x3F;
        fm_update_channel_pitch(s, ch);
        return;
    }
    if (a >= 0x38 && a <= 0x3F) {
        int ch = a & 7;
        s->fm_ch_pms[ch] = (d >> 4) & 7;
        s->fm_ch_ams[ch] = d & 3;
        return;
    }
    if (a >= 0x40) {
        int ch = a & 7;
        int op = s_reg_slot_to_op[(a >> 3) & 3];
        int idx = (ch << 2) | op;
        int group = a & 0xE0;

        if (group == 0x40) {
            s->fm_op_dt1[idx] = (d >> 4) & 7;
            s->fm_op_mul[idx] = d & 0x0F;
            fm_update_op_phase_inc(s, idx);
        } else if (group == 0x60) {
            s->fm_op_tl[idx] = d & 0x7F;
        } else if (group == 0x80) {
            s->fm_op_ks[idx] = (d >> 6) & 3;
            s->fm_op_ar[idx] = d & 0x1F;
            fm_update_op_eg_steps(s, idx);
        } else if (group == 0xA0) {
            s->fm_op_ams_en[idx] = (d >> 7) & 1;
            s->fm_op_d1r[idx] = d & 0x1F;
            fm_update_op_eg_steps(s, idx);
        } else if (group == 0xC0) {
            s->fm_op_dt2[idx] = (d >> 6) & 3;
            s->fm_op_d2r[idx] = d & 0x1F;
            fm_update_op_phase_inc(s, idx);
            fm_update_op_eg_steps(s, idx);
        } else if (group == 0xE0) {
            s->fm_op_d1l[idx] = (d >> 4) & 0x0F;
            s->fm_op_d1l_lv[idx] = (s->fm_op_d1l[idx] == 15) ? 992.0 : ((double)s->fm_op_d1l[idx] * 32.0);
            s->fm_op_rr[idx] = d & 0x0F;
            fm_update_op_eg_steps(s, idx);
        }
    }
}

static void fm_midi_to_kc_kf(double midi_note, double clock_hz, int* out_kc, int* out_kf) {
    double shifted = midi_note - 12.0 * log2(clock_hz / ZEN_SYNTH_DEFAULT_CLOCK);
    double rel = shifted - 13.0;
    if (rel < 0.0) rel = 0.0;
    double max_rel = 7.0 * 12.0 + 11.0 + 63.0 / 64.0;
    if (rel > max_rel) rel = max_rel;

    int total_64 = (int)llround(rel * 64.0);
    int semi_total = total_64 >> 6;
    int kf = total_64 & 63;
    int oct = semi_total / 12;
    int semi = semi_total % 12;
    if (oct > 7) oct = 7;
    *out_kc = (oct << 4) | s_semi_to_kc_note[semi];
    *out_kf = kf;
}

static void fm_set_note_locked(ZenSynth* s, int ch, double midi_note, double detune_cents) {
    int kc = 0, kf = 0;
    double trans = (ch == 7 && s->fm_noise_enable) ? 0.0 : (double)s->transpose;
    double m = midi_note + trans + (detune_cents / 100.0);
    fm_midi_to_kc_kf(m, s->clock, &kc, &kf);
    fm_write_reg_locked(s, 0x28 + (ch & 7), kc);
    fm_write_reg_locked(s, 0x30 + (ch & 7), kf << 2);
}

static void fm_apply_velocity_locked(ZenSynth* s, int ch, const ZenFmPatchData* p, float velocity) {
    float vel = clamp_float(velocity, 0.001f, 1.0f);
    int vel_tl_offset = (vel < 1.0f) ? (int)llround(-20.0 * log10((double)vel) / 0.75) : 0;
    int mask = s_carrier_masks[p->alg & 7];
    for (int op = 0; op < 4; ++op) {
        if ((mask & (1 << op)) != 0) {
            int eff_tl = clamp_int(p->ops[op].tl + vel_tl_offset, 0, 127);
            fm_write_reg_locked(s, 0x60 + s_op_to_reg_off[op] + ch, eff_tl);
        }
    }
}

static void fm_apply_patch_locked(ZenSynth* s, int ch, int patch_id, float velocity, int apply_global) {
    if (patch_id < 0 || (uint32_t)patch_id >= s->patches_count) return;
    if (s->patches[patch_id].kind != SYNTH_PATCH_FM) return;
    const ZenFmPatchData* p = &s->patches[patch_id].u.fm;
    s->fm_ch_patch_id[ch] = patch_id;
    s->fm_ch_vel[ch] = velocity;

    int rl = p->pan_rl;
    if (s->ch_has_pan_override[ch]) {
        float po = s->ch_pan_override[ch];
        if (po < -0.33f) rl = 0x40;
        else if (po > 0.33f) rl = 0x80;
        else rl = 0xC0;
    }

    fm_write_reg_locked(s, 0x20 + ch, rl | ((p->fb & 7) << 3) | (p->alg & 7));
    fm_write_reg_locked(s, 0x38 + ch, ((p->pms & 7) << 4) | (p->ams & 3));

    float vel = clamp_float(velocity, 0.001f, 1.0f);
    int vel_tl_offset = (vel < 1.0f) ? (int)llround(-20.0 * log10((double)vel) / 0.75) : 0;
    int mask = s_carrier_masks[p->alg & 7];

    for (int op = 0; op < 4; ++op) {
        const ZenFmOpParam* o = &p->ops[op];
        int off = s_op_to_reg_off[op] + ch;
        int eff_tl = o->tl;
        if (vel_tl_offset != 0 && ((mask & (1 << op)) != 0)) {
            eff_tl = clamp_int(eff_tl + vel_tl_offset, 0, 127);
        }
        fm_write_reg_locked(s, 0x40 + off, ((o->dt1 & 7) << 4) | (o->mul & 15));
        fm_write_reg_locked(s, 0x60 + off, eff_tl & 127);
        fm_write_reg_locked(s, 0x80 + off, ((o->ks & 3) << 6) | (o->ar & 31));
        fm_write_reg_locked(s, 0xA0 + off, ((o->ams_en & 1) << 7) | (o->d1r & 31));
        fm_write_reg_locked(s, 0xC0 + off, ((o->dt2 & 3) << 6) | (o->d2r & 31));
        fm_write_reg_locked(s, 0xE0 + off, ((o->d1l & 15) << 4) | (o->rr & 15));
    }

    if (apply_global || p->noise_en || p->pmd > 0 || p->amd > 0) {
        fm_write_reg_locked(s, 0x18, p->lfo_freq & 255);
        fm_write_reg_locked(s, 0x19, 0x80 | (p->pmd & 127));
        fm_write_reg_locked(s, 0x19, p->amd & 127);
        fm_write_reg_locked(s, 0x1B, p->lfo_wave & 3);
        fm_write_reg_locked(s, 0x0F, p->noise_en ? (0x80 | (p->noise_freq & 31)) : 0x00);
    }
}

// ==========================================
// 拡張 PSG 6ch ヘルパ
// ==========================================
static void psg_apply_patch_locked(ZenSynth* s, int psg_idx, int patch_id) {
    if (patch_id < 0 || (uint32_t)patch_id >= s->patches_count) return;
    if (s->patches[patch_id].kind != SYNTH_PATCH_PSG) return;
    s->psg_patch_id[psg_idx] = patch_id;

    const ZenPsgPatchData* p = &s->patches[patch_id].u.psg;
    ZenPsgVoice* v = &s->psg[psg_idx];
    v->wave = clamp_int(p->wave, 0, 5);
    v->duty = clamp_float(p->duty, 0.05f, 0.95f);
    v->duty_sweep = p->duty_sweep;
    v->pwm_depth = p->pwm_depth;
    v->pwm_speed = p->pwm_speed;
    v->attack = p->attack;
    v->decay = p->decay;
    v->sustain = clamp_float(p->sustain, 0.0f, 1.0f);
    v->release = p->release;
    v->punch = p->punch < 0.0f ? 0.0f : p->punch;
    v->pitch_accel = p->pitch_accel;
    v->vib_depth = p->vib_depth;
    v->vib_speed = p->vib_speed;
    v->vib_delay = p->vib_delay;
    v->arp_count = clamp_int(p->arp_count, 0, ZEN_SYNTH_ARP_MAX);
    for (int i = 0; i < ZEN_SYNTH_ARP_MAX; ++i) {
        v->arp_notes[i] = p->arp_notes[i];
    }
    v->arp_speed = p->arp_speed;
    float cut = p->lpf_cutoff;
    if (cut < 100.0f) cut = 100.0f;
    float max_cut = (float)s->sample_rate * 0.45f;
    if (cut > max_cut && cut < 19000.0f) cut = max_cut;
    v->lpf_cutoff = cut;
    v->lpf_alpha = (cut < 19000.0f) ? (float)(1.0 - exp(-ZEN_SYNTH_TWO_PI * (double)cut * s->inv_sr)) : 1.0f;
    v->pan = s->ch_has_pan_override[ZEN_SYNTH_PSG_START + psg_idx]
                 ? s->ch_pan_override[ZEN_SYNTH_PSG_START + psg_idx]
                 : clamp_float(p->pan, -1.0f, 1.0f);
    v->patch_vol = p->volume;
}

static void psg_note_on_locked(ZenSynth* s, int psg_idx, double midi_note, float velocity, double detune_cents) {
    ZenPsgVoice* v = &s->psg[psg_idx];
    if (s->psg_patch_id[psg_idx] >= 0) {
        psg_apply_patch_locked(s, psg_idx, s->psg_patch_id[psg_idx]);
    }
    const ZenPsgPatchData* p = (s->psg_patch_id[psg_idx] >= 0)
                                   ? &s->patches[s->psg_patch_id[psg_idx]].u.psg
                                   : NULL;
    v->active = 1;
    v->phase = 0.0;
    v->elapsed = 0.0;
    v->base_midi = midi_note;
    v->detune_cents = detune_cents;
    v->pitch_offset = 0.0;
    v->pitch_vel = p ? (double)p->pitch_sweep : 0.0;
    v->cur_duty = v->duty;
    v->velocity = clamp_float(velocity, 0.0f, 1.0f);
    v->lpf_val = 0.0f;
    if (v->lfsr == 0) v->lfsr = 0x4001u + (uint32_t)psg_idx * 17u;
    v->noise_out = 1.0f;
    v->noise_phase = 0.0;

    if (v->attack <= 0.0005f) {
        v->env = 1.0f + v->punch;
        v->eg_state = (v->decay <= 0.0005f) ? PSG_EG_SUSTAIN : PSG_EG_DECAY;
        if (v->eg_state == PSG_EG_SUSTAIN) v->env = v->sustain;
    } else {
        v->env = 0.0f;
        v->eg_state = PSG_EG_ATTACK;
    }
}

static void psg_note_off_locked(ZenSynth* s, int psg_idx) {
    ZenPsgVoice* v = &s->psg[psg_idx];
    if (!v->active || v->eg_state == PSG_EG_OFF) return;
    if (v->release <= 0.0005f) {
        v->env = 0.0f;
        v->eg_state = PSG_EG_OFF;
        v->active = 0;
    } else {
        v->rel_start = v->env > 0.0001f ? v->env : 0.0001f;
        v->eg_state = PSG_EG_RELEASE;
    }
}

// ==========================================
// 同期 PCM 4ch ヘルパ
// ==========================================
static void pcm_apply_patch_locked(ZenSynth* s, int pcm_idx, int patch_id) {
    if (patch_id < 0 || (uint32_t)patch_id >= s->patches_count) return;
    if (s->patches[patch_id].kind != SYNTH_PATCH_PCM) return;
    s->pcm_patch_id[pcm_idx] = patch_id;

    const ZenPcmPatchData* p = &s->patches[patch_id].u.pcm;
    ZenPcmVoice* v = &s->pcm[pcm_idx];
    v->pcm = p->pcm;
    v->base_note = (double)p->base_note;
    v->pitch_track = p->pitch_track;
    v->loop = p->loop;
    v->loop_start = p->loop_start;
    v->loop_end = p->loop_end;
    v->attack = p->attack;
    v->release = p->release;
    v->one_shot = p->one_shot;
    v->pan = s->ch_has_pan_override[ZEN_SYNTH_PCM_START + pcm_idx]
                 ? s->ch_pan_override[ZEN_SYNTH_PCM_START + pcm_idx]
                 : clamp_float(p->pan, -1.0f, 1.0f);
    v->patch_vol = p->volume;
}

static void pcm_note_on_locked(ZenSynth* s, int pcm_idx, double midi_note, float velocity, double detune_cents) {
    if (s->pcm_patch_id[pcm_idx] >= 0) {
        pcm_apply_patch_locked(s, pcm_idx, s->pcm_patch_id[pcm_idx]);
    }
    ZenPcmVoice* v = &s->pcm[pcm_idx];
    if (!v->pcm || v->pcm->frame_count == 0) {
        v->active = 0;
        v->eg_state = PCM_EG_OFF;
        return;
    }
    v->active = 1;
    v->pos = 0.0;
    v->note = midi_note;
    v->detune_cents = detune_cents;
    v->velocity = clamp_float(velocity, 0.0f, 1.0f);
    if (v->attack <= 0.0005f) {
        v->env = 1.0f;
        v->eg_state = PCM_EG_PLAYING;
    } else {
        v->env = 0.0f;
        v->eg_state = PCM_EG_ATTACK;
    }
}

static void pcm_note_off_locked(ZenSynth* s, int pcm_idx) {
    ZenPcmVoice* v = &s->pcm[pcm_idx];
    if (!v->active || v->eg_state == PCM_EG_OFF) return;
    if (v->one_shot) return;
    if (v->release <= 0.0005f) {
        v->env = 0.0f;
        v->eg_state = PCM_EG_OFF;
        v->active = 0;
    } else {
        v->rel_start = v->env > 0.0001f ? v->env : 0.0001f;
        v->eg_state = PCM_EG_RELEASE;
    }
}

// ==========================================
// 全体リセット & イベント適用
// ==========================================
static void synth_reset_voices_locked(ZenSynth* s) {
    for (int ch = 0; ch < ZEN_SYNTH_TOTAL_CH; ++ch) {
        s->ch_has_pan_override[ch] = 0;
        s->ch_pan_override[ch] = 0.0f;
    }

    for (int ch = 0; ch < 8; ++ch) {
        s->fm_ch_alg[ch] = 0;
        s->fm_ch_fb[ch] = 0;
        s->fm_ch_rl[ch] = 3;
        s->fm_ch_kc[ch] = 0x4A;
        s->fm_ch_kf[ch] = 0;
        s->fm_ch_pms[ch] = 0;
        s->fm_ch_ams[ch] = 0;
        s->fm_ch_fb_out1[ch] = 0.0;
        s->fm_ch_fb_out2[ch] = 0.0;
        s->fm_ch_key_on[ch] = 0;
        s->fm_ch_active[ch] = 0;
        s->fm_ch_patch_id[ch] = -1;
        s->fm_ch_vel[ch] = 1.0f;
        fm_update_channel_pitch(s, ch);
    }

    for (int idx = 0; idx < 32; ++idx) {
        s->fm_op_phase[idx] = 0.0;
        s->fm_op_eg_state[idx] = FM_EG_OFF;
        s->fm_op_eg_level[idx] = 1024.0;
        s->fm_op_ar[idx] = 31;
        s->fm_op_d1r[idx] = 0;
        s->fm_op_d2r[idx] = 0;
        s->fm_op_rr[idx] = 7;
        s->fm_op_d1l[idx] = 0;
        s->fm_op_d1l_lv[idx] = 0.0;
        s->fm_op_tl[idx] = 0;
        s->fm_op_ks[idx] = 0;
        s->fm_op_mul[idx] = 1;
        s->fm_op_dt1[idx] = 0;
        s->fm_op_dt2[idx] = 0;
        s->fm_op_ams_en[idx] = 0;
        fm_update_op_phase_inc(s, idx);
        fm_update_op_eg_steps(s, idx);
    }

    s->fm_lfo_freq = 0;
    s->fm_lfo_wave = 0;
    s->fm_pmd = 0;
    s->fm_amd = 0;
    s->fm_lfo_phase = 0.0;
    s->fm_lfo_lfsr = 0x1FFFF;
    s->fm_noise_enable = 0;
    s->fm_noise_freq = 0;
    s->fm_noise_phase = 0.0;
    s->fm_noise_lfsr = 0x1FFFF;
    s->fm_noise_out = 1.0;
    fm_update_lfo_inc(s);
    fm_update_noise_inc(s);

    for (int i = 0; i < ZEN_SYNTH_PSG_CH; ++i) {
        memset(&s->psg[i], 0, sizeof(ZenPsgVoice));
        s->psg[i].duty = 0.5f;
        s->psg[i].cur_duty = 0.5f;
        s->psg[i].sustain = 0.7f;
        s->psg[i].release = 0.05f;
        s->psg[i].lpf_cutoff = 20000.0f;
        s->psg[i].lpf_alpha = 1.0f;
        s->psg[i].patch_vol = 1.0f;
        s->psg[i].lfsr = 0x4001u + (uint32_t)i * 17u;
        s->psg_patch_id[i] = -1;
        s->psg_ch_vel[i] = 1.0f;
    }

    for (int i = 0; i < ZEN_SYNTH_PCM_CH; ++i) {
        memset(&s->pcm[i], 0, sizeof(ZenPcmVoice));
        s->pcm[i].base_note = 60.0;
        s->pcm[i].patch_vol = 1.0f;
        s->pcm_patch_id[i] = -1;
        s->pcm_ch_vel[i] = 1.0f;
    }
}

static void synth_all_notes_off_locked(ZenSynth* s) {
    for (int ch = 0; ch < 8; ++ch) {
        fm_write_reg_locked(s, 0x08, ch);
    }
    for (int i = 0; i < ZEN_SYNTH_PSG_CH; ++i) {
        psg_note_off_locked(s, i);
    }
    for (int i = 0; i < ZEN_SYNTH_PCM_CH; ++i) {
        pcm_note_off_locked(s, i);
    }
}

static void synth_apply_event_locked(ZenSynth* s, const ZenSynthEvent* ev) {
    int ch = ev->ch;
    switch (ev->type) {
        case SYNTH_EV_PATCH:
            if (ch >= 0 && ch < ZEN_SYNTH_FM_CH) {
                fm_apply_patch_locked(s, ch, ev->i0, ev->f0, ev->i1);
            } else if (ch >= ZEN_SYNTH_PSG_START && ch < ZEN_SYNTH_PCM_START) {
                psg_apply_patch_locked(s, ch - ZEN_SYNTH_PSG_START, ev->i0);
            } else if (ch >= ZEN_SYNTH_PCM_START && ch < ZEN_SYNTH_TOTAL_CH) {
                pcm_apply_patch_locked(s, ch - ZEN_SYNTH_PCM_START, ev->i0);
            }
            break;
        case SYNTH_EV_NOTE_ON:
            if (ch >= 0 && ch < ZEN_SYNTH_FM_CH) {
                int pid = s->fm_ch_patch_id[ch];
                if (pid >= 0 && (uint32_t)pid < s->patches_count && s->patches[pid].kind == SYNTH_PATCH_FM) {
                    fm_apply_velocity_locked(s, ch, &s->patches[pid].u.fm, ev->f1);
                }
                fm_set_note_locked(s, ch, (double)ev->f0, (double)ev->f2);
                fm_write_reg_locked(s, 0x08, ((ev->i0 & 0x0F) << 3) | (ch & 7));
            } else if (ch >= ZEN_SYNTH_PSG_START && ch < ZEN_SYNTH_PCM_START) {
                psg_note_on_locked(s, ch - ZEN_SYNTH_PSG_START, (double)ev->f0, ev->f1, (double)ev->f2);
            } else if (ch >= ZEN_SYNTH_PCM_START && ch < ZEN_SYNTH_TOTAL_CH) {
                pcm_note_on_locked(s, ch - ZEN_SYNTH_PCM_START, (double)ev->f0, ev->f1, (double)ev->f2);
            }
            break;
        case SYNTH_EV_NOTE_OFF:
            if (ch >= 0 && ch < ZEN_SYNTH_FM_CH) {
                fm_write_reg_locked(s, 0x08, ch & 7);
            } else if (ch >= ZEN_SYNTH_PSG_START && ch < ZEN_SYNTH_PCM_START) {
                psg_note_off_locked(s, ch - ZEN_SYNTH_PSG_START);
            } else if (ch >= ZEN_SYNTH_PCM_START && ch < ZEN_SYNTH_TOTAL_CH) {
                pcm_note_off_locked(s, ch - ZEN_SYNTH_PCM_START);
            }
            break;
        case SYNTH_EV_PITCH:
            if (ch >= 0 && ch < ZEN_SYNTH_FM_CH) {
                fm_set_note_locked(s, ch, (double)ev->f0, (double)ev->f2);
            } else if (ch >= ZEN_SYNTH_PSG_START && ch < ZEN_SYNTH_PCM_START) {
                int pi = ch - ZEN_SYNTH_PSG_START;
                s->psg[pi].base_midi = (double)ev->f0;
                s->psg[pi].detune_cents = (double)ev->f2;
            } else if (ch >= ZEN_SYNTH_PCM_START && ch < ZEN_SYNTH_TOTAL_CH) {
                int ci = ch - ZEN_SYNTH_PCM_START;
                s->pcm[ci].note = (double)ev->f0;
                s->pcm[ci].detune_cents = (double)ev->f2;
            }
            break;
        case SYNTH_EV_PAN:
            if (ch >= 0 && ch < ZEN_SYNTH_TOTAL_CH) {
                float pan = clamp_float(ev->f0, -1.0f, 1.0f);
                s->ch_has_pan_override[ch] = !ev->i0;
                s->ch_pan_override[ch] = pan;
                if (ch < ZEN_SYNTH_FM_CH) {
                    int rl = ev->i0 ? 0 : (pan < -0.33f ? 1 : (pan > 0.33f ? 2 : 3));
                    s->fm_ch_rl[ch] = rl;
                } else if (ch < ZEN_SYNTH_PCM_START) {
                    s->psg[ch - ZEN_SYNTH_PSG_START].pan = pan;
                } else {
                    s->pcm[ch - ZEN_SYNTH_PCM_START].pan = pan;
                }
            }
            break;
        case SYNTH_EV_FM_REG:
            fm_write_reg_locked(s, ev->i0, ev->i1);
            break;
        default:
            break;
    }
}

// ==========================================
// 1サンプル合成コア (ロック保持前提)
// ==========================================
static int synth_any_voice_active_locked(const ZenSynth* s) {
    for (int ch = 0; ch < ZEN_SYNTH_FM_CH; ++ch) {
        if (s->fm_ch_active[ch]) return 1;
    }
    for (int i = 0; i < ZEN_SYNTH_PSG_CH; ++i) {
        if (s->psg[i].active) return 1;
    }
    for (int i = 0; i < ZEN_SYNTH_PCM_CH; ++i) {
        if (s->pcm[i].active) return 1;
    }
    return 0;
}

static void synth_render_sample_locked(ZenSynth* s, float* out_l, float* out_r) {
    int has_lfo = (s->fm_pmd > 0 || s->fm_amd > 0);
    double pm_norm = 0.0;
    double am_norm = 0.0;

    if (has_lfo) {
        s->fm_lfo_phase += s->fm_lfo_inc;
        if (s->fm_lfo_phase >= 1.0) {
            s->fm_lfo_phase -= (double)(int)s->fm_lfo_phase;
            if (s->fm_lfo_wave == 3) {
                uint32_t bit = (s->fm_lfo_lfsr ^ (s->fm_lfo_lfsr >> 3)) & 1u;
                s->fm_lfo_lfsr = (s->fm_lfo_lfsr >> 1) | (bit << 16);
            }
        }
        double lp = s->fm_lfo_phase;
        if (s->fm_lfo_wave == 0) {
            pm_norm = lp * 2.0 - 1.0;
            am_norm = 1.0 - lp;
        } else if (s->fm_lfo_wave == 1) {
            pm_norm = (lp < 0.5) ? 1.0 : -1.0;
            am_norm = (lp < 0.5) ? 1.0 : 0.0;
        } else if (s->fm_lfo_wave == 2) {
            if (lp < 0.25) pm_norm = lp * 4.0;
            else if (lp < 0.75) pm_norm = 2.0 - lp * 4.0;
            else pm_norm = lp * 4.0 - 4.0;
            am_norm = (lp < 0.5) ? (1.0 - lp * 2.0) : (lp * 2.0 - 1.0);
        } else {
            pm_norm = ((double)(s->fm_lfo_lfsr & 0xFFu) / 127.5) - 1.0;
            am_norm = (double)(s->fm_lfo_lfsr & 0xFFu) / 255.0;
        }
    }

    if (s->fm_noise_enable) {
        s->fm_noise_phase += s->fm_noise_inc;
        while (s->fm_noise_phase >= 1.0) {
            s->fm_noise_phase -= 1.0;
            uint32_t bit = (s->fm_noise_lfsr ^ (s->fm_noise_lfsr >> 3)) & 1u;
            s->fm_noise_lfsr = (s->fm_noise_lfsr >> 1) | (bit << 16);
            s->fm_noise_out = ((s->fm_noise_lfsr & 1u) == 1u) ? 1.0 : -1.0;
        }
    }

    double fm_l = 0.0;
    double fm_r = 0.0;

    // --- 1. YM2151 (FM 8ch) ---
    for (int ch = 0; ch < ZEN_SYNTH_FM_CH; ++ch) {
        if (!s->fm_ch_active[ch]) continue;

        int base = ch << 2;
        double pitch_mult = 1.0;
        int pms_idx = s->fm_ch_pms[ch];
        if (has_lfo && pms_idx > 0 && s->fm_pmd > 0) {
            double cents = pm_norm * s_pms_cents[pms_idx] * ((double)s->fm_pmd / 127.0);
            pitch_mult = pow(2.0, cents / 1200.0);
        }

        double am_atten_base = 0.0;
        int ams_idx = s->fm_ch_ams[ch];
        if (has_lfo && ams_idx > 0 && s->fm_amd > 0) {
            am_atten_base = am_norm * ((double)s->fm_amd * 3.0) * s_ams_scale[ams_idx];
        }

        double amp[4] = { 0.0, 0.0, 0.0, 0.0 };
        double ph[4];
        for (int op = 0; op < 4; ++op) {
            int idx = base + op;
            int st = s->fm_op_eg_state[idx];
            if (st != FM_EG_OFF) {
                double lv = s->fm_op_eg_level[idx];
                if (st == FM_EG_ATTACK) {
                    lv -= (lv + 1.0) * s->fm_op_ar_k[idx];
                    if (lv <= 0.0) {
                        lv = 0.0;
                        s->fm_op_eg_state[idx] = FM_EG_DECAY1;
                    }
                    s->fm_op_eg_level[idx] = lv;
                } else if (st == FM_EG_DECAY1) {
                    lv += s->fm_op_d1_step[idx];
                    if (lv >= s->fm_op_d1l_lv[idx]) {
                        lv = s->fm_op_d1l_lv[idx];
                        s->fm_op_eg_state[idx] = FM_EG_DECAY2;
                    }
                    s->fm_op_eg_level[idx] = lv;
                } else if (st == FM_EG_DECAY2) {
                    lv += s->fm_op_d2_step[idx];
                    if (lv >= 1024.0) {
                        s->fm_op_eg_level[idx] = 1024.0;
                        s->fm_op_eg_state[idx] = FM_EG_OFF;
                    } else {
                        s->fm_op_eg_level[idx] = lv;
                    }
                } else {
                    lv += s->fm_op_rr_step[idx];
                    if (lv >= 1024.0) {
                        s->fm_op_eg_level[idx] = 1024.0;
                        s->fm_op_eg_state[idx] = FM_EG_OFF;
                    } else {
                        s->fm_op_eg_level[idx] = lv;
                    }
                }

                if (s->fm_op_eg_state[idx] != FM_EG_OFF) {
                    double at = s->fm_op_eg_level[idx] + (double)(s->fm_op_tl[idx] << 3);
                    if (s->fm_op_ams_en[idx] != 0) at += am_atten_base;
                    int ai = (int)at;
                    if (ai < 0) ai = 0;
                    if (ai < 1024) amp[op] = s_eg_gain_table[ai];
                }
            }

            double cur_ph = s->fm_op_phase[idx] + s->fm_op_phase_inc[idx] * pitch_mult;
            if (cur_ph >= 1.0) cur_ph -= (double)(int)cur_ph;
            s->fm_op_phase[idx] = cur_ph;
            ph[op] = cur_ph;
        }

        if (s->fm_op_eg_state[base]     == FM_EG_OFF &&
            s->fm_op_eg_state[base + 1] == FM_EG_OFF &&
            s->fm_op_eg_state[base + 2] == FM_EG_OFF &&
            s->fm_op_eg_state[base + 3] == FM_EG_OFF) {
            s->fm_ch_active[ch] = 0;
            continue;
        }

        int fb_lv = s->fm_ch_fb[ch];
        double fb_mod = (fb_lv > 0) ? ((s->fm_ch_fb_out1[ch] + s->fm_ch_fb_out2[ch]) * 0.5 * s_fb_scale[fb_lv]) : 0.0;
        double out0 = s_sin_table[(int)((ph[0] + fb_mod) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[0];
        s->fm_ch_fb_out2[ch] = s->fm_ch_fb_out1[ch];
        s->fm_ch_fb_out1[ch] = out0;

        int use_noise = (ch == 7 && s->fm_noise_enable);
        int alg = s->fm_ch_alg[ch];
        double out1, out2, out3, ch_out;

        if (alg == 0) {
            out1 = s_sin_table[(int)((ph[1] + out0 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)((ph[2] + out1 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)((ph[3] + out2 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out3;
        } else if (alg == 1) {
            out1 = s_sin_table[(int)(ph[1] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)((ph[2] + (out0 + out1) * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)((ph[3] + out2 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out3;
        } else if (alg == 2) {
            out1 = s_sin_table[(int)(ph[1] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)((ph[2] + out1 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)((ph[3] + (out0 + out2) * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out3;
        } else if (alg == 3) {
            out1 = s_sin_table[(int)((ph[1] + out0 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)(ph[2] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)((ph[3] + (out1 + out2) * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out3;
        } else if (alg == 4) {
            out1 = s_sin_table[(int)((ph[1] + out0 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)(ph[2] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)((ph[3] + out2 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out1 + out3;
        } else if (alg == 5) {
            double mod0 = out0 * 2.0;
            out1 = s_sin_table[(int)((ph[1] + mod0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)((ph[2] + mod0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)((ph[3] + mod0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out1 + out2 + out3;
        } else if (alg == 6) {
            out1 = s_sin_table[(int)((ph[1] + out0 * 2.0) * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)(ph[2] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)(ph[3] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out1 + out2 + out3;
        } else {
            out1 = s_sin_table[(int)(ph[1] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[1];
            out2 = s_sin_table[(int)(ph[2] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[2];
            out3 = use_noise ? (s->fm_noise_out * amp[3]) : (s_sin_table[(int)(ph[3] * 1024.0) & ZEN_SYNTH_SIN_MASK] * amp[3]);
            ch_out = out0 + out1 + out2 + out3;
        }

        if (!s->track_mute[ch]) {
            double tv = (double)s->track_vol[ch];
            int rl = s->fm_ch_rl[ch];
            if (rl != 0 && tv > 0.0) {
                double scaled = ch_out * tv;
                if (rl & 1) fm_l += scaled;
                if (rl & 2) fm_r += scaled;
            }
        }
    }

    // --- 2. 拡張 PSG (6ch) ---
    double psg_l = 0.0;
    double psg_r = 0.0;
    for (int i = 0; i < ZEN_SYNTH_PSG_CH; ++i) {
        ZenPsgVoice* v = &s->psg[i];
        if (!v->active) continue;

        v->elapsed += s->inv_sr;

        // ADSR エンベロープ更新
        if (v->eg_state == PSG_EG_ATTACK) {
            float peak = 1.0f + v->punch;
            v->env += peak / (float)(v->attack * (double)s->sample_rate);
            if (v->env >= peak) {
                v->env = peak;
                if (v->decay <= 0.0005f) {
                    v->env = v->sustain;
                    v->eg_state = PSG_EG_SUSTAIN;
                } else {
                    v->eg_state = PSG_EG_DECAY;
                }
            }
        } else if (v->eg_state == PSG_EG_DECAY) {
            float peak = 1.0f + v->punch;
            v->env -= (peak - v->sustain) / (float)(v->decay * (double)s->sample_rate);
            if (v->env <= v->sustain) {
                v->env = v->sustain;
                v->eg_state = PSG_EG_SUSTAIN;
            }
        } else if (v->eg_state == PSG_EG_SUSTAIN) {
            v->env = v->sustain;
        } else if (v->eg_state == PSG_EG_RELEASE) {
            v->env -= v->rel_start / (float)(v->release * (double)s->sample_rate);
            if (v->env <= 0.0f) {
                v->env = 0.0f;
                v->eg_state = PSG_EG_OFF;
                v->active = 0;
                continue;
            }
        } else {
            v->active = 0;
            continue;
        }

        // ピッチスイープ / アルペジオ / ビブラート
        v->pitch_offset += v->pitch_vel * s->inv_sr;
        v->pitch_vel += v->pitch_accel * s->inv_sr;

        double arp_semi = 0.0;
        if (v->arp_count > 0 && v->arp_speed > 0.0f) {
            int idx = (int)floor(v->elapsed * (double)v->arp_speed) % v->arp_count;
            if (idx < 0) idx += v->arp_count;
            arp_semi = (double)v->arp_notes[idx];
        }

        double vib_cents = 0.0;
        if (v->vib_depth != 0.0f && v->vib_speed > 0.0f && v->elapsed >= (double)v->vib_delay) {
            double vt = v->elapsed - (double)v->vib_delay;
            double vph = vt * (double)v->vib_speed;
            vph -= floor(vph);
            double vsin = s_sin_table[(int)(vph * 1024.0) & ZEN_SYNTH_SIN_MASK];
            vib_cents = (double)v->vib_depth * vsin;
        }

        double eff_midi = v->base_midi + (double)s->transpose + (v->detune_cents + vib_cents) / 100.0 + v->pitch_offset + arp_semi;
        if (eff_midi < -24.0) eff_midi = -24.0;
        if (eff_midi > 140.0) eff_midi = 140.0;
        double freq_hz = 440.0 * pow(2.0, (eff_midi - 69.0) / 12.0);

        v->phase += freq_hz * s->inv_sr;
        if (v->phase >= 1.0) v->phase -= floor(v->phase);

        // デューティ & PWM
        v->cur_duty = clamp_float(v->cur_duty + v->duty_sweep * (float)s->inv_sr, 0.05f, 0.95f);
        float eff_duty = v->cur_duty;
        if (v->pwm_depth != 0.0f && v->pwm_speed > 0.0f) {
            double pph = v->elapsed * (double)v->pwm_speed;
            pph -= floor(pph);
            double psin = s_sin_table[(int)(pph * 1024.0) & ZEN_SYNTH_SIN_MASK];
            eff_duty = clamp_float(eff_duty + v->pwm_depth * (float)psin, 0.05f, 0.95f);
        }

        double ph = v->phase;
        float raw = 0.0f;
        if (v->wave == PSG_WAVE_SQUARE) {
            raw = (ph < (double)eff_duty) ? 1.0f : -1.0f;
        } else if (v->wave == PSG_WAVE_TRIANGLE) {
            raw = (ph < 0.5) ? (float)(4.0 * ph - 1.0) : (float)(3.0 - 4.0 * ph);
        } else if (v->wave == PSG_WAVE_SAWTOOTH) {
            raw = (float)(2.0 * ph - 1.0);
        } else if (v->wave == PSG_WAVE_SINE) {
            raw = (float)s_sin_table[(int)(ph * 1024.0) & ZEN_SYNTH_SIN_MASK];
        } else if (v->wave == PSG_WAVE_NOISE) {
            // 音階に緩やかに追従しつつ高域のホワイトノイズ
            v->noise_phase += (freq_hz * 32.0) * s->inv_sr;
            if (v->noise_phase >= 1.0) {
                while (v->noise_phase >= 1.0) {
                    v->noise_phase -= 1.0;
                    uint32_t bit = (v->lfsr ^ (v->lfsr >> 1)) & 1u;
                    v->lfsr = ((v->lfsr >> 1) | (bit << 14)) & 0x7FFFu;
                    if (v->lfsr == 0) v->lfsr = 0x4001u;
                }
                v->noise_out = ((v->lfsr & 1u) != 0) ? 1.0f : -1.0f;
            }
            raw = v->noise_out;
        } else {
            // PSG_WAVE_PERIODIC_NOISE: 短周期帰還 LFSR を音程の16倍クロックで駆動
            v->noise_phase += (freq_hz * 16.0) * s->inv_sr;
            if (v->noise_phase >= 1.0) {
                while (v->noise_phase >= 1.0) {
                    v->noise_phase -= 1.0;
                    uint32_t bit = (v->lfsr ^ (v->lfsr >> 6)) & 1u;
                    v->lfsr = ((v->lfsr >> 1) | (bit << 14)) & 0x7FFFu;
                    if (v->lfsr == 0) v->lfsr = 0x4001u;
                }
                v->noise_out = ((v->lfsr & 1u) != 0) ? 1.0f : -1.0f;
            }
            raw = v->noise_out;
        }

        if (v->lpf_cutoff < 19000.0f) {
            v->lpf_val += (raw - v->lpf_val) * v->lpf_alpha;
            raw = v->lpf_val;
        }

        int ch = ZEN_SYNTH_PSG_START + i;
        if (!s->track_mute[ch]) {
            float tv = s->track_vol[ch];
            if (tv > 0.0f) {
                double amp = (double)raw * (double)v->env * (double)v->velocity * (double)v->patch_vol * (double)tv;
                float pan = clamp_float(v->pan, -1.0f, 1.0f);
                double gl = (pan > 0.0f) ? (1.0 - (double)pan) : 1.0;
                double gr = (pan < 0.0f) ? (1.0 + (double)pan) : 1.0;
                psg_l += amp * gl;
                psg_r += amp * gr;
            }
        }
    }

    // --- 3. 同期 PCM (4ch) ---
    double pcm_l = 0.0;
    double pcm_r = 0.0;
    for (int i = 0; i < ZEN_SYNTH_PCM_CH; ++i) {
        ZenPcmVoice* v = &s->pcm[i];
        if (!v->active || !v->pcm || v->pcm->frame_count == 0) continue;

        if (v->eg_state == PCM_EG_ATTACK) {
            v->env += 1.0f / (float)(v->attack * (double)s->sample_rate);
            if (v->env >= 1.0f) {
                v->env = 1.0f;
                v->eg_state = PCM_EG_PLAYING;
            }
        } else if (v->eg_state == PCM_EG_RELEASE) {
            v->env -= v->rel_start / (float)(v->release * (double)s->sample_rate);
            if (v->env <= 0.0f) {
                v->env = 0.0f;
                v->eg_state = PCM_EG_OFF;
                v->active = 0;
                continue;
            }
        } else if (v->eg_state == PCM_EG_OFF) {
            v->active = 0;
            continue;
        }

        const ZenSynthPcm* buf = v->pcm;
        uint32_t fc = buf->frame_count;

        if (v->loop && v->loop_end > v->loop_start && v->loop_end <= fc) {
            double loop_len = (double)(v->loop_end - v->loop_start);
            if (v->pos >= (double)v->loop_end) {
                v->pos = (double)v->loop_start + fmod(v->pos - (double)v->loop_start, loop_len);
            }
        } else if (v->pos >= (double)fc) {
            v->active = 0;
            v->eg_state = PCM_EG_OFF;
            continue;
        }

        uint32_t idx0 = (uint32_t)v->pos;
        if (idx0 >= fc) idx0 = fc - 1;
        uint32_t idx1 = idx0 + 1;
        if (v->loop && v->loop_end > v->loop_start && idx1 >= v->loop_end) {
            idx1 = v->loop_start;
        } else if (idx1 >= fc) {
            idx1 = fc - 1;
        }
        float frac = (float)(v->pos - (double)idx0);

        float sl, sr_sample;
        if (buf->channels == 1) {
            float a = buf->frames[idx0];
            float b = buf->frames[idx1];
            sl = sr_sample = a + (b - a) * frac;
        } else {
            float a0 = buf->frames[idx0 * 2];
            float b0 = buf->frames[idx1 * 2];
            float a1 = buf->frames[idx0 * 2 + 1];
            float b1 = buf->frames[idx1 * 2 + 1];
            sl = a0 + (b0 - a0) * frac;
            sr_sample = a1 + (b1 - a1) * frac;
        }

        double ratio = 1.0;
        if (v->pitch_track) {
            double eff_note = v->note + (double)s->transpose + v->detune_cents / 100.0;
            ratio = pow(2.0, (eff_note - v->base_note) / 12.0);
        }
        v->pos += ((double)buf->sample_rate * s->inv_sr) * ratio;

        int ch = ZEN_SYNTH_PCM_START + i;
        if (!s->track_mute[ch]) {
            float tv = s->track_vol[ch];
            if (tv > 0.0f) {
                double amp = (double)v->env * (double)v->velocity * (double)v->patch_vol * (double)tv;
                float pan = clamp_float(v->pan, -1.0f, 1.0f);
                double gl = (pan > 0.0f) ? (1.0 - (double)pan) : 1.0;
                double gr = (pan < 0.0f) ? (1.0 + (double)pan) : 1.0;
                pcm_l += (double)sl * amp * gl;
                pcm_r += (double)sr_sample * amp * gr;
            }
        }
    }

    double g = (double)s->gain;
    double mix_l = fm_l * (0.25 * g) + psg_l * (0.20 * g) + pcm_l * (0.85 * g);
    double mix_r = fm_r * (0.25 * g) + psg_r * (0.20 * g) + pcm_r * (0.85 * g);

    if (mix_l < -1.0) mix_l = -1.0;
    else if (mix_l > 1.0) mix_l = 1.0;
    if (mix_r < -1.0) mix_r = -1.0;
    else if (mix_r > 1.0) mix_r = 1.0;

    float fl = (float)mix_l;
    float fr = (float)mix_r;
    *out_l = fl;
    *out_r = fr;

    s->scope_buf[s->scope_pos] = (fl + fr) * 0.5f;
    s->scope_pos = (s->scope_pos + 1u) & (ZEN_SYNTH_SCOPE_SIZE - 1u);
}

static uint32_t synth_render_frames_locked(ZenSynth* s, float* out_lr, uint32_t frames, int is_realtime) {
    uint32_t written = 0;
    double dt = s->inv_sr * s->tempo_scale;
    if (dt < 0.0) dt = 0.0;

    for (uint32_t f = 0; f < frames; ++f) {
        if (is_realtime && s->events_count > 0 && !s->seq_playing) {
            break;
        }

        if (s->events_count > 0 && s->seq_playing) {
            while (s->event_cursor < s->events_count &&
                   s->events[s->event_cursor].time <= s->song_time) {
                synth_apply_event_locked(s, &s->events[s->event_cursor]);
                s->event_cursor++;
            }

            if (s->looping) {
                double le = (s->has_loop && s->loop_end > s->loop_start) ? s->loop_end : s->duration;
                double ls = (s->has_loop && s->loop_end > s->loop_start) ? s->loop_start : 0.0;
                if (le > ls && s->song_time >= le) {
                    double span = le - ls;
                    s->song_time = ls + fmod(s->song_time - ls, span);
                    s->event_cursor = s->loop_event_cursor;
                    while (s->event_cursor < s->events_count &&
                           s->events[s->event_cursor].time <= s->song_time) {
                        synth_apply_event_locked(s, &s->events[s->event_cursor]);
                        s->event_cursor++;
                    }
                }
            } else {
                if (s->song_time >= s->duration) {
                    if (is_realtime &&
                        (!synth_any_voice_active_locked(s) || s->song_time >= s->duration + 2.0)) {
                        s->seq_playing = 0;
                        break;
                    }
                }
            }
        }

        float l = 0.0f, r = 0.0f;
        synth_render_sample_locked(s, &l, &r);
        out_lr[f * 2] = l;
        out_lr[f * 2 + 1] = r;
        written++;

        if (s->events_count > 0 && s->seq_playing) {
            s->song_time += dt;
        }
    }

    return written;
}

// ==========================================
// miniaudio カスタムデータソース コールバック
// ==========================================
static ma_result synth_ds_on_read(ma_data_source* pDataSource, void* pFramesOut, ma_uint64 frameCount, ma_uint64* pFramesRead) {
    ZenSynth* s = (ZenSynth*)pDataSource;
    float* out = (float*)pFramesOut;
    if (!s || !out) {
        if (pFramesRead) *pFramesRead = 0;
        return MA_INVALID_ARGS;
    }

    synth_lock(s);

    if (s->paused) {
        memset(out, 0, (size_t)frameCount * 2 * sizeof(float));
        if (pFramesRead) *pFramesRead = frameCount;
        synth_unlock(s);
        return MA_SUCCESS;
    }

    if (s->events_count > 0) {
        if (!s->seq_playing) {
            if (pFramesRead) *pFramesRead = 0;
            synth_unlock(s);
            return MA_AT_END;
        }
        uint32_t got = synth_render_frames_locked(s, out, (uint32_t)frameCount, 1);
        if (pFramesRead) *pFramesRead = (ma_uint64)got;
        synth_unlock(s);
        return (got == 0) ? MA_AT_END : MA_SUCCESS;
    } else {
        if (!s->live_active) {
            memset(out, 0, (size_t)frameCount * 2 * sizeof(float));
            if (pFramesRead) *pFramesRead = frameCount;
            synth_unlock(s);
            return MA_SUCCESS;
        }
        uint32_t got = synth_render_frames_locked(s, out, (uint32_t)frameCount, 1);
        if (pFramesRead) *pFramesRead = (ma_uint64)got;
        synth_unlock(s);
        return MA_SUCCESS;
    }
}

static ma_result synth_ds_on_seek(ma_data_source* pDataSource, ma_uint64 frameIndex) {
    ZenSynth* s = (ZenSynth*)pDataSource;
    if (!s) return MA_INVALID_ARGS;
    synth_lock(s);
    double target = (double)frameIndex * s->inv_sr;
    if (target < 0.0) target = 0.0;
    s->song_time = target;
    s->event_cursor = 0;
    while (s->event_cursor < s->events_count && s->events[s->event_cursor].time < target) {
        s->event_cursor++;
    }
    synth_unlock(s);
    return MA_SUCCESS;
}

static ma_result synth_ds_on_get_data_format(ma_data_source* pDataSource, ma_format* pFormat, ma_uint32* pChannels, ma_uint32* pSampleRate, ma_channel* pChannelMap, size_t channelMapCap) {
    ZenSynth* s = (ZenSynth*)pDataSource;
    if (pFormat) *pFormat = ma_format_f32;
    if (pChannels) *pChannels = 2;
    if (pSampleRate) *pSampleRate = s ? (ma_uint32)s->sample_rate : 44100;
    if (pChannelMap) {
        ma_channel_map_init_standard(ma_standard_channel_map_default, pChannelMap, channelMapCap, 2);
    }
    return MA_SUCCESS;
}

static ma_result synth_ds_on_get_cursor(ma_data_source* pDataSource, ma_uint64* pCursor) {
    ZenSynth* s = (ZenSynth*)pDataSource;
    if (!s || !pCursor) return MA_INVALID_ARGS;
    synth_lock(s);
    *pCursor = (ma_uint64)(s->song_time * (double)s->sample_rate);
    synth_unlock(s);
    return MA_SUCCESS;
}

static ma_result synth_ds_on_get_length(ma_data_source* pDataSource, ma_uint64* pLength) {
    ZenSynth* s = (ZenSynth*)pDataSource;
    if (!s || !pLength) return MA_INVALID_ARGS;
    synth_lock(s);
    *pLength = (s->events_count > 0) ? (ma_uint64)(s->duration * (double)s->sample_rate) : 0;
    synth_unlock(s);
    return MA_SUCCESS;
}

static ma_result synth_ds_on_set_looping(ma_data_source* pDataSource, ma_bool32 isLooping) {
    ZenSynth* s = (ZenSynth*)pDataSource;
    if (!s) return MA_INVALID_ARGS;
    synth_lock(s);
    s->looping = isLooping ? 1 : 0;
    synth_unlock(s);
    return MA_SUCCESS;
}

static ma_data_source_vtable g_synth_ds_vtable = {
    synth_ds_on_read,
    synth_ds_on_seek,
    synth_ds_on_get_data_format,
    synth_ds_on_get_cursor,
    synth_ds_on_get_length,
    synth_ds_on_set_looping,
    MA_DATA_SOURCE_SELF_MANAGED_RANGE_AND_LOOP_POINT
};

// ==========================================
// ライフサイクル & 終了管理
// ==========================================
void zen__synth_shutdown_all(void) {
    ZenSynth* cur = s_synth_head;
    while (cur) {
        if (cur->sound_initialized) {
            ma_sound_uninit(&cur->sound);
            cur->sound_initialized = 0;
        }
        cur = cur->next;
    }
}

ZenSynth* zen_synth_create(int sample_rate, double clock_hz) {
    synth_init_tables();

    ma_engine* engine = (ma_engine*)zen__audio_get_engine();
    if (!engine) {
        return NULL;
    }

    int sr = (sample_rate > 0) ? sample_rate : 44100;
    double clk = (clock_hz > 0.0) ? clock_hz : ZEN_SYNTH_DEFAULT_CLOCK;

    ZenSynth* s = (ZenSynth*)calloc(1, sizeof(ZenSynth));
    if (!s) {
        return NULL;
    }

    s->sample_rate = sr;
    s->inv_sr = 1.0 / (double)sr;
    s->clock = clk;
    s->clock_scale = clk / ZEN_SYNTH_DEFAULT_CLOCK;
    s->eg_ticks_per_sample = (clk / 192.0) * s->inv_sr;
    s->volume = 1.0f;
    s->gain = 0.85f;
    s->tempo_scale = 1.0;
    s->transpose = 0;

    for (int ch = 0; ch < ZEN_SYNTH_TOTAL_CH; ++ch) {
        s->track_mute[ch] = 0;
        s->track_vol[ch] = 1.0f;
    }
    synth_reset_voices_locked(s);

#ifndef MA_NO_THREADING
    if (ma_mutex_init(&s->lock) != MA_SUCCESS) {
        free(s);
        return NULL;
    }
    s->lock_initialized = 1;
#endif

    ma_data_source_config ds_cfg = ma_data_source_config_init();
    ds_cfg.vtable = &g_synth_ds_vtable;
    if (ma_data_source_init(&ds_cfg, &s->ds_base) != MA_SUCCESS) {
#ifndef MA_NO_THREADING
        ma_mutex_uninit(&s->lock);
#endif
        free(s);
        return NULL;
    }

    if (ma_sound_init_from_data_source(engine, (ma_data_source*)&s->ds_base, 0, NULL, &s->sound) != MA_SUCCESS) {
        ma_data_source_uninit(&s->ds_base);
#ifndef MA_NO_THREADING
        ma_mutex_uninit(&s->lock);
#endif
        free(s);
        return NULL;
    }
    s->sound_initialized = 1;

    s->prev = NULL;
    s->next = s_synth_head;
    if (s_synth_head) s_synth_head->prev = s;
    s_synth_head = s;

    return s;
}

void zen_synth_destroy(ZenSynth* synth) {
    if (!synth) return;

    // 必ずロック外で ma_sound_uninit を完了させ、オーディオスレッドを停止する
    if (synth->sound_initialized && zen__audio_is_initialized()) {
        ma_sound_uninit(&synth->sound);
        synth->sound_initialized = 0;
    }

    if (synth->prev) synth->prev->next = synth->next;
    else if (s_synth_head == synth) s_synth_head = synth->next;
    if (synth->next) synth->next->prev = synth->prev;
    synth->prev = NULL;
    synth->next = NULL;

    ma_data_source_uninit(&synth->ds_base);
#ifndef MA_NO_THREADING
    if (synth->lock_initialized) {
        ma_mutex_uninit(&synth->lock);
        synth->lock_initialized = 0;
    }
#endif

    for (uint32_t i = 0; i < synth->patches_count; ++i) {
        if (synth->patches[i].kind == SYNTH_PATCH_PCM && synth->patches[i].u.pcm.pcm) {
            zen_synth_pcm_release(synth->patches[i].u.pcm.pcm);
        }
    }
    free(synth->patches);
    free(synth->events);
    free(synth->offline_pcm);
    free(synth);
}

void zen_synth_reset(ZenSynth* synth) {
    if (!synth) return;
    synth_lock(synth);
    synth->song_time = 0.0;
    synth->event_cursor = 0;
    synth_reset_voices_locked(synth);
    synth_unlock(synth);
}

// ==========================================
// 再生制御 & 基本プロパティ
// ==========================================
void zen_synth_play(ZenSynth* synth) {
    if (!synth) return;
    synth_lock(synth);
    synth->paused = 0;
    if (synth->events_count > 0) {
        synth->song_time = 0.0;
        synth->event_cursor = 0;
        synth->seq_playing = 1;
        synth_reset_voices_locked(synth);
    } else {
        synth->live_active = 1;
    }
    synth_unlock(synth);

    if (synth->sound_initialized) {
        ma_sound_seek_to_pcm_frame(&synth->sound, 0);
        ma_sound_start(&synth->sound);
    }
}

void zen_synth_stop(ZenSynth* synth) {
    if (!synth) return;
    if (synth->sound_initialized) {
        ma_sound_stop(&synth->sound);
        ma_sound_seek_to_pcm_frame(&synth->sound, 0);
    }
    synth_lock(synth);
    synth->paused = 0;
    synth->seq_playing = 0;
    synth->live_active = 0;
    synth->song_time = 0.0;
    synth->event_cursor = 0;
    synth_reset_voices_locked(synth);
    synth_unlock(synth);
}

void zen_synth_pause(ZenSynth* synth) {
    if (!synth) return;
    if (synth->sound_initialized) {
        ma_sound_stop(&synth->sound);
    }
    synth_lock(synth);
    if ((synth->events_count > 0 && synth->seq_playing) ||
        (synth->events_count == 0 && synth->live_active)) {
        synth->paused = 1;
    }
    synth_unlock(synth);
}

void zen_synth_resume(ZenSynth* synth) {
    if (!synth) return;
    int need_start = 0;
    synth_lock(synth);
    if (synth->paused) {
        synth->paused = 0;
        need_start = 1;
    }
    synth_unlock(synth);
    if (need_start && synth->sound_initialized) {
        ma_sound_start(&synth->sound);
    }
}

int zen_synth_is_playing(const ZenSynth* synth) {
    if (!synth || !synth->sound_initialized) return 0;
    if (!ma_sound_is_playing(&synth->sound)) return 0;
    if (synth->paused) return 0;
    if (synth->events_count > 0) {
        return synth->seq_playing ? 1 : 0;
    }
    return synth->live_active ? 1 : 0;
}

void zen_synth_set_volume(ZenSynth* synth, float volume) {
    if (!synth) return;
    synth->volume = volume;
    if (synth->sound_initialized) {
        ma_sound_set_volume(&synth->sound, volume);
    }
}

float zen_synth_get_volume(const ZenSynth* synth) {
    if (!synth) return 0.0f;
    if (synth->sound_initialized) {
        return ma_sound_get_volume(&synth->sound);
    }
    return synth->volume;
}

void zen_synth_set_gain(ZenSynth* synth, float gain) {
    if (!synth) return;
    synth_lock(synth);
    synth->gain = gain;
    synth_unlock(synth);
}

void zen_synth_set_looping(ZenSynth* synth, int looping) {
    if (!synth) return;
    synth_lock(synth);
    synth->looping = looping ? 1 : 0;
    synth_unlock(synth);
}

int zen_synth_is_looping(const ZenSynth* synth) {
    return synth ? (synth->looping ? 1 : 0) : 0;
}

void zen_synth_seek(ZenSynth* synth, double seconds) {
    if (!synth) return;
    double target = seconds < 0.0 ? 0.0 : seconds;
    synth_lock(synth);
    if (synth->duration > 0.0 && target > synth->duration) {
        target = synth->duration;
    }
    synth_reset_voices_locked(synth);
    synth->song_time = target;
    synth->event_cursor = 0;
    while (synth->event_cursor < synth->events_count &&
           synth->events[synth->event_cursor].time < target) {
        const ZenSynthEvent* ev = &synth->events[synth->event_cursor];
        if (ev->type == SYNTH_EV_PATCH || ev->type == SYNTH_EV_PAN || ev->type == SYNTH_EV_FM_REG) {
            if (ev->type != SYNTH_EV_FM_REG || ev->i0 != 0x08) {
                synth_apply_event_locked(synth, ev);
            }
        }
        synth->event_cursor++;
    }
    synth_unlock(synth);
}

double zen_synth_get_time(const ZenSynth* synth) {
    return synth ? synth->song_time : 0.0;
}

double zen_synth_get_duration(const ZenSynth* synth) {
    return synth ? synth->duration : 0.0;
}

int zen_synth_get_sample_rate(const ZenSynth* synth) {
    return synth ? synth->sample_rate : 44100;
}

// ==========================================
// 動的コントロール
// ==========================================
void zen_synth_set_tempo_scale(ZenSynth* synth, double scale) {
    if (!synth) return;
    double sc = scale;
    if (sc < 0.05) sc = 0.05;
    if (sc > 8.0) sc = 8.0;
    synth_lock(synth);
    synth->tempo_scale = sc;
    synth_unlock(synth);
}

double zen_synth_get_tempo_scale(const ZenSynth* synth) {
    return synth ? synth->tempo_scale : 1.0;
}

void zen_synth_set_transpose(ZenSynth* synth, int semitones) {
    if (!synth) return;
    int tr = clamp_int(semitones, -48, 48);
    synth_lock(synth);
    synth->transpose = tr;
    synth_unlock(synth);
}

int zen_synth_get_transpose(const ZenSynth* synth) {
    return synth ? synth->transpose : 0;
}

void zen_synth_set_track_mute(ZenSynth* synth, int ch, int muted) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return;
    synth_lock(synth);
    synth->track_mute[ch] = muted ? 1 : 0;
    synth_unlock(synth);
}

int zen_synth_get_track_mute(const ZenSynth* synth, int ch) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return 0;
    return synth->track_mute[ch];
}

void zen_synth_set_track_volume(ZenSynth* synth, int ch, float volume) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return;
    float v = volume < 0.0f ? 0.0f : volume;
    synth_lock(synth);
    synth->track_vol[ch] = v;
    synth_unlock(synth);
}

float zen_synth_get_track_volume(const ZenSynth* synth, int ch) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return 1.0f;
    return synth->track_vol[ch];
}

// ==========================================
// パッチ登録
// ==========================================
static int synth_push_patch(ZenSynth* s, const ZenSynthPatchEntry* entry) {
    synth_lock(s);
    if (s->patches_count >= s->patches_cap) {
        uint32_t new_cap = s->patches_cap ? s->patches_cap * 2 : 16;
        ZenSynthPatchEntry* next = (ZenSynthPatchEntry*)realloc(s->patches, new_cap * sizeof(ZenSynthPatchEntry));
        if (!next) {
            synth_unlock(s);
            return -1;
        }
        s->patches = next;
        s->patches_cap = new_cap;
    }
    int id = (int)s->patches_count;
    s->patches[s->patches_count++] = *entry;
    synth_unlock(s);
    return id;
}

void zen_synth_clear_patches(ZenSynth* synth) {
    if (!synth) return;
    synth_lock(synth);
    for (uint32_t i = 0; i < synth->patches_count; ++i) {
        if (synth->patches[i].kind == SYNTH_PATCH_PCM && synth->patches[i].u.pcm.pcm) {
            zen_synth_pcm_release(synth->patches[i].u.pcm.pcm);
        }
    }
    synth->patches_count = 0;
    for (int i = 0; i < ZEN_SYNTH_FM_CH; ++i) synth->fm_ch_patch_id[i] = -1;
    for (int i = 0; i < ZEN_SYNTH_PSG_CH; ++i) synth->psg_patch_id[i] = -1;
    for (int i = 0; i < ZEN_SYNTH_PCM_CH; ++i) synth->pcm_patch_id[i] = -1;
    synth_unlock(synth);
}

void zen_synth_stage_fm_header(int alg, int fb, int pan_rl, int pms, int ams, int lfo_freq, int lfo_wave, int pmd, int amd, int noise_en, int noise_freq) {
    memset(&s_stage_fm, 0, sizeof(s_stage_fm));
    s_stage_fm.alg = clamp_int(alg, 0, 7);
    s_stage_fm.fb = clamp_int(fb, 0, 7);
    s_stage_fm.pan_rl = pan_rl & 0xC0;
    s_stage_fm.pms = clamp_int(pms, 0, 7);
    s_stage_fm.ams = clamp_int(ams, 0, 3);
    s_stage_fm.lfo_freq = clamp_int(lfo_freq, 0, 255);
    s_stage_fm.lfo_wave = clamp_int(lfo_wave, 0, 3);
    s_stage_fm.pmd = clamp_int(pmd, 0, 127);
    s_stage_fm.amd = clamp_int(amd, 0, 127);
    s_stage_fm.noise_en = noise_en ? 1 : 0;
    s_stage_fm.noise_freq = clamp_int(noise_freq, 0, 31);
}

void zen_synth_stage_fm_op(int op_idx, int ar, int d1r, int d2r, int rr, int d1l, int tl, int ks, int mul, int dt1, int dt2, int ams_en) {
    if (op_idx < 0 || op_idx >= 4) return;
    ZenFmOpParam* o = &s_stage_fm.ops[op_idx];
    o->ar = clamp_int(ar, 0, 31);
    o->d1r = clamp_int(d1r, 0, 31);
    o->d2r = clamp_int(d2r, 0, 31);
    o->rr = clamp_int(rr, 0, 15);
    o->d1l = clamp_int(d1l, 0, 15);
    o->tl = clamp_int(tl, 0, 127);
    o->ks = clamp_int(ks, 0, 3);
    o->mul = clamp_int(mul, 0, 15);
    o->dt1 = clamp_int(dt1, 0, 7);
    o->dt2 = clamp_int(dt2, 0, 3);
    o->ams_en = ams_en ? 1 : 0;
}

int zen_synth_register_fm_patch(ZenSynth* synth) {
    if (!synth) return -1;
    ZenSynthPatchEntry entry;
    memset(&entry, 0, sizeof(entry));
    entry.kind = SYNTH_PATCH_FM;
    entry.u.fm = s_stage_fm;
    return synth_push_patch(synth, &entry);
}

void zen_synth_stage_psg_wave(int wave, float duty, float duty_sweep, float pwm_depth, float pwm_speed, float lpf_cutoff, float pan, float volume) {
    memset(&s_stage_psg, 0, sizeof(s_stage_psg));
    s_stage_psg.wave = clamp_int(wave, 0, 5);
    s_stage_psg.duty = clamp_float(duty, 0.05f, 0.95f);
    s_stage_psg.duty_sweep = duty_sweep;
    s_stage_psg.pwm_depth = pwm_depth;
    s_stage_psg.pwm_speed = pwm_speed;
    s_stage_psg.lpf_cutoff = lpf_cutoff;
    s_stage_psg.pan = clamp_float(pan, -1.0f, 1.0f);
    s_stage_psg.volume = volume;
}

void zen_synth_stage_psg_env(float attack, float decay, float sustain, float release, float punch) {
    s_stage_psg.attack = attack;
    s_stage_psg.decay = decay;
    s_stage_psg.sustain = clamp_float(sustain, 0.0f, 1.0f);
    s_stage_psg.release = release;
    s_stage_psg.punch = punch;
}

void zen_synth_stage_psg_mod(float pitch_sweep, float pitch_accel, float vib_depth, float vib_speed, float vib_delay, float arp_speed) {
    s_stage_psg.pitch_sweep = pitch_sweep;
    s_stage_psg.pitch_accel = pitch_accel;
    s_stage_psg.vib_depth = vib_depth;
    s_stage_psg.vib_speed = vib_speed;
    s_stage_psg.vib_delay = vib_delay;
    s_stage_psg.arp_speed = arp_speed;
}

void zen_synth_stage_psg_arp(int count, int n0, int n1, int n2, int n3, int n4, int n5, int n6, int n7) {
    s_stage_psg.arp_count = clamp_int(count, 0, ZEN_SYNTH_ARP_MAX);
    s_stage_psg.arp_notes[0] = n0;
    s_stage_psg.arp_notes[1] = n1;
    s_stage_psg.arp_notes[2] = n2;
    s_stage_psg.arp_notes[3] = n3;
    s_stage_psg.arp_notes[4] = n4;
    s_stage_psg.arp_notes[5] = n5;
    s_stage_psg.arp_notes[6] = n6;
    s_stage_psg.arp_notes[7] = n7;
}

int zen_synth_register_psg_patch(ZenSynth* synth) {
    if (!synth) return -1;
    ZenSynthPatchEntry entry;
    memset(&entry, 0, sizeof(entry));
    entry.kind = SYNTH_PATCH_PSG;
    entry.u.psg = s_stage_psg;
    return synth_push_patch(synth, &entry);
}

int zen_synth_register_pcm_patch(ZenSynth* synth, ZenSynthPcm* pcm, float base_note, int pitch_track, int loop, int loop_start, int loop_end, float attack, float release, int one_shot, float pan, float volume) {
    if (!synth || !pcm) return -1;
    zen_synth_pcm_retain(pcm);

    uint32_t ls = (loop_start > 0) ? (uint32_t)loop_start : 0u;
    uint32_t le = (loop_end > 0 && (uint32_t)loop_end <= pcm->frame_count) ? (uint32_t)loop_end : pcm->frame_count;
    if (ls >= le) ls = 0;

    ZenSynthPatchEntry entry;
    memset(&entry, 0, sizeof(entry));
    entry.kind = SYNTH_PATCH_PCM;
    entry.u.pcm.pcm = pcm;
    entry.u.pcm.base_note = base_note;
    entry.u.pcm.pitch_track = pitch_track ? 1 : 0;
    entry.u.pcm.loop = loop ? 1 : 0;
    entry.u.pcm.loop_start = ls;
    entry.u.pcm.loop_end = le;
    entry.u.pcm.attack = attack;
    entry.u.pcm.release = release;
    entry.u.pcm.one_shot = one_shot ? 1 : 0;
    entry.u.pcm.pan = clamp_float(pan, -1.0f, 1.0f);
    entry.u.pcm.volume = volume;

    int id = synth_push_patch(synth, &entry);
    if (id < 0) {
        zen_synth_pcm_release(pcm);
    }
    return id;
}

// ==========================================
// シーケンサ登録
// ==========================================
static void synth_push_event(ZenSynth* s, const ZenSynthEvent* ev_in) {
    synth_lock(s);
    if (s->events_count >= s->events_cap) {
        uint32_t new_cap = s->events_cap ? s->events_cap * 2 : 128;
        ZenSynthEvent* next = (ZenSynthEvent*)realloc(s->events, new_cap * sizeof(ZenSynthEvent));
        if (!next) {
            synth_unlock(s);
            return;
        }
        s->events = next;
        s->events_cap = new_cap;
    }
    ZenSynthEvent ev = *ev_in;
    ev.order = s->next_event_order++;
    if (ev.time < 0.0) ev.time = 0.0;
    s->events[s->events_count++] = ev;
    synth_unlock(s);
}

void zen_synth_seq_clear(ZenSynth* synth) {
    if (!synth) return;
    synth_lock(synth);
    synth->events_count = 0;
    synth->next_event_order = 0;
    synth->event_cursor = 0;
    synth->loop_event_cursor = 0;
    synth->duration = 0.0;
    synth->has_loop = 0;
    synth->loop_start = 0.0;
    synth->loop_end = 0.0;
    synth->song_time = 0.0;
    synth->seq_playing = 0;
    synth_unlock(synth);
}

void zen_synth_seq_add_patch_event(ZenSynth* synth, double time, int ch, int patch_id, float velocity, int apply_global) {
    if (!synth) return;
    ZenSynthEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.time = time;
    ev.type = SYNTH_EV_PATCH;
    ev.ch = ch;
    ev.i0 = patch_id;
    ev.i1 = apply_global ? 1 : 0;
    ev.f0 = velocity;
    synth_push_event(synth, &ev);
}

void zen_synth_seq_add_note_on(ZenSynth* synth, double time, int ch, float midi_note, float velocity, float detune_cents, int slot_mask) {
    if (!synth) return;
    ZenSynthEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.time = time;
    ev.type = SYNTH_EV_NOTE_ON;
    ev.ch = ch;
    ev.i0 = slot_mask;
    ev.f0 = midi_note;
    ev.f1 = velocity;
    ev.f2 = detune_cents;
    synth_push_event(synth, &ev);
}

void zen_synth_seq_add_note_off(ZenSynth* synth, double time, int ch) {
    if (!synth) return;
    ZenSynthEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.time = time;
    ev.type = SYNTH_EV_NOTE_OFF;
    ev.ch = ch;
    synth_push_event(synth, &ev);
}

void zen_synth_seq_add_pitch(ZenSynth* synth, double time, int ch, float midi_note, float detune_cents) {
    if (!synth) return;
    ZenSynthEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.time = time;
    ev.type = SYNTH_EV_PITCH;
    ev.ch = ch;
    ev.f0 = midi_note;
    ev.f2 = detune_cents;
    synth_push_event(synth, &ev);
}

void zen_synth_seq_add_pan(ZenSynth* synth, double time, int ch, float pan, int mute) {
    if (!synth) return;
    ZenSynthEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.time = time;
    ev.type = SYNTH_EV_PAN;
    ev.ch = ch;
    ev.i0 = mute ? 1 : 0;
    ev.f0 = pan;
    synth_push_event(synth, &ev);
}

void zen_synth_seq_add_fm_reg(ZenSynth* synth, double time, int addr, int data) {
    if (!synth) return;
    ZenSynthEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.time = time;
    ev.type = SYNTH_EV_FM_REG;
    ev.ch = 0;
    ev.i0 = addr;
    ev.i1 = data;
    synth_push_event(synth, &ev);
}

static int synth_cmp_event(const void* pa, const void* pb) {
    const ZenSynthEvent* a = (const ZenSynthEvent*)pa;
    const ZenSynthEvent* b = (const ZenSynthEvent*)pb;
    if (a->time < b->time) return -1;
    if (a->time > b->time) return 1;
    if (a->order < b->order) return -1;
    if (a->order > b->order) return 1;
    return 0;
}

void zen_synth_seq_finalize(ZenSynth* synth, double duration, int has_loop, double loop_start, double loop_end) {
    if (!synth) return;
    synth_lock(synth);
    if (synth->events_count > 1) {
        qsort(synth->events, synth->events_count, sizeof(ZenSynthEvent), synth_cmp_event);
    }

    double dur = duration;
    if (dur < 0.05) dur = 0.05;
    synth->duration = dur;
    synth->has_loop = has_loop ? 1 : 0;
    synth->loop_start = (loop_start >= 0.0) ? loop_start : 0.0;
    synth->loop_end = (loop_end > synth->loop_start) ? loop_end : dur;
    if (has_loop) synth->looping = 1;

    uint32_t lc = 0;
    if (synth->has_loop) {
        while (lc < synth->events_count && synth->events[lc].time < synth->loop_start) {
            lc++;
        }
    }
    synth->loop_event_cursor = lc;
    synth->event_cursor = 0;
    synth->song_time = 0.0;
    synth_unlock(synth);
}

// ==========================================
// リアルタイム直接演奏
// ==========================================
void zen_synth_set_channel_patch(ZenSynth* synth, int ch, int patch_id, float velocity, int apply_global) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return;
    synth_lock(synth);
    if (ch < ZEN_SYNTH_FM_CH) {
        fm_apply_patch_locked(synth, ch, patch_id, velocity, apply_global);
    } else if (ch < ZEN_SYNTH_PCM_START) {
        psg_apply_patch_locked(synth, ch - ZEN_SYNTH_PSG_START, patch_id);
    } else {
        pcm_apply_patch_locked(synth, ch - ZEN_SYNTH_PCM_START, patch_id);
    }
    synth_unlock(synth);
}

void zen_synth_note_on(ZenSynth* synth, int ch, float midi_note, float velocity, float detune_cents, int slot_mask) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return;
    synth_lock(synth);
    if (ch < ZEN_SYNTH_FM_CH) {
        int pid = synth->fm_ch_patch_id[ch];
        if (pid >= 0 && (uint32_t)pid < synth->patches_count && synth->patches[pid].kind == SYNTH_PATCH_FM) {
            fm_apply_velocity_locked(synth, ch, &synth->patches[pid].u.fm, velocity);
        }
        fm_set_note_locked(synth, ch, (double)midi_note, (double)detune_cents);
        fm_write_reg_locked(synth, 0x08, ((slot_mask & 0x0F) << 3) | (ch & 7));
    } else if (ch < ZEN_SYNTH_PCM_START) {
        psg_note_on_locked(synth, ch - ZEN_SYNTH_PSG_START, (double)midi_note, velocity, (double)detune_cents);
    } else {
        pcm_note_on_locked(synth, ch - ZEN_SYNTH_PCM_START, (double)midi_note, velocity, (double)detune_cents);
    }
    synth_unlock(synth);
}

void zen_synth_note_off(ZenSynth* synth, int ch) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return;
    synth_lock(synth);
    if (ch < ZEN_SYNTH_FM_CH) {
        fm_write_reg_locked(synth, 0x08, ch & 7);
    } else if (ch < ZEN_SYNTH_PCM_START) {
        psg_note_off_locked(synth, ch - ZEN_SYNTH_PSG_START);
    } else {
        pcm_note_off_locked(synth, ch - ZEN_SYNTH_PCM_START);
    }
    synth_unlock(synth);
}

void zen_synth_set_channel_pitch(ZenSynth* synth, int ch, float midi_note, float detune_cents) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return;
    synth_lock(synth);
    if (ch < ZEN_SYNTH_FM_CH) {
        fm_set_note_locked(synth, ch, (double)midi_note, (double)detune_cents);
    } else if (ch < ZEN_SYNTH_PCM_START) {
        int pi = ch - ZEN_SYNTH_PSG_START;
        synth->psg[pi].base_midi = (double)midi_note;
        synth->psg[pi].detune_cents = (double)detune_cents;
    } else {
        int ci = ch - ZEN_SYNTH_PCM_START;
        synth->pcm[ci].note = (double)midi_note;
        synth->pcm[ci].detune_cents = (double)detune_cents;
    }
    synth_unlock(synth);
}

void zen_synth_set_channel_pan(ZenSynth* synth, int ch, float pan, int mute) {
    if (!synth || ch < 0 || ch >= ZEN_SYNTH_TOTAL_CH) return;
    float p = clamp_float(pan, -1.0f, 1.0f);
    synth_lock(synth);
    synth->ch_has_pan_override[ch] = !mute;
    synth->ch_pan_override[ch] = p;
    if (ch < ZEN_SYNTH_FM_CH) {
        synth->fm_ch_rl[ch] = mute ? 0 : (p < -0.33f ? 1 : (p > 0.33f ? 2 : 3));
    } else if (ch < ZEN_SYNTH_PCM_START) {
        synth->psg[ch - ZEN_SYNTH_PSG_START].pan = p;
    } else {
        synth->pcm[ch - ZEN_SYNTH_PCM_START].pan = p;
    }
    synth_unlock(synth);
}

void zen_synth_write_fm_reg(ZenSynth* synth, int addr, int data) {
    if (!synth) return;
    synth_lock(synth);
    fm_write_reg_locked(synth, addr, data);
    synth_unlock(synth);
}

void zen_synth_all_notes_off(ZenSynth* synth) {
    if (!synth) return;
    synth_lock(synth);
    synth_all_notes_off_locked(synth);
    synth_unlock(synth);
}

// ==========================================
// スコープ & オフライン高速合成
// ==========================================
int zen_synth_scope_size(void) {
    return ZEN_SYNTH_SCOPE_SIZE;
}

float zen_synth_scope_sample(const ZenSynth* synth, int index) {
    if (!synth || index < 0 || index >= ZEN_SYNTH_SCOPE_SIZE) return 0.0f;
    uint32_t pos = (synth->scope_pos + (uint32_t)index) & (ZEN_SYNTH_SCOPE_SIZE - 1u);
    return synth->scope_buf[pos];
}

ZenSound* zen_synth_render_to_sound(ZenSynth* synth, int frames, float gain) {
    if (!synth || frames <= 0) return NULL;
    float* buf = (float*)malloc((size_t)frames * 2 * sizeof(float));
    if (!buf) return NULL;

    synth_lock(synth);
    float old_gain = synth->gain;
    synth->gain = gain;
    synth->song_time = 0.0;
    synth->event_cursor = 0;
    synth->seq_playing = 1;
    synth_reset_voices_locked(synth);
    synth_render_frames_locked(synth, buf, (uint32_t)frames, 0);
    synth->gain = old_gain;
    synth->seq_playing = 0;
    synth->song_time = 0.0;
    synth->event_cursor = 0;
    synth_reset_voices_locked(synth);
    int sr = synth->sample_rate;
    synth_unlock(synth);

    ZenSound* snd = zen_sound_load_memory_pcm(buf, frames, 2, sr);
    free(buf);
    return snd;
}

int zen_synth_render_offline(ZenSynth* synth, int frames, float gain) {
    if (!synth || frames <= 0) return 0;
    int sample_count = frames * 2;
    float* buf = (float*)realloc(synth->offline_pcm, (size_t)sample_count * sizeof(float));
    if (!buf) return 0;
    synth->offline_pcm = buf;

    synth_lock(synth);
    float old_gain = synth->gain;
    synth->gain = gain;
    synth->song_time = 0.0;
    synth->event_cursor = 0;
    synth->seq_playing = 1;
    synth_reset_voices_locked(synth);
    synth_render_frames_locked(synth, synth->offline_pcm, (uint32_t)frames, 0);
    synth->gain = old_gain;
    synth->seq_playing = 0;
    synth->song_time = 0.0;
    synth->event_cursor = 0;
    synth_reset_voices_locked(synth);
    synth->offline_sample_count = sample_count;
    synth_unlock(synth);

    return sample_count;
}

int zen_synth_offline_sample_count(const ZenSynth* synth) {
    return synth ? synth->offline_sample_count : 0;
}

float zen_synth_offline_sample(const ZenSynth* synth, int index) {
    if (!synth || !synth->offline_pcm || index < 0 || index >= synth->offline_sample_count) return 0.0f;
    return synth->offline_pcm[index];
}
