# frozen_string_literal: true

module WireRush
  # ==============================================================================
  # VRAM 常駐リングバッファによる GPU Instancing 大量破片プール
  # - 壁 1 枚粉砕ごとに 600 個の鋼鉄ブロック・鉄骨片・白熱スパークを GPU へ転送
  # - 毎フレームの CPU 物理計算・配列更新ゼロで 1 ドローコール描画（最大 4,096 個）
  # ==============================================================================
  class GpuDebrisPool
    def initialize(shader)
      @shader = shader
      empty = "\x00".b * (GPU_DEBRIS_CAPACITY * DEBRIS_BYTES_PER_INSTANCE)
      @buffer = InstanceBuffer.new(
        data: empty,
        count: GPU_DEBRIS_CAPACITY,
        layout: [4, 4, 4],
        shader: shader,
        blend: :alpha,
        retain_data: false
      )
      @cursor = 0
      @used_slots = 0
      @batch_end = []
      @batch_cnt = []
      @active_total = 0
      @floats = Array.new(GPU_DEBRIS_PER_WALL * DEBRIS_FLOATS, 0.0)
      @view_vec = [1.0, 0.0, 0.0, 0.0]
    end

    def reset
      @cursor = 0
      @used_slots = 0
      @batch_end.clear
      @batch_cnt.clear
      @active_total = 0
    end

    def active_count(now_sec)
      while @batch_end.length > 0 && @batch_end[0] <= now_sec
        @batch_end.shift
        c = @batch_cnt.shift
        @active_total -= c
      end
      @active_total = 0 if @active_total < 0
      @active_total
    end

    def spawn_wall_smash(wx, px, py, pvx, pvy, now_sec)
      count = GPU_DEBRIS_PER_WALL
      pvx_s = pvx * 60.0
      pvy_s = pvy * 60.0
      wall_h = 720.0 - CEILING_Y
      arr = @floats
      base = 0
      i = 0

      while i < count
        if i < 120
          # 大きめ・中くらいの鋼鉄ブロック片
          bx = wx + rand * WALL_W
          by = CEILING_Y + rand * wall_h
          bw = 14.0 + rand * 18.0
          bh = 12.0 + rand * 20.0
          color_id = rand < 0.65 ? 0.0 : 1.0
          glow = 0.25 + rand * 0.30
          life = GPU_DEBRIS_LIFE * (0.85 + rand * 0.35)
        elsif i < 400
          # 細かな装甲破片・鉄骨片
          bx = wx + rand * WALL_W
          by = CEILING_Y + rand * wall_h
          if rand < 0.45
            bw = 12.0 + rand * 18.0
            bh = 4.0 + rand * 6.0
          else
            bw = 6.0 + rand * 10.0
            bh = 6.0 + rand * 10.0
          end
          rcol = rand
          color_id = rcol < 0.48 ? 0.0 : (rcol < 0.78 ? 1.0 : 2.0)
          glow = 0.35 + rand * 0.35
          life = GPU_DEBRIS_LIFE * (0.65 + rand * 0.45)
        else
          # 白熱する高輝度コア＆火花片（衝突点付近から前方へ爆散）
          bx = wx + WALL_W * 0.5 + (rand - 0.5) * 60.0
          by = py + (rand - 0.5) * 260.0
          by = CEILING_Y + 10.0 if by < CEILING_Y + 10.0
          by = 708.0 if by > 708.0
          sz = 4.0 + rand * 7.0
          bw = sz
          bh = sz
          color_id = rand < 0.45 ? 3.0 : 2.0
          glow = 1.0
          life = GPU_DEBRIS_LIFE * (0.30 + rand * 0.40)
        end

        dx = bx - px
        dy = by - py
        d = Math.sqrt(dx * dx + dy * dy)
        f = 1.0 - d / 680.0
        f = 0.0 if f < 0.0
        d_safe = d > 1.0 ? d : 1.0

        if i >= 400
          # 火花はより高速で放射＆前方吹き飛ばし
          vx = pvx_s * (0.55 + rand * 0.95) + 280.0 + rand * 520.0
          vy = pvy_s * 0.45 * f + (dy / d_safe) * (240.0 + rand * 540.0) + (rand - 0.5) * 420.0
          av = (rand - 0.5) * 24.0
        else
          vx = pvx_s * (0.30 + 0.75 * f) + (rand - 0.5) * 280.0
          vy = pvy_s * 0.35 * f + (dy / d_safe) * f * 860.0 + (rand - 0.5) * 340.0
          av = (rand - 0.5) * 22.0 * (0.3 + f)
        end

        ang0 = rand * 6.2831853

        arr[base]      = bx
        arr[base + 1]  = by
        arr[base + 2]  = vx
        arr[base + 3]  = vy
        arr[base + 4]  = now_sec
        arr[base + 5]  = life
        arr[base + 6]  = ang0
        arr[base + 7]  = av
        arr[base + 8]  = bw
        arr[base + 9]  = bh
        arr[base + 10] = color_id
        arr[base + 11] = glow

        base += DEBRIS_FLOATS
        i += 1
      end

      # リングバッファへ部分転送（端を跨ぐ場合は2分割）
      first_cnt = GPU_DEBRIS_CAPACITY - @cursor
      first_cnt = count if first_cnt > count
      second_cnt = count - first_cnt

      new_used = @used_slots + count
      new_used = GPU_DEBRIS_CAPACITY if new_used > GPU_DEBRIS_CAPACITY
      @used_slots = new_used

      if second_cnt <= 0
        bin = arr.pack("f*")
        @buffer.update(bin, offset: @cursor * DEBRIS_BYTES_PER_INSTANCE, count: @used_slots)
        @cursor += first_cnt
        @cursor = 0 if @cursor >= GPU_DEBRIS_CAPACITY
      else
        part1 = arr.slice(0, first_cnt * DEBRIS_FLOATS).pack("f*")
        part2 = arr.slice(first_cnt * DEBRIS_FLOATS, second_cnt * DEBRIS_FLOATS).pack("f*")
        @buffer.update(part1, offset: @cursor * DEBRIS_BYTES_PER_INSTANCE, count: @used_slots)
        @buffer.update(part2, offset: 0, count: @used_slots)
        @cursor = second_cnt
      end

      @batch_end << (now_sec + GPU_DEBRIS_LIFE * 1.15)
      @batch_cnt << count
      @active_total += count
      @active_total = GPU_DEBRIS_CAPACITY if @active_total > GPU_DEBRIS_CAPACITY
    end

    def draw(now_sec, cam)
      return if @used_slots <= 0
      cz, cam_ox, cam_oy = cam.view
      @view_vec[0] = cz
      @view_vec[1] = cam_ox
      @view_vec[2] = cam_oy
      @view_vec[3] = 0.0
      @buffer.draw(
        z: 18.0,
        uniforms: {
          u_time: now_sec,
          u_view: @view_vec
        }
      )
    end
  end
end
