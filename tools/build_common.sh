#!/usr/bin/env bash
# ====================================================
# Zenoo 共通ビルド定義 (tools/build_common.sh)
# tools/build_app.sh, tools/build_pages.sh, tools/build_samples.sh から source される
# ====================================================

ZENOO_ROOT="${ZENOO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

ZENOO_COMMON_C_SRCS=(
    "src/zenoo_window.c"
    "src/zenoo_input.c"
    "src/zenoo_vibration.c"
    "src/zenoo_image.c"
    "src/zenoo_gfx.c"
    "src/zenoo_font.c"
    "src/zenoo_audio.c"
    "src/zenoo_batch.c"
    "src/zenoo_ffi_shim.c"
)

ZENOO_NATIVE_C_SRCS=("src/glad.c" "${ZENOO_COMMON_C_SRCS[@]}")
ZENOO_WASM_C_SRCS=("${ZENOO_COMMON_C_SRCS[@]}")

# オプション C 拡張ソース
ZENOO_EXT_SYNTH_C_SRC="ext/zenoo_synth/zenoo_synth.c"

# Spinel コンパイラの場所を解決
zenoo_find_spinel() {
    SPINEL_DIR="${SPINEL_DIR:-${HOME}/spinel}"
    if [ -f "${SPINEL_DIR}/bin/spinel" ]; then
        SPINEL_BIN="${SPINEL_DIR}/bin/spinel"
    else
        SPINEL_BIN="spinel"
    fi
}

# Emscripten 環境と Spinel Emscripten ランタイムを検証・有効化
zenoo_ensure_emscripten() {
    if [ -z "${EMSDK:-}" ]; then
        if [ -f "${HOME}/emsdk/emsdk_env.sh" ]; then
            # shellcheck disable=SC1091
            source "${HOME}/emsdk/emsdk_env.sh" > /dev/null 2>&1
        else
            echo "Error: EMSDK not found in ${HOME}/emsdk"
            exit 1
        fi
    fi

    SPINEL_DIR="${SPINEL_DIR:-${HOME}/spinel}"
    SPINEL_EM_RT="${SPINEL_DIR}/lib/wasm32-emscripten/libspinel_rt.a"
    if [ ! -f "${SPINEL_EM_RT}" ]; then
        echo "Error: ${SPINEL_EM_RT} not found. Run 'make emscripten-rt' in ${SPINEL_DIR}."
        exit 1
    fi
}

# ビルドモードから最適化レベルを決定
#   dev|fast : -O1 (ビルド時間優先)
#   release  : -O2 (標準最適化)
#   max|o3   : -O3 (実行速度優先)
zenoo_resolve_opt_level() {
    local mode="${1:-release}"
    case "${mode}" in
        dev|fast)
            OPT_LEVEL="${OPT_LEVEL:--O1}"
            BUILD_MODE_NAME="dev"
            ;;
        max|o3)
            OPT_LEVEL="${OPT_LEVEL:--O3}"
            BUILD_MODE_NAME="max"
            ;;
        release|*)
            OPT_LEVEL="${OPT_LEVEL:--O2}"
            BUILD_MODE_NAME="release"
            ;;
    esac
    OPT_NUM="${OPT_LEVEL#-O}"
}

