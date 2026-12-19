// ==========================================
// Zenoo 汎用オーディオホスト API (include/zenoo_audio_host.h)
// miniaudio.h に依存しない純粋 C ABI。
// 音声系ネイティブ拡張 (ext/zenoo_synth 等) がコアから関数ポインタテーブルを
// 受け取ってストリーミング音源・排他ロック・デコーダを利用するための境界。
// ==========================================
#ifndef ZENOO_AUDIO_HOST_H
#define ZENOO_AUDIO_HOST_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ZEN_AUDIO_HOST_ABI_VERSION 1

typedef struct ZenSound ZenSound;
typedef struct ZenAudioStream ZenAudioStream;
typedef struct ZenAudioMutex ZenAudioMutex;

typedef struct ZenAudioStreamCallbacks {
    uint64_t (*on_read)(void* userdata, float* frames_out, uint64_t frame_count, int* out_at_end);
    void     (*on_seek)(void* userdata, uint64_t frame_index);
    uint64_t (*on_get_cursor)(void* userdata);
    uint64_t (*on_get_length)(void* userdata);
    void     (*on_set_looping)(void* userdata, int looping);
} ZenAudioStreamCallbacks;

typedef struct ZenAudioHostApi {
    int abi_version;

    // オーディオエンジン状態
    int (*is_initialized)(void);

    // 汎用コールバック付きストリーミング音源
    ZenAudioStream* (*stream_create)(int sample_rate, int channels, const ZenAudioStreamCallbacks* callbacks, void* userdata);
    void  (*stream_destroy)(ZenAudioStream* stream);
    void  (*stream_start)(ZenAudioStream* stream);
    void  (*stream_stop)(ZenAudioStream* stream);
    void  (*stream_seek)(ZenAudioStream* stream, uint64_t frame_index);
    int   (*stream_is_playing)(const ZenAudioStream* stream);
    void  (*stream_set_volume)(ZenAudioStream* stream, float volume);
    float (*stream_get_volume)(const ZenAudioStream* stream);

    // スレッド排他ロック
    ZenAudioMutex* (*mutex_create)(void);
    void (*mutex_destroy)(ZenAudioMutex* mutex);
    void (*mutex_lock)(ZenAudioMutex* mutex);
    void (*mutex_unlock)(ZenAudioMutex* mutex);

    // 音声ファイルデコード & バッファ解放 & ZenSound 生成
    int (*decode_file_f32)(
        const char* filepath,
        float** out_frames,
        uint64_t* out_frame_count,
        uint32_t* out_channels,
        uint32_t* out_sample_rate,
        uint64_t* out_loop_start,
        uint64_t* out_loop_end,
        int* out_has_loop
    );
    void (*free_buffer)(void* ptr);
    ZenSound* (*sound_load_memory_pcm)(const float* pcm_data, int frame_count, int channels, int sample_rate);
} ZenAudioHostApi;

const ZenAudioHostApi* zen_audio_get_host_api(void);

#ifdef __cplusplus
}
#endif

#endif // ZENOO_AUDIO_HOST_H
