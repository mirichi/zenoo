# frozen_string_literal: true

module Zenoo
  # 2D 幾何形状の衝突判定およびめり込み量（MTV）算出モジュール
  module Collision
    # 形状種別定数 (高速整数ディスパッチ用)
    TYPE_POINT   = 0
    TYPE_CIRCLE  = 1
    TYPE_RECT    = 2
    TYPE_POLYGON = 3

    # ====================================================
    # 衝突めり込み・押し出し結果 (MTV: Minimum Translation Vector)
    # ====================================================
    # 2形状間のめり込み量・法線ベクトル・押し戻し移動量・接触点を保持する結果オブジェクト
    class Hit
      def depth; @depth; end                 # めり込み深さ（ピクセル）
      def depth=(v); @depth = v; end         # めり込み深さを設定します
      def normal_x; @normal_x; end           # 物体 A を押し戻す単位法線の X 成分
      def normal_x=(v); @normal_x = v; end   # 物体 A を押し戻す単位法線の X 成分を設定します
      def normal_y; @normal_y; end           # 物体 A を押し戻す単位法線の Y 成分
      def normal_y=(v); @normal_y = v; end   # 物体 A を押し戻す単位法線の Y 成分を設定します
      def push_x; @push_x; end               # 物体 A を押し戻す X 移動量 (`normal_x * depth`)
      def push_x=(v); @push_x = v; end       # 物体 A を押し戻す X 移動量を設定します
      def push_y; @push_y; end               # 物体 A を押し戻す Y 移動量 (`normal_y * depth`)
      def push_y=(v); @push_y = v; end       # 物体 A を押し戻す Y 移動量を設定します
      def contact_x; @contact_x; end         # 推定接触点のワールド X 座標
      def contact_x=(v); @contact_x = v; end # 推定接触点のワールド X 座標を設定します
      def contact_y; @contact_y; end         # 推定接触点のワールド Y 座標
      def contact_y=(v); @contact_y = v; end # 推定接触点のワールド Y 座標を設定します
      def part_a; @part_a; end               # 衝突した物体 A 側の部位 (`Sprite | nil`)
      def part_a=(v); @part_a = v; end       # 衝突した物体 A 側の部位を設定します
      def part_b; @part_b; end               # 衝突した物体 B 側の部位 (`Sprite | Object | nil`)
      def part_b=(v); @part_b = v; end       # 衝突した物体 B 側の部位を設定します

      # 衝突めり込み結果（Hit）を生成
      #
      # - `depth` (`Float`): めり込み深さ（ピクセル）
      # - `normal_x` (`Float`): 物体 A を押し戻す単位法線 X 成分
      # - `normal_y` (`Float`): 物体 A を押し戻す単位法線 Y 成分
      # - `push_x` (`Float`): 物体 A を押し戻す X 移動量（`normal_x * depth`）
      # - `push_y` (`Float`): 物体 A を押し戻す Y 移動量（`normal_y * depth`）
      # - `contact_x` (`Float`): 推定接触点のワールド X 座標
      # - `contact_y` (`Float`): 推定接触点のワールド Y 座標
      # - `part_a` (`Sprite`, `nil`): 衝突した物体 A 側の部位
      # - `part_b` (`Sprite`, `Object`, `nil`): 衝突した物体 B 側の部位
      def initialize(depth = 0.0, normal_x = 0.0, normal_y = 0.0, push_x = 0.0, push_y = 0.0, contact_x = 0.0, contact_y = 0.0, part_a = nil, part_b = nil)
        @depth = depth.to_f
        @normal_x = normal_x.to_f
        @normal_y = normal_y.to_f
        @push_x = push_x.to_f
        @push_y = push_y.to_f
        @contact_x = contact_x.to_f
        @contact_y = contact_y.to_f
        @part_a = part_a
        @part_b = part_b
      end

      # b を押し戻す移動量 (-push_x, -push_y)
      #
      # 物体 B 側を押し戻す X 移動量を返す
      #
      # - 戻り値: `Float`
      def push_b_x; -@push_x; end

      # 物体 B 側を押し戻す Y 移動量を返す
      #
      # - 戻り値: `Float`
      def push_b_y; -@push_y; end

      # 向き反転 (a と b を入れ替えた結果)
      #
      # 法線・押し戻しベクトルを反転した新しい `Hit` を返す
      #
      # - 戻り値: `Zenoo::Collision::Hit`
      def flipped
        Hit.new(@depth, -@normal_x, -@normal_y, -@push_x, -@push_y, @contact_x, @contact_y, @part_b, @part_a)
      end

      def inspect
        "#<Zenoo::Collision::Hit depth=#{@depth.round(3)} normal=[#{@normal_x.round(3)}, #{@normal_y.round(3)}] contact=[#{@contact_x.round(2)}, #{@contact_y.round(2)}] push=[#{@push_x.round(3)}, #{@push_y.round(3)}]>"
      end
    end

    # ====================================================
    # 幾何形状定義 (凸形状)
    # 幾何クラスは Point, Circle (楕円を包含), Rect (カプセルを包含), Polygon の 4 つ。
    # すべての形状が回転 (angle) および 不等スケール (scale_x, scale_y) に完全対応。
    # サポート定理 P' = M * S(M^T * D) + T により厳密判定。
    # ====================================================

    # 幾何アライメント定義定数
    ALIGN_MAP = {
      top_left:      [0.0, 0.0],
      top_center:    [0.5, 0.0],
      top_right:     [1.0, 0.0],
      center_left:   [0.0, 0.5],
      center:        [0.5, 0.5],
      center_right:  [1.0, 0.5],
      bottom_left:   [0.0, 1.0],
      bottom_center: [0.5, 1.0],
      bottom_right:  [1.0, 1.0]
    }.freeze

    # アンカー解釈共通ヘルパー
    # @api private
    def self.parse_anchor(val)
      return [0.0, 0.0] if val.nil?
      if val.is_a?(Array)
        raise ArgumentError, "anchor array must not be empty" if val.empty?
        return [val[0].to_f, (val[1] || val[0]).to_f]
      end
      res = ALIGN_MAP[val]
      raise ArgumentError, "Unknown anchor: #{val.inspect}" unless res
      res
    end

    # ピボット解釈共通ヘルパー
    # @api private
    def self.parse_pivot(val)
      return [0.5, 0.5] if val.nil?
      if val.is_a?(Array)
        raise ArgumentError, "pivot array must not be empty" if val.empty?
        return [val[0].to_f, (val[1] || val[0]).to_f]
      end
      res = ALIGN_MAP[val]
      raise ArgumentError, "Unknown pivot: #{val.inspect}" unless res
      res
    end

    # 幾何形状の基底クラス (ポリモーフィック静的型解決用共通インターフェース)
    class Shape
      DEFAULT_DEBUG_COLOR        = [0, 255, 180, 40].freeze
      DEFAULT_DEBUG_BORDER_COLOR = [0, 255, 180, 220].freeze

      def anchor_x; @anchor_x; end # 単体配置時の正規化 X 基準 (`0.0..1.0`)
      def anchor_y; @anchor_y; end # 単体配置時の正規化 Y 基準 (`0.0..1.0`)
      def pivot_x; @pivot_x; end   # 回転・拡大縮小の正規化 X 支点 (`0.0..1.0`)
      def pivot_y; @pivot_y; end   # 回転・拡大縮小の正規化 Y 支点 (`0.0..1.0`)
      def offset_x; @offset_x; end # ローカル X オフセット（ピクセル）
      def offset_y; @offset_y; end # ローカル Y オフセット（ピクセル）
      def at_x; @at_x; end         # 親 `Sprite` 上の配置先正規化 X 座標 (`0.0..1.0`)
      def at_y; @at_y; end         # 親 `Sprite` 上の配置先正規化 Y 座標 (`0.0..1.0`)
      def parent; @parent; end     # 追従先の親オブジェクト (`Sprite | nil`)

      # 親オブジェクト（主に `Sprite`）を設定する
      #
      # - `p` (`Sprite`, `nil`): 追従先の親オブジェクト
      # - 戻り値: `Object`
      def parent=(p)
        return if @parent.equal?(p)
        @parent = p
        dirty_geom!
      end

      # anchor: 単体 Shape で自分のどの点を (x, y) に置くか (Sprite#anchor と同義)
      # at:     親 Sprite に付けた場合、親のどの点にコライダーの中心を置くか (:center, :bottom_center, :pivot 等)
      #
      # 衝突形状の基底プロパティを初期化する
      #
      # - `x` (`Float`): 配置 X 座標
      # - `y` (`Float`): 配置 Y 座標
      # - `angle` (`Float`): 回転角度（度数法）
      # - `scale_x` (`Float`): X 方向倍率
      # - `scale_y` (`Float`): Y 方向倍率
      # - `offset_x` (`Float`): 親からのローカル X オフセット
      # - `offset_y` (`Float`): 親からのローカル Y オフセット
      # - `anchor` (`Symbol`, `Array<Float>`): 単体配置時に座標 `(x, y)` へ合わせる自身の基準点
      # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
      # - `at` (`Symbol`, `Array<Float>`): 親 Sprite 上でコライダー中心を配置する基準点（`:pivot` 等）
      # - `parent` (`Sprite`, `nil`): 追従先の親オブジェクト
      def initialize(x = 0.0, y = 0.0, angle: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :center, pivot: :center, at: :center, parent: nil)
        @parent = parent
        @x = x.to_f
        @y = y.to_f
        @angle = angle.to_f
        @scale_x = scale_x.to_f
        @scale_y = scale_y.to_f
        @offset_x = offset_x.to_f
        @offset_y = offset_y.to_f
        @_support = [0.0, 0.0]

        @anchor_x = 0.5
        @anchor_y = 0.5
        @pivot_x = 0.5
        @pivot_y = 0.5
        @at_pivot = false
        @at_x = 0.5
        @at_y = 0.5

        self.anchor = anchor || :center
        self.pivot = pivot
        self.at = at || :center
        dirty_pos!
        dirty_geom!
      end

      # @api private
      def is_rounded; false; end
      # @api private
      def is_aabb; false; end
      # @api private
      def is_uniform; false; end
      # @api private
      def vanished?; false; end
      # 自身のコライダー図形 (`self`) を返します（キャッシュが古ければ更新）。
      #
      # - 戻り値: `Zenoo::Collision::Shape`
      # @api private
      def collider
        update_cache if dirty?
        self
      end
      # @api private
      def half_w; 0.0; end
      # @api private
      def half_h; 0.0; end
      # @api private
      def core_half_w; 0.0; end
      # @api private
      def core_half_h; 0.0; end
      # @api private
      def radius; 0.0; end
      # @api private
      def cos; 1.0; end
      # @api private
      def sin; 0.0; end
      # @api private
      def bounding_radius; 0.0; end
      # @api private
      def dirty?; false; end
      # @api private
      def update_cache; end

      # @api private
      def dirty_pos!; @dirty_pos = true; end
      # @api private
      def dirty_geom!; @dirty_geom = true; @dirty_pos = true; end
      # @api private
      def dirty_angle!; dirty_geom!; end
      # @api private
      def dirty_size!; dirty_geom!; end

      # 現在の X 座標を返す（親がある場合は親の `world_x`）
      #
      # - 戻り値: `Float`
      def x
        @parent ? @parent.world_x : @x
      end

      # X 座標を設定する
      #
      # - `v` (`Float`): 新しい X 座標
      def x=(v)
        vf = v.to_f
        return if @x == vf
        @x = vf
        dirty_pos!
      end

      # 現在の Y 座標を返す（親がある場合は親の `world_y`）
      #
      # - 戻り値: `Float`
      def y
        @parent ? @parent.world_y : @y
      end

      # Y 座標を設定する
      #
      # - `v` (`Float`): 新しい Y 座標
      def y=(v)
        vf = v.to_f
        return if @y == vf
        @y = vf
        dirty_pos!
      end

      # 現在の回転角度（度数法）を返す（親がある場合は親の `world_angle`）
      #
      # - 戻り値: `Float`
      def angle
        @parent ? @parent.world_angle : @angle
      end

      # 回転角度（度数法）を設定する
      #
      # - `v` (`Float`): 回転角度（度）
      def angle=(v)
        vf = v.to_f
        return if @angle == vf
        @angle = vf
        dirty_angle!
      end

      # 現在の X 方向スケールを返す（親がある場合は親の `world_scale_x`）
      #
      # - 戻り値: `Float`
      def scale_x
        @parent ? @parent.world_scale_x : @scale_x
      end

      # X 方向スケールを設定する
      #
      # - `v` (`Float`): X 方向倍率
      def scale_x=(v)
        vf = v.to_f
        return if @scale_x == vf
        @scale_x = vf
        dirty_geom!
      end

      # 現在の Y 方向スケールを返す（親がある場合は親の `world_scale_y`）
      #
      # - 戻り値: `Float`
      def scale_y
        @parent ? @parent.world_scale_y : @scale_y
      end

      # Y 方向スケールを設定する
      #
      # - `v` (`Float`): Y 方向倍率
      def scale_y=(v)
        vf = v.to_f
        return if @scale_y == vf
        @scale_y = vf
        dirty_geom!
      end

      # X / Y 方向のスケールを同じ値で一括設定する
      #
      # - `v` (`Float`): 縦横共通の倍率
      def scale=(v)
        vf = v.to_f
        return if @scale_x == vf && @scale_y == vf
        @scale_x = vf
        @scale_y = vf
        dirty_geom!
      end

      def world_x; x; end
      def world_y; y; end
      def world_angle; angle; end
      def world_scale_x; scale_x; end
      def world_scale_y; scale_y; end
      def world_pivot_x; @parent ? @parent.world_pivot_x : @x; end
      def world_pivot_y; @parent ? @parent.world_pivot_y : @y; end

      # 親 Sprite が存在する場合のワールド重心座標を1パスで算出
      # コライダー中心の配置先 (at: :center, :bottom_center, :pivot 等) を反映
      # @api private
      def compute_parent_center(offset_x, offset_y, cos_v, sin_v, sx, sy)
        p = @parent
        pw = p.width
        ph = p.height
        pv_x = p.pivot_x
        pv_y = p.pivot_y

        wpv_x = p.world_pivot_x
        wpv_y = p.world_pivot_y

        at_x = @at_pivot ? pv_x : @at_x
        at_y = @at_pivot ? pv_y : @at_y

        rel_cx = (at_x - pv_x) * pw + offset_x
        rel_cy = (at_y - pv_y) * ph + offset_y

        if rel_cx.abs < 0.0001 && rel_cy.abs < 0.0001
          [wpv_x, wpv_y]
        else
          s_rel_cx = rel_cx * sx
          s_rel_cy = rel_cy * sy
          rot_cx = s_rel_cx * cos_v - s_rel_cy * sin_v
          rot_cy = s_rel_cx * sin_v + s_rel_cy * cos_v
          [wpv_x + rot_cx, wpv_y + rot_cy]
        end
      end

      # ワールド重心の X 座標を返す
      #
      # - 戻り値: `Float`
      def center_x
        update_cache if dirty?
        @center_x
      end

      # ワールド重心の Y 座標を返す
      #
      # - 戻り値: `Float`
      def center_y
        update_cache if dirty?
        @center_y
      end

      # アンカー (取得)
      #
      # 単体形状の配置アンカーを返す
      #
      # - 戻り値: `Symbol` | `Array<Float>`
      def anchor
        if (@anchor_x - 0.0).abs < 0.0001 && (@anchor_y - 0.0).abs < 0.0001
          :top_left
        elsif (@anchor_x - 0.5).abs < 0.0001 && (@anchor_y - 0.5).abs < 0.0001
          :center
        elsif (@anchor_x - 0.5).abs < 0.0001 && (@anchor_y - 1.0).abs < 0.0001
          :bottom_center
        else
          [@anchor_x, @anchor_y]
        end
      end

      # 単体形状の配置アンカーを設定する
      #
      # - `val` (`Symbol`, `Array<Float>`): `:top_left`, `:center`, `:bottom_center` 等のシンボルまたは `[ax, ay]`
      def anchor=(val)
        ax, ay = Collision.parse_anchor(val)
        return if @anchor_x == ax && @anchor_y == ay
        @anchor_x = ax
        @anchor_y = ay
        dirty_pos!
      end

      # 親 Sprite 上のコライダー中心配置先 (取得)
      #
      # - 戻り値: `Symbol` | `Array<Float>`
      def at
        return :pivot if @at_pivot
        if (@at_x - 0.5).abs < 0.0001 && (@at_y - 0.5).abs < 0.0001
          :center
        elsif (@at_x - 0.5).abs < 0.0001 && (@at_y - 1.0).abs < 0.0001
          :bottom_center
        elsif (@at_x - 0.0).abs < 0.0001 && (@at_y - 0.0).abs < 0.0001
          :top_left
        else
          [@at_x, @at_y]
        end
      end

      # 親 Sprite 上のコライダー中心配置先 (設定: :pivot は親のピボットに追従)
      #
      # - `val` (`Symbol`, `Array<Float>`): `:center`, `:bottom_center`, `:pivot` 等のシンボルまたは `[ax, ay]`
      def at=(val)
        if val == :pivot
          return if @at_pivot
          @at_pivot = true
          dirty_geom!
          return
        end
        ax, ay = Collision.parse_pivot(val)
        return if !@at_pivot && @at_x == ax && @at_y == ay
        @at_pivot = false
        @at_x = ax
        @at_y = ay
        dirty_geom!
      end

      # 親 Sprite 上のコライダー中心配置先 X 比率を設定する
      #
      # - `val` (`Float`): 親幅に対する横方向位置（`0.0`〜`1.0`）
      def at_x=(val)
        vf = val.to_f
        return if !@at_pivot && @at_x == vf
        @at_pivot = false
        @at_x = vf
        dirty_geom!
      end

      # 親 Sprite 上のコライダー中心配置先 Y 比率を設定する
      #
      # - `val` (`Float`): 親高さに対する縦方向位置（`0.0`〜`1.0`）
      def at_y=(val)
        vf = val.to_f
        return if !@at_pivot && @at_y == vf
        @at_pivot = false
        @at_y = vf
        dirty_geom!
      end

      # ピボット (取得)
      #
      # 回転・拡大縮小の支点ピボットを返す
      #
      # - 戻り値: `Symbol` | `Array<Float>`
      def pivot
        if (@pivot_x - 0.5).abs < 0.0001 && (@pivot_y - 0.5).abs < 0.0001
          :center
        elsif (@pivot_x - 0.0).abs < 0.0001 && (@pivot_y - 0.0).abs < 0.0001
          :top_left
        else
          [@pivot_x, @pivot_y]
        end
      end

      # 回転・拡大縮小の支点ピボットを設定する
      #
      # - `val` (`Symbol`, `Array<Float>`): `:center`, `:top_left` 等のシンボルまたは `[px, py]`
      def pivot=(val)
        px, py = Collision.parse_pivot(val)
        return if @pivot_x == px && @pivot_y == py
        @pivot_x = px
        @pivot_y = py
        dirty_geom!
      end

      # 親からの X オフセットを設定する
      #
      # - `val` (`Float`): ローカル X オフセット（ピクセル）
      def offset_x=(val)
        vf = val.to_f
        return if @offset_x == vf
        @offset_x = vf
        dirty_geom!
      end

      # 親からの Y オフセットを設定する
      #
      # - `val` (`Float`): ローカル Y オフセット（ピクセル）
      def offset_y=(val)
        vf = val.to_f
        return if @offset_y == vf
        @offset_y = vf
        dirty_geom!
      end

      # 重心 (設定: アンカー位置に関わらず重心が指定座標になるよう平行移動、親付き時はオフセットを逆算更新)
      #
      # - `val` (`Float`): 目標ワールド重心 X 座標
      def center_x=(val)
        shift_center_by(val.to_f - center_x, 0.0)
      end

      # 重心の Y 座標を指定位置に合わせるよう平行移動する
      #
      # - `val` (`Float`): 目標ワールド重心 Y 座標
      def center_y=(val)
        shift_center_by(0.0, val.to_f - center_y)
      end

      # 重心座標 `(cx, cy)` を直接設定する
      #
      # - `cx` (`Float`): 目標ワールド重心 X 座標
      # - `cy` (`Float`): 目標ワールド重心 Y 座標
      def set_center(cx, cy)
        shift_center_by(cx.to_f - center_x, cy.to_f - center_y)
      end

      # @api private
      def shift_center_by(dx, dy)
        return if dx == 0.0 && dy == 0.0
        if @parent
          update_cache if dirty?
          cur_sx = scale_x
          cur_sy = scale_y
          c = cos
          s = sin
          rx = dx * c + dy * s
          ry = -dx * s + dy * c
          @offset_x += (cur_sx.abs > 0.0001 ? rx / cur_sx : rx)
          @offset_y += (cur_sy.abs > 0.0001 ? ry / cur_sy : ry)
          dirty_pos!
        else
          @x += dx
          @y += dy
          dirty_pos!
        end
      end

      # コライダー形状をデバッグ可視化描画します（サブクラスで実装）。
      #
      # - `color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 塗りつぶし色
      # - `border_color:` (`Symbol`, `Array`, `Integer`, `Color`, `nil`): 枠線色
      # - `border_width:` (`Numeric`): 枠線幅（ピクセル）
      # - `camera:` (`Boolean`): カメラ適用の有無
      # - `z:` (`Numeric`): 描画深度 Z
      def draw_debug(color: DEFAULT_DEBUG_COLOR, border_color: DEFAULT_DEBUG_BORDER_COLOR, border_width: 1.5, camera: true, z: 0.0)
        nil
      end

      # 対象と衝突しているか判定します。
      # 独自オブジェクトを渡す場合は `vanished?` と `collider`（`Collision::Shape | nil`）を実装してください。
      #
      # - `other` (`Zenoo::Collision::Shape`, `Sprite`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
      # - 戻り値: `Boolean`
      def collide?(other)
        return false if other.nil? || other.vanished?
        if other.is_a?(Sprite)
          other.collide_any_shape?(self)
        else
          col_b = other.collider
          col_b ? Collision.check(self, col_b) : false
        end
      end

      # 対象とのめり込み量・押し出しベクトル (`Hit`) を計算します（`self` を `other` から押し出す向き）。
      # 独自オブジェクトを渡す場合は `vanished?` と `collider`（`Collision::Shape | nil`）を実装してください。
      #
      # - `other` (`Zenoo::Collision::Shape`, `Sprite`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
      # - 戻り値: `Zenoo::Collision::Hit` | `nil`
      def penetration(other)
        return nil if other.nil? || other.vanished?
        if other.is_a?(Sprite)
          other.penetration_against_shape(self)
        else
          col_b = other.collider
          col_b ? Collision.penetration(self, col_b) : nil
        end
      end

      private

      def draw_debug_polygon(verts, color, border_color, border_width, camera, z)
        len = verts ? verts.length : 0
        return if len < 3

        if color
          p0 = verts[0]
          i = 1
          while i < len - 1
            p1 = verts[i]
            p2 = verts[i + 1]
            Window.draw_triangle(
              p0[0], p0[1], p1[0], p1[1], p2[0], p2[1],
              color: color, camera: camera, z: z
            )
            i += 1
          end
        end

        bw = border_width.to_f
        if border_color && bw > 0.0
          i = 0
          while i < len
            a = verts[i]
            b = verts[(i + 1) % len]
            Window.draw_line(
              a[0], a[1], b[0], b[1],
              color: border_color, width: bw, cap: :round, camera: camera, z: z
            )
            i += 1
          end
        end
      end
    end

    # 円 / 楕円 (楕円は不等半径・不等スケールの Circle として包含)
    class Circle < Shape
      def bounding_radius; @bounding_radius; end   # @api private 広域判定用の外接円半径（ピクセル）
      def is_true_circle; @is_true_circle; end     # @api private スケール適用後に真円とみなせるかどうか (`Boolean`)
      def effective_radius; @effective_radius; end # @api private 真円時の有効半径（`is_true_circle` 時のみ有効）

      # 円または楕円形状を生成する
      #
      # - `x` (`Float`): 配置 X 座標
      # - `y` (`Float`): 配置 Y 座標
      # - `radius_x` (`Float`): X 半径（真円の場合は共通半径）
      # - `radius_y` (`Float`): Y 半径（省略時は `radius_x` と同じ）
      # - `angle` (`Float`): 回転角度（度数法）
      # - `scale_x` (`Float`): X 方向倍率
      # - `scale_y` (`Float`): Y 方向倍率
      # - `offset_x` (`Float`): ローカル X オフセット
      # - `offset_y` (`Float`): ローカル Y オフセット
      # - `anchor` (`Symbol`, `Array<Float>`): 単体配置時の基準点
      # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
      # - `at` (`Symbol`, `Array<Float>`): 親 Sprite 上の配置先
      # - `parent` (`Sprite`, `nil`): 親オブジェクト
      def initialize(x = 0.0, y = 0.0, radius_x = 0.0, radius_y = radius_x, angle: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :center, pivot: :center, at: :center, parent: nil)
        super(x, y, angle: angle, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
        @radius_x = radius_x.to_f
        @radius_y = (radius_y || radius_x).to_f
        @rotation_invariant = false
        update_cache
      end

      # @api private
      def shape_type; TYPE_CIRCLE; end

      # X 半径を取得する（親があり X・Y ともに `0` の場合は親短辺の半分、X のみ `0` の場合は親幅の半分）
      #
      # - 戻り値: `Float`
      def radius_x
        if @parent && @radius_x == 0.0
          @radius_y == 0.0 ? [@parent.width, @parent.height].min * 0.5 : @parent.width * 0.5
        else
          @radius_x
        end
      end

      # Y 半径を取得する（親があり X・Y ともに `0` の場合は親短辺の半分、Y のみ `0` の場合は親高さの半分）
      #
      # - 戻り値: `Float`
      def radius_y
        if @parent && @radius_y == 0.0
          @radius_x == 0.0 ? [@parent.width, @parent.height].min * 0.5 : @parent.height * 0.5
        else
          @radius_y
        end
      end

      # X 半径を取得する
      #
      # - 戻り値: `Float`
      def radius; radius_x; end

      # X / Y 半径を同じ値で一括設定する
      #
      # - `val` (`Float`): 新しい半径
      def radius=(val)
        vf = val.to_f
        return if @radius_x == vf && @radius_y == vf
        @radius_x = vf
        @radius_y = vf
        dirty_geom!
      end

      # X 半径を設定する
      #
      # - `val` (`Float`): X 方向半径
      def radius_x=(val)
        vf = val.to_f
        return if @radius_x == vf
        @radius_x = vf
        dirty_geom!
      end

      # Y 半径を設定する
      #
      # - `val` (`Float`): Y 方向半径
      def radius_y=(val)
        vf = val.to_f
        return if @radius_y == vf
        @radius_y = vf
        dirty_geom!
      end

      # @api private
      def dirty_pos!; @dirty_pos = true; end
      # @api private
      def dirty_geom!; @dirty_geom = true; @dirty_pos = true; end
      # @api private
      def dirty_angle!
        return if @rotation_invariant
        dirty_geom!
      end

      # @api private
      def dirty?
        @dirty_pos || @dirty_geom
      end

      # @api private
      def update_cache
        cur_sx = scale_x
        cur_sy = scale_y
        cur_ang = angle

        if @dirty_geom
          @dirty_geom = false
          cur_rx = radius_x
          cur_ry = radius_y
          w = cur_rx * 2.0
          h = cur_ry * 2.0

          sx = cur_sx.abs
          sy = cur_sy.abs
          eff_rx = cur_rx * sx
          eff_ry = cur_ry * sy

          # 真円判定: 実効半径が等しい場合 (回転不変のため三角関数・行列計算をスキップ)
          if (eff_rx - eff_ry).abs < 0.0001
            @is_true_circle = true
            @effective_radius = eff_rx
            @bounding_radius = eff_rx
          else
            @is_true_circle = false
            @bounding_radius = eff_rx > eff_ry ? eff_rx : eff_ry
            @rx2 = cur_rx * cur_rx
            @ry2 = cur_ry * cur_ry
          end

          # 回転不変判定: 真円かつ中心が親/自身の回転ピボット上にある場合
          if @parent
            pw = @parent.width
            ph = @parent.height
            at_x = @at_pivot ? @parent.pivot_x : @at_x
            at_y = @at_pivot ? @parent.pivot_y : @at_y
            rel_cx = (at_x - @parent.pivot_x) * pw + @offset_x + @parent.animation_offset_x
            rel_cy = (at_y - @parent.pivot_y) * ph + @offset_y + @parent.animation_offset_y
          else
            rel_cx = (0.5 - @pivot_x) * w + @offset_x
            rel_cy = (0.5 - @pivot_y) * h + @offset_y
          end
          center_on_pivot = (rel_cx.abs < 0.0001 && rel_cy.abs < 0.0001)
          @rotation_invariant = (@is_true_circle && center_on_pivot)

          if @rotation_invariant
            @cos = 1.0
            @sin = 0.0
          else
            rad = cur_ang * (Math::PI / 180.0)
            @cos = Math.cos(rad)
            @sin = Math.sin(rad)
            unless @is_true_circle
              @m00 = @cos * cur_sx
              @m01 = -@sin * cur_sy
              @m10 = @sin * cur_sx
              @m11 = @cos * cur_sy
            end
          end
          @dirty_pos = true
        end

        if @dirty_pos
          @dirty_pos = false
          @_dirty_world_verts = true
          if @parent
            cx, cy = compute_parent_center(@offset_x, @offset_y, @cos, @sin, cur_sx, cur_sy)
            @center_x = cx
            @center_y = cy
          else
            cur_rx = radius_x
            cur_ry = radius_y
            w = cur_rx * 2.0
            h = cur_ry * 2.0
            tl_x = @x - @anchor_x * w
            tl_y = @y - @anchor_y * h
            wpv_x = tl_x + @pivot_x * w
            wpv_y = tl_y + @pivot_y * h

            rel_cx = (0.5 - @pivot_x) * w + @offset_x
            rel_cy = (0.5 - @pivot_y) * h + @offset_y

            if rel_cx.abs < 0.0001 && rel_cy.abs < 0.0001
              @center_x = wpv_x
              @center_y = wpv_y
            else
              s_rel_cx = rel_cx * cur_sx
              s_rel_cy = rel_cy * cur_sy
              rot_cx = s_rel_cx * @cos - s_rel_cy * @sin
              rot_cy = s_rel_cx * @sin + s_rel_cy * @cos
              @center_x = wpv_x + rot_cx
              @center_y = wpv_y + rot_cy
            end
          end
        end
      end

      # 円・楕円の閉形式サポート写像: M * S(M^T * D) + T
      # @api private
      def support(dx, dy)
        # 真円なら回転・歪み逆変換不要で直接正規化
        if @is_true_circle
          len_sq = dx * dx + dy * dy
          if len_sq > 0.000001
            inv_len = @effective_radius / Math.sqrt(len_sq)
            @_support[0] = @center_x + dx * inv_len
            @_support[1] = @center_y + dy * inv_len
          else
            @_support[0] = @center_x
            @_support[1] = @center_y
          end
          return @_support
        end

        ldx = @m00 * dx + @m10 * dy
        ldy = @m01 * dx + @m11 * dy

        k_sq = @rx2 * ldx * ldx + @ry2 * ldy * ldy
        if k_sq > 0.000001
          inv_k = 1.0 / Math.sqrt(k_sq)
          lpx = @rx2 * ldx * inv_k
          lpy = @ry2 * ldy * inv_k
        else
          lpx = 0.0
          lpy = 0.0
        end

        @_support[0] = @center_x + (@m00 * lpx + @m01 * lpy)
        @_support[1] = @center_y + (@m10 * lpx + @m11 * lpy)
        @_support
      end

      # 円 / 楕円コライダーをデバッグ描画します。
      def draw_debug(color: DEFAULT_DEBUG_COLOR, border_color: DEFAULT_DEBUG_BORDER_COLOR, border_width: 1.5, camera: true, z: 0.0)
        update_cache if dirty?
        rx = @is_true_circle ? @effective_radius : (radius_x * scale_x.abs)
        ry = @is_true_circle ? @effective_radius : (radius_y * scale_y.abs)
        Window.draw_circle(
          @center_x, @center_y, rx, ry,
          angle: angle,
          color: color,
          border_color: border_color,
          border_width: border_width,
          camera: camera,
          z: z
        )
      end
    end

    # 点
    class Point < Shape
      # 点形状を生成する
      #
      # - `x` (`Float`): 配置 X 座標
      # - `y` (`Float`): 配置 Y 座標
      # - `angle` (`Float`): 回転角度（度数法）
      # - `scale_x` (`Float`): X 方向倍率
      # - `scale_y` (`Float`): Y 方向倍率
      # - `offset_x` (`Float`): ローカル X オフセット
      # - `offset_y` (`Float`): ローカル Y オフセット
      # - `anchor` (`Symbol`, `Array<Float>`): 単体配置時の基準点
      # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
      # - `at` (`Symbol`, `Array<Float>`): 親 Sprite 上の配置先
      # - `parent` (`Sprite`, `nil`): 親オブジェクト
      def initialize(x = 0.0, y = 0.0, angle: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :top_left, pivot: :center, at: :center, parent: nil)
        super(x, y, angle: angle, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
        @rotation_invariant = false
        update_cache
      end

      # @api private
      def shape_type; TYPE_POINT; end

      # @api private
      def dirty_pos!; @dirty_pos = true; end
      # @api private
      def dirty_geom!; @dirty_angle = true; @dirty_pos = true; end
      # @api private
      def dirty_angle!
        return if @rotation_invariant
        dirty_geom!
      end

      # @api private
      def dirty?; @dirty_pos || @dirty_angle; end

      # @api private
      def update_cache
        cur_ang = angle
        cur_sx = scale_x
        cur_sy = scale_y

        if @dirty_angle
          @dirty_angle = false
          if @parent
            pw = @parent.width
            ph = @parent.height
            at_x = @at_pivot ? @parent.pivot_x : @at_x
            at_y = @at_pivot ? @parent.pivot_y : @at_y
            rel_cx = (at_x - @parent.pivot_x) * pw + @offset_x + @parent.animation_offset_x
            rel_cy = (at_y - @parent.pivot_y) * ph + @offset_y + @parent.animation_offset_y
          else
            rel_cx = @offset_x
            rel_cy = @offset_y
          end
          @rotation_invariant = (rel_cx.abs < 0.0001 && rel_cy.abs < 0.0001)

          if @rotation_invariant
            @cos = 1.0
            @sin = 0.0
          else
            rad = cur_ang * (Math::PI / 180.0)
            @cos = Math.cos(rad)
            @sin = Math.sin(rad)
          end
          @dirty_pos = true
        end

        if @dirty_pos
          @dirty_pos = false
          @_dirty_world_verts = true
          if @parent
            cx, cy = compute_parent_center(@offset_x, @offset_y, @cos || 1.0, @sin || 0.0, cur_sx, cur_sy)
            @center_x = cx
            @center_y = cy
          else
            if @offset_x == 0.0 && @offset_y == 0.0
              @center_x = @x
              @center_y = @y
            else
              s_ox = @offset_x * cur_sx
              s_oy = @offset_y * cur_sy
              cos_v = @cos || 1.0
              sin_v = @sin || 0.0
              rot_x = s_ox * cos_v - s_oy * sin_v
              rot_y = s_ox * sin_v + s_oy * cos_v
              @center_x = @x + rot_x
              @center_y = @y + rot_y
            end
          end
        end
      end

      # @api private
      def support(_dx, _dy)
        @_support[0] = center_x
        @_support[1] = center_y
        @_support
      end

      # 点コライダーをデバッグ描画します。
      def draw_debug(color: DEFAULT_DEBUG_COLOR, border_color: DEFAULT_DEBUG_BORDER_COLOR, border_width: 1.5, camera: true, z: 0.0)
        update_cache if dirty?
        dot_col = border_color || color
        return unless dot_col
        Window.draw_circle(@center_x, @center_y, 3.0, color: dot_col, camera: camera, z: z)
      end
    end

    # 矩形 / OBB / 角丸矩形 (カプセルを包含)
    class Rect < Shape
      def radius; @radius; end                   # 角丸の半径（ピクセル）
      def half_w; @half_w; end                   # @api private スケール適用前の半幅 (`width * 0.5`)
      def half_h; @half_h; end                   # @api private スケール適用前の半高さ (`height * 0.5`)
      def core_half_w; @core_half_w; end         # @api private 角丸内側矩形の半幅 (`half_w - radius`)
      def core_half_h; @core_half_h; end         # @api private 角丸内側矩形の半高さ (`half_h - radius`)
      def is_aabb; @is_aabb; end                 # @api private 非回転かつ等倍の軸平行矩形 (AABB) かどうか (`Boolean`)
      def is_rounded; @is_rounded; end           # @api private 角丸矩形（カプセル含む）かどうか (`Boolean`)
      def is_uniform; @is_uniform; end           # @api private X / Y スケールが等倍 (`1.0`) かどうか (`Boolean`)
      def bounding_radius; @bounding_radius; end # @api private 広域判定用の外接円半径（ピクセル）
      def cos; @cos; end                         # @api private 回転角の余弦値
      def sin; @sin; end                         # @api private 回転角の正弦値
      def m00; @m00; end                         # @api private 2D 回転・スケール変換行列の (0, 0) 成分
      def m01; @m01; end                         # @api private 2D 回転・スケール変換行列の (0, 1) 成分
      def m10; @m10; end                         # @api private 2D 回転・スケール変換行列の (1, 0) 成分
      def m11; @m11; end                         # @api private 2D 回転・スケール変換行列の (1, 1) 成分

      # 矩形・OBB・角丸矩形形状を生成する
      #
      # - `x` (`Float`): 配置 X 座標
      # - `y` (`Float`): 配置 Y 座標
      # - `width` (`Float`): 幅（親があり `0` の場合は親の幅を使用）
      # - `height` (`Float`): 高さ（親があり `0` の場合は親の高さを使用）
      # - `angle` (`Float`): 回転角度（度数法）
      # - `radius` (`Float`): 角丸の半径（ピクセル）
      # - `scale_x` (`Float`): X 方向倍率
      # - `scale_y` (`Float`): Y 方向倍率
      # - `offset_x` (`Float`): ローカル X オフセット
      # - `offset_y` (`Float`): ローカル Y オフセット
      # - `anchor` (`Symbol`, `Array<Float>`): 単体配置時の基準点
      # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
      # - `at` (`Symbol`, `Array<Float>`): 親 Sprite 上の配置先
      # - `parent` (`Sprite`, `nil`): 親オブジェクト
      def initialize(x = 0.0, y = 0.0, width = 0.0, height = 0.0, angle: 0.0, radius: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :top_left, pivot: :center, at: :center, parent: nil)
        super(x, y, angle: angle, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
        @width = width.to_f
        @height = height.to_f
        @radius = radius.to_f
        @is_aabb = false
        @is_rounded = false
        @is_uniform = true
        dirty_size!
        update_cache
      end

      # @api private
      def shape_type; TYPE_RECT; end

      # 矩形の幅を返す（親があり `0` の場合は親の幅）
      #
      # - 戻り値: `Float`
      def width
        if @parent && (@width == 0.0 || @width.nil?)
          @parent.width
        else
          @width
        end
      end

      # 矩形の幅を設定する
      #
      # - `v` (`Float`): 幅（ピクセル）
      def width=(v)
        vf = v.to_f
        return if @width == vf
        @width = vf
        dirty_size!
      end

      # 矩形の高さを返す（親があり `0` の場合は親の高さ）
      #
      # - 戻り値: `Float`
      def height
        if @parent && (@height == 0.0 || @height.nil?)
          @parent.height
        else
          @height
        end
      end

      # 矩形の高さを設定する
      #
      # - `v` (`Float`): 高さ（ピクセル）
      def height=(v)
        vf = v.to_f
        return if @height == vf
        @height = vf
        dirty_size!
      end

      # 角丸の半径を設定する
      #
      # - `v` (`Float`): 角丸半径（ピクセル）
      def radius=(v)
        vf = v.to_f
        return if @radius == vf
        @radius = vf
        dirty_size!
      end

      # @api private
      def dirty_pos!; @dirty_pos = true; @_dirty_world_verts = true; end
      # @api private
      def dirty_geom!; @dirty_angle = true; @dirty_scale = true; @dirty_pos = true; @_dirty_world_verts = true; end
      # @api private
      def dirty_size!; @dirty_size = true; dirty_geom!; end

      # @api private
      def dirty?
        @dirty_pos || @dirty_angle || @dirty_scale || @dirty_size
      end

      # @api private
      def update_cache
        cur_w = width
        cur_h = height
        cur_sx = scale_x
        cur_sy = scale_y
        cur_ang = angle

        if @dirty_size
          @dirty_size = false
          @half_w = cur_w * 0.5
          @half_h = cur_h * 0.5

          # 角丸半径のクランプ
          max_r = @half_w < @half_h ? @half_w : @half_h
          @radius = 0.0 if @radius < 0.0
          @radius = max_r if @radius > max_r
          @is_rounded = (@radius > 0.0001)

          @core_half_w = @half_w - @radius
          @core_half_h = @half_h - @radius

          @dirty_scale = true
          @dirty_angle = true
          @dirty_pos = true
        end

        if @dirty_scale
          @dirty_scale = false
          # 等倍スケール判定
          @is_uniform = ((cur_sx - 1.0).abs < 0.0001 && (cur_sy - 1.0).abs < 0.0001)

          # 外接円半径 (スケール後の半幅・半高さから厳密に計算)
          scaled_hw = @half_w * cur_sx.abs
          scaled_hh = @half_h * cur_sy.abs
          @bounding_radius = Math.sqrt(scaled_hw * scaled_hw + scaled_hh * scaled_hh)
          @dirty_angle = true
        end

        if @dirty_angle
          @dirty_angle = false
          # AABB 判定 (非回転かつ等倍)
          norm_ang = (cur_ang % 360.0).abs
          is_axis_aligned = (norm_ang < 0.0001 || (norm_ang - 360.0).abs < 0.0001)
          @is_aabb = (is_axis_aligned && @is_uniform)

          if is_axis_aligned
            @cos = 1.0
            @sin = 0.0
            @m00 = cur_sx
            @m01 = 0.0
            @m10 = 0.0
            @m11 = cur_sy
          else
            rad = cur_ang * (Math::PI / 180.0)
            @cos = Math.cos(rad)
            @sin = Math.sin(rad)
            @m00 = @cos * cur_sx
            @m01 = -@sin * cur_sy
            @m10 = @sin * cur_sx
            @m11 = @cos * cur_sy
          end
          @dirty_pos = true
        end

        if @dirty_pos
          @dirty_pos = false
          @_dirty_world_verts = true
          if @parent
            cx, cy = compute_parent_center(@offset_x, @offset_y, @cos, @sin, cur_sx, cur_sy)
            @center_x = cx
            @center_y = cy
          else
            tl_x = @x - @anchor_x * cur_w
            tl_y = @y - @anchor_y * cur_h
            wpv_x = tl_x + @pivot_x * cur_w
            wpv_y = tl_y + @pivot_y * cur_h

            rel_cx = (0.5 - @pivot_x) * cur_w + @offset_x
            rel_cy = (0.5 - @pivot_y) * cur_h + @offset_y

            if rel_cx.abs < 0.0001 && rel_cy.abs < 0.0001
              @center_x = wpv_x
              @center_y = wpv_y
            else
              s_rel_cx = rel_cx * cur_sx
              s_rel_cy = rel_cy * cur_sy
              rot_cx = s_rel_cx * @cos - s_rel_cy * @sin
              rot_cy = s_rel_cx * @sin + s_rel_cy * @cos
              @center_x = wpv_x + rot_cx
              @center_y = wpv_y + rot_cy
            end
          end
        end
      end

      # OBB / 角丸矩形 / 不等スケール角丸矩形の完全サポート写像
      # @api private
      def support(dx, dy)
        ldx = @m00 * dx + @m10 * dy
        ldy = @m01 * dx + @m11 * dy

        # 芯となる矩形でのローカル最遠点
        lpx = (ldx >= 0.0) ? @core_half_w : -@core_half_w
        lpy = (ldy >= 0.0) ? @core_half_h : -@core_half_h

        # 角丸部分 (不等スケーリング時は自動的に楕円弧に歪む)
        if @is_rounded
          len_sq = ldx * ldx + ldy * ldy
          if len_sq > 0.000001
            inv_len = @radius / Math.sqrt(len_sq)
            lpx += ldx * inv_len
            lpy += ldy * inv_len
          end
        end

        @_support[0] = @center_x + (@m00 * lpx + @m01 * lpy)
        @_support[1] = @center_y + (@m10 * lpx + @m11 * lpy)
        @_support
      end

      # ワールド座標系での4頂点 (SAT射影用: 配列再利用キャッシュ)
      def world_vertices
        update_cache if dirty?
        return @_world_vertices if @_world_vertices && !@_dirty_world_verts

        cur_sx = scale_x
        cur_sy = scale_y
        hw = @half_w * cur_sx
        hh = @half_h * cur_sy
        dx1 = hw * @cos - hh * @sin
        dy1 = hw * @sin + hh * @cos
        dx2 = -hw * @cos - hh * @sin
        dy2 = -hw * @sin + hh * @cos

        @_world_vertices ||= [ [0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0] ]
        @_world_vertices[0][0] = @center_x + dx1; @_world_vertices[0][1] = @center_y + dy1
        @_world_vertices[1][0] = @center_x - dx2; @_world_vertices[1][1] = @center_y - dy2
        @_world_vertices[2][0] = @center_x - dx1; @_world_vertices[2][1] = @center_y - dy1
        @_world_vertices[3][0] = @center_x + dx2; @_world_vertices[3][1] = @center_y + dy2
        @_dirty_world_verts = false
        @_world_vertices
      end

      # 矩形 / OBB / 角丸矩形コライダーをデバッグ描画します。
      def draw_debug(color: DEFAULT_DEBUG_COLOR, border_color: DEFAULT_DEBUG_BORDER_COLOR, border_width: 1.5, camera: true, z: 0.0)
        update_cache if dirty?
        sx = scale_x.abs
        sy = scale_y.abs
        if @is_rounded && (sx - sy).abs > 0.0001
          cw = @half_w - @radius
          cw = 0.0 if cw < 0.0
          ch = @half_h - @radius
          ch = 0.0 if ch < 0.0
          r = @radius
          verts = []
          steps = 4
          half_pi = Math::PI * 0.5
          corners = [
            [ cw,  ch, 0.0],
            [-cw,  ch, half_pi],
            [-cw, -ch, Math::PI],
            [ cw, -ch, half_pi * 3.0]
          ]
          ci = 0
          while ci < 4
            cx_c = corners[ci][0]
            cy_c = corners[ci][1]
            start_a = corners[ci][2]
            si = 0
            while si <= steps
              a = start_a + half_pi * (si.to_f / steps)
              lx = cx_c + Math.cos(a) * r
              ly = cy_c + Math.sin(a) * r
              verts << [@center_x + (@m00 * lx + @m01 * ly), @center_y + (@m10 * lx + @m11 * ly)]
              si += 1
            end
            ci += 1
          end
          draw_debug_polygon(verts, color, border_color, border_width, camera, z)
          return
        end
        w = width * sx
        h = height * sy
        rad = @is_rounded ? (@radius * sx) : 0.0
        Window.draw_rect(
          @center_x - w * 0.5, @center_y - h * 0.5, w, h,
          angle: angle,
          pivot: :center,
          radius: rad,
          color: color,
          border_color: border_color,
          border_width: border_width,
          camera: camera,
          z: z
        )
      end
    end

    # 凸多角形 (Convex Polygon: 回転・不等スケーリング対応)
    class Polygon < Shape
      def vertices; @vertices; end               # ワールド変換済みの頂点座標配列 `[[wx, wy], ...]`
      def local_vertices; @local_vertices; end   # @api private ローカル空間の頂点座標配列 `[[lx, ly], ...]`
      def bounding_radius; @bounding_radius; end # @api private 広域判定用の外接円半径（ピクセル）

      # 凸多角形形状を生成する
      #
      # - `vertices` (`Array<Array<Float>>`): ローカル頂点座標の配列 `[[x0, y0], [x1, y1], ...]`（3点以上の凸多角形）
      # - `x` (`Float`): 配置 X 座標
      # - `y` (`Float`): 配置 Y 座標
      # - `angle` (`Float`): 回転角度（度数法）
      # - `scale_x` (`Float`): X 方向倍率
      # - `scale_y` (`Float`): Y 方向倍率
      # - `offset_x` (`Float`): ローカル X オフセット
      # - `offset_y` (`Float`): ローカル Y オフセット
      # - `anchor` (`Symbol`, `Array<Float>`): 単体配置時の基準点
      # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
      # - `at` (`Symbol`, `Array<Float>`): 親 Sprite 上の配置先
      # - `parent` (`Sprite`, `nil`): 親オブジェクト
      def initialize(vertices, x: 0.0, y: 0.0, angle: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :center, pivot: :center, at: :center, parent: nil)
        super(x, y, angle: angle, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
        @vertices = vertices.map { |v| [v[0].to_f, v[1].to_f] }
        dirty_verts!
        update_cache
      end

      # @api private
      def shape_type; TYPE_POLYGON; end

      # ローカル頂点座標の配列を再設定する
      #
      # - `v` (`Array<Array<Float>>`): 頂点配列 `[[x0, y0], ...]`
      def vertices=(v); @vertices = v.map { |pt| [pt[0].to_f, pt[1].to_f] }; dirty_verts!; end

      # @api private
      def dirty_pos!; @dirty_pos = true; @_dirty_world_verts = true; end
      # @api private
      def dirty_geom!; @dirty_angle = true; @dirty_scale = true; @dirty_pos = true; @_dirty_world_verts = true; end
      # @api private
      def dirty_verts!; @dirty_verts = true; dirty_geom!; end

      # @api private
      def dirty?
        @dirty_pos || @dirty_angle || @dirty_scale || @dirty_verts
      end

      # @api private
      def update_cache
        cur_ang = angle
        cur_sx = scale_x
        cur_sy = scale_y

        if @dirty_verts
          @dirty_verts = false
          sum_x = 0.0
          sum_y = 0.0
          count = @vertices.length
          if count == 0
            @_local_cx = 0.0
            @_local_cy = 0.0
            @_bbox_w = 0.0
            @_bbox_h = 0.0
            @_bbox_min_x = 0.0
            @_bbox_min_y = 0.0
            @local_vertices = []
            @local_vx = []
            @local_vy = []
            @bounding_radius = 0.0
            @center_x = @x
            @center_y = @y
            @dirty_scale = false
            @dirty_angle = false
            @dirty_pos = false
            @_dirty_world_verts = false
            return
          end

          min_x = @vertices[0][0]
          max_x = @vertices[0][0]
          min_y = @vertices[0][1]
          max_y = @vertices[0][1]

          @vertices.each do |v|
            sum_x += v[0]
            sum_y += v[1]
            min_x = v[0] if v[0] < min_x
            max_x = v[0] if v[0] > max_x
            min_y = v[1] if v[1] < min_y
            max_y = v[1] if v[1] > max_y
          end
          @_local_cx = sum_x / count
          @_local_cy = sum_y / count
          @_bbox_w = max_x - min_x
          @_bbox_h = max_y - min_y
          @_bbox_min_x = min_x
          @_bbox_min_y = min_y

          @local_vertices = []
          @local_vx = []
          @local_vy = []
          @vertices.each do |v|
            lx = v[0] - @_local_cx
            ly = v[1] - @_local_cy
            @local_vertices << [lx, ly]
            @local_vx << lx
            @local_vy << ly
          end

          @dirty_scale = true
          @dirty_angle = true
          @dirty_pos = true
        end

        if @dirty_scale
          @dirty_scale = false
          sx = cur_sx.abs
          sy = cur_sy.abs
          max_r_sq = 0.0
          i = 0
          len = @local_vx ? @local_vx.length : 0
          while i < len
            slx = @local_vx[i] * sx
            sly = @local_vy[i] * sy
            r_sq = slx * slx + sly * sly
            max_r_sq = r_sq if r_sq > max_r_sq
            i += 1
          end
          @bounding_radius = Math.sqrt(max_r_sq)
          @dirty_angle = true
        end

        if @dirty_angle
          @dirty_angle = false
          rad = cur_ang * (Math::PI / 180.0)
          @cos = Math.cos(rad)
          @sin = Math.sin(rad)

          @m00 = @cos * cur_sx
          @m01 = -@sin * cur_sy
          @m10 = @sin * cur_sx
          @m11 = @cos * cur_sy
          @dirty_pos = true
        end

        if @dirty_pos
          @dirty_pos = false
          @_dirty_world_verts = true
          if @parent
            cx, cy = compute_parent_center(@offset_x + (@_local_cx || 0.0), @offset_y + (@_local_cy || 0.0), @cos, @sin, cur_sx, cur_sy)
            @center_x = cx
            @center_y = cy
          else
            if (@anchor_x - 0.5).abs < 0.0001 && (@anchor_y - 0.5).abs < 0.0001 &&
               (@pivot_x - 0.5).abs < 0.0001 && (@pivot_y - 0.5).abs < 0.0001
              # :center の場合は入力頂点座標をそのまま保持し、重心 (@_local_cx, @_local_cy) を基準に配置
              lcx = @_local_cx || 0.0
              lcy = @_local_cy || 0.0
              if @offset_x == 0.0 && @offset_y == 0.0
                @center_x = @x + lcx
                @center_y = @y + lcy
              else
                s_rel_cx = @offset_x * cur_sx
                s_rel_cy = @offset_y * cur_sy
                rot_cx = s_rel_cx * @cos - s_rel_cy * @sin
                rot_cy = s_rel_cx * @sin + s_rel_cy * @cos
                @center_x = @x + lcx + rot_cx
                @center_y = @y + lcy + rot_cy
              end
            else
              bw = @_bbox_w || 0.0
              bh = @_bbox_h || 0.0
              tl_x = @x - @anchor_x * bw
              tl_y = @y - @anchor_y * bh
              wpv_x = tl_x + @pivot_x * bw
              wpv_y = tl_y + @pivot_y * bh

              # 重心のピボットからの相対座標
              rel_cx = ((@_local_cx || 0.0) - (@_bbox_min_x || 0.0)) - @pivot_x * bw + @offset_x
              rel_cy = ((@_local_cy || 0.0) - (@_bbox_min_y || 0.0)) - @pivot_y * bh + @offset_y

              s_rel_cx = rel_cx * cur_sx
              s_rel_cy = rel_cy * cur_sy
              rot_cx = s_rel_cx * @cos - s_rel_cy * @sin
              rot_cy = s_rel_cx * @sin + s_rel_cy * @cos
              @center_x = wpv_x + rot_cx
              @center_y = wpv_y + rot_cy
            end
          end
        end
      end

      def support(dx, dy)
        len = @local_vx ? @local_vx.length : 0
        if len == 0
          @_support[0] = @center_x
          @_support[1] = @center_y
          return @_support
        end

        ldx = @m00 * dx + @m10 * dy
        ldy = @m01 * dx + @m11 * dy

        best_x = @local_vx[0]
        best_y = @local_vy[0]
        max_dot = best_x * ldx + best_y * ldy

        i = 1
        while i < len
          vx = @local_vx[i]
          vy = @local_vy[i]
          dot = vx * ldx + vy * ldy
          if dot > max_dot
            max_dot = dot
            best_x = vx
            best_y = vy
          end
          i += 1
        end

        @_support[0] = @center_x + (@m00 * best_x + @m01 * best_y)
        @_support[1] = @center_y + (@m10 * best_x + @m11 * best_y)
        @_support
      end

      # ワールド座標系での頂点配列 (SAT射影用: 配列再利用キャッシュ)
      def world_vertices
        update_cache if dirty?
        return @_world_vertices if @_world_vertices && !@_dirty_world_verts

        @_world_vertices ||= []
        cur_sx = scale_x
        cur_sy = scale_y
        len = @local_vx ? @local_vx.length : 0
        i = 0
        while i < len
          lx = @local_vx[i] * cur_sx
          ly = @local_vy[i] * cur_sy
          wx = @center_x + lx * @cos - ly * @sin
          wy = @center_y + lx * @sin + ly * @cos
          if @_world_vertices[i]
            @_world_vertices[i][0] = wx
            @_world_vertices[i][1] = wy
          else
            @_world_vertices[i] = [wx, wy]
          end
          i += 1
        end
        @_world_vertices.pop while @_world_vertices.length > len
        @_dirty_world_verts = false
        @_world_vertices
      end

      # 凸多角形コライダーをデバッグ描画します。
      def draw_debug(color: DEFAULT_DEBUG_COLOR, border_color: DEFAULT_DEBUG_BORDER_COLOR, border_width: 1.5, camera: true, z: 0.0)
        update_cache if dirty?
        draw_debug_polygon(world_vertices, color, border_color, border_width, camera, z)
      end
    end

    # ====================================================
    # 衝突判定メインエントリ
    # ====================================================
    # 2つの形状またはコライダー付きオブジェクトの衝突を判定する
    #
    # - `shape_a` (`Zenoo::Collision::Shape`, `Sprite`): 判定対象 A（独自オブジェクトは `collider` が必要）
    # - `shape_b` (`Zenoo::Collision::Shape`, `Sprite`): 判定対象 B（独自オブジェクトは `collider` が必要）
    # - 戻り値: `Boolean`（接触していれば `true`）
    def self.check(shape_a, shape_b)
      return false unless shape_a && shape_b
      return shape_a.collide?(shape_b) if shape_a.is_a?(Sprite)
      return shape_b.collide?(shape_a) if shape_b.is_a?(Sprite)
      shape_a = shape_a.collider
      shape_b = shape_b.collider
      return false unless shape_a && shape_b

      shape_a.update_cache if shape_a.dirty?
      shape_b.update_cache if shape_b.dirty?

      dx = shape_b.center_x - shape_a.center_x
      dy = shape_b.center_y - shape_a.center_y
      dist_sq = dx * dx + dy * dy
      r_sum = shape_a.bounding_radius + shape_b.bounding_radius

      # 1. ブロードフェーズ: 外接円が離れていれば絶対に当たっていない
      return false if dist_sq > r_sum * r_sum

      type_a = shape_a.shape_type
      type_b = shape_b.shape_type

      # 2. 高速パス (Fast Path)

      # 真円 vs 真円 (どちらも is_true_circle な Circle)
      if type_a == TYPE_CIRCLE && type_b == TYPE_CIRCLE
        if shape_a.is_true_circle && shape_b.is_true_circle
          r = shape_a.effective_radius + shape_b.effective_radius
          return dist_sq <= r * r
        end
      end

      # 点 vs 真円
      if type_a == TYPE_POINT && type_b == TYPE_CIRCLE && shape_b.is_true_circle
        r = shape_b.effective_radius
        return dist_sq <= r * r
      elsif type_a == TYPE_CIRCLE && type_b == TYPE_POINT && shape_a.is_true_circle
        r = shape_a.effective_radius
        return dist_sq <= r * r
      end

      # 真円 vs 等倍矩形 (角丸含む)
      if type_a == TYPE_CIRCLE && type_b == TYPE_RECT && shape_a.is_true_circle && shape_b.is_uniform
        return check_circle_rect(shape_a, shape_b, dx, dy)
      elsif type_a == TYPE_RECT && type_b == TYPE_CIRCLE && shape_b.is_true_circle && shape_a.is_uniform
        return check_circle_rect(shape_b, shape_a, -dx, -dy)
      end

      # 点 vs 等倍矩形 (角丸含む)
      if type_a == TYPE_POINT && type_b == TYPE_RECT && shape_b.is_uniform
        return check_point_rect(shape_a, shape_b, dx, dy)
      elsif type_a == TYPE_RECT && type_b == TYPE_POINT && shape_a.is_uniform
        return check_point_rect(shape_b, shape_a, -dx, -dy)
      end

      # 等倍・非角丸 矩形 vs 矩形
      if type_a == TYPE_RECT && type_b == TYPE_RECT && shape_a.is_uniform && shape_b.is_uniform
        if !shape_a.is_rounded && !shape_b.is_rounded
          if shape_a.is_aabb && shape_b.is_aabb
            return false if (dx > 0 ? dx : -dx) > (shape_a.half_w + shape_b.half_w)
            return false if (dy > 0 ? dy : -dy) > (shape_a.half_h + shape_b.half_h)
            return true
          else
            return check_obb_obb(shape_a, shape_b, dx, dy)
          end
        end
      end

      # 3. ナローフェーズ (GJK: 回転楕円, 不等スケール角丸矩形, 多角形などを完全厳密判定)
      gjk(shape_a, shape_b, dx, dy, dist_sq)
    end

    # 真円 vs 等倍矩形 (回転・角丸対応 SDF 判定)
    # @api private
    def self.check_circle_rect(circle, rect, dx, dy)
      ldx = dx * rect.cos + dy * rect.sin
      ldy = -dx * rect.sin + dy * rect.cos
      ldx = -ldx if ldx < 0.0
      ldy = -ldy if ldy < 0.0

      total_r = rect.radius + circle.effective_radius
      diff_x = ldx - rect.core_half_w
      diff_x = 0.0 if diff_x < 0.0
      diff_y = ldy - rect.core_half_h
      diff_y = 0.0 if diff_y < 0.0

      (diff_x * diff_x + diff_y * diff_y) <= (total_r * total_r)
    end

    # 点 vs 等倍矩形 (回転・角丸対応 SDF 判定)
    # @api private
    def self.check_point_rect(pt, rect, dx, dy)
      ldx = dx * rect.cos + dy * rect.sin
      ldy = -dx * rect.sin + dy * rect.cos
      ldx = -ldx if ldx < 0.0
      ldy = -ldy if ldy < 0.0

      if rect.is_rounded
        diff_x = ldx - rect.core_half_w
        diff_x = 0.0 if diff_x < 0.0
        diff_y = ldy - rect.core_half_h
        diff_y = 0.0 if diff_y < 0.0

        (diff_x * diff_x + diff_y * diff_y) <= (rect.radius * rect.radius)
      else
        ldx <= rect.half_w && ldy <= rect.half_h
      end
    end

    # 2D OBB vs OBB の分離軸テスト (SAT: 4軸射影・等倍矩形特化)
    # @api private
    def self.check_obb_obb(a, b, dx, dy)
      cos_rel = b.cos * a.cos + b.sin * a.sin
      sin_rel = b.sin * a.cos - b.cos * a.sin
      c = cos_rel >= 0.0 ? cos_rel : -cos_rel
      s = sin_rel >= 0.0 ? sin_rel : -sin_rel

      dx_a = dx * a.cos + dy * a.sin
      dx_a = -dx_a if dx_a < 0.0
      return false if dx_a > (a.half_w + b.half_w * c + b.half_h * s)

      dy_a = -dx * a.sin + dy * a.cos
      dy_a = -dy_a if dy_a < 0.0
      return false if dy_a > (a.half_h + b.half_w * s + b.half_h * c)

      dx_b = dx * b.cos + dy * b.sin
      dx_b = -dx_b if dx_b < 0.0
      return false if dx_b > (b.half_w + a.half_w * c + a.half_h * s)

      dy_b = -dx * b.sin + dy * b.cos
      dy_b = -dy_b if dy_b < 0.0
      return false if dy_b > (b.half_h + a.half_w * s + a.half_h * c)

      true
    end

    # GJK コアアルゴリズム (任意凸形状・回転・不等スケーリングに完全対応)
    # @api private
    def self.gjk(shape_a, shape_b, init_dx, init_dy, dist_sq)
      dx = init_dx
      dy = init_dy
      if dist_sq < 0.000001
        dx = 1.0
        dy = 0.0
      end

      pa = shape_a.support(dx, dy)
      pb = shape_b.support(-dx, -dy)
      p0_x = pa[0] - pb[0]
      p0_y = pa[1] - pb[1]

      return true if p0_x == 0.0 && p0_y == 0.0

      dx = -p0_x
      dy = -p0_y

      p1_x = 0.0; p1_y = 0.0
      simplex_count = 1

      iterations = 0
      max_iterations = 32

      while iterations < max_iterations
        iterations += 1

        pa = shape_a.support(dx, dy)
        pb = shape_b.support(-dx, -dy)
        a_x = pa[0] - pb[0]
        a_y = pa[1] - pb[1]

        dot = a_x * dx + a_y * dy
        return false if dot <= 0.0

        if simplex_count == 1
          b_x = p0_x
          b_y = p0_y

          ab_x = b_x - a_x
          ab_y = b_y - a_y
          ao_x = -a_x
          ao_y = -a_y

          n_x = -ab_y
          n_y = ab_x
          if n_x * ao_x + n_y * ao_y < 0.0
            n_x = ab_y
            n_y = -ab_x
          end

          dx = n_x
          dy = n_y

          p1_x = b_x
          p1_y = b_y
          p0_x = a_x
          p0_y = a_y
          simplex_count = 2

        elsif simplex_count == 2
          b_x = p0_x
          b_y = p0_y
          c_x = p1_x
          c_y = p1_y

          ab_x = b_x - a_x
          ab_y = b_y - a_y
          ac_x = c_x - a_x
          ac_y = c_y - a_y
          ao_x = -a_x
          ao_y = -a_y

          cross = ab_x * ac_y - ab_y * ac_x

          if cross > 0.0
            ab_perp_x = ab_y
            ab_perp_y = -ab_x

            ac_perp_x = -ac_y
            ac_perp_y = ac_x
          else
            ab_perp_x = -ab_y
            ab_perp_y = ab_x

            ac_perp_x = ac_y
            ac_perp_y = -ac_x
          end

          if ab_perp_x * ao_x + ab_perp_y * ao_y > 0.0
            dx = ab_perp_x
            dy = ab_perp_y
            p1_x = b_x
            p1_y = b_y
            p0_x = a_x
            p0_y = a_y
            simplex_count = 2
          elsif ac_perp_x * ao_x + ac_perp_y * ao_y > 0.0
            dx = ac_perp_x
            dy = ac_perp_y
            p1_x = c_x
            p1_y = c_y
            p0_x = a_x
            p0_y = a_y
            simplex_count = 2
          else
            return true
          end
        end
      end

      false
    end

    def self.__expand_sprite_x_bounds(sprite, bounds)
      if (shape = sprite.collider)
        shape.update_cache if shape.dirty?
        r = shape.bounding_radius.to_f
        cx = shape.center_x.to_f
        c_min = cx - r
        c_max = cx + r
        bounds[0] = c_min if c_min < bounds[0]
        bounds[1] = c_max if c_max > bounds[1]
        bounds[2] = true
      end
      if (ch = sprite.children) && !ch.empty?
        ci = 0
        clen = ch.length
        while ci < clen
          child = ch[ci]
          __expand_sprite_x_bounds(child, bounds) if child && !child.vanished?
          ci += 1
        end
      end
    end

    # Sweep and Prune 用ヘルパー: アイテムから Shape と AABB (min_x, max_x) を抽出
    def self.__extract_sap_entry(item, group_id = nil)
      return nil if item.vanished?

      if item.is_a?(Sprite)
        bounds = [1.0e30, -1.0e30, false]
        __expand_sprite_x_bounds(item, bounds)
        return nil unless bounds[2]
        min_x = bounds[0]
        max_x = bounds[1]
        shape = item.collider
      else
        shape = item.collider
        return nil unless shape

        r = shape.bounding_radius.to_f
        cx = shape.center_x.to_f
        min_x = cx - r
        max_x = cx + r
      end

      if group_id
        [min_x, max_x, item, shape, group_id]
      else
        [min_x, max_x, item, shape]
      end
    end

    def self.__vanished?(item)
      item.vanished?
    end

    def self.__check_pair(item_a, item_b)
      item_a.collide?(item_b)
    end

    def self.__penetration_pair(item_a, item_b)
      item_a.penetration(item_b)
    end

    def self.__collect_sap_entries(arr, with_max_w = false)
      entries = []
      max_w = 0.0
      i = 0
      len = arr.length
      while i < len
        entry = __extract_sap_entry(arr[i])
        if entry
          if with_max_w
            w = entry[1] - entry[0]
            max_w = w if w > max_w
          end
          entries << entry
        end
        i += 1
      end
      with_max_w ? [entries, max_w] : entries
    end

    # 小規模配列用の直接総当たり判定
    def self.__check_all_direct(arr_a, arr_b, same_group)
      len_a = arr_a.length
      len_b = arr_b.length
      hits = block_given? ? nil : []

      i = 0
      while i < len_a
        item_a = arr_a[i]
        if item_a && !__vanished?(item_a)
          j = same_group ? (i + 1) : 0
          while j < len_b
            item_b = arr_b[j]
            if item_b && !item_a.equal?(item_b) && !__vanished?(item_b)
              if __check_pair(item_a, item_b)
                if block_given?
                  yield(item_a, item_b)
                  break if __vanished?(item_a)
                else
                  hits << [item_a, item_b]
                end
              end
            end
            j += 1
          end
        end
        i += 1
      end
      hits
    end

    def self.__check_all_sap_same(entries)
      entries.sort_by! { |e| e[0] }
      total = entries.length
      hits = block_given? ? nil : []
      i = 0
      while i < total
        e_a = entries[i]
        item_a = e_a[2]
        if !__vanished?(item_a)
          max_a = e_a[1]
          j = i + 1
          while j < total
            e_b = entries[j]
            break if e_b[0] > max_a
            item_b = e_b[2]
            if !item_a.equal?(item_b) && !__vanished?(item_b) && __check_pair(item_a, item_b)
              if block_given?
                yield(item_a, item_b)
                break if __vanished?(item_a)
              else
                hits << [item_a, item_b]
              end
            end
            j += 1
          end
        end
        i += 1
      end
      hits
    end

    def self.__check_all_sap_diff(entries_a, entries_b, max_w_b)
      entries_a.sort_by! { |e| e[0] }
      entries_b.sort_by! { |e| e[0] }
      total_a = entries_a.length
      total_b = entries_b.length
      hits = block_given? ? nil : []
      start_j = 0
      i = 0
      while i < total_a
        e_a = entries_a[i]
        item_a = e_a[2]
        if !__vanished?(item_a)
          min_a = e_a[0]
          max_a = e_a[1]
          safe_cutoff = min_a - max_w_b
          while start_j < total_b
            e_b_start = entries_b[start_j]
            if e_b_start[1] < min_a || e_b_start[0] < safe_cutoff
              start_j += 1
            else
              break
            end
          end

          j = start_j
          while j < total_b
            e_b = entries_b[j]
            break if e_b[0] > max_a
            if e_b[1] >= min_a
              item_b = e_b[2]
              if !item_a.equal?(item_b) && !__vanished?(item_b) && __check_pair(item_a, item_b)
                if block_given?
                  yield(item_a, item_b)
                  break if __vanished?(item_a)
                else
                  hits << [item_a, item_b]
                end
              end
            end
            j += 1
          end
        end
        i += 1
      end
      hits
    end

    # 配列・オブジェクト同士の一括衝突判定 (DXRuby 互換: ブロック省略時は衝突ペア配列を返す)
    # Sweep and Prune (X軸ソート＆スイープ) による O(N log N) 高速ブロードフェーズ
    #
    # - `group_a` (`Array<Sprite, Collision::Shape>`, `Sprite`, `Collision::Shape`): 対象グループ A（単体も可。独自オブジェクトは `vanished?`, `collider`, `collide?` が必要）
    # - `group_b` (`Array<Sprite, Collision::Shape>`, `Sprite`, `Collision::Shape`, `nil`): 対象グループ B（省略時は `group_a` 内同士を重複なく判定）
    # - ブロック引数 (`a, b`): 衝突したペアごとに呼ばれる（指定時は `nil` を返す）
    # - 戻り値: `Array<Array>` | `nil`（ブロック省略時は `[[a, b], ...]`）
    def self.check_all(group_a, group_b = nil, &block)
      arr_a = group_a.is_a?(Array) ? group_a : [group_a]
      same_group = group_b.nil? || group_a.equal?(group_b) || arr_a.equal?(group_b)
      arr_b = same_group ? arr_a : (group_b.is_a?(Array) ? group_b : [group_b])

      # 要素数が極小 (積が64未満) の場合はオーバーヘッドを避けるため直接判定
      if arr_a.length * arr_b.length < 64
        return __check_all_direct(arr_a, arr_b, same_group, &block)
      end

      if same_group
        entries = __collect_sap_entries(arr_a)
        __check_all_sap_same(entries, &block)
      else
        entries_a = __collect_sap_entries(arr_a)
        entries_b, max_w_b = __collect_sap_entries(arr_b, true)
        __check_all_sap_diff(entries_a, entries_b, max_w_b, &block)
      end
    end

    # ====================================================
    # 衝突めり込み量・押し出しベクトル (MTV) 算出エントリ
    # ====================================================
    # 2つの形状間のめり込み量・法線・接触点（MTV）を計算する
    #
    # - `shape_a` (`Zenoo::Collision::Shape`, `Sprite`): 判定対象 A（独自オブジェクトは `collider` が必要）
    # - `shape_b` (`Zenoo::Collision::Shape`, `Sprite`): 判定対象 B（独自オブジェクトは `collider` が必要）
    # - 戻り値: `Zenoo::Collision::Hit` | `nil`（非接触時は `nil`）
    def self.penetration(shape_a, shape_b)
      return nil unless shape_a && shape_b
      return nil if shape_a.is_a?(Array) || shape_b.is_a?(Array)
      shape_a = shape_a.collider
      shape_b = shape_b.collider
      return nil unless shape_a && shape_b

      shape_a.update_cache if shape_a.dirty?
      shape_b.update_cache if shape_b.dirty?

      dx = shape_b.center_x - shape_a.center_x
      dy = shape_b.center_y - shape_a.center_y
      dist_sq = dx * dx + dy * dy
      r_sum = shape_a.bounding_radius + shape_b.bounding_radius

      # 1. ブロードフェーズ
      return nil if dist_sq > r_sum * r_sum

      type_a = shape_a.shape_type
      type_b = shape_b.shape_type

      # 2. 高速パス (Fast Path)

      # 真円 vs 真円
      if type_a == TYPE_CIRCLE && type_b == TYPE_CIRCLE
        if shape_a.is_true_circle && shape_b.is_true_circle
          return penetration_circle_circle(shape_a, shape_b, dx, dy, dist_sq)
        end
      end

      # 点 vs 真円
      if type_a == TYPE_POINT && type_b == TYPE_CIRCLE && shape_b.is_true_circle
        return penetration_point_circle(shape_a, shape_b, dx, dy, dist_sq)
      elsif type_a == TYPE_CIRCLE && type_b == TYPE_POINT && shape_a.is_true_circle
        hit = penetration_point_circle(shape_b, shape_a, -dx, -dy, dist_sq)
        return hit ? hit.flipped : nil
      end

      # 真円 vs 等倍矩形 (角丸含む)
      if type_a == TYPE_CIRCLE && type_b == TYPE_RECT && shape_a.is_true_circle && shape_b.is_uniform
        return penetration_circle_rect(shape_a, shape_b, dx, dy)
      elsif type_a == TYPE_RECT && type_b == TYPE_CIRCLE && shape_b.is_true_circle && shape_a.is_uniform
        hit = penetration_circle_rect(shape_b, shape_a, -dx, -dy)
        return hit ? hit.flipped : nil
      end

      # 点 vs 等倍矩形 (角丸含む)
      if type_a == TYPE_POINT && type_b == TYPE_RECT && shape_b.is_uniform
        return penetration_point_rect(shape_a, shape_b, dx, dy)
      elsif type_a == TYPE_RECT && type_b == TYPE_POINT && shape_a.is_uniform
        hit = penetration_point_rect(shape_b, shape_a, -dx, -dy)
        return hit ? hit.flipped : nil
      end

      # 等倍・非角丸 矩形 vs 矩形
      if type_a == TYPE_RECT && type_b == TYPE_RECT && shape_a.is_uniform && shape_b.is_uniform
        if !shape_a.is_rounded && !shape_b.is_rounded
          if shape_a.is_aabb && shape_b.is_aabb
            return penetration_aabb_aabb(shape_a, shape_b, dx, dy)
          else
            return penetration_obb_obb(shape_a, shape_b, dx, dy)
          end
        end
      end

      # 3. 汎用 SAT (多角形, 傾いた楕円, 角丸矩形同士など)
      penetration_generic_sat(shape_a, shape_b, dx, dy)
    end

    # 小規模配列用の直接めり込み量判定
    def self.__penetration_all_direct(arr_a, arr_b, same_group)
      len_a = arr_a.length
      len_b = arr_b.length
      hits = block_given? ? nil : []

      i = 0
      while i < len_a
        item_a = arr_a[i]
        if item_a && !__vanished?(item_a)
          j = same_group ? (i + 1) : 0
          while j < len_b
            item_b = arr_b[j]
            if item_b && !item_a.equal?(item_b) && !__vanished?(item_b)
              hit = __penetration_pair(item_a, item_b)
              if hit
                if block_given?
                  yield(item_a, item_b, hit)
                  break if __vanished?(item_a)
                else
                  hits << [item_a, item_b, hit]
                end
              end
            end
            j += 1
          end
        end
        i += 1
      end
      hits
    end

    def self.__penetration_all_sap_same(entries)
      entries.sort_by! { |e| e[0] }
      total = entries.length
      hits = block_given? ? nil : []
      i = 0
      while i < total
        e_a = entries[i]
        item_a = e_a[2]
        if !__vanished?(item_a)
          max_a = e_a[1]
          j = i + 1
          while j < total
            e_b = entries[j]
            break if e_b[0] > max_a
            item_b = e_b[2]
            if !item_a.equal?(item_b) && !__vanished?(item_b)
              hit = __penetration_pair(item_a, item_b)
              if hit
                if block_given?
                  yield(item_a, item_b, hit)
                  break if __vanished?(item_a)
                else
                  hits << [item_a, item_b, hit]
                end
              end
            end
            j += 1
          end
        end
        i += 1
      end
      hits
    end

    def self.__penetration_all_sap_diff(entries_a, entries_b, max_w_b)
      entries_a.sort_by! { |e| e[0] }
      entries_b.sort_by! { |e| e[0] }
      total_a = entries_a.length
      total_b = entries_b.length
      hits = block_given? ? nil : []
      start_j = 0
      i = 0
      while i < total_a
        e_a = entries_a[i]
        item_a = e_a[2]
        if !__vanished?(item_a)
          min_a = e_a[0]
          max_a = e_a[1]
          safe_cutoff = min_a - max_w_b
          while start_j < total_b
            e_b_start = entries_b[start_j]
            if e_b_start[1] < min_a || e_b_start[0] < safe_cutoff
              start_j += 1
            else
              break
            end
          end

          j = start_j
          while j < total_b
            e_b = entries_b[j]
            break if e_b[0] > max_a
            if e_b[1] >= min_a
              item_b = e_b[2]
              if !item_a.equal?(item_b) && !__vanished?(item_b)
                hit = __penetration_pair(item_a, item_b)
                if hit
                  if block_given?
                    yield(item_a, item_b, hit)
                    break if __vanished?(item_a)
                  else
                    hits << [item_a, item_b, hit]
                  end
                end
              end
            end
            j += 1
          end
        end
        i += 1
      end
      hits
    end

    # 配列・オブジェクト同士の一括めり込み量・押し出し (MTV) 判定
    # ブロック省略時は [[item_a, item_b, hit], ...] の配列を返す
    # Sweep and Prune (X軸ソート＆スイープ) による高速ブロードフェーズ
    #
    # - `group_a` (`Array<Sprite, Collision::Shape>`, `Sprite`, `Collision::Shape`): 対象グループ A（単体も可。独自オブジェクトは `vanished?`, `collider`, `penetration` が必要）
    # - `group_b` (`Array<Sprite, Collision::Shape>`, `Sprite`, `Collision::Shape`, `nil`): 対象グループ B（省略時は `group_a` 内同士を判定）
    # - ブロック引数 (`a, b, hit`): 衝突したペアと `Hit` ごとに呼ばれる（指定時は `nil` を返す）
    # - 戻り値: `Array<Array>` | `nil`（ブロック省略時は `[[a, b, hit], ...]`）
    def self.penetration_all(group_a, group_b = nil, &block)
      arr_a = group_a.is_a?(Array) ? group_a : [group_a]
      same_group = group_b.nil? || group_a.equal?(group_b) || arr_a.equal?(group_b)
      arr_b = same_group ? arr_a : (group_b.is_a?(Array) ? group_b : [group_b])

      if arr_a.length * arr_b.length < 64
        return __penetration_all_direct(arr_a, arr_b, same_group, &block)
      end

      if same_group
        entries = __collect_sap_entries(arr_a)
        __penetration_all_sap_same(entries, &block)
      else
        entries_a = __collect_sap_entries(arr_a)
        entries_b, max_w_b = __collect_sap_entries(arr_b, true)
        __penetration_all_sap_diff(entries_a, entries_b, max_w_b, &block)
      end
    end

    # 真円 vs 真円の押し出し
    # @api private
    def self.penetration_circle_circle(a, b, dx, dy, dist_sq)
      r_sum = a.effective_radius + b.effective_radius
      return nil if dist_sq >= r_sum * r_sum

      dist = Math.sqrt(dist_sq)
      depth = r_sum - dist
      if dist > 0.000001
        nx = -dx / dist
        ny = -dy / dist
      else
        nx = -1.0
        ny = 0.0
      end

      # 接触点 (2つの円の境界・重なりの中間点)
      cx = a.center_x - nx * (a.effective_radius - depth * 0.5)
      cy = a.center_y - ny * (a.effective_radius - depth * 0.5)

      Hit.new(depth, nx, ny, nx * depth, ny * depth, cx, cy)
    end

    # AABB vs AABB の押し出し
    # @api private
    def self.penetration_aabb_aabb(a, b, dx, dy)
      ox = (a.half_w + b.half_w) - (dx >= 0.0 ? dx : -dx)
      oy = (a.half_h + b.half_h) - (dy >= 0.0 ? dy : -dy)
      return nil if ox <= 0.0 || oy <= 0.0

      if ox < oy
        depth = ox
        nx = dx >= 0.0 ? -1.0 : 1.0
        ny = 0.0
        cx = a.center_x - nx * (a.half_w - depth * 0.5)
        y_min = (a.center_y - a.half_h) > (b.center_y - b.half_h) ? (a.center_y - a.half_h) : (b.center_y - b.half_h)
        y_max = (a.center_y + a.half_h) < (b.center_y + b.half_h) ? (a.center_y + a.half_h) : (b.center_y + b.half_h)
        cy = (y_min + y_max) * 0.5
      else
        depth = oy
        nx = 0.0
        ny = dy >= 0.0 ? -1.0 : 1.0
        x_min = (a.center_x - a.half_w) > (b.center_x - b.half_w) ? (a.center_x - a.half_w) : (b.center_x - b.half_w)
        x_max = (a.center_x + a.half_w) < (b.center_x + b.half_w) ? (a.center_x + a.half_w) : (b.center_x + b.half_w)
        cx = (x_min + x_max) * 0.5
        cy = a.center_y - ny * (a.half_h - depth * 0.5)
      end
      Hit.new(depth, nx, ny, nx * depth, ny * depth, cx, cy)
    end

    # 点 vs 真円の押し出し
    # @api private
    def self.penetration_point_circle(point, circle, dx, dy, dist_sq)
      r = circle.effective_radius
      return nil if dist_sq >= r * r

      dist = Math.sqrt(dist_sq)
      depth = r - dist
      if dist > 0.000001
        nx = -dx / dist
        ny = -dy / dist
      else
        nx = -1.0
        ny = 0.0
      end

      Hit.new(depth, nx, ny, nx * depth, ny * depth, point.center_x, point.center_y)
    end

    # 点 vs 等倍矩形 (回転・角丸対応 SDF 方式)
    # @api private
    def self.penetration_point_rect(point, rect, dx, dy)
      __penetration_point_or_circle_rect(point.center_x, point.center_y, 0.0, rect, dx, dy)
    end

    # 真円 vs 矩形 (回転・角丸対応 SDF 方式)
    # @api private
    def self.penetration_circle_rect(circle, rect, dx, dy)
      __penetration_point_or_circle_rect(circle.center_x, circle.center_y, circle.effective_radius, rect, dx, dy)
    end

    # 点・円 vs 矩形の共通 SDF 押し出し計算
    def self.__penetration_point_or_circle_rect(shape_x, shape_y, shape_r, rect, dx, dy)
      ldx = dx * rect.cos + dy * rect.sin
      ldy = -dx * rect.sin + dy * rect.cos

      sign_x = ldx >= 0.0 ? 1.0 : -1.0
      sign_y = ldy >= 0.0 ? 1.0 : -1.0
      abs_x = ldx >= 0.0 ? ldx : -ldx
      abs_y = ldy >= 0.0 ? ldy : -ldy

      cw = rect.core_half_w
      ch = rect.core_half_h
      total_r = rect.radius + shape_r

      qx = abs_x - cw
      qy = abs_y - ch

      if qx > 0.0 && qy > 0.0
        d_sq = qx * qx + qy * qy
        return nil if d_sq >= total_r * total_r
        d = Math.sqrt(d_sq)
        depth = total_r - d
        lnx = -sign_x * (qx / d)
        lny = -sign_y * (qy / d)
      elsif qx > 0.0
        return nil if qx >= total_r
        depth = total_r - qx
        lnx = -sign_x
        lny = 0.0
      elsif qy > 0.0
        return nil if qy >= total_r
        depth = total_r - qy
        lnx = 0.0
        lny = -sign_y
      else
        # 内部に埋まっている場合: 最も浅い辺の外側へ
        if qx > qy
          depth = -qx + total_r
          lnx = -sign_x
          lny = 0.0
        else
          depth = -qy + total_r
          lnx = 0.0
          lny = -sign_y
        end
      end

      nx = lnx * rect.cos - lny * rect.sin
      ny = lnx * rect.sin + lny * rect.cos

      if shape_r > 0.0
        cx = shape_x - nx * (shape_r - depth * 0.5)
        cy = shape_y - ny * (shape_r - depth * 0.5)
      else
        cx = shape_x
        cy = shape_y
      end

      Hit.new(depth, nx, ny, nx * depth, ny * depth, cx, cy)
    end

    # OBB vs OBB の 4軸 SAT 押し出し
    # @api private
    def self.penetration_obb_obb(a, b, dx, dy)
      cos_rel = b.cos * a.cos + b.sin * a.sin
      sin_rel = b.sin * a.cos - b.cos * a.sin
      c = cos_rel >= 0.0 ? cos_rel : -cos_rel
      s = sin_rel >= 0.0 ? sin_rel : -sin_rel

      min_overlap = 1.0e30
      best_nx = 0.0
      best_ny = 0.0

      # 軸 1: a.X (法線: [a.cos, a.sin])
      p1 = dx * a.cos + dy * a.sin
      r1 = a.half_w + b.half_w * c + b.half_h * s
      p1_abs = p1 >= 0.0 ? p1 : -p1
      o1 = r1 - p1_abs
      return nil if o1 <= 0.0
      if o1 < min_overlap
        min_overlap = o1
        sign = p1 >= 0.0 ? -1.0 : 1.0
        best_nx = a.cos * sign
        best_ny = a.sin * sign
      end

      # 軸 2: a.Y (法線: [-a.sin, a.cos])
      p2 = -dx * a.sin + dy * a.cos
      r2 = a.half_h + b.half_w * s + b.half_h * c
      p2_abs = p2 >= 0.0 ? p2 : -p2
      o2 = r2 - p2_abs
      return nil if o2 <= 0.0
      if o2 < min_overlap
        min_overlap = o2
        sign = p2 >= 0.0 ? -1.0 : 1.0
        best_nx = -a.sin * sign
        best_ny = a.cos * sign
      end

      # 軸 3: b.X (法線: [b.cos, b.sin])
      p3 = dx * b.cos + dy * b.sin
      r3 = b.half_w + a.half_w * c + a.half_h * s
      p3_abs = p3 >= 0.0 ? p3 : -p3
      o3 = r3 - p3_abs
      return nil if o3 <= 0.0
      if o3 < min_overlap
        min_overlap = o3
        sign = p3 >= 0.0 ? -1.0 : 1.0
        best_nx = b.cos * sign
        best_ny = b.sin * sign
      end

      # 軸 4: b.Y (法線: [-b.sin, b.cos])
      p4 = -dx * b.sin + dy * b.cos
      r4 = b.half_h + a.half_w * s + a.half_h * c
      p4_abs = p4 >= 0.0 ? p4 : -p4
      o4 = r4 - p4_abs
      return nil if o4 <= 0.0
      if o4 < min_overlap
        min_overlap = o4
        sign = p4 >= 0.0 ? -1.0 : 1.0
        best_nx = -b.sin * sign
        best_ny = b.cos * sign
      end

      # 接触点 (面 vs 頂点を正確に判定して真の接触点を導出)
      cx, cy = calculate_contact_point(a, b, best_nx, best_ny, min_overlap)

      Hit.new(min_overlap, best_nx, best_ny, best_nx * min_overlap, best_ny * min_overlap, cx, cy)
    end

    # 多角形・楕円等を含む汎用 2D SAT 押し出し
    # @api private
    def self.penetration_generic_sat(shape_a, shape_b, dx, dy)
      if shape_a.shape_type == TYPE_POINT
        return penetration_point_generic(shape_a, shape_b, dx, dy)
      elsif shape_b.shape_type == TYPE_POINT
        hit = penetration_point_generic(shape_b, shape_a, -dx, -dy)
        return hit ? hit.flipped : nil
      end

      needs_gjk_verify =
        (shape_a.shape_type == TYPE_RECT && shape_a.is_rounded) ||
        (shape_b.shape_type == TYPE_RECT && shape_b.is_rounded) ||
        (shape_a.shape_type == TYPE_CIRCLE && !shape_a.is_true_circle) ||
        (shape_b.shape_type == TYPE_CIRCLE && !shape_b.is_true_circle)
      if needs_gjk_verify
        return nil unless gjk(shape_a, shape_b, dx, dy, dx * dx + dy * dy)
      end

      axes = collect_sat_axes(shape_a, shape_b)
      return nil if axes.empty?

      min_overlap = 1.0e30
      best_nx = 0.0
      best_ny = 0.0

      ab_dx = shape_a.center_x - shape_b.center_x
      ab_dy = shape_a.center_y - shape_b.center_y

      axes.each do |axis|
        ax = axis[0]
        ay = axis[1]

        min_a, max_a = project_shape(ax, ay, shape_a)
        min_b, max_b = project_shape(ax, ay, shape_b)

        overlap = (max_a < max_b ? max_a : max_b) - (min_a > min_b ? min_a : min_b)
        return nil if overlap <= 0.0

        if overlap < min_overlap
          min_overlap = overlap
          ab_dot = ab_dx * ax + ab_dy * ay
          if ab_dot < 0.0
            best_nx = -ax
            best_ny = -ay
          else
            best_nx = ax
            best_ny = ay
          end
        end
      end

      # 接触点 (面 vs 頂点を正確に判定して真の接触点を導出)
      cx, cy = calculate_contact_point(shape_a, shape_b, best_nx, best_ny, min_overlap)

      Hit.new(min_overlap, best_nx, best_ny, best_nx * min_overlap, best_ny * min_overlap, cx, cy)
    end

    # 点 vs 汎用凸形状 (多角形・楕円・非等倍矩形) の押し出しベクトル算出
    # @api private
    def self.penetration_point_generic(pt, shape, dx, dy)
      return nil unless gjk(pt, shape, dx, dy, dx * dx + dy * dy)

      axes = collect_sat_axes(pt, shape)
      return nil if axes.empty?

      px = pt.center_x
      py = pt.center_y
      min_overlap = 1.0e30
      best_nx = 0.0
      best_ny = 0.0

      axes.each do |axis|
        ax = axis[0]
        ay = axis[1]
        p_d = px * ax + py * ay
        min_b, max_b = project_shape(ax, ay, shape)

        d_min = p_d - min_b
        d_max = max_b - p_d
        return nil if d_min <= 0.0 || d_max <= 0.0

        if d_min < d_max
          if d_min < min_overlap
            min_overlap = d_min
            best_nx = -ax
            best_ny = -ay
          end
        else
          if d_max < min_overlap
            min_overlap = d_max
            best_nx = ax
            best_ny = ay
          end
        end
      end

      Hit.new(min_overlap, best_nx, best_ny, best_nx * min_overlap, best_ny * min_overlap, px, py)
    end

    # 接触点導出 (法線コーン摂動により、どちらが「面 (Reference)」でどちらが「角 (Incident)」かを幾何学的に判定)
    # @api private
    def self.calculate_contact_point(shape_a, shape_b, nx, ny, depth)
      # 微小回転 (約 2.5度: cos=0.999048, sin=0.043619)
      cw_nx = nx * 0.999048 + ny * 0.043619
      cw_ny = -nx * 0.043619 + ny * 0.999048
      ccw_nx = nx * 0.999048 - ny * 0.043619
      ccw_ny = nx * 0.043619 + ny * 0.999048

      # 物体 A (法線 -n 方向) の接触面の幅 (面なら幅が大きく、角なら 0 に近い)
      p_a_cw = shape_a.support(-cw_nx, -cw_ny)
      p_a_cw_x = p_a_cw[0]
      p_a_cw_y = p_a_cw[1]
      p_a_ccw = shape_a.support(-ccw_nx, -ccw_ny)
      dx_a = p_a_cw_x - p_a_ccw[0]
      dy_a = p_a_cw_y - p_a_ccw[1]
      span_a = dx_a * dx_a + dy_a * dy_a

      # 物体 B (法線 +n 方向) の接触面の幅
      p_b_cw = shape_b.support(cw_nx, cw_ny)
      p_b_cw_x = p_b_cw[0]
      p_b_cw_y = p_b_cw[1]
      p_b_ccw = shape_b.support(ccw_nx, ccw_ny)
      dx_b = p_b_cw_x - p_b_ccw[0]
      dy_b = p_b_cw_y - p_b_ccw[1]
      span_b = dx_b * dx_b + dy_b * dy_b

      half_d = depth * 0.5

      if span_b < span_a - 4.0
        # 物体 B の方がより鋭い角 (Incident Vertex: 物体 B の角が物体 A の面に刺さっている)
        pb = shape_b.support(nx, ny)
        [pb[0] - nx * half_d, pb[1] - ny * half_d]
      elsif span_a < span_b - 4.0
        # 物体 A の方がより鋭い角 (Incident Vertex: 物体 A の角が物体 B の面に刺さっている)
        pa = shape_a.support(-nx, -ny)
        [pa[0] + nx * half_d, pa[1] + ny * half_d]
      else
        # ほぼ同等 (面同士または点同士)
        pa = shape_a.support(-nx, -ny)
        pa_x = pa[0]
        pa_y = pa[1]
        pb = shape_b.support(nx, ny)
        [(pa_x + pb[0]) * 0.5, (pa_y + pb[1]) * 0.5]
      end
    end

    # @api private
    def self.project_shape(axis_x, axis_y, shape)
      if shape.shape_type == TYPE_CIRCLE && shape.is_true_circle
        project_circle(axis_x, axis_y, shape)
      elsif ((shape.shape_type == TYPE_RECT && !shape.is_rounded) || shape.shape_type == TYPE_POLYGON) && shape.world_vertices
        project_polygon(axis_x, axis_y, shape.world_vertices)
      else
        # 楕円・角丸矩形などの一般的な凸形状 (サポート写像による厳密射影)
        p_max = shape.support(axis_x, axis_y)
        p_max_x = p_max[0]
        p_max_y = p_max[1]
        p_min = shape.support(-axis_x, -axis_y)
        d_max = axis_x * p_max_x + axis_y * p_max_y
        d_min = axis_x * p_min[0] + axis_y * p_min[1]
        d_min > d_max ? [d_max, d_min] : [d_min, d_max]
      end
    end

    def self.__rounded_rect_core_corners(rect)
      cx = rect.center_x
      cy = rect.center_y
      chw = rect.core_half_w
      chh = rect.core_half_h
      m00 = rect.m00
      m01 = rect.m01
      m10 = rect.m10
      m11 = rect.m11
      [
        [cx + (m00 * -chw + m01 * -chh), cy + (m10 * -chw + m11 * -chh)],
        [cx + (m00 * chw  + m01 * -chh), cy + (m10 * chw  + m11 * -chh)],
        [cx + (m00 * chw  + m01 * chh),  cy + (m10 * chw  + m11 * chh)],
        [cx + (m00 * -chw + m01 * chh),  cy + (m10 * -chw + m11 * chh)]
      ]
    end

    def self.__push_point_pair_axes(axes, pts_a, pts_b)
      pts_a.each do |pa|
        pts_b.each do |pb|
          ax = pb[0] - pa[0]
          ay = pb[1] - pa[1]
          l = Math.sqrt(ax * ax + ay * ay)
          axes << [ax / l, ay / l] if l > 0.000001
        end
      end
    end

    # @api private
    def self.collect_sat_axes(shape_a, shape_b)
      axes = []
      verts_a = (shape_a.shape_type == TYPE_RECT || shape_a.shape_type == TYPE_POLYGON) ? shape_a.world_vertices : nil
      verts_b = (shape_b.shape_type == TYPE_RECT || shape_b.shape_type == TYPE_POLYGON) ? shape_b.world_vertices : nil

      # エッジ法線
      if verts_a
        len = verts_a.length
        len.times do |i|
          p1 = verts_a[i]
          p2 = verts_a[(i + 1) % len]
          nx = -(p2[1] - p1[1])
          ny = p2[0] - p1[0]
          l = Math.sqrt(nx * nx + ny * ny)
          axes << [nx / l, ny / l] if l > 0.000001
        end
      end

      if verts_b
        len = verts_b.length
        len.times do |i|
          p1 = verts_b[i]
          p2 = verts_b[(i + 1) % len]
          nx = -(p2[1] - p1[1])
          ny = p2[0] - p1[0]
          l = Math.sqrt(nx * nx + ny * ny)
          axes << [nx / l, ny / l] if l > 0.000001
        end
      end

      # 角丸矩形の芯隅 (円弧コーナー) 向けの分離軸
      rounded_a = shape_a.shape_type == TYPE_RECT && shape_a.is_rounded
      rounded_b = shape_b.shape_type == TYPE_RECT && shape_b.is_rounded
      if rounded_a || rounded_b
        core_a = rounded_a ? __rounded_rect_core_corners(shape_a) : (verts_a || [[shape_a.center_x, shape_a.center_y]])
        core_b = rounded_b ? __rounded_rect_core_corners(shape_b) : (verts_b || [[shape_b.center_x, shape_b.center_y]])
        __push_point_pair_axes(axes, core_a, core_b)
      end

      # 頂点から中心への軸 (円・楕円・点とポリゴン)
      if (shape_a.shape_type == TYPE_CIRCLE || shape_a.shape_type == TYPE_POINT) && verts_b
        verts_b.each do |v|
          vx = v[0] - shape_a.center_x
          vy = v[1] - shape_a.center_y
          l = Math.sqrt(vx * vx + vy * vy)
          axes << [vx / l, vy / l] if l > 0.000001
        end
      end
      if (shape_b.shape_type == TYPE_CIRCLE || shape_b.shape_type == TYPE_POINT) && verts_a
        verts_a.each do |v|
          vx = v[0] - shape_b.center_x
          vy = v[1] - shape_b.center_y
          l = Math.sqrt(vx * vx + vy * vy)
          axes << [vx / l, vy / l] if l > 0.000001
        end
      end

      # 楕円の主軸 (長軸・短軸)
      [shape_a, shape_b].each do |s|
        if s.shape_type == TYPE_CIRCLE && !s.is_true_circle
          rad = s.angle * (Math::PI / 180.0)
          c = Math.cos(rad)
          sn = Math.sin(rad)
          axes << [c, sn]
          axes << [-sn, c]
        end
      end

      # 中心間軸
      dx = shape_b.center_x - shape_a.center_x
      dy = shape_b.center_y - shape_a.center_y
      dist = Math.sqrt(dx * dx + dy * dy)
      axes << [dx / dist, dy / dist] if dist > 0.000001

      axes
    end

    # @api private
    def self.project_polygon(axis_x, axis_y, verts)
      return [0.0, 0.0] if verts.empty?
      min = axis_x * verts[0][0] + axis_y * verts[0][1]
      max = min
      i = 1
      len = verts.length
      while i < len
        dot = axis_x * verts[i][0] + axis_y * verts[i][1]
        min = dot if dot < min
        max = dot if dot > max
        i += 1
      end
      [min, max]
    end

    # @api private
    def self.project_circle(axis_x, axis_y, circle)
      center_dot = axis_x * circle.center_x + axis_y * circle.center_y
      r = circle.effective_radius
      [center_dot - r, center_dot + r]
    end

    # ファクトリメソッド
    # 円 / 楕円 (ry を省略した場合は真円)
    #
    # - `x` (`Float`): 配置 X 座標
    # - `y` (`Float`): 配置 Y 座標
    # - `rx` (`Float`): X 半径（真円の場合は共通半径）
    # - `ry` (`Float`): Y 半径（省略時は `rx`）
    # - `angle` (`Float`): 回転角度（度数法）
    # - `scale_x` (`Float`): X 方向倍率
    # - `scale_y` (`Float`): Y 方向倍率
    # - `offset_x` (`Float`): ローカル X オフセット
    # - `offset_y` (`Float`): ローカル Y オフセット
    # - `anchor` (`Symbol`, `Array<Float>`): 配置基準アンカー
    # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
    # - 戻り値: `Zenoo::Collision::Circle`
    def self.circle(x, y, rx, ry = rx, angle: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :center, pivot: :center, at: :center, parent: nil)
      Circle.new(x, y, rx, ry, angle: angle, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
    end

    # 矩形 / 角丸矩形
    #
    # - `x` (`Float`): 配置 X 座標
    # - `y` (`Float`): 配置 Y 座標
    # - `w` (`Float`): 幅
    # - `h` (`Float`): 高さ
    # - `angle` (`Float`): 回転角度（度数法）
    # - `radius` (`Float`): 角丸半径（ピクセル）
    # - `scale_x` (`Float`): X 方向倍率
    # - `scale_y` (`Float`): Y 方向倍率
    # - `offset_x` (`Float`): ローカル X オフセット
    # - `offset_y` (`Float`): ローカル Y オフセット
    # - `anchor` (`Symbol`, `Array<Float>`): 配置基準アンカー
    # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
    # - 戻り値: `Zenoo::Collision::Rect`
    def self.rect(x, y, w, h, angle: 0.0, radius: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :top_left, pivot: :center, at: :center, parent: nil)
      Rect.new(x, y, w, h, angle: angle, radius: radius, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
    end

    # 点
    #
    # - `x` (`Float`): 配置 X 座標
    # - `y` (`Float`): 配置 Y 座標
    # - `angle` (`Float`): 回転角度（度数法）
    # - `scale_x` (`Float`): X 方向倍率
    # - `scale_y` (`Float`): Y 方向倍率
    # - `offset_x` (`Float`): ローカル X オフセット
    # - `offset_y` (`Float`): ローカル Y オフセット
    # - `anchor` (`Symbol`, `Array<Float>`): 配置基準アンカー
    # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
    # - 戻り値: `Zenoo::Collision::Point`
    def self.point(x, y, angle: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :top_left, pivot: :center, at: :center, parent: nil)
      Point.new(x, y, angle: angle, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
    end

    # 太さを持つ直線 / 線分 (角丸なしの OBB: 端面は直角)
    #
    # - `x1` (`Float`): 始点 X 座標
    # - `y1` (`Float`): 始点 Y 座標
    # - `x2` (`Float`): 終点 X 座標
    # - `y2` (`Float`): 終点 Y 座標
    # - `width` (`Float`): 線分の太さ（ピクセル）
    # - 戻り値: `Zenoo::Collision::Rect`
    def self.line(x1, y1, x2, y2, width = 1.0)
      dx = x2.to_f - x1.to_f
      dy = y2.to_f - y1.to_f
      len = Math.sqrt(dx * dx + dy * dy)
      ang = Math.atan2(dy, dx) * (180.0 / Math::PI)
      cx = (x1.to_f + x2.to_f) * 0.5
      cy = (y1.to_f + y2.to_f) * 0.5
      Rect.new(cx, cy, len, width.to_f, angle: ang, radius: 0.0, anchor: :center, pivot: :center)
    end

    # セグメント (両端が半円のカプセル形状: 角丸矩形 Rect に統合)
    #
    # - `x1` (`Float`): 始点 X 座標
    # - `y1` (`Float`): 始点 Y 座標
    # - `x2` (`Float`): 終点 X 座標
    # - `y2` (`Float`): 終点 Y 座標
    # - `r` (`Float`): カプセル半径（ピクセル）
    # - 戻り値: `Zenoo::Collision::Rect`
    def self.segment(x1, y1, x2, y2, r)
      dx = x2.to_f - x1.to_f
      dy = y2.to_f - y1.to_f
      len = Math.sqrt(dx * dx + dy * dy)
      ang = Math.atan2(dy, dx) * (180.0 / Math::PI)
      cx = (x1.to_f + x2.to_f) * 0.5
      cy = (y1.to_f + y2.to_f) * 0.5
      rad = r.to_f
      Rect.new(cx, cy, len + rad * 2.0, rad * 2.0, angle: ang, radius: rad, anchor: :center, pivot: :center)
    end

    # 多角形
    #
    # - `vertices` (`Array<Array<Float>>`): ローカル頂点配列 `[[x0, y0], ...]`（凸多角形）
    # - `x` (`Float`): 配置 X 座標
    # - `y` (`Float`): 配置 Y 座標
    # - `angle` (`Float`): 回転角度（度数法）
    # - `scale_x` (`Float`): X 方向倍率
    # - `scale_y` (`Float`): Y 方向倍率
    # - `offset_x` (`Float`): ローカル X オフセット
    # - `offset_y` (`Float`): ローカル Y オフセット
    # - `anchor` (`Symbol`, `Array<Float>`): 配置基準アンカー
    # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点
    # - 戻り値: `Zenoo::Collision::Polygon`
    def self.polygon(vertices, x: 0.0, y: 0.0, angle: 0.0, scale_x: 1.0, scale_y: 1.0, offset_x: 0.0, offset_y: 0.0, anchor: :center, pivot: :center, at: :center, parent: nil)
      Polygon.new(vertices, x: x, y: y, angle: angle, scale_x: scale_x, scale_y: scale_y, offset_x: offset_x, offset_y: offset_y, anchor: anchor, pivot: pivot, at: at, parent: parent)
    end

    # ====================================================
    # 空間ハッシュ (Spatial Hash) ワークスペース
    # ====================================================
    # 大量オブジェクトの総当たり・ブロードフェーズを O(N) で高速処理する内部バッファ。
    # 配列プール機構により、毎フレームの Array / Hash 生成をゼロに抑えて再利用します。
    # Spinel / Clang 最適化のため ensure は一切使用せず、フラットなシーケンシャル制御と
    # while ループで構築されています。
    # @api private
    class SpatialWorkspace
      STRIDE = 4000
      HALF_STRIDE = 2000
      OFFSETS = [1, 4001, 4000, 3999].freeze

      def initialize
        @cell_size = 64.0
        @inv_cell = 1.0 / 64.0
        @grid = {}
        @cell_pool = []
        @active_codes = []
        @multi_set = {}
        @seen_pairs = {}
        @hash_pool = []
      end

      def prepare(cell_size)
        clear if @active_codes.length > 0
        cs = (cell_size || 64.0).to_f
        cs = 8.0 if cs < 8.0
        @cell_size = cs
        @inv_cell = 1.0 / cs
      end

      def clear
        codes = @active_codes
        grid = @grid
        pool = @cell_pool
        i = 0
        len = codes.length
        while i < len
          arr = grid[codes[i]]
          if arr
            arr.clear
            pool.push(arr)
          end
          i += 1
        end
        grid.clear
        codes.clear
        @multi_set.clear
        unless @seen_pairs.empty?
          hash_pool = @hash_pool
          @seen_pairs.each_value do |sub|
            sub.clear
            hash_pool.push(sub)
          end
          @seen_pairs.clear
        end
      end

      # 対象要素 (`Sprite` または `Collision::Shape`) を空間ハッシュへ登録
      def build(group)
        items = group.is_a?(Array) ? group : [group]
        n = items.length
        inv = @inv_cell
        cs = @cell_size
        half_cs = cs * 0.5
        grid = @grid
        pool = @cell_pool
        codes = @active_codes
        multi_set = @multi_set
        i = 0
        while i < n
          item = items[i]
          i += 1
          next unless item
          next if item.vanished?

          # 高速座標・半径取得
          if item.is_a?(Sprite)
            c = item.collider
            ch = item.children
            if c && (ch.nil? || ch.empty?)
              x = c.center_x
              y = c.center_y
              r = c.bounding_radius
            else
              sp_bounds = [1.0e30, 1.0e30, -1.0e30, -1.0e30, false]
              __expand_sprite_xy_bounds(item, sp_bounds)
              next unless sp_bounds[4]
              x = (sp_bounds[0] + sp_bounds[2]) * 0.5
              y = (sp_bounds[1] + sp_bounds[3]) * 0.5
              hx = (sp_bounds[2] - sp_bounds[0]) * 0.5
              hy = (sp_bounds[3] - sp_bounds[1]) * 0.5
              r = Math.hypot(hx, hy)
            end
          else
            c = item.collider
            next unless c
            x = c.center_x
            y = c.center_y
            r = c.bounding_radius
          end

          cx = (x * inv).floor + HALF_STRIDE
          cy = (y * inv).floor + HALF_STRIDE
          code = cy * STRIDE + cx

          # インライン追加 (メソッド呼び出しオーバーヘッド排除)
          arr = grid[code]
          unless arr
            arr = pool.pop || []
            grid[code] = arr
            codes.push(code)
          end
          arr.push(item)

          # セル半幅を超える大型オブジェクトは周囲セルにも登録し、重複排除対象にする
          if r > half_cs
            multi_set[item] = true
            min_gx = ((x - r) * inv).floor + HALF_STRIDE
            max_gx = ((x + r) * inv).floor + HALF_STRIDE
            min_gy = ((y - r) * inv).floor + HALF_STRIDE
            max_gy = ((y + r) * inv).floor + HALF_STRIDE

            gy = min_gy
            while gy <= max_gy
              gx = min_gx
              while gx <= max_gx
                if gx != cx || gy != cy
                  c_code = gy * STRIDE + gx
                  c_arr = grid[c_code]
                  unless c_arr
                    c_arr = pool.pop || []
                    grid[c_code] = c_arr
                    codes.push(c_code)
                  end
                  c_arr.push(item)
                end
                gx += 1
              end
              gy += 1
            end
          end
        end
      end

      def __pair_seen?(e1, e2)
        id1 = e1.object_id
        id2 = e2.object_id
        if id1 > id2
          tmp = id1
          id1 = id2
          id2 = tmp
        end
        sub = @seen_pairs[id1]
        unless sub
          sub = @hash_pool.pop || {}
          @seen_pairs[id1] = sub
        end
        return true if sub[id2]
        sub[id2] = true
        false
      end

      # 近傍ペア列挙 (ブロードフェーズ)
      def each_pair
        return unless block_given?
        codes_len = @active_codes.length
        c_idx = 0
        offsets = OFFSETS
        multi_set = @multi_set
        has_multi = !multi_set.empty?

        while c_idx < codes_len
          code = @active_codes[c_idx]
          c_idx += 1
          cell_items = @grid[code]
          next unless cell_items
          c_len = cell_items.length
          next if c_len == 0

          # 1. 同一セル内のペア
          i = 0
          while i < c_len
            e1 = cell_items[i]
            i += 1
            if !e1.vanished?
              j = i
              while j < c_len
                e2 = cell_items[j]
                j += 1
                next if e1.equal?(e2)
                if !e2.vanished?
                  if has_multi && (multi_set.key?(e1) || multi_set.key?(e2))
                    next if __pair_seen?(e1, e2)
                  end
                  yield(e1, e2)
                  break if e1.vanished?
                end
              end
            end
          end

          # 2. 隣接4セルとのペア
          k = 0
          while k < 4
            off = offsets[k]
            k += 1
            neighbor = @grid[code + off]
            next unless neighbor
            n_len = neighbor.length
            next if n_len == 0
            i = 0
            while i < c_len
              e1 = cell_items[i]
              i += 1
              if !e1.vanished?
                j = 0
                while j < n_len
                  e2 = neighbor[j]
                  j += 1
                  next if e1.equal?(e2)
                  if !e2.vanished?
                    if has_multi && (multi_set.key?(e1) || multi_set.key?(e2))
                      next if __pair_seen?(e1, e2)
                    end
                    yield(e1, e2)
                    break if e1.vanished?
                  end
                end
              end
            end
          end
        end
      end

      def __expand_sprite_xy_bounds(sprite, bounds)
        if (c = sprite.collider)
          c.update_cache if c.dirty?
          cr = c.bounding_radius
          cx = c.center_x
          cy = c.center_y
          bounds[0] = cx - cr if (cx - cr) < bounds[0]
          bounds[1] = cy - cr if (cy - cr) < bounds[1]
          bounds[2] = cx + cr if (cx + cr) > bounds[2]
          bounds[3] = cy + cr if (cy + cr) > bounds[3]
          bounds[4] = true
        end
        if (ch = sprite.children) && !ch.empty?
          i = 0
          len = ch.length
          while i < len
            child = ch[i]
            __expand_sprite_xy_bounds(child, bounds) if child && !child.vanished?
            i += 1
          end
        end
      end

      # 衝突判定込みペア列挙 (ナローフェーズ)
      def each_collision
        hits = block_given? ? nil : []
        each_pair do |e1, e2|
          if Collision.__check_pair(e1, e2)
            if block_given?
              yield(e1, e2)
            else
              hits.push([e1, e2])
            end
          end
        end
        hits
      end

      # めり込み量 (MTV) 計算込みペア列挙
      def each_penetration
        hits = block_given? ? nil : []
        each_pair do |e1, e2|
          hit = Collision.__penetration_pair(e1, e2)
          if hit
            if block_given?
              yield(e1, e2, hit)
            else
              hits.push([e1, e2, hit])
            end
          end
        end
        hits
      end
    end

    @spatial_workspace = SpatialWorkspace.new

    # 空間ハッシュによる近傍ペア列挙 (ブロードフェーズ)
    # ensure を使用せず、Clang 最適化を阻害しないシーケンシャル実行
    #
    # - `group` (`Array<Sprite, Collision::Shape>`): 判定対象オブジェクトの配列（独自オブジェクトは `vanished?`, `collider` が必要）
    # - `cell_size` (`Float`): 空間ハッシュのグリッドセル幅（ピクセル）
    # - ブロック引数 (`a, b`): 近傍候補ペアごとに呼ばれる
    def self.each_pair_spatial(group, cell_size: 64.0, &block)
      ws = @spatial_workspace
      ws.prepare(cell_size)
      ws.build(group)
      res = ws.each_pair(&block)
      ws.clear
      res
    end

    # 空間ハッシュによる一括衝突判定 (ナローフェーズ幾何チェック込み)
    #
    # - `group` (`Array<Sprite, Collision::Shape>`): 判定対象オブジェクトの配列（独自オブジェクトは `vanished?`, `collider`, `collide?` が必要）
    # - `cell_size` (`Float`): 空間ハッシュのグリッドセル幅（ピクセル）
    # - ブロック引数 (`a, b`): 衝突ペアごとに呼ばれる（指定時は `nil` を返す）
    # - 戻り値: `Array<Array>` | `nil`（ブロック省略時は `[[a, b], ...]`）
    def self.check_spatial(group, cell_size: 64.0, &block)
      ws = @spatial_workspace
      ws.prepare(cell_size)
      ws.build(group)
      res = ws.each_collision(&block)
      ws.clear
      res
    end

    # 空間ハッシュによる一括めり込み量 (MTV) 判定
    #
    # - `group` (`Array<Sprite, Collision::Shape>`): 判定対象オブジェクトの配列（独自オブジェクトは `vanished?`, `collider`, `penetration` が必要）
    # - `cell_size` (`Float`): 空間ハッシュのグリッドセル幅（ピクセル）
    # - ブロック引数 (`a, b, hit`): 衝突ペアと `Hit` ごとに呼ばれる（指定時は `nil` を返す）
    # - 戻り値: `Array<Array>` | `nil`（ブロック省略時は `[[a, b, hit], ...]`）
    def self.penetration_spatial(group, cell_size: 64.0, &block)
      ws = @spatial_workspace
      ws.prepare(cell_size)
      ws.build(group)
      res = ws.each_penetration(&block)
      ws.clear
      res
    end
  end
end
