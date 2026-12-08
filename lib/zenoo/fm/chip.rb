# frozen_string_literal: true

module Zenoo
  module FM
    # YM2151 (OPM) 8チャンネル 4オペレータ FM音源コア（オフライン PCM 合成）
    class Chip
      DEFAULT_CLOCK = 3_579_545.0
      TWO_PI = Math::PI * 2.0

      SIN_TABLE_SIZE = 1024
      SIN_TABLE_MASK = 1023
      EG_GAIN_SIZE   = 2048

      EG_OFF     = 0
      EG_ATTACK  = 1
      EG_DECAY1  = 2
      EG_DECAY2  = 3
      EG_RELEASE = 4

      # 1024 点サイン波テーブル
      SIN_TABLE = Array.new(SIN_TABLE_SIZE) { |i| Math.sin(i * TWO_PI / SIN_TABLE_SIZE) }.freeze

      # EG 減衰量 (0..1023) -> 線形ゲイン (1.0 .. 0.0)
      # 1024 で約 -96dB (64ステップ = 6dB)
      EG_GAIN_TABLE = Array.new(EG_GAIN_SIZE) { |i| i < 1024 ? (2.0 ** (-i / 64.0)) : 0.0 }.freeze

      # レジスタブロック (0x40, 0x48, 0x50, 0x58) から論理オペレータ順 [M1=0, C1=1, M2=2, C2=3] への変換
      REG_SLOT_TO_OP = [0, 2, 1, 3].freeze

      # YM2151 KC 下位 4bit (0..15) -> 半音インデックス (0..11, 基準 C#=0)
      KC_NOTE_TO_SEMI = [0, 1, 2, 2, 3, 4, 5, 5, 6, 7, 8, 8, 9, 10, 11, 11].freeze

      # 半音インデックス (0..11, C#=0) -> YM2151 KC 下位 4bit
      SEMI_TO_KC_NOTE = [0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14].freeze

      # DT2 (0..3) 周波数倍率: 0, +600cent, +781cent, +950cent
      DT2_RATIO = [
        1.0,
        2.0 ** (600.0 / 1200.0),
        2.0 ** (781.0 / 1200.0),
        2.0 ** (950.0 / 1200.0)
      ].freeze

      # フィードバック係数 (FB 0..7)
      FB_SCALE = [0.0, 1.0 / 64.0, 1.0 / 32.0, 1.0 / 16.0, 1.0 / 8.0, 0.25, 0.5, 1.0].freeze

      # PMS (0..7) の最大位相変調幅 (cent)
      PMS_CENTS = [0.0, 5.0, 10.0, 20.0, 40.0, 80.0, 240.0, 480.0].freeze

      # AMS (0..3) の振幅変調スケーリング
      AMS_SCALE = [0.0, 0.25, 0.5, 1.0].freeze

      # DT1 (0..3) の微小デチューン係数 (Hz 相当オフセット係数)
      DT1_MAG = [0.0, 0.0012, 0.0026, 0.0044].freeze

      def clock; @clock; end
      def sample_rate; @sample_rate; end

      def initialize(sample_rate: 44100, clock: DEFAULT_CLOCK)
        @sample_rate = sample_rate.to_i
        @clock = clock.to_f
        @inv_sr = 1.0 / @sample_rate.to_f
        @eg_tick_rate = @clock / 192.0
        @eg_ticks_per_sample = @eg_tick_rate * @inv_sr
        @clock_scale = @clock / DEFAULT_CLOCK

        # チャンネル状態 (8ch)
        @ch_alg      = Array.new(8, 0)
        @ch_fb       = Array.new(8, 0)
        @ch_rl       = Array.new(8, 3) # bit0=L, bit1=R
        @ch_kc       = Array.new(8, 0x4A) # A4
        @ch_kf       = Array.new(8, 0)
        @ch_pms      = Array.new(8, 0)
        @ch_ams      = Array.new(8, 0)
        @ch_fb_out1  = Array.new(8, 0.0)
        @ch_fb_out2  = Array.new(8, 0.0)
        @ch_base_hz  = Array.new(8, 440.0)
        @ch_key_code = Array.new(8, 18) # 5bit キーコード (EG 用)
        @ch_key_on   = Array.new(8, 0)  # 4bit スロットmask
        @ch_active   = Array.new(8, false)

        # オペレータ状態 (32op: ch * 4 + op [0=M1, 1=C1, 2=M2, 3=C2])
        @op_phase     = Array.new(32, 0.0)
        @op_phase_inc = Array.new(32, 0.0)
        @op_eg_state  = Array.new(32, EG_OFF)
        @op_eg_level  = Array.new(32, 1024.0)

        @op_ar     = Array.new(32, 31)
        @op_d1r    = Array.new(32, 0)
        @op_d2r    = Array.new(32, 0)
        @op_rr     = Array.new(32, 7)
        @op_d1l    = Array.new(32, 0)
        @op_d1l_lv = Array.new(32, 0.0)
        @op_tl     = Array.new(32, 0)
        @op_ks     = Array.new(32, 0)
        @op_mul    = Array.new(32, 1)
        @op_dt1    = Array.new(32, 0)
        @op_dt2    = Array.new(32, 0)
        @op_ams_en = Array.new(32, 0)

        @op_ar_k     = Array.new(32, 1.0)
        @op_d1_step  = Array.new(32, 0.0)
        @op_d2_step  = Array.new(32, 0.0)
        @op_rr_step  = Array.new(32, 0.0)

        # グローバル LFO / ノイズ状態
        @lfo_freq     = 0
        @lfo_wave     = 0
        @pmd          = 0
        @amd          = 0
        @lfo_phase    = 0.0
        @lfo_inc      = 0.0
        @lfo_lfsr     = 0x1FFFF
        @noise_enable = false
        @noise_freq   = 0
        @noise_phase  = 0.0
        @noise_inc    = 0.0
        @noise_lfsr   = 0x1FFFF
        @noise_out    = 1.0

        reset
      end

      # チップ内部状態を初期化する
      def reset
        ch = 0
        while ch < 8
          @ch_alg[ch]      = 0
          @ch_fb[ch]       = 0
          @ch_rl[ch]       = 3
          @ch_kc[ch]       = 0x4A
          @ch_kf[ch]       = 0
          @ch_pms[ch]      = 0
          @ch_ams[ch]      = 0
          @ch_fb_out1[ch]  = 0.0
          @ch_fb_out2[ch]  = 0.0
          @ch_key_on[ch]   = 0
          @ch_active[ch]   = false
          update_channel_pitch(ch)
          ch += 1
        end

        idx = 0
        while idx < 32
          @op_phase[idx]    = 0.0
          @op_eg_state[idx] = EG_OFF
          @op_eg_level[idx] = 1024.0
          @op_ar[idx]       = 31
          @op_d1r[idx]      = 0
          @op_d2r[idx]      = 0
          @op_rr[idx]       = 7
          @op_d1l[idx]      = 0
          @op_d1l_lv[idx]   = 0.0
          @op_tl[idx]       = 0
          @op_ks[idx]       = 0
          @op_mul[idx]      = 1
          @op_dt1[idx]      = 0
          @op_dt2[idx]      = 0
          @op_ams_en[idx]   = 0
          update_op_phase_inc(idx)
          update_op_eg_steps(idx)
          idx += 1
        end

        @lfo_freq     = 0
        @lfo_wave     = 0
        @pmd          = 0
        @amd          = 0
        @lfo_phase    = 0.0
        @lfo_lfsr     = 0x1FFFF
        @noise_enable = false
        @noise_freq   = 0
        @noise_phase  = 0.0
        @noise_lfsr   = 0x1FFFF
        @noise_out    = 1.0
        update_lfo_inc
        update_noise_inc
        self
      end

      # YM2151 レジスタ書き込み
      def write(addr, data)
        a = addr.to_i & 0xFF
        d = data.to_i & 0xFF

        if a == 0x01
          if (d & 0x02) != 0
            @lfo_phase = 0.0
          end
          return
        end

        if a == 0x08
          handle_key_on_off(d)
          return
        end

        if a == 0x0F
          @noise_enable = (d & 0x80) != 0
          @noise_freq   = d & 0x1F
          update_noise_inc
          return
        end

        if a == 0x18
          @lfo_freq = d
          update_lfo_inc
          return
        end

        if a == 0x19
          if (d & 0x80) != 0
            @pmd = d & 0x7F
          else
            @amd = d & 0x7F
          end
          return
        end

        if a == 0x1B
          @lfo_wave = d & 0x03
          return
        end

        if a >= 0x20 && a <= 0x27
          ch = a & 7
          @ch_rl[ch]  = (d >> 6) & 3
          @ch_fb[ch]  = (d >> 3) & 7
          @ch_alg[ch] = d & 7
          return
        end

        if a >= 0x28 && a <= 0x2F
          ch = a & 7
          @ch_kc[ch] = d & 0x7F
          update_channel_pitch(ch)
          update_channel_eg_steps(ch)
          return
        end

        if a >= 0x30 && a <= 0x37
          ch = a & 7
          @ch_kf[ch] = (d >> 2) & 0x3F
          update_channel_pitch(ch)
          return
        end

        if a >= 0x38 && a <= 0x3F
          ch = a & 7
          @ch_pms[ch] = (d >> 4) & 7
          @ch_ams[ch] = d & 3
          return
        end

        if a >= 0x40
          ch = a & 7
          op = REG_SLOT_TO_OP[(a >> 3) & 3]
          idx = (ch << 2) | op
          group = a & 0xE0

          if group == 0x40
            @op_dt1[idx] = (d >> 4) & 7
            @op_mul[idx] = d & 0x0F
            update_op_phase_inc(idx)
          elsif group == 0x60
            @op_tl[idx] = d & 0x7F
          elsif group == 0x80
            @op_ks[idx] = (d >> 6) & 3
            @op_ar[idx] = d & 0x1F
            update_op_eg_steps(idx)
          elsif group == 0xA0
            @op_ams_en[idx] = (d >> 7) & 1
            @op_d1r[idx]    = d & 0x1F
            update_op_eg_steps(idx)
          elsif group == 0xC0
            @op_dt2[idx] = (d >> 6) & 3
            @op_d2r[idx] = d & 0x1F
            update_op_phase_inc(idx)
            update_op_eg_steps(idx)
          elsif group == 0xE0
            @op_d1l[idx]    = (d >> 4) & 0x0F
            @op_d1l_lv[idx] = (@op_d1l[idx] == 15) ? 992.0 : (@op_d1l[idx] * 32.0)
            @op_rr[idx]     = d & 0x0F
            update_op_eg_steps(idx)
          end
        end
      end

      # 音名または MIDI ノート番号でチャンネルのピッチを設定する
      def set_note(ch, note, detune_cents: 0.0)
        ch_idx = ch.to_i & 7
        midi = FM.note_to_midi(note) + (detune_cents.to_f / 100.0)
        kc, kf = self.class.midi_to_kc_kf(midi, clock: @clock)
        write(0x28 + ch_idx, kc)
        write(0x30 + ch_idx, kf << 2)
        self
      end

      # チャンネルを Key On する（slot_mask は bit0=M1..bit3=C2）
      def key_on(ch, slot_mask = 0x0F)
        write(0x08, ((slot_mask.to_i & 0x0F) << 3) | (ch.to_i & 7))
        self
      end

      # チャンネルを Key Off する
      def key_off(ch)
        write(0x08, ch.to_i & 7)
        self
      end

      # 指定フレーム数のステレオ交互 PCM サンプル（[-1.0..1.0]）を生成して out_buf に追記する
      def render_interleaved(frames, out_buf = nil, gain: 0.22)
        buf = out_buf || []
        total = frames.to_i
        return buf if total <= 0

        g = gain.to_f
        has_lfo = (@pmd > 0 || @amd > 0)

        sin_tbl = SIN_TABLE
        eg_tbl  = EG_GAIN_TABLE
        dt2_fb  = FB_SCALE

        ch_active   = @ch_active
        ch_rl       = @ch_rl
        ch_alg      = @ch_alg
        ch_fb       = @ch_fb
        ch_pms      = @ch_pms
        ch_ams      = @ch_ams
        ch_fb_out1  = @ch_fb_out1
        ch_fb_out2  = @ch_fb_out2

        op_phase     = @op_phase
        op_phase_inc = @op_phase_inc
        op_eg_state  = @op_eg_state
        op_eg_level  = @op_eg_level
        op_tl        = @op_tl
        op_ams_en    = @op_ams_en
        op_ar_k      = @op_ar_k
        op_d1_step   = @op_d1_step
        op_d1l_lv    = @op_d1l_lv
        op_d2_step   = @op_d2_step
        op_rr_step   = @op_rr_step

        write_pos = buf.length
        buf.concat(Array.new(total * 2, 0.0))

        f = 0
        while f < total
          # 1. LFO 更新
          pm_norm = 0.0
          am_norm = 0.0
          if has_lfo
            @lfo_phase += @lfo_inc
            if @lfo_phase >= 1.0
              @lfo_phase -= @lfo_phase.to_i
              if @lfo_wave == 3
                bit = (@lfo_lfsr ^ (@lfo_lfsr >> 3)) & 1
                @lfo_lfsr = (@lfo_lfsr >> 1) | (bit << 16)
              end
            end

            lp = @lfo_phase
            if @lfo_wave == 0
              pm_norm = lp * 2.0 - 1.0
              am_norm = 1.0 - lp
            elsif @lfo_wave == 1
              if lp < 0.5
                pm_norm = 1.0
                am_norm = 1.0
              else
                pm_norm = -1.0
                am_norm = 0.0
              end
            elsif @lfo_wave == 2
              if lp < 0.25
                pm_norm = lp * 4.0
              elsif lp < 0.75
                pm_norm = 2.0 - lp * 4.0
              else
                pm_norm = lp * 4.0 - 4.0
              end
              am_norm = (lp < 0.5) ? (1.0 - lp * 2.0) : (lp * 2.0 - 1.0)
            else
              pm_norm = ((@lfo_lfsr & 0xFF) / 127.5) - 1.0
              am_norm = (@lfo_lfsr & 0xFF) / 255.0
            end
          end

          # 2. ノイズ生成 (ch7 C2 用)
          if @noise_enable
            @noise_phase += @noise_inc
            while @noise_phase >= 1.0
              @noise_phase -= 1.0
              bit = (@noise_lfsr ^ (@noise_lfsr >> 3)) & 1
              @noise_lfsr = (@noise_lfsr >> 1) | (bit << 16)
              @noise_out = ((@noise_lfsr & 1) == 1) ? 1.0 : -1.0
            end
          end

          # 3. 全8チャンネル合成
          sum_l = 0.0
          sum_r = 0.0
          ch = 0
          while ch < 8
            if ch_active[ch]
              rl = ch_rl[ch]
              base = ch << 2

              pitch_mult = 1.0
              pms_idx = ch_pms[ch]
              if has_lfo && pms_idx > 0 && @pmd > 0
                cents = pm_norm * PMS_CENTS[pms_idx] * (@pmd / 127.0)
                pitch_mult = 2.0 ** (cents / 1200.0)
              end

              am_atten_base = 0.0
              ams_idx = ch_ams[ch]
              if has_lfo && ams_idx > 0 && @amd > 0
                am_atten_base = am_norm * (@amd * 3.0) * AMS_SCALE[ams_idx]
              end

              i0 = base
              i1 = base + 1
              i2 = base + 2
              i3 = base + 3

              # --- EG: M1 (i0) ---
              st0 = op_eg_state[i0]
              amp0 = 0.0
              if st0 != EG_OFF
                lv0 = op_eg_level[i0]
                if st0 == EG_ATTACK
                  lv0 -= (lv0 + 1.0) * op_ar_k[i0]
                  if lv0 <= 0.0
                    lv0 = 0.0
                    op_eg_state[i0] = EG_DECAY1
                  end
                  op_eg_level[i0] = lv0
                  at0 = lv0 + (op_tl[i0] << 3)
                  at0 += am_atten_base if op_ams_en[i0] != 0
                  ai0 = at0.to_i
                  amp0 = eg_tbl[ai0 < 0 ? 0 : ai0] if ai0 < 1024
                elsif st0 == EG_DECAY1
                  lv0 += op_d1_step[i0]
                  if lv0 >= op_d1l_lv[i0]
                    lv0 = op_d1l_lv[i0]
                    op_eg_state[i0] = EG_DECAY2
                  end
                  op_eg_level[i0] = lv0
                  at0 = lv0 + (op_tl[i0] << 3)
                  at0 += am_atten_base if op_ams_en[i0] != 0
                  ai0 = at0.to_i
                  amp0 = eg_tbl[ai0 < 0 ? 0 : ai0] if ai0 < 1024
                elsif st0 == EG_DECAY2
                  lv0 += op_d2_step[i0]
                  if lv0 >= 1024.0
                    op_eg_level[i0] = 1024.0
                    op_eg_state[i0] = EG_OFF
                  else
                    op_eg_level[i0] = lv0
                    at0 = lv0 + (op_tl[i0] << 3)
                    at0 += am_atten_base if op_ams_en[i0] != 0
                    ai0 = at0.to_i
                    amp0 = eg_tbl[ai0 < 0 ? 0 : ai0] if ai0 < 1024
                  end
                else
                  lv0 += op_rr_step[i0]
                  if lv0 >= 1024.0
                    op_eg_level[i0] = 1024.0
                    op_eg_state[i0] = EG_OFF
                  else
                    op_eg_level[i0] = lv0
                    at0 = lv0 + (op_tl[i0] << 3)
                    at0 += am_atten_base if op_ams_en[i0] != 0
                    ai0 = at0.to_i
                    amp0 = eg_tbl[ai0 < 0 ? 0 : ai0] if ai0 < 1024
                  end
                end
              end
              ph0 = op_phase[i0] + op_phase_inc[i0] * pitch_mult
              ph0 -= ph0.to_i if ph0 >= 1.0
              op_phase[i0] = ph0

              # --- EG: C1 (i1) ---
              st1 = op_eg_state[i1]
              amp1 = 0.0
              if st1 != EG_OFF
                lv1 = op_eg_level[i1]
                if st1 == EG_ATTACK
                  lv1 -= (lv1 + 1.0) * op_ar_k[i1]
                  if lv1 <= 0.0
                    lv1 = 0.0
                    op_eg_state[i1] = EG_DECAY1
                  end
                  op_eg_level[i1] = lv1
                  at1 = lv1 + (op_tl[i1] << 3)
                  at1 += am_atten_base if op_ams_en[i1] != 0
                  ai1 = at1.to_i
                  amp1 = eg_tbl[ai1 < 0 ? 0 : ai1] if ai1 < 1024
                elsif st1 == EG_DECAY1
                  lv1 += op_d1_step[i1]
                  if lv1 >= op_d1l_lv[i1]
                    lv1 = op_d1l_lv[i1]
                    op_eg_state[i1] = EG_DECAY2
                  end
                  op_eg_level[i1] = lv1
                  at1 = lv1 + (op_tl[i1] << 3)
                  at1 += am_atten_base if op_ams_en[i1] != 0
                  ai1 = at1.to_i
                  amp1 = eg_tbl[ai1 < 0 ? 0 : ai1] if ai1 < 1024
                elsif st1 == EG_DECAY2
                  lv1 += op_d2_step[i1]
                  if lv1 >= 1024.0
                    op_eg_level[i1] = 1024.0
                    op_eg_state[i1] = EG_OFF
                  else
                    op_eg_level[i1] = lv1
                    at1 = lv1 + (op_tl[i1] << 3)
                    at1 += am_atten_base if op_ams_en[i1] != 0
                    ai1 = at1.to_i
                    amp1 = eg_tbl[ai1 < 0 ? 0 : ai1] if ai1 < 1024
                  end
                else
                  lv1 += op_rr_step[i1]
                  if lv1 >= 1024.0
                    op_eg_level[i1] = 1024.0
                    op_eg_state[i1] = EG_OFF
                  else
                    op_eg_level[i1] = lv1
                    at1 = lv1 + (op_tl[i1] << 3)
                    at1 += am_atten_base if op_ams_en[i1] != 0
                    ai1 = at1.to_i
                    amp1 = eg_tbl[ai1 < 0 ? 0 : ai1] if ai1 < 1024
                  end
                end
              end
              ph1 = op_phase[i1] + op_phase_inc[i1] * pitch_mult
              ph1 -= ph1.to_i if ph1 >= 1.0
              op_phase[i1] = ph1

              # --- EG: M2 (i2) ---
              st2 = op_eg_state[i2]
              amp2 = 0.0
              if st2 != EG_OFF
                lv2 = op_eg_level[i2]
                if st2 == EG_ATTACK
                  lv2 -= (lv2 + 1.0) * op_ar_k[i2]
                  if lv2 <= 0.0
                    lv2 = 0.0
                    op_eg_state[i2] = EG_DECAY1
                  end
                  op_eg_level[i2] = lv2
                  at2 = lv2 + (op_tl[i2] << 3)
                  at2 += am_atten_base if op_ams_en[i2] != 0
                  ai2 = at2.to_i
                  amp2 = eg_tbl[ai2 < 0 ? 0 : ai2] if ai2 < 1024
                elsif st2 == EG_DECAY1
                  lv2 += op_d1_step[i2]
                  if lv2 >= op_d1l_lv[i2]
                    lv2 = op_d1l_lv[i2]
                    op_eg_state[i2] = EG_DECAY2
                  end
                  op_eg_level[i2] = lv2
                  at2 = lv2 + (op_tl[i2] << 3)
                  at2 += am_atten_base if op_ams_en[i2] != 0
                  ai2 = at2.to_i
                  amp2 = eg_tbl[ai2 < 0 ? 0 : ai2] if ai2 < 1024
                elsif st2 == EG_DECAY2
                  lv2 += op_d2_step[i2]
                  if lv2 >= 1024.0
                    op_eg_level[i2] = 1024.0
                    op_eg_state[i2] = EG_OFF
                  else
                    op_eg_level[i2] = lv2
                    at2 = lv2 + (op_tl[i2] << 3)
                    at2 += am_atten_base if op_ams_en[i2] != 0
                    ai2 = at2.to_i
                    amp2 = eg_tbl[ai2 < 0 ? 0 : ai2] if ai2 < 1024
                  end
                else
                  lv2 += op_rr_step[i2]
                  if lv2 >= 1024.0
                    op_eg_level[i2] = 1024.0
                    op_eg_state[i2] = EG_OFF
                  else
                    op_eg_level[i2] = lv2
                    at2 = lv2 + (op_tl[i2] << 3)
                    at2 += am_atten_base if op_ams_en[i2] != 0
                    ai2 = at2.to_i
                    amp2 = eg_tbl[ai2 < 0 ? 0 : ai2] if ai2 < 1024
                  end
                end
              end
              ph2 = op_phase[i2] + op_phase_inc[i2] * pitch_mult
              ph2 -= ph2.to_i if ph2 >= 1.0
              op_phase[i2] = ph2

              # --- EG: C2 (i3) ---
              st3 = op_eg_state[i3]
              amp3 = 0.0
              if st3 != EG_OFF
                lv3 = op_eg_level[i3]
                if st3 == EG_ATTACK
                  lv3 -= (lv3 + 1.0) * op_ar_k[i3]
                  if lv3 <= 0.0
                    lv3 = 0.0
                    op_eg_state[i3] = EG_DECAY1
                  end
                  op_eg_level[i3] = lv3
                  at3 = lv3 + (op_tl[i3] << 3)
                  at3 += am_atten_base if op_ams_en[i3] != 0
                  ai3 = at3.to_i
                  amp3 = eg_tbl[ai3 < 0 ? 0 : ai3] if ai3 < 1024
                elsif st3 == EG_DECAY1
                  lv3 += op_d1_step[i3]
                  if lv3 >= op_d1l_lv[i3]
                    lv3 = op_d1l_lv[i3]
                    op_eg_state[i3] = EG_DECAY2
                  end
                  op_eg_level[i3] = lv3
                  at3 = lv3 + (op_tl[i3] << 3)
                  at3 += am_atten_base if op_ams_en[i3] != 0
                  ai3 = at3.to_i
                  amp3 = eg_tbl[ai3 < 0 ? 0 : ai3] if ai3 < 1024
                elsif st3 == EG_DECAY2
                  lv3 += op_d2_step[i3]
                  if lv3 >= 1024.0
                    op_eg_level[i3] = 1024.0
                    op_eg_state[i3] = EG_OFF
                  else
                    op_eg_level[i3] = lv3
                    at3 = lv3 + (op_tl[i3] << 3)
                    at3 += am_atten_base if op_ams_en[i3] != 0
                    ai3 = at3.to_i
                    amp3 = eg_tbl[ai3 < 0 ? 0 : ai3] if ai3 < 1024
                  end
                else
                  lv3 += op_rr_step[i3]
                  if lv3 >= 1024.0
                    op_eg_level[i3] = 1024.0
                    op_eg_state[i3] = EG_OFF
                  else
                    op_eg_level[i3] = lv3
                    at3 = lv3 + (op_tl[i3] << 3)
                    at3 += am_atten_base if op_ams_en[i3] != 0
                    ai3 = at3.to_i
                    amp3 = eg_tbl[ai3 < 0 ? 0 : ai3] if ai3 < 1024
                  end
                end
              end
              ph3 = op_phase[i3] + op_phase_inc[i3] * pitch_mult
              ph3 -= ph3.to_i if ph3 >= 1.0
              op_phase[i3] = ph3

              # 全オペレータ停止判定
              if op_eg_state[i0] == EG_OFF && op_eg_state[i1] == EG_OFF &&
                 op_eg_state[i2] == EG_OFF && op_eg_state[i3] == EG_OFF
                ch_active[ch] = false
                ch += 1
                next
              end

              # M1 (op0) + フィードバック
              fb_lv = ch_fb[ch]
              fb_mod = fb_lv > 0 ? ((ch_fb_out1[ch] + ch_fb_out2[ch]) * 0.5 * dt2_fb[fb_lv]) : 0.0
              out0 = sin_tbl[((ph0 + fb_mod) * 1024.0).to_i & 1023] * amp0
              ch_fb_out2[ch] = ch_fb_out1[ch]
              ch_fb_out1[ch] = out0

              # アルゴリズムルーティング
              use_noise = (ch == 7 && @noise_enable)
              alg = ch_alg[ch]
              ch_out = 0.0
              if alg == 0
                out1 = sin_tbl[((ph1 + out0 * 2.0) * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[((ph2 + out1 * 2.0) * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[((ph3 + out2 * 2.0) * 1024.0).to_i & 1023] * amp3)
                ch_out = out3
              elsif alg == 1
                out1 = sin_tbl[(ph1 * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[((ph2 + (out0 + out1) * 2.0) * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[((ph3 + out2 * 2.0) * 1024.0).to_i & 1023] * amp3)
                ch_out = out3
              elsif alg == 2
                out1 = sin_tbl[(ph1 * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[((ph2 + out1 * 2.0) * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[((ph3 + (out0 + out2) * 2.0) * 1024.0).to_i & 1023] * amp3)
                ch_out = out3
              elsif alg == 3
                out1 = sin_tbl[((ph1 + out0 * 2.0) * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[(ph2 * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[((ph3 + (out1 + out2) * 2.0) * 1024.0).to_i & 1023] * amp3)
                ch_out = out3
              elsif alg == 4
                out1 = sin_tbl[((ph1 + out0 * 2.0) * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[(ph2 * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[((ph3 + out2 * 2.0) * 1024.0).to_i & 1023] * amp3)
                ch_out = out1 + out3
              elsif alg == 5
                mod0 = out0 * 2.0
                out1 = sin_tbl[((ph1 + mod0) * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[((ph2 + mod0) * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[((ph3 + mod0) * 1024.0).to_i & 1023] * amp3)
                ch_out = out1 + out2 + out3
              elsif alg == 6
                out1 = sin_tbl[((ph1 + out0 * 2.0) * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[(ph2 * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[(ph3 * 1024.0).to_i & 1023] * amp3)
                ch_out = out1 + out2 + out3
              else
                out1 = sin_tbl[(ph1 * 1024.0).to_i & 1023] * amp1
                out2 = sin_tbl[(ph2 * 1024.0).to_i & 1023] * amp2
                out3 = use_noise ? (@noise_out * amp3) : (sin_tbl[(ph3 * 1024.0).to_i & 1023] * amp3)
                ch_out = out0 + out1 + out2 + out3
              end

              if rl != 0
                sum_l += ch_out if (rl & 1) != 0
                sum_r += ch_out if (rl & 2) != 0
              end
            end
            ch += 1
          end

          out_l = sum_l * g
          out_r = sum_r * g
          out_l = -1.0 if out_l < -1.0
          out_l = 1.0  if out_l > 1.0
          out_r = -1.0 if out_r < -1.0
          out_r = 1.0  if out_r > 1.0
          buf[write_pos] = out_l
          buf[write_pos + 1] = out_r
          write_pos += 2

          f += 1
        end

        buf
      end

      class << self
        # MIDI ノート番号を YM2151 の [KC, KF] へ変換する
        # デフォルトクロック (3.579545MHz) で MIDI 69 (A4) -> [0x4A, 0]
        # @api private
        def midi_to_kc_kf(midi_note, clock: DEFAULT_CLOCK)
          shifted = midi_note.to_f - 12.0 * Math.log2(clock.to_f / DEFAULT_CLOCK)
          rel = shifted - 13.0 # 13 = C#0 -> KC 0x00
          rel = 0.0 if rel < 0.0
          max_rel = 7.0 * 12.0 + 11.0 + 63.0 / 64.0
          rel = max_rel if rel > max_rel

          total_64 = (rel * 64.0).round
          semi_total = total_64 >> 6
          kf = total_64 & 63
          oct = semi_total / 12
          semi = semi_total % 12
          oct = 7 if oct > 7
          kc = (oct << 4) | SEMI_TO_KC_NOTE[semi]
          [kc, kf]
        end
      end

      private

      def handle_key_on_off(d)
        ch = d & 7
        prev_mask = @ch_key_on[ch]
        new_mask = (d >> 3) & 0x0F
        @ch_key_on[ch] = new_mask
        base = ch << 2

        op = 0
        while op < 4
          bit = 1 << op
          was_on = (prev_mask & bit) != 0
          now_on = (new_mask & bit) != 0
          idx = base + op

          if now_on && !was_on
            @op_phase[idx] = 0.0
            if op == 0
              @ch_fb_out1[ch] = 0.0
              @ch_fb_out2[ch] = 0.0
            end
            if @op_ar[idx] <= 0
              @op_eg_state[idx] = EG_OFF
              @op_eg_level[idx] = 1024.0
            elsif @op_ar_k[idx] >= 0.999
              @op_eg_level[idx] = 0.0
              @op_eg_state[idx] = EG_DECAY1
            else
              @op_eg_level[idx] = 1023.0
              @op_eg_state[idx] = EG_ATTACK
            end
            @ch_active[ch] = true
          elsif !now_on && was_on
            if @op_eg_state[idx] != EG_OFF
              @op_eg_state[idx] = EG_RELEASE
            end
          end
          op += 1
        end
      end

      def update_channel_pitch(ch)
        kc = @ch_kc[ch]
        kf = @ch_kf[ch]
        oct = (kc >> 4) & 7
        note_nibble = kc & 0x0F
        semi = KC_NOTE_TO_SEMI[note_nibble]

        # MIDI ノート番号相当（A4 = 69 -> oct=4, semi=9 -> 4*12 + 9 + 12 = 69）
        midi = 13.0 + oct * 12.0 + semi + (kf / 64.0)
        @ch_base_hz[ch] = 440.0 * (2.0 ** ((midi - 69.0) / 12.0)) * @clock_scale

        # EG キースケーリング用 5bit コード: (oct << 2) | (note_nibble >> 2)
        @ch_key_code[ch] = (oct << 2) | (note_nibble >> 2)

        base = ch << 2
        op = 0
        while op < 4
          update_op_phase_inc(base + op)
          op += 1
        end
      end

      def update_op_phase_inc(idx)
        ch = idx >> 2
        mul = @op_mul[idx]
        mul_f = (mul == 0) ? 0.5 : mul.to_f
        dt2_r = DT2_RATIO[@op_dt2[idx]]

        dt1 = @op_dt1[idx]
        dt1_mag = DT1_MAG[dt1 & 3]
        dt1_sign = (dt1 >= 4) ? -1.0 : 1.0
        dt1_hz = dt1_sign * dt1_mag * @ch_base_hz[ch] * (@ch_key_code[ch] + 4) * 0.1

        freq = @ch_base_hz[ch] * mul_f * dt2_r + dt1_hz
        freq = 0.0 if freq < 0.0
        @op_phase_inc[idx] = freq * @inv_sr
      end

      def update_channel_eg_steps(ch)
        base = ch << 2
        op = 0
        while op < 4
          update_op_eg_steps(base + op)
          op += 1
        end
      end

      def update_op_eg_steps(idx)
        ch = idx >> 2
        kc5 = @ch_key_code[ch]
        ks = @op_ks[idx]
        rks = kc5 >> (3 - ks)

        # Attack
        ar = @op_ar[idx]
        if ar <= 0
          @op_ar_k[idx] = 0.0
        else
          er = ar * 2 + rks
          er = 63 if er > 63
          if er >= 62
            @op_ar_k[idx] = 1.0
          else
            q = er >> 2
            r = er & 3
            k = (4.0 + r.to_f) * (2.0 ** (q - 13)) * 0.015
            k = 0.99 if k > 0.99
            @op_ar_k[idx] = 1.0 - ((1.0 - k) ** @eg_ticks_per_sample)
          end
        end

        # Decay 1
        @op_d1_step[idx] = calc_decay_step(@op_d1r[idx], rks, false)
        # Decay 2
        @op_d2_step[idx] = calc_decay_step(@op_d2r[idx], rks, false)
        # Release
        @op_rr_step[idx] = calc_decay_step(@op_rr[idx], rks, true)
      end

      def calc_decay_step(rate, rks, is_release)
        return 0.0 if rate <= 0
        er = is_release ? (rate * 4 + 2 + rks) : (rate * 2 + rks)
        er = 63 if er > 63
        q = er >> 2
        r = er & 3
        inc_per_tick = (4.0 + r.to_f) * (2.0 ** (q - 13))
        inc_per_tick * @eg_ticks_per_sample
      end

      def update_lfo_inc
        # YM2151 LFO 周期概算: 0x00=非常に遅い(0.008Hz), 0xC0=約5Hz, 0xFF=高周波
        freq_hz = (@clock / (4096.0 * (16.0 - (@lfo_freq & 15)) * (2.0 ** (15 - (@lfo_freq >> 4))))) * 0.125
        @lfo_inc = freq_hz * @inv_sr
      end

      def update_noise_inc
        # YM2151 ノイズレート: clock / (64 * (32 - noise_freq))
        div = 32 - @noise_freq
        div = 1 if div < 1
        freq_hz = @clock / (64.0 * div.to_f)
        @noise_inc = freq_hz * @inv_sr
      end
    end
  end
end
