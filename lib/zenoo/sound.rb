# frozen_string_literal: true

module Zenoo
  # オーディオシステム制御モジュール
  module Audio
    ONESHOT_CACHE_LIMIT = 64

    @bus_volumes = {
      master: 1.0,
      bgm: 1.0,
      se: 1.0,
      voice: 1.0
    }
    @active_sounds = []
    @paused_sounds = []
    @audio_time = 0.0
    @audio_frame = 0
    @oneshot_cache = {}
    @oneshot_keys = []

    class << self
      # オーディオ経過時間（秒）を返す
      #
      # - 戻り値: `Float`
      def time
        @audio_time || 0.0
      end

      # オーディオ更新フレーム数を返す
      #
      # - 戻り値: `Integer`
      def frame_count
        @audio_frame || 0
      end

      # マスター音量（`0.0〜`）を取得する
      #
      # - 戻り値: `Float`
      def master_volume
        Native::Audio.master_volume
      end

      # マスター音量（`0.0〜`）を設定する
      #
      # - `vol` (`Float`): マスター音量（`1.0` が等倍）
      def master_volume=(vol)
        Native::Audio.master_volume = vol.to_f
      end

      # オーディオのバッファフレーム数を取得する
      # 初期化後は実際に有効なフレーム数、初期化前は指定済みの希望値（`0` はエンジン既定）を返す。
      #
      # - 戻り値: `Integer`
      def buffer_frames
        Native::Audio.buffer_frames
      end

      # オーディオのバッファフレーム数を設定する
      # `Window.loop` や最初のサウンド生成の前に設定してください。`0` または `nil` でエンジン既定。
      # Wasm シングルスレッド環境での音飛び対策として `4096` 等を指定できます。
      #
      # - `frames` (`Integer`, `nil`): 希望バッファフレーム数（`0` 以上、`nil` で既定）
      def buffer_frames=(frames)
        f = frames.nil? ? 0 : frames.to_i
        raise ArgumentError, "buffer_frames must be >= 0 (got #{frames})" if f < 0
        Native::Audio.buffer_frames = f
      end

      # バス音量取得
      #
      # - `bus` (`Symbol`): バス名（`:master`, `:bgm`, `:se`, `:voice`）
      # - 戻り値: `Float`
      def bus_volume(bus = :master)
        b = bus.to_sym
        return master_volume if b == :master
        @bus_volumes[b] || 1.0
      end

      # バス音量設定
      #
      # - `bus` (`Symbol`): バス名（`:master`, `:bgm`, `:se`, `:voice`）
      # - `vol` (`Float`): 音量倍率（`1.0` が等倍）
      # - 戻り値: `Float`
      def set_bus_volume(bus, vol)
        b = bus.to_sym
        v = vol.to_f
        if b == :master
          self.master_volume = v
          return v
        end
        @bus_volumes[b] = v
        # このバスの実効音量を更新
        i = 0
        len = @active_sounds.length
        while i < len
          s = @active_sounds[i]
          s.__update_volume if s && s.bus == b
          i += 1
        end
        v
      end

      # フレーム毎のオーディオ更新 (フェード制御・タイマー更新)
      #
      # - `dt` (`Float`, `nil`): 経過時間（秒、省略時は `Window.delta_time`）
      # @api private
      def update(dt = nil)
        frame_dt = dt ? dt.to_f : Window.delta_time
        @audio_time = (@audio_time || 0.0) + frame_dt
        @audio_frame = (@audio_frame || 0) + 1
        return if @active_sounds.empty?

        i = 0
        while i < @active_sounds.length
          s = @active_sounds[i]
          if s
            s.__update_fade(frame_dt)
            # フェードも終了し再生も一時停止もしていなければ追跡リストから除外
            if !s.fading? && !s.playing? && !s.paused?
              @active_sounds.delete_at(i)
              next
            end
          end
          i += 1
        end
      end

      def __register_sound(sound)
        @active_sounds << sound unless @active_sounds.include?(sound)
      end

      def __unregister_sound(sound)
        @active_sounds.delete(sound)
        @paused_sounds.delete(sound)
      end

      def __cached_oneshot(path, bus, stream, max_polyphony, min_interval, dedup_frame, polyphony_behavior)
        key = "#{path}:#{bus}:#{stream}"
        sound = @oneshot_cache[key]
        if sound
          @oneshot_keys.delete(key)
          @oneshot_keys << key
        else
          while @oneshot_keys.length >= ONESHOT_CACHE_LIMIT
            evict_idx = nil
            i = 0
            len = @oneshot_keys.length
            while i < len
              cand = @oneshot_cache[@oneshot_keys[i]]
              if cand.nil? || (!cand.playing? && !cand.paused?)
                evict_idx = i
                break
              end
              i += 1
            end
            break unless evict_idx
            evict_key = @oneshot_keys.delete_at(evict_idx)
            @oneshot_cache.delete(evict_key)
          end
          sound = Sound.load(path, bus: bus, stream: stream)
          @oneshot_cache[key] = sound
          @oneshot_keys << key
        end
        sound.max_polyphony = max_polyphony
        sound.min_interval = min_interval
        sound.dedup_frame = dedup_frame
        sound.polyphony_behavior = polyphony_behavior
        sound
      end

      # `Sound.play` のワンショット再生キャッシュを空にする
      def clear_cache
        @oneshot_cache.clear
        @oneshot_keys.clear
      end

      # 再生中の全サウンドを一時停止
      def pause_all
        @paused_sounds.clear
        i = 0
        len = @active_sounds.length
        while i < len
          s = @active_sounds[i]
          if s && s.playing?
            s.pause
            @paused_sounds << s if s.paused?
          end
          i += 1
        end
      end

      # `pause_all` で一時停止したサウンドを再開
      def resume_all
        i = 0
        len = @paused_sounds.length
        while i < len
          s = @paused_sounds[i]
          s.resume if s && s.paused?
          i += 1
        end
        @paused_sounds.clear
      end

      # オーディオサブシステムを初期化する
      # @api private
      def init
        Native::Audio.init
      end

      # オーディオサブシステムを終了しリソースを解放する
      # @api private
      def shutdown
        @oneshot_cache.clear
        @oneshot_keys.clear
        @active_sounds.clear
        @paused_sounds.clear
        Native::Audio.shutdown
      end
    end
  end

  # サウンド再生クラス (WAV, MP3, OGG, PCM動的生成 共通)
  class Sound
    def path; @path; end                                   # 音声ファイルのパス
    def bus; @bus; end                                     # 出力先オーディオバス (`:se`, `:bgm`, `:voice` 等)
    def bus=(v); @bus = v; end                             # 出力先オーディオバスを設定します
    def max_polyphony; @max_polyphony; end                 # 同時発音数上限 (`nil` の場合は 1)
    def max_polyphony=(v); @max_polyphony = v; end         # 同時発音数上限を設定します
    def polyphony_behavior; @polyphony_behavior; end       # 上限到達時の挙動 (`:stop_oldest` または `:drop`)
    def polyphony_behavior=(v); @polyphony_behavior = v; end # 上限到達時の挙動を設定します
    def min_interval; @min_interval; end                   # 最小連続発音間隔（秒）
    def min_interval=(v); @min_interval = v; end           # 最小連続発音間隔（秒）を設定します
    def dedup_frame; @dedup_frame; end                     # 同一フレーム内の重複再生を抑制するかどうか (`Boolean`)
    def dedup_frame=(v); @dedup_frame = v; end             # 同一フレーム内の重複再生を抑制するかどうかを設定します

    # ストリーミング再生モードかどうかを返す
    #
    # - 戻り値: `Boolean`
    def stream?
      @stream
    end

    class << self
      # ファイルからサウンドをロード (stream: true でストリーミング再生)
      #
      # - `path` (`String`): 音声ファイルのパス（WAV / MP3 / OGG 等）
      # - `bus:` (`Symbol`): 出力先オーディオバス（`:se`, `:bgm`, `:voice` 等）
      # - `stream:` (`Boolean`): `true` の場合はストリーミング再生（BGM 向け）
      # - `looping:` (`Boolean`, `nil`): ループ再生を有効にするか
      # - `loop_start:` (`Float`, `nil`): ループ開始位置（秒）
      # - `loop_end:` (`Float`, `nil`): ループ終了位置（秒）
      # - `loop_start_sample:` (`Integer`, `nil`): ループ開始位置（PCM サンプル数）
      # - `loop_end_sample:` (`Integer`, `nil`): ループ終了位置（PCM サンプル数）
      # - `max_polyphony:` (`Integer`, `nil`): 同時発音数上限（省略時は `:se` かつ非ストリーム時 `4`、それ以外は `1`）
      # - `min_interval:` (`Float`): 最小連続発音間隔（秒）
      # - `dedup_frame:` (`Boolean`): 同一フレーム内の重複再生を抑制するか
      # - `polyphony_behavior:` (`Symbol`): 上限到達時の挙動（`:stop_oldest` または `:drop`）
      # - 戻り値: `Zenoo::Sound`
      def load(path, bus: :se, stream: false, looping: nil,
               loop_start: nil, loop_end: nil,
               loop_start_sample: nil, loop_end_sample: nil,
               max_polyphony: nil, min_interval: 0.0, dedup_frame: true,
               polyphony_behavior: :stop_oldest)
        sound = new(path, stream: stream)
        sound.bus = bus
        sound.looping = looping unless looping.nil?

        if loop_start_sample || loop_end_sample
          sound.set_loop_points_samples(loop_start_sample || 0, loop_end_sample || 0)
        elsif loop_start || loop_end
          sound.set_loop_points(loop_start || 0.0, loop_end || 0.0)
        end

        eff_poly = max_polyphony.nil? ? ((bus.to_sym == :se && !stream) ? 4 : nil) : max_polyphony
        sound.max_polyphony = eff_poly
        sound.min_interval = min_interval
        sound.dedup_frame = dedup_frame
        sound.polyphony_behavior = polyphony_behavior
        sound
      end

      # ワンショット再生用の簡易メソッド (重複抑制・同時発音数制御付き)
      #
      # - `path` (`String`): 音声ファイルのパス
      # - `volume:` (`Float`): 音量（`0.0〜`）
      # - `bus:` (`Symbol`): 出力先オーディオバス
      # - `stream:` (`Boolean`): ストリーミング再生を行うか
      # - `max_polyphony:` (`Integer`): 同時発音数上限
      # - `min_interval:` (`Float`): 最小連続発音間隔（秒）
      # - `dedup_frame:` (`Boolean`): 同一フレーム内の重複再生を抑制するか
      # - `polyphony_behavior:` (`Symbol`): 上限到達時の挙動（`:stop_oldest` または `:drop`）
      # - 戻り値: `Zenoo::Sound`
      def play(path, volume: 1.0, bus: :se, stream: false,
               max_polyphony: 3, min_interval: 0.03, dedup_frame: true,
               polyphony_behavior: :stop_oldest)
        sound = Audio.__cached_oneshot(path, bus, stream, max_polyphony, min_interval, dedup_frame, polyphony_behavior)
        sound.__play_oneshot(volume.to_f)
        sound
      end

      # PCMサンプル配列またはバイナリ文字列から Sound インスタンスを生成
      #
      # - `samples` (`Array<Float>`, `String`): `-1.0〜1.0` の Float 配列またはパック済み PCM バイナリ
      # - `channels:` (`Integer`): チャンネル数（`1`: モノラル, `2`: ステレオ）
      # - `sample_rate:` (`Integer`): サンプリングレート（Hz）
      # - `bus:` (`Symbol`): 出力先オーディオバス
      # - `max_polyphony:` (`Integer`, `nil`): 同時発音数上限（省略時は `:se` なら `4`、それ以外は `1`）
      # - 戻り値: `Zenoo::Sound`
      def from_pcm(samples, channels: 1, sample_rate: 44100, bus: :se, max_polyphony: nil)
        packed = samples.is_a?(Array) ? samples.pack('e*') : samples
        native_sound = Native::Sound.load_pcm(packed, channels, sample_rate)

        sound = new(nil, native: native_sound)
        sound.bus = bus
        sound.max_polyphony = max_polyphony.nil? ? (bus.to_sym == :se ? 4 : nil) : max_polyphony
        sound.__set_pcm_data(packed, channels, sample_rate)
        sound
      end
    end

    # サウンドインスタンスを生成する（通常は `Sound.load` や `Sound.from_pcm` を使用）
    #
    # - `path` (`String`, `nil`): 音声ファイルパス
    # - `stream:` (`Boolean`): ファイル読み込み時にストリーミング再生を行うか
    # - `native:` (`Native::Sound`, `nil`): 内部生成済みのネイティブサウンドハンドル
    def initialize(path = nil, stream: false, native: nil)
      if native
        @path = nil
        @stream = false
        @native = native
      elsif path
        @path = path.to_s
        @stream = !!stream
        @native = Native::Sound.load(@path, @stream)
      else
        raise ArgumentError, "Sound requires a file path or native handle"
      end

      @pcm_samples = nil
      @pcm_channels = 1
      @pcm_sample_rate = 44100

      @bus = :se
      @base_volume = @native.volume
      @fade_volume = 1.0
      @fade_target = 1.0
      @fade_speed = 0.0 # 1秒あたりの変化量
      @fade_stop_on_complete = false

      # 同時発音数制御 & 重複抑制
      @max_polyphony = nil
      @polyphony_behavior = :stop_oldest
      @min_interval = 0.0
      @dedup_frame = true
      @last_play_time = -999.0
      @last_play_frame = -1

      @voices = [@native]
      @voice_times = [0.0]
      @voice_frames = [0]
      @voice_volumes = [1.0]
      @paused = false
      @paused_voices = []
      @disposed = false
    end

    # サウンドリソースが破棄済みかどうかを返します。
    #
    # - 戻り値: `Boolean`
    def disposed?
      @disposed
    end

    # ネイティブ音声リソースと全ボイスを即時解放します。
    # 解放後の再生・操作メソッドは無害な no-op になります。
    #
    # - 戻り値: `nil`
    def dispose
      return nil if @disposed
      stop
      Audio.__unregister_sound(self)
      i = 0
      while i < @voices.length
        v = @voices[i]
        v.dispose if v
        i += 1
      end
      @voices.clear
      @paused_voices.clear
      @disposed = true
      nil
    end

    def __set_pcm_data(samples, channels, sample_rate)
      @pcm_samples = samples
      @pcm_channels = channels
      @pcm_sample_rate = sample_rate
    end

    # 再生開始 (同一フレーム重複抑制、最小インターバル、多重発音数制限対応)
    #
    # - 戻り値: `self`
    def play
      return self if @disposed
      __start_voice(check_cooldown: true, reset_fade: true)
    end

    # @api private
    def __play_oneshot(voice_volume)
      __start_voice(check_cooldown: true, reset_fade: true, voice_volume: voice_volume)
    end

    # 一時停止していた再生を途中位置から再開します。
    #
    # - 戻り値: `self`
    def resume
      return self if @disposed || !@paused

      @paused = false
      i = 0
      while i < @paused_voices.length
        v = @paused_voices[i]
        v.play if v
        i += 1
      end
      @paused_voices.clear
      __update_volume
      Audio.__register_sound(self)
      self
    end

    # 停止 (全ボイスの再生を停止し、先頭にリセット)
    #
    # - 戻り値: `self`
    def stop
      return self if @disposed
      @fade_speed = 0.0
      @paused = false
      @paused_voices.clear
      i = 0
      while i < @voices.length
        @voices[i].stop
        i += 1
      end
      self
    end

    # 一時停止 (全ボイスの再生位置を保持して停止)
    #
    # - 戻り値: `self`
    def pause
      return self if @disposed
      @fade_speed = 0.0
      @paused_voices.clear
      i = 0
      while i < @voices.length
        v = @voices[i]
        if v.playing?
          v.pause
          @paused_voices << v
        end
        i += 1
      end
      @paused = !@paused_voices.empty?
      self
    end

    # 一時停止中かどうか
    #
    # - 戻り値: `Boolean`
    def paused?
      @paused
    end

    # フェードイン再生
    #
    # - `duration` (`Float`): フェードイン所要時間（秒）
    # - `target_volume:` (`Float`, `nil`): 目標ベース音量（省略時は現在の `volume`）
    # - 戻り値: `self`
    def fade_in(duration = 1.0, target_volume: nil)
      return self if @disposed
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
        __start_voice(check_cooldown: false, reset_fade: false)
      else
        diff = 1.0 - @fade_volume
        @fade_speed = diff > 0.0 ? (diff / sec) : 0.0
        __update_volume
      end
      Audio.__register_sound(self)
      self
    end

    # フェードアウト
    #
    # - `duration` (`Float`): フェードアウト所要時間（秒）
    # - `stop_on_complete:` (`Boolean`): 完了時に完全停止するか（`false` の場合は一時停止）
    # - 戻り値: `self`
    def fade_out(duration = 1.0, stop_on_complete: true)
      return self if @disposed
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

    def __start_voice(check_cooldown:, reset_fade:, voice_volume: 1.0)
      cur_frame = Audio.frame_count
      cur_time = Audio.time

      if check_cooldown
        # 1. 同一フレーム内の重複抑制
        if @dedup_frame && @last_play_frame == cur_frame
          return self
        end

        # 2. 最小発音間隔チェック (クールダウン)
        if @min_interval > 0.0 && (cur_time - @last_play_time) < @min_interval
          return self
        end
      end

      # 3. 再生ボイスの確保 (ポリフォニー制御)
      idx = __acquire_voice_index(cur_time, cur_frame)
      return self unless idx

      voice = @voices[idx]
      @voice_volumes[idx] = voice_volume.to_f
      @paused = false
      @paused_voices.clear
      @last_play_frame = cur_frame
      @last_play_time = cur_time
      if reset_fade
        @fade_speed = 0.0
        @fade_volume = 1.0
      end

      __update_voice_volume_at(idx)

      # 再生中の場合は先頭へシークしてリトリガー
      voice.seek(0.0) if voice.playing?
      voice.play

      Audio.__register_sound(self)
      self
    end
    private :__start_voice

    # フェード中かどうか
    #
    # - 戻り値: `Boolean`
    def fading?
      @fade_speed != 0.0
    end

    # 内部フェード計算 (Audio.update から呼ばれる)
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

    # 実効音量の再計算と全ボイスへの反映
    def __update_volume
      bus_vol = (@bus == :master) ? 1.0 : Audio.bus_volume(@bus)
      base_eff = @base_volume * bus_vol * @fade_volume
      i = 0
      while i < @voices.length
        @voices[i].volume = base_eff * (@voice_volumes[i] || 1.0)
        i += 1
      end
    end

    def __update_voice_volume_at(idx)
      bus_vol = (@bus == :master) ? 1.0 : Audio.bus_volume(@bus)
      v_vol = @voice_volumes[idx] || 1.0
      @voices[idx].volume = @base_volume * v_vol * bus_vol * @fade_volume
    end

    # 再生中かどうか (いずれかのボイスが再生中であれば true)
    #
    # - 戻り値: `Boolean`
    def playing?
      i = 0
      while i < @voices.length
        return true if @voices[i].playing?
        i += 1
      end
      false
    end

    # ユーザー設定音量 (0.0 .. 1.0 またはそれ以上)
    #
    # - 戻り値: `Float`
    def volume
      @base_volume
    end

    # ユーザー設定音量を設定する
    #
    # - `vol` (`Float`): 音量倍率（`1.0` が基準）
    def volume=(vol)
      @base_volume = vol.to_f
      __update_volume
    end

    # ループ再生フラグ
    #
    # - 戻り値: `Boolean`
    def looping?
      @native.looping?
    end

    # ループ再生の有効/無効を設定する
    #
    # - `loop_flag` (`Boolean`): ループする場合 `true`
    def looping=(loop_flag)
      flag = !!loop_flag
      i = 0
      while i < @voices.length
        @voices[i].looping = flag
        i += 1
      end
      flag
    end

    # ピッチ / 再生速度
    #
    # - 戻り値: `Float`
    def pitch
      @native.pitch
    end

    # ピッチ / 再生速度を設定する
    #
    # - `p` (`Float`): ピッチ倍率（`1.0` が原音）
    def pitch=(p)
      val = p.to_f
      i = 0
      while i < @voices.length
        @voices[i].pitch = val
        i += 1
      end
      val
    end

    # パン (-1.0: 左, 0.0: 中央, 1.0: 右)
    #
    # - 戻り値: `Float`
    def pan
      @native.pan
    end

    # ステレオ定位パンを設定する
    #
    # - `p` (`Float`): `-1.0`（左）〜 `0.0`（中央）〜 `1.0`（右）
    def pan=(p)
      val = p.to_f
      i = 0
      while i < @voices.length
        @voices[i].pan = val
        i += 1
      end
      val
    end

    # シーク (秒数)
    #
    # - `seconds` (`Float`): 移動先の再生位置（秒）
    # - 戻り値: `self`
    def seek(seconds)
      sec = seconds.to_f
      i = 0
      while i < @voices.length
        @voices[i].seek(sec)
        i += 1
      end
      self
    end

    # 現在の再生位置 (秒数)
    #
    # - 戻り値: `Float`
    def time
      @native.cursor
    end

    # 現在の再生位置（秒数）を指定位置へシークする
    #
    # - `seconds` (`Float`): 移動先の再生位置（秒）
    def time=(seconds)
      seek(seconds)
    end

    # サウンドの全長 (秒数)
    #
    # - 戻り値: `Float`
    def length
      @native.length
    end

    # サンプリングレート (Hz)
    #
    # - 戻り値: `Integer`
    def sample_rate
      @native.sample_rate
    end

    # サウンドの全長 (PCMサンプル数)
    #
    # - 戻り値: `Integer`
    def length_samples
      @native.length_samples
    end

    # ==========================================
    # ループポイント制御 (イントロ付きループ等)
    # ==========================================
    # ループ区間を秒単位で設定する（イントロ付き BGM 等）
    #
    # - `start` (`Float`): ループ開始位置（秒）
    # - `end_point` (`Float`): ループ終了位置（秒、`0.0` で終端）
    # - 戻り値: `self`
    def set_loop_points(start = 0.0, end_point = 0.0)
      s_sec = start.to_f
      e_sec = end_point.to_f
      i = 0
      while i < @voices.length
        @voices[i].set_loop_points(s_sec, e_sec)
        i += 1
      end
      self
    end

    # ループ区間を PCM サンプル単位で設定する
    #
    # - `start_sample` (`Integer`): ループ開始位置（サンプル数）
    # - `end_sample` (`Integer`): ループ終了位置（サンプル数、`0` で終端）
    # - 戻り値: `self`
    def set_loop_points_samples(start_sample = 0, end_sample = 0)
      s_frame = start_sample.to_i
      e_frame = end_sample.to_i
      i = 0
      while i < @voices.length
        @voices[i].set_loop_points_samples(s_frame, e_frame)
        i += 1
      end
      self
    end

    # ループ開始位置（秒）を返す
    #
    # - 戻り値: `Float`
    def loop_start
      @native.loop_start
    end

    # ループ開始位置（秒）を設定する
    #
    # - `sec` (`Float`): ループ開始位置（秒）
    def loop_start=(sec)
      s_sec = sec.to_f
      i = 0
      while i < @voices.length
        @voices[i].loop_start = s_sec
        i += 1
      end
      s_sec
    end

    # ループ終了位置（秒）を返す
    #
    # - 戻り値: `Float`
    def loop_end
      @native.loop_end
    end

    # ループ終了位置（秒）を設定する
    #
    # - `sec` (`Float`): ループ終了位置（秒）
    def loop_end=(sec)
      e_sec = sec.to_f
      i = 0
      while i < @voices.length
        @voices[i].loop_end = e_sec
        i += 1
      end
      e_sec
    end

    # ループ開始位置（PCM サンプル数）を返す
    #
    # - 戻り値: `Integer`
    def loop_start_sample
      @native.loop_start_sample
    end

    # ループ開始位置（PCM サンプル数）を設定する
    #
    # - `sample` (`Integer`): サンプル位置
    def loop_start_sample=(sample)
      val = sample.to_i
      i = 0
      while i < @voices.length
        @voices[i].loop_start_sample = val
        i += 1
      end
      val
    end

    # ループ終了位置（PCM サンプル数）を返す
    #
    # - 戻り値: `Integer`
    def loop_end_sample
      @native.loop_end_sample
    end

    # ループ終了位置（PCM サンプル数）を設定する
    #
    # - `sample` (`Integer`): サンプル位置
    def loop_end_sample=(sample)
      val = sample.to_i
      i = 0
      while i < @voices.length
        @voices[i].loop_end_sample = val
        i += 1
      end
      val
    end

    # ループポイントが設定されているかを返す
    #
    # - 戻り値: `Boolean`
    def has_loop_points?
      @native.has_loop_points?
    end

    # 設定済みのループポイントをクリアする
    #
    # - 戻り値: `self`
    def clear_loop_points
      i = 0
      while i < @voices.length
        @voices[i].clear_loop_points
        i += 1
      end
      self
    end

    private

    # 同時発音数制御のためのボイスインデックス選択 / 拡張
    def __acquire_voice_index(cur_time, cur_frame)
      max_p = @max_polyphony
      if max_p.nil? || max_p <= 1
        @voice_times[0] = cur_time
        @voice_frames[0] = cur_frame
        return 0
      end

      # 停止中のボイスを探す
      i = 0
      while i < @voices.length
        unless @voices[i].playing?
          @voice_times[i] = cur_time
          @voice_frames[i] = cur_frame
          return i
        end
        i += 1
      end

      # 空きボイスがなく、上限未満なら新規作成
      if @voices.length < max_p
        new_v = __create_new_voice
        if new_v
          @voices << new_v
          @voice_times << cur_time
          @voice_frames << cur_frame
          @voice_volumes << 1.0
          return @voices.length - 1
        end
      end

      # 上限到達時の振る舞い
      if @polyphony_behavior == :drop
        nil
      else
        # :stop_oldest - 最も古いボイスを停止して再利用
        oldest_idx = 0
        min_t = @voice_times[0] || 0.0
        j = 1
        while j < @voice_times.length
          if (@voice_times[j] || 0.0) < min_t
            min_t = @voice_times[j]
            oldest_idx = j
          end
          j += 1
        end

        @voices[oldest_idx].stop
        @voice_times[oldest_idx] = cur_time
        @voice_frames[oldest_idx] = cur_frame
        oldest_idx
      end
    end

    # ボイスプール用の同一サウンドインスタンス複製
    def __create_new_voice
      nv = if @path
             (@stream ? nil : @native.clone_voice) || Native::Sound.load(@path, @stream)
           elsif @pcm_samples
             if @pcm_samples.is_a?(Array)
               Native::Sound.load_pcm(@pcm_samples.pack('e*'), @pcm_channels, @pcm_sample_rate)
             else
               Native::Sound.load_pcm(@pcm_samples, @pcm_channels, @pcm_sample_rate)
             end
           else
             nil
           end
      return nil unless nv

      # 基本パラメータの同期
      bus_vol = (@bus == :master) ? 1.0 : Audio.bus_volume(@bus)
      nv.volume = @base_volume * bus_vol * @fade_volume
      nv.pitch = @native.pitch
      nv.pan = @native.pan
      nv.looping = @native.looping?
      if @native.has_loop_points?
        nv.set_loop_points_samples(@native.loop_start_sample, @native.loop_end_sample)
      end
      nv
    end
  end
end
