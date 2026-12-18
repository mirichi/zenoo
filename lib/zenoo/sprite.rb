# frozen_string_literal: true

module Zenoo
  # 2D スプライトを表す基本ゲームオブジェクトクラス。
  # 画像・座標・回転・拡大縮小・親子階層・スプライトシートアニメーション・コライダー衝突判定を統合します。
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

    # アニメーション管理コンポーネント (アニメーション使用時のみ遅延生成)
    # @api private
    class Animator
      def current_name; @current_name; end # 現在再生中のアニメーション名（未再生時は `nil`）
      def frame_index; @frame_index; end   # 現在のコマ番号（0始まり）
      def finished; @finished; end         # 非ループ再生が完了したかどうか (`Boolean`)
      def tick; @tick; end                 # 現在コマ内の経過フレーム数カウンタ

      def initialize
        @animations = {}
        @current_name = nil
        @current_data = nil
        @frame_index = 0
        @tick = 0
        @finished = false
      end

      def add(name, images, wait: 4, loop: true, offset_x: 0.0, offset_y: 0.0)
        imgs = images.is_a?(Array) ? images : [images]

        final_ox = offset_x.is_a?(Array) ? offset_x.map(&:to_f) : (offset_x || 0.0).to_f
        final_oy = offset_y.is_a?(Array) ? offset_y.map(&:to_f) : (offset_y || 0.0).to_f

        @animations[name.to_sym] = {
          images: imgs,
          wait: wait,
          loop: loop,
          offset_x: final_ox,
          offset_y: final_oy
        }
      end

      def offset_x
        return 0.0 unless @current_data
        ox = @current_data[:offset_x]
        if ox.is_a?(Array)
          return 0.0 if ox.empty?
          (ox[@frame_index] || ox[-1] || 0.0).to_f
        else
          ox.to_f
        end
      end

      def offset_y
        return 0.0 unless @current_data
        oy = @current_data[:offset_y]
        if oy.is_a?(Array)
          return 0.0 if oy.empty?
          (oy[@frame_index] || oy[-1] || 0.0).to_f
        else
          oy.to_f
        end
      end

      def play(sprite, name, reset: false, keep_frame: false)
        sym = name&.to_sym
        data = sym ? @animations[sym] : nil
        raise ArgumentError, "Unknown animation: #{name.inspect}" unless data

        if !reset && @current_name == sym && !@finished && @current_data.equal?(data)
          return
        end

        @current_name = sym
        @current_data = data
        @finished = false

        images = data[:images]
        new_len = images ? images.length : 0

        if keep_frame && new_len > 0
          @frame_index = @frame_index % new_len
        else
          @frame_index = 0
          @tick = 0
        end

        if new_len > 0
          sprite.image = images[@frame_index]
        end
      end

      def stop
        @current_name = nil
        @current_data = nil
        @frame_index = 0
        @tick = 0
        @finished = false
      end

      def update(sprite)
        return unless @current_data

        images = @current_data[:images]
        return if !images || images.empty?
        return if @finished

        len = images.length
        wait_spec = @current_data[:wait]
        cur_wait = if wait_spec.is_a?(Array)
          wait_spec[@frame_index] || wait_spec[-1] || 1
        else
          wait_spec || 4
        end
        cur_wait = 1 if cur_wait < 1

        @tick += 1
        if @tick >= cur_wait
          @tick = 0
          next_idx = @frame_index + 1

          if next_idx >= len
            if @current_data[:loop]
              @frame_index = 0
              sprite.image = images[0]
            else
              @frame_index = len - 1
              @finished = true
              sprite.image = images[@frame_index]
            end
          else
            @frame_index = next_idx
            sprite.image = images[next_idx]
          end
        end
      end
    end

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

    def x; @x; end                     # X 座標（親がある場合は親からの相対座標）
    def y; @y; end                     # Y 座標（親がある場合は親からの相対座標）
    def z; @z; end                     # 描画 Z オーダー（大きいほど手前に描画）
    def angle; @angle; end             # 回転角度（度数法・時計回り）
    def scale_x; @scale_x; end         # X 方向の拡大倍率
    def scale_y; @scale_y; end         # Y 方向の拡大倍率
    def pivot; @pivot; end             # 回転・拡大縮小の基準点（`:center` 等のシンボルまたは `[px, py]`）
    def anchor_x; @anchor_x; end       # 座標 `(x, y)` に配置する自身上の正規化 X 基準 (`0.0..1.0`)
    def anchor_y; @anchor_y; end       # 座標 `(x, y)` に配置する自身上の正規化 Y 基準 (`0.0..1.0`)
    def alpha; @alpha; end             # 不透明度 (`0..255`)
    def color; @color; end             # 乗算カラー（ティント色、未設定時は `nil`）
    def visible; @visible; end         # 描画の有効・無効 (`Boolean`)
    def image; @image; end             # 表示する画像 (`Image | nil`)
    def parent; @parent; end           # 親スプライト (`Sprite | nil`)
    def blend; @blend; end             # 描画ブレンドモード (`:alpha`, `:add`, `:multiply` 等。`nil` で親から継承、ルート時は `:alpha`)
    def shader; @shader; end           # カスタムシェーダー (`Shader | nil`)
    def shader=(v); @shader = v; end   # カスタムシェーダーを設定します
    def uniforms; @uniforms; end       # シェーダーへ渡す uniform 変数ハッシュ (`Hash | nil`)
    def uniforms=(v); @uniforms = v; end # シェーダーへ渡す uniform 変数ハッシュを設定します
    def camera; @camera; end           # カメラ変換を適用するかどうか (`Boolean`)
    def camera=(v); @camera = v; end   # カメラ変換を適用するかどうかを設定します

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
      @x = x.to_f
      @y = y.to_f
      @z = z ? z.to_f : 0.0
      @image = image
      @width = width ? width.to_f : nil
      @height = height ? height.to_f : nil
      @angle = 0.0
      @scale_x = 1.0
      @scale_y = 1.0
      @anchor_x = 0.5
      @anchor_y = 0.5
      @pivot_x = 0.5
      @pivot_y = 0.5
      self.anchor = anchor
      self.pivot = pivot
      @alpha = 255
      @alpha_f = 1.0
      @cached_alpha = 255
      @color = nil
      @cached_color = nil
      @cr = 1.0
      @cg = 1.0
      @cb = 1.0
      @ca = 1.0
      @blend = blend
      @cached_blend = @blend
      @blend_id = @blend.nil? ? -1 : Backend.normalize_blend_mode(@blend)
      @shader = shader
      @uniforms = uniforms
      @camera = camera.nil? ? true : camera
      @visible = true
      @vanished = false

      # 親子階層 & ワールド変換キャッシュ (遅延化: 親子関係がある場合のみ生成)
      @parent = nil
      @children = nil
      @world_transform = nil

      # コライダー管理 (遅延化)
      @collider_shape = nil

      # アニメーション管理 (遅延化: アニメーション使用時のみ生成)
      @animator = nil

      self.parent = parent if parent
    end

    # ライフサイクル管理 (消滅)
    # スプライトに消滅フラグを立て、実行中の全 Tween を停止します（子スプライトにも再帰的に伝搬し、`Sprite.clean` で配列から一括除去されます）。
    def vanish!
      return if @vanished
      if (p = @parent)
        p.__remove_child_internal(self)
        @parent = nil
      end
      __vanish_recursive
    end

    # @api private
    def __vanish_recursive
      return if @vanished
      @vanished = true
      Sprite.__run_vanish_hooks(self)
      if (ch = @children)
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
      @vanished
    end

    # フレーム更新 (継承先でオーバーライド。super でアニメーション・拡張機能および子スプライトが自動更新されます)
    def update
      update_animation
      Sprite.__run_update_hooks(self)
      update_children if @children
    end

    # 紐づいている子スプライト群の `update` を順次呼び出します（通常 `Sprite#update` 内から自動実行されます）。
    def update_children
      ch = @children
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

    # ====================================================
    # アニメーション制御 (Animator コンポーネントへ委譲)
    # ====================================================

    # アニメーションを登録
    #
    # - `name` (`Symbol`, `String`): アニメーション名
    # - `images` (`Array<Image>`, `Image`): 画像配列
    # - `wait:` (`Integer`, `Array<Integer>`): 1コマあたりの表示フレーム数（配列でコマごと指定可、足りない場合は最後の値を使用、デフォルト: 4）
    # - `loop:` (`Boolean`): ループ再生するかどうか（デフォルト: `true`）
    # - `offset_x:` (`Numeric`, `Array<Numeric>`): 描画位置オフセット X（コマごと配列指定可、デフォルト: 0.0）
    # - `offset_y:` (`Numeric`, `Array<Numeric>`): 描画位置オフセット Y（コマごと配列指定可、デフォルト: 0.0）
    # - 戻り値: `Sprite` (`self`)
    def add_animation(name, images, wait: 4, loop: true, offset_x: 0.0, offset_y: 0.0)
      animator.add(name, images, wait: wait, loop: loop, offset_x: offset_x, offset_y: offset_y)
      self
    end

    # 現在のアニメーションの描画オフセット X
    #
    # - 戻り値: `Float`
    def animation_offset_x
      @animator ? @animator.offset_x : 0.0
    end

    # 現在のアニメーションの描画オフセット Y
    #
    # - 戻り値: `Float`
    def animation_offset_y
      @animator ? @animator.offset_y : 0.0
    end

    # アニメーションを再生
    # 同一アニメーション再生中の場合は巻き戻さず継続します。
    # 異なるアニメーションに切り替わった場合、または reset: true の場合は先頭から再生します。
    #
    # - `name` (`Symbol`, `String`): 再生するアニメーション名
    # - `reset:` (`Boolean`): 同名アニメーションであっても強制的に先頭から巻き戻すか（デフォルト: `false`）
    # - `keep_frame:` (`Boolean`): 切り替え時に現在のコマ番号と経過フレーム数を引き継ぐか（デフォルト: `false`）
    # - 戻り値: `Sprite` (`self`)
    def play(name, reset: false, keep_frame: false)
      old_ox = animation_offset_x
      old_oy = animation_offset_y
      animator.play(self, name, reset: reset, keep_frame: keep_frame)
      if @collider_shape && (old_ox != animation_offset_x || old_oy != animation_offset_y)
        @collider_shape.dirty_geom!
      end
      self
    end

    # アニメーションを停止し、アニメーション状態を解除
    #
    # - 戻り値: `Sprite` (`self`)
    def stop_animation
      if @animator
        old_ox = @animator.offset_x
        old_oy = @animator.offset_y
        @animator.stop
        @collider_shape.dirty_geom! if @collider_shape && (old_ox != 0.0 || old_oy != 0.0)
      end
      self
    end

    # 現在再生中のアニメーション名 (再生されていない場合は nil)
    #
    # - 戻り値: `Symbol`, `nil`
    def animation
      @animator&.current_name
    end

    # アニメーションが再生中かどうか判定 (name を指定した場合はそのアニメーションか判定)
    #
    # - `name` (`Symbol`, `String`, `nil`): 確認したいアニメーション名（省略時は何らかのアニメーションが再生中かを判定）
    # - 戻り値: `Boolean`
    def playing?(name = nil)
      return false unless @animator && !@animator.finished
      if name
        @animator.current_name == name.to_sym
      else
        !@animator.current_name.nil?
      end
    end

    # loop: false のアニメーションが最後のコマまで再生完了したかどうか
    #
    # - 戻り値: `Boolean`
    def animation_finished?
      @animator ? @animator.finished : false
    end

    # 現在のコマ番号 (0 オリジン)
    #
    # - 戻り値: `Integer`
    def animation_frame_index
      @animator ? @animator.frame_index : 0
    end

    # 1フレーム分のアニメーション更新処理
    # (update 内から自動で呼ばれますが、手動呼び出しも可能)
    def update_animation
      return unless @animator
      old_ox = @animator.offset_x
      old_oy = @animator.offset_y
      @animator.update(self)
      if @collider_shape && (old_ox != @animator.offset_x || old_oy != @animator.offset_y)
        @collider_shape.dirty_geom!
      end
    end

    private

    def animator
      @animator ||= Animator.new
    end

    public

    # X 座標を設定し、ワールド変換およびコライダー位置のキャッシュを無効化します。
    #
    # - `v` (`Numeric`): 新しい X 座標（親がある場合は親からの相対座標）
    def x=(v)
      vf = v.to_f
      return if @x == vf
      @x = vf
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_pos!
      dirty_children_pos! if @children
    end

    # Y 座標を設定し、ワールド変換およびコライダー位置のキャッシュを無効化します。
    #
    # - `v` (`Numeric`): 新しい Y 座標（親がある場合は親からの相対座標）
    def y=(v)
      vf = v.to_f
      return if @y == vf
      @y = vf
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_pos!
      dirty_children_pos! if @children
    end

    # 描画 Z オーダーを設定します（大きい値ほど手前に描画されます）。
    #
    # - `v` (`Numeric`): 深度値 Z
    def z=(v)
      @z = v.to_f
    end

    # 回転角度（度数法・時計回り）を設定します。
    #
    # - `v` (`Numeric`): 回転角度（度）
    def angle=(v)
      vf = v.to_f
      return if @angle == vf
      @angle = vf
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_angle!
      dirty_children_geom! if @children
    end

    # 横方向の拡大倍率を設定します。
    #
    # - `v` (`Numeric`): X スケール倍率（`1.0` が等倍、負値で左右反転）
    def scale_x=(v)
      vf = v.to_f
      return if @scale_x == vf
      @scale_x = vf
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_geom!
      dirty_children_geom! if @children
    end

    # 縦方向の拡大倍率を設定します。
    #
    # - `v` (`Numeric`): Y スケール倍率（`1.0` が等倍、負値で上下反転）
    def scale_y=(v)
      vf = v.to_f
      return if @scale_y == vf
      @scale_y = vf
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_geom!
      dirty_children_geom! if @children
    end

    # 現在の横方向拡大倍率 (`scale_x`) を返します。
    #
    # - 戻り値: `Float`
    def scale
      @scale_x
    end

    # 横・縦両方の拡大倍率を一括設定します。
    #
    # - `v` (`Numeric`): 拡大倍率（`scale_x = scale_y = v`）
    def scale=(v)
      s = v.to_f
      return if @scale_x == s && @scale_y == s
      @scale_x = s
      @scale_y = s
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_geom!
      dirty_children_geom! if @children
    end

    # 回転・拡大縮小の中心点（ピボット）を設定します。
    #
    # - `v` (`Symbol`, `Array<Numeric>`): `:center`, `:top_left`, `:bottom_center` 等、または正規化座標 `[px, py]`
    def pivot=(v)
      pv = Collision.parse_pivot(v)
      stored = v.is_a?(Array) ? v.dup : (v || :center)
      return if @pivot == stored && @pivot_x == pv[0] && @pivot_y == pv[1]
      @pivot = stored
      @pivot_x = pv[0]
      @pivot_y = pv[1]
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_geom!
      dirty_children_pos! if @children
    end

    # ピボットの正規化 X 座標（`0.0` = 左端 〜 `1.0` = 右端）を返します。
    #
    # - 戻り値: `Float`
    def pivot_x
      @pivot_x || 0.5
    end

    # ピボットの正規化 Y 座標（`0.0` = 上端 〜 `1.0` = 下端）を返します。
    #
    # - 戻り値: `Float`
    def pivot_y
      @pivot_y || 0.5
    end

    # 現在設定されているアンカー（座標 `(x, y)` に配置する自身上の基準点）を返します。
    #
    # - 戻り値: `Symbol`, `Array<Float>`
    def anchor
      @anchor
    end

    # 座標 `(x, y)` に配置する自身上の基準点（アンカー）を設定します。
    #
    # - `v` (`Symbol`, `Array<Numeric>`): `:top_left`, `:center`, `:bottom_center` 等、または正規化座標 `[ax, ay]`
    def anchor=(v)
      v = :center if v.nil?
      ax, ay = Collision.parse_anchor(v)
      stored = v.is_a?(Array) ? v.dup : v
      return if @anchor == stored && @anchor_x == ax && @anchor_y == ay
      @anchor = stored
      @anchor_x = ax
      @anchor_y = ay
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_pos!
      dirty_children_pos! if @children
    end

    # 不透明度（`0 〜 255`）を設定します。
    #
    # - `v` (`Numeric`): 不透明度（`0` = 完全透明 〜 `255` = 完全不透明）
    def alpha=(v)
      @alpha = v
      __sync_alpha_cache(v)
    end

    # 乗算カラー（ティント色）を設定します。
    #
    # - `v` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 色指定（`nil` で無着色）
    def color=(v)
      @color = v
      __sync_color_cache(v)
    end

    # 描画ブレンドモードを設定します。
    #
    # - `v` (`Symbol`, `Integer`, `nil`): ブレンドモード (`:alpha`, `:add`, `:multiply`, `:none`, `:premultiplied` 等。`nil` で親から継承)
    def blend=(v)
      @blend = v
      __sync_blend_cache(v)
    end

    def __sync_alpha_cache(v)
      @cached_alpha = v
      if v.nil? || v == 255
        @alpha_f = 1.0
      else
        af = v.to_f / 255.0
        af = 0.0 if af < 0.0
        af = 1.0 if af > 1.0
        @alpha_f = af
      end
    end

    def __sync_color_cache(v)
      @cached_color = v
      if v.nil? || v == :white
        @cr = 1.0
        @cg = 1.0
        @cb = 1.0
        @ca = 1.0
      else
        cf = Backend.normalize_color(v)
        @cr = cf[0].to_f
        @cg = cf[1].to_f
        @cb = cf[2].to_f
        @ca = cf[3].to_f
      end
    end

    def __sync_blend_cache(v)
      @cached_blend = v
      @blend_id = v.nil? ? -1 : Backend.normalize_blend_mode(v)
    end

    # 表示・非表示を設定します。
    #
    # - `v` (`Boolean`): `true` で描画、`false` で非表示
    def visible=(v); @visible = !!v; end

    # 表示する画像を変更し、サイズ変化があればコライダーと子スプライトのキャッシュを自動更新します。
    #
    # - `v` (`Image`, `nil`): 新しい画像オブジェクト
    def image=(v)
      return if @image.equal?(v)
      old_img = @image
      @image = v

      # 明示的に width / height が両方設定されている場合、または画像サイズが変わっていないならコライダーや子座標は影響を受けない
      return if @width && @height
      old_w = @width || (old_img ? old_img.width : 0)
      old_h = @height || (old_img ? old_img.height : 0)
      new_w = @width || (v ? v.width : 0)
      new_h = @height || (v ? v.height : 0)
      return if old_w == new_w && old_h == new_h

      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_size!
      dirty_children_pos! if @children
    end

    # ====================================================
    # 親子階層・ワールド変換 (単体時はファストパスでゼロオーバーヘッド)
    # ====================================================
    # 親スプライトを設定または解除します（循環参照は無視されます）。
    #
    # - `new_parent` (`Sprite`, `nil`): 新しい親スプライト（`nil` でルートに分離）
    def parent=(new_parent)
      return if @parent.equal?(new_parent)
      return if new_parent.equal?(self)

      # 循環参照の防止
      if new_parent
        cur = new_parent.parent
        while cur
          return if cur.equal?(self)
          cur = cur.parent
        end
      end

      @parent&.__remove_child_internal(self)
      @parent = new_parent
      new_parent&.__add_child_internal(self)
      dirty_world_geom!
    end

    # このスプライトに直接紐づく子スプライトの配列を返します。
    #
    # - 戻り値: `Array<Sprite>`
    def children
      @children || EMPTY_CHILDREN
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
      ch = (@children ||= [])
      ch << child unless ch.include?(child)
    end

    def __remove_child_internal(child)
      return unless (ch = @children)
      ch.delete(child)
      @children = nil if ch.empty?
    end

    # @api private
    def world_dirty?
      @world_transform ? @world_transform.dirty : true
    end

    # @api private
    def dirty_world_pos!
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_pos!
      dirty_children_pos! if @children
    end

    # @api private
    def dirty_world_geom!
      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_geom!
      dirty_children_geom! if @children
    end

    # @api private
    def dirty_children_pos!
      return unless (ch = @children)
      i = 0
      len = ch.length
      while i < len
        ch[i].dirty_world_pos!
        i += 1
      end
    end

    # @api private
    def dirty_children_geom!
      return unless (ch = @children)
      i = 0
      len = ch.length
      while i < len
        ch[i].dirty_world_geom!
        i += 1
      end
    end

    # @api private
    def world_transform
      @world_transform ||= WorldTransform.new(true, @x, @y, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0.0)
    end

    # @api private
    def update_world_transform
      wt = world_transform
      wt.dirty = false
      w = width
      h = height
      if (p = @parent)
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
        lx = (p.anchor_x - p.pivot_x) * pw + @x
        ly = (p.anchor_y - p.pivot_y) * ph + @y

        slx = lx * p_sx
        sly = ly * p_sy
        wt.x = p_wpv_x + slx * p_cos - sly * p_sin
        wt.y = p_wpv_y + slx * p_sin + sly * p_cos

        pv_off_x = (@pivot_x - @anchor_x) * w
        pv_off_y = (@pivot_y - @anchor_y) * h
        if pv_off_x.abs < 0.0001 && pv_off_y.abs < 0.0001
          wt.pivot_x = wt.x
          wt.pivot_y = wt.y
        else
          spv_x = (lx + pv_off_x) * p_sx
          spv_y = (ly + pv_off_y) * p_sy
          wt.pivot_x = p_wpv_x + spv_x * p_cos - spv_y * p_sin
          wt.pivot_y = p_wpv_y + spv_x * p_sin + spv_y * p_cos
        end

        wt.scale_x = p_sx * @scale_x
        wt.scale_y = p_sy * @scale_y
        wt.angle = (p_sx * p_sy < 0.0) ? (p_wt.angle - @angle) : (p_wt.angle + @angle)
      else
        wt.pivot_x = @x + (@pivot_x - @anchor_x) * w
        wt.pivot_y = @y + (@pivot_y - @anchor_y) * h
        wt.scale_x = @scale_x
        wt.scale_y = @scale_y
        wt.angle = @angle
      end

      if wt.angle == 0.0
        wt.cos = 1.0
        wt.sin = 0.0
      else
        rad = wt.angle * (Math::PI / 180.0)
        wt.cos = Math.cos(rad)
        wt.sin = Math.sin(rad)
      end

      unless @parent
        lx = (@anchor_x - @pivot_x) * w
        ly = (@anchor_y - @pivot_y) * h
        if (lx.abs < 0.0001 && ly.abs < 0.0001) || (wt.angle == 0.0 && @scale_x == 1.0 && @scale_y == 1.0)
          wt.x = @x
          wt.y = @y
        else
          slx = lx * @scale_x
          sly = ly * @scale_y
          wt.x = wt.pivot_x + slx * wt.cos - sly * wt.sin
          wt.y = wt.pivot_y + slx * wt.sin + sly * wt.cos
        end
      end
    end

    # 親の変換をすべて合成したワールド空間での X 座標を返します。
    #
    # - 戻り値: `Float`
    def world_x
      if @parent || ((@anchor_x != @pivot_x || @anchor_y != @pivot_y) && (@angle != 0.0 || @scale_x != 1.0 || @scale_y != 1.0))
        update_world_transform if world_dirty?
        @world_transform.x
      else
        @x
      end
    end

    # 親の変換をすべて合成したワールド空間での Y 座標を返します。
    #
    # - 戻り値: `Float`
    def world_y
      if @parent || ((@anchor_x != @pivot_x || @anchor_y != @pivot_y) && (@angle != 0.0 || @scale_x != 1.0 || @scale_y != 1.0))
        update_world_transform if world_dirty?
        @world_transform.y
      else
        @y
      end
    end

    # ワールド空間でのピボット（回転・拡大中心）X 座標を返します。
    #
    # - 戻り値: `Float`
    def world_pivot_x
      if @parent
        update_world_transform if world_dirty?
        @world_transform.pivot_x
      else
        @x + (@pivot_x - @anchor_x) * width
      end
    end

    # ワールド空間でのピボット（回転・拡大中心）Y 座標を返します。
    #
    # - 戻り値: `Float`
    def world_pivot_y
      if @parent
        update_world_transform if world_dirty?
        @world_transform.pivot_y
      else
        @y + (@pivot_y - @anchor_y) * height
      end
    end

    # 親の角度を合算したワールド空間での回転角（度）を返します。
    #
    # - 戻り値: `Float`
    def world_angle
      if @parent
        update_world_transform if world_dirty?
        @world_transform.angle
      else
        @angle
      end
    end

    # 親の倍率を乗算したワールド空間での X スケール倍率を返します。
    #
    # - 戻り値: `Float`
    def world_scale_x
      if @parent
        update_world_transform if world_dirty?
        @world_transform.scale_x
      else
        @scale_x
      end
    end

    # 親の倍率を乗算したワールド空間での Y スケール倍率を返します。
    #
    # - 戻り値: `Float`
    def world_scale_y
      if @parent
        update_world_transform if world_dirty?
        @world_transform.scale_y
      else
        @scale_y
      end
    end

    # 親の Z 値を合算したワールド空間での実効 Z オーダーを返します。
    #
    # - 戻り値: `Float`
    def world_z
      @parent ? (@parent.world_z + @z) : @z
    end

    # 親の不透明度を乗算したワールド空間での実効不透明度 (`0.0..255.0`) を返します。
    #
    # - 戻り値: `Float`
    def world_alpha
      __sync_alpha_cache(@alpha) unless @cached_alpha == @alpha
      @parent ? (@parent.world_alpha * @alpha_f) : (@alpha_f * 255.0)
    end

    # 親を含めた階層全体として描画対象（非消滅かつ表示有効）かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def world_visible?
      return false if @vanished || !@visible
      @parent ? @parent.world_visible? : true
    end

    # 親の指定を継承したワールド空間でのカメラ適用有無を返します。
    #
    # - 戻り値: `Boolean`
    def world_camera?
      @parent ? (@parent.world_camera? && @camera) : @camera
    end

    # ワールド回転角の余弦値 (`cos`) を返します。
    #
    # - 戻り値: `Float`
    def world_cos
      if @parent || @children
        update_world_transform if world_dirty?
        @world_transform ? @world_transform.cos : 1.0
      else
        @angle == 0.0 ? 1.0 : Math.cos(@angle * (Math::PI / 180.0))
      end
    end

    # ワールド回転角の正弦値 (`sin`) を返します。
    #
    # - 戻り値: `Float`
    def world_sin
      if @parent || @children
        update_world_transform if world_dirty?
        @world_transform ? @world_transform.sin : 0.0
      else
        @angle == 0.0 ? 0.0 : Math.sin(@angle * (Math::PI / 180.0))
      end
    end

    # スプライトの論理幅（ピクセル単位。明示指定または `image.width`）を返します。
    #
    # - 戻り値: `Float`
    def width
      @width || (@image ? @image.width.to_f : 0.0)
    end

    # スプライトの描画幅を明示設定します（`nil` で `image.width` に戻す）。
    #
    # - `v` (`Numeric`, `nil`): 幅（ピクセル単位）
    def width=(v)
      vf = v ? v.to_f : nil
      return if @width == vf
      old_w = width
      @width = vf
      return if old_w == width

      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_size!
      dirty_children_pos! if @children
    end

    # スプライトの論理高さ（ピクセル単位。明示指定または `image.height`）を返します。
    #
    # - 戻り値: `Float`
    def height
      @height || (@image ? @image.height.to_f : 0.0)
    end

    # スプライトの描画高さを明示設定します（`nil` で `image.height` に戻す）。
    #
    # - `v` (`Numeric`, `nil`): 高さ（ピクセル単位）
    def height=(v)
      vf = v ? v.to_f : nil
      return if @height == vf
      old_h = height
      @height = vf
      return if old_h == height

      @world_transform.dirty = true if @world_transform
      @collider_shape&.dirty_size!
      dirty_children_pos! if @children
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
      ox = offset_x ? offset_x.to_f : 0.0
      oy = offset_y ? offset_y.to_f : 0.0
      at_v = at || :center

      case type
      when :circle
        rx = (radius_x || radius || (width ? width.to_f * 0.5 : 0.0)).to_f
        ry = (radius_y || radius || (height ? height.to_f * 0.5 : rx)).to_f
        @collider_shape = Collision::Circle.new(0.0, 0.0, rx, ry, offset_x: ox, offset_y: oy, at: at_v, parent: self)
      when :rect
        w = width ? width.to_f : 0.0
        h = height ? height.to_f : 0.0
        r = (radius || 0.0).to_f
        @collider_shape = Collision::Rect.new(0.0, 0.0, w, h, radius: r, offset_x: ox, offset_y: oy, at: at_v, parent: self)
      when :point
        @collider_shape = Collision::Point.new(offset_x: ox, offset_y: oy, at: at_v, parent: self)
      when :polygon
        @collider_shape = Collision::Polygon.new(vertices || [], offset_x: ox, offset_y: oy, at: at_v, parent: self)
      when :default
        @collider_shape = Collision::Rect.new(offset_x: ox, offset_y: oy, at: at_v, parent: self)
      else
        raise ArgumentError, "Unknown collider type: #{type.inspect}"
      end
      self
    end

    # 任意の `Collision::Shape` インスタンスをこのスプライトのコライダーとして直接設定します。
    #
    # - `shape` (`Collision::Shape`, `nil`): 設定するコライダー図形（`nil` で解除）
    def collider=(shape)
      return if @collider_shape.equal?(shape)
      @collider_shape.parent = nil if @collider_shape && @collider_shape.parent.equal?(self)
      @collider_shape = shape
      if shape
        shape.parent = self
        shape.dirty_geom!
      end
    end

    # 変形（位置・回転・拡大・ピボット）と同期した Collision::Shape を取得 (未設定時は nil)
    #
    # - 戻り値: `Collision::Shape`, `nil`
    def collider
      return nil unless @collider_shape
      @collider_shape.update_cache if @collider_shape.dirty?
      @collider_shape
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
      return if @vanished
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
      if recursive && (ch = @children)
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
      return false if @vanished || other.nil? || other.vanished?

      # 1. 自分自身のコライダー判定
      if self.collider && collide_self?(other)
        return true
      end

      # 2. 子スプライトのコライダー判定 (いずれかが当たれば true)
      if (ch = @children)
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
      return false if @vanished
      return true if (col = self.collider) && Collision.check(col, shape)

      if (ch = @children)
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
      return [] if @vanished || other.nil? || other.vanished?
      result = []
      collect_hit_parts(other, result)
      result
    end

    # 衝突部位の再帰的収集ヘルパー
    # @api private
    def collect_hit_parts(other, result)
      # 1. 自分自身が衝突しているか
      if self.collider && !@vanished && collide_self?(other)
        result << self
      end

      # 2. 子スプライトの収集
      if (ch = @children)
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
      return nil if @vanished || other.nil? || other.vanished?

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
        return best if @children.nil?
      end

      # 2. 子スプライトのめり込み（最深を探索）
      if (ch = @children)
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
      return [] if @vanished || other.nil? || other.vanished?
      result = []
      collect_penetrations(other, result)
      result
    end

    # @api private
    def collect_penetrations(other, result)
      return if @vanished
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

      if (ch = @children)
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
      return nil if @vanished
      best = nil
      if (col_b = self.collider)
        hit = Collision.penetration(shape, col_b)
        if hit
          hit.part_a = owner_a
          hit.part_b = self
          best = hit
        end
        return best if @children.nil?
      end

      if (ch = @children)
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
      return if @vanished
      if (col_b = self.collider)
        hit = Collision.penetration(shape, col_b)
        if hit
          hit.part_a = owner_a
          hit.part_b = self
          result << hit
        end
      end

      if (ch = @children)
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
      return nil if @vanished || other.nil?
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
          if target_root && @parent
            r = root
            r.x += hit.push_x
            r.y += hit.push_y
          elsif (p = @parent)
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
      !@image.nil?
    end

    # 描画 (Window.draw へ委譲。子スプライトが存在する場合は親の視覚属性を伝搬しつつ再帰的に描画)
    def draw
      return if @vanished || !@visible

      if @parent.nil? && @children.nil?
        draw_self if __drawable?
        return
      end

      if @parent.nil?
        p_cr = 1.0
        p_cg = 1.0
        p_cb = 1.0
        p_ca = 1.0
        p_z = 0.0
        p_cam = true
        p_blend_id = -1
        p_shader = nil
        p_uniforms = nil
      elsif Sprite.__inh_depth > 0 && Sprite.__inh_parent.equal?(@parent)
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

        @parent.__populate_inherited_from_ancestors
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

      __sync_color_cache(@color) unless @cached_color.equal?(@color)
      __sync_alpha_cache(@alpha) unless @cached_alpha == @alpha
      __sync_blend_cache(@blend) unless @cached_blend.equal?(@blend)

      eff_cr = p_cr * @cr
      eff_cg = p_cg * @cg
      eff_cb = p_cb * @cb
      eff_ca = p_ca * (@ca * @alpha_f)
      eff_z = p_z + @z
      eff_cam = p_cam && @camera
      eff_blend_id = (@blend_id >= 0) ? @blend_id : p_blend_id
      eff_shader = @shader ? @shader : p_shader
      eff_uniforms = @shader ? @uniforms : p_uniforms

      __draw_self_with(eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms) if __drawable?

      if @children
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
      if @parent
        @parent.__populate_inherited_from_ancestors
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

      __sync_color_cache(@color) unless @cached_color.equal?(@color)
      __sync_alpha_cache(@alpha) unless @cached_alpha == @alpha
      __sync_blend_cache(@blend) unless @cached_blend.equal?(@blend)

      eff_cr = p_cr * @cr
      eff_cg = p_cg * @cg
      eff_cb = p_cb * @cb
      eff_ca = p_ca * (@ca * @alpha_f)
      eff_z = p_z + @z
      eff_cam = p_cam && @camera
      eff_blend_id = (@blend_id >= 0) ? @blend_id : p_blend_id
      eff_shader = @shader ? @shader : p_shader
      eff_uniforms = @shader ? @uniforms : p_uniforms

      Sprite.__set_inh(Sprite.__inh_depth, self, eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)
    end

    # @api private
    def draw_children
      ch = @children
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
      __sync_color_cache(@color) unless @cached_color.equal?(@color)
      __sync_alpha_cache(@alpha) unless @cached_alpha == @alpha
      __sync_blend_cache(@blend) unless @cached_blend.equal?(@blend)
      __draw_self_with(@cr, @cg, @cb, @ca * @alpha_f, @z, @camera, @blend_id, @shader, @uniforms)
    end

    # @api private
    def __draw_self_with(eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)
      if @parent
        dx = world_pivot_x
        dy = world_pivot_y
        wsx = world_scale_x
        wsy = world_scale_y
        w_ang = world_angle
        anc_x = @pivot_x
        anc_y = @pivot_y
      else
        dx = @x
        dy = @y
        wsx = @scale_x
        wsy = @scale_y
        w_ang = @angle
        anc_x = @anchor_x
        anc_y = @anchor_y
      end

      anim_ox = animation_offset_x
      anim_oy = animation_offset_y
      draw_w = (@width || @image.width).to_f
      draw_h = (@height || @image.height).to_f

      if @image.is_a?(Mesh)
        mesh_blend = (eff_blend_id >= 0) ? eff_blend_id : nil
        Window.__draw_mesh_fast(
          dx, dy, @image, draw_w, draw_h,
          anc_x, anc_y, @pivot_x, @pivot_y,
          wsx, wsy, w_ang,
          eff_cr, eff_cg, eff_cb, eff_ca,
          mesh_blend, eff_shader, eff_uniforms,
          eff_cam, eff_z, anim_ox, anim_oy
        )
      else
        final_blend_id = (eff_blend_id >= 0) ? eff_blend_id : Zenoo::BlendMode::ALPHA
        Window.__draw_sprite_fast(
          dx, dy, draw_w, draw_h,
          anc_x, anc_y, @pivot_x, @pivot_y,
          wsx, wsy, w_ang,
          eff_cr, eff_cg, eff_cb, eff_ca,
          final_blend_id, @image, eff_shader || Window.default_sprite_shader, eff_uniforms,
          eff_cam, eff_z, false, nil,
          anim_ox, anim_oy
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
