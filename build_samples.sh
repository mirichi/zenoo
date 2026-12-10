#!/usr/bin/env bash
set -e

# ====================================================
# Zenoo サンプル専用 Wasm ビルドスクリプト
# samples/*.rb をビルドし ../zenoo-pages/samples/<name>/ に配置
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

PAGES_ROOT="${PAGES_ROOT:-../zenoo-pages}"
DOCS_SAMPLES_DIR="${PAGES_ROOT}/samples"
mkdir -p "${DOCS_SAMPLES_DIR}"
touch "${PAGES_ROOT}/.nojekyll"

# サンプル一覧目次 (../zenoo-pages/samples/index.html) を更新
DOCS_SAMPLES_DIR="${DOCS_SAMPLES_DIR}" ruby tools/generate_sample_pages.rb

# ビルドモード判定 (サイズより速度優先)
case "${BUILD_MODE:-dev}" in
    release)
        OPT_LEVEL="${OPT_LEVEL:--O2}"
        ;;
    max|o3)
        OPT_LEVEL="${OPT_LEVEL:--O3}"
        ;;
    dev|fast|*)
        OPT_LEVEL="${OPT_LEVEL:--O1}"
        ;;
esac
OPT_NUM="${OPT_LEVEL#-O}"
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

COMMON_SPINEL_LINK_FLAGS=(
    --link "${CACHE_DIR}/zenoo_window.o"
    --link "${CACHE_DIR}/zenoo_input.o"
    --link "${CACHE_DIR}/zenoo_vibration.o"
    --link "${CACHE_DIR}/zenoo_image.o"
    --link "${CACHE_DIR}/zenoo_gfx.o"
    --link "${CACHE_DIR}/zenoo_font.o"
    --link "${CACHE_DIR}/zenoo_audio.o"
    --link "${CACHE_DIR}/zenoo_synth.o"
    --link "${CACHE_DIR}/zenoo_batch.o"
    --link "${CACHE_DIR}/zenoo_ffi_shim.o"
    --link -sUSE_SDL=3
    --link -sMAX_WEBGL_VERSION=2
    --link -sMIN_WEBGL_VERSION=2
    --link -sINITIAL_MEMORY=67108864
    --link -sWASM=1
    --link -sMINIFY_HTML=0
    --link -sEXPORTED_FUNCTIONS=_main,_zen_push_char,_zen_push_touch,_zen_web_clipboard_begin,_zen_web_clipboard_push_char,_zen_web_clipboard_end,_zen_web_storage_begin,_zen_web_storage_push_char
    --link -sEXPORTED_RUNTIME_METHODS=FS,IDBFS
    --link -lidbfs.js
    --link -Wl,--wrap=sp_fin_run_exit
    --link "--pre-js=${STAGE_DIR}/tools/templates/wasm_pre.js"
    --link "--preload-file=${STAGE_DIR}/assets@/assets"
)

patch_emscripten_js() {
    ruby -e '
p = ARGV[0]
begin
  s = File.read(p, encoding: "UTF-8")
  s = s.gsub("const total=Number(headers.get(\"Content-Length\")||packageSize);", "const total=packageSize||Number(headers.get(\"Content-Length\")||0);")
  if s.include?("totalLoaded+=download.loaded;totalSize+=download.total}") && !s.include?("totalSize=Math.max(totalSize,totalLoaded);")
    s = s.gsub("totalLoaded+=download.loaded;totalSize+=download.total}", "totalLoaded+=download.loaded;totalSize+=download.total}totalSize=Math.max(totalSize,totalLoaded);")
  end
  File.write(p, s, mode: "wb:UTF-8")
rescue => e
  puts "Failed to patch #{p} #{e}"
end
' "$1"
}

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

    "${SPINEL_BIN}" --target=wasm32-emscripten --no-inline-hot "-O${OPT_NUM}" \
        "${SPINEL_DEBUG_FLAG[@]}" \
        -I"${STAGE_DIR}/lib" "${STAGE_DIR}/${src_rb}" \
        -o "${tmp_out}/index.html" \
        "${COMMON_SPINEL_LINK_FLAGS[@]}" \
        --link "--shell-file=${STAGE_DIR}/${shell_file}"

    patch_emscripten_js "${tmp_out}/index.js"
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
