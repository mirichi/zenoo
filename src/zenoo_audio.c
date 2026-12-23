#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#if defined(__EMSCRIPTEN__) && defined(MA_ENABLE_AUDIO_WORKLETS)
#include <stdatomic.h>
#endif

// stb_vorbis を先にインクルードして、miniaudio のビルトイン stb_vorbis バインディングを有効化
#include "stb_vorbis.c"
#undef L
#undef C
#undef R
#undef PLAYBACK_LEFT
#undef PLAYBACK_RIGHT
#undef PLAYBACK_MONO

#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"

#include "zenoo.h"
#include "zenoo_internal.h"

struct ZenSound {
    ma_sound sound;
    int is_data_source;
    ma_audio_buffer audio_buf;
    ma_uint64 loop_start_pcm;
    ma_uint64 loop_end_pcm;
    int has_loop_points;
};

// Ogg Vorbis のコメントから LOOPSTART / LOOPLENGTH / LOOPEND を検出
static int parse_ogg_comments_for_loop(const char* filepath, uint64_t* out_start, uint64_t* out_end) {
    if (!filepath) return 0;
    int error = 0;
    stb_vorbis* v = stb_vorbis_open_filename(filepath, &error, NULL);
    if (!v) return 0;

    stb_vorbis_comment comment = stb_vorbis_get_comment(v);
    int found = 0;
    int64_t start = -1;
    int64_t length = -1;
    int64_t end = -1;

    for (int i = 0; i < comment.comment_list_length; ++i) {
        char* str = comment.comment_list[i];
        if (!str) continue;
        char* eq = strchr(str, '=');
        if (!eq) continue;

        size_t keylen = (size_t)(eq - str);
        char key[64];
        if (keylen >= sizeof(key)) keylen = sizeof(key) - 1;
        for (size_t k = 0; k < keylen; ++k) {
            key[k] = (char)toupper((unsigned char)str[k]);
        }
        key[keylen] = '\0';

        const char* val = eq + 1;
        while (*val == ' ') val++;

        if (strcmp(key, "LOOPSTART") == 0 || strcmp(key, "LOOP_START") == 0 || strcmp(key, "LOOPPOINT") == 0) {
            start = (int64_t)strtoll(val, NULL, 10);
            found = 1;
        } else if (strcmp(key, "LOOPLENGTH") == 0 || strcmp(key, "LOOP_LENGTH") == 0) {
            length = (int64_t)strtoll(val, NULL, 10);
            found = 1;
        } else if (strcmp(key, "LOOPEND") == 0 || strcmp(key, "LOOP_END") == 0) {
            end = (int64_t)strtoll(val, NULL, 10);
            found = 1;
        }
    }
    stb_vorbis_close(v);

    if (found && start >= 0) {
        if (out_start) *out_start = (uint64_t)start;
        if (length > 0 && end <= 0) {
            end = start + length;
        }
        if (out_end) *out_end = (end > start) ? (uint64_t)end : 0;
        return 1;
    }
    return 0;
}

struct ZenAudioStream {
    ma_data_source_base ds_base; // 必ず先頭メンバ
    ma_sound            sound;
    int                 sound_initialized;
    int                 sample_rate;
    int                 channels;
    ZenAudioStreamCallbacks cb;
    void*               userdata;
    struct ZenAudioStream* prev;
    struct ZenAudioStream* next;
};

struct ZenAudioMutex {
#if defined(__EMSCRIPTEN__) && defined(MA_ENABLE_AUDIO_WORKLETS)
    atomic_flag flag;
#elif !defined(MA_NO_THREADING)
    ma_mutex mutex;
#else
    int dummy;
#endif
};

static bool s_audio_initialized = false;
static int s_preferred_buffer_frames = 0;
static ma_resource_manager s_resource_manager;
static ma_engine s_engine;
static ZenAudioStream* s_stream_head = NULL;

