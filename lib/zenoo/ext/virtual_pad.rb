# frozen_string_literal: true

module Zenoo
  # ==============================================================================
  # Zenoo::VirtualPad
  # マルチタッチ＆マウス対応のバーチャルパッド制御クラス。
  # Input.virtual_pad にセットすることで、毎フレーム自動的に更新・描画され、
  # スティック移動 (Input.vector) やボタン/ジェスチャー (Input.action_push? 等) を
  # アクションマップへ透過的に注入します。
  # ==============================================================================
  class VirtualPad
    # 領域判定ヘルパー (:left_half, :right_half, :full, または [x, y, w, h])
    # 指定座標 `(px, py)` がタッチ反応領域 `zone` の内側に含まれるかどうかを返します。
    #
    # - `zone` (`Symbol`, `Array<Numeric>`): 判定領域（`:left_half`, `:right_half`, `:full`, または `[x, y, w, h]`）
    # - `px` (`Numeric`): 判定対象の X 座標
    # - `py` (`Numeric`): 判定対象の Y 座標
    # - `win_w` (`Numeric`): 論理画面幅
    # - `win_h` (`Numeric`): 論理画面高さ
    # - 戻り値: `Boolean`
    # @api private
    def self.in_zone?(zone, px, py, win_w, win_h)
      case zone
      when :left_half
        px < win_w * 0.5
      when :right_half
        px >= win_w * 0.5
      when :full
        true
      else
        if zone.is_a?(Array) && zone.length >= 4
          rx = zone[0].to_f
          ry = zone[1].to_f
          rw = zone[2].to_f
          rh = zone[3].to_f
          px >= rx && px <= rx + rw && py >= ry && py <= ry + rh
        else
          true
        end
      end
    end

    # ==========================================================================
    # Stick: フローティング / 固定バーチャルスティック
    # ==========================================================================
    class Stick
      def zone; @zone; end                         # スティックが反応する画面領域 (`:left_half`, `:right_half`, `:full`, `[x, y, w, h]`)
      def zone=(v); @zone = v; end                 # スティックが反応する画面領域を設定します
      def target; @target; end                     # ベクトルの注入先 (`:move`, `:aim` / `:right`)
      def target=(v); @target = v; end             # ベクトルの注入先を設定します
      def radius; @radius; end                     # スティック外周の最大可動半径（px）
      def radius=(v); @radius = v; end             # スティック外周の最大可動半径を設定します
      def knob_radius; @knob_radius; end           # 内側ノブの描画半径（px）
      def knob_radius=(v); @knob_radius = v; end   # 内側ノブの描画半径を設定します
      def deadzone; @deadzone; end                 # 入力を 0 とみなす中心不感帯半径（px）
      def deadzone=(v); @deadzone = v; end         # 中心不感帯半径を設定します
      def relative; @relative; end                 # 画面サイズ基準の相対指定かどうか (`Boolean`)
      def relative=(v); @relative = v; end         # 相対指定フラグを設定します
      def follow; @follow; end                     # フローティング時に指が可動半径を超えたら基準中心を追従させるか (`Boolean`)
      def follow=(v); @follow = v; end             # 基準中心の追従フラグを設定します
      def fixed_x; @fixed_x; end                   # 固定位置モード時の中心 X 座標 (`nil` でフローティング)
      def fixed_x=(v); @fixed_x = v; end           # 固定位置モード時の中心 X 座標を設定します
      def fixed_y; @fixed_y; end                   # 固定位置モード時の中心 Y 座標 (`nil` でフローティング)
      def fixed_y=(v); @fixed_y = v; end           # 固定位置モード時の中心 Y 座標を設定します
      def color; @color; end                       # 外周ベースの塗り色 (`0..255`)
      def color=(v); @color = v; end               # 外周ベースの塗り色を設定します
      def border_color; @border_color; end         # 外周ベースの枠線色 (`0..255`)
      def border_color=(v); @border_color = v; end # 外周ベースの枠線色を設定します
      def knob_color; @knob_color; end             # ノブの色 (`0..255`)
      def knob_color=(v); @knob_color = v; end     # ノブの色を設定します
      def touch; @touch; end                       # @api private 現在スティックを捕捉中の `Touch` インスタンス (`nil` で未捕捉)
      def ox; @ox; end                             # @api private 現在のスティック基準中心 X 座標
      def oy; @oy; end                             # @api private 現在のスティック基準中心 Y 座標
      def cx; @cx; end                             # @api private 現在のノブ中心 X 座標
      def cy; @cy; end                             # @api private 現在のノブ中心 Y 座標
      def vx; @vx; end                             # @api private 正規化入力 X 成分 (`-1.0..1.0`)
      def vy; @vy; end                             # @api private 正規化入力 Y 成分 (`-1.0..1.0`)
      def last_ox; @last_ox; end                   # @api private 直前に離した時点でのスティック基準中心 X 座標
      def last_oy; @last_oy; end                   # @api private 直前に離した時点でのスティック基準中心 Y 座標

      # バーチャルアナログスティックを初期化します。
      #
      # - `zone:` (`Symbol`, `Array<Numeric>`): スティックが反応する画面領域（`:left_half`, `:right_half`, `:full`, `[x, y, w, h]`、デフォルト: `:left_half`）
      # - `target:` (`Symbol`): ベクトルの注入先（`:move` = 左移動入力、`:aim` / `:right` = 右スティック `Input.rx` / `Input.ry`、デフォルト: `:move`）
      # - `radius:` (`Numeric`): スティック外周の最大可動半径（px、デフォルト: 90.0）
      # - `knob_radius:` (`Numeric`): 内側ノブの描画半径（px、デフォルト: 40.0）
      # - `deadzone:` (`Numeric`): 入力を 0 とみなす中心不感帯半径（px、デフォルト: 12.0）
      # - `follow:` (`Boolean`): フローティング時に指が `radius` を超えて動いた場合、基準中心を追従させるか（デフォルト: `true`）
      # - `fixed_x:` (`Numeric`, `nil`): 固定位置モード時の中心 X 座標（`nil` でタッチ位置に出現するフローティングモード）
      # - `fixed_y:` (`Numeric`, `nil`): 固定位置モード時の中心 Y 座標
      # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 外周ベースの塗り色（RGBA 0 〜 255）
      # - `border_color:` (`Color`, `Symbol`, `Array<Integer>`): 外周ベースの枠線色（RGBA 0 〜 255）
      # - `knob_color:` (`Color`, `Symbol`, `Array<Integer>`): ノブの色（RGBA 0 〜 255）
      def initialize(zone: :left_half, target: :move, radius: 90.0, knob_radius: 40.0, deadzone: 12.0,
                     follow: true, fixed_x: nil, fixed_y: nil, relative: false,
                     color: [0, 0, 0, 70], border_color: [100, 200, 255, 160], knob_color: [0, 220, 255, 180])
        @zone         = zone
        @target       = target.to_sym
        @radius       = radius.to_f
        @knob_radius  = knob_radius.to_f
        @deadzone     = deadzone.to_f
        @follow       = follow
        @fixed_x      = fixed_x ? fixed_x.to_f : nil
        @fixed_y      = fixed_y ? fixed_y.to_f : nil
        @relative     = !!relative
        @color        = color
        @border_color = border_color
        @knob_color   = knob_color
        reset
      end

      # @api private
      def eff_radius(win_w, win_h)
        @relative ? (@radius * (win_w < win_h ? win_w : win_h)) : @radius
      end

      # @api private
      def eff_knob_radius(win_w, win_h)
        @relative ? (@knob_radius * (win_w < win_h ? win_w : win_h)) : @knob_radius
      end

      # @api private
      def eff_deadzone(win_w, win_h)
        @relative ? (@deadzone * (win_w < win_h ? win_w : win_h)) : @deadzone
      end

      # @api private
      def eff_fixed_x(win_w)
        return nil unless @fixed_x
        @relative ? (@fixed_x < 0.0 ? win_w + win_w * @fixed_x : win_w * @fixed_x) : (@fixed_x < 0.0 ? win_w + @fixed_x : @fixed_x)
      end

      # @api private
      def eff_fixed_y(win_h)
        return nil unless @fixed_y
        @relative ? (@fixed_y < 0.0 ? win_h + win_h * @fixed_y : win_h * @fixed_y) : (@fixed_y < 0.0 ? win_h + @fixed_y : @fixed_y)
      end

      # 現在のタッチから算出された、または直前に捕捉していたタッチ ID
      # @api private
      def captured_touch_id; @captured_touch_id; end

      # スティックの操作状態と出力ベクトルを初期状態にリセットします。
      def reset
        @touch             = nil
        @captured_touch_id = nil
        @ox         = @fixed_x || 0.0
        @oy         = @fixed_y || 0.0
        @cx         = @ox
        @cy         = @oy
        @last_ox    = @ox
        @last_oy    = @oy
        @vx         = 0.0
        @vy         = 0.0
        @moved      = false
      end

      # このスティックが有効な未消費タッチによって現在操作中かどうかを返します。
      #
      # - 戻り値: `Boolean`
      def active?
        !@touch.nil? && @touch.active? && !@touch.consumed?
      end

      # デッドゾーンを超えてスティック入力が発生しているかどうかを返します。
      #
      # - 戻り値: `Boolean`
      def moving?
        @vx != 0.0 || @vy != 0.0
      end

      # 現在のタッチ一覧からスティックの捕捉・追従・正規化ベクトル `(vx, vy)` を更新します。
      #
      # - `touches` (`Array<Touch>`): アクティブなタッチ配列
      # - `win_w` (`Float`): 論理画面幅
      # - `win_h` (`Float`): 論理画面高さ
      # @api private
      def update(touches, win_w, win_h)
        @vx = 0.0
        @vy = 0.0

        fx = eff_fixed_x(win_w)
        fy = eff_fixed_y(win_h)
        max_r = eff_radius(win_w, win_h)
        max_r = 1.0 if max_r <= 0.0
        dz = eff_deadzone(win_w, win_h)

        if @touch && (@touch.released? || @touch.cancelled?)
          @last_ox = @ox
          @last_oy = @oy
          @touch = nil
          @moved = false
        end

        if @touch.nil?
          i = 0
          len = touches.length
          while i < len
            t = touches[i]
            if t.active? && !t.consumed? && VirtualPad.in_zone?(@zone, t.start_x, t.start_y, win_w, win_h)
              @touch = t
              @captured_touch_id = t.id
              t.consume!
              Input.__release_mouse_touch!(t)
              @ox = fx ? fx : t.x
              @oy = fy ? fy : t.y
              @cx = @ox
              @cy = @oy
              @last_ox = @ox
              @last_oy = @oy
              @moved = false
              break
            end
            i += 1
          end
        end

        if @touch && @touch.active?
          tdx = @touch.x - @ox
          tdy = @touch.y - @oy
          dist = Math.hypot(tdx, tdy)

          if dist > max_r
            dir_x = tdx / dist
            dir_y = tdy / dist
            if @follow && (fx.nil? || fy.nil?)
              @ox = @touch.x - dir_x * max_r
              @oy = @touch.y - dir_y * max_r
              @cx = @touch.x
              @cy = @touch.y
            else
              @cx = @ox + dir_x * max_r
              @cy = @oy + dir_y * max_r
            end
            tdx_c = dir_x * max_r
            tdy_c = dir_y * max_r
          else
            @cx = @ox + tdx
            @cy = @oy + tdy
            tdx_c = tdx
            tdy_c = tdy
          end

          @last_ox = @ox
          @last_oy = @oy

          if dist > dz
            @moved = true
            if dist > 0.0 && dz > 0.0 && max_r > dz
              mag = [dist, max_r].min
              scaled = (mag - dz) / (max_r - dz)
              @vx = (tdx / dist) * scaled
              @vy = (tdy / dist) * scaled
            else
              @vx = tdx_c / max_r
              @vy = tdy_c / max_r
            end
          end
        end
      end

      # スティックの外周ベースとノブを描画します（フローティング時は一定条件を満たすまで非表示）。
      #
      # - `win_w` (`Numeric`): 論理画面幅
      # - `win_h` (`Numeric`): 論理画面高さ
      # - `z` (`Numeric`): 描画 Z オーダー
      # @api private
      def draw(win_w, win_h, z)
        rad = eff_radius(win_w, win_h)
        knob_rad = eff_knob_radius(win_w, win_h)
        fx = eff_fixed_x(win_w)
        fy = eff_fixed_y(win_h)
        if fx && fy
          ox = @touch ? @ox : fx
          oy = @touch ? @oy : fy
          cx = @touch ? @cx : fx
          cy = @touch ? @cy : fy
          Window.draw_circle(ox, oy, rad, color: @color, border_width: 3, border_color: @border_color, z: z)
          Window.draw_circle(cx, cy, knob_rad, color: @knob_color, border_width: 2, border_color: [255, 255, 255, 220], z: z)
        elsif active? && (@moved || @touch.duration > 4)
          Window.draw_circle(@ox, @oy, rad, color: @color, border_width: 3, border_color: @border_color, z: z)
          Window.draw_circle(@cx, @cy, knob_rad, color: @knob_color, border_width: 2, border_color: [255, 255, 255, 220], z: z)
        end
      end
    end

    # ==========================================================================
    # Button: アクションボタン (ワイド判定 & 最寄り吸着対応)
    # ==========================================================================
    class Button
      def action; @action; end                               # 押下時に発火するアクション名 (`Symbol`)
      def action=(v); @action = v; end                       # 発火するアクション名を設定します
      def x; @x; end                                         # 中心 X 座標（負値で右端からの相対座標）
      def x=(v); @x = v; end                                 # 中心 X 座標を設定します
      def y; @y; end                                         # 中心 Y 座標（負値で下端からの相対座標）
      def y=(v); @y = v; end                                 # 中心 Y 座標を設定します
      def radius; @radius; end                               # ボタンの見た目上の半径（px）
      def radius=(v); @radius = v; end                       # ボタンの見た目上の半径を設定します
      def hit_radius; @hit_radius; end                       # タッチ反応半径（px）
      def hit_radius=(v); @hit_radius = v; end               # タッチ反応半径を設定します
      def label; @label; end                                 # ボタン中央の表示テキスト
      def label=(v); @label = v; end                         # ボタン中央の表示テキストを設定します
      def font_size; @font_size; end                         # ラベルの文字サイズ
      def font_size=(v); @font_size = v; end                 # ラベルの文字サイズを設定します
      def relative; @relative; end                           # 画面サイズ基準の相対指定かどうか (`Boolean`)
      def relative=(v); @relative = v; end                   # 相対指定フラグを設定します
      def color; @color; end                                 # 通常時の背景色 (`0..255`)
      def color=(v); @color = v; end                         # 通常時の背景色を設定します
      def active_color; @active_color; end                   # 押下時の背景色 (`0..255`)
      def active_color=(v); @active_color = v; end           # 押下時の背景色を設定します
      def border_color; @border_color; end                   # 通常時の枠線色 (`0..255`)
      def border_color=(v); @border_color = v; end           # 通常時の枠線色を設定します
      def active_border_color; @active_border_color; end     # 押下時の枠線色 (`0..255`)
      def active_border_color=(v); @active_border_color = v; end # 押下時の枠線色を設定します
      def pressed; @pressed; end                             # 現在押下されているかどうか (`Boolean`)
      def pressed=(v); @pressed = v; end                     # 押下状態を設定します
      def touch; @touch; end                                 # @api private ボタンを捕捉中の `Touch` インスタンス (`nil` で未捕捉)
      def touch=(v); @touch = v; end                         # @api private 捕捉中の `Touch` インスタンスを設定します

      # バーチャルパッドの円形アクションボタンを初期化します。
      # `x:` / `y:` に負値を指定すると画面右端／下端からの相対座標として配置されます。
      #
      # - `action` (`Symbol`): 押下時に発火するアクション名（例: `:jump`, `:attack`）
      # - `x:` (`Numeric`): 中心 X 座標（負値で `Window.width + x`）
      # - `y:` (`Numeric`): 中心 Y 座標（負値で `Window.height + y`）
      # - `radius:` (`Numeric`): ボタンの見た目上の半径（px、デフォルト: 56.0）
      # - `hit_radius:` (`Numeric`): タッチ反応半径（px。見た目より広くして押し損ねを防ぎ、複数重複時は最寄りを優先。デフォルト: 140.0）
      # - `label:` (`String`): ボタン中央に表示するテキスト（デフォルト: `""`）
      # - `font_size:` (`Integer`): ラベルの文字サイズ（デフォルト: 20）
      # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 通常時の背景色（RGBA 0 〜 255）
      # - `active_color:` (`Color`, `Symbol`, `Array<Integer>`): 押下時の背景色（RGBA 0 〜 255）
      # - `border_color:` (`Color`, `Symbol`, `Array<Integer>`): 通常時の枠線色（RGBA 0 〜 255）
      # - `active_border_color:` (`Color`, `Symbol`, `Array<Integer>`): 押下時の枠線色（RGBA 0 〜 255）
      def initialize(action, x:, y:, radius: 56.0, hit_radius: 140.0, label: "", font_size: 20, relative: false,
                     color: [0, 180, 140, 95], active_color: [0, 255, 190, 200],
                     border_color: [255, 255, 255, 140], active_border_color: [255, 255, 255, 255])
        @action              = action.to_sym
        @x                   = x.to_f
        @y                   = y.to_f
        @radius              = radius.to_f
        @hit_radius          = hit_radius.to_f
        @label               = label.to_s
        @font_size           = font_size.to_f
        @relative            = !!relative
        @color               = color
        @active_color        = active_color
        @border_color        = border_color
        @active_border_color = active_border_color
        @pressed             = false
        @touch               = nil
      end

      # 現在の画面幅に応じたボタン中心の絶対 X 座標を返します（負値は右端基準）。
      #
      # - `win_w` (`Numeric`): 論理画面幅
      # - 戻り値: `Float`
      # @api private
      def screen_x(win_w)
        px = @relative ? (win_w * @x) : @x
        px < 0.0 ? (win_w + px) : px
      end

      # 現在の画面高さに応じたボタン中心の絶対 Y 座標を返します（負値は下端基準）。
      #
      # - `win_h` (`Numeric`): 論理画面高さ
      # - 戻り値: `Float`
      # @api private
      def screen_y(win_h)
        py = @relative ? (win_h * @y) : @y
        py < 0.0 ? (win_h + py) : py
      end

      # @api private
      def eff_radius(win_w, win_h)
        @relative ? (@radius * (win_w < win_h ? win_w : win_h)) : @radius
      end

      # @api private
      def eff_hit_radius(win_w, win_h)
        @relative ? (@hit_radius * (win_w < win_h ? win_w : win_h)) : @hit_radius
      end

      # @api private
      def eff_font_size(win_w, win_h)
        @relative ? (@font_size * (win_w < win_h ? win_w : win_h)).round : @font_size.to_i
      end

      # ボタンの押下状態をリセットします。
      def reset
        @pressed = false
        @touch = nil
      end

      # ボタン本体とラベルを描画します。
      #
      # - `win_w` (`Numeric`): 論理画面幅
      # - `win_h` (`Numeric`): 論理画面高さ
      # - `z` (`Numeric`): 描画 Z オーダー
      # @api private
      def draw(win_w, win_h, z)
        bx = screen_x(win_w)
        by = screen_y(win_h)
        rad = eff_radius(win_w, win_h)
        fsize = eff_font_size(win_w, win_h)
        bg = @pressed ? @active_color : @color
        bd = @pressed ? @active_border_color : @border_color
        Window.draw_circle(bx, by, rad, color: bg, border_width: 2, border_color: bd, z: z)

        unless @label.empty?
          tw = Font.default.text_width(@label, fsize)
          tx = bx - tw * 0.5
          ty = by - fsize * 0.52
          Window.draw_text(tx, ty, @label, size: fsize, color: :white, z: z)
        end
      end
    end

    # ==========================================================================
    # GestureZone: タップ & フリック領域
    # ==========================================================================
    class GestureZone
      def zone; @zone; end                           # 判定対象領域 (`:right_half`, `:full`, `[x, y, w, h]` 等)
      def zone=(v); @zone = v; end                   # 判定対象領域を設定します
      def tap_action; @tap_action; end               # タップ検出時に発火するアクション名 (`Symbol | nil`)
      def tap_action=(v); @tap_action = v; end       # タップ時のアクション名を設定します
      def flick_action; @flick_action; end           # フリック検出時に発火するアクション名 (`Symbol | nil`)
      def flick_action=(v); @flick_action = v; end   # フリック時のアクション名を設定します
      def flick_direction; @flick_direction; end     # フリック方向を `Input.vector` に注入するか (`Boolean`)
      def flick_direction=(v); @flick_direction = v; end # フリック方向注入フラグを設定します
      def flick_distance; @flick_distance; end       # フリックとみなす最小移動距離（px）
      def flick_distance=(v); @flick_distance = v; end # フリック最小移動距離を設定します
      def flick_speed; @flick_speed; end             # フリックとみなす最小終端速度（px/frame）
      def flick_speed=(v); @flick_speed = v; end     # フリック最小終端速度を設定します
      def tap_max_duration; @tap_max_duration; end   # スティック共有時にタップとみなす最大経過フレーム数
      def tap_max_duration=(v); @tap_max_duration = v; end # タップ最大経過フレーム数を設定します
      def shared_with_stick; @shared_with_stick; end # スティックと領域を共有するワンハンド判定モードを使用するか (`Boolean`)
      def shared_with_stick=(v); @shared_with_stick = v; end # スティック共有モードを設定します
      def guide_text; @guide_text; end               # 画面上に表示する操作ガイドテキスト (`String | nil`)
      def guide_text=(v); @guide_text = v; end       # 操作ガイドテキストを設定します
      def guide_x; @guide_x; end                     # ガイドテキスト X 座標（負値で右端基準）
      def guide_x=(v); @guide_x = v; end             # ガイドテキスト X 座標を設定します
      def guide_y; @guide_y; end                     # ガイドテキスト Y 座標（負値で下端基準）
      def guide_y=(v); @guide_y = v; end             # ガイドテキスト Y 座標を設定します
      def guide_color; @guide_color; end             # ガイドテキストの色 (`0..255`)
      def guide_color=(v); @guide_color = v; end     # ガイドテキストの色を設定します
      def relative; @relative; end                   # 画面サイズ基準の相対指定かどうか (`Boolean`)
      def relative=(v); @relative = v; end           # 相対指定フラグを設定します

      def initialize(zone: :right_half, tap_action: :attack, flick_action: :jump,
                     flick_direction: true, flick_distance: 24.0, flick_speed: 6.0,
                     tap_max_duration: 16, shared_with_stick: false, relative: false,
                     guide_text: nil, guide_x: nil, guide_y: nil, guide_color: [140, 200, 255, 180])
        @zone              = zone
        @tap_action        = tap_action ? tap_action.to_sym : nil
        @flick_action      = flick_action ? flick_action.to_sym : nil
        @flick_direction   = flick_direction
        @flick_distance    = flick_distance.to_f
        @flick_speed       = flick_speed.to_f
        @tap_max_duration  = tap_max_duration.to_i
        @shared_with_stick = shared_with_stick
        @relative          = !!relative
        @guide_text        = guide_text
        @guide_x           = guide_x ? guide_x.to_f : nil
        @guide_y           = guide_y ? guide_y.to_f : nil
        @guide_color       = guide_color
        @claimed_touches   = []
      end

      # 離されたタッチを評価し、条件を満たせばタップ／フリックのアクションを発火します。
      #
      # - `touches` (`Array<Touch>`): タッチ配列
      # - `sticks` (`Array<Stick>`): 同じ `VirtualPad` 内のスティック配列
      # - `stick_moving` (`Boolean`): いずれかのスティックが現在移動中か
      # - `win_w` (`Numeric`): 論理画面幅
      # - `win_h` (`Numeric`): 論理画面高さ
      # @api private
      def update(touches, sticks, stick_moving, win_w, win_h)
        # 既に終了して存在しないタッチ参照を掃除
        ci = 0
        while ci < @claimed_touches.length
          ct = @claimed_touches[ci]
          if ct.cancelled? || (!ct.active? && !ct.released?)
            @claimed_touches.delete_at(ci)
          else
            ci += 1
          end
        end

        i = 0
        len = touches.length
        while i < len
          t = touches[i]
          if !@shared_with_stick && t.active? && !t.consumed? && VirtualPad.in_zone?(@zone, t.start_x, t.start_y, win_w, win_h)
            t.consume!
            Input.__release_mouse_touch!(t)
            @claimed_touches << t unless @claimed_touches.include?(t)
          elsif t.released? && VirtualPad.in_zone?(@zone, t.start_x, t.start_y, win_w, win_h)
            claimed = @claimed_touches.delete(t) ? true : false
            shared_ok = false
            if @shared_with_stick && sticks
              tid = t.id
              si = 0
              slen = sticks.length
              while si < slen
                if sticks[si].captured_touch_id == tid
                  shared_ok = true
                  break
                end
                si += 1
              end
            end
            if claimed || !t.consumed? || shared_ok
              t.consume!
              Input.__release_mouse_touch!(t)
              if @shared_with_stick
                evaluate_shared_gesture(t, sticks, stick_moving)
              else
                evaluate_dedicated_gesture(t, stick_moving)
              end
            end
          end
          i += 1
        end
      end

      # `guide_text` が設定されている場合に操作ガイドを描画します。
      #
      # - `win_w` (`Numeric`): 論理画面幅
      # - `win_h` (`Numeric`): 論理画面高さ
      # - `z` (`Numeric`): 描画 Z オーダー
      # @api private
      def draw(win_w, win_h, z)
        return unless @guide_text && !@guide_text.empty?
        if @relative
          gx = @guide_x ? (@guide_x < 0.0 ? win_w + win_w * @guide_x : win_w * @guide_x) : (win_w * 0.5)
          gy = @guide_y ? (@guide_y < 0.0 ? win_h + win_h * @guide_y : win_h * @guide_y) : (win_h * 0.93)
        else
          gx = @guide_x ? (@guide_x < 0.0 ? win_w + @guide_x : @guide_x) : (win_w * 0.5)
          gy = @guide_y ? (@guide_y < 0.0 ? win_h + @guide_y : @guide_y) : (win_h - 45.0)
        end
        Window.draw_text(gx, gy, @guide_text, size: 13, color: @guide_color, z: z)
      end

      private

      # 専用ジェスチャー領域 (スプリット・ジェスチャーの右画面など)
      # 離した瞬間に移動距離または終端速度が閾値以上ならフリック、それ以外はすべてタップとして扱う (不感帯なし)
      def evaluate_dedicated_gesture(t, stick_moving)
        spd = Math.hypot(t.dx, t.dy)
        if @flick_action && (t.distance >= @flick_distance || spd >= @flick_speed)
          Input.inject_action(@flick_action, 1.0)
          if @flick_direction && !stick_moving
            inject_flick_dir(t.total_dx, t.total_dy)
          end
        elsif @tap_action
          Input.inject_action(@tap_action, 1.0)
        end
      end

      # スティック共有ジェスチャー領域 (ワンハンドモードの全画面など)
      # 長押し移動後の通常リリースでは何も発火せず停止し、素早いタップまたはフリック離しのみ発火する
      def evaluate_shared_gesture(t, sticks, stick_moving)
        spd = Math.hypot(t.dx, t.dy)
        is_flick = spd >= @flick_speed || (t.duration <= 14 && t.distance >= @flick_distance)

        if @flick_action && is_flick
          Input.inject_action(@flick_action, 1.0)
          if @flick_direction && !stick_moving
            if t.duration <= 14
              inject_flick_dir(t.total_dx, t.total_dy)
            else
              # スティック移動からのフリック離し: 追従後のスティック中心からの変位または終端速度ベクトルを使用
              st = sticks[0]
              if st
                sdx = t.x - st.last_ox
                sdy = t.y - st.last_oy
                if Math.hypot(sdx, sdy) > 8.0
                  inject_flick_dir(sdx, sdy)
                else
                  inject_flick_dir(t.dx, t.dy)
                end
              else
                inject_flick_dir(t.dx, t.dy)
              end
            end
          end
        elsif @tap_action && t.distance < @flick_distance && t.duration <= @tap_max_duration
          Input.inject_action(@tap_action, 1.0)
        end
      end

      def inject_flick_dir(fdx, fdy)
        mag = Math.hypot(fdx, fdy)
        if mag > 0.001
          Input.inject_vector(fdx / mag, fdy / mag)
        end
      end
    end

    # ==========================================================================
    # VirtualPad 本体
    # ==========================================================================
    def enabled; @enabled; end             # バーチャルパッドの更新・入力注入の有効化 (`Boolean`)
    def enabled=(v); @enabled = v; end         # バーチャルパッドの有効・無効を設定します
    def visible; @visible; end             # 画面描画の有効・無効 (`Boolean`)
    def visible=(v); @visible = v; end         # 画面描画の有効・無効を設定します
    def auto_draw; @auto_draw; end         # `VirtualPad.update_all` 等での自動描画有無 (`Boolean`)
    def auto_draw=(v); @auto_draw = v; end     # 自動描画有無を設定します
    def mouse_input; @mouse_input; end     # PC デバッグ向けにマウス左ドラッグを仮想タッチとして扱うか (`Boolean`)
    def mouse_input=(v); @mouse_input = v; end # マウス入力エミュレーションを設定します
    def z; @z; end                         # 描画 Z オーダー（デフォルト: `Float::INFINITY`）
    def z=(v); @z = v; end                 # 描画 Z オーダーを設定します
    def preset_name; @preset_name; end     # 識別用プリセット名 (`Symbol`)
    def preset_name=(v); @preset_name = v; end # プリセット名を設定します
    def sticks; @sticks; end               # 登録された `Stick` 配列
    def buttons; @buttons; end             # 登録された `Button` 配列
    def gestures; @gestures; end           # 登録された `GestureZone` 配列

    # 空のバーチャルパッドを生成します。通常は `VirtualPad.gamepad` 等のプリセットファクトリも利用できます。
    #
    # - `preset_name:` (`Symbol`): 識別用のプリセット名（デフォルト: `:custom`）
    def initialize(preset_name: :custom)
      @preset_name = preset_name
      @enabled     = true
      @visible     = true
      @auto_draw   = true
      @mouse_input = false
      @z           = Float::INFINITY
      @sticks      = []
      @buttons     = []
      @gestures    = []
      @mouse_touch = nil
      @work_touches = []
    end

    # --------------------------------------------------------------------------
    # プリセット生成ファクトリメソッド
    # --------------------------------------------------------------------------

    # プリセット1: 王道ゲームパッド型 (左: フローティングスティック / 右: 2ボタン)
    #
    # - `primary:` (`Symbol`): 右下メインボタンのアクション名（デフォルト: `:attack`）
    # - `secondary:` (`Symbol`): 左隣サブボタンのアクション名（デフォルト: `:jump`）
    # - `primary_label:` (`String`): メインボタンの表示ラベル（デフォルト: `"ATK"`）
    # - `secondary_label:` (`String`): サブボタンの表示ラベル（デフォルト: `"JUMP"`）
    # - 戻り値: `VirtualPad`
    def self.gamepad(primary: :attack, secondary: :jump, primary_label: "ATK", secondary_label: "JUMP")
      pad = new(preset_name: :gamepad)
      pad.add_stick(zone: :left_half, radius: 0.125, knob_radius: 0.055, deadzone: 0.017, follow: true, relative: true)
      pad.add_button(
        primary,
        x: -0.156, y: -0.25, radius: 0.089, hit_radius: 0.194,
        label: primary_label, font_size: 0.031, relative: true,
        color: [220, 50, 50, 95], active_color: [255, 70, 70, 200]
      )
      pad.add_button(
        secondary,
        x: -0.312, y: -0.167, radius: 0.078, hit_radius: 0.194,
        label: secondary_label, font_size: 0.025, relative: true,
        color: [0, 180, 140, 95], active_color: [0, 255, 190, 200]
      )
      pad
    end

    # プリセット2: 画面分割ジェスチャー型 (左: フローティングスティック / 右: タップ＆フリック)
    #
    # - `tap:` (`Symbol`, `nil`): 右画面タップ時のアクション名（デフォルト: `:attack`）
    # - `flick:` (`Symbol`, `nil`): 右画面フリック時のアクション名（デフォルト: `:jump`）
    # - `flick_direction:` (`Boolean`): フリック方向を移動ベクトルに注入するか（デフォルト: `true`）
    # - `show_guide:` (`Boolean`): 操作ガイドテキストを表示するか（デフォルト: `false`）
    # - `guide_text:` (`String`, `nil`): 操作ガイドテキスト（省略時は `show_guide: true` 時の既定文）
    # - 戻り値: `VirtualPad`
    def self.split_gesture(tap: :attack, flick: :jump, flick_direction: true, show_guide: false, guide_text: nil)
      pad = new(preset_name: :split_gesture)
      pad.add_stick(zone: :left_half, radius: 0.125, knob_radius: 0.055, deadzone: 0.017, follow: true, relative: true)
      text = show_guide ? (guide_text || "TAP: #{tap} / FLICK: #{flick}") : nil
      pad.add_gesture(
        zone: :right_half,
        tap_action: tap,
        flick_action: flick,
        flick_direction: flick_direction,
        shared_with_stick: false,
        relative: true,
        guide_text: text,
        guide_x: -0.265,
        guide_y: -0.07,
        guide_color: [140, 200, 255, 180]
      )
      pad
    end

    # プリセット3: 指1本・ワンハンド型 (全画面: スライドでスティック移動 / タップ＆フリック)
    #
    # - `tap:` (`Symbol`, `nil`): 素早いタップ時のアクション名（デフォルト: `:attack`）
    # - `flick:` (`Symbol`, `nil`): フリック時のアクション名（デフォルト: `:jump`）
    # - `flick_direction:` (`Boolean`): フリック方向を移動ベクトルに注入するか（デフォルト: `true`）
    # - `show_guide:` (`Boolean`): 操作ガイドテキストを表示するか（デフォルト: `false`）
    # - `guide_text:` (`String`, `nil`): 操作ガイドテキスト（省略時は `show_guide: true` 時の既定文）
    # - 戻り値: `VirtualPad`
    def self.one_hand(tap: :attack, flick: :jump, flick_direction: true, show_guide: false, guide_text: nil)
      pad = new(preset_name: :one_hand)
      pad.add_stick(zone: :full, radius: 0.125, knob_radius: 0.055, deadzone: 0.017, follow: true, relative: true)
      text = show_guide ? (guide_text || "SLIDE: MOVE / TAP: #{tap} / FLICK: #{flick}") : nil
      pad.add_gesture(
        zone: :full,
        tap_action: tap,
        flick_action: flick,
        flick_direction: flick_direction,
        shared_with_stick: true,
        relative: true,
        guide_text: text,
        guide_x: 0.33,
        guide_y: -0.055,
        guide_color: [140, 220, 200, 190]
      )
      pad
    end

    # プリセット4: ツインスティック型 (左: 移動スティック / 右: 照準スティック)
    #
    # - 戻り値: `VirtualPad`
    def self.twin_stick
      pad = new(preset_name: :twin_stick)
      pad.add_stick(zone: :left_half, target: :move, radius: 0.125, knob_radius: 0.055, deadzone: 0.017, follow: true, relative: true)
      pad.add_stick(
        zone: :right_half, target: :aim, radius: 0.125, knob_radius: 0.055, deadzone: 0.017, follow: true, relative: true,
        border_color: [255, 170, 90, 160], knob_color: [255, 180, 50, 180]
      )
      pad
    end

    # --------------------------------------------------------------------------
    # パーツ追加 API
    # --------------------------------------------------------------------------

    # バーチャルパッドにアナログスティックを追加します。
    #
    # - `**opts`: `VirtualPad::Stick.new` に渡すキーワード引数
    # - 戻り値: `VirtualPad::Stick`
    def add_stick(**opts)
      st = Stick.new(**opts)
      @sticks << st
      st
    end

    # バーチャルパッドに円形アクションボタンを追加します。
    #
    # - `action` (`Symbol`): 発火させるアクション名
    # - `**opts`: `VirtualPad::Button.new` に渡すキーワード引数（`x:`, `y:`, `radius:`, `label:` 等）
    # - 戻り値: `VirtualPad::Button`
    def add_button(action, **opts)
      btn = Button.new(action, **opts)
      @buttons << btn
      btn
    end

    # バーチャルパッドにタップ／フリック検出用のジェスチャー領域を追加します。
    #
    # - `**opts`: `VirtualPad::GestureZone.new` に渡すキーワード引数
    # - 戻り値: `VirtualPad::GestureZone`
    def add_gesture(**opts)
      gz = GestureZone.new(**opts)
      @gestures << gz
      gz
    end

    # 状態リセット (シーン遷移・メニュー開閉時など)
    def reset
      @mouse_touch = nil
      @work_touches.clear
      i = 0
      while i < @sticks.length
        @sticks[i].reset
        i += 1
      end
      i = 0
      while i < @buttons.length
        @buttons[i].reset
        i += 1
      end
    end

    # `mouse_input = true` 時に追跡中の擬似マウスタッチを消費済みにします（`Input.consume_mouse!` から内部的に呼ばれます）。
    # @api private
    def consume_mouse_touch!
      @mouse_touch.consume! if @mouse_touch
    end

    # 毎フレーム更新 (Input.__update_virtual_pad から自動呼び出し)
    # スティック・ボタン・ジェスチャーを評価し、結果を `Input` の仮想アクション／ベクトルへ注入します。
    def update
      return unless @enabled
      return unless Input.using_touch? || @mouse_input

      win_w = Window.width.to_f
      win_h = Window.height.to_f

      touches = collect_active_touches

      # 1. スティックの更新と移動・照準ベクトル合成
      move_vx = 0.0
      move_vy = 0.0
      move_moving = false

      aim_vx = 0.0
      aim_vy = 0.0
      aim_moving = false

      i = 0
      while i < @sticks.length
        st = @sticks[i]
        st.update(touches, win_w, win_h)
        if st.moving?
          if st.target == :aim || st.target == :right
            aim_vx += st.vx
            aim_vy += st.vy
            aim_moving = true
          else
            move_vx += st.vx
            move_vy += st.vy
            move_moving = true
          end
        end
        i += 1
      end

      if move_moving
        mag = Math.hypot(move_vx, move_vy)
        if mag > 1.0
          move_vx /= mag
          move_vy /= mag
        end
        Input.inject_vector(move_vx, move_vy)
      end

      if aim_moving
        mag = Math.hypot(aim_vx, aim_vy)
        if mag > 1.0
          aim_vx /= mag
          aim_vy /= mag
        end
        Input.inject_right_vector(aim_vx, aim_vy)
      end

      # 2. ボタングループの更新 (ワイド判定 & 最寄りボタン吸着)
      update_buttons(touches, win_w, win_h)

      # 3. ジェスチャー領域の更新 (リリース時のタップ・フリック判定)
      i = 0
      while i < @gestures.length
        @gestures[i].update(touches, @sticks, (move_moving || aim_moving), win_w, win_h)
        i += 1
      end
    end

    # 描画 (Window.without_camera でスクリーン空間へ描画)
    # `enabled`・`visible` が `true` かつタッチ操作中（または `mouse_input = true`）のときに各要素を描画します。
    def draw
      return unless @enabled && @visible
      return unless Input.using_touch? || @mouse_input
      Window.without_camera { draw_elements }
    end

    private

    def draw_elements
      win_w = Window.width.to_f
      win_h = Window.height.to_f

      i = 0
      while i < @sticks.length
        @sticks[i].draw(win_w, win_h, @z)
        i += 1
      end

      i = 0
      while i < @buttons.length
        @buttons[i].draw(win_w, win_h, @z)
        i += 1
      end

      i = 0
      while i < @gestures.length
        @gestures[i].draw(win_w, win_h, @z)
        i += 1
      end
    end

    def collect_active_touches
      if Input.using_touch?
        @mouse_touch = nil
        return Input.touches
      end

      @work_touches.clear
      if @mouse_input
        if @mouse_touch && (@mouse_touch.released? || @mouse_touch.cancelled?)
          @mouse_touch = nil
        end

        mx = Input.mouse_x.to_f
        my = Input.mouse_y.to_f

        if Input.mouse_push?(:left) && !Window.pointer_captured?
          @mouse_touch = Touch.new(-1, mx, my)
        elsif @mouse_touch
          @mouse_touch.__step
          if Input.mouse_pressed?(:left)
            @mouse_touch.__update(mx, my)
          else
            @mouse_touch.__finish(true, mx, my)
          end
        end

        @work_touches << @mouse_touch if @mouse_touch
      else
        if @mouse_touch && @mouse_touch.active?
          @mouse_touch.__finish(false, @mouse_touch.x, @mouse_touch.y)
        end
        @mouse_touch = nil
      end

      @work_touches
    end

    def stick_claimed?(t)
      i = 0
      while i < @sticks.length
        return true if @sticks[i].touch == t
        i += 1
      end
      false
    end

    def update_buttons(touches, win_w, win_h)
      btn_len = @buttons.length
      return if btn_len == 0

      i = 0
      while i < btn_len
        btn = @buttons[i]
        t = btn.touch
        if t && t.active? && !t.cancelled?
          btn.pressed = true
        else
          btn.touch = nil
          btn.pressed = false
        end
        i += 1
      end

      ti = 0
      t_len = touches.length
      while ti < t_len
        t = touches[ti]
        if t.active? && !t.consumed? && !stick_claimed?(t)
          best_btn = nil
          best_dist = 999999.0

          bi = 0
          while bi < btn_len
            btn = @buttons[bi]
            if btn.touch.nil?
              bx = btn.screen_x(win_w)
              by = btn.screen_y(win_h)
              dist = Math.hypot(t.x - bx, t.y - by)
              if dist <= btn.eff_hit_radius(win_w, win_h) && dist < best_dist
                best_dist = dist
                best_btn = btn
              end
            end
            bi += 1
          end

          if best_btn
            best_btn.touch = t
            best_btn.pressed = true
            t.consume!
            Input.__release_mouse_touch!(t)
          end
        end
        ti += 1
      end

      i = 0
      while i < btn_len
        btn = @buttons[i]
        Input.inject_action(btn.action, 1.0) if btn.pressed
        i += 1
      end
    end
  end
