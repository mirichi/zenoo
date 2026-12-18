# frozen_string_literal: true

module Zenoo
  module Synth
    # リアルタイム統合シンセサイザ (YM2151 FM 8ch + 拡張 PSG 6ch + 同期 PCM 4ch) プレイヤー
    # BGM シーケンサ再生と、ライブ鍵盤演奏 (note_on / note_off / トラックミュート / テンポ倍率 / 転調) の
    # 双方を低遅延・スレッドセーフに制御する。Zenoo::Audio のバス音量・フェード・pause_all に連動する。
    class Player
      PAN_SYMBOLS = {
        left:   [-1.0, false],
        right:  [1.0, false],
        center: [0.0, false],
        mute:   [0.0, true]
      }.freeze

      def bus; @bus; end
      def bus=(v); @bus = v.to_sym; __update_volume; @bus; end
      def volume; @base_volume; end
      def loop_start; @loop_start_sec; end
      def loop_end; @loop_end_sec; end

      # @api private
      def __native
        @native
      end

      def initialize(sample_rate: 44100, clock: DEFAULT_CLOCK, bus: :bgm, gain: 0.85)
        @sample_rate = sample_rate.to_i
        @clock = clock.to_f
        @native = Native::Synth.new(@sample_rate, @clock)
        @native.gain = gain.to_f

        @bus = bus.to_sym
        @base_volume = 1.0
        @fade_volume = 1.0
        @fade_target = 1.0
        @fade_speed = 0.0
        @fade_stop_on_complete = false
        @paused = false

        @loop_start_sec = nil
        @loop_end_sec = nil
        @patch_id_map = {}
        @registered_patches = []
        @live_patches = Array.new(Synth::TOTAL_CHANNELS)

        __update_volume
      end

      # --------------------------------------------------
      # シーケンスロード
      # --------------------------------------------------

      # MML テキスト（または Hash / Array）をコンパイルしてシーケンサへロードする
      def load_mml(source, patches: nil, default_patch: nil, tempo: 120, gain: nil)
        compiled = MML.compile(source, patches: patches, default_patch: default_patch, tempo: tempo)
        load_events(
          compiled[:events],
          duration: compiled[:duration],
          loop_start: compiled[:loop_start],
          loop_end: compiled[:loop_end],
          gain: gain
        )
        self.looping = true if compiled[:loop_start]
        self
      end

      # イベント配列をシーケンサへロードする
      def load_events(events, duration: nil, loop_start: nil, loop_end: nil, gain: nil)
        stop
        @native.seq_clear
        @native.clear_patches
        @patch_id_map.clear
        @registered_patches.clear

        max_time = 0.0
        i = 0
        while i < events.length
          t = events[i][:time].to_f
          max_time = t if t > max_time
          i += 1
        end

        total_sec = if duration
                      duration.to_f
                    elsif loop_end
                      loop_end.to_f
                    else
                      max_time + 0.5
                    end
        total_sec = 0.05 if total_sec < 0.05

        i = 0
        while i < events.length
          ev = events[i]
          t = ev[:time].to_f
          etype = ev[:type]
          case etype
          when :patch
            ch = validate_channel!(ev[:ch])
            p_obj = resolve_patch_object(ev[:patch])
            validate_patch_for_channel!(ch, p_obj)
            pid = register_patch_once(p_obj)
            vel = ev.key?(:velocity) ? ev[:velocity].to_f : 1.0
            ag = ev.key?(:apply_global) ? !!ev[:apply_global] : false
            @native.seq_add_patch(t, ch, pid, vel, ag)
          when :note_on
            ch = validate_channel!(ev[:ch])
            midi = Synth.note_to_midi(ev[:note])
            vel = ev.key?(:velocity) ? ev[:velocity].to_f : 1.0
            detune = ev.key?(:detune_cents) ? ev[:detune_cents].to_f : 0.0
            mask = ev.key?(:slot_mask) ? ev[:slot_mask].to_i : 0x0F
            @native.seq_add_note_on(t, ch, midi, vel, detune, mask)
          when :note_off
            ch = validate_channel!(ev[:ch])
            @native.seq_add_note_off(t, ch)
          when :pitch
            ch = validate_channel!(ev[:ch])
            midi = Synth.note_to_midi(ev[:note])
            detune = ev.key?(:detune_cents) ? ev[:detune_cents].to_f : 0.0
            @native.seq_add_pitch(t, ch, midi, detune)
          when :pan
            ch = validate_channel!(ev[:ch])
            pan_f, mute_f = normalize_pan(ev[:pan], ev[:mute])
            @native.seq_add_pan(t, ch, pan_f, mute_f)
          when :reg
            @native.seq_add_fm_reg(t, ev[:addr].to_i, ev[:data].to_i)
          else
            raise ArgumentError, "Unknown Synth event type: #{etype.inspect}"
          end
          i += 1
        end

        @native.gain = gain.to_f unless gain.nil?
        has_loop = !loop_start.nil?
        ls = has_loop ? loop_start.to_f : 0.0
        le = (has_loop && loop_end) ? loop_end.to_f : total_sec
        @native.seq_finalize(total_sec, has_loop, ls, le)

        @loop_start_sec = has_loop ? ls : nil
        @loop_end_sec = has_loop ? le : nil
        self
      end

      # --------------------------------------------------
      # 再生・停止・フェード (Zenoo::Sound 互換インターフェース)
      # --------------------------------------------------

      def play
        @paused = false
        @fade_speed = 0.0
        @fade_volume = 1.0
        __update_volume
        @native.play
        Audio.__register_sound(self)
        self
      end

      def stop
        @fade_speed = 0.0
        @paused = false
        @native.stop
        self
      end

      def pause
        @fade_speed = 0.0
        if playing?
          @native.pause
          @paused = true
        end
        self
      end

      def resume
        return self unless @paused
        @paused = false
        __update_volume
        @native.resume
        Audio.__register_sound(self)
        self
      end

      def playing?
        @native.playing?
      end

      def paused?
        @paused
      end

      def fading?
        @fade_speed != 0.0
      end

      def volume=(vol)
        @base_volume = vol.to_f
        __update_volume
        @base_volume
      end

      def fade_in(duration = 1.0, target_volume: nil)
        @base_volume = target_volume.to_f if target_volume
        @fade_target = 1.0
        sec = [duration.to_f, 0.001].max
        @fade_stop_on_complete = false
        if @paused
          @fade_volume = 0.0
          @fade_speed = 1.0 / sec
          __update_volume
          resume
        elsif !playing?
          @fade_volume = 0.0
          @fade_speed = 1.0 / sec
          __update_volume
          @native.play
        else
          diff = 1.0 - @fade_volume
          @fade_speed = diff > 0.0 ? (diff / sec) : 0.0
          __update_volume
        end
        Audio.__register_sound(self)
        self
      end

      def fade_out(duration = 1.0, stop_on_complete: true)
        return self unless playing? || @paused
        if @fade_volume <= 0.0
          @fade_speed = 0.0
          stop_on_complete ? stop : pause
          return self
        end
        @fade_target = 0.0
        sec = [duration.to_f, 0.001].max
        @fade_speed = -(@fade_volume / sec)
        @fade_stop_on_complete = stop_on_complete
        Audio.__register_sound(self)
        self
      end

      # @api private
      def __update_fade(dt)
        return if @fade_speed == 0.0
        @fade_volume += @fade_speed * dt
        if @fade_speed > 0.0 && @fade_volume >= @fade_target
          @fade_volume = @fade_target
          @fade_speed = 0.0
        elsif @fade_speed < 0.0 && @fade_volume <= @fade_target
          @fade_volume = @fade_target
          @fade_speed = 0.0
          if @fade_stop_on_complete
            stop
          else
            pause
          end
        end
        __update_volume
      end

      # @api private
      def __update_volume
        bus_vol = (@bus == :master) ? 1.0 : Audio.bus_volume(@bus)
        @native.volume = @base_volume * bus_vol * @fade_volume
      end

      # --------------------------------------------------
      # 時間・ループ・動的コントロール
      # --------------------------------------------------

      def looping?
        @native.looping?
      end

      def looping=(flag)
        @native.looping = !!flag
      end

      def seek(seconds)
        @native.seek(seconds.to_f)
        self
      end

      def time
        @native.time
      end

      def time=(seconds)
        seek(seconds)
      end

      def length
        @native.duration
      end

      def sample_rate
        @native.sample_rate
      end

      def tempo_scale
        @native.tempo_scale
      end

      def tempo_scale=(scale)
        @native.tempo_scale = scale.to_f
      end

      def transpose
        @native.transpose
      end

      def transpose=(semitones)
        @native.transpose = semitones.to_i
      end

      def set_track_mute(ch, muted)
        c = validate_channel!(ch)
        @native.set_track_mute(c, !!muted)
        self
      end

      def track_muted?(ch)
        c = validate_channel!(ch)
        @native.track_muted?(c)
      end

      def set_track_volume(ch, vol)
        c = validate_channel!(ch)
        @native.set_track_volume(c, vol.to_f)
        self
      end

      def track_volume(ch)
        c = validate_channel!(ch)
        @native.track_volume(c)
      end

      # --------------------------------------------------
      # リアルタイム直接演奏 (ライブ鍵盤・効果音・試奏向け)
      # --------------------------------------------------

      # 指定チャンネルへ音色パッチを設定する (ch 0..7=FM, 8..13=PSG, 14..17=PCM)
      def set_patch(ch, patch, velocity: 1.0, apply_global: false)
        c = validate_channel!(ch)
        p_obj = resolve_patch_object(patch)
        validate_patch_for_channel!(c, p_obj)
        pid = register_patch_once(p_obj)
        @live_patches[c] = p_obj
        @native.set_channel_patch(c, pid, velocity.to_f, apply_global)
        self
      end

      # 指定チャンネルをリアルタイムに発音開始する
      def note_on(ch, note, velocity: 1.0, detune_cents: 0.0, slot_mask: 0x0F)
        c = validate_channel!(ch)
        midi = Synth.note_to_midi(note)
        @native.note_on(c, midi, velocity.to_f, detune_cents.to_f, slot_mask.to_i)
        self
      end

      # 指定チャンネルをキーオフ (リリース開始) する
      def note_off(ch)
        c = validate_channel!(ch)
        @native.note_off(c)
        self
      end

      # 指定チャンネルの音程をリアルタイムに変更する
      def set_pitch(ch, note, detune_cents: 0.0)
        c = validate_channel!(ch)
        midi = Synth.note_to_midi(note)
        @native.set_channel_pitch(c, midi, detune_cents.to_f)
        self
      end

      # 指定チャンネルのパンを設定する (-1.0..1.0 または :left / :right / :center / :mute)
      def set_pan(ch, pan)
        c = validate_channel!(ch)
        pan_f, mute_f = normalize_pan(pan, false)
        @native.set_channel_pan(c, pan_f, mute_f)
        self
      end

      # YM2151 ハードウェアレジスタへ直接書き込む
      def write_fm_reg(addr, data)
        @native.write_fm_reg(addr.to_i, data.to_i)
        self
      end

      # 全チャンネルをキーオフする
      def all_notes_off
        @native.all_notes_off
        self
      end

      # リアルタイム出力波形スコープ（直近 512 サンプルの Float 配列）を返す
      def waveform_scope
        @native.scope_samples
      end

      private

      def validate_channel!(ch)
        c = ch.to_i
        if c < 0 || c >= Synth::TOTAL_CHANNELS
          raise ArgumentError, "Synth channel out of range: #{ch.inspect} (expected 0..#{Synth::TOTAL_CHANNELS - 1})"
        end
        c
      end

      def validate_patch_for_channel!(ch, patch)
        expected = if ch < Synth::FM_CHANNELS
                     :fm
                   elsif ch < Synth::PCM_CH_OFFSET
                     :psg
                   else
                     :pcm
                   end
        if patch.patch_type != expected
          raise ArgumentError, "Channel #{ch} expects #{expected.to_s.upcase} patch, got #{patch.class}"
        end
      end

      def resolve_patch_object(patch)
        if patch.is_a?(FMPatch) || patch.is_a?(PSGPatch) || patch.is_a?(PCMPatch)
          return patch
        end
        Synth.preset(patch)
      end

      def register_patch_once(patch_obj)
        key = patch_obj.object_id
        existing = @patch_id_map[key]
        return existing if existing

        pid = patch_obj.__register_to(@native)
        raise RuntimeError, "Failed to register synth patch" if pid < 0
        @patch_id_map[key] = pid
        @registered_patches << patch_obj
        pid
      end

      def normalize_pan(pan, mute_flag)
        if pan.is_a?(Symbol) || pan.is_a?(String)
          pair = PAN_SYMBOLS[pan.to_sym]
          raise ArgumentError, "Unknown Synth pan: #{pan.inspect}" unless pair
          return [pair[0], pair[1] || !!mute_flag]
        end
        pv = pan.to_f
        pv = -1.0 if pv < -1.0
        pv = 1.0 if pv > 1.0
        [pv, !!mute_flag]
      end
    end
  end
end
