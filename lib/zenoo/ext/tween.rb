# frozen_string_literal: true

require_relative 'easing'

module Zenoo
  # ====================================================================
  # Zenoo::Tween - 直感的・軽量なメソッドチェーン対応アニメーションシステム
  # ====================================================================
  # 主な特徴:
  # 1. Sprite 等に組み込まれた sprite.tween または Tween.new(target) で生成し、
  #    チェーン (.to, .delay, .call, .loop, .yoyo) で直列実行
  # 2. 複数プロパティ（x, y, angle, alpha 等）の同時トゥイーンに対応
  # 3. Spinel AOT コンパイルに最適化 (動的 send を完全排除し静的ディスパッチ)
  # 4. register_property によるカスタムプロパティ（Getter/Setter Proc）の柔軟な拡張
  # 5. .call { ... } による時間軸イベント（画像切替・SE再生・パーティクル等）の挿入
  # 6. オブジェクト指定一括停止 (sprite.kill_tweens) や即時完了 (tween.finish)
  # ====================================================================
  class Tween
    # `Tween#parallel` 内で複数ステップを並列登録するための軽量ビルダー
    class ParallelBuilder
      def tweens; @tweens; end # 生成されたサブ `Tween` 配列

      def initialize(target)
        @target = target
        @tweens = []
      end

      def to(duration, ease: :linear, delay: 0.0, from: nil, steps: nil, round: nil, **props)
        t = Tween.new(@target)
        t.to(duration, ease: ease, delay: delay, from: from, steps: steps, round: round, **props)
        @tweens << t
        t
      end

      def delay(duration)
        t = Tween.new(@target)
        t.delay(duration)
        @tweens << t
        t
      end

      def value(duration, from:, to:, ease: :linear, delay: 0.0, steps: nil, round: nil, &block)
        t = Tween.new(@target)
        t.value(duration, from: from, to: to, ease: ease, delay: delay, steps: steps, round: round, &block)
        @tweens << t
        t
      end

      def call(&block)
        t = Tween.new(@target)
        t.call(&block)
        @tweens << t
        t
      end
    end

    # ------------------------------------------------------------------
    # クラスメソッド (カスタムプロパティ・アクセスヘルパー)
    # ------------------------------------------------------------------
    @custom_accessors = {} # { prop_sym => [getter_proc, setter_proc] }

    class << self
      def custom_accessors; @custom_accessors; end # @api private 登録済みカスタムプロパティの `[getter, setter]` マップ

      # カスタムプロパティ用の Getter / Setter を Proc で登録
      #
      # - `name` (`Symbol`, `String`): プロパティ名
      # - `getter:` (`Proc`, `nil`): `->(target) { target.foo }`
      # - `setter:` (`Proc`, `nil`): `->(target, val) { target.foo = val }`
      def register_property(name, getter: nil, setter: nil)
        @custom_accessors[name.to_sym] = [getter, setter]
      end

      # ----------------------------------------------------------------
      # プロパティ アクセス用ヘルパー (Spinel AOT 最適化)
      # send を完全排除し、主要プロパティへの直接アクセスとカスタム Proc 呼び出し
      # ----------------------------------------------------------------
      # @api private
      def _get_prop(target, prop)
        return 0.0 unless target
        case prop
        when :x then target.x
        when :y then target.y
        when :z then target.z
        when :angle then target.angle
        when :scale then target.scale
        when :scale_x then target.scale_x
        when :scale_y then target.scale_y
        when :alpha then target.alpha
        when :color then target.color
        else
          acc = @custom_accessors[prop]
          raise ArgumentError, "Unknown tween property: #{prop.inspect}" unless acc
          acc[0] ? acc[0].call(target) : 0.0
        end
      end

      # @api private
      def _set_prop(target, prop, val)
        return unless target
        case prop
        when :x then target.x = val
        when :y then target.y = val
        when :z then target.z = val
        when :angle then target.angle = val
        when :scale then target.scale = val
        when :scale_x then target.scale_x = val
        when :scale_y then target.scale_y = val
        when :alpha then target.alpha = val
        when :color then target.color = val
        else
          acc = @custom_accessors[prop]
          raise ArgumentError, "Unknown tween property: #{prop.inspect}" unless acc
          acc[1]&.call(target, val)
        end
      end
    end

    # ------------------------------------------------------------------
    # インスタンス実装
    # ------------------------------------------------------------------
    def target; @target; end # プロパティを補間する対象オブジェクト

    # Tween インスタンスを初期化します（通常は `sprite.tween` または `Tween.new(target)` から生成します）。
    #
    # - `target` (`Object`, `nil`): プロパティを操作する対象オブジェクト
    def initialize(target = nil)
      @target = target
      @steps = []
      @step_index = 0
      @step_elapsed = 0.0
      @step_initialized = false
      @paused = false
      @completed = false
      @loop_mode = nil       # nil, :infinite, または Integer (残り回数)
      @initial_loop = nil
      @yoyo = false
      @yoyo_reverse = false
      @on_complete = nil
    end

    # チェーンの次のステップとしてプロパティ変更を追加 (インスタンスメソッドには target を渡さない)
    # 例: tween.to(60, x: 400, y: 300, ease: :quad_out)
    #
    # - `duration` (`Numeric`): 補間にかけるフレーム数
    # - `ease:` (`Symbol`, `Array`): イージング種別（デフォルト: `:linear`）
    # - `delay:` (`Numeric`): このステップの前に挿入する待機フレーム数（デフォルト: 0.0）
    # - `from:` (`Hash`, `nil`): 開始値を明示指定するハッシュ
    # - `steps:` (`Integer`, `nil`): `:step` イージング時の分割数
    # - `round:` (`Boolean`, `nil`): 補間結果を整数に丸めるかどうか
    # - `**props`: 目標値となるプロパティ名と値のペア
    # - 戻り値: `Tween` (`self`)
    def to(duration, ease: :linear, delay: 0.0, from: nil, steps: nil, round: nil, **props)
      self.delay(delay) if delay && delay > 0

      @steps << {
        type: :property,
        duration: [duration.to_f, 0.0].max,
        ease: ease,
        from: from,
        steps: steps,
        round: round,
        props: props
      }
      self
    end

    # チェーンの次のステップとして待機時間を追加
    #
    # - `duration` (`Numeric`): 待機フレーム数
    # - 戻り値: `Tween` (`self`)
    def delay(duration)
      @steps << {
        type: :delay,
        duration: [duration.to_f, 0.0].max
      }
      self
    end

    # チェーンの次のステップとしてブロック実行を追加
    #
    # - `&block`: ステップ到達時に実行されるブロック（引数を取る場合は `self` が渡されます）
    # - 戻り値: `Tween` (`self`)
    def call(&block)
      @steps << {
        type: :call,
        block: block
      }
      self
    end

    # 数値補間ステップを追加 (カスタム値更新用)
    #
    # - `duration` (`Numeric`): 補間フレーム数
    # - `from:` (`Numeric`): 開始数値
    # - `to:` (`Numeric`): 終了数値
    # - `ease:` (`Symbol`, `Array`): イージング種別（デフォルト: `:linear`）
    # - `delay:` (`Numeric`): このステップの前に挿入する待機フレーム数（デフォルト: 0.0）
    # - `steps:` (`Integer`, `nil`): `:step` イージング時の分割数
    # - `round:` (`Boolean`, `nil`): 整数丸め有無
    # - `&block`: 補間値 `|val|` を受け取るブロック
    # - 戻り値: `Tween` (`self`)
    def value(duration, from:, to:, ease: :linear, delay: 0.0, steps: nil, round: nil, &block)
      self.delay(delay) if delay && delay > 0
      @steps << {
        type: :value,
        from: from,
        to: to,
        duration: [duration.to_f, 0.0].max,
        ease: ease,
        steps: steps,
        round: round,
        block: block
      }
      self
    end

    # 複数ステップを同時に並列実行するステップを追加
    #
    # - `&block`: 並列ビルダー `|p|`（`p.to`, `p.value`, `p.delay`, `p.call` を記述）
    # - 戻り値: `Tween` (`self`)
    def parallel(&block)
      return self unless block
      builder = ParallelBuilder.new(@target)
      yield builder
      sub_tweens = builder.tweens
      @steps << { type: :parallel, tweens: sub_tweens } unless sub_tweens.empty?
      self
    end

    # 繰り返し回数を指定 (count = true または :infinite で無限ループ)
    #
    # - `count` (`Integer`, `Boolean`, `Symbol`): 繰り返し回数（`true` または `:infinite` で無限ループ）
    # - 戻り値: `Tween` (`self`)
    def repeat(count = true)
      @loop_mode = (count == true || count == :infinite) ? :infinite : count.to_i
      @initial_loop = @loop_mode
      self
    end

    # 順再生と逆再生を交互に行う
    #
    # - `count` (`Integer`, `Boolean`, `Symbol`): 往復回数（`true` または `:infinite` で無限往復、`0` で往復なし、デフォルト: `true`）
    # - 戻り値: `Tween` (`self`)
    def yoyo(count = true)
      if count.is_a?(Integer) && count <= 0
        @yoyo = false
        @loop_mode = 1
        @initial_loop = 1
      else
        @yoyo = true
        repeat(count)
      end
      self
    end

    # 全工程完了時のコールバック
    #
    # - `&block`: 完了時に呼び出されるブロック（`self` を引数に渡します）
    # - 戻り値: `Tween` (`self`)
    def on_complete(&block)
      @on_complete = block
      self
    end

    # 制御メソッド
    #
    # この Tween を直ちに停止・完了状態にします。
    #
    # - 戻り値: `Tween` (`self`)
    def stop
      @completed = true
      self
    end

    # この Tween の進行を一時停止します。
    #
    # - 戻り値: `Tween` (`self`)
    def pause
      @paused = true
      self
    end

    # 一時停止していた Tween の進行を再開します。
    #
    # - 戻り値: `Tween` (`self`)
    def resume
      @paused = false
      self
    end

    # 全ステップを瞬時に最終状態にして完了
    #
    # - 戻り値: `Tween` (`self`), `nil`
    def finish
      return if @completed

      if @yoyo
        # yoyo は往路→復路で終了するため、逆順で開始状態へ戻す（未開始の場合は何もしない）
        i = @steps.size - 1
        while i >= 0
          step = @steps[i]
          case step[:type]
          when :property
            if (init_props = step[:initial_props])
              init_props.each do |prop, range|
                val = step[:round] ? range[0].round : range[0]
                Tween._set_prop(@target, prop, val)
              end
            end
            if (ic = step[:initial_color])
              c0 = ic[0]
              Tween._set_prop(@target, :color, [
                c0[0].round.clamp(0, 255),
                c0[1].round.clamp(0, 255),
                c0[2].round.clamp(0, 255),
                c0[3].round.clamp(0, 255)
              ])
            end
          when :value
            if step.key?(:initial_from)
              val = step[:initial_from]
              val = val.round if val && (step[:round] == true || (step[:round].nil? && step[:is_integer]))
              step[:block]&.call(val)
            end
          when :call
            call_step_block(step[:block])
          when :parallel
            sub_tweens = step[:tweens]
            si = sub_tweens.length - 1
            while si >= 0
              sub_tweens[si].finish
              si -= 1
            end
          end
          i -= 1
        end
      else
        @steps.each do |step|
          case step[:type]
          when :property
            props = step[:props]
            props.each do |prop, to_val|
              if prop == :color
                nc = Backend.normalize_color(to_val)
                Tween._set_prop(@target, :color, [
                  (nc[0] * 255.0).round.clamp(0, 255),
                  (nc[1] * 255.0).round.clamp(0, 255),
                  (nc[2] * 255.0).round.clamp(0, 255),
                  (nc[3] * 255.0).round.clamp(0, 255)
                ])
              else
                val = step[:round] ? to_val.round : to_val
                Tween._set_prop(@target, prop, val)
              end
            end
          when :value
            val = step[:to]
            val = val.round if val && (step[:round] == true || (step[:round].nil? && val.is_a?(Integer)))
            step[:block]&.call(val)
          when :call
            call_step_block(step[:block])
          when :parallel
            sub_tweens = step[:tweens]
            si = 0
            while si < sub_tweens.length
              sub_tweens[si].finish
              si += 1
            end
          end
        end
      end

      @completed = true
      @on_complete&.call(self)
      self
    end

    # Tween がすべてのステップを完了（または停止）したかどうかを返します。
    #
    # - 戻り値: `Boolean`
    def completed?
      @completed
    end

    # Tween が現在実行中（未完了かつ非ポーズ中）かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def active?
      !@completed && !@paused
    end

    # Tween が現在一時停止中かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def paused?
      @paused
    end

    # ------------------------------------------------------------------
    # 更新ループ (update)
    # ------------------------------------------------------------------
    # Tween の進行を `frames` 分だけ進めます（`sprite.tween` では `Sprite#update` から自動で呼ばれます）。
    #
    # - `frames` (`Numeric`): 進めるフレーム数（デフォルト: 1.0）
    def update(frames = 1.0)
      return if @completed || @paused

      dt = frames.to_f
      loop_start_dt = dt
      while !@completed && dt >= 0
        if @step_index >= @steps.size
          handle_loop_completion
          break if @step_index >= @steps.size || @completed
          break if dt == loop_start_dt
          loop_start_dt = dt
        end

        step = current_step
        break unless step
        dt = process_step(step, dt)
        break if dt.nil?
      end
    end

    private

    # ステップを処理し、余剰時間 (残 dt) を返す。継続中の場合は nil を返す
    def process_step(step, dt)
      case step[:type]
      when :call
        call_step_block(step[:block])
        advance_step
        dt

      when :parallel
        sub_tweens = step[:tweens]
        unless @step_initialized
          @step_initialized = true
        end
        all_done = true
        si = 0
        slen = sub_tweens.length
        while si < slen
          st = sub_tweens[si]
          st.update(dt) unless st.completed?
          all_done = false unless st.completed?
          si += 1
        end
        if all_done
          advance_step
          0.0
        else
          nil
        end

      when :delay
        @step_elapsed += dt
        if @step_elapsed >= step[:duration]
          leftover = @step_elapsed - step[:duration]
          advance_step
          leftover
        else
          nil
        end

      when :property
        init_property_step(step) unless @step_initialized

        @step_elapsed += dt
        dur = step[:duration]
        t = dur <= 0 ? 1.0 : [@step_elapsed / dur, 1.0].min
        progress = Easing.calc(step[:ease], t, step[:steps] || 1)

        actual_props = step[:actual_props]
        actual_props.each do |prop, range|
          from_v, to_v = range
          cur_val = from_v + (to_v - from_v) * progress
          cur_val = cur_val.round if step[:round]
          Tween._set_prop(@target, prop, cur_val)
        end
        if (ac = step[:actual_color])
          apply_color_lerp(ac[0], ac[1], progress)
        end

        if @step_elapsed >= dur
          actual_props.each do |prop, range|
            to_v = range[1]
            final_val = step[:round] ? to_v.round : to_v
            Tween._set_prop(@target, prop, final_val)
          end
          if ac
            apply_color_lerp(ac[0], ac[1], 1.0)
          end
          leftover = dur <= 0 ? dt : (@step_elapsed - dur)
          advance_step
          leftover
        else
          nil
        end

      when :value
        init_value_step(step) unless @step_initialized

        @step_elapsed += dt
        dur = step[:duration]
        t = dur <= 0 ? 1.0 : [@step_elapsed / dur, 1.0].min
        progress = Easing.calc(step[:ease], t, step[:steps] || 1)

        current_val = step[:actual_from] + (step[:actual_to] - step[:actual_from]) * progress
        if step[:round] == true || (step[:round].nil? && step[:is_integer])
          current_val = current_val.round
        end
        step[:block]&.call(current_val)

        if @step_elapsed >= dur
          final_val = step[:actual_to]
          if step[:round] == true || (step[:round].nil? && step[:is_integer])
            final_val = final_val.round
          end
          step[:block]&.call(final_val)
          leftover = dur <= 0 ? dt : (@step_elapsed - dur)
          advance_step
          leftover
        else
          nil
        end

      else
        advance_step
        dt
      end
    end

    def current_step
      return nil if @step_index >= @steps.size
      idx = @yoyo_reverse ? (@steps.size - 1 - @step_index) : @step_index
      @steps[idx]
    end

    def apply_color_lerp(cf, ct, progress)
      r = (cf[0] + (ct[0] - cf[0]) * progress).round.clamp(0, 255)
      g = (cf[1] + (ct[1] - cf[1]) * progress).round.clamp(0, 255)
      b = (cf[2] + (ct[2] - cf[2]) * progress).round.clamp(0, 255)
      a = (cf[3] + (ct[3] - cf[3]) * progress).round.clamp(0, 255)
      Tween._set_prop(@target, :color, [r, g, b, a])
    end

    def init_property_step(step)
      unless step.key?(:initial_props)
        init_map = {}
        from_map = step[:from] || {}
        step[:props].each do |prop, to_val|
          if prop == :color
            val_from = from_map[:color]
            val_from = Tween._get_prop(@target, :color) if val_from.nil?
            val_from = [255, 255, 255, 255] if val_from.nil?
            fc = Backend.normalize_color(val_from)
            tc = Backend.normalize_color(to_val)
            step[:initial_color] = [
              [fc[0] * 255.0, fc[1] * 255.0, fc[2] * 255.0, fc[3] * 255.0],
              [tc[0] * 255.0, tc[1] * 255.0, tc[2] * 255.0, tc[3] * 255.0]
            ]
          else
            val_from = from_map[prop]
            val_from ||= Tween._get_prop(@target, prop)
            init_map[prop] = [val_from.to_f, to_val.to_f]
          end
        end
        step[:initial_props] = init_map
      end

      # yoyo 反転の適用
      actual_map = {}
      step[:initial_props].each do |prop, range|
        if @yoyo_reverse
          actual_map[prop] = [range[1], range[0]]
        else
          actual_map[prop] = [range[0], range[1]]
        end
      end
      step[:actual_props] = actual_map

      if (ic = step[:initial_color])
        step[:actual_color] = @yoyo_reverse ? [ic[1], ic[0]] : [ic[0], ic[1]]
      end

      # steps の自動推論
      if step[:steps].nil?
        ease_sym = step[:ease].is_a?(Array) ? step[:ease][0] : step[:ease]
        if ease_sym == :step && !actual_map.empty?
          first_range = actual_map.values.first
          diff = (first_range[1] - first_range[0]).abs.round
          step[:steps] = diff > 0 ? diff : 1
        end
      end

      @step_initialized = true
    end

    def init_value_step(step)
      unless step.key?(:initial_from)
        step[:is_integer] = (step[:to].is_a?(Integer) && step[:from].is_a?(Integer))
        step[:initial_from] = step[:from].to_f
      end

      if @yoyo_reverse
        step[:actual_from] = step[:to].to_f
        step[:actual_to]   = step[:initial_from]
      else
        step[:actual_from] = step[:initial_from]
        step[:actual_to]   = step[:to].to_f
      end

      if step[:steps].nil?
        ease_sym = step[:ease].is_a?(Array) ? step[:ease][0] : step[:ease]
        if ease_sym == :step
          diff = (step[:actual_to] - step[:actual_from]).abs.round
          step[:steps] = diff > 0 ? diff : 1
        end
      end

      @step_initialized = true
    end

    def advance_step
      @step_index += 1
      @step_elapsed = 0.0
      @step_initialized = false
    end

    def call_step_block(block)
      return unless block
      if block.arity == 0
        block.call
      else
        block.call(self)
      end
    end

    def handle_loop_completion
      if @yoyo
        @yoyo_reverse = !@yoyo_reverse
        @step_index = 0
        @step_elapsed = 0.0
        @step_initialized = false

        if !@yoyo_reverse && @loop_mode.is_a?(Integer)
          @loop_mode -= 1
          if @loop_mode <= 0
            @completed = true
            @on_complete&.call(self)
          end
        end
      elsif @loop_mode == :infinite
        @step_index = 0
        @step_elapsed = 0.0
        @step_initialized = false
      elsif @loop_mode.is_a?(Integer) && @loop_mode > 1
        @loop_mode -= 1
        @step_index = 0
        @step_elapsed = 0.0
        @step_initialized = false
      else
        @completed = true
        @on_complete&.call(self)
      end
    end
  end

  # ====================================================================
  # Zenoo::Tweenable - Sprite 等に Tween 機能を組み込むモジュール
  # ====================================================================
  # 各オブジェクト単位で Tween を保持・管理することで、
  # オブジェクト破棄 (vanish!) 時の自動停止や、ヒットストップ・ポーズとの
  # 親和性を高めます。
  # ====================================================================
  module Tweenable
    # 対象オブジェクトのアクティブな Tween 配列 (遅延初期化)
    #
    # - 戻り値: `Array<Tween>`
    def tweens
      @tweens ||= []
    end

    # 新しい Tween を作成し、このオブジェクトの管理下に登録して返す
    # 例: sprite.tween.to(30, x: 200, ease: :quad_out)
    #     sprite.tween.delay(12).to(18, alpha: 0).call { sprite.vanish! }
    #
    # - 戻り値: `Tween`
    def tween
      t = Tween.new(self)
      (@tweens ||= []) << t
      t
    end

    # このオブジェクトに紐づく全ての Tween を即時停止・破棄
    #
    # - 戻り値: `self`
    def kill_tweens
      return self unless @tweens
      list = @tweens.dup
      @tweens.clear
      i = 0
      while i < list.size
        list[i].stop
        i += 1
      end
      self
    end

    # このオブジェクトに紐づく全ての Tween を即時完了
    #
    # - 戻り値: `self`
    def finish_tweens
      return self unless @tweens
      list = @tweens.dup
      @tweens.clear
      i = 0
      while i < list.size
        list[i].finish
        i += 1
      end
      self
    end

    # このオブジェクトに紐づく全ての Tween を一時停止
    #
    # - 戻り値: `self`
    def pause_tweens
      return self unless @tweens
      @tweens.each(&:pause)
      self
    end

    # このオブジェクトに紐づく全ての Tween を再開
    #
    # - 戻り値: `self`
    def resume_tweens
      return self unless @tweens
      @tweens.each(&:resume)
      self
    end

    # 現在アクティブな Tween 数
    #
    # - 戻り値: `Integer`
    def tween_count
      @tweens ? @tweens.size : 0
    end

    # Tween のフレーム更新処理 (Sprite#update から自動で呼ばれます)
    #
    # - `frames` (`Numeric`, `nil`): 進めるフレーム数（省略時は `1.0`）
    def update_tweens(frames = 1.0)
      return if @tweens.nil? || @tweens.empty?

      dt = frames ? frames.to_f : 1.0

      i = 0
      while i < @tweens.size
        t = @tweens[i]
        t.update(dt)
        if @tweens[i].equal?(t)
          if t.completed?
            @tweens.delete_at(i)
          else
            i += 1
          end
        end
      end
    end
  end
end

Tween     = Zenoo::Tween
Tweenable = Zenoo::Tweenable

module Zenoo
  class Sprite
    include Zenoo::Tweenable
  end
end

Zenoo::Sprite.on_update { |sprite| sprite.update_tweens }
Zenoo::Sprite.on_vanish { |sprite| sprite.kill_tweens }
