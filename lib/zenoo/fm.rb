# frozen_string_literal: true

require_relative 'sound'
require_relative 'fm/patch'
require_relative 'fm/chip'
require_relative 'fm/presets'
require_relative 'fm/mml'

module Zenoo
  # YM2151 (OPM) 互換 FM 音源拡張モジュール
  # `require 'zenoo/fm'` でロードし、`Zenoo::FM` またはトップレベル `FM` として利用する。
  module FM
    NOTE_SEMITONES = {
      "C" => 0, "C#" => 1, "CS" => 1, "DB" => 1,
      "D" => 2, "D#" => 3, "DS" => 3, "EB" => 3,
      "E" => 4, "FB" => 4, "E#" => 5, "ES" => 5,
      "F" => 5, "F#" => 6, "FS" => 6, "GB" => 6,
      "G" => 7, "G#" => 8, "GS" => 8, "AB" => 8,
      "A" => 9, "A#" => 10, "AS" => 10, "BB" => 10,
      "B" => 11, "CB" => 11, "B#" => 12, "BS" => 12
    }.freeze

    PAN_VALUES = {
      mute:   0x00,
      left:   0x40,
      right:  0x80,
      center: 0xC0
    }.freeze

    class << self
      # プリセット音色（複製）を取得する
      def preset(name)
        Presets.get(name)
      end

      # 利用可能なプリセット名一覧を返す
      def preset_names
        Presets.names
      end

      # 音名（例: :a4, "C#4", "Eb3"）または数値を MIDI ノート番号（Float）へ変換する
      def note_to_midi(note)
        return note.to_f if note.is_a?(Numeric)

        str = note.to_s.strip.upcase
        m = /\A([A-G](?:#|B|S)?)(-?\d+)\z/.match(str)
        unless m
          raise ArgumentError, "Invalid FM note specification: #{note.inspect}"
        end

        semi = NOTE_SEMITONES[m[1]]
        unless semi
          raise ArgumentError, "Unknown FM note name: #{note.inspect}"
        end

        oct = m[2].to_i
        (oct + 1) * 12.0 + semi.to_f
      end

      # MIDI ノート番号を YM2151 の [KC, KF] へ変換する
      # @api private
      def midi_to_kc_kf(midi_note, clock: Chip::DEFAULT_CLOCK)
        Chip.midi_to_kc_kf(midi_note, clock: clock)
      end

      # 1音分のステレオ PCM サンプル配列（[-1.0..1.0]）を生成する
      def tone_pcm(
        patch,
        note: :a4,
        gate: 0.4,
        release: 0.4,
        velocity: 1.0,
        volume: 0.8,
        clock: Chip::DEFAULT_CLOCK,
        sample_rate: 44100
      )
        p = patch.is_a?(Patch) ? patch : preset(patch)
        sr = sample_rate.to_i
        ch = p.noise_enable ? 7 : 0
        gate_sec = gate.to_f
        gate_sec = 0.01 if gate_sec < 0.01
        rel_sec = release.to_f
        rel_sec = 0.01 if rel_sec < 0.01

        gate_frames = (gate_sec * sr).to_i
        rel_frames  = (rel_sec * sr).to_i

        chip = Chip.new(sample_rate: sr, clock: clock)
        p.apply_to(chip, ch, velocity: velocity, apply_global: true)
        chip.set_note(ch, note)
        chip.key_on(ch)

        gain = 0.25 * volume.to_f
        buf = chip.render_interleaved(gate_frames, nil, gain: gain)
        chip.key_off(ch)
        chip.render_interleaved(rel_frames, buf, gain: gain)
        buf
      end

      # 1音分の Zenoo::Sound を生成する
      def tone(
        patch,
        note: :a4,
        gate: 0.4,
        release: 0.4,
        velocity: 1.0,
        volume: 0.8,
        clock: Chip::DEFAULT_CLOCK,
        sample_rate: 44100,
        bus: :se
      )
        sr = sample_rate.to_i
        pcm = tone_pcm(
          patch,
          note: note,
          gate: gate,
          release: release,
          velocity: velocity,
          volume: volume,
          clock: clock,
          sample_rate: sr
        )
        Sound.from_pcm(pcm, channels: 2, sample_rate: sr, bus: bus)
      end

      # イベント配列からステレオ PCM 配列とループフレーム位置を生成する
      # 戻り値: [pcm_array, loop_start_frame, loop_end_frame]
      def render_events_pcm(
        events,
        duration: nil,
        loop_start: nil,
        loop_end: nil,
        volume: 0.8,
        clock: Chip::DEFAULT_CLOCK,
        sample_rate: 44100
      )
        sr = sample_rate.to_i
        indexed = Array.new(events.length)
        max_time = 0.0
        i = 0
        while i < events.length
          ev = events[i]
          t = ev[:time].to_f
          max_time = t if t > max_time
          indexed[i] = [t, i, ev]
          i += 1
        end

        sorted = indexed.sort do |a, b|
          cmp = a[0] <=> b[0]
          cmp != 0 ? cmp : (a[1] <=> b[1])
        end

        total_sec = if duration
                      duration.to_f
                    elsif loop_end
                      loop_end.to_f
                    else
                      max_time + 0.5
                    end
        total_sec = 0.05 if total_sec < 0.05
        total_frames = (total_sec * sr).to_i

        loop_start_frame = loop_start ? (loop_start.to_f * sr).to_i : nil
        loop_end_frame   = loop_end ? (loop_end.to_f * sr).to_i : nil

        chip = Chip.new(sample_rate: sr, clock: clock)
        ch_alg_fb  = Array.new(8, 0)
        ch_patches = Array.new(8)
        gain = 0.22 * volume.to_f
        buf = []

        cur_frame = 0
        si = 0
        while si < sorted.length
          ev_time = sorted[si][0]
          ev = sorted[si][2]
          target_frame = (ev_time * sr).to_i
          target_frame = 0 if target_frame < 0
          break if target_frame > total_frames

          if target_frame > cur_frame
            chip.render_interleaved(target_frame - cur_frame, buf, gain: gain)
            cur_frame = target_frame
          end

          apply_event(chip, ev, ch_alg_fb, ch_patches)
          si += 1
        end

        if total_frames > cur_frame
          chip.render_interleaved(total_frames - cur_frame, buf, gain: gain)
        end

        [buf, loop_start_frame, loop_end_frame]
      end

      # イベント配列から 1本のループ対応 Zenoo::Sound を生成する
      def render_events(
        events,
        duration: nil,
        loop_start: nil,
        loop_end: nil,
        volume: 0.8,
        clock: Chip::DEFAULT_CLOCK,
        sample_rate: 44100,
        bus: :bgm
      )
        sr = sample_rate.to_i
        pcm, ls_frame, le_frame = render_events_pcm(
          events,
          duration: duration,
          loop_start: loop_start,
          loop_end: loop_end,
          volume: volume,
          clock: clock,
          sample_rate: sr
        )
        sound = Sound.from_pcm(pcm, channels: 2, sample_rate: sr, bus: bus)
        if ls_frame
          sound.set_loop_points_pcm(ls_frame, le_frame || 0)
        end
        sound
      end

      # MML ソースをコンパイルしてステレオ PCM 配列とループフレーム位置を生成する
      # 戻り値: [pcm_array, loop_start_frame, loop_end_frame]
      def mml_pcm(
        source,
        patches: nil,
        default_patch: nil,
        tempo: 120,
        volume: 0.8,
        clock: Chip::DEFAULT_CLOCK,
        sample_rate: 44100
      )
        compiled = MML.compile(
          source,
          patches: patches,
          default_patch: default_patch,
          tempo: tempo
        )
        render_events_pcm(
          compiled[:events],
          duration: compiled[:duration],
          loop_start: compiled[:loop_start],
          loop_end: compiled[:loop_end],
          volume: volume,
          clock: clock,
          sample_rate: sample_rate
        )
      end

      # MML ソースから 1本のループ対応 Zenoo::Sound を生成する
      def mml(
        source,
        patches: nil,
        default_patch: nil,
        tempo: 120,
        volume: 0.8,
        clock: Chip::DEFAULT_CLOCK,
        sample_rate: 44100,
        bus: :bgm
      )
        compiled = MML.compile(
          source,
          patches: patches,
          default_patch: default_patch,
          tempo: tempo
        )
        sound = render_events(
          compiled[:events],
          duration: compiled[:duration],
          loop_start: compiled[:loop_start],
          loop_end: compiled[:loop_end],
          volume: volume,
          clock: clock,
          sample_rate: sample_rate,
          bus: bus
        )
        sound.looping = true if compiled[:loop_start]
        sound
      end

      private

      def apply_event(chip, ev, ch_alg_fb, ch_patches)
        etype = ev[:type]
        case etype
        when :patch
          ch = ev[:ch].to_i & 7
          p = ev[:patch].is_a?(Patch) ? ev[:patch] : preset(ev[:patch])
          vel = ev.key?(:velocity) ? ev[:velocity] : 1.0
          ag  = ev.key?(:apply_global) ? !!ev[:apply_global] : false
          p.apply_to(chip, ch, velocity: vel, apply_global: ag)
          ch_alg_fb[ch]  = ((p.fb & 7) << 3) | (p.alg & 7)
          ch_patches[ch] = p
        when :note_on
          ch = ev[:ch].to_i & 7
          if ev.key?(:velocity) && ch_patches[ch]
            ch_patches[ch].apply_velocity(chip, ch, ev[:velocity])
          end
          detune = ev.key?(:detune_cents) ? ev[:detune_cents] : 0.0
          chip.set_note(ch, ev[:note], detune_cents: detune)
          mask = ev.key?(:slot_mask) ? ev[:slot_mask] : 0x0F
          chip.key_on(ch, mask)
        when :note_off
          ch = ev[:ch].to_i & 7
          chip.key_off(ch)
        when :pitch
          ch = ev[:ch].to_i & 7
          detune = ev.key?(:detune_cents) ? ev[:detune_cents] : 0.0
          chip.set_note(ch, ev[:note], detune_cents: detune)
        when :pan
          ch = ev[:ch].to_i & 7
          pan_sym = ev[:pan].to_sym
          rl = PAN_VALUES[pan_sym]
          unless rl
            raise ArgumentError, "Unknown FM pan: #{ev[:pan].inspect}"
          end
          chip.write(0x20 + ch, rl | ch_alg_fb[ch])
        when :reg
          chip.write(ev[:addr], ev[:data])
        else
          raise ArgumentError, "Unknown FM event type: #{etype.inspect}"
        end
      end
    end
  end
end

FM = Zenoo::FM