static void zen_stream_shutdown_all(void) {
    ZenAudioStream* cur = s_stream_head;
    while (cur) {
        if (cur->sound_initialized) {
            ma_sound_uninit(&cur->sound);
            cur->sound_initialized = 0;
        }
        cur = cur->next;
    }
}

// ==========================================
// ライフサイクル & グローバル制御
// ==========================================
int zen_audio_init(void) {
    if (s_audio_initialized) {
        return 1;
    }

    // stb_vorbis をカスタムデコーダとして登録
    ma_decoding_backend_vtable* custom_backends[] = {
        &g_ma_decoding_backend_vtable_stbvorbis
    };

    ma_resource_manager_config rm_config = ma_resource_manager_config_init();
    rm_config.ppCustomDecodingBackendVTables = custom_backends;
    rm_config.customDecodingBackendCount = (ma_uint32)(sizeof(custom_backends) / sizeof(custom_backends[0]));
#if defined(__EMSCRIPTEN__)
    rm_config.jobThreadCount = 0;
    rm_config.flags |= MA_RESOURCE_MANAGER_FLAG_NO_THREADING;
#endif

    ma_result res = ma_resource_manager_init(&rm_config, &s_resource_manager);
    if (res != MA_SUCCESS) {
        fprintf(stderr, "[Zenoo Audio] Failed to initialize resource manager (error %d)\n", res);
        return 0;
    }

    ma_engine_config engine_config = ma_engine_config_init();
    engine_config.pResourceManager = &s_resource_manager;
    if (s_preferred_buffer_frames > 0) {
        engine_config.periodSizeInFrames = (ma_uint32)s_preferred_buffer_frames;
    }

    res = ma_engine_init(&engine_config, &s_engine);
    if (res != MA_SUCCESS) {
        fprintf(stderr, "[Zenoo Audio] Failed to initialize audio engine (error %d)\n", res);
        ma_resource_manager_uninit(&s_resource_manager);
        return 0;
    }

    s_audio_initialized = true;
    return 1;
}

void zen_audio_shutdown(void) {
    if (!s_audio_initialized) {
        return;
    }

    zen_stream_shutdown_all();
    ma_engine_uninit(&s_engine);
    ma_resource_manager_uninit(&s_resource_manager);
    s_audio_initialized = false;
}

static int zen_audio_host_is_initialized(void) {
    return s_audio_initialized ? 1 : 0;
}

