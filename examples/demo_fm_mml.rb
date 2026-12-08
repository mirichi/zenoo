# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ui'
require 'zenoo/fm'

# ------------------------------------------------------------------
# 1. MML マルチトラック楽曲データ定義
# ------------------------------------------------------------------
SONG1_MML = <<~MML
  // Arcade Stage 1 (6ch, BPM 144, Intro 1 bar + Loop 4 bars)
  A t144 @lead_saw pC v14 q7 o4 l8 e g a b >c d e16 r16 L e4. d8 c4 <a8>c8 e4 | f4. e8 d4 c4 <a4 | >d4. c8 <b4 g8b8 >d4 | e4 d8c8 <b4 g#4
  B t144 @synth_brass pL v11 q6 o4 r1 L c4 r8 c8 r4 c4 | <a4 r8 a8 r4 a4 | b4 r8 b8 r4 b4 | b4 r4 >e4 r4
  C t144 @slap_bass pC v14 q6 o2 l8 a r a r a r a r L [a >a< a >a< a >a< a >a< | f >f< f >f< f >f< f >f< | g >g< g >g< g >g< g >g< | e >e< e >e< e >e< e >e<]1
  D t144 @epiano pR v10 q7 o4 l8 r1 L [a >c e a<]2 | [f a >c f<]2 | [g b >d g<]2 | [e g# b >e<]2
  E t144 @kick pC v15 q6 o2 l4 c c c c L [c c c c]4
  H t144 @snare pC v13 q6 o4 l8 r c r c r c c16 c16 L [pR @hihat c pC @snare c pR @hihat c pC @snare c]3 pR @hihat c pC @snare c pR @hihat c c16 c16
MML

SONG2_MML = <<~MML
  // OPM Fusion / Boss (5ch, BPM 132, Loop 4 bars with DT2 Bell & Organ)
  A t132 @bell pC v14 q7 o5 l8 L c4 d-8 e-8 g4 b-8 >c8 | <b-4 g4 f4 e-4 | c4 d-8 e-8 g4 f4 | e-8 d-8 c4 <b-4 g4
  B t132 @organ pL v10 q7 o3 l2 L c1 | <a-1 | b-1 | g1
  C t132 @fm_bass pC v15 q7 o2 l16 L [c8 r16 c16 >c8< c8 r8 c8 <b-8> c8]2 [a-8 r16 a-16 >a-8< a-8 b-8 r16 b-16 >b-8< b-8]1 [g8 r16 g16 >g8< g8 r8 g8 b-8 g8]1
  D t132 @kick pC v15 q6 o2 l4 L [c8. c16 c4 c8. c16 c4]2
  H t132 pR @hihat v11 q5 o5 l16 L [[c8 c c]3 pC @snare c8 pR @hihat c8]2
MML

SONGS = [
  { title: "Song 1: Arcade Stage 1 (6ch, BPM 144)", mml: SONG1_MML },
  { title: "Song 2: OPM Fusion / Boss (5ch, BPM 132)", mml: SONG2_MML }
].freeze

# ------------------------------------------------------------------
# 2. 起動前初期化 (Song 1 のみ初期合成, Song 2 は選択時に遅延合成)
# ------------------------------------------------------------------
SAMPLE_RATE = 44100
song_cache = {}

build_song_entry = lambda do |mml_text|
  pcm, ls_frame, le_frame = FM.mml_pcm(mml_text, volume: 0.85, sample_rate: SAMPLE_RATE)
  snd = Sound.from_pcm(pcm, channels: 2, sample_rate: SAMPLE_RATE, bus: :bgm)
  if ls_frame
    snd.set_loop_points_pcm(ls_frame, le_frame || 0)
    snd.looping = true
  end
  { sound: snd, pcm: pcm, ls_frame: ls_frame, le_frame: le_frame, mml: mml_text }
end

song_cache[0] = build_song_entry.call(SONGS[0][:mml])
cur_entry     = song_cache[0]
selected_idx  = 0
bgm_loop      = true
copy_frames   = 0
status_text   = "Ready. Play pre-rendered MML BGM or type custom MML below!"

# ------------------------------------------------------------------
# 3. UI 構築
# ------------------------------------------------------------------
stage = UI::Stage.new(width: 1120, height: 720, theme: UI::Theme.new(:compact, padding: 8, gap: 5))

song_btns        = {}
lbl_bgm_state    = nil
bar_bgm_progress = nil
btn_loop_toggle  = nil
tb_live_mml      = nil
mml_code_box     = nil
btn_copy_mml     = nil

rebuild_mml_view = lambda do |text|
  return unless mml_code_box
  mml_code_box.children.dup.each { |c| c.parent = nil }
  text.split("\n").each do |raw|
    line = raw.rstrip
    col = if line.strip.start_with?("//")
            [120, 195, 145]
          elsif !line.strip.empty?
            [215, 225, 240]
          else
            [160, 160, 160]
          end
    mml_code_box.label(line, size: 11, color: col)
  end
end

select_song = lambda do |idx, auto_play: true|
  cur_entry[:sound].stop
  unless song_cache[idx]
    song_cache[idx] = build_song_entry.call(SONGS[idx][:mml])
  end
  cur_entry = song_cache[idx]
  selected_idx = idx
  cur_entry[:sound].looping = bgm_loop
  bar_bgm_progress.max = cur_entry[:sound].length if bar_bgm_progress
  song_btns.each { |k, b| b.active = (k == idx) }
  rebuild_mml_view.call(cur_entry[:mml])
  if auto_play
    cur_entry[:sound].play
    status_text = "Playing #{SONGS[idx][:title]}"
  else
    status_text = "Loaded #{SONGS[idx][:title]}"
  end
end

# --- 左パネル: 曲切替・再生制御・波形・ライブ MML 入力 ---
stage.panel(20, 62, width: 525, height: 616, title: "FM::MML Player & Live Synthesizer") do |w|
  w.label("Select MML Multi-Track Song (rendered into ONE seamless Sound):", size: 12, color: [160, 178, 205])

  w.hbox(padding: 0, gap: 6, height: 30) do |row|
    SONGS.each_with_index do |s, idx|
      song_btns[idx] = row.button("Song #{idx + 1}", flex: 1) do
        select_song.call(idx, auto_play: true)
      end
    end
  end

  lbl_bgm_state = w.label("", size: 13, color: [245, 195, 110])
  bar_bgm_progress = w.progress_bar(0.0, 0.0, cur_entry[:sound].length, height: 20)

  w.hbox(padding: 0, gap: 6, height: 32) do |row|
    row.button("Play", flex: 1)  { cur_entry[:sound].play; status_text = "Playing BGM" }
    row.button("Pause", flex: 1) { cur_entry[:sound].pause; status_text = "Paused BGM" }
    row.button("Stop", flex: 1)  { cur_entry[:sound].stop; status_text = "Stopped BGM" }
    btn_loop_toggle = row.button("Loop: ON", flex: 1) do
      bgm_loop = !bgm_loop
      cur_entry[:sound].looping = bgm_loop
      btn_loop_toggle.label = bgm_loop ? "Loop: ON" : "Loop: OFF"
    end
  end

  w.label("Stereo Waveform (Yellow = MML 'L' Loop Point, White = Playhead):", size: 12, color: [180, 192, 212])
  w.custom(height: 165) do |cw|
    sx = cw.screen_left
    sy = cw.screen_top
    sw = cw.screen_width
    sh = cw.screen_height
    Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 17, 24], border_color: [68, 76, 94], border_width: 1.0, camera: false)
    mid_y = sy + sh * 0.5
    Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [38, 46, 60], camera: false)

    pcm = cur_entry[:pcm]
    total_f = pcm.length / 2
    if total_f > 1 && sw > 2.0
      if cur_entry[:ls_frame]
        lx = sx + sw * (cur_entry[:ls_frame].to_f / total_f.to_f)
        Window.draw_line(lx, sy, lx, sy + sh, color: [235, 195, 65], width: 1.5, camera: false)
      end

      step_f = total_f.to_f / sw
      px = 0.0
      prev_x = sx
      prev_y = mid_y
      while px < sw
        fidx = (px * step_f).to_i
        fidx = total_f - 1 if fidx >= total_f
        val = (pcm[fidx * 2] + pcm[fidx * 2 + 1]) * 0.5
        py = mid_y - val * (sh * 0.44)
        Window.draw_line(prev_x, prev_y, sx + px, py, color: [85, 220, 165], camera: false)
        prev_x = sx + px
        prev_y = py
        px += 1.0
      end

      snd = cur_entry[:sound]
      if snd.length > 0.0
        hx = sx + sw * (snd.time / snd.length)
        Window.draw_line(hx, sy, hx, sy + sh, color: [255, 255, 255], width: 2.0, camera: false)
      end
    end
  end

  w.divider
  w.label("Live MML Scratchpad (use ';' for multi-track, '@' for presets):", size: 12, color: [130, 215, 190])
  tb_live_mml = w.text_box("t144 @bell o5 l8 [c e g >c<]2; t144 @fm_bass o2 l8 [c >c<]4", height: 26)

  render_live_mml = lambda do
    begin
      cur_entry[:sound].stop
      custom_entry = build_song_entry.call(tb_live_mml.text)
      song_cache[:live] = custom_entry
      cur_entry = custom_entry
      selected_idx = -1
      cur_entry[:sound].looping = bgm_loop
      bar_bgm_progress.max = cur_entry[:sound].length
      song_btns.each { |_k, b| b.active = false }
      rebuild_mml_view.call(cur_entry[:mml])
      cur_entry[:sound].play
      status_text = "Rendered & Playing Live MML (#{cur_entry[:sound].length.round(2)}s)"
    rescue ArgumentError => e
      status_text = "MML Error: #{e.message}"
    end
  end

  tb_live_mml.on_submit { render_live_mml.call }
  w.hbox(padding: 0, gap: 8, height: 28) do |row|
    row.button("Render & Play MML", flex: 1) { render_live_mml.call }
    row.button("Reset Example", width: 130) do
      tb_live_mml.text = "t144 @lead_saw o4 l8 [c d e g a g e d]2; t144 @slap_bass o2 l8 [c >c<]4"
    end
  end

  w.slider("BGM Vol", Audio.bus_volume(:bgm), 0.0, 1.5, format: "%.2f", height: 22) do |v|
    Audio.set_bus_volume(:bgm, v)
  end
