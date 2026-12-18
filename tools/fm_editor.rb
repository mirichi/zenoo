# frozen_string_literal: true

# ==============================================================================
# Zenoo: YM2151 (OPM) FM Synthesizer Voice Editor (tools/fm_editor.rb)
# ==============================================================================
# YM2151 レジスタモードと直感（Easy）モードを双方向に切り替えながら
# 4オペレータ FM 音色を編集・可視化・試聴・VOPM(.opm)/Ruby/WAV 出力できるエディタ。
# ==============================================================================

require_relative '../lib/zenoo'
require 'zenoo/ext/ui'
require 'zenoo/ext/synth'

module FMEditorUtil
  module_function

  def clamp_f(v, min_v, max_v)
    val = v.to_f
    return min_v if val < min_v
    return max_v if val > max_v
    val
  end

  def clamp_i(v, min_v, max_v)
    iv = v.to_i
    return min_v if iv < min_v
    return max_v if iv > max_v
    iv
  end

  # YM2151 DT1 (0..7) <-> 直感デチューン (-3..+3)
  def dt1_to_fine(dt1)
    d = dt1.to_i & 7
    (d >= 4) ? -(d & 3) : (d & 3)
  end

  def fine_to_dt1(fine)
    v = clamp_i(fine.to_f.round, -3, 3)
    (v < 0) ? (4 + (-v)) : v
  end

  # 音楽的に破綻しにくいランダム YM2151 パッチを生成
  def generate_random_patch(rng = Random.new)
    alg = rng.rand(8)
    fb  = rng.rand(8)
    carrier_mask = Synth::FMPatch::CARRIER_MASKS[alg]
    use_noise = (rng.rand < 0.15)
    use_lfo   = (rng.rand < 0.35)

    ops = Array.new(4)
    i = 0
    while i < 4
      is_carrier = ((carrier_mask & (1 << i)) != 0)
      tl  = is_carrier ? rng.rand(0..14) : rng.rand(12..52)
      ar  = is_carrier ? rng.rand(18..31) : rng.rand(16..31)
      d1r = rng.rand(2..22)
      d1l = rng.rand(0..12)
      d2r = rng.rand(0..10)
      rr  = is_carrier ? rng.rand(5..12) : rng.rand(4..13)
      mul = (rng.rand < 0.15) ? 0 : rng.rand(1..8)
      dt1 = rng.rand(8)
      dt2 = (rng.rand < 0.25) ? rng.rand(4) : 0
      ams_en = use_lfo && (rng.rand < 0.4) ? 1 : 0
      ops[i] = Synth::OperatorPatch.new(
        ar: ar, d1r: d1r, d2r: d2r, rr: rr, d1l: d1l, tl: tl,
        ks: rng.rand(3), mul: mul, dt1: dt1, dt2: dt2, ams_en: ams_en
      )
      i += 1
    end

    Synth::FMPatch.new(
      name: "Random #{rng.rand(100..999)}",
      alg: alg,
      fb: fb,
      pan: :center,
      pms: use_lfo ? rng.rand(1..4) : 0,
      ams: use_lfo ? rng.rand(0..2) : 0,
      lfo_freq: use_lfo ? rng.rand(150..220) : 0,
      lfo_wave: rng.rand(4),
      pmd: use_lfo ? rng.rand(6..32) : 0,
      amd: use_lfo ? rng.rand(0..36) : 0,
      noise_enable: use_noise,
      noise_freq: use_noise ? rng.rand(4..31) : 0,
      operators: ops
    )
  end

  # ステレオ 16-bit PCM WAV バイナリ文字列を生成
  def build_stereo_wav(interleaved_pcm, sample_rate = 44100)
    sr = sample_rate.to_i
    total_samples = interleaved_pcm.length
    data_bytes = total_samples * 2
    file_size = 36 + data_bytes

    header = [
      "RIFF",
      file_size,
      "WAVE",
      "fmt ",
      16,      # fmt chunk size
      1,       # PCM format
      2,       # Stereo
      sr,      # Sample rate
      sr * 4,  # Byte rate (sr * 2ch * 2bytes)
      4,       # Block align (2ch * 2bytes)
      16,      # Bits per sample
      "data",
      data_bytes
    ].pack("a4Va4a4VvvVVvva4V")

    pcm_ints = Array.new(total_samples)
    i = 0
    while i < total_samples
      s = interleaved_pcm[i].to_f
      s = -1.0 if s < -1.0
      s = 1.0  if s > 1.0
      pcm_ints[i] = (s * 32767.0).round
      i += 1
    end

    header + pcm_ints.pack("s<*")
  end

  def save_bytes_or_download(bytes, filename, mime)
    raw_name = filename.to_s
    slash_idx = raw_name.rindex("/")
    bslash_idx = raw_name.rindex("\\")
    sep_idx = if slash_idx && bslash_idx
                slash_idx > bslash_idx ? slash_idx : bslash_idx
              else
                slash_idx || bslash_idx
              end
    dl_name = sep_idx ? raw_name[(sep_idx + 1)..-1] : raw_name
    dl_name = "output.bin" if dl_name.nil? || dl_name.empty?

    if Browser.download(bytes, filename: dl_name, mime: mime)
      return :downloaded
    end

    File.binwrite(filename, bytes)
    :saved
  end

  # エンベロープ可視化用ポイント配列 [x_norm, amp_norm] (0.0..1.0) を生成
  def calc_envelope_curve(op)
    tl_gain = (127 - op.tl) / 127.0
    if op.ar <= 0 || tl_gain <= 0.001
      return [[0.0, 0.0], [1.0, 0.0]]
    end

    atk_s = op.attack_sec
    atk_s = 0.0 if atk_s.infinite?
    atk_x = clamp_f(atk_s / 1.5, 0.0, 0.25)

    d1l_ratio = (15 - op.d1l) / 15.0
    d1_s = op.decay1_sec
    d1_dx = d1_s.infinite? ? 0.22 : clamp_f(d1_s / 3.0, 0.02, 0.25)
    d1_x = atk_x + d1_dx
    d1_y = (op.d1r <= 0) ? 1.0 : d1l_ratio

    key_off_x = 0.65
    d2_s = op.decay2_sec
    d2_y = if op.d2r <= 0 || d2_s.infinite?
             d1_y
           else
             drop = clamp_f((key_off_x - d1_x) / (d2_s / 2.5 + 0.01), 0.0, 1.0)
             d1_y * (1.0 - drop)
           end

    rel_s = op.release_sec
    rel_dx = (op.rr <= 0 || rel_s.infinite?) ? 0.35 : clamp_f(rel_s / 2.0, 0.02, 0.35)
    rel_end_x = clamp_f(key_off_x + rel_dx, key_off_x, 1.0)
    rel_end_y = (op.rr <= 0 || rel_s.infinite?) ? d2_y : 0.0

    pts = [[0.0, 0.0]]
    if atk_x > 0.002
      pts << [atk_x, tl_gain]
    else
      pts << [0.002, tl_gain]
    end
    pts << [d1_x, tl_gain * d1_y]
    pts << [key_off_x, tl_gain * d2_y]
    pts << [rel_end_x, tl_gain * rel_end_y]
    pts << [1.0, tl_gain * rel_end_y] if rel_end_x < 1.0
    pts
  end
