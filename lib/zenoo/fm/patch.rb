# frozen_string_literal: true

module Zenoo
  module FM
    # YM2151 (OPM) 1オペレータ分の音色パラメータ
    # 内部値は YM2151 レジスタ値（整数）を正とし、直感パラメータとの相互変換を提供する。
    class OperatorPatch
      DT2_CENTS = [0, 600, 781, 950].freeze
      EG_REF_CLOCK = 3_579_545.0

      def ar; @ar; end
      def ar=(v); @ar = clamp_int(v, 0, 31); end
      def d1r; @d1r; end
      def d1r=(v); @d1r = clamp_int(v, 0, 31); end
      def d2r; @d2r; end
      def d2r=(v); @d2r = clamp_int(v, 0, 31); end
      def rr; @rr; end
      def rr=(v); @rr = clamp_int(v, 0, 15); end
      def d1l; @d1l; end
      def d1l=(v); @d1l = clamp_int(v, 0, 15); end
      def tl; @tl; end
      def tl=(v); @tl = clamp_int(v, 0, 127); end
      def ks; @ks; end
      def ks=(v); @ks = clamp_int(v, 0, 3); end
      def mul; @mul; end
      def mul=(v); @mul = clamp_int(v, 0, 15); end
      def dt1; @dt1; end
      def dt1=(v); @dt1 = clamp_int(v, 0, 7); end
      def dt2; @dt2; end
      def dt2=(v); @dt2 = clamp_int(v, 0, 3); end
      def ams_en; @ams_en; end
      def ams_en=(v); @ams_en = clamp_int(v, 0, 1); end

      def initialize(
        ar: 31, d1r: 0, d2r: 0, rr: 7, d1l: 0, tl: 0,
        ks: 0, mul: 1, dt1: 0, dt2: 0, ams_en: 0
      )
        @ar     = clamp_int(ar, 0, 31)
        @d1r    = clamp_int(d1r, 0, 31)
        @d2r    = clamp_int(d2r, 0, 31)
        @rr     = clamp_int(rr, 0, 15)
        @d1l    = clamp_int(d1l, 0, 15)
        @tl     = clamp_int(tl, 0, 127)
        @ks     = clamp_int(ks, 0, 3)
        @mul    = clamp_int(mul, 0, 15)
        @dt1    = clamp_int(dt1, 0, 7)
        @dt2    = clamp_int(dt2, 0, 3)
        @ams_en = clamp_int(ams_en, 0, 1)
      end

      # 複製を返す
      def clone_patch
        OperatorPatch.new(
          ar: @ar, d1r: @d1r, d2r: @d2r, rr: @rr, d1l: @d1l, tl: @tl,
          ks: @ks, mul: @mul, dt1: @dt1, dt2: @dt2, ams_en: @ams_en
        )
      end

      # Hash へ変換する
      def to_h
        {
          ar: @ar, d1r: @d1r, d2r: @d2r, rr: @rr, d1l: @d1l, tl: @tl,
          ks: @ks, mul: @mul, dt1: @dt1, dt2: @dt2, ams_en: @ams_en
        }
      end

      # --- 直感パラメータ相互変換 ---

      # 出力レベル（0.0..100.0%）: TL=0 が 100%, TL=127 が 0%
      def level_percent
        (127 - @tl) * 100.0 / 127.0
      end

      def level_percent=(pct)
        val = pct.to_f
        val = 0.0 if val < 0.0
        val = 100.0 if val > 100.0
        @tl = clamp_int((127.0 - val * 127.0 / 100.0).round, 0, 127)
      end

      # TL 減衰量（dB、0.0..95.25）
      def tl_db
        @tl * 0.75
      end

      def tl_db=(db)
        val = db.to_f
        val = 0.0 if val < 0.0
        val = 95.25 if val > 95.25
        @tl = clamp_int((val / 0.75).round, 0, 127)
      end

      # サステインレベル（0.0..100.0%）: D1L=0 が 100%, D1L=15 が 0%
      def sustain_percent
        (15 - @d1l) * 100.0 / 15.0
      end

      def sustain_percent=(pct)
        val = pct.to_f
        val = 0.0 if val < 0.0
        val = 100.0 if val > 100.0
        @d1l = clamp_int((15.0 - val * 15.0 / 100.0).round, 0, 15)
      end

      # 周波数倍率（0.5, 1.0..15.0）
      def ratio
        @mul == 0 ? 0.5 : @mul.to_f
      end

      def ratio=(r)
        val = r.to_f
        if val < 0.75
          @mul = 0
        else
          @mul = clamp_int(val.round, 1, 15)
        end
      end

      # DT2 粗デチューン（セント値: 0, 600, 781, 950）
      def detune_cents
        DT2_CENTS[@dt2]
      end

      def detune_cents=(cents)
        target = cents.to_f
        best_idx = 0
        best_diff = (target - DT2_CENTS[0]).abs
        i = 1
        while i < 4
          diff = (target - DT2_CENTS[i]).abs
          if diff < best_diff
            best_diff = diff
            best_idx = i
          end
          i += 1
        end
        @dt2 = best_idx
      end

      # アタック目安時間（秒、基準 A4）
      # AR=0 は発音しないため Float::INFINITY、AR=31 は即時（0.0）
      def attack_sec
        return Float::INFINITY if @ar <= 0
        er = @ar * 2 + 4
        er = 63 if er > 63
        return 0.0 if er >= 62
        attack_seconds_for_er(er)
      end

      def attack_sec=(sec)
        target = sec.to_f
        if target.infinite?
          @ar = 0
          return
        end
        if target <= 0.0005
          @ar = 31
          return
        end
        best_ar = 1
        best_diff = 1e9
        r = 1
        while r <= 31
          er = r * 2 + 4
          er = 63 if er > 63
          s = (er >= 62) ? 0.0 : attack_seconds_for_er(er)
          diff = (s - target).abs
          if diff < best_diff
            best_diff = diff
            best_ar = r
          end
          r += 1
        end
        @ar = best_ar
      end

      # ディケイ1目安時間（秒、基準 A4）
      # D1R=0 は減衰なし（ホールド）のため Float::INFINITY
      def decay1_sec
        return Float::INFINITY if @d1r <= 0
        er = @d1r * 2 + 4
        er = 63 if er > 63
        decay_seconds_for_er(er)
      end

      def decay1_sec=(sec)
        @d1r = seconds_to_decay_rate(sec, 31, false)
      end

      # ディケイ2目安時間（秒、基準 A4）
      # D2R=0 は減衰なし（ホールド）のため Float::INFINITY
      def decay2_sec
        return Float::INFINITY if @d2r <= 0
        er = @d2r * 2 + 4
        er = 63 if er > 63
        decay_seconds_for_er(er)
      end

      def decay2_sec=(sec)
        @d2r = seconds_to_decay_rate(sec, 31, false)
      end

      # リリース目安時間（秒、基準 A4）
      # RR=0 は減衰なし（ホールド）のため Float::INFINITY
      def release_sec
        return Float::INFINITY if @rr <= 0
        er = @rr * 4 + 2 + 4
        er = 63 if er > 63
        decay_seconds_for_er(er)
      end

      def release_sec=(sec)
        @rr = seconds_to_decay_rate(sec, 15, true)
      end

      private

      def clamp_int(v, min_v, max_v)
        iv = v.to_i
        return min_v if iv < min_v
        return max_v if iv > max_v
        iv
      end

      def eg_tick_rate
        EG_REF_CLOCK / 192.0
      end

      def decay_inc_per_tick(er)
        q = er >> 2
        r = er & 3
        (4.0 + r.to_f) * (2.0 ** (q - 13))
      end

      def decay_seconds_for_er(er)
        inc = decay_inc_per_tick(er)
        1024.0 / (inc * eg_tick_rate)
      end

      def attack_seconds_for_er(er)
        k = decay_inc_per_tick(er) * 0.015
        k = 0.99 if k > 0.99
        ticks = Math.log(1.0 / 1024.0) / Math.log(1.0 - k)
        ticks / eg_tick_rate
      end

      def seconds_to_decay_rate(sec, max_rate, is_release)
        target = sec.to_f
        return 0 if target.infinite? || target > 60.0
        best_r = 1
        best_diff = 1e9
        r = 1
        while r <= max_rate
          er = is_release ? (r * 4 + 6) : (r * 2 + 4)
          er = 63 if er > 63
          s = decay_seconds_for_er(er)
          diff = (s - target).abs
          if diff < best_diff
            best_diff = diff
            best_r = r
          end
          r += 1
        end
        best_r
      end
    end

    # YM2151 (OPM) 4オペレータ音色パッチ
    # オペレータ配列は論理順 [M1, C1, M2, C2] (インデックス 0, 1, 2, 3) で保持する。
    class Patch
      # ALG 0..7 ごとのキャリア判定ビットマスク (bit0=M1, bit1=C1, bit2=M2, bit3=C2)
      CARRIER_MASKS = [
        0b1000, # ALG 0: M1 -> C1 -> M2 -> C2
        0b1000, # ALG 1: (M1 + C1) -> M2 -> C2
        0b1000, # ALG 2: M1 + (C1 -> M2) -> C2
        0b1000, # ALG 3: (M1 -> C1) + M2 -> C2
        0b1010, # ALG 4: (M1 -> C1) + (M2 -> C2)
        0b1110, # ALG 5: M1 -> (C1 + M2 + C2)
        0b1110, # ALG 6: (M1 -> C1) + M2 + C2
        0b1111  # ALG 7: M1 + C1 + M2 + C2
      ].freeze

      # 論理順 [M1, C1, M2, C2] から YM2151 ハードウェアレジスタオフセット (0x40 + off) への写像
      OP_TO_REG_OFFSET = [0x00, 0x10, 0x08, 0x18].freeze

      PAN_TO_RL = {
        mute:   0x00,
        left:   0x40,
        right:  0x80,
        center: 0xC0
      }.freeze

      def name; @name; end
      def name=(v); @name = v.to_s; end
      def alg; @alg; end
      def alg=(v); @alg = clamp_int(v, 0, 7); end
      def fb; @fb; end
      def fb=(v); @fb = clamp_int(v, 0, 7); end
      def pan; @pan; end
      def pms; @pms; end
      def pms=(v); @pms = clamp_int(v, 0, 7); end
      def ams; @ams; end
      def ams=(v); @ams = clamp_int(v, 0, 3); end
      def lfo_freq; @lfo_freq; end
      def lfo_freq=(v); @lfo_freq = clamp_int(v, 0, 255); end
      def lfo_wave; @lfo_wave; end
      def lfo_wave=(v); @lfo_wave = clamp_int(v, 0, 3); end
      def pmd; @pmd; end
      def pmd=(v); @pmd = clamp_int(v, 0, 127); end
      def amd; @amd; end
      def amd=(v); @amd = clamp_int(v, 0, 127); end
      def noise_enable; @noise_enable; end
      def noise_enable=(v); @noise_enable = !!v; end
      def noise_freq; @noise_freq; end
      def noise_freq=(v); @noise_freq = clamp_int(v, 0, 31); end
      def operators; @operators; end

      def m1; @operators[0]; end
      def c1; @operators[1]; end
      def m2; @operators[2]; end
      def c2; @operators[3]; end

      def pan=(v)
        sym = v.to_sym
        unless PAN_TO_RL.key?(sym)
          raise ArgumentError, "Unknown FM pan: #{v.inspect} (expected :center, :left, :right, or :mute)"
        end
        @pan = sym
      end

      def initialize(
        name: "Init",
        alg: 0,
        fb: 0,
        pan: :center,
        pms: 0,
        ams: 0,
        lfo_freq: 0,
        lfo_wave: 0,
        pmd: 0,
        amd: 0,
        noise_enable: false,
        noise_freq: 0,
        operators: nil
      )
        @name         = name.to_s
        @alg          = clamp_int(alg, 0, 7)
        @fb           = clamp_int(fb, 0, 7)
        self.pan      = pan
        @pms          = clamp_int(pms, 0, 7)
        @ams          = clamp_int(ams, 0, 3)
        @lfo_freq     = clamp_int(lfo_freq, 0, 255)
        @lfo_wave     = clamp_int(lfo_wave, 0, 3)
        @pmd          = clamp_int(pmd, 0, 127)
        @amd          = clamp_int(amd, 0, 127)
        @noise_enable = !!noise_enable
        @noise_freq   = clamp_int(noise_freq, 0, 31)

        if operators.nil?
          @operators = [
            OperatorPatch.new(ar: 31, d1r: 8, d2r: 0, rr: 6, d1l: 2, tl: 28, mul: 1),
            OperatorPatch.new(ar: 31, d1r: 6, d2r: 0, rr: 6, d1l: 2, tl: 24, mul: 1),
            OperatorPatch.new(ar: 31, d1r: 10, d2r: 0, rr: 6, d1l: 3, tl: 24, mul: 1),
            OperatorPatch.new(ar: 31, d1r: 5, d2r: 2, rr: 7, d1l: 1, tl: 0, mul: 1)
          ]
        else
          unless operators.is_a?(Array) && operators.length == 4
            raise ArgumentError, "FM::Patch operators must be an Array of 4 items [M1, C1, M2, C2]"
          end
          @operators = Array.new(4)
          i = 0
          while i < 4
            item = operators[i]
            if item.is_a?(OperatorPatch)
              @operators[i] = item.clone_patch
            elsif item.is_a?(Hash)
              @operators[i] = OperatorPatch.new(**item)
            else
              raise ArgumentError, "Invalid operator entry at index #{i}: #{item.inspect}"
            end
            i += 1
          end
        end
      end

      # 指定インデックス（0=M1, 1=C1, 2=M2, 3=C2）のオペレータがキャリアかどうか
      def carrier?(op_index)
        (CARRIER_MASKS[@alg] & (1 << op_index)) != 0
      end

      # 音色のディープコピーを返す
      def clone_patch
        cloned_ops = [
          @operators[0].clone_patch,
          @operators[1].clone_patch,
          @operators[2].clone_patch,
          @operators[3].clone_patch
        ]
        Patch.new(
          name: @name,
          alg: @alg,
          fb: @fb,
          pan: @pan,
          pms: @pms,
          ams: @ams,
          lfo_freq: @lfo_freq,
          lfo_wave: @lfo_wave,
          pmd: @pmd,
          amd: @amd,
          noise_enable: @noise_enable,
          noise_freq: @noise_freq,
          operators: cloned_ops
        )
      end

      # YM2151 チップの指定チャンネルへ音色レジスタを書き込む
      def apply_to(chip, ch, velocity: 1.0, apply_global: false)
        ch_idx = ch.to_i & 7
        rl = PAN_TO_RL[@pan]
        chip.write(0x20 + ch_idx, rl | ((@fb & 7) << 3) | (@alg & 7))
        chip.write(0x38 + ch_idx, ((@pms & 7) << 4) | (@ams & 3))

        vel = velocity.to_f
        vel = 0.001 if vel < 0.001
        vel = 1.0 if vel > 1.0
        vel_tl_offset = vel < 1.0 ? (-20.0 * Math.log10(vel) / 0.75).round : 0
        mask = CARRIER_MASKS[@alg]

        op = 0
        while op < 4
          op_p = @operators[op]
          off = OP_TO_REG_OFFSET[op] + ch_idx
          eff_tl = op_p.tl
          if vel_tl_offset != 0 && ((mask & (1 << op)) != 0)
            eff_tl = clamp_int(eff_tl + vel_tl_offset, 0, 127)
          end

          chip.write(0x40 + off, ((op_p.dt1 & 7) << 4) | (op_p.mul & 15))
          chip.write(0x60 + off, eff_tl & 127)
          chip.write(0x80 + off, ((op_p.ks & 3) << 6) | (op_p.ar & 31))
          chip.write(0xA0 + off, ((op_p.ams_en & 1) << 7) | (op_p.d1r & 31))
          chip.write(0xC0 + off, ((op_p.dt2 & 3) << 6) | (op_p.d2r & 31))
          chip.write(0xE0 + off, ((op_p.d1l & 15) << 4) | (op_p.rr & 15))
          op += 1
        end

        if apply_global || @noise_enable || @pmd > 0 || @amd > 0
          chip.write(0x18, @lfo_freq & 255)
          chip.write(0x19, 0x80 | (@pmd & 127))
          chip.write(0x19, @amd & 127)
          chip.write(0x1B, @lfo_wave & 3)
          chip.write(0x0F, @noise_enable ? (0x80 | (@noise_freq & 31)) : 0x00)
        end
        self
      end

      # ノートごとのベロシティ (0.0..1.0) に応じてキャリアオペレータの TL レジスタを更新する
      def apply_velocity(chip, ch, velocity)
        ch_idx = ch.to_i & 7
        vel = velocity.to_f
        vel = 0.001 if vel < 0.001
        vel = 1.0 if vel > 1.0
        vel_tl_offset = vel < 1.0 ? (-20.0 * Math.log10(vel) / 0.75).round : 0
        mask = CARRIER_MASKS[@alg]

        op = 0
        while op < 4
          if (mask & (1 << op)) != 0
            op_p = @operators[op]
            eff_tl = clamp_int(op_p.tl + vel_tl_offset, 0, 127)
            chip.write(0x60 + OP_TO_REG_OFFSET[op] + ch_idx, eff_tl & 127)
          end
          op += 1
        end
        self
      end

      # VOPM (.opm) 形式で出力する
      def to_opm(number: 0)
        pan_val = case @pan
                  when :left   then 0
                  when :right  then 127
                  when :mute   then 64
                  else 64
                  end
        ne_val = @noise_enable ? 128 : 0
        lines = []
        lines << "// MiOPMdrv sound bank"
        lines << "//LFO: LFRQ AMD PMD WF NFRQ"
        lines << "//@:[Num] [Name]"
        lines << "//CH: PAN   FL CON AMS PMS SLOT NE"
        lines << "//[OPname]: AR D1R D2R RR D1L TL KS MUL DT1 DT2 AMS-EN"
        lines << ""
        lines << "@:#{number.to_i} #{@name}"
        lines << "LFO:#{@lfo_freq} #{@amd} #{@pmd} #{@lfo_wave} #{@noise_freq}"
        lines << "CH:#{pan_val} #{@fb} #{@alg} #{@ams} #{@pms} 120 #{ne_val}"

        op_names = ["M1", "C1", "M2", "C2"]
        i = 0
        while i < 4
          op = @operators[i]
          lines << "#{op_names[i]}:#{op.ar} #{op.d1r} #{op.d2r} #{op.rr} #{op.d1l} #{op.tl} #{op.ks} #{op.mul} #{op.dt1} #{op.dt2} #{op.ams_en}"
          i += 1
        end
        lines.join("\n") + "\n"
      end

      # Ruby コード文字列として出力する
      def to_ruby_code
        op_names = ["M1", "C1", "M2", "C2"]
        lines = []
        lines << "FM::Patch.new("
        lines << "  name: #{@name.inspect}, alg: #{@alg}, fb: #{@fb}, pan: #{@pan.inspect},"
        lines << "  pms: #{@pms}, ams: #{@ams}, lfo_freq: #{@lfo_freq}, lfo_wave: #{@lfo_wave}, pmd: #{@pmd}, amd: #{@amd},"
        lines << "  noise_enable: #{@noise_enable}, noise_freq: #{@noise_freq},"
        lines << "  operators: ["
        i = 0
        while i < 4
          op = @operators[i]
          comma = (i < 3) ? "," : ""
          lines << "    # #{op_names[i]}"
          lines << "    { ar: #{op.ar}, d1r: #{op.d1r}, d2r: #{op.d2r}, rr: #{op.rr}, d1l: #{op.d1l}, tl: #{op.tl}, ks: #{op.ks}, mul: #{op.mul}, dt1: #{op.dt1}, dt2: #{op.dt2}, ams_en: #{op.ams_en} }#{comma}"
          i += 1
        end
        lines << "  ]"
        lines << ")"
        lines.join("\n")
      end

      class << self
        # VOPM (.opm) テキストをパースして Patch 配列を返す
        def parse_opm(text)
          patches = []
          current = nil
          op_map = { "M1" => 0, "C1" => 1, "M2" => 2, "C2" => 3 }

          lines = text.to_s.split(/\r?\n/)
          li = 0
          while li < lines.length
            raw_line = lines[li].strip
            li += 1
            next if raw_line.empty? || raw_line.start_with?("//") || raw_line.start_with?("#")

            if raw_line.start_with?("@:")
              patches << current if current
              rest = raw_line[2..-1].to_s.strip
              parts = rest.split(/\s+/, 2)
              pname = parts.length >= 2 ? parts[1].strip : "Patch#{parts[0]}"
              pname = "Init" if pname.empty?
              current = Patch.new(name: pname)
              next
            end

            next unless current

            colon_idx = raw_line.index(":")
            next unless colon_idx

            key = raw_line[0...colon_idx].strip.upcase
            vals_str = raw_line[(colon_idx + 1)..-1].to_s.strip
            nums = parse_int_tokens(vals_str)

            if key == "LFO"
              current.lfo_freq   = nums[0] if nums.length > 0
              current.amd        = nums[1] if nums.length > 1
              current.pmd        = nums[2] if nums.length > 2
              current.lfo_wave   = nums[3] if nums.length > 3
              current.noise_freq = nums[4] if nums.length > 4
            elsif key == "CH"
              if nums.length > 0
                pv = nums[0]
                current.pan = if pv < 32
                                :left
                              elsif pv > 96
                                :right
                              else
                                :center
                              end
              end
              current.fb  = nums[1] if nums.length > 1
              current.alg = nums[2] if nums.length > 2
              current.ams = nums[3] if nums.length > 3
              current.pms = nums[4] if nums.length > 4
              if nums.length > 6
                current.noise_enable = (nums[6] != 0)
              end
            elsif op_map.key?(key)
              op = current.operators[op_map[key]]
              op.ar     = nums[0]  if nums.length > 0
              op.d1r    = nums[1]  if nums.length > 1
              op.d2r    = nums[2]  if nums.length > 2
              op.rr     = nums[3]  if nums.length > 3
              op.d1l    = nums[4]  if nums.length > 4
              op.tl     = nums[5]  if nums.length > 5
              op.ks     = nums[6]  if nums.length > 6
              op.mul    = nums[7]  if nums.length > 7
              op.dt1    = nums[8]  if nums.length > 8
              op.dt2    = nums[9]  if nums.length > 9
              op.ams_en = nums[10] if nums.length > 10
            end
          end

          patches << current if current
          patches
        end

        # VOPM (.opm) ファイルを読み込んで Patch 配列を返す
        def load_opm(filepath)
          parse_opm(File.read(filepath))
        end

        private

        def parse_int_tokens(str)
          tokens = str.split(/\s+/)
          res = []
          i = 0
          while i < tokens.length
            tok = tokens[i]
            unless tok.empty?
              res << tok.to_i
            end
            i += 1
          end
          res
        end
      end

      private

      def clamp_int(v, min_v, max_v)
        iv = v.to_i
        return min_v if iv < min_v
        return max_v if iv > max_v
        iv
      end
    end
  end
end
