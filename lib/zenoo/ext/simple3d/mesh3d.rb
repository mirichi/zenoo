# frozen_string_literal: true

module Zenoo
  module Simple3D
    # ====================================================================
    # 3D メッシュ (Zenoo::Simple3D::Mesh3D)
    # 頂点フォーマット: [x, y, z, nx, ny, nz, u, v, r, g, b, a] (12 floats / vertex)
    # 右手系・反時計回り (CCW) を表面とする
    # 公開色引数はすべて 0..255
    # ====================================================================
    class Mesh3D
      INV_255 = 1.0 / 255.0

      def vertex_buffer; @buffer; end
      def image; @buffer.image; end
      def image=(v); @buffer.image = v; end
      def shader; @buffer.shader; end
      def shader=(v); @buffer.shader = v; end
      def blend; @buffer.blend; end
      def blend=(v); @buffer.blend = v; end
      def vertex_count; @buffer.count; end
      def index_count; @buffer.index_count; end

      # 頂点配列 (12 floats/頂点、色成分は 0..255) とインデックス配列から Mesh3D を構築
      def self.from_data(vertices, indices = nil, image: nil, shader: nil, blend: :alpha)
        verts = vertices.map(&:to_f)
        vi = 8
        while vi + 3 < verts.length
          verts[vi]     = (verts[vi]     * INV_255).clamp(0.0, 1.0)
          verts[vi + 1] = (verts[vi + 1] * INV_255).clamp(0.0, 1.0)
          verts[vi + 2] = (verts[vi + 2] * INV_255).clamp(0.0, 1.0)
          verts[vi + 3] = (verts[vi + 3] * INV_255).clamp(0.0, 1.0)
          vi += VERTEX_STRIDE
        end

        v_count = verts.length / VERTEX_STRIDE
        idxs = indices ? indices.map(&:to_i) : nil
        new(verts, idxs, v_count, image: image, shader: shader, blend: blend)
      end

      def initialize(packed_or_floats, indices, vertex_count, image: nil, shader: nil, blend: :alpha)
        bin = packed_or_floats.is_a?(String) ? packed_or_floats : packed_or_floats.pack("f*")
        @buffer = VertexBuffer.new(
          data: bin,
          indices: indices,
          count: vertex_count,
          pipeline: Simple3D.pipeline,
          image: image,
          shader: shader,
          blend: blend || :alpha
        )
      end

      # @api private
      def self.__push_v(verts, x, y, z, nx, ny, nz, u, v, r, g, b, a)
        verts << x << y << z << nx << ny << nz << u << v << r << g << b << a
      end

      # 板ポリゴン (ビルボード / 2D 座標融合カード用) を生成
      # - `anchor:`: `:center`, `:bottom_center`, `:top_left`
      # - `y_down:`: `false` は Y 上向き 3D / ビルボード用、`true` は `Camera.screen_2d` 用
      def self.quad(width = 1.0, height = 1.0, anchor: :center, y_down: false, color: :white, image: nil)
        w = width.to_f
        h = height.to_f
        cr, cg, cb, ca = Backend.normalize_color(color)
        verts = []

        if y_down
          case anchor
          when :center
            x0 = -w * 0.5; x1 = w * 0.5
            y0 = -h * 0.5; y1 = h * 0.5
          when :bottom_center
            x0 = -w * 0.5; x1 = w * 0.5
            y0 = -h;       y1 = 0.0
          when :top_left
            x0 = 0.0;      x1 = w
            y0 = 0.0;      y1 = h
          else
            raise ArgumentError, "Unknown quad anchor: #{anchor.inspect}"
          end
          __push_v(verts, x0, y0, 0.0, 0.0, 0.0, -1.0, 0.0, 0.0, cr, cg, cb, ca)
          __push_v(verts, x0, y1, 0.0, 0.0, 0.0, -1.0, 0.0, 1.0, cr, cg, cb, ca)
          __push_v(verts, x1, y1, 0.0, 0.0, 0.0, -1.0, 1.0, 1.0, cr, cg, cb, ca)
          __push_v(verts, x1, y0, 0.0, 0.0, 0.0, -1.0, 1.0, 0.0, cr, cg, cb, ca)
        else
          case anchor
          when :center
            x0 = -w * 0.5; x1 = w * 0.5
            y0 = -h * 0.5; y1 = h * 0.5
          when :bottom_center
            x0 = -w * 0.5; x1 = w * 0.5
            y0 = 0.0;      y1 = h
          when :top_left
            x0 = 0.0;      x1 = w
            y0 = -h;       y1 = 0.0
          else
            raise ArgumentError, "Unknown quad anchor: #{anchor.inspect}"
          end
          __push_v(verts, x0, y0, 0.0, 0.0, 0.0, 1.0, 0.0, 1.0, cr, cg, cb, ca)
          __push_v(verts, x1, y0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, cr, cg, cb, ca)
          __push_v(verts, x1, y1, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, cr, cg, cb, ca)
          __push_v(verts, x0, y1, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, cr, cg, cb, ca)
        end

        new(verts, [0, 1, 2, 0, 2, 3], 4, image: image)
      end

      # 直方体メッシュを生成
      def self.box(width = 1.0, height = 1.0, depth = 1.0, color: :white, image: nil)
        hw = width.to_f * 0.5
        hh = height.to_f * 0.5
        hd = depth.to_f * 0.5
        cr, cg, cb, ca = Backend.normalize_color(color)

        verts = []
        idxs = []

        faces = [
          # +Z (Front)
          [[0.0, 0.0, 1.0],  [-hw, -hh,  hd], [ hw, -hh,  hd], [ hw,  hh,  hd], [-hw,  hh,  hd]],
          # -Z (Back)
          [[0.0, 0.0, -1.0], [ hw, -hh, -hd], [-hw, -hh, -hd], [-hw,  hh, -hd], [ hw,  hh, -hd]],
          # +X (Right)
          [[1.0, 0.0, 0.0],  [ hw, -hh,  hd], [ hw, -hh, -hd], [ hw,  hh, -hd], [ hw,  hh,  hd]],
          # -X (Left)
          [[-1.0, 0.0, 0.0], [-hw, -hh, -hd], [-hw, -hh,  hd], [-hw,  hh,  hd], [-hw,  hh, -hd]],
          # +Y (Top)
          [[0.0, 1.0, 0.0],  [-hw,  hh,  hd], [ hw,  hh,  hd], [ hw,  hh, -hd], [-hw,  hh, -hd]],
          # -Y (Bottom)
          [[0.0, -1.0, 0.0], [-hw, -hh, -hd], [ hw, -hh, -hd], [ hw, -hh,  hd], [-hw, -hh,  hd]]
        ]

        fi = 0
        while fi < faces.length
          f = faces[fi]
          n = f[0]
          p0 = f[1]; p1 = f[2]; p2 = f[3]; p3 = f[4]
          base = fi * 4
          __push_v(verts, p0[0], p0[1], p0[2], n[0], n[1], n[2], 0.0, 1.0, cr, cg, cb, ca)
          __push_v(verts, p1[0], p1[1], p1[2], n[0], n[1], n[2], 1.0, 1.0, cr, cg, cb, ca)
          __push_v(verts, p2[0], p2[1], p2[2], n[0], n[1], n[2], 1.0, 0.0, cr, cg, cb, ca)
          __push_v(verts, p3[0], p3[1], p3[2], n[0], n[1], n[2], 0.0, 0.0, cr, cg, cb, ca)
          idxs << base << base + 1 << base + 2 << base << base + 2 << base + 3
          fi += 1
        end

        new(verts, idxs, 24, image: image)
      end

      # XZ 平面メッシュを生成 (法線 +Y)
      def self.plane(width = 10.0, depth = 10.0, cols: 1, rows: 1, uv_scale: 1.0, color: :white, image: nil)
        w = width.to_f
        d = depth.to_f
        nx = [cols.to_i, 1].max
        nz = [rows.to_i, 1].max
        uvs = uv_scale.to_f
        cr, cg, cb, ca = Backend.normalize_color(color)

        hw = w * 0.5
        hd = d * 0.5
        verts = []
        iz = 0
        while iz <= nz
          tz = iz.to_f / nz.to_f
          pz = -hd + tz * d
          v = tz * uvs
          ix = 0
          while ix <= nx
            tx = ix.to_f / nx.to_f
            px = -hw + tx * w
            u = tx * uvs
            __push_v(verts, px, 0.0, pz, 0.0, 1.0, 0.0, u, v, cr, cg, cb, ca)
            ix += 1
          end
          iz += 1
        end

        idxs = []
        stride = nx + 1
        iz = 0
        while iz < nz
          ix = 0
          while ix < nx
            i00 = iz * stride + ix
            i10 = i00 + 1
            i01 = (iz + 1) * stride + ix
            i11 = i01 + 1
            # +Y 向き CCW: (i00 -> i01 -> i10), (i10 -> i01 -> i11)
            idxs << i00 << i01 << i10 << i10 << i01 << i11
            ix += 1
          end
          iz += 1
        end

        new(verts, idxs, (nx + 1) * (nz + 1), image: image)
      end

      # 球メッシュを生成
      def self.sphere(radius = 0.5, slices: 16, stacks: 12, color: :white, image: nil)
        r = radius.to_f
        sl = [slices.to_i, 3].max
        st = [stacks.to_i, 2].max
        cr, cg, cb, ca = Backend.normalize_color(color)

        verts = []
        iy = 0
        while iy <= st
          v = iy.to_f / st.to_f
          phi = v * Math::PI
          sp = Math.sin(phi)
          cp = Math.cos(phi)
          ix = 0
          while ix <= sl
            u = ix.to_f / sl.to_f
            theta = u * Math::PI * 2.0
            st_a = Math.sin(theta)
            ct_a = Math.cos(theta)
            nx = sp * ct_a
            ny = cp
            nz = sp * st_a
            __push_v(verts, nx * r, ny * r, nz * r, nx, ny, nz, u, v, cr, cg, cb, ca)
            ix += 1
          end
          iy += 1
        end

        idxs = []
        stride = sl + 1
        iy = 0
        while iy < st
          ix = 0
          while ix < sl
            i00 = iy * stride + ix
            i10 = i00 + 1
            i01 = (iy + 1) * stride + ix
            i11 = i01 + 1
            idxs << i00 << i10 << i01 << i10 << i11 << i01
            ix += 1
          end
          iy += 1
        end

        new(verts, idxs, (sl + 1) * (st + 1), image: image)
      end

      # 円柱 / 円錐台メッシュを生成 (Y 軸中心, -height/2 .. +height/2)
      def self.cylinder(radius = 0.5, height = 1.0, slices: 16, radius_top: nil, color: :white, image: nil)
        rb = radius.to_f
        rt = radius_top.nil? ? rb : radius_top.to_f
        hh = height.to_f * 0.5
        sl = [slices.to_i, 3].max
        cr, cg, cb, ca = Backend.normalize_color(color)

        verts = []
        idxs = []

        # 側面の傾き法線成分
        slope_y = rb - rt
        ny_len = Math.sqrt(height.to_f * height.to_f + slope_y * slope_y)
        side_ny = ny_len > 1.0e-8 ? (slope_y / ny_len) : 0.0
        side_nr = ny_len > 1.0e-8 ? (height.to_f / ny_len) : 1.0

        # 側面
        i = 0
        while i <= sl
          u = i.to_f / sl.to_f
          ang = u * Math::PI * 2.0
          ca_v = Math.cos(ang)
          sa_v = Math.sin(ang)
          nx = ca_v * side_nr
          nz = sa_v * side_nr
          __push_v(verts, ca_v * rt,  hh, sa_v * rt, nx, side_ny, nz, u, 0.0, cr, cg, cb, ca)
          __push_v(verts, ca_v * rb, -hh, sa_v * rb, nx, side_ny, nz, u, 1.0, cr, cg, cb, ca)
          i += 1
        end

        i = 0
        while i < sl
          t0 = i * 2
          b0 = t0 + 1
          t1 = t0 + 2
          b1 = t0 + 3
          idxs << t0 << t1 << b0 << t1 << b1 << b0
          i += 1
        end

        # 上面キャップ
        if rt > 1.0e-6
          center_idx = verts.length / VERTEX_STRIDE
          __push_v(verts, 0.0, hh, 0.0, 0.0, 1.0, 0.0, 0.5, 0.5, cr, cg, cb, ca)
          ring_start = center_idx + 1
          i = 0
          while i <= sl
            ang = (i.to_f / sl.to_f) * Math::PI * 2.0
            ca_v = Math.cos(ang)
            sa_v = Math.sin(ang)
            __push_v(verts, ca_v * rt, hh, sa_v * rt, 0.0, 1.0, 0.0, 0.5 + ca_v * 0.5, 0.5 + sa_v * 0.5, cr, cg, cb, ca)
            i += 1
          end
          i = 0
          while i < sl
            idxs << center_idx << (ring_start + i + 1) << (ring_start + i)
            i += 1
          end
        end

        # 下面キャップ
        if rb > 1.0e-6
          center_idx = verts.length / VERTEX_STRIDE
          __push_v(verts, 0.0, -hh, 0.0, 0.0, -1.0, 0.0, 0.5, 0.5, cr, cg, cb, ca)
          ring_start = center_idx + 1
          i = 0
          while i <= sl
            ang = (i.to_f / sl.to_f) * Math::PI * 2.0
            ca_v = Math.cos(ang)
            sa_v = Math.sin(ang)
            __push_v(verts, ca_v * rb, -hh, sa_v * rb, 0.0, -1.0, 0.0, 0.5 + ca_v * 0.5, 0.5 - sa_v * 0.5, cr, cg, cb, ca)
            i += 1
          end
          i = 0
          while i < sl
            idxs << center_idx << (ring_start + i) << (ring_start + i + 1)
            i += 1
          end
        end

        new(verts, idxs, verts.length / VERTEX_STRIDE, image: image)
      end

      # Wavefront .obj テキストから Mesh3D を生成
      # v / vt / vn / f (多角形ファン分割・負インデックス・法線なし時フラット法線自動計算)
      def self.parse_obj(text, scale: 1.0, color: :white, image: nil)
        sc = scale.to_f
        cr, cg, cb, ca = Backend.normalize_color(color)

        positions = []
        uvs = []
        normals = []
        verts = []
        idxs = []

        lines = text.to_s.split(/\r?\n/)
        li = 0
        while li < lines.length
          line = lines[li].strip
          li += 1
          next if line.empty? || line.start_with?("#")

          parts = line.split(/\s+/)
          tag = parts[0]
          if tag == "v" && parts.length >= 4
            positions << [parts[1].to_f * sc, parts[2].to_f * sc, parts[3].to_f * sc]
          elsif tag == "vt" && parts.length >= 3
            uvs << [parts[1].to_f, 1.0 - parts[2].to_f]
          elsif tag == "vn" && parts.length >= 4
            normals << [parts[1].to_f, parts[2].to_f, parts[3].to_f]
          elsif tag == "f" && parts.length >= 4
            face_verts = []
            pi = 1
            while pi < parts.length
              toks = parts[pi].split("/")
              p_idx = __resolve_obj_index(toks[0], positions.length)
              t_idx = (toks.length >= 2 && toks[1] && !toks[1].empty?) ? __resolve_obj_index(toks[1], uvs.length) : nil
              n_idx = (toks.length >= 3 && toks[2] && !toks[2].empty?) ? __resolve_obj_index(toks[2], normals.length) : nil
              face_verts << [p_idx, t_idx, n_idx] if p_idx
              pi += 1
            end

            fi = 1
            while fi + 1 < face_verts.length
              fv0 = face_verts[0]
              fv1 = face_verts[fi]
              fv2 = face_verts[fi + 1]

              p0 = positions[fv0[0]]
              p1 = positions[fv1[0]]
              p2 = positions[fv2[0]]
              next unless p0 && p1 && p2

              fn = nil
              if fv0[2].nil? || fv1[2].nil? || fv2[2].nil?
                ux = p1[0] - p0[0]; uy = p1[1] - p0[1]; uz = p1[2] - p0[2]
                vx = p2[0] - p0[0]; vy = p2[1] - p0[1]; vz = p2[2] - p0[2]
                nx = uy * vz - uz * vy
                ny = uz * vx - ux * vz
                nz = ux * vy - uy * vx
                nlen = Math.sqrt(nx * nx + ny * ny + nz * nz)
                fn = nlen > 1.0e-8 ? [nx / nlen, ny / nlen, nz / nlen] : [0.0, 1.0, 0.0]
              end

              tri = [fv0, fv1, fv2]
              ti = 0
              while ti < 3
                fv = tri[ti]
                pos = positions[fv[0]]
                uv = fv[1] ? uvs[fv[1]] : nil
                nrm = fv[2] ? normals[fv[2]] : fn
                nrm ||= [0.0, 1.0, 0.0]
                u = uv ? uv[0] : 0.0
                v = uv ? uv[1] : 0.0
                idxs << (verts.length / VERTEX_STRIDE)
                __push_v(verts, pos[0], pos[1], pos[2], nrm[0], nrm[1], nrm[2], u, v, cr, cg, cb, ca)
                ti += 1
              end

              fi += 1
            end
          end
        end

        new(verts, idxs, verts.length / VERTEX_STRIDE, image: image)
      end

      # Wavefront .obj ファイルから Mesh3D を読み込む
      def self.load_obj(path, scale: 1.0, color: :white, image: nil)
        text = File.read(path.to_s)
        parse_obj(text, scale: scale, color: color, image: image)
      end

      # @api private
      def self.__resolve_obj_index(token, count)
        return nil if token.nil? || token.empty? || count <= 0

        idx = token.to_i
        if idx > 0
          res = idx - 1
        elsif idx < 0
          res = count + idx
        else
          return nil
        end
        (res >= 0 && res < count) ? res : nil
      end

      # 単体描画 (Simple3D.render ブロック外からでも利用可能)
      def draw(camera,
               x: 0.0, y: 0.0, z: 0.0,
               rx: 0.0, ry: 0.0, rz: 0.0,
               scale: nil, sx: 1.0, sy: 1.0, sz: 1.0,
               model: nil,
               color: :white, alpha: 255,
               image: nil, shader: nil, uniforms: nil, blend: nil,
               light_dir: nil, light_color: nil, ambient: nil,
               fog_color: nil, fog_near: nil, fog_far: nil,
               unlit: false,
               alpha_cutoff: 0.0,
               billboard: nil)
        native_mesh = @buffer.native_mesh
        return unless native_mesh && @buffer.count > 0

        m_mat = if model
                  model.is_a?(Mat4) ? model.m : model
                else
                  esx = (scale.nil? ? sx : scale).to_f
                  esy = (scale.nil? ? sy : scale).to_f
                  esz = (scale.nil? ? sz : scale).to_f
                  xf = x.to_f
                  yf = y.to_f
                  zf = z.to_f
                  if billboard.nil?
                    Mat4.trs(xf, yf, zf, rx: rx, ry: ry, rz: rz, sx: esx, sy: esy, sz: esz).m
                  elsif billboard == :cylindrical
                    bb_ry = Math.atan2(camera.x - xf, camera.z - zf) / DEG2RAD
                    Mat4.trs(xf, yf, zf, rx: rx, ry: bb_ry + ry.to_f, rz: rz, sx: esx, sy: esy, sz: esz).m
                  elsif billboard == :spherical
                    fwd = camera.forward
                    rgt = camera.right
                    cup = rgt.cross(fwd)
                    bk = -fwd
                    [
                      rgt.x * esx, rgt.y * esx, rgt.z * esx, 0.0,
                      cup.x * esy, cup.y * esy, cup.z * esy, 0.0,
                      bk.x  * esz, bk.y  * esz, bk.z  * esz, 0.0,
                      xf,          yf,          zf,          1.0
                    ]
                  else
                    raise ArgumentError, "Unknown billboard mode: #{billboard.inspect}"
                  end
                end
        vp_mat = camera.view_projection_matrix.m

        cr, cg, cb, ca = Backend.normalize_color(color)
        eff_a = ca * (alpha.to_f * INV_255).clamp(0.0, 1.0)

        ld = light_dir || [-0.4, -1.0, -0.5]
        lc = light_color ? Backend.normalize_color(light_color) : [255.0 * INV_255, 250.0 * INV_255, 240.0 * INV_255, 1.0]
        am = ambient ? Backend.normalize_color(ambient) : [70.0 * INV_255, 80.0 * INV_255, 95.0 * INV_255, 1.0]

        if fog_color
          fc = Backend.normalize_color(fog_color)
          fog_vec = [fc[0], fc[1], fc[2]]
          fog_params = [fog_near ? fog_near.to_f : 20.0, fog_far ? fog_far.to_f : 100.0, 1.0, 0.0]
        else
          fog_vec = [0.0, 0.0, 0.0]
          fog_params = [0.0, 1.0, 0.0, 0.0]
        end

        eff_shader = shader || @buffer.shader || Simple3D.default_shader
        eff_image = image || @buffer.image
        eff_blend = Backend.normalize_blend_mode(blend || @buffer.blend || :alpha)
        uv_rect = eff_image ? eff_image.uv : [0.0, 0.0, 1.0, 1.0]

        u = {
          u_model:         m_mat,
          u_view_proj:     vp_mat,
          u_tint_color:    [cr, cg, cb, eff_a],
          u_uv_rect:       uv_rect,
          u_light_dir:     [ld[0].to_f, ld[1].to_f, ld[2].to_f],
          u_light_color:   [lc[0], lc[1], lc[2]],
          u_ambient_color: [am[0], am[1], am[2]],
          u_fog_color:     fog_vec,
          u_fog_params:    fog_params,
          u_unlit:         unlit ? 1.0 : 0.0,
          u_alpha_cutoff:  alpha_cutoff.to_f
        }
        if uniforms
          uniforms.each do |k, v|
            u[k] = v
          end
        end

        Backend.enqueue_draw(
          Simple3D.pipeline,
          nil,
          1,
          image: eff_image,
          shader: eff_shader,
          uniforms: u,
          blend: eff_blend,
          z: 0.0,
          mesh: native_mesh
        )
      end
    end

    # ====================================================================
    # 3D 描画パスコンテキスト (Simple3D.render ブロック引数)
    # ====================================================================
    class Pass
      def camera; @camera; end
      def light_dir; @light_dir; end
      def light_color; @light_color; end
      def ambient; @ambient; end
      def fog_color; @fog_color; end
      def fog_near; @fog_near; end
      def fog_far; @fog_far; end
      def default_cull; @default_cull; end

      def initialize(camera, light_dir, light_color, ambient, fog_color, fog_near, fog_far, default_cull)
        @camera = camera
        @light_dir = light_dir
        @light_color = light_color
        @ambient = ambient
        @fog_color = fog_color
        @fog_near = fog_near
        @fog_far = fog_far
        @default_cull = default_cull
      end

      def draw(mesh,
               x: 0.0, y: 0.0, z: 0.0,
               rx: 0.0, ry: 0.0, rz: 0.0,
               scale: nil, sx: 1.0, sy: 1.0, sz: 1.0,
               model: nil,
               color: :white, alpha: 255,
               image: nil, shader: nil, uniforms: nil, blend: nil,
               unlit: false, depth_write: nil, cull: nil,
               alpha_cutoff: 0.0, billboard: nil)
        prev_dw = Backend.depth_write
        prev_cull = Backend.cull_face
        Backend.set_depth_state(true, depth_write) unless depth_write.nil?
        Backend.set_cull_mode(cull) unless cull.nil?

        mesh.draw(
          @camera,
          x: x, y: y, z: z,
          rx: rx, ry: ry, rz: rz,
          scale: scale, sx: sx, sy: sy, sz: sz,
          model: model,
          color: color, alpha: alpha,
          image: image, shader: shader, uniforms: uniforms, blend: blend,
          light_dir: @light_dir,
          light_color: @light_color,
          ambient: @ambient,
          fog_color: @fog_color,
          fog_near: @fog_near,
          fog_far: @fog_far,
          unlit: unlit,
          alpha_cutoff: alpha_cutoff,
          billboard: billboard
        )

        Backend.set_depth_state(true, prev_dw) unless depth_write.nil?
        Backend.set_cull_mode(prev_cull) unless cull.nil?
      end
    end

    # 3D 描画パスを実行するブロックヘルパー
    # ※ ブロック前後で Window.flush と depth_test / cull_face の切替・復元を行う
    #    (Spinel インライン展開対策のため、内部で他の yield メソッドを呼ばない)
    def self.render(camera,
                    light_dir: [-0.4, -1.0, -0.5],
                    light_color: [255, 250, 240],
                    ambient: [70, 80, 95],
                    fog_color: nil,
                    fog_near: 20.0,
                    fog_far: 100.0,
                    cull: :back,
                    clear_depth: false)
      state = __begin_render(camera, light_dir, light_color, ambient, fog_color, fog_near, fog_far, cull, clear_depth)
      yield(state[0])
      __end_render(state[1])
    end

    # @api private
    def self.__begin_render(camera, light_dir, light_color, ambient, fog_color, fog_near, fog_far, cull, clear_depth)
      prev = [Backend.depth_test, Backend.depth_write, Backend.cull_face]
      Window.flush
      Window.clear_depth if clear_depth
      Backend.set_depth_state(true, true)
      Backend.set_cull_mode(cull)
      pass = Pass.new(camera, light_dir, light_color, ambient, fog_color, fog_near, fog_far, cull)
      [pass, prev]
    end

    # @api private
    def self.__end_render(prev)
      Window.flush
      Backend.set_depth_state(prev[0], prev[1])
      Backend.set_cull_mode(prev[2])
    end
  end
end
