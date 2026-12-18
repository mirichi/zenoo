# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ext/ui'
require 'zenoo/ext/synth'

def find_asset_file(rel_path)
  candidates = [
    rel_path,
    "../#{rel_path}",
    "../../#{rel_path}",
    "/#{rel_path}",
    File.expand_path("../#{rel_path}", __dir__)
  ]
  candidates.each do |p|
    return p if File.exist?(p)
  end
  rel_path
end

# ------------------------------------------------------------------
# 1. 同期 PCM パッチ準備 (SoundEffect + WAV / OGG ファイル)
# ------------------------------------------------------------------
CUSTOM_PATCHES = {
  se_kick: Synth::PCMPatch.from_sound_effect(
    name: "SE Kick", wave: :sine, freq: 150.0, min_freq: 36.0, slide: -450.0,
    sfx_attack: 0.001, sustain: 0.03, punch: 0.45, decay: 0.14, sfx_volume: 0.95, volume: 0.95
  ),
  se_snare: Synth::PCMPatch.from_sound_effect(
    name: "SE Snare", wave: :noise, freq: 240.0,
    sfx_attack: 0.001, sustain: 0.03, punch: 0.5, decay: 0.12, lpf_cutoff: 5200.0, sfx_volume: 0.78, volume: 0.85
  ),
  se_hat: Synth::PCMPatch.from_sound_effect(
    name: "SE HiHat", wave: :noise, freq: 900.0,
    sfx_attack: 0.001, sustain: 0.01, decay: 0.04, lpf_cutoff: 12000.0, sfx_volume: 0.55, volume: 0.75
  ),
  sample_wav: Synth::PCMPatch.load(
    find_asset_file("assets/sounds/sample.wav"), name: "sample.wav", base_note: :c4, pitch_track: true, one_shot: false, release: 0.08, volume: 0.7
  ),
  sample_ogg: Synth::PCMPatch.load(
    find_asset_file("assets/sounds/sample.ogg"), name: "sample.ogg", base_note: :c4, pitch_track: true, one_shot: false, release: 0.08, volume: 0.7
  )
}.freeze

