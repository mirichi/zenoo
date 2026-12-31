# frozen_string_literal: true

module Zenoo
  # TTF / OTF / TTC ベクターフォントの読み込み、メトリクス取得、テキストサイズ計測を行うクラス。
  # `Window.draw_text` の `:font` 指定や、組み込みフォント (`Font.default`, `Font.mplus`, `Font.sinclair`) の取得に使用します。
  class Font
    # SDF 生成時の基準サイズ（ピクセル）
    SDF_BASE_SIZE = 64.0
    # 小サイズビットマップで水平 2x オーバーサンプリングを適用する最大物理ピクセル高さ
    BITMAP_OVERSAMPLE_MAX_PX = 72
    # Ruby 側グリフキャッシュの上限エントリ数（連続ズーム・大量文字種での無限増殖を防止）
    GLYPH_CACHE_MAX = 2048

    def path; @path; end     # フォントファイルのパス（メモリロード時は `nil`）
    def index; @index; end   # TTC コレクション内のフォント番号（0始まり）
    def native; @native; end # @api private ネイティブフォントハンドル (`Native::Font`)


    # TTF / OTF / TTC ファイルパスから初期化 (index: TTCコレクション内のフォント番号)
    #
    # - `path` (`String`): フォントファイル（`.ttf` / `.otf` / `.ttc`）のパス
    # - `index:` (`Integer`): TTC コレクション内のフォント番号（0 始まり、デフォルト: 0）
    def initialize(path, index: 0)
      idx = index.to_i
      __init_loaded(path, idx, Native::Font.load(path, idx))
    end

    # メモリ上のバイナリデータ（TTF / OTF / TTC）からフォントを読み込みます。
    #
    # - `data` (`String`): フォントファイルのバイナリ文字列
    # - `index:` (`Integer`): TTC コレクション内のフォント番号（0 始まり、デフォルト: 0）
    # - 戻り値: `Font`
    def self.load_memory(data, index: 0)
      idx = index.to_i
      native = Native::Font.load_memory(data, idx)
      font = allocate
      font.__init_loaded(nil, idx, native)
      font
    end

    # @api private
    def __init_loaded(path, index, native)
      @path = path
      @index = index
      @native = native
      @has_kerning = @native.has_kerning?
      asc, desc, gap = @native.metrics(SDF_BASE_SIZE)
      @base_ascent      = asc.to_f / SDF_BASE_SIZE
      @base_descent     = desc.to_f / SDF_BASE_SIZE
      @base_line_gap    = gap.to_f / SDF_BASE_SIZE
      @base_line_height = @base_ascent - @base_descent + @base_line_gap
      @advance_base_cache = {}
      @glyph_cache        = {}
      @glyph_cache_count  = 0
      @atlas_generation   = -1
      @cache_epoch        = -1
    end

    # 内部用: C 側アトラス世代またはループエポックの変化を検知し、グリフ／送り幅キャッシュを同期無効化する
    def __sync_cache_generation
      gen = Native::FontHelper.atlas_generation
      epoch = Font.cache_epoch
      if @atlas_generation != gen || @cache_epoch != epoch
        @glyph_cache.clear
        @glyph_cache_count = 0
        @advance_base_cache.clear
        @atlas_generation = gen
        @cache_epoch = epoch
      end
    end

    # フォントメトリクスの取得 (ascent, descent, line_gap, line_height)
    #
    # - `size` (`Numeric`): 計測するフォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - 戻り値: `Hash` (`{ ascent:, descent:, line_gap:, line_height: }`)
    def metrics(size = 24.0)
      s = size.to_f
      s = 24.0 if s <= 0.0
      {
        ascent: @base_ascent * s,
        descent: @base_descent * s,
        line_gap: @base_line_gap * s,
        line_height: @base_line_height * s
      }
    end

    # 内部用: Hash 生成なしで指定サイズのアセント値を返す
    # @api private
    def ascent_for(size = 24.0)
      s = size.to_f
      s = 24.0 if s <= 0.0
      @base_ascent * s
    end

    # 内部用: Hash 生成なしで指定サイズの行高さを返す
    # @api private
    def line_height_for(size = 24.0)
      s = size.to_f
      s = 24.0 if s <= 0.0
      @base_line_height * s
    end

    # グリフの取得 (Ruby側でキャッシュして C拡張呼び出しと配列生成を最小化)
    # 返り値: `[visible, u0, v0, u1, v1, x0, y0, x1, y1, advance_x, is_bitmap]` または `nil`
    #
    # - `char_or_cp` (`String`, `Integer`): 対象文字（1文字の文字列）または Unicode コードポイント
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - `sdf` (`Boolean`, `nil`): SDF 生成フラグ（`true`: SDF 強制、`false`: ビットマップ強制、`nil`: 自動判定）
    # - `r_scale` (`Numeric`): レンダーターゲット等の描画スケール倍率（デフォルト: 1.0）
    # @api private
    def get_glyph(char_or_cp, size = 24.0, sdf = nil, r_scale = 1.0)
      Font.atlas_image # アトラス画像が初回グリフ要求時に確実に登録・一元化されることを保証
      __sync_cache_generation
      cp = char_or_cp.is_a?(String) ? char_or_cp.ord : char_or_cp.to_i
      mode = (sdf == true ? 1 : (sdf.nil? ? 0 : 2))
      s = size.to_f
      s = 24.0 if s <= 0.0
      r_s = r_scale.to_f
      r_s = 1.0 if r_s <= 0.0
      eff_scale = r_s < 1.0 ? 1.0 : r_s
      use_bitmap = (mode == 2) || (mode != 1 && s < 36.0)
      px_key = if use_bitmap
                 px = (s * eff_scale).round
                 px < 1 ? 1 : px
               else
                 0
               end
      s_key = (s * 4.0).round
      by_mode = (@glyph_cache[mode] ||= {})
      by_cp = (by_mode[cp] ||= {})
      by_size = (by_cp[s_key] ||= {})
      g = by_size[px_key]
      if g.nil? && !by_size.key?(px_key)
        if @glyph_cache_count >= GLYPH_CACHE_MAX
          @glyph_cache.clear
          @glyph_cache_count = 0
          by_mode = (@glyph_cache[mode] ||= {})
          by_cp = (by_mode[cp] ||= {})
          by_size = (by_cp[s_key] ||= {})
        end
        g = @native.get_glyph(cp, s, mode, eff_scale)
        by_size[px_key] = g
        @glyph_cache_count += 1
      end
      g
    end

    # 1文字の送り幅 (advance_x) の取得 (キャッシュ対応)
    #
    # - `char_or_cp` (`String`, `Integer`): 対象文字（1文字の文字列）または Unicode コードポイント
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - 戻り値: `Float` ピクセル単位の送り幅
    def advance_x(char_or_cp, size = 24.0)
      __sync_cache_generation
      s = size.to_f
      s = 24.0 if s <= 0.0
      cp = char_or_cp.is_a?(String) ? char_or_cp.ord : char_or_cp.to_i
      base_advance_for_cp(cp) * s
    end

    # 2文字間のカーニング補正値（ピクセル単位）を取得します。
    #
    # - `char_or_cp1` (`String`, `Integer`): 前の文字または Unicode コードポイント
    # - `char_or_cp2` (`String`, `Integer`): 次の文字または Unicode コードポイント
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - 戻り値: `Float` ピクセル単位のカーニング補正量（詰める場合は負値）
    def kerning(char_or_cp1, char_or_cp2, size = 24.0)
      return 0.0 unless @has_kerning

      cp1 = char_or_cp1.is_a?(String) ? char_or_cp1.ord : char_or_cp1.to_i
      cp2 = char_or_cp2.is_a?(String) ? char_or_cp2.ord : char_or_cp2.to_i
      s = size.to_f
      s = 24.0 if s <= 0.0
      @native.kerning(cp1, cp2, s)
    end

    # 文字列の描画幅 (ピクセル単位) を計算 (キャッシュ対応で高速)
    #
    # - `text` (`String`, `nil`): 計測対象の文字列（改行は考慮しない単一行想定）
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - 戻り値: `Float` 文字列の描画幅（ピクセル単位）
    def text_width(text, size = 24.0)
      return 0.0 unless text
      __sync_cache_generation
      s = size.to_f
      s = 24.0 if s <= 0.0
      base_sum = 0.0
      kern_sum = 0.0
      prev_cp = 0
      has_kern = @has_kerning
      text.to_s.each_char do |ch|
        cp = ch.ord
        if has_kern && prev_cp != 0
          kern_sum += @native.kerning(prev_cp, cp, s)
        end
        base_sum += base_advance_for_cp(cp)
        prev_cp = cp
      end
      base_sum * s + kern_sum
    end

    # デフォルトフォントを使用して文字列の描画幅（ピクセル単位）を計算します。
    #
    # - `text` (`String`, `nil`): 計測対象の文字列
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - 戻り値: `Float` 文字列の描画幅（ピクセル単位）
    def self.text_width(text, size = 24.0)
      default.text_width(text, size)
    end

    # 文字列の描画サイズ [width, height] を計算 (複数行対応)
    #
    # - `text` (`String`, `nil`): 計測対象の文字列（`\n` による複数行に対応）
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - `line_spacing:` (`Numeric`, `nil`): 行間倍率（`size * line_spacing` が1行の高さになる。`nil` の場合はフォントの `line_height` を使用）
    # - 戻り値: `Array<Float>` `[width, height]`
    def text_size(text, size = 24.0, line_spacing: nil)
      return [0.0, 0.0] unless text
      str = text.to_s
      return [0.0, 0.0] if str.empty?

      s = size.to_f
      s = 24.0 if s <= 0.0

      if str.include?("\n")
        lines = str.split("\n", -1)
        max_w = 0.0
        lines.each do |line|
          w = text_width(line, s)
          max_w = w if w > max_w
        end
        line_h = line_spacing ? (s * line_spacing.to_f) : line_height_for(s)
        total_h = s + (lines.length - 1) * line_h
        [max_w, total_h]
      else
        [text_width(str, s), s]
      end
    end

    # デフォルトフォントを使用して文字列の描画サイズ `[width, height]` を計算します。
    #
    # - `text` (`String`, `nil`): 計測対象の文字列（`\n` による複数行に対応）
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - `line_spacing:` (`Numeric`, `nil`): 行間倍率（`nil` の場合はフォントの `line_height` を使用）
    # - 戻り値: `Array<Float>` `[width, height]`
    def self.text_size(text, size = 24.0, line_spacing: nil)
      default.text_size(text, size, line_spacing: line_spacing)
    end

    # 文字列の描画高さを計算 (複数行対応)
    #
    # - `text` (`String`, `nil`): 計測対象の文字列（`\n` による複数行に対応）
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - `line_spacing:` (`Numeric`, `nil`): 行間倍率（`nil` の場合はフォントの `line_height` を使用）
    # - 戻り値: `Float` 文字列の描画高さ（ピクセル単位）
    def text_height(text, size = 24.0, line_spacing: nil)
      text_size(text, size, line_spacing: line_spacing)[1]
    end

    # デフォルトフォントを使用して文字列の描画高さを計算します。
    #
    # - `text` (`String`, `nil`): 計測対象の文字列（`\n` による複数行に対応）
    # - `size` (`Numeric`): フォントサイズ（ピクセル単位、デフォルト: 24.0）
    # - `line_spacing:` (`Numeric`, `nil`): 行間倍率（`nil` の場合はフォントの `line_height` を使用）
    # - 戻り値: `Float` 文字列の描画高さ（ピクセル単位）
    def self.text_height(text, size = 24.0, line_spacing: nil)
      default.text_height(text, size, line_spacing: line_spacing)
    end


    # ----------------------------------------------------
    # SDF / TTF ベクターフォント基盤 (遅延ロード・デフォルトフォント)
    # ----------------------------------------------------
    @default_font = nil
    @mplus_font = nil
    @sinclair_font = nil
    @atlas_image = nil
    @cache_epoch = 0

    # 内部用: ループ再初期化によるフォントアトラス破棄エポックを返します
    # @api private
    def self.cache_epoch
      @cache_epoch
    end

    # 内部用: コンテキスト終了前に Ruby 保持のフォントアトラス画像を解放し、キャッシュエポックを進める
    def self.__release_gpu_cache
      img = @atlas_image
      @atlas_image = nil
      img.__release_native if img
      @cache_epoch += 1
    end

    # 内部用: アセット検索パス候補からフォントファイルを探索してパスを返す
    # @api private
    def self.find_font_file(filename)
      candidates = [
        "assets/fonts/#{filename}",
        "../assets/fonts/#{filename}",
        "../../assets/fonts/#{filename}",
        "/assets/fonts/#{filename}"
      ]
      candidates << File.expand_path("../../assets/fonts/#{filename}", __dir__) if __dir__
      candidates.each do |p|
        return p if File.exist?(p)
      end
      "/assets/fonts/#{filename}"
    end

    # 内部用: 標準の M PLUS フォント（見つからない場合は OS 標準フォント）を読み込む
    # @api private
    def self.load_default_font
      path = find_font_file("MPLUS1p-Regular.ttf")
      unless File.exist?(path)
        fallbacks = [
          "C:/Windows/Fonts/msgothic.ttc",
          "C:/Windows/Fonts/meiryo.ttc",
          "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
          "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
          "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
          "/System/Library/Fonts/Hiragino Sans GB.ttc",
          "/System/Library/Fonts/Helvetica.ttc"
        ]
        fallbacks.each do |fb|
          if File.exist?(fb)
            path = fb
            break
          end
        end
      end
      new(path)
    end

    # 内部用: ZX Spectrum 風ビットマップ／ベクターフォントを読み込む
    # @api private
    def self.load_sinclair_font
      path = find_font_file("zx_spectrum.ttf")
      new(path)
    end

    # 現在設定されているデフォルトフォントを取得します。
    # 未設定時は組み込みの `Font.mplus` を返します。
    #
    # - 戻り値: `Font`
    def self.default
      @default_font || mplus
    end

    # `Window.draw_text` や `Font.text_width` 等で `:font` 省略時に使われるデフォルトフォントを設定します。
    #
    # - `font` (`Font`, `nil`): デフォルトとして使用する `Font` インスタンス（`nil` で初期値 `Font.mplus` に戻す）
    def self.default=(font)
      @default_font = font
    end

    # 組み込みのレトロ調フォント (`zx_spectrum.ttf`) を返します。
    #
    # - 戻り値: `Font`
    def self.sinclair
      @sinclair_font ||= load_sinclair_font
    end

    # 組み込みの日本語対応フォント (`MPLUS1p-Regular.ttf`) を返します。
    #
    # - 戻り値: `Font`
    def self.mplus
      @mplus_font ||= load_default_font
    end

    # 内部用: グリフ共有用の 2048x2048 R8 フォントアトラス画像を取得・初期化する
    # @api private
    def self.atlas_image
      @atlas_image ||= begin
        # Native 内部メソッドで R8 アトラス画像を生成 (ユーザーからは見えない)
        img = Native::Image.create_r8(2048, 2048)
        # C 側にフォントアトラスの描画先テクスチャとして登録
        Native::FontHelper.set_atlas_image(img)
        img
      end
    end

    private

    def base_advance_for_cp(cp)
      adv_base = @advance_base_cache[cp]
      unless adv_base
        g = get_glyph(cp, SDF_BASE_SIZE, true)
        adv_base = g ? (g[9].to_f / SDF_BASE_SIZE) : 0.6
        @advance_base_cache[cp] = adv_base
      end
      adv_base
    end
  end
end
