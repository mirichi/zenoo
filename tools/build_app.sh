#!/usr/bin/env bash
set -e

# ====================================================
# Zenoo 単体アプリビルドスクリプト (tools/build_app.sh)
# 主に bin/zenoo build から呼び出されます。
# ====================================================

ZENOO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "${ZENOO_ROOT}/tools/build_common.sh"

TARGET="native"
SRC_RB=""
OUT_PATH=""
MODE="${BUILD_MODE:-release}"
SHELL_FILE="${ZENOO_ROOT}/tools/templates/web_shell.html"
ASSETS_DIR=""
EXT_LIST=""
EXT_SPECIFIED=0
AUDIO_WORKLET=0

while [ $# -gt 0 ]; do
    case "$1" in
        --target)
            TARGET="${2:?Error: --target requires native or web}"
            shift 2
            ;;
        --src)
            SRC_RB="${2:?Error: --src requires a Ruby file path}"
            shift 2
            ;;
        --out)
            OUT_PATH="${2:?Error: --out requires an output path}"
            shift 2
            ;;
        --mode)
            MODE="${2:?Error: --mode requires dev, release, or max}"
            shift 2
            ;;
        --shell)
            SHELL_FILE="${2:?Error: --shell requires an HTML file path}"
            shift 2
            ;;
        --assets)
            ASSETS_DIR="${2-}"
            shift 2
            ;;
        --ext)
            EXT_LIST="${2-}"
            EXT_SPECIFIED=1
            shift 2
            ;;
        --audio-worklet)
            AUDIO_WORKLET=1
            shift
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

if [ -z "${SRC_RB}" ] || [ ! -f "${SRC_RB}" ]; then
    echo "Error: Ruby entry file not found: ${SRC_RB}"
    exit 1
fi

zenoo_find_spinel

USE_SYNTH=0
if [ "${EXT_SPECIFIED}" -eq 1 ]; then
    case ",${EXT_LIST}," in
        *,synth,*) USE_SYNTH=1 ;;
    esac
else
    if zenoo_detect_uses_synth "${SRC_RB}"; then
        USE_SYNTH=1
    fi
fi

if [ "${USE_SYNTH}" -eq 1 ]; then
    echo "=== Extensions: synth ==="
else
    echo "=== Extensions: none (core only) ==="
fi

