# frozen_string_literal: true

require_relative '../color'

module Zenoo
  # ====================================================
  # Zenoo::Profiler - リアルタイムフレームタイムプロファイラ
  # ====================================================
  # 各処理の実行時間 (ms) をカテゴリ別に高精度計測し、
  # 履歴リングバッファとして保持・可視化するモジュール。
  module Profiler
    DEFAULT_CAPACITY = 120

    # カテゴリ別デフォルト表示色パレット (エンジン共通の基本カテゴリ)
    CATEGORY_COLORS = {
      update:     Color.new(90, 200, 130),  # エメラルドグリーン
      physics:    Color.new(245, 175, 65),  # アンバー・オレンジ
      render:     Color.new(75, 170, 245),  # スカイブルー
      draw:       Color.new(255, 120, 200), # マゼンタ (描画エンジン・GPUフラッシュ)
      gui:        Color.new(185, 115, 235), # パープル
      audio:      Color.new(240, 105, 130), # ローズ
      other:      Color.new(160, 165, 175)  # シルバーグレー
    }.freeze

    FALLBACK_PALETTE = [
      Color.new(100, 220, 180),
      Color.new(250, 140, 80),
      Color.new(140, 160, 250),
      Color.new(230, 110, 190),
      Color.new(210, 220, 90),
      Color.new(120, 200, 220)
    ].freeze

    @enabled = true
    @capacity = DEFAULT_CAPACITY
    @history = [] # 各フレームの { category => ms } の配列 (最新が末尾)
    @current_frame = Hash.new(0.0)
    @start_times = {}
    @section_stack = [] # ネスト計測用スタック: 各要素は [category, t0, child_time]
    @colors = CATEGORY_COLORS.dup
    @registered_categories = []
    @frame_count = 0

    class << self
      def enabled; @enabled; end     # プロファイラ計測の有効・無効 (`Boolean`)
      def enabled=(v); @enabled = v; end # プロファイラ計測の有効・無効を設定します
      def capacity; @capacity; end   # 履歴保持フレーム数
      def capacity=(v); @capacity = v; end # 履歴保持フレーム数を設定します

      # カテゴリごとの実行時間をブロックで計測 (ネスト対応: 子セクションの時間は自動で除外され排他自己消費時間を記録)
      #
      # - `category` (`Symbol`, `String`): 計測カテゴリ（例: `:update`, `:physics`, `:render`, `:separate`）
      # - 戻り値: ブロックの評価結果
      def measure(category)
        return yield unless @enabled

        entry = __begin_measure(category)
        res = yield
        __end_measure(entry)
        res
      end

      def __begin_measure(category)
        cat = category.to_sym
        register_category(cat)
        t0 = Native::Window.time
        entry = [cat, t0, 0.0]
        @section_stack.push(entry)
        entry
      end

      def __end_measure(entry)
        @section_stack.pop
        t1 = Native::Window.time
        total_ms = (t1 - entry[1]) * 1000.0
        self_ms = total_ms - entry[2]
        self_ms = 0.0 if self_ms < 0.0
        @current_frame[entry[0]] += self_ms

        if (parent = @section_stack.last)
          parent[2] += total_ms
        end
      end

      # 手動での計測開始
      #
      # - `category` (`Symbol`, `String`): 計測カテゴリ
      def begin_section(category)
        return unless @enabled
        cat = category.to_sym
        register_category(cat)
        @start_times[cat] = Native::Window.time
      end

      # 手動での計測終了
      #
      # - `category` (`Symbol`, `String`): `begin_section` で開始した計測カテゴリ
      def end_section(category)
        return unless @enabled
        cat = category.to_sym
        t0 = @start_times.delete(cat)
        return unless t0
        t1 = Native::Window.time
        @current_frame[cat] += (t1 - t0) * 1000.0
      end

      # フレーム終了：計測値を履歴に確定し、次フレームの準備
      def end_frame
        return unless @enabled

        # 現在フレームのスナップショット
        snapshot = @current_frame.dup
        @history << snapshot
        @history.shift if @history.size > @capacity

        @current_frame.clear
        @start_times.clear
        @section_stack.clear
        @frame_count += 1
      end

      # 直近 N フレームの履歴配列 (各要素は { category => ms })
      #
      # - 戻り値: `Array<Hash<Symbol, Float>>`
      def history
        @history
      end

      # 登録されている全カテゴリ
      #
      # - 戻り値: `Array<Symbol>`
      def categories
        @registered_categories
      end

      # カテゴリの表示色を取得
      #
      # - `category` (`Symbol`, `String`): カテゴリ名
      # - 戻り値: `Zenoo::Color`
      def color_for(category)
        cat = category.to_sym
        @colors[cat] ||= begin
          idx = @registered_categories.index(cat) || @colors.size
          FALLBACK_PALETTE[idx % FALLBACK_PALETTE.size]
        end
      end

      # カテゴリのカスタム表示色を設定
      #
      # - `category` (`Symbol`, `String`): カテゴリ名
      # - `color` (`Color`, `Symbol`, `Array<Integer>`): 表示色
      def set_color(category, color)
        @colors[category.to_sym] = color
      end

      # 複数カテゴリの表示色を一括設定
      #
      # - `color_hash` (`Hash`, `nil`): `{ category => color }` のマップ
      # - `kwargs` (`Hash`): キーワード引数による `{ category: color }` 指定
      def set_colors(color_hash = nil, **kwargs)
        if color_hash.is_a?(Hash)
          color_hash.each { |k, v| @colors[k.to_sym] = v }
        end
        kwargs.each { |k, v| @colors[k.to_sym] = v }
      end

      # 直近フレームのカテゴリ別時間 { category => ms }
      #
      # - 戻り値: `Hash<Symbol, Float>`
      def last_times
        @history.last || {}
      end

      # 直近フレームの合計時間 (ms)
      #
      # - 戻り値: `Float`
      def last_total_ms
        last = @history.last
        return 0.0 unless last
        __sum_hash_values(last)
      end

      # 直近 N フレームにおける平均時間 { category => ms }
      #
      # - `samples` (`Integer`): 平均を算出する直近フレーム数
      # - 戻り値: `Hash<Symbol, Float>`
      def average_times(samples = 30)
        return {} if @history.empty?
        recent = @history.last(samples)
        result = Hash.new(0.0)
        i = 0
        len = recent.length
        while i < len
          recent[i].each do |cat, ms|
            result[cat] += ms
          end
          i += 1
        end
        count = len.to_f
        result.each_key do |cat|
          result[cat] /= count
        end
        result
      end

      # 直近 N フレームの最大合計時間 (ms)
      #
      # - `samples` (`Integer`): 集計対象の直近フレーム数
      # - 戻り値: `Float`
      def max_total_ms(samples = 60)
        return 0.0 if @history.empty?
        recent = @history.last(samples)
        max_v = 0.0
        i = 0
        len = recent.length
        while i < len
          tot = __sum_hash_values(recent[i])
          max_v = tot if tot > max_v
          i += 1
        end
        max_v
      end

      # 履歴のリセット
      def reset
        @history.clear
        @current_frame.clear
        @start_times.clear
        @section_stack.clear
        @frame_count = 0
      end

      private

      def __sum_hash_values(hash)
        total = 0.0
        hash.each_value { |v| total += v }
        total
      end

      def register_category(cat)
        @registered_categories << cat unless @registered_categories.include?(cat)
      end
    end
  end
end

Profiler = Zenoo::Profiler

Zenoo::Window.on_before_draw { Zenoo::Profiler.begin_section(:draw) if Zenoo::Profiler.enabled }
Zenoo::Window.on_after_draw { Zenoo::Profiler.end_section(:draw) if Zenoo::Profiler.enabled }
Zenoo::Window.on_after_frame { Zenoo::Profiler.end_frame }
