# frozen_string_literal: true

module Zenoo
  module Simple3D
    # ====================================================================
    # 3D 透視投影カメラ (Zenoo::Simple3D::Camera)
    # 角度は度数法 (deg)、座標系は右手系 (X: 右, Y: 上, Z: 手前)
    # ====================================================================
    class Camera
      def x; @x; end
      def x=(v); @x = v.to_f; end
      def y; @y; end
      def y=(v); @y = v.to_f; end
      def z; @z; end
      def z=(v); @z = v.to_f; end

      def target_x; @target_x; end
      def target_x=(v); @target_x = v.to_f; end
      def target_y; @target_y; end
      def target_y=(v); @target_y = v.to_f; end
      def target_z; @target_z; end
      def target_z=(v); @target_z = v.to_f; end

      def up_x; @up_x; end
      def up_x=(v); @up_x = v.to_f; end
      def up_y; @up_y; end
      def up_y=(v); @up_y = v.to_f; end
      def up_z; @up_z; end
      def up_z=(v); @up_z = v.to_f; end

      def fov; @fov; end
      def fov=(v); @fov = v.to_f; end
      def near; @near; end
      def near=(v); @near = v.to_f; end
      def far; @far; end
      def far=(v); @far = v.to_f; end
      def aspect; @aspect; end
      def aspect=(v); @aspect = v.nil? ? nil : v.to_f; end

      def initialize(x: 0.0, y: 2.0, z: 6.0,
                     target_x: 0.0, target_y: 0.0, target_z: 0.0,
                     up_x: 0.0, up_y: 1.0, up_z: 0.0,
                     fov: 60.0, near: 0.1, far: 500.0, aspect: nil)
        @x = x.to_f
        @y = y.to_f
        @z = z.to_f
        @target_x = target_x.to_f
        @target_y = target_y.to_f
        @target_z = target_z.to_f
        @up_x = up_x.to_f
        @up_y = up_y.to_f
        @up_z = up_z.to_f
        @fov = fov.to_f
        @near = near.to_f
        @far = far.to_f
        @aspect = aspect.nil? ? nil : aspect.to_f
      end

      # z = 0 の平面が 2D ピクセル座標 (0..width, 0..height) と 1:1 一致する Y 下向きカメラ
      # 右手系・CCW 表・カリング正常のまま z > 0 が奥、z < 0 が手前に配置される
      def self.screen_2d(width: nil, height: nil, fov: 60.0, near: 1.0, far: 10000.0)
        w = (width || Window.width).to_f
        h = (height || Window.height).to_f
        fov_f = fov.to_f
        dist = (h * 0.5) / Math.tan(fov_f * 0.5 * DEG2RAD)
        asp = h > 0.0 ? (w / h) : (16.0 / 9.0)
        new(
          x: w * 0.5, y: h * 0.5, z: -dist,
          target_x: w * 0.5, target_y: h * 0.5, target_z: 0.0,
          up_x: 0.0, up_y: -1.0, up_z: 0.0,
          fov: fov_f, near: near, far: far, aspect: asp
        )
      end

      def set_position(x, y, z)
        @x = x.to_f
        @y = y.to_f
        @z = z.to_f
        self
      end

      def set_target(x, y, z)
        @target_x = x.to_f
        @target_y = y.to_f
        @target_z = z.to_f
        self
      end

      # 現在位置から yaw / pitch (度数法) 方向を向く (yaw=0 で -Z 方向)
      def look_from_angles(yaw, pitch)
        p_deg = pitch.to_f.clamp(-89.0, 89.0)
        y_rad = yaw.to_f * DEG2RAD
        p_rad = p_deg * DEG2RAD
        cp = Math.cos(p_rad)
        fx = -Math.sin(y_rad) * cp
        fy = Math.sin(p_rad)
        fz = -Math.cos(y_rad) * cp
        @target_x = @x + fx
        @target_y = @y + fy
        @target_z = @z + fz
        self
      end

      # 注視点の周囲を distance / yaw / pitch (度数法) で周回配置
      def orbit(tx, ty, tz, distance:, yaw:, pitch:)
        @target_x = tx.to_f
        @target_y = ty.to_f
        @target_z = tz.to_f
        p_deg = pitch.to_f.clamp(-89.0, 89.0)
        y_rad = yaw.to_f * DEG2RAD
        p_rad = p_deg * DEG2RAD
        d = distance.to_f
        cp = Math.cos(p_rad)
        @x = @target_x + Math.sin(y_rad) * cp * d
        @y = @target_y + Math.sin(p_rad) * d
        @z = @target_z + Math.cos(y_rad) * cp * d
        self
      end

      def forward
        Vec3.new(@target_x - @x, @target_y - @y, @target_z - @z).normalize
      end

      def right
        forward.cross(Vec3.new(@up_x, @up_y, @up_z)).normalize
      end

      def view_matrix
        Mat4.look_at(
          Vec3.new(@x, @y, @z),
          Vec3.new(@target_x, @target_y, @target_z),
          Vec3.new(@up_x, @up_y, @up_z)
        )
      end

      def projection_matrix
        asp = if @aspect
                @aspect
              else
                w = Window.width.to_f
                h = Window.height.to_f
                h > 0.0 ? (w / h) : (16.0 / 9.0)
              end
        Mat4.perspective(@fov, asp, @near, @far)
      end

      def view_projection_matrix
        projection_matrix * view_matrix
      end

      # ワールド座標 (wx, wy, wz) を 2D 画面座標 [sx, sy, depth] へ投影
      # カメラ背後の場合は nil を返す
      def project(wx, wy, wz, width: nil, height: nil)
        vp = view_projection_matrix.m
        vx = wx.to_f
        vy = wy.to_f
        vz = wz.to_f

        cx = vp[0] * vx + vp[4] * vy + vp[8]  * vz + vp[12]
        cy = vp[1] * vx + vp[5] * vy + vp[9]  * vz + vp[13]
        cz = vp[2] * vx + vp[6] * vy + vp[10] * vz + vp[14]
        cw = vp[3] * vx + vp[7] * vy + vp[11] * vz + vp[15]
        return nil if cw <= 1.0e-6

        inv_w = 1.0 / cw
        ndc_x = cx * inv_w
        ndc_y = cy * inv_w
        ndc_z = cz * inv_w

        scr_w = width ? width.to_f : Window.width.to_f
        scr_h = height ? height.to_f : Window.height.to_f
        sx = (ndc_x * 0.5 + 0.5) * scr_w
        sy = (0.5 - ndc_y * 0.5) * scr_h
        [sx, sy, ndc_z]
      end

      # 画面座標 (sx, sy) を通る 3D レイ [origin(Vec3), dir(Vec3)] を返す
      def screen_to_ray(sx, sy, width: nil, height: nil)
        scr_w = (width || Window.width).to_f
        scr_h = (height || Window.height).to_f
        asp = @aspect || (scr_h > 0.0 ? scr_w / scr_h : (16.0 / 9.0))
        ndc_x = (sx.to_f / scr_w) * 2.0 - 1.0
        ndc_y = 1.0 - (sy.to_f / scr_h) * 2.0
        tan_half = Math.tan(@fov * 0.5 * DEG2RAD)

        fwd = forward
        rgt = right
        cam_up = rgt.cross(fwd)

        dx = fwd.x + rgt.x * (ndc_x * tan_half * asp) + cam_up.x * (ndc_y * tan_half)
        dy = fwd.y + rgt.y * (ndc_x * tan_half * asp) + cam_up.y * (ndc_y * tan_half)
        dz = fwd.z + rgt.z * (ndc_x * tan_half * asp) + cam_up.z * (ndc_y * tan_half)
        dir = Vec3.new(dx, dy, dz).normalize
        [Vec3.new(@x, @y, @z), dir]
      end

      # 画面座標 (sx, sy) から水平面 y = plane_y との交点 (Vec3) を返す
      # 平行またはカメラ背後の場合は nil を返す
      def screen_to_plane_y(sx, sy, plane_y = 0.0, width: nil, height: nil)
        orig, dir = screen_to_ray(sx, sy, width: width, height: height)
        return nil if dir.y.abs < 1.0e-6

        py = plane_y.to_f
        t = (py - orig.y) / dir.y
        return nil if t <= 0.0

        Vec3.new(orig.x + dir.x * t, py, orig.z + dir.z * t)
      end
    end
  end
end
