# frozen_string_literal: true

module JellyTetris
  # XPBD（位置ベース軟体物理）ソルバ — Spinel AOT 完全型最適化版
  class JellyWorld
    WALL_LEFT       = BOARD_X + SKIN_RADIUS
    WALL_RIGHT      = BOARD_X + BOARD_W - SKIN_RADIUS
    WALL_BOTTOM     = BOARD_Y + BOARD_H - SKIN_RADIUS
    COLLIDE_DIST    = SKIN_RADIUS * 2.0
    COLLIDE_DIST_SQ = COLLIDE_DIST * COLLIDE_DIST
    MAX_PUSH        = CELL_SIZE * 0.4

    def initialize
      @sub_dt = SUB_DT
      @pair_a = Array.new(0, 0)
      @pair_b = Array.new(0, 0)
    end

    def step(bodies, active_body, move_x, rot_dir, soft_drop, hard_drop, preset)
      n_bodies = bodies.length
      bi = 0
      while bi < n_bodies
        b = bodies[bi]
        b.contact_count = 0
        b.impact_speed  = 0.0
        bi += 1
      end

      dt      = @sub_dt
      inv_dt  = 1.0 / dt
      inv_dt2 = inv_dt * inv_dt

      alpha_struct = preset.struct_comp * inv_dt2
      alpha_shear  = preset.shear_comp  * inv_dt2
      alpha_bend   = preset.bend_comp   * inv_dt2
      alpha_area   = preset.area_comp   * inv_dt2
      friction     = preset.friction
      damping      = preset.damping

      mx = move_x.to_i
      rd = rot_dir.to_i
      sd = soft_drop
      hd = hard_drop
      max_sp_sq = MAX_SPEED * MAX_SPEED

      sub = 0
      while sub < SUBSTEPS
        # 1. ラグランジュ乗数リセット・外力適用・位置予測
        bi = 0
        while bi < n_bodies
          b = bodies[bi]
          dl = b.dist_lambda
          nd = b.n_dist
          i = 0
          while i < nd
            dl[i] = 0.0
            i += 1
          end

          tl = b.tri_lambda
          nt = b.n_tris
          i = 0
          while i < nt
            tl[i] = 0.0
            i += 1
          end

          px     = b.px
          py     = b.py
          prev_x = b.prev_x
          prev_y = b.prev_y
          vx     = b.vx
          vy     = b.vy
          nv     = b.n_verts

          is_active = (b == active_body)
          cur_vx = 0.0
          bcx = 0.0
          bcy = 0.0
          if is_active
            b.update_bounds
            cur_vx = b.avg_vx
            bcx    = b.cx
            bcy    = b.cy
          end

          i = 0
          while i < nv
            vx_i = vx[i]
            vy_i = vy[i] + GRAVITY * dt

            if is_active
              if sub == 0 && hd
                vx_i *= 0.2
                vy_i = 860.0 if vy_i < 860.0
              end

              if mx != 0
                target_vx = mx * 265.0
                vx_i += (target_vx - cur_vx) * 0.28
              else
                vx_i *= 0.94 unless b.contact_count > 0
              end

              if sd
                vy_i += 960.0 * dt
              end

              if rd != 0
                rx = px[i] - bcx
                ry = py[i] - bcy
                vx_i += -ry * rd * 38.0 * dt
                vy_i +=  rx * rd * 38.0 * dt
              end
            end

            sp_sq = vx_i * vx_i + vy_i * vy_i
            if sp_sq > max_sp_sq
              sc = MAX_SPEED / Math.sqrt(sp_sq)
              vx_i *= sc
              vy_i *= sc
            end

            prev_x[i] = px[i]
            prev_y[i] = py[i]
            px[i]     = px[i] + vx_i * dt
            py[i]     = py[i] + vy_i * dt
            vx[i]     = vx_i
            vy[i]     = vy_i
            i += 1
          end

          bi += 1
        end

        # 2. 広め AABB で接触候補ペアを1回収集（反復中に最新座標で双方向解決する）
        bi = 0
        while bi < n_bodies
          bodies[bi].update_bounds
          bi += 1
        end

        pair_a = @pair_a
        pair_b = @pair_b
        pair_a.clear
        pair_b.clear
        margin = COLLIDE_DIST + 12.0
        bi = 0
        while bi < n_bodies
          ba = bodies[bi]
          bj = bi + 1
          while bj < n_bodies
            bb = bodies[bj]
            if ba.max_x + margin >= bb.min_x &&
               bb.max_x + margin >= ba.min_x &&
               ba.max_y + margin >= bb.min_y &&
               bb.max_y + margin >= ba.min_y
              pair_a << bi
              pair_b << bj
            end
            bj += 1
          end
          bi += 1
        end
        n_pairs = pair_a.length

        # 3. Gauss-Seidel 交互緩和（制約 ↔ 衝突 ↔ 境界）
        iter = 0
        while iter < CONSTRAINT_ITERS
          bi = 0
          while bi < n_bodies
            b = bodies[bi]
            solve_distance_constraints(b, alpha_struct, alpha_shear, alpha_bend)
            solve_area_constraints(b, alpha_area)
            bi += 1
          end

          pi = 0
          while pi < n_pairs
            ba = bodies[pair_a[pi]]
            bb = bodies[pair_b[pi]]
            resolve_body_pair(ba, bb, inv_dt, friction)
            resolve_body_pair(bb, ba, inv_dt, friction)
            pi += 1
          end

          rec = (iter == 0)
          bi = 0
          while bi < n_bodies
            solve_boundaries(bodies[bi], friction, inv_dt, rec)
            bi += 1
          end
          iter += 1
        end

        # 4. 最終速度更新＆クランプ
        bi = 0
        while bi < n_bodies
          b = bodies[bi]

          px     = b.px
          py     = b.py
          prev_x = b.prev_x
          prev_y = b.prev_y
          vx     = b.vx
          vy     = b.vy
          nv     = b.n_verts

          i = 0
          while i < nv
            vx_i = (px[i] - prev_x[i]) * inv_dt * damping
            vy_i = (py[i] - prev_y[i]) * inv_dt * damping
            sp_sq = vx_i * vx_i + vy_i * vy_i
            if sp_sq > max_sp_sq
              sc = MAX_SPEED / Math.sqrt(sp_sq)
              vx_i *= sc
              vy_i *= sc
            end
            vx[i] = vx_i
            vy[i] = vy_i
            i += 1
          end

          bi += 1
        end

        sub += 1
      end

      bi = 0
      while bi < n_bodies
        bodies[bi].update_bounds
        bi += 1
      end
    end

    private

    def solve_distance_constraints(b, alpha_struct, alpha_shear, alpha_bend)
      px = b.px
      py = b.py
      da = b.dist_a
      db = b.dist_b
      dr = b.dist_rest
      dk = b.dist_kind
      dl = b.dist_lambda
      nd = b.n_dist

      i = 0
      while i < nd
        ia = da[i]
        ib = db[i]
        dx = px[ib] - px[ia]
        dy = py[ib] - py[ia]
        len_sq = dx * dx + dy * dy
        if len_sq > 1e-8
          len = Math.sqrt(len_sq)
          c = len - dr[i]
          k = dk[i]
          alpha = if k == 0
                    alpha_struct
                  elsif k == 1
                    alpha_shear
                  else
                    alpha_bend
                  end
          lam = dl[i]
          dlam = (-c - alpha * lam) / (2.0 + alpha)
          dl[i] = lam + dlam

          nx = dx / len
          ny = dy / len
          px[ia] = px[ia] - nx * dlam
          py[ia] = py[ia] - ny * dlam
          px[ib] = px[ib] + nx * dlam
          py[ib] = py[ib] + ny * dlam
        end
        i += 1
      end
    end

    def solve_area_constraints(b, alpha_area)
      px = b.px
      py = b.py
      t0 = b.tri_i0
      t1 = b.tri_i1
      t2 = b.tri_i2
      ra = b.tri_rest_a2
      tl = b.tri_lambda
      nt = b.n_tris

      i = 0
      while i < nt
        i0 = t0[i]; i1 = t1[i]; i2 = t2[i]
        x0 = px[i0]; y0 = py[i0]
        x1 = px[i1]; y1 = py[i1]
        x2 = px[i2]; y2 = py[i2]

        a2 = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0)
        rest_a2 = ra[i]
        c = a2 - rest_a2

        alpha = a2 < rest_a2 * 0.35 ? (alpha_area * 0.10) : alpha_area

        g0x = y1 - y2
        g0y = x2 - x1
        g1x = y2 - y0
        g1y = x0 - x2
        g2x = y0 - y1
        g2y = x1 - x0

        wsum = (g0x * g0x + g0y * g0y) + (g1x * g1x + g1y * g1y) + (g2x * g2x + g2y * g2y)
        denom = wsum + alpha
        if denom > 1e-6
          lam = tl[i]
          dlam = (-c - alpha * lam) / denom
          tl[i] = lam + dlam

          px[i0] = x0 + g0x * dlam
          py[i0] = y0 + g0y * dlam
          px[i1] = x1 + g1x * dlam
          py[i1] = y1 + g1y * dlam
          px[i2] = x2 + g2x * dlam
          py[i2] = y2 + g2y * dlam
        end
        i += 1
      end
    end

    def solve_boundaries(b, friction, inv_dt, record_contact)
      px     = b.px
      py     = b.py
      prev_x = b.prev_x
      prev_y = b.prev_y
      nv     = b.n_verts
      wf     = 1.0 - friction * 0.5
      ff     = 1.0 - friction

      i = 0
      while i < nv
        x = px[i]
        y = py[i]
        if x < WALL_LEFT
          px[i] = WALL_LEFT
          if record_contact
            dy = py[i] - prev_y[i]
            prev_y[i] = py[i] - dy * wf
          end
        elsif x > WALL_RIGHT
          px[i] = WALL_RIGHT
          if record_contact
            dy = py[i] - prev_y[i]
            prev_y[i] = py[i] - dy * wf
          end
        end

        if y > WALL_BOTTOM
          if record_contact
            imp = (y - prev_y[i]) * inv_dt
            b.impact_speed = imp if imp > b.impact_speed
            b.contact_count = b.contact_count + 1
            dx = px[i] - prev_x[i]
            prev_x[i] = px[i] - dx * ff
          end
          py[i] = WALL_BOTTOM
        end
        i += 1
      end
    end

    # a の外周頂点を b の外周エッジに対して衝突・内部押し出し
    def resolve_body_pair(a, b, inv_dt, friction)
      apx    = a.px
      apy    = a.py
      aprx   = a.prev_x
      apry   = a.prev_y
      bverts = a.border_verts
      nbv    = a.n_border_verts

      bpx    = b.px
      bpy    = b.py
      bprx   = b.prev_x
      bpry   = b.prev_y
      ba     = b.border_a
      bb     = b.border_b
      nb     = b.n_border

      # 常に最新の b 座標から厳密 AABB と重心を算出（キャッシュ陳腐化による抜け防止）
      bnv = b.n_verts
      raw_min_x = bpx[0]; raw_max_x = raw_min_x
      raw_min_y = bpy[0]; raw_max_y = raw_min_y
      bsx = raw_min_x; bsy = raw_min_y
      k_bi = 1
      while k_bi < bnv
        bx_i = bpx[k_bi]
        by_i = bpy[k_bi]
        raw_min_x = bx_i if bx_i < raw_min_x
        raw_max_x = bx_i if bx_i > raw_max_x
        raw_min_y = by_i if by_i < raw_min_y
        raw_max_y = by_i if by_i > raw_max_y
        bsx += bx_i
        bsy += by_i
        k_bi += 1
      end
      inv_bnv = 1.0 / bnv.to_f
      bcx = bsx * inv_bnv
      bcy = bsy * inv_bnv

      b_min_x = raw_min_x - COLLIDE_DIST
      b_max_x = raw_max_x + COLLIDE_DIST
      b_min_y = raw_min_y - COLLIDE_DIST
      b_max_y = raw_max_y + COLLIDE_DIST

      vi = 0
      while vi < nbv
        ip = bverts[vi]
        p_x = apx[ip]
        p_y = apy[ip]

        if p_x < b_min_x || p_x > b_max_x || p_y < b_min_y || p_y > b_max_y
          vi += 1
          next
        end

        # ステップ A: 厳密 AABB 内にいる時のみレイキャストで b 内部への侵入判定
        inside = false
        if p_x >= raw_min_x && p_x <= raw_max_x && p_y >= raw_min_y && p_y <= raw_max_y
          e = 0
          while e < nb
            ia = ba[e]
            ib = bb[e]
            ax = bpx[ia]; ay = bpy[ia]
            bx = bpx[ib]; by = bpy[ib]
            if (ay > p_y) != (by > p_y)
              denom = by - ay
              if denom.abs > 1e-7
                hit_x = (bx - ax) * (p_y - ay) / denom + ax
                inside = !inside if p_x < hit_x
              end
            end
            e += 1
          end
        end

        if inside
          best_d2 = 1e18
          best_e  = -1
          best_t  = 0.0

          e = 0
          while e < nb
            ia = ba[e]; ib = bb[e]
            ax = bpx[ia]; ay = bpy[ia]
            ex = bpx[ib] - ax
            ey = bpy[ib] - ay
            el2 = ex * ex + ey * ey
            t = el2 > 1e-8 ? ((p_x - ax) * ex + (p_y - ay) * ey) / el2 : 0.0
            t = 0.0 if t < 0.0
            t = 1.0 if t > 1.0
            qx = ax + ex * t
            qy = ay + ey * t
            dx = p_x - qx
            dy = p_y - qy
            d2 = dx * dx + dy * dy
            if d2 < best_d2
              best_d2 = d2
              best_e  = e
              best_t  = t
            end
            e += 1
          end

          if best_e >= 0
            ia = ba[best_e]; ib = bb[best_e]
            ex = bpx[ib] - bpx[ia]
            ey = bpy[ib] - bpy[ia]
            elen = Math.sqrt(ex * ex + ey * ey)
            if elen > 1e-6
              nx = ey / elen
              ny = -ex / elen
              # 反転安全ガード: 押し出し法線が相手重心から頂点への方向と逆向きなら重心外向きを採用
              ox = p_x - bcx
              oy = p_y - bcy
              if nx * ox + ny * oy < 0.0
                olen = Math.sqrt(ox * ox + oy * oy)
                if olen > 1e-6
                  nx = ox / olen
                  ny = oy / olen
                end
              end
              dist = Math.sqrt(best_d2)
              pen = dist + COLLIDE_DIST
              pen = MAX_PUSH if pen > MAX_PUSH
              apply_edge_push(
                a, b, ip, ia.to_i, ib.to_i, best_t, nx, ny, pen,
                apx, apy, aprx, apry, bpx, bpy, bprx, bpry, inv_dt, friction
              )
            end
          end
        else
          # ステップ B: 外部からの表面接触押し出し（常に最新座標でエッジ AABB チェック）
          e = 0
          while e < nb
            ia = ba[e]; ib = bb[e]
            ax = bpx[ia]; ay = bpy[ia]
            bx = bpx[ib]; by = bpy[ib]
            emx0 = ax < bx ? ax : bx
            emx1 = ax < bx ? bx : ax
            emy0 = ay < by ? ay : by
            emy1 = ay < by ? by : ay
            if p_x >= emx0 - COLLIDE_DIST &&
               p_x <= emx1 + COLLIDE_DIST &&
               p_y >= emy0 - COLLIDE_DIST &&
               p_y <= emy1 + COLLIDE_DIST
              ex = bx - ax
              ey = by - ay
              el2 = ex * ex + ey * ey
              t = el2 > 1e-8 ? ((p_x - ax) * ex + (p_y - ay) * ey) / el2 : 0.0
              t = 0.0 if t < 0.0
              t = 1.0 if t > 1.0
              qx = ax + ex * t
              qy = ay + ey * t
              dx = p_x - qx
              dy = p_y - qy
              d2 = dx * dx + dy * dy
              if d2 < COLLIDE_DIST_SQ
                if d2 > 1e-8
                  dist = Math.sqrt(d2)
                  nx = dx / dist
                  ny = dy / dist
                  pen = COLLIDE_DIST - dist
                else
                  elen = Math.sqrt(el2)
                  if elen > 1e-6
                    nx = ey / elen
                    ny = -ex / elen
                  else
                    nx = 0.0
                    ny = -1.0
                  end
                  pen = COLLIDE_DIST
                end
                pen = MAX_PUSH if pen > MAX_PUSH
                apply_edge_push(
                  a, b, ip, ia.to_i, ib.to_i, t, nx, ny, pen * 0.85,
                  apx, apy, aprx, apry, bpx, bpy, bprx, bpry, inv_dt, friction
                )
                p_x = apx[ip]
                p_y = apy[ip]
              end
            end
            e += 1
          end
        end

        vi += 1
      end
    end

    def apply_edge_push(a, b, ip, ia, ib, t, nx, ny, pen,
                        apx, apy, aprx, apry, bpx, bpy, bprx, bpry, inv_dt, friction)
      w0 = 1.0 - t
      w1 = t
      inv_sum = 1.0 / (1.0 + w0 * w0 + w1 * w1)
      k = pen * inv_sum

      apx[ip] = apx[ip] + nx * k
      apy[ip] = apy[ip] + ny * k
      bpx[ia] = bpx[ia] - nx * k * w0
      bpy[ia] = bpy[ia] - ny * k * w0
      bpx[ib] = bpx[ib] - nx * k * w1
      bpy[ib] = bpy[ib] - ny * k * w1

      rvx = (apx[ip] - aprx[ip]) - ((bpx[ia] - bprx[ia]) * w0 + (bpx[ib] - bprx[ib]) * w1)
      rvy = (apy[ip] - apry[ip]) - ((bpy[ia] - bpry[ia]) * w0 + (bpy[ib] - bpry[ib]) * w1)
      vn  = rvx * nx + rvy * ny
      tx  = rvx - vn * nx
      ty  = rvy - vn * ny
      ft  = friction * 0.25
      aprx[ip] = aprx[ip] + tx * ft
      apry[ip] = apry[ip] + ty * ft

      imp = -vn * inv_dt
      if imp > 0.0
        a.impact_speed = imp if imp > a.impact_speed
        b.impact_speed = imp if imp > b.impact_speed
      end

      a.contact_count = a.contact_count + 1
      b.contact_count = b.contact_count + 1
    end
  end
end
