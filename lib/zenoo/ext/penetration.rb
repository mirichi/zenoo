# frozen_string_literal: true

require_relative '../collision'
require_relative '../sprite'

module Zenoo
  # ====================================================================
  # 衝突めり込み量・押し出しベクトル（MTV）＆接触点算出拡張
  # (`require 'zenoo/ext/penetration'`)
  #
  # - `Collision::Hit`: めり込み深さ・法線・押し出し量・接触点・衝突部位オブジェクト
  # - `Collision.penetration` / `Collision.penetration_all`: 2形状または配列の SAT / SDF 押し出し判定
  # - `Collision::Shape#penetration`: 図形インスタンスからの押し出し判定
  # - `Sprite#penetration` / `Sprite#penetrations` / `Sprite#push_out_of` / `Sprite.penetration`:
  #   スプライト（階層部位対応）のめり込み判定および壁ずり押し出し
  # ====================================================================
  module Collision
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

      # 物体 B 側を押し戻す X 移動量を返す (`-push_x`)
      #
      # - 戻り値: `Float`
      def push_b_x; -@push_x; end

      # 物体 B 側を押し戻す Y 移動量を返す (`-push_y`)
      #
      # - 戻り値: `Float`
      def push_b_y; -@push_y; end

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

    class Shape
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
    end

    # @api private
    def self.__penetration_pair(item_a, item_b)
      item_a.penetration(item_b)
    end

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

    # @api private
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

    # @api private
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

    # @api private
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

      cx = a.center_x - nx * (a.effective_radius - depth * 0.5)
      cy = a.center_y - ny * (a.effective_radius - depth * 0.5)

      Hit.new(depth, nx, ny, nx * depth, ny * depth, cx, cy)
    end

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

    # @api private
    def self.penetration_point_rect(point, rect, dx, dy)
      __penetration_point_or_circle_rect(point.center_x, point.center_y, 0.0, rect, dx, dy)
    end

    # @api private
    def self.penetration_circle_rect(circle, rect, dx, dy)
      __penetration_point_or_circle_rect(circle.center_x, circle.center_y, circle.effective_radius, rect, dx, dy)
    end

    # @api private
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

    # @api private
    def self.penetration_obb_obb(a, b, dx, dy)
      cos_rel = b.cos * a.cos + b.sin * a.sin
      sin_rel = b.sin * a.cos - b.cos * a.sin
      c = cos_rel >= 0.0 ? cos_rel : -cos_rel
      s = sin_rel >= 0.0 ? sin_rel : -sin_rel

      min_overlap = 1.0e30
      best_nx = 0.0
      best_ny = 0.0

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

      cx, cy = calculate_contact_point(a, b, best_nx, best_ny, min_overlap)

      Hit.new(min_overlap, best_nx, best_ny, best_nx * min_overlap, best_ny * min_overlap, cx, cy)
    end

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

      cx, cy = calculate_contact_point(shape_a, shape_b, best_nx, best_ny, min_overlap)

      Hit.new(min_overlap, best_nx, best_ny, best_nx * min_overlap, best_ny * min_overlap, cx, cy)
    end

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

    # @api private
    def self.calculate_contact_point(shape_a, shape_b, nx, ny, depth)
      cw_nx = nx * 0.999048 + ny * 0.043619
      cw_ny = -nx * 0.043619 + ny * 0.999048
      ccw_nx = nx * 0.999048 - ny * 0.043619
      ccw_ny = nx * 0.043619 + ny * 0.999048

      p_a_cw = shape_a.support(-cw_nx, -cw_ny)
      p_a_cw_x = p_a_cw[0]
      p_a_cw_y = p_a_cw[1]
      p_a_ccw = shape_a.support(-ccw_nx, -ccw_ny)
      dx_a = p_a_cw_x - p_a_ccw[0]
      dy_a = p_a_cw_y - p_a_ccw[1]
      span_a = dx_a * dx_a + dy_a * dy_a

      p_b_cw = shape_b.support(cw_nx, cw_ny)
      p_b_cw_x = p_b_cw[0]
      p_b_cw_y = p_b_cw[1]
      p_b_ccw = shape_b.support(ccw_nx, ccw_ny)
      dx_b = p_b_cw_x - p_b_ccw[0]
      dy_b = p_b_cw_y - p_b_ccw[1]
      span_b = dx_b * dx_b + dy_b * dy_b

      half_d = depth * 0.5

      if span_b < span_a - 4.0
        pb = shape_b.support(nx, ny)
        [pb[0] - nx * half_d, pb[1] - ny * half_d]
      elsif span_a < span_b - 4.0
        pa = shape_a.support(-nx, -ny)
        [pa[0] + nx * half_d, pa[1] + ny * half_d]
      else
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
        p_max = shape.support(axis_x, axis_y)
        p_max_x = p_max[0]
        p_max_y = p_max[1]
        p_min = shape.support(-axis_x, -axis_y)
        d_max = axis_x * p_max_x + axis_y * p_max_y
        d_min = axis_x * p_min[0] + axis_y * p_min[1]
        d_min > d_max ? [d_max, d_min] : [d_min, d_max]
      end
    end

    # @api private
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

    # @api private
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

      rounded_a = shape_a.shape_type == TYPE_RECT && shape_a.is_rounded
      rounded_b = shape_b.shape_type == TYPE_RECT && shape_b.is_rounded
      if rounded_a || rounded_b
        core_a = rounded_a ? __rounded_rect_core_corners(shape_a) : (verts_a || [[shape_a.center_x, shape_a.center_y]])
        core_b = rounded_b ? __rounded_rect_core_corners(shape_b) : (verts_b || [[shape_b.center_x, shape_b.center_y]])
        __push_point_pair_axes(axes, core_a, core_b)
      end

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

      [shape_a, shape_b].each do |s|
        if s.shape_type == TYPE_CIRCLE && !s.is_true_circle
          rad = s.angle * (Math::PI / 180.0)
          c = Math.cos(rad)
          sn = Math.sin(rad)
          axes << [c, sn]
          axes << [-sn, c]
        end
      end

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
  end

  class Sprite
    # 衝突めり込み量・押し出しベクトルを取得 (MTV: 自身または子スプライトの中で最深のめり込みを検出)
    # 返却される `Collision::Hit` の `part_a` / `part_b` から衝突した部位を取得できます。
    #
    # - `other` (`Sprite`, `Collision::Shape`, `nil`): 判定対象（独自オブジェクトは `vanished?`, `collider` が必要）
    # - 戻り値: `Collision::Hit`, `nil` 衝突している場合は押し出しベクトル情報、非衝突時は `nil`
    def penetration(other)
      return nil if @__zen_vanished || other.nil? || other.vanished?

      best = nil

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

    # スプライト同士・配列同士の一括めり込み量 (MTV) 判定
    #
    # - `group_a` (`Sprite`, `Array<Sprite>`): 判定対象グループ A
    # - `group_b` (`Sprite`, `Array<Sprite>`, `nil`): 判定対象グループ B（省略時は `group_a` 内の自己判定）
    # - `&block`: 衝突ごとに `|a, b, hit|` で呼ばれるブロック
    def self.penetration(group_a, group_b = nil, &block)
      Collision.penetration_all(group_a, group_b, &block)
    end
  end
end
