# 2D テクスチャ・オフスクリーンレンダーターゲットを表す画像クラス。
# 画像ファイルの読み込み (`Image.load`)、空テクスチャ生成 (`Image.new`)、タイル分割 (`slice_tiles` / `Image.load_tiles`)、
# オフスクリーン描画 (`Image.render_to`)、シェーダーフィルター (`apply_filter`) などを提供します。
class Zenoo::Image
  # 内部描画キュー（Backend が使用）
  def __draw_queue; @__draw_queue; end
  def __draw_queue=(v); @__draw_queue = v; end

  # 指定したピクセルサイズまたは分割数で画像を格子状に分割した Image の配列を返す
  # - 分割数指定 (DXRuby互換): slice_tiles(xcount = 1, ycount = 1)
  # - ピクセル指定:           slice_tiles(tile_width: 32, tile_height: 32)
  # ※ 引数未指定時は 1x1 (画像全体) として処理します。
  #
  # - `xcount` (`Integer`): 横方向の分割数（`tile_width` / `tile_height` 未指定時に使用、デフォルト: 1）
  # - `ycount` (`Integer`): 縦方向の分割数（`tile_width` / `tile_height` 未指定時に使用、デフォルト: 1）
  # - `tile_width:` (`Integer`, `nil`): 1タイルあたりの幅（ピクセル単位、`tile_height:` とセットで指定）
  # - `tile_height:` (`Integer`, `nil`): 1タイルあたりの高さ（ピクセル単位、`tile_width:` とセットで指定）
  # - 戻り値: `Array<Image>` 分割された `sub_image` の配列（行優先順）
  def slice_tiles(xcount = 1, ycount = 1, tile_width: nil, tile_height: nil)
    if !tile_width.nil? != !tile_height.nil?
      raise ArgumentError, "tile_width and tile_height must be specified together"
    end

    if tile_width && tile_height
      tw = tile_width.to_i
      th = tile_height.to_i
      raise ArgumentError, "tile_width and tile_height must be positive (#{tw}x#{th})" if tw <= 0 || th <= 0
      xc = width / tw
      yc = height / th
    else
      xc = (xcount || 1).to_i
      yc = (ycount || 1).to_i
      raise ArgumentError, "xcount and ycount must be positive (#{xc}x#{yc})" if xc <= 0 || yc <= 0
      tw = width / xc
      th = height / yc
    end

    return [] if xc <= 0 || yc <= 0 || tw <= 0 || th <= 0

    tiles = []
    yc.times do |cy|
      xc.times do |cx|
        tiles << sub_image(cx * tw, cy * th, tw, th)
      end
    end
    tiles
  end

  # ファイルから画像をロードし、格子状に分割した配列を生成
  # - 分割数指定 (DXRuby互換): load_tiles(filename, xcount = 1, ycount = 1)
  # - ピクセル指定:           load_tiles(filename, tile_width: 32, tile_height: 32)
  #
  # - `filename` (`String`): 読み込む画像ファイルのパス
  # - `xcount` (`Integer`): 横方向の分割数（デフォルト: 1）
  # - `ycount` (`Integer`): 縦方向の分割数（デフォルト: 1）
  # - `tile_width:` (`Integer`, `nil`): 1タイルあたりの幅（ピクセル単位）
  # - `tile_height:` (`Integer`, `nil`): 1タイルあたりの高さ（ピクセル単位）
  # - 戻り値: `Array<Image>` 分割された `Image` の配列（行優先順）
  def self.load_tiles(filename, xcount = 1, ycount = 1, tile_width: nil, tile_height: nil)
    img = Zenoo::Image.load(filename.to_s)
    img.slice_tiles(xcount, ycount, tile_width: tile_width, tile_height: tile_height)
  end

  # ピクセル色取得: image.get_pixel(x, y) -> Color
  #
  # - `x` (`Integer`): X座標（ピクセル単位）
  # - `y` (`Integer`): Y座標（ピクセル単位）
  # - 戻り値: `Color` 取得した RGBA カラー（各成分 0 〜 255）
  def get_pixel(x, y)
    col = raw_get_pixel(x.to_i, y.to_i)
    r = col & 0xFF
    g = (col >> 8) & 0xFF
    b = (col >> 16) & 0xFF
    a = (col >> 24) & 0xFF
    Zenoo::Color.new(r, g, b, a)
  end

  # シンボル色からパック済み 32bit ABGR 整数への高速変換マップ
  # @api private
  SYMBOL_ABGR_MAP = {
    white:   Zenoo::Color::WHITE.__abgr,
    black:   Zenoo::Color::BLACK.__abgr,
    red:     Zenoo::Color::RED.__abgr,
    green:   Zenoo::Color::GREEN.__abgr,
    blue:    Zenoo::Color::BLUE.__abgr,
    cyan:    Zenoo::Color::CYAN.__abgr,
    magenta: Zenoo::Color::MAGENTA.__abgr,
    yellow:  Zenoo::Color::YELLOW.__abgr,
    clear:   Zenoo::Color::CLEAR.__abgr
  }.freeze

  # 内部用: 任意の色指定をパック済み 32bit ABGR 整数（符号付き 32bit 範囲）へ高速変換する
  # @api private
  def self.__color_to_abgr(color)
    if color.is_a?(Zenoo::Color)
      return color.__abgr
    elsif color.is_a?(Symbol)
      abgr = SYMBOL_ABGR_MAP[color]
      raise ArgumentError, "Unknown color: #{color.inspect}" if abgr.nil?
      return abgr
    elsif color.is_a?(Array)
      len = color.length
      v0 = len > 0 ? color[0] : 0
      v1 = len > 1 ? color[1] : 0
      v2 = len > 2 ? color[2] : 0
      v3 = len > 3 ? color[3] : 255
      r = v0.is_a?(Integer) ? v0 : v0.to_f.round
      g = v1.is_a?(Integer) ? v1 : v1.to_f.round
      b = v2.is_a?(Integer) ? v2 : v2.to_f.round
      a = v3.is_a?(Integer) ? v3 : v3.to_f.round
      r = 0 if r < 0
      r = 255 if r > 255
      g = 0 if g < 0
      g = 255 if g > 255
      b = 0 if b < 0
      b = 255 if b > 255
      a = 0 if a < 0
      a = 255 if a > 255
      low = ((a & 0x7F) << 24) | (b << 16) | (g << 8) | r
      return (a >= 128) ? (low | -2147483648) : low
    elsif color.nil?
      return 0
    elsif color.is_a?(String)
      return Zenoo::Color.hex(color).__abgr
    else
      raise ArgumentError, "Unknown color: #{color.inspect}"
    end
  end

  # ピクセル色設定: image.set_pixel(x, y, color)
  #
  # - `x` (`Integer`): X座標（ピクセル単位）
  # - `y` (`Integer`): Y座標（ピクセル単位）
  # - `color` (`Color`, `Symbol`, `Array<Integer>`, `String`, `nil`): 設定する色（RGBA 0 〜 255、色名シンボル等）
  def set_pixel(x, y, color)
    if color.is_a?(Zenoo::Color)
      Zenoo::Native::C.zen_image_set_pixel(@ptr, x.to_i, y.to_i, color.__abgr)
      return nil
    elsif color.is_a?(Symbol)
      abgr = SYMBOL_ABGR_MAP[color]
      raise ArgumentError, "Unknown color: #{color.inspect}" if abgr.nil?
      Zenoo::Native::C.zen_image_set_pixel(@ptr, x.to_i, y.to_i, abgr)
      return nil
    elsif color.is_a?(Array)
      len = color.length
      v0 = len > 0 ? color[0] : 0
      v1 = len > 1 ? color[1] : 0
      v2 = len > 2 ? color[2] : 0
      v3 = len > 3 ? color[3] : 255
      r = v0.is_a?(Integer) ? v0 : v0.to_f.round
      g = v1.is_a?(Integer) ? v1 : v1.to_f.round
      b = v2.is_a?(Integer) ? v2 : v2.to_f.round
      a = v3.is_a?(Integer) ? v3 : v3.to_f.round
      r = 0 if r < 0
      r = 255 if r > 255
      g = 0 if g < 0
      g = 255 if g > 255
      b = 0 if b < 0
      b = 255 if b > 255
      a = 0 if a < 0
      a = 255 if a > 255
      Zenoo::Native::C.zen_ffi_image_set_pixel_rgba(@ptr, x.to_i, y.to_i, r, g, b, a)
      return nil
    end

    Zenoo::Native::C.zen_image_set_pixel(@ptr, x.to_i, y.to_i, Zenoo::Image.__color_to_abgr(color))
    nil
  end

  # 指定した矩形領域のピクセルを単色で高速に塗りつぶします（画像範囲外は自動クリップ）。
  #
  # - `x` (`Integer`): 左上 X 座標（ピクセル単位）
  # - `y` (`Integer`): 左上 Y 座標（ピクセル単位）
  # - `width` (`Integer`): 塗りつぶす幅（ピクセル単位、0 以下は何もしない）
  # - `height` (`Integer`): 塗りつぶす高さ（ピクセル単位、0 以下は何もしない）
  # - `color` (`Color`, `Symbol`, `Array<Integer>`, `String`, `nil`): 塗りつぶす色（RGBA 0 〜 255）
  # - 戻り値: `Image` (`self`)
  def fill_rect(x, y, width, height, color)
    abgr = Zenoo::Image.__color_to_abgr(color)
    w = width.to_i
    h = height.to_i
    return self if w <= 0 || h <= 0

    Zenoo::Native::C.zen_image_fill_rect(@ptr, x.to_i, y.to_i, w, h, abgr)
    self
  end

  # 画像領域全体の RGBA ピクセルデータをバイナリ文字列（各成分 0〜255、`width * height * 4` バイト）として取得します。
  # `sub_image` に対して呼び出した場合は、その切り出し領域のピクセルデータのみを返します。
  #
  # - 戻り値: `String` (ASCII-8BIT バイナリ文字列)
  def get_pixels
    raw_get_pixels
  end

  # RGBA バイナリ文字列（各成分 0〜255、最低 `width * height * 4` バイト）から画像領域全体のピクセルを一括設定します。
  # `sub_image` に対して呼び出した場合は、親テクスチャの外側を保持したまま切り出し領域のみを更新します。
  #
  # - `pixels` (`String`): RGBA 各 1 バイトでパックされたバイナリ文字列
  # - 戻り値: `Image` (`self`)
  def set_pixels(pixels)
    raise ArgumentError, "Expected binary String for pixels, got #{pixels.class}" unless pixels.is_a?(String)
    required = @width * @height * 4
    if pixels.bytesize < required
      raise ArgumentError, "Pixel data buffer too short (expected #{required} bytes, got #{pixels.bytesize})"
    end

    Zenoo::Native::C.zen_ffi_image_set_pixels(@ptr, pixels)
    self
  end


  # オフスクリーンFBO描画ブロック
  # Image.render_to(canvas) do
  #   Window.draw_rect(...)
  # end
  # ※ sub_image に対して呼び出された場合は、自動的に該当領域へクリッピングされます。
  #
  # - `target` (`Image`): 描画先となるオフスクリーン `Image`（`sub_image` も指定可）
  # - `&block`: 描画コマンド（`Window.draw_*` 等）を記述するブロック
  def self.render_to(target)
    state = __begin_render_to(target)
    yield
    __end_render_to(state)
  end

  def self.__begin_render_to(target)
    is_sub = target.sub_image?
    cam_state = Zenoo::Window.__save_and_reset_camera_state
    prev_ox = Zenoo::Window.__offset_x
    prev_oy = Zenoo::Window.__offset_y

    Zenoo::Backend.push_target(target)

    if is_sub
      Zenoo::Window.__offset_x = target.x.to_f
      Zenoo::Window.__offset_y = target.y.to_f
      Zenoo::Backend.push_clip([target.x.to_f, target.y.to_f, target.width.to_f, target.height.to_f], 0.0)
    else
      Zenoo::Window.__offset_x = 0.0
      Zenoo::Window.__offset_y = 0.0
    end
    [is_sub, cam_state, prev_ox, prev_oy]
  end

  def self.__end_render_to(state)
    if state[0]
      Zenoo::Backend.pop_clip
    end
    Zenoo::Window.__offset_x = state[2]
    Zenoo::Window.__offset_y = state[3]
    Zenoo::Window.__restore_camera_state(state[1])
    Zenoo::Backend.pop_target
  end

  # 画像のクリア (引数省略時は透明色 [0, 0, 0, 0])
  #
  # - `color` (`Color`, `Symbol`, `Array<Integer>`): 塗りつぶす背景色（デフォルト: `:clear` = 透明 `[0, 0, 0, 0]`）
  # - 戻り値: `Image` (`self`)
  def clear(color = :clear)
    Zenoo::Image.render_to(self) do
      Zenoo::Window.clear(color)
    end
    self
  end

  # シェーダーフィルターの適用 (画像加工・ポストプロセス)
  # 非破壊版: 加工済みの新しい Image を生成して返します
  #
  # - `shader` (`Shader`, `NativeShader`): 適用するフラグメントシェーダー
  # - `uniforms:` (`Hash`, `nil`): シェーダーに渡す追加の uniform 変数のハッシュ（デフォルト: `nil`）
  # - 戻り値: `Image` フィルター適用済みの新しい `Image`
  def apply_filter(shader, uniforms: nil)
    result = Zenoo::Image.new(width, height)
    Zenoo::Image.render_to(result) do
      Zenoo::Window.clear([0, 0, 0, 0])
      Zenoo::Window.draw(0, 0, self, anchor: :top_left, shader: shader, uniforms: uniforms)
    end
    Zenoo::Backend.flush_image(result)
    result
  end

  # 破壊版: 自身のテクスチャをシェーダー処理で上書き加工します
  #
  # - `shader` (`Shader`, `NativeShader`): 適用するフラグメントシェーダー
  # - `uniforms:` (`Hash`, `nil`): シェーダーに渡す追加の uniform 変数のハッシュ（デフォルト: `nil`）
  # - 戻り値: `Image` (`self`)
  def apply_filter!(shader, uniforms: nil)
    filtered = apply_filter(shader, uniforms: uniforms)
    if sub_image?
      Zenoo::Image.render_to(self) do
        Zenoo::Window.draw(0, 0, filtered, anchor: :top_left, blend: :none, camera: false)
      end
      Zenoo::Backend.flush_image(self)
    else
      replace_texture!(filtered)
    end
    self
  end
end