static int zen_audio_host_decode_file_f32(
    const char* filepath,
    float** out_frames,
    uint64_t* out_frame_count,
    uint32_t* out_channels,
    uint32_t* out_sample_rate,
    uint64_t* out_loop_start,
    uint64_t* out_loop_end,
    int* out_has_loop
) {
    if (!filepath || !out_frames || !out_frame_count || !out_channels || !out_sample_rate) {
        return 0;
    }

    ma_decoding_backend_vtable* custom_backends[] = {
        &g_ma_decoding_backend_vtable_stbvorbis
    };

    ma_decoder_config dec_cfg = ma_decoder_config_init(ma_format_f32, 0, 0);
    dec_cfg.ppCustomBackendVTables = custom_backends;
    dec_cfg.customBackendCount = (ma_uint32)(sizeof(custom_backends) / sizeof(custom_backends[0]));

    ma_decoder decoder;
    ma_result res = ma_decoder_init_file(filepath, &dec_cfg, &decoder);
    if (res != MA_SUCCESS) {
        return 0;
    }

    if (decoder.outputChannels > 2) {
        ma_decoder_uninit(&decoder);
        dec_cfg = ma_decoder_config_init(ma_format_f32, 2, 0);
        dec_cfg.ppCustomBackendVTables = custom_backends;
        dec_cfg.customBackendCount = (ma_uint32)(sizeof(custom_backends) / sizeof(custom_backends[0]));
        res = ma_decoder_init_file(filepath, &dec_cfg, &decoder);
        if (res != MA_SUCCESS) {
            return 0;
        }
    }

    ma_uint32 ch = decoder.outputChannels;
    ma_uint32 sr = decoder.outputSampleRate;
    if (ch == 0 || sr == 0) {
        ma_decoder_uninit(&decoder);
        return 0;
    }

    const ma_uint64 chunk_frames = 4096;
    float* chunk_buf = (float*)malloc((size_t)(chunk_frames * ch) * sizeof(float));
    if (!chunk_buf) {
        ma_decoder_uninit(&decoder);
        return 0;
    }

    float* buf = NULL;
    ma_uint64 cap_frames = 0;
    ma_uint64 total_frames = 0;

    for (;;) {
        ma_uint64 frames_read = 0;
        res = ma_decoder_read_pcm_frames(&decoder, chunk_buf, chunk_frames, &frames_read);
        if (frames_read > 0) {
            if (total_frames + frames_read > cap_frames) {
                ma_uint64 new_cap = cap_frames ? cap_frames * 2 : 8192;
                while (new_cap < total_frames + frames_read) {
                    new_cap *= 2;
                }
                float* next_buf = (float*)realloc(buf, (size_t)(new_cap * ch) * sizeof(float));
                if (!next_buf) {
                    free(buf);
                    free(chunk_buf);
                    ma_decoder_uninit(&decoder);
                    return 0;
                }
                buf = next_buf;
                cap_frames = new_cap;
            }
            memcpy(buf + total_frames * ch, chunk_buf, (size_t)(frames_read * ch) * sizeof(float));
            total_frames += frames_read;
        }
        if (res != MA_SUCCESS || frames_read < chunk_frames) {
            break;
        }
    }

    free(chunk_buf);
    ma_decoder_uninit(&decoder);

    if (total_frames == 0 || !buf) {
        free(buf);
        return 0;
    }

    float* trimmed = (float*)realloc(buf, (size_t)(total_frames * ch) * sizeof(float));
    if (trimmed) {
        buf = trimmed;
    }

    *out_frames = buf;
    *out_frame_count = (uint64_t)total_frames;
    *out_channels = (uint32_t)ch;
    *out_sample_rate = (uint32_t)sr;

    uint64_t ls = 0, le = 0;
    int has_loop = parse_ogg_comments_for_loop(filepath, &ls, &le);
    if (out_has_loop) *out_has_loop = has_loop;
    if (out_loop_start) *out_loop_start = ls;
    if (out_loop_end) *out_loop_end = le;

    return 1;
}

void zen_audio_set_master_volume(float volume) {
    if (!s_audio_initialized && !zen_audio_init()) {
        return;
    }
    ma_engine_set_volume(&s_engine, volume);
}

float zen_audio_get_master_volume(void) {
    if (!s_audio_initialized && !zen_audio_init()) {
        return 1.0f;
    }
    return ma_engine_get_volume(&s_engine);
}

void zen_audio_set_buffer_frames(int frames) {
    s_preferred_buffer_frames = (frames > 0) ? frames : 0;
}

int zen_audio_get_buffer_frames(void) {
    if (s_audio_initialized && s_engine.pDevice && s_engine.pDevice->playback.internalPeriodSizeInFrames > 0) {
        return (int)s_engine.pDevice->playback.internalPeriodSizeInFrames;
    }
    return s_preferred_buffer_frames;
}

// ==========================================
// サウンドの生成・破棄
// ==========================================
ZenSound* zen_sound_load_file(const char* filepath, int stream) {
    if (!filepath) {
        return NULL;
    }
    if (!s_audio_initialized && !zen_audio_init()) {
        return NULL;
    }

    ZenSound* s = (ZenSound*)zen__alloc(sizeof(ZenSound));
    if (!s) {
        return NULL;
    }
    s->is_data_source = 0;

    ma_uint32 flags = stream ? MA_SOUND_FLAG_STREAM : 0;
    ma_result res = ma_sound_init_from_file(&s_engine, filepath, flags, NULL, NULL, &s->sound);
    if (res != MA_SUCCESS) {
        fprintf(stderr, "[Zenoo Audio] Failed to load sound from file: %s (error %d)\n", filepath, res);
        free(s);
        return NULL;
    }

    uint64_t ogg_start = 0, ogg_end = 0;
    if (parse_ogg_comments_for_loop(filepath, &ogg_start, &ogg_end)) {
        zen_sound_set_loop_points_pcm(s, ogg_start, ogg_end);
    }

    return s;
}

