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

case "${TARGET}" in
    native)
        OUT_PATH="${OUT_PATH:-build/$(basename "${SRC_RB}" .rb)}"
        echo "=== [1/2] Preparing Zenoo Spinel C Archive (cached) ==="
        zenoo_build_native_archive "${NATIVE_CACHE_DIR:-${HOME}/.cache/zenoo_native}"
        echo "  -> ${ZENOO_NATIVE_ARCHIVE}"

        mkdir -p "$(dirname "${OUT_PATH}")"
        echo "=== [2/2] AOT Compiling Ruby app: ${SRC_RB} ==="
        "${SPINEL_BIN}" --no-inline-hot -I"${ZENOO_ROOT}/lib" "${SRC_RB}" -o "${OUT_PATH}" \
            --link "${ZENOO_NATIVE_ARCHIVE}" \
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

        CACHE_DIR="${CACHE_DIR:-${HOME}/.cache/zenoo_wasm/${OPT_LEVEL#-}}"
        echo "=== [1/2] Preparing Zenoo C Kernel for Wasm (${OPT_LEVEL}) ==="
        zenoo_build_wasm_objs "${CACHE_DIR}" "${OPT_LEVEL}" 1

        PRE_JS="${ZENOO_ROOT}/tools/templates/wasm_pre.js"
        zenoo_setup_wasm_flags "${CACHE_DIR}" "${PRE_JS}" "${ASSETS_DIR}" "${OPT_LEVEL}" "${DEBUG_FLAGS:--g0}"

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

        echo "=== [2/2] Building Wasm + WebGL App (Mode: ${BUILD_MODE_NAME}, ${OPT_LEVEL}) ==="
        "${SPINEL_BIN}" --target=wasm32-emscripten --no-inline-hot "-O${OPT_NUM}" \
            "${SPINEL_DEBUG_FLAG[@]}" \
            -I"${ZENOO_ROOT}/lib" "${SRC_RB}" \
            -o "${TMP_OUT}/index.html" \
            "${ZENOO_WASM_LINK_FLAGS[@]}" \
            --link "--shell-file=${SHELL_FILE}"

        zenoo_patch_emscripten_js "${TMP_OUT}/index.js"
        cp "${TMP_OUT}"/* "${OUT_PATH}/"
        echo "=== Wasm Build Complete! Output: ${OUT_PATH}/index.html ==="
        ;;

    *)
        echo "Error: Unknown target '${TARGET}' (expected 'native' or 'web')"
        exit 1
        ;;
esac
