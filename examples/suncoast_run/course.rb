# frozen_string_literal: true

module SuncoastRun
  # 沿道配置オブジェクト
  class RoadProp
    def kind; @kind; end
    def offset; @offset; end
    def scale; @scale; end
    def collidable; @collidable; end
    def gate_kind; @gate_kind; end
    def fork_stage_id; @fork_stage_id; end

    def initialize(kind, offset, scale = 1.0, collidable: true, gate_kind: nil, fork_stage_id: nil)
      @kind = kind
      @offset = offset.to_f
      @scale = scale.to_f
      @collidable = collidable
      @gate_kind = gate_kind
      @fork_stage_id = fork_stage_id
    end
  end

  # 1本の道路セグメント (長さ SEG_LEN)
  class RoadSegment
    def index; @index; end
    def z; @z; end
    def y; @y; end
    def y=(v); @y = v; end
    def curve; @curve; end
    def curve=(v); @curve = v; end
    def split; @split; end
    def split=(v); @split = v; end
    def props; @props; end

    def initialize(index, y = 0.0, curve = 0.0, split = 0.0)
      @index = index
      @z = index * SEG_LEN
      @y = y.to_f
      @curve = curve.to_f
      @split = split.to_f
      @props = []
    end
  end

  # トラフィック一般車
  class TrafficCar
    def stage_id; @stage_id; end
    def z; @z; end
    def z=(v); @z = v; end
    def x; @x; end
    def x=(v); @x = v; end
    def lane_offset; @lane_offset; end
    def lane_offset=(v); @lane_offset = v; end
    def fork_side; @fork_side; end
    def fork_side=(v); @fork_side = v; end
    def speed; @speed; end
    def speed=(v); @speed = v; end
    def variant; @variant; end
    def near_miss_cd; @near_miss_cd; end
    def near_miss_cd=(v); @near_miss_cd = v; end

    def initialize(stage_id, z, lane_offset, speed, variant, fork_side)
      @stage_id = stage_id
      @z = z.to_f
      @lane_offset = lane_offset.to_f
      @x = lane_offset.to_f
      @speed = speed.to_f
      @variant = variant
      @fork_side = fork_side.to_f
      @near_miss_cd = 0.0
    end
  end

  # 全6ステージのコースデータ・地形・プロップ・トラフィック管理
  class CourseData
    def stages_segments; @stages_segments; end

    def initialize
      @stages_segments = []
      i = 0
      while i < STAGES.length
        @stages_segments << build_stage_segments(i)
        i += 1
      end
      @extension_seg = RoadSegment.new(0, 0.0, 0.0, 0.0)
    end

    def stage_length_z
      STAGE_SEGS * SEG_LEN
    end

    # 指定ステージのセグメント参照 (範囲外は次ステージ先頭または延長線をシームレスに返す)
    def get_segment(stage_id, seg_idx, chosen_side)
      segs = @stages_segments[stage_id]
      if seg_idx < 0
        return segs[0]
      end
      if seg_idx < STAGE_SEGS
        return segs[seg_idx]
      end

      st = STAGES[stage_id]
      next_id = (chosen_side < 0.0) ? st[:left_next] : st[:right_next]
      if next_id
        rem = seg_idx - STAGE_SEGS
        rem = STAGE_SEGS - 1 if rem >= STAGE_SEGS
        return @stages_segments[next_id][rem]
      end

      # ゴール後のウィニングラン直線延長
      @extension_seg.y = segs[STAGE_SEGS - 1].y
      @extension_seg.curve = 0.0
      @extension_seg.split = 0.0
      @extension_seg
    end

    # 指定ステージ用トラフィック車群を生成
    def spawn_traffic_for_stage(stage_id)
      rng = Random.new(104729 + stage_id * 7919)
      cars = []
      count = 16
      lanes = [-0.66, -0.24, 0.24, 0.66]
      i = 0
      while i < count
        z = (36.0 + i * 22.0 + rng.rand * 10.0) * SEG_LEN
        z = [z, (STAGE_SEGS - 14) * SEG_LEN].min
        lane = lanes[rng.rand(4)]
        spd = 5200.0 + rng.rand * 3600.0
        variant = rng.rand(4)
        side = (lane < 0.0) ? -1.0 : 1.0
        cars << TrafficCar.new(stage_id, z, lane, spd, variant, side)
        i += 1
      end
      cars
    end

    private

    def build_stage_segments(stage_id)
      segs = Array.new(STAGE_SEGS)
      i = 0
      while i < STAGE_SEGS
        segs[i] = RoadSegment.new(i)
        i += 1
      end

      # ステージごとのカーブ・起伏プロファイルを設定
      case stage_id
      when 0 # STAGE 1: COCONUT BEACH (爽快な海岸高速)
        add_road(segs, 0,   42,  0.0,  0.0)
        add_road(segs, 42,  46,  2.4,  280.0)
        add_road(segs, 88,  34, -2.0, -240.0)
        add_road(segs, 122, 26,  0.0,  420.0)
        add_road(segs, 148, 48,  3.2, -380.0)
        add_road(segs, 196, 36, -2.8,  260.0)
        add_road(segs, 232, 34,  1.6, -200.0)
        add_road(segs, 266, 39, -1.2,  140.0)
        add_fork(segs, FORK_START_SEG, STAGE_SEGS - FORK_START_SEG)
        populate_stage_props(segs, stage_id, :palm_l, :palm_r, :parasol)
      when 1 # STAGE 2-L: ALPINE PASS (高原・アップダウンとワインディング)
        add_road(segs, 0,   28,  0.0,  360.0)
        add_road(segs, 28,  44, -3.8,  820.0)
        add_road(segs, 72,  36,  3.5, -760.0)
        add_road(segs, 108, 32, -2.2,  520.0)
        add_road(segs, 140, 48,  4.1, -640.0)
        add_road(segs, 188, 36, -3.4,  380.0)
        add_road(segs, 224, 40,  2.5, -420.0)
        add_road(segs, 264, 41, -1.6,  180.0)
        add_fork(segs, FORK_START_SEG, STAGE_SEGS - FORK_START_SEG)
        populate_stage_props(segs, stage_id, :pine, :cottage, :pine)
      when 2 # STAGE 2-R: SUNSET BAY (黄金夕暮れの湾岸ロングコーナー)
        add_road(segs, 0,   34,  0.0,  180.0)
        add_road(segs, 34,  62,  3.1,  320.0)
        add_road(segs, 96,  30,  0.0, -360.0)
        add_road(segs, 126, 56, -3.5,  260.0)
        add_road(segs, 182, 38,  2.6,  420.0)
        add_road(segs, 220, 46, -2.8, -480.0)
        add_road(segs, 266, 39,  1.4,  120.0)
        add_fork(segs, FORK_START_SEG, STAGE_SEGS - FORK_START_SEG)
        populate_stage_props(segs, stage_id, :palm_l, :palm_r, :parasol)
      when 3 # GOAL A: OLD MILL VALLEY (牧草地・風車と高速スイーパー)
        add_road(segs, 0,   32,  0.0,  240.0)
        add_road(segs, 32,  56, -2.9,  460.0)
        add_road(segs, 88,  48,  3.2, -520.0)
        add_road(segs, 136, 34, -2.0,  340.0)
        add_road(segs, 170, 56,  3.8, -320.0)
        add_road(segs, 226, 48, -3.1,  480.0)
        add_road(segs, 274, 62,  2.2, -380.0)
        add_road(segs, 336, 84,  0.0,  0.0)
        populate_stage_props(segs, stage_id, :windmill, :cottage, :pine)
      when 4 # GOAL B: RED ROCK CANYON (赤土渓谷・豪快な丘越えS字)
        add_road(segs, 0,   28,  0.0,  480.0)
        add_road(segs, 28,  44,  4.2, -720.0)
        add_road(segs, 72,  42, -4.4,  880.0)
        add_road(segs, 114, 34,  2.8, -680.0)
        add_road(segs, 148, 52, -3.9,  560.0)
        add_road(segs, 200, 48,  4.0, -640.0)
        add_road(segs, 248, 54, -2.6,  340.0)
        add_road(segs, 302, 118, 0.0, -180.0)
        populate_stage_props(segs, stage_id, :cactus, :red_rock, :cactus)
      else   # GOAL C: HARBOR TWILIGHT (薄暮の港・高速コーナー＆灯台ストレート)
        add_road(segs, 0,   32,  0.0,  200.0)
        add_road(segs, 32,  54,  3.6, -340.0)
        add_road(segs, 86,  48, -3.8,  420.0)
        add_road(segs, 134, 44,  3.2, -380.0)
        add_road(segs, 178, 52, -3.5,  320.0)
        add_road(segs, 230, 56,  2.8, -280.0)
        add_road(segs, 286, 54, -2.2,  160.0)
        add_road(segs, 340, 80,  0.0,  0.0)
        populate_stage_props(segs, stage_id, :lighthouse, :palm_r, :post)
      end

      # 標高の累積積分
      cur_y = 0.0
      i = 0
      while i < STAGE_SEGS
        cur_y += segs[i].y
        segs[i].y = cur_y
        i += 1
      end

      segs
    end

    # 滑らかな進入/保持/脱出でカーブと高低差を書き込む
    def add_road(segs, start_idx, len, curve, hill_total_y)
      enter_n = (len * 0.25).to_i
      hold_n  = (len * 0.50).to_i
      leave_n = len - enter_n - hold_n
      enter_n = 1 if enter_n < 1
      leave_n = 1 if leave_n < 1

      # 起伏を1セグメントあたりの dy へ滑らかに分配
      dy_avg = hill_total_y.to_f / len.to_f

      i = 0
      while i < len
        idx = start_idx + i
        break if idx >= STAGE_SEGS

        if i < enter_n
          t = i.to_f / enter_n.to_f
          ease = t * t * (3.0 - 2.0 * t)
          segs[idx].curve = curve * ease
          segs[idx].y = dy_avg * ease
        elsif i < enter_n + hold_n
          segs[idx].curve = curve
          segs[idx].y = dy_avg * 1.25
        else
          t = (i - enter_n - hold_n).to_f / leave_n.to_f
          ease = 1.0 - (t * t * (3.0 - 2.0 * t))
          segs[idx].curve = curve * ease
          segs[idx].y = dy_avg * ease
        end
        i += 1
      end
    end

    # ステージ後半の Y 字分岐を生成 (split が 0.0 -> 1.56 へ滑らかに開く)
    def add_fork(segs, start_idx, len)
      i = 0
      while i < len
        idx = start_idx + i
        break if idx >= STAGE_SEGS

        t = i.to_f / [len - 18, 1].max.to_f
        t = 1.0 if t > 1.0
        ease = t * t * (3.0 - 2.0 * t)
        segs[idx].split = ease * FORK_SPLIT_END
        segs[idx].curve *= (1.0 - ease * 0.85)
        i += 1
      end
    end

    # 沿道プロップ・警告看板・分岐看板・横断ゲートを配置
    def populate_stage_props(segs, stage_id, left_kind, right_kind, accent_kind)
      st = STAGES[stage_id]
      has_fork = !st[:left_next].nil?
      is_coast = st[:coast_mode] > 0.5

      # スタートゲート / チェックポイント / ゴールゲート
      if stage_id == 0
        segs[12].props << RoadProp.new(:gate, 0.0, 1.0, collidable: false, gate_kind: :start)
      end

      if has_fork
        # 分岐案内看板 (分岐手前の路肩 + 分岐中央島が開いた位置のど真ん中)
        segs[FORK_START_SEG - 26].props << RoadProp.new(
          :fork_sign, -1.75, 1.15, collidable: false, fork_stage_id: stage_id
        )
        segs[FORK_START_SEG + 72].props << RoadProp.new(
          :fork_sign, 0.0, 1.15, collidable: true, fork_stage_id: stage_id
        )
        # 左右分岐先にそれぞれチェックポイントゲートを配置
        sp = segs[CHECKPOINT_SEG].split
        segs[CHECKPOINT_SEG].props << RoadProp.new(:gate, -sp, 1.0, collidable: false, gate_kind: :checkpoint)
        segs[CHECKPOINT_SEG].props << RoadProp.new(:gate,  sp, 1.0, collidable: false, gate_kind: :checkpoint)
      else
        segs[CHECKPOINT_SEG].props << RoadProp.new(:gate, 0.0, 1.0, collidable: false, gate_kind: :goal)
      end

      # カーブ外側の警告看板を自動配置
      i = 18
      while i < STAGE_SEGS - 20
        c = segs[i].curve
        sp = segs[i].split
        if sp < 0.05 && c.abs >= 2.2 && (i % 9) == 0
          if c > 0.0
            segs[i].props << RoadProp.new(:sign_right, -1.32, 0.92, collidable: true)
          else
            segs[i].props << RoadProp.new(:sign_left, 1.32, 0.92, collidable: true)
          end
        end

        # ガードポスト (一定間隔)
        if (i % 5) == 0 && sp < 0.1
          segs[i].props << RoadProp.new(:post, -1.24, 0.72, collidable: false)
          segs[i].props << RoadProp.new(:post,  1.24, 0.72, collidable: false)
        end

        # ステージ特色の木・建物・岩・パラソル
        if sp > 0.25
          # 分岐区間: 左右外側に木々、中央分離帯にポスト
          if (i % 6) == 0
            segs[i].props << RoadProp.new(left_kind, -sp - 1.55, 1.05, collidable: true)
            segs[i].props << RoadProp.new(right_kind, sp + 1.55, 1.05, collidable: true)
          end
          if sp > 1.28 && (i % 7) == 0
            segs[i].props << RoadProp.new(:post, 0.0, 0.72, collidable: false)
          end
        else
          if (i % 4) == 0
            # 左側
            if (i % 16) == 0 && (left_kind == :windmill || left_kind == :lighthouse)
              segs[i].props << RoadProp.new(left_kind, -2.55, 1.45, collidable: true)
            elsif (i % 12) == 0 && right_kind == :cottage
              segs[i].props << RoadProp.new(:cottage, -2.35, 1.25, collidable: true)
            else
              segs[i].props << RoadProp.new(left_kind, -1.55 - (i % 3) * 0.45, 0.95 + (i % 2) * 0.16, collidable: true)
            end

            # 右側 (海岸ステージは砂浜パラソルや海側ヤシの木)
            if is_coast
              if (i % 12) == 0
                segs[i].props << RoadProp.new(accent_kind, 2.25, 0.92, collidable: false)
              elsif (i % 8) == 0
                segs[i].props << RoadProp.new(right_kind, 1.52, 1.05, collidable: true)
              end
            else
              if (i % 12) == 4 && right_kind != :cottage
                segs[i].props << RoadProp.new(right_kind, 2.15, 1.15, collidable: true)
              else
                segs[i].props << RoadProp.new(accent_kind, 1.58 + (i % 3) * 0.42, 0.95 + ((i + 1) % 2) * 0.16, collidable: true)
              end
            end
          end
        end

        i += 1
      end
    end
  end
end
