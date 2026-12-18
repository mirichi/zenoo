# frozen_string_literal: true

require_relative '../lib/zenoo'
require 'zenoo/ext/ui'
require 'zenoo/ext/synth'

# ==============================================================================
# Zenoo::Synth - YM2151 (8ch FM) + 拡張 PSG (6ch) + 同期 PCM (4ch) リアルタイム統合音源デモ
# ==============================================================================
SAMPLE_RATE = 44100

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
# 1. 同期 PCM パッチ準備 (SoundEffect 波形 + 音声ファイル読み込み)
# ------------------------------------------------------------------
pcm_patches = {
  sfx_kick: Synth::PCMPatch.from_sound_effect(
    name: "SFX Kick", wave: :sine, freq: 145.0, min_freq: 38.0, slide: -420.0,
    sfx_attack: 0.001, sustain: 0.03, punch: 0.4, decay: 0.14, sfx_volume: 0.95, volume: 0.95
  ),
  sfx_snare: Synth::PCMPatch.from_sound_effect(
    name: "SFX Snare", wave: :noise, freq: 240.0,
    sfx_attack: 0.001, sustain: 0.03, punch: 0.5, decay: 0.13, lpf_cutoff: 5200.0, sfx_volume: 0.75, volume: 0.85
  ),
  wav_sample: Synth::PCMPatch.load(
    find_asset_file("assets/sounds/sample.wav"), name: "sample.wav", base_note: :c4, pitch_track: true, one_shot: false, release: 0.08, volume: 0.75
  ),
  ogg_sample: Synth::PCMPatch.load(
    find_asset_file("assets/sounds/sample.ogg"), name: "sample.ogg", base_note: :c4, pitch_track: true, one_shot: false, release: 0.08, volume: 0.75
  )
}

