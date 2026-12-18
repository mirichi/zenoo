# frozen_string_literal: true

require 'zlib'
require 'stringio'
require_relative '../lib/zenoo'
require 'zenoo/ext/ui'
require 'zenoo/ext/synth'

# ==============================================================================
# YM2151 + SegaPCM VGZ / VGM Player (CRuby Sample using Zenoo::Synth)
#
# Zenoo 本体の機能ではなく、examples/ 内で完結する CRuby 専用サンプルです。
# - VGZ (gzip 圧縮) / VGM (非圧縮) をパースし、
#   1) YM2151 (0x54) レジスタ書込を `{ type: :reg }` イベントへ変換
#   2) SegaPCM ROM ブロック (0x67 type 0x80) + RAM 書込 (0xC0) をステレオ PCM へ
#      デコードし、`Synth::PCMPatch.from_pcm` で YM2151 と同期再生
# - 使い方:
#     ruby examples/demo_vgz_player.rb                  # 内蔵デモ VGZ を再生
#     ruby examples/demo_vgz_player.rb path/to/song.vgz # 指定した VGZ / VGM を再生
# ==============================================================================
module Ym2151VgmParser
  DEFAULT_CLOCK = 3_579_545.0
  SAMPLE_RATE   = 44_100.0
  SEMI_TO_KC    = [0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14].freeze
  OP_REG_OFFS   = [0x00, 0x10, 0x08, 0x18].freeze
  PAN_TO_RL     = { mute: 0x00, left: 0x40, right: 0x80, center: 0xC0 }.freeze

  module_function

  # ファイルパスから VGZ / VGM を読み込んでパースする
  def load_file(path)
    clean_path = path.to_s.strip
    if (clean_path.start_with?('"') && clean_path.end_with?('"')) ||
       (clean_path.start_with?("'") && clean_path.end_with?("'"))
      clean_path = clean_path[1..-2]
    end
    raise ArgumentError, "File path is empty" if clean_path.empty?
    raise ArgumentError, "File not found: #{clean_path}" unless File.exist?(clean_path)

    raw = File.binread(clean_path)
    parse_bytes(raw, source_name: File.basename(clean_path))
  end

  # バイナリ列（VGZ または VGM）をパースしてメタ情報と Synth イベント配列を返す
  def parse_bytes(raw_bytes, source_name: "in-memory")
    raise ArgumentError, "Empty input data" if raw_bytes.nil? || raw_bytes.empty?

    compressed = raw_bytes.bytesize >= 2 &&
                 raw_bytes.getbyte(0) == 0x1F &&
                 raw_bytes.getbyte(1) == 0x8B

    data = if compressed
             decompress_gzip(raw_bytes)
           else
             raw_bytes
           end.b

    if data.bytesize < 0x40 || data.byteslice(0, 4) != "Vgm "
      raise ArgumentError, "Not a valid VGM/VGZ file (missing 'Vgm ' header)"
    end

    eof_offset    = read_u32(data, 0x04)
    eof_end       = eof_offset > 0 ? [0x04 + eof_offset, data.bytesize].min : data.bytesize
    version       = read_u32(data, 0x08)
    version_str   = format("%d.%02x", version >> 8, version & 0xFF)
    gd3_offset    = read_u32(data, 0x14)
    total_samples = read_u32(data, 0x18)
    loop_offset   = read_u32(data, 0x1C)
    loop_samples  = read_u32(data, 0x20)
    rate          = read_u32(data, 0x24)

    raw_clock = version >= 0x110 ? read_u32(data, 0x30) : 0
    dual_chip = (raw_clock & 0x4000_0000) != 0
    ym2151_clock = raw_clock & 0x3FFF_FFFF
    has_ym2151 = ym2151_clock > 0
    clock = has_ym2151 ? ym2151_clock.to_f : DEFAULT_CLOCK

    vgm_data_offset = version >= 0x150 ? read_u32(data, 0x34) : 0
    data_start = (version >= 0x150 && vgm_data_offset > 0) ? (0x34 + vgm_data_offset) : 0x40
    if data_start >= eof_end
      raise ArgumentError, "Invalid VGM data offset (0x#{data_start.to_s(16)})"
    end

    segapcm_clock = 0.0
    segapcm_intf = 0
    has_segapcm = false
    if version >= 0x151 && data_start > 0x3C
      raw_spcm_clock = read_u32(data, 0x38)
      spcm_hz = raw_spcm_clock & 0x3FFF_FFFF
      if spcm_hz > 0
        segapcm_clock = spcm_hz.to_f
        has_segapcm = true
      end
      segapcm_intf = read_u32(data, 0x3C)
    end

    loop_abs = loop_offset > 0 ? (0x1C + loop_offset) : nil
    gd3 = parse_gd3(data, gd3_offset)

    events = []
    segapcm_rom = (+"").b
    segapcm_events = []
    pos = data_start
    sample_pos = 0
    loop_start_sample = nil
    wait_62 = 735
    wait_63 = 882
    ym2151_writes = 0
    segapcm_writes = 0
    segapcm_blocks = 0
    skipped_chip_writes = 0
    skipped_blocks = 0

    while pos < eof_end
      if loop_abs && loop_start_sample.nil? && pos >= loop_abs
        loop_start_sample = sample_pos
      end

      cmd = data.getbyte(pos)
      break if cmd.nil?

      case cmd
      when 0x54 # YM2151 (OPM) write: 0x54 aa dd
        break if pos + 2 >= eof_end

        aa = data.getbyte(pos + 1)
        dd = data.getbyte(pos + 2)
        events << { type: :reg, time: sample_pos / SAMPLE_RATE, addr: aa, data: dd }
        ym2151_writes += 1
        pos += 3
      when 0x61 # Wait n samples (uint16 LE)
        break if pos + 2 >= eof_end

        n = read_u16(data, pos + 1)
        sample_pos += n
        pos += 3
      when 0x62 # Wait 735 samples (1/60s)
        sample_pos += wait_62
        pos += 1
      when 0x63 # Wait 882 samples (1/50s)
        sample_pos += wait_63
        pos += 1
      when 0x64 # Override wait length (VGM 1.71)
        break if pos + 3 >= eof_end

        cc = data.getbyte(pos + 1)
        nn = read_u16(data, pos + 2)
        wait_62 = nn if cc == 0x62
        wait_63 = nn if cc == 0x63
        pos += 4
      when 0x66 # End of sound data
        break
      when 0x67 # Data block: 0x67 0x66 tt <u32 size> <bytes>
        break if pos + 6 >= eof_end

        block_type = data.getbyte(pos + 2)
        block_size = read_u32(data, pos + 3)
        if block_type == 0x80 && block_size >= 8 && pos + 7 + block_size <= eof_end
          rom_size = read_u32(data, pos + 7)
          start_addr = read_u32(data, pos + 11)
          chunk_len = block_size - 8
          needed = [segapcm_rom.bytesize, rom_size, start_addr + chunk_len].max
          if needed > segapcm_rom.bytesize
            segapcm_rom << ("\x80".b * (needed - segapcm_rom.bytesize))
          end
          if chunk_len > 0
            segapcm_rom[start_addr, chunk_len] = data.byteslice(pos + 15, chunk_len)
          end
          segapcm_blocks += 1
        else
          skipped_blocks += 1
        end
        pos += 7 + block_size
      when 0x68 # PCM RAM write (12 bytes)
        break if pos + 11 >= eof_end

        skipped_chip_writes += 1
        pos += 12
      when 0x70..0x7F # Wait (n+1) samples
        sample_pos += (cmd & 0x0F) + 1
        pos += 1
      when 0x80..0x8F # YM2612 DAC write + wait n samples
        sample_pos += (cmd & 0x0F)
        skipped_chip_writes += 1
        pos += 1
      when 0x30..0x3F, 0x4F, 0x50
        skipped_chip_writes += 1
        pos += 2
      when 0x40..0x4E
        skipped_chip_writes += 1
        pos += (version >= 0x160 ? 3 : 2)
      when 0x51..0x53, 0x55..0x5F
        skipped_chip_writes += 1
        pos += 3
      when 0x90, 0x91, 0x95
        skipped_chip_writes += 1
        pos += 5
      when 0x92
        skipped_chip_writes += 1
        pos += 6
      when 0x93
        skipped_chip_writes += 1
        pos += 11
      when 0x94
        skipped_chip_writes += 1
        pos += 2
      when 0xA0..0xBF
        skipped_chip_writes += 1
        pos += 3
      when 0xC0 # SegaPCM RAM write: 0xC0 aaaa dd
        break if pos + 3 >= eof_end

        off = read_u16(data, pos + 1) & 0x07FF
        val = data.getbyte(pos + 3)
        if has_segapcm || !segapcm_rom.empty?
          segapcm_events << [sample_pos, off, val]
          segapcm_writes += 1
        else
          skipped_chip_writes += 1
        end
        pos += 4
      when 0xC1..0xDF
        skipped_chip_writes += 1
        pos += 4
      when 0xE0..0xFF
        skipped_chip_writes += 1
        pos += 5
      else
        raise ArgumentError, format("Unsupported VGM command 0x%02X at offset 0x%X", cmd, pos)
      end
    end

    final_samples = sample_pos > 0 ? sample_pos : total_samples
    duration = final_samples / SAMPLE_RATE
    if loop_start_sample.nil? && loop_samples > 0 && final_samples >= loop_samples
      loop_start_sample = final_samples - loop_samples
    end
    loop_start = loop_start_sample ? (loop_start_sample / SAMPLE_RATE) : nil
    loop_end = loop_start ? duration : nil

    {
      source_name: source_name,
      compressed: compressed,
      version_str: version_str,
      clock: clock,
      has_ym2151: has_ym2151,
      dual_chip: dual_chip,
      rate: rate,
      total_samples: final_samples,
      duration: duration,
      loop_start: loop_start,
      loop_end: loop_end,
      loop_start_sample: loop_start_sample,
      ym2151_writes: ym2151_writes,
      has_segapcm: has_segapcm || (segapcm_writes > 0 && !segapcm_rom.empty?),
      segapcm_clock: segapcm_clock > 0.0 ? segapcm_clock : 4_000_000.0,
      segapcm_intf: segapcm_intf,
      segapcm_rom: segapcm_rom,
      segapcm_blocks: segapcm_blocks,
      segapcm_writes: segapcm_writes,
      segapcm_events: segapcm_events,
      skipped_chip_writes: skipped_chip_writes,
      skipped_blocks: skipped_blocks,
      gd3: gd3,
      events: events
    }
  end

  # デモ用の YM2151 + SegaPCM VGZ バイナリをオンメモリ生成する
  def build_demo_vgz
    stream = (+"").b
    sample_pos = 0

    # --- SegaPCM 8-bit ドラム ROM (Kick / Snare / HiHat, 256B ページ境界配置) ---
    rom = ("\x80".b) * 0x3000
    spcm_sr = 31_250.0

    # Kick: 0x0000..0x0EFF (3840 samples)
    phase = 0.0
    i = 0
    while i < 0x0F00
      t = i / spcm_sr
      freq = 44.0 + 135.0 * Math.exp(-t * 36.0)
      phase += freq / spcm_sr
      env = Math.exp(-t * 16.0)
      s = Math.sin(phase * Math::PI * 2.0) * env
      s = (s * 1.35).clamp(-1.0, 1.0)
      rom.setbyte(i, (128.0 + s * 118.0).round.clamp(0, 255))
      i += 1
    end

    # Snare: 0x1000..0x1EFF (3840 samples)
    lfsr = 0x5A3D
    phase = 0.0
    i = 0
    while i < 0x0F00
      t = i / spcm_sr
      phase += 190.0 / spcm_sr
      bit = ((lfsr >> 0) ^ (lfsr >> 2) ^ (lfsr >> 3) ^ (lfsr >> 5)) & 1
      lfsr = (lfsr >> 1) | (bit << 15)
      noise = ((lfsr & 1) == 1) ? 1.0 : -1.0
      body = Math.sin(phase * Math::PI * 2.0) * Math.exp(-t * 28.0)
      s = body * 0.45 + noise * Math.exp(-t * 19.0) * 0.65
      rom.setbyte(0x1000 + i, (128.0 + s.clamp(-1.0, 1.0) * 116.0).round.clamp(0, 255))
      i += 1
    end

    # HiHat: 0x2000..0x27FF (2048 samples)
    lfsr = 0x71B9
    prev_n = 0.0
    i = 0
    while i < 0x0800
      t = i / spcm_sr
      bit = ((lfsr >> 0) ^ (lfsr >> 1) ^ (lfsr >> 4) ^ (lfsr >> 7)) & 1
      lfsr = (lfsr >> 1) | (bit << 15)
      n = ((lfsr & 1) == 1) ? 1.0 : -1.0
      hp = (n - prev_n) * 0.5
      prev_n = n
      s = hp * Math.exp(-t * 48.0)
      rom.setbyte(0x2000 + i, (128.0 + s.clamp(-1.0, 1.0) * 110.0).round.clamp(0, 255))
      i += 1
    end

    # SegaPCM ROM データブロック (0x67 0x66 0x80)
    stream << [0x67, 0x66, 0x80, 8 + rom.bytesize, rom.bytesize, 0].pack('CCCVVV')
    stream << rom

    emit_reg = lambda do |addr, val|
      stream << [0x54, addr & 0xFF, val & 0xFF].pack('CCC')
    end

    emit_spcm = lambda do |off, val|
      stream << [0xC0, off & 0x07FF, val & 0xFF].pack('CvC')
    end

    emit_spcm_hit = lambda do |ch, start_page, end_page, delta: 0xFF, vol_l: 0x70, vol_r: 0x70|
      base = (ch & 15) << 3
      emit_spcm.call(base + 0x86, 0x01) # disable first
      emit_spcm.call(base + 0x02, vol_l)
      emit_spcm.call(base + 0x03, vol_r)
      emit_spcm.call(base + 0x04, 0x00)
      emit_spcm.call(base + 0x05, start_page)
      emit_spcm.call(base + 0x06, end_page)
      emit_spcm.call(base + 0x07, delta)
      emit_spcm.call(base + 0x84, 0x00)
      emit_spcm.call(base + 0x85, start_page)
      emit_spcm.call(base + 0x86, 0x02) # enable, non-looping, bank 0
    end

    emit_wait = lambda do |samples|
      rem = samples.to_i
      while rem > 0
        if rem == 735
          stream << [0x62].pack('C')
          rem = 0
        elsif rem == 882
          stream << [0x63].pack('C')
          rem = 0
        elsif rem <= 16
          stream << [0x70 + rem - 1].pack('C')
          rem = 0
        else
          chunk = rem > 65_535 ? 65_535 : rem
          stream << [0x61, chunk].pack('Cv')
          rem -= chunk
        end
      end
      sample_pos += samples.to_i
    end

    emit_patch = lambda do |ch, patch, apply_global: false|
      rl = PAN_TO_RL[patch.pan] || 0xC0
      emit_reg.call(0x20 + ch, rl | ((patch.fb & 7) << 3) | (patch.alg & 7))
      emit_reg.call(0x38 + ch, ((patch.pms & 7) << 4) | (patch.ams & 3))

      ops = patch.operators
      op_idx = 0
      while op_idx < 4
        o = ops[op_idx]
        off = OP_REG_OFFS[op_idx] + ch
        emit_reg.call(0x40 + off, ((o.dt1 & 7) << 4) | (o.mul & 15))
        emit_reg.call(0x60 + off, o.tl & 127)
        emit_reg.call(0x80 + off, ((o.ks & 3) << 6) | (o.ar & 31))
        emit_reg.call(0xA0 + off, ((o.ams_en & 1) << 7) | (o.d1r & 31))
        emit_reg.call(0xC0 + off, ((o.dt2 & 3) << 6) | (o.d2r & 31))
        emit_reg.call(0xE0 + off, ((o.d1l & 15) << 4) | (o.rr & 15))
        op_idx += 1
      end

      if apply_global
        emit_reg.call(0x18, patch.lfo_freq & 255)
        emit_reg.call(0x19, 0x80 | (patch.pmd & 127))
        emit_reg.call(0x19, patch.amd & 127)
        emit_reg.call(0x1B, patch.lfo_wave & 3)
        emit_reg.call(0x0F, patch.noise_enable ? (0x80 | (patch.noise_freq & 31)) : 0x00)
      end
    end

    emit_note = lambda do |ch, midi|
      kc, kf = midi_to_kc_kf(midi)
      emit_reg.call(0x28 + ch, kc)
      emit_reg.call(0x30 + ch, kf << 2)
      emit_reg.call(0x08, 0x78 | (ch & 7))
    end

    emit_off = lambda do |ch|
      emit_reg.call(0x08, ch & 7)
    end

    # 音色初期化 (FM0..FM3)
    emit_patch.call(0, Synth.preset(:lead_saw), apply_global: true)
    emit_patch.call(1, Synth.preset(:synth_brass))
    emit_patch.call(2, Synth.preset(:slap_bass))
    emit_patch.call(3, Synth.preset(:epiano))

    step_samples = 5145 # 16分音符相当 (約128.57 BPM, 735 * 7)

    # イントロ 1小節 (16 steps)
    intro_lead = [69, nil, 72, nil, 76, nil, 79, nil, 76, nil, 72, nil, 74, nil, 76, nil]
    intro_bass = [45, nil, 45, nil, 45, nil, 57, nil, 45, nil, 45, nil, 43, nil, 45, nil]
    step = 0
    while step < 16
      if intro_lead[step]
        emit_off.call(0)
        emit_note.call(0, intro_lead[step])
      end
      if intro_bass[step]
        emit_off.call(2)
        emit_note.call(2, intro_bass[step])
      end
      if step == 12 || step == 14
        emit_spcm_hit.call(1, 0x10, 0x1E, vol_l: 0x64, vol_r: 0x64) # Snare fill
      elsif (step & 1) == 0
        emit_spcm_hit.call(2, 0x20, 0x27, vol_l: 0x3A, vol_r: 0x4E) # HiHat
      end
      emit_wait.call(step_samples)
      step += 1
    end
    emit_off.call(0)
    emit_off.call(2)

    # ループ開始点記録
    loop_stream_offset = stream.bytesize
    loop_start_sample = sample_pos

    # メインループ 4小節 (64 steps): Am -> F -> G -> E7
    lead_seq = [
      76, nil, 79, nil, 81, nil, 83, nil, 84, nil, 83, 81, 79, nil, 76, nil,
      77, nil, nil, 76, 74, nil, 72, nil, 69, nil, 72, nil, 76, nil, nil, nil,
      74, nil, nil, 72, 71, nil, 67, nil, 71, nil, 74, nil, 79, nil, nil, nil,
      76, nil, 74, 72, 71, nil, 68, nil, 71, nil, 76, nil, 79, nil, 76, nil
    ]
    bass_roots = [45, 41, 43, 40] # A2, F2, G2, E2
    pad_chords = [
      [69, 72, 76], # Am
      [65, 69, 72], # F
      [67, 71, 74], # G
      [64, 68, 71]  # E
    ]

    step = 0
    while step < 64
      bar = step >> 4
      pos_in_bar = step & 15

      # FM0: メロディ
      note = lead_seq[step]
      if note
        emit_off.call(0)
        emit_note.call(0, note)
      elsif pos_in_bar == 14 && (bar == 1 || bar == 2)
        emit_off.call(0)
      end

      # FM1: ブラス・コードバッキング (1拍目 & 3拍目裏)
      if pos_in_bar == 0 || pos_in_bar == 10
        emit_off.call(1)
        emit_note.call(1, pad_chords[bar][1])
      elsif pos_in_bar == 6 || pos_in_bar == 14
        emit_off.call(1)
      end

      # FM2: オクターブベース
      root = bass_roots[bar]
      if (step & 1) == 0
        emit_off.call(2)
        emit_note.call(2, (pos_in_bar & 2) == 0 ? root : (root + 12))
      end

      # FM3: 16分アルペジオ
      arp_notes = pad_chords[bar]
      if (step & 1) == 0
        emit_off.call(3)
        emit_note.call(3, arp_notes[(step >> 1) % 3])
      end

      # SegaPCM: Kick (ch0), Snare (ch1), HiHat (ch2)
      if pos_in_bar == 0 || pos_in_bar == 8 || pos_in_bar == 10
        emit_spcm_hit.call(0, 0x00, 0x0E, vol_l: 0x74, vol_r: 0x74)
      end
      if pos_in_bar == 4 || pos_in_bar == 12
        emit_spcm_hit.call(1, 0x10, 0x1E, vol_l: 0x6A, vol_r: 0x6A)
      end
      if (step & 1) == 0
        emit_spcm_hit.call(2, 0x20, 0x27, vol_l: 0x36, vol_r: 0x4C)
      end

      emit_wait.call(step_samples)
      step += 1
    end

    stream << [0x66].pack('C') # End of sound data

    # GD3 タグ生成
    gd3_fields = [
      "Crimson Horizon (YM2151 + SegaPCM)",
      "",
      "Zenoo VGZ Player Sample",
      "",
      "YM2151 (OPM) + SegaPCM",
      "",
      "Zenoo Synth",
      "",
      "2026",
      "Generated in Ruby",
      "Built-in 4ch YM2151 + SegaPCM 3ch drums VGM/VGZ test stream"
    ]
    gd3_body = (+"").b
    gd3_fields.each do |txt|
      gd3_body << txt.encode("UTF-16LE").b
      gd3_body << "\x00\x00".b
    end
    gd3_chunk = +"Gd3 ".b
    gd3_chunk << [0x0000_0100, gd3_body.bytesize].pack('VV')
    gd3_chunk << gd3_body

    # VGM v1.51 ヘッダ構築 (0x40 bytes, SegaPCM 4MHz + BANK_256 | BANK_MASK7)
    data_start = 0x40
    gd3_abs = data_start + stream.bytesize
    eof_end = gd3_abs + gd3_chunk.bytesize
    loop_abs = data_start + loop_stream_offset
    loop_samples = sample_pos - loop_start_sample

    header = ("\x00".b) * 0x40
    header[0, 4] = "Vgm ".b
    header[0x04, 4] = [eof_end - 0x04].pack('V')
    header[0x08, 4] = [0x0000_0151].pack('V')
    header[0x14, 4] = [gd3_abs - 0x14].pack('V')
    header[0x18, 4] = [sample_pos].pack('V')
    header[0x1C, 4] = [loop_abs - 0x1C].pack('V')
    header[0x20, 4] = [loop_samples].pack('V')
    header[0x24, 4] = [60].pack('V')
    header[0x30, 4] = [3_579_545].pack('V')
    header[0x34, 4] = [data_start - 0x34].pack('V')
    header[0x38, 4] = [4_000_000].pack('V')
    header[0x3C, 4] = [0x0070_000B].pack('V')

    vgm_bytes = header + stream + gd3_chunk

    out = StringIO.new((+"").b)
    gz = Zlib::GzipWriter.new(out)
    gz.write(vgm_bytes)
    gz.close
    out.string
  end

  # 指定時刻時点の YM2151 レジスタ状態をイベント先頭から再現し、整形テキストを返す
  def dump_regs_at(meta, cur_time)
    regs = Array.new(256, 0)
    pmd = 0
    amd = 0
    lfo_reset = 0
    key_on = Array.new(8, 0)

    t_limit = cur_time.to_f
    events = meta[:events]
    i = 0
    len = events.length
    while i < len
      ev = events[i]
      break if ev[:time] > t_limit

      if ev[:type] == :reg
        a = ev[:addr] & 0xFF
        d = ev[:data] & 0xFF
        regs[a] = d
        if a == 0x01
          lfo_reset = (d & 0x02) != 0 ? 1 : 0
        elsif a == 0x08
          key_on[d & 7] = (d >> 3) & 0x0F
        elsif a == 0x19
          if (d & 0x80) != 0
            pmd = d & 0x7F
          else
            amd = d & 0x7F
          end
        end
      end
      i += 1
    end

    lines = []
    lines << format(
      "File: %s | Time: %.2fs | Clock: %dHz | Dual: %s",
      meta[:source_name], t_limit, meta[:clock].to_i, meta[:dual_chip]
    )
    lines << format(
      "LFO: freq=0x%02X wave=%d pmd=%d amd=%d reset=%d | Noise(0x0F): en=%d freq=%d",
      regs[0x18], regs[0x1B] & 3, pmd, amd, lfo_reset,
      (regs[0x0F] & 0x80) != 0 ? 1 : 0, regs[0x0F] & 0x1F
    )

    op_defs = [["M1", 0x00], ["C1", 0x10], ["M2", 0x08], ["C2", 0x18]]
    ch = 0
    while ch < 8
      r20 = regs[0x20 + ch]
      r28 = regs[0x28 + ch]
      r30 = regs[0x30 + ch]
      r38 = regs[0x38 + ch]
      lines << format(
        "FM%d: RL=%d FB=%d ALG=%d KC=0x%02X KF=%d PMS=%d AMS=%d KON=0x%X",
        ch, (r20 >> 6) & 3, (r20 >> 3) & 7, r20 & 7,
        r28 & 0x7F, (r30 >> 2) & 0x3F, (r38 >> 4) & 7, r38 & 3, key_on[ch]
      )
      op_defs.each do |op_name, op_off|
        slot = op_off + ch
        r40 = regs[0x40 + slot]
        r60 = regs[0x60 + slot]
        r80 = regs[0x80 + slot]
        rA0 = regs[0xA0 + slot]
        rC0 = regs[0xC0 + slot]
        rE0 = regs[0xE0 + slot]
        lines << format(
          "  %-2s: MUL=%2d DT1=%d DT2=%d TL=%3d KS=%d AR=%2d D1R=%2d D1L=%2d D2R=%2d RR=%2d AMS_EN=%d",
          op_name, r40 & 0x0F, (r40 >> 4) & 7, (rC0 >> 6) & 3, r60 & 0x7F,
          (r80 >> 6) & 3, r80 & 0x1F, rA0 & 0x1F, (rE0 >> 4) & 0x0F,
          rC0 & 0x1F, rE0 & 0x0F, (rA0 >> 7) & 1
        )
      end
      ch += 1
    end

    lines.join("\n")
  end

  def decompress_gzip(raw_bytes)
    gz = Zlib::GzipReader.new(StringIO.new(raw_bytes))
    data = gz.read
    gz.close
    data
  rescue Zlib::Error => e
    raise ArgumentError, "Failed to decompress VGZ (gzip): #{e.message}"
  end

  def read_u16(data, offset)
    data.byteslice(offset, 2).unpack1('v')
  end

  def read_u32(data, offset)
    data.byteslice(offset, 4).unpack1('V')
  end

  def midi_to_kc_kf(midi_note)
    rel = midi_note.to_f - 13.0
    rel = 0.0 if rel < 0.0
    max_rel = 7.0 * 12.0 + 11.0 + 63.0 / 64.0
    rel = max_rel if rel > max_rel
    total_64 = (rel * 64.0).round
    semi_total = total_64 >> 6
    kf = total_64 & 63
    oct = semi_total / 12
    semi = semi_total % 12
    oct = 7 if oct > 7
    kc = (oct << 4) | SEMI_TO_KC[semi]
    [kc, kf]
  end

  def parse_gd3(data, gd3_offset)
    empty = {
      track_en: "", track_jp: "", game_en: "", game_jp: "",
      system_en: "", system_jp: "", author_en: "", author_jp: "",
      release_date: "", ripper: "", notes: ""
    }
    return empty if gd3_offset <= 0

    gd3_abs = 0x14 + gd3_offset
    return empty if gd3_abs + 12 > data.bytesize
    return empty unless data.byteslice(gd3_abs, 4) == "Gd3 "

    payload_len = read_u32(data, gd3_abs + 8)
    max_len = data.bytesize - (gd3_abs + 12)
    payload_len = max_len if payload_len > max_len
    return empty if payload_len <= 0

    fields = []
    start_pos = gd3_abs + 12
    end_pos = start_pos + payload_len
    cur = start_pos

    while fields.length < 11 && cur + 1 < end_pos
      term = cur
      while term + 1 < end_pos
        if data.getbyte(term) == 0 && data.getbyte(term + 1) == 0
          break
        end
        term += 2
      end
      raw_u16 = data.byteslice(cur, term - cur)
      str = raw_u16.force_encoding("UTF-16LE").encode("UTF-8", invalid: :replace, undef: :replace)
      fields << str
      cur = term + 2
    end
    while fields.length < 11
      fields << ""
    end

    {
      track_en: fields[0],
      track_jp: fields[1],
      game_en: fields[2],
      game_jp: fields[3],
      system_en: fields[4],
      system_jp: fields[5],
      author_en: fields[6],
      author_jp: fields[7],
      release_date: fields[8],
      ripper: fields[9],
      notes: fields[10]
    }
  end