ZenSound* zen_sound_load_memory_pcm(const float* frames, int frame_count, int channels, int sample_rate) {
    if (!frames || frame_count <= 0 || channels <= 0 || sample_rate <= 0) {
        return NULL;
    }
    if (!s_audio_initialized && !zen_audio_init()) {
        return NULL;
    }

    ZenSound* s = (ZenSound*)zen__alloc(sizeof(ZenSound));
    if (!s) {
        return NULL;
    }
    s->is_data_source = 1;

    ma_audio_buffer_config buf_config = ma_audio_buffer_config_init(ma_format_f32, (ma_uint32)channels, (ma_uint64)frame_count, frames, NULL);
    buf_config.sampleRate = (ma_uint32)sample_rate;

    ma_result res = ma_audio_buffer_init_copy(&buf_config, &s->audio_buf);
    if (res != MA_SUCCESS) {
        fprintf(stderr, "[Zenoo Audio] Failed to init audio buffer copy (error %d)\n", res);
        free(s);
        return NULL;
    }

    res = ma_sound_init_from_data_source(&s_engine, (ma_data_source*)&s->audio_buf, 0, NULL, &s->sound);
    if (res != MA_SUCCESS) {
        fprintf(stderr, "[Zenoo Audio] Failed to init sound from data source (error %d)\n", res);
        ma_audio_buffer_uninit(&s->audio_buf);
        free(s);
        return NULL;
    }

    return s;
}

ZenSound* zen_sound_clone(const ZenSound* src) {
    if (!src || !s_audio_initialized || src->is_data_source) {
        return NULL;
    }

    ZenSound* s = (ZenSound*)zen__alloc(sizeof(ZenSound));
    if (!s) {
        return NULL;
    }
    s->is_data_source = 0;

    ma_result res = ma_sound_init_copy(&s_engine, &src->sound, 0, NULL, &s->sound);
    if (res != MA_SUCCESS) {
        free(s);
        return NULL;
    }

    if (src->has_loop_points) {
        zen_sound_set_loop_points_pcm(s, src->loop_start_pcm, src->loop_end_pcm);
    }

    return s;
}

void zen_sound_destroy(ZenSound* sound) {
    if (!sound) {
        return;
    }

    if (s_audio_initialized) {
        ma_sound_uninit(&sound->sound);
        if (sound->is_data_source) {
            ma_audio_buffer_uninit(&sound->audio_buf);
        }
    }
    free(sound);
}

// ==========================================
// 再生制御
// ==========================================
void zen_sound_play(ZenSound* sound) {
    if (!sound) {
        return;
    }
    // 再生中の場合は先頭からリトリガー再生
    if (ma_sound_is_playing(&sound->sound)) {
        ma_sound_seek_to_pcm_frame(&sound->sound, 0);
    }
    ma_sound_start(&sound->sound);
}

void zen_sound_stop(ZenSound* sound) {
    if (!sound) {
        return;
    }
    ma_sound_stop(&sound->sound);
    ma_sound_seek_to_pcm_frame(&sound->sound, 0);
}

void zen_sound_pause(ZenSound* sound) {
    if (!sound) {
        return;
    }
    ma_sound_stop(&sound->sound);
}

int zen_sound_is_playing(const ZenSound* sound) {
    if (!sound) {
        return 0;
    }
    return ma_sound_is_playing(&sound->sound) ? 1 : 0;
}

// ==========================================
// パラメータ制御
// ==========================================
void zen_sound_set_volume(ZenSound* sound, float volume) {
    if (!sound) return;
    ma_sound_set_volume(&sound->sound, volume);
}

