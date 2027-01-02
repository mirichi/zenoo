# frozen_string_literal: true

module RubberTangle
  # 3D 質点チェーンで表される1本のゴム紐
  class Rope
    def id; @id; end
    def color_index; @color_index; end
    def n_nodes; @n_nodes; end

    def px; @px; end
    def py; @py; end
    def pz; @pz; end
    def prev_x; @prev_x; end
    def prev_y; @prev_y; end
    def prev_z; @prev_z; end
    def vx; @vx; end
    def vy; @vy; end
    def vz; @vz; end
    def inv_m; @inv_m; end
    def dist_lambda; @dist_lambda; end
    def bend_lambda; @bend_lambda; end

    def top_x; @top_x; end
    def top_y; @top_y; end
    def socket_index; @socket_index; end
    def socket_index=(v); @socket_index = v; end

    def pin_x; @pin_x; end
    def pin_x=(v); @pin_x = v; end
    def pin_y; @pin_y; end
    def pin_y=(v); @pin_y = v; end
    def pin_z; @pin_z; end
    def pin_z=(v); @pin_z = v; end

    def rest_seg_len; @rest_seg_len; end
    def rest_bend_len; @rest_bend_len; end

    def free; @free; end
    def free=(v); @free = v; end
    def crossing_count; @crossing_count; end
    def crossing_count=(v); @crossing_count = v; end
    def tension; @tension; end
    def tension=(v); @tension = v; end

    def min_x; @min_x; end
    def max_x; @max_x; end
    def min_y; @min_y; end
    def max_y; @max_y; end
    def min_z; @min_z; end
    def max_z; @max_z; end

    def initialize(id, color_index, top_x, top_y, bot_x, bot_y, socket_index)
      @id = id
      @color_index = color_index
      @n_nodes = NODES_PER_ROPE

      @top_x = top_x
      @top_y = top_y
      @socket_index = socket_index
      @pin_x = bot_x
      @pin_y = bot_y
      @pin_z = ANCHOR_Z

      dx = bot_x - top_x
      dy = bot_y - top_y
      straight_len = Math.sqrt(dx * dx + dy * dy)
      total_rest = straight_len * REST_LEN_RATIO
      @rest_seg_len = total_rest / SEGMENTS_COUNT.to_f
      @rest_bend_len = @rest_seg_len * 1.98

      @px     = Array.new(@n_nodes, 0.0)
      @py     = Array.new(@n_nodes, 0.0)
      @pz     = Array.new(@n_nodes, 0.0)
      @prev_x = Array.new(@n_nodes, 0.0)
      @prev_y = Array.new(@n_nodes, 0.0)
      @prev_z = Array.new(@n_nodes, 0.0)
      @vx     = Array.new(@n_nodes, 0.0)
      @vy     = Array.new(@n_nodes, 0.0)
      @vz     = Array.new(@n_nodes, 0.0)
      @inv_m  = Array.new(@n_nodes, 1.0)

      @dist_lambda = Array.new(SEGMENTS_COUNT, 0.0)
      @bend_lambda = Array.new(@n_nodes - 2, 0.0)

      @inv_m[0] = 0.0
      @inv_m[@n_nodes - 1] = 0.0

      @free = true
      @crossing_count = 0
      @tension = 1.0

      @min_x = 0.0
      @max_x = 0.0
      @min_y = 0.0
      @max_y = 0.0
      @min_z = 0.0
      @max_z = 0.0

      reset_straight!(bot_x, bot_y, socket_index)
    end

    def reset_straight!(bot_x, bot_y, socket_index)
      @socket_index = socket_index
      @pin_x = bot_x
      @pin_y = bot_y
      @pin_z = ANCHOR_Z

      last = @n_nodes - 1
      i = 0
      while i < @n_nodes
        t = i.to_f / last.to_f
        x = @top_x + (bot_x - @top_x) * t
        y = @top_y + (bot_y - @top_y) * t
        z = FLOOR_Z
        z = ANCHOR_Z if i == 0 || i == last
        @px[i] = x
        @py[i] = y
        @pz[i] = z
        @prev_x[i] = x
        @prev_y[i] = y
        @prev_z[i] = z
        @vx[i] = 0.0
        @vy[i] = 0.0
        @vz[i] = 0.0
        i += 1
      end
      update_bounds_and_tension!
    end

    def update_bounds_and_tension!
      mnx = @px[0]
      mxx = mnx
      mny = @py[0]
      mxy = mny
      mnz = @pz[0]
      mxz = mnz

      total_len = 0.0
      i = 1
      while i < @n_nodes
        x = @px[i]
        y = @py[i]
        z = @pz[i]
        mnx = x if x < mnx
        mxx = x if x > mxx
        mny = y if y < mny
        mxy = y if y > mxy
        mnz = z if z < mnz
        mxz = z if z > mxz

        dx = x - @px[i - 1]
        dy = y - @py[i - 1]
        dz = z - @pz[i - 1]
        total_len += Math.sqrt(dx * dx + dy * dy + dz * dz)
        i += 1
      end

      @min_x = mnx - ROPE_RADIUS
      @max_x = mxx + ROPE_RADIUS
      @min_y = mny - ROPE_RADIUS
      @max_y = mxy + ROPE_RADIUS
      @min_z = mnz - ROPE_RADIUS
      @max_z = mxz + ROPE_RADIUS

      rest_total = @rest_seg_len * SEGMENTS_COUNT.to_f
      @tension = rest_total > 0.001 ? (total_len / rest_total) : 1.0
    end
  end
end
