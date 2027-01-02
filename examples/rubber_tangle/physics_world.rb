# frozen_string_literal: true

module RubberTangle
  # 3D XPBD ロープ物理ソルバ & 3Dカプセル連続衝突・交差判定エンジン
  # Spinel AOT で高速動作するようヒープ確保ゼロのフラット配列ループで実装
  class PhysicsWorld
    MAX_ROPES = 10
    MAX_TOTAL_SEGS = MAX_ROPES * SEGMENTS_COUNT

    def total_crossings; @total_crossings; end
    def max_board_z; @max_board_z; end

    def initialize
      @total_crossings = 0
      @max_board_z = FLOOR_Z

      # ロープ単位の膨張 3D AABB キャッシュ
      @rope_min_x = Array.new(MAX_ROPES, 0.0)
      @rope_max_x = Array.new(MAX_ROPES, 0.0)
      @rope_min_y = Array.new(MAX_ROPES, 0.0)
      @rope_max_y = Array.new(MAX_ROPES, 0.0)
      @rope_min_z = Array.new(MAX_ROPES, 0.0)
      @rope_max_z = Array.new(MAX_ROPES, 0.0)

      # セグメント単位の膨張 3D AABB キャッシュ（ブロードフェーズ用）
      @seg_min_x = Array.new(MAX_TOTAL_SEGS, 0.0)
      @seg_max_x = Array.new(MAX_TOTAL_SEGS, 0.0)
      @seg_min_y = Array.new(MAX_TOTAL_SEGS, 0.0)
      @seg_max_y = Array.new(MAX_TOTAL_SEGS, 0.0)
      @seg_min_z = Array.new(MAX_TOTAL_SEGS, 0.0)
      @seg_max_z = Array.new(MAX_TOTAL_SEGS, 0.0)
    end

    # 1フレーム分の物理更新（SUBSTEPS × SOLVER_ITERS）
    # drag_idx: ドラッグ中の紐インデックス（なしの場合は -1）
    # target_x, target_y, target_z: ドラッグ中ピンの目標3D座標
    def step(ropes, drag_idx, target_x, target_y, target_z,
             substeps: SUBSTEPS, iters: SOLVER_ITERS, count_cross: true)
      n_ropes = ropes.length
      return if n_ropes == 0

      dt = SUB_DT
      inv_dt = 1.0 / dt
      inv_dt2 = inv_dt * inv_dt
      alpha_stretch      = STRETCH_COMPLIANCE * inv_dt2
      alpha_drag_stretch = DRAG_STRETCH_COMPLIANCE * inv_dt2
      alpha_compress     = COMPRESS_COMPLIANCE * inv_dt2
      alpha_bend         = BEND_COMPLIANCE * inv_dt2

      board_left   = BOARD_X + 28.0
      board_right  = BOARD_X + BOARD_W - 28.0
      board_top    = BOARD_Y + 34.0
      board_bottom = BOARD_Y + BOARD_H - 26.0

      sub = 0
      while sub < substeps
        # 1. ドラッグ中または移動中ピンのステップ移動（すり抜け防止のため上限クランプ）
        if drag_idx >= 0 && drag_idx < n_ropes
          dr = ropes[drag_idx]
          ddx = target_x - dr.pin_x
          ddy = target_y - dr.pin_y
          ddz = target_z - dr.pin_z
          dd2 = ddx * ddx + ddy * ddy + ddz * ddz
          if dd2 > MAX_PIN_STEP * MAX_PIN_STEP
            sc = MAX_PIN_STEP / Math.sqrt(dd2)
            dr.pin_x += ddx * sc
            dr.pin_y += ddy * sc
            dr.pin_z += ddz * sc
          else
            dr.pin_x = target_x
            dr.pin_y = target_y
            dr.pin_z = target_z
          end
        end

        # 2. ラグランジュ乗数リセット & 位置予測
        ri = 0
        while ri < n_ropes
          r = ropes[ri]
          px = r.px
          py = r.py
          pz = r.pz
          prev_x = r.prev_x
          prev_y = r.prev_y
          prev_z = r.prev_z
          vx = r.vx
          vy = r.vy
          vz = r.vz
          dl = r.dist_lambda
          bl = r.bend_lambda
          nn = r.n_nodes
          last = nn - 1

          k = 0
          while k < SEGMENTS_COUNT
            dl[k] = 0.0
            k += 1
          end
          nb = nn - 2
          k = 0
          while k < nb
            bl[k] = 0.0
            k += 1
          end

          # 両端ピン固定
          prev_x[0] = px[0]
          prev_y[0] = py[0]
          prev_z[0] = pz[0]
          px[0] = r.top_x
          py[0] = r.top_y
          pz[0] = ANCHOR_Z

          prev_x[last] = px[last]
          prev_y[last] = py[last]
          prev_z[last] = pz[last]
          px[last] = r.pin_x
          py[last] = r.pin_y
          pz[last] = r.pin_z

          is_dragged = (ri == drag_idx)
          gz = is_dragged ? DRAG_BUOYANCY_Z : GRAVITY_Z
          damp = is_dragged ? DRAG_DAMPING : DAMPING
          ceil_z = is_dragged ? (r.pin_z + 24.0) : 260.0

          i = 1
          while i < last
            prev_x[i] = px[i]
            prev_y[i] = py[i]
            prev_z[i] = pz[i]

            nvx = vx[i] * damp
            nvy = vy[i] * damp
            nvz = (vz[i] + gz * dt) * damp

            sx = nvx * dt
            sy = nvy * dt
            sz = nvz * dt
            s2 = sx * sx + sy * sy + sz * sz
            if s2 > MAX_NODE_STEP * MAX_NODE_STEP
              sc = MAX_NODE_STEP / Math.sqrt(s2)
              sx *= sc
              sy *= sc
              sz *= sc
            end

            nx = px[i] + sx
            ny = py[i] + sy
            nz = pz[i] + sz

            nz = FLOOR_Z if nz < FLOOR_Z
            nz = ceil_z if nz > ceil_z

            px[i] = nx
            py[i] = ny
            pz[i] = nz
            i += 1
          end

          ri += 1
        end

        # 3. 拘束反復（距離弾性 -> 曲げ滑らかさ -> 3Dカプセルハード押し出し -> 床面境界）
        it = 0
        while it < iters
          ri = 0
          while ri < n_ropes
            eff_stretch = (ri == drag_idx) ? alpha_drag_stretch : alpha_stretch
            solve_rope_internal(ropes[ri], eff_stretch, alpha_compress, alpha_bend)
            ri += 1
          end

          solve_all_capsule_collisions(ropes, n_ropes, board_left, board_right, board_top, board_bottom)
          it += 1
        end

        # 最終パス: 張力補正無しの純粋3Dカプセル分離を1回通して最小距離不変条件を厳守
        solve_all_capsule_collisions(ropes, n_ropes, board_left, board_right, board_top, board_bottom)

        # 4. 速度更新
        ri = 0
        while ri < n_ropes
          r = ropes[ri]
          px = r.px
          py = r.py
          pz = r.pz
          prev_x = r.prev_x
          prev_y = r.prev_y
          prev_z = r.prev_z
          vx = r.vx
          vy = r.vy
          vz = r.vz
          last = r.n_nodes - 1

          i = 1
          while i < last
            vx[i] = (px[i] - prev_x[i]) * inv_dt
            vy[i] = (py[i] - prev_y[i]) * inv_dt
            vz[i] = (pz[i] - prev_z[i]) * inv_dt
            if pz[i] <= FLOOR_Z + 0.5 && ri != drag_idx
              vx[i] *= 0.81
              vy[i] *= 0.81
              vz[i] = 0.0 if vz[i] < 0.0
            end
            i += 1
          end
          ri += 1
        end

        sub += 1
      end

      # AABB・張力・最大Zを更新
      mx_z = FLOOR_Z
      ri = 0
      while ri < n_ropes
        r = ropes[ri]
        r.update_bounds_and_tension!
        if ri != drag_idx && r.max_z > mx_z
          mx_z = r.max_z
        end
        ri += 1
      end
      @max_board_z = mx_z
      update_crossings(ropes) if count_cross
    end

    # 問題生成・リセット再生用:
    # 必ず「1. 真上に十分持ち上げる -> 2. 上空を水平移動して真上に到達する -> 3. 真下に差し込む」の
    # 3フェーズを厳密に完了させることで斜め潜り込みを完全に防ぐ
    def apply_scramble_move!(ropes, rope_idx, dest_x, dest_y, dest_socket_idx)
      r = ropes[rope_idx]
      start_x = r.pin_x
      start_y = r.pin_y
      lift_z = @max_board_z * 1.35 + 42.0
      lift_z = 96.0 if lift_z < 96.0
      lift_z = 175.0 if lift_z > 175.0

      # 1. ピンが lift_z に到達するまで真上に持ち上げる
      dz_up = (lift_z - r.pin_z).abs
      up_subs = (dz_up / MAX_PIN_STEP).to_i + 6
      step(ropes, rope_idx, start_x, start_y, lift_z, substeps: up_subs, iters: 4, count_cross: false)

      # 2. 他のピンの上空を横断して (dest_x, dest_y) の真上へ正確に移動する
      dx = dest_x - start_x
      dy = dest_y - start_y
      horiz_dist = Math.sqrt(dx * dx + dy * dy)
      waypoints = (horiz_dist / 36.0).to_i + 2
      waypoints = 3 if waypoints < 3

      w = 1
      while w <= waypoints
        t = w.to_f / waypoints.to_f
        arc_y = (w < waypoints) ? (-22.0 * Math.sin(t * Math::PI)) : 0.0
        tx = start_x + dx * t
        ty = start_y + dy * t + arc_y
        seg_dist = Math.sqrt((tx - r.pin_x) * (tx - r.pin_x) + (ty - r.pin_y) * (ty - r.pin_y))
        move_subs = (seg_dist / MAX_PIN_STEP).to_i + 2
        step(ropes, rope_idx, tx, ty, lift_z, substeps: move_subs, iters: 4, count_cross: false)
        w += 1
      end

      # 3. 目的ソケットの真上から垂直に差し込む
      r.socket_index = dest_socket_idx
      dz_dn = (r.pin_z - ANCHOR_Z).abs
      dn_subs = (dz_dn / MAX_PIN_STEP).to_i + 6
      step(ropes, rope_idx, dest_x, dest_y, ANCHOR_Z, substeps: dn_subs, iters: 4, count_cross: false)

      # 4. しっかり重力でボードへ落ち着かせて交差数を更新
      step(ropes, -1, 0.0, 0.0, 0.0, substeps: 30, iters: 4, count_cross: true)
    end

    # XY平面での交差数 + 3D上下密着重なり（ひねりフック検知）をカウントする
    def update_crossings(ropes)
      n_ropes = ropes.length
      ri = 0
      while ri < n_ropes
        ropes[ri].crossing_count = 0
        ropes[ri].free = true
        ri += 1
      end

      total = 0
      stack_xy_sq = (COLLIDE_DIST * 0.85) * (COLLIDE_DIST * 0.85)
      stack_z_min = COLLIDE_DIST * 0.52

      a = 0
      while a < n_ropes
        ra = ropes[a]
        px_a = ra.px
        py_a = ra.py
        pz_a = ra.pz

        b = a + 1
        while b < n_ropes
          rb = ropes[b]
          unless ra.max_x < rb.min_x || ra.min_x > rb.max_x || ra.max_y < rb.min_y || ra.min_y > rb.max_y
            px_b = rb.px
            py_b = rb.py
            pz_b = rb.pz

            pair_crosses = 0
            has_z_stack = false

            i = 0
            while i < SEGMENTS_COUNT
              ax0 = px_a[i]
              ay0 = py_a[i]
              ax1 = px_a[i + 1]
              ay1 = py_a[i + 1]
              azm = (pz_a[i] + pz_a[i + 1]) * 0.5

              s_min_x = ax0 < ax1 ? ax0 : ax1
              s_max_x = ax0 > ax1 ? ax0 : ax1
              s_min_y = ay0 < ay1 ? ay0 : ay1
              s_max_y = ay0 > ay1 ? ay0 : ay1

              unless s_max_x < rb.min_x || s_min_x > rb.max_x || s_max_y < rb.min_y || s_min_y > rb.max_y
                j = 0
                while j < SEGMENTS_COUNT
                  bx0 = px_b[j]
                  by0 = py_b[j]
                  bx1 = px_b[j + 1]
                  by1 = py_b[j + 1]

                  b_min_x = bx0 < bx1 ? bx0 : bx1
                  b_max_x = bx0 > bx1 ? bx0 : bx1
                  if s_max_x >= b_min_x && s_min_x <= b_max_x
                    b_min_y = by0 < by1 ? by0 : by1
                    b_max_y = by0 > by1 ? by0 : by1
                    if s_max_y >= b_min_y && s_min_y <= b_max_y
                      if segments_intersect_2d?(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1)
                        pair_crosses += 1
                      end
                    end
                  end

                  if !has_z_stack && i > 1 && i < SEGMENTS_COUNT - 2 && j > 1 && j < SEGMENTS_COUNT - 2
                    bzm = (pz_b[j] + pz_b[j + 1]) * 0.5
                    if (azm - bzm).abs > stack_z_min
                      amx = (ax0 + ax1) * 0.5
                      amy = (ay0 + ay1) * 0.5
                      bmx = (bx0 + bx1) * 0.5
                      bmy = (by0 + by1) * 0.5
                      ddx = amx - bmx
                      ddy = amy - bmy
                      if ddx * ddx + ddy * ddy < stack_xy_sq
                        has_z_stack = true
                      end
                    end
                  end

                  j += 1
                end
              end
              i += 1
            end

            if pair_crosses == 0 && has_z_stack
              pair_crosses = 1
            end

            if pair_crosses > 0
              ra.crossing_count += pair_crosses
              rb.crossing_count += pair_crosses
              ra.free = false
              rb.free = false
              total += pair_crosses
            end
          end

          b += 1
        end
        a += 1
      end

      @total_crossings = total
      total
    end

    private

    def segments_intersect_2d?(ax0, ay0, ax1, ay1, bx0, by0, bx1, by1)
      d1x = ax1 - ax0
      d1y = ay1 - ay0
      d2x = bx1 - bx0
      d2y = by1 - by0

      denom = d1x * d2y - d1y * d2x
      return false if denom.abs < 1.0e-7

      rx = bx0 - ax0
      ry = by0 - ay0
      t = (rx * d2y - ry * d2x) / denom
      return false if t <= 0.001 || t >= 0.999

      u = (rx * d1y - ry * d1x) / denom
      u > 0.001 && u < 0.999
    end

    # 単一ロープ内部の XPBD 距離弾性拘束 + 曲げ拘束
    def solve_rope_internal(rope, alpha_stretch, alpha_compress, alpha_bend)
      px = rope.px
      py = rope.py
      pz = rope.pz
      inv_m = rope.inv_m
      dl = rope.dist_lambda
      bl = rope.bend_lambda
      rest = rope.rest_seg_len
      rest_b = rope.rest_bend_len

      i = 0
      while i < SEGMENTS_COUNT
        j = i + 1
        w1 = inv_m[i]
        w2 = inv_m[j]
        w_sum = w1 + w2
        if w_sum > 0.0
          dx = px[j] - px[i]
          dy = py[j] - py[i]
          dz = pz[j] - pz[i]
          dist = Math.sqrt(dx * dx + dy * dy + dz * dz)
          if dist > 1.0e-6
            c = dist - rest
            alpha = c >= 0.0 ? alpha_stretch : alpha_compress
            d_lam = (-c - alpha * dl[i]) / (w_sum + alpha)
            dl[i] += d_lam

            inv_d = 1.0 / dist
            nx = dx * inv_d
            ny = dy * inv_d
            nz = dz * inv_d

            if w1 > 0.0
              corr1 = w1 * d_lam
              if corr1 > MAX_TENSION_CORR
                corr1 = MAX_TENSION_CORR
              elsif corr1 < -MAX_TENSION_CORR
                corr1 = -MAX_TENSION_CORR
              end
              px[i] -= nx * corr1
              py[i] -= ny * corr1
              pz[i] -= nz * corr1
            end

            if w2 > 0.0
              corr2 = w2 * d_lam
              if corr2 > MAX_TENSION_CORR
                corr2 = MAX_TENSION_CORR
              elsif corr2 < -MAX_TENSION_CORR
                corr2 = -MAX_TENSION_CORR
              end
              px[j] += nx * corr2
              py[j] += ny * corr2
              pz[j] += nz * corr2
            end
          end
        end
        i += 1
      end

      nb = rope.n_nodes - 2
      i = 0
      while i < nb
        j = i + 2
        w1 = inv_m[i]
        w2 = inv_m[j]
        w_sum = w1 + w2
        if w_sum > 0.0
          dx = px[j] - px[i]
          dy = py[j] - py[i]
          dz = pz[j] - pz[i]
          dist = Math.sqrt(dx * dx + dy * dy + dz * dz)
          if dist > 1.0e-6 && dist < rest_b
            c = dist - rest_b
            d_lam = (-c - alpha_bend * bl[i]) / (w_sum + alpha_bend)
            bl[i] += d_lam
            inv_d = d_lam / dist
            if w1 > 0.0
              px[i] -= dx * (w1 * inv_d)
              py[i] -= dy * (w1 * inv_d)
              pz[i] -= dz * (w1 * inv_d)
            end
            if w2 > 0.0
              px[j] += dx * (w2 * inv_d)
              py[j] += dy * (w2 * inv_d)
              pz[j] += dz * (w2 * inv_d)
            end
          end
        end
        i += 1
      end
    end

    # 2段階 3D AABB ブロードフェーズ付き 全ロープ間 3D カプセル押し出し衝突
    def solve_all_capsule_collisions(ropes, n_ropes, board_left, board_right, board_top, board_bottom)
      rad = ROPE_RADIUS
      r_min_x = @rope_min_x
      r_max_x = @rope_max_x
      r_min_y = @rope_min_y
      r_max_y = @rope_max_y
      r_min_z = @rope_min_z
      r_max_z = @rope_max_z

      s_min_x = @seg_min_x
      s_max_x = @seg_max_x
      s_min_y = @seg_min_y
      s_max_y = @seg_max_y
      s_min_z = @seg_min_z
      s_max_z = @seg_max_z

      tunnel_prev_sq = (COLLIDE_DIST * 1.6) * (COLLIDE_DIST * 1.6)
      tunnel_check_sq = (COLLIDE_DIST * 2.0) * (COLLIDE_DIST * 2.0)

      ri = 0
      while ri < n_ropes
        r = ropes[ri]
        px = r.px
        py = r.py
        pz = r.pz
        prx = r.prev_x
        pry = r.prev_y
        prz = r.prev_z
        base = ri * SEGMENTS_COUNT

        rmnx = px[0] < prx[0] ? px[0] : prx[0]
        rmxx = px[0] > prx[0] ? px[0] : prx[0]
        rmny = py[0] < pry[0] ? py[0] : pry[0]
        rmxy = py[0] > pry[0] ? py[0] : pry[0]
        rmnz = pz[0] < prz[0] ? pz[0] : prz[0]
        rmxz = pz[0] > prz[0] ? pz[0] : prz[0]

        i = 0
        while i < SEGMENTS_COUNT
          x0 = px[i];  x1 = px[i + 1]
          y0 = py[i];  y1 = py[i + 1]
          z0 = pz[i];  z1 = pz[i + 1]
          px0 = prx[i]; px1 = prx[i + 1]
          py0 = pry[i]; py1 = pry[i + 1]
          pz0 = prz[i]; pz1 = prz[i + 1]

          smnx = x0 < x1 ? x0 : x1
          smnx = px0 if px0 < smnx
          smnx = px1 if px1 < smnx
          smxx = x0 > x1 ? x0 : x1
          smxx = px0 if px0 > smxx
          smxx = px1 if px1 > smxx

          smny = y0 < y1 ? y0 : y1
          smny = py0 if py0 < smny
          smny = py1 if py1 < smny
          smxy = y0 > y1 ? y0 : y1
          smxy = py0 if py0 > smxy
          smxy = py1 if py1 > smxy

          smnz = z0 < z1 ? z0 : z1
          smnz = pz0 if pz0 < smnz
          smnz = pz1 if pz1 < smnz
          smxz = z0 > z1 ? z0 : z1
          smxz = pz0 if pz0 > smxz
          smxz = pz1 if pz1 > smxz

          rmnx = smnx if smnx < rmnx
          rmxx = smxx if smxx > rmxx
          rmny = smny if smny < rmny
          rmxy = smxy if smxy > rmxy
          rmnz = smnz if smnz < rmnz
          rmxz = smxz if smxz > rmxz

          idx = base + i
          s_min_x[idx] = smnx - rad
          s_max_x[idx] = smxx + rad
          s_min_y[idx] = smny - rad
          s_max_y[idx] = smxy + rad
          s_min_z[idx] = smnz - rad
          s_max_z[idx] = smxz + rad
          i += 1
        end

        r_min_x[ri] = rmnx - rad
        r_max_x[ri] = rmxx + rad
        r_min_y[ri] = rmny - rad
        r_max_y[ri] = rmxy + rad
        r_min_z[ri] = rmnz - rad
        r_max_z[ri] = rmxz + rad
        ri += 1
      end

      a = 0
      while a < n_ropes
        ra = ropes[a]
        px_a = ra.px
        py_a = ra.py
        pz_a = ra.pz
        prx_a = ra.prev_x
        pry_a = ra.prev_y
        prz_a = ra.prev_z
        wm_a = ra.inv_m
        base_a = a * SEGMENTS_COUNT

        b = a + 1
        while b < n_ropes
          # 第1段階: ロープ全体の 3D スイープ AABB で非接触ペアを一括スキップ
          unless r_max_x[a] < r_min_x[b] || r_min_x[a] > r_max_x[b] ||
                 r_max_y[a] < r_min_y[b] || r_min_y[a] > r_max_y[b] ||
                 r_max_z[a] < r_min_z[b] || r_min_z[a] > r_max_z[b]
            rb = ropes[b]
            px_b = rb.px
            py_b = rb.py
            pz_b = rb.pz
            prx_b = rb.prev_x
            pry_b = rb.prev_y
            prz_b = rb.prev_z
            wm_b = rb.inv_m
            base_b = b * SEGMENTS_COUNT

            rb_mnx = r_min_x[b]
            rb_mxx = r_max_x[b]
            rb_mny = r_min_y[b]
            rb_mxy = r_max_y[b]
            rb_mnz = r_min_z[b]
            rb_mxz = r_max_z[b]

            i = 0
            while i < SEGMENTS_COUNT
              ia = base_a + i
              amn_x = s_min_x[ia]
              amx_x = s_max_x[ia]
              amn_y = s_min_y[ia]
              amx_y = s_max_y[ia]
              amn_z = s_min_z[ia]
              amx_z = s_max_z[ia]

              # 第2段階: セグメント i がロープ b 全体の AABB と重なる場合のみ j ループに入る
              unless amx_x < rb_mnx || amn_x > rb_mxx ||
                     amx_y < rb_mny || amn_y > rb_mxy ||
                     amx_z < rb_mnz || amn_z > rb_mxz
                j = 0
                while j < SEGMENTS_COUNT
                  ib = base_b + j
                  unless amx_x < s_min_x[ib] || amn_x > s_max_x[ib] ||
                         amx_y < s_min_y[ib] || amn_y > s_max_y[ib] ||
                         amx_z < s_min_z[ib] || amn_z > s_max_z[ib]
                    ax0 = px_a[i]
                    ay0 = py_a[i]
                    az0 = pz_a[i]
                    d1x = px_a[i + 1] - ax0
                    d1y = py_a[i + 1] - ay0
                    d1z = pz_a[i + 1] - az0

                    bx0 = px_b[j]
                    by0 = py_b[j]
                    bz0 = pz_b[j]
                    d2x = px_b[j + 1] - bx0
                    d2y = py_b[j + 1] - by0
                    d2z = pz_b[j + 1] - bz0

                    rx = ax0 - bx0
                    ry = ay0 - by0
                    rz = az0 - bz0

                    aa = d1x * d1x + d1y * d1y + d1z * d1z
                    ee = d2x * d2x + d2y * d2y + d2z * d2z
                    ff = d2x * rx + d2y * ry + d2z * rz

                    s_p = 0.0
                    t_p = 0.0

                    if aa <= 1.0e-8 && ee <= 1.0e-8
                      s_p = 0.0
                      t_p = 0.0
                    elsif aa <= 1.0e-8
                      s_p = 0.0
                      t_p = ff / ee
                      t_p = 0.0 if t_p < 0.0
                      t_p = 1.0 if t_p > 1.0
                    else
                      cc = d1x * rx + d1y * ry + d1z * rz
                      if ee <= 1.0e-8
                        t_p = 0.0
                        s_p = -cc / aa
                        s_p = 0.0 if s_p < 0.0
                        s_p = 1.0 if s_p > 1.0
                      else
                        bb = d1x * d2x + d1y * d2y + d1z * d2z
                        denom = aa * ee - bb * bb
                        if denom > 1.0e-8
                          s_p = (bb * ff - cc * ee) / denom
                          s_p = 0.0 if s_p < 0.0
                          s_p = 1.0 if s_p > 1.0
                        else
                          s_p = 0.5
                        end

                        t_p = (bb * s_p + ff) / ee
                        if t_p < 0.0
                          t_p = 0.0
                          s_p = -cc / aa
                          s_p = 0.0 if s_p < 0.0
                          s_p = 1.0 if s_p > 1.0
                        elsif t_p > 1.0
                          t_p = 1.0
                          s_p = (bb - cc) / aa
                          s_p = 0.0 if s_p < 0.0
                          s_p = 1.0 if s_p > 1.0
                        end
                      end
                    end

                    sep_x = (ax0 + d1x * s_p) - (bx0 + d2x * t_p)
                    sep_y = (ay0 + d1y * s_p) - (by0 + d2y * t_p)
                    sep_z = (az0 + d1z * s_p) - (bz0 + d2z * t_p)
                    dist_sq = sep_x * sep_x + sep_y * sep_y + sep_z * sep_z

                    # 近接時のみ前サブステップ差分ベクトルから貫通（符号反転）を検知
                    p_sep_x = 0.0
                    p_sep_y = 0.0
                    p_sep_z = 0.0
                    p_dist_sq = 0.0
                    tunneled = false

                    if dist_sq < tunnel_check_sq
                      pax = prx_a[i] + (prx_a[i + 1] - prx_a[i]) * s_p
                      pay = pry_a[i] + (pry_a[i + 1] - pry_a[i]) * s_p
                      paz = prz_a[i] + (prz_a[i + 1] - prz_a[i]) * s_p
                      pbx = prx_b[j] + (prx_b[j + 1] - prx_b[j]) * t_p
                      pby = pry_b[j] + (pry_b[j + 1] - pry_b[j]) * t_p
                      pbz = prz_b[j] + (prz_b[j + 1] - prz_b[j]) * t_p
                      p_sep_x = pax - pbx
                      p_sep_y = pay - pby
                      p_sep_z = paz - pbz
                      p_dist_sq = p_sep_x * p_sep_x + p_sep_y * p_sep_y + p_sep_z * p_sep_z
                      dot_prev = sep_x * p_sep_x + sep_y * p_sep_y + sep_z * p_sep_z

                      tunneled = (dot_prev < 0.0) && (p_dist_sq < tunnel_prev_sq) && (p_dist_sq > 1.0e-6)
                    end

                    if dist_sq < COLLIDE_DIST_SQ || tunneled
                      wa0 = wm_a[i] * (1.0 - s_p)
                      wa1 = wm_a[i + 1] * s_p
                      wb0 = wm_b[j] * (1.0 - t_p)
                      wb1 = wm_b[j + 1] * t_p

                      w_eff = wm_a[i] * (1.0 - s_p) * (1.0 - s_p) +
                              wm_a[i + 1] * s_p * s_p +
                              wm_b[j] * (1.0 - t_p) * (1.0 - t_p) +
                              wm_b[j + 1] * t_p * t_p

                      if w_eff > 1.0e-6
                        # ピン固定端付近 (s_p -> 1, inv_m=0) でのてこ比発散（レールガン現象）を防止
                        w_denom = w_eff < 0.35 ? 0.35 : w_eff
                        dist = Math.sqrt(dist_sq)
                        nx = 0.0
                        ny = 0.0
                        nz = 1.0
                        pen = 0.0
                        max_push = 10.0

                        if tunneled
                          inv_pd = 1.0 / Math.sqrt(p_dist_sq)
                          nx = p_sep_x * inv_pd
                          ny = p_sep_y * inv_pd
                          nz = p_sep_z * inv_pd
                          pen = COLLIDE_DIST + dist
                          max_push = COLLIDE_DIST
                        else
                          if dist > 1.0e-5
                            inv_d = 1.0 / dist
                            nx = sep_x * inv_d
                            ny = sep_y * inv_d
                            nz = sep_z * inv_d
                          elsif p_dist_sq > 1.0e-6
                            inv_pd = 1.0 / Math.sqrt(p_dist_sq)
                            nx = p_sep_x * inv_pd
                            ny = p_sep_y * inv_pd
                            nz = p_sep_z * inv_pd
                          end
                          pen = COLLIDE_DIST - dist
                          max_push = 10.0
                        end

                        imp = pen / w_denom

                        ca0 = wa0 * imp
                        ca1 = wa1 * imp
                        cb0 = wb0 * imp
                        cb1 = wb1 * imp
                        ca0 = max_push if ca0 > max_push
                        ca1 = max_push if ca1 > max_push
                        cb0 = max_push if cb0 > max_push
                        cb1 = max_push if cb1 > max_push

                        px_a[i]     += nx * ca0
                        py_a[i]     += ny * ca0
                        pz_a[i]     += nz * ca0
                        px_a[i + 1] += nx * ca1
                        py_a[i + 1] += ny * ca1
                        pz_a[i + 1] += nz * ca1

                        px_b[j]     -= nx * cb0
                        py_b[j]     -= ny * cb0
                        pz_b[j]     -= nz * cb0
                        px_b[j + 1] -= nx * cb1
                        py_b[j + 1] -= ny * cb1
                        pz_b[j + 1] -= nz * cb1

                        ax0n = px_a[i]; ax1n = px_a[i + 1]
                        ay0n = py_a[i]; ay1n = py_a[i + 1]
                        az0n = pz_a[i]; az1n = pz_a[i + 1]
                        tmnx = (ax0n < ax1n ? ax0n : ax1n) - rad
                        tmxx = (ax0n > ax1n ? ax0n : ax1n) + rad
                        tmny = (ay0n < ay1n ? ay0n : ay1n) - rad
                        tmxy = (ay0n > ay1n ? ay0n : ay1n) + rad
                        tmnz = (az0n < az1n ? az0n : az1n) - rad
                        tmxz = (az0n > az1n ? az0n : az1n) + rad
                        amn_x = tmnx if tmnx < amn_x
                        amx_x = tmxx if tmxx > amx_x
                        amn_y = tmny if tmny < amn_y
                        amx_y = tmxy if tmxy > amx_y
                        amn_z = tmnz if tmnz < amn_z
                        amx_z = tmxz if tmxz > amx_z
                        s_min_x[ia] = amn_x; s_max_x[ia] = amx_x
                        s_min_y[ia] = amn_y; s_max_y[ia] = amx_y
                        s_min_z[ia] = amn_z; s_max_z[ia] = amx_z

                        bx0n = px_b[j]; bx1n = px_b[j + 1]
                        by0n = py_b[j]; by1n = py_b[j + 1]
                        bz0n = pz_b[j]; bz1n = pz_b[j + 1]
                        bmn_x = (bx0n < bx1n ? bx0n : bx1n) - rad
                        bmx_x = (bx0n > bx1n ? bx0n : bx1n) + rad
                        bmn_y = (by0n < by1n ? by0n : by1n) - rad
                        bmx_y = (by0n > by1n ? by0n : by1n) + rad
                        bmn_z = (bz0n < bz1n ? bz0n : bz1n) - rad
                        bmx_z = (bz0n > bz1n ? bz0n : bz1n) + rad
                        s_min_x[ib] = bmn_x if bmn_x < s_min_x[ib]
                        s_max_x[ib] = bmx_x if bmx_x > s_max_x[ib]
                        s_min_y[ib] = bmn_y if bmn_y < s_min_y[ib]
                        s_max_y[ib] = bmx_y if bmx_y > s_max_y[ib]
                        s_min_z[ib] = bmn_z if bmn_z < s_min_z[ib]
                        s_max_z[ib] = bmx_z if bmx_z > s_max_z[ib]

                        rb_mnx = bmn_x if bmn_x < rb_mnx
                        rb_mxx = bmx_x if bmx_x > rb_mxx
                        rb_mny = bmn_y if bmn_y < rb_mny
                        rb_mxy = bmx_y if bmx_y > rb_mxy
                        rb_mnz = bmn_z if bmn_z < rb_mnz
                        rb_mxz = bmx_z if bmx_z > rb_mxz
                      end
                    end
                  end
                  j += 1
                end
              end
              i += 1
            end

            r_min_x[b] = rb_mnx
            r_max_x[b] = rb_mxx
            r_min_y[b] = rb_mny
            r_max_y[b] = rb_mxy
            r_min_z[b] = rb_mnz
            r_max_z[b] = rb_mxz
          end

          b += 1
        end
        a += 1
      end

      ri = 0
      while ri < n_ropes
        r = ropes[ri]
        px = r.px
        py = r.py
        pz = r.pz
        last = r.n_nodes - 1
        i = 1
        while i < last
          pz[i] = FLOOR_Z if pz[i] < FLOOR_Z
          px[i] = board_left if px[i] < board_left
          px[i] = board_right if px[i] > board_right
          py[i] = board_top if py[i] < board_top
          py[i] = board_bottom if py[i] > board_bottom
          i += 1
        end
        ri += 1
      end
    end
  end
end