float zen_sound_get_volume(const ZenSound* sound) {
    if (!sound) return 0.0f;
    return ma_sound_get_volume(&sound->sound);
}

void zen_sound_set_looping(ZenSound* sound, int looping) {
    if (!sound) return;
    ma_sound_set_looping(&sound->sound, looping ? MA_TRUE : MA_FALSE);
}

int zen_sound_is_looping(const ZenSound* sound) {
    if (!sound) return 0;
    return ma_sound_is_looping(&sound->sound) ? 1 : 0;
}

void zen_sound_set_pitch(ZenSound* sound, float pitch) {
    if (!sound) return;
    ma_sound_set_pitch(&sound->sound, pitch);
}

float zen_sound_get_pitch(const ZenSound* sound) {
    if (!sound) return 1.0f;
    return ma_sound_get_pitch(&sound->sound);
}

void zen_sound_set_pan(ZenSound* sound, float pan) {
    if (!sound) return;
    ma_sound_set_pan(&sound->sound, pan);
}

float zen_sound_get_pan(const ZenSound* sound) {
    if (!sound) return 0.0f;
    return ma_sound_get_pan(&sound->sound);
}

// ==========================================
// シーク & 時間情報
// ==========================================
void zen_sound_seek(ZenSound* sound, float seconds) {
    if (!sound) return;
    ma_sound_seek_to_second(&sound->sound, seconds);
}

float zen_sound_get_cursor(const ZenSound* sound) {
    if (!sound) return 0.0f;
    float cursor = 0.0f;
    ma_sound_get_cursor_in_seconds((ma_sound*)&sound->sound, &cursor);
    return cursor;
}

float zen_sound_get_length(const ZenSound* sound) {
    if (!sound) return 0.0f;
    float length = 0.0f;
    ma_sound_get_length_in_seconds((ma_sound*)&sound->sound, &length);
    return length;
}

uint32_t zen_sound_get_sample_rate(const ZenSound* sound) {
    if (!sound) return 0;
    ma_uint32 sample_rate = 0;
    ma_sound_get_data_format((ma_sound*)&sound->sound, NULL, NULL, &sample_rate, NULL, 0);
    return sample_rate;
}

uint64_t zen_sound_get_length_pcm(const ZenSound* sound) {
    if (!sound) return 0;
    ma_uint64 length = 0;
    ma_sound_get_length_in_pcm_frames((ma_sound*)&sound->sound, &length);
    return length;
}

// ==========================================
// ループポイント制御
// ==========================================
void zen_sound_set_loop_points_pcm(ZenSound* sound, uint64_t start_frame, uint64_t end_frame) {
    if (!sound) return;
    ma_data_source* ds = ma_sound_get_data_source(&sound->sound);
    if (!ds) return;

    ma_uint64 total_frames = 0;
    ma_sound_get_length_in_pcm_frames(&sound->sound, &total_frames);

    ma_uint64 end = end_frame;
    if (end == 0 || (total_frames > 0 && end > total_frames)) {
        end = (total_frames > 0) ? total_frames : ~((ma_uint64)0);
    }

    ma_result res = ma_data_source_set_loop_point_in_pcm_frames(ds, (ma_uint64)start_frame, end);
    if (res == MA_SUCCESS) {
        sound->loop_start_pcm = (ma_uint64)start_frame;
        sound->loop_end_pcm = (end == total_frames) ? 0 : (ma_uint64)end;
        sound->has_loop_points = 1;
        ma_sound_set_looping(&sound->sound, MA_TRUE);
    }
}

void zen_sound_get_loop_points_pcm(const ZenSound* sound, uint64_t* out_start, uint64_t* out_end) {
    if (!sound) {
        if (out_start) *out_start = 0;
        if (out_end) *out_end = 0;
        return;
    }
    if (out_start) *out_start = sound->loop_start_pcm;
    if (out_end) {
        if (sound->loop_end_pcm == 0) {
            ma_uint64 total = 0;
            ma_sound_get_length_in_pcm_frames((ma_sound*)&sound->sound, &total);
            *out_end = total;
        } else {
            *out_end = sound->loop_end_pcm;
        }
    }
}

