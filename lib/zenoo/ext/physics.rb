# frozen_string_literal: true

require_relative '../sprite'
require_relative 'penetration'
require_relative 'tilemap'

module Zenoo
  # ====================================================
  # Zenoo::Physics - 即時モード 2D 剛体物理エンジン
  # ====================================================
  # ワールドや剛体クラスを保持せず、毎フレームの衝突情報 (Hit) と
  # 物性パラメータから、反映すべき移動・速度・回転の差分/新値を
  # ステートレスに計算する即時モード物理モジュール。
  module Physics
    DEG_TO_RAD = Math::PI / 180.0
    RAD_TO_DEG = 180.0 / Math::PI

    # ====================================================
    # 物理応答結果オブジェクト
    # ====================================================
    # 1体の物理応答計算結果を保持するオブジェクト
    class Response
      def push_x; @push_x; end                     # めり込み解消の X 押し出し量（ピクセル）
      def push_x=(v); @push_x = v; end             # めり込み解消の X 押し出し量を設定します
      def push_y; @push_y; end                     # めり込み解消の Y 押し出し量（ピクセル）
      def push_y=(v); @push_y = v; end             # めり込み解消の Y 押し出し量を設定します
      def vx; @vx; end                             # 応答後の X 速度（ピクセル/フレーム）
      def vx=(v); @vx = v; end                     # 応答後の X 速度を設定します
      def vy; @vy; end                             # 応答後の Y 速度（ピクセル/フレーム）
      def vy=(v); @vy = v; end                     # 応答後の Y 速度を設定します
      def omega; @omega; end                       # 応答後の角速度（度/フレーム）
      def omega=(v); @omega = v; end               # 応答後の角速度を設定します
      def d_angle; @d_angle; end                   # 位置補正に伴う角度変化量（度）
      def d_angle=(v); @d_angle = v; end           # 位置補正に伴う角度変化量を設定します
      def impact; @impact; end                     # 衝突の強さ指標
      def impact=(v); @impact = v; end             # 衝突の強さ指標を設定します
      def normal_impulse; @normal_impulse; end     # 法線方向インパルス
      def normal_impulse=(v); @normal_impulse = v; end # 法線方向インパルスを設定します
      def tangent_impulse; @tangent_impulse; end   # 接線（摩擦）方向インパルス
      def tangent_impulse=(v); @tangent_impulse = v; end # 接線（摩擦）方向インパルスを設定します
      def hit; @hit; end                           # 元となった衝突結果 (`Zenoo::Collision::Hit | nil`)
      def hit=(v); @hit = v; end                   # 元となった衝突結果を設定します

      # 物理応答結果オブジェクトを生成する
      #
      # - `push_x` (`Float`): めり込み解消の X 押し出し量
      # - `push_y` (`Float`): めり込み解消の Y 押し出し量
      # - `vx` (`Float`): 応答後の X 速度（ピクセル/フレーム）
      # - `vy` (`Float`): 応答後の Y 速度（ピクセル/フレーム）
      # - `omega` (`Float`): 応答後の角速度（度/フレーム）
      # - `d_angle` (`Float`): 位置補正に伴う角度変化量（度）
      # - `impact` (`Float`): 衝突の強さ指標
      # - `normal_impulse` (`Float`): 法線方向インパルス
      # - `tangent_impulse` (`Float`): 接線（摩擦）方向インパルス
      # - `hit` (`Zenoo::Collision::Hit`, `nil`): 元となった衝突結果
      def initialize(push_x: 0.0, push_y: 0.0, vx: 0.0, vy: 0.0, omega: 0.0, d_angle: 0.0, impact: 0.0, normal_impulse: 0.0, tangent_impulse: 0.0, hit: nil)
        @push_x = push_x.to_f
        @push_y = push_y.to_f
        @vx = vx.to_f
        @vy = vy.to_f
        @omega = omega.to_f
        @d_angle = d_angle.to_f
        @impact = impact.to_f
        @normal_impulse = normal_impulse.to_f
        @tangent_impulse = tangent_impulse.to_f
        @hit = hit
      end

      # 位置と速度・角速度・角度への反映ショートカット
      #
      # - `target` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`): 反映先の剛体オブジェクト（`PhysicsSprite` 以外は変更せず `self` を返す）
      # - 戻り値: `self`
      def apply_to(target)
        return self unless target.is_a?(PhysicsSprite)
        target.x += @push_x
        target.y += @push_y
        target.angle += @d_angle if @d_angle != 0.0
        target.vx = @vx
        target.vy = @vy
        target.omega = @omega
        self
      end

      def inspect
        "#<Zenoo::Physics::Response push=[#{@push_x.round(3)}, #{@push_y.round(3)}] v=[#{@vx.round(2)}, #{@vy.round(2)}] omega=#{@omega.round(2)} d_angle=#{@d_angle.round(2)} impact=#{@impact.round(2)}>"
      end
    end

    # ====================================================
    # 2体衝突物理応答結果オブジェクト
    # ====================================================
    # 2体間の物理応答計算結果（物体 A / B それぞれの `Response`）を保持するオブジェクト
    class PairResponse
      def a; @a; end           # 物体 A の物理応答結果 (`Zenoo::Physics::Response`)
      def a=(v); @a = v; end   # 物体 A の物理応答結果を設定します
      def b; @b; end           # 物体 B の物理応答結果 (`Zenoo::Physics::Response`)
      def b=(v); @b = v; end   # 物体 B の物理応答結果を設定します
      def impact; @impact; end # 衝突の強さ指標
      def impact=(v); @impact = v; end # 衝突の強さ指標を設定します
      def hit; @hit; end       # 元となった衝突結果 (`Zenoo::Collision::Hit | nil`)
      def hit=(v); @hit = v; end # 元となった衝突結果を設定します

      # 2体衝突の物理応答結果オブジェクトを生成する
      #
      # - `a` (`Zenoo::Physics::Response`): 物体 A の応答結果
      # - `b` (`Zenoo::Physics::Response`): 物体 B の応答結果
      # - `impact` (`Float`): 衝突の強さ指標
      # - `hit` (`Zenoo::Collision::Hit`, `nil`): 元となった衝突結果
      def initialize(a, b, impact: 0.0, hit: nil)
        @a = a
        @b = b
        @impact = impact.to_f
        @hit = hit
      end

      # 2つのターゲットに一括反映
      #
      # - `target_a` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`): 物体 A
      # - `target_b` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`): 物体 B
      # - 戻り値: `self`
      def apply_to(target_a, target_b)
        @a.apply_to(target_a)
        @b.apply_to(target_b)
        self
      end

      def inspect
        "#<Zenoo::Physics::PairResponse impact=#{@impact.round(2)}\n  a: #{@a.inspect}\n  b: #{@b.inspect}>"
      end
    end

    # ====================================================
    # 慣性モーメント (Moment of Inertia) 計算ヘルパー
    # ====================================================

    # 矩形の慣性モーメント (質量中心まわり)
    # I = (1/12) * m * (w^2 + h^2)
    #
    # - `width` (`Float`): 矩形の幅（ピクセル）
    # - `height` (`Float`): 矩形の高さ（ピクセル）
    # - `mass` (`Float`): 質量
    # - 戻り値: `Float`
    def self.inertia_rect(width, height, mass: 1.0)
      m = mass.to_f
      w = width.to_f
      h = height.to_f
      (1.0 / 12.0) * m * (w * w + h * h)
    end

    # 円の慣性モーメント
    # I = (1/2) * m * r^2
    #
    # - `radius` (`Float`): 円の半径（ピクセル）
    # - `mass` (`Float`): 質量
    # - 戻り値: `Float`
    def self.inertia_circle(radius, mass: 1.0)
      m = mass.to_f
      r = radius.to_f
      0.5 * m * (r * r)
    end

    # Shape または Sprite から慣性モーメントを自動推定
    #
    # - `shape_or_sprite` (`Zenoo::Collision::Shape`, `Sprite`, `nil`): 推定元の形状またはスプライト
    # - `mass` (`Float`): 質量
    # - 戻り値: `Float`
    def self.inertia_of(shape_or_sprite, mass: 1.0)
      target = shape_or_sprite ? shape_or_sprite.collider : nil

      res = case target
            when Collision::Rect
              w = target.width * target.scale_x.abs
              h = target.height * target.scale_y.abs
              (w > 0.001 && h > 0.001) ? inertia_rect(w, h, mass: mass) : inertia_rect(32.0, 32.0, mass: mass)
            when Collision::Circle
              r = target.bounding_radius
              r > 0.001 ? inertia_circle(r, mass: mass) : inertia_circle(16.0, mass: mass)
            when Collision::Polygon
              r = target.bounding_radius
              r > 0.001 ? 0.5 * mass.to_f * (r * r) : inertia_rect(32.0, 32.0, mass: mass)
            else
              # デフォルトは 32x32 矩形近似
              inertia_rect(32.0, 32.0, mass: mass)
            end
      res > 0.0001 ? res : inertia_rect(32.0, 32.0, mass: mass)
    end

    # 逆質量取得ヘルパー (`PhysicsSprite` 以外は静的扱いとして `0.0`)
    #
    # - `body` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`, `nil`): 対象オブジェクト（`PhysicsSprite` の `0` または負の質量、および `PhysicsSprite` 以外は静的扱いとして `0.0`）
    # - 戻り値: `Float`
    # @api private
    def self.inv_mass_of(body)
      body.is_a?(PhysicsSprite) ? body.inv_mass : 0.0
    end

    # 逆慣性モーメント取得ヘルパー (`PhysicsSprite` 以外は静的扱いとして `0.0`)
    #
    # - `body` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`, `nil`): 対象オブジェクト
    # - `mass` (`Float`, `nil`): 互換用の未使用引数（`PhysicsSprite` は自身の `mass` を使用）
    # - 戻り値: `Float`
    # @api private
    def self.inv_inertia_of(body, mass = nil)
      body.is_a?(PhysicsSprite) ? body.inv_inertia : 0.0
    end

    # 接触点における法線インパルス jn、摩擦インパルス jt、および合計インパルス [jn, jt, total_jx, total_jy] を計算
    #
    # - `vn` (`Float`): 相対速度の法線成分
    # - `vt` (`Float`): 相対速度の接線成分
    # - `kn` (`Float`): 法線方向の有効逆質量和
    # - `kt` (`Float`): 接線方向の有効逆質量和
    # - `restitution` (`Float`): 反発係数（`0.0`〜`1.0`）
    # - `friction` (`Float`): 摩擦係数（`0.0`〜`1.0`）
    # - `nx` (`Float`): 単位法線 X 成分
    # - `ny` (`Float`): 単位法線 Y 成分
    # - `tx` (`Float`): 単位接線 X 成分
    # - `ty` (`Float`): 単位接線 Y 成分
    # - `bounce_threshold` (`Float`): 微小衝突時に反発を無効化する速度閾値
    # - 戻り値: `Array<Float>`（`[jn, jt, total_jx, total_jy]`）
    # @api private
    def self.compute_contact_impulse(vn, vt, kn, kt, restitution, friction, nx, ny, tx, ty, bounce_threshold: 0.5)
      jn = 0.0
      jt = 0.0

      if vn < 0.0 && kn > 0.000001
        e = (-vn < bounce_threshold) ? 0.0 : restitution
        jn = -(1.0 + e) * vn / kn
        jn = 0.0 if jn < 0.0
      end

      if kt > 0.000001 && jn > 0.0
        max_jt = friction * jn
        jt = (-vt / kt).clamp(-max_jt, max_jt)
      end

      total_jx = jn * nx + jt * tx
      total_jy = jn * ny + jt * ty

      [jn, jt, total_jx, total_jy]
    end

    # ====================================================
    # 即時物理応答計算 (動的オブジェクト vs 静的地形/壁)
    # ====================================================
    # 動的オブジェクトと静的地形・壁との衝突応答を計算して `Response` を返す（`apply_to` で反映可能）
    #
    # - `hit` (`Zenoo::Collision::Hit`): 衝突判定結果
    # - `a` (`PhysicsSprite`): 動的オブジェクト
    # - `b` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`, `nil`): 静的障害物（`nil` 可。独自オブジェクトは `collider` が必要）
    # - `restitution` (`Float`, `nil`): 反発係数（`0.0`〜`1.0`、省略時は `a.restitution`）
    # - `friction` (`Float`, `nil`): 摩擦係数（`0.0`〜`1.0`、省略時は `a.friction`）
    # - `bounce_threshold` (`Float`): 微小衝突時の反発カット閾値（ジッター防止）
    # - 戻り値: `Zenoo::Physics::Response` | `nil`
    def self.resolve_static(hit, a, b = nil, restitution: nil, friction: nil, bounce_threshold: 0.5)
      return nil unless hit && a

      x = a.x.to_f
      y = a.y.to_f
      vx = a.vx.to_f
      vy = a.vy.to_f
      omega = a.omega.to_f
      angle = a.angle.to_f
      shape = a.collider
      restitution = restitution ? restitution.to_f : a.restitution.to_f
      friction = friction ? friction.to_f : a.friction.to_f

      inv_m = inv_mass_of(a)
      inv_i = inv_inertia_of(a)

      static_shape = b ? b.collider : nil

      # 静的オブジェクトとの衝突なので、動的側が 100% 押し戻される
      push_x = hit.push_x
      push_y = hit.push_y

      # 法線 n (静的オブジェクト -> 動的オブジェクト の押し戻し方向)
      nx = hit.normal_x
      ny = hit.normal_y

      # 接線 t (法線を反時計回りに90度回転)
      tx = -ny
      ty = nx

      # 接触点 P の高精度決定:
      # 面接触 (エッジ接地) と オーバーハング (崖っぷち・角支点) の精密計算
      is_edge_contact = false
      is_overhang = false
      col_shape = shape
      col_static = static_shape

      # 1. 静的物体 (足場) のローカル座標系によるオーバーハング (はみ出し) 判定
      b_hw = 0.0
      b_hh = 0.0
      local_x = 0.0
      local_y = 0.0
      bcx = 0.0
      bcy = 0.0
      b_cos = 1.0
      b_sin = 0.0

      if col_static.is_a?(Collision::Rect)
        bcx = col_static.center_x
        bcy = col_static.center_y
        b_cos = col_static.cos
        b_sin = col_static.sin
        b_hw = col_static.half_w
        b_hh = col_static.half_h

        ax_center = col_shape ? col_shape.center_x : x.to_f
        ay_center = col_shape ? col_shape.center_y : y.to_f
        dx = ax_center - bcx
        dy = ay_center - bcy
        local_x = dx * b_cos + dy * b_sin
        local_y = -dx * b_sin + dy * b_cos

        lnx = nx * b_cos + ny * b_sin
        lny = -nx * b_sin + ny * b_cos

        # 上下面接触中かつ足場の主軸横方向からのはみ出し時のみオーバーハング判定
        is_overhang = lny.abs > lnx.abs && local_x.abs > (b_hw + 0.5)
      end

      if (col_shape.is_a?(Collision::Rect) || col_shape.is_a?(Collision::Polygon)) && col_shape.world_vertices
        verts_a = col_shape.world_vertices
        dir_x = -nx
        dir_y = -ny
        d_best1 = -1.0e30
        d_best2 = -1.0e30
        v_best1 = nil
        v_best2 = nil

        verts_a.each do |v|
          d = v[0] * dir_x + v[1] * dir_y
          if d > d_best1
            d_best2 = d_best1
            v_best2 = v_best1
            d_best1 = d
            v_best1 = v
          elsif d > d_best2
            d_best2 = d
            v_best2 = v
          end
        end

        is_parallel_face = v_best1 && v_best2 && (d_best1 - d_best2) < 2.5

        if is_overhang
          # オーバーハング (崖っぷち): 足場の境界の角が支点になり、自然に回転落下する！
          clamped_lx = local_x.clamp(-b_hw, b_hw)
          clamped_ly = local_y.clamp(-b_hh, b_hh)
          cx = bcx + clamped_lx * b_cos - clamped_ly * b_sin
          cy = bcy + clamped_lx * b_sin + clamped_ly * b_cos
          is_edge_contact = false
        elsif is_parallel_face
          # 足場の上に乗っていて面が平行: 底面の中点が接触点
          cx = (v_best1[0] + v_best2[0]) * 0.5
          cy = (v_best1[1] + v_best2[1]) * 0.5
          is_edge_contact = true
        elsif v_best1
          cx = v_best1[0]
          cy = v_best1[1]
        else
          cx = hit.contact_x
          cy = hit.contact_y
        end
      elsif col_shape
        sp = col_shape.support(-nx, -ny)
        cx = sp[0]
        cy = sp[1]
      else
        cx = hit.contact_x
        cy = hit.contact_y
      end

      # 重心から接触点への相対ベクトル r
      com_x = col_shape ? col_shape.center_x : x.to_f
      com_y = col_shape ? col_shape.center_y : y.to_f
      rx = cx - com_x
      ry = cy - com_y

      # 角速度を rad/frame に変換
      w_rad = omega.to_f * DEG_TO_RAD

      # 接触点における動的物体の全速度 (並進 + 回転)
      # vp = v + omega x r = (vx - omega * ry, vy + omega * rx)
      vp_x = vx.to_f - w_rad * ry
      vp_y = vy.to_f + w_rad * rx

      # 法線方向の相対速度 vn (接近時は vn < 0)
      vn = vp_x * nx + vp_y * ny

      # 接線方向の相対速度 vt
      vt = vp_x * tx + vp_y * ty

      # 2D 外積 r x n, r x t (スカラー)
      rxn = rx * ny - ry * nx
      rxt = rx * ty - ry * tx

      # 有効質量の逆数 Kn, Kt
      kn = inv_m + (rxn * rxn) * inv_i
      kt = inv_m + (rxt * rxt) * inv_i

      # 静止接触 (Resting Contact) 判定
      is_resting = -vn < bounce_threshold

      # 接触インパルスの計算
      jn, jt, total_jx, total_jy = compute_contact_impulse(
        vn, vt, kn, kt, restitution, friction, nx, ny, tx, ty, bounce_threshold: bounce_threshold
      )

      # 並進速度の更新
      new_vx = vx.to_f + inv_m * total_jx
      new_vy = vy.to_f + inv_m * total_jy

      # トルクインパルス tau = r x J
      tau = rx * total_jy - ry * total_jx

      # 面接触 (エッジ接地) の場合は左右シーソー振動を防ぐためトルクを抑制し角速度を減衰
      # ※オーバーハング (はみ出し) 中は 100% のトルクを活かしてダイナミックに回転させる！
      if is_edge_contact && !is_overhang
        tau *= 0.1
        omega_damped = omega.to_f * 0.4
      else
        omega_damped = omega.to_f
      end

      # 角速度の更新 (rad/frame -> deg/frame)
      delta_w_rad = inv_i * tau
      new_omega = omega_damped + delta_w_rad * RAD_TO_DEG
      d_angle = 0.0

      # 静止接触時の安定化 (ジッター・ブルブル振動の防止 ＆ 地面平行アライメント)
      # ※安定した面接地中 (オーバーハングしていない時) のみ適用
      if is_resting && is_edge_contact && !is_overhang
        # 法線方向の微小跳ね上がりをカット (床への密着)
        v_norm = new_vx * nx + new_vy * ny
        if v_norm > 0.0
          new_vx -= v_norm * nx
          new_vy -= v_norm * ny
        end

        # 面を地面と完全に平行にするアライメント (非角丸の矩形のみ)
        if col_shape.is_a?(Collision::Rect) && !col_shape.is_rounded
          ground_angle = Math.atan2(nx, -ny) * RAD_TO_DEG
          cur_ang = angle ? angle.to_f : col_shape.angle.to_f

          diff = (cur_ang - ground_angle) % 90.0
          diff -= 90.0 if diff > 45.0
          diff += 90.0 if diff < -45.0

          if diff.abs < 15.0
            align_omega = -diff * 0.4
            new_omega = align_omega

            # わずかな傾き (1.2度未満) は完全に平行へスナップ
            if diff.abs < 1.2
              d_angle = -diff
              new_omega = 0.0
            end
          end
        end

        # 微小速度・角速度のデッドゾーン
        if new_vx.abs < 0.15 && new_vy.abs < 0.15
          new_vx = 0.0
          new_vy = 0.0
        end
        if new_omega.abs < 0.5
          new_omega = 0.0
        end
      end

      # 衝撃の大きさ (効果音・パーティクル用)
      impact = -vn > 0.0 ? -vn : 0.0

      Response.new(
        push_x: push_x,
        push_y: push_y,
        vx: new_vx,
        vy: new_vy,
        omega: new_omega,
        d_angle: d_angle,
        impact: impact,
        normal_impulse: jn,
        tangent_impulse: jt,
        hit: hit
      )
    end

    # ====================================================
    # タイルマップとの即時物理応答計算 (動的オブジェクト vs Tilemap)
    # ====================================================
    # 動的オブジェクト (`PhysicsSprite`) と `Tilemap` の障害物タイル群との衝突物理応答を計算し、
    # `body` へ即時反映したうえで統合 `Response` を返す（非接触時は `nil`）。
    #
    # - `body` (`PhysicsSprite`): 動的オブジェクト
    # - `tilemap` (`Tilemap`): 判定対象のタイルマップ
    # - `restitution:` (`Float`, `nil`): 反発係数（`0.0`〜`1.0`、省略時は `body.restitution`）
    # - `friction:` (`Float`, `nil`): 摩擦係数（`0.0`〜`1.0`、省略時は `body.friction`）
    # - `bounce_threshold:` (`Float`): 微小衝突時の反発カット閾値（デフォルト: `0.5`）
    # - `altitude:` (`Float`, `nil`): 対象の絶対高度。指定時は自分の高度より高い段差タイルも壁として衝突
    # - `step_tolerance:` (`Float`): 乗り越え許容高度差（ピクセル、デフォルト: `2.0`）
    # - 戻り値: `Zenoo::Physics::Response`, `nil`
    def self.resolve_tilemap(body, tilemap, restitution: nil, friction: nil, bounce_threshold: 0.5, altitude: nil, step_tolerance: 2.0)
      return nil if body.nil? || tilemap.nil? || !body.is_a?(PhysicsSprite) || body.vanished?
      col_shape = body.collider
      return nil unless col_shape

      tw = tilemap.tile_width * tilemap.scale_x
      th = tilemap.tile_height * tilemap.scale_y
      return nil if tw <= 0.0 || th <= 0.0

      buf = tilemap.__collect_solid_candidates(col_shape, altitude, step_tolerance)
      return nil if buf.empty?

      check_elevation = !altitude.nil?
      max_elev = altitude.to_f + step_tolerance.to_f
      wall = tilemap.__prepare_wall_rect(tw, th)

      total_px = 0.0
      total_py = 0.0
      total_d_angle = 0.0
      max_impact = 0.0
      total_jn = 0.0
      total_jt = 0.0
      last_cx = 0.0
      last_cy = 0.0
      last_hit = nil
      resolved_any = false

      pass = 0
      while pass < 2
        hit_in_pass = false
        fallback_hit = nil

        i = 0
        len = buf.size
        while i < len
          wx = buf[i]
          wy = buf[i + 1]
          col = buf[i + 2]
          row = buf[i + 3]

          wall.x = wx
          wall.y = wy
          wall.update_cache
          hit = Collision.penetration(col_shape, wall)
          if hit
            if tilemap.__ghost_edge_normal?(hit.normal_x, hit.normal_y, col, row, check_elevation, max_elev)
              fallback_hit ||= hit
            else
              static_ref = wall
              # 連続した床タイル上で幅広矩形がタイル境界を跨ぐ場合、崖っぷち (オーバーハング) 誤爆を防止
              if hit.normal_y.abs > hit.normal_x.abs
                cx = col_shape.center_x
                tile_cx = wx + tw * 0.5
                if (cx > tile_cx && tilemap.__solid_or_elev?(col + 1, row, check_elevation, max_elev)) ||
                   (cx < tile_cx && tilemap.__solid_or_elev?(col - 1, row, check_elevation, max_elev))
                  static_ref = nil
                end
              end

              res = resolve_static(hit, body, static_ref, restitution: restitution, friction: friction, bounce_threshold: bounce_threshold)
              if res
                res.apply_to(body)
                col_shape = body.collider
                total_px += res.push_x
                total_py += res.push_y
                total_d_angle += res.d_angle
                max_impact = res.impact if res.impact > max_impact
                total_jn += res.normal_impulse
                total_jt += res.tangent_impulse
                last_cx = hit.contact_x
                last_cy = hit.contact_y
                last_hit = hit
                hit_in_pass = true
                resolved_any = true
              end
            end
          end
          i += 5
        end

        if !hit_in_pass && fallback_hit
          res = resolve_static(fallback_hit, body, nil, restitution: restitution, friction: friction, bounce_threshold: bounce_threshold)
          if res
            res.apply_to(body)
            col_shape = body.collider
            total_px += res.push_x
            total_py += res.push_y
            total_d_angle += res.d_angle
            max_impact = res.impact if res.impact > max_impact
            total_jn += res.normal_impulse
            total_jt += res.tangent_impulse
            last_cx = fallback_hit.contact_x
            last_cy = fallback_hit.contact_y
            last_hit = fallback_hit
            hit_in_pass = true
            resolved_any = true
          end
        end

        break unless hit_in_pass
        pass += 1
      end

      return nil unless resolved_any

      combined_hit = tilemap.__build_combined_hit(total_px, total_py, last_cx, last_cy, last_hit)
      Response.new(
        push_x: total_px,
        push_y: total_py,
        vx: body.vx,
        vy: body.vy,
        omega: body.omega,
        d_angle: total_d_angle,
        impact: max_impact,
        normal_impulse: total_jn,
        tangent_impulse: total_jt,
        hit: combined_hit
      )
    end

    # ====================================================
    # 2体衝突即時物理応答計算 (動的オブジェクト vs 動的オブジェクト)
    # ====================================================
    # 2つの動的オブジェクト間の衝突応答を計算し、双方の新値を持つ `PairResponse` を返す
    #
    # - `hit` (`Zenoo::Collision::Hit`): 衝突判定結果
    # - `a` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`): 物体 A（静的扱いの独自オブジェクトは `x`, `y`, `collider` が必要）
    # - `b` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`): 物体 B（静的扱いの独自オブジェクトは `x`, `y`, `collider` が必要）
    # - `restitution` (`Float`, `nil`): 反発係数（`0.0`〜`1.0`、省略時は A/B の最大値）
    # - `friction` (`Float`, `nil`): 摩擦係数（`0.0`〜`1.0`、省略時は A/B の幾何平均）
    # - `bounce_threshold` (`Float`): 微小衝突時の反発カット閾値
    # - 戻り値: `Zenoo::Physics::PairResponse` | `nil`
    def self.resolve(hit, a, b, restitution: nil, friction: nil, bounce_threshold: 0.5)
      return nil unless hit && a && b

      dyn_a = a.is_a?(PhysicsSprite)
      dyn_b = b.is_a?(PhysicsSprite)

      xa = a.x.to_f
      ya = a.y.to_f
      vax = dyn_a ? a.vx.to_f : 0.0
      vay = dyn_a ? a.vy.to_f : 0.0
      wa = dyn_a ? a.omega.to_f : 0.0
      shape_a = a.collider

      xb = b.x.to_f
      yb = b.y.to_f
      vbx = dyn_b ? b.vx.to_f : 0.0
      vby = dyn_b ? b.vy.to_f : 0.0
      wb = dyn_b ? b.omega.to_f : 0.0
      shape_b = b.collider

      if restitution
        restitution = restitution.to_f
      else
        has_ra = a.is_a?(PhysicsSprite)
        has_rb = b.is_a?(PhysicsSprite)
        if has_ra && has_rb
          restitution = [a.restitution.to_f, b.restitution.to_f].max
        elsif has_ra
          restitution = a.restitution.to_f
        elsif has_rb
          restitution = b.restitution.to_f
        else
          restitution = 0.0
        end
      end

      if friction
        friction = friction.to_f
      else
        has_fa = a.is_a?(PhysicsSprite)
        has_fb = b.is_a?(PhysicsSprite)
        if has_fa && has_fb
          f_prod = a.friction.to_f * b.friction.to_f
          friction = f_prod > 0.0 ? Math.sqrt(f_prod) : 0.0
        elsif has_fa
          friction = a.friction.to_f
        elsif has_fb
          friction = b.friction.to_f
        else
          friction = 0.0
        end
      end

      inv_ma = dyn_a ? inv_mass_of(a) : 0.0
      inv_mb = dyn_b ? inv_mass_of(b) : 0.0
      inv_m_total = inv_ma + inv_mb
      return nil if inv_m_total <= 0.000001

      inv_ia = dyn_a ? inv_inertia_of(a) : 0.0
      inv_ib = dyn_b ? inv_inertia_of(b) : 0.0

      # めり込み押し戻し (逆質量比で配分)
      ratio_a = inv_ma / inv_m_total
      ratio_b = inv_mb / inv_m_total

      px = hit.push_x.to_f
      py = hit.push_y.to_f
      push_ax = px * ratio_a
      push_ay = py * ratio_a
      push_bx = -px * ratio_b
      push_by = -py * ratio_b

      # 法線 n (B -> A 向き), 接線 t
      nx = hit.normal_x
      ny = hit.normal_y
      tx = -ny
      ty = nx

      # 接触点 P
      col_a = shape_a
      col_b = shape_b

      if col_a && col_b
        sp_a = col_a.support(-nx, -ny)
        sp_b = col_b.support(nx, ny)
        cx = (sp_a[0] + sp_b[0]) * 0.5
        cy = (sp_a[1] + sp_b[1]) * 0.5
      else
        cx = hit.contact_x
        cy = hit.contact_y
      end

      # トルクアーム rA, rB (重心基準)
      com_ax = col_a ? col_a.center_x : xa
      com_ay = col_a ? col_a.center_y : ya
      com_bx = col_b ? col_b.center_x : xb
      com_by = col_b ? col_b.center_y : yb
      rax = cx - com_ax
      ray = cy - com_ay
      rbx = cx - com_bx
      rby = cy - com_by

      w_rad_a = wa * DEG_TO_RAD
      w_rad_b = wb * DEG_TO_RAD

      vpa_x = vax - w_rad_a * ray
      vpa_y = vay + w_rad_a * rax

      vpb_x = vbx - w_rad_b * rby
      vpb_y = vby + w_rad_b * rbx

      v_rel_x = vpa_x - vpb_x
      v_rel_y = vpa_y - vpb_y

      vn = v_rel_x * nx + v_rel_y * ny
      vt = v_rel_x * tx + v_rel_y * ty

      ran = rax * ny - ray * nx
      rat = rax * ty - ray * tx
      rbn = rbx * ny - rby * nx
      rbt = rbx * ty - rby * tx

      kn = inv_m_total + (ran * ran) * inv_ia + (rbn * rbn) * inv_ib
      kt = inv_m_total + (rat * rat) * inv_ia + (rbt * rbt) * inv_ib

      # 接触インパルスの計算
      jn, jt, total_jx, total_jy = compute_contact_impulse(
        vn, vt, kn, kt, restitution, friction, nx, ny, tx, ty, bounce_threshold: bounce_threshold
      )

      # 物体Aの更新 (+J)
      new_vax = vax + inv_ma * total_jx
      new_vay = vay + inv_ma * total_jy
      tau_a = rax * total_jy - ray * total_jx
      delta_wa_rad = inv_ia * tau_a
      new_wa = wa + delta_wa_rad * RAD_TO_DEG

      # 物体Bの更新 (-J)
      new_vbx = vbx - inv_mb * total_jx
      new_vby = vby - inv_mb * total_jy
      tau_b = -(rbx * total_jy - rby * total_jx)
      delta_wb_rad = inv_ib * tau_b
      new_wb = wb + delta_wb_rad * RAD_TO_DEG

      # 静止接触 (Resting contact) 安定化 ＆ 転がり抵抗ダンピング
      if -vn < bounce_threshold
        # 相対速度の法線成分 (跳ね離脱) をカット
        v_rel_n = (new_vax - new_vbx) * nx + (new_vay - new_vby) * ny
        if v_rel_n > 0.0
          new_vax -= v_rel_n * nx * ratio_a
          new_vay -= v_rel_n * ny * ratio_a
          new_vbx += v_rel_n * nx * ratio_b
          new_vby += v_rel_n * ny * ratio_b
        end

        # 転がり抵抗ダンピング (円やディスクが接地・乗っかり中に永久回転するのを防止)
        new_wa *= 0.85
        new_wb *= 0.85

        # 微小角速度のデッドゾーン
        new_wa = 0.0 if new_wa.abs < 0.4
        new_wb = 0.0 if new_wb.abs < 0.4

        # 微小相対速度のデッドゾーン (質量比・静的物体を考慮した運動量保存速度へスナップ)
        rel_vx = new_vax - new_vbx
        rel_vy = new_vay - new_vby
        if rel_vx.abs < 0.12 && rel_vy.abs < 0.12
          if inv_ma <= 0.000001
            common_vx = new_vax
            common_vy = new_vay
          elsif inv_mb <= 0.000001
            common_vx = new_vbx
            common_vy = new_vby
          else
            common_vx = (new_vax * inv_mb + new_vbx * inv_ma) / inv_m_total
            common_vy = (new_vay * inv_mb + new_vby * inv_ma) / inv_m_total
          end
          new_vax = common_vx
          new_vay = common_vy
          new_vbx = common_vx
          new_vby = common_vy
        end
      end

      impact = -vn > 0.0 ? -vn : 0.0

      res_a = Response.new(
        push_x: push_ax,
        push_y: push_ay,
        vx: new_vax,
        vy: new_vay,
        omega: new_wa,
        impact: impact,
        normal_impulse: jn,
        tangent_impulse: jt,
        hit: hit
      )

      res_b = Response.new(
        push_x: push_bx,
        push_y: push_by,
        vx: new_vbx,
        vy: new_vby,
        omega: new_wb,
        impact: impact,
        normal_impulse: jn,
        tangent_impulse: jt,
        hit: hit
      )

      PairResponse.new(res_a, res_b, impact: impact, hit: hit)
    end


    # ====================================================
    # 座標変換ヘルパー
    # ====================================================

    # 物体のローカル座標 [lx, ly] を現在のワールド座標 [wx, wy] に変換
    #
    # - `body` (`PhysicsSprite`, `Object`): 基準物体（`x`, `y`, `angle` を持つもの）
    # - `lx` (`Float`): ローカル X 座標
    # - `ly` (`Float`): ローカル Y 座標
    # - 戻り値: `Array<Float>`（`[wx, wy]`）
    # @api private
    def self.body_com_x(body)
      if body.is_a?(Sprite)
        col = body.collider
        col ? col.center_x : body.world_x
      else
        body.x.to_f
      end
    end

    # @api private
    def self.body_com_y(body)
      if body.is_a?(Sprite)
        col = body.collider
        col ? col.center_y : body.world_y
      else
        body.y.to_f
      end
    end

    # @api private
    def self.body_world_angle(body)
      body.is_a?(Sprite) ? body.world_angle : body.angle.to_f
    end

    # @api private
    def self.apply_world_transform_delta(body, dx, dy, d_angle)
      if body.is_a?(Sprite) && (p = body.parent)
        if dx != 0.0 || dy != 0.0
          p_cos = p.world_cos
          p_sin = p.world_sin
          p_sx = p.world_scale_x
          p_sy = p.world_scale_y
          rx = dx * p_cos + dy * p_sin
          ry = -dx * p_sin + dy * p_cos
          body.x += (p_sx.abs > 0.0001 ? rx / p_sx : rx)
          body.y += (p_sy.abs > 0.0001 ? ry / p_sy : ry)
        end
        body.angle += d_angle if d_angle != 0.0
      else
        body.x += dx if dx != 0.0
        body.y += dy if dy != 0.0
        body.angle += d_angle if d_angle != 0.0
      end
    end

    def self.local_to_world(body, lx, ly)
      rad = body_world_angle(body) * DEG_TO_RAD
      c = Math.cos(rad)
      s = Math.sin(rad)
      sx = body.is_a?(Sprite) ? body.world_scale_x : 1.0
      sy = body.is_a?(Sprite) ? body.world_scale_y : 1.0
      slx = lx.to_f * sx
      sly = ly.to_f * sy
      [body_com_x(body) + slx * c - sly * s, body_com_y(body) + slx * s + sly * c]
    end

    # ワールド座標 [wx, wy] を物体の現在のローカル座標 [lx, ly] に変換
    #
    # - `body` (`PhysicsSprite`, `Object`): 基準物体
    # - `wx` (`Float`): ワールド X 座標
    # - `wy` (`Float`): ワールド Y 座標
    # - 戻り値: `Array<Float>`（`[lx, ly]`）
    def self.world_to_local(body, wx, wy)
      rad = body_world_angle(body) * DEG_TO_RAD
      c = Math.cos(rad)
      s = Math.sin(rad)
      dx = wx.to_f - body_com_x(body)
      dy = wy.to_f - body_com_y(body)
      sx = body.is_a?(Sprite) ? body.world_scale_x : 1.0
      sy = body.is_a?(Sprite) ? body.world_scale_y : 1.0
      rx = dx * c + dy * s
      ry = -dx * s + dy * c
      [sx.abs > 0.0001 ? rx / sx : rx, sy.abs > 0.0001 ? ry / sy : ry]
    end

    # 物体 A から見た物体 B の相対オフセット [ox, oy] と相対角度 rel_angle (deg) を計算
    #
    # - `body_a` (`PhysicsSprite`, `Object`): 基準となる物体 A
    # - `body_b` (`PhysicsSprite`, `Object`): 対象の物体 B
    # - 戻り値: `Array`（`[[ox, oy], rel_angle]`）
    def self.relative_offset(body_a, body_b)
      lx, ly = world_to_local(body_a, body_com_x(body_b), body_com_y(body_b))
      diff_ang = (body_world_angle(body_b) - body_world_angle(body_a)) % 360.0
      diff_ang -= 360.0 if diff_ang > 180.0
      diff_ang += 360.0 if diff_ang < -180.0
      [[lx, ly], diff_ang]
    end

    # ====================================================
    # 即時モード 拘束 (Constraints / Joints)
    # ====================================================

    # 1. 目標点 / マウスへの引っ張り拘束 (スプリング・トルクドラッグ)
    #
    # - `body` (`PhysicsSprite`, `Object`): 対象物体
    # - `tx` (`Float`): 目標ワールド X 座標（マウス X 等）
    # - `ty` (`Float`): 目標ワールド Y 座標（マウス Y 等）
    # - `offset` (`Array<Float>`, `nil`): 物体上のローカル接続点 `[lx, ly]`（ピクセル、省略時は重心 `[0, 0]`）
    # - `stiffness` (`Float`): 引っ張りの強さ（`0.0`〜`1.0`）
    # - `damping` (`Float`): 速度減衰率（`0.0`〜`1.0`）
    # - 戻り値: `Boolean` | `nil`
    def self.constrain_point(body, tx, ty, offset: nil, stiffness: 0.3, damping: 0.85)
      return nil unless body

      inv_m = inv_mass_of(body)
      return nil if inv_m <= 0.00001
      inv_i = inv_inertia_of(body)

      x = body_com_x(body)
      y = body_com_y(body)
      vx = body.vx.to_f
      vy = body.vy.to_f
      omega = body.omega.to_f

      # 接続点の現在ワールド座標
      lx = offset ? offset[0].to_f : 0.0
      ly = offset ? offset[1].to_f : 0.0
      px, py = local_to_world(body, lx, ly)
      rx = px - x
      ry = py - y

      # 目標点とのズレ
      dx = tx.to_f - px
      dy = ty.to_f - py

      k_stiff = stiffness.to_f.clamp(0.01, 1.0)
      k_damp = damping.to_f.clamp(0.0, 1.0)

      # 位置の直接引き寄せ (PBD)
      push_x = dx * k_stiff
      push_y = dy * k_stiff

      # トルクによる回転
      tau_pos = rx * push_y - ry * push_x
      d_angle = (tau_pos * inv_i * RAD_TO_DEG) * 0.5

      apply_world_transform_delta(body, push_x, push_y, d_angle)

      # 速度の更新 (追従インパルス + 減衰)
      body.vx = (vx * k_damp) + (push_x * 0.5)
      body.vy = (vy * k_damp) + (push_y * 0.5)
      body.omega = (omega * k_damp) + (d_angle * 0.5)

      true
    end

    # 2. ピン結合・回転ジョイント (Revolute / Pin Joint)
    #
    # - `a` (`PhysicsSprite`, `Object`): 物体 A
    # - `b` (`PhysicsSprite`, `Object`, `Array<Float>`, `nil`): 物体 B（`nil` または `[x, y]` の場合は空間の固定点に結合）
    # - `point` (`Array<Float>`, `nil`): ワールド結合点座標 `[px, py]`（ピクセル）
    # - `offset_a` (`Array<Float>`, `nil`): 物体 A のローカル結合点 `[lx, ly]`（ピクセル）
    # - `offset_b` (`Array<Float>`, `nil`): 物体 B のローカル結合点 `[lx, ly]`（ピクセル）
    # - 戻り値: `Boolean` | `nil`
    def self.constrain_pin(a, b = nil, point: nil, offset_a: nil, offset_b: nil)
      return nil unless a

      xa = body_com_x(a)
      ya = body_com_y(a)
      vax = a.vx.to_f
      vay = a.vy.to_f
      wa = a.omega.to_f

      # offset_a の決定: 指定があればそれ、無ければ重心 [0, 0]
      lax = offset_a ? offset_a[0].to_f : 0.0
      lay = offset_a ? offset_a[1].to_f : 0.0
      pax, pay = local_to_world(a, lax, lay)
      rax = pax - xa
      ray = pay - ya

      is_fixed = b.nil? || b.is_a?(Array)
      if is_fixed
        pbx = b.is_a?(Array) ? b[0].to_f : (point ? point[0].to_f : pax)
        pby = b.is_a?(Array) ? b[1].to_f : (point ? point[1].to_f : pay)
        vbx = 0.0
        vby = 0.0
        wb = 0.0
        rbx = 0.0
        rby = 0.0
        inv_mb = 0.0
        inv_ib = 0.0
      else
        xb = body_com_x(b)
        yb = body_com_y(b)
        vbx = b.vx.to_f
        vby = b.vy.to_f
        wb = b.omega.to_f

        lbx = offset_b ? offset_b[0].to_f : 0.0
        lby = offset_b ? offset_b[1].to_f : 0.0
        pbx, pby = local_to_world(b, lbx, lby)
        rbx = pbx - xb
        rby = pby - yb

        inv_mb = inv_mass_of(b)
        inv_ib = inv_inertia_of(b)
      end

      inv_ma = inv_mass_of(a)
      inv_ia = inv_inertia_of(a)

      inv_m_total = inv_ma + inv_mb
      return nil if inv_m_total <= 0.000001

      # 1. 位置ズレ (Position Drift) の直接補正
      # ピン結合は角度を拘束しないため、アンカー点同士が一致するように平行移動するだけで厳密に一致する
      dpx = pbx - pax
      dpy = pby - pay

      if is_fixed
        apply_world_transform_delta(a, dpx, dpy, 0.0)
      else
        ratio_a = inv_ma / inv_m_total
        ratio_b = inv_mb / inv_m_total
        apply_world_transform_delta(a, dpx * ratio_a, dpy * ratio_a, 0.0)
        apply_world_transform_delta(b, -dpx * ratio_b, -dpy * ratio_b, 0.0)
      end

      # 2. 速度ズレ (Velocity Constraint) の力積解決
      if is_fixed && lax.abs < 0.0001 && lay.abs < 0.0001
        # 中心固定ピン: 線速度は完全にゼロ、角速度のみ自由
        a.vx = 0.0
        a.vy = 0.0
      else
        # 位置補正で角度は変化しないため、前半で計算した rax, ray, rbx, rby をそのまま再利用
        w_rad_a = wa * DEG_TO_RAD
        w_rad_b = wb * DEG_TO_RAD
        vpa_x = vax - w_rad_a * ray
        vpa_y = vay + w_rad_a * rax
        vpb_x = vbx - w_rad_b * rby
        vpb_y = vby + w_rad_b * rbx

        rel_vx = vpa_x - vpb_x
        rel_vy = vpa_y - vpb_y

        k11 = inv_m_total + (ray * ray) * inv_ia + (rby * rby) * inv_ib
        k22 = inv_m_total + (rax * rax) * inv_ia + (rbx * rbx) * inv_ib
        k12 = -(rax * ray) * inv_ia - (rbx * rby) * inv_ib
        det = k11 * k22 - k12 * k12

        if det.abs > 0.000001
          inv_det = 1.0 / det
          jx_vel = -(k22 * rel_vx - k12 * rel_vy) * inv_det
          jy_vel = -(-k12 * rel_vx + k11 * rel_vy) * inv_det

          a.vx = vax + inv_ma * jx_vel
          a.vy = vay + inv_ma * jy_vel
          tau_a_vel = rax * jy_vel - ray * jx_vel
          a.omega = wa + (tau_a_vel * inv_ia * RAD_TO_DEG)

          unless is_fixed
            b.vx = vbx - inv_mb * jx_vel
            b.vy = vby - inv_mb * jy_vel
            tau_b_vel = -(rbx * jy_vel - rby * jx_vel)
            b.omega = wb + (tau_b_vel * inv_ib * RAD_TO_DEG)
          end
        end
      end

      true
    end

    # 3. 完全固定・溶接ジョイント (Weld / Fixed Constraint)
    # 物体 A から見た物体 B の目標相対位置 (offset) と相対角度 (angle) を維持して一体化
    #
    # - `a` (`PhysicsSprite`, `Object`): 基準物体 A
    # - `b` (`PhysicsSprite`, `Object`): 結合物体 B
    # - `offset` (`Array<Float>`, `nil`): A から見た B の目標ローカル位置 `[ox, oy]`（省略時は現在の相対位置）
    # - `angle` (`Float`, `nil`): A から見た B の目標相対角度（度数法、省略時は現在の角度差）
    # - `stiffness` (`Float`): 結合の硬さ（`0.0`〜`1.0`）
    # - 戻り値: `Boolean` | `nil`
    def self.constrain_weld(a, b, offset: nil, angle: nil, stiffness: 1.0)
      return nil unless a && b

      if offset.nil?
        offset, auto_ang = relative_offset(a, b)
        angle ||= auto_ang
      end

      vax = a.vx.to_f
      vay = a.vy.to_f
      wa = a.omega.to_f
      anga = body_world_angle(a)

      vbx = b.vx.to_f
      vby = b.vy.to_f
      wb = b.omega.to_f
      angb = body_world_angle(b)

      ma_f = a.mass.to_f
      mb_f = b.mass.to_f
      inv_ma = inv_mass_of(a)
      inv_mb = inv_mass_of(b)
      inv_m_total = inv_ma + inv_mb
      return nil if inv_m_total <= 0.000001

      inv_ia = inv_inertia_of(a, ma_f)
      inv_ib = inv_inertia_of(b, mb_f)
      inv_i_total = inv_ia + inv_ib
      inert_a = inv_ia > 0.00001 ? 1.0 / inv_ia : 0.0
      inert_b = inv_ib > 0.00001 ? 1.0 / inv_ib : 0.0

      k_stiff = stiffness.to_f.clamp(0.01, 1.0)

      # 1. 角度の固定
      target_rel_ang = angle ? angle.to_f : 0.0
      target_ang_b = anga + target_rel_ang
      diff_ang = (target_ang_b - angb) % 360.0
      diff_ang -= 360.0 if diff_ang > 180.0
      diff_ang += 360.0 if diff_ang < -180.0

      if diff_ang.abs > 0.001 && inv_i_total > 0.000001
        ratio_ang_a = (inv_ia / inv_i_total) * k_stiff
        ratio_ang_b = (inv_ib / inv_i_total) * k_stiff
        apply_world_transform_delta(a, 0.0, 0.0, -diff_ang * ratio_ang_a)
        apply_world_transform_delta(b, 0.0, 0.0, diff_ang * ratio_ang_b)
      end

      # 2. 相対位置の固定
      ox = offset ? offset[0].to_f : 0.0
      oy = offset ? offset[1].to_f : 0.0
      target_xb, target_yb = local_to_world(a, ox, oy)
      ax_com = body_com_x(a)
      ay_com = body_com_y(a)
      bx_com = body_com_x(b)
      by_com = body_com_y(b)

      dx = target_xb - bx_com
      dy = target_yb - by_com

      ratio_pos_a = (inv_ma / inv_m_total) * k_stiff
      ratio_pos_b = (inv_mb / inv_m_total) * k_stiff

      apply_world_transform_delta(b, dx * ratio_pos_b, dy * ratio_pos_b, 0.0)
      apply_world_transform_delta(a, -dx * ratio_pos_a, -dy * ratio_pos_a, 0.0)
      ax_com = body_com_x(a)
      ay_com = body_com_y(a)
      bx_com = body_com_x(b)
      by_com = body_com_y(b)

      # 3. 速度・角速度の同期 (一体剛体運動、静的ボディは絶対に変更しない)
      if inv_ma <= 0.000001
        wa_rad = wa * DEG_TO_RAD
        ra_bx = bx_com - ax_com
        ra_by = by_com - ay_com
        target_vbx = vax - wa_rad * ra_by
        target_vby = vay + wa_rad * ra_bx
        b.omega = wb + (wa - wb) * k_stiff
        b.vx = vbx + (target_vbx - vbx) * k_stiff
        b.vy = vby + (target_vby - vby) * k_stiff
      elsif inv_mb <= 0.000001
        wb_rad = wb * DEG_TO_RAD
        rb_ax = ax_com - bx_com
        rb_ay = ay_com - by_com
        target_vax = vbx - wb_rad * rb_ay
        target_vay = vby + wb_rad * rb_ax
        a.omega = wa + (wb - wa) * k_stiff
        a.vx = vax + (target_vax - vax) * k_stiff
        a.vy = vay + (target_vay - vay) * k_stiff
      else
        ma_eff = 1.0 / inv_ma
        mb_eff = 1.0 / inv_mb
        total_mass = ma_eff + mb_eff
        com_x = (ma_eff * ax_com + mb_eff * bx_com) / total_mass
        com_y = (ma_eff * ay_com + mb_eff * by_com) / total_mass

        com_vx = (ma_eff * vax + mb_eff * vbx) / total_mass
        com_vy = (ma_eff * vay + mb_eff * vby) / total_mass

        ra_cx = ax_com - com_x
        ra_cy = ay_com - com_y
        rb_cx = bx_com - com_x
        rb_cy = by_com - com_y

        total_inertia = inert_a + inert_b + ma_eff * (ra_cx * ra_cx + ra_cy * ra_cy) + mb_eff * (rb_cx * rb_cx + rb_cy * rb_cy)
        if total_inertia > 0.00001
          l_ang = (inert_a * wa + inert_b * wb) * DEG_TO_RAD
          l_linear = (ra_cx * (ma_eff * (vay - com_vy)) - ra_cy * (ma_eff * (vax - com_vx))) +
                     (rb_cx * (mb_eff * (vby - com_vy)) - rb_cy * (mb_eff * (vbx - com_vx)))
          common_w_rad = (l_ang + l_linear) / total_inertia
          common_w = common_w_rad * RAD_TO_DEG

          new_wa = wa + (common_w - wa) * k_stiff
          new_wb = wb + (common_w - wb) * k_stiff
          new_wa_rad = new_wa * DEG_TO_RAD
          new_wb_rad = new_wb * DEG_TO_RAD

          a.omega = new_wa
          b.omega = new_wb
          a.vx = vax + ((com_vx - new_wa_rad * ra_cy) - vax) * k_stiff
          a.vy = vay + ((com_vy + new_wa_rad * ra_cx) - vay) * k_stiff
          b.vx = vbx + ((com_vx - new_wb_rad * rb_cy) - vbx) * k_stiff
          b.vy = vby + ((com_vy + new_wb_rad * rb_cx) - vby) * k_stiff
        end
      end

      true
    end

    # 4. 距離拘束・ロッド・ロープ (Distance / Rod / Rope Joint)
    #
    # - `a` (`PhysicsSprite`, `Object`): 物体 A
    # - `b` (`PhysicsSprite`, `Object`, `Array<Float>`): 物体 B（または固定座標 `[x, y]`）
    # - `length` (`Float`, `nil`): 目標固定距離（省略時は `min`/`max`、両方未指定なら現在の距離）
    # - `min` (`Float`, `nil`): 最小距離（伸縮ロッド用）
    # - `max` (`Float`, `nil`): 最大距離（ロープ・糸用）
    # - `offset_a` (`Array<Float>`, `nil`): 物体 A のローカル接続点 `[lx, ly]`（ピクセル）
    # - `offset_b` (`Array<Float>`, `nil`): 物体 B のローカル接続点 `[lx, ly]`（ピクセル）
    # - 戻り値: `Boolean` | `nil`
    def self.constrain_distance(a, b, length: nil, min: nil, max: nil, offset_a: nil, offset_b: nil)
      return nil unless a && b

      xa = body_com_x(a)
      ya = body_com_y(a)
      vax = a.vx.to_f
      vay = a.vy.to_f
      wa = a.omega.to_f
      pax, pay = local_to_world(a, offset_a ? offset_a[0].to_f : 0.0, offset_a ? offset_a[1].to_f : 0.0)

      is_fixed = b.is_a?(Array)
      if is_fixed
        xb = b[0].to_f
        yb = b[1].to_f
        vbx = 0.0
        vby = 0.0
        wb = 0.0
        pbx = xb
        pby = yb
      else
        xb = body_com_x(b)
        yb = body_com_y(b)
        vbx = b.vx.to_f
        vby = b.vy.to_f
        wb = b.omega.to_f
        pbx, pby = local_to_world(b, offset_b ? offset_b[0].to_f : 0.0, offset_b ? offset_b[1].to_f : 0.0)
      end

      dx = pbx - pax
      dy = pby - pay
      dist = Math.sqrt(dx * dx + dy * dy)

      target_len = length ? length.to_f : dist
      target_min = min ? min.to_f : target_len
      target_max = max ? max.to_f : target_len

      if dist <= 0.000001
        return true if target_min <= 0.000001
        nx = 1.0
        ny = 0.0
      else
        nx = dx / dist
        ny = dy / dist
      end

      diff = 0.0
      if dist < target_min
        diff = dist - target_min
      elsif dist > target_max
        diff = dist - target_max
      else
        return true
      end

      inv_ma = inv_mass_of(a)
      inv_mb = is_fixed ? 0.0 : inv_mass_of(b)
      inv_m_total = inv_ma + inv_mb
      return nil if inv_m_total <= 0.000001

      inv_ia = inv_inertia_of(a)
      inv_ib = is_fixed ? 0.0 : inv_inertia_of(b)

      rax = pax - xa
      ray = pay - ya
      rbx = pbx - xb
      rby = pby - yb

      ran = rax * ny - ray * nx
      rbn = rbx * ny - rby * nx
      k = inv_m_total + (ran * ran) * inv_ia + (rbn * rbn) * inv_ib
      return nil if k <= 0.000001

      # 位置補正
      j_pos = diff / k
      px_imp = j_pos * nx
      py_imp = j_pos * ny

      apply_world_transform_delta(a, inv_ma * px_imp, inv_ma * py_imp, ((rax * py_imp - ray * px_imp) * inv_ia * RAD_TO_DEG))
      unless is_fixed
        apply_world_transform_delta(b, -inv_mb * px_imp, -inv_mb * py_imp, -((rbx * py_imp - rby * px_imp) * inv_ib * RAD_TO_DEG))
      end

      # 速度補正
      w_rad_a = wa * DEG_TO_RAD
      w_rad_b = wb * DEG_TO_RAD
      vpa_x = vax - w_rad_a * ray
      vpa_y = vay + w_rad_a * rax
      vpb_x = vbx - w_rad_b * rby
      vpb_y = vby + w_rad_b * rbx

      rel_vn = (vpb_x - vpa_x) * nx + (vpb_y - vpa_y) * ny
      if (diff > 0.0 && rel_vn > 0.0) || (diff < 0.0 && rel_vn < 0.0)
        j_vel = rel_vn / k
        vx_imp = j_vel * nx
        vy_imp = j_vel * ny

        a.vx = vax + inv_ma * vx_imp
        a.vy = vay + inv_ma * vy_imp
        a.omega = wa + ((rax * vy_imp - ray * vx_imp) * inv_ia * RAD_TO_DEG)

        unless is_fixed
          b.vx = vbx - inv_mb * vx_imp
          b.vy = vby - inv_mb * vy_imp
          b.omega = wb - ((rbx * vy_imp - rby * vx_imp) * inv_ib * RAD_TO_DEG)
        end
      end

      true
    end
  end

  # ====================================================
  # 剛体物理パラメータと応答メソッドを備えたスプライト基底クラス
  # ====================================================
  class PhysicsSprite < Sprite
    def vx; @vx; end                       # X 速度（ピクセル/フレーム）
    def vx=(v); @vx = v; end               # X 速度を設定します
    def vy; @vy; end                       # Y 速度（ピクセル/フレーム）
    def vy=(v); @vy = v; end               # Y 速度を設定します
    def omega; @omega; end                 # 角速度（度/フレーム）
    def omega=(v); @omega = v; end         # 角速度を設定します
    def mass; @mass; end                   # 質量（`0` 以下で無限質量・静的扱い）
    def mass=(v); @mass = v; end           # 質量を設定します
    def inertia; @inertia; end             # 慣性モーメント（`nil` で自動推定）
    def inertia=(v); @inertia = v; end     # 慣性モーメントを設定します
    def restitution; @restitution; end     # 反発係数 (`0.0..1.0`)
    def restitution=(v); @restitution = v; end # 反発係数を設定します
    def friction; @friction; end           # 摩擦係数 (`0.0..1.0`)
    def friction=(v); @friction = v; end   # 摩擦係数を設定します

    # 剛体物理パラメータを備えたスプライトを生成する
    #
    # - `x` (`Float`): 配置 X 座標
    # - `y` (`Float`): 配置 Y 座標
    # - `image` (`Image`, `nil`): 描画する画像（省略時は `nil`）
    # - `vx` (`Float`): 初期 X 速度（ピクセル/フレーム等）
    # - `vy` (`Float`): 初期 Y 速度
    # - `omega` (`Float`): 初期角速度（度/フレーム等）
    # - `mass` (`Float`): 質量（`0` 以下で無限質量/静的扱い）
    # - `inertia` (`Float`, `nil`): 慣性モーメント（省略時はコライダー形状から自動推定）
    # - `restitution` (`Float`): 反発係数（`0.0`〜`1.0`）
    # - `friction` (`Float`): 摩擦係数（`0.0`〜`1.0`）
    # - `anchor` (`Symbol`, `Array<Float>`): 配置基準アンカー
    # - `pivot` (`Symbol`, `Array<Float>`): 回転・拡大縮小の支点ピボット
    # - `kwargs` (`Hash`): `Sprite#initialize` へ引き継ぐキーワード引数
    def initialize(x = 0.0, y = 0.0, image = nil,
                   vx: 0.0, vy: 0.0, omega: 0.0,
                   mass: 1.0, inertia: nil,
                   restitution: 0.3, friction: 0.5,
                   anchor: :center, pivot: :center, **kwargs)
      super(x, y, image, anchor: anchor, pivot: pivot, **kwargs)
      @vx = vx.to_f
      @vy = vy.to_f
      @omega = omega.to_f
      @mass = mass.to_f
      @inertia = inertia ? inertia.to_f : nil
      @restitution = restitution.to_f
      @friction = friction.to_f
    end

    # 1フレーム分の物理移動・回転積分とスプライト更新を行います。
    # 動的物体（`mass > 0`）の場合のみ `vx` / `vy` / `omega` を座標・角度へ反映し、続けて `Sprite#update`（アニメーション・Tween・子更新）を実行します。
    def update
      if @mass > 0.00001
        self.x += @vx if @vx != 0.0
        self.y += @vy if @vy != 0.0
        self.angle += @omega if @omega != 0.0
      end
      super
    end

    # 逆質量 (1 / mass)
    #
    # - 戻り値: `Float`
    def inv_mass
      @mass > 0.00001 ? 1.0 / @mass : 0.0
    end

    # 逆慣性モーメント (1 / inertia)
    #
    # - 戻り値: `Float`
    def inv_inertia
      inert = @inertia || Physics.inertia_of(collider, mass: @mass)
      inert > 0.00001 ? 1.0 / inert : 0.0
    end

    # 静的障害物との衝突物理応答を計算し、自身に即時反映
    #
    # - `hit` (`Zenoo::Collision::Hit`): 衝突判定結果
    # - `static_body` (`Sprite`, `Zenoo::Collision::Shape`, `nil`): 静的障害物オブジェクト
    # - `kwargs` (`Hash`): `Zenoo::Physics.resolve_static` に渡すオプション（`restitution:`, `friction:` 等）
    # - 戻り値: `Zenoo::Physics::Response` | `nil`
    def resolve_static(hit, static_body = nil, **kwargs)
      res = Physics.resolve_static(hit, self, static_body, **kwargs)
      res&.apply_to(self)
      res
    end

    # 別の動的物体との2体衝突物理応答を計算し、双方に即時反映
    #
    # - `hit` (`Zenoo::Collision::Hit`): 衝突判定結果
    # - `other_body` (`PhysicsSprite`, `Sprite`, `Zenoo::Collision::Shape`): 相手の物体
    # - `kwargs` (`Hash`): `Zenoo::Physics.resolve` に渡すオプション（`restitution:`, `friction:` 等）
    # - 戻り値: `Zenoo::Physics::PairResponse` | `nil`
    def resolve_collision(hit, other_body, **kwargs)
      res = Physics.resolve(hit, self, other_body, **kwargs)
      res&.apply_to(self, other_body)
      res
    end

    # タイルマップとの衝突物理応答を計算し、自身に即時反映
    #
    # - `tilemap` (`Tilemap`): 判定対象のタイルマップ
    # - `restitution:` (`Float`, `nil`): 反発係数（`0.0`〜`1.0`、省略時は `self.restitution`）
    # - `friction:` (`Float`, `nil`): 摩擦係数（`0.0`〜`1.0`、省略時は `self.friction`）
    # - `bounce_threshold:` (`Float`): 微小衝突時の反発カット閾値（デフォルト: `0.5`）
    # - `altitude:` (`Float`, `nil`): 対象の絶対高度。指定時は自分の高度より高い段差タイルも壁として衝突
    # - `step_tolerance:` (`Float`): 乗り越え許容高度差（ピクセル、デフォルト: `2.0`）
    # - 戻り値: `Zenoo::Physics::Response`, `nil`
    def resolve_tilemap(tilemap, restitution: nil, friction: nil, bounce_threshold: 0.5, altitude: nil, step_tolerance: 2.0)
      Physics.resolve_tilemap(
        self,
        tilemap,
        restitution: restitution,
        friction: friction,
        bounce_threshold: bounce_threshold,
        altitude: altitude,
        step_tolerance: step_tolerance
      )
    end

    # ====================================================
    # 座標変換ヘルパー
    # ====================================================

    # 自身のローカル座標 [lx, ly] を現在のワールド座標 [wx, wy] に変換
    #
    # - `lx` (`Float`): ローカル X 座標
    # - `ly` (`Float`): ローカル Y 座標
    # - 戻り値: `Array<Float>`（`[wx, wy]`）
    def local_to_world(lx, ly)
      Physics.local_to_world(self, lx, ly)
    end

    # ワールド座標 [wx, wy] を自身の現在のローカル座標 [lx, ly] に変換
    #
    # - `wx` (`Float`): ワールド X 座標
    # - `wy` (`Float`): ワールド Y 座標
    # - 戻り値: `Array<Float>`（`[lx, ly]`）
    def world_to_local(wx, wy)
      Physics.world_to_local(self, wx, wy)
    end

    # 相手スプライトとの現在の相対オフセット [ox, oy] と角度差 (deg) を計算
    #
    # - `other_sprite` (`PhysicsSprite`, `Object`): 相対位置を求める相手オブジェクト
    # - 戻り値: `Array`（`[[ox, oy], rel_angle]`）
    def relative_offset(other_sprite)
      Physics.relative_offset(self, other_sprite)
    end

    # ====================================================
    # 拘束ショートカット
    # ====================================================

    # 目標点への引っ張り拘束
    #
    # - `tx` (`Float`): 目標ワールド X 座標
    # - `ty` (`Float`): 目標ワールド Y 座標
    # - `offset` (`Array<Float>`, `nil`): 自身のローカル接続点 `[lx, ly]`（ピクセル）
    # - `kwargs` (`Hash`): `Zenoo::Physics.constrain_point` に渡すオプション（`stiffness:`, `damping:`）
    # - 戻り値: `Boolean` | `nil`
    def constrain_point(tx, ty, offset: nil, **kwargs)
      Physics.constrain_point(self, tx, ty, offset: offset, **kwargs)
    end

    # 相手物体（または固定点）とのピン結合
    #
    # - `other` (`PhysicsSprite`, `Object`, `Array<Float>`, `nil`): 結合相手または固定座標 `[x, y]`
    # - `point` (`Array<Float>`, `nil`): ワールド結合点 `[px, py]`（ピクセル）
    # - `offset_a` (`Array<Float>`, `nil`): 自身のローカル結合点 `[lx, ly]`（ピクセル）
    # - `offset_b` (`Array<Float>`, `nil`): 相手のローカル結合点 `[lx, ly]`（ピクセル）
    # - 戻り値: `Boolean` | `nil`
    def constrain_pin(other = nil, point: nil, offset_a: nil, offset_b: nil)
      Physics.constrain_pin(self, other, point: point, offset_a: offset_a, offset_b: offset_b)
    end

    # 相手物体との完全固定 (溶接 / リジッド結合)
    #
    # - `other` (`PhysicsSprite`, `Object`): 結合物体 B
    # - `offset` (`Array<Float>`, `nil`): 目標ローカル相対位置 `[ox, oy]`
    # - `angle` (`Float`, `nil`): 目標相対角度（度数法）
    # - `kwargs` (`Hash`): `Zenoo::Physics.constrain_weld` に渡すオプション（`stiffness:`）
    # - 戻り値: `Boolean` | `nil`
    def constrain_weld(other, offset: nil, angle: nil, **kwargs)
      Physics.constrain_weld(self, other, offset: offset, angle: angle, **kwargs)
    end

    # 相手物体との距離拘束 (ロッド / ロープ)
    #
    # - `other` (`PhysicsSprite`, `Object`, `Array<Float>`): 相手物体または固定座標 `[x, y]`
    # - `length` (`Float`, `nil`): 目標固定距離
    # - `min` (`Float`, `nil`): 最小距離
    # - `max` (`Float`, `nil`): 最大距離
    # - `offset_a` (`Array<Float>`, `nil`): 自身のローカル接続点 `[lx, ly]`（ピクセル）
    # - `offset_b` (`Array<Float>`, `nil`): 相手のローカル接続点 `[lx, ly]`（ピクセル）
    # - 戻り値: `Boolean` | `nil`
    def constrain_distance(other, length: nil, min: nil, max: nil, offset_a: nil, offset_b: nil)
      Physics.constrain_distance(self, other, length: length, min: min, max: max, offset_a: offset_a, offset_b: offset_b)
    end
  end
end

Physics       = Zenoo::Physics
PhysicsSprite = Zenoo::PhysicsSprite
