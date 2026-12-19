# frozen_string_literal: true

module Zenoo
  # ====================================================================
  # 2D メッシュ & 頂点変形クラス (Zenoo::Mesh)
  # - 内部に Zenoo::VertexBuffer を保持し、Ruby 頂点配列での高レベル変形・
  #   Dirty 自動同期を提供する合成クラス
  # - Sprite や Window.draw に Image の代わりとして渡せる描画リソース
  # - 標準頂点フォーマット: [x, y, u, v, r, g, b, a] (8 floats / 頂点) + インデックスバッファ (IBO)
  # - image が nil の場合はエンジンの 1x1 白テクスチャが自動バインドされ、頂点カラーメッシュとして描画されます。
  # - 生成時は GL_STATIC_DRAW として VRAM に常駐し、変形メソッドが呼ばれた際のみ
  #   自動的に GL_DYNAMIC_DRAW へ昇格して変更フレームのみ GPU へ転送します。
  # ====================================================================
  class Mesh
    VERTEX_STRIDE = 8
    INV_255 = 1.0 / 255.0

    # ------------------------------------------------------------------
    # Mesh#deform ブロック内で使い回される頂点カーソル (GCアロケーションゼロ)
    # 色・アルファはすべて 0〜255 で表現されます (内部で GPU 用の 0.0..1.0 と自動相互変換)
    # ------------------------------------------------------------------
    class VertexCursor
      def index; @index; end           # 頂点インデックス（0始まり）
      def index=(v); @index = v; end   # 頂点インデックスを設定します
      def col; @col; end               # 格子メッシュ上の列インデックス（非格子時は `0`）
      def col=(v); @col = v; end       # 列インデックスを設定します
      def row; @row; end               # 格子メッシュ上の行インデックス（非格子時は `0`）
      def row=(v); @row = v; end       # 行インデックスを設定します
      def base_x; @base_x; end         # 変形前の基準ローカル X 座標
      def base_x=(v); @base_x = v; end # 基準ローカル X 座標を設定します
      def base_y; @base_y; end         # 変形前の基準ローカル Y 座標
      def base_y=(v); @base_y = v; end # 基準ローカル Y 座標を設定します
      def base_u; @base_u; end         # 変形前の基準テクスチャ U 座標 (`0.0..1.0`)
      def base_u=(v); @base_u = v; end # 基準テクスチャ U 座標を設定します
      def base_v; @base_v; end         # 変形前の基準テクスチャ V 座標 (`0.0..1.0`)
      def base_v=(v); @base_v = v; end # 基準テクスチャ V 座標を設定します
      def base_r; @base_r; end         # 変形前の基準赤成分 (`0.0..255.0`)
      def base_r=(v); @base_r = v; end # 基準赤成分を設定します
      def base_g; @base_g; end         # 変形前の基準緑成分 (`0.0..255.0`)
      def base_g=(v); @base_g = v; end # 基準緑成分を設定します
      def base_b; @base_b; end         # 変形前の基準青成分 (`0.0..255.0`)
      def base_b=(v); @base_b = v; end # 基準青成分を設定します
      def base_alpha; @base_alpha; end         # 変形前の基準アルファ値 (`0.0..255.0`)
      def base_alpha=(v); @base_alpha = v; end # 基準アルファ値を設定します
      def x; @x; end                   # 現在のローカル X 座標
      def x=(v); @x = v; end           # ローカル X 座標を設定します
      def y; @y; end                   # 現在のローカル Y 座標
      def y=(v); @y = v; end           # ローカル Y 座標を設定します
      def u; @u; end                   # 現在のテクスチャ U 座標 (`0.0..1.0`)
      def u=(v); @u = v; end           # テクスチャ U 座標を設定します
      def v; @v; end                   # 現在のテクスチャ V 座標 (`0.0..1.0`)
      def v=(v); @v = v; end           # テクスチャ V 座標を設定します
      def r; @r; end                   # 現在の赤成分 (`0.0..255.0`)
      def r=(v); @r = v; end           # 赤成分を設定します
      def g; @g; end                   # 現在の緑成分 (`0.0..255.0`)
      def g=(v); @g = v; end           # 緑成分を設定します
      def b; @b; end                   # 現在の青成分 (`0.0..255.0`)
      def b=(v); @b = v; end           # 青成分を設定します
      def alpha; @alpha; end           # 現在のアルファ値 (`0.0..255.0`)
      def alpha=(v); @alpha = v; end   # アルファ値を設定します

      # 頂点カラー（RGBA `0〜255`）を一括設定する
      #
      # - `val` (`Color`, `Symbol`, `Array<Integer>`): 色指定
      def color=(val)
        c = Backend.normalize_color(val)
        @r     = c[0] * 255.0
        @g     = c[1] * 255.0
        @b     = c[2] * 255.0
        @alpha = c[3] * 255.0
      end

      # 現在の頂点カラーを `[r, g, b, alpha]`（`0〜255`）で返す
      #
      # - 戻り値: `Array<Float>`
      def color
        [@r, @g, @b, @alpha]
      end
    end

    def vertex_buffer; @buffer; end          # @api private 内部の頂点バッファ (`VertexBuffer`)
    def image; @buffer.image; end            # 貼り付けるテクスチャ画像 (`Image | nil`)
    def image=(v); @buffer.image = v; end    # テクスチャ画像を設定します
    def shader; @buffer.shader; end          # カスタムシェーダー (`Shader | nil`)
    def shader=(v); @buffer.shader = v; end  # カスタムシェーダーを設定します
    def uniforms; @buffer.uniforms; end      # シェーダーユニフォーム変数ハッシュ (`Hash | nil`)
    def uniforms=(v); @buffer.uniforms = v; end # シェーダーユニフォーム変数ハッシュを設定します
    def blend; @buffer.blend; end            # 描画ブレンドモード (`:alpha`, `:add` 等)
    def blend=(v); @buffer.blend = v; end    # 描画ブレンドモードを設定します
    def width; @buffer.width; end            # メッシュ幅（ピクセル）
    def width=(v); @buffer.width = v; end    # メッシュ幅を設定します
    def height; @buffer.height; end          # メッシュ高さ（ピクセル）
    def height=(v); @buffer.height = v; end  # メッシュ高さを設定します
    def cols; @cols; end                     # 格子メッシュの横分割数
    def rows; @rows; end                     # 格子メッシュの縦分割数
    def vertex_count; @vertex_count; end     # 頂点バッファ内の総頂点数
    def index_count; @index_count; end       # インデックス配列の要素数
    def pipeline; @buffer.pipeline; end      # @api private 使用する描画パイプライン (`Backend::Pipeline`)
    def native_mesh; @buffer.native_mesh; end # @api private ネイティブ GPU メッシュハンドル (`Native::Mesh`)
    def vertices; @vertices; end             # 現在の頂点配列（各要素 8 floats）
    def base_vertices; @base_vertices; end   # 初期状態の基準頂点配列（`reset!` 用）
    def indices; @indices; end               # インデックス配列 (`Array<Integer>`)
    def data; @buffer.data; end              # GPU 転送用のパック済みバイナリ文字列 (`String`)
    def count; @buffer.count; end            # 描画対象の有効頂点数
    def dynamic?; @buffer.dynamic?; end      # 動的バッファに昇格しているかを返します

    # ------------------------------------------------------------------
    # 1. 自動分割ファクトリメソッド
    # ------------------------------------------------------------------

    # 格子分割メッシュを生成
    # 例:
    #   Mesh.grid(image, cols: 16, rows: 8)
    #   Mesh.grid(200, 100, cols: 8, rows: 4) # 画像なしメッシュ
    #
    # - `image_or_width` (`Image`, `Numeric`): 貼り付ける `Image` またはメッシュ幅（画像なしの場合）
    # - `height_arg` (`Numeric`, `nil`): 画像なしメッシュの高さ
    # - `cols:` (`Integer`): 横分割数
    # - `rows:` (`Integer`): 縦分割数
    # - `width:` (`Numeric`, `nil`): メッシュ幅の上書き
    # - `height:` (`Numeric`, `nil`): メッシュ高さの上書き
    # - `image:` (`Image`, `nil`): テクスチャ画像（幅・高さ指定時のオプション）
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 初期頂点カラー
    # - `shader:` (`Shader`, `nil`): 適用するカスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーへ渡すユニフォーム変数
    # - `blend:` (`Symbol`): ブレンドモード（`:alpha`, `:add` 等）
    # - 戻り値: `Zenoo::Mesh`
    def self.grid(image_or_width, height_arg = nil, cols: 8, rows: 8, width: nil, height: nil, image: nil, color: :white, shader: nil, uniforms: nil, blend: :alpha)
      img, w, h, nx, ny, verts, idxs = __build_grid_data(
        image_or_width, height_arg, cols, rows, width, height, image, color
      )
      m = allocate
      m.__init_managed(
        img, w, h, nx, ny, verts, idxs,
        shader: shader, uniforms: uniforms, blend: blend
      )
    end

    # @api private
    def self.__build_grid_data(image_or_width, height_arg, cols, rows, width, height, image, color)
      if image_or_width.is_a?(Image)
        img = image_or_width
        w = (width || img.width).to_f
        h = (height || img.height).to_f
      else
        img = image
        w = (width || image_or_width || 64).to_f
        h = (height || height_arg || (img ? img.height : w)).to_f
      end
      c = cols || 8
      r = rows || 8

      cr, cg, cb, ca = Backend.normalize_color(color)
      nx = [c.to_i, 1].max
      ny = [r.to_i, 1].max
      inv_nx = 1.0 / nx.to_f
      inv_ny = 1.0 / ny.to_f

      verts = Array.new((nx + 1) * (ny + 1) * VERTEX_STRIDE, 0.0)
      vi = 0
      0.upto(ny) do |iy|
        v_norm = iy * inv_ny
        py = v_norm * h
        0.upto(nx) do |ix|
          u_norm = ix * inv_nx
          px = u_norm * w
          verts[vi]     = px
          verts[vi + 1] = py
          verts[vi + 2] = u_norm
          verts[vi + 3] = v_norm
          verts[vi + 4] = cr
          verts[vi + 5] = cg
          verts[vi + 6] = cb
          verts[vi + 7] = ca
          vi += VERTEX_STRIDE
        end
      end

      stride_x = nx + 1
      idxs = Array.new(nx * ny * 6, 0)
      ii = 0
      ny.times do |iy|
        row0 = iy * stride_x
        row1 = (iy + 1) * stride_x
        nx.times do |ix|
          i00 = row0 + ix
          i10 = i00 + 1
          i01 = row1 + ix
          i11 = i01 + 1

          idxs[ii]     = i00
          idxs[ii + 1] = i01
          idxs[ii + 2] = i10
          idxs[ii + 3] = i10
          idxs[ii + 4] = i01
          idxs[ii + 5] = i11
          ii += 6
        end
      end

      [img, w, h, nx, ny, verts, idxs]
    end

    # 4頂点クアッドメッシュを生成 (4隅の自由変形・疑似パース用)
    #
    # - `image_or_width` (`Image`, `Numeric`): 貼り付ける `Image` またはメッシュ幅
    # - `height_arg` (`Numeric`, `nil`): 画像なしメッシュの高さ
    # - `width:` (`Numeric`, `nil`): 幅の上書き
    # - `height:` (`Numeric`, `nil`): 高さの上書き
    # - `image:` (`Image`, `nil`): テクスチャ画像
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 初期頂点カラー
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード
    # - 戻り値: `Zenoo::Mesh`
    def self.quad(image_or_width, height_arg = nil, width: nil, height: nil, image: nil, color: :white, shader: nil, uniforms: nil, blend: :alpha)
      grid(image_or_width, height_arg, cols: 1, rows: 1, width: width, height: height, image: image, color: color, shader: shader, uniforms: uniforms, blend: blend)
    end

    # 8-float 頂点配列 [x, y, u, v, r, g, b, a, ...] とインデックス配列から管理メッシュを直接構築
    #
    # - `vertices` (`Array<Numeric>`): `[x, y, u, v, r, g, b, a, ...]` のフラット配列（色成分 `r, g, b, a` は `0〜255`）
    # - `indices` (`Array<Integer>`, `nil`): インデックス配列（省略時は連番 `0...v_count`）
    # - `width:` (`Numeric`, `nil`): 幅
    # - `height:` (`Numeric`, `nil`): 高さ
    # - `cols:` (`Integer`, `nil`): グリッド横分割数（管理用）
    # - `rows:` (`Integer`, `nil`): グリッド縦分割数（管理用）
    # - `image:` (`Image`, `nil`): テクスチャ画像
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード
    # - 戻り値: `Zenoo::Mesh`
    def self.from_vertices(vertices, indices = nil, width: nil, height: nil, cols: nil, rows: nil, image: nil, shader: nil, uniforms: nil, blend: :alpha)
      verts = vertices.map(&:to_f)
      vi = 4
      while vi + 3 < verts.length
        verts[vi]     = (verts[vi]     * INV_255).clamp(0.0, 1.0)
        verts[vi + 1] = (verts[vi + 1] * INV_255).clamp(0.0, 1.0)
        verts[vi + 2] = (verts[vi + 2] * INV_255).clamp(0.0, 1.0)
        verts[vi + 3] = (verts[vi + 3] * INV_255).clamp(0.0, 1.0)
        vi += VERTEX_STRIDE
      end

      v_count = verts.length / VERTEX_STRIDE
      idxs = indices ? indices.map(&:to_i) : (0...v_count).to_a

      if width && height
        w = width.to_f
        h = height.to_f
      elsif image
        w = (width || image.width).to_f
        h = (height || image.height).to_f
      else
        min_x = Float::INFINITY
        min_y = Float::INFINITY
        max_x = -Float::INFINITY
        max_y = -Float::INFINITY
        vi = 0
        while vi < verts.length
          px = verts[vi]
          py = verts[vi + 1]
          min_x = px if px < min_x
          min_y = py if py < min_y
          max_x = px if px > max_x
          max_y = py if py > max_y
          vi += VERTEX_STRIDE
        end
        bw = verts.empty? ? 1.0 : [(min_x < 0.0 ? (max_x - min_x) : max_x), 1.0].max
        bh = verts.empty? ? 1.0 : [(min_y < 0.0 ? (max_y - min_y) : max_y), 1.0].max
        w = (width || bw).to_f
        h = (height || bh).to_f
      end

      m = allocate
      m.__init_managed(
        image, w, h, cols, rows, verts, idxs,
        shader: shader, uniforms: uniforms, blend: blend
      )
    end

    # ------------------------------------------------------------------
    # 2. コンストラクタ (格子メッシュ生成)
    # ------------------------------------------------------------------
    # Mesh.grid と同様に格子分割された管理メッシュを生成します。
    # 生バイナリ VBO を直接扱う場合は Zenoo::VertexBuffer.new を使用してください。
    #
    # - `image_or_width` (`Image`, `Numeric`, `nil`): 貼り付ける `Image` またはメッシュ幅
    # - `height_arg` (`Numeric`, `nil`): 画像なしメッシュの高さ
    # - `cols:` (`Integer`): 横分割数
    # - `rows:` (`Integer`): 縦分割数
    # - `width:` (`Numeric`, `nil`): 幅の上書き
    # - `height:` (`Numeric`, `nil`): 高さの上書き
    # - `image:` (`Image`, `nil`): テクスチャ画像
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 初期頂点カラー
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード
    def initialize(image_or_width = nil,
                   height_arg = nil,
                   cols: 8,
                   rows: 8,
                   width: nil,
                   height: nil,
                   image: nil,
                   color: :white,
                   shader: nil,
                   uniforms: nil,
                   blend: :alpha)
      img, w, h, nx, ny, verts, idxs = Mesh.__build_grid_data(
        image_or_width, height_arg, cols, rows, width, height, image, color
      )
      __init_managed(img, w, h, nx, ny, verts, idxs, shader: shader, uniforms: uniforms, blend: blend)
    end

    # ------------------------------------------------------------------
    # 3. 頂点変形 API (呼び出し時に自動で Dirty 化 → 描画直前に GPU 転送)
    # ------------------------------------------------------------------

    # ブロックによる全頂点一括変形 (GC アロケーションゼロ)
    #
    # - ブロック引数 (`v`): 各頂点に対応する `VertexCursor`（`v.x`, `v.y`, `v.r`, `v.g`, `v.b`, `v.alpha`（`0〜255`）等を書き換え可能）
    # - 戻り値: `self`
    def deform
      return self unless block_given?

      v = @cursor
      verts = @vertices
      base = @base_vertices
      nx = @cols
      stride_c = nx ? (nx + 1) : 0
      n = @vertex_count
      i = 0
      vi = 0
      while i < n
        v.index  = i
        if stride_c > 0
          v.col = i % stride_c
          v.row = i / stride_c
        else
          v.col = i
          v.row = 0
        end
        v.base_x     = base[vi]
        v.base_y     = base[vi + 1]
        v.base_u     = base[vi + 2]
        v.base_v     = base[vi + 3]
        v.base_r     = base[vi + 4] * 255.0
        v.base_g     = base[vi + 5] * 255.0
        v.base_b     = base[vi + 6] * 255.0
        v.base_alpha = base[vi + 7] * 255.0

        v.x      = verts[vi]
        v.y      = verts[vi + 1]
        v.u      = verts[vi + 2]
        v.v      = verts[vi + 3]
        v.r      = verts[vi + 4] * 255.0
        v.g      = verts[vi + 5] * 255.0
        v.b      = verts[vi + 6] * 255.0
        v.alpha  = verts[vi + 7] * 255.0

        yield(v)

        verts[vi]     = v.x.to_f
        verts[vi + 1] = v.y.to_f
        verts[vi + 2] = v.u.to_f
        verts[vi + 3] = v.v.to_f
        verts[vi + 4] = (v.r.to_f * INV_255).clamp(0.0, 1.0)
        verts[vi + 5] = (v.g.to_f * INV_255).clamp(0.0, 1.0)
        verts[vi + 6] = (v.b.to_f * INV_255).clamp(0.0, 1.0)
        verts[vi + 7] = (v.alpha.to_f * INV_255).clamp(0.0, 1.0)

        i += 1
        vi += VERTEX_STRIDE
      end

      @dirty = true
      self
    end

    # 初期座標 (base_x, base_y) からの相対オフセット (dx, dy) で頂点を移動
    # - 格子指定: mesh.set_offset(col, row, dx, dy, alpha: 255)
    # - 通し番号: mesh.set_offset(index, dx, dy, alpha: 255)
    #
    # - `col_or_index` (`Integer`): 格子列番号または頂点通し番号
    # - `arg2` (`Numeric`, `Integer`): 格子行番号または `dx`
    # - `arg3` (`Numeric`, `nil`): `dy` または `dx`
    # - `arg4` (`Numeric`, `nil`): 格子指定時の `dy`
    # - `du:` (`Float`): UV の U オフセット差分
    # - `dv:` (`Float`): UV の V オフセット差分
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 頂点カラーの上書き
    # - `alpha:` (`Integer`, `Float`, `nil`): 頂点不透明度の上書き（`0〜255`）
    # - 戻り値: `self`
    def set_offset(col_or_index, arg2, arg3 = nil, arg4 = nil, du: 0.0, dv: 0.0, color: nil, alpha: nil)
      if arg4.nil?
        idx = col_or_index.to_i
        dx = arg2.to_f
        dy = (arg3 || 0.0).to_f
      else
        c = col_or_index.to_i
        r = arg2.to_i
        dx = (arg3 || 0.0).to_f
        dy = (arg4 || 0.0).to_f
        idx = r * ((@cols || 0) + 1) + c
      end

      return self if idx < 0 || idx >= @vertex_count

      vi = idx * VERTEX_STRIDE
      @vertices[vi]     = @base_vertices[vi] + dx
      @vertices[vi + 1] = @base_vertices[vi + 1] + dy
      @vertices[vi + 2] = @base_vertices[vi + 2] + du.to_f if du != 0.0
      @vertices[vi + 3] = @base_vertices[vi + 3] + dv.to_f if dv != 0.0
      if color
        cr, cg, cb, ca = Backend.normalize_color(color)
        @vertices[vi + 4] = cr
        @vertices[vi + 5] = cg
        @vertices[vi + 6] = cb
        @vertices[vi + 7] = ca
      end
      @vertices[vi + 7] = self.class.normalize_alpha_val(alpha) unless alpha.nil?
      @dirty = true
      self
    end

    # 格子点 (col, row) のピクセル座標 (x, y) を直接設定
    #
    # - `col` (`Integer`): 列番号
    # - `row` (`Integer`): 行番号
    # - `x` (`Numeric`, `nil`): 新しい X 座標
    # - `y` (`Numeric`, `nil`): 新しい Y 座標
    # - `u:` (`Float`, `nil`): U 座標の上書き
    # - `v:` (`Float`, `nil`): V 座標の上書き
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 頂点カラー
    # - `alpha:` (`Integer`, `Float`, `nil`): 不透明度（`0〜255`）
    # - 戻り値: `self`
    def set_point(col, row, x, y, u: nil, v: nil, color: nil, alpha: nil)
      c = col.to_i
      r = row.to_i
      idx = @cols ? (r * (@cols + 1) + c) : c
      set_vertex(idx, x, y, u, v, alpha, color: color)
    end

    # 格子点 (col, row) または通し番号 (index) の現在の頂点情報 [x, y, u, v, r, g, b, alpha] を取得 (色・アルファは 0〜255)
    #
    # - `col` (`Integer`): 列番号（`row` 省略時は頂点通し番号）
    # - `row` (`Integer`, `nil`): 行番号
    # - 戻り値: `Array<Float>` | `nil`（`[x, y, u, v, r, g, b, alpha]`）
    def get_point(col, row = nil)
      if row.nil?
        get_vertex(col.to_i)
      else
        c = col.to_i
        r = row.to_i
        idx = @cols ? (r * (@cols + 1) + c) : c
        get_vertex(idx)
      end
    end

    # 通し番号 (index) の頂点を直接設定
    #
    # - `index` (`Integer`): 頂点通し番号
    # - `x` (`Numeric`, `nil`): X 座標
    # - `y` (`Numeric`, `nil`): Y 座標
    # - `u` (`Float`, `nil`): U 座標
    # - `v` (`Float`, `nil`): V 座標
    # - `alpha` (`Integer`, `Float`, `nil`): 不透明度（`0〜255`）
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 頂点カラー
    # - 戻り値: `self`
    def set_vertex(index, x, y, u = nil, v = nil, alpha = nil, color: nil)
      idx = index.to_i
      return self if idx < 0 || idx >= @vertex_count

      vi = idx * VERTEX_STRIDE
      @vertices[vi]     = x.to_f unless x.nil?
      @vertices[vi + 1] = y.to_f unless y.nil?
      @vertices[vi + 2] = u.to_f unless u.nil?
      @vertices[vi + 3] = v.to_f unless v.nil?
      if color
        cr, cg, cb, ca = Backend.normalize_color(color)
        @vertices[vi + 4] = cr
        @vertices[vi + 5] = cg
        @vertices[vi + 6] = cb
        @vertices[vi + 7] = ca
      end
      @vertices[vi + 7] = self.class.normalize_alpha_val(alpha) unless alpha.nil?
      @dirty = true
      self
    end

    # 通し番号 (index) の頂点情報 [x, y, u, v, r, g, b, alpha] を取得 (色・アルファは 0〜255)
    #
    # - `index` (`Integer`): 頂点通し番号
    # - 戻り値: `Array<Float>` | `nil`（`[x, y, u, v, r, g, b, alpha]`）
    def get_vertex(index)
      idx = index.to_i
      return nil if idx < 0 || idx >= @vertex_count
      vi = idx * VERTEX_STRIDE
      [
        @vertices[vi],
        @vertices[vi + 1],
        @vertices[vi + 2],
        @vertices[vi + 3],
        @vertices[vi + 4] * 255.0,
        @vertices[vi + 5] * 255.0,
        @vertices[vi + 6] * 255.0,
        @vertices[vi + 7] * 255.0
      ]
    end

    # 4隅の座標 (左上, 右上, 右下, 左下) を指定してメッシュ全体をバイリニア補間変形
    # DXRuby の draw_morph のような自由変形・台形パース表現が 1 行で行えます。
    # 8引数 (x0, y0, x1, y1, x2, y2, x3, y3) または 4配列 ([x0, y0], [x1, y1], [x2, y2], [x3, y3]) の両方に対応。
    # 格子分割された Mesh.grid(img, 8, 8) 等に対して呼ぶと、対角線の折れ歪みが出ない綺麗な自由変形になります。
    #
    # - `args` (`Numeric`, `Array<Numeric>`): 8つの座標引数または4つの `[x, y]` 配列
    # - `alphas:` (`Array<Integer>`, `nil`): 4隅の不透明度配列 `[a0, a1, a2, a3]`（各 `0〜255`）
    # - `colors:` (`Array`, `nil`): 4隅の色配列 `[c0, c1, c2, c3]`
    # - 戻り値: `self`
    def set_corners(*args, alphas: nil, colors: nil)
      if args.length == 4 && args[0].is_a?(Array)
        x0f = args[0][0].to_f; y0f = args[0][1].to_f
        x1f = args[1][0].to_f; y1f = args[1][1].to_f
        x2f = args[2][0].to_f; y2f = args[2][1].to_f
        x3f = args[3][0].to_f; y3f = args[3][1].to_f
      elsif args.length >= 8
        x0f = args[0].to_f; y0f = args[1].to_f
        x1f = args[2].to_f; y1f = args[3].to_f
        x2f = args[4].to_f; y2f = args[5].to_f
        x3f = args[6].to_f; y3f = args[7].to_f
      else
        raise ArgumentError, "set_corners expects 8 coordinates (x0,y0..x3,y3) or 4 [x,y] pairs"
      end

      c0 = colors && colors[0] ? Backend.normalize_color(colors[0]) : nil
      c1 = colors && colors[1] ? Backend.normalize_color(colors[1]) : nil
      c2 = colors && colors[2] ? Backend.normalize_color(colors[2]) : nil
      c3 = colors && colors[3] ? Backend.normalize_color(colors[3]) : nil

      a0 = alphas && alphas[0] ? self.class.normalize_alpha_val(alphas[0]) : nil
      a1 = alphas && alphas[1] ? self.class.normalize_alpha_val(alphas[1]) : nil
      a2 = alphas && alphas[2] ? self.class.normalize_alpha_val(alphas[2]) : nil
      a3 = alphas && alphas[3] ? self.class.normalize_alpha_val(alphas[3]) : nil

      verts = @vertices
      base = @base_vertices
      n = @vertex_count
      vi = 0
      n.times do
        u = base[vi + 2]
        v = base[vi + 3]
        iu = 1.0 - u
        iv = 1.0 - v

        w0 = iu * iv # 左上 (0, 0)
        w1 = u  * iv # 右上 (1, 0)
        w2 = u  * v  # 右下 (1, 1)
        w3 = iu * v  # 左下 (0, 1)

        verts[vi]     = x0f * w0 + x1f * w1 + x2f * w2 + x3f * w3
        verts[vi + 1] = y0f * w0 + y1f * w1 + y2f * w2 + y3f * w3
        if c0 && c1 && c2 && c3
          verts[vi + 4] = c0[0] * w0 + c1[0] * w1 + c2[0] * w2 + c3[0] * w3
          verts[vi + 5] = c0[1] * w0 + c1[1] * w1 + c2[1] * w2 + c3[1] * w3
          verts[vi + 6] = c0[2] * w0 + c1[2] * w1 + c2[2] * w2 + c3[2] * w3
          verts[vi + 7] = c0[3] * w0 + c1[3] * w1 + c2[3] * w2 + c3[3] * w3
        end
        if a0 && a1 && a2 && a3
          verts[vi + 7] = a0 * w0 + a1 * w1 + a2 * w2 + a3 * w3
        end
        vi += VERTEX_STRIDE
      end

      @dirty = true
      self
    end

    # すべての頂点を生成時の初期状態にリセット
    #
    # - 戻り値: `self`
    def reset!
      i = 0
      len = @vertices.length
      while i < len
        @vertices[i] = @base_vertices[i]
        i += 1
      end
      @dirty = true
      self
    end

    # `vertices` 配列を直接書き換えた際に GPU 再転送フラグを立てる
    #
    # - 戻り値: `self`
    def mark_dirty!
      @dirty = true
      self
    end

    # 変形により Dirty になっている場合のみ VRAM の VBO を更新
    # @api private
    def sync_to_gpu_if_dirty!
      return unless @dirty
      @buffer.update(@vertices.pack("f*"), offset: 0, count: @vertex_count)
      @dirty = false
    end

    # @api private
    def initialize_copy(other)
      @vertices = other.vertices.dup
      @base_vertices = other.base_vertices.dup
      @indices = other.indices ? other.indices.dup : nil
      @cursor = VertexCursor.new
      if @dirty
        @buffer = VertexBuffer.new(
          data: @vertices.pack("f*"),
          indices: @indices,
          count: @vertex_count,
          pipeline: :sprite,
          image: other.image,
          shader: other.shader,
          uniforms: other.uniforms ? other.uniforms.dup : nil,
          blend: other.blend,
          width: other.width,
          height: other.height
        )
        @dirty = false
      else
        @buffer = other.vertex_buffer.dup
      end
    end

    # ------------------------------------------------------------------
    # 4. 描画メソッド
    # ------------------------------------------------------------------
    # 単体描画 (Window.draw と完全に同じ仕組みで描画)
    #
    # - `x` (`Float`, `nil`): 描画 X 座標（省略時は `0.0`）
    # - `y` (`Float`, `nil`): 描画 Y 座標（省略時は `0.0`）
    # - `anchor:` (`Symbol`, `Array<Float>`): 配置アンカー
    # - `pivot:` (`Symbol`, `Array<Float>`): 回転・スケール支点
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 乗算カラー
    # - `angle:` (`Float`): 回転角度（度数法）
    # - `scale:` (`Float`, `nil`): 等倍拡大率
    # - `scale_x:` (`Float`): X 方向倍率
    # - `scale_y:` (`Float`): Y 方向倍率
    # - `alpha:` (`Integer`): 不透明度（`0 〜 255`）
    # - `blend:` (`Symbol`, `nil`): ブレンドモードの上書き
    # - `shader:` (`Shader`, `nil`): シェーダーの上書き
    # - `image:` (`Image`, `nil`): テクスチャ画像の上書き
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `camera:` (`Boolean`): カメラ追従有無
    # - `z:` (`Float`): 描画深度 Z
    def draw(x = nil, y = nil,
             anchor: :top_left,
             pivot: :center,
             color: :white,
             angle: 0.0,
             scale: nil,
             scale_x: 1.0,
             scale_y: 1.0,
             alpha: 255,
             blend: nil,
             shader: nil,
             image: nil,
             uniforms: nil,
             camera: true,
             z: 0.0)
      Window.draw(
        x || 0.0,
        y || 0.0,
        self,
        anchor: anchor,
        pivot: pivot,
        color: color,
        angle: angle,
        scale: scale,
        scale_x: scale_x,
        scale_y: scale_y,
        alpha: alpha,
        blend: blend,
        shader: shader,
        uniforms: uniforms,
        image_override: image,
        camera: camera,
        z: z
      )
    end

    # アルファ値の正規化 (0〜255 -> 0.0..1.0)
    # @api private
    def self.normalize_alpha_val(val)
      return 1.0 if val.nil?
      (val.to_f * INV_255).clamp(0.0, 1.0)
    end

    # @api private
    def __init_managed(img, w, h, cols, rows, verts, idxs, shader: nil, uniforms: nil, blend: :alpha)
      @cols = cols
      @rows = rows
      @vertices = verts
      @base_vertices = verts.dup
      @indices = idxs
      @vertex_count = verts.length / VERTEX_STRIDE
      @index_count = idxs ? idxs.length : 0
      @dirty = false
      @cursor = VertexCursor.new

      @buffer = VertexBuffer.new(
        data: @vertices.pack("f*"),
        indices: @indices,
        count: @vertex_count,
        pipeline: :sprite,
        image: img,
        shader: shader,
        uniforms: uniforms,
        blend: blend,
        width: w,
        height: h
      )
      self
    end
  end
end