void zen_sound_set_loop_points_seconds(ZenSound* sound, float start_sec, float end_sec) {
    if (!sound) return;
    uint32_t sr = zen_sound_get_sample_rate(sound);
    if (sr == 0) sr = 44100;

    uint64_t start_frame = (uint64_t)(start_sec * (float)sr);
    uint64_t end_frame = (end_sec > 0.0f) ? (uint64_t)(end_sec * (float)sr) : 0;
    zen_sound_set_loop_points_pcm(sound, start_frame, end_frame);
}

void zen_sound_get_loop_points_seconds(const ZenSound* sound, float* out_start, float* out_end) {
    if (!sound) {
        if (out_start) *out_start = 0.0f;
        if (out_end) *out_end = 0.0f;
        return;
    }
    uint32_t sr = zen_sound_get_sample_rate(sound);
    if (sr == 0) sr = 44100;

    if (out_start) *out_start = (float)sound->loop_start_pcm / (float)sr;
    if (out_end) {
        if (sound->loop_end_pcm == 0) {
            *out_end = zen_sound_get_length(sound);
        } else {
            *out_end = (float)sound->loop_end_pcm / (float)sr;
        }
    }
}

int zen_sound_has_loop_points(const ZenSound* sound) {
    return (sound && sound->has_loop_points) ? 1 : 0;
}

void zen_sound_clear_loop_points(ZenSound* sound) {
    if (!sound) return;
    ma_data_source* ds = ma_sound_get_data_source(&sound->sound);
    if (ds) {
        ma_data_source_set_loop_point_in_pcm_frames(ds, 0, ~((ma_uint64)0));
    }
    sound->loop_start_pcm = 0;
    sound->loop_end_pcm = 0;
    sound->has_loop_points = 0;
}

// ==========================================
// 汎用ストリーミング音源 & ホスト API テーブル
// ==========================================
static ma_result zen_stream_on_read(ma_data_source* pDataSource, void* pFramesOut, ma_uint64 frameCount, ma_uint64* pFramesRead) {
    ZenAudioStream* s = (ZenAudioStream*)pDataSource;
    float* out = (float*)pFramesOut;
    if (!s || !out || !s->cb.on_read) {
        if (pFramesRead) *pFramesRead = 0;
        return MA_INVALID_ARGS;
    }

    int at_end = 0;
    uint64_t got = s->cb.on_read(s->userdata, out, (uint64_t)frameCount, &at_end);
    if (pFramesRead) *pFramesRead = (ma_uint64)got;
    return at_end ? MA_AT_END : MA_SUCCESS;
}

static ma_result zen_stream_on_seek(ma_data_source* pDataSource, ma_uint64 frameIndex) {
    ZenAudioStream* s = (ZenAudioStream*)pDataSource;
    if (!s) return MA_INVALID_ARGS;
    if (s->cb.on_seek) s->cb.on_seek(s->userdata, (uint64_t)frameIndex);
    return MA_SUCCESS;
}

static ma_result zen_stream_on_get_data_format(ma_data_source* pDataSource, ma_format* pFormat, ma_uint32* pChannels, ma_uint32* pSampleRate, ma_channel* pChannelMap, size_t channelMapCap) {
    ZenAudioStream* s = (ZenAudioStream*)pDataSource;
    ma_uint32 ch = (s && s->channels > 0) ? (ma_uint32)s->channels : 2;
    ma_uint32 sr = (s && s->sample_rate > 0) ? (ma_uint32)s->sample_rate : 44100;
    if (pFormat) *pFormat = ma_format_f32;
    if (pChannels) *pChannels = ch;
    if (pSampleRate) *pSampleRate = sr;
    if (pChannelMap) {
        ma_channel_map_init_standard(ma_standard_channel_map_default, pChannelMap, channelMapCap, ch);
    }
    return MA_SUCCESS;
}