end

VirtualPad = Zenoo::VirtualPad

module Zenoo
  module Input
    @virtual_pad = nil

    # 現在セットされている `VirtualPad` インスタンスを取得します。
    #
    # - 戻り値: `VirtualPad`, `nil`
    def self.virtual_pad
      @virtual_pad
    end

    # 画面上のタッチバーチャルパッドを設定します（`nil` で解除）。
    # セットしたパッドは毎フレーム自動で更新・描画され、アクションや移動ベクトルへ統合されます。
    #
    # - `pad` (`VirtualPad`, `nil`): 使用する `VirtualPad` インスタンス
    def self.virtual_pad=(pad)
      @virtual_pad.reset if @virtual_pad
      @virtual_pad = pad
      __clear_injected_inputs
    end
  end
end

Zenoo::Window.on_before_update do
  pad = Zenoo::Input.virtual_pad
  pad.update if pad && pad.enabled
end

Zenoo::Window.on_after_update do
  pad = Zenoo::Input.virtual_pad
  pad.draw if pad && pad.enabled && pad.visible && pad.auto_draw
end

Zenoo::Input.on_consume_mouse do
  pad = Zenoo::Input.virtual_pad
  pad.consume_mouse_touch! if pad
end

Zenoo::Input.on_cancel_touches do
  pad = Zenoo::Input.virtual_pad
  pad.reset if pad
end
