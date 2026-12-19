#!/usr/bin/env bash
set -e

# ====================================================
# Zenoo サンプル専用 Wasm ビルドスクリプト (tools/build_samples.sh)
# samples/*.rb をビルドし ../zenoo-pages/samples/<name>/ に配置
# ====================================================

ZENOO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ZENOO_ROOT}"
# shellcheck disable=SC1091
source "${ZENOO_ROOT}/tools/build_common.sh"

# 1. Emscripten 環境の有効化 & Spinel 確認
zenoo_find_spinel
zenoo_ensure_emscripten

PAGES_ROOT="${PAGES_ROOT:-../zenoo-pages}"
DOCS_SAMPLES_DIR="${PAGES_ROOT}/samples"
mkdir -p "${DOCS_SAMPLES_DIR}"
touch "${PAGES_ROOT}/.nojekyll"

# サンプル一覧目次 (../zenoo-pages/samples/index.html) を更新
DOCS_SAMPLES_DIR="${DOCS_SAMPLES_DIR}" ruby tools/generate_sample_pages.rb

# ビルドモード判定 (サイズより速度優先、サンプルは dev = -O1 がデフォルト)
zenoo_resolve_opt_level "${BUILD_MODE:-dev}"
DEBUG_FLAGS="${DEBUG_FLAGS:--g0}"
SPINEL_DEBUG_FLAG=()
if [ "$DEBUG_FLAGS" = "-g" ]; then
    SPINEL_DEBUG_FLAG=(-g)
fi

CACHE_DIR="${CACHE_DIR:-${HOME}/.cache/zenoo_wasm/${OPT_LEVEL#-}}"
WORK_ROOT="/tmp/zenoo_sample_wasm_$$"
STAGE_DIR="${WORK_ROOT}/stage"
OUT_ROOT="${WORK_ROOT}/out"

cleanup() {
    rm -rf "${WORK_ROOT}"
}
trap cleanup EXIT

mkdir -p "${CACHE_DIR}" "${STAGE_DIR}" "${OUT_ROOT}"
cp -a assets lib ext samples tools include "${STAGE_DIR}/"

# 2. Zenoo C カーネル共通オブジェクトのキャッシュ確認
zenoo_build_wasm_objs "${CACHE_DIR}" "${OPT_LEVEL}" 1
zenoo_setup_wasm_flags "${CACHE_DIR}" "${STAGE_DIR}/tools/templates/wasm_pre.js" "${STAGE_DIR}/assets" "${OPT_LEVEL}" "${DEBUG_FLAGS}"

build_single_sample() {
    local name="$1"
    local src_rb="samples/${name}.rb"
    local shell_file="tools/templates/sample_shell.html"
    local out_dir="${DOCS_SAMPLES_DIR}/${name}"
    local tmp_out="${OUT_ROOT}/${name}"

    if [ ! -f "${src_rb}" ]; then
        echo "Error: Sample file not found: ${src_rb}"
        return 1
    fi

    echo "=== Building Sample: ${name} ==="
    mkdir -p "${out_dir}"
    rm -rf "${tmp_out}"
    mkdir -p "${tmp_out}"

    local extra_links=()
    if zenoo_detect_uses_synth "${STAGE_DIR}/${src_rb}"; then
        zenoo_build_wasm_synth_obj "${CACHE_DIR}" "${OPT_LEVEL}"
        extra_links+=(--link "${ZENOO_WASM_SYNTH_OBJ}")
    fi

    "${SPINEL_BIN}" --target=wasm32-emscripten --no-inline-hot "-O${OPT_NUM}" \
        "${SPINEL_DEBUG_FLAG[@]}" \
        -I"${STAGE_DIR}/lib" "${STAGE_DIR}/${src_rb}" \
        -o "${tmp_out}/index.html" \
        "${ZENOO_WASM_LINK_FLAGS[@]}" \
        "${extra_links[@]}" \
        --link "--shell-file=${STAGE_DIR}/${shell_file}"

    zenoo_patch_emscripten_js "${tmp_out}/index.js"
    ruby tools/generate_sample_pages.rb --inject "${tmp_out}/index.html" "${src_rb}"

    cp "${tmp_out}"/* "${out_dir}/"
    rm -rf "${tmp_out}"
    echo "-> Sample ${name} build done: ${out_dir}/index.html"
}

TARGET="${1:-all}"

if [ "$TARGET" = "all" ]; then
    echo "=== Building ALL Samples ==="
    for sample_name in $(ruby tools/generate_sample_pages.rb --list); do
        build_single_sample "$sample_name"
    done
else
    clean_target=$(basename "$TARGET" .rb)
    build_single_sample "$clean_target"
fi

echo "=== All requested samples built successfully! ==="
