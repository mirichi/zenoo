# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ui'
require 'zenoo/fm'

# ------------------------------------------------------------------
# 1. 80s アーケード風 FM ミニ曲イベント列構築 (イントロ 1小節 + ループ 4小節, BPM 140)
# ------------------------------------------------------------------
def build_arcade_bgm_events
  bpm = 140.0
  step16 = 60.0 / bpm / 4.0 # 16分音符あたりの秒数
  events = []

  # 各チャンネルの音色セットアップ
  lead_p = FM.preset(:lead_saw)
  lead_p.pan = :center
  brass_p = FM.preset(:synth_brass)
  brass_p.pan = :left
  bass_p = FM.preset(:slap_bass)
  bass_p.pan = :center
  arp_p = FM.preset(:epiano)
  arp_p.pan = :right
  kick_p = FM.preset(:kick)
  kick_p.pan = :center
  snare_p = FM.preset(:snare)
  snare_p.pan = :center
  hihat_p = FM.preset(:hihat)
  hihat_p.pan = :right

  events << { type: :patch, time: 0.0, ch: 0, patch: lead_p, apply_global: true }
  events << { type: :patch, time: 0.0, ch: 1, patch: brass_p }
  events << { type: :patch, time: 0.0, ch: 2, patch: bass_p }
  events << { type: :patch, time: 0.0, ch: 3, patch: arp_p }
  events << { type: :patch, time: 0.0, ch: 4, patch: kick_p }

  add_note = lambda do |ch, step_idx, gate_steps, note, vel = 1.0|
    t_on  = step_idx * step16
    t_off = (step_idx + gate_steps) * step16 - 0.005
    t_off = t_on + 0.01 if t_off <= t_on
    events << { type: :note_on, time: t_on, ch: ch, note: note, velocity: vel }
    events << { type: :note_off, time: t_off, ch: ch }
  end

  # --- イントロ (ステップ 0..15) ---
  intro_lead = [
    [0, 2, :e4], [2, 2, :g4], [4, 2, :a4], [6, 2, :b4],
    [8, 4, :c5], [12, 2, :d5], [14, 2, :e5]
  ]
  intro_lead.each { |s, g, n| add_note.call(0, s, g, n, 0.95) }
  [0, 4, 8, 12].each { |s| add_note.call(2, s, 3, :a2, 0.95) }

  # イントロフィルイン (ドラム)
  [0, 4, 8, 12].each do |s|
    add_note.call(4, s, 2, :c2, 1.0)
  end
  [2, 6, 10, 12, 14, 15].each do |s|
    t = s * step16
    events << { type: :patch, time: t, ch: 7, patch: snare_p, apply_global: true }
    events << { type: :note_on, time: t, ch: 7, note: :c4, velocity: (s >= 12 ? 0.95 : 0.75) }
    events << { type: :note_off, time: t + step16 * 0.6, ch: 7 }
  end

  # --- ループ部 (4小節 = 64ステップ: ステップ 16..79) ---
  # コード進行: Am -> F -> G -> Em/E7
  bass_roots = [:a2, :f2, :g2, :e2]
  arp_chords = [
    [:a4, :c5, :e5, :a5],
    [:f4, :a4, :c5, :f5],
    [:g4, :b4, :d5, :g5],
    [:e4, :"g#4", :b4, :e5]
  ]

  # ch0: キャッチーなアーケードリードメロディ
  melody = [
    # Bar 1 (16..31)
    [16, 3, :e5], [19, 3, :d5], [22, 2, :c5], [24, 2, :a4], [26, 2, :c5], [28, 4, :e5],
    # Bar 2 (32..47)
    [32, 3, :f5], [35, 3, :e5], [38, 2, :d5], [40, 4, :c5], [44, 4, :a4],
    # Bar 3 (48..63)
    [48, 3, :d5], [51, 3, :c5], [54, 2, :b4], [56, 2, :g4], [58, 2, :b4], [60, 4, :d5],
    # Bar 4 (64..79)
    [64, 4, :e5], [68, 2, :d5], [70, 2, :c5], [72, 4, :b4], [76, 4, :"g#4"]
  ]
  melody.each { |s, g, n| add_note.call(0, s, g, n, 1.0) }

  # ch1: シンセブラスバッキング
  brass_hits = [
    [16, 4, :c4], [22, 2, :c4], [28, 4, :c4],
    [32, 4, :a3], [38, 2, :a3], [44, 4, :a3],
    [48, 4, :b3], [54, 2, :b3], [60, 4, :b3],
    [64, 4, :b3], [72, 4, :e4]
  ]
  brass_hits.each { |s, g, n| add_note.call(1, s, g, n, 0.72) }

  # ch2: スラップベース (オクターブ駆動) + ch3: エレピアルペジオ
  bar = 0
  while bar < 4
    base_s = 16 + bar * 16
    root_low = bass_roots[bar]
    root_oct = case root_low
               when :a2 then :a3
               when :f2 then :f3
               when :g2 then :g3
               else :e3
               end
    chord = arp_chords[bar]

    s = 0
    while s < 16
      step_idx = base_s + s
      # ベース (16分刻みの定番オクターブパターン)
      if (s % 4) == 0
        add_note.call(2, step_idx, 2, root_low, 0.95)
      elsif (s % 4) == 2
        add_note.call(2, step_idx, 1, root_oct, 0.85)
      end

      # アルペジオ
      if (s % 2) == 0
        add_note.call(3, step_idx, 2, chord[(s / 2) % 4], 0.55)
      end

      # ドラム (ch4 キック / ch7 スネア・ハイハット)
      if (s % 4) == 0
        add_note.call(4, step_idx, 2, :c2, 1.0)
      end

      t = step_idx * step16
      if s == 4 || s == 12 || (bar == 3 && s == 14)
        events << { type: :patch, time: t, ch: 7, patch: snare_p, apply_global: true }
        events << { type: :note_on, time: t, ch: 7, note: :c4, velocity: 0.95 }
        events << { type: :note_off, time: t + step16 * 0.7, ch: 7 }
      elsif (s % 2) == 0
        events << { type: :patch, time: t, ch: 7, patch: hihat_p, apply_global: true }
        events << { type: :note_on, time: t, ch: 7, note: :c5, velocity: 0.65 }
        events << { type: :note_off, time: t + step16 * 0.4, ch: 7 }
      end

      s += 1
    end
    bar += 1
  end

  loop_start_sec = 16.0 * step16
  loop_end_sec   = 80.0 * step16
  [events, loop_start_sec, loop_end_sec]
