# frozen_string_literal: true

module Zenoo
  # 2D スプライトを表す基本ゲームオブジェクトクラス。
  # 画像・座標・回転・拡大縮小・コライダー衝突判定を統合します。
  # コマアニメーションが必要な場合は `require 'zenoo/ext/animator'` を読み込んでください。
  class Sprite
    @ext_update_hooks = []
    @ext_vanish_hooks = []

    # 拡張モジュール向け: スプライト更新時のフックを登録します
    def self.on_update(&block)
      @ext_update_hooks << block if block
    end

    # 拡張モジュール向け: スプライト消滅時のフックを登録します
    def self.on_vanish(&block)
      @ext_vanish_hooks << block if block
    end

    # @api private
    def self.__run_update_hooks(sprite)
      hooks = @ext_update_hooks
      return if hooks.empty?
      i = 0
      len = hooks.length
      while i < len
        hooks[i].call(sprite)
        i += 1
      end
    end

    # @api private
    def self.__run_vanish_hooks(sprite)
      hooks = @ext_vanish_hooks
      return if hooks.empty?
      i = 0
      len = hooks.length
      while i < len
        hooks[i].call(sprite)
        i += 1
      end
    end

    def x; @__zen_x; end                               # X 座標
    def y; @__zen_y; end                               # Y 座標
    def z; @__zen_z; end                               # 描画 Z オーダー（大きいほど手前に描画）
    def angle; @__zen_angle; end                       # 回転角度（度数法・時計回り）
    def scale_x; @__zen_scale_x; end                   # X 方向の拡大倍率
    def scale_y; @__zen_scale_y; end                   # Y 方向の拡大倍率
    def pivot; @__zen_pivot; end                       # 回転・拡大縮小の基準点（`:center` 等のシンボルまたは `[px, py]`）
    def anchor_x; @__zen_anchor_x; end                 # 座標 `(x, y)` に配置する自身上の正規化 X 基準 (`0.0..1.0`)
    def anchor_y; @__zen_anchor_y; end                 # 座標 `(x, y)` に配置する自身上の正規化 Y 基準 (`0.0..1.0`)
    def alpha; @__zen_alpha; end                       # 不透明度 (`0..255`)
    def color; @__zen_color; end                       # 乗算カラー（ティント色、未設定時は `nil`）
    def visible; @__zen_visible; end                   # 描画の有効・無効 (`Boolean`)
    def image; @__zen_image; end                       # 表示する画像 (`Image | nil`)
    def blend; @__zen_blend; end                       # 描画ブレンドモード (`:alpha`, `:add`, `:multiply` 等。`nil` 時は `:alpha`)
    def shader; @__zen_shader; end                     # カスタムシェーダー (`Shader | nil`)
    def shader=(v); @__zen_shader = v; end             # カスタムシェーダーを設定します
    def uniforms; @__zen_uniforms; end                 # シェーダーへ渡す uniform 変数ハッシュ (`Hash | nil`)
    def uniforms=(v); @__zen_uniforms = v; end         # シェーダーへ渡す uniform 変数ハッシュを設定します
    def camera; @__zen_camera; end                     # カメラ変換を適用するかどうか (`Boolean`)
    def camera=(v); @__zen_camera = v; end             # カメラ変換を適用するかどうかを設定します
    def draw_offset_x; @__zen_draw_offset_x; end       # 見た目専用の描画 X オフセット（`update` 先頭で `0.0` にリセット）
    def draw_offset_x=(v); @__zen_draw_offset_x = v.to_f; end # 見た目専用の描画 X オフセットを設定します
    def draw_offset_y; @__zen_draw_offset_y; end       # 見た目専用の描画 Y オフセット（`update` 先頭で `0.0` にリセット）
    def draw_offset_y=(v); @__zen_draw_offset_y = v.to_f; end # 見た目専用の描画 Y オフセットを設定します

    # @api private
    def __raw_width; @__zen_width; end
    # @api private
    def __raw_height; @__zen_height; end
    # @api private
    def __raw_collider; @__zen_col_shape; end
    # @api private
    def __dirty_collider!; @__zen_col_dirty = true; end
    # @api private
    def __set_collider_offset(ox, oy)
      @__zen_col_ox = ox.to_f
      @__zen_col_oy = oy.to_f
      @__zen_col_dirty = true
    end

    # コライダー中心のスプライト上配置基準点（`:center`, `:bottom_center`, `:top_left`, `:pivot`, または `[x, y]`）を返します。
    #
    # - 戻り値: `Symbol`, `Array<Float>`
    def collider_at
      return :pivot if @__zen_col_at_pivot
      if (@__zen_col_at_x - 0.5).abs < 0.0001 && (@__zen_col_at_y - 0.5).abs < 0.0001
        :center
      elsif (@__zen_col_at_x - 0.5).abs < 0.0001 && (@__zen_col_at_y - 1.0).abs < 0.0001
        :bottom_center
      elsif (@__zen_col_at_x - 0.0).abs < 0.0001 && (@__zen_col_at_y - 0.0).abs < 0.0001
        :top_left
      else
        [@__zen_col_at_x, @__zen_col_at_y]
      end
    end

    # コライダー中心のスプライト上配置基準点を設定します（`:pivot` 指定時はピボットに追従）。
    #
    # - `val` (`Symbol`, `Array<Numeric>`, `nil`): 配置基準点（`nil` は `:center`）
    def collider_at=(val)
      if val == :pivot
        return if @__zen_col_at_pivot
        @__zen_col_at_pivot = true
        @__zen_col_dirty = true
        return
      end
      ax, ay = Collision.parse_pivot(val || :center)
      return if !@__zen_col_at_pivot && @__zen_col_at_x == ax && @__zen_col_at_y == ay
      @__zen_col_at_pivot = false
      @__zen_col_at_x = ax
      @__zen_col_at_y = ay
      @__zen_col_dirty = true
    end

    # コライダー配置基準点の実効正規化 X 座標を返します（`:pivot` 時は `pivot_x`）。
    #
    # - 戻り値: `Float`
    def collider_at_x
      @__zen_col_at_pivot ? (@__zen_pivot_x || 0.5) : @__zen_col_at_x
    end

    # コライダー配置基準点の実効正規化 Y 座標を返します（`:pivot` 時は `pivot_y`）。
    #
    # - 戻り値: `Float`
    def collider_at_y
      @__zen_col_at_pivot ? (@__zen_pivot_y || 0.5) : @__zen_col_at_y
    end

    # コライダー配置基準点からの X オフセット（px）を返します。
    #
    # - 戻り値: `Float`
    def collider_offset_x; @__zen_col_ox; end

    # コライダー配置基準点からの X オフセット（px）を設定します。
    #
    # - `v` (`Numeric`): X オフセット（ピクセル）
    def collider_offset_x=(v)
      vf = v.to_f
      return if @__zen_col_ox == vf
      @__zen_col_ox = vf
      @__zen_col_dirty = true
    end

    # コライダー配置基準点からの Y オフセット（px）を返します。
    #
    # - 戻り値: `Float`
    def collider_offset_y; @__zen_col_oy; end

    # コライダー配置基準点からの Y オフセット（px）を設定します。
    #
    # - `v` (`Numeric`): Y オフセット（ピクセル）
    def collider_offset_y=(v)
      vf = v.to_f
      return if @__zen_col_oy == vf
      @__zen_col_oy = vf
      @__zen_col_dirty = true
    end

    # @api private
    def __cr; @__zen_cr; end
    # @api private
    def __cg; @__zen_cg; end
    # @api private
    def __cb; @__zen_cb; end
    # @api private
    def __ca; @__zen_ca; end
    # @api private
    def __alpha_f; @__zen_alpha_f; end
    # @api private
    def __blend_id; @__zen_blend_id; end

    # @api private
    def __ensure_visual_caches
      __sync_color_cache(@__zen_color) unless @__zen_cached_color.equal?(@__zen_color)
      __sync_alpha_cache(@__zen_alpha) unless @__zen_cached_alpha == @__zen_alpha
      __sync_blend_cache(@__zen_blend) unless @__zen_cached_blend.equal?(@__zen_blend)
    end

    # 新しい `Sprite` インスタンスを初期化します。
    #
    # - `x` (`Numeric`): 初期 X 座標（デフォルト: 0.0）
    # - `y` (`Numeric`): 初期 Y 座標（デフォルト: 0.0）
    # - `image` (`Image`, `nil`): 表示する画像（省略時は `nil`）
    # - `width:` (`Numeric`, `nil`): 明示的な描画幅（`nil` の場合は `image.width` を使用）
    # - `height:` (`Numeric`, `nil`): 明示的な描画高さ（`nil` の場合は `image.height` を使用）
    # - `anchor:` (`Symbol`, `Array<Numeric>`): 自分自身のどの点を `(x, y)` に配置するか（`:top_left`, `:center`, `:bottom_center` 等、デフォルト: `:center`）
    # - `pivot:` (`Symbol`, `Array<Numeric>`): 回転・拡大縮小の中心点（`:center`, `:bottom_center` 等、デフォルト: `:center`）
    # - `z:` (`Numeric`): 描画 Z オーダー（大きいほど手前、デフォルト: 0.0）
    # - `blend:` (`Symbol`, `nil`): ブレンドモード（`:alpha`, `:add`, `:multiply`, `:none`, `:premultiplied` 等。`nil` 時は `:alpha`）
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーへ渡す uniform 変数ハッシュ
    # - `camera:` (`Boolean`): カメラ変換を適用するか（デフォルト: `true`）
    def initialize(x = 0.0, y = 0.0, image = nil, width: nil, height: nil, anchor: :center, pivot: :center, z: 0.0, blend: nil, shader: nil, uniforms: nil, camera: true)
      @__zen_x = x.to_f
      @__zen_y = y.to_f
      @__zen_z = z ? z.to_f : 0.0
      @__zen_image = image
      @__zen_width = width ? width.to_f : nil
      @__zen_height = height ? height.to_f : nil
      @__zen_angle = 0.0
      @__zen_scale_x = 1.0
      @__zen_scale_y = 1.0
      @__zen_anchor_x = 0.5
      @__zen_anchor_y = 0.5
      @__zen_pivot_x = 0.5
      @__zen_pivot_y = 0.5
      self.anchor = anchor
      self.pivot = pivot
      @__zen_alpha = 255
      @__zen_alpha_f = 1.0
      @__zen_cached_alpha = 255
      @__zen_color = nil
      @__zen_cached_color = nil
      @__zen_cr = 1.0
      @__zen_cg = 1.0
      @__zen_cb = 1.0
      @__zen_ca = 1.0
      @__zen_blend = blend
      @__zen_cached_blend = @__zen_blend
      @__zen_blend_id = @__zen_blend.nil? ? -1 : Backend.normalize_blend_mode(@__zen_blend)
      @__zen_shader = shader
      @__zen_uniforms = uniforms
      @__zen_camera = camera.nil? ? true : camera
      @__zen_visible = true
      @__zen_vanished = false
      @__zen_draw_offset_x = 0.0
      @__zen_draw_offset_y = 0.0

      # コライダー管理 (純粋幾何データ Shape を保持し、姿勢は Sprite 側で一元同期)
      @__zen_col_shape = nil
      @__zen_col_at_x = 0.5
      @__zen_col_at_y = 0.5
      @__zen_col_at_pivot = false
      @__zen_col_ox = 0.0
      @__zen_col_oy = 0.0
      @__zen_col_auto_w = false
      @__zen_col_auto_h = false
      @__zen_col_dirty = true
    end

    # ライフサイクル管理 (消滅)
    # スプライトに消滅フラグを立て、実行中の全 Tween 等を停止します（`Sprite.clean` で配列から一括除去されます）。
    def vanish!
      __vanish_self!
    end

    # @api private
    def __vanish_self!
      return if @__zen_vanished
      @__zen_vanished = true
      Sprite.__run_vanish_hooks(self)
    end

    # `vanish!` によって消滅済みとしてマークされているかどうかを返します。
    #
    # - 戻り値: `Boolean`
    def vanished?
      @__zen_vanished
    end

    # フレーム更新 (継承先でオーバーライド。super で描画オフセットがリセットされ、拡張フックが自動実行されます)
    def update
      @__zen_draw_offset_x = 0.0
      @__zen_draw_offset_y = 0.0
      Sprite.__run_update_hooks(self)
    end

    # X 座標を設定し、コライダー位置のキャッシュを無効化します。
    #
    # - `v` (`Numeric`): 新しい X 座標
    def x=(v)
      vf = v.to_f
      return if @__zen_x == vf
      @__zen_x = vf
      @__zen_col_dirty = true
    end

    # Y 座標を設定し、コライダー位置のキャッシュを無効化します。
    #
    # - `v` (`Numeric`): 新しい Y 座標
    def y=(v)
      vf = v.to_f
      return if @__zen_y == vf
      @__zen_y = vf
      @__zen_col_dirty = true
    end

    # 描画 Z オーダーを設定します（大きい値ほど手前に描画されます）。
    #
    # - `v` (`Numeric`): 深度値 Z
    def z=(v)
      @__zen_z = v.to_f
    end

    # 回転角度（度数法・時計回り）を設定します。
    #
    # - `v` (`Numeric`): 回転角度（度）
    def angle=(v)
      vf = v.to_f
      return if @__zen_angle == vf
      @__zen_angle = vf
      @__zen_col_dirty = true
    end

    # 横方向の拡大倍率を設定します。
    #
    # - `v` (`Numeric`): X スケール倍率（`1.0` が等倍、負値で左右反転）
    def scale_x=(v)
      vf = v.to_f
      return if @__zen_scale_x == vf
      @__zen_scale_x = vf
      @__zen_col_dirty = true
    end

    # 縦方向の拡大倍率を設定します。
    #
    # - `v` (`Numeric`): Y スケール倍率（`1.0` が等倍、負値で上下反転）
    def scale_y=(v)
      vf = v.to_f
      return if @__zen_scale_y == vf
      @__zen_scale_y = vf
      @__zen_col_dirty = true
    end

    # 現在の横方向拡大倍率 (`scale_x`) を返します。
    #
    # - 戻り値: `Float`
    def scale
      @__zen_scale_x
    end

    # 横・縦両方の拡大倍率を一括設定します。
    #
    # - `v` (`Numeric`): 拡大倍率（`scale_x = scale_y = v`）
    def scale=(v)
      s = v.to_f
      return if @__zen_scale_x == s && @__zen_scale_y == s
      @__zen_scale_x = s
      @__zen_scale_y = s
      @__zen_col_dirty = true
    end

    # 回転・拡大縮小の中心点（ピボット）を設定します。
    #
    # - `v` (`Symbol`, `Array<Numeric>`): `:center`, `:top_left`, `:bottom_center` 等、または正規化座標 `[px, py]`
    def pivot=(v)
      pv = Collision.parse_pivot(v)
      stored = v.is_a?(Array) ? v.dup : (v || :center)
      return if @__zen_pivot == stored && @__zen_pivot_x == pv[0] && @__zen_pivot_y == pv[1]
      @__zen_pivot = stored
      @__zen_pivot_x = pv[0]
      @__zen_pivot_y = pv[1]
      @__zen_col_dirty = true
    end

    # ピボットの正規化 X 座標（`0.0` = 左端 〜 `1.0` = 右端）を返します。
    #
    # - 戻り値: `Float`
    def pivot_x
      @__zen_pivot_x || 0.5
    end

    # ピボットの正規化 Y 座標（`0.0` = 上端 〜 `1.0` = 下端）を返します。
    #
    # - 戻り値: `Float`
    def pivot_y
      @__zen_pivot_y || 0.5
    end

    # 現在設定されているアンカー（座標 `(x, y)` に配置する自身上の基準点）を返します。
    #
    # - 戻り値: `Symbol`, `Array<Float>`
    def anchor
      @__zen_anchor
    end

    # 座標 `(x, y)` に配置する自身上の基準点（アンカー）を設定します。
    #
    # - `v` (`Symbol`, `Array<Numeric>`): `:top_left`, `:center`, `:bottom_center` 等、または正規化座標 `[ax, ay]`
    def anchor=(v)
      v = :center if v.nil?
      ax, ay = Collision.parse_anchor(v)
      stored = v.is_a?(Array) ? v.dup : v
      return if @__zen_anchor == stored && @__zen_anchor_x == ax && @__zen_anchor_y == ay
      @__zen_anchor = stored
      @__zen_anchor_x = ax
      @__zen_anchor_y = ay
      @__zen_col_dirty = true
    end

    # 不透明度（`0 〜 255`）を設定します。
    #
    # - `v` (`Numeric`): 不透明度（`0` = 完全透明 〜 `255` = 完全不透明）
    def alpha=(v)
      @__zen_alpha = v
      __sync_alpha_cache(v)
    end

    # 乗算カラー（ティント色）を設定します。
    #
    # - `v` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 色指定（`nil` で無着色）
    def color=(v)
      @__zen_color = v
      __sync_color_cache(v)
    end

    # 描画ブレンドモードを設定します。
    #
    # - `v` (`Symbol`, `Integer`, `nil`): ブレンドモード (`:alpha`, `:add`, `:multiply`, `:none`, `:premultiplied` 等。`nil` で `:alpha`（`UI::Widget` では親継承）)
    def blend=(v)
      @__zen_blend = v
      __sync_blend_cache(v)
    end

    def __sync_alpha_cache(v)
      @__zen_cached_alpha = v
      if v.nil? || v == 255
        @__zen_alpha_f = 1.0
      else
        af = v.to_f / 255.0
        af = 0.0 if af < 0.0
        af = 1.0 if af > 1.0
        @__zen_alpha_f = af
      end
    end

    def __sync_color_cache(v)
      @__zen_cached_color = v
      if v.nil? || v == :white
        @__zen_cr = 1.0
        @__zen_cg = 1.0
        @__zen_cb = 1.0
        @__zen_ca = 1.0
      else
        cf = Backend.normalize_color(v)
        @__zen_cr = cf[0].to_f
        @__zen_cg = cf[1].to_f
        @__zen_cb = cf[2].to_f
        @__zen_ca = cf[3].to_f
      end
    end

    def __sync_blend_cache(v)
      @__zen_cached_blend = v
      @__zen_blend_id = v.nil? ? -1 : Backend.normalize_blend_mode(v)
    end

    # 表示・非表示を設定します。
    #
    # - `v` (`Boolean`): `true` で描画、`false` で非表示
    def visible=(v); @__zen_visible = !!v; end

    # 表示する画像を変更し、サイズ変化があればコライダーキャッシュを自動更新します。
    #
    # - `v` (`Image`, `nil`): 新しい画像オブジェクト
    def image=(v)
      return if @__zen_image.equal?(v)
      old_img = @__zen_image
      @__zen_image = v

      return if @__zen_width && @__zen_height
      old_w = @__zen_width || (old_img ? old_img.width : 0)
      old_h = @__zen_height || (old_img ? old_img.height : 0)
      new_w = @__zen_width || (v ? v.width : 0)
      new_h = @__zen_height || (v ? v.height : 0)
      return if old_w == new_w && old_h == new_h

      @__zen_col_dirty = true
    end

    # スプライトの論理幅（ピクセル単位。明示指定または `image.width`）を返します。
    #
    # - 戻り値: `Float`
    def width
      @__zen_width || (@__zen_image ? @__zen_image.width.to_f : 0.0)
    end

    # スプライトの描画幅を明示設定します（`nil` で `image.width` に戻す）。
    #
    # - `v` (`Numeric`, `nil`): 幅（ピクセル単位）
    def width=(v)
      vf = v ? v.to_f : nil
      return if @__zen_width == vf
      old_w = width
      @__zen_width = vf
      return if old_w == width

      @__zen_col_dirty = true
    end

    # スプライトの論理高さ（ピクセル単位。明示指定または `image.height`）を返します。
    #
    # - 戻り値: `Float`
    def height
      @__zen_height || (@__zen_image ? @__zen_image.height.to_f : 0.0)
    end

    # スプライトの描画高さを明示設定します（`nil` で `image.height` に戻す）。
    #
    # - `v` (`Numeric`, `nil`): 高さ（ピクセル単位）
    def height=(v)
      vf = v ? v.to_f : nil
      return if @__zen_height == vf
      old_h = height
      @__zen_height = vf
      return if old_h == height

      @__zen_col_dirty = true
    end

    # コライダーの設定
    # - :default: 画像サイズ全体の Rect
    # - :rect: 矩形 (width, height, offset_x, offset_y, radius)
    # - :circle: 円/楕円 (radius, radius_x, radius_y, offset_x, offset_y)
    # - :point: 点 (offset_x, offset_y)
    # - :polygon: 多角形 (vertices: [[x1, y1], [x2, y2], ...])
    # - at: コライダーの中心を置く Sprite 上の点 (:center, :bottom_center, :pivot 等。デフォルト: :center)
    #       offset_x / offset_y はその点からのピクセル単位のずらし量
    #
    # - `type` (`Symbol`): コライダー形状（`:default`, `:rect`, `:circle`, `:point`, `:polygon`）
    # - `width:` (`Numeric`, `nil`): `:rect` 等の幅（ピクセル単位）
    # - `height:` (`Numeric`, `nil`): `:rect` 等の高さ（ピクセル単位）
    # - `radius:` (`Numeric`, `nil`): `:circle` の半径または `:rect` の角丸半径
    # - `radius_x:` (`Numeric`, `nil`): `:circle` 楕円時の X 半径
    # - `radius_y:` (`Numeric`, `nil`): `:circle` 楕円時の Y 半径
    # - `offset_x:` (`Numeric`, `nil`): `at:` 基準点からの X ずらし量（px）
    # - `offset_y:` (`Numeric`, `nil`): `at:` 基準点からの Y ずらし量（px）
    # - `at:` (`Symbol`, `Array<Numeric>`): スプライト上の配置基準点（デフォルト: `:center`）
    # - `vertices:` (`Array<Array<Numeric>>`, `nil`): `:polygon` 時の頂点配列
    # - 戻り値: `Sprite` (`self`)
    def set_collider(type = :default,
                     width: nil, height: nil,
                     radius: nil, radius_x: nil, radius_y: nil,
                     offset_x: nil, offset_y: nil,
                     at: :center,
                     vertices: nil)
      @__zen_col_ox = offset_x ? offset_x.to_f : 0.0
      @__zen_col_oy = offset_y ? offset_y.to_f : 0.0
      if at == :pivot
        @__zen_col_at_pivot = true
        @__zen_col_at_x = 0.5
        @__zen_col_at_y = 0.5
      else
        ax, ay = Collision.parse_pivot(at || :center)
        @__zen_col_at_pivot = false
        @__zen_col_at_x = ax
        @__zen_col_at_y = ay
      end

      case type
      when :circle
        rx = (radius_x || radius || (width ? width.to_f * 0.5 : 0.0)).to_f
        ry = (radius_y || radius || (height ? height.to_f * 0.5 : rx)).to_f
        @__zen_col_auto_w = (rx == 0.0)
        @__zen_col_auto_h = (ry == 0.0)
        @__zen_col_shape = Collision::Circle.new(0.0, 0.0, rx, ry)
      when :rect
        w = width ? width.to_f : 0.0
        h = height ? height.to_f : 0.0
        r = (radius || 0.0).to_f
        @__zen_col_auto_w = (w == 0.0)
        @__zen_col_auto_h = (h == 0.0)
        @__zen_col_shape = Collision::Rect.new(0.0, 0.0, w, h, radius: r)
      when :point
        @__zen_col_auto_w = false
        @__zen_col_auto_h = false
        @__zen_col_shape = Collision::Point.new(0.0, 0.0)
      when :polygon
        @__zen_col_auto_w = false
        @__zen_col_auto_h = false
        @__zen_col_shape = Collision::Polygon.new(vertices || [])
      when :default
        @__zen_col_auto_w = true
        @__zen_col_auto_h = true
        @__zen_col_shape = Collision::Rect.new(0.0, 0.0, 0.0, 0.0)
      else
        raise ArgumentError, "Unknown collider type: #{type.inspect}"
      end
      @__zen_col_dirty = true
      self
    end

    # 任意の `Collision::Shape` インスタンスをこのスプライトのコライダーとして直接設定します。
    #
    # - `shape` (`Collision::Shape`, `nil`): 設定するコライダー図形（`nil` で解除）
    def collider=(shape)
      return if @__zen_col_shape.equal?(shape)
      @__zen_col_shape = shape
      @__zen_col_at_pivot = false
      @__zen_col_at_x = 0.5
      @__zen_col_at_y = 0.5
      @__zen_col_ox = 0.0
      @__zen_col_oy = 0.0
      @__zen_col_auto_w = false
      @__zen_col_auto_h = false
      @__zen_col_dirty = true
    end

    # 変形（位置・回転・拡大・ピボット）と同期した Collision::Shape を取得 (未設定時は nil)
    #
    # - 戻り値: `Collision::Shape`, `nil`
    def collider
      return nil unless @__zen_col_shape
      __sync_collider if @__zen_col_dirty || @__zen_col_shape.dirty?
      @__zen_col_shape
    end

    # @api private
    def __sync_collider
      pw = width
      ph = height
      pv_x = @__zen_x + (@__zen_pivot_x - @__zen_anchor_x) * pw
      pv_y = @__zen_y + (@__zen_pivot_y - @__zen_anchor_y) * ph
      wang = @__zen_angle
      if wang == 0.0
        wcos = 1.0
        wsin = 0.0
      else
        rad = wang * (Math::PI / 180.0)
        wcos = Math.cos(rad)
        wsin = Math.sin(rad)
      end
      __sync_collider_with_pose(pv_x, pv_y, @__zen_scale_x, @__zen_scale_y, wang, wcos, wsin, pw, ph)
    end

    # @api private
    def __sync_collider_with_pose(wpv_x, wpv_y, wsx, wsy, wang, wcos, wsin, pw, ph)
      shape = @__zen_col_shape
      @__zen_col_dirty = false

      at_x = @__zen_col_at_pivot ? @__zen_pivot_x : @__zen_col_at_x
      at_y = @__zen_col_at_pivot ? @__zen_pivot_y : @__zen_col_at_y
      rel_x = (at_x - @__zen_pivot_x) * pw + @__zen_col_ox
      rel_y = (at_y - @__zen_pivot_y) * ph + @__zen_col_oy

      if rel_x.abs < 0.0001 && rel_y.abs < 0.0001
        cx = wpv_x
        cy = wpv_y
      else
        srx = rel_x * wsx
        sry = rel_y * wsy
        cx = wpv_x + srx * wcos - sry * wsin
        cy = wpv_y + srx * wsin + sry * wcos
      end

      sw = nil
      sh = nil
      if @__zen_col_auto_w || @__zen_col_auto_h
        if shape.shape_type == Collision::TYPE_CIRCLE
          min_half = (pw < ph ? pw : ph) * 0.5
          sw = @__zen_col_auto_h ? min_half : pw * 0.5 if @__zen_col_auto_w
          sh = @__zen_col_auto_w ? min_half : ph * 0.5 if @__zen_col_auto_h
        else
          sw = pw if @__zen_col_auto_w
          sh = ph if @__zen_col_auto_h
        end
      end

      shape.__sync_from_pose(cx, cy, wang, wsx, wsy, sw, sh)
    end

    # 設定されているコライダー形状をデバッグ可視化描画します。
    #
    # - `color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 塗りつぶし色
    # - `border_color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 枠線色
    # - `border_width:` (`Numeric`): 枠線幅（ピクセル）
    # - `camera:` (`Boolean`, `nil`): カメラ適用の有無（`nil` の場合は自身の `camera`）
    # - `z:` (`Numeric`, `nil`): 描画深度 Z（`nil` の場合は自身の `z`）
    def draw_collider(color: Collision::Shape::DEFAULT_DEBUG_COLOR,
                      border_color: Collision::Shape::DEFAULT_DEBUG_BORDER_COLOR,
                      border_width: 1.5,
                      camera: nil,
                      z: nil)
      return if @__zen_vanished
      if (col = self.collider)
        eff_cam = camera.nil? ? @__zen_camera : camera
        eff_z = z.nil? ? @__zen_z : z
        col.draw_debug(
          color: color,
          border_color: border_color,
          border_width: border_width,
          camera: eff_cam,
          z: eff_z
        )
      end
    end

    # 衝突判定 (自分自身のコライダーと other が衝突しているか)
    #
    # - `other` (`Sprite`, `Collision::Shape`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
    # - 戻り値: `Boolean`
    def collide?(other)
      return false if @__zen_vanished || other.nil? || other.vanished?
      col_a = self.collider
      col_b = other.collider
      return false unless col_a && col_b
      Collision.check(col_a, col_b)
    end

    # `collide?(other)` の演算子版（`case` 文での判定等に利用可能）。
    #
    # - `other` (`Sprite`, `Collision::Shape`, `nil`): 判定対象
    # - 戻り値: `Boolean`
    def ===(other)
      collide?(other)
    end

    # 描画
    def draw
      return if @__zen_vanished || !@__zen_visible || @__zen_image.nil?
      __ensure_visual_caches

      eff_cr = @__zen_cr
      eff_cg = @__zen_cg
      eff_cb = @__zen_cb
      eff_ca = @__zen_ca * @__zen_alpha_f
      eff_blend_id = @__zen_blend_id
      draw_w = (@__zen_width || @__zen_image.width).to_f
      draw_h = (@__zen_height || @__zen_image.height).to_f

      if @__zen_image.is_a?(Mesh)
        @__zen_image.sync_to_gpu_if_dirty!
        mesh_blend = (eff_blend_id >= 0) ? eff_blend_id : nil
        Window.__draw_vertex_buffer_fast(
          @__zen_x, @__zen_y, @__zen_image.vertex_buffer, draw_w, draw_h,
          @__zen_anchor_x, @__zen_anchor_y, @__zen_pivot_x, @__zen_pivot_y,
          @__zen_scale_x, @__zen_scale_y, @__zen_angle,
          eff_cr, eff_cg, eff_cb, eff_ca,
          mesh_blend, @__zen_shader, @__zen_uniforms,
          @__zen_camera, @__zen_z, @__zen_draw_offset_x, @__zen_draw_offset_y
        )
      elsif @__zen_image.is_a?(VertexBuffer)
        vbuf_blend = (eff_blend_id >= 0) ? eff_blend_id : nil
        Window.__draw_vertex_buffer_fast(
          @__zen_x, @__zen_y, @__zen_image, draw_w, draw_h,
          @__zen_anchor_x, @__zen_anchor_y, @__zen_pivot_x, @__zen_pivot_y,
          @__zen_scale_x, @__zen_scale_y, @__zen_angle,
          eff_cr, eff_cg, eff_cb, eff_ca,
          vbuf_blend, @__zen_shader, @__zen_uniforms,
          @__zen_camera, @__zen_z, @__zen_draw_offset_x, @__zen_draw_offset_y
        )
      else
        final_blend_id = (eff_blend_id >= 0) ? eff_blend_id : Zenoo::BlendMode::ALPHA
        Window.__draw_sprite_fast(
          @__zen_x, @__zen_y, draw_w, draw_h,
          @__zen_anchor_x, @__zen_anchor_y, @__zen_pivot_x, @__zen_pivot_y,
          @__zen_scale_x, @__zen_scale_y, @__zen_angle,
          eff_cr, eff_cg, eff_cb, eff_ca,
          final_blend_id, @__zen_image, @__zen_shader || Window.default_sprite_shader, @__zen_uniforms,
          @__zen_camera, @__zen_z, false, nil,
          @__zen_draw_offset_x, @__zen_draw_offset_y
        )
      end
    end

    # 単一または配列スプライトの一括描画 (DXRuby互換)
    #
    # - `sprites` (`Sprite`, `Array<Sprite>`, `nil`): 描画するスプライトまたはその配列（`vanished?` な要素はスキップ）
    def self.draw(sprites = nil)
      return unless sprites
      case sprites
      when Array
        i = 0
        len = sprites.length
        while i < len
          sp = sprites[i]
          sp.draw if sp && !sp.vanished?
          i += 1
        end
      else
        sprites.draw if !sprites.vanished?
      end
    end

    # 単一または配列スプライトのコライダーを一括デバッグ描画します。
    #
    # - `sprites` (`Sprite`, `Array<Sprite>`, `nil`): 描画対象（`vanished?` な要素はスキップ）
    # - `color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 塗りつぶし色
    # - `border_color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 枠線色
    # - `border_width:` (`Numeric`): 枠線幅（ピクセル）
    # - `camera:` (`Boolean`, `nil`): カメラ適用の有無（`nil` の場合は各スプライトの `camera`）
    # - `z:` (`Numeric`, `nil`): 描画深度 Z（`nil` の場合は各スプライトの `z`）
    def self.draw_colliders(sprites = nil,
                            color: Collision::Shape::DEFAULT_DEBUG_COLOR,
                            border_color: Collision::Shape::DEFAULT_DEBUG_BORDER_COLOR,
                            border_width: 1.5,
                            camera: nil,
                            z: nil)
      return unless sprites
      case sprites
      when Array
        i = 0
        len = sprites.length
        while i < len
          sp = sprites[i]
          sp.draw_collider(
            color: color, border_color: border_color, border_width: border_width,
            camera: camera, z: z
          ) if sp && !sp.vanished?
          i += 1
        end
      else
        sprites.draw_collider(
          color: color, border_color: border_color, border_width: border_width,
          camera: camera, z: z
        ) unless sprites.vanished?
      end
    end

    # 単一または配列スプライトの一括フレーム更新 (DXRuby互換)
    #
    # - `sprites` (`Sprite`, `Array<Sprite>`, `nil`): 更新するスプライトまたはその配列（`vanished?` な要素はスキップ）
    def self.update(sprites = nil)
      return unless sprites
      case sprites
      when Array
        i = 0
        len = sprites.length
        while i < len
          sp = sprites[i]
          sp.update if sp && !sp.vanished?
          i += 1
        end
      else
        sprites.update if !sprites.vanished?
      end
    end

    # 配列から消滅済み (vanished?) スプライトを一括除去 (インプレース・ゼロアロケーション)
    #
    # - `sprites` (`Array<Sprite>`, `nil`): 整理対象のスプライト配列
    # - 戻り値: `Array<Sprite>`, `nil`
    def self.clean(sprites = nil)
      return sprites unless sprites.is_a?(Array)

      write_idx = 0
      i = 0
      len = sprites.length
      while i < len
        sp = sprites[i]
        if sp
          unless sp.vanished?
            sprites[write_idx] = sp if write_idx != i
            write_idx += 1
          end
        end
        i += 1
      end

      while sprites.length > write_idx
        sprites.pop
      end

      sprites
    end

    # スプライト同士・配列同士の一括衝突判定 (DXRuby互換)
    #
    # - `group_a` (`Sprite`, `Array<Sprite>`): 判定対象グループ A
    # - `group_b` (`Sprite`, `Array<Sprite>`, `nil`): 判定対象グループ B（省略時は `group_a` 内のペア同士を総当たり判定）
    # - `&block`: 衝突ペアが見つかるたびに `|a, b|` で呼ばれるブロック（省略時は衝突ペア配列を返却）
    def self.check(group_a, group_b = nil, &block)
      Collision.check_all(group_a, group_b, &block)
    end
  end
end
