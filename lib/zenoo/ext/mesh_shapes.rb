# frozen_string_literal: true

require_relative '../mesh'

module Zenoo
  # ====================================================================
  # Zenoo::Mesh 応用形状ビルダー拡張 (`require 'zenoo/ext/mesh_shapes'`)
  # - `Mesh.ring`: 放射・リング（円形・扇形・ドーナツ・極座標展開）メッシュ生成
  # - `Mesh.polygon`: 頂点リストからの多角形メッシュ生成（凹多角形の自動耳刈り分割対応）
  # - `Mesh.triangulate_polygon`: 耳刈り法（Ear Clipping）による 2D 多角形の三角形分割
  #
  # コアの公開 API である `Mesh.from_vertices` の上に構築されています。
  # ====================================================================
  class Mesh
    # 放射・リング（円形・扇形・ドーナツ）分割メッシュを生成
    #
    # - `image_or_radius` (`Image`, `Numeric`): 貼り付ける `Image` または外径半径（ピクセル）
    # - `slices:` (`Integer`): 円周方向の分割数（デフォルト: `24`）
    # - `rings:` (`Integer`): 半径方向の分割数（デフォルト: `2`）
    # - `inner_radius:` (`Float`): 内径比率（`0.0` なら中心まで埋まった円、`0.0 < r < 1.0` ならドーナツ型）
    # - `start_angle:` (`Float`): 扇形の開始角度（度数法）
    # - `end_angle:` (`Float`): 扇形の終了角度（度数法）
    # - `uv_mode:` (`Symbol`): `:planar`（画像そのまま切り抜き）または `:polar`（円周=`U`, 半径=`V` で帯状テクスチャを円形に巻く）
    # - `width:` (`Numeric`, `nil`): 横幅の上書き
    # - `height:` (`Numeric`, `nil`): 縦幅の上書き
    # - `image:` (`Image`, `nil`): テクスチャ画像
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 初期頂点カラー
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード
    # - 戻り値: `Zenoo::Mesh`
    def self.ring(image_or_radius,
                  slices: 24, rings: 2,
                  inner_radius: 0.0, start_angle: 0.0, end_angle: 360.0,
                  uv_mode: :planar, width: nil, height: nil, image: nil, color: :white,
                  shader: nil, uniforms: nil, blend: :alpha)
      if image_or_radius.is_a?(Image)
        img = image_or_radius
        w = (width || img.width).to_f
        h = (height || img.height).to_f
      else
        img = image
        r_px = (image_or_radius || 64).to_f
        w = (width || r_px * 2.0).to_f
        h = (height || r_px * 2.0).to_f
      end

      cr, cg, cb, ca = Backend.normalize_color(color)
      cr255 = cr * 255.0
      cg255 = cg * 255.0
      cb255 = cb * 255.0
      ca255 = ca * 255.0

      nx = [slices || 24, 3].max.to_i
      ny = [rings || 2, 1].max.to_i
      inv_nx = 1.0 / nx.to_f
      inv_ny = 1.0 / ny.to_f

      cx = w * 0.5
      cy = h * 0.5
      rx = w * 0.5
      ry = h * 0.5

      in_ratio = inner_radius.to_f.clamp(0.0, 1.0)

      ang0 = start_angle.to_f * (Math::PI / 180.0)
      ang1 = end_angle.to_f * (Math::PI / 180.0)
      ang_span = ang1 - ang0

      verts = Array.new((nx + 1) * (ny + 1) * VERTEX_STRIDE, 0.0)
      vi = 0
      iy = 0
      while iy <= ny
        t_r = iy * inv_ny
        cur_ratio = in_ratio + (1.0 - in_ratio) * t_r
        ix = 0
        while ix <= nx
          t_a = ix * inv_nx
          ang = ang0 + ang_span * t_a
          c_v = Math.cos(ang)
          s_v = Math.sin(ang)

          px = cx + c_v * rx * cur_ratio
          py = cy + s_v * ry * cur_ratio

          if uv_mode == :polar
            u_norm = t_a
            v_norm = t_r
          else
            u_norm = (w > 0.0) ? (px / w) : 0.5
            v_norm = (h > 0.0) ? (py / h) : 0.5
          end

          verts[vi]     = px
          verts[vi + 1] = py
          verts[vi + 2] = u_norm
          verts[vi + 3] = v_norm
          verts[vi + 4] = cr255
          verts[vi + 5] = cg255
          verts[vi + 6] = cb255
          verts[vi + 7] = ca255
          vi += VERTEX_STRIDE
          ix += 1
        end
        iy += 1
      end

      stride_x = nx + 1
      idxs = Array.new(nx * ny * 6, 0)
      ii = 0
      iy = 0
      while iy < ny
        row0 = iy * stride_x
        row1 = (iy + 1) * stride_x
        ix = 0
        while ix < nx
          i00 = row0 + ix
          i10 = i00 + 1
          i01 = row1 + ix
          i11 = i01 + 1

          idxs[ii]     = i00
          idxs[ii + 1] = i01
          idxs[ii + 2] = i10
          idxs[ii + 3] = i10
          idxs[ii + 4] = i01
          idxs[ii + 5] = i11
          ii += 6
          ix += 1
        end
        iy += 1
      end

      from_vertices(
        verts, idxs,
        width: w, height: h, cols: nx, rows: ny,
        image: img, shader: shader, uniforms: uniforms, blend: blend
      )
    end

    # 多角形メッシュを生成 (頂点リストから自動三角形分割)
    #
    # - `image_or_points` (`Image`, `Array`): `Image` または頂点リスト（`[[x, y], ...]` / `[[x, y, u, v, alpha(0..255)], ...]` / `[[x, y, u, v, color], ...]` / `[[x, y, u, v, r, g, b, alpha], ...]`、色・アルファは `0〜255`）
    # - `points` (`Array`, `nil`): 第1引数に `Image` を渡した場合の頂点リスト
    # - `indices:` (`Array<Integer>`, `nil`): インデックス配列（省略時は耳刈り法で凹多角形を含め自動三角形分割）
    # - `width:` (`Numeric`, `nil`): 幅の上書き
    # - `height:` (`Numeric`, `nil`): 高さの上書き
    # - `image:` (`Image`, `nil`): テクスチャ画像
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 頂点色が未指定な頂点に使う基本カラー
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード
    # - 戻り値: `Zenoo::Mesh`
    def self.polygon(image_or_points, points = nil, indices: nil, width: nil, height: nil, image: nil, color: :white, shader: nil, uniforms: nil, blend: :alpha)
      if image_or_points.is_a?(Image)
        img = image_or_points
        pts = points || []
      else
        img = image
        pts = image_or_points.is_a?(Array) ? image_or_points : (points || [])
      end

      raise ArgumentError, "Mesh.polygon requires at least 3 vertices" if pts.length < 3

      if width && height
        w = width.to_f
        h = height.to_f
        off_x = 0.0
        off_y = 0.0
      elsif img
        w = img.width.to_f
        h = img.height.to_f
        off_x = 0.0
        off_y = 0.0
      else
        min_x = Float::INFINITY
        min_y = Float::INFINITY
        max_x = -Float::INFINITY
        max_y = -Float::INFINITY
        i = 0
        plen = pts.length
        while i < plen
          pt = pts[i]
          px = pt[0].to_f
          py = pt[1].to_f
          min_x = px if px < min_x
          min_y = py if py < min_y
          max_x = px if px > max_x
          max_y = py if py > max_y
          i += 1
        end
        off_x = min_x < 0.0 ? min_x : 0.0
        off_y = min_y < 0.0 ? min_y : 0.0
        w = [max_x - off_x, 1.0].max
        h = [max_y - off_y, 1.0].max
      end

      cr, cg, cb, ca = Backend.normalize_color(color)
      cr255 = cr * 255.0
      cg255 = cg * 255.0
      cb255 = cb * 255.0
      ca255 = ca * 255.0
      inv_w = w > 0.0 ? (1.0 / w) : 0.0
      inv_h = h > 0.0 ? (1.0 / h) : 0.0

      n = pts.length
      verts = Array.new(n * VERTEX_STRIDE, 0.0)
      poly_xy = Array.new(n)
      vi = 0
      idx = 0
      while idx < n
        pt = pts[idx]
        px = pt[0].to_f
        py = pt[1].to_f
        u_norm = pt.length >= 4 && !pt[2].nil? ? pt[2].to_f : ((px - off_x) * inv_w)
        v_norm = pt.length >= 4 && !pt[3].nil? ? pt[3].to_f : ((py - off_y) * inv_h)
        if pt.length >= 8
          vr = pt[4].to_f.clamp(0.0, 255.0)
          vg = pt[5].to_f.clamp(0.0, 255.0)
          vb = pt[6].to_f.clamp(0.0, 255.0)
          va = pt[7].nil? ? 255.0 : pt[7].to_f.clamp(0.0, 255.0)
        elsif pt.length >= 5 && !pt[4].nil?
          if pt[4].is_a?(Color) || pt[4].is_a?(Array) || pt[4].is_a?(Symbol) || pt[4].is_a?(String)
            ncr, ncg, ncb, nca = Backend.normalize_color(pt[4])
            vr = ncr * 255.0
            vg = ncg * 255.0
            vb = ncb * 255.0
            va = nca * 255.0
          else
            vr = cr255
            vg = cg255
            vb = cb255
            va = pt[4].to_f.clamp(0.0, 255.0)
          end
        else
          vr = cr255
          vg = cg255
          vb = cb255
          va = ca255
        end

        verts[vi]     = px
        verts[vi + 1] = py
        verts[vi + 2] = u_norm
        verts[vi + 3] = v_norm
        verts[vi + 4] = vr
        verts[vi + 5] = vg
        verts[vi + 6] = vb
        verts[vi + 7] = va
        poly_xy[idx]  = [px, py]
        vi += VERTEX_STRIDE
        idx += 1
      end

      idxs = indices ? indices.map(&:to_i) : triangulate_polygon(poly_xy)

      from_vertices(
        verts, idxs,
        width: w, height: h,
        image: img, shader: shader, uniforms: uniforms, blend: blend
      )
    end

    # 多角形の耳刈り法 (Ear Clipping) による自動三角形分割 (凸・凹多角形対応)
    def self.triangulate_polygon(points)
      n = points.length
      return [0, 1, 2] if n == 3
      return [] if n < 3

      # 符号付き面積で向き (CCW / CW) を判定
      area2 = 0.0
      i = 0
      while i < n
        p0 = points[i]
        p1 = points[(i + 1) % n]
        area2 += (p0[0] * p1[1] - p1[0] * p0[1])
        i += 1
      end
      sign = area2 >= 0.0 ? 1.0 : -1.0

      avail = (0...n).to_a
      tris = []
      guard = n * 3

      while avail.length > 3 && guard > 0
        guard -= 1
        ear_found = false
        len = avail.length

        i = 0
        while i < len
          i_prev = avail[(i - 1) % len]
          i_curr = avail[i]
          i_next = avail[(i + 1) % len]

          ax, ay = points[i_prev]
          bx, by = points[i_curr]
          cx, cy = points[i_next]

          cross = ((bx - ax) * (cy - ay) - (by - ay) * (cx - ax)) * sign
          if cross > 1e-7
            # 三角形 (a, b, c) の内部に他の頂点が含まれていないかチェック
            has_point_inside = false
            j = 0
            while j < len
              idx = avail[j]
              if idx != i_prev && idx != i_curr && idx != i_next
                px, py = points[idx]
                c1 = ((bx - ax) * (py - ay) - (by - ay) * (px - ax)) * sign
                c2 = ((cx - bx) * (py - by) - (cy - by) * (px - bx)) * sign
                c3 = ((ax - cx) * (py - cy) - (ay - cy) * (px - cx)) * sign
                if c1 >= -1e-7 && c2 >= -1e-7 && c3 >= -1e-7
                  has_point_inside = true
                  break
                end
              end
              j += 1
            end

            unless has_point_inside
              tris.push(i_prev, i_curr, i_next)
              avail.delete_at(i)
              ear_found = true
              break
            end
          end
          i += 1
        end

        unless ear_found
          # 自己交差等の縮退ケースではファン分割にフォールバック
          tris.push(avail[0], avail[1], avail[2]) if avail.length >= 3
          avail.delete_at(1)
        end
      end

      if avail.length == 3
        tris.push(avail[0], avail[1], avail[2])
      end
      tris
    end
  end
end
