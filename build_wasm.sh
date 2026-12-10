#!/usr/bin/env bash
set -e

# ====================================================
# Zenoo 単体 Wasm ビルドスクリプト
# 任意の Ruby アプリを build/wasm にコンパイル
# ====================================================

# 1. Emscripten 環境の有効化
if [ -z "$EMSDK" ]; then
    if [ -f "$HOME/emsdk/emsdk_env.sh" ]; then
        source "$HOME/emsdk/emsdk_env.sh" > /dev/null 2>&1
    else
        echo "Error: EMSDK not found in $HOME/emsdk"
        exit 1
    fi
fi

SPINEL_DIR="${HOME}/spinel"
SPINEL_BIN="${SPINEL_DIR}/bin/spinel"
SPINEL_EM_RT="${SPINEL_DIR}/lib/wasm32-emscripten/libspinel_rt.a"

if [ ! -f "$SPINEL_EM_RT" ]; then
    echo "Error: ${SPINEL_EM_RT} not found. Run 'make emscripten-rt' in ${SPINEL_DIR}."
    exit 1
fi

# ビルドモード判定 (サイズより速度優先)
#   BUILD_MODE=dev  (または fast) : -O1 (Clang最適化を軽量化し、ビルド時間を短縮)
#   BUILD_MODE=release (デフォルト) : -O2 (実行速度重視の標準最適化)
#   BUILD_MODE=max  (または o3)   : -O3 (最高速の実行速度)
case "${BUILD_MODE:-release}" in
    dev|fast)
        OPT_LEVEL="${OPT_LEVEL:--O1}"
        ;;
    max|o3)
        OPT_LEVEL="${OPT_LEVEL:--O3}"
        ;;
    *)
        OPT_LEVEL="${OPT_LEVEL:--O2}"
        ;;
esac
OPT_NUM="${OPT_LEVEL#-O}"

TARGET_RB="${1:-examples/game_zenoo.rb}"
OUTPUT_DIR="${2:-build/wasm}"
SHELL_FILE="${3:-${SHELL_FILE:-tools/templates/web_shell.html}}"
CACHE_DIR="build/wasm_cache/${OPT_LEVEL#-}"
mkdir -p "${OUTPUT_DIR}"
mkdir -p "${CACHE_DIR}"

echo "=== [1/2] Building Zenoo C Kernel for Wasm (${OPT_LEVEL}) ==="
needs_c_rebuild() {
    local src="$1"
    local obj="$2"
    [ ! -f "$obj" ] && return 0
    [ "$src" -nt "$obj" ] && return 0
    local h
    for h in include/*.h; do
        [ -e "$h" ] && [ "$h" -nt "$obj" ] && return 0
    done
    return 1
}

build_c_kernel_obj() {
    local src="$1"
    local obj="$2"
    if needs_c_rebuild "$src" "$obj"; then
        emcc -c "${OPT_LEVEL}" -s USE_SDL=3 -s SUPPORT_LONGJMP=emscripten -Iinclude "$src" -o "$obj"
    fi
}

build_c_kernel_obj "src/zenoo_window.c" "${CACHE_DIR}/zenoo_window.o"
build_c_kernel_obj "src/zenoo_input.c" "${CACHE_DIR}/zenoo_input.o"
build_c_kernel_obj "src/zenoo_vibration.c" "${CACHE_DIR}/zenoo_vibration.o"
build_c_kernel_obj "src/zenoo_image.c" "${CACHE_DIR}/zenoo_image.o"
build_c_kernel_obj "src/zenoo_gfx.c" "${CACHE_DIR}/zenoo_gfx.o"
build_c_kernel_obj "src/zenoo_font.c" "${CACHE_DIR}/zenoo_font.o"
build_c_kernel_obj "src/zenoo_audio.c" "${CACHE_DIR}/zenoo_audio.o"
build_c_kernel_obj "src/zenoo_synth.c" "${CACHE_DIR}/zenoo_synth.o"
build_c_kernel_obj "src/zenoo_batch.c" "${CACHE_DIR}/zenoo_batch.o"
build_c_kernel_obj "src/zenoo_ffi_shim.c" "${CACHE_DIR}/zenoo_ffi_shim.o"

echo "=== [2/2] Building Wasm + WebGL Application via Spinel (Mode: ${BUILD_MODE:-release}, ${OPT_LEVEL}) ==="
"${SPINEL_BIN}" --target=wasm32-emscripten --no-inline-hot "-O${OPT_NUM}" \
    -Ilib "${TARGET_RB}" -o "${OUTPUT_DIR}/index.html" \
    --link "${CACHE_DIR}/zenoo_window.o" \
    --link "${CACHE_DIR}/zenoo_input.o" \
    --link "${CACHE_DIR}/zenoo_vibration.o" \
    --link "${CACHE_DIR}/zenoo_image.o" \
    --link "${CACHE_DIR}/zenoo_gfx.o" \
    --link "${CACHE_DIR}/zenoo_font.o" \
    --link "${CACHE_DIR}/zenoo_audio.o" \
    --link "${CACHE_DIR}/zenoo_synth.o" \
    --link "${CACHE_DIR}/zenoo_batch.o" \
    --link "${CACHE_DIR}/zenoo_ffi_shim.o" \
    --link -sUSE_SDL=3 \
    --link -sMAX_WEBGL_VERSION=2 \
    --link -sMIN_WEBGL_VERSION=2 \
    --link -sINITIAL_MEMORY=67108864 \
    --link -sWASM=1 \
    --link -sMINIFY_HTML=0 \
    --link -sEXPORTED_FUNCTIONS=_main,_zen_push_char,_zen_push_touch,_zen_web_clipboard_begin,_zen_web_clipboard_push_char,_zen_web_clipboard_end,_zen_web_storage_begin,_zen_web_storage_push_char \
    --link -sEXPORTED_RUNTIME_METHODS=FS,IDBFS \
    --link -lidbfs.js \
    --link -Wl,--wrap=sp_fin_run_exit \
    --link "--pre-js=tools/templates/wasm_pre.js" \
    --link "--preload-file=assets@/assets" \
    --link "--shell-file=${SHELL_FILE}"

echo ""
echo "=========================================================="
echo " Wasm Build Complete!"
echo " Output : ${OUTPUT_DIR}/index.html"
echo " Run    : ruby server.rb wasm"
echo "=========================================================="