end

# ------------------------------------------------------------------
# 2. 起動前初期化・BGM 1本合成 & 鍵盤サンプル準備
# ------------------------------------------------------------------
bgm_events, bgm_loop_start, bgm_loop_end = build_arcade_bgm_events
bgm_pcm, ls_frame, le_frame = FM.render_events_pcm(
  bgm_events,
  loop_start: bgm_loop_start,
  loop_end: bgm_loop_end,
  volume: 0.85,
  sample_rate: 44100
)
bgm_sound = Sound.from_pcm(bgm_pcm, channels: 2, sample_rate: 44100, bus: :bgm)
bgm_sound.set_loop_points_pcm(ls_frame, le_frame)
bgm_sound.looping = true

preset_names = FM.preset_names
selected_preset = preset_names[0]
selected_patch = FM.preset(selected_preset)
audition_notes = [:c3, :f3, :a3, :c4, :e4, :g4, :a4, :c5]
key_notes = [
  [:z, :c4], [:s, :"c#4"], [:x, :d4], [:d, :"d#4"], [:c, :e4], [:v, :f4],
  [:g, :"f#4"], [:b, :g4], [:h, :"g#4"], [:n, :a4], [:j, :"a#4"], [:m, :b4]
]
tone_cache = {}
preset_buttons = {}
last_note_label = "A4"
status_text = "Ready. Click presets/notes or press Z-M keys to play YM2151 FM sounds."

play_preset_note = lambda do |note_sym|
  cache_key = "#{selected_preset}:#{note_sym}"
  snd = tone_cache[cache_key]
  unless snd
    snd = FM.tone(selected_patch, note: note_sym, gate: 0.35, release: 0.45, volume: 0.9)
    tone_cache[cache_key] = snd
  end
  snd.play
  last_note_label = note_sym.to_s.upcase
  status_text = "Playing [#{selected_patch.name}] @ #{last_note_label}"
end

# ------------------------------------------------------------------
# 3. UI 構築
# ------------------------------------------------------------------
stage = UI::Stage.new(width: 1120, height: 740, theme: UI::Theme.new(:compact, padding: 8, gap: 5))

lbl_patch_title   = nil
lbl_patch_opm     = nil
lbl_patch_intuit  = nil
opm_preview_lines = []
lbl_bgm_state     = nil
bar_bgm_progress  = nil
btn_bgm_loop      = nil
bgm_loop_enabled  = true

