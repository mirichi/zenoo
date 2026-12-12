# frozen_string_literal: true

# CRuby / Spinel AOT 共通ネイティブラッパー層
# 低レベル FFI 境界 (`Zenoo::Native::C`) をラップし、
# `Zenoo::Image` および `Zenoo::Native::*` の統一 API を提供する。

module Zenoo
  # Zenoo エンジンのバージョン定数
  VERSION = Native::C.zen_get_version

  # Zenoo エンジンのバージョン文字列を返す
  #
  # - 戻り値: `String`
  def self.version
    Native::C.zen_get_version
  end

  module Native
    KIND_IMAGE  = 1
    KIND_SHADER = 2
    KIND_MESH   = 3
    KIND_FONT      = 4
    KIND_SOUND     = 5
    KIND_SNAPSHOT  = 6
    KIND_SYNTH     = 7
    KIND_SYNTH_PCM = 8

    # @api private
    RAW_PTR = Object.new

    # Spinel AOT の ffi_callback 制約用・継承も再オープンもされない静的ブリッジモジュール
    # @api private
    module CallbackBridge
      def self.trigger_gc
        GC.start
      end

      def self.dispatch_frame
        Zenoo::Native::Window.dispatch_frame_callback
      end
    end

    # `box` と `kind` のみを受け取る別メソッドで Proc を生成し、`obj` をクロージャに捕捉させない。
    # @api private
    def self.make_finalizer(box, kind)
      proc do
        p = box[0]
        if p
          box[0] = nil
          C.zen_ffi_destroy_handle(p, kind)
        end
      end
    end

    # `obj` 本体の GC を妨げずにファイナライザを登録する。
    # @api private
    def self.install_finalizer(obj, box, kind)
      ObjectSpace.define_finalizer(obj, make_finalizer(box, kind))
    end
  end

  # ==========================================
  # 1. Zenoo::Image
  # ==========================================
  class Image
    # 内部用: ネイティブポインタ取得
    # @api private
    def __ptr
      @ptr
    end

    # 内部用: ネイティブポインタとファイナライザを紐付け
    # @api private
    def __bind_ptr(ptr)
      @ptr = ptr
      @box = [ptr]
      Native.install_finalizer(self, @box, Native::KIND_IMAGE)
      __refresh_metrics
    end

    # 内部用: C側の画像寸法・正規化UVをRubyインスタンス変数へ同期する
    # @api private
    def __refresh_metrics
      @width = Native::C.zen_ffi_image_width(@ptr)
      @height = Native::C.zen_ffi_image_height(@ptr)
      @x = Native::C.zen_ffi_image_x(@ptr)
      @y = Native::C.zen_ffi_image_y(@ptr)
      @texture_width = Native::C.zen_ffi_image_tex_width(@ptr)
      @texture_height = Native::C.zen_ffi_image_tex_height(@ptr)
      tw = @texture_width.to_f
      th = @texture_height.to_f
      if tw > 0.0 && th > 0.0
        @uv_cached = [@x.to_f / tw, @y.to_f / th, @width.to_f / tw, @height.to_f / th].freeze
      else
        @uv_cached = [0.0, 0.0, 1.0, 1.0].freeze
      end
      nil
    end

    # 内部用: GL コンテキスト破棄前にネイティブリソースを即時解放する（以後ファイナライザは何もしない）
    # @api private
    def __release_native
      p = @box[0]
      return unless p
      @box[0] = nil
      @ptr = nil
      Native::C.zen_ffi_destroy_handle(p, Native::KIND_IMAGE)
    end

    # 新しい `Image` を生成する（ファイルパス指定、幅・高さ指定、またはオプション付き生成）。
    #
    # - 戻り値: `Image`
    def initialize(*args)
      argc = args.length
      if argc == 2 && args[0].equal?(Native::RAW_PTR)
        raise RuntimeError, "Failed to create Image" unless args[1]

        __bind_ptr(args[1])
        return
      end

      ptr = nil
      if argc >= 1 && args[0].is_a?(String)
        path = args[0]
        ptr = Native::C.zen_image_load(path)
        raise RuntimeError, "Failed to load image: #{path}" unless ptr

        if argc >= 2
          flt = args[1]
          Native::C.zen_image_set_filter(ptr, flt == :nearest ? 0 : 1) if flt == :nearest || flt == :linear
        end
      elsif argc == 2
        w = args[0].to_i
        h = args[1].to_i
        raise ArgumentError, "Image dimensions must be positive (#{w}x#{h})" if w <= 0 || h <= 0

        ptr = Native::C.zen_image_create(w, h)
        raise RuntimeError, "Failed to create Image (#{w}x#{h})" unless ptr
      elsif argc == 3
        w = args[0].to_i
        h = args[1].to_i
        raise ArgumentError, "Image dimensions must be positive (#{w}x#{h})" if w <= 0 || h <= 0

        opt = args[2]
        if opt.is_a?(Integer) && opt > 0
          ptr = Native::C.zen_image_create_msaa(w, h, opt)
          raise RuntimeError, "Failed to create MSAA Image (#{w}x#{h}, #{opt}x)" unless ptr
        else
          ptr = Native::C.zen_image_create(w, h)
          raise RuntimeError, "Failed to create Image (#{w}x#{h})" unless ptr

          Native::C.zen_image_set_filter(ptr, 0) if opt == :nearest
        end
      elsif argc == 4 && args[2] == -1
        w = args[0].to_i
        h = args[1].to_i
        fmt = args[3].to_i
        raise ArgumentError, "Image dimensions must be positive (#{w}x#{h})" if w <= 0 || h <= 0

        ptr = Native::C.zen_image_create_format(w, h, fmt)
        raise RuntimeError, "Failed to create Image format=#{fmt} (#{w}x#{h})" unless ptr
      else
        raise ArgumentError, "wrong arguments for Image.new (given #{argc})"
      end

      __bind_ptr(ptr)
    end

    # 画像ファイルを読み込んで `Image` を生成する。
    #
    # - `path` (`String`): 画像ファイルパス
    # - `filter` (`Symbol | nil`): 省略可（`:nearest` または `:linear`）
    # - 戻り値: `Image`
    def self.load(path, filter = nil)
      filter ? new(path.to_s, filter) : new(path.to_s)
    end

    # RGBA ピクセル配列のバイナリ文字列から `Image` を生成します。
    #
    # - `width` (`Integer`): 画像の幅（ピクセル、1 以上）
    # - `height` (`Integer`): 画像の高さ（ピクセル、1 以上）
    # - `pixels` (`String`): 各ピクセル R, G, B, A（各 1 バイト、`0..255`）でパックされたバイナリ文字列（最低 `width * height * 4` バイト）
    # - `filter:` (`Symbol`, `nil`): テクスチャ補間フィルタ（`:nearest`, `:linear`, `nil`）
    # - 戻り値: `Image`
    def self.from_pixels(width, height, pixels, filter: nil)
      w = width.to_i
      h = height.to_i
      raise ArgumentError, "Image dimensions must be positive (#{w}x#{h})" if w <= 0 || h <= 0
      raise ArgumentError, "Expected binary String for pixels" unless pixels.is_a?(String)

      required = w * h * 4
      if pixels.bytesize < required
        raise ArgumentError, "Pixel data buffer too short (expected #{required} bytes, got #{pixels.bytesize})"
      end

      ptr = Native::C.zen_ffi_image_create_from_pixels(w, h, pixels)
      raise RuntimeError, "Failed to create Image from pixels (#{w}x#{h})" unless ptr

      if filter == :nearest || filter == :linear
        Native::C.zen_image_set_filter(ptr, filter == :nearest ? 0 : 1)
      end
      new(Native::RAW_PTR, ptr)
    end

    # 内部用: ピクセルフォーマットを指定して `Image` を生成する
    # @api private
    def self.create_format(w, h, format)
      new(w.to_i, h.to_i, -1, format.to_i)
    end

    # 内部用: R8（1 チャンネル 8bit）フォーマットの `Image` を生成する
    # @api private
    def self.create_r8(w, h)
      create_format(w, h, 1)
    end

    # MSAA 対応のオフスクリーン描画用 `Image` を生成します。
    #
    # - `w` (`Integer`): 幅（ピクセル）
    # - `h` (`Integer`): 高さ（ピクセル）
    # - `samples` (`Integer`): MSAA サンプル数（デフォルト `4`）
    # - 戻り値: `Image`
    def self.create_msaa(w, h, samples = 4)
      new(w.to_i, h.to_i, samples.to_i)
    end

    # 描画先レンダーターゲットをデフォルトのウィンドウバックバッファに戻します。
    #
    # - 戻り値: `nil`
    def self.reset_render_target
      Native::C.zen_set_render_target(nil)
      nil
    end

    # GC 等により解放された `Image` ハンドル総数を返します（プロファイル・テスト用）。
    #
    # - 戻り値: `Integer`
    # @api private
    def self.free_count
      Native::C.zen_ffi_image_free_count
    end

    # 新規作成される画像にデフォルトで適用されるテクスチャ補間フィルタを取得します。
    #
    # - 戻り値: `Symbol` (`:nearest` または `:linear`)
    def self.default_texture_filter
      Native::C.zen_get_default_texture_filter == 0 ? :nearest : :linear
    end

    # 新規作成される画像のデフォルトのテクスチャ補間フィルタを設定します。
    #
    # - `val` (`Symbol`): `:nearest` または `:linear`
    def self.default_texture_filter=(val)
      Native::C.zen_set_default_texture_filter(val == :nearest ? 0 : 1)
    end

    # 画像の論理幅をピクセル単位で返します。
    #
    # - 戻り値: `Integer`
    def width
      @width
    end

    # 画像の論理高さをピクセル単位で返します。
    #
    # - 戻り値: `Integer`
    def height
      @height
    end

    # 親テクスチャ内におけるこの画像の切り出し開始 X 座標（ピクセル）を返します。
    #
    # - 戻り値: `Integer`
    def x
      @x
    end

    # 親テクスチャ内におけるこの画像の切り出し開始 Y 座標（ピクセル）を返します。
    #
    # - 戻り値: `Integer`
    def y
      @y
    end

    # GPU 上の物理テクスチャ全体の幅をピクセル単位で返します。
    #
    # - 戻り値: `Integer`
    def texture_width
      @texture_width
    end

    # GPU 上の物理テクスチャ全体の高さをピクセル単位で返します。
    #
    # - 戻り値: `Integer`
    def texture_height
      @texture_height
    end

    # OpenGL / WebGL のネイティブテクスチャ ID を返します。
    #
    # - 戻り値: `Integer`
    def texture_id
      Native::C.zen_image_get_texture_id(@ptr)
    end

    # テクスチャ全体における正規化 UV 座標 `[u, v, uw, vh]` を返します。
    #
    # - 戻り値: `Array<Float>` `[u, v, uw, vh]`（0.0 〜 1.0）
    def uv
      @uv_cached
    end

    # この画像が親テクスチャの一部を切り出したサブ画像かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def sub_image?
      Native::C.zen_ffi_image_is_sub(@ptr) != 0
    end

    # この画像に適用されているテクスチャ補間フィルタを取得します。
    #
    # - 戻り値: `Symbol` (`:nearest` または `:linear`)
    def texture_filter
      Native::C.zen_image_get_filter(@ptr) == 0 ? :nearest : :linear
    end

    # この画像の拡大・縮小時のテクスチャ補間フィルタを設定します。
    #
    # - `val` (`Symbol`): `:nearest`（ドット絵向け）または `:linear`（滑らか補間）
    def texture_filter=(val)
      Native::C.zen_image_set_filter(@ptr, val == :nearest ? 0 : 1)
    end

    # 別の `Image` が保持する GPU テクスチャ実体でこの画像のテクスチャを置き換えます。
    #
    # - `src` (`Image`): 置き換え元の画像
    # - 戻り値: `nil`
    def replace_texture!(src)
      Native::C.zen_image_replace_texture(@ptr, src ? src.__ptr : nil)
      __refresh_metrics
      nil
    end

    # MSAA レンダーターゲット用の画像かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def msaa?
      Native::C.zen_ffi_image_msaa_samples(@ptr) > 0
    end

    # MSAA サンプル数を返します（無効時は `0`）。
    #
    # - 戻り値: `Integer`
    def msaa_samples
      Native::C.zen_ffi_image_msaa_samples(@ptr)
    end

    # 内部用: この画像をアクティブなレンダーターゲット (FBO) として設定する
    # @api private
    def set_as_render_target
      Native::C.zen_set_render_target(@ptr)
      nil
    end

    # 部分領域を切り出した新しいサブ `Image` を返します（テクスチャ実体は共有）。
    #
    # - `sx` (`Integer`): 切り出し開始 X 座標
    # - `sy` (`Integer`): 切り出し開始 Y 座標
    # - `sw` (`Integer`): 切り出し幅
    # - `sh` (`Integer`): 切り出し高さ
    # - 戻り値: `Image | nil`
    def sub_image(sx, sy, sw, sh)
      sub_ptr = Native::C.zen_image_sub_image(@ptr, sx.to_i, sy.to_i, sw.to_i, sh.to_i)
      sub_ptr ? Image.new(Native::RAW_PTR, sub_ptr) : nil
    end

    # 内部用: 指定座標のパック済み 32bit ピクセル値 (ABGR) を取得する
    # @api private
    def raw_get_pixel(px, py)
      Native::C.zen_image_get_pixel(@ptr, px.to_i, py.to_i)
    end

    # 内部用: 指定座標にパック済み 32bit ピクセル値 (ABGR) を設定する
    # @api private
    def raw_set_pixel(px, py, packed_color)
      Native::C.zen_image_set_pixel(@ptr, px.to_i, py.to_i, packed_color.to_i & 0xFFFFFFFF)
      nil
    end

    # 内部用: 指定座標に RGBA 各成分 (0..255) でピクセルを設定する
    # @api private
    def raw_set_pixel_rgba(px, py, r, g, b, a)
      Native::C.zen_ffi_image_set_pixel_rgba(@ptr, px.to_i, py.to_i, r.to_i, g.to_i, b.to_i, a.to_i)
      nil
    end

    # 内部用: 画像全体の RGBA ピクセルデータをバイナリ文字列として取得する
    # @api private
    def raw_get_pixels
      w = width
      h = height
      return "" if w <= 0 || h <= 0

      Native::C.zen_ffi_image_get_pixels(@ptr, w * h * 4)
    end

    # 内部用: バイナリ文字列から画像全体の RGBA ピクセルデータを書き込む
    # @api private
    def raw_set_pixels(data)
      str = data.to_s
      required = width * height * 4
      if str.bytesize < required
        raise ArgumentError, "Pixel data buffer too short (expected #{required} bytes, got #{str.bytesize})"
      end

      Native::C.zen_ffi_image_set_pixels(@ptr, str)
      nil
    end

    # CPU 側のピクセル変更を GPU テクスチャへ同期します。
    #
    # - 戻り値: `nil`
    def sync
      Native::C.zen_image_sync_to_gpu(@ptr)
      nil
    end

    # この画像の独立した複製（ディープコピー）を作成して返します。
    #
    # - 戻り値: `Image`
    def clone
      c_ptr = Native::C.zen_image_clone(@ptr)
      raise RuntimeError, "Failed to clone Image" unless c_ptr

      Image.new(Native::RAW_PTR, c_ptr)
    end

    # 画像を PNG 等の画像ファイルへ保存します。
    #
    # - `filepath` (`String`): 保存先ファイルパス
    # - 戻り値: `Boolean`
    def save(filepath)
      path = filepath.to_s
      ok = Native::C.zen_image_save(@ptr, path) != 0
      if ok && Native::Window.wasm? && !path.start_with?("/save/")
        Native::Browser.download_file(path, nil, nil)
      end
      ok
    end
  end

  # ==========================================
  # 2. Zenoo::Shader
  # ==========================================
  class Shader
    def __ptr
      @ptr
    end

    # @api private
    def initialize(vert_src, frag_src)
      ptr = Native::C.zen_ffi_shader_create(vert_src ? vert_src.to_s : "", frag_src ? frag_src.to_s : "")
      raise RuntimeError, "Failed to compile shader" unless ptr

      @ptr = ptr
      @box = [ptr]
      Native.install_finalizer(self, @box, Native::KIND_SHADER)
    end

    # int 型 uniform 変数を設定します
    def set_int(name, val)
      Native::C.zen_shader_set_int(@ptr, name.to_s, val.to_i)
      nil
    end

    # float 型 uniform 変数を設定します
    def set_float(name, val)
      Native::C.zen_shader_set_float(@ptr, name.to_s, val.to_f)
      nil
    end

    # vec2 型 uniform 変数を設定します
    def set_vec2(name, x, y)
      Native::C.zen_shader_set_vec2(@ptr, name.to_s, x.to_f, y.to_f)
      nil
    end

    # vec3 型 uniform 変数を設定します
    def set_vec3(name, x, y, z)
      Native::C.zen_shader_set_vec3(@ptr, name.to_s, x.to_f, y.to_f, z.to_f)
      nil
    end

    # vec4 型 uniform 変数を設定します
    def set_vec4(name, x, y, z, w)
      Native::C.zen_shader_set_vec4(@ptr, name.to_s, x.to_f, y.to_f, z.to_f, w.to_f)
      nil
    end

    # vec4 配列の uniform 変数を設定します
    def set_vec4_array(name, data)
      str = data.is_a?(Array) ? data.pack("f*") : data.to_s
      count = str.bytesize / 16
      Native::C.zen_ffi_shader_set_vec4_array(@ptr, name.to_s, count, str) if count > 0
      nil
    end

    # mat4 (4x4 行列) uniform 変数を設定します
    def set_mat4(name, mat)
      str = mat.is_a?(Array) ? mat.pack("f*") : mat.to_s
      raise ArgumentError, "Expected 16-element Array of floats or 64-byte String for mat4" if str.bytesize < 64

      Native::C.zen_ffi_shader_set_mat4(@ptr, name.to_s, str)
      nil
    end

    # sampler2D (テクスチャ) uniform 変数を設定します
    def set_texture(name, unit, image)
      Native::C.zen_shader_set_texture(@ptr, name.to_s, unit.to_i, image ? image.__ptr : nil)
      nil
    end
  end

  module Native
    Image = Zenoo::Image
    NativeShader = Zenoo::Shader

    # ==========================================
    # 3. Native::Mesh
    # ==========================================
    class Mesh
      def __ptr
        @ptr
      end

      def self.canvas(*args, &block)
        Zenoo::Mesh.canvas(*args, &block)
      end

      def self.grid(*args, &block)
        Zenoo::Mesh.grid(*args, &block)
      end

      def initialize(*args)
        argc = args.length
        dynamic = 0
        if argc >= 7
          topology = args[0]
          layout = args[1]
          vdata = args[2]
          vbytes = args[3].to_i
          vcount = args[4].to_i
          idata = args[5]
          icount = args[6].to_i
          dynamic = args[7] ? 1 : 0 if argc >= 8
        elsif argc >= 4
          topology = args[0]
          layout = args[1]
          vdata = args[2]
          vbytes = vdata ? vdata.to_s.bytesize : 0
          vcount = args[3].to_i
          idata = args[4]
          icount = args[5] ? args[5].to_i : (idata ? idata.to_s.bytesize / 4 : 0)
        else
          raise ArgumentError, "wrong number of arguments (given #{argc}, expected 4..7)"
        end

        lay_str = layout ? layout.to_s : ""
        v_str = vdata ? vdata.to_s : ""
        i_str = idata ? idata.to_s : ""
        ptr = C.zen_ffi_mesh_create(topology.to_i, lay_str, v_str, vbytes, vcount, i_str, icount, dynamic)
        raise RuntimeError, "Failed to create Mesh" unless ptr

        @ptr = ptr
        @box = [ptr]
        Native.install_finalizer(self, @box, KIND_MESH)
      end

      def update_vertices(*args)
        argc = args.length
        if argc == 4
          vdata, vbytes, offset, vcount = args[0], args[1].to_i, args[2].to_i, args[3].to_i
          s = vdata ? vdata.to_s : ""
        elsif argc >= 1 && argc <= 3
          vdata = args[0]
          offset = (args[1] || 0).to_i
          vcount = args[2].nil? ? -1 : args[2].to_i
          s = vdata ? vdata.to_s : ""
          vbytes = s.bytesize
        else
          raise ArgumentError, "wrong number of arguments (given #{argc}, expected 1..4)"
        end

        C.zen_ffi_mesh_update_vertices(@ptr, offset, s, vbytes, vcount)
        nil
      end

      def update_indices(idata, icount = 0)
        s = idata ? idata.to_s : ""
        cnt = icount.to_i > 0 ? icount.to_i : (s.bytesize / 4)
        raise ArgumentError, "Index buffer too short" if cnt > 0 && s.bytesize < cnt * 4

        C.zen_ffi_mesh_update_indices(@ptr, s, cnt)
        nil
      end

      def dynamic?
        C.zen_ffi_mesh_is_dynamic(@ptr) != 0
      end

      def vertex_count
        C.zen_ffi_mesh_vertex_count(@ptr)
      end

      def index_count
        C.zen_ffi_mesh_index_count(@ptr)
      end
    end

    # ==========================================
    # 4. Native::Window
    # ==========================================
    module Window
      @frame_callback = nil

      def self.dispatch_frame_callback
        @frame_callback.call if @frame_callback
      end

      def self.init(w, h, title, fullscreen = false, win_w = 0, win_h = 0, scale_mode = nil, scale = nil)
        ok = C.zen_ffi_win_init_scaled(
          w.to_i,
          h.to_i,
          title.to_s,
          win_w.to_i,
          win_h.to_i,
          fullscreen ? 1 : 0,
          scale.nil? ? 0.0 : scale.to_f
        )
        self.scale_mode = scale_mode unless scale_mode.nil?
        ok != 0
      end

      def self.update
        C.zen_update != 0
      end

      def self.clear(color)
        C.zen_clear(color.to_i & 0xFFFFFFFF)
        nil
      end

      def self.size
        [C.zen_ffi_screen_w, C.zen_ffi_screen_h]
      end

      def self.size_w
        C.zen_ffi_screen_w
      end

      def self.size_h
        C.zen_ffi_screen_h
      end

      def self.set_screen_size(w, h)
        C.zen_set_screen_size(w.to_i, h.to_i)
        nil
      end

      def self.window_size
        [C.zen_ffi_window_w, C.zen_ffi_window_h]
      end

      def self.set_window_size(w, h)
        C.zen_set_window_size(w.to_i, h.to_i)
        nil
      end

      def self.scale_mode=(val)
        mode = if val == :resize || val == 2
                 2
               elsif val == :integer || val == 1
                 1
               elsif val == :fit || val == 0
                 0
               else
                 raise ArgumentError, "Unknown scale_mode: #{val.inspect}"
               end
        C.zen_set_scale_mode(mode)
      end

      def self.scale_mode
        m = C.zen_get_scale_mode
        if m == 2
          :resize
        elsif m == 1
          :integer
        else
          :fit
        end
      end

      def self.scale=(val)
        C.zen_set_window_scale(val.to_f)
      end

      def self.window_scale=(val)
        C.zen_set_window_scale(val.to_f)
      end

      def self.scale
        C.zen_get_scale
      end

      def self.window_scale
        C.zen_get_window_scale
      end

      def self.dpi_scale
        C.zen_get_dpi_scale
      end

      def self.title=(val)
        C.zen_set_window_title(val.to_s)
      end

      def self.title
        C.zen_get_window_title || ""
      end

      def self.window_position
        [C.zen_ffi_window_pos_x, C.zen_ffi_window_pos_y]
      end

      def self.set_window_position(x, y)
        C.zen_set_window_pos(x.to_i, y.to_i)
        nil
      end

      def self.focused?
        C.zen_is_window_focused != 0
      end

      def self.minimized?
        C.zen_is_window_minimized != 0
      end

      def self.maximized?
        C.zen_is_window_maximized != 0
      end

      def self.hovered?
        C.zen_is_window_hovered != 0
      end

      def self.resizing?
        C.zen_is_resizing != 0
      end

      def self.live_resize=(val)
        C.zen_set_live_resize(val ? 1 : 0)
      end

      def self.live_resize
        C.zen_get_live_resize != 0
      end

      def self.toggle_fullscreen
        C.zen_toggle_fullscreen
        nil
      end

      def self.fullscreen?
        C.zen_is_fullscreen != 0
      end

      def self.fullscreen=(val)
        C.zen_set_fullscreen(val ? 1 : 0)
      end

      def self.set_frame_callback(cb)
        @frame_callback = cb
        if cb
          C.zen_set_frame_callback(CallbackBridge.method(:dispatch_frame))
        else
          C.zen_ffi_clear_frame_callback
        end
        nil
      end

      def self.start_wasm_loop(cb)
        @frame_callback = cb
        C.zen_run_loop(CallbackBridge.method(:dispatch_frame))
        nil
      end

      def self.msaa_samples=(val)
        C.zen_window_set_msaa_samples(val.to_i)
      end

      def self.msaa_samples
        C.zen_window_get_msaa_samples
      end

      def self.vsync=(val)
        v = if val == true
              1
            elsif val == false || val.nil?
              0
            else
              val.to_i
            end
        C.zen_set_vsync(v)
      end

      def self.vsync
        C.zen_get_vsync != 0
      end

      def self.target_fps=(val)
        C.zen_set_target_fps(val.to_i)
      end

      def self.target_fps
        C.zen_get_target_fps
      end

      def self.delta_time
        C.zen_get_delta_time
      end

      def self.time
        C.zen_get_time
      end

      def self.shutdown
        C.zen_shutdown
        nil
      end

      def self.ensure_context
        C.zen_ensure_context != 0
      end

      def self.wasm?
        C.zen_is_wasm != 0
      end

      def self.show_cursor(show)
        C.zen_window_show_cursor(show ? 1 : 0)
        nil
      end

      def self.cursor_visible?
        C.zen_window_is_cursor_visible != 0
      end

      def self.set_cursor(shape)
        C.zen_window_set_cursor(shape.to_i)
        nil
      end
    end

    # ==========================================
    # 5. Native::Input
    # ==========================================
    module Input
      def self.clipboard
        C.zen_window_get_clipboard_string || ""
      end

      def self.clipboard=(str)
        C.zen_window_set_clipboard_string(str.to_s)
      end

      def self.key_pressed?(key)
        C.zen_is_key_pressed(key.to_i) != 0
      end

      def self.key_push?(key)
        C.zen_is_key_push(key.to_i) != 0
      end

      def self.key_release?(key)
        C.zen_is_key_release(key.to_i) != 0
      end

      def self.key_repeat?(key)
        C.zen_is_key_repeat(key.to_i) != 0
      end

      def self.pasted?
        C.zen_is_paste_push != 0
      end

      def self.mouse_pos
        [C.zen_ffi_mouse_x, C.zen_ffi_mouse_y]
      end

      def self.mouse_x
        C.zen_ffi_mouse_x
      end

      def self.mouse_y
        C.zen_ffi_mouse_y
      end

      def self.mouse_pressed?(btn)
        C.zen_is_mouse_pressed(btn.to_i) != 0
      end

      def self.mouse_push?(btn)
        C.zen_is_mouse_push(btn.to_i) != 0
      end

      def self.mouse_release?(btn)
        C.zen_is_mouse_release(btn.to_i) != 0
      end

      def self.mouse_wheel_x
        C.zen_get_mouse_wheel_x
      end

      def self.mouse_wheel_y
        C.zen_get_mouse_wheel_y
      end

      def self.mouse_wheel
        C.zen_get_mouse_wheel_y
      end

      def self.gamepad_connected?(pad_id)
        C.zen_is_gamepad_connected(pad_id.to_i) != 0
      end

      def self.gamepad_axis(pad_id, axis)
        C.zen_get_gamepad_axis(pad_id.to_i, axis.to_i)
      end

      def self.gamepad_button_pressed?(pad_id, btn)
        C.zen_is_gamepad_button_pressed(pad_id.to_i, btn.to_i) != 0
      end

      def self.gamepad_button_push?(pad_id, btn)
        C.zen_is_gamepad_button_push(pad_id.to_i, btn.to_i) != 0
      end

      def self.gamepad_button_release?(pad_id, btn)
        C.zen_is_gamepad_button_release(pad_id.to_i, btn.to_i) != 0
      end

      def self.vibrate_gamepad(pad_id, strong, weak, duration)
        C.zen_gamepad_vibrate(pad_id.to_i, strong.to_f, weak.to_f, duration.to_f)
        nil
      end

      def self.vibrate(duration)
        C.zen_vibrate(duration.to_f)
        nil
      end

      def self.get_char
        C.zen_get_char
      end

      def self.input_chars
        chars = []
        while (cp = C.zen_get_char) != -1
          if cp >= 0 && cp <= 0x10FFFF && !(cp >= 0xD800 && cp <= 0xDFFF)
            chars << cp.chr(Encoding::UTF_8)
          end
        end
        chars
      end

      def self.set_ime_position(x, y)
        C.zen_set_ime_position(x.to_i, y.to_i)
        nil
      end

      def self.ime_text
        C.zen_get_ime_text || ""
      end

      def self.ime_cursor
        C.zen_get_ime_cursor
      end

      def self.ime_length
        C.zen_get_ime_length
      end

      def self.ime_composing?
        C.zen_is_ime_composing != 0
      end

      def self.set_ime_composition(text, cursor = 0, length = 0)
        C.zen_set_ime_composition(text ? text.to_s : "", cursor.to_i, length.to_i)
        nil
      end

      def self.touch_event_count
        C.zen_get_touch_count
      end

      def self.touch_event_id(idx)
        C.zen_get_touch_event_id(idx.to_i)
      end

      def self.touch_event_type(idx)
        C.zen_get_touch_event_type(idx.to_i)
      end

      def self.touch_event_x(idx)
        C.zen_get_touch_event_x(idx.to_i)
      end

      def self.touch_event_y(idx)
        C.zen_get_touch_event_y(idx.to_i)
      end

      def self.touch_clear_events
        C.zen_clear_touch_events
        nil
      end

      def self.push_touch(id, type, x, y)
        C.zen_push_touch(id.to_i, type.to_i, x.to_f, y.to_f)
        nil
      end

      def self.dropped_files
        count = C.zen_get_dropped_file_count
        return [] if count <= 0
        result = []
        i = 0
        while i < count
          path = C.zen_get_dropped_file(i)
          result << path if path
          i += 1
        end
        result
      end
    end

    # ==========================================
    # 6. Native::Renderer
    # ==========================================
    module Renderer
      def self.draw_buffer(topology, layout, divisors, base_vertex_count, data, count, img, sh)
        lay_str = layout ? layout.to_s : ""
        div_str = divisors ? divisors.to_s : ""
        data_str = data ? data.to_s : ""
        attr_count = lay_str.bytesize
        raise ArgumentError, "Empty vertex layout" if attr_count <= 0

        stride = 0
        i = 0
        while i < attr_count
          stride += lay_str.getbyte(i) * 4
          i += 1
        end
        raise ArgumentError, "Invalid vertex layout stride: #{stride}" if stride <= 0
        raise ArgumentError, "Divisor string shorter than layout" if div_str.bytesize < attr_count

        cnt = count.to_i
        if cnt > 0 && data_str.bytesize < stride * cnt
          raise ArgumentError, "Vertex/instance buffer too short (expected >= #{stride * cnt} bytes, got #{data_str.bytesize})"
        end

        C.zen_ffi_draw_buffer(
          topology.to_i,
          lay_str,
          div_str,
          base_vertex_count.to_i,
          data_str,
          cnt,
          img ? img.__ptr : nil,
          sh ? sh.__ptr : nil
        )
        nil
      end

      def self.draw_mesh(geom_mesh, inst_buffer, inst_layout, inst_data, inst_count, img, sh)
        C.zen_ffi_draw_mesh(
          geom_mesh ? geom_mesh.__ptr : nil,
          inst_buffer ? inst_buffer.__ptr : nil,
          inst_layout ? inst_layout.to_s : "",
          inst_data ? inst_data.to_s : "",
          inst_count.to_i,
          img ? img.__ptr : nil,
          sh ? sh.__ptr : nil
        )
        nil
      end

      def self.flush
        nil
      end

      def self.set_blend_mode(mode)
        C.zen_set_blend_mode(mode.to_i)
        nil
      end

      def self.set_scissor(x, y, w, h)
        C.zen_set_scissor(x.to_i, y.to_i, w.to_i, h.to_i)
        nil
      end

      def self.reset_scissor
        C.zen_reset_scissor
        nil
      end
    end

    # ==========================================
    # 7. Native::Font & Native::FontHelper
    # ==========================================
    module FontHelper
      @atlas_image = nil

      def self.set_atlas_image(img)
        @atlas_image = img
        C.zen_font_set_atlas_image(img ? img.__ptr : nil)
        nil
      end

      def self.atlas_image
        @atlas_image
      end

      # 内部用: コンテキスト終了時に Ruby 側のフォントアトラス参照をクリアする
      # @api private
      def self.__clear_atlas_image
        @atlas_image = nil
      end

      def self.atlas_generation
        C.zen_font_atlas_generation
      end

      def self.glyph_visible
        C.zen_ffi_glyph_visible != 0
      end

      def self.glyph_u0
        C.zen_ffi_glyph_u0
      end

      def self.glyph_v0
        C.zen_ffi_glyph_v0
      end

      def self.glyph_u1
        C.zen_ffi_glyph_u1
      end

      def self.glyph_v1
        C.zen_ffi_glyph_v1
      end

      def self.glyph_x0
        C.zen_ffi_glyph_x0
      end

      def self.glyph_y0
        C.zen_ffi_glyph_y0
      end

      def self.glyph_x1
        C.zen_ffi_glyph_x1
      end

      def self.glyph_y1
        C.zen_ffi_glyph_y1
      end

      def self.glyph_advance
        C.zen_ffi_glyph_advance
      end

      def self.glyph_is_bitmap
        C.zen_ffi_glyph_is_bitmap != 0
      end
    end

    class Font
      def __ptr
        @ptr
      end

      def initialize(path, index = 0)
        if path.equal?(RAW_PTR)
          raise RuntimeError, "Failed to load font" unless index
          ptr = index
        else
          p_str = path.to_s
          ptr = C.zen_font_load(p_str, index.to_i)
          raise RuntimeError, "Failed to load font: #{p_str}" unless ptr
        end

        @ptr = ptr
        @box = [ptr]
        Native.install_finalizer(self, @box, KIND_FONT)
      end

      def self.load(path, index = 0)
        new(path.to_s, index.to_i)
      end

      def self.load_memory(data, index = 0)
        raise ArgumentError, "Expected binary String for font data" unless data.is_a?(String)
        raise ArgumentError, "Font data must not be empty" if data.empty?

        ptr = C.zen_ffi_font_load_memory(data, data.bytesize, index.to_i)
        raise RuntimeError, "Failed to load font from memory" unless ptr

        new(RAW_PTR, ptr)
      end

      def self.atlas_image
        FontHelper.atlas_image
      end

      def metrics(size)
        s = size.to_f
        [
          C.zen_ffi_font_ascent(@ptr, s),
          C.zen_ffi_font_descent(@ptr, s),
          C.zen_ffi_font_line_gap(@ptr, s)
        ]
      end

      def get_glyph(cp, size, mode = 0, r_scale = 1.0)
        ok = C.zen_ffi_font_query_glyph(@ptr, cp.to_i, size.to_f, mode.to_i, r_scale.to_f)
        return nil if ok == 0

        [
          C.zen_ffi_glyph_visible != 0,
          C.zen_ffi_glyph_u0,
          C.zen_ffi_glyph_v0,
          C.zen_ffi_glyph_u1,
          C.zen_ffi_glyph_v1,
          C.zen_ffi_glyph_x0,
          C.zen_ffi_glyph_y0,
          C.zen_ffi_glyph_x1,
          C.zen_ffi_glyph_y1,
          C.zen_ffi_glyph_advance,
          C.zen_ffi_glyph_is_bitmap != 0
        ]
      end

      def has_kerning?
        C.zen_font_has_kerning(@ptr) != 0
      end

      def kerning(cp1, cp2, size)
        C.zen_font_get_kerning(@ptr, cp1.to_i, cp2.to_i, size.to_f)
      end
    end

    # ==========================================
    # 8. Native::Sound & Native::Audio
    # ==========================================
    class Sound
      def __bind_ptr(ptr)
        @ptr = ptr
        @box = [ptr]
        Native.install_finalizer(self, @box, KIND_SOUND)
      end

      def initialize(*args)
        if args.length == 2 && args[0].equal?(RAW_PTR)
          raise RuntimeError, "Failed to create Sound" unless args[1]

          __bind_ptr(args[1])
          return
        end

        if args.length == 4
          str = args[0].is_a?(Array) ? args[0].pack("e*") : args[0].to_s
          frames = args[1].to_i
          ch = args[2].to_i
          sr = args[3].to_i
          raise ArgumentError, "Invalid PCM arguments" if ch <= 0 || sr <= 0 || frames <= 0

          ptr = C.zen_ffi_sound_load_pcm(str, frames, ch, sr)
          raise RuntimeError, "Failed to load PCM sound" unless ptr
        elsif args.length >= 1 && args.length <= 2
          path = args[0].to_s
          stream = args[1] ? 1 : 0
          ptr = C.zen_sound_load_file(path, stream)
          raise RuntimeError, "Failed to load sound: #{path}" unless ptr
        else
          raise ArgumentError, "wrong number of arguments (given #{args.length}, expected 1..4)"
        end

        __bind_ptr(ptr)
      end

      def self.load(path, stream = false)
        new(path.to_s, !!stream)
      end

      def self.load_pcm(samples_or_binary, channels, sample_rate)
        ch = channels.to_i
        sr = sample_rate.to_i
        raise ArgumentError, "Invalid channels or sample_rate" if ch <= 0 || sr <= 0

        str = samples_or_binary.is_a?(Array) ? samples_or_binary.pack("e*") : samples_or_binary.to_s
        frame_count = str.bytesize / (4 * ch)
        raise ArgumentError, "Empty samples data" if frame_count <= 0

        ptr = C.zen_ffi_sound_load_pcm(str, frame_count, ch, sr)
        raise RuntimeError, "Failed to load PCM sound" unless ptr

        new(RAW_PTR, ptr)
      end

      def clone_voice
        return nil unless @ptr
        ptr = C.zen_sound_clone(@ptr)
        return nil unless ptr

        Native::Sound.new(RAW_PTR, ptr)
      end

      def disposed?
        @ptr.nil?
      end

      def dispose
        if @box && (p = @box[0])
          @box[0] = nil
          C.zen_ffi_destroy_handle(p, KIND_SOUND)
        end
        @ptr = nil
        nil
      end

      def play
        C.zen_sound_play(@ptr)
        nil
      end

      def stop
        C.zen_sound_stop(@ptr)
        nil
      end

      def pause
        C.zen_sound_pause(@ptr)
        nil
      end

      def playing?
        C.zen_sound_is_playing(@ptr) != 0
      end

      def volume=(vol)
        C.zen_sound_set_volume(@ptr, vol.to_f)
      end

      def volume
        C.zen_sound_get_volume(@ptr)
      end

      def looping=(loop)
        C.zen_sound_set_looping(@ptr, loop ? 1 : 0)
      end

      def looping?
        C.zen_sound_is_looping(@ptr) != 0
      end

      def pitch=(pitch)
        C.zen_sound_set_pitch(@ptr, pitch.to_f)
      end

      def pitch
        C.zen_sound_get_pitch(@ptr)
      end

      def pan=(pan)
        C.zen_sound_set_pan(@ptr, pan.to_f)
      end

      def pan
        C.zen_sound_get_pan(@ptr)
      end

      def seek(seconds)
        C.zen_sound_seek(@ptr, seconds.to_f)
        nil
      end

      def cursor
        C.zen_sound_get_cursor(@ptr)
      end

      def length
        C.zen_sound_get_length(@ptr)
      end

      def sample_rate
        C.zen_sound_get_sample_rate(@ptr)
      end

      def length_pcm
        C.zen_ffi_sound_get_length_pcm(@ptr)
      end

      def set_loop_points(start_sec = 0.0, end_sec = 0.0)
        C.zen_sound_set_loop_points_seconds(@ptr, start_sec.to_f, end_sec.to_f)
        nil
      end

      def set_loop_points_pcm(start_pcm = 0, end_pcm = 0)
        C.zen_ffi_sound_set_loop_points_pcm(@ptr, start_pcm.to_i, end_pcm.to_i)
        nil
      end

      def loop_start
        C.zen_ffi_sound_get_loop_start_sec(@ptr)
      end

      def loop_start=(start_sec)
        C.zen_ffi_sound_set_loop_start_sec(@ptr, start_sec.to_f)
      end

      def loop_end
        C.zen_ffi_sound_get_loop_end_sec(@ptr)
      end

      def loop_end=(end_sec)
        C.zen_ffi_sound_set_loop_end_sec(@ptr, end_sec.to_f)
      end

      def loop_start_pcm
        C.zen_ffi_sound_get_loop_start_pcm(@ptr)
      end

      def loop_start_pcm=(start_pcm)
        C.zen_ffi_sound_set_loop_start_pcm(@ptr, start_pcm.to_i)
      end

      def loop_end_pcm
        C.zen_ffi_sound_get_loop_end_pcm(@ptr)
      end

      def loop_end_pcm=(end_pcm)
        C.zen_ffi_sound_set_loop_end_pcm(@ptr, end_pcm.to_i)
      end

      def has_loop_points?
        C.zen_sound_has_loop_points(@ptr) != 0
      end

      def clear_loop_points
        C.zen_sound_clear_loop_points(@ptr)
        nil
      end
    end

    module Audio
      def self.init
        C.zen_audio_init != 0
      end

      def self.shutdown
        C.zen_audio_shutdown
        nil
      end

      def self.master_volume=(vol)
        C.zen_audio_set_master_volume(vol.to_f)
      end

      def self.master_volume
        C.zen_audio_get_master_volume
      end
    end

    # ==========================================
    # 8b. Native::SynthPcm & Native::Synth
    # ==========================================
    class SynthPcm
      def __ptr
        @ptr
      end

      def initialize(ptr)
        raise RuntimeError, "Failed to create SynthPcm" unless ptr
        @ptr = ptr
        @box = [ptr]
        Native.install_finalizer(self, @box, KIND_SYNTH_PCM)
      end

      def self.load_file(path)
        p_str = path.to_s
        ptr = C.zen_synth_pcm_load_file(p_str)
        raise RuntimeError, "Failed to load synth PCM file: #{p_str}" unless ptr
        new(ptr)
      end

      def self.from_memory(samples_or_binary, channels, sample_rate)
        ch = channels.to_i
        sr = sample_rate.to_i
        raise ArgumentError, "Invalid channels or sample_rate" if ch <= 0 || ch > 2 || sr <= 0

        str = samples_or_binary.is_a?(Array) ? samples_or_binary.pack("e*") : samples_or_binary.to_s
        frame_count = str.bytesize / (4 * ch)
        raise ArgumentError, "Empty PCM samples data" if frame_count <= 0

        ptr = C.zen_ffi_synth_pcm_create_memory(str, frame_count, ch, sr)
        raise RuntimeError, "Failed to create SynthPcm from memory" unless ptr
        new(ptr)
      end

      def frame_count
        C.zen_synth_pcm_frame_count(@ptr)
      end

      def channels
        C.zen_synth_pcm_channels(@ptr)
      end

      def sample_rate
        C.zen_synth_pcm_sample_rate(@ptr)
      end

      def has_loop?
        C.zen_synth_pcm_has_loop(@ptr) != 0
      end

      def loop_start
        C.zen_synth_pcm_loop_start(@ptr)
      end

      def loop_end
        C.zen_synth_pcm_loop_end(@ptr)
      end
    end

    class Synth
      def __ptr
        @ptr
      end

      def initialize(sample_rate = 44100, clock_hz = 3_579_545.0)
        ptr = C.zen_synth_create(sample_rate.to_i, clock_hz.to_f)
        raise RuntimeError, "Failed to create Synth engine" unless ptr
        @ptr = ptr
        @box = [ptr]
        Native.install_finalizer(self, @box, KIND_SYNTH)
      end

      def reset
        C.zen_synth_reset(@ptr)
        nil
      end

      def play
        C.zen_synth_play(@ptr)
        nil
      end

      def stop
        C.zen_synth_stop(@ptr)
        nil
      end

      def pause
        C.zen_synth_pause(@ptr)
        nil
      end

      def resume
        C.zen_synth_resume(@ptr)
        nil
      end

      def playing?
        C.zen_synth_is_playing(@ptr) != 0
      end

      def volume=(vol)
        C.zen_synth_set_volume(@ptr, vol.to_f)
      end

      def volume
        C.zen_synth_get_volume(@ptr)
      end

      def gain=(g)
        C.zen_synth_set_gain(@ptr, g.to_f)
      end

      def looping=(flag)
        C.zen_synth_set_looping(@ptr, flag ? 1 : 0)
      end

      def looping?
        C.zen_synth_is_looping(@ptr) != 0
      end

      def seek(seconds)
        C.zen_synth_seek(@ptr, seconds.to_f)
        nil
      end

      def time
        C.zen_synth_get_time(@ptr)
      end

      def duration
        C.zen_synth_get_duration(@ptr)
      end

      def sample_rate
        C.zen_synth_get_sample_rate(@ptr)
      end

      def tempo_scale=(scale)
        C.zen_synth_set_tempo_scale(@ptr, scale.to_f)
      end

      def tempo_scale
        C.zen_synth_get_tempo_scale(@ptr)
      end

      def transpose=(semi)
        C.zen_synth_set_transpose(@ptr, semi.to_i)
      end

      def transpose
        C.zen_synth_get_transpose(@ptr)
      end

      def set_track_mute(ch, muted)
        C.zen_synth_set_track_mute(@ptr, ch.to_i, muted ? 1 : 0)
        nil
      end

      def track_muted?(ch)
        C.zen_synth_get_track_mute(@ptr, ch.to_i) != 0
      end

      def set_track_volume(ch, vol)
        C.zen_synth_set_track_volume(@ptr, ch.to_i, vol.to_f)
        nil
      end

      def track_volume(ch)
        C.zen_synth_get_track_volume(@ptr, ch.to_i)
      end

      def clear_patches
        C.zen_synth_clear_patches(@ptr)
        nil
      end

      def register_fm_patch(alg, fb, pan_rl, pms, ams, lfo_freq, lfo_wave, pmd, amd, noise_en, noise_freq, ops)
        C.zen_synth_stage_fm_header(alg, fb, pan_rl, pms, ams, lfo_freq, lfo_wave, pmd, amd, noise_en ? 1 : 0, noise_freq)
        i = 0
        while i < 4
          o = ops[i]
          C.zen_synth_stage_fm_op(i, o.ar, o.d1r, o.d2r, o.rr, o.d1l, o.tl, o.ks, o.mul, o.dt1, o.dt2, o.ams_en)
          i += 1
        end
        C.zen_synth_register_fm_patch(@ptr)
      end

      def register_psg_patch(wave, duty, duty_sweep, pwm_depth, pwm_speed, lpf_cutoff, pan, volume,
                             attack, decay, sustain, release, punch,
                             pitch_sweep, pitch_accel, vib_depth, vib_speed, vib_delay, arp_speed, arp_notes)
        C.zen_synth_stage_psg_wave(wave, duty, duty_sweep, pwm_depth, pwm_speed, lpf_cutoff, pan, volume)
        C.zen_synth_stage_psg_env(attack, decay, sustain, release, punch)
        C.zen_synth_stage_psg_mod(pitch_sweep, pitch_accel, vib_depth, vib_speed, vib_delay, arp_speed)
        cnt = arp_notes.length
        cnt = 8 if cnt > 8
        C.zen_synth_stage_psg_arp(
          cnt,
          arp_notes[0] || 0, arp_notes[1] || 0, arp_notes[2] || 0, arp_notes[3] || 0,
          arp_notes[4] || 0, arp_notes[5] || 0, arp_notes[6] || 0, arp_notes[7] || 0
        )
        C.zen_synth_register_psg_patch(@ptr)
      end

      def register_pcm_patch(native_pcm, base_note, pitch_track, loop_flag, loop_start, loop_end, attack, release, one_shot, pan, volume)
        C.zen_synth_register_pcm_patch(
          @ptr,
          native_pcm.__ptr,
          base_note.to_f,
          pitch_track ? 1 : 0,
          loop_flag ? 1 : 0,
          loop_start.to_i,
          loop_end.to_i,
          attack.to_f,
          release.to_f,
          one_shot ? 1 : 0,
          pan.to_f,
          volume.to_f
        )
      end

      def seq_clear
        C.zen_synth_seq_clear(@ptr)
        nil
      end

      def seq_add_patch(time, ch, patch_id, velocity, apply_global)
        C.zen_synth_seq_add_patch_event(@ptr, time.to_f, ch.to_i, patch_id.to_i, velocity.to_f, apply_global ? 1 : 0)
        nil
      end

      def seq_add_note_on(time, ch, midi_note, velocity, detune_cents, slot_mask)
        C.zen_synth_seq_add_note_on(@ptr, time.to_f, ch.to_i, midi_note.to_f, velocity.to_f, detune_cents.to_f, slot_mask.to_i)
        nil
      end

      def seq_add_note_off(time, ch)
        C.zen_synth_seq_add_note_off(@ptr, time.to_f, ch.to_i)
        nil
      end

      def seq_add_pitch(time, ch, midi_note, detune_cents)
        C.zen_synth_seq_add_pitch(@ptr, time.to_f, ch.to_i, midi_note.to_f, detune_cents.to_f)
        nil
      end

      def seq_add_pan(time, ch, pan, mute)
        C.zen_synth_seq_add_pan(@ptr, time.to_f, ch.to_i, pan.to_f, mute ? 1 : 0)
        nil
      end

      def seq_add_fm_reg(time, addr, data)
        C.zen_synth_seq_add_fm_reg(@ptr, time.to_f, addr.to_i, data.to_i)
        nil
      end

      def seq_finalize(duration, has_loop, loop_start, loop_end)
        C.zen_synth_seq_finalize(@ptr, duration.to_f, has_loop ? 1 : 0, loop_start.to_f, loop_end.to_f)
        nil
      end

      def set_channel_patch(ch, patch_id, velocity, apply_global)
        C.zen_synth_set_channel_patch(@ptr, ch.to_i, patch_id.to_i, velocity.to_f, apply_global ? 1 : 0)
        nil
      end

      def note_on(ch, midi_note, velocity, detune_cents, slot_mask)
        C.zen_synth_note_on(@ptr, ch.to_i, midi_note.to_f, velocity.to_f, detune_cents.to_f, slot_mask.to_i)
        nil
      end

      def note_off(ch)
        C.zen_synth_note_off(@ptr, ch.to_i)
        nil
      end

      def set_channel_pitch(ch, midi_note, detune_cents)
        C.zen_synth_set_channel_pitch(@ptr, ch.to_i, midi_note.to_f, detune_cents.to_f)
        nil
      end

      def set_channel_pan(ch, pan, mute)
        C.zen_synth_set_channel_pan(@ptr, ch.to_i, pan.to_f, mute ? 1 : 0)
        nil
      end

      def write_fm_reg(addr, data)
        C.zen_synth_write_fm_reg(@ptr, addr.to_i, data.to_i)
        nil
      end

      def all_notes_off
        C.zen_synth_all_notes_off(@ptr)
        nil
      end

      def scope_samples
        n = C.zen_synth_scope_size
        out = Array.new(n, 0.0)
        i = 0
        while i < n
          out[i] = C.zen_synth_scope_sample(@ptr, i)
          i += 1
        end
        out
      end

      def render_to_sound(frames, gain)
        ptr = C.zen_synth_render_to_sound(@ptr, frames.to_i, gain.to_f)
        raise RuntimeError, "Failed to render synth to Sound" unless ptr
        Native::Sound.new(RAW_PTR, ptr)
      end

      def render_offline_pcm(frames, gain)
        cnt = C.zen_synth_render_offline(@ptr, frames.to_i, gain.to_f)
        out = Array.new(cnt, 0.0)
        i = 0
        while i < cnt
          out[i] = C.zen_synth_offline_sample(@ptr, i)
          i += 1
        end
        out
      end
    end

    # ==========================================
    # 9. Native::Browser
    # ==========================================
    module Browser
      def self.raw_eval(code)
        C.zen_js_eval(code.to_s)
        nil
      end

      def self.raw_eval_num(code)
        C.zen_js_eval_num(code.to_s)
      end

      def self.raw_eval_str(code)
        C.zen_js_eval_str(code.to_s) || ""
      end

      def self.visible?
        C.zen_js_is_page_visible != 0
      end

      def self.raw_safe_area_left
        C.zen_ffi_safe_area_left
      end

      def self.raw_safe_area_top
        C.zen_ffi_safe_area_top
      end

      def self.raw_safe_area_right
        C.zen_ffi_safe_area_right
      end

      def self.raw_safe_area_bottom
        C.zen_ffi_safe_area_bottom
      end

      def self.sync_fs
        C.zen_browser_sync_fs
        nil
      end

      def self.storage_has?(key)
        C.zen_browser_storage_has(key.to_s) != 0
      end

      def self.storage_get(key)
        C.zen_browser_storage_get(key.to_s) || ""
      end

      def self.storage_set(key, value)
        C.zen_browser_storage_set(key.to_s, value.to_s) != 0
      end

      def self.storage_remove(key)
        C.zen_browser_storage_remove(key.to_s)
        nil
      end

      def self.storage_clear
        C.zen_browser_storage_clear
        nil
      end

      def self.download_bytes(data, filename, mime = nil)
        str = data.to_s
        C.zen_browser_download_bytes(str, str.bytesize, filename.to_s, mime ? mime.to_s : nil) != 0
      end

      def self.download_file(filepath, filename = nil, mime = nil)
        C.zen_browser_download_file(filepath.to_s, filename ? filename.to_s : nil, mime ? mime.to_s : nil) != 0
      end
    end

    # Spinel AOT / CRuby 双方で C 側のメモリ圧迫時 GC フックを有効化する
    C.zen_set_gc_trigger_callback(CallbackBridge.method(:trigger_gc))
  end
end
