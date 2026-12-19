# frozen_string_literal: true

require_relative '../sound'
require_relative 'sound_effect'
require_relative 'synth/native'
require_relative 'synth/fm_patch'
require_relative 'synth/psg_patch'
require_relative 'synth/pcm_patch'
require_relative 'synth/presets'
require_relative 'synth/mml'
require_relative 'synth/player'

module Zenoo
  # リアルタイム統合シンセサイザモジュール
  # 固定 18 チャンネル構成:
  # - `ch 0..7`  (8ch): YM2151 (OPM) 互換 4オペレータ FM 音源 (`FMPatch`)
  # - `ch 8..13` (6ch): ハードウェア制限なし拡張 PSG 音源 (`PSGPatch`)
  # - `ch 14..17`(4ch): SoundEffect / WAV・OGG 同期 PCM サンプラー (`PCMPatch`)
  #
  # `require 'zenoo/ext/synth'` でロードし、`Zenoo::Synth` またはトップレベル `Synth` として利用する。
  module Synth
    FM_CHANNELS    = 8
    PSG_CHANNELS   = 6
    PCM_CHANNELS   = 4
    TOTAL_CHANNELS = FM_CHANNELS + PSG_CHANNELS + PCM_CHANNELS
    FM_CH_OFFSET   = 0
    PSG_CH_OFFSET  = FM_CHANNELS
    PCM_CH_OFFSET  = FM_CHANNELS + PSG_CHANNELS
    DEFAULT_CLOCK  = 3_579_545.0

    SEMI_TO_KC_NOTE = [0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14].freeze

    NOTE_SEMITONES = {
      "C" => 0, "C#" => 1, "CS" => 1, "DB" => 1,
      "D" => 2, "D#" => 3, "DS" => 3, "EB" => 3,
      "E" => 4, "FB" => 4, "E#" => 5, "ES" => 5,
      "F" => 5, "F#" => 6, "FS" => 6, "GB" => 6,
      "G" => 7, "G#" => 8, "GS" => 8, "AB" => 8,
      "A" => 9, "A#" => 10, "AS" => 10, "BB" => 10,
      "B" => 11, "CB" => 11, "B#" => 12, "BS" => 12
    }.freeze

    class << self
      # プリセット音色（複製）を取得する (FM / PSG 共通)
      def preset(name)
        Presets.get(name)
      end

      # 利用可能な全プリセット名一覧を返す
      def preset_names
        Presets.names
      end

      # FM プリセット名一覧を返す
      def fm_preset_names
        Presets.fm_names
      end

      # PSG プリセット名一覧を返す
      def psg_preset_names
        Presets.psg_names
      end

      # 音名（例: :a4, "C#4", "Eb3"）または数値を MIDI ノート番号（Float）へ変換する
      def note_to_midi(note)
        return note.to_f if note.is_a?(Numeric)

        str = note.to_s.strip.upcase
        m = /\A([A-G](?:#|B|S)?)(-?\d+)\z/.match(str)
        unless m
          raise ArgumentError, "Invalid Synth note specification: #{note.inspect}"
        end

        semi = NOTE_SEMITONES[m[1]]
        unless semi
          raise ArgumentError, "Unknown Synth note name: #{note.inspect}"
        end

        oct = m[2].to_i
        (oct + 1) * 12.0 + semi.to_f
      end

      # MIDI ノート番号を YM2151 の [KC, KF] へ変換する
      # @api private
      def midi_to_kc_kf(midi_note, clock: DEFAULT_CLOCK)
        shifted = midi_note.to_f - 12.0 * Math.log2(clock.to_f / DEFAULT_CLOCK)
        rel = shifted - 13.0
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

      # MML ソースからリアルタイム演奏可能な Synth::Player を即座に生成する
      def mml(
        source,
        patches: nil,
        default_patch: nil,
        tempo: 120,
        volume: 0.85,
        clock: DEFAULT_CLOCK,
        sample_rate: 44100,
        bus: :bgm
      )
        player = Player.new(sample_rate: sample_rate, clock: clock, bus: bus, gain: volume)
        player.load_mml(source, patches: patches, default_patch: default_patch, tempo: tempo, gain: volume)
        player
      end

      # イベント配列からリアルタイム演奏可能な Synth::Player を即座に生成する
      def from_events(
        events,
        duration: nil,
        loop_start: nil,
        loop_end: nil,
        volume: 0.85,
        clock: DEFAULT_CLOCK,
        sample_rate: 44100,
        bus: :bgm
      )
        player = Player.new(sample_rate: sample_rate, clock: clock, bus: bus, gain: volume)
        player.load_events(events, duration: duration, loop_start: loop_start, loop_end: loop_end, gain: volume)
        player.looping = true if loop_start
        player
      end

      # 1音分の Zenoo::Sound を C コアで高速オフライン合成する
      def tone(
        patch,
        note: :a4,
        gate: 0.4,
        release: 0.4,
        velocity: 1.0,
        volume: 0.85,
        clock: DEFAULT_CLOCK,
        sample_rate: 44100,
        bus: :se
      )
        p_obj, ch, gate_sec, rel_sec, events = build_tone_events(patch, note, gate, release, velocity)
        sr = sample_rate.to_i
        total_frames = ((gate_sec + rel_sec) * sr).to_i
        total_frames = 1 if total_frames < 1

        player = Player.new(sample_rate: sr, clock: clock, bus: bus, gain: volume)
        player.load_events(events, duration: gate_sec + rel_sec, gain: volume)
        nsnd = player.__native.render_to_sound(total_frames, volume.to_f)

        sound = Sound.new(nil, native: nsnd)
        sound.bus = bus
        sound.max_polyphony = (bus.to_sym == :se) ? 4 : nil
        sound
      end

      # 1音分のステレオ PCM 配列（[-1.0..1.0]）を C コアで高速合成する
      def tone_pcm(
        patch,
        note: :a4,
        gate: 0.4,
        release: 0.4,
        velocity: 1.0,
        volume: 0.85,
        clock: DEFAULT_CLOCK,
        sample_rate: 44100
      )
        _p_obj, _ch, gate_sec, rel_sec, events = build_tone_events(patch, note, gate, release, velocity)
        sr = sample_rate.to_i
        total_frames = ((gate_sec + rel_sec) * sr).to_i
        total_frames = 1 if total_frames < 1

        player = Player.new(sample_rate: sr, clock: clock, bus: :se, gain: volume)
        player.load_events(events, duration: gate_sec + rel_sec, gain: volume)
        player.__native.render_offline_pcm(total_frames, volume.to_f)
      end

      # イベント配列を C コアで高速オフライン PCM 配列へレンダリングする（WAV 書出し・波形可視化用）
      # 戻り値: [pcm_array, loop_start_frame, loop_end_frame]
      def render_events_pcm(
        events,
        duration: nil,
        loop_start: nil,
        loop_end: nil,
        volume: 0.85,
        clock: DEFAULT_CLOCK,
        sample_rate: 44100
      )
        sr = sample_rate.to_i
        player = Player.new(sample_rate: sr, clock: clock, bus: :bgm, gain: volume)
        player.load_events(events, duration: duration, loop_start: loop_start, loop_end: loop_end, gain: volume)

        total_frames = (player.length * sr).to_i
        total_frames = 1 if total_frames < 1
        pcm = player.__native.render_offline_pcm(total_frames, volume.to_f)
        ls_frame = loop_start ? (loop_start.to_f * sr).to_i : nil
        le_frame = loop_end ? (loop_end.to_f * sr).to_i : nil
        [pcm, ls_frame, le_frame]
      end

      # MML ソースを C コアで高速オフライン PCM 配列へレンダリングする（WAV 書出し・波形可視化用）
      # 戻り値: [pcm_array, loop_start_frame, loop_end_frame]
      def render_mml_pcm(
        source,
        patches: nil,
        default_patch: nil,
        tempo: 120,
        volume: 0.85,
        clock: DEFAULT_CLOCK,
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

      private

      def build_tone_events(patch, note, gate, release, velocity)
        p_obj = if patch.is_a?(FMPatch) || patch.is_a?(PSGPatch) || patch.is_a?(PCMPatch)
                  patch
                else
                  preset(patch)
                end
        ch = if p_obj.patch_type == :fm
               p_obj.noise_enable ? 7 : 0
             elsif p_obj.patch_type == :psg
               PSG_CH_OFFSET
             else
               PCM_CH_OFFSET
             end
        gate_sec = gate.to_f
        gate_sec = 0.01 if gate_sec < 0.01
        rel_sec = release.to_f
        rel_sec = 0.01 if rel_sec < 0.01

        events = [
          { type: :patch, time: 0.0, ch: ch, patch: p_obj, apply_global: true },
          { type: :note_on, time: 0.0, ch: ch, note: note, velocity: velocity.to_f },
          { type: :note_off, time: gate_sec, ch: ch }
        ]
        [p_obj, ch, gate_sec, rel_sec, events]
      end
    end
  end
end

Synth = Zenoo::Synth