rebuild_patch_info = lambda do
  p = selected_patch
  lbl_patch_title.text = "#{p.name} (ALG #{p.alg}, FB #{p.fb}, PAN #{p.pan}, Noise: #{p.noise_enable ? "ON(#{p.noise_freq})" : "OFF"})"

  c2 = p.c2
  m1 = p.m1
  lbl_patch_opm.text = "OPM  | M1 TL=#{m1.tl} MUL=#{m1.mul} AR=#{m1.ar} D1R=#{m1.d1r} | C2 TL=#{c2.tl} MUL=#{c2.mul} AR=#{c2.ar} RR=#{c2.rr} DT2=#{c2.dt2}"
  atk_str = c2.attack_sec.infinite? ? "INF" : "#{c2.attack_sec.round(3)}s"
  rel_str = c2.release_sec.infinite? ? "INF" : "#{c2.release_sec.round(3)}s"
  lbl_patch_intuit.text = "Easy | M1 Lv=#{m1.level_percent.round(0)}% x#{m1.ratio} | C2 Lv=#{c2.level_percent.round(0)}% x#{c2.ratio} Atk=#{atk_str} Rel=#{rel_str} Sus=#{c2.sustain_percent.round(0)}%"

  opm_lines = p.to_opm(number: 0).split("\n")
  i = 0
  while i < opm_preview_lines.length
    opm_preview_lines[i].text = opm_lines[i + 6] || ""
    i += 1
  end

  preset_names.each do |pname|
    btn = preset_buttons[pname]
    btn.active = (pname == selected_preset) if btn
  end
end

# --- 左パネル: プリセット試聴 & パラメータ確認 ---
stage.panel(20, 66, width: 530, height: 620, title: "YM2151 (OPM) Presets & Keyboard Audition") do |w|
  w.label("Select a preset (15 YM2151 voices incl. DT2 bells & ch7 noise):", size: 12, color: [160, 175, 200])

  row_idx = 0
  while row_idx < 5
    w.hbox(padding: 0, gap: 6, height: 30) do |row|
      preset_names[row_idx * 3, 3].each do |pname|
        preset_buttons[pname] = row.button(pname.to_s, flex: 1) do
          selected_preset = pname
          selected_patch = FM.preset(pname)
          rebuild_patch_info.call
          play_preset_note.call(:c4)
        end
      end
    end
    row_idx += 1
  end

  w.divider
  w.label("Audition Notes (or press Z S X D C V G B H N J M on keyboard):", size: 12, color: [220, 200, 130])
  w.hbox(padding: 0, gap: 6, height: 30) do |row|
    audition_notes.each do |nsym|
      row.button(nsym.to_s.upcase, flex: 1) { play_preset_note.call(nsym) }
    end
  end

  w.divider
  w.label("Selected Voice Summary (OPM Registers <-> Intuitive Values):", size: 12, color: [130, 210, 190])
  lbl_patch_title  = w.label("", size: 13, color: [255, 225, 130])
  lbl_patch_opm    = w.label("", size: 11, color: [185, 200, 225])
  lbl_patch_intuit = w.label("", size: 11, color: [165, 230, 185])

  w.divider
  w.label("VOPM (.opm) Export Preview:", size: 12, color: [160, 175, 200])
  7.times do
    opm_preview_lines << w.label("", size: 11, color: [145, 165, 185])
  end
end

# --- 右パネル: 1本合成 FM ミニ曲プレイヤー & 波形 ---
stage.panel(570, 66, width: 530, height: 620, title: "Single-Sound FM Sequenced BGM (Pre-Rendered)") do |w|
  w.label("6ch YM2151 mini-track rendered into ONE seamless-loop Sound!", size: 12, color: [160, 175, 200])
  lbl_bgm_state = w.label("BGM: Stopped (0.0s / #{bgm_sound.length.round(2)}s)", size: 14, color: [245, 195, 110])

  bar_bgm_progress = w.progress_bar(0.0, 0.0, bgm_sound.length, height: 20)

  w.hbox(padding: 0, gap: 8, height: 32) do |row|
    row.button("Play BGM", flex: 1)  { bgm_sound.play; status_text = "Playing pre-rendered YM2151 BGM" }
    row.button("Pause", flex: 1)     { bgm_sound.pause; status_text = "Paused BGM" }
    row.button("Stop", flex: 1)      { bgm_sound.stop; status_text = "Stopped BGM" }
    btn_bgm_loop = row.button("Loop: ON", flex: 1) do
      bgm_loop_enabled = !bgm_loop_enabled
      bgm_sound.looping = bgm_loop_enabled
      btn_bgm_loop.label = bgm_loop_enabled ? "Loop: ON" : "Loop: OFF"
    end
  end

  w.label("Stereo Waveform Overview (Yellow = Loop Start, White = Playhead):", size: 12, color: [180, 190, 210])

  w.custom(height: 135) do |cw|
    sx = cw.screen_left
    sy = cw.screen_top
    sw = cw.screen_width
    sh = cw.screen_height
    Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 16, 22], border_color: [70, 78, 95], border_width: 1.0, camera: false)
    mid_y = sy + sh * 0.5
    Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [40, 48, 62], camera: false)

    total_samples = bgm_pcm.length / 2
    if total_samples > 1 && sw > 2.0
      # ループ開始位置マーカー
      loop_ratio = ls_frame.to_f / total_samples.to_f
      lx = sx + sw * loop_ratio
      Window.draw_line(lx, sy, lx, sy + sh, color: [230, 190, 60], width: 1.5, camera: false)

      step_f = total_samples.to_f / sw
      px = 0.0
      prev_x = sx
      prev_y = mid_y
      while px < sw
        fidx = (px * step_f).to_i
        fidx = total_samples - 1 if fidx >= total_samples
        val = (bgm_pcm[fidx * 2] + bgm_pcm[fidx * 2 + 1]) * 0.5
        py = mid_y - val * (sh * 0.44)
        Window.draw_line(prev_x, prev_y, sx + px, py, color: [85, 220, 165], camera: false)
        prev_x = sx + px
        prev_y = py
        px += 1.0
      end

      if bgm_sound.length > 0.0
        head_x = sx + sw * (bgm_sound.time / bgm_sound.length)
        Window.draw_line(head_x, sy, head_x, sy + sh, color: [255, 255, 255], width: 2.0, camera: false)
      end
    end
  end

  w.divider
  w.label("Track Assignment (YM2151 8-Channel Architecture):", size: 12, color: [130, 210, 190])
  w.label("  CH0: Arcade Lead (FB=7, LFO Vibrato)    | Center", size: 11, color: [185, 195, 215])
  w.label("  CH1: Synth Brass (Detuned 2-Pair)       | Left", size: 11, color: [185, 195, 215])
  w.label("  CH2: Slap Bass (Octave Pattern)         | Center", size: 11, color: [185, 195, 215])
  w.label("  CH3: FM E.Piano (16-beat Arpeggio)      | Right", size: 11, color: [185, 195, 215])
  w.label("  CH4: FM Kick                            | Center", size: 11, color: [185, 195, 215])
  w.label("  CH7: OPM Snare / HiHat (HW Noise Ch)    | Center / Right", size: 11, color: [185, 195, 215])
  w.label("Buses & Master:", size: 12, color: [180, 190, 210])
  w.slider("BGM Vol", Audio.bus_volume(:bgm), 0.0, 1.5, format: "%.2f") { |v| Audio.set_bus_volume(:bgm, v) }
  w.slider("SE Vol",  Audio.bus_volume(:se),  0.0, 1.5, format: "%.2f") { |v| Audio.set_bus_volume(:se, v) }
