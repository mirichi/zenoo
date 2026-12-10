// ==========================================
// Zenoo 内部ヘッダ (src/ 内のモジュール間でのみ使用)
// ==========================================
// 依存の向き:
//   window (フレーム制御) ──→ input / vibration / gfx / image / audio
//   gfx ──→ window (ビューポート参照のみ)
//   font ──→ image
// 内部関数は zen__ (アンダースコア2つ) で始める。
#ifndef ZENOO_INTERNAL_H
#define ZENOO_INTERNAL_H

#include "zenoo.h"

#ifdef __EMSCRIPTEN__
#include <GLES3/gl3.h>
#else
#include "glad/glad.h"
#endif
#include <SDL3/SDL.h>

#ifndef GL_R8
#define GL_R8 0x8229
#endif
#ifndef GL_UNPACK_ALIGNMENT
#define GL_UNPACK_ALIGNMENT 0x0CF5
#endif
#ifndef GL_PACK_ALIGNMENT
#define GL_PACK_ALIGNMENT 0x0D05
#endif

#define ZEN_MAX_GAMEPADS 4

// ------------------------------------------
// window (zenoo_window.c)
// ------------------------------------------
// 仮想解像度 (base) を物理フレームバッファ上にレターボックス配置した結果
typedef struct {
    int   base_w, base_h;   // 仮想解像度 (ゲーム内論理座標系)
    int   fb_w, fb_h;       // 物理フレームバッファ解像度
    int   x, y, w, h;       // フレームバッファ内のゲーム領域 (GL座標: 左下原点)
    float scale;            // 論理座標 → 物理ピクセルの倍率
} ZenViewport;

SDL_Window*        zen__window(void);    // 未初期化なら NULL
const ZenViewport* zen__viewport(void);
int                zen__is_wsl_d3d12(void); // WSLg (Mesa D3D12) 環境判定 (MSAA 回避用)
int                zen__window_needs_screen_msaa_fbo(void);

// ------------------------------------------
// input (zenoo_input.c)
// ------------------------------------------
void         zen__input_init(SDL_Window* window);
void         zen__input_handle_event(const SDL_Event* event);
void         zen__input_poll(void);                  // ゲームパッド状態の取得 (begin_frame から)
void         zen__input_end_frame(void);             // 押下/離上などワンショット入力のクリア (end_frame から)
void         zen__input_notify_paste(void);          // Wasm 側 paste イベント受信通知
void         zen__input_shutdown(void);
SDL_Gamepad* zen__input_gamepad(int id);

// ------------------------------------------
// vibration (zenoo_vibration.c)
// ------------------------------------------
void zen__vibration_init(void);
void zen__vibration_update(float dt);        // 振動タイマー進行 (begin_frame から)
void zen__vibration_stop_all(void);
void zen__vibration_shutdown(void);

// ------------------------------------------
// gfx (zenoo_gfx.c)
// ------------------------------------------
void      zen__gfx_init(void);
void      zen__gfx_on_context_recreated(void);
void      zen__gfx_shutdown(void);
void      zen__gfx_begin_frame(void);        // 画面を描画先にし、余白を黒で塗り、描画状態を初期化
void      zen__gfx_end_frame(void);          // メイン画面 MSAA FBO 使用時のバックバッファ Resolve
ZenImage* zen__gfx_render_target(void);      // 現在のレンダーターゲット (画面なら NULL)
uint32_t  zen__gfx_white_texture(void);

// ------------------------------------------
// image (zenoo_image.c)
// ------------------------------------------
void*       zen__alloc(size_t size);         // calloc。失敗時は GC コールバックを呼んで再試行
ZenTexture* zen_texture_create(int width, int height);
void        zen_texture_release(ZenTexture* texture);
void        zen__texture_release(ZenTexture* texture);

// ------------------------------------------
// batch / font / audio / synth (内部連携)
// ------------------------------------------
void  zen__batch_shutdown(void);
void  zen__font_shutdown(void);
void  zen__font_release_retired_atlases(void);
void* zen__audio_get_engine(void);
int   zen__audio_is_initialized(void);
int   zen__audio_decode_file_f32(
    const char* filepath,
    float** out_frames,
    uint64_t* out_frame_count,
    uint32_t* out_channels,
    uint32_t* out_sample_rate,
    uint64_t* out_loop_start,
    uint64_t* out_loop_end,
    int* out_has_loop
);
void  zen__synth_shutdown_all(void);

#endif // ZENOO_INTERNAL_H