# ソース・ヘッダのタイムスタンプを比較して再コンパイル要否を判定
zenoo_needs_c_rebuild() {
    local src="$1"
    local obj="$2"
    [ ! -f "${obj}" ] && return 0
    [ "${src}" -nt "${obj}" ] && return 0
    local h
    for h in "${ZENOO_ROOT}"/include/*.h "${ZENOO_ROOT}"/include/glad/*.h "${ZENOO_ROOT}"/ext/zenoo_synth/*.h; do
        [ -e "${h}" ] && [ "${h}" -nt "${obj}" ] && return 0
    done
    return 1
}

# Ruby エントリファイルから require / require_relative を再帰走査し、zenoo/ext/synth を使用していれば 0 を返す
zenoo_detect_uses_synth() {
    local entry_rb="$1"
    ruby -e '
entry = File.expand_path(ARGV[0])
zenoo_lib = File.expand_path("lib", ARGV[1])
visited = {}
queue = [entry]
uses_synth = false

while (path = queue.shift)
  next if visited[path] || !File.file?(path)
  visited[path] = true
  src = File.read(path, encoding: "UTF-8", invalid: :replace, undef: :replace)
  src.scan(/\brequire(?:_relative)?\s*\(?\s*["\x27]([^"\x27]+)["\x27]\s*\)?/) do |m|
    req = m[0]
    if req == "zenoo/ext/synth" || req.end_with?("/zenoo/ext/synth") || req.end_with?("ext/synth.rb")
      uses_synth = true
      break
    end
    dir = File.dirname(path)
    candidates = []
    if req.start_with?(".")
      candidates << File.expand_path(req, dir)
      candidates << File.expand_path("#{req}.rb", dir)
    else
      candidates << File.expand_path(req, dir)
      candidates << File.expand_path("#{req}.rb", dir)
      candidates << File.expand_path(req, zenoo_lib)
      candidates << File.expand_path("#{req}.rb", zenoo_lib)
    end
    cand = candidates.find { |c| File.file?(c) }
    queue << cand if cand && !visited[cand]
  end
  break if uses_synth
end
exit(uses_synth ? 0 : 1)
' "${entry_rb}" "${ZENOO_ROOT}"
}

# Linux ネイティブ向け synth 拡張オブジェクト (zenoo_synth.o) を差分ビルド
zenoo_build_native_synth_obj() {
    local cache_dir="${1:-${HOME}/.cache/zenoo_native}"
    mkdir -p "${cache_dir}"
    local src="${ZENOO_ROOT}/${ZENOO_EXT_SYNTH_C_SRC}"
    local obj="${cache_dir}/zenoo_synth.o"
    if zenoo_needs_c_rebuild "${src}" "${obj}"; then
        gcc -O2 -fPIC -I"${ZENOO_ROOT}/include" -I"${ZENOO_ROOT}/ext/zenoo_synth" -c "${src}" -o "${obj}"
    fi
    ZENOO_NATIVE_SYNTH_OBJ="${obj}"
}

# Wasm 向け synth 拡張オブジェクト (zenoo_synth.o) を差分ビルド
zenoo_build_wasm_synth_obj() {
    local cache_dir="$1"
    local opt_level="$2"
    mkdir -p "${cache_dir}"
    local src="${ZENOO_ROOT}/${ZENOO_EXT_SYNTH_C_SRC}"
    local obj="${cache_dir}/zenoo_synth.o"
    if zenoo_needs_c_rebuild "${src}" "${obj}"; then
        emcc -c "${opt_level}" -s USE_SDL=3 -s SUPPORT_LONGJMP=emscripten -I"${ZENOO_ROOT}/include" -I"${ZENOO_ROOT}/ext/zenoo_synth" "${src}" -o "${obj}"
    fi
    ZENOO_WASM_SYNTH_OBJ="${obj}"
}

# Linux ネイティブ向け Zenoo C カーネルアーカイブ (libzenoo_spinel.a) を差分ビルド
zenoo_build_native_archive() {
    local cache_dir="${1:-${HOME}/.cache/zenoo_native}"
    mkdir -p "${cache_dir}"

    local sdl_inc=""
    ZENOO_SDL_LINK_FLAGS=()
    if [ -d "${HOME}/.local/include/SDL3" ]; then
        sdl_inc="-I${HOME}/.local/include"
    fi
    if [ -d "${HOME}/.local/lib/x86_64-linux-gnu" ]; then
        ZENOO_SDL_LINK_FLAGS+=(--link "-L${HOME}/.local/lib/x86_64-linux-gnu" --link "-Wl,--disable-new-dtags,-rpath,${HOME}/.local/lib/x86_64-linux-gnu")
    fi

    local archive="${cache_dir}/libzenoo_spinel.a"
    local need_ar=0
    local objs=()
    local src base obj
    for src in "${ZENOO_NATIVE_C_SRCS[@]}"; do
        base="$(basename "${src}" .c)"
        obj="${cache_dir}/${base}.o"
        objs+=("${obj}")
        if zenoo_needs_c_rebuild "${ZENOO_ROOT}/${src}" "${obj}"; then
            gcc -O2 -fPIC -I"${ZENOO_ROOT}/include" ${sdl_inc} -c "${ZENOO_ROOT}/${src}" -o "${obj}"
            need_ar=1
        fi
    done

    if [ "${need_ar}" -eq 1 ] || [ ! -f "${archive}" ]; then
        rm -f "${archive}"
        ar rcs "${archive}" "${objs[@]}"
    fi

    ZENOO_NATIVE_ARCHIVE="${archive}"
}

# Wasm 向け Zenoo C カーネル .o 群を差分ビルド（c_jobs > 1 で並列実行）
zenoo_build_wasm_objs() {
    local cache_dir="$1"
    local opt_level="$2"
    local c_jobs="${3:-1}"
    mkdir -p "${cache_dir}"

    if [ "${c_jobs}" -le 1 ]; then
        local src base obj
        for src in "${ZENOO_WASM_C_SRCS[@]}"; do
            base="$(basename "${src}" .c)"
            obj="${cache_dir}/${base}.o"
            if zenoo_needs_c_rebuild "${ZENOO_ROOT}/${src}" "${obj}"; then
                emcc -c "${opt_level}" -s USE_SDL=3 -s SUPPORT_LONGJMP=emscripten -I"${ZENOO_ROOT}/include" "${ZENOO_ROOT}/${src}" -o "${obj}"
            fi
        done
        return 0
    fi

    local c_pids=()
    local src base obj done_pid next_pids p
    for src in "${ZENOO_WASM_C_SRCS[@]}"; do
        base="$(basename "${src}" .c)"
        obj="${cache_dir}/${base}.o"
        if zenoo_needs_c_rebuild "${ZENOO_ROOT}/${src}" "${obj}"; then
            while [ "${#c_pids[@]}" -ge "${c_jobs}" ]; do
                done_pid=""
                if ! wait -n -p done_pid "${c_pids[@]}"; then
                    echo "Error: C compilation job (PID: ${done_pid}) failed."
                    for p in "${c_pids[@]}"; do
                        kill "${p}" 2>/dev/null || true
                    done
                    exit 1
                fi
                next_pids=()
                for p in "${c_pids[@]}"; do
                    [ "${p}" != "${done_pid}" ] && next_pids+=("${p}")
                done
                c_pids=("${next_pids[@]}")
            done
            emcc -c "${opt_level}" -s USE_SDL=3 -s SUPPORT_LONGJMP=emscripten -I"${ZENOO_ROOT}/include" "${ZENOO_ROOT}/${src}" -o "${obj}" &
            c_pids+=($!)
        fi
    done

    for p in "${c_pids[@]}"; do
        if ! wait "${p}"; then
            echo "Error: C compilation job (PID: ${p}) failed."
            exit 1
        fi
    done
}

# Emscripten 共通ベースフラグおよび Spinel 向けリンクフラグ配列を構築
zenoo_setup_wasm_flags() {
    local cache_dir="$1"
    local pre_js_path="$2"
    local preload_assets_dir="${3:-}"
    local opt_level="${4:-${OPT_LEVEL:--O2}}"
    local debug_flags="${5:-${DEBUG_FLAGS:--g0}}"

    ZENOO_EMCC_BASE_FLAGS=(
        "${opt_level}"
        ${debug_flags}
        -s USE_SDL=3
        -s SUPPORT_LONGJMP=emscripten
        -s MAX_WEBGL_VERSION=2
        -s MIN_WEBGL_VERSION=2
        -s STACK_SIZE=8MB
        -s INITIAL_MEMORY=67108864
        -s ALLOW_MEMORY_GROWTH=1
        -s EXIT_RUNTIME=1
        -s WASM=1
        -s MINIFY_HTML=0
        -s EXPORTED_FUNCTIONS="['_main','_zen_push_char','_zen_push_touch','_zen_web_clipboard_begin','_zen_web_clipboard_push_char','_zen_web_clipboard_end','_zen_web_storage_begin','_zen_web_storage_push_char']"
        -s EXPORTED_RUNTIME_METHODS="['FS','IDBFS']"
        -lidbfs.js
    )

    ZENOO_WASM_LINK_FLAGS=()
    local src base
    for src in "${ZENOO_WASM_C_SRCS[@]}"; do
        base="$(basename "${src}" .c)"
        ZENOO_WASM_LINK_FLAGS+=(--link "${cache_dir}/${base}.o")
    done

    ZENOO_WASM_LINK_FLAGS+=(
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
        --link "--pre-js=${pre_js_path}"
    )

    if [ -n "${preload_assets_dir}" ] && [ -d "${preload_assets_dir}" ]; then
        ZENOO_WASM_LINK_FLAGS+=(--link "--preload-file=${preload_assets_dir}@/assets")
    fi
}

# Wasm AudioWorklet 向け synth 拡張オブジェクト (zenoo_synth.o) を差分ビルド
zenoo_build_wasm_aw_synth_obj() {
    local cache_dir="$1"
    local opt_level="$2"
    mkdir -p "${cache_dir}"
    local src="${ZENOO_ROOT}/${ZENOO_EXT_SYNTH_C_SRC}"
    local obj="${cache_dir}/zenoo_synth.o"
    if zenoo_needs_c_rebuild "${src}" "${obj}"; then
        emcc -c "${opt_level}" -pthread -s USE_SDL=3 -s SUPPORT_LONGJMP=emscripten -s WASM_WORKERS=1 -I"${ZENOO_ROOT}/include" -I"${ZENOO_ROOT}/ext/zenoo_synth" "${src}" -o "${obj}"
    fi
    ZENOO_WASM_AW_SYNTH_OBJ="${obj}"
}

# Wasm AudioWorklet 向け Zenoo C カーネル .o 群を差分ビルド（c_jobs > 1 で並列実行）
zenoo_build_wasm_aw_objs() {
    local cache_dir="$1"
    local opt_level="$2"
    local c_jobs="${3:-1}"
    mkdir -p "${cache_dir}"

    local aw_cflags=("-c" "${opt_level}" "-pthread" "-DMA_ENABLE_AUDIO_WORKLETS" "-s" "USE_SDL=3" "-s" "SUPPORT_LONGJMP=emscripten" "-s" "WASM_WORKERS=1" "-I${ZENOO_ROOT}/include")

    if [ "${c_jobs}" -le 1 ]; then
        local src base obj
        for src in "${ZENOO_WASM_C_SRCS[@]}"; do
            base="$(basename "${src}" .c)"
            obj="${cache_dir}/${base}.o"
            if zenoo_needs_c_rebuild "${ZENOO_ROOT}/${src}" "${obj}"; then
                emcc "${aw_cflags[@]}" "${ZENOO_ROOT}/${src}" -o "${obj}"
            fi
        done
        return 0
    fi

    local c_pids=()
    local src base obj done_pid next_pids p
    for src in "${ZENOO_WASM_C_SRCS[@]}"; do
        base="$(basename "${src}" .c)"
        obj="${cache_dir}/${base}.o"
        if zenoo_needs_c_rebuild "${ZENOO_ROOT}/${src}" "${obj}"; then
            while [ "${#c_pids[@]}" -ge "${c_jobs}" ]; do
                done_pid=""
                if ! wait -n -p done_pid "${c_pids[@]}"; then
                    echo "Error: AudioWorklet C compilation job (PID: ${done_pid}) failed."
                    for p in "${c_pids[@]}"; do
                        kill "${p}" 2>/dev/null || true
                    done
                    exit 1
                fi
                next_pids=()
                for p in "${c_pids[@]}"; do
                    [ "${p}" != "${done_pid}" ] && next_pids+=("${p}")
                done
                c_pids=("${next_pids[@]}")
            done
            emcc "${aw_cflags[@]}" "${ZENOO_ROOT}/${src}" -o "${obj}" &
            c_pids+=($!)
        fi
    done

    for p in "${c_pids[@]}"; do
        if ! wait "${p}"; then
            echo "Error: AudioWorklet C compilation job (PID: ${p}) failed."
            exit 1
        fi
    done
}

# Wasm AudioWorklet 向け Spinel ランタイムアーカイブ (libspinel_rt_aw.a) を差分ビルド
# ※ Spinel 本体リポジトリを汚さず Zenoo 側のキャッシュディレクトリに保持する
zenoo_build_wasm_aw_spinel_rt() {
    local cache_dir="$1"
    local opt_level="$2"
    local c_jobs="${3:-1}"
    local rt_dir="${cache_dir}/spinel_rt"
    local archive="${cache_dir}/libspinel_rt_aw.a"
    mkdir -p "${rt_dir}/regexp" "${rt_dir}/emscripten"

    local rt_members
    rt_members="$(cd "${SPINEL_DIR}" && make -pn 2>/dev/null | awk -F= '/^RT_MEMBERS *=/{print $2; exit}')"
    if [ -z "${rt_members}" ]; then
        rt_members="sp_bigint sp_crypto sp_pack sp_time sp_core sp_net sp_system sp_gc sp_slab sp_alloc sp_dtoa sp_marshal sp_format sp_format_nf sp_string sp_inspect sp_poly_cold sp_array sp_str sp_str_cold sp_str_crypt sp_hash sp_proc sp_exc sp_re sp_random sp_fiber sp_sched sp_io sp_iobuffer sp_cold sp_enum_str sp_process sp_process_status sp_rtclass sp_dsend"
    fi

    local srcs=()
    local objs=()
    local f base m
    for f in "${SPINEL_DIR}"/lib/regexp/*.c; do
        [ -f "${f}" ] || continue
        base="$(basename "${f}" .c)"
        srcs+=("${f}")
        objs+=("${rt_dir}/regexp/${base}.o")
    done
    for f in "${SPINEL_DIR}"/lib/emscripten/*.c; do
        [ -f "${f}" ] || continue
        base="$(basename "${f}" .c)"
        srcs+=("${f}")
        objs+=("${rt_dir}/emscripten/${base}.o")
    done
    for m in ${rt_members}; do
        f="${SPINEL_DIR}/lib/${m}.c"
        [ -f "${f}" ] || continue
        srcs+=("${f}")
        objs+=("${rt_dir}/${m}.o")
    done

    local need_ar=0
    local i src obj
    local c_pids=()
    local done_pid next_pids p
    local inc_flags=("-I${SPINEL_DIR}/lib" "-I${SPINEL_DIR}/lib/regexp" "-I${SPINEL_DIR}/lib/regexp/shim")

    for i in "${!srcs[@]}"; do
        src="${srcs[$i]}"
        obj="${objs[$i]}"
        if [ ! -f "${obj}" ] || [ "${src}" -nt "${obj}" ]; then
            need_ar=1
            if [ "${c_jobs}" -le 1 ]; then
                emcc -c "${opt_level}" -Wno-all -ffunction-sections -fdata-sections -pthread -sSUPPORT_LONGJMP=emscripten -sWASM_WORKERS=1 "${inc_flags[@]}" "${src}" -o "${obj}"
            else
                while [ "${#c_pids[@]}" -ge "${c_jobs}" ]; do
                    done_pid=""
                    if ! wait -n -p done_pid "${c_pids[@]}"; then
                        echo "Error: Spinel AW runtime compilation failed (PID: ${done_pid})."
                        for p in "${c_pids[@]}"; do
                            kill "${p}" 2>/dev/null || true
                        done
                        exit 1
                    fi
                    next_pids=()
                    for p in "${c_pids[@]}"; do
                        [ "${p}" != "${done_pid}" ] && next_pids+=("${p}")
                    done
                    c_pids=("${next_pids[@]}")
                done
                emcc -c "${opt_level}" -Wno-all -ffunction-sections -fdata-sections -pthread -sSUPPORT_LONGJMP=emscripten -sWASM_WORKERS=1 "${inc_flags[@]}" "${src}" -o "${obj}" &
                c_pids+=($!)
            fi
        fi
    done

    for p in "${c_pids[@]}"; do
        if ! wait "${p}"; then
            echo "Error: Spinel AW runtime compilation failed (PID: ${p})."
            exit 1
        fi
    done

    if [ "${need_ar}" -eq 1 ] || [ ! -f "${archive}" ]; then
        rm -f "${archive}"
        emar rcs "${archive}" "${objs[@]}"
    fi

    ZENOO_WASM_AW_SPINEL_RT="${archive}"
}

# Cloudflare Pages / Netlify 互換の COOP/COEP _headers ファイルを出力
zenoo_write_coi_headers_file() {
    local out_dir="$1"
    mkdir -p "${out_dir}"
    cat <<'EOF' > "${out_dir}/_headers"
/*
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp
EOF
}

# Emscripten 出力 JS の進捗計算パッチを適用
zenoo_patch_emscripten_js() {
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
