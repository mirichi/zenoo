# frozen_string_literal: true

module Zenoo
  module Simple3D
    DEG2RAD = Math::PI / 180.0

    # ====================================================================
    # 3次元ベクトル (Zenoo::Simple3D::Vec3)
    # 右手系座標 (X: 右, Y: 上, Z: 手前)
    # ====================================================================
    class Vec3
      def x; @x; end
      def x=(v); @x = v.to_f; end
      def y; @y; end
      def y=(v); @y = v.to_f; end
      def z; @z; end
      def z=(v); @z = v.to_f; end

      def initialize(x = 0.0, y = 0.0, z = 0.0)
        @x = x.to_f
        @y = y.to_f
        @z = z.to_f
      end

      def self.zero; new(0.0, 0.0, 0.0); end
      def self.up; new(0.0, 1.0, 0.0); end
      def self.right; new(1.0, 0.0, 0.0); end
      def self.forward; new(0.0, 0.0, -1.0); end

      def +(other)
        Vec3.new(@x + other.x, @y + other.y, @z + other.z)
      end

      def -(other)
        Vec3.new(@x - other.x, @y - other.y, @z - other.z)
      end

      def *(scalar)
        s = scalar.to_f
        Vec3.new(@x * s, @y * s, @z * s)
      end

      def /(scalar)
        inv = 1.0 / scalar.to_f
        Vec3.new(@x * inv, @y * inv, @z * inv)
      end

      def -@
        Vec3.new(-@x, -@y, -@z)
      end

      def dot(other)
        @x * other.x + @y * other.y + @z * other.z
      end

      def cross(other)
        Vec3.new(
          @y * other.z - @z * other.y,
          @z * other.x - @x * other.z,
          @x * other.y - @y * other.x
        )
      end

      def length_sq
        @x * @x + @y * @y + @z * @z
      end

      def length
        Math.sqrt(length_sq)
      end

      def normalize
        len = length
        return Vec3.new(0.0, 0.0, 0.0) if len < 1.0e-8

        inv = 1.0 / len
        Vec3.new(@x * inv, @y * inv, @z * inv)
      end

      def lerp(other, t)
        f = t.to_f
        Vec3.new(
          @x + (other.x - @x) * f,
          @y + (other.y - @y) * f,
          @z + (other.z - @z) * f
        )
      end

      def distance(other)
        dx = @x - other.x
        dy = @y - other.y
        dz = @z - other.z
        Math.sqrt(dx * dx + dy * dy + dz * dz)
      end

      def to_a
        [@x, @y, @z]
      end
    end

    # ====================================================================
    # 4x4 列優先変換行列 (Zenoo::Simple3D::Mat4)
    # OpenGL / WebGL2 の uniform mat4 にそのまま渡せる 16 Float 配列を保持
    # 回転角はすべて度数法 (deg)
    # ====================================================================
    class Mat4
      def m; @m; end

      def initialize(elements = nil)
        if elements
          @m = Array.new(16, 0.0)
          i = 0
          while i < 16
            @m[i] = elements[i].to_f
            i += 1
          end
        else
          @m = [
            1.0, 0.0, 0.0, 0.0,
            0.0, 1.0, 0.0, 0.0,
            0.0, 0.0, 1.0, 0.0,
            0.0, 0.0, 0.0, 1.0
          ]
        end
      end

      def to_a
        @m
      end

      def self.identity
        new
      end

      def self.translation(x, y, z)
        new([
          1.0, 0.0, 0.0, 0.0,
          0.0, 1.0, 0.0, 0.0,
          0.0, 0.0, 1.0, 0.0,
          x.to_f, y.to_f, z.to_f, 1.0
        ])
      end

      def self.scaling(sx, sy = nil, sz = nil)
        xf = sx.to_f
        yf = sy.nil? ? xf : sy.to_f
        zf = sz.nil? ? xf : sz.to_f
        new([
          xf,  0.0, 0.0, 0.0,
          0.0, yf,  0.0, 0.0,
          0.0, 0.0, zf,  0.0,
          0.0, 0.0, 0.0, 1.0
        ])
      end

      def self.rotation_x(deg)
        rad = deg.to_f * DEG2RAD
        c = Math.cos(rad)
        s = Math.sin(rad)
        new([
          1.0, 0.0, 0.0, 0.0,
          0.0, c,   s,   0.0,
          0.0, -s,  c,   0.0,
          0.0, 0.0, 0.0, 1.0
        ])
      end

      def self.rotation_y(deg)
        rad = deg.to_f * DEG2RAD
        c = Math.cos(rad)
        s = Math.sin(rad)
        new([
          c,   0.0, -s,  0.0,
          0.0, 1.0, 0.0, 0.0,
          s,   0.0, c,   0.0,
          0.0, 0.0, 0.0, 1.0
        ])
      end

      def self.rotation_z(deg)
        rad = deg.to_f * DEG2RAD
        c = Math.cos(rad)
        s = Math.sin(rad)
        new([
          c,   s,   0.0, 0.0,
          -s,  c,   0.0, 0.0,
          0.0, 0.0, 1.0, 0.0,
          0.0, 0.0, 0.0, 1.0
        ])
      end

      # Y -> X -> Z 順のオイラー角回転行列 (度数法)
      def self.rotation_yxz(rx, ry, rz)
        rotation_y(ry) * rotation_x(rx) * rotation_z(rz)
      end

      # 平行移動 * 回転(Y->X->Z) * スケール の合成モデル行列 (角度は度数法)
      def self.trs(x, y, z, rx: 0.0, ry: 0.0, rz: 0.0, sx: 1.0, sy: 1.0, sz: 1.0)
        tx = x.to_f
        ty = y.to_f
        tz = z.to_f
        rxf = rx.to_f * DEG2RAD
        ryf = ry.to_f * DEG2RAD
        rzf = rz.to_f * DEG2RAD
        sxf = sx.to_f
        syf = sy.to_f
        szf = sz.to_f

        cx = Math.cos(rxf); snx = Math.sin(rxf)
        cy = Math.cos(ryf); sny = Math.sin(ryf)
        cz = Math.cos(rzf); snz = Math.sin(rzf)

        # R = Ry * Rx * Rz (column-major)
        r00 = cy * cz + sny * snx * snz
        r01 = cx * snz
        r02 = -sny * cz + cy * snx * snz

        r10 = -cy * snz + sny * snx * cz
        r11 = cx * cz
        r12 = sny * snz + cy * snx * cz

        r20 = sny * cx
        r21 = -snx
        r22 = cy * cx

        new([
          r00 * sxf, r01 * sxf, r02 * sxf, 0.0,
          r10 * syf, r11 * syf, r12 * syf, 0.0,
          r20 * szf, r21 * szf, r22 * szf, 0.0,
          tx,        ty,        tz,        1.0
        ])
      end

      # 透視投影行列 (右手系, NDC Z は -1..1, fov_y は度数法)
      def self.perspective(fov_y, aspect, near, far)
        fov_rad = fov_y.to_f * DEG2RAD
        f = 1.0 / Math.tan(fov_rad * 0.5)
        asp = aspect.to_f
        n = near.to_f
        fr = far.to_f
        inv_nf = 1.0 / (n - fr)

        new([
          f / asp, 0.0, 0.0,                    0.0,
          0.0,     f,   0.0,                    0.0,
          0.0,     0.0, (fr + n) * inv_nf,     -1.0,
          0.0,     0.0, (2.0 * fr * n) * inv_nf, 0.0
        ])
      end

      # 正射影行列 (右手系, NDC Z は -1..1)
      def self.orthographic(left, right, bottom, top, near, far)
        l = left.to_f;   r = right.to_f
        b = bottom.to_f; t = top.to_f
        n = near.to_f;   fr = far.to_f
        rl = 1.0 / (r - l)
        tb = 1.0 / (t - b)
        fn = 1.0 / (fr - n)

        new([
          2.0 * rl,     0.0,          0.0,          0.0,
          0.0,          2.0 * tb,     0.0,          0.0,
          0.0,          0.0,         -2.0 * fn,     0.0,
          -(r + l) * rl, -(t + b) * tb, -(fr + n) * fn, 1.0
        ])
      end

      # ビュー行列 (右手系)
      def self.look_at(eye, target, up = Vec3.up)
        fx = target.x - eye.x
        fy = target.y - eye.y
        fz = target.z - eye.z
        flen = Math.sqrt(fx * fx + fy * fy + fz * fz)
        if flen < 1.0e-8
          fx = 0.0; fy = 0.0; fz = -1.0
        else
          inv = 1.0 / flen
          fx *= inv; fy *= inv; fz *= inv
        end

        # s = normalize(f x up)
        sx = fy * up.z - fz * up.y
        sy = fz * up.x - fx * up.z
        sz = fx * up.y - fy * up.x
        slen = Math.sqrt(sx * sx + sy * sy + sz * sz)
        if slen < 1.0e-8
          # up と forward が平行な場合のフォールバック軸
          sx = 1.0; sy = 0.0; sz = 0.0
        else
          inv = 1.0 / slen
          sx *= inv; sy *= inv; sz *= inv
        end

        # u = s x f
        ux = sy * fz - sz * fy
        uy = sz * fx - sx * fz
        uz = sx * fy - sy * fx

        ex = eye.x; ey = eye.y; ez = eye.z
        new([
          sx,  ux, -fx, 0.0,
          sy,  uy, -fy, 0.0,
          sz,  uz, -fz, 0.0,
          -(sx * ex + sy * ey + sz * ez),
          -(ux * ex + uy * ey + uz * ez),
          (fx * ex + fy * ey + fz * ez),
          1.0
        ])
      end

      def *(other)
        a = @m
        b = other.m
        out = Array.new(16, 0.0)
        col = 0
        while col < 4
          c4 = col * 4
          b0 = b[c4]
          b1 = b[c4 + 1]
          b2 = b[c4 + 2]
          b3 = b[c4 + 3]
          out[c4]     = a[0] * b0 + a[4] * b1 + a[8]  * b2 + a[12] * b3
          out[c4 + 1] = a[1] * b0 + a[5] * b1 + a[9]  * b2 + a[13] * b3
          out[c4 + 2] = a[2] * b0 + a[6] * b1 + a[10] * b2 + a[14] * b3
          out[c4 + 3] = a[3] * b0 + a[7] * b1 + a[11] * b2 + a[15] * b3
          col += 1
        end
        Mat4.new(out)
      end

      def transform_point(v)
        m = @m
        vx = v.x; vy = v.y; vz = v.z
        x = m[0] * vx + m[4] * vy + m[8]  * vz + m[12]
        y = m[1] * vx + m[5] * vy + m[9]  * vz + m[13]
        z = m[2] * vx + m[6] * vy + m[10] * vz + m[14]
        w = m[3] * vx + m[7] * vy + m[11] * vz + m[15]
        if w != 0.0 && w != 1.0
          inv_w = 1.0 / w
          Vec3.new(x * inv_w, y * inv_w, z * inv_w)
        else
          Vec3.new(x, y, z)
        end
      end

      def transform_direction(v)
        m = @m
        vx = v.x; vy = v.y; vz = v.z
        Vec3.new(
          m[0] * vx + m[4] * vy + m[8]  * vz,
          m[1] * vx + m[5] * vy + m[9]  * vz,
          m[2] * vx + m[6] * vy + m[10] * vz
        )
      end
    end
  end
end