# ------------------------------------------------------------------
# 2. MML マルチトラック楽曲データ定義 (FM + PSG + PCM)
# ------------------------------------------------------------------
SONG1_MML = <<~MML
  // Song 1: Arcade Stage 1 (FM 4ch + PSG 3ch + PCM 3ch, BPM 144)
  FM0:  t144 @lead_saw   pC v14 q7 o4 l8 e g a b >c d e16 r16 L e4. d8 c4 <a8>c8 e4 | f4. e8 d4 c4 <a4 | >d4. c8 <b4 g8b8 >d4 | e4 d8c8 <b4 g#4
  FM1:  t144 @synth_brass pL v11 q6 o4 r1 L c4 r8 c8 r4 c4 | <a4 r8 a8 r4 a4 | b4 r8 b8 r4 b4 | b4 r4 >e4 r4
  FM2:  t144 @slap_bass  pC v14 q6 o2 l8 a r a r a r a r L [a >a< a >a< a >a< a >a< | f >f< f >f< f >f< f >f< | g >g< g >g< g >g< g >g< | e >e< e >e< e >e< e >e<]1
  FM3:  t144 @epiano     pR v10 q7 o4 l8 r1 L [a >c e a<]2 | [f a >c f<]2 | [g b >d g<]2 | [e g# b >e<]2
  PSG0: t144 @psg_arp    P-60 v10 q7 o5 l2 r1 L a1 | f1 | g1 | e1
  PSG1: t144 @psg_pwm    P60  v9  q7 o4 l1 r1 L a | f | g | e
  PCM0: t144 @se_kick    pC v15 o4 l4 c c c c L [c c c c]4
  PCM1: t144 @se_snare   P-15 v13 o4 l8 r c r c r c c16 c16 L [r c r c r c c16 c16]4
  PCM2: t144 @se_hat     P40  v11 o5 l16 r1 L [c r c r c8 c r]8
MML

SONG2_MML = <<~MML
  // Song 2: OPM Fusion / Boss (FM + PSG + WAV/OGG Sampler, BPM 132)
  FM0:  t132 @bell       pC v14 q7 o5 l8 L c4 d-8 e-8 g4 b-8 >c8 | <b-4 g4 f4 e-4 | c4 d-8 e-8 g4 f4 | e-8 d-8 c4 <b-4 g4
  FM1:  t132 @organ      pL v10 q7 o3 l2 L c1 | <a-1 | b-1 | g1
  FM2:  t132 @fm_bass    pC v15 q7 o2 l16 L [c8 r16 c16 >c8< c8 r8 c8 <b-8> c8]2 [a-8 r16 a-16 >a-8< a-8 b-8 r16 b-16 >b-8< b-8]1 [g8 r16 g16 >g8< g8 r8 g8 b-8 g8]1
  PSG0: t132 @psg_lead   P45  v11 q7 o5 l8 L r1 | r4 g4 f4 e-4 | r1 | r4 d-8 c8 <b-4 g4
  PSG1: t132 @psg_bass   P-35 v12 q6 o3 l8 L c r c r c r c r | <a- r a- r b- r b- r | c r c r c r c r | g r g r g r g r
  PCM0: t132 @se_kick    pC v15 o4 l4 L [c8. c16 c4 c8. c16 c4]2
  PCM1: t132 @se_snare   pC v13 o4 l8 L [r c r c]4
  PCM2: t132 @sample_wav P-50 v9  o4 l2 L c2 r2 | r1 | g2 r2 | r1
  PCM3: t132 @sample_ogg P50  v9  o4 l2 L r1 | f2 r2 | r1 | g2 r2
MML

SONGS = [
  { title: "Song 1: Arcade Stage 1 (FM+PSG+PCM, BPM 144)", mml: SONG1_MML },
  { title: "Song 2: OPM Fusion / Boss (FM+PSG+WAV/OGG, BPM 132)", mml: SONG2_MML }
].freeze

# ------------------------------------------------------------------
# 3. 起動前初期化 (リアルタイム合成なので待ち時間ほぼ 0ms)
# ------------------------------------------------------------------
SAMPLE_RATE = 44100
song_cache = {}

build_song_entry = lambda do |mml_text|
  player = Synth.mml(mml_text, patches: CUSTOM_PATCHES, volume: 0.85, sample_rate: SAMPLE_RATE, bus: :bgm)
  { player: player, mml: mml_text }
end

song_cache[0] = build_song_entry.call(SONGS[0][:mml])
cur_entry     = song_cache[0]
selected_idx  = 0
bgm_loop      = true
copy_frames   = 0
status_text   = "Ready. Real-time MML synthesis active (instant song switching)!"

# ------------------------------------------------------------------
# 4. UI 構築
# ------------------------------------------------------------------
stage = UI::Stage.new(width: 1120, height: 720, theme: UI::Theme.new(:compact, padding: 8, gap: 5))

song_btns        = {}
lbl_bgm_state    = nil
bar_bgm_progress = nil
btn_loop_toggle  = nil
sl_tempo         = nil
sl_transpose     = nil
mute_btns        = {}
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

sync_player_controls = lambda do
  p = cur_entry[:player]
  p.looping = bgm_loop
  p.tempo_scale = sl_tempo.value if sl_tempo
  p.transpose = sl_transpose.value.to_i if sl_transpose
  mute_btns.each do |ch, btn|
    p.set_track_mute(ch, btn.active)
  end
end

select_song = lambda do |idx, auto_play: true|
  cur_entry[:player].stop
  unless song_cache[idx]
    song_cache[idx] = build_song_entry.call(SONGS[idx][:mml])
  end
  cur_entry = song_cache[idx]
  selected_idx = idx
  sync_player_controls.call
  bar_bgm_progress.max = cur_entry[:player].length if bar_bgm_progress
  song_btns.each { |k, b| b.active = (k == idx) }
  rebuild_mml_view.call(cur_entry[:mml])
  if auto_play
    cur_entry[:player].play
    status_text = "Playing #{SONGS[idx][:title]}"
  else
    status_text = "Loaded #{SONGS[idx][:title]}"
  end
end

# --- 左パネル: 曲切替・再生制御・リアルタイム制御・オシロスコープ・ライブ MML ---
stage.panel(20, 62, width: 525, height: 616, title: "Synth::MML Real-Time Player & Live Editor") do |w|
  w.label("Real-Time Multi-Track MML (FM 8ch + PSG 6ch + PCM 4ch):", size: 12, color: [160, 178, 205])

  w.hbox(padding: 0, gap: 6, height: 28) do |row|
    SONGS.each_with_index do |_s, idx|
      song_btns[idx] = row.button("Song #{idx + 1}", flex: 1) do
        select_song.call(idx, auto_play: true)
      end
    end
  end

  lbl_bgm_state = w.label("", size: 12, color: [245, 195, 110])
  bar_bgm_progress = w.progress_bar(0.0, 0.0, cur_entry[:player].length, height: 18)

  w.hbox(padding: 0, gap: 6, height: 28) do |row|
    row.button("Play", flex: 1)  { cur_entry[:player].play; status_text = "Playing BGM" }
    row.button("Pause", flex: 1) { cur_entry[:player].pause; status_text = "Paused BGM" }
    row.button("Stop", flex: 1)  { cur_entry[:player].stop; status_text = "Stopped BGM" }
    btn_loop_toggle = row.button("Loop: ON", flex: 1) do
      bgm_loop = !bgm_loop
      cur_entry[:player].looping = bgm_loop
      btn_loop_toggle.label = bgm_loop ? "Loop: ON" : "Loop: OFF"
    end
  end

  sl_tempo = w.slider("Tempo Scale", 1.0, 0.5, 2.0, step: 0.05, format: "%.2fx", height: 20) do |v|
    cur_entry[:player].tempo_scale = v
  end
  sl_transpose = w.slider("Transpose", 0, -12, 12, step: 1, format: "%+.0f st", height: 20) do |v|
    cur_entry[:player].transpose = v.to_i
  end

  w.label("Track Mute (FM / PSG / PCM):", size: 11, color: [165, 195, 215])
  w.hbox(padding: 0, gap: 4, height: 24) do |row|
    [[0, "FM0"], [1, "FM1"], [2, "FM2"], [3, "FM3"], [8, "PSG0"], [9, "PSG1"]].each do |ch, lbl|
      btn = row.button(lbl, flex: 1) do
        btn.active = !btn.active
        cur_entry[:player].set_track_mute(ch, btn.active)
      end
      mute_btns[ch] = btn
    end
  end
  w.hbox(padding: 0, gap: 4, height: 24) do |row|
    [[14, "PCM0"], [15, "PCM1"], [16, "PCM2"], [17, "PCM3"]].each do |ch, lbl|
      btn = row.button(lbl, flex: 1) do
        btn.active = !btn.active
        cur_entry[:player].set_track_mute(ch, btn.active)
      end
      mute_btns[ch] = btn
    end
  end

  w.label("Real-Time Output Oscilloscope:", size: 11, color: [180, 192, 212])
  w.custom(height: 112) do |cw|
    sx = cw.screen_left
    sy = cw.screen_top
    sw = cw.screen_width
    sh = cw.screen_height
    Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 17, 24], border_color: [68, 76, 94], border_width: 1.0, camera: false)
    mid_y = sy + sh * 0.5
    Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [38, 46, 60], camera: false)

    scope = cur_entry[:player].waveform_scope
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

  w.divider
  w.label("Live MML Scratchpad (use FM0:/PSG0:/PCM0: or ';'):", size: 11, color: [130, 215, 190])
  tb_live_mml = w.text_box("FM0: t144 @bell o5 l8 L [c e g >c<]2\nPSG0: t144 @psg_bass o3 l8 L [c r]4\nPCM0: t144 @se_kick o4 l4 L [c c]2", height: 24)

  play_live_mml = lambda do
    begin
      cur_entry[:player].stop
      custom_entry = build_song_entry.call(tb_live_mml.text)
      song_cache[:live] = custom_entry
      cur_entry = custom_entry
      selected_idx = -1
      sync_player_controls.call
      bar_bgm_progress.max = cur_entry[:player].length
      song_btns.each { |_k, b| b.active = false }
      rebuild_mml_view.call(cur_entry[:mml])
      cur_entry[:player].play
      status_text = "Playing Live MML (#{cur_entry[:player].length.round(2)}s)"
    rescue ArgumentError => e
      status_text = "MML Error: #{e.message}"
    end
  end

  tb_live_mml.on_submit { play_live_mml.call }
  w.hbox(padding: 0, gap: 8, height: 26) do |row|
    row.button("Play Live MML", flex: 1) { play_live_mml.call }
    row.button("Reset Example", width: 130) do
      tb_live_mml.text = "FM0: t144 @lead_saw o4 l8 [c d e g a g e d]2\nPSG0: t144 @psg_arp o5 l4 [c e]2\nPCM0: t144 @se_kick o4 l4 [c c]2"
    end
  end

  w.slider("BGM Vol", Audio.bus_volume(:bgm), 0.0, 1.5, format: "%.2f", height: 20) do |v|
    Audio.set_bus_volume(:bgm, v)
  end