case "${TARGET}" in
    native)
        OUT_PATH="${OUT_PATH:-build/$(basename "${SRC_RB}" .rb)}"
        NATIVE_CACHE="${NATIVE_CACHE_DIR:-${HOME}/.cache/zenoo_native}"
        echo "=== [1/2] Preparing Zenoo Spinel C Archive (cached) ==="
        zenoo_build_native_archive "${NATIVE_CACHE}"
        echo "  -> ${ZENOO_NATIVE_ARCHIVE}"

        EXTRA_NATIVE_LINKS=()
        if [ "${USE_SYNTH}" -eq 1 ]; then
            zenoo_build_native_synth_obj "${NATIVE_CACHE}"
            EXTRA_NATIVE_LINKS+=(--link "${ZENOO_NATIVE_SYNTH_OBJ}")
            echo "  -> ${ZENOO_NATIVE_SYNTH_OBJ}"
        fi

        mkdir -p "$(dirname "${OUT_PATH}")"
        echo "=== [2/2] AOT Compiling Ruby app: ${SRC_RB} ==="
        "${SPINEL_BIN}" --no-inline-hot -I"${ZENOO_ROOT}/lib" "${SRC_RB}" -o "${OUT_PATH}" \
            --link "${ZENOO_NATIVE_ARCHIVE}" \
            "${EXTRA_NATIVE_LINKS[@]}" \
            "${ZENOO_SDL_LINK_FLAGS[@]}" \
            --link -lSDL3 \
            --link -lGL \
            --link -lpthread \
            --link -ldl \
            --link -lm
        echo "=== Build Complete! Binary: ${OUT_PATH} ==="
        ;;

    web)
        OUT_PATH="${OUT_PATH:-build/wasm}"
        zenoo_ensure_emscripten
        zenoo_resolve_opt_level "${MODE}"

        PRE_JS="${ZENOO_ROOT}/tools/templates/wasm_pre.js"

        # NTFS 共有違反回避のため Linux 側 /tmp に出力してからコピー
        TMP_OUT="/tmp/zenoo_app_wasm_$$"
        cleanup() {
            rm -rf "${TMP_OUT}"
        }
        trap cleanup EXIT
        mkdir -p "${TMP_OUT}" "${OUT_PATH}"

        SPINEL_DEBUG_FLAG=()
        if [ "${DEBUG_FLAGS:-}" = "-g" ]; then
            SPINEL_DEBUG_FLAG=(-g)
        fi

        if [ "${AUDIO_WORKLET}" -eq 1 ]; then
            CACHE_DIR="${CACHE_DIR:-${HOME}/.cache/zenoo_wasm/${OPT_LEVEL#-}_aw}"
            CPU_CORES=$(nproc 2>/dev/null || echo 4)
            PRE_JS_AW="${ZENOO_ROOT}/tools/templates/wasm_pre_aw.js"

            echo "=== [1/3] Preparing Zenoo C Kernel & Spinel RT for AudioWorklet Wasm (${OPT_LEVEL}) ==="
            zenoo_build_wasm_aw_objs "${CACHE_DIR}" "${OPT_LEVEL}" "${CPU_CORES}"
            zenoo_build_wasm_aw_spinel_rt "${CACHE_DIR}" "${OPT_LEVEL}" "${CPU_CORES}"
            echo "  -> ${ZENOO_WASM_AW_SPINEL_RT}"

            AW_OBJ_ARGS=()
            for src in "${ZENOO_WASM_C_SRCS[@]}"; do
                base="$(basename "${src}" .c)"
                AW_OBJ_ARGS+=("${CACHE_DIR}/${base}.o")
            done
            if [ "${USE_SYNTH}" -eq 1 ]; then
                zenoo_build_wasm_aw_synth_obj "${CACHE_DIR}" "${OPT_LEVEL}"
                AW_OBJ_ARGS+=("${ZENOO_WASM_AW_SYNTH_OBJ}")
                echo "  -> ${ZENOO_WASM_AW_SYNTH_OBJ}"
            fi

            echo "=== [2/3] Generating C source with Spinel (wasm32-emscripten) ==="
            "${SPINEL_BIN}" -c --target=wasm32-emscripten --no-inline-hot \
                "${SPINEL_DEBUG_FLAG[@]}" \
                -I"${ZENOO_ROOT}/lib" "${SRC_RB}" \
                -o "${TMP_OUT}/app.c"

            AW_PRELOAD_ARGS=()
            if [ -n "${ASSETS_DIR}" ] && [ -d "${ASSETS_DIR}" ]; then
                AW_PRELOAD_ARGS+=("--preload-file=${ASSETS_DIR}@/assets")
            fi

            echo "=== [3/3] Linking AudioWorklet Wasm + WebGL App (Mode: ${BUILD_MODE_NAME}, ${OPT_LEVEL}) ==="
            emcc "${OPT_LEVEL}" ${DEBUG_FLAGS:--g0} -Wno-all -ffunction-sections -fdata-sections \
                -I"${SPINEL_DIR}/lib" -I"${ZENOO_ROOT}/include" \
                -pthread -DMA_ENABLE_AUDIO_WORKLETS \
                -sUSE_SDL=3 -sSUPPORT_LONGJMP=emscripten -sMAX_WEBGL_VERSION=2 -sMIN_WEBGL_VERSION=2 \
                -sAUDIO_WORKLET=1 -sWASM_WORKERS=1 -sASYNCIFY \
                -sSTACK_SIZE=8MB -sINITIAL_MEMORY=67108864 -sALLOW_MEMORY_GROWTH=1 -sMAXIMUM_MEMORY=536870912 \
                -sEXIT_RUNTIME=1 -sWASM=1 -sMINIFY_HTML=0 \
                -sEXPORTED_FUNCTIONS=_main,_zen_push_char,_zen_push_touch,_zen_web_clipboard_begin,_zen_web_clipboard_push_char,_zen_web_clipboard_end,_zen_web_storage_begin,_zen_web_storage_push_char \
                -sEXPORTED_RUNTIME_METHODS=FS,IDBFS -lidbfs.js \
                -Wl,--gc-sections -Wl,--wrap=sp_fin_run_exit \
                --pre-js="${PRE_JS}" \
                --pre-js="${PRE_JS_AW}" \
                --shell-file="${SHELL_FILE}" \
                "${AW_PRELOAD_ARGS[@]}" \
                "${TMP_OUT}/app.c" \
                "${AW_OBJ_ARGS[@]}" \
                "${ZENOO_WASM_AW_SPINEL_RT}" \
                -o "${TMP_OUT}/index.html"

            zenoo_patch_emscripten_js "${TMP_OUT}/index.js"
            rm -f "${TMP_OUT}/app.c"
            cp "${TMP_OUT}"/* "${OUT_PATH}/"
            zenoo_write_coi_headers_file "${OUT_PATH}"
            echo "=== AudioWorklet Wasm Build Complete! Output: ${OUT_PATH}/index.html ==="
            echo "  -> COOP/COEP headers file generated: ${OUT_PATH}/_headers"
            echo "  -> Local preview: zenoo serve ${OUT_PATH}"
        else
            CACHE_DIR="${CACHE_DIR:-${HOME}/.cache/zenoo_wasm/${OPT_LEVEL#-}}"
            echo "=== [1/2] Preparing Zenoo C Kernel for Wasm (${OPT_LEVEL}) ==="
            zenoo_build_wasm_objs "${CACHE_DIR}" "${OPT_LEVEL}" 1

            zenoo_setup_wasm_flags "${CACHE_DIR}" "${PRE_JS}" "${ASSETS_DIR}" "${OPT_LEVEL}" "${DEBUG_FLAGS:--g0}"

            EXTRA_WASM_LINKS=()
            if [ "${USE_SYNTH}" -eq 1 ]; then
                zenoo_build_wasm_synth_obj "${CACHE_DIR}" "${OPT_LEVEL}"
                EXTRA_WASM_LINKS+=(--link "${ZENOO_WASM_SYNTH_OBJ}")
                echo "  -> ${ZENOO_WASM_SYNTH_OBJ}"
            fi

            echo "=== [2/2] Building Wasm + WebGL App (Mode: ${BUILD_MODE_NAME}, ${OPT_LEVEL}) ==="
            "${SPINEL_BIN}" --target=wasm32-emscripten --no-inline-hot "-O${OPT_NUM}" \
                "${SPINEL_DEBUG_FLAG[@]}" \
                -I"${ZENOO_ROOT}/lib" "${SRC_RB}" \
                -o "${TMP_OUT}/index.html" \
                "${ZENOO_WASM_LINK_FLAGS[@]}" \
                "${EXTRA_WASM_LINKS[@]}" \
                --link "--shell-file=${SHELL_FILE}"

            zenoo_patch_emscripten_js "${TMP_OUT}/index.js"
            cp "${TMP_OUT}"/* "${OUT_PATH}/"
            echo "=== Wasm Build Complete! Output: ${OUT_PATH}/index.html ==="
        fi
        ;;

    *)
        echo "Error: Unknown target '${TARGET}' (expected 'native' or 'web')"
        exit 1
        ;;
esac
