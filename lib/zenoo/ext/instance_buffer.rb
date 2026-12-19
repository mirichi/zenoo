# frozen_string_literal: true

require_relative '../vertex_buffer'
require_relative '../mesh'

module Zenoo
  # ====================================================================
  # VRAM常駐インスタンスバッファ (Zenoo::InstanceBuffer)
  # - Stream 1 (divisor = 1) として大量のインスタンス属性を VRAM に保持するクラス
  # - GPU パーティクルや GPU 弾幕など、数万〜数十万個のインスタンスを
  #   毎フレームの CPU 転送ゼロで描画する用途に使用します。
  # - Stream 0 (形状) には 4頂点ビルボード (mesh: nil) または任意の Mesh / VertexBuffer を指定可能。
  # ====================================================================
  class InstanceBuffer
    def image; @image; end                 # テクスチャ画像 (`Image | nil`)
    def image=(v); @image = v; end         # テクスチャ画像を設定します
    def mesh; @mesh; end                   # ベース形状メッシュ (`Mesh | VertexBuffer | nil`、省略時は4頂点ビルボード)
    def mesh=(v); @mesh = v; end           # ベース形状メッシュを設定します
    def shader; @shader; end               # インスタンス描画用シェーダー (`Shader | nil`)
    def shader=(v); @shader = v; end       # インスタンス描画用シェーダーを設定します
    def uniforms; @uniforms; end           # シェーダーユニフォーム変数ハッシュ (`Hash | nil`)
    def uniforms=(v); @uniforms = v; end   # シェーダーユニフォーム変数ハッシュを設定します
    def blend; @blend; end                 # 描画ブレンドモード (`:alpha`, `:add` 等)
    def blend=(v); @blend = v; end         # 描画ブレンドモードを設定します
    def layout; @layout; end               # インスタンス属性の頂点レイアウト (`Array<Integer>`)
    def count; @count; end                 # 描画対象のインスタンス数
    def data; @data; end                   # CPU 側に保持されたバイナリデータ (`retain_data: false` 時は `nil`)
    def native_buffer; @native_buffer; end # @api private ネイティブ GPU インスタンスバッファハンドル

    # インスタンスバッファを生成する
    #
    # - `data:` (`String`): パック済みのインスタンス属性バイナリデータ
    # - `count:` (`Integer`): インスタンス数
    # - `layout:` (`Array<Integer>`, `Backend::Pipeline`, `String`): 頂点レイアウト定義
    # - `image:` (`Image`, `nil`): テクスチャ画像
    # - `mesh:` (`Mesh`, `VertexBuffer`, `nil`): ベース形状メッシュ（省略時は4頂点ビルボード）
    # - `shader:` (`Shader`, `nil`): インスタンス描画用シェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード
    # - `retain_data:` (`Boolean`): CPU側でバイナリデータの複製を保持し続けるか（大量パーティクル等の頻繁な部分更新時は `false` で高速化）
    def initialize(data:, count:, layout:, image: nil, mesh: nil, shader: nil, uniforms: nil, blend: :alpha, retain_data: true)
      @retain_data = retain_data
      @data = @retain_data ? data : nil
      @count = count.to_i
      @layout = normalize_layout(layout)
      @image = image
      @mesh = mesh
      @shader = shader
      @uniforms = uniforms
      @blend = blend || :alpha

      if data && @count > 0
        @native_buffer = Native::Mesh.new(
          Backend::Topology::TRIANGLE_STRIP,
          @layout,
          data,
          data.bytesize,
          @count,
          "",
          0
        )
      else
        @native_buffer = nil
      end
    end

    # インスタンスバッファの内容を部分または全体更新する
    #
    # - `binary_data` (`String`): 更新するバイナリデータ
    # - `offset:` (`Integer`): 書き込み先バイトオフセット
    # - `count:` (`Integer`, `nil`): 有効インスタンス数の上書き
    # - 戻り値: `self`
    def update(binary_data, offset: 0, count: nil)
      return self unless binary_data
      @count = count.to_i if count
      if @retain_data
        if @data && offset >= 0 && offset + binary_data.bytesize <= @data.bytesize
          @data[offset, binary_data.bytesize] = binary_data
        elsif offset == 0
          @data = binary_data
        end
      end
      if @native_buffer
        @native_buffer.update_vertices(binary_data, offset, @count)
      elsif binary_data.bytesize > 0 && @count > 0
        @native_buffer = Native::Mesh.new(
          Backend::Topology::TRIANGLE_STRIP,
          @layout,
          binary_data,
          binary_data.bytesize,
          @count,
          "",
          0
        )
      end
      self
    end

    # 動的バッファに昇格しているかを返す
    #
    # - 戻り値: `Boolean`
    def dynamic?
      @native_buffer ? @native_buffer.dynamic? : false
    end

    # インスタンス群を一括描画する
    #
    # - `z:` (`Float`): 描画深度 Z
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム（設定済み値にマージ）
    # - `shader:` (`Shader`, `nil`): シェーダーの上書き
    # - `image:` (`Image`, `nil`): テクスチャ画像の上書き
    # - `mesh:` (`Mesh`, `VertexBuffer`, `nil`): ベース形状メッシュの上書き
    # - `blend:` (`Symbol`, `nil`): ブレンドモードの上書き
    def draw(z: 0.0, uniforms: nil, shader: nil, image: nil, mesh: nil, blend: nil)
      return unless @native_buffer && @count > 0

      eff_mesh = mesh || @mesh
      if eff_mesh.is_a?(Mesh)
        eff_mesh.sync_to_gpu_if_dirty!
        eff_vbuf = eff_mesh.vertex_buffer
      elsif eff_mesh.is_a?(VertexBuffer)
        eff_vbuf = eff_mesh
      else
        eff_vbuf = nil
      end
      eff_image = image || @image || (eff_vbuf ? eff_vbuf.image : nil)
      eff_shader = shader || @shader
      return unless eff_shader

      eff_blend = Backend.normalize_blend_mode(blend || @blend)
      eff_uniforms = if @uniforms && uniforms
                       @uniforms.merge(uniforms)
                     else
                       uniforms || @uniforms
                     end

      Backend.enqueue_draw(
        Backend::Pipelines::SPRITE,
        nil,
        @count,
        image: eff_image,
        shader: eff_shader,
        uniforms: eff_uniforms,
        blend: eff_blend,
        z: z,
        mesh: eff_vbuf ? eff_vbuf.native_mesh : nil,
        inst_buffer: @native_buffer
      )
    end

    private

    def normalize_layout(l)
      if l.is_a?(Array)
        l.map(&:to_i).pack("C*")
      elsif l.is_a?(Backend::Pipeline)
        l.layout
      else
        l.to_s
      end
    end
  end
end

InstanceBuffer = Zenoo::InstanceBuffer