end

# --- 右パネル: MML ソースコード表示 & コピー ---
stage.panel(565, 62, width: 535, height: 616, title: "MML Source Code") do |w|
  w.label("Tracks: FM0..7 (A..H), PSG0..5, PCM0..3 | Cmds: c..b(+/-/.), r, &/^, o, >/<, l, t, v, q, @, p, P, D, [...]N, L, y", size: 10, color: [165, 180, 205])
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
# 5. メインループ (フレームベース: 60fps)
# ------------------------------------------------------------------
Window.loop(1120, 720, "Zenoo::Synth::MML - 18ch Real-Time MML Synthesizer") do
  Window.clear([18, 22, 30])

  if copy_frames > 0
    copy_frames -= 1
    if copy_frames == 0
      btn_copy_mml.label = "Copy MML to Clipboard" if btn_copy_mml
    end
  end

  pl = cur_entry[:player]
  state_str = pl.playing? ? "Playing" : (pl.paused? ? "Paused" : "Stopped")
  loop_info = pl.loop_start ? "Loop >= #{pl.loop_start.round(2)}s" : "No Loop Point"
  lbl_bgm_state.text = "#{state_str} (#{pl.time.round(2)}s / #{pl.length.round(2)}s | #{loop_info})"
  bar_bgm_progress.value = pl.time

  Window.draw_rect(0, 0, 1120, 52, color: [26, 32, 44])
  Window.draw_text(22, 12, "Zenoo::Synth::MML - Real-Time Multi-Track MML Synthesizer", size: 22, color: [110, 200, 255])
  Window.draw_text(570, 18, "FM (8ch) + PSG (6ch) + PCM (4ch) | Zero Pre-Render Wait", size: 13, color: [165, 178, 200])

  Window.draw_rect(0, 686, 1120, 34, color: [24, 28, 38])
  Window.draw_text(22, 695, "Status: #{status_text}", size: 13, color: [150, 225, 130])

  stage.update
  stage.draw
end