# ------------------------------------------------------------------
# 2. 18ch 統合リアルタイムシーケンス (FM + PSG + PCM)
# ------------------------------------------------------------------
DEMO_MML = <<~MML
  // Arcade Hybrid Song (FM + PSG + PCM, BPM 142)
  FM0:  t142 @lead_saw        pC v14 q7 o4 l8 L e g a b >c d e16 r16 | e4. d8 c4 <a8>c8 | d4. c8 <b4 g8b8 | >e4 d8c8 <b4 g#4
  FM1:  t142 @synth_brass     pL v11 q6 o4 l4 L c r8 c8 r4 c4 | <a r8 a8 r4 a4 | b r8 b8 r4 b4 | b r >e r
  FM2:  t142 @slap_bass       pC v14 q6 o2 l8 L [a >a<]4 | [f >f<]4 | [g >g<]4 | [e >e<]4
  FM3:  t142 @epiano          pR v10 q7 o4 l8 L [a >c e a<]2 | [f a >c f<]2 | [g b >d g<]2 | [e g# b >e<]2
  PSG0: t142 @psg_arp         P-55 v11 q7 o5 l4 L a1 | f1 | g1 | e1
  PSG1: t142 @psg_pulse       P55  v11 q6 o5 l8 L r e r e r e e16 r16 | r f r f r f f16 r16 | r g r g r g g16 r16 | r e r g# b >e< b g#
  PSG2: t142 @psg_noise_hihat P40  v10 q4 o5 l16 L [c r c r c8 c r]8
  PCM0: t142 @sfx_kick        pC v15 o4 l4 L [c c c c]4
  PCM1: t142 @sfx_snare       P-15 v14 o4 l8 L [r c r c r c c16 c16]4
  PCM2: t142 @wav_sample      P35  v9  o4 l2 L c1 | r1 | g2 r2 | r1
MML

bgm_player = Synth.mml(DEMO_MML, patches: pcm_patches, volume: 0.85, sample_rate: SAMPLE_RATE, bus: :bgm)

# ------------------------------------------------------------------
# 3. ライブ演奏用 Synth::Player (Z-M キーで押しっぱなし発音 + 離上でリリース)
# ------------------------------------------------------------------
live_player = Synth::Player.new(sample_rate: SAMPLE_RATE, bus: :se, gain: 0.9)
live_player.play

fm_names  = Synth.fm_preset_names
psg_names = Synth.psg_preset_names
pcm_keys  = [:sfx_kick, :sfx_snare, :wav_sample, :ogg_sample]

# :fm / :psg / :pcm
cur_mode       = :fm
cur_patch_name = fm_names[0]
cur_patch      = Synth.preset(cur_patch_name)
live_ch        = 0
held_key       = nil
status_text    = "Ready. Hold Z-M keys for real-time sustain & release, or play the 18ch BGM!"

key_notes = [
  [:z, :c4], [:s, :"c#4"], [:x, :d4], [:d, :"d#4"], [:c, :e4], [:v, :f4],
  [:g, :"f#4"], [:b, :g4], [:h, :"g#4"], [:n, :a4], [:j, :"a#4"], [:m, :b4]
]
audition_notes = [:c3, :f3, :a3, :c4, :e4, :g4, :a4, :c5]

apply_live_patch = lambda do |mode, name|
  cur_mode = mode
  cur_patch_name = name
  if mode == :fm
    cur_patch = Synth.preset(name)
    live_ch = cur_patch.noise_enable ? 7 : 0
    live_player.set_patch(live_ch, cur_patch, apply_global: true)
  elsif mode == :psg
    cur_patch = Synth.preset(name)
    live_ch = Synth::PSG_CH_OFFSET
    live_player.set_patch(live_ch, cur_patch)
  else
    cur_patch = pcm_patches[name]
    live_ch = Synth::PCM_CH_OFFSET
    live_player.set_patch(live_ch, cur_patch)
  end
end

apply_live_patch.call(:fm, fm_names[0])

trigger_audition = lambda do |note_sym|
  live_player.all_notes_off
  apply_live_patch.call(cur_mode, cur_patch_name)
  live_player.note_on(live_ch, note_sym, velocity: 0.95)
  status_text = "Live Note On [#{cur_patch.name}] ch=#{live_ch} @ #{note_sym.to_s.upcase}"
end

# ------------------------------------------------------------------
# 4. UI 構築
# ------------------------------------------------------------------
stage = UI::Stage.new(width: 1120, height: 740, theme: UI::Theme.new(:compact, padding: 8, gap: 5))

lbl_voice_info  = nil
lbl_bgm_state   = nil
bar_bgm_prog    = nil
btn_loop_toggle = nil
btn_mute_map    = {}
voice_btns      = {}

refresh_voice_ui = lambda do
  kind_tag = if cur_mode == :fm
               "FM (YM2151 ch#{live_ch}, ALG #{cur_patch.alg}, FB #{cur_patch.fb})"
             elsif cur_mode == :psg
               "PSG (ch#{live_ch}, wave=#{cur_patch.wave}, duty=#{cur_patch.duty.round(2)})"
             else
               "PCM (ch#{live_ch}, #{cur_patch.frame_count}f @ #{cur_patch.sample_rate}Hz, pitch_track=#{cur_patch.pitch_track})"
             end
  lbl_voice_info.text = "#{cur_patch.name} — #{kind_tag}" if lbl_voice_info
  voice_btns.each do |k, b|
    b.active = (k == "#{cur_mode}:#{cur_patch_name}")
  end
end

# --- 左パネル: ライブ演奏 (FM / PSG / PCM) ---
stage.panel(20, 66, width: 530, height: 620, title: "Live Real-Time Keyboard (Hold Z-M to Sustain)") do |w|
  w.label("FM Presets (YM2151 8ch):", size: 12, color: [130, 210, 255])
  row_idx = 0
  while row_idx < 5
    w.hbox(padding: 0, gap: 5, height: 26) do |row|
      fm_names[row_idx * 3, 3].each do |pname|
        voice_btns["fm:#{pname}"] = row.button(pname.to_s, flex: 1) do
          live_player.all_notes_off
          apply_live_patch.call(:fm, pname)
          refresh_voice_ui.call
          trigger_audition.call(:c4)
        end
      end
    end
    row_idx += 1
  end

  w.label("PSG Presets (Extended 6ch):", size: 12, color: [140, 235, 175])
  row_idx = 0
  while row_idx < 4
    w.hbox(padding: 0, gap: 5, height: 26) do |row|
      psg_names[row_idx * 3, 3].each do |pname|
        voice_btns["psg:#{pname}"] = row.button(pname.to_s.sub("psg_", ""), flex: 1) do
          live_player.all_notes_off
          apply_live_patch.call(:psg, pname)
          refresh_voice_ui.call
          trigger_audition.call(:c4)
        end
      end
    end
    row_idx += 1
  end

  w.label("PCM Patches (SoundEffect + WAV/OGG File Load):", size: 12, color: [245, 200, 120])
  w.hbox(padding: 0, gap: 5, height: 28) do |row|
    pcm_keys.each do |pkey|
      voice_btns["pcm:#{pkey}"] = row.button(pcm_patches[pkey].name, flex: 1) do
        live_player.all_notes_off
        apply_live_patch.call(:pcm, pkey)
        refresh_voice_ui.call
        trigger_audition.call(:c4)
      end
    end
  end

  w.divider
  lbl_voice_info = w.label("", size: 12, color: [255, 225, 130])
  w.hbox(padding: 0, gap: 5, height: 28) do |row|
    audition_notes.each do |nsym|
      row.button(nsym.to_s.upcase, flex: 1) { trigger_audition.call(nsym) }
    end
  end
  w.hbox(padding: 0, gap: 5, height: 26) do |row|
    row.button("Release Note (Note Off)", flex: 1) do
      live_player.all_notes_off
      status_text = "Live Note Off"
    end
  end

  w.label("Live Synth Oscilloscope:", size: 12, color: [175, 190, 210])
  w.custom(height: 92) do |cw|
    sx = cw.screen_left
    sy = cw.screen_top
    sw = cw.screen_width
    sh = cw.screen_height
    Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 16, 22], border_color: [70, 78, 95], border_width: 1.0, camera: false)
    mid_y = sy + sh * 0.5
    Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [40, 48, 62], camera: false)

    scope = live_player.waveform_scope
    n = scope.length
    if n > 1 && sw > 2.0
      step = sw / (n - 1).to_f
      i = 0
      prev_x = sx
      prev_y = mid_y - scope[0] * (sh * 0.44)
      while i < n
        px = sx + i * step
        py = mid_y - scope[i] * (sh * 0.44)
        Window.draw_line(prev_x, prev_y, px, py, color: [110, 210, 255], camera: false)
        prev_x = px
        prev_y = py
        i += 1
      end
    end
  end