end

# ==============================================================================
# SegaPCM (315-5218) デコーダ -> Zenoo::Synth::PCMPatch.from_pcm
# ==============================================================================
module SegaPcmRenderer
  module_function

  # パース済み VGM データから SegaPCM のステレオ波形を生成し PCMPatch を返す
  def render_patch(parsed)
    return nil if parsed[:segapcm_writes].to_i <= 0 || parsed[:segapcm_rom].empty?

    spcm_sr = (parsed[:segapcm_clock].to_f / 128.0).round
    spcm_sr = 8000 if spcm_sr < 8000

    intf = parsed[:segapcm_intf].to_i
    bankshift = intf & 0xFF
    bankshift = 12 if bankshift == 0
    bankmask = (intf >> 16) & 0xFF
    bankmask = 0x70 if bankmask == 0

    rom_bytes = parsed[:segapcm_rom]
    rom_size = rom_bytes.bytesize
    rgnmask = 1
    while rgnmask < rom_size
      rgnmask <<= 1
    end
    rgnmask -= 1

    rom_f = Array.new(rom_size)
    i = 0
    while i < rom_size
      rom_f[i] = (rom_bytes.getbyte(i) - 128) / 128.0
      i += 1
    end

    total_frames = ((parsed[:total_samples].to_f / 44_100.0) * spcm_sr).round
    total_frames = 1 if total_frames < 1
    out = Array.new(total_frames * 2, 0.0)

    ram = Array.new(0x800, 0xFF)
    low = Array.new(16, 0)
    gain_scale = 1.0 / (127.0 * 4.0)

    cur_f = 0
    events = parsed[:segapcm_events]
    ev_i = 0
    ev_len = events.length
    while ev_i < ev_len
      ev = events[ev_i]
      target_f = ((ev[0].to_f / 44_100.0) * spcm_sr).to_i
      target_f = cur_f if target_f < cur_f
      target_f = total_frames if target_f > total_frames

      if target_f > cur_f
        render_span(out, cur_f, target_f, ram, low, rom_f, rom_size, rgnmask, bankmask, bankshift, gain_scale)
        cur_f = target_f
      end

      off = ev[1]
      val = ev[2]
      if off < 0x100 && (off & 0x87) == 0x86
        if (ram[off] & 1) != 0 && (val & 1) == 0
          low[(off & 0x7F) >> 3] = 0
        end
      end
      ram[off] = val
      ev_i += 1
    end

    if cur_f < total_frames
      render_span(out, cur_f, total_frames, ram, low, rom_f, rom_size, rgnmask, bankmask, bankshift, gain_scale)
    end

    n_samples = out.length
    i = 0
    while i < n_samples
      v = out[i]
      if v > 1.0
        out[i] = 1.0
      elsif v < -1.0
        out[i] = -1.0
      end
      i += 1
    end

    packed = out.pack('e*')
    has_loop = !parsed[:loop_start_sample].nil?
    ls_frame = has_loop ? ((parsed[:loop_start_sample].to_f / 44_100.0) * spcm_sr).round : 0
    ls_frame = 0 if ls_frame < 0 || ls_frame >= total_frames

    Synth::PCMPatch.from_pcm(
      packed,
      channels: 2,
      sample_rate: spcm_sr,
      name: "SegaPCM",
      loop: has_loop,
      loop_start: ls_frame,
      loop_end: total_frames,
      one_shot: !has_loop,
      attack: 0.0,
      release: 0.005,
      volume: 1.0
    )
  end

  def render_span(out, from_f, to_f, ram, low, rom_f, rom_size, rgnmask, bankmask, bankshift, gain_scale)
    end_idx = to_f << 1
    ch = 0
    while ch < 16
      base = ch << 3
      flags = ram[base + 0x86]
      if (flags & 1) == 0
        delta = ram[base + 0x07]
        vl = (ram[base + 0x02] & 0x7F) * gain_scale
        vr = (ram[base + 0x03] & 0x7F) * gain_scale
        end_hi = ram[base + 0x06] + 1
        no_loop = (flags & 2) != 0
        bank = (flags & bankmask) << bankshift
        addr = (ram[base + 0x85] << 16) | (ram[base + 0x84] << 8) | low[ch]

        idx = from_f << 1
        while idx < end_idx
          if (addr >> 16) == end_hi
            if no_loop
              ram[base + 0x86] = flags | 1
              break
            else
              addr = (ram[base + 0x05] << 16) | (ram[base + 0x04] << 8)
            end
          end

          rom_pos = (bank + (addr >> 8)) & rgnmask
          v = rom_pos < rom_size ? rom_f[rom_pos] : 0.0
          out[idx] += v * vl
          out[idx + 1] += v * vr

          addr += delta
          addr &= 0xFF_FFFF if (addr >> 16) != end_hi
          idx += 2
        end

        ram[base + 0x84] = (addr >> 8) & 0xFF
        ram[base + 0x85] = (addr >> 16) & 0xFF
        low[ch] = addr & 0xFF
      end
      ch += 1
    end
  end
