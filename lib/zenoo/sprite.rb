# frozen_string_literal: true

module Zenoo
  # 2D スプライトを表す基本ゲームオブジェクトクラス。
  # 画像・座標・回転・拡大縮小・親子階層・コライダー衝突判定を統合します。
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

    # ワールド変換キャッシュ構造体 (親子関係がある場合のみ遅延生成)
    WorldTransform = Struct.new(
      :dirty,
      :x, :y,
      :pivot_x, :pivot_y,
      :angle,
      :scale_x, :scale_y,
      :cos, :sin
    )

    EMPTY_CHILDREN = [].freeze

    # 階層描画時のトップダウン継承コンテキスト（描画ツリー外では @inh_depth == 0）
    @inh_depth = 0
    @inh_parent = nil
    @inh_cr = 1.0
    @inh_cg = 1.0
    @inh_cb = 1.0
    @inh_ca = 1.0
    @inh_z = 0.0
    @inh_camera = true
    @inh_blend_id = -1
    @inh_shader = nil
    @inh_uniforms = nil

    def self.__inh_depth; @inh_depth; end
    def self.__inh_parent; @inh_parent; end
    def self.__inh_cr; @inh_cr; end
    def self.__inh_cg; @inh_cg; end
    def self.__inh_cb; @inh_cb; end
    def self.__inh_ca; @inh_ca; end
    def self.__inh_z; @inh_z; end
    def self.__inh_camera; @inh_camera; end
    def self.__inh_blend_id; @inh_blend_id; end
    def self.__inh_shader; @inh_shader; end
    def self.__inh_uniforms; @inh_uniforms; end

    def self.__set_inh(depth, parent, cr, cg, cb, ca, z, cam, blend_id, shader, uniforms)
      @inh_depth = depth
      @inh_parent = parent
      @inh_cr = cr
      @inh_cg = cg
      @inh_cb = cb
      @inh_ca = ca
      @inh_z = z
      @inh_camera = cam
      @inh_blend_id = blend_id
      @inh_shader = shader
      @inh_uniforms = uniforms
    end

    def x; @__zen_x; end                               # X 座標（親がある場合は親からの相対座標）
    def y; @__zen_y; end                               # Y 座標（親がある場合は親からの相対座標）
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
    def parent; @__zen_parent; end                     # 親スプライト (`Sprite | nil`)
    def blend; @__zen_blend; end                       # 描画ブレンドモード (`:alpha`, `:add`, `:multiply` 等。`nil` で親から継承、ルート時は `:alpha`)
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
    def __raw_children; @__zen_children; end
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

    # コライダー中心の親スプライト上配置基準点（`:center`, `:bottom_center`, `:top_left`, `:pivot`, または `[x, y]`）を返します。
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

    # コライダー中心の親スプライト上配置基準点を設定します（`:pivot` 指定時は親ピボットに追従）。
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

    # @api private
    def __reorder_child_to_front(child)
      ch = @__zen_children
      return false unless ch && ch.include?(child)
      return true if ch.last.equal?(child)
      ch.delete(child)
      ch << child
      true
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
    # - `blend:` (`Symbol`, `nil`): ブレンドモード（`:alpha`, `:add`, `:multiply`, `:none`, `:premultiplied` 等。`nil` で親から継承、ルート時は `:alpha`）
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーへ渡す uniform 変数ハッシュ
    # - `camera:` (`Boolean`): カメラ変換を適用するか（デフォルト: `true`）
    # - `parent:` (`Sprite`, `nil`): 親スプライト（指定時は親の座標・回転・拡大率に追従する階層スプライトになります）
    def initialize(x = 0.0, y = 0.0, image = nil, width: nil, height: nil, anchor: :center, pivot: :center, z: 0.0, blend: nil, shader: nil, uniforms: nil, camera: true, parent: nil)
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

      # 親子階層 & ワールド変換キャッシュ (遅延化: 親子関係がある場合のみ生成)
      @__zen_parent = nil
      @__zen_children = nil
      @__zen_world_transform = nil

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

      self.parent = parent if parent
    end

    # ライフサイクル管理 (消滅)
    # スプライトに消滅フラグを立て、実行中の全 Tween を停止します（子スプライトにも再帰的に伝搬し、`Sprite.clean` で配列から一括除去されます）。
    def vanish!
      return if @__zen_vanished
      if (p = @__zen_parent)
        p.__remove_child_internal(self)
        @__zen_parent = nil
      end
      __vanish_recursive
    end

    # @api private
    def __vanish_recursive
      return if @__zen_vanished
      @__zen_vanished = true
      Sprite.__run_vanish_hooks(self)
      if (ch = @__zen_children)
        snapshot = ch.dup
        i = 0
        len = snapshot.length
        while i < len
          snapshot[i].__vanish_recursive
          i += 1
        end
      end
    end

    # `vanish!` によって消滅済みとしてマークされているかどうかを返します。
    #
    # - 戻り値: `Boolean`
    def vanished?
      @__zen_vanished
    end

    # フレーム更新 (継承先でオーバーライド。super で描画オフセットがリセットされ、拡張機能および子スプライトが自動更新されます)
    def update
      @__zen_draw_offset_x = 0.0
      @__zen_draw_offset_y = 0.0
      Sprite.__run_update_hooks(self)
      update_children if @__zen_children
    end

    # 紐づいている子スプライト群の `update` を順次呼び出します（通常 `Sprite#update` 内から自動実行されます）。
    def update_children
      ch = @__zen_children
      return unless ch
      snapshot = ch.dup
      i = 0
      len = snapshot.length
      while i < len
        c = snapshot[i]
        c.update unless c.vanished?
        i += 1
      end
    end

    # X 座標を設定し、ワールド変換およびコライダー位置のキャッシュを無効化します。
    #
    # - `v` (`Numeric`): 新しい X 座標（親がある場合は親からの相対座標）
    def x=(v)
      vf = v.to_f
      return if @__zen_x == vf
      @__zen_x = vf
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
    end

    # Y 座標を設定し、ワールド変換およびコライダー位置のキャッシュを無効化します。
    #
    # - `v` (`Numeric`): 新しい Y 座標（親がある場合は親からの相対座標）
    def y=(v)
      vf = v.to_f
      return if @__zen_y == vf
      @__zen_y = vf
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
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
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_geom! if @__zen_children
    end

    # 横方向の拡大倍率を設定します。
    #
    # - `v` (`Numeric`): X スケール倍率（`1.0` が等倍、負値で左右反転）
    def scale_x=(v)
      vf = v.to_f
      return if @__zen_scale_x == vf
      @__zen_scale_x = vf
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_geom! if @__zen_children
    end

    # 縦方向の拡大倍率を設定します。
    #
    # - `v` (`Numeric`): Y スケール倍率（`1.0` が等倍、負値で上下反転）
    def scale_y=(v)
      vf = v.to_f
      return if @__zen_scale_y == vf
      @__zen_scale_y = vf
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_geom! if @__zen_children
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
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_geom! if @__zen_children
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
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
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
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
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
    # - `v` (`Symbol`, `Integer`, `nil`): ブレンドモード (`:alpha`, `:add`, `:multiply`, `:none`, `:premultiplied` 等。`nil` で親から継承)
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

    # 表示する画像を変更し、サイズ変化があればコライダーと子スプライトのキャッシュを自動更新します。
    #
    # - `v` (`Image`, `nil`): 新しい画像オブジェクト
    def image=(v)
      return if @__zen_image.equal?(v)
      old_img = @__zen_image
      @__zen_image = v

      # 明示的に width / height が両方設定されている場合、または画像サイズが変わっていないならコライダーや子座標は影響を受けない
      return if @__zen_width && @__zen_height
      old_w = @__zen_width || (old_img ? old_img.width : 0)
      old_h = @__zen_height || (old_img ? old_img.height : 0)
      new_w = @__zen_width || (v ? v.width : 0)
      new_h = @__zen_height || (v ? v.height : 0)
      return if old_w == new_w && old_h == new_h

      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
    end

    # ====================================================
    # 親子階層・ワールド変換 (単体時はファストパスでゼロオーバーヘッド)
    # ====================================================
    # 親スプライトを設定または解除します（循環参照は無視されます）。
    #
    # - `new_parent` (`Sprite`, `nil`): 新しい親スプライト（`nil` でルートに分離）
    def parent=(new_parent)
      return if @__zen_parent.equal?(new_parent)
      return if new_parent.equal?(self)

      # 循環参照の防止
      if new_parent
        cur = new_parent.parent
        while cur
          return if cur.equal?(self)
          cur = cur.parent
        end
      end

      @__zen_parent&.__remove_child_internal(self)
      @__zen_parent = new_parent
      new_parent&.__add_child_internal(self)
      dirty_world_geom!
    end

    # このスプライトに直接紐づく子スプライトの配列を返します。
    #
    # - 戻り値: `Array<Sprite>`
    def children
      @__zen_children || EMPTY_CHILDREN
    end

    # 子スプライトを追加します（`child.parent = self` と同等）。
    #
    # - `child` (`Sprite`, `nil`): 追加する子スプライト
    # - 戻り値: `Sprite` (`self`)
    def add_child(child)
      child.parent = self if child
      self
    end

    # 指定した子スプライトを親子関係から切り離します。
    #
    # - `child` (`Sprite`, `nil`): 切り離す子スプライト
    # - 戻り値: `Sprite` (`self`)
    def remove_child(child)
      child.parent = nil if child && child.parent.equal?(self)
      self
    end

    def __add_child_internal(child)
      ch = (@__zen_children ||= [])
      ch << child unless ch.include?(child)
    end

    def __remove_child_internal(child)
      return unless (ch = @__zen_children)
      ch.delete(child)
      @__zen_children = nil if ch.empty?
    end

    # @api private
    def world_dirty?
      @__zen_world_transform ? @__zen_world_transform.dirty : true
    end

    # @api private
    def dirty_world_pos!
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
    end

    # @api private
    def dirty_world_geom!
      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_geom! if @__zen_children
    end

    # @api private
    def dirty_children_pos!
      return unless (ch = @__zen_children)
      i = 0
      len = ch.length
      while i < len
        ch[i].dirty_world_pos!
        i += 1
      end
    end

    # @api private
    def dirty_children_geom!
      return unless (ch = @__zen_children)
      i = 0
      len = ch.length
      while i < len
        ch[i].dirty_world_geom!
        i += 1
      end
    end

    # @api private
    def world_transform
      @__zen_world_transform ||= WorldTransform.new(true, @__zen_x, @__zen_y, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0.0)
    end

    # @api private
    def update_world_transform
      wt = world_transform
      wt.dirty = false
      w = width
      h = height
      if (p = @__zen_parent)
        p.update_world_transform if p.world_dirty?
        p_wt = p.world_transform
        p_wpv_x = p_wt.pivot_x
        p_wpv_y = p_wt.pivot_y
        p_sx = p_wt.scale_x
        p_sy = p_wt.scale_y
        p_cos = p_wt.cos
        p_sin = p_wt.sin

        pw = p.width
        ph = p.height
        lx = (p.anchor_x - p.pivot_x) * pw + @__zen_x
        ly = (p.anchor_y - p.pivot_y) * ph + @__zen_y

        slx = lx * p_sx
        sly = ly * p_sy
        wt.x = p_wpv_x + slx * p_cos - sly * p_sin
        wt.y = p_wpv_y + slx * p_sin + sly * p_cos

        pv_off_x = (@__zen_pivot_x - @__zen_anchor_x) * w
        pv_off_y = (@__zen_pivot_y - @__zen_anchor_y) * h
        if pv_off_x.abs < 0.0001 && pv_off_y.abs < 0.0001
          wt.pivot_x = wt.x
          wt.pivot_y = wt.y
        else
          spv_x = (lx + pv_off_x) * p_sx
          spv_y = (ly + pv_off_y) * p_sy
          wt.pivot_x = p_wpv_x + spv_x * p_cos - spv_y * p_sin
          wt.pivot_y = p_wpv_y + spv_x * p_sin + spv_y * p_cos
        end

        wt.scale_x = p_sx * @__zen_scale_x
        wt.scale_y = p_sy * @__zen_scale_y
        wt.angle = (p_sx * p_sy < 0.0) ? (p_wt.angle - @__zen_angle) : (p_wt.angle + @__zen_angle)
      else
        wt.pivot_x = @__zen_x + (@__zen_pivot_x - @__zen_anchor_x) * w
        wt.pivot_y = @__zen_y + (@__zen_pivot_y - @__zen_anchor_y) * h
        wt.scale_x = @__zen_scale_x
        wt.scale_y = @__zen_scale_y
        wt.angle = @__zen_angle
      end

      if wt.angle == 0.0
        wt.cos = 1.0
        wt.sin = 0.0
      else
        rad = wt.angle * (Math::PI / 180.0)
        wt.cos = Math.cos(rad)
        wt.sin = Math.sin(rad)
      end

      unless @__zen_parent
        lx = (@__zen_anchor_x - @__zen_pivot_x) * w
        ly = (@__zen_anchor_y - @__zen_pivot_y) * h
        if (lx.abs < 0.0001 && ly.abs < 0.0001) || (wt.angle == 0.0 && @__zen_scale_x == 1.0 && @__zen_scale_y == 1.0)
          wt.x = @__zen_x
          wt.y = @__zen_y
        else
          slx = lx * @__zen_scale_x
          sly = ly * @__zen_scale_y
          wt.x = wt.pivot_x + slx * wt.cos - sly * wt.sin
          wt.y = wt.pivot_y + slx * wt.sin + sly * wt.cos
        end
      end
    end

    # 親の変換をすべて合成したワールド空間での X 座標を返します。
    #
    # - 戻り値: `Float`
    def world_x
      if @__zen_parent || ((@__zen_anchor_x != @__zen_pivot_x || @__zen_anchor_y != @__zen_pivot_y) && (@__zen_angle != 0.0 || @__zen_scale_x != 1.0 || @__zen_scale_y != 1.0))
        update_world_transform if world_dirty?
        @__zen_world_transform.x
      else
        @__zen_x
      end
    end

    # 親の変換をすべて合成したワールド空間での Y 座標を返します。
    #
    # - 戻り値: `Float`
    def world_y
      if @__zen_parent || ((@__zen_anchor_x != @__zen_pivot_x || @__zen_anchor_y != @__zen_pivot_y) && (@__zen_angle != 0.0 || @__zen_scale_x != 1.0 || @__zen_scale_y != 1.0))
        update_world_transform if world_dirty?
        @__zen_world_transform.y
      else
        @__zen_y
      end
    end

    # ワールド空間でのピボット（回転・拡大中心）X 座標を返します。
    #
    # - 戻り値: `Float`
    def world_pivot_x
      if @__zen_parent
        update_world_transform if world_dirty?
        @__zen_world_transform.pivot_x
      else
        @__zen_x + (@__zen_pivot_x - @__zen_anchor_x) * width
      end
    end

    # ワールド空間でのピボット（回転・拡大中心）Y 座標を返します。
    #
    # - 戻り値: `Float`
    def world_pivot_y
      if @__zen_parent
        update_world_transform if world_dirty?
        @__zen_world_transform.pivot_y
      else
        @__zen_y + (@__zen_pivot_y - @__zen_anchor_y) * height
      end
    end

    # 親の角度を合算したワールド空間での回転角（度）を返します。
    #
    # - 戻り値: `Float`
    def world_angle
      if @__zen_parent
        update_world_transform if world_dirty?
        @__zen_world_transform.angle
      else
        @__zen_angle
      end
    end

    # 親の倍率を乗算したワールド空間での X スケール倍率を返します。
    #
    # - 戻り値: `Float`
    def world_scale_x
      if @__zen_parent
        update_world_transform if world_dirty?
        @__zen_world_transform.scale_x
      else
        @__zen_scale_x
      end
    end

    # 親の倍率を乗算したワールド空間での Y スケール倍率を返します。
    #
    # - 戻り値: `Float`
    def world_scale_y
      if @__zen_parent
        update_world_transform if world_dirty?
        @__zen_world_transform.scale_y
      else
        @__zen_scale_y
      end
    end

    # 親の Z 値を合算したワールド空間での実効 Z オーダーを返します。
    #
    # - 戻り値: `Float`
    def world_z
      @__zen_parent ? (@__zen_parent.world_z + @__zen_z) : @__zen_z
    end

    # 親の不透明度を乗算したワールド空間での実効不透明度 (`0.0..255.0`) を返します。
    #
    # - 戻り値: `Float`
    def world_alpha
      __sync_alpha_cache(@__zen_alpha) unless @__zen_cached_alpha == @__zen_alpha
      @__zen_parent ? (@__zen_parent.world_alpha * @__zen_alpha_f) : (@__zen_alpha_f * 255.0)
    end

    # 親を含めた階層全体として描画対象（非消滅かつ表示有効）かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def world_visible?
      return false if @__zen_vanished || !@__zen_visible
      @__zen_parent ? @__zen_parent.world_visible? : true
    end

    # 親の指定を継承したワールド空間でのカメラ適用有無を返します。
    #
    # - 戻り値: `Boolean`
    def world_camera?
      @__zen_parent ? (@__zen_parent.world_camera? && @__zen_camera) : @__zen_camera
    end

    # ワールド回転角の余弦値 (`cos`) を返します。
    #
    # - 戻り値: `Float`
    def world_cos
      if @__zen_parent || @__zen_children
        update_world_transform if world_dirty?
        @__zen_world_transform ? @__zen_world_transform.cos : 1.0
      else
        @__zen_angle == 0.0 ? 1.0 : Math.cos(@__zen_angle * (Math::PI / 180.0))
      end
    end

    # ワールド回転角の正弦値 (`sin`) を返します。
    #
    # - 戻り値: `Float`
    def world_sin
      if @__zen_parent || @__zen_children
        update_world_transform if world_dirty?
        @__zen_world_transform ? @__zen_world_transform.sin : 0.0
      else
        @__zen_angle == 0.0 ? 0.0 : Math.sin(@__zen_angle * (Math::PI / 180.0))
      end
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

      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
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

      @__zen_world_transform.dirty = true if @__zen_world_transform
      @__zen_col_dirty = true
      dirty_children_pos! if @__zen_children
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
    # - `at:` (`Symbol`, `Array<Numeric>`): 親スプライト上の配置基準点（デフォルト: `:center`）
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
      shape = @__zen_col_shape
      @__zen_col_dirty = false
      pw = width
      ph = height
      wpv_x = world_pivot_x
      wpv_y = world_pivot_y
      wsx = world_scale_x
      wsy = world_scale_y
      wang = world_angle

      at_x = @__zen_col_at_pivot ? @__zen_pivot_x : @__zen_col_at_x
      at_y = @__zen_col_at_pivot ? @__zen_pivot_y : @__zen_col_at_y
      rel_x = (at_x - @__zen_pivot_x) * pw + @__zen_col_ox
      rel_y = (at_y - @__zen_pivot_y) * ph + @__zen_col_oy

      if rel_x.abs < 0.0001 && rel_y.abs < 0.0001
        cx = wpv_x
        cy = wpv_y
      else
        wcos = world_cos
        wsin = world_sin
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

    # 設定されているコライダー形状をデバッグ可視化描画します（`recursive: true` で子スプライトも再帰描画）。
    #
    # - `color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 塗りつぶし色
    # - `border_color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 枠線色
    # - `border_width:` (`Numeric`): 枠線幅（ピクセル）
    # - `camera:` (`Boolean`, `nil`): カメラ適用の有無（`nil` の場合は親継承含む `world_camera?`）
    # - `z:` (`Numeric`, `nil`): 描画深度 Z（`nil` の場合は親加算含む `world_z`）
    # - `recursive:` (`Boolean`): 子スプライトのコライダーも再帰描画するか（デフォルト: `true`）
    def draw_collider(color: Collision::Shape::DEFAULT_DEBUG_COLOR,
                      border_color: Collision::Shape::DEFAULT_DEBUG_BORDER_COLOR,
                      border_width: 1.5,
                      camera: nil,
                      z: nil,
                      recursive: true)
      return if @__zen_vanished
      if (col = self.collider)
        eff_cam = camera.nil? ? world_camera? : camera
        eff_z = z.nil? ? world_z : z
        col.draw_debug(
          color: color,
          border_color: border_color,
          border_width: border_width,
          camera: eff_cam,
          z: eff_z
        )
      end
      if recursive && (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          c.draw_collider(
            color: color,
            border_color: border_color,
            border_width: border_width,
            camera: camera,
            z: z,
            recursive: true
          ) unless c.vanished?
          i += 1
        end
      end
    end

    # 衝突判定 (自分自身または子スプライトのいずれかが other と衝突しているか)
    #
    # - `other` (`Sprite`, `Collision::Shape`, `Tilemap`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
    # - 戻り値: `Boolean`
    def collide?(other)
      return false if @__zen_vanished || other.nil? || other.vanished?

      # 1. 自分自身のコライダー判定
      if self.collider && collide_self?(other)
        return true
      end

      # 2. 子スプライトのコライダー判定 (いずれかが当たれば true)
      if (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          return true if !c.vanished? && c.collide?(other)
          i += 1
        end
      end

      false
    end

    # 自分単体 (親自身) のコライダーと other の衝突判定
    def collide_self?(other)
      col_a = self.collider
      return false unless col_a

      if other.is_a?(Sprite)
        other.collide_any_shape?(col_a)
      else
        col_b = other.collider
        col_b ? Collision.check(col_a, col_b) : false
      end
    end

    # 相手のシェイプ1個と自分自身または子孫コライダーのいずれかが衝突しているか (高速走査用)
    # @api private
    def collide_any_shape?(shape)
      return false if @__zen_vanished
      return true if (col = self.collider) && Collision.check(col, shape)

      if (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          return true if !c.vanished? && c.collide_any_shape?(shape)
          i += 1
        end
      end
      false
    end

    # other と衝突している自分自身および子孫スプライトの配列を取得
    #
    # - `other` (`Sprite`, `Collision::Shape`, `Tilemap`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
    # - 戻り値: `Array<Sprite>` 衝突中の部位スプライト配列
    def hit_parts(other)
      return [] if @__zen_vanished || other.nil? || other.vanished?
      result = []
      collect_hit_parts(other, result)
      result
    end

    # 衝突部位の再帰的収集ヘルパー
    # @api private
    def collect_hit_parts(other, result)
      # 1. 自分自身が衝突しているか
      if self.collider && !@__zen_vanished && collide_self?(other)
        result << self
      end

      # 2. 子スプライトの収集
      if (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          c.collect_hit_parts(other, result) unless c.vanished?
          i += 1
        end
      end
    end

    # `collide?(other)` の演算子版（`case` 文での判定等に利用可能）。
    #
    # - `other` (`Sprite`, `Collision::Shape`, `Tilemap`, `nil`): 判定対象
    # - 戻り値: `Boolean`
    def ===(other)
      collide?(other)
    end

    # 衝突めり込み量・押し出しベクトルを取得 (MTV: 自身または子スプライトの中で最深のめり込みを検出)
    # 返却される `Collision::Hit` の `part_a` / `part_b` から衝突した部位を取得できます。
    #
    # - `other` (`Sprite`, `Collision::Shape`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
    # - 戻り値: `Collision::Hit`, `nil` 衝突している場合は押し出しベクトル情報、非衝突時は `nil`
    def penetration(other)
      return nil if @__zen_vanished || other.nil? || other.vanished?

      best = nil

      # 1. 自身のめり込み
      if (col_a = self.collider)
        if other.is_a?(Sprite)
          best = other.penetration_against_shape(col_a, self)
        else
          col_b = other.collider
          if col_b
            hit = Collision.penetration(col_a, col_b)
            if hit
              hit.part_a = self
              hit.part_b = other
              best = hit
            end
          end
        end
        return best if @__zen_children.nil?
      end

      # 2. 子スプライトのめり込み（最深を探索）
      if (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          unless c.vanished?
            hit = c.penetration(other)
            if hit && (best.nil? || hit.depth > best.depth)
              best = hit
            end
          end
          i += 1
        end
      end

      best
    end

    # other と衝突している自分自身および子孫スプライトの全部位 Hit 配列を取得
    #
    # - `other` (`Sprite`, `Collision::Shape`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
    # - 戻り値: `Array<Collision::Hit>` 衝突中の全部位 Hit 配列（`part_a` / `part_b` 付き）
    def penetrations(other)
      return [] if @__zen_vanished || other.nil? || other.vanished?
      result = []
      collect_penetrations(other, result)
      result
    end

    # @api private
    def collect_penetrations(other, result)
      return if @__zen_vanished
      if (col_a = self.collider)
        if other.is_a?(Sprite)
          other.collect_penetrations_against_shape(col_a, self, result)
        else
          col_b = other.collider
          if col_b
            hit = Collision.penetration(col_a, col_b)
            if hit
              hit.part_a = self
              hit.part_b = other
              result << hit
            end
          end
        end
      end

      if (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          c.collect_penetrations(other, result) unless c.vanished?
          i += 1
        end
      end
    end

    # 相手のシェイプ1個と自分自身または子孫コライダーとの最深めり込みを取得 (高速走査用)
    # @api private
    def penetration_against_shape(shape, owner_a = nil)
      return nil if @__zen_vanished
      best = nil
      if (col_b = self.collider)
        hit = Collision.penetration(shape, col_b)
        if hit
          hit.part_a = owner_a
          hit.part_b = self
          best = hit
        end
        return best if @__zen_children.nil?
      end

      if (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          unless c.vanished?
            hit = c.penetration_against_shape(shape, owner_a)
            if hit && (best.nil? || hit.depth > best.depth)
              best = hit
            end
          end
          i += 1
        end
      end
      best
    end

    # @api private
    def collect_penetrations_against_shape(shape, owner_a, result)
      return if @__zen_vanished
      if (col_b = self.collider)
        hit = Collision.penetration(shape, col_b)
        if hit
          hit.part_a = owner_a
          hit.part_b = self
          result << hit
        end
      end

      if (ch = @__zen_children)
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          c.collect_penetrations_against_shape(shape, owner_a, result) unless c.vanished?
          i += 1
        end
      end
    end

    # 階層ツリーの最上位ルートスプライトを取得 (親がいない場合は self)
    #
    # - 戻り値: `Sprite`
    def root
      cur = self
      while (p = cur.parent)
        cur = p
      end
      cur
    end

    # other から自動的にめり込み解消 (位置を直接更新)
    # other が配列の場合は各オブジェクトに対して順次押し出しを行う
    # target_root: true の場合、子パーツが衝突しても関節が外れないようルート親（キャラクター全体）を押し出します
    #
    # - `other` (`Sprite`, `Collision::Shape`, `Array`, `nil`): 押し出し元の障害物
    # - `target_root:` (`Boolean`): 子パーツ衝突時にルート親全体を移動させるか（デフォルト: `true`）
    # - 戻り値: `Collision::Hit`, `Array<Collision::Hit>`, `nil`
    def push_out_of(other, target_root: true)
      return nil if @__zen_vanished || other.nil?
      if other.is_a?(Array)
        resolved_hits = []
        other.each do |item|
          hit = push_out_of(item, target_root: target_root)
          resolved_hits << hit if hit
        end
        resolved_hits.empty? ? nil : resolved_hits
      else
        hit = penetration(other)
        if hit
          if target_root && @__zen_parent
            r = root
            r.x += hit.push_x
            r.y += hit.push_y
          elsif (p = @__zen_parent)
            ox = hit.push_x
            oy = hit.push_y
            p_cos = p.world_cos
            p_sin = p.world_sin
            p_sx = p.world_scale_x
            p_sy = p.world_scale_y
            rx = ox * p_cos + oy * p_sin
            ry = -ox * p_sin + oy * p_cos
            self.x += (p_sx.abs > 0.0001 ? rx / p_sx : rx)
            self.y += (p_sy.abs > 0.0001 ? ry / p_sy : ry)
          else
            self.x += hit.push_x
            self.y += hit.push_y
          end
          hit
        else
          nil
        end
      end
    end

    # @api private
    def __drawable?
      !@__zen_image.nil?
    end

    # 描画 (Window.draw へ委譲。子スプライトが存在する場合は親の視覚属性を伝搬しつつ再帰的に描画)
    def draw
      return if @__zen_vanished || !@__zen_visible

      if @__zen_parent.nil? && @__zen_children.nil?
        draw_self if __drawable?
        return
      end

      if @__zen_parent.nil?
        p_cr = 1.0
        p_cg = 1.0
        p_cb = 1.0
        p_ca = 1.0
        p_z = 0.0
        p_cam = true
        p_blend_id = -1
        p_shader = nil
        p_uniforms = nil
      elsif Sprite.__inh_depth > 0 && Sprite.__inh_parent.equal?(@__zen_parent)
        p_cr = Sprite.__inh_cr
        p_cg = Sprite.__inh_cg
        p_cb = Sprite.__inh_cb
        p_ca = Sprite.__inh_ca
        p_z = Sprite.__inh_z
        p_cam = Sprite.__inh_camera
        p_blend_id = Sprite.__inh_blend_id
        p_shader = Sprite.__inh_shader
        p_uniforms = Sprite.__inh_uniforms
      else
        return unless world_visible?

        saved_depth = Sprite.__inh_depth
        saved_parent = Sprite.__inh_parent
        saved_cr = Sprite.__inh_cr
        saved_cg = Sprite.__inh_cg
        saved_cb = Sprite.__inh_cb
        saved_ca = Sprite.__inh_ca
        saved_z = Sprite.__inh_z
        saved_cam = Sprite.__inh_camera
        saved_blend_id = Sprite.__inh_blend_id
        saved_shader = Sprite.__inh_shader
        saved_uniforms = Sprite.__inh_uniforms

        @__zen_parent.__populate_inherited_from_ancestors
        p_cr = Sprite.__inh_cr
        p_cg = Sprite.__inh_cg
        p_cb = Sprite.__inh_cb
        p_ca = Sprite.__inh_ca
        p_z = Sprite.__inh_z
        p_cam = Sprite.__inh_camera
        p_blend_id = Sprite.__inh_blend_id
        p_shader = Sprite.__inh_shader
        p_uniforms = Sprite.__inh_uniforms

        Sprite.__set_inh(saved_depth, saved_parent, saved_cr, saved_cg, saved_cb, saved_ca, saved_z, saved_cam, saved_blend_id, saved_shader, saved_uniforms)
      end

      __ensure_visual_caches

      eff_cr = p_cr * @__zen_cr
      eff_cg = p_cg * @__zen_cg
      eff_cb = p_cb * @__zen_cb
      eff_ca = p_ca * (@__zen_ca * @__zen_alpha_f)
      eff_z = p_z + @__zen_z
      eff_cam = p_cam && @__zen_camera
      eff_blend_id = (@__zen_blend_id >= 0) ? @__zen_blend_id : p_blend_id
      eff_shader = @__zen_shader ? @__zen_shader : p_shader
      eff_uniforms = @__zen_shader ? @__zen_uniforms : p_uniforms

      __draw_self_with(eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms) if __drawable?

      if @__zen_children
        prev_depth = Sprite.__inh_depth
        prev_parent = Sprite.__inh_parent
        prev_cr = Sprite.__inh_cr
        prev_cg = Sprite.__inh_cg
        prev_cb = Sprite.__inh_cb
        prev_ca = Sprite.__inh_ca
        prev_z = Sprite.__inh_z
        prev_cam = Sprite.__inh_camera
        prev_blend_id = Sprite.__inh_blend_id
        prev_shader = Sprite.__inh_shader
        prev_uniforms = Sprite.__inh_uniforms

        Sprite.__set_inh(prev_depth + 1, self, eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)
        draw_children
        Sprite.__set_inh(prev_depth, prev_parent, prev_cr, prev_cg, prev_cb, prev_ca, prev_z, prev_cam, prev_blend_id, prev_shader, prev_uniforms)
      end
    end

    # @api private
    def __populate_inherited_from_ancestors
      if @__zen_parent
        @__zen_parent.__populate_inherited_from_ancestors
        p_cr = Sprite.__inh_cr
        p_cg = Sprite.__inh_cg
        p_cb = Sprite.__inh_cb
        p_ca = Sprite.__inh_ca
        p_z = Sprite.__inh_z
        p_cam = Sprite.__inh_camera
        p_blend_id = Sprite.__inh_blend_id
        p_shader = Sprite.__inh_shader
        p_uniforms = Sprite.__inh_uniforms
      else
        p_cr = 1.0
        p_cg = 1.0
        p_cb = 1.0
        p_ca = 1.0
        p_z = 0.0
        p_cam = true
        p_blend_id = -1
        p_shader = nil
        p_uniforms = nil
      end

      __ensure_visual_caches

      eff_cr = p_cr * @__zen_cr
      eff_cg = p_cg * @__zen_cg
      eff_cb = p_cb * @__zen_cb
      eff_ca = p_ca * (@__zen_ca * @__zen_alpha_f)
      eff_z = p_z + @__zen_z
      eff_cam = p_cam && @__zen_camera
      eff_blend_id = (@__zen_blend_id >= 0) ? @__zen_blend_id : p_blend_id
      eff_shader = @__zen_shader ? @__zen_shader : p_shader
      eff_uniforms = @__zen_shader ? @__zen_uniforms : p_uniforms

      Sprite.__set_inh(Sprite.__inh_depth, self, eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)
    end

    # @api private
    def draw_children
      ch = @__zen_children
      return unless ch
      snapshot = ch.dup
      i = 0
      len = snapshot.length
      while i < len
        c = snapshot[i]
        c.draw unless c.vanished?
        i += 1
      end
    end

    # @api private
    def draw_self
      __ensure_visual_caches
      __draw_self_with(@__zen_cr, @__zen_cg, @__zen_cb, @__zen_ca * @__zen_alpha_f, @__zen_z, @__zen_camera, @__zen_blend_id, @__zen_shader, @__zen_uniforms)
    end

    # @api private
    def __draw_self_with(eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)
      if @__zen_parent
        dx = world_pivot_x
        dy = world_pivot_y
        wsx = world_scale_x
        wsy = world_scale_y
        w_ang = world_angle
        anc_x = @__zen_pivot_x
        anc_y = @__zen_pivot_y
      else
        dx = @__zen_x
        dy = @__zen_y
        wsx = @__zen_scale_x
        wsy = @__zen_scale_y
        w_ang = @__zen_angle
        anc_x = @__zen_anchor_x
        anc_y = @__zen_anchor_y
      end

      draw_w = (@__zen_width || @__zen_image.width).to_f
      draw_h = (@__zen_height || @__zen_image.height).to_f

      if @__zen_image.is_a?(Mesh)
        @__zen_image.sync_to_gpu_if_dirty!
        mesh_blend = (eff_blend_id >= 0) ? eff_blend_id : nil
        Window.__draw_vertex_buffer_fast(
          dx, dy, @__zen_image.vertex_buffer, draw_w, draw_h,
          anc_x, anc_y, @__zen_pivot_x, @__zen_pivot_y,
          wsx, wsy, w_ang,
          eff_cr, eff_cg, eff_cb, eff_ca,
          mesh_blend, eff_shader, eff_uniforms,
          eff_cam, eff_z, @__zen_draw_offset_x, @__zen_draw_offset_y
        )
      elsif @__zen_image.is_a?(VertexBuffer)
        vbuf_blend = (eff_blend_id >= 0) ? eff_blend_id : nil
        Window.__draw_vertex_buffer_fast(
          dx, dy, @__zen_image, draw_w, draw_h,
          anc_x, anc_y, @__zen_pivot_x, @__zen_pivot_y,
          wsx, wsy, w_ang,
          eff_cr, eff_cg, eff_cb, eff_ca,
          vbuf_blend, eff_shader, eff_uniforms,
          eff_cam, eff_z, @__zen_draw_offset_x, @__zen_draw_offset_y
        )
      else
        final_blend_id = (eff_blend_id >= 0) ? eff_blend_id : Zenoo::BlendMode::ALPHA
        Window.__draw_sprite_fast(
          dx, dy, draw_w, draw_h,
          anc_x, anc_y, @__zen_pivot_x, @__zen_pivot_y,
          wsx, wsy, w_ang,
          eff_cr, eff_cg, eff_cb, eff_ca,
          final_blend_id, @__zen_image, eff_shader || Window.default_sprite_shader, eff_uniforms,
          eff_cam, eff_z, false, nil,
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
    # - `camera:` (`Boolean`, `nil`): カメラ適用の有無（`nil` の場合は各スプライトの `world_camera?`）
    # - `z:` (`Numeric`, `nil`): 描画深度 Z（`nil` の場合は各スプライトの `world_z`）
    # - `recursive:` (`Boolean`): 子スプライトのコライダーも再帰描画するか（デフォルト: `true`）
    def self.draw_colliders(sprites = nil,
                            color: Collision::Shape::DEFAULT_DEBUG_COLOR,
                            border_color: Collision::Shape::DEFAULT_DEBUG_BORDER_COLOR,
                            border_width: 1.5,
                            camera: nil,
                            z: nil,
                            recursive: true)
      return unless sprites
      case sprites
      when Array
        i = 0
        len = sprites.length
        while i < len
          sp = sprites[i]
          sp.draw_collider(
            color: color, border_color: border_color, border_width: border_width,
            camera: camera, z: z, recursive: recursive
          ) if sp && !sp.vanished?
          i += 1
        end
      else
        sprites.draw_collider(
          color: color, border_color: border_color, border_width: border_width,
          camera: camera, z: z, recursive: recursive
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

      # 末尾を切り詰める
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

    # スプライト同士・配列同士の一括めり込み量 (MTV) 判定
    #
    # - `group_a` (`Sprite`, `Array<Sprite>`): 判定対象グループ A
    # - `group_b` (`Sprite`, `Array<Sprite>`, `nil`): 判定対象グループ B（省略時は `group_a` 内の自己判定）
    # - `&block`: 衝突ごとに `|a, b, hit|` で呼ばれるブロック
    def self.penetration(group_a, group_b = nil, &block)
      Collision.penetration_all(group_a, group_b, &block)
    end

    # 空間ハッシュによる近傍ペア列挙 (ブロードフェーズ / 大量オブジェクト総当たり用)
    #
    # - `sprites` (`Array<Sprite, Collision::Shape>`): 対象スプライトまたは図形配列
    # - `cell_size:` (`Float`): 空間ハッシュの格子サイズ（px、デフォルト: 64.0）
    # - `&block`: 近傍候補ペアごとに `|a, b|` で呼ばれるブロック
    def self.each_pair_spatial(sprites, cell_size: 64.0, &block)
      Collision.each_pair_spatial(sprites, cell_size: cell_size, &block)
    end

    # 空間ハッシュによる一括衝突判定
    #
    # - `sprites` (`Array<Sprite, Collision::Shape>`): 対象スプライトまたは図形配列
    # - `cell_size:` (`Float`): 空間ハッシュの格子サイズ（px、デフォルト: 64.0）
    # - `&block`: 衝突ペアごとに `|a, b|` で呼ばれるブロック
    def self.check_spatial(sprites, cell_size: 64.0, &block)
      Collision.check_spatial(sprites, cell_size: cell_size, &block)
    end

    # 空間ハッシュによる一括めり込み量 (MTV) 判定
    #
    # - `sprites` (`Array<Sprite, Collision::Shape>`): 対象スプライトまたは図形配列
    # - `cell_size:` (`Float`): 空間ハッシュの格子サイズ（px、デフォルト: 64.0）
    # - `&block`: 衝突ごとに `|a, b, hit|` で呼ばれるブロック
    def self.penetration_spatial(sprites, cell_size: 64.0, &block)
      Collision.penetration_spatial(sprites, cell_size: cell_size, &block)
    end
  end
end