end

# --- 右パネル: MML ソースコード表示 & コピー ---
stage.panel(565, 62, width: 535, height: 616, title: "MML Source Code") do |w|
  w.label("Supported: c..b(+/-/.), r, &/^, o, >/<, l, t, v0-15, q1-8, @preset, pL/R/C, D, [...]N, L, y", size: 11, color: [165, 180, 205])
  w.scroll_view(flex: 1, padding: 8, gap: 3) do |sv|
    mml_code_box = sv.vbox(padding: 0, gap: 3)
  end
  btn_copy_mml = w.button("Copy MML to Clipboard", height: 30) do
    Input.clipboard = cur_entry[:mml]
    copy_frames = 120
    btn_copy_mml.label = "Copied!"
    status_text = "Copied MML source to clipboard"
  end
end

select_song.call(0, auto_play: false)

# ------------------------------------------------------------------
# 4. メインループ (フレームベース: 60fps)
# ------------------------------------------------------------------
Window.loop(1120, 720, "Zenoo::FM::MML - YM2151 Multi-Track MML Synthesizer") do
  Window.clear([18, 22, 30])

  if copy_frames > 0
    copy_frames -= 1
    if copy_frames == 0
      btn_copy_mml.label = "Copy MML to Clipboard" if btn_copy_mml
    end
  end

  snd = cur_entry[:sound]
  state_str = snd.playing? ? "Playing" : (snd.paused? ? "Paused" : "Stopped")
  loop_info = cur_entry[:ls_frame] ? "Loop >= #{(cur_entry[:ls_frame].to_f / SAMPLE_RATE).round(2)}s" : "No Loop Point"
  lbl_bgm_state.text = "#{state_str} (#{snd.time.round(2)}s / #{snd.length.round(2)}s | #{loop_info})"
  bar_bgm_progress.value = snd.time

  Window.draw_rect(0, 0, 1120, 52, color: [26, 32, 44])
  Window.draw_text(22, 12, "Zenoo::FM::MML - Multi-Track FM BGM Synthesizer", size: 22, color: [110, 200, 255])
  Window.draw_text(535, 18, "Write MML -> Compile Events -> Single Seamless-Loop Sound", size: 13, color: [165, 178, 200])

  Window.draw_rect(0, 686, 1120, 34, color: [24, 28, 38])
  Window.draw_text(22, 695, "Status: #{status_text}", size: 13, color: [150, 225, 130])

  stage.update
  stage.draw
end