static ma_result zen_stream_on_get_cursor(ma_data_source* pDataSource, ma_uint64* pCursor) {
    ZenAudioStream* s = (ZenAudioStream*)pDataSource;
    if (!s || !pCursor) return MA_INVALID_ARGS;
    *pCursor = s->cb.on_get_cursor ? (ma_uint64)s->cb.on_get_cursor(s->userdata) : 0;
    return MA_SUCCESS;
}

static ma_result zen_stream_on_get_length(ma_data_source* pDataSource, ma_uint64* pLength) {
    ZenAudioStream* s = (ZenAudioStream*)pDataSource;
    if (!s || !pLength) return MA_INVALID_ARGS;
    *pLength = s->cb.on_get_length ? (ma_uint64)s->cb.on_get_length(s->userdata) : 0;
    return MA_SUCCESS;
}

static ma_result zen_stream_on_set_looping(ma_data_source* pDataSource, ma_bool32 isLooping) {
    ZenAudioStream* s = (ZenAudioStream*)pDataSource;
    if (!s) return MA_INVALID_ARGS;
    if (s->cb.on_set_looping) s->cb.on_set_looping(s->userdata, isLooping ? 1 : 0);
    return MA_SUCCESS;
}

static ma_data_source_vtable g_zen_stream_vtable = {
    zen_stream_on_read,
    zen_stream_on_seek,
    zen_stream_on_get_data_format,
    zen_stream_on_get_cursor,
    zen_stream_on_get_length,
    zen_stream_on_set_looping,
    MA_DATA_SOURCE_SELF_MANAGED_RANGE_AND_LOOP_POINT
};

static ZenAudioStream* zen_audio_host_stream_create(int sample_rate, int channels, const ZenAudioStreamCallbacks* callbacks, void* userdata) {
    if (!callbacks || !callbacks->on_read) return NULL;
    if (!s_audio_initialized && !zen_audio_init()) return NULL;

    ZenAudioStream* s = (ZenAudioStream*)calloc(1, sizeof(ZenAudioStream));
    if (!s) return NULL;

    s->sample_rate = (sample_rate > 0) ? sample_rate : 44100;
    s->channels = (channels > 0) ? channels : 2;
    s->cb = *callbacks;
    s->userdata = userdata;

    ma_data_source_config ds_cfg = ma_data_source_config_init();
    ds_cfg.vtable = &g_zen_stream_vtable;
    if (ma_data_source_init(&ds_cfg, &s->ds_base) != MA_SUCCESS) {
        free(s);
        return NULL;
    }

    if (ma_sound_init_from_data_source(&s_engine, (ma_data_source*)&s->ds_base, 0, NULL, &s->sound) != MA_SUCCESS) {
        ma_data_source_uninit(&s->ds_base);
        free(s);
        return NULL;
    }
    s->sound_initialized = 1;

    s->prev = NULL;
    s->next = s_stream_head;
    if (s_stream_head) s_stream_head->prev = s;
    s_stream_head = s;
    return s;
}

static void zen_audio_host_stream_destroy(ZenAudioStream* stream) {
    if (!stream) return;
    if (stream->sound_initialized && s_audio_initialized) {
        ma_sound_uninit(&stream->sound);
        stream->sound_initialized = 0;
    }
    if (stream->prev) stream->prev->next = stream->next;
    else if (s_stream_head == stream) s_stream_head = stream->next;
    if (stream->next) stream->next->prev = stream->prev;
    stream->prev = NULL;
    stream->next = NULL;

    ma_data_source_uninit(&stream->ds_base);
    free(stream);
}

static void zen_audio_host_stream_start(ZenAudioStream* stream) {
    if (stream && stream->sound_initialized) {
        ma_sound_start(&stream->sound);
    }
}

