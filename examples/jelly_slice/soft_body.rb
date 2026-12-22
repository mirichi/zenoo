# frozen_string_literal: true

module JellySlice
  # ゼリー軟体ボディ（Spinel AOT で全配列が FloatArray / IntArray になる厳密型構成）
  class JellyBody
    KEY_OFFSET = 500
    KEY_STRIDE = 1000
    INV_255    = 1.0 / 255.0

    def id; @id; end
    def kind; @kind; end
    def color_index; @color_index; end
    def color; @color; end
    def edge_color; @edge_color; end
    def active_edge_color; @active_edge_color; end
    def locked; @locked; end
    def locked=(v); @locked = v; end
    def contact_count; @contact_count; end
    def contact_count=(v); @contact_count = v; end
    def impact_speed; @impact_speed; end
    def impact_speed=(v); @impact_speed = v; end
    def flash_timer; @flash_timer; end
    def flash_timer=(v); @flash_timer = v; end
    def age_frames; @age_frames; end
    def age_frames=(v); @age_frames = v; end
    def hard_dropped; @hard_dropped; end
    def hard_dropped=(v); @hard_dropped = v; end

    def px; @px; end
    def py; @py; end
    def prev_x; @prev_x; end
    def prev_y; @prev_y; end
    def vx; @vx; end
    def vy; @vy; end
    def vert_gx; @vert_gx; end
    def vert_gy; @vert_gy; end
    def n_verts; @n_verts; end

    def sc_qx; @sc_qx; end
    def sc_qy; @sc_qy; end
    def sc_v00; @sc_v00; end
    def sc_v10; @sc_v10; end
    def sc_v11; @sc_v11; end
    def sc_v01; @sc_v01; end
    def n_subcells; @n_subcells; end

    def dist_a; @dist_a; end
    def dist_b; @dist_b; end
    def dist_rest; @dist_rest; end
    def dist_kind; @dist_kind; end
    def dist_lambda; @dist_lambda; end
    def n_dist; @n_dist; end

    def tri_i0; @tri_i0; end
    def tri_i1; @tri_i1; end
    def tri_i2; @tri_i2; end
    def tri_rest_a2; @tri_rest_a2; end
    def tri_lambda; @tri_lambda; end
    def n_tris; @n_tris; end

    def border_a; @border_a; end
    def border_b; @border_b; end
    def n_border; @n_border; end
    def border_verts; @border_verts; end
    def n_border_verts; @n_border_verts; end

    def eb_min_x; @eb_min_x; end
    def eb_min_y; @eb_min_y; end
    def eb_max_x; @eb_max_x; end
    def eb_max_y; @eb_max_y; end

    def min_x; @min_x; end
    def min_y; @min_y; end
    def max_x; @max_x; end
    def max_y; @max_y; end
    def cx; @cx; end
    def cy; @cy; end

    def mesh; @mesh; end

    def self.grid_key(gx, gy)
      (gx + KEY_OFFSET) * KEY_STRIDE + (gy + KEY_OFFSET)
    end

    def self.create_piece(id, kind, color_index, center_x, center_y, texture)
      def_data = SHAPES[kind]
      cells    = def_data[:cells]
      cidx     = color_index.to_i
      color    = JELLY_COLORS[cidx]

      sub_qx = Array.new(0, 0)
      sub_qy = Array.new(0, 0)
      min_qx = 9999
      min_qy = 9999
      max_qx = -9999
      max_qy = -9999

      ci = 0
      while ci < cells.length
        cell = cells[ci]
        base_qx = cell[0].to_i * SUBDIV
        base_qy = cell[1].to_i * SUBDIV
        dy = 0
        while dy < SUBDIV
          dx = 0
          while dx < SUBDIV
            qx = base_qx + dx
            qy = base_qy + dy
            sub_qx << qx
            sub_qy << qy
            min_qx = qx if qx < min_qx
            min_qy = qy if qy < min_qy
            max_qx = qx if qx > max_qx
            max_qy = qy if qy > max_qy
            dx += 1
          end
          dy += 1
        end
        ci += 1
      end

      shape_cx = (min_qx + max_qx + 1) * 0.5
      shape_cy = (min_qy + max_qy + 1) * 0.5
      origin_x = center_x.to_f - shape_cx * SUB_SIZE
      origin_y = center_y.to_f - shape_cy * SUB_SIZE

      JellyBody.new(id, kind, cidx, color, sub_qx, sub_qy, origin_x, origin_y, nil, nil, nil, nil, texture)
    end

    def self.from_subcells(id, kind, color_index, color, sub_qx, sub_qy, px_map, py_map, vx_map, vy_map, texture)
      JellyBody.new(id, kind, color_index, color, sub_qx, sub_qy, 0.0, 0.0, px_map, py_map, vx_map, vy_map, texture)
    end

    def initialize(id, kind, color_index, color, sub_qx, sub_qy, origin_x, origin_y,
                   px_map, py_map, vx_map, vy_map, texture)
      @id            = id.to_i
      @kind          = kind
      @color_index   = color_index.to_i
      cr_i           = color[0].to_i
      cg_i           = color[1].to_i
      cb_i           = color[2].to_i
      @color         = [cr_i, cg_i, cb_i]
      @edge_color = [
        (cr_i * 0.65).to_i,
        (cg_i * 0.65).to_i,
        (cb_i * 0.65).to_i,
        235
      ]
      ar = cr_i + 55; ar = 255 if ar > 255
      ag = cg_i + 55; ag = 255 if ag > 255
      ab = cb_i + 55; ab = 255 if ab > 255
      @active_edge_color = [ar, ag, ab, 245]

      @locked        = !px_map.nil?
      @contact_count = 0
      @impact_speed  = 0.0
      @flash_timer   = 0
      @age_frames    = 0
      @hard_dropped  = false

      # 1. サブセルからユニーク格子頂点を生成（厳密 FloatArray / IntArray）
      vert_map = {}
      @px      = Array.new(0, 0.0)
      @py      = Array.new(0, 0.0)
      @prev_x  = Array.new(0, 0.0)
      @prev_y  = Array.new(0, 0.0)
      @vx      = Array.new(0, 0.0)
      @vy      = Array.new(0, 0.0)
      @vert_gx = Array.new(0, 0)
      @vert_gy = Array.new(0, 0)

      @sc_qx   = Array.new(0, 0)
      @sc_qy   = Array.new(0, 0)
      @sc_v00  = Array.new(0, 0)
      @sc_v10  = Array.new(0, 0)
      @sc_v11  = Array.new(0, 0)
      @sc_v01  = Array.new(0, 0)

      ox_f = origin_x.to_f
      oy_f = origin_y.to_f
      n_sc = sub_qx.length
      si = 0
      while si < n_sc
        qx = sub_qx[si].to_i
        qy = sub_qy[si].to_i

        v00 = ensure_vertex(qx,     qy,     ox_f, oy_f, px_map, py_map, vx_map, vy_map, vert_map)
        v10 = ensure_vertex(qx + 1, qy,     ox_f, oy_f, px_map, py_map, vx_map, vy_map, vert_map)
        v11 = ensure_vertex(qx + 1, qy + 1, ox_f, oy_f, px_map, py_map, vx_map, vy_map, vert_map)
        v01 = ensure_vertex(qx,     qy + 1, ox_f, oy_f, px_map, py_map, vx_map, vy_map, vert_map)

        @sc_qx  << qx
        @sc_qy  << qy
        @sc_v00 << v00
        @sc_v10 << v10
        @sc_v11 << v11
        @sc_v01 << v01
        si += 1
      end
      @n_subcells = @sc_qx.length
      @n_verts    = @px.length

      # 2. 距離制約（構造=0, せん断=1, 曲げ=2）を構築
      @dist_a      = Array.new(0, 0)
      @dist_b      = Array.new(0, 0)
      @dist_rest   = Array.new(0, 0.0)
      @dist_kind   = Array.new(0, 0)
      @dist_lambda = Array.new(0, 0.0)
      seen_edges   = {}

      si = 0
      while si < @n_subcells
        v00 = @sc_v00[si]; v10 = @sc_v10[si]; v11 = @sc_v11[si]; v01 = @sc_v01[si]
        add_dist_constraint(v00, v10, 0, seen_edges)
        add_dist_constraint(v10, v11, 0, seen_edges)
        add_dist_constraint(v11, v01, 0, seen_edges)
        add_dist_constraint(v01, v00, 0, seen_edges)
        add_dist_constraint(v00, v11, 1, seen_edges)
        add_dist_constraint(v10, v01, 1, seen_edges)
        si += 1
      end

      # 曲げエッジ: (gx, gy) - (gx+1, gy) - (gx+2, gy) と縦方向
      vi = 0
      while vi < @n_verts
        gx = @vert_gx[vi]
        gy = @vert_gy[vi]

        mid_r = vert_map[JellyBody.grid_key(gx + 1, gy)]
        end_r = vert_map[JellyBody.grid_key(gx + 2, gy)]
        if mid_r && end_r
          add_dist_constraint(vi, end_r.to_i, 2, seen_edges)
        end

        mid_d = vert_map[JellyBody.grid_key(gx, gy + 1)]
        end_d = vert_map[JellyBody.grid_key(gx, gy + 2)]
        if mid_d && end_d
          add_dist_constraint(vi, end_d.to_i, 2, seen_edges)
        end

        vi += 1
      end
      @n_dist = @dist_a.length

      # 3. 三角形（面積保存制約用）を構築（Y下向き時計回りで正の面積）
      @tri_i0      = Array.new(0, 0)
      @tri_i1      = Array.new(0, 0)
      @tri_i2      = Array.new(0, 0)
      @tri_rest_a2 = Array.new(0, 0.0)
      @tri_lambda  = Array.new(0, 0.0)

      si = 0
      while si < @n_subcells
        v00 = @sc_v00[si]; v10 = @sc_v10[si]; v11 = @sc_v11[si]; v01 = @sc_v01[si]
        add_triangle(v00, v10, v11)
        add_triangle(v00, v11, v01)
        si += 1
      end
      @n_tris = @tri_i0.length

      # 4. 有向エッジから外周エッジ＆外周頂点を自動抽出（単一整数キー・値で PolyArray 汚染ゼロ）
      dir_edges = {}
      dir_list  = Array.new(0, 0)
      si = 0
      while si < @n_subcells
        v00 = @sc_v00[si]; v10 = @sc_v10[si]; v11 = @sc_v11[si]; v01 = @sc_v01[si]
        k0 = v00 * 4096 + v10; dir_edges[k0] = true; dir_list << k0
        k1 = v10 * 4096 + v11; dir_edges[k1] = true; dir_list << k1
        k2 = v11 * 4096 + v01; dir_edges[k2] = true; dir_list << k2
        k3 = v01 * 4096 + v00; dir_edges[k3] = true; dir_list << k3
        si += 1
      end

      @border_a     = Array.new(0, 0)
      @border_b     = Array.new(0, 0)
      @border_verts = Array.new(0, 0)
      bv_seen       = {}

      di = 0
      while di < dir_list.length
        code = dir_list[di]
        ea = code / 4096
        eb = code % 4096
        rev_code = eb * 4096 + ea
        unless dir_edges[rev_code]
          @border_a << ea
          @border_b << eb
          unless bv_seen[ea]
            bv_seen[ea] = true
            @border_verts << ea
          end
          unless bv_seen[eb]
            bv_seen[eb] = true
            @border_verts << eb
          end
        end
        di += 1
      end
      @n_border       = @border_a.length
      @n_border_verts = @border_verts.length

      @eb_min_x = Array.new(@n_border, 0.0)
      @eb_min_y = Array.new(@n_border, 0.0)
      @eb_max_x = Array.new(@n_border, 0.0)
      @eb_max_y = Array.new(@n_border, 0.0)

      # 5. 描画用動的 Mesh を構築（サブセルごとに独立4頂点でシームレス UV を維持）
      @mesh_src_vert = Array.new(0, 0)
      @vert_strain   = Array.new(@n_verts, 0.0)

      mesh_verts = Array.new(0, 0.0)
      mesh_idxs  = Array.new(0, 0)
      cr = cr_i.to_f
      cg = cg_i.to_f
      cb = cb_i.to_f
      ca = 228.0
      inv_sub = 1.0 / SUBDIV.to_f

      si = 0
      while si < @n_subcells
        qx = @sc_qx[si]; qy = @sc_qy[si]
        v00 = @sc_v00[si]; v10 = @sc_v10[si]; v11 = @sc_v11[si]; v01 = @sc_v01[si]

        u0 = (qx % SUBDIV) * inv_sub
        v0 = (qy % SUBDIV) * inv_sub
        u1 = u0 + inv_sub
        v1 = v0 + inv_sub

        base_m = si * 4
        @mesh_src_vert << v00
        @mesh_src_vert << v10
        @mesh_src_vert << v11
        @mesh_src_vert << v01

        mesh_verts.push(@px[v00], @py[v00], u0, v0, cr, cg, cb, ca)
        mesh_verts.push(@px[v10], @py[v10], u1, v0, cr, cg, cb, ca)
        mesh_verts.push(@px[v11], @py[v11], u1, v1, cr, cg, cb, ca)
        mesh_verts.push(@px[v01], @py[v01], u0, v1, cr, cg, cb, ca)

        mesh_idxs.push(base_m, base_m + 1, base_m + 2)
        mesh_idxs.push(base_m, base_m + 2, base_m + 3)
        si += 1
      end

      @mesh = Mesh.from_vertices(mesh_verts, mesh_idxs, width: 1.0, height: 1.0, image: texture, blend: :alpha)
      @min_x = 0.0
      @min_y = 0.0
      @max_x = 0.0
      @max_y = 0.0
      @cx    = 0.0
      @cy    = 0.0
      update_bounds
    end

    def update_bounds
      n = @n_verts
      if n == 0
        @min_x = 0.0; @min_y = 0.0; @max_x = 0.0; @max_y = 0.0
        @cx = 0.0; @cy = 0.0
        return
      end

      px = @px
      py = @py
      mnx = px[0]; mxx = mnx
      mny = py[0]; mxy = mny
      sx = mnx
      sy = mny
      i = 1
      while i < n
        x = px[i]
        y = py[i]
        mnx = x if x < mnx
        mxx = x if x > mxx
        mny = y if y < mny
        mxy = y if y > mxy
        sx += x
        sy += y
        i += 1
      end
      @min_x = mnx
      @min_y = mny
      @max_x = mxx
      @max_y = mxy
      inv_n = 1.0 / n.to_f
      @cx = sx * inv_n
      @cy = sy * inv_n

      ba = @border_a
      bb = @border_b
      nb = @n_border
      emnx = @eb_min_x
      emny = @eb_min_y
      emxx = @eb_max_x
      emxy = @eb_max_y
      e = 0
      while e < nb
        ia = ba[e]
        ib = bb[e]
        xa = px[ia]; ya = py[ia]
        xb = px[ib]; yb = py[ib]
        if xa < xb
          emnx[e] = xa; emxx[e] = xb
        else
          emnx[e] = xb; emxx[e] = xa
        end
        if ya < yb
          emny[e] = ya; emxy[e] = yb
        else
          emny[e] = yb; emxy[e] = ya
        end
        e += 1
      end
    end

    def avg_vx
      return 0.0 if @n_verts == 0
      s = 0.0
      vx = @vx
      i = 0
      while i < @n_verts
        s += vx[i]
        i += 1
      end
      s / @n_verts.to_f
    end

    def max_vertex_speed_sq
      best = 0.0
      vx = @vx
      vy = @vy
      i = 0
      while i < @n_verts
        x = vx[i]
        y = vy[i]
        d = x * x + y * y
        best = d if d > best
        i += 1
      end
      best
    end

    def translate!(dx, dy)
      dxf = dx.to_f
      dyf = dy.to_f
      px = @px
      py = @py
      prev_x = @prev_x
      prev_y = @prev_y
      n = @n_verts
      i = 0
      while i < n
        px[i]     = px[i] + dxf
        py[i]     = py[i] + dyf
        prev_x[i] = prev_x[i] + dxf
        prev_y[i] = prev_y[i] + dyf
        i += 1
      end
      update_bounds
    end

    # 現在座標と歪みハイライトを動的 Mesh に直接同期（verts 内部色は 0.0..1.0）
    def sync_mesh!
      mverts = @mesh.vertices
      px     = @px
      py     = @py
      src    = @mesh_src_vert
      n_m    = src.length

      base_r = @color[0].to_f * INV_255
      base_g = @color[1].to_f * INV_255
      base_b = @color[2].to_f * INV_255
      flash_boost = @flash_timer > 0 ? (@flash_timer * 0.055) : 0.0
      flash_boost = 0.55 if flash_boost > 0.55

      strain = @vert_strain
      nv = @n_verts
      i = 0
      while i < nv
        strain[i] = 0.0
        i += 1
      end

      da = @dist_a
      db = @dist_b
      dr = @dist_rest
      dk = @dist_kind
      nd = @n_dist
      i = 0
      while i < nd
        if dk[i] == 0
          ia = da[i]; ib = db[i]
          dx = px[ib] - px[ia]
          dy = py[ib] - py[ia]
          len = Math.sqrt(dx * dx + dy * dy)
          rest = dr[i]
          s = (rest - len).abs / rest
          strain[ia] = strain[ia] + s
          strain[ib] = strain[ib] + s
        end
        i += 1
      end

      mi = 0
      vi = 0
      while mi < n_m
        sv = src[mi]
        st = strain[sv] * 0.45 + flash_boost
        st = 0.55 if st > 0.55
        r = base_r + (1.0 - base_r) * st
        g = base_g + (1.0 - base_g) * st
        b = base_b + (1.0 - base_b) * st

        mverts[vi]     = px[sv]
        mverts[vi + 1] = py[sv]
        mverts[vi + 4] = r
        mverts[vi + 5] = g
        mverts[vi + 6] = b
        mverts[vi + 7] = 0.90

        mi += 1
        vi += 8
      end

      @mesh.mark_dirty!
    end

    # スライス再構築用の現在頂点状態マップ（4つの型安全な Float Hash を個別メソッドで返す）
    def build_px_map
      m = {}
      i = 0
      while i < @n_verts
        m[JellyBody.grid_key(@vert_gx[i], @vert_gy[i])] = @px[i]
        i += 1
      end
      m
    end

    def build_py_map
      m = {}
      i = 0
      while i < @n_verts
        m[JellyBody.grid_key(@vert_gx[i], @vert_gy[i])] = @py[i]
        i += 1
      end
      m
    end

    def build_vx_map
      m = {}
      i = 0
      while i < @n_verts
        m[JellyBody.grid_key(@vert_gx[i], @vert_gy[i])] = @vx[i]
        i += 1
      end
      m
    end

    def build_vy_map
      m = {}
      i = 0
      while i < @n_verts
        m[JellyBody.grid_key(@vert_gx[i], @vert_gy[i])] = @vy[i]
        i += 1
      end
      m
    end

    private

    def ensure_vertex(gx, gy, origin_x, origin_y, px_map, py_map, vx_map, vy_map, vert_map)
      key = JellyBody.grid_key(gx, gy)
      existing = vert_map[key]
      return existing.to_i if existing

      idx = @px.length
      if px_map
        x  = px_map[key].to_f
        y  = py_map[key].to_f
        vx = vx_map[key].to_f
        vy = vy_map[key].to_f
      else
        x  = origin_x + gx * SUB_SIZE
        y  = origin_y + gy * SUB_SIZE
        vx = 0.0
        vy = 0.0
      end

      @px << x
      @py << y
      @prev_x << x
      @prev_y << y
      @vx << vx
      @vy << vy
      @vert_gx << gx
      @vert_gy << gy
      vert_map[key] = idx
      idx
    end

    def add_dist_constraint(a, b, kind, seen_edges)
      lo = a < b ? a : b
      hi = a < b ? b : a
      key = lo * 4096 + hi
      return if seen_edges[key]
      seen_edges[key] = true

      gx_a = @vert_gx[a]; gy_a = @vert_gy[a]
      gx_b = @vert_gx[b]; gy_b = @vert_gy[b]
      dx = (gx_b - gx_a) * SUB_SIZE
      dy = (gy_b - gy_a) * SUB_SIZE
      rest = Math.sqrt(dx * dx + dy * dy)
      return if rest < 1e-4

      @dist_a << a
      @dist_b << b
      @dist_rest << rest
      @dist_kind << kind
      @dist_lambda << 0.0
    end

    def add_triangle(i0, i1, i2)
      x0 = @vert_gx[i0] * SUB_SIZE
      y0 = @vert_gy[i0] * SUB_SIZE
      x1 = @vert_gx[i1] * SUB_SIZE
      y1 = @vert_gy[i1] * SUB_SIZE
      x2 = @vert_gx[i2] * SUB_SIZE
      y2 = @vert_gy[i2] * SUB_SIZE
      a2 = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0)
      a2 = SUB_SIZE * SUB_SIZE if a2 <= 1e-3

      @tri_i0 << i0
      @tri_i1 << i1
      @tri_i2 << i2
      @tri_rest_a2 << a2
      @tri_lambda << 0.0
    end
  end
end
