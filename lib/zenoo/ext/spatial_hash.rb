# frozen_string_literal: true

require_relative '../collision'
require_relative '../sprite'

module Zenoo
  # ====================================================================
  # 2D グリッド空間ハッシュ（Spatial Hash）衝突ブロードフェーズ拡張
  # (`require 'zenoo/ext/spatial_hash'`)
  #
  # 大量オブジェクトの近傍ペア列挙および総当たり判定を 2D 格子セル分割で O(N) 処理します。
  # `penetration_spatial` を使用する場合は `require 'zenoo/ext/penetration'` も併せて読み込んでください。
  # ====================================================================
  module Collision
    # @api private
    class SpatialWorkspace
      STRIDE = 4000
      HALF_STRIDE = 2000
      OFFSETS = [1, 4001, 4000, 3999].freeze

      def initialize
        @cell_size = 64.0
        @inv_cell = 1.0 / 64.0
        @grid = {}
        @cell_pool = []
        @active_codes = []
        @multi_set = {}
        @seen_pairs = {}
        @hash_pool = []
      end

      def prepare(cell_size)
        clear if @active_codes.length > 0
        cs = (cell_size || 64.0).to_f
        cs = 8.0 if cs < 8.0
        @cell_size = cs
        @inv_cell = 1.0 / cs
      end

      def clear
        codes = @active_codes
        grid = @grid
        pool = @cell_pool
        i = 0
        len = codes.length
        while i < len
          arr = grid[codes[i]]
          if arr
            arr.clear
            pool.push(arr)
          end
          i += 1
        end
        grid.clear
        codes.clear
        @multi_set.clear
        unless @seen_pairs.empty?
          hash_pool = @hash_pool
          @seen_pairs.each_value do |sub|
            sub.clear
            hash_pool.push(sub)
          end
          @seen_pairs.clear
        end
      end

      def build(group)
        items = group.is_a?(Array) ? group : [group]
        n = items.length
        inv = @inv_cell
        cs = @cell_size
        half_cs = cs * 0.5
        grid = @grid
        pool = @cell_pool
        codes = @active_codes
        multi_set = @multi_set
        i = 0
        while i < n
          item = items[i]
          i += 1
          next unless item
          next if item.vanished?

          if item.is_a?(Sprite)
            c = item.collider
            ch = item.children
            if c && (ch.nil? || ch.empty?)
              x = c.center_x
              y = c.center_y
              r = c.bounding_radius
            else
              sp_bounds = [1.0e30, 1.0e30, -1.0e30, -1.0e30, false]
              __expand_sprite_xy_bounds(item, sp_bounds)
              next unless sp_bounds[4]
              x = (sp_bounds[0] + sp_bounds[2]) * 0.5
              y = (sp_bounds[1] + sp_bounds[3]) * 0.5
              hx = (sp_bounds[2] - sp_bounds[0]) * 0.5
              hy = (sp_bounds[3] - sp_bounds[1]) * 0.5
              r = Math.hypot(hx, hy)
            end
          else
            c = item.collider
            next unless c
            x = c.center_x
            y = c.center_y
            r = c.bounding_radius
          end

          cx = (x * inv).floor + HALF_STRIDE
          cy = (y * inv).floor + HALF_STRIDE
          code = cy * STRIDE + cx

          arr = grid[code]
          unless arr
            arr = pool.pop || []
            grid[code] = arr
            codes.push(code)
          end
          arr.push(item)

          if r > half_cs
            multi_set[item] = true
            min_gx = ((x - r) * inv).floor + HALF_STRIDE
            max_gx = ((x + r) * inv).floor + HALF_STRIDE
            min_gy = ((y - r) * inv).floor + HALF_STRIDE
            max_gy = ((y + r) * inv).floor + HALF_STRIDE

            gy = min_gy
            while gy <= max_gy
              gx = min_gx
              while gx <= max_gx
                if gx != cx || gy != cy
                  c_code = gy * STRIDE + gx
                  c_arr = grid[c_code]
                  unless c_arr
                    c_arr = pool.pop || []
                    grid[c_code] = c_arr
                    codes.push(c_code)
                  end
                  c_arr.push(item)
                end
                gx += 1
              end
              gy += 1
            end
          end
        end
      end

      def __pair_seen?(e1, e2)
        id1 = e1.object_id
        id2 = e2.object_id
        if id1 > id2
          tmp = id1
          id1 = id2
          id2 = tmp
        end
        sub = @seen_pairs[id1]
        unless sub
          sub = @hash_pool.pop || {}
          @seen_pairs[id1] = sub
        end
        return true if sub[id2]
        sub[id2] = true
        false
      end

      def each_pair
        return unless block_given?
        codes_len = @active_codes.length
        c_idx = 0
        offsets = OFFSETS
        multi_set = @multi_set
        has_multi = !multi_set.empty?

        while c_idx < codes_len
          code = @active_codes[c_idx]
          c_idx += 1
          cell_items = @grid[code]
          next unless cell_items
          c_len = cell_items.length
          next if c_len == 0

          i = 0
          while i < c_len
            e1 = cell_items[i]
            i += 1
            if !e1.vanished?
              j = i
              while j < c_len
                e2 = cell_items[j]
                j += 1
                next if e1.equal?(e2)
                if !e2.vanished?
                  if has_multi && (multi_set.key?(e1) || multi_set.key?(e2))
                    next if __pair_seen?(e1, e2)
                  end
                  yield(e1, e2)
                  break if e1.vanished?
                end
              end
            end
          end

          k = 0
          while k < 4
            off = offsets[k]
            k += 1
            neighbor = @grid[code + off]
            next unless neighbor
            n_len = neighbor.length
            next if n_len == 0
            i = 0
            while i < c_len
              e1 = cell_items[i]
              i += 1
              if !e1.vanished?
                j = 0
                while j < n_len
                  e2 = neighbor[j]
                  j += 1
                  next if e1.equal?(e2)
                  if !e2.vanished?
                    if has_multi && (multi_set.key?(e1) || multi_set.key?(e2))
                      next if __pair_seen?(e1, e2)
                    end
                    yield(e1, e2)
                    break if e1.vanished?
                  end
                end
              end
            end
          end
        end
      end

      def __expand_sprite_xy_bounds(sprite, bounds)
        if (c = sprite.collider)
          c.update_cache if c.dirty?
          cr = c.bounding_radius
          cx = c.center_x
          cy = c.center_y
          bounds[0] = cx - cr if (cx - cr) < bounds[0]
          bounds[1] = cy - cr if (cy - cr) < bounds[1]
          bounds[2] = cx + cr if (cx + cr) > bounds[2]
          bounds[3] = cy + cr if (cy + cr) > bounds[3]
          bounds[4] = true
        end
        if (ch = sprite.children) && !ch.empty?
          i = 0
          len = ch.length
          while i < len
            child = ch[i]
            __expand_sprite_xy_bounds(child, bounds) if child && !child.vanished?
            i += 1
          end
        end
      end

      def each_collision
        hits = block_given? ? nil : []
        each_pair do |e1, e2|
          if Collision.__check_pair(e1, e2)
            if block_given?
              yield(e1, e2)
            else
              hits.push([e1, e2])
            end
          end
        end
        hits
      end

      def each_penetration
        hits = block_given? ? nil : []
        each_pair do |e1, e2|
          hit = e1.penetration(e2)
          if hit
            if block_given?
              yield(e1, e2, hit)
            else
              hits.push([e1, e2, hit])
            end
          end
        end
        hits
      end
    end

    @spatial_workspace = SpatialWorkspace.new

    # 空間ハッシュによる近傍ペア列挙 (ブロードフェーズ)
    #
    # - `group` (`Array<Sprite, Collision::Shape>`): 判定対象オブジェクトの配列（独自オブジェクトは `vanished?`, `collider` が必要）
    # - `cell_size` (`Float`): 空間ハッシュのグリッドセル幅（ピクセル）
    # - ブロック引数 (`a, b`): 近傍候補ペアごとに呼ばれる
    def self.each_pair_spatial(group, cell_size: 64.0, &block)
      ws = @spatial_workspace
      ws.prepare(cell_size)
      ws.build(group)
      res = ws.each_pair(&block)
      ws.clear
      res
    end

    # 空間ハッシュによる一括衝突判定 (ナローフェーズ幾何チェック込み)
    #
    # - `group` (`Array<Sprite, Collision::Shape>`): 判定対象オブジェクトの配列（独自オブジェクトは `vanished?`, `collider`, `collide?` が必要）
    # - `cell_size` (`Float`): 空間ハッシュのグリッドセル幅（ピクセル）
    # - ブロック引数 (`a, b`): 衝突ペアごとに呼ばれる（指定時は `nil` を返す）
    # - 戻り値: `Array<Array>` | `nil`（ブロック省略時は `[[a, b], ...]`）
    def self.check_spatial(group, cell_size: 64.0, &block)
      ws = @spatial_workspace
      ws.prepare(cell_size)
      ws.build(group)
      res = ws.each_collision(&block)
      ws.clear
      res
    end

    # 空間ハッシュによる一括めり込み量 (MTV) 判定
    # ※ `require 'zenoo/ext/penetration'` の読み込みが必要です。
    #
    # - `group` (`Array<Sprite, Collision::Shape>`): 判定対象オブジェクトの配列（独自オブジェクトは `vanished?`, `collider`, `penetration` が必要）
    # - `cell_size` (`Float`): 空間ハッシュのグリッドセル幅（ピクセル）
    # - ブロック引数 (`a, b, hit`): 衝突ペアと `Hit` ごとに呼ばれる（指定時は `nil` を返す）
    # - 戻り値: `Array<Array>` | `nil`（ブロック省略時は `[[a, b, hit], ...]`）
    def self.penetration_spatial(group, cell_size: 64.0, &block)
      ws = @spatial_workspace
      ws.prepare(cell_size)
      ws.build(group)
      res = ws.each_penetration(&block)
      ws.clear
      res
    end
  end

  class Sprite
    # 空間ハッシュによる近傍ペア列挙 (ブロードフェーズ / 大量オブジェクト総当たり用)
    #
    # - `sprites` (`Array<Sprite, Collision::Shape>`): 対象スプライトまたは図形配列
    # - `cell_size:` (`Float`): 空間ハッシュの格子サイズ（px、デフォルト: 64.0）
    # - `&block`: 近傍候補ペアごとに `|a, b|` で呼ばれるブロック
    def self.each_pair_spatial(sprites, cell_size: 64.0, &block)
      Collision.each_pair_spatial(sprites, cell_size: cell_size, &block)
    end

    # 空間ハッシュによる一括衝突判定
    #
    # - `sprites` (`Array<Sprite, Collision::Shape>`): 対象スプライトまたは図形配列
    # - `cell_size:` (`Float`): 空間ハッシュの格子サイズ（px、デフォルト: 64.0）
    # - `&block`: 衝突ペアごとに `|a, b|` で呼ばれるブロック
    def self.check_spatial(sprites, cell_size: 64.0, &block)
      Collision.check_spatial(sprites, cell_size: cell_size, &block)
    end

    # 空間ハッシュによる一括めり込み量 (MTV) 判定
    # ※ `require 'zenoo/ext/penetration'` の読み込みが必要です。
    #
    # - `sprites` (`Array<Sprite, Collision::Shape>`): 対象スプライトまたは図形配列
    # - `cell_size:` (`Float`): 空間ハッシュの格子サイズ（px、デフォルト: 64.0）
    # - `&block`: 衝突ごとに `|a, b, hit|` で呼ばれるブロック
    def self.penetration_spatial(sprites, cell_size: 64.0, &block)
      Collision.penetration_spatial(sprites, cell_size: cell_size, &block)
    end
  end
end