end

# ------------------------------------------------------------------------------
# メインアプリケーション
# ------------------------------------------------------------------------------
if __FILE__ == $0
  SAMPLE_RATE = 44100
  OP_LABELS = ["M1 (OP1)", "C1 (OP2)", "M2 (OP3)", "C2 (OP4)"].freeze
  OP_SHORT  = ["M1", "C1", "M2", "C2"].freeze
  PAN_LIST  = [:left, :center, :right].freeze
  LFO_WAVES = ["Saw", "Sq", "Tri", "Rnd"].freeze
  OCTAVES   = [2, 3, 4, 5].freeze

  preset_names = Synth.fm_preset_names
  preset_strs  = preset_names.map(&:to_s)

  patch           = Synth.preset(preset_names[0])
  selected_op_idx = 3 # 最初は主要キャリア C2 を選択
  easy_mode       = false
  export_mode     = 0 # 0: VOPM (.opm), 1: Ruby Code
  cur_octave      = 4
  gate_sec        = 0.35
  last_note_sym   = :c4

  pcm_cache      = Synth.tone_pcm(patch, note: :c4, gate: gate_sec, release: 0.4, sample_rate: SAMPLE_RATE)
  current_sound  = Sound.from_pcm(pcm_cache, channels: 2, sample_rate: SAMPLE_RATE, bus: :se)
  sound_frames   = (pcm_cache.length / 2)
  sound_dur_sec  = sound_frames.to_f / SAMPLE_RATE.to_f
  play_frames    = 0
  total_p_frames = (sound_dur_sec * 60.0).to_i
  is_playing     = false
  copy_frames    = 0
  status_msg     = "Ready. Edit YM2151 parameters, click keyboard, or press Z-M / Space!"
  rng            = Random.new

  stage = UI::Stage.new(width: 1280, height: 720, theme: UI::Theme.new(:compact, padding: 8, gap: 4))

  # UI 参照
  dd_preset      = nil
  lbl_patch_name = nil
  sl_alg         = nil
  sl_fb          = nil
  pan_btns       = {}
  lfo_wave_btns  = {}
  sl_lfo_freq    = nil
  sl_pmd         = nil
  sl_pms         = nil
  sl_amd         = nil
  sl_ams         = nil
  chk_noise      = nil
  sl_noise_freq  = nil

  mid_panel      = nil
  op_tabs        = nil
  lbl_op_role    = nil
  btn_mode_opm   = nil
  btn_mode_easy  = nil
  opm_box        = nil
  easy_box       = nil
  opm_sliders    = {}
  chk_ams_opm    = nil
  lbl_opm_conv   = nil
  easy_sliders   = {}
  dt2_btns       = {}
  btn_d1_hold    = nil
  btn_d2_hold    = nil
  chk_ams_easy   = nil
  lbl_easy_conv  = nil

  oct_btns       = {}
  sl_gate        = nil
  lbl_waveinfo   = nil
  export_tabs    = nil
  export_box     = nil
  btn_copy_opm   = nil
  btn_copy_ruby  = nil
  tb_mml         = nil
  lbl_status     = nil

  # 前方宣言用の Proc 参照
  sync_all_ui     = nil
  rebuild_export  = nil
  play_pcm_buffer = nil

  play_pcm_buffer = lambda do |pcm, desc|
    pcm_cache      = pcm
    sound_frames   = pcm_cache.length / 2
    sound_dur_sec  = sound_frames.to_f / SAMPLE_RATE.to_f
    total_p_frames = (sound_dur_sec * 60.0).round
    total_p_frames = 1 if total_p_frames < 1
    current_sound.stop
    current_sound = Sound.from_pcm(pcm_cache, channels: 2, sample_rate: SAMPLE_RATE, bus: :se)
    current_sound.play
    play_frames = 0
    is_playing  = true
    lbl_waveinfo.text = "Waveform (#{sound_dur_sec.round(2)}s | #{sound_frames} frames)" if lbl_waveinfo
    status_msg = desc
    lbl_status.text = "Status: #{status_msg}" if lbl_status
  end

  play_single_note = lambda do |note_sym|
    last_note_sym = note_sym
    pcm = Synth.tone_pcm(patch, note: note_sym, gate: gate_sec, release: 0.45, volume: 0.9, sample_rate: SAMPLE_RATE)
    play_pcm_buffer.call(pcm, "Playing [#{patch.name}] @ #{note_sym.to_s.upcase}")
  end

  play_phrase = lambda do |kind|
    evs = []
    evs << { type: :patch, time: 0.0, ch: 0, patch: patch, apply_global: true }
    if kind == :arp
      notes = [:"c#{cur_octave}", :"e#{cur_octave}", :"g#{cur_octave}", :"c#{cur_octave + 1}"]
      notes.each_with_index do |n, idx|
        t0 = idx * 0.14
        evs << { type: :note_on, time: t0, ch: 0, note: n }
        evs << { type: :note_off, time: t0 + 0.12, ch: 0 }
      end
      pcm, = Synth.render_events_pcm(evs, duration: 1.0, volume: 0.9, sample_rate: SAMPLE_RATE)
      play_pcm_buffer.call(pcm, "Playing Arpeggio (C-E-G-C) [#{patch.name}]")
    elsif kind == :chord
      notes = [:"c#{cur_octave}", :"e#{cur_octave}", :"g#{cur_octave}"]
      notes.each_with_index do |n, ch|
        evs << { type: :patch, time: 0.0, ch: ch, patch: patch, apply_global: (ch == 0) } if ch > 0
        evs << { type: :note_on, time: 0.0, ch: ch, note: n, velocity: 0.85 }
        evs << { type: :note_off, time: 0.55, ch: ch }
      end
      pcm, = Synth.render_events_pcm(evs, duration: 1.05, volume: 0.9, sample_rate: SAMPLE_RATE)
      play_pcm_buffer.call(pcm, "Playing Chord (C-E-G) [#{patch.name}]")
    elsif kind == :bass
      b_oct = [cur_octave - 1, 1].max
      seq = [:"c#{b_oct}", :"c#{b_oct}", :"c#{b_oct + 1}", :"c#{b_oct}", :"g#{b_oct}", :"a##{b_oct}"]
      seq.each_with_index do |n, idx|
        t0 = idx * 0.14
        evs << { type: :note_on, time: t0, ch: 0, note: n }
        evs << { type: :note_off, time: t0 + 0.10, ch: 0 }
      end
      pcm, = Synth.render_events_pcm(evs, duration: 1.15, volume: 0.9, sample_rate: SAMPLE_RATE)
      play_pcm_buffer.call(pcm, "Playing Bass Riff [#{patch.name}]")
    end
  end

  rebuild_export = lambda do
    return unless export_box
    export_box.children.dup.each { |c| c.parent = nil }
    txt = (export_mode == 0) ? patch.to_opm(number: 0) : patch.to_ruby_code
    txt.split("\n").each do |line|
      col = if line.start_with?("//") || line.strip.start_with?("#")
              [120, 195, 145]
            elsif line.start_with?("@:") || line.include?("Synth::FMPatch.new")
              [255, 220, 110]
            else
              [205, 218, 235]
            end
      export_box.label(line, size: 11, color: col)
    end
  end

  sync_operator_ui = lambda do
    op = patch.operators[selected_op_idx]
    is_carrier = patch.carrier?(selected_op_idx)
    role_tag = if selected_op_idx == 3 && patch.noise_enable
                 "NOISE CARRIER (ch7 C2 -> OUT)"
               elsif is_carrier
                 "CARRIER (-> OUT)"
               elsif selected_op_idx == 0
                 "MODULATOR (Feedback Source)"
               else
                 "MODULATOR"
               end
    lbl_op_role.text = "#{OP_LABELS[selected_op_idx]} : #{role_tag}" if lbl_op_role

    # OPM モードスライダー同期
    opm_sliders[:tl].value  = op.tl unless opm_sliders[:tl].dragging?
    opm_sliders[:mul].value = op.mul unless opm_sliders[:mul].dragging?
    opm_sliders[:dt1].value = op.dt1 unless opm_sliders[:dt1].dragging?
    opm_sliders[:dt2].value = op.dt2 unless opm_sliders[:dt2].dragging?
    opm_sliders[:ar].value  = op.ar unless opm_sliders[:ar].dragging?
    opm_sliders[:d1r].value = op.d1r unless opm_sliders[:d1r].dragging?
    opm_sliders[:d1l].value = op.d1l unless opm_sliders[:d1l].dragging?
    opm_sliders[:d2r].value = op.d2r unless opm_sliders[:d2r].dragging?
    opm_sliders[:rr].value  = op.rr unless opm_sliders[:rr].dragging?
    opm_sliders[:ks].value  = op.ks unless opm_sliders[:ks].dragging?
    chk_ams_opm.checked = (op.ams_en != 0) if chk_ams_opm

    # Easy モードスライダー同期
    easy_sliders[:level].value = op.level_percent unless easy_sliders[:level].dragging?
    easy_sliders[:ratio].value = op.ratio unless easy_sliders[:ratio].dragging?
    easy_sliders[:fine].value  = FMEditorUtil.dt1_to_fine(op.dt1) unless easy_sliders[:fine].dragging?

    atk_v = op.attack_sec.infinite? ? 2.0 : FMEditorUtil.clamp_f(op.attack_sec, 0.0, 2.0)
    d1_v  = (op.d1r == 0 || op.decay1_sec.infinite?) ? 4.0 : FMEditorUtil.clamp_f(op.decay1_sec, 0.02, 4.0)
    d2_v  = (op.d2r == 0 || op.decay2_sec.infinite?) ? 4.0 : FMEditorUtil.clamp_f(op.decay2_sec, 0.02, 4.0)
    rr_v  = (op.rr == 0 || op.release_sec.infinite?) ? 3.0 : FMEditorUtil.clamp_f(op.release_sec, 0.02, 3.0)

    easy_sliders[:attack].value  = atk_v unless easy_sliders[:attack].dragging?
    easy_sliders[:decay1].value  = d1_v  unless easy_sliders[:decay1].dragging?
    easy_sliders[:sustain].value = op.sustain_percent unless easy_sliders[:sustain].dragging?
    easy_sliders[:decay2].value  = d2_v  unless easy_sliders[:decay2].dragging?
    easy_sliders[:release].value = rr_v  unless easy_sliders[:release].dragging?
    easy_sliders[:ks].value      = op.ks unless easy_sliders[:ks].dragging?
    chk_ams_easy.checked = (op.ams_en != 0) if chk_ams_easy

    dt2_btns.each do |idx, b|
      b.active = (op.dt2 == idx)
    end
    btn_d1_hold.active = (op.d1r == 0) if btn_d1_hold
    btn_d2_hold.active = (op.d2r == 0) if btn_d2_hold

    # 相互変換サマリラベル更新
    atk_s = op.attack_sec.infinite? ? "OFF" : "#{op.attack_sec.round(2)}s"
    d1_s  = op.decay1_sec.infinite? ? "Hold" : "#{op.decay1_sec.round(2)}s"
    rel_s = op.release_sec.infinite? ? "Hold" : "#{op.release_sec.round(2)}s"
    lbl_opm_conv.text = "Easy => Lv #{op.level_percent.round(0)}% | x#{op.ratio} | DT2 +#{op.detune_cents}c | Atk #{atk_s} | D1 #{d1_s} | Sus #{op.sustain_percent.round(0)}% | Rel #{rel_s}" if lbl_opm_conv
    lbl_easy_conv.text = "OPM  => TL=#{op.tl} MUL=#{op.mul} DT1=#{op.dt1} DT2=#{op.dt2} AR=#{op.ar} D1R=#{op.d1r} D1L=#{op.d1l} D2R=#{op.d2r} RR=#{op.rr} KS=#{op.ks}" if lbl_easy_conv
  end

  sync_all_ui = lambda do
    lbl_patch_name.text = "Patch: #{patch.name}" if lbl_patch_name
    sl_alg.value = patch.alg unless sl_alg.dragging?
    sl_fb.value  = patch.fb  unless sl_fb.dragging?
    pan_btns.each { |p_sym, b| b.active = (patch.pan == p_sym) }
    lfo_wave_btns.each { |idx, b| b.active = (patch.lfo_wave == idx) }
    sl_lfo_freq.value   = patch.lfo_freq   unless sl_lfo_freq.dragging?
    sl_pmd.value        = patch.pmd        unless sl_pmd.dragging?
    sl_pms.value        = patch.pms        unless sl_pms.dragging?
    sl_amd.value        = patch.amd        unless sl_amd.dragging?
    sl_ams.value        = patch.ams        unless sl_ams.dragging?
    chk_noise.checked   = patch.noise_enable if chk_noise
    sl_noise_freq.value = patch.noise_freq unless sl_noise_freq.dragging?
    sl_noise_freq.enabled = patch.noise_enable if sl_noise_freq

    btn_mode_opm.active  = !easy_mode if btn_mode_opm
    btn_mode_easy.active = easy_mode  if btn_mode_easy
    oct_btns.each { |o, b| b.active = (cur_octave == o) }

    sync_operator_ui.call
    rebuild_export.call
    lbl_status.text = "Status: #{status_msg}" if lbl_status
  end

  on_param_edited = lambda do |msg|
    status_msg = msg
    sync_operator_ui.call
    rebuild_export.call
    lbl_status.text = "Status: #{status_msg}" if lbl_status
  end

  # ==========================================================================
  # 左パネル: チャンネル共通 / アルゴリズム図 / LFO / Noise / プリセット
  # ==========================================================================
  stage.panel(14, 56, width: 310, height: 622, title: "Channel / Algorithm / Presets") do |w|
    dd_preset = w.dropdown(preset_strs, 0, label: "Preset") do |idx, _txt|
      patch = Synth.preset(preset_names[idx])
      status_msg = "Loaded preset: #{patch.name}"
      sync_all_ui.call
      play_single_note.call(last_note_sym)
    end

    w.hbox(padding: 0, gap: 6, height: 26) do |row|
      row.button("Load", flex: 1) do
        idx = dd_preset.selected_index
        idx = 0 if idx < 0
        patch = Synth.preset(preset_names[idx])
        status_msg = "Reloaded preset: #{patch.name}"
        sync_all_ui.call
        play_single_note.call(last_note_sym)
      end
      row.button("Init", flex: 1) do
        patch = Synth::FMPatch.new(name: "Init")
        status_msg = "Reset to Init Patch"
        sync_all_ui.call
        play_single_note.call(last_note_sym)
      end
      row.button("Random", flex: 1) do
        patch = FMEditorUtil.generate_random_patch(rng)
        status_msg = "Generated random voice: #{patch.name}"
        sync_all_ui.call
        play_single_note.call(last_note_sym)
      end
    end

    lbl_patch_name = w.label("Patch: #{patch.name}", size: 12, color: [255, 220, 120])

    sl_alg = w.slider("ALG", patch.alg, 0, 7, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.alg = v.to_i
      on_param_edited.call("Algorithm = #{patch.alg}")
    end

    # YM2151 アルゴリズム接続図 (ALG 0..7)
    w.custom(height: 92) do |cw|
      sx = cw.screen_left
      sy = cw.screen_top
      sw = cw.screen_width
      sh = cw.screen_height
      Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 17, 24], border_color: [65, 74, 92], border_width: 1.0, camera: false)

      alg = patch.alg
      # 4オペレータの相対座標 [nx, ny] (0.0..1.0)
      pos_table = [
        [[0.12, 0.50], [0.34, 0.50], [0.56, 0.50], [0.78, 0.50]], # ALG 0
        [[0.14, 0.28], [0.14, 0.72], [0.46, 0.50], [0.76, 0.50]], # ALG 1
        [[0.46, 0.25], [0.14, 0.72], [0.46, 0.72], [0.78, 0.50]], # ALG 2
        [[0.14, 0.28], [0.44, 0.28], [0.44, 0.72], [0.78, 0.50]], # ALG 3
        [[0.22, 0.28], [0.64, 0.28], [0.22, 0.72], [0.64, 0.72]], # ALG 4
        [[0.16, 0.50], [0.62, 0.20], [0.62, 0.50], [0.62, 0.80]], # ALG 5
        [[0.18, 0.22], [0.62, 0.22], [0.62, 0.52], [0.62, 0.80]], # ALG 6
        [[0.48, 0.16], [0.48, 0.39], [0.48, 0.62], [0.48, 0.85]]  # ALG 7
      ][alg]

      bw = 44.0
      bh = 20.0
      coords = pos_table.map do |nx, ny|
        [sx + nx * (sw - 34.0) + 12.0, sy + ny * sh]
      end

      edges_table = [
        [[0, 1], [1, 2], [2, 3]],         # 0
        [[0, 2], [1, 2], [2, 3]],         # 1
        [[1, 2], [0, 3], [2, 3]],         # 2
        [[0, 1], [1, 3], [2, 3]],         # 3
        [[0, 1], [2, 3]],                 # 4
        [[0, 1], [0, 2], [0, 3]],         # 5
        [[0, 1]],                         # 6
        []                                # 7
      ][alg]

      # 接続線描画
      edges_table.each do |a, b|
        ax, ay = coords[a]
        bx, by = coords[b]
        Window.draw_line(ax, ay, bx, by, color: [130, 190, 255], width: 1.5, camera: false)
      end

      # M1 フィードバックループ
      m1x, m1y = coords[0]
      fb_col = patch.fb > 0 ? [255, 195, 70] : [75, 82, 95]
      Window.draw_rect(m1x - bw * 0.5 - 6.0, m1y - bh * 0.5 - 4.0, bw + 12.0, bh + 8.0,
                       radius: 4.0, border_color: fb_col, border_width: 1.0, camera: false)

      # キャリア -> OUT ライン
      out_x = sx + sw - 16.0
      [0, 1, 2, 3].each do |op_i|
        next unless patch.carrier?(op_i)
        cx, cy = coords[op_i]
        Window.draw_line(cx + bw * 0.5, cy, out_x, cy, color: [250, 175, 80], width: 1.5, camera: false)
      end
      Window.draw_text(out_x - 2.0, sy + sh * 0.5 - 6.0, "OUT", size: 9, color: [240, 185, 100], camera: false)

      # オペレータノード描画
      [0, 1, 2, 3].each do |op_i|
        cx, cy = coords[op_i]
        is_c = patch.carrier?(op_i)
        bg = if op_i == 3 && patch.noise_enable
               [135, 68, 175]
             elsif is_c
               [190, 115, 38]
             else
               [48, 92, 160]
             end
        bd = (op_i == selected_op_idx) ? [255, 255, 255] : [130, 145, 170]
        bd_w = (op_i == selected_op_idx) ? 2.0 : 1.0
        Window.draw_rect(cx - bw * 0.5, cy - bh * 0.5, bw, bh,
                         radius: 3.0, color: bg, border_color: bd, border_width: bd_w, camera: false)
        op_tl = patch.operators[op_i].tl
        Window.draw_text(cx, cy, "#{OP_SHORT[op_i]}:#{op_tl}", size: 10, color: [255, 255, 255], align: :center, valign: :center, camera: false)
      end
    end

    sl_fb = w.slider("FB", patch.fb, 0, 7, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.fb = v.to_i
      on_param_edited.call("Feedback = #{patch.fb}")
    end

    w.hbox(padding: 0, gap: 4, height: 24) do |row|
      row.label("Pan", width: 40, size: 12, color: [180, 195, 215])
      PAN_LIST.each do |p_sym|
        pan_btns[p_sym] = row.button(p_sym.to_s.capitalize, flex: 1) do
          patch.pan = p_sym
          sync_all_ui.call
          status_msg = "Pan = #{p_sym}"
          lbl_status.text = "Status: #{status_msg}" if lbl_status
        end
      end
    end

    w.divider
    w.hbox(padding: 0, gap: 4, height: 24) do |row|
      row.label("LFO", width: 40, size: 12, color: [180, 195, 215])
      LFO_WAVES.each_with_index do |wname, idx|
        lfo_wave_btns[idx] = row.button(wname, flex: 1) do
          patch.lfo_wave = idx
          sync_all_ui.call
          status_msg = "LFO Wave = #{wname}"
          lbl_status.text = "Status: #{status_msg}" if lbl_status
        end
      end
    end

    sl_lfo_freq = w.slider("LFO Frq", patch.lfo_freq, 0, 255, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.lfo_freq = v.to_i
      on_param_edited.call("LFO Freq = #{patch.lfo_freq}")
    end
    sl_pmd = w.slider("PMD", patch.pmd, 0, 127, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.pmd = v.to_i
      on_param_edited.call("LFO PMD = #{patch.pmd}")
    end
    sl_pms = w.slider("PMS", patch.pms, 0, 7, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.pms = v.to_i
      on_param_edited.call("Ch PMS = #{patch.pms}")
    end
    sl_amd = w.slider("AMD", patch.amd, 0, 127, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.amd = v.to_i
      on_param_edited.call("LFO AMD = #{patch.amd}")
    end
    sl_ams = w.slider("AMS", patch.ams, 0, 3, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.ams = v.to_i
      on_param_edited.call("Ch AMS = #{patch.ams}")
    end

    w.divider
    chk_noise = w.checkbox("HW Noise (ch7 C2)", patch.noise_enable, height: 22) do |checked|
      patch.noise_enable = checked
      sl_noise_freq.enabled = checked if sl_noise_freq
      on_param_edited.call("HW Noise = #{checked ? 'ON' : 'OFF'}")
    end
    sl_noise_freq = w.slider("N-Freq", patch.noise_freq, 0, 31, step: 1, format: "%.0f", height: 20, label_width: 78) do |v|
      patch.noise_freq = v.to_i
      on_param_edited.call("Noise Freq = #{patch.noise_freq}")
    end
  end

  # ==========================================================================
  # 中央パネル: 4オペレータ編集 (OPM <-> Intuitive 双方向切替)
  # ==========================================================================
  mid_panel = stage.panel(336, 56, width: 520, height: 622, title: "4-Operator Editor (OPM <-> Intuitive)") do |w|
    op_tabs = w.tabs(OP_LABELS, selected_op_idx, height: 24) do |idx, _txt|
      selected_op_idx = idx
      sync_operator_ui.call
      status_msg = "Editing #{OP_LABELS[idx]}"
      lbl_status.text = "Status: #{status_msg}" if lbl_status
    end

    lbl_op_role = w.label("", size: 12, color: [245, 200, 110])

    w.hbox(padding: 0, gap: 6, height: 26) do |row|
      btn_mode_opm = row.button("YM2151 Registers (OPM)", flex: 1) do
        easy_mode = false
        opm_box.visible  = true
        easy_box.visible = false
        mid_panel.mark_layout_dirty!
        sync_all_ui.call
        status_msg = "Switched to YM2151 Register (OPM) mode"
        lbl_status.text = "Status: #{status_msg}" if lbl_status
      end
      btn_mode_easy = row.button("Intuitive Mode (Easy)", flex: 1) do
        easy_mode = true
        opm_box.visible  = false
        easy_box.visible = true
        mid_panel.mark_layout_dirty!
        sync_all_ui.call
        status_msg = "Switched to Intuitive (Easy) mode"
        lbl_status.text = "Status: #{status_msg}" if lbl_status
      end
    end

    w.hbox(padding: 0, gap: 6, height: 24) do |row|
      row.label("Copy From:", width: 82, size: 12, color: [165, 185, 210])
      OP_SHORT.each_with_index do |oname, src_idx|
        row.button(oname, flex: 1) do
          if src_idx != selected_op_idx
            patch.operators[selected_op_idx] = patch.operators[src_idx].clone_patch
            on_param_edited.call("Copied #{oname} -> #{OP_SHORT[selected_op_idx]}")
          end
        end
      end
    end

    # エンベロープ可視化
    w.custom(height: 84) do |cw|
      sx = cw.screen_left
      sy = cw.screen_top
      sw = cw.screen_width
      sh = cw.screen_height
      Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 17, 24], border_color: [65, 74, 92], border_width: 1.0, camera: false)

      op = patch.operators[selected_op_idx]
      pad_x = 10.0
      pad_y = 8.0
      gw = sw - pad_x * 2.0
      gh = sh - pad_y * 2.0
      gx0 = sx + pad_x
      gy0 = sy + pad_y
      gy1 = gy0 + gh

      # KeyOff 基準線 (65%)
      koff_x = gx0 + gw * 0.65
      Window.draw_line(koff_x, gy0, koff_x, gy1, color: [85, 65, 65], width: 1.0, camera: false)
      Window.draw_text(koff_x + 3.0, gy0, "KeyOff", size: 9, color: [170, 120, 120], camera: false)

      # TL 上限ライン
      tl_gain = (127 - op.tl) / 127.0
      tl_y = gy1 - gh * tl_gain
      Window.draw_line(gx0, tl_y, gx0 + gw, tl_y, color: [55, 75, 95], width: 1.0, camera: false)

      pts = FMEditorUtil.calc_envelope_curve(op)
      pi = 0
      while pi < pts.length - 1
        x0 = gx0 + pts[pi][0] * gw
        y0 = gy1 - pts[pi][1] * gh
        x1 = gx0 + pts[pi + 1][0] * gw
        y1 = gy1 - pts[pi + 1][1] * gh
        Window.draw_line(x0, y0, x1, y1, color: [95, 225, 165], width: 2.0, camera: false)
        pi += 1
      end
      Window.draw_text(gx0 + 2.0, gy0, "EG Curve (AR/D1R/D1L/D2R/RR + TL)", size: 10, color: [160, 180, 200], camera: false)
    end

    # --- OPM レジスタ直接編集モード ---
    opm_box = w.vbox(padding: 0, gap: 3, visible: true) do |box|
      opm_defs = [
        [:tl,  "TL (Atten 0-127)",  0, 127],
        [:mul, "MUL (Mult 0-15)",   0, 15],
        [:dt1, "DT1 (Fine 0-7)",    0, 7],
        [:dt2, "DT2 (Coarse 0-3)",  0, 3],
        [:ar,  "AR (Attack 0-31)",  0, 31],
        [:d1r, "D1R (Decay1 0-31)", 0, 31],
        [:d1l, "D1L (SusLvl 0-15)", 0, 15],
        [:d2r, "D2R (Decay2 0-31)", 0, 31],
        [:rr,  "RR (Release 0-15)", 0, 15],
        [:ks,  "KS (KeyScale 0-3)", 0, 3]
      ]
      opm_defs.each do |attr, label_txt, min_v, max_v|
        opm_sliders[attr] = box.slider(label_txt, 0, min_v, max_v, step: 1, format: "%.0f", height: 21, label_width: 132) do |v|
          op = patch.operators[selected_op_idx]
          iv = v.to_i
          case attr
          when :tl  then op.tl  = iv
          when :mul then op.mul = iv
          when :dt1 then op.dt1 = iv
          when :dt2 then op.dt2 = iv
          when :ar  then op.ar  = iv
          when :d1r then op.d1r = iv
          when :d1l then op.d1l = iv
          when :d2r then op.d2r = iv
          when :rr  then op.rr  = iv
          when :ks  then op.ks  = iv
          end
          on_param_edited.call("#{OP_SHORT[selected_op_idx]} #{attr.to_s.upcase} = #{iv}")
        end
      end

      chk_ams_opm = box.checkbox("AMS-EN (Apply LFO AM to this operator)", false, height: 22) do |checked|
        patch.operators[selected_op_idx].ams_en = checked ? 1 : 0
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} AMS-EN = #{checked ? 1 : 0}")
      end

      lbl_opm_conv = box.label("", size: 11, color: [155, 225, 180])
    end

    # --- 直感 (Easy) モード ---
    easy_box = w.vbox(padding: 0, gap: 3, visible: false) do |box|
      easy_sliders[:level] = box.slider("Level (%)", 100, 0, 100, step: 1, format: "%.0f%%", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].level_percent = v
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Level = #{v.round(0)}%")
      end
      easy_sliders[:ratio] = box.slider("Freq Ratio", 1.0, 0.5, 15.0, step: 0.5, format: "%.1fx", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].ratio = v
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Ratio = x#{patch.operators[selected_op_idx].ratio}")
      end
      easy_sliders[:fine] = box.slider("Fine Detune", 0, -3, 3, step: 1, format: "%+.0f", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].dt1 = FMEditorUtil.fine_to_dt1(v)
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Fine Detune = #{v.round(0)}")
      end
      easy_sliders[:attack] = box.slider("Attack (sec)", 0.0, 0.0, 2.0, step: 0.01, format: "%.2fs", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].attack_sec = v
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Attack = #{v.round(2)}s")
      end
      easy_sliders[:decay1] = box.slider("Decay 1 (sec)", 0.2, 0.02, 4.0, step: 0.02, format: "%.2fs", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].decay1_sec = v
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Decay1 = #{v.round(2)}s")
      end
      easy_sliders[:sustain] = box.slider("Sustain (%)", 100, 0, 100, step: 5, format: "%.0f%%", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].sustain_percent = v
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Sustain = #{v.round(0)}%")
      end
      easy_sliders[:decay2] = box.slider("Decay 2 (sec)", 1.0, 0.02, 4.0, step: 0.02, format: "%.2fs", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].decay2_sec = v
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Decay2 = #{v.round(2)}s")
      end
      easy_sliders[:release] = box.slider("Release (sec)", 0.3, 0.02, 3.0, step: 0.02, format: "%.2fs", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].release_sec = v
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} Release = #{v.round(2)}s")
      end
      easy_sliders[:ks] = box.slider("Key Scale", 0, 0, 3, step: 1, format: "%.0f", height: 21, label_width: 120) do |v|
        patch.operators[selected_op_idx].ks = v.to_i
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} KeyScale = #{v.to_i}")
      end

      box.hbox(padding: 0, gap: 4, height: 22) do |row|
        row.label("DT2:", width: 34, size: 11, color: [170, 185, 210])
        Synth::OperatorPatch::DT2_CENTS.each_with_index do |cents, dt2_idx|
          lbl = (cents == 0) ? "0c" : "+#{cents}c"
          dt2_btns[dt2_idx] = row.button(lbl, flex: 1) do
            patch.operators[selected_op_idx].dt2 = dt2_idx
            on_param_edited.call("#{OP_SHORT[selected_op_idx]} DT2 = #{lbl}")
          end
        end
        btn_d1_hold = row.button("D1 Hold", flex: 1) do
          op = patch.operators[selected_op_idx]
          op.d1r = (op.d1r == 0) ? 8 : 0
          on_param_edited.call("#{OP_SHORT[selected_op_idx]} D1 Hold = #{op.d1r == 0 ? 'ON' : 'OFF'}")
        end
        btn_d2_hold = row.button("D2 Hold", flex: 1) do
          op = patch.operators[selected_op_idx]
          op.d2r = (op.d2r == 0) ? 4 : 0
          on_param_edited.call("#{OP_SHORT[selected_op_idx]} D2 Hold = #{op.d2r == 0 ? 'ON' : 'OFF'}")
        end
      end

      chk_ams_easy = box.checkbox("LFO AM Enable (AMS-EN)", false, height: 22) do |checked|
        patch.operators[selected_op_idx].ams_en = checked ? 1 : 0
        on_param_edited.call("#{OP_SHORT[selected_op_idx]} AMS-EN = #{checked ? 1 : 0}")
      end

      lbl_easy_conv = box.label("", size: 11, color: [175, 200, 235])
    end
  end

  # ==========================================================================
  # 右パネル: 試聴鍵盤 / テストフレーズ / 波形 / Export & Import
  # ==========================================================================
  stage.panel(868, 56, width: 398, height: 622, title: "Audition / Waveform / Export") do |w|
    w.hbox(padding: 0, gap: 4, height: 24) do |row|
      row.label("Octave:", width: 58, size: 12, color: [175, 190, 210])
      OCTAVES.each do |oct|
        oct_btns[oct] = row.button(oct.to_s, flex: 1) do
          cur_octave = oct
          sync_all_ui.call
          play_single_note.call(:"c#{cur_octave}")
        end
      end
    end

    sl_gate = w.slider("Gate", gate_sec, 0.10, 1.00, step: 0.05, format: "%.2fs", height: 20, label_width: 72) do |v|
      gate_sec = v
    end

    # 黒鍵行
    w.hbox(padding: 0, gap: 4, height: 24) do |row|
      row.spacer(22)
      row.button("C#", flex: 1) { play_single_note.call(:"c##{cur_octave}") }
      row.button("D#", flex: 1) { play_single_note.call(:"d##{cur_octave}") }
      row.spacer(44)
      row.button("F#", flex: 1) { play_single_note.call(:"f##{cur_octave}") }
      row.button("G#", flex: 1) { play_single_note.call(:"g##{cur_octave}") }
      row.button("A#", flex: 1) { play_single_note.call(:"a##{cur_octave}") }
      row.spacer(22)
    end

    # 白鍵行
    w.hbox(padding: 0, gap: 4, height: 25) do |row|
      [
        ["C", "c", 0], ["D", "d", 0], ["E", "e", 0], ["F", "f", 0],
        ["G", "g", 0], ["A", "a", 0], ["B", "b", 0], ["C+", "c", 1]
      ].each do |lbl, base_n, oct_off|
        row.button(lbl, flex: 1) { play_single_note.call(:"#{base_n}#{cur_octave + oct_off}") }
      end
    end

    # フレーズ試聴
    w.hbox(padding: 0, gap: 6, height: 26) do |row|
      row.button("Note", flex: 1)  { play_single_note.call(last_note_sym) }
      row.button("Arp", flex: 1)   { play_phrase.call(:arp) }
      row.button("Chord", flex: 1) { play_phrase.call(:chord) }
      row.button("Bass", flex: 1)  { play_phrase.call(:bass) }
    end

    play_mml_preview = lambda do
      begin
        pcm, = Synth.render_mml_pcm(tb_mml.text, default_patch: patch, volume: 0.9, sample_rate: SAMPLE_RATE)
        play_pcm_buffer.call(pcm, "Playing MML [#{patch.name}]")
      rescue ArgumentError => e
        status_msg = "MML Error: #{e.message}"
        lbl_status.text = "Status: #{status_msg}" if lbl_status
      end
    end

    w.hbox(padding: 0, gap: 6, height: 24) do |row|
      tb_mml = row.text_box("t140 o4 l8 c e g >c< b g e c", flex: 1, placeholder: "MML phrase...")
      tb_mml.on_submit { play_mml_preview.call }
      row.button("Play MML", width: 78) { play_mml_preview.call }
    end

    lbl_waveinfo = w.label("Waveform (#{sound_dur_sec.round(2)}s | #{sound_frames} frames)", size: 11, color: [165, 180, 200])

    # 波形プレビュー
    w.custom(height: 86) do |cw|
      sx = cw.screen_left
      sy = cw.screen_top
      sw = cw.screen_width
      sh = cw.screen_height
      Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 17, 24], border_color: [65, 74, 92], border_width: 1.0, camera: false)
      mid_y = sy + sh * 0.5
      Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [38, 46, 60], camera: false)

      total_f = pcm_cache.length / 2
      if total_f > 1 && sw > 2.0
        step_f = total_f.to_f / sw
        px = 0.0
        prev_x = sx
        prev_y = mid_y
        while px < sw
          fidx = (px * step_f).to_i
          fidx = total_f - 1 if fidx >= total_f
          val = (pcm_cache[fidx * 2] + pcm_cache[fidx * 2 + 1]) * 0.5
          py = mid_y - val * (sh * 0.44)
          Window.draw_line(prev_x, prev_y, sx + px, py, color: [85, 220, 155], camera: false)
          prev_x = sx + px
          prev_y = py
          px += 1.0
        end

        if is_playing && total_p_frames > 0
          ratio = play_frames.to_f / total_p_frames.to_f
          ratio = 1.0 if ratio > 1.0
          hx = sx + sw * ratio
          Window.draw_line(hx, sy, hx, sy + sh, color: [255, 235, 90], width: 2.0, camera: false)
        end
      end
    end

    export_tabs = w.tabs(["VOPM (.opm)", "Ruby Code"], export_mode, height: 24) do |idx, _txt|
      export_mode = idx
      rebuild_export.call
    end

    w.scroll_view(flex: 1, padding: 6, gap: 2) do |sv|
      export_box = sv.vbox(padding: 0, gap: 2)
    end

    w.hbox(padding: 0, gap: 6, height: 26) do |row|
      btn_copy_opm = row.button("Copy .opm", flex: 1) do
        Input.clipboard = patch.to_opm(number: 0)
        copy_frames = 120
        btn_copy_opm.label = "Copied!"
        status_msg = "Copied VOPM (.opm) to clipboard"
        lbl_status.text = "Status: #{status_msg}" if lbl_status
      end
      btn_copy_ruby = row.button("Copy Ruby", flex: 1) do
        Input.clipboard = patch.to_ruby_code
        copy_frames = 120
        btn_copy_ruby.label = "Copied!"
        status_msg = "Copied Ruby Synth::FMPatch code to clipboard"
        lbl_status.text = "Status: #{status_msg}" if lbl_status
      end
      row.button("Paste .opm", flex: 1) do
        clip = Input.clipboard.to_s
        parsed = Synth::FMPatch.parse_opm(clip)
        if parsed.empty?
          status_msg = "Clipboard has no valid VOPM (.opm) patch"
          lbl_status.text = "Status: #{status_msg}" if lbl_status
        else
          patch = parsed[0]
          status_msg = "Imported .opm voice: #{patch.name}"
          sync_all_ui.call
          play_single_note.call(last_note_sym)
        end
      end
    end

    w.hbox(padding: 0, gap: 6, height: 26) do |row|
      row.button("Save .opm", flex: 1) do
        res = FMEditorUtil.save_bytes_or_download(patch.to_opm(number: 0), "fm_patch.opm", "text/plain")
        status_msg = (res == :downloaded) ? "Downloaded fm_patch.opm" : "Saved fm_patch.opm"
        lbl_status.text = "Status: #{status_msg}" if lbl_status
      end
      row.button("Save WAV", flex: 1) do
        wav_bytes = FMEditorUtil.build_stereo_wav(pcm_cache, SAMPLE_RATE)
        res = FMEditorUtil.save_bytes_or_download(wav_bytes, "fm_patch.wav", "audio/wav")
        status_msg = (res == :downloaded) ? "Downloaded fm_patch.wav" : "Saved fm_patch.wav"
        lbl_status.text = "Status: #{status_msg}" if lbl_status
      end
    end
  end

  sync_all_ui.call

  key_map = [
    [:z, "c", 0], [:s, "c#", 0], [:x, "d", 0], [:d, "d#", 0],
    [:c, "e", 0], [:v, "f", 0],  [:g, "f#", 0], [:b, "g", 0],
    [:h, "g#", 0], [:n, "a", 0], [:j, "a#", 0], [:m, "b", 0]
  ]

  # ==========================================================================
  # メインループ (フレームベース: 60fps)
  # ==========================================================================
  Window.loop(1280, 720, "Zenoo::Synth - YM2151 (OPM) FM Voice Editor") do
    Window.clear([18, 21, 28])

    if copy_frames > 0
      copy_frames -= 1
      if copy_frames == 0
        btn_copy_opm.label  = "Copy .opm"  if btn_copy_opm
        btn_copy_ruby.label = "Copy Ruby"  if btn_copy_ruby
      end
    end

    if is_playing
      play_frames += 1
      if play_frames >= total_p_frames
        is_playing  = false
        play_frames = 0
      end
    end

    if Input.pasted?
      clip = Input.clipboard.to_s
      if clip.include?("@:")
        parsed = Synth::FMPatch.parse_opm(clip)
        unless parsed.empty?
          patch = parsed[0]
          status_msg = "Pasted .opm voice: #{patch.name}"
          sync_all_ui.call
          play_single_note.call(last_note_sym)
        end
      end
    end

    unless UI.has_keyboard_focus?
      if Input.key_push?(:space)
        play_single_note.call(last_note_sym)
      else
        key_map.each do |k, base_n, oct_off|
          if Input.key_push?(k)
            play_single_note.call(:"#{base_n}#{cur_octave + oct_off}")
          end
        end
      end
    end

    Window.draw_rect(0, 0, 1280, 50, color: [26, 31, 42])
    Window.draw_text(18, 12, "Zenoo::Synth - YM2151 (OPM) FM Voice Editor", size: 22, color: [110, 200, 255])
    Window.draw_text(490, 18, "Space: Replay | Z-M: Piano | Ctrl+V: Paste .opm", size: 13, color: [165, 178, 200])

    Window.draw_rect(0, 686, 1280, 34, color: [24, 28, 38])
    Window.draw_text(18, 695, "Status: #{status_msg}", size: 13, color: [150, 225, 130])

    stage.update
    stage.draw
  end
end
