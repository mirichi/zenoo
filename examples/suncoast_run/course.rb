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
    def target_lane; @target_lane; end
    def target_lane=(v); @target_lane = v; end
    def lane_change_cd; @lane_change_cd; end
    def lane_change_cd=(v); @lane_change_cd = v; end
    def bump_cd; @bump_cd; end
    def bump_cd=(v); @bump_cd = v; end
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
      @target_lane = lane_offset.to_f
      @x = lane_offset.to_f
      @speed = speed.to_f
      @variant = variant
      @fork_side = fork_side.to_f
      @near_miss_cd = 0.0
      @lane_change_cd = 1.5
      @bump_cd = 0.0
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

    # 指定ステージ用トラフィック車群をプレイヤー前方 28..185 セグメントに均等配置
    def spawn_traffic_for_stage(stage_id)
      st = STAGES[stage_id]
      count = st[:traffic_count]
      rng = Random.new(104729 + stage_id * 7919)
      cars = []
      lanes = [-0.68, -0.24, 0.24, 0.68]
      span = 155.0
      step = span / count.to_f
      prev_lane_idx = -1
      i = 0
      while i < count
        z_seg = 28.0 + i * step + rng.rand * (step * 0.55)
        z = z_seg * SEG_LEN
        lane_idx = rng.rand(4)
        lane_idx = (lane_idx + 1) % 4 if lane_idx == prev_lane_idx
        prev_lane_idx = lane_idx
        lane = lanes[lane_idx]
        spd = 5200.0 + rng.rand * 3600.0 + stage_id * 180.0
        variant = rng.rand(4)
        side = (lane < 0.0) ? -1.0 : 1.0
        car = TrafficCar.new(stage_id, z, lane, spd, variant, side)
        car.lane_change_cd = 2.0 + rng.rand * 4.0
        cars << car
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

      # ステージごとのカーブ・起伏プロファイルを設定 (2100 セグメント)
      # 先頭 0..35 および分岐区間 FORK_START_SEG..STAGE_SEGS-1 は勾配 0・スムーズ曲線で遷移を完全連続化
      case stage_id
      when 0 # STAGE 1: COCONUT BEACH (緩やかな海岸高速 + 複合カーブ + 長い登り/下り)
        add_road(segs, 0,     70,  0.0, 0.0)
        # 緩やかなロング右スイーパー
        add_road(segs, 70,   200,  1.4, 0.0)
        add_road(segs, 270,   90,  0.0, 0.0)
        # だんだんきつくなる左複合カーブ
        add_compound_curve(segs, 360, 230, -1.0, -2.1, -3.5)
        add_road(segs, 590,   80,  0.0, 0.0)
        # 緩やかに開く右コーナー
        add_compound_curve(segs, 670, 210,  3.2,  1.9,  0.9)
        # 2段複合左コーナー
        add_compound_curve(segs, 880, 220, -2.4, -1.0, -3.4)
        add_road(segs, 1100,  90,  0.0, 0.0)
        # 緩やかなS字リズム
        add_road(segs, 1190, 170,  1.6, 0.0)
        add_road(segs, 1360, 160, -1.8, 0.0)
        # フィニッシュ前の引き締まる右複合コーナー
        add_compound_curve(segs, 1520, 220,  1.2,  2.5,  3.6)
        add_road(segs, 1740,  80,  0.0, 0.0)
        # 雄大な丘越え (長い登り → 頂上 → 長い下り)
        add_elevation(segs, 120,  290,  8200.0)
        add_elevation(segs, 490,  280, -8200.0)
        add_elevation(segs, 900,  300,  9200.0)
        add_elevation(segs, 1280, 310, -9200.0)
        add_fork(segs, FORK_START_SEG, STAGE_SEGS - FORK_START_SEG)
        populate_stage_props(segs, stage_id, :palm_l, :palm_r, :parasol)
      when 1 # STAGE 2-L: ALPINE PASS (EASY・雄大な峠の長い登り下りと流れる高速スイーパー)
        add_road(segs, 0,     65,  0.0, 0.0)
        add_road(segs, 65,   220, -1.5, 0.0)
        add_compound_curve(segs, 285, 240,  1.1,  2.3,  3.4)
        add_road(segs, 525,  100,  0.0, 0.0)
        add_road(segs, 625,  210, -1.7, 0.0)
        add_compound_curve(segs, 835, 250,  3.0,  1.3,  3.6)
        add_road(segs, 1085,  85,  0.0, 0.0)
        add_compound_curve(segs, 1170, 230, -1.2, -2.5, -3.7)
        add_road(segs, 1400, 190,  1.4, 0.0)
        add_compound_curve(segs, 1590, 160, -2.8, -1.7, -0.9)
        add_road(segs, 1750,  70,  0.0, 0.0)
        # 峠らしい超大スケールのロングクライム & ロングダウンヒル
        add_elevation(segs, 80,   350,  11200.0)
        add_elevation(segs, 520,  330, -11200.0)
        add_elevation(segs, 1020, 320,   9800.0)
        add_elevation(segs, 1420, 320,  -9800.0)
        add_fork(segs, FORK_START_SEG, STAGE_SEGS - FORK_START_SEG)
        populate_stage_props(segs, stage_id, :pine, :cottage, :pine)
      when 2 # STAGE 2-R: SUNSET BAY (HARD・湾岸の緩急複合カーブとダイナミックな起伏)
        add_road(segs, 0,     65,  0.0, 0.0)
        add_compound_curve(segs, 65,  230,  1.3,  2.9,  4.4)
        add_road(segs, 295,  150, -1.6, 0.0)
        add_compound_curve(segs, 445, 240, -1.2, -2.8, -4.6)
        add_road(segs, 685,   80,  0.0, 0.0)
        # 2段複合右コーナー → 開く左コーナー
        add_compound_curve(segs, 765, 240,  3.8,  1.5,  4.8)
        add_compound_curve(segs, 1005, 190, -4.0, -2.4, -1.0)
        add_road(segs, 1195,  90,  0.0, 0.0)
        add_road(segs, 1285, 180,  1.9, 0.0)
        add_compound_curve(segs, 1465, 230, -1.4, -3.2, -4.5)
        add_compound_curve(segs, 1695, 125,  2.6,  1.6,  0.8)
        # 夕陽へ登って海沿いへ駆け下りる長い起伏
        add_elevation(segs, 100,  290,   9200.0)
        add_elevation(segs, 470,  310,  -9200.0)
        add_elevation(segs, 940,  300,  10200.0)
        add_elevation(segs, 1340, 340, -10200.0)
        add_fork(segs, FORK_START_SEG, STAGE_SEGS - FORK_START_SEG)
        populate_stage_props(segs, stage_id, :palm_l, :palm_r, :parasol)
      when 3 # GOAL A: OLD MILL VALLEY (EASY・黄金の牧草地・伸びやかな高速ロングコーナー)
        add_road(segs, 0,     70,  0.0, 0.0)
        add_road(segs, 70,   230, -1.3, 0.0)
        add_compound_curve(segs, 300, 220,  1.0,  2.1,  3.2)
        add_road(segs, 520,  110,  0.0, 0.0)
        add_road(segs, 630,  220,  1.5, 0.0)
        add_compound_curve(segs, 850, 240, -2.8, -1.2, -3.5)
        add_road(segs, 1090, 100,  0.0, 0.0)
        add_compound_curve(segs, 1190, 240,  1.1,  2.3,  3.5)
        add_road(segs, 1430, 210, -1.4, 0.0)
        add_compound_curve(segs, 1640, 220,  2.9,  1.8,  0.8)
        add_road(segs, 1860, 240,  0.0, 0.0)
        add_elevation(segs, 140,  310,  8600.0)
        add_elevation(segs, 560,  320, -8600.0)
        add_elevation(segs, 1050, 300,  9400.0)
        add_elevation(segs, 1480, 340, -9400.0)
        populate_stage_props(segs, stage_id, :windmill, :cottage, :pine)
      when 4 # GOAL B: RED ROCK CANYON (NORMAL・赤土渓谷・大スケールの登り下りと複合コーナー)
        add_road(segs, 0,     65,  0.0, 0.0)
        add_compound_curve(segs, 65,  240,  1.2,  2.7,  4.2)
        add_road(segs, 305,  140, -1.5, 0.0)
        add_compound_curve(segs, 445, 250, -3.6, -1.4, -4.4)
        add_road(segs, 695,   95,  0.0, 0.0)
        add_road(segs, 790,  190,  1.8, 0.0)
        add_compound_curve(segs, 980, 240, -1.4, -3.0, -4.6)
        add_compound_curve(segs, 1220, 210,  4.0,  2.2,  1.0)
        add_road(segs, 1430,  90,  0.0, 0.0)
        add_compound_curve(segs, 1520, 230, -1.3, -2.9, -4.2)
        add_road(segs, 1750, 140,  1.4, 0.0)
        add_road(segs, 1890, 210,  0.0, 0.0)
        # 渓谷らしい +12000 級のダイナミックな登り & 下り
        add_elevation(segs, 90,   320,  11800.0)
        add_elevation(segs, 490,  340, -11800.0)
        add_elevation(segs, 980,  330,  12200.0)
        add_elevation(segs, 1420, 360, -12200.0)
        populate_stage_props(segs, stage_id, :cactus, :red_rock, :cactus)
      else   # GOAL C: HARBOR TWILIGHT (HARD・薄暮の港湾・緩急複合とフィナーレ大ダウンヒル)
        add_road(segs, 0,     65,  0.0, 0.0)
        add_road(segs, 65,   170,  1.7, 0.0)
        add_compound_curve(segs, 235, 240,  1.4,  3.2,  5.0)
        add_compound_curve(segs, 475, 210, -4.6, -2.6, -1.1)
        add_road(segs, 685,   80,  0.0, 0.0)
        add_compound_curve(segs, 765, 250, -1.5, -3.4, -5.3)
        add_road(segs, 1015, 160,  1.8, 0.0)
        add_compound_curve(segs, 1175, 240,  4.2,  1.6,  5.2)
        add_compound_curve(segs, 1415, 230, -1.6, -3.3, -4.8)
        add_compound_curve(segs, 1645, 200,  3.4,  1.9,  0.9)
        add_road(segs, 1845, 255,  0.0, 0.0)
        # 前半のロングクライム → 中盤のアップダウン → 終盤に港へ一気に下る 340 セグメント大ダウンヒル
        add_elevation(segs, 100,  300,   9800.0)
        add_elevation(segs, 490,  290,  -9800.0)
        add_elevation(segs, 900,  320,  11500.0)
        add_elevation(segs, 1460, 340, -11500.0)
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

    # 複合カーブビルダー (緩→急 / 急→緩 / ダブルエイペックス)
    def add_compound_curve(segs, start_idx, len, c_start, c_mid, c_end)
      n1 = (len * 0.18).to_i
      n2 = (len * 0.32).to_i
      n3 = (len * 0.32).to_i
      n1 = 1 if n1 < 1
      n2 = 1 if n2 < 1
      n3 = 1 if n3 < 1
      n4 = len - n1 - n2 - n3
      n4 = 1 if n4 < 1

      i = 0
      while i < len
        idx = start_idx + i
        break if idx >= STAGE_SEGS

        if i < n1
          t = i.to_f / n1.to_f
          ease = t * t * (3.0 - 2.0 * t)
          segs[idx].curve = c_start * ease
        elsif i < n1 + n2
          t = (i - n1).to_f / n2.to_f
          ease = t * t * (3.0 - 2.0 * t)
          segs[idx].curve = c_start + (c_mid - c_start) * ease
        elsif i < n1 + n2 + n3
          t = (i - n1 - n2).to_f / n3.to_f
          ease = t * t * (3.0 - 2.0 * t)
          segs[idx].curve = c_mid + (c_end - c_mid) * ease
        else
          t = (i - n1 - n2 - n3).to_f / n4.to_f
          ease = 1.0 - (t * t * (3.0 - 2.0 * t))
          segs[idx].curve = c_end * ease
        end
        i += 1
      end
    end

    # 長い登り・下りをカーブと独立に重ねる標高ビルダー (ベル型曲線で始点・頂点・終点が滑らか)
    def add_elevation(segs, start_idx, len, total_dy)
      return if len <= 0

      sum_w = 0.0
      i = 0
      while i < len
        idx = start_idx + i
        break if idx >= STAGE_SEGS

        t = (i + 0.5).to_f / len.to_f
        sum_w += Math.sin(Math::PI * t)
        i += 1
      end
      return if sum_w <= 0.0001

      scale = total_dy.to_f / sum_w
      i = 0
      while i < len
        idx = start_idx + i
        break if idx >= STAGE_SEGS

        t = (i + 0.5).to_f / len.to_f
        segs[idx].y += Math.sin(Math::PI * t) * scale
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
        segs[FORK_START_SEG - 80].props << RoadProp.new(
          :fork_sign, -1.78, 1.2, collidable: false, fork_stage_id: stage_id
        )
        segs[FORK_START_SEG + 120].props << RoadProp.new(
          :fork_sign, 0.0, 1.2, collidable: true, fork_stage_id: stage_id
        )
        # 左右分岐先にそれぞれチェックポイントゲートを配置
        sp = segs[CHECKPOINT_SEG].split
        segs[CHECKPOINT_SEG].props << RoadProp.new(:gate, -sp, 1.0, collidable: false, gate_kind: :checkpoint)
        segs[CHECKPOINT_SEG].props << RoadProp.new(:gate,  sp, 1.0, collidable: false, gate_kind: :checkpoint)
      else
        segs[CHECKPOINT_SEG].props << RoadProp.new(:gate, 0.0, 1.0, collidable: false, gate_kind: :goal)
      end

      # カーブ外側の警告看板を自動配置 (複合カーブのきつい区間にも対応)
      i = 18
      while i < STAGE_SEGS - 20
        c = segs[i].curve
        sp = segs[i].split
        if sp < 0.05 && c.abs >= 2.6 && (i % 10) == 0
          if c > 0.0
            segs[i].props << RoadProp.new(:sign_right, -1.32, 0.94, collidable: true)
          else
            segs[i].props << RoadProp.new(:sign_left, 1.32, 0.94, collidable: true)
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
