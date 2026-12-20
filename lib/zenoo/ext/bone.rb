# frozen_string_literal: true

require_relative 'tween'

module Zenoo
  # ====================================================================
  # 2D ボーン（関節ノード）& インバースキネマティクス (IK) クラス
  # 画像やコライダーを持たない軽量・純粋な 2D 関節階層ノードとして機能します。
  # `(x, y)` がそのまま親ボーンからの相対オフセットおよび自身の回転中心（関節点）になり、
  # `apply_to(sprite)` で任意の `Sprite` 等へワールド姿勢（位置・角度・スケール）を同期できます。
  # ====================================================================
  class Bone
    include Zenoo::Tweenable

    EMPTY_CHILDREN = [].freeze

    def x; @x; end                               # X 座標（親がある場合は親からの相対座標）
    def y; @y; end                               # Y 座標（親がある場合は親からの相対座標）
    def angle; @angle; end                       # 回転角度（度数法・時計回り）
    def scale_x; @scale_x; end                   # X 方向の拡大倍率
    def scale_y; @scale_y; end                   # Y 方向の拡大倍率
    def name; @name; end                         # ボーンの識別名 (`Symbol | String | nil`)
    def name=(v); @name = v; end                 # ボーンの識別名を設定します
    def length; @length; end                     # ボーンの長さ（ピクセル）
    def length=(v); @length = v.to_f; end        # ボーンの長さを設定します
    def parent; @parent; end                     # 親ボーン (`Bone | nil`)

    # 2D ボーン（関節ノード）を生成する
    #
    # - `x` (`Float`): 親からの相対 X オフセット（またはワールド X 座標）
    # - `y` (`Float`): 親からの相対 Y オフセット（またはワールド Y 座標）
    # - `angle:` (`Float`): 初期回転角（度数法）
    # - `length:` (`Float`): ボーンの長さ（ピクセル）
    # - `name:` (`Symbol`, `String`, `nil`): 識別名
    # - `parent:` (`Bone`, `nil`): 親ボーン
    # - `scale_x:` (`Float`): X 方向倍率
    # - `scale_y:` (`Float`): Y 方向倍率
    def initialize(x = 0.0, y = 0.0, angle: 0.0, length: 0.0, name: nil, parent: nil,
                   scale_x: 1.0, scale_y: 1.0)
      @x = x.to_f
      @y = y.to_f
      @angle = angle.to_f
      @scale_x = scale_x.to_f
      @scale_y = scale_y.to_f
      @name = name
      @length = length.to_f
      @parent = nil
      @children = nil
      @vanished = false

      @world_dirty = true
      @world_x = @x
      @world_y = @y
      @world_angle = @angle
      @world_scale_x = @scale_x
      @world_scale_y = @scale_y
      @world_cos = 1.0
      @world_sin = 0.0

      self.parent = parent if parent
    end

    def x=(v)
      vf = v.to_f
      return if @x == vf
      @x = vf
      dirty_world!
    end

    def y=(v)
      vf = v.to_f
      return if @y == vf
      @y = vf
      dirty_world!
    end

    def angle=(v)
      vf = v.to_f
      return if @angle == vf
      @angle = vf
      dirty_world!
    end

    def scale_x=(v)
      vf = v.to_f
      return if @scale_x == vf
      @scale_x = vf
      dirty_world!
    end

    def scale_y=(v)
      vf = v.to_f
      return if @scale_y == vf
      @scale_y = vf
      dirty_world!
    end

    def scale
      @scale_x
    end

    def scale=(v)
      vf = v.to_f
      return if @scale_x == vf && @scale_y == vf
      @scale_x = vf
      @scale_y = vf
      dirty_world!
    end

    # 親ボーンを設定または解除します
    def parent=(new_parent)
      return if @parent.equal?(new_parent)
      if new_parent
        cur = new_parent
        while cur
          raise ArgumentError, "Circular bone parent hierarchy detected" if cur.equal?(self)
          cur = cur.parent
        end
      end
      @parent.remove_child(self) if @parent
      @parent = new_parent
      @parent.__add_child_internal(self) if @parent
      dirty_world!
    end

    # 子ボーン配列を返します
    #
    # - 戻り値: `Array<Bone>`
    def children
      @children || EMPTY_CHILDREN
    end

    # 子ボーンを追加します
    def add_child(child)
      return child unless child
      child.parent = self
      child
    end

    # 子ボーンを削除します
    def remove_child(child)
      return nil unless child && @children
      if @children.delete(child)
        child.__clear_parent_internal
      end
      child
    end

    # @api private
    def __add_child_internal(child)
      @children ||= []
      @children << child unless @children.include?(child)
    end

    # @api private
    def __clear_parent_internal
      @parent = nil
      dirty_world!
    end

    # ルート親ボーンを返します
    #
    # - 戻り値: `Bone`
    def root
      cur = self
      while (p = cur.parent)
        cur = p
      end
      cur
    end

    # @api private
    def world_dirty?
      @world_dirty
    end

    # @api private
    def dirty_world!
      return if @world_dirty
      @world_dirty = true
      if (ch = @children)
        i = 0
        len = ch.length
        while i < len
          ch[i].dirty_world!
          i += 1
        end
      end
    end

    # @api private
    def update_world_transform
      @world_dirty = false
      if (p = @parent)
        p.update_world_transform if p.world_dirty?
        p_wx = p.world_x
        p_wy = p.world_y
        p_sx = p.world_scale_x
        p_sy = p.world_scale_y
        p_cos = p.world_cos
        p_sin = p.world_sin

        slx = @x * p_sx
        sly = @y * p_sy
        @world_x = p_wx + slx * p_cos - sly * p_sin
        @world_y = p_wy + slx * p_sin + sly * p_cos
        @world_scale_x = p_sx * @scale_x
        @world_scale_y = p_sy * @scale_y
        @world_angle = (p_sx * p_sy < 0.0) ? (p.world_angle - @angle) : (p.world_angle + @angle)
      else
        @world_x = @x
        @world_y = @y
        @world_scale_x = @scale_x
        @world_scale_y = @scale_y
        @world_angle = @angle
      end

      if @world_angle == 0.0
        @world_cos = 1.0
        @world_sin = 0.0
      else
        rad = @world_angle * (Math::PI / 180.0)
        @world_cos = Math.cos(rad)
        @world_sin = Math.sin(rad)
      end
    end

    def world_x
      update_world_transform if @world_dirty
      @world_x
    end

    def world_y
      update_world_transform if @world_dirty
      @world_y
    end

    def world_angle
      update_world_transform if @world_dirty
      @world_angle
    end

    def world_scale_x
      update_world_transform if @world_dirty
      @world_scale_x
    end

    def world_scale_y
      update_world_transform if @world_dirty
      @world_scale_y
    end

    def world_cos
      update_world_transform if @world_dirty
      @world_cos
    end

    def world_sin
      update_world_transform if @world_dirty
      @world_sin
    end

    # 親ボーンの回転分を自動相殺してワールド角度（度数法）を直接設定します
    #
    # - `deg` (`Float`): 目標ワールド角度（度数法）
    def world_angle=(deg)
      if (p = @parent)
        if p.world_scale_x * p.world_scale_y < 0.0
          self.angle = p.world_angle - deg.to_f
        else
          self.angle = deg.to_f - p.world_angle
        end
      else
        self.angle = deg.to_f
      end
    end

    # このボーンのワールド姿勢（位置・角度・スケール）を任意の対象オブジェクト（`Sprite` 等）へ反映します
    #
    # - `target` (`Sprite`, `Object`): `x=`, `y=`, `angle=`, `scale_x=`, `scale_y=` を持つ対象
    # - 戻り値: `target`
    def apply_to(target)
      update_world_transform if @world_dirty
      target.x = @world_x
      target.y = @world_y
      target.angle = @world_angle
      target.scale_x = @world_scale_x
      target.scale_y = @world_scale_y
      target
    end

    # Tween および子ボーン階層を更新します
    def update
      return if @vanished
      update_tweens
      if (ch = @children)
        snapshot = ch.dup
        i = 0
        len = snapshot.length
        while i < len
          c = snapshot[i]
          c.update unless c.vanished?
          i += 1
        end
      end
    end

    # ボーンを消滅させ、Tween 停止および子ボーンへの再帰消滅を行います
    def vanish!
      return if @vanished
      if (p = @parent)
        p.remove_child(self)
      end
      __vanish_recursive
    end

    # @api private
    def __vanish_recursive
      return if @vanished
      @vanished = true
      kill_tweens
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

    def vanished?
      @vanished
    end

    # ボーン先端のワールド座標 (length が設定されている場合、または子ボーンがある場合)
    #
    # - 戻り値: `Array<Float>`（`[x, y]`）
    def tip_world_pos
      wx = world_x
      wy = world_y
      if @length > 0.0001
        len = @length * world_scale_x
        [wx + len * world_cos, wy + len * world_sin]
      elsif (ch_list = @children) && !ch_list.empty?
        ch = ch_list[0]
        [ch.world_x, ch.world_y]
      else
        [wx, wy]
      end
    end

    # ボーン先端のワールド X 座標を返す
    #
    # - 戻り値: `Float`
    def tip_world_x
      wx = world_x
      if @length > 0.0001
        wx + (@length * world_scale_x) * world_cos
      elsif (ch_list = @children) && !ch_list.empty?
        ch_list[0].world_x
      else
        wx
      end
    end

    # ボーン先端のワールド Y 座標を返す
    #
    # - 戻り値: `Float`
    def tip_world_y
      wy = world_y
      if @length > 0.0001
        wy + (@length * world_scale_x) * world_sin
      elsif (ch_list = @children) && !ch_list.empty?
        ch_list[0].world_y
      else
        wy
      end
    end

    # ====================================================================
    # 階層・チェーン構築ヘルパー
    # ====================================================================

    # 親ノードから直列につながるボーン配列を一括生成します
    #
    # - `parent` (`Bone`, `nil`): 起点となる親ボーン
    # - `lengths` (`Array<Float>`): 各ボーンの長さ配列（例: `[85.0, 85.0, 30.0]`）
    # - `x:` (`Float`): 先頭ボーンの初期 X オフセット
    # - `y:` (`Float`): 先頭ボーンの初期 Y オフセット
    # - `angle:` (`Float`): 先頭ボーンの初期角度（度数法）
    # - `name_prefix:` (`String`, `nil`): ボーン名プレフィックス（`prefix_0`, `prefix_1`, ... を設定）
    # - 戻り値: `Array<Zenoo::Bone>`
    def self.chain(parent, lengths, x: 0.0, y: 0.0, angle: 0.0, name_prefix: nil)
      bones = []
      cur_parent = parent
      prev_len = 0.0
      i = 0
      n = lengths.length
      while i < n
        len = lengths[i].to_f
        bx = (i == 0) ? x.to_f : prev_len
        by = (i == 0) ? y.to_f : 0.0
        b_ang = (i == 0) ? angle.to_f : 0.0
        b_name = name_prefix ? "#{name_prefix}_#{i}" : nil
        b = Bone.new(bx, by, angle: b_ang, length: len, parent: cur_parent, name: b_name)
        bones << b
        cur_parent = b
        prev_len = len
        i += 1
      end
      bones
    end

    # ====================================================================
    # インバースキネマティクス (IK) ソルバー
    # ====================================================================

    # 2ボーンIKの角度（度数法）を余弦定理で算出します
    #
    # - `x0` (`Float`): 根元（肩・股関節）のワールド X 座標
    # - `y0` (`Float`): 根元のワールド Y 座標
    # - `tx` (`Float`): 目標（手首・足首）のワールド X 座標
    # - `ty` (`Float`): 目標のワールド Y 座標
    # - `len1` (`Float`): 第1ボーン（上腕・太もも）の長さ
    # - `len2` (`Float`): 第2ボーン（前腕・すね）の長さ
    # - `bend:` (`Float`): 関節の曲がる向き（`+1.0` または `-1.0`）
    # - 戻り値: `Array<Float>`（`[upper_world_deg, lower_local_deg]`）
    def self.calc_two_bone(x0, y0, tx, ty, len1, len2, bend: 1.0)
      dx = tx.to_f - x0.to_f
      dy = ty.to_f - y0.to_f
      dist = Math.sqrt(dx * dx + dy * dy)

      l1 = len1.to_f.abs
      l2 = len2.to_f.abs
      return [Math.atan2(dy, dx) * (180.0 / Math::PI), 0.0] if l1 <= 0.0001 || l2 <= 0.0001

      max_dist = l1 + l2 - 0.001
      min_dist = (l1 - l2).abs + 0.001
      return [Math.atan2(dy, dx) * (180.0 / Math::PI), 0.0] if min_dist > max_dist

      dist = dist.clamp(min_dist, max_dist)

      base_angle = Math.atan2(dy, dx)

      cos_alpha = ((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist)).clamp(-1.0, 1.0)
      alpha = Math.acos(cos_alpha)

      cos_beta = ((l1 * l1 + l2 * l2 - dist * dist) / (2.0 * l1 * l2)).clamp(-1.0, 1.0)
      beta = Math.acos(cos_beta)

      b_dir = bend.to_f
      upper_rad = base_angle - b_dir * alpha
      lower_rad = b_dir * (Math::PI - beta)

      [upper_rad * (180.0 / Math::PI), lower_rad * (180.0 / Math::PI)]
    end

    # 2つのボーン (upper, lower) に対して2ボーンIKを計算し、回転角を直接適用します
    #
    # - `upper` (`Bone`): 第1ボーン（太もも・上腕）
    # - `lower` (`Bone`): 第2ボーン（すね・前腕）
    # - `tx` (`Float`): 目標ワールド X 座標
    # - `ty` (`Float`): 目標ワールド Y 座標
    # - `bend:` (`Float`): 関節の曲がる向き（`+1.0`: 膝・前曲がり, `-1.0`: 肘・後ろ曲がり）
    # - `tip_bone:` (`Bone`, `nil`): 先端の第3ボーン（足首・手首等）
    # - `tip_angle:` (`Float`, `nil`): `tip_bone` に維持したいワールド角度（度数法）
    # - 戻り値: `Array<Float>`（`[upper_world_deg, lower_local_deg]`）
    def self.solve_two_bone(upper, lower, tx, ty, bend: 1.0, tip_bone: nil, tip_angle: nil)
      x0 = upper.world_x
      y0 = upper.world_y
      len1 = upper.length * upper.world_scale_x.abs
      len2 = lower.length * lower.world_scale_x.abs

      u_deg, l_deg = calc_two_bone(x0, y0, tx, ty, len1, len2, bend: bend)
      upper.world_angle = (upper.world_scale_x < 0.0) ? (u_deg + 180.0) : u_deg
      lower.world_angle = (lower.world_scale_x < 0.0) ? (u_deg + l_deg + 180.0) : (u_deg + l_deg)

      if tip_bone && tip_angle
        tip_bone.world_angle = tip_angle.to_f
      end
      [u_deg, l_deg]
    end

    # 自身を第1ボーン、lower を第2ボーンとして2ボーンIKを解決します
    #
    # - `lower` (`Bone`): 第2ボーン
    # - `tx` (`Float`): 目標ワールド X 座標
    # - `ty` (`Float`): 目標ワールド Y 座標
    # - `bend:` (`Float`): 関節の曲がる向き（`+1.0` または `-1.0`）
    # - `tip_bone:` (`Bone`, `nil`): 先端の第3ボーン
    # - `tip_angle:` (`Float`, `nil`): 先端ボーンのワールド角度（度数法）
    # - 戻り値: `Array<Float>`（`[upper_world_deg, lower_local_deg]`）
    def solve_two_bone(lower, tx, ty, bend: 1.0, tip_bone: nil, tip_angle: nil)
      Bone.solve_two_bone(self, lower, tx, ty, bend: bend, tip_bone: tip_bone, tip_angle: tip_angle)
    end

    # 多関節ボーン配列に対して FABRIK (Forward And Backward Reaching IK) を実行し、
    # 各ボーンの回転角度を一括更新します（触手・尻尾・多関節アーム等）
    #
    # - `bones` (`Array<Bone>`): 直列に並んだ `Bone` 配列
    # - `tx` (`Float`): 先端が目指す目標ワールド X 座標
    # - `ty` (`Float`): 先端が目指す目標ワールド Y 座標
    # - `iterations:` (`Integer`): 反復計算回数（デフォルト: 4）
    # - 戻り値: `Array<Bone>`（`bones`）
    def self.solve_fabrik(bones, tx, ty, iterations: 4)
      n = bones.length
      return bones if n == 0

      root = bones[0]
      root_x = root.world_x
      root_y = root.world_y

      # 各関節の現在ワールド座標 (n + 1 個) と各セグメント長を収集
      px = Array.new(n + 1, 0.0)
      py = Array.new(n + 1, 0.0)
      lens = Array.new(n, 0.0)
      total_len = 0.0

      i = 0
      while i < n
        b = bones[i]
        px[i] = b.world_x
        py[i] = b.world_y
        seg_l = (b.length * b.world_scale_x).abs
        seg_l = 1.0 if seg_l <= 0.0001
        lens[i] = seg_l
        total_len += seg_l
        i += 1
      end
      last_b = bones[n - 1]
      px[n] = last_b.tip_world_x
      py[n] = last_b.tip_world_y

      # 目標が最大リーチより遠い場合は、ポッピング（急激な直線化）を防ぐため最大リーチ円周上へクランプ
      dx = tx.to_f - root_x
      dy = ty.to_f - root_y
      dist_sq = dx * dx + dy * dy
      max_reach = total_len - 0.001
      eff_tx = tx.to_f
      eff_ty = ty.to_f
      if dist_sq > max_reach * max_reach && dist_sq > 0.000001
        scale = max_reach / Math.sqrt(dist_sq)
        eff_tx = root_x + dx * scale
        eff_ty = root_y + dy * scale
      end

      # FABRIK 反復計算
      iter = 0
      while iter < iterations
        # 1. Backward Reaching (先端から根元へ)
        px[n] = eff_tx
        py[n] = eff_ty
        j = n - 1
        while j >= 0
          vx = px[j] - px[j + 1]
          vy = py[j] - py[j + 1]
          d = Math.sqrt(vx * vx + vy * vy)
          d = 0.0001 if d < 0.0001
          inv = lens[j] / d
          px[j] = px[j + 1] + vx * inv
          py[j] = py[j + 1] + vy * inv
          j -= 1
        end

        # 2. Forward Reaching (根元から先端へ)
        px[0] = root_x
        py[0] = root_y
        j = 0
        while j < n
          vx = px[j + 1] - px[j]
          vy = py[j + 1] - py[j]
          d = Math.sqrt(vx * vx + vy * vy)
          d = 0.0001 if d < 0.0001
          inv = lens[j] / d
          px[j + 1] = px[j] + vx * inv
          py[j + 1] = py[j] + vy * inv
          j += 1
        end

        iter += 1
      end

      # 算出された関節点座標から各ボーンの回転角を更新
      i = 0
      while i < n
        vx = px[i + 1] - px[i]
        vy = py[i + 1] - py[i]
        w_deg = Math.atan2(vy, vx) * (180.0 / Math::PI)
        b = bones[i]
        b.world_angle = (b.world_scale_x < 0.0) ? (w_deg + 180.0) : w_deg
        i += 1
      end

      bones
    end

    # ====================================================================
    # 接地調停・プロシージャル歩行アシスト（応用ヘルパー）
    # ====================================================================

    # 2足キャラクターの左右の足先ターゲット (tx1, ty1), (tx2, ty2) に対して、
    # 膝が伸びきらない (max_reach) かつ潰れすぎない (min_reach) ための
    # 理想の腰座標と骨盤の傾き [hip_x, hip_y, hip_angle] を算出します
    #
    # - `base_x` (`Float`): 基準となる腰 X 座標
    # - `base_y` (`Float`): 基準となる腰 Y 座標
    # - `tx1` (`Float`): 左足ターゲット X 座標
    # - `ty1` (`Float`): 左足ターゲット Y 座標
    # - `tx2` (`Float`): 右足ターゲット X 座標
    # - `ty2` (`Float`): 右足ターゲット Y 座標
    # - `hip_spacing:` (`Float`): 左右股関節の片側オフセット幅
    # - `max_reach:` (`Float`): 脚の最大リーチ長
    # - `min_reach:` (`Float`): 脚の最小リーチ長
    # - `tilt_ratio:` (`Float`): 地面傾斜に対する骨盤の傾き追従率
    # - 戻り値: `Array<Float>`（`[hip_x, hip_y, hip_angle]`）
    def self.calc_pelvis(base_x, base_y, tx1, ty1, tx2, ty2,
                         hip_spacing: 16.0, max_reach: 145.0, min_reach: 50.0, tilt_ratio: 0.65)
      mid_foot_x = (tx1 + tx2) * 0.5
      foot_dx = tx2 - tx1
      foot_dy = ty2 - ty1
      ground_slope_deg = foot_dx.abs > 0.001 ? Math.atan2(foot_dy, foot_dx) * (180.0 / Math::PI) : 0.0
      hip_angle = ground_slope_deg * tilt_ratio

      max_x_offset = max_reach * 0.65
      hip_x = base_x.to_f.clamp(mid_foot_x - max_x_offset, mid_foot_x + max_x_offset)
      hip_y = base_y.to_f

      hl_x = hip_x - hip_spacing
      hr_x = hip_x + hip_spacing

      # 1. 足の突っ張り（突き上げ）: 足元が高すぎて膝が潰れそうなとき腰を持ち上げる
      if min_reach > 0.0
        dist_1 = Math.hypot(tx1 - hl_x, ty1 - hip_y)
        if dist_1 < min_reach
          dx = (hl_x - tx1).abs
          dy_needed = Math.sqrt([min_reach * min_reach - dx * dx, 4.0].max)
          hip_y = [hip_y, ty1 - dy_needed].min
        end

        dist_2 = Math.hypot(tx2 - hr_x, ty2 - hip_y)
        if dist_2 < min_reach
          dx = (hr_x - tx2).abs
          dy_needed = Math.sqrt([min_reach * min_reach - dx * dx, 4.0].max)
          hip_y = [hip_y, ty2 - dy_needed].min
        end
      end

      # 2. 足の引っ張り（引き下げ）: 足元が遠すぎて届かないとき腰を引き下げる
      dist_1 = Math.hypot(tx1 - hl_x, ty1 - hip_y)
      if dist_1 > max_reach
        dx = [(hl_x - tx1).abs, [max_reach - 1.0, 0.0].max].min
        dy_max = Math.sqrt([max_reach * max_reach - dx * dx, 0.0].max)
        hip_y = [hip_y, ty1 - dy_max].max
      end

      dist_2 = Math.hypot(tx2 - hr_x, ty2 - hip_y)
      if dist_2 > max_reach
        dx = [(hr_x - tx2).abs, [max_reach - 1.0, 0.0].max].min
        dy_max = Math.sqrt([max_reach * max_reach - dx * dx, 0.0].max)
        hip_y = [hip_y, ty2 - dy_max].max
      end

      [hip_x, hip_y, hip_angle]
    end

    # フットスライド（足滑り）を起こさないプロシージャル歩行の1歩分の足先オフセットを算出します
    # サイクル前半 (0..180度) は地面と完全一致する等速直線移動、後半 (180..360度) は上空へ弧を描いて前方へ復帰します
    #
    # - `phase` (`Float`): 歩行フェーズ角（度数法）
    # - `stride:` (`Float`): 振り幅（片道ストライド半径、ピクセル）
    # - `lift:` (`Float`): 足を上げる高さ（ピクセル）
    # - 戻り値: `Array`（`[offset_x, offset_y, grounded]`、`grounded` は接地中 `true`）
    def self.step_offset(phase, stride: 50.0, lift: 25.0)
      u = (phase.to_f / 360.0) % 1.0
      u += 1.0 if u < 0.0

      if u < 0.5
        # 接地フェーズ (Stance: 0.0 -> 0.5): 前方(+stride)から後方(-stride)へ等速直線移動
        t = u * 2.0
        ox = stride * (1.0 - 2.0 * t)
        [ox, 0.0, true]
      else
        # 空中フェーズ (Swing: 0.5 -> 1.0): 後方(-stride)から前方(+stride)へ弧を描いて移動
        s = (u - 0.5) * 2.0
        ox = -stride * Math.cos(s * Math::PI)
        oy = -Math.sin(s * Math::PI) * lift
        [ox, oy, false]
      end
    end

    # ====================================================================
    # ボーン描画ヘルパー (SDF カプセル・テーパーチェーン・デバッグ骨格)
    # ====================================================================

    # 単体ボーンをSDF丸端カプセル（＋オプションのコア発光ライン＆関節サークル）として描画します
    #
    # - `width:` (`Float`): カプセル外側の太さ（ピクセル）
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 外側カラー
    # - `core_width:` (`Float`): 中心発光ラインの太さ（`0.0` で非表示）
    # - `core_color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 中心発光ラインの色
    # - `joint_radius:` (`Float`): 根元関節サークルの半径（`0.0` で非表示）
    # - `joint_color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 関節サークルの色
    # - `joint_border_width:` (`Float`): 関節サークルの枠線幅
    # - `joint_border_color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 関節サークルの枠線色
    # - `camera:` (`Boolean`): カメラ変換の追従有無
    # - `z:` (`Float`): 描画深度 Z
    def draw_capsule(width: 12.0, color: :white, core_width: 0.0, core_color: nil,
                     joint_radius: 0.0, joint_color: nil, joint_border_width: 2.0, joint_border_color: nil,
                     camera: true, z: 0.0)
      wx = world_x
      wy = world_y
      tx = tip_world_x
      ty = tip_world_y

      Window.draw_line(wx, wy, tx, ty, color: color, width: width, cap: :round, camera: camera, z: z) if width > 0.0
      if core_color && core_width > 0.0
        Window.draw_line(wx, wy, tx, ty, color: core_color, width: core_width, cap: :round, camera: camera, z: z)
      end
      if joint_radius > 0.0
        j_col = joint_color || color
        b_col = joint_border_color || core_color
        b_w = b_col ? joint_border_width : 0.0
        Window.draw_circle(wx, wy, joint_radius, color: j_col, border_width: b_w, border_color: b_col, camera: camera, z: z)
      end
    end

    # ボーン配列（チェーン）を根元から先端へ向けて太さが変化するカプセル列として一括描画します
    # メカの腕・脚から、有機的な触手・尻尾まで幅広く表現できます
    #
    # - `bones` (`Array<Bone>`): 描画するボーン配列
    # - `width:` (`Float`, `nil`): 全ボーン共通の固定幅（指定時は `start_width`/`end_width` を上書き）
    # - `start_width:` (`Float`): 根元ボーンの幅
    # - `end_width:` (`Float`): 先端ボーンの幅
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 外側カラー
    # - `core_ratio:` (`Float`): 幅に対する中心発光ライン幅の比率
    # - `core_color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 中心発光ラインの色
    # - `joint_radius:` (`Float`, `nil`): 関節サークルの半径（省略時は `joint_color` 指定時に太さ比で自動決定）
    # - `joint_color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 関節サークルの色
    # - `joint_border_color:` (`Color`, `Symbol`, `Array<Integer>`, `nil`): 関節サークルの枠線色
    # - `camera:` (`Boolean`): カメラ変換の追従有無
    # - `z:` (`Float`): 描画深度 Z
    def self.draw_chain(bones, width: nil, start_width: 16.0, end_width: 8.0,
                        color: :white, core_ratio: 0.0, core_color: nil,
                        joint_radius: nil, joint_color: nil, joint_border_color: nil,
                        camera: true, z: 0.0)
      n = bones.length
      return if n == 0

      w0 = (width || start_width).to_f
      w1 = (width || end_width).to_f

      i = 0
      while i < n
        b = bones[i]
        t = n > 1 ? (i.to_f / (n - 1).to_f) : 0.0
        cur_w = w0 + (w1 - w0) * t
        c_w = (core_color && core_ratio > 0.0) ? [cur_w * core_ratio, 1.5].max : 0.0
        j_r = if joint_radius
                joint_radius.to_f
              elsif joint_color
                cur_w * 0.45
              else
                0.0
              end

        b.draw_capsule(
          width: cur_w,
          color: color,
          core_width: c_w,
          core_color: core_color,
          joint_radius: j_r,
          joint_color: joint_color,
          joint_border_color: joint_border_color,
          camera: camera,
          z: z
        )
        i += 1
      end
    end

    # ボーンおよび子ボーン階層のデバッグ可視化描画
    #
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): ボーン線分の色
    # - `joint_color:` (`Color`, `Symbol`, `Array<Integer>`): 関節点の色
    # - `width:` (`Float`): ボーン線分の太さ
    # - `joint_radius:` (`Float`): 関節点の半径
    # - `recursive:` (`Boolean`): 子ボーンも再帰的に描画するか
    # - `camera:` (`Boolean`): カメラ変換の追従有無
    # - `z:` (`Float`): 描画深度 Z
    def draw_debug(color: :cyan, joint_color: :yellow, width: 3.0, joint_radius: 5.0, recursive: true, camera: true, z: 1000.0)
      wx = world_x
      wy = world_y

      if (ch_list = @children) && !ch_list.empty?
        if @length > 0.0001
          tx, ty = tip_world_pos
          Window.draw_line(wx, wy, tx, ty, color: color, width: width, cap: :round, camera: camera, z: z) if width > 0.0
          Window.draw_circle(tx, ty, joint_radius * 0.7, color: color, camera: camera, z: z + 0.01)
        end
        i = 0
        while i < ch_list.length
          ch = ch_list[i]
          i += 1
          next unless ch.is_a?(Bone)
          cwx = ch.world_x
          cwy = ch.world_y
          if @length <= 0.0001
            Window.draw_line(wx, wy, cwx, cwy, color: color, width: width, cap: :round, camera: camera, z: z) if width > 0.0
          else
            Window.draw_line(wx, wy, cwx, cwy, color: [180, 180, 220, 120], width: width * 0.6, cap: :round, camera: camera, z: z - 0.01) if width > 0.0
          end
          if recursive
            ch.draw_debug(color: color, joint_color: joint_color, width: width, joint_radius: joint_radius, recursive: true, camera: camera, z: z)
          end
        end
      elsif @length > 0.0001
        tx, ty = tip_world_pos
        Window.draw_line(wx, wy, tx, ty, color: color, width: width, cap: :round, camera: camera, z: z) if width > 0.0
        Window.draw_circle(tx, ty, joint_radius * 0.7, color: color, camera: camera, z: z + 0.01)
      end

      Window.draw_circle(wx, wy, joint_radius, color: joint_color, border_color: :black, border_width: 1.5, camera: camera, z: z + 0.02)
    end

    # ボーン配列または単体ボーンをデバッグ可視化描画する
    #
    # - `bones` (`Array<Bone>`, `Bone`): 描画対象のボーン配列またはボーン
    # - `kwargs` (`Hash`): `Bone#draw_debug` へ渡す描画オプション
    def self.draw_debug(bones, **kwargs)
      if bones.is_a?(Array)
        i = 0
        len = bones.length
        while i < len
          b = bones[i]
          b.draw_debug(**kwargs, recursive: false) if b.is_a?(Bone)
          i += 1
        end
      elsif bones.is_a?(Bone)
        bones.draw_debug(**kwargs)
      end
    end
  end
end

Bone = Zenoo::Bone