end

# --- 右パネル: 18ch リアルタイムシーケンサ & トラック制御 ---
stage.panel(570, 66, width: 530, height: 620, title: "18ch Hybrid Sequencer (Real-Time Synthesis)") do |w|
  w.label("8 FM + 6 PSG + 4 PCM synthesized live inside miniaudio callback!", size: 12, color: [160, 175, 200])
  lbl_bgm_state = w.label("", size: 13, color: [245, 195, 110])
  bar_bgm_prog  = w.progress_bar(0.0, 0.0, bgm_player.length, height: 18)

  w.hbox(padding: 0, gap: 6, height: 30) do |row|
    row.button("Play", flex: 1)  { bgm_player.play; status_text = "Playing 18ch real-time BGM" }
    row.button("Pause", flex: 1) { bgm_player.pause; status_text = "Paused BGM" }
    row.button("Stop", flex: 1)  { bgm_player.stop; status_text = "Stopped BGM" }
    btn_loop_toggle = row.button("Loop: ON", flex: 1) do
      bgm_player.looping = !bgm_player.looping?
      btn_loop_toggle.label = bgm_player.looping? ? "Loop: ON" : "Loop: OFF"
    end
  end

  w.slider("Tempo Scale", 1.0, 0.5, 2.0, step: 0.05, format: "%.2fx", height: 22) do |v|
    bgm_player.tempo_scale = v
  end
  w.slider("Transpose", 0, -12, 12, step: 1, format: "%+.0f st", height: 22) do |v|
    bgm_player.transpose = v.to_i
  end

  w.divider
  w.label("Track Mute Toggles:", size: 12, color: [130, 210, 190])
  track_defs = [
    [0, "FM0 Lead"], [1, "FM1 Brass"], [2, "FM2 Bass"], [3, "FM3 EP"],
    [8, "PSG0 Arp"], [9, "PSG1 Pulse"], [10, "PSG2 Hat"],
    [14, "PCM0 Kick"], [15, "PCM1 Snare"], [16, "PCM2 WAV"]
  ]
  w.hbox(padding: 0, gap: 5, height: 26) do |row|
    track_defs[0, 4].each do |ch, lbl|
      btn = row.button(lbl, flex: 1) do
        m = !bgm_player.track_muted?(ch)
        bgm_player.set_track_mute(ch, m)
        btn.active = m
      end
      btn_mute_map[ch] = btn
    end
  end
  w.hbox(padding: 0, gap: 5, height: 26) do |row|
    track_defs[4, 3].each do |ch, lbl|
      btn = row.button(lbl, flex: 1) do
        m = !bgm_player.track_muted?(ch)
        bgm_player.set_track_mute(ch, m)
        btn.active = m
      end
      btn_mute_map[ch] = btn
    end
  end
  w.hbox(padding: 0, gap: 5, height: 26) do |row|
    track_defs[7, 3].each do |ch, lbl|
      btn = row.button(lbl, flex: 1) do
        m = !bgm_player.track_muted?(ch)
        bgm_player.set_track_mute(ch, m)
        btn.active = m
      end
      btn_mute_map[ch] = btn
    end
  end

  w.label("BGM Real-Time Output Oscilloscope:", size: 12, color: [175, 190, 210])
  w.custom(height: 115) do |cw|
    sx = cw.screen_left
    sy = cw.screen_top
    sw = cw.screen_width
    sh = cw.screen_height
    Window.draw_rect(sx, sy, sw, sh, radius: 4.0, color: [14, 16, 22], border_color: [70, 78, 95], border_width: 1.0, camera: false)
    mid_y = sy + sh * 0.5
    Window.draw_line(sx, mid_y, sx + sw, mid_y, color: [40, 48, 62], camera: false)

    scope = bgm_player.waveform_scope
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

  w.slider("BGM Vol", Audio.bus_volume(:bgm), 0.0, 1.5, format: "%.2f", height: 22) { |v| Audio.set_bus_volume(:bgm, v) }
  w.slider("SE Vol",  Audio.bus_volume(:se),  0.0, 1.5, format: "%.2f", height: 22) { |v| Audio.set_bus_volume(:se, v) }
