# frozen_string_literal: true

module Zenoo
  module UI
    # UI 全体の配色と密度（フォントサイズ・標準高さ・余白・角丸）を保持するテーマ設定
    class Theme
      def bg_normal; @bg_normal; end                 # 通常時のウィジェット背景色 (`0..255`)
      def bg_normal=(v); @bg_normal = v; end         # 通常時のウィジェット背景色を設定します
      def bg_hover; @bg_hover; end                   # ホバー時のウィジェット背景色 (`0..255`)
      def bg_hover=(v); @bg_hover = v; end           # ホバー時のウィジェット背景色を設定します
      def bg_active; @bg_active; end                 # アクティブ・押下時のウィジェット背景色 (`0..255`)
      def bg_active=(v); @bg_active = v; end         # アクティブ・押下時のウィジェット背景色を設定します
      def border_normal; @border_normal; end         # 通常時の枠線色 (`0..255`)
      def border_normal=(v); @border_normal = v; end # 通常時の枠線色を設定します
      def border_hover; @border_hover; end           # ホバー時の枠線色 (`0..255`)
      def border_hover=(v); @border_hover = v; end   # ホバー時の枠線色を設定します
      def win_bg; @win_bg; end                       # ウィンドウ・パネルの背景色 (`0..255`)
      def win_bg=(v); @win_bg = v; end               # ウィンドウ・パネルの背景色を設定します
      def win_border; @win_border; end               # ウィンドウ・パネルの通常時枠線色 (`0..255`)
      def win_border=(v); @win_border = v; end       # ウィンドウ・パネルの通常時枠線色を設定します
      def win_border_active; @win_border_active; end # ドラッグ中ウィンドウの枠線色 (`0..255`)
      def win_border_active=(v); @win_border_active = v; end # ドラッグ中ウィンドウの枠線色を設定します
      def text_color; @text_color; end               # 標準テキスト色 (`0..255`)
      def text_color=(v); @text_color = v; end       # 標準テキスト色を設定します
      def text_muted; @text_muted; end               # 補助・ラベル用テキスト色 (`0..255`)
      def text_muted=(v); @text_muted = v; end       # 補助・ラベル用テキスト色を設定します
      def accent_color; @accent_color; end           # 強調・選択状態のアクセント色 (`0..255`)
      def accent_color=(v); @accent_color = v; end   # アクセント色を設定します
      def accent_hover; @accent_hover; end           # ホバー時のアクセント色 (`0..255`)
      def accent_hover=(v); @accent_hover = v; end   # ホバー時のアクセント色を設定します
      def track_bg; @track_bg; end                   # スライダー・入力欄等のトラック背景色 (`0..255`)
      def track_bg=(v); @track_bg = v; end           # トラック背景色を設定します
      def track_border; @track_border; end           # スライダー・入力欄等のトラック枠線色 (`0..255`)
      def track_border=(v); @track_border = v; end   # トラック枠線色を設定します
      def font_size; @font_size; end                 # 標準フォントサイズ（ピクセル）
      def font_size=(v); @font_size = v; end         # 標準フォントサイズを設定します
      def control_height; @control_height; end       # コントロールの標準高さ（ピクセル）
      def control_height=(v); @control_height = v; end # コントロールの標準高さを設定します
      def header_height; @header_height; end         # ウィンドウ・パネルヘッダの高さ（ピクセル）
      def header_height=(v); @header_height = v; end # ヘッダの高さを設定します
      def padding; @padding; end                     # コンテナ内側の標準余白（ピクセル）
      def padding=(v); @padding = v; end             # 標準余白を設定します
      def gap; @gap; end                             # 子要素間の標準間隔（ピクセル）
      def gap=(v); @gap = v; end                     # 子要素間の標準間隔を設定します
      def radius; @radius; end                       # 角丸の標準半径（ピクセル）
      def radius=(v); @radius = v; end               # 角丸の標準半径を設定します
      def font; @font; end                           # 標準フォント (`Font | nil`、`nil` で `Font.default`)
      def font=(v); @font = v; end                   # 標準フォントを設定します

      # テーマを初期化する
      #
      # - `preset` (`Symbol`): 密度プリセット（`:compact` または `:relaxed`）
      # - `overrides` (`Hash`): 上書きする属性名と値
      def initialize(preset = :compact, **overrides)
        if preset == :relaxed
          apply_relaxed
        else
          apply_compact
        end
        apply_overrides(overrides) unless overrides.empty?
      end

      # ハッシュによるテーマ属性の一括上書き
      def apply_overrides(overrides)
        overrides.each do |k, v|
          case k
          when :bg_normal then @bg_normal = v
          when :bg_hover then @bg_hover = v
          when :bg_active then @bg_active = v
          when :border_normal then @border_normal = v
          when :border_hover then @border_hover = v
          when :win_bg then @win_bg = v
          when :win_border then @win_border = v
          when :win_border_active then @win_border_active = v
          when :text_color then @text_color = v
          when :text_muted then @text_muted = v
          when :accent_color then @accent_color = v
          when :accent_hover then @accent_hover = v
          when :track_bg then @track_bg = v
          when :track_border then @track_border = v
          when :font_size then @font_size = v
          when :control_height then @control_height = v
          when :header_height then @header_height = v
          when :padding then @padding = v
          when :gap then @gap = v
          when :radius then @radius = v
          when :font then @font = v
          else
            raise ArgumentError, "Unknown UI::Theme option: #{k.inspect}"
          end
        end
        self
      end

      # ツール向けの引き締まった標準テーマを適用する
      def apply_compact
        @bg_normal         = [40, 46, 60]
        @bg_hover          = [54, 64, 84]
        @bg_active         = [68, 84, 114]
        @border_normal     = [74, 86, 110]
        @border_hover      = [110, 175, 245]
        @win_bg            = [24, 28, 38, 242]
        @win_border        = [68, 80, 106]
        @win_border_active = [105, 165, 245]
        @text_color        = [236, 240, 248]
        @text_muted        = [180, 192, 212]
        @accent_color      = [72, 152, 242]
        @accent_hover      = [105, 180, 255]
        @track_bg          = [18, 22, 30]
        @track_border      = [58, 68, 88]

        @font_size      = 14
        @control_height = 24.0
        @header_height  = 26.0
        @padding        = 8.0
        @gap            = 3.0
        @radius         = 4.0
        @font           = nil
      end

      # ゲーム設定画面など向けのゆったりテーマを適用する
      def apply_relaxed
        apply_compact
        @font_size      = 15
        @control_height = 34.0
        @header_height  = 34.0
        @padding        = 14.0
        @gap            = 10.0
        @radius         = 7.0
      end
    end
  end
end