static void zen_audio_host_stream_stop(ZenAudioStream* stream) {
    if (stream && stream->sound_initialized) {
        ma_sound_stop(&stream->sound);
    }
}

static void zen_audio_host_stream_seek(ZenAudioStream* stream, uint64_t frame_index) {
    if (stream && stream->sound_initialized) {
        ma_sound_seek_to_pcm_frame(&stream->sound, (ma_uint64)frame_index);
    }
}

static int zen_audio_host_stream_is_playing(const ZenAudioStream* stream) {
    if (!stream || !stream->sound_initialized) return 0;
    return ma_sound_is_playing(&stream->sound) ? 1 : 0;
}

static void zen_audio_host_stream_set_volume(ZenAudioStream* stream, float volume) {
    if (stream && stream->sound_initialized) {
        ma_sound_set_volume(&stream->sound, volume);
    }
}

static float zen_audio_host_stream_get_volume(const ZenAudioStream* stream) {
    if (!stream || !stream->sound_initialized) return 1.0f;
    return ma_sound_get_volume(&stream->sound);
}

static ZenAudioMutex* zen_audio_host_mutex_create(void) {
    ZenAudioMutex* m = (ZenAudioMutex*)calloc(1, sizeof(ZenAudioMutex));
    if (!m) return NULL;
#if defined(__EMSCRIPTEN__) && defined(MA_ENABLE_AUDIO_WORKLETS)
    atomic_flag_clear(&m->flag);
#elif !defined(MA_NO_THREADING)
    if (ma_mutex_init(&m->mutex) != MA_SUCCESS) {
        free(m);
        return NULL;
    }
#endif
    return m;
}

static void zen_audio_host_mutex_destroy(ZenAudioMutex* mutex) {
    if (!mutex) return;
#if defined(__EMSCRIPTEN__) && defined(MA_ENABLE_AUDIO_WORKLETS)
    (void)mutex;
#elif !defined(MA_NO_THREADING)
    ma_mutex_uninit(&mutex->mutex);
#endif
    free(mutex);
}

static void zen_audio_host_mutex_lock(ZenAudioMutex* mutex) {
#if defined(__EMSCRIPTEN__) && defined(MA_ENABLE_AUDIO_WORKLETS)
    if (mutex) {
        while (atomic_flag_test_and_set_explicit(&mutex->flag, memory_order_acquire)) {}
    }
#elif !defined(MA_NO_THREADING)
    if (mutex) ma_mutex_lock(&mutex->mutex);
#else
    (void)mutex;
#endif
}

static void zen_audio_host_mutex_unlock(ZenAudioMutex* mutex) {
#if defined(__EMSCRIPTEN__) && defined(MA_ENABLE_AUDIO_WORKLETS)
    if (mutex) {
        atomic_flag_clear_explicit(&mutex->flag, memory_order_release);
    }
#elif !defined(MA_NO_THREADING)
    if (mutex) ma_mutex_unlock(&mutex->mutex);
#else
    (void)mutex;
#endif
}

static void zen_audio_host_free_buffer(void* ptr) {
    free(ptr);
}

static const ZenAudioHostApi s_audio_host_api = {
    ZEN_AUDIO_HOST_ABI_VERSION,
    zen_audio_host_is_initialized,
    zen_audio_host_stream_create,
    zen_audio_host_stream_destroy,
    zen_audio_host_stream_start,
    zen_audio_host_stream_stop,
    zen_audio_host_stream_seek,
    zen_audio_host_stream_is_playing,
    zen_audio_host_stream_set_volume,
    zen_audio_host_stream_get_volume,
    zen_audio_host_mutex_create,
    zen_audio_host_mutex_destroy,
    zen_audio_host_mutex_lock,
    zen_audio_host_mutex_unlock,
    zen_audio_host_decode_file_f32,
    zen_audio_host_free_buffer,
    zen_sound_load_memory_pcm
};

const ZenAudioHostApi* zen_audio_get_host_api(void) {
    return &s_audio_host_api;
}
