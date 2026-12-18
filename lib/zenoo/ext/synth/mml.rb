# frozen_string_literal: true

# ==============================================================================
# Zenoo::Synth::MML (Music Macro Language) 仕様
# ==============================================================================
#
# Zenoo::Synth は以下の固定 18 チャンネル構成のリアルタイム統合音源です。
#   - FM  0..7  (ch 0..7)  : YM2151 (OPM) 4オペレータ FM 音源 8ch
#   - PSG 0..5  (ch 8..13) : ハードウェア制限なし拡張 PSG 音源 6ch
#   - PCM 0..3  (ch 14..17): SoundEffect / WAV・OGG 同期サンプラー 4ch
#
# ------------------------------------------------------------------------------
# 1. トラック指定方法
# ------------------------------------------------------------------------------
# (1) 行頭ラベル指定（複数行に同じラベルを書くと連結されます）:
#     FM0: .. FM7:     -> FM チャンネル 0..7
#     A   .. H         -> FM チャンネル 0..7（省略記法。大文字1文字の後ろに空白/タブ）
#     CH0: .. CH7:     -> FM チャンネル 0..7
#     PSG0: .. PSG5:   -> 拡張 PSG チャンネル 8..13
#     PCM0: .. PCM3:   -> 同期 PCM チャンネル 14..17
#
# (2) Hash 指定:
#     キーに :fm0..:fm7 / :psg0..:psg5 / :pcm0..:pcm3 / :a..:h / 0..17 を指定可能。
#
# (3) セミコロン ';' 区切り / Array 指定:
#     先頭から順に ch 0, 1, 2, ... (最大 18 トラック) に割り当てられます。
#
# ※ トラック種別と割り当てた音色（@）の種別が一致しない場合は ArgumentError になります。
#    PCM トラックでは発音前に必ず @<patch> で PCM パッチを指定してください。
#
# ------------------------------------------------------------------------------
# 2. コマンド一覧
# ------------------------------------------------------------------------------
#   c d e f g a b      : 音符。直後に臨時記号 (+, # で半音上げ / - で半音下げ、複数可)、
#                        音長 (整数、省略時は l の値)、付点 '.' (複数可) を続けられます。
#                        例: c4, f#8., b-16, c+2..
#   r                  : 休符。音長と付点を指定可能 (例: r4, r8., r1)。
#   & または ^         : タイ / スラー。
#                        - 直後が数字/ドットのみ (例: c4&8): 同音高で長さを延長
#                        - 直後が同じ音符 (例: c4&c8): キーオフせず音長を結合
#                        - 直後が異なる音符 (例: c4&d8): ゲート 100% で次音へ接続
#   t<bpm>             : テンポ設定 (BPM > 0、初期値: 120)。先頭トラックの値が後続にも波及。
#   l<len>[.]          : デフォルト音長 (1=全音符, 4=4分音符, 8=8分音符, 16=16分音符等。初期値: 4)。
#   o<0..7>            : オクターブ設定 (初期値: 4。MIDI ノート C4 = 60)。
#   > / <              : オクターブを +1 / -1 (0..7 でクランプ)。
#   v<0..15>           : 音量 / ベロシティ (初期値: 14)。
#   q<1..8>            : ゲートタイム比率 (q/8。q8 で100%レガート、q4 でスタッカート。初期値: 7)。
#   @<name> / @<num>   : 音色切替。patches 引数（Hash / Array）または Synth.preset(name) を解決。
#                        例: @lead_saw, @psg_arp, @se_kick, @0
#   p<L|R|C|M|0..3>    : パン設定 (L=左端, R=右端, C=中央, M=ミュート, 0=M, 1=L, 2=R, 3=C)。
#   P<-100..100>       : 連続ステレオパン (-100=左端, 0=中央, 100=右端)。
#   D<cents>           : デチューン (セント単位の符号付き整数。例: D-12, D+7)。
#   [ ... / ... ]<N>   : リピート (N 省略時は 2。ネスト可。最終回のみ '/' 以降をスキップ)。
#                        例: [c d e / f]2 -> c d e f c d e
#   L                  : 無限ループ開始ポイント設定。
#                        各トラックで指定でき、全トラック終端からこの位置へシームレスに戻ります。
#   y<addr>,<data>     : YM2151 レジスタ直接書込 (10進 / 0x.. / $.. 16進対応。例: y$18,192)。
#   |                  : 小節線（見た目の区切り用。演奏上は無視されます）。
#   // ... または行頭 # : コメント（行末まで無視されます。音名中の c#4 等は保護されます）。
#
# ------------------------------------------------------------------------------
# 3. マルチトラック記述例 (FM + PSG + PCM)
# ------------------------------------------------------------------------------
#   FM0:  t144 @lead_saw  pC v14 q7 o4 l8 L e g a b >c4.< b8 | a4 g4 e2
#   FM1:  t144 @slap_bass pC v14 q6 o2 l8 L [a >a<]4 | [f >f<]4
#   PSG0: t144 @psg_arp   pL v10 q7 o5 l16 L [a4 c4 e4 a4]2
#   PSG1: t144 @psg_bass  P-20 v12 q6 o3 l8 L a r a r f r f r
#   PCM0: t144 @se_kick   pC v15 o4 l4 L c c c c
#   PCM1: t144 @se_snare  P25 v13 o4 l4 L r c r c
# ==============================================================================

