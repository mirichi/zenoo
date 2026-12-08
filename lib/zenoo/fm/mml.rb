# frozen_string_literal: true

module Zenoo
  module FM
    # YM2151 (OPM) 向け MML (Music Macro Language) コンパイラ
    # MML テキストを FM.render_events 用の共通イベント配列へ変換する。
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

      PAN_TABLE = {
        0 => :mute,
        1 => :left,
        2 => :right,
        3 => :center,
        "L" => :left,
        "R" => :right,
        "C" => :center,
        "M" => :mute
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

        def parse_tracks(source)
          if source.is_a?(Array)
            if source.length > 8
              raise ArgumentError, "MML supports at most 8 channels (got #{source.length})"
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
            auto_n = false
            source.each do |k, v|
              ch = parse_channel_key(k)
              res << [ch, strip_comments(v.to_s), auto_n]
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
            ch_bufs = Array.new(8) { +"" }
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
            while ch < 8
              unless ch_bufs[ch].strip.empty?
                res << [ch, ch_bufs[ch], false]
              end
              ch += 1
            end
            return res
          end

          joined = clean_lines.join("\n")
          parts = joined.split(";")
          if parts.length > 8
            raise ArgumentError, "MML ';' track count exceeds 8 channels (got #{parts.length})"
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
            if k < 0 || k > 7
              raise ArgumentError, "Invalid MML channel index: #{k} (must be 0..7)"
            end
            return k
          end
          s = k.to_s.strip.upcase
          if s.length == 1 && s >= "A" && s <= "H"
            return s.getbyte(0) - 65
          end
          if s.start_with?("CH") && s.length == 3
            d = s.getbyte(2) - 48
            return d if d >= 0 && d <= 7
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

        # 行頭の "A ..." .. "H ..." または "CH0: ..." .. "CH7: ..." を検出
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

          # CH0: .. CH7:
          up = s.upcase
          if up.start_with?("CH") && s.length >= 4
            b2 = up.getbyte(2)
            b3 = up.getbyte(3)
            if b2 >= 48 && b2 <= 55 && b3 == 58
              return [b2 - 48, s[4..-1].to_s]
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
              dp = default_patch || Patch.new(name: "MML Init")
              ag = dp.noise_enable || dp.pmd > 0 || dp.amd > 0
              uses_noise = true if dp.noise_enable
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
              # 直後の空白を飛ばして数字・ドットのみなら同音高延長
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
              ag = p_obj.noise_enable || p_obj.pmd > 0 || p_obj.amd > 0
              uses_noise = true if p_obj.noise_enable
              events << { type: :patch, time: cur_time, ch: ch, patch: p_obj, apply_global: ag }
              patch_loaded = true
              next
            end

            # パン p0..3 / pL / pR / pC
            if lc == "p"
              ensure_patch_loaded.call
              pos += 1
              if pos < len && digit_char?(src[pos, 1])
                pv, pos = read_required_int(src, pos, "p (pan)")
                pan_sym = PAN_TABLE[pv]
                raise ArgumentError, "MML pan index must be 0..3 (got #{pv})" unless pan_sym
              elsif pos < len
                pc = src[pos, 1].upcase
                pan_sym = PAN_TABLE[pc]
                raise ArgumentError, "Invalid MML pan value '#{pc}' at pos #{pos}" unless pan_sym
                pos += 1
              else
                raise ArgumentError, "Missing value after MML 'p' command"
              end
              events << { type: :pan, time: cur_time, ch: ch, pan: pan_sym }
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

          # 単一トラック＆チャンネル未指定でノイズ音色を使用する場合は ch7 (HWノイズ) へ移す
          if auto_noise_ch && uses_noise && ch != 7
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
            # デフォルト長指定に対する追加ドット (例: c.)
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
          raise ArgumentError, "Unknown FM patch index @#{idx}"
        end

        def resolve_patch_ident(ident, patches)
          sym = ident.to_sym
          if patches.is_a?(Hash)
            cand = patches[sym] || patches[ident]
            return to_patch_obj(cand) if cand
          end
          FM.preset(sym)
        end

        def to_patch_obj(obj)
          return obj if obj.is_a?(Patch)
          FM.preset(obj)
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