end

rebuild_patch_info.call

# ------------------------------------------------------------------
# 4. メインループ (フレームベース)
# ------------------------------------------------------------------
Window.loop(1120, 740, "Zenoo::FM - YM2151 (OPM) FM Synthesizer Demo") do
  # キーボードピアノ試聴
  ki = 0
  while ki < key_notes.length
    if Input.key_push?(key_notes[ki][0])
      play_preset_note.call(key_notes[ki][1])
    end
    ki += 1
  end

  cur_t = bgm_sound.time
  len_t = bgm_sound.length
  state_str = bgm_sound.playing? ? "Playing" : (bgm_sound.paused? ? "Paused" : "Stopped")
  lbl_bgm_state.text = "BGM: #{state_str} (#{cur_t.round(2)}s / #{len_t.round(2)}s | Loop >= #{bgm_loop_start.round(2)}s)"
  bar_bgm_progress.value = cur_t

  Window.draw_rect(0, 0, 1120, 740, color: [18, 22, 30])
  Window.draw_rect(0, 0, 1120, 56, color: [28, 34, 46])
  Window.draw_text(24, 14, "Zenoo::FM - YM2151 (OPM) Synthesizer", size: 22, color: [110, 200, 255])
  Window.draw_text(440, 20, "4-Operator FM + Hardware Noise + VOPM (.opm) + Single-Sound BGM", size: 13, color: [165, 175, 195])

  Window.draw_rect(0, 696, 1120, 44, color: [24, 28, 38])
  Window.draw_text(24, 710, "Status: #{status_text}", size: 14, color: [150, 225, 130])

  stage.update
  stage.draw
end