module Zenoo
  module Synth
    # 統合シンセサイザ (FM 8ch + PSG 6ch + PCM 4ch) 向け MML コンパイラ
    module MML
      NOTE_BASE_SEMI = {
        "c" => 0,
        "d" => 2,
        "e" => 4,
        "f" => 5,
        "g" => 7,
        "a" => 9,
        "b" => 11
      }.freeze

      # [pan_float(-1.0..1.0), mute_bool]
      PAN_TABLE = {
        0   => [0.0, true],
        1   => [-1.0, false],
        2   => [1.0, false],
        3   => [0.0, false],
        "L" => [-1.0, false],
        "R" => [1.0, false],
        "C" => [0.0, false],
        "M" => [0.0, true]
      }.freeze

      class << self
        # MML ソースをコンパイルし、イベント配列と時間情報を返す
        # 戻り値: { events: Array<Hash>, duration: Float, loop_start: Float | nil, loop_end: Float | nil }
        def compile(source, patches: nil, default_patch: nil, tempo: 120)
          tracks = parse_tracks(source)
          if tracks.empty?
            raise ArgumentError, "MML source contains no playable tracks"
          end

          all_events = []
          max_time = 0.0
          loop_start = nil
          cur_default_tempo = tempo.to_f
          raise ArgumentError, "Invalid MML tempo: #{tempo}" if cur_default_tempo <= 0.0

          ti = 0
          while ti < tracks.length
            tr = tracks[ti]
            ch = tr[0]
            body = tr[1]
            auto_noise = tr[2]

            res = compile_track(
              ch,
              body,
              patches: patches,
              default_patch: default_patch,
              initial_tempo: cur_default_tempo,
              auto_noise_ch: auto_noise
            )

            # 先頭トラックの初期テンポ設定を後続トラックの既定値に引き継ぐ
            if ti == 0 && res[:first_tempo]
              cur_default_tempo = res[:first_tempo]
            end

            evs = res[:events]
            ei = 0
            while ei < evs.length
              all_events << evs[ei]
              ei += 1
            end

            max_time = res[:end_time] if res[:end_time] > max_time
            if loop_start.nil? && res[:loop_start]
              loop_start = res[:loop_start]
            end
            ti += 1
          end

          loop_end = loop_start ? max_time : nil
          total_dur = loop_start ? max_time : (max_time + 0.5)
          total_dur = 0.05 if total_dur < 0.05

          {
            events: all_events,
            duration: total_dur,
            loop_start: loop_start,
            loop_end: loop_end
          }
        end

        private

        def expected_patch_type(ch)
          if ch >= 0 && ch < Synth::FM_CHANNELS
            :fm
          elsif ch >= Synth::PSG_CH_OFFSET && ch < Synth::PCM_CH_OFFSET
            :psg
          else
            :pcm
          end
        end

        def track_label(ch)
          if ch < Synth::FM_CHANNELS
            "FM#{ch}"
          elsif ch < Synth::PCM_CH_OFFSET
            "PSG#{ch - Synth::PSG_CH_OFFSET}"
          else
            "PCM#{ch - Synth::PCM_CH_OFFSET}"
          end
        end

        def parse_tracks(source)
          if source.is_a?(Array)
            if source.length > Synth::TOTAL_CHANNELS
              raise ArgumentError, "MML supports at most #{Synth::TOTAL_CHANNELS} channels (got #{source.length})"
            end
            res = []
            auto_n = (source.length == 1)
            i = 0
            while i < source.length
              res << [i, strip_comments(source[i].to_s), auto_n]
              i += 1
            end
            return res
          end

          if source.is_a?(Hash)
            res = []
            source.each do |k, v|
              ch = parse_channel_key(k)
              res << [ch, strip_comments(v.to_s), false]
            end
            return res
          end

          unless source.is_a?(String)
            raise ArgumentError, "MML source must be String, Array, or Hash (got #{source.class})"
          end

          raw_lines = source.split(/\r?\n/)
          clean_lines = Array.new(raw_lines.length)
          has_ch_prefix = false
          i = 0
          while i < raw_lines.length
            cl = strip_comment_line(raw_lines[i])
            clean_lines[i] = cl
            if !has_ch_prefix && detect_line_channel(cl)
              has_ch_prefix = true
            end
            i += 1
          end

          if has_ch_prefix
            ch_bufs = Array.new(Synth::TOTAL_CHANNELS) { +"" }
            cur_ch = 0
            i = 0
            while i < clean_lines.length
              cl = clean_lines[i]
              unless cl.strip.empty?
                parsed = detect_line_channel(cl)
                if parsed
                  cur_ch = parsed[0]
                  ch_bufs[cur_ch] << " " << parsed[1]
                else
                  ch_bufs[cur_ch] << " " << cl
                end
              end
              i += 1
            end
            res = []
            ch = 0
            while ch < Synth::TOTAL_CHANNELS
              unless ch_bufs[ch].strip.empty?
                res << [ch, ch_bufs[ch], false]
              end
              ch += 1
            end
            return res
          end

          joined = clean_lines.join("\n")
          parts = joined.split(";")
          if parts.length > Synth::TOTAL_CHANNELS
            raise ArgumentError, "MML ';' track count exceeds #{Synth::TOTAL_CHANNELS} channels (got #{parts.length})"
          end

          res = []
          auto_n = (parts.length == 1)
          i = 0
          while i < parts.length
            txt = parts[i]
            unless txt.strip.empty?
              res << [i, txt, auto_n]
            end
            i += 1
          end
          res
        end

        def parse_channel_key(k)
          if k.is_a?(Integer)
            if k < 0 || k >= Synth::TOTAL_CHANNELS
              raise ArgumentError, "Invalid MML channel index: #{k} (must be 0..#{Synth::TOTAL_CHANNELS - 1})"
            end
            return k
          end
          s = k.to_s.strip.upcase
          if s.length == 1 && s >= "A" && s <= "H"
            return s.getbyte(0) - 65
          end
          if s.start_with?("CH") && s.length == 3
            d = s.getbyte(2) - 48
            return d if d >= 0 && d < Synth::FM_CHANNELS
          end
          if s.start_with?("FM") && s.length == 3
            d = s.getbyte(2) - 48
            return d if d >= 0 && d < Synth::FM_CHANNELS
          end
          if s.start_with?("PSG") && s.length == 4
            d = s.getbyte(3) - 48
            return Synth::PSG_CH_OFFSET + d if d >= 0 && d < Synth::PSG_CHANNELS
          end
          if s.start_with?("PCM") && s.length == 4
            d = s.getbyte(3) - 48
            return Synth::PCM_CH_OFFSET + d if d >= 0 && d < Synth::PCM_CHANNELS
          end
          raise ArgumentError, "Invalid MML channel key: #{k.inspect}"
        end

        def strip_comments(text)
          lines = text.split(/\r?\n/)
          out = Array.new(lines.length)
          i = 0
          while i < lines.length
            out[i] = strip_comment_line(lines[i])
            i += 1
          end
          out.join("\n")
        end

        def strip_comment_line(line)
          s = line.to_s
          slash_pos = s.index("//")
          s = s[0...slash_pos] if slash_pos
          # 行頭空白直後の '#' のみコメント扱い (c#4 等の臨時記号 '#' を保護)
          trimmed = s.lstrip
          if trimmed.start_with?("#")
            return ""
          end
          s
        end

        # 行頭の "FM0:..FM7:", "PSG0:..PSG5:", "PCM0:..PCM3:", "A..H", "CH0:..CH7:" を検出
        def detect_line_channel(line)
          s = line.lstrip
          return nil if s.empty?

          b0 = s.getbyte(0)
          # 大文字 'A'..'H' の直後がスペースまたはタブ、あるいは行末
          if b0 >= 65 && b0 <= 72
            if s.length == 1
              return [b0 - 65, ""]
            end
            b1 = s.getbyte(1)
            if b1 == 32 || b1 == 9
              return [b0 - 65, s[2..-1].to_s]
            end
          end

          up = s.upcase
          # CH0: .. CH7:
          if up.start_with?("CH") && s.length >= 4
            b2 = up.getbyte(2)
            b3 = up.getbyte(3)
            if b2 >= 48 && b2 <= 55 && b3 == 58
              return [b2 - 48, s[4..-1].to_s]
            end
          end

          # FM0: .. FM7:
          if up.start_with?("FM") && s.length >= 4
            b2 = up.getbyte(2)
            b3 = up.getbyte(3)
            if b2 >= 48 && b2 <= 55 && b3 == 58
              return [b2 - 48, s[4..-1].to_s]
            end
          end

          # PSG0: .. PSG5:
          if up.start_with?("PSG") && s.length >= 5
            b3 = up.getbyte(3)
            b4 = up.getbyte(4)
            if b3 >= 48 && b3 <= 53 && b4 == 58
              return [Synth::PSG_CH_OFFSET + (b3 - 48), s[5..-1].to_s]
            end
          end

          # PCM0: .. PCM3:
          if up.start_with?("PCM") && s.length >= 5
            b3 = up.getbyte(3)
            b4 = up.getbyte(4)
            if b3 >= 48 && b3 <= 51 && b4 == 58
              return [Synth::PCM_CH_OFFSET + (b3 - 48), s[5..-1].to_s]
            end
          end

          nil
        end

        # [ ... / ... ]N リピート展開
        def expand_repeats(src)
          out, next_pos, _slash = expand_segment(src, 0, false)
          if next_pos < src.length
            raise ArgumentError, "Unexpected ']' or '/' at position #{next_pos} in MML"
          end
          out
        end

        def expand_segment(src, pos, in_repeat)
          len = src.length
          buf = +""
          slash_offset = nil

          while pos < len
            ch = src[pos, 1]
            if ch == "["
              inner_str, pos, inner_slash = expand_segment(src, pos + 1, true)
              if pos >= len || src[pos, 1] != "]"
                raise ArgumentError, "Unclosed repeat '[' in MML"
              end
              pos += 1
              count, pos = read_optional_int(src, pos, 2)
              if count < 1
                raise ArgumentError, "MML repeat count must be >= 1 (got #{count})"
              end

              k = 0
              while k < count
                if k == count - 1 && inner_slash
                  buf << inner_str[0...inner_slash]
                else
                  buf << inner_str
                end
                k += 1
              end
            elsif ch == "/"
              unless in_repeat
                raise ArgumentError, "Unexpected '/' outside repeat '[...]' at position #{pos}"
              end
              slash_offset = buf.length
              pos += 1
            elsif ch == "]"
              unless in_repeat
                raise ArgumentError, "Unexpected ']' without matching '[' at position #{pos}"
              end
              return [buf, pos, slash_offset]
            else
              buf << ch
              pos += 1
            end
          end

          if in_repeat
            raise ArgumentError, "Unclosed repeat '[' in MML"
          end
          [buf, pos, slash_offset]
        end

        def compile_track(ch, raw_src, patches:, default_patch:, initial_tempo:, auto_noise_ch:)
          src = expand_repeats(raw_src)
          len = src.length
          pos = 0

          expected_type = expected_patch_type(ch)
          lbl = track_label(ch)

          cur_tempo    = initial_tempo.to_f
          first_tempo  = nil
          cur_oct      = 4
          cur_len_num  = 4
          cur_len_dots = 0
          cur_vel      = 14
          cur_q        = 7
          cur_detune   = 0.0
          cur_time     = 0.0
          loop_start   = nil
          patch_loaded = false
          uses_noise   = false

          events = []
          pending = nil
          pending_tie = false

          ensure_patch_loaded = lambda do
            unless patch_loaded
              if expected_type == :pcm
                if default_patch && default_patch.patch_type == :pcm
                  dp = default_patch
                else
                  raise ArgumentError, "Track #{lbl} (ch #{ch}) requires @<patch> before notes"
                end
              elsif expected_type == :psg
                dp = (default_patch && default_patch.patch_type == :psg) ? default_patch : PSGPatch.new(name: "PSG Init")
              else
                dp = (default_patch && default_patch.patch_type == :fm) ? default_patch : FMPatch.new(name: "FM Init")
              end
              ag = (dp.patch_type == :fm) ? (dp.noise_enable || dp.pmd > 0 || dp.amd > 0) : false
              uses_noise = true if dp.patch_type == :fm && dp.noise_enable
              events << { type: :patch, time: 0.0, ch: ch, patch: dp, apply_global: ag }
              patch_loaded = true
            end
          end

          flush_pending = lambda do |tie_end|
            return unless pending
            off_time = if tie_end
                         pending[:start] + pending[:total_dur]
                       else
                         gate_ratio = pending[:q].to_f / 8.0
                         cut = pending[:last_seg_dur] * (1.0 - gate_ratio)
                         t_off = pending[:start] + pending[:total_dur] - cut
                         min_t = pending[:start] + 0.005
                         t_off < min_t ? min_t : t_off
                       end
            events << { type: :note_off, time: off_time, ch: pending[:ch] }
            pending = nil
          end

          while pos < len
            c = src[pos, 1]

            # 空白・小節線は無視
            if c == " " || c == "\t" || c == "\r" || c == "\n" || c == "|"
              pos += 1
              next
            end

            # タイ / スラー (& または ^)
            if c == "&" || c == "^"
              unless pending
                raise ArgumentError, "Unexpected '#{c}' without preceding note in MML (pos #{pos})"
              end
              pos += 1
              pos = skip_ws(src, pos)
              if pos < len && (digit_char?(src[pos, 1]) || src[pos, 1] == ".")
                ext_dur, pos = read_duration(src, pos, cur_tempo, cur_len_num, cur_len_dots)
                pending[:total_dur] += ext_dur
                pending[:last_seg_dur] = ext_dur
                pending[:q] = cur_q
                cur_time += ext_dur
              else
                pending_tie = true
              end
              next
            end

            # 大文字 'L': ループポイント
            if c == "L"
              flush_pending.call(pending_tie) if pending && !pending_tie
              loop_start = cur_time
              pos += 1
              next
            end

            # 大文字 'D': デチューン (セント)
            if c == "D"
              pos += 1
              val, pos = read_signed_int(src, pos, "D (detune)")
              cur_detune = val.to_f
              next
            end

            # 大文字 'P': 連続パン (-100..100)
            if c == "P"
              ensure_patch_loaded.call
              pos += 1
              pv, pos = read_signed_int(src, pos, "P (continuous pan)")
              if pv < -100 || pv > 100
                raise ArgumentError, "MML continuous pan P must be -100..100 (got #{pv})"
              end
              events << { type: :pan, time: cur_time, ch: ch, pan: pv / 100.0, mute: false }
              next
            end

            lc = c.downcase

            # 音符 c d e f g a b
            if NOTE_BASE_SEMI.key?(lc)
              ensure_patch_loaded.call
              pos += 1
              semi = NOTE_BASE_SEMI[lc]
              while pos < len
                acc = src[pos, 1]
                if acc == "+" || acc == "#"
                  semi += 1
                  pos += 1
                elsif acc == "-"
                  semi -= 1
                  pos += 1
                else
                  break
                end
              end

              dur_sec, pos = read_duration(src, pos, cur_tempo, cur_len_num, cur_len_dots)
              midi = (cur_oct + 1) * 12 + semi

              if pending && pending_tie && pending[:midi] == midi
                pending[:total_dur] += dur_sec
                pending[:last_seg_dur] = dur_sec
                pending[:q] = cur_q
                pending_tie = false
                cur_time += dur_sec
              else
                if pending
                  flush_pending.call(pending_tie)
                  pending_tie = false
                end
                vel_f = velocity_to_float(cur_vel)
                events << {
                  type: :note_on,
                  time: cur_time,
                  ch: ch,
                  note: midi,
                  velocity: vel_f,
                  detune_cents: cur_detune
                }
                pending = {
                  ch: ch,
                  midi: midi,
                  start: cur_time,
                  total_dur: dur_sec,
                  last_seg_dur: dur_sec,
                  q: cur_q
                }
                cur_time += dur_sec
              end
              next
            end

            # 休符 r
            if lc == "r"
              flush_pending.call(false) if pending
              pending_tie = false
              pos += 1
              dur_sec, pos = read_duration(src, pos, cur_tempo, cur_len_num, cur_len_dots)
              cur_time += dur_sec
              next
            end

            # テンポ t
            if lc == "t"
              pos += 1
              bpm, pos = read_required_int(src, pos, "t (tempo)")
              if bpm <= 0
                raise ArgumentError, "MML tempo must be > 0 (got #{bpm})"
              end
              cur_tempo = bpm.to_f
              first_tempo = cur_tempo if first_tempo.nil?
              next
            end

            # デフォルト音長 l (小文字)
            if c == "l"
              pos += 1
              lnum, pos = read_required_int(src, pos, "l (length)")
              if lnum <= 0
                raise ArgumentError, "MML note length must be > 0 (got #{lnum})"
              end
              dots = 0
              while pos < len && src[pos, 1] == "."
                dots += 1
                pos += 1
              end
              cur_len_num  = lnum
              cur_len_dots = dots
              next
            end

            # オクターブ o
            if lc == "o"
              pos += 1
              oct, pos = read_required_int(src, pos, "o (octave)")
              if oct < 0 || oct > 7
                raise ArgumentError, "MML octave must be 0..7 (got #{oct})"
              end
              cur_oct = oct
              next
            end

            if c == ">"
              cur_oct += 1
              cur_oct = 7 if cur_oct > 7
              pos += 1
              next
            end

            if c == "<"
              cur_oct -= 1
              cur_oct = 0 if cur_oct < 0
              pos += 1
              next
            end

            # 音量 v0..15
            if lc == "v"
              pos += 1
              vel, pos = read_required_int(src, pos, "v (volume)")
              if vel < 0 || vel > 15
                raise ArgumentError, "MML volume must be 0..15 (got #{vel})"
              end
              cur_vel = vel
              next
            end

            # ゲート比率 q1..8
            if lc == "q"
              pos += 1
              qv, pos = read_required_int(src, pos, "q (gate)")
              if qv < 1 || qv > 8
                raise ArgumentError, "MML gate q must be 1..8 (got #{qv})"
              end
              cur_q = qv
              next
            end

            # 音色切替 @<num> or @<ident>
            if c == "@"
              flush_pending.call(false) if pending && !pending_tie
              pos += 1
              p_obj, pos = read_and_resolve_patch(src, pos, patches)
              if p_obj.patch_type != expected_type
                raise ArgumentError, "Track #{lbl} (ch #{ch}) requires #{expected_type.to_s.upcase} patch, got #{p_obj.class}"
              end
              ag = (p_obj.patch_type == :fm) ? (p_obj.noise_enable || p_obj.pmd > 0 || p_obj.amd > 0) : false
              uses_noise = true if p_obj.patch_type == :fm && p_obj.noise_enable
              events << { type: :patch, time: cur_time, ch: ch, patch: p_obj, apply_global: ag }
              patch_loaded = true
              next
            end

            # パン p0..3 / pL / pR / pC / pM
            if c == "p"
              ensure_patch_loaded.call
              pos += 1
              if pos < len && digit_char?(src[pos, 1])
                pv, pos = read_required_int(src, pos, "p (pan)")
                pan_pair = PAN_TABLE[pv]
                raise ArgumentError, "MML pan index must be 0..3 (got #{pv})" unless pan_pair
              elsif pos < len
                pc = src[pos, 1].upcase
                pan_pair = PAN_TABLE[pc]
                raise ArgumentError, "Invalid MML pan value '#{pc}' at pos #{pos}" unless pan_pair
                pos += 1
              else
                raise ArgumentError, "Missing value after MML 'p' command"
              end
              events << { type: :pan, time: cur_time, ch: ch, pan: pan_pair[0], mute: pan_pair[1] }
              next
            end

            # レジスタ直接書込 y<addr>,<data>
            if lc == "y"
              pos += 1
              addr, pos = read_int_literal(src, pos, "y (register addr)")
              pos = skip_ws(src, pos)
              unless pos < len && src[pos, 1] == ","
                raise ArgumentError, "Expected ',' in MML y<addr>,<data> command at pos #{pos}"
              end
              pos += 1
              data, pos = read_int_literal(src, pos, "y (register data)")
              events << { type: :reg, time: cur_time, addr: addr, data: data }
              next
            end

            raise ArgumentError, "Unknown MML command '#{c}' at position #{pos}"
          end

          flush_pending.call(false) if pending

          # 単一 FM トラック＆チャンネル未指定でノイズ音色を使用する場合は ch7 (HWノイズ) へ移す
          if auto_noise_ch && expected_type == :fm && uses_noise && ch != 7
            ei = 0
            while ei < events.length
              ev = events[ei]
              ev[:ch] = 7 if ev.key?(:ch)
              ei += 1
            end
          end

          {
            events: events,
            end_time: cur_time,
            loop_start: loop_start,
            first_tempo: first_tempo
          }
        end

        def read_duration(src, pos, tempo, def_len, def_dots)
          len = src.length
          if pos < len && digit_char?(src[pos, 1])
            lnum, pos = read_required_int(src, pos, "note length")
            if lnum <= 0
              raise ArgumentError, "MML note length must be > 0 (got #{lnum})"
            end
            dots = 0
            while pos < len && src[pos, 1] == "."
              dots += 1
              pos += 1
            end
          else
            lnum = def_len
            dots = def_dots
            while pos < len && src[pos, 1] == "."
              dots += 1
              pos += 1
            end
          end

          base_sec = 240.0 / (tempo * lnum.to_f)
          mult = (dots > 0) ? (2.0 - (0.5 ** dots)) : 1.0
          [base_sec * mult, pos]
        end

        def read_and_resolve_patch(src, pos, patches)
          len = src.length
          pos = skip_ws(src, pos)
          if pos >= len
            raise ArgumentError, "Missing patch name or number after '@'"
          end

          if digit_char?(src[pos, 1])
            idx, pos = read_required_int(src, pos, "@ (patch index)")
            p_obj = resolve_patch_index(idx, patches)
            return [p_obj, pos]
          end

          start = pos
          while pos < len && ident_char?(src[pos, 1])
            pos += 1
          end
          if pos == start
            raise ArgumentError, "Invalid patch identifier after '@' at pos #{pos}"
          end
          ident = src[start...pos]
          p_obj = resolve_patch_ident(ident, patches)
          [p_obj, pos]
        end

        def resolve_patch_index(idx, patches)
          if patches.is_a?(Array)
            cand = patches[idx]
            return to_patch_obj(cand) if cand
          elsif patches.is_a?(Hash)
            cand = patches[idx] || patches[idx.to_s]
            return to_patch_obj(cand) if cand
          end
          raise ArgumentError, "Unknown Synth patch index @#{idx}"
        end

        def resolve_patch_ident(ident, patches)
          sym = ident.to_sym
          if patches.is_a?(Hash)
            cand = patches[sym] || patches[ident]
            return to_patch_obj(cand) if cand
          end
          Synth.preset(sym)
        end

        def to_patch_obj(obj)
          return obj if obj.is_a?(FMPatch) || obj.is_a?(PSGPatch) || obj.is_a?(PCMPatch)
          Synth.preset(obj)
        end

        def velocity_to_float(v)
          return 0.001 if v <= 0
          (v.to_f / 15.0) ** 1.4
        end

        def skip_ws(src, pos)
          len = src.length
          while pos < len
            ch = src[pos, 1]
            break unless ch == " " || ch == "\t" || ch == "\r" || ch == "\n"
            pos += 1
          end
          pos
        end

        def digit_char?(c)
          c >= "0" && c <= "9"
        end

        def hex_char?(c)
          (c >= "0" && c <= "9") || (c >= "a" && c <= "f") || (c >= "A" && c <= "F")
        end

        def ident_char?(c)
          (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || (c >= "0" && c <= "9") || c == "_"
        end

        def read_optional_int(src, pos, default_val)
          len = src.length
          start = pos
          while pos < len && digit_char?(src[pos, 1])
            pos += 1
          end
          return [default_val, pos] if pos == start
          [src[start...pos].to_i, pos]
        end

        def read_required_int(src, pos, label)
          len = src.length
          start = pos
          while pos < len && digit_char?(src[pos, 1])
            pos += 1
          end
          if pos == start
            raise ArgumentError, "Expected integer for MML #{label} at pos #{pos}"
          end
          [src[start...pos].to_i, pos]
        end

        def read_signed_int(src, pos, label)
          len = src.length
          sign = 1
          if pos < len
            c = src[pos, 1]
            if c == "-"
              sign = -1
              pos += 1
            elsif c == "+"
              pos += 1
            end
          end
          val, pos = read_required_int(src, pos, label)
          [val * sign, pos]
        end

        def read_int_literal(src, pos, label)
          pos = skip_ws(src, pos)
          len = src.length
          if pos < len && src[pos, 1] == "$"
            pos += 1
            start = pos
            while pos < len && hex_char?(src[pos, 1])
              pos += 1
            end
            raise ArgumentError, "Expected hex digits for #{label} at pos #{pos}" if pos == start
            return [src[start...pos].to_i(16), pos]
          end
          if pos + 1 < len && src[pos, 2].downcase == "0x"
            pos += 2
            start = pos
            while pos < len && hex_char?(src[pos, 1])
              pos += 1
            end
            raise ArgumentError, "Expected hex digits for #{label} at pos #{pos}" if pos == start
            return [src[start...pos].to_i(16), pos]
          end
          read_required_int(src, pos, label)
        end
      end
    end
  end
end