end

# ==============================================================================
# UI アプリケーション (直接実行時のみ起動)
# ==============================================================================
if __FILE__ == $PROGRAM_NAME
  SAMPLE_RATE = 44_100
  WIN_W = 980
  WIN_H = 640

  def truncate_text(str, max_len = 54)
    s = str.to_s.strip
    return "(none)" if s.empty?
    s.length > max_len ? "#{s[0, max_len - 3]}..." : s
  end

  def pick_gd3_text(en_val, jp_val)
    en = en_val.to_s.strip
    return en unless en.empty?
    jp = jp_val.to_s.strip
    return jp unless jp.empty?
    "(none)"
  end

  current_player = nil
  current_meta   = nil
  bgm_loop       = true
  status_text      = "Ready"
  status_color     = [150, 225, 130]
  pending_load     = nil
  load_wait_frames = 0
  btn_copy_regs    = nil
  copy_regs_frames = 0

  stage = UI::Stage.new(width: WIN_W, height: WIN_H, theme: UI::Theme.new(:compact, padding: 8, gap: 5))

  tb_path          = nil
  lbl_state        = nil
  bar_progress     = nil
  btn_loop         = nil
  sl_tempo         = nil
  sl_spcm_vol      = nil
  mute_btns        = {}

  lbl_info_file    = nil
  lbl_info_fmt     = nil
  lbl_info_clock   = nil
  lbl_info_events  = nil
  lbl_info_spcm    = nil
  lbl_info_skipped = nil
  lbl_info_loop    = nil

  lbl_gd3_track    = nil
  lbl_gd3_game     = nil
  lbl_gd3_system   = nil
  lbl_gd3_author   = nil
  lbl_gd3_date     = nil

  refresh_info_labels = lambda do |meta|
    return unless meta
    lbl_info_file.text    = "File: #{truncate_text(meta[:source_name], 44)}"
    fmt_name              = meta[:compressed] ? "VGZ (gzip)" : "VGM (raw)"
    lbl_info_fmt.text     = "Format: #{fmt_name} | VGM v#{meta[:version_str]}"
    mhz                   = format("%.4f", meta[:clock] / 1_000_000.0)
    chip_note             = meta[:has_ym2151] ? (meta[:dual_chip] ? " [Dual-chip: ch0 only]" : "") : " [No YM2151 clock]"
    lbl_info_clock.text   = "YM2151 Clock: #{meta[:clock].to_i} Hz (#{mhz} MHz)#{chip_note}"
    lbl_info_events.text  = "YM2151 (0x54) writes: #{meta[:ym2151_writes]} events"
    if meta[:has_segapcm] && meta[:segapcm_writes] > 0
      spcm_mhz = format("%.2f", meta[:segapcm_clock] / 1_000_000.0)
      rom_kb   = (meta[:segapcm_rom].bytesize / 1024.0).round(1)
      lbl_info_spcm.text  = "SegaPCM: #{spcm_mhz}MHz | ROM #{rom_kb}KB | #{meta[:segapcm_writes]} writes"
      lbl_info_spcm.color = [130, 225, 215]
    else
      lbl_info_spcm.text  = "SegaPCM: None"
      lbl_info_spcm.color = [165, 178, 198]
    end
    lbl_info_skipped.text = "Skipped other chips: #{meta[:skipped_chip_writes]} cmds / #{meta[:skipped_blocks]} blocks"
    lbl_info_skipped.color = (meta[:skipped_chip_writes] > 0 || meta[:skipped_blocks] > 0) ? [245, 185, 95] : [175, 190, 210]
    loop_str = meta[:loop_start] ? format("%.2fs -> %.2fs", meta[:loop_start], meta[:loop_end]) : "None"
    lbl_info_loop.text = "Duration: #{format('%.2f', meta[:duration])}s | Loop: #{loop_str}"

    gd3 = meta[:gd3]
    lbl_gd3_track.text  = "Track:  #{truncate_text(pick_gd3_text(gd3[:track_en], gd3[:track_jp]), 44)}"
    lbl_gd3_game.text   = "Game:   #{truncate_text(pick_gd3_text(gd3[:game_en], gd3[:game_jp]), 44)}"
    lbl_gd3_system.text = "System: #{truncate_text(pick_gd3_text(gd3[:system_en], gd3[:system_jp]), 44)}"
    lbl_gd3_author.text = "Author: #{truncate_text(pick_gd3_text(gd3[:author_en], gd3[:author_jp]), 44)}"
    lbl_gd3_date.text   = "Date:   #{truncate_text(gd3[:release_date], 44)}"
  end

  activate_parsed = lambda do |parsed, auto_play: true|
    if parsed[:ym2151_writes] <= 0 && parsed[:segapcm_writes] <= 0
      raise ArgumentError, "No YM2151 (0x54) or SegaPCM (0xC0) writes found in #{parsed[:source_name]}"
    end

    current_player.stop if current_player

    events = parsed[:events].dup
    spcm_patch = SegaPcmRenderer.render_patch(parsed)
    if spcm_patch
      events.unshift({ type: :note_on, time: 0.0, ch: Synth::PCM_CH_OFFSET, note: :c4, velocity: 1.0 })
      events.unshift({ type: :patch, time: 0.0, ch: Synth::PCM_CH_OFFSET, patch: spcm_patch })
    end

    player = Synth.from_events(
      events,
      duration: parsed[:duration],
      loop_start: parsed[:loop_start],
      loop_end: parsed[:loop_end],
      volume: 0.85,
      clock: parsed[:clock],
      sample_rate: SAMPLE_RATE,
      bus: :bgm
    )
    player.looping = bgm_loop
    player.tempo_scale = sl_tempo.value if sl_tempo
    player.set_track_volume(Synth::PCM_CH_OFFSET, sl_spcm_vol.value) if sl_spcm_vol
    mute_btns.each { |ch, b| player.set_track_mute(ch, b.active) }

    current_player = player
    current_meta   = parsed
    bar_progress.max = player.length if bar_progress
    refresh_info_labels.call(parsed)

    if auto_play
      player.play
      spcm_note = spcm_patch ? " + SegaPCM #{parsed[:segapcm_writes]}" : ""
      status_text = "Playing #{parsed[:source_name]} (YM2151 #{parsed[:ym2151_writes]}#{spcm_note})"
    else
      status_text = "Loaded #{parsed[:source_name]}"
    end
    status_color = [150, 225, 130]
  end

  load_from_path = lambda do |path_str, auto_play: true|
    begin
      parsed = Ym2151VgmParser.load_file(path_str)
      activate_parsed.call(parsed, auto_play: auto_play)
    rescue StandardError => e
      status_text = "Error: #{e.message}"
      status_color = [255, 120, 120]
    end
  end

  load_builtin_demo = lambda do |auto_play: true|
    begin
      vgz = Ym2151VgmParser.build_demo_vgz
      parsed = Ym2151VgmParser.parse_bytes(vgz, source_name: "builtin_demo.vgz")
      activate_parsed.call(parsed, auto_play: auto_play)
    rescue StandardError => e
      status_text = "Error: #{e.message}"
      status_color = [255, 120, 120]
    end
  end

  request_load = lambda do |kind, path_str = nil, auto_play: true|
    label = if kind == :builtin
              "builtin_demo.vgz"
            else
              s = path_str.to_s.strip
              if (s.start_with?('"') && s.end_with?('"')) || (s.start_with?("'") && s.end_with?("'"))
                s = s[1..-2]
              end
              s.empty? ? "file" : File.basename(s)
            end
    status_text = "Loading #{label}..."
    status_color = [245, 200, 100]
    pending_load = { kind: kind, path: path_str, auto_play: auto_play }
    load_wait_frames = 2
    Window.cursor = :wait
  end

  # --- 左パネル: 読み込み & 再生コントロール & オシロスコープ ---
  stage.panel(18, 60, width: 492, height: 536, title: "YM2151 VGZ / VGM Player") do |w|
    w.label("VGZ / VGM File Path (or Drag & Drop a file onto this window):", size: 11, color: [165, 185, 210])
    tb_path = w.text_box(ARGV[0] ? ARGV[0].to_s : "", height: 24)
    tb_path.on_submit { request_load.call(:file, tb_path.text, auto_play: true) }

    w.hbox(padding: 0, gap: 6, height: 26) do |row|
      row.button("Load File", flex: 1) { request_load.call(:file, tb_path.text, auto_play: true) }
      row.button("Built-in Demo VGZ", flex: 1) { request_load.call(:builtin, nil, auto_play: true) }
    end

    w.divider
    lbl_state = w.label("Stopped", size: 12, color: [245, 195, 110])
    bar_progress = w.progress_bar(0.0, 0.0, 1.0, height: 18)

    w.hbox(padding: 0, gap: 6, height: 28) do |row|
      row.button("Play", flex: 1) do
        if current_player
          current_player.play
          status_text = "Playing #{current_meta[:source_name]}"
          status_color = [150, 225, 130]
        end
      end
      row.button("Pause", flex: 1) do
        if current_player
          current_player.pause
          status_text = "Paused"
        end
      end
      row.button("Stop", flex: 1) do
        if current_player
          current_player.stop
          status_text = "Stopped"
        end
      end
      btn_loop = row.button("Loop: ON", flex: 1) do
        bgm_loop = !bgm_loop
        current_player.looping = bgm_loop if current_player
        btn_loop.label = bgm_loop ? "Loop: ON" : "Loop: OFF"
      end
    end

    sl_tempo = w.slider("Tempo Scale", 1.0, 0.5, 2.0, step: 0.05, format: "%.2fx", height: 20) do |v|
      current_player.tempo_scale = v if current_player
    end
    w.slider("BGM Vol", Audio.bus_volume(:bgm), 0.0, 1.5, format: "%.2f", height: 20) do |v|
      Audio.set_bus_volume(:bgm, v)
    end
    sl_spcm_vol = w.slider("SegaPCM Vol", 1.0, 0.0, 2.0, step: 0.05, format: "%.2f", height: 20) do |v|
      current_player.set_track_volume(Synth::PCM_CH_OFFSET, v) if current_player
    end

    w.label("Channel Mute (FM0..FM7 + SegaPCM):", size: 11, color: [165, 195, 215])
    w.hbox(padding: 0, gap: 4, height: 24) do |row|
      (0..7).each do |channel_idx|
        btn = nil
        btn = row.button("FM#{channel_idx}", flex: 1) do
          btn.active = !btn.active
          current_player.set_track_mute(channel_idx, btn.active) if current_player
        end
        mute_btns[channel_idx] = btn
      end
      spcm_btn = row.button("SPCM", width: 52) do
        spcm_btn.active = !spcm_btn.active
        current_player.set_track_mute(Synth::PCM_CH_OFFSET, spcm_btn.active) if current_player
      end
      mute_btns[Synth::PCM_CH_OFFSET] = spcm_btn
    end

    w.label("Real-Time Output Oscilloscope:", size: 11, color: [180, 192, 212])
    w.custom(height: 128) do |cw|
      sx = cw.screen_left
      sy = cw.screen_top
      sw = cw.screen_width
      sh = cw.screen_height
      Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 17, 24], border_color: [68, 76, 94], border_width: 1.0, camera: false)
      mid_y = sy + sh * 0.5
      Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [38, 46, 60], camera: false)

      if current_player
        scope = current_player.waveform_scope
        n = scope.length
        if n > 1 && sw > 2.0
          step = sw / (n - 1).to_f
          i = 0
          prev_x = sx
          prev_y = mid_y - scope[0] * (sh * 0.44)
          while i < n
            px = sx + i * step
            py = mid_y - scope[i] * (sh * 0.44)
            Window.draw_line(prev_x, prev_y, px, py, color: [85, 220, 165], camera: false)
            prev_x = px
            prev_y = py
            i += 1
          end
        end
      end
    end
  end

  # --- 右パネル: VGM 解析情報 & GD3 タグ & 補足 ---
  stage.panel(526, 60, width: 436, height: 536, title: "VGM / YM2151 Info & GD3 Tag") do |w|
    w.label("Stream Metadata:", size: 12, color: [130, 210, 250])
    lbl_info_file    = w.label("File: -", size: 11, color: [220, 228, 240])
    lbl_info_fmt     = w.label("Format: -", size: 11, color: [200, 212, 230])
    lbl_info_clock   = w.label("YM2151 Clock: -", size: 11, color: [200, 212, 230])
    lbl_info_events  = w.label("YM2151 writes: -", size: 11, color: [155, 230, 175])
    lbl_info_spcm    = w.label("SegaPCM: -", size: 11, color: [130, 225, 215])
    lbl_info_skipped = w.label("Skipped other chips: -", size: 11, color: [175, 190, 210])
    lbl_info_loop    = w.label("Duration / Loop: -", size: 11, color: [200, 212, 230])

    w.divider
    w.label("GD3 Tag:", size: 12, color: [130, 210, 250])
    lbl_gd3_track  = w.label("Track: -", size: 11, color: [230, 235, 245])
    lbl_gd3_game   = w.label("Game: -", size: 11, color: [205, 215, 230])
    lbl_gd3_system = w.label("System: -", size: 11, color: [205, 215, 230])
    lbl_gd3_author = w.label("Author: -", size: 11, color: [205, 215, 230])
    lbl_gd3_date   = w.label("Date: -", size: 11, color: [205, 215, 230])

    w.divider
    w.label("Sample Notes:", size: 12, color: [245, 195, 110])
    w.label("- CRuby sample only (uses stdlib Zlib::GzipReader for .vgz).", size: 10, color: [175, 188, 208])
    w.label("- YM2151 (0x54) plays on FM ch 0..7 via :reg sequencer.", size: 10, color: [175, 188, 208])
    w.label("- SegaPCM (0x67 type 0x80 + 0xC0) decodes via PCMPatch.from_pcm.", size: 10, color: [175, 188, 208])
    w.label("- Other chips (PSG/OPN/OKIM/etc.) are skipped safely in sync.", size: 10, color: [175, 188, 208])
    w.label("- Tip: Drag & drop a .vgz/.vgm file here, or paste a path above.", size: 10, color: [150, 220, 195])

    w.divider
    btn_copy_regs = w.button("Copy FM Regs (Current Time) to Clipboard", height: 28) do
      if current_meta && current_player
        t_cur = current_player.time
        Input.clipboard = Ym2151VgmParser.dump_regs_at(current_meta, t_cur)
        btn_copy_regs.label = "Copied FM Regs!"
        copy_regs_frames = 90
        status_text = "Copied FM0..7 registers at #{format('%.2f', t_cur)}s to clipboard"
        status_color = [150, 225, 130]
      end
    end
  end

  # 起動時ロード (自動再生はせず停止状態で待機)
  load_builtin_demo.call(auto_play: false)
  if ARGV[0] && !ARGV[0].strip.empty?
    load_from_path.call(ARGV[0], auto_play: false)
  end

  Window.loop(WIN_W, WIN_H, "Zenoo::Synth - YM2151 VGZ / VGM Player (CRuby Sample)") do
    if copy_regs_frames > 0
      copy_regs_frames -= 1
      if copy_regs_frames == 0 && btn_copy_regs
        btn_copy_regs.label = "Copy FM Regs (Current Time) to Clipboard"
      end
    end

    if pending_load
      if load_wait_frames > 0
        load_wait_frames -= 1
        Window.cursor = :wait
      else
        req = pending_load
        pending_load = nil
        if req[:kind] == :builtin
          load_builtin_demo.call(auto_play: req[:auto_play])
        else
          load_from_path.call(req[:path], auto_play: req[:auto_play])
        end
        Window.cursor = :arrow
      end
    else
      dropped = Input.dropped_files
      unless dropped.empty?
        path = dropped[0]
        tb_path.text = path if tb_path
        request_load.call(:file, path, auto_play: true)
      end

      stage.update
      Window.cursor = :wait if pending_load
    end

    Window.clear([18, 22, 30])

    if current_player
      st = current_player.playing? ? "Playing" : (current_player.paused? ? "Paused" : "Stopped")
      lp = current_player.loop_start ? format("Loop >= %.2fs", current_player.loop_start) : "No Loop"
      lbl_state.text = "#{st} (#{format('%.2f', current_player.time)}s / #{format('%.2f', current_player.length)}s | #{lp})"
      bar_progress.value = current_player.time
    end

    Window.draw_rect(0, 0, WIN_W, 50, color: [26, 32, 44])
    Window.draw_text(20, 11, "YM2151 VGZ / VGM Player", size: 22, color: [110, 200, 255])
    Window.draw_text(335, 17, "CRuby Sample via Zenoo::Synth (:reg event sequencer)", size: 13, color: [165, 178, 200])

    Window.draw_rect(0, WIN_H - 34, WIN_W, 34, color: [24, 28, 38])
    Window.draw_text(20, WIN_H - 25, "Status: #{status_text}", size: 13, color: status_color)

    stage.draw
  end
end