end

refresh_voice_ui.call

# ------------------------------------------------------------------
# 5. メインループ (フレームベース: 60fps)
# ------------------------------------------------------------------
Window.loop(1120, 740, "Zenoo::Synth - FM (8ch) + PSG (6ch) + PCM (4ch) Demo") do
  Window.clear([18, 22, 30])

  unless UI.has_keyboard_focus?
    ki = 0
    while ki < key_notes.length
      k = key_notes[ki][0]
      nsym = key_notes[ki][1]
      if Input.key_push?(k)
        held_key = k
        live_player.note_on(live_ch, nsym, velocity: 0.95)
        status_text = "Live Key Down [#{cur_patch.name}] @ #{nsym.to_s.upcase}"
      elsif held_key == k && Input.key_release?(k)
        held_key = nil
        live_player.note_off(live_ch)
        status_text = "Live Key Off [#{cur_patch.name}]"
      end
      ki += 1
    end
  end

  cur_t = bgm_player.time
  len_t = bgm_player.length
  state_str = bgm_player.playing? ? "Playing" : (bgm_player.paused? ? "Paused" : "Stopped")
  lbl_bgm_state.text = "BGM: #{state_str} (#{cur_t.round(2)}s / #{len_t.round(2)}s | Tempo #{bgm_player.tempo_scale.round(2)}x)"
  bar_bgm_prog.value = cur_t

  Window.draw_rect(0, 0, 1120, 56, color: [28, 34, 46])
  Window.draw_text(24, 14, "Zenoo::Synth - 18ch Real-Time Hybrid Synthesizer", size: 22, color: [110, 200, 255])
  Window.draw_text(520, 20, "YM2151 (8ch) + Extended PSG (6ch) + Sync PCM Sampler (4ch)", size: 13, color: [165, 175, 195])

  Window.draw_rect(0, 696, 1120, 44, color: [24, 28, 38])
  Window.draw_text(24, 710, "Status: #{status_text}", size: 14, color: [150, 225, 130])

  stage.update
  stage.draw
end
