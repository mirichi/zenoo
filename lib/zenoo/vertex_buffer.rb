# frozen_string_literal: true

module Zenoo
  # ====================================================================
  # 生頂点バッファ管理クラス (Zenoo::VertexBuffer)
  # - Native::Mesh（VRAM 上の VBO / 任意 IBO）を包む薄い描画プリミティブ
  # - Sprite や Window.draw に Image の代わりとして渡せます。
  # - 頂点バイナリ (pack("f*")) を直接 GPU へ転送・描画する低レベル用途向け。
  #   Ruby 配列での高レベル変形・自動同期が必要な場合は Zenoo::Mesh を使用します。
  # ====================================================================
  class VertexBuffer
    def image; @image; end                 # 貼り付けるテクスチャ画像 (`Image | nil`)
    def image=(v); @image = v; end         # テクスチャ画像を設定します
    def shader; @shader; end               # カスタムシェーダー (`Shader | nil`)
    def shader=(v); @shader = v; end       # カスタムシェーダーを設定します
    def uniforms; @uniforms; end           # シェーダーユニフォーム変数ハッシュ (`Hash | nil`)
    def uniforms=(v); @uniforms = v; end   # シェーダーユニフォーム変数ハッシュを設定します
    def blend; @blend; end                 # 描画ブレンドモード (`:alpha`, `:add` 等)
    def blend=(v); @blend = v; end         # 描画ブレンドモードを設定します
    def width; @width; end                 # バッファ描画幅（ピクセル）
    def width=(v); @width = v; end         # バッファ描画幅を設定します
    def height; @height; end               # バッファ描画高さ（ピクセル）
    def height=(v); @height = v; end       # バッファ描画高さを設定します
    def pipeline; @pipeline; end           # @api private 使用する描画パイプライン (`Backend::Pipeline`)
    def native_mesh; @native_mesh; end     # @api private ネイティブ GPU メッシュハンドル (`Native::Mesh`)
    def indices; @indices; end             # インデックス配列 (`Array<Integer> | nil`)
    def data; @data; end                   # GPU 転送用のパック済みバイナリ文字列 (`String | nil`)
    def count; @count; end                 # 描画対象の有効頂点数
    def vertex_count; @count; end          # 頂点バッファ内の総頂点数
    def index_count; @index_count; end     # インデックス配列の要素数

    # 生バイナリ VBO バッファを生成する
    #
    # - `data:` (`String`, `nil`): 低レベル頂点バイナリ列
    # - `indices:` (`String`, `Array<Integer>`, `nil`): インデックスバイナリまたは配列
    # - `count:` (`Integer`): 頂点数
    # - `pipeline:` (`Symbol`, `Backend::Pipeline`): 描画パイプライン（`:triangles`, `:lines`, `:points`, `:sprite` 等）
    # - `image:` (`Image`, `nil`): テクスチャ画像
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード
    # - `width:` (`Numeric`, `nil`): 幅
    # - `height:` (`Numeric`, `nil`): 高さ
    def initialize(data: nil,
                   indices: nil,
                   count: 0,
                   pipeline: :triangles,
                   image: nil,
                   shader: nil,
                   uniforms: nil,
                   blend: :alpha,
                   width: nil,
                   height: nil)
      @image = image
      @shader = shader
      @uniforms = uniforms
      @blend = blend || :alpha
      @pipeline = resolve_pipeline(pipeline)
      @data = data
      @count = count.to_i
      @width = (width || (@image ? @image.width : 0)).to_f
      @height = (height || (@image ? @image.height : 0)).to_f
      if indices.is_a?(String)
        @indices = nil
        @indices_bin = indices
        @index_count = indices.bytesize / 4
      elsif indices
        @indices = indices.map(&:to_i)
        @indices_bin = nil
        @index_count = @indices.length
      else
        @indices = nil
        @indices_bin = nil
        @index_count = 0
      end

      if @data && @count > 0
        rebuild_native_mesh
      else
        @native_mesh = nil
      end
    end

    # パック済みバイナリによる部分/全体更新
    #
    # - `binary_data` (`String`): `pack("f*")` 等で生成した頂点バイナリ列
    # - `offset:` (`Integer`): 書き込み先バイトオフセット
    # - `count:` (`Integer`, `nil`): 更新後の有効頂点数
    # - 戻り値: `self`
    def update(binary_data, offset: 0, count: nil)
      return self unless binary_data
      if count
        @count = count.to_i
      end
      if @data && offset >= 0 && offset + binary_data.bytesize <= @data.bytesize
        @data[offset, binary_data.bytesize] = binary_data
      elsif offset == 0
        @data = binary_data
      end
      if @native_mesh
        @native_mesh.update_vertices(binary_data, offset, @count)
      elsif @data && @count > 0
        rebuild_native_mesh
      end
      self
    end

    # パック済みバイナリまたは配列によるインデックスバッファ更新
    #
    # - `indices_data` (`String`, `Array<Integer>`): パック済みインデックス列または整数配列
    # - `count:` (`Integer`, `nil`): インデックス数
    # - 戻り値: `self`
    def update_indices(indices_data, count: nil)
      return self unless indices_data
      if indices_data.is_a?(String)
        bin = indices_data
        cnt = count ? count.to_i : (bin.bytesize / 4)
        @indices_bin = bin
        @indices = nil
      elsif indices_data.is_a?(Array)
        cnt = count ? count.to_i : indices_data.length
        bin = indices_data.pack("I*")
        @indices = indices_data
        @indices_bin = nil
      else
        return self
      end
      @index_count = cnt
      if @native_mesh
        @native_mesh.update_indices(bin, cnt)
      end
      self
    end

    # 動的バッファに昇格しているかを返す
    #
    # - 戻り値: `Boolean`
    def dynamic?
      @native_mesh ? @native_mesh.dynamic? : false
    end

    def data=(new_data)
      @data = new_data
      if @native_mesh && @data && @count > 0
        @native_mesh.update_vertices(@data, 0, @count)
      elsif @data && @count > 0
        rebuild_native_mesh
      end
    end

    def count=(new_count)
      @count = [new_count.to_i, 0].max
      if @native_mesh
        @native_mesh.update_vertices("", 0, @count)
      elsif @data && @count > 0
        rebuild_native_mesh
      end
    end

    # @api private
    def pipeline=(new_pipeline)
      @pipeline = resolve_pipeline(new_pipeline)
      rebuild_native_mesh if @data && @count > 0
    end

    # @api private
    def initialize_copy(other)
      @indices = other.indices ? other.indices.dup : nil
      @indices_bin = @indices_bin ? @indices_bin.dup : nil
      @data = other.data ? other.data.dup : nil
      @uniforms = other.uniforms ? other.uniforms.dup : nil
      if other.native_mesh && @data && @count > 0
        rebuild_native_mesh
      else
        @native_mesh = nil
      end
    end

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

    private

    def resolve_pipeline(p)
      case p
      when Backend::Pipeline
        p
      when :triangles
        Backend::Pipelines::TRIANGLES
      when :lines
        Backend::Pipelines::LINES
      when :points
        Backend::Pipelines::POINTS
      when :triangle_strip
        Backend::Pipelines::TRIANGLE_STRIP
      when :textured_triangles
        Backend::Pipelines::TEXTURED_TRIANGLES
      when :textured_triangle_strip
        Backend::Pipelines::TEXTURED_TRIANGLE_STRIP
      when :sprite
        Backend::Pipelines::SPRITE
      when :card
        Backend::Pipelines::CARD
      else
        Backend::Pipelines::TRIANGLES
      end
    end

    def rebuild_native_mesh
      idx_bin = @indices_bin || ((@indices && !@indices.empty?) ? @indices.pack("I*") : "")
      topo = (@pipeline == Backend::Pipelines::SPRITE) ? Backend::Topology::TRIANGLES : @pipeline.topology
      lay  = (@pipeline == Backend::Pipelines::SPRITE) ? Backend::Layout::POS2_UV2_COLOR4 : @pipeline.layout
      @native_mesh = Native::Mesh.new(
        topo,
        lay,
        @data,
        @data.bytesize,
        @count,
        idx_bin,
        @index_count
      )
    end
  end
end
