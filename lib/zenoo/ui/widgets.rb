# frozen_string_literal: true

module Zenoo
  module UI
    # Spinel AOT で Float/RbVal の .clamp が未定義になるケースを避ける型明示ヘルパー
    # @api private
    def self.clamp_f(val, min_val, max_val)
      v = val.to_f
      lo = min_val.to_f
      hi = max_val.to_f
      return lo if v < lo
      return hi if v > hi
      v
    end

    # @api private
    def self.clamp_i(val, min_val, max_val)
      v = val.to_i
      lo = min_val.to_i
      hi = max_val.to_i
      return lo if v < lo
      return hi if v > hi
      v
    end

    # 水平区切り線
    class Divider < Widget
      def color; @line_color; end         # 区切り線の色 (`nil` の場合は `theme.border_normal`)
      def color=(v); @line_color = v; end # 区切り線の色を設定します

      def initialize(x = 0.0, y = 0.0, width: 200.0, height: 8.0, color: nil, **opts)
        @line_color = color
        super(x, y, width: width, height: height, interactive: false, **opts)
      end

      # @api private
      def draw_self
        th = theme
        ry = (screen_top + screen_height * 0.5).floor
        ui_draw_rect(screen_left, ry, screen_width, 1.0, color: @line_color || th.border_normal)
      end
    end

    # レイアウト余白調整用スペーサ
    class Spacer < Widget
      def initialize(size = 8.0, flex: nil, **opts)
        s = size.to_f
        super(0.0, 0.0, width: s, height: s, flex: flex, interactive: false, **opts)
      end
    end

    # 画像表示ウィジェット
    class ImageBox < Widget
      def fit; @fit; end                     # 画像のフィットモード (`:contain`, `:stretch`, `:center`)
      def fit=(v); @fit = v; end             # 画像のフィットモードを設定します
      def bg_color; @bg_color; end           # 背景色 (`nil` で背景描画なし)
      def bg_color=(v); @bg_color = v; end   # 背景色を設定します
      def border_color; @border_color; end   # 枠線色 (`nil` で枠線なし)
      def border_color=(v); @border_color = v; end # 枠線色を設定します
      def border_width; @border_width; end   # 枠線の太さ（ピクセル）
      def border_width=(v); @border_width = v; end # 枠線の太さを設定します
      def radius; @radius; end               # 角丸半径（ピクセル）
      def radius=(v); @radius = v; end       # 角丸半径を設定します
      def tint; @tint; end                   # 画像の乗算ティント色 (`nil` の場合は `:white`)
      def tint=(v); @tint = v; end           # 画像の乗算ティント色を設定します

      def initialize(image = nil, x = 0.0, y = 0.0, width: nil, height: nil,
                     fit: :contain, bg_color: nil, border_color: nil, border_width: 0.0, radius: 4.0,
                     tint: nil, interactive: false, **opts)
        @source_image = image
        @fit          = fit
        @bg_color     = bg_color
        @border_color = border_color
        @border_width = border_width.to_f
        @radius       = radius.to_f
        @tint         = tint
        w = width ? width.to_f : (image ? image.width.to_f : 64.0)
        h = height ? height.to_f : (image ? image.height.to_f : 64.0)
        super(x, y, width: w, height: h, interactive: interactive, **opts)
      end

      def image = @source_image
      def image=(val)
        @source_image = val
      end
      # @api private
      def collider_radius = @radius

      # @api private
      def draw_self
        rx = screen_left
        ry = screen_top
        rw = screen_width
        rh = screen_height
        has_border = !@border_color.nil? && @border_width > 0.0
        bw = has_border ? @border_width : 0.0

        if @bg_color
          ui_draw_rect(rx, ry, rw, rh, radius: @radius, color: @bg_color)
        end

        if (img = @source_image)
          iw = img.width.to_f
          ih = img.height.to_f
          ix = rx + bw
          iy = ry + bw
          ax_w = [rw - bw * 2.0, 0.0].max
          ax_h = [rh - bw * 2.0, 0.0].max
          if iw > 0.0 && ih > 0.0 && ax_w > 0.0 && ax_h > 0.0
            case @fit
            when :stretch
              dw = ax_w; dh = ax_h; dx = ix; dy = iy
            when :center
              dw = iw * world_scale_x
              dh = ih * world_scale_y
              dx = ix + (ax_w - dw) * 0.5
              dy = iy + (ax_h - dh) * 0.5
            else # :contain
              sc = [ax_w / iw, ax_h / ih].min
              dw = iw * sc
              dh = ih * sc
              dx = ix + (ax_w - dw) * 0.5
              dy = iy + (ax_h - dh) * 0.5
            end

            inner_rad = [@radius - bw, 0.0].max
            img_rad = (@fit == :stretch) ? inner_rad : [inner_rad, dw * 0.5, dh * 0.5].min
            if @fit == :center && (dw > ax_w || dh > ax_h)
              prev_ox, prev_oy = ui_push_clip(ix, iy, ax_w, ax_h)
              ui_draw_rect(dx, dy, dw, dh, radius: img_rad, color: @tint || :white, image: img)
              Zenoo::Window.pop_clip_scope(prev_ox, prev_oy)
            else
              ui_draw_rect(dx, dy, dw, dh, radius: img_rad, color: @tint || :white, image: img)
            end
          end
        end

        if has_border
          ui_draw_rect(rx, ry, rw, rh, radius: @radius, color: nil,
                       border_width: @border_width, border_color: @border_color)
        end
      end
    end

    # 単一行テキストラベル
    class Label < Widget
      def text; @text; end                 # 表示するテキスト文字列
      def color; @label_color; end         # テキスト色 (`nil` の場合は `theme.text_color`)
      def color=(v); @label_color = v; end # テキスト色を設定します

      def initialize(text = "", x = 0.0, y = 0.0, width: nil, height: nil, size: nil, color: nil, **opts)
        @text        = text.to_s
        @size        = size ? size.to_i : nil
        @label_color = color
        super(x, y, width: width, height: height, interactive: false, **opts)
      end

      def text=(v)
        s = v.to_s
        return if @text == s
        @text = s
        @parent.mark_layout_dirty! if @width.nil? && @parent.is_a?(Widget)
      end

      def font_size = @size || theme.font_size
      def width     = @width || ui_font.text_width(@text, font_size)
      def height    = @height || (font_size + 4.0)

      # @api private
      def draw_self
        return if @text.empty?
        th = theme
        ui_draw_text(screen_left, screen_top + screen_height * 0.5, @text,
                     size: font_size, color: @label_color || th.text_color, valign: :center)
      end
    end

    # プッシュボタン
    class Button < Widget
      include Clickable
      include Focusable
      def label; @label; end         # ボタン中央に表示するラベル文字列
      def label=(v); @label = v; end # ボタンのラベル文字列を設定します
      def active; @active; end       # アクティブ（強調選択）状態かどうか (`Boolean`)
      def active=(v); @active = v; end # アクティブ状態を設定します

      def initialize(label = "Button", x = 0.0, y = 0.0, width: 120.0, height: nil, active: false, **opts, &block)
        @label  = label.to_s
        @active = !!active
        super(x, y, width: width, height: height, **opts)
        on_click(&block) if block
      end

      def active? = !!@active
      # @api private
      def collider_radius = theme.radius
      # @api private
      def on_ui_accept = (trigger_click!; true)

      # @api private
      def draw_self
        th = theme
        bg = if pressed?
               th.bg_active
             elsif active?
               hovered? ? th.accent_hover : th.accent_color
             elsif hovered?
               th.bg_hover
             else
               th.bg_normal
             end
        bd = (hovered? || active?) ? th.border_hover : th.border_normal
        py = pressed? ? 1.0 : 0.0
        ang = world_angle
        lx = screen_left
        ty = screen_top
        rw = screen_width
        rh = screen_height
        ui_draw_rect(lx, ty, rw, rh,
                     radius: th.radius, color: bg, border_width: 1.0, border_color: bd,
                     angle: ang, pivot: [@pivot_x, @pivot_y])
        cx = lx + rw * 0.5
        cy = ty + rh * 0.5 + py
        if ang != 0.0 && (@pivot_x != 0.5 || @pivot_y != 0.5)
          pv_x = world_pivot_x
          pv_y = world_pivot_y
          rad = ang * (Math::PI / 180.0)
          cos_a = Math.cos(rad)
          sin_a = Math.sin(rad)
          dx = cx - pv_x
          dy = cy - pv_y
          cx = pv_x + dx * cos_a - dy * sin_a
          cy = pv_y + dx * sin_a + dy * cos_a
        end
        ui_draw_text(cx, cy, @label, size: th.font_size, color: th.text_color, align: :center, valign: :center)
        draw_focus_ring(lx, ty, rw, rh, radius: th.radius) if focused?
      end
    end

    # トグル系ウィジェットの共通基底
    class ToggleBase < Widget
      include Clickable
      include Focusable
      def label; @label; end         # トグル横に表示するラベル文字列
      def label=(v); @label = v; end # ラベル文字列を設定します
      def checked; @checked; end     # 現在の ON/OFF チェック状態 (`Boolean`)

      def initialize(label = "", checked = false, x = 0.0, y = 0.0, width: 200.0, height: nil, **opts, &block)
        @label   = label.to_s
        @checked = !!checked
        @on_change_proc = block
        super(x, y, width: width, height: height, **opts)
      end

      def checked? = @checked
      def checked=(val)
        @checked = !!val
      end
      def on_change(&block) = (@on_change_proc = block; self)
      # @api private
      def on_ui_accept = (trigger_click!; true)

      # @api private
      def trigger_click!
        self.checked = !@checked
        @on_change_proc&.call(@checked)
        super
      end
    end

    # 四角チェックボックス
    class Checkbox < ToggleBase
      # @api private
      def draw_self
        th = theme
        lx = screen_left
        sy = world_scale_y
        box_sz = (th.font_size + 3).to_f * sy
        ty = screen_top + (screen_height - box_sz) * 0.5
        rad = [th.radius, 4.0].min
        bd = hovered? ? th.border_hover : (@checked ? th.accent_color : th.border_normal)
        bg = hovered? ? th.bg_hover : th.track_bg
        ui_draw_rect(lx, ty, box_sz, box_sz, radius: rad, color: bg, border_width: 1.0, border_color: bd)
        if @checked
          pad = 3.5 * sy
          inner_sz = [box_sz - pad * 2.0, 2.0].max
          ui_draw_rect(lx + pad, ty + pad, inner_sz, inner_sz, radius: [rad - 1.5, 1.5].max, color: th.accent_color)
        end
        unless @label.empty?
          ui_draw_text(lx + box_sz + 7.0, screen_top + screen_height * 0.5, @label, size: th.font_size, color: th.text_color, valign: :center)
        end
        draw_focus_ring(lx, ty, box_sz, box_sz, radius: rad) if focused?
      end
    end

    # 丸ツマミが左右にスライドするトグルスイッチ
    class Switch < ToggleBase
      def initialize(label = "", checked = false, x = 0.0, y = 0.0, width: 200.0, height: nil, **opts, &block)
        super
        @knob_t = @checked ? 1.0 : 0.0
      end

      def update
        target = @checked ? 1.0 : 0.0
        diff = target - @knob_t
        if diff.abs <= 0.01
          @knob_t = target
        else
          @knob_t += diff * 0.28
        end
        super
      end

      # @api private
      def draw_self
        th = theme
        lx = screen_left
        sx = world_scale_x
        sy = world_scale_y
        sw_h = (th.font_size + 5).to_f * sy
        sw_w = (sw_h * 1.85).round.to_f
        ty = screen_top + (screen_height - sw_h) * 0.5
        rad = sw_h * 0.5

        off_c = th.track_bg
        on_c  = hovered? ? th.accent_hover : th.accent_color
        bg = [
          (off_c[0] + (on_c[0] - off_c[0]) * @knob_t).round,
          (off_c[1] + (on_c[1] - off_c[1]) * @knob_t).round,
          (off_c[2] + (on_c[2] - off_c[2]) * @knob_t).round
        ]
        bd = hovered? ? th.border_hover : (@checked ? th.accent_color : th.border_normal)
        ui_draw_rect(lx, ty, sw_w, sw_h, radius: rad, color: bg, border_width: 1.0, border_color: bd)

        knob_r = [rad - 3.0 * sy, 3.0].max
        knob_x = lx + rad + @knob_t * (sw_w - sw_h)
        knob_col = @checked ? [255, 255, 255] : (hovered? ? th.text_color : th.text_muted)
        ui_draw_circle(knob_x, ty + rad, knob_r, color: knob_col)

        unless @label.empty?
          ui_draw_text(lx + sw_w + 8.0 * sx, screen_top + screen_height * 0.5, @label,
                       size: th.font_size, color: th.text_color, valign: :center)
        end
        draw_focus_ring(lx, ty, sw_w, sw_h, radius: rad) if focused?
      end
    end

    # 同一ステージ内のグループ排他選択ラジオボタン
    class RadioButton < Widget
      include Clickable
      include Focusable
      def label; @label; end           # ラジオボタン横に表示するラベル文字列
      def label=(v); @label = v; end   # ラベル文字列を設定します
      def checked; @checked; end       # 現在選択されているかどうか (`Boolean`)
      def checked=(v); @checked = v; end # 選択状態を設定します
      def group; @group; end           # 排他制御を行うグループ識別子 (`Symbol | Object | nil`)
      def group=(v); @group = v; end   # グループ識別子を設定します
      def value; @value; end           # 選択時にコールバックへ渡される値 (`Object | nil`)
      def value=(v); @value = v; end   # 選択時の値を設定します

      def initialize(label = "", checked = false, x = 0.0, y = 0.0, width: nil, height: nil,
                     group: nil, value: nil, **opts, &block)
        @label   = label.to_s
        @checked = !!checked
        @group   = group
        @value   = value
        @on_change_proc = block
        super(x, y, width: width || 120.0, height: height, **opts)
        if width.nil?
          tw = @label.empty? ? 0.0 : ui_font.text_width(@label, theme.font_size)
          self.width = 24.0 + tw + 8.0
        end
      end

      def checked? = @checked
      def on_change(&block) = (@on_change_proc = block; self)
      # @api private
      def on_ui_accept = (trigger_click!; true)

      # @api private
      def trigger_click!
        unless @checked
          scope_root = (!@group.nil? && (st = stage)) ? st : @parent
          clear_group_siblings(scope_root) if scope_root
          @checked = true
          @on_change_proc&.call(@value.nil? ? true : @value)
        end
        super
      end

      # @api private
      def draw_self
        th = theme
        sy = world_scale_y
        r = [((th.font_size + 2) * 0.5).round.to_f, 7.0].max * sy
        cx = screen_left + r + 1.0
        cy = screen_top + screen_height * 0.5

        bd = hovered? ? th.border_hover : (@checked ? th.accent_color : th.border_normal)
        bg = hovered? ? th.bg_hover : th.track_bg
        ui_draw_circle(cx, cy, r, color: bg, border_width: 1.0, border_color: bd)
        ui_draw_circle(cx, cy, r * 0.5, color: th.accent_color) if @checked
        ui_draw_circle(cx, cy, r + 2.5, border_width: 1.5, border_color: th.accent_hover) if focused?

        unless @label.empty?
          ui_draw_text(screen_left + r * 2.0 + 7.0, cy, @label,
                       size: th.font_size, color: th.text_color, valign: :center)
        end
      end

      private

      def clear_group_siblings(node)
        ch = node.children
        return unless ch
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          if c.is_a?(RadioButton) && !c.equal?(self) && c.group == @group
            c.checked = false
          elsif !@group.nil? && c.children
            clear_group_siblings(c)
          end
          i += 1
        end
      end
    end

    # 進行状況バー
    class ProgressBar < Widget
      def min; @min; end                         # 最小値
      def min=(v); @min = v; end                 # 最小値を設定します
      def max; @max; end                         # 最大値
      def max=(v); @max = v; end                 # 最大値を設定します
      def label; @label; end                     # 中央に表示するカスタムラベル (`nil` の場合はパーセント表示)
      def label=(v); @label = v; end             # カスタムラベルを設定します
      def fill_color; @fill_color; end           # 進捗バーの塗りつぶし色 (`nil` の場合は `theme.accent_color`)
      def fill_color=(v); @fill_color = v; end   # 進捗バーの塗りつぶし色を設定します
      def bg_color; @bg_color; end               # トラック背景色 (`nil` の場合は `theme.track_bg`)
      def bg_color=(v); @bg_color = v; end       # トラック背景色を設定します
      def show_percentage; @show_percentage; end # `label` 未設定時にパーセント表示を行うか (`Boolean`)
      def show_percentage=(v); @show_percentage = v; end # パーセント表示の有無を設定します
      def value; @value; end                     # 現在の進捗値

      def initialize(value = 0.0, min = 0.0, max = 1.0, x = 0.0, y = 0.0, width: 220.0, height: nil,
                     label: nil, show_percentage: true, fill_color: nil, bg_color: nil, **opts)
        @value           = value.to_f
        @min             = min.to_f
        @max             = max.to_f
        @label           = label
        @show_percentage = show_percentage
        @fill_color      = fill_color
        @bg_color        = bg_color
        super(x, y, width: width, height: height, interactive: false, **opts)
      end

      def value=(v)
        @value = v.to_f
      end

      def ratio
        span = @max - @min
        return 0.0 if span <= 0.00001
        UI.clamp_f((@value - @min) / span, 0.0, 1.0)
      end

      # @api private
      def draw_self
        th = theme
        rx = screen_left
        ry = screen_top
        rw = screen_width
        rh = screen_height
        rad = th.radius

        ui_draw_rect(rx, ry, rw, rh, radius: rad, color: @bg_color || th.track_bg,
                     border_width: 1.0, border_color: th.track_border)

        r = ratio
        fw = (rw - 2.0) * r
        if fw > 1.0
          ui_draw_rect(rx + 1.0, ry + 1.0, fw, [rh - 2.0, 1.0].max,
                       radius: [rad - 1.0, 1.0].max, color: @fill_color || th.accent_color)
        end

        txt = if @label
                @label.to_s
              elsif @show_percentage
                "#{(r * 100.0).round}%"
              else
                nil
              end
        if txt && !txt.empty?
          ui_draw_text(rx + rw * 0.5, ry + rh * 0.5, txt,
                       size: [th.font_size - 1, 10].max, color: th.text_color, align: :center, valign: :center)
        end
      end
    end

    # スライダー共通基底
    class SliderBase < Widget
      include Draggable
      include Focusable
      def step; @step; end         # 値の刻み幅 (`nil` で連続値)
      def step=(v); @step = v; end # 値の刻み幅を設定します
      def value; @value; end       # 現在の値
      def min; @min; end           # 最小値
      def max; @max; end           # 最大値

      def initialize(label = "", value = 0.0, min = 0.0, max = 100.0, x = 0.0, y = 0.0,
                     width: 220.0, height: nil, step: nil, format: nil, unit: "", **opts, &block)
        @label          = label.to_s
        @min            = min.to_f
        @max            = max.to_f
        @step           = (step && step.to_f > 0.0) ? step.to_f : nil
        @value          = snap_value(UI.clamp_f(value, @min, @max))
        @format         = format
        @unit           = unit.to_s
        @on_change_proc = block
        super(x, y, width: width, height: height, **opts)
        self.drag_target = nil
      end

      # @api private
      def set_default_collider
        ox, oy, tw, th_b, rad = track_local_bounds
        set_collider(:rect, width: tw, height: th_b,
                     offset_x: ox + tw * 0.5, offset_y: oy + th_b * 0.5,
                     at: :top_left, radius: rad)
      end

      # @api private
      def sync_collider_shape
        col = @collider_shape
        return unless col && col.shape_type == Collision::TYPE_RECT
        ox, oy, tw, th_b, rad = track_local_bounds
        col.width = tw
        col.height = th_b
        col.offset_x = ox + tw * 0.5
        col.offset_y = oy + th_b * 0.5
        col.radius = rad
      end

      # @api private
      def cursor_shape = :hand
      def on_change(&block) = (@on_change_proc = block; self)

      def value=(v)
        @value = snap_value(UI.clamp_f(v, @min, @max))
      end

      # @api private
      def on_ui_step(dx, _dy)
        return false if dx == 0
        delta = @step || ((@max - @min) * 0.05)
        set_value_from_user(@value + dx * delta)
        true
      end

      # @api private
      def on_pointer_down(mx, my)
        super
        update_value_from_x(mx)
      end

      # @api private
      def on_pointer_drag(mx, my)
        super
        update_value_from_x(mx) if dragging?
      end

      private

      def set_value_from_user(v)
        nv = snap_value(UI.clamp_f(v, @min, @max))
        if nv != @value
          @value = nv
          @on_change_proc&.call(@value)
        end
      end

      def snap_value(v)
        return v unless @step && @step > 0.0
        steps = ((v - @min) / @step).round
        snapped = (@min + steps * @step).round(6)
        UI.clamp_f(snapped, @min, @max)
      end

      def value_ratio
        (@max > @min) ? (@value - @min) / (@max - @min) : 0.0
      end

      def format_value
        s = @format ? sprintf(@format, @value) : sprintf("%.2f", @value).sub(/\.?0+$/, "")
        s = "0" if s == "-0"
        @unit.empty? ? s : "#{s}#{@unit}"
      end

      def track_rect_bounds
        ox, _oy, tw, _bh, _rad = track_local_bounds
        sx = world_scale_x
        [screen_left + ox * sx, tw * sx]
      end

      def update_value_from_x(mx)
        tx, tw = track_rect_bounds
        ratio = UI.clamp_f((mx - tx) / [tw, 1.0].max, 0.0, 1.0)
        set_value_from_user(@min + (@max - @min) * ratio)
      end
    end

    # 1段インライン型スライダー
    class Slider < SliderBase
      def initialize(label = "", value = 0.0, min = 0.0, max = 100.0, x = 0.0, y = 0.0,
                     width: 220.0, height: nil, label_width: nil, step: nil, format: nil, unit: "", **opts, &block)
        @label_width = label_width ? label_width.to_f : nil
        super(label, value, min, max, x, y, width: width, height: height, step: step, format: format, unit: unit, **opts, &block)
      end

      # @api private
      def track_local_bounds
        th = theme
        rw = width
        rh = height
        ox = @label.empty? ? 0.0 : [(@label_width || 110.0), rw * 0.48].min
        tw = [rw - ox, 1.0].max
        bar_y = 2.0
        bar_h = [rh - 4.0, 12.0].max
        [ox, bar_y, tw, bar_h, th.radius]
      end

      # @api private
      def draw_self
        th = theme
        lx = screen_left
        ty = screen_top
        rh = screen_height
        ox, bar_y_off, tw, bar_h, rad = track_local_bounds
        sx = world_scale_x
        sy = world_scale_y
        tx = lx + ox * sx
        tw_s = tw * sx
        bar_y = ty + bar_y_off * sy
        bar_h_s = bar_h * sy
        ratio = value_ratio
        val_str = format_value

        unless @label.empty?
          ui_draw_text(lx, ty + rh * 0.5, @label, size: th.font_size, color: th.text_muted, valign: :center)
        end

        bd = (hovered? || dragging?) ? th.border_hover : th.track_border
        ui_draw_rect(tx, bar_y, tw_s, bar_h_s, radius: rad, color: th.track_bg, border_width: 1.0, border_color: bd)

        fill_w = tw_s * ratio
        if fill_w > 1.0
          fill_col = (hovered? || dragging?) ? th.accent_hover : th.accent_color
          ui_draw_rect(tx, bar_y, fill_w, bar_h_s, radius: rad, color: fill_col)
        end

        if tw_s > 8.0
          kx = UI.clamp_f(tx + fill_w, tx + 2.0, tx + tw_s - 2.0)
          ui_draw_line(kx, bar_y + 2.0, kx, bar_y + bar_h_s - 2.0, color: [245, 250, 255, 220], width: 2.0)
        end

        ui_draw_text(tx + tw_s - 6.0, ty + rh * 0.5, val_str,
                     size: [th.font_size - 1, 10].max, color: th.text_color, align: :right, valign: :center)
        draw_focus_ring(tx, bar_y, tw_s, bar_h_s, radius: rad) if focused?
      end
    end

    # 2段スタック型スライダー
    class StackedSlider < SliderBase
      def height
        @height || (theme.control_height + 6.0)
      end

      # @api private
      def track_local_bounds
        th = theme
        bar_y = th.font_size + 2.0
        [0.0, bar_y, [width, 1.0].max, 17.0, 4.0]
      end

      # @api private
      def draw_self
        th = theme
        lx = screen_left
        ty = screen_top
        rw = screen_width
        sy = world_scale_y
        ratio = value_ratio
        val_str = format_value

        ui_draw_text(lx, ty, @label, size: th.font_size - 1, color: th.text_color)
        ui_draw_text(lx + rw, ty, val_str, size: th.font_size - 1, color: th.accent_hover, align: :right)

        track_y = ty + (th.font_size + 7.0) * sy
        bar_h = 7.0 * sy
        ui_draw_rect(lx, track_y, rw, bar_h, radius: 3.5, color: th.track_bg, border_width: 1, border_color: th.track_border)
        ui_draw_rect(lx, track_y, rw * ratio, bar_h, radius: 3.5, color: th.accent_color)
        knob_col = (hovered? || dragging?) ? th.accent_hover : th.text_color
        ui_draw_circle(lx + rw * ratio, track_y + bar_h * 0.5, 6.5 * sy, color: knob_col)
        draw_focus_ring(lx, track_y - 2.0, rw, bar_h + 4.0, radius: 4.0) if focused?
      end
    end

    # [-] / [+] ボタン付き数値ステッパー
    class Spinner < Widget
      include Focusable
      def label; @label; end           # ラベル文字列
      def label=(v); @label = v; end   # ラベル文字列を設定します
      def min; @min; end               # 最小値 (`nil` で下限なし)
      def min=(v); @min = v; end       # 最小値を設定します
      def max; @max; end               # 最大値 (`nil` で上限なし)
      def max=(v); @max = v; end       # 最大値を設定します
      def step; @step; end             # `[-]` / `[+]` クリック時の増減量
      def step=(v); @step = v; end     # 増減量を設定します
      def format; @format; end         # 値表示用の `sprintf` フォーマット (`nil` で自動)
      def format=(v); @format = v; end # 表示フォーマットを設定します
      def value; @value; end           # 現在の数値

      def initialize(label = "", value = 0, x = 0.0, y = 0.0, min: nil, max: nil, step: 1,
                     width: 220.0, height: nil, label_width: nil, format: nil, **opts, &block)
        @label          = label.to_s
        @min            = min
        @max            = max
        @step           = step
        @label_width    = label_width ? label_width.to_f : nil
        @format         = format
        @value          = clamp_val(value)
        @hover_part     = nil
        @on_change_proc = block
        super(x, y, width: width, height: height, **opts)
      end

      # @api private
      def cursor_shape = @hover_part ? :hand : :arrow
      def on_change(&block) = (@on_change_proc = block; self)

      def value=(val)
        @value = clamp_val(val)
      end

      # @api private
      def on_ui_step(dx, _dy)
        return false if dx == 0
        set_value_from_user(@value + dx * @step)
        true
      end

      # @api private
      def set_default_collider
        ox, oy, cw, ch, rad = ctrl_local_bounds
        set_collider(:rect, width: cw, height: ch,
                     offset_x: ox + cw * 0.5, offset_y: oy + ch * 0.5,
                     at: :top_left, radius: rad)
      end

      # @api private
      def sync_collider_shape
        col = @collider_shape
        return unless col && col.shape_type == Collision::TYPE_RECT
        ox, oy, cw, ch, rad = ctrl_local_bounds
        col.width = cw
        col.height = ch
        col.offset_x = ox + cw * 0.5
        col.offset_y = oy + ch * 0.5
        col.radius = rad
      end

      # @api private
      def on_pointer_move(mx, _my)
        @hover_part = hit_part(mx)
      end

      # @api private
      def on_pointer_leave
        @hover_part = nil
      end

      # @api private
      def on_pointer_down(mx, _my)
        super
        part = hit_part(mx)
        if part == :minus
          set_value_from_user(@value - @step)
        elsif part == :plus
          set_value_from_user(@value + @step)
        end
      end

      # @api private
      def draw_self
        th = theme
        lx = screen_left
        ty = screen_top
        rh = screen_height

        unless @label.empty?
          ui_draw_text(lx, ty + rh * 0.5, @label, size: th.font_size, color: th.text_muted, valign: :center)
        end

        cx, _cw, btn_w, minus_x, plus_x, val_x, val_w = ctrl_screen_layout
        rad = th.radius

        ui_draw_rect(val_x, ty, val_w, rh, radius: [rad - 1.0, 2.0].max,
                     color: th.track_bg, border_width: 1.0, border_color: th.track_border)
        fmt = @format || (@value.is_a?(Float) ? "%.2f" : "%d")
        val_str = sprintf(fmt, @value)
        ui_draw_text(val_x + val_w * 0.5, ty + rh * 0.5, val_str,
                     size: th.font_size, color: th.text_color, align: :center, valign: :center)

        draw_step_button(th, minus_x, ty, btn_w, rh, rad, "-", @hover_part == :minus)
        draw_step_button(th, plus_x,  ty, btn_w, rh, rad, "+", @hover_part == :plus)
        draw_focus_ring(cx, ty, plus_x + btn_w - cx, rh, radius: rad) if focused?
      end

      private

      def set_value_from_user(val)
        nv = clamp_val(val)
        if nv != @value
          @value = nv
          @on_change_proc&.call(@value)
        end
      end

      def clamp_val(val)
        v = val
        v = @min if @min && v < @min
        v = @max if @max && v > @max
        v
      end

      def ctrl_local_bounds
        th = theme
        rw = width
        ox = @label.empty? ? 0.0 : [(@label_width || 110.0), rw * 0.48].min
        [ox, 0.0, [rw - ox, 1.0].max, height, th.radius]
      end

      def ctrl_screen_layout
        ox, _oy, cw, _ch, = ctrl_local_bounds
        sx = world_scale_x
        cx = screen_left + ox * sx
        cw_s = cw * sx
        rh_s = screen_height
        btn_w = [rh_s, cw_s * 0.28, 26.0 * sx].min
        minus_x = cx
        plus_x  = cx + cw_s - btn_w
        val_x   = cx + btn_w + 2.0
        val_w   = [cw_s - btn_w * 2.0 - 4.0, 4.0].max
        [cx, cw_s, btn_w, minus_x, plus_x, val_x, val_w]
      end

      def hit_part(mx)
        _cx, _cw, btn_w, minus_x, plus_x, = ctrl_screen_layout
        if mx >= minus_x && mx <= minus_x + btn_w
          :minus
        elsif mx >= plus_x && mx <= plus_x + btn_w
          :plus
        else
          nil
        end
      end

      def draw_step_button(th, bx, by, bw, bh, rad, glyph, hov)
        ui_draw_rect(bx, by, bw, bh, radius: rad,
                     color: hov ? th.bg_hover : th.bg_normal,
                     border_width: 1.0, border_color: hov ? th.border_hover : th.border_normal)
        ui_draw_text(bx + bw * 0.5, by + bh * 0.5, glyph,
                     size: th.font_size, color: hov ? [255, 255, 255] : th.text_color,
                     align: :center, valign: :center)
      end
    end

    # ポップアップ選択リスト付きドロップダウン
    class Dropdown < Widget
      include Focusable
      def label; @label; end                 # ラベル文字列
      def label=(v); @label = v; end         # ラベル文字列を設定します
      def items; @items; end                 # 選択肢文字列の配列 (`Array<String>`)
      def selected_index; @selected_index; end # 現在選択中のインデックス (`-1` で未選択)
      def popup_collider; @popup_collider; end # @api private 展開中ポップアップの当たり判定用コライダー (`Collision::Rect`)

      def initialize(items = [], selected_index = 0, x = 0.0, y = 0.0,
                     width: 200.0, height: nil, label: "", max_items: 8, **opts, &block)
        @items          = items.map(&:to_s)
        @selected_index = (@items.empty? || selected_index.nil? || selected_index.to_i < 0) ? -1 : UI.clamp_i(selected_index, 0, @items.length - 1)
        @label          = label.to_s
        @max_items      = [max_items.to_i, 1].max
        @hover_item_idx = nil
        @scroll_index   = 0
        @on_change_proc = block
        @popup_collider = Collision::Rect.new(0.0, 0.0, 100.0, 20.0, anchor: :top_left, pivot: :center)
        super(x, y, width: width, height: height, **opts)
      end

      # @api private
      def cursor_shape       = :hand
      # @api private
      def popup_cursor_shape = :hand
      # @api private
      def collider_radius    = theme.radius
      def on_change(&block)  = (@on_change_proc = block; self)
      def selected_item      = (@selected_index >= 0) ? @items[@selected_index] : nil

      # @api private
      def open_popup!
        return self if @items.empty?
        super
      end

      def items=(val)
        @items = val.map(&:to_s)
        if @items.empty?
          @selected_index = -1
        elsif @selected_index >= @items.length
          @selected_index = @items.length - 1
        end
        clamp_scroll!
      end

      def selected_index=(idx)
        if idx.nil? || idx.to_i < 0 || @items.empty?
          @selected_index = -1
        else
          @selected_index = UI.clamp_i(idx, 0, @items.length - 1)
        end
      end

      # @api private
      def on_pointer_down(_mx, _my)
        super
        popup_open? ? close_popup! : open_popup! unless @items.empty?
      end

      # @api private
      def on_ui_accept
        return false if @items.empty?
        if popup_open?
          @hover_item_idx = @selected_index if @hover_item_idx.nil? && @selected_index >= 0
          idx = @hover_item_idx
          if idx && idx >= 0 && idx < @items.length
            old = @selected_index
            @selected_index = idx
            close_popup!
            @on_change_proc&.call(@selected_index, selected_item) if @selected_index != old
          else
            close_popup!
          end
        else
          open_popup!
          @hover_item_idx = @selected_index >= 0 ? @selected_index : 0
        end
        true
      end

      # @api private
      def on_ui_cancel
        return false unless popup_open?
        close_popup!
        true
      end

      # @api private
      def on_ui_step(_dx, dy)
        return false unless popup_open? && dy != 0 && !@items.empty?
        base = @hover_item_idx.nil? ? (@selected_index >= 0 ? @selected_index : 0) : @hover_item_idx
        ni = UI.clamp_i(base + dy, 0, @items.length - 1)
        @hover_item_idx = ni
        if ni < @scroll_index
          @scroll_index = ni
        elsif ni >= @scroll_index + @max_items
          @scroll_index = ni - @max_items + 1
        end
        clamp_scroll!
        true
      end

      # @api private
      def on_popup_open
        @hover_item_idx = nil
        ensure_selected_visible
        compute_popup_layout
      end

      # @api private
      def on_popup_close
        @hover_item_idx = nil
      end

      # @api private
      def hit_test_popup?(mx, my)
        return false if @items.empty?
        compute_popup_layout
        Collision.check(UI.point_collider(mx, my), @popup_collider)
      end

      # @api private
      def on_popup_move(mx, my)
        unless hit_test_popup?(mx, my)
          @hover_item_idx = nil
          return
        end
        _px, py, _pw, _ph, item_h, pad, vis_count = compute_popup_layout
        row = ((my - (py + pad)) / item_h).floor
        if row >= 0 && row < vis_count
          idx = @scroll_index + row
          @hover_item_idx = (idx < @items.length) ? idx : nil
        else
          @hover_item_idx = nil
        end
      end

      # @api private
      def on_popup_wheel(dy)
        max_scroll = [@items.length - @max_items, 0].max
        return false if max_scroll <= 0
        @scroll_index = UI.clamp_i(@scroll_index + (dy > 0.0 ? -1 : 1), 0, max_scroll)
        true
      end

      # @api private
      def on_popup_down(mx, my)
        on_popup_move(mx, my)
        return unless @hover_item_idx
        old = @selected_index
        @selected_index = @hover_item_idx
        close_popup!
        @on_change_proc&.call(@selected_index, selected_item) if @selected_index != old
      end

      # @api private
      def draw_self
        th = theme
        rx = screen_left
        ry = screen_top
        rw = screen_width
        rh = screen_height
        is_open = popup_open?

        bg = (hovered? || is_open) ? th.bg_hover : th.bg_normal
        bd = is_open ? th.accent_color : (hovered? ? th.border_hover : th.border_normal)
        ui_draw_rect(rx, ry, rw, rh, radius: th.radius, color: bg, border_width: 1.0, border_color: bd)

        tx = rx + 8.0
        ty = ry + rh * 0.5
        sel_str = (selected_item || "").to_s
        if @label.empty?
          ui_draw_text(tx, ty, sel_str, size: th.font_size, color: th.text_color, valign: :center) unless sel_str.empty?
        else
          prefix = "#{@label}: "
          ui_draw_text(tx, ty, prefix, size: th.font_size, color: th.text_muted, valign: :center)
          pw = ui_font.text_width(prefix, th.font_size)
          ui_draw_text(tx + pw, ty, sel_str, size: th.font_size, color: th.text_color, valign: :center) unless sel_str.empty?
        end

        ax = rx + rw - 14.0
        ay = ty
        acol = (hovered? || is_open) ? th.accent_hover : th.text_muted
        if is_open
          ui_draw_triangle(ax, ay + 2.5, ax + 8.0, ay + 2.5, ax + 4.0, ay - 2.5, color: acol)
        else
          ui_draw_triangle(ax, ay - 2.5, ax + 8.0, ay - 2.5, ax + 4.0, ay + 2.5, color: acol)
        end
        draw_focus_ring(rx, ry, rw, rh, radius: th.radius) if focused?
      end

      # @api private
      def draw_popup
        return if @items.empty?
        th = theme
        px, py, pw, ph, item_h, pad, vis_count = compute_popup_layout
        pop_z = ui_z + 9000.0

        ui_draw_rect(px, py, pw, ph,
                     radius: th.radius + 1.0, color: th.win_bg,
                     border_width: 1.5, border_color: th.accent_color,
                     shadow_blur: 10.0, shadow_color: [0, 0, 0, 160], z: pop_z)

        has_scroll = @items.length > @max_items
        item_w = pw - pad * 2.0 - (has_scroll ? 7.0 : 0.0)
        row = 0
        while row < vis_count
          idx = @scroll_index + row
          break if idx >= @items.length
          iy = py + pad + row * item_h
          is_sel = (idx == @selected_index)
          is_hov = (idx == @hover_item_idx)

          if is_sel || is_hov
            col = is_hov ? th.bg_hover : th.bg_active
            ui_draw_rect(px + pad, iy, item_w, item_h, radius: [th.radius - 1.0, 2.0].max, color: col, z: pop_z + 1.0)
          end
          if is_sel
            ui_draw_rect(px + pad + 2.0, iy + 3.0, 3.0, item_h - 6.0, radius: 1.5, color: th.accent_color, z: pop_z + 2.0)
          end

          tcol = (is_sel || is_hov) ? [255, 255, 255] : th.text_color
          ui_draw_text(px + pad + 9.0, iy + item_h * 0.5, @items[idx],
                       size: th.font_size, color: tcol, valign: :center, z: pop_z + 2.0)
          row += 1
        end

        if has_scroll
          track_x = px + pw - pad - 4.0
          track_y = py + pad
          track_h = ph - pad * 2.0
          thumb_h = [track_h * (vis_count.to_f / @items.length), 14.0].max
          max_s = @items.length - @max_items
          ratio = max_s > 0 ? (@scroll_index.to_f / max_s) : 0.0
          thumb_y = track_y + (track_h - thumb_h) * ratio
          ui_draw_rect(track_x, thumb_y, 3.0, thumb_h, radius: 1.5, color: th.accent_color, z: pop_z + 2.0)
        end
      end

      private

      def clamp_scroll!
        max_s = [@items.length - @max_items, 0].max
        @scroll_index = UI.clamp_i(@scroll_index, 0, max_s)
      end

      def ensure_selected_visible
        return if @selected_index < 0
        if @selected_index < @scroll_index
          @scroll_index = @selected_index
        elsif @selected_index >= @scroll_index + @max_items
          @scroll_index = @selected_index - @max_items + 1
        end
        clamp_scroll!
      end

      def compute_popup_layout
        th = theme
        item_h = [th.control_height - 2.0, 20.0].max
        pad = 3.0
        vis_count = [@items.length, @max_items].min
        ph = vis_count * item_h + pad * 2.0
        pw = [screen_width, 110.0].max

        win_w = Zenoo::Window.width.to_f
        win_h = Zenoo::Window.height.to_f
        px = screen_left
        px = [px, win_w - pw - 4.0].min if win_w > 0.0
        px = 4.0 if px < 4.0

        below_y = screen_top + screen_height + 2.0
        above_y = screen_top - ph - 2.0
        py = (win_h > 0.0 && below_y + ph > win_h - 4.0 && above_y >= 4.0) ? above_y : below_y

        @popup_collider.x = px
        @popup_collider.y = py
        @popup_collider.width = pw
        @popup_collider.height = ph
        @popup_collider.radius = th.radius + 1.0
        @popup_collider.update_cache if @popup_collider.dirty?

        [px, py, pw, ph, item_h, pad, vis_count]
      end
    end

    # キャレット操作・範囲選択・クリップボード・IME座標同期対応テキストボックス
    class TextBox < Widget
      include Focusable
      def label; @label; end               # 左側に表示するラベル文字列
      def label=(v); @label = v; end       # ラベル文字列を設定します
      def placeholder; @placeholder; end   # 空欄時に表示するプレースホルダ文字列
      def placeholder=(v); @placeholder = v; end # プレースホルダ文字列を設定します
      def text; @text; end                 # 入力中のテキスト文字列
      def cursor_pos; @cursor_pos; end     # 現在のキャレット位置（文字インデックス）
      def max_length; @max_length; end     # 最大文字数制限 (`nil` で無制限)
      def password; @password; end         # パスワード伏字表示フラグ (`Boolean`)
      def password=(v); @password = !!v; end # パスワード伏字表示フラグを設定します
      def ime_text; @ime_text; end         # IME で変換中の未確定文字列

      def initialize(text = "", x = 0.0, y = 0.0, width: 220.0, height: nil,
                     label: "", label_width: nil, placeholder: "", max_length: nil, password: false, **opts, &block)
        @max_length        = (max_length && max_length.to_i > 0) ? max_length.to_i : nil
        @password          = !!password
        @text              = clamp_text_length(text.to_s).dup
        @label             = label.to_s
        @label_width       = label_width ? label_width.to_f : nil
        @placeholder       = placeholder.to_s
        @cursor_pos        = @text.length
        @sel_anchor        = nil
        @dragging_sel      = false
        @scroll_x          = 0.0
        @ime_text          = ""
        @ime_cursor        = 0
        @ime_length        = 0
        @blink_start_frame = UI.frame
        @on_change_proc    = block
        @on_submit_proc    = nil
        super(x, y, width: width, height: height, **opts)
      end

      # @api private
      def captures_text_input? = true
      # @api private
      def cursor_shape = :ibeam
      def on_change(&block) = (@on_change_proc = block; self)
      def on_submit(&block) = (@on_submit_proc = block; self)

      def max_length=(val)
        @max_length = (val && val.to_i > 0) ? val.to_i : nil
        if @max_length && @text.length > @max_length
          @text = @text[0...@max_length] || ""
          @cursor_pos = UI.clamp_i(@cursor_pos, 0, @text.length)
          @sel_anchor = nil
        end
      end

      def text=(val)
        @text = clamp_text_length(val.to_s).dup
        @cursor_pos = UI.clamp_i(@cursor_pos, 0, @text.length)
        @sel_anchor = nil
        @scroll_x = 0.0 if @text.empty?
      end

      # @api private
      def set_default_collider
        ox, oy, bw, bh, rad = box_local_bounds
        set_collider(:rect, width: bw, height: bh,
                     offset_x: ox + bw * 0.5, offset_y: oy + bh * 0.5,
                     at: :top_left, radius: rad)
      end

      # @api private
      def sync_collider_shape
        col = @collider_shape
        return unless col && col.shape_type == Collision::TYPE_RECT
        ox, oy, bw, bh, rad = box_local_bounds
        col.width = bw
        col.height = bh
        col.offset_x = ox + bw * 0.5
        col.offset_y = oy + bh * 0.5
        col.radius = rad
      end

      # @api private
      def on_pointer_down(mx, _my)
        super
        idx = index_at_mouse_x(mx)
        shift_down = Input.key_pressed?(:left_shift) || Input.key_pressed?(:right_shift)
        if shift_down
          @sel_anchor ||= @cursor_pos
        else
          @sel_anchor = idx
        end
        @cursor_pos = idx
        @dragging_sel = true
        ensure_caret_visible
        @blink_start_frame = UI.frame
      end

      # @api private
      def on_pointer_drag(mx, _my)
        super
        return unless @dragging_sel
        @cursor_pos = index_at_mouse_x(mx)
        ensure_caret_visible
        @blink_start_frame = UI.frame
      end

      # @api private
      def on_pointer_up(_mx, _my, _inside)
        @dragging_sel = false
        @sel_anchor = nil if @sel_anchor == @cursor_pos
        super
      end

      # @api private
      def on_focus
        @blink_start_frame = UI.frame
      end

      # @api private
      def on_blur
        @sel_anchor = nil
        @dragging_sel = false
        @ime_text = ""
        @ime_cursor = 0
        @ime_length = 0
        Input.set_ime_position(-1, -1)
      end

      # @api private
      def on_focused_update
        return unless @enabled

        if @password
          @ime_text = ""
          @ime_cursor = 0
          @ime_length = 0
          ime_busy = false
          Input.set_ime_position(-1, -1)
        else
          ime_str = Input.ime_text
          @ime_text = ime_str
          @ime_cursor = UI.clamp_i(Input.ime_cursor, 0, ime_str.length)
          @ime_length = UI.clamp_i(Input.ime_length, 0, ime_str.length - @ime_cursor)
          ime_busy = !ime_str.empty? || Input.ime_composing?
        end

        ctrl_down = Input.key_pressed?(:left_control) || Input.key_pressed?(:right_control) ||
                    Input.key_pressed?(:left_super) || Input.key_pressed?(:right_super)
        shift_down = Input.key_pressed?(:left_shift) || Input.key_pressed?(:right_shift)

        reset_blink = false
        text_changed = false

        unless ctrl_down
          chars = Input.input_chars
          i = 0
          len = chars.length
          while i < len
            ch = chars[i]
            if ch.ord >= 32
              if replace_selection(ch)
                reset_blink = true
                text_changed = true
              end
            end
            i += 1
          end
        end

        unless ime_busy
          if Input.pasted? || (ctrl_down && Input.key_push?(:v))
            clip = Input.clipboard
            if clip && !clip.empty?
              clip = clip.gsub(/[\r\n\t]+/, " ")
              if replace_selection(clip)
                reset_blink = true
                text_changed = true
              end
            end
          elsif ctrl_down && Input.key_push?(:c)
            Input.clipboard = (has_selection? ? selected_text : @text) unless @password
          elsif ctrl_down && Input.key_push?(:x)
            if has_selection?
              Input.clipboard = selected_text unless @password
              delete_selection!
              text_changed = true
            else
              Input.clipboard = @text unless @password
              unless @text.empty?
                @text = String.new
                @cursor_pos = 0
                text_changed = true
              end
            end
            reset_blink = true
          elsif ctrl_down && Input.key_push?(:a)
            @sel_anchor = 0
            @cursor_pos = @text.length
            reset_blink = true
          elsif Input.key_repeat?(:backspace)
            if delete_selection!
              reset_blink = true
              text_changed = true
            elsif @cursor_pos > 0
              @text.slice!(@cursor_pos - 1)
              @cursor_pos -= 1
              reset_blink = true
              text_changed = true
            end
          elsif Input.key_repeat?(:delete)
            if delete_selection!
              reset_blink = true
              text_changed = true
            elsif @cursor_pos < @text.length
              @text.slice!(@cursor_pos)
              reset_blink = true
              text_changed = true
            end
          elsif Input.key_repeat?(:left)
            move_caret_left(shift_down)
            reset_blink = true
          elsif Input.key_repeat?(:right)
            move_caret_right(shift_down)
            reset_blink = true
          elsif Input.key_push?(:home)
            shift_down ? (@sel_anchor ||= @cursor_pos) : (@sel_anchor = nil)
            @cursor_pos = 0
            reset_blink = true
          elsif Input.key_push?(:end)
            shift_down ? (@sel_anchor ||= @cursor_pos) : (@sel_anchor = nil)
            @cursor_pos = @text.length
            reset_blink = true
          elsif Input.key_push?(:enter)
            t = @text.dup
            @on_submit_proc&.call(t)
            blur!
            Input.consume_keyboard!
            return
          elsif Input.key_push?(:escape)
            blur!
            Input.consume_keyboard!
            return
          end
        end

        bx, by, bw, bh, = box_screen_rect
        f_font, f_size = text_font_and_size
        disp = display_text
        pre = disp[0...@cursor_pos] || ""
        post = disp[@cursor_pos..-1] || ""
        pre_w = f_font.text_width(pre, f_size)
        has_ime = !@password && !@ime_text.empty?
        ime_c0_w = has_ime ? f_font.text_width(@ime_text[0...@ime_cursor] || "", f_size) : 0.0
        total_disp = has_ime ? "#{pre}#{@ime_text}#{post}" : disp
        ensure_caret_visible_with(pre_w + ime_c0_w, bw, total_text: total_disp)

        unless @password
          pad_x = 8.0 * world_scale_x
          abs_ime_x = bx + pad_x + pre_w + ime_c0_w - @scroll_x + Zenoo::Window.__offset_x
          abs_ime_y = by + bh + 2.0 + Zenoo::Window.__offset_y
          Input.set_ime_position(abs_ime_x, abs_ime_y)
        end

        @blink_start_frame = UI.frame if reset_blink || ime_busy
        if text_changed
          t = @text.dup
          @on_change_proc&.call(t)
        end
        Input.consume_keyboard!
      end

      # @api private
      def draw_self
        th = theme
        unless @label.empty?
          ui_draw_text(screen_left, screen_top + screen_height * 0.5, @label,
                       size: th.font_size, color: th.text_muted, valign: :center)
        end

        bx, by, bw, bh, rad = box_screen_rect
        is_foc = focused?
        bd = is_foc ? th.accent_color : (hovered? ? th.border_hover : th.track_border)
        bd_w = is_foc ? 1.5 : 1.0
        ui_draw_rect(bx, by, bw, bh, radius: rad, color: th.track_bg,
                     border_width: bd_w, border_color: bd)

        f_font, f_size = text_font_and_size
        disp = display_text
        has_ime = is_foc && !@password && !@ime_text.empty?
        pad_x = 8.0 * world_scale_x
        text_cy = by + bh * 0.5

        if has_ime
          pre = disp[0...@cursor_pos] || ""
          post = disp[@cursor_pos..-1] || ""
          pre_w = f_font.text_width(pre, f_size)
          ime_w = f_font.text_width(@ime_text, f_size)
          ime_c0_w = f_font.text_width(@ime_text[0...@ime_cursor] || "", f_size)
          ime_c1_w = @ime_length > 0 ? f_font.text_width(@ime_text[0...(@ime_cursor + @ime_length)] || "", f_size) : ime_c0_w
          ensure_caret_visible_with(pre_w + ime_c1_w, bw, total_text: "#{pre}#{@ime_text}#{post}")
          text_x = bx + pad_x - @scroll_x

          prev_ox, prev_oy = ui_push_clip(bx + 2.0, by + 1.0, [bw - 4.0, 0.0].max, [bh - 2.0, 0.0].max)
          ui_draw_text(text_x, text_cy, pre, size: f_size, color: th.text_color, valign: :center, font: f_font) unless pre.empty?

          ime_x = text_x + pre_w
          ui_draw_rect(ime_x, by + 3.0, [ime_w, 2.0].max, [bh - 6.0, 2.0].max, color: [72, 152, 242, 36])
          ui_draw_rect(ime_x, by + bh - 4.0, [ime_w, 2.0].max, 1.5, color: [180, 200, 235, 210])

          if @ime_length > 0 && ime_c1_w > ime_c0_w
            seg_x = ime_x + ime_c0_w
            seg_w = ime_c1_w - ime_c0_w
            ui_draw_rect(seg_x, by + 3.0, seg_w, [bh - 6.0, 2.0].max, color: [72, 152, 242, 95])
            ui_draw_rect(seg_x, by + bh - 4.5, seg_w, 2.5, color: th.accent_hover)
          end

          ui_draw_text(ime_x, text_cy, @ime_text, size: f_size, color: [255, 255, 255], valign: :center, font: f_font)
          ui_draw_text(ime_x + ime_w, text_cy, post, size: f_size, color: th.text_color, valign: :center, font: f_font) unless post.empty?

          if @ime_length == 0 && (((UI.frame - @blink_start_frame) % 60) < 30)
            caret_h = [f_size.to_f + 4.0, bh - 4.0].min
            ui_draw_rect(ime_x + ime_c0_w, by + (bh - caret_h) * 0.5, 1.5, caret_h, color: th.accent_hover)
          end
          Zenoo::Window.pop_clip_scope(prev_ox, prev_oy)
        else
          caret_ox = f_font.text_width(disp[0...@cursor_pos] || "", f_size)
          ensure_caret_visible_with(caret_ox, bw)
          text_x = bx + pad_x - @scroll_x

          prev_ox, prev_oy = ui_push_clip(bx + 2.0, by + 1.0, [bw - 4.0, 0.0].max, [bh - 2.0, 0.0].max)
          if is_foc && (rng = selection_range)
            s_x0 = f_font.text_width(disp[0...rng[0]] || "", f_size)
            s_x1 = f_font.text_width(disp[0...rng[1]] || "", f_size)
            sel_h = [f_size.to_f + 4.0, bh - 4.0].min
            ui_draw_rect(text_x + s_x0, by + (bh - sel_h) * 0.5, [s_x1 - s_x0, 1.0].max, sel_h,
                         color: [72, 152, 242, 110])
          end

          if @text.empty? && !@placeholder.empty?
            ui_draw_text(text_x, text_cy, @placeholder, size: f_size, color: [120, 132, 155],
                         valign: :center, font: f_font)
          elsif !disp.empty?
            ui_draw_text(text_x, text_cy, disp, size: f_size, color: th.text_color,
                         valign: :center, font: f_font)
          end

          if is_foc && (((UI.frame - @blink_start_frame) % 60) < 30)
            caret_h = [f_size.to_f + 4.0, bh - 4.0].min
            ui_draw_rect(text_x + caret_ox, by + (bh - caret_h) * 0.5, 1.5, caret_h,
                         color: th.accent_hover)
          end
          Zenoo::Window.pop_clip_scope(prev_ox, prev_oy)
        end
      end

      private

      def box_local_bounds
        th = theme
        rw = width
        rh = height
        ox = @label.empty? ? 0.0 : [(@label_width || 110.0), rw * 0.48].min
        bw = [rw - ox, 1.0].max
        [ox, 0.0, bw, rh, th.radius]
      end

      def box_screen_rect
        ox, oy, bw, bh, rad = box_local_bounds
        sx = world_scale_x
        sy = world_scale_y
        [screen_left + ox * sx, screen_top + oy * sy, bw * sx, bh * sy, rad]
      end

      def text_font_and_size
        f_size = (theme.font_size.to_f * world_scale_y).round
        f_size = 8 if f_size < 8
        [ui_font, f_size]
      end

      def clamp_text_length(str)
        (@max_length && str.length > @max_length) ? (str[0...@max_length] || "") : str
      end

      def display_text
        @password ? ("*" * @text.length) : @text
      end

      def has_selection?
        !@sel_anchor.nil? && @sel_anchor != @cursor_pos
      end

      def selection_range
        return nil unless has_selection?
        @sel_anchor < @cursor_pos ? [@sel_anchor, @cursor_pos] : [@cursor_pos, @sel_anchor]
      end

      def selected_text
        rng = selection_range
        rng ? (@text[rng[0]...rng[1]] || "") : ""
      end

      def delete_selection!
        rng = selection_range
        return false unless rng
        @text.slice!(rng[0]...rng[1])
        @cursor_pos = rng[0]
        @sel_anchor = nil
        true
      end

      def replace_selection(str)
        deleted = delete_selection!
        ins = str
        if @max_length
          avail = @max_length - @text.length
          return deleted if avail <= 0
          ins = str[0...avail] || "" if str.length > avail
        end
        return deleted if ins.empty?
        @text.insert(@cursor_pos, ins)
        @cursor_pos += ins.length
        true
      end

      def move_caret_left(shift_down)
        if shift_down
          @sel_anchor ||= @cursor_pos
          @cursor_pos -= 1 if @cursor_pos > 0
        elsif has_selection?
          @cursor_pos = selection_range[0]
          @sel_anchor = nil
        elsif @cursor_pos > 0
          @cursor_pos -= 1
        end
      end

      def move_caret_right(shift_down)
        if shift_down
          @sel_anchor ||= @cursor_pos
          @cursor_pos += 1 if @cursor_pos < @text.length
        elsif has_selection?
          @cursor_pos = selection_range[1]
          @sel_anchor = nil
        elsif @cursor_pos < @text.length
          @cursor_pos += 1
        end
      end

      def ensure_caret_visible
        _bx, _by, bw, _bh, = box_screen_rect
        f_font, f_size = text_font_and_size
        disp = display_text
        caret_ox = f_font.text_width(disp[0...@cursor_pos] || "", f_size)
        ensure_caret_visible_with(caret_ox, bw)
      end

      def ensure_caret_visible_with(caret_ox, bw, total_text: nil)
        pad_x = 8.0 * world_scale_x
        avail_w = [bw - pad_x * 2.0 - 2.0, 10.0].max
        f_font, f_size = text_font_and_size
        total_w = f_font.text_width(total_text || display_text, f_size)
        max_scroll = [total_w - avail_w, 0.0].max
        if caret_ox < @scroll_x
          @scroll_x = caret_ox
        elsif caret_ox > @scroll_x + avail_w
          @scroll_x = caret_ox - avail_w
        end
        @scroll_x = UI.clamp_f(@scroll_x, 0.0, max_scroll)
      end

      def index_at_mouse_x(mx)
        bx, _by, _bw, _bh, = box_screen_rect
        pad_x = 8.0 * world_scale_x
        click_x = mx - (bx + pad_x - @scroll_x)
        f_font, f_size = text_font_and_size
        disp = display_text

        best_idx = disp.length
        accum_w = 0.0
        idx = 0
        len = disp.length
        while idx < len
          char_w = f_font.text_width(disp[idx], f_size)
          if click_x < accum_w + char_w * 0.5
            best_idx = idx
            break
          end
          accum_w += char_w
          idx += 1
        end
        best_idx
      end
    end

    # タブ切り替えバー
    class Tabs < Widget
      include Focusable
      def items; @items; end                   # タブ項目の文字列配列 (`Array<String>`)
      def selected_index; @selected_index; end # 現在選択中のタブインデックス（0始まり）

      def initialize(items = [], selected_index = 0, x = 0.0, y = 0.0, width: 260.0, height: nil, **opts, &block)
        @items          = items.map(&:to_s)
        @selected_index = @items.empty? ? 0 : UI.clamp_i(selected_index, 0, @items.length - 1)
        @hover_index    = nil
        @on_change_proc = block
        super(x, y, width: width, height: height, **opts)
      end

      # @api private
      def cursor_shape = :hand
      # @api private
      def collider_radius = theme.radius
      def on_change(&block) = (@on_change_proc = block; self)
      def selected_item = @items[@selected_index]

      def items=(val)
        @items = val.map(&:to_s)
        @selected_index = @items.empty? ? 0 : UI.clamp_i(@selected_index, 0, @items.length - 1)
        @hover_index = nil
      end

      def selected_index=(idx)
        @selected_index = @items.empty? ? 0 : UI.clamp_i(idx, 0, @items.length - 1)
      end

      # @api private
      def on_pointer_move(mx, _my)
        @hover_index = tab_index_at(mx)
      end

      # @api private
      def on_pointer_leave
        @hover_index = nil
      end

      # @api private
      def on_pointer_down(mx, _my)
        super
        idx = tab_index_at(mx)
        if idx && idx != @selected_index
          @selected_index = idx
          @on_change_proc&.call(@selected_index, selected_item)
        end
      end

      # @api private
      def on_ui_step(dx, _dy)
        return false if dx == 0 || @items.empty?
        ni = UI.clamp_i(@selected_index + dx, 0, @items.length - 1)
        if ni != @selected_index
          @selected_index = ni
          @on_change_proc&.call(@selected_index, selected_item)
        end
        true
      end

      # @api private
      def draw_self
        rx = screen_left
        ry = screen_top
        rw = screen_width
        rh = screen_height
        th = theme
        rad = th.radius

        ui_draw_rect(rx, ry, rw, rh, radius: rad, color: th.track_bg,
                     border_width: 1.0, border_color: th.track_border)
        return if @items.empty? || rw <= 0.0

        count = @items.length
        tab_w = rw / count.to_f
        i = 0
        while i < count
          tx = rx + i * tab_w
          is_sel = (i == @selected_index)
          is_hov = (i == @hover_index)

          if is_sel || is_hov
            bg = is_sel ? th.bg_active : th.bg_hover
            ui_draw_rect(tx + 2.0, ry + 2.0, [tab_w - 4.0, 2.0].max, [rh - 4.0, 2.0].max,
                         radius: [rad - 1.0, 2.0].max, color: bg)
          end
          if is_sel
            ui_draw_rect(tx + 5.0, ry + rh - 3.5, [tab_w - 10.0, 2.0].max, 2.0,
                         radius: 1.0, color: th.accent_color)
          end

          tcol = is_sel ? [255, 255, 255] : (is_hov ? th.text_color : th.text_muted)
          ui_draw_text(tx + tab_w * 0.5, ry + rh * 0.5, @items[i],
                       size: [th.font_size - 1, 10].max, color: tcol, align: :center, valign: :center)
          i += 1
        end
        draw_focus_ring(rx, ry, rw, rh, radius: rad) if focused?
      end

      private

      def tab_index_at(mx)
        rw = screen_width
        return nil if @items.empty? || rw <= 0.0
        idx = ((mx - screen_left) / (rw / @items.length.to_f)).floor
        (idx >= 0 && idx < @items.length) ? idx : nil
      end
    end

    # 行選択・スクロール対応テーブル
    class Table < Widget
      include Focusable
      COL_HDR_BG   = [32, 38, 52].freeze
      COL_HDR_TXT  = [178, 194, 222].freeze
      COL_ROW_EVEN = [255, 255, 255, 9].freeze
      COL_SEP      = [255, 255, 255, 22].freeze
      COL_VAL_NUM  = [130, 210, 255].freeze
      COL_VAL_BOOL = [245, 195, 110].freeze
      COL_VAL_SYM  = [210, 160, 255].freeze
      COL_VAL_NIL  = [130, 140, 160].freeze

      def selectable; @selectable; end         # 行のクリック選択を有効にするか (`Boolean`)
      def selectable=(v); @selectable = v; end # 行のクリック選択有無を設定します
      def label; @label; end                   # テーブル上部に表示するラベル文字列
      def label=(v); @label = v; end           # ラベル文字列を設定します
      def columns; @columns; end               # カラム定義配列
      def rows; @rows; end                     # 行データ配列
      def selected_index; @selected_index; end # 現在選択中の行インデックス (`nil` で未選択)
      def scroll_y; @scroll_y; end             # 現在の縦スクロール量（ピクセル）

      def initialize(columns = [], rows = [], selected_index = nil, x = 0.0, y = 0.0,
                     width: 320.0, height: 180.0, item_height: 20.0, selectable: true, label: "", **opts, &block)
        @columns        = columns.dup
        @rows           = rows.dup
        @item_height    = [item_height.to_f, 14.0].max
        @selectable     = !!selectable
        @label          = label.to_s
        @scroll_y       = 0.0
        @hover_index    = nil
        @on_change_proc = block
        @selected_index = normalize_selected_index(selected_index)
        super(x, y, width: width, height: height, **opts)
      end

      # @api private
      def cursor_shape = (@selectable && !@hover_index.nil?) ? :hand : :arrow
      def on_change(&block) = (@on_change_proc = block; self)
      def selected_row = (@selected_index && @selected_index >= 0) ? @rows[@selected_index] : nil

      def columns=(val)
        @columns = val.dup
      end

      def rows=(val)
        @rows = val.dup
        @selected_index = normalize_selected_index(@selected_index)
        @scroll_y = UI.clamp_f(@scroll_y, 0.0, max_scroll_y)
        @hover_index = nil if @hover_index && @hover_index >= @rows.length
      end

      def selected_index=(idx)
        @selected_index = normalize_selected_index(idx)
      end

      # @api private
      def set_default_collider
        ox, oy, tw, th_b, rad = table_local_bounds
        set_collider(:rect, width: tw, height: th_b,
                     offset_x: ox + tw * 0.5, offset_y: oy + th_b * 0.5,
                     at: :top_left, radius: rad)
      end

      # @api private
      def sync_collider_shape
        col = @collider_shape
        return unless col && col.shape_type == Collision::TYPE_RECT
        ox, oy, tw, th_b, rad = table_local_bounds
        col.width = tw
        col.height = th_b
        col.offset_x = ox + tw * 0.5
        col.offset_y = oy + th_b * 0.5
        col.radius = rad
      end

      # @api private
      def on_pointer_move(mx, my)
        @hover_index = @selectable ? row_index_at(mx, my) : nil
      end

      # @api private
      def on_pointer_leave
        @hover_index = nil
      end

      # @api private
      def on_wheel(dy)
        max_s = max_scroll_y
        return false if max_s <= 0.0
        @scroll_y = UI.clamp_f(@scroll_y - dy * @item_height * 1.5, 0.0, max_s)
        true
      end

      # @api private
      def on_pointer_down(mx, my)
        super
        return unless @selectable
        idx = row_index_at(mx, my)
        if idx && idx != @selected_index
          @selected_index = idx
          @on_change_proc&.call(@selected_index, @rows[@selected_index])
        end
      end

      # @api private
      def on_ui_step(_dx, dy)
        return false if !@selectable || dy == 0 || @rows.empty?
        ni = @selected_index.nil? ? (dy > 0 ? 0 : @rows.length - 1) : UI.clamp_i(@selected_index + dy, 0, @rows.length - 1)
        if ni != @selected_index
          @selected_index = ni
          ensure_row_visible(ni)
          @on_change_proc&.call(@selected_index, @rows[@selected_index])
        end
        true
      end

      # @api private
      def draw_self
        th = theme
        sx = world_scale_x
        sy = world_scale_y
        tx, ty, tw, th_b, rad, header_h, body_x, body_y, body_w, body_h, scroll_w = table_metrics

        unless @label.empty?
          ui_draw_text(screen_left, screen_top + 10.0 * sy, @label,
                       size: [th.font_size - 1, 10].max, color: th.text_muted, valign: :center)
        end

        ui_draw_rect(tx, ty, tw, th_b, radius: rad, color: th.track_bg,
                     border_width: 1.0, border_color: th.track_border)

        col_names, col_widths = resolve_columns(body_w)
        draw_header(tx + 2.0 * sx, ty + 2.0 * sy, tw - 4.0 * sx, header_h, col_names, col_widths, sy)

        @scroll_y = UI.clamp_f(@scroll_y, 0.0, max_scroll_y)
        row_h = @item_height * sy
        f_size = [(th.font_size - 2) * sy, 10].max.round

        prev_ox, prev_oy = ui_push_clip(body_x, body_y, body_w, body_h)
        if !@rows.empty? && body_h > 0.0
          first_idx = [(@scroll_y / row_h).floor, 0].max
          last_idx  = [((@scroll_y + body_h) / row_h).ceil, @rows.length - 1].min
          i = first_idx
          while i <= last_idx
            iy = body_y + i * row_h - @scroll_y
            draw_row(th, body_x, iy, body_w, row_h, @rows[i], col_widths,
                     i == @selected_index, i == @hover_index, i.even?, f_size)
            i += 1
          end
        end
        Zenoo::Window.pop_clip_scope(prev_ox, prev_oy)

        if scroll_w > 0.0
          max_s = max_scroll_y
          total_h = @rows.length * row_h
          track_x = tx + tw - scroll_w + 1.0
          thumb_h = [body_h * (body_h / [total_h, 1.0].max), 16.0].max
          ratio = max_s > 0.0 ? (@scroll_y / max_s) : 0.0
          thumb_y = body_y + (body_h - thumb_h) * ratio
          ui_draw_rect(track_x, thumb_y, [scroll_w - 4.0, 3.0].max, thumb_h,
                       radius: 2.0, color: th.accent_color)
        end
        draw_focus_ring(tx, ty, tw, th_b, radius: rad) if focused?
      end

      private

      def normalize_selected_index(idx)
        return nil if idx.nil? || @rows.empty?
        i = idx.to_i
        (i >= 0 && i < @rows.length) ? i : nil
      end

      def table_local_bounds
        th = theme
        label_h = @label.empty? ? 0.0 : 20.0
        th_b = [height - label_h, 24.0].max
        [0.0, label_h, [width, 1.0].max, th_b, th.radius]
      end

      def table_metrics
        ox, oy, tw_l, th_l, rad = table_local_bounds
        sx = world_scale_x
        sy = world_scale_y
        tx = screen_left + ox * sx
        ty = screen_top + oy * sy
        tw = tw_l * sx
        th_b = th_l * sy
        header_h = [22.0 * sy, th_b * 0.45].min
        body_y = ty + header_h + 3.0 * sy
        body_h = [th_b - header_h - 5.0 * sy, 1.0].max
        total_h = @rows.length * (@item_height * sy)
        scroll_w = (total_h > body_h) ? (8.0 * sx) : 0.0
        body_x = tx + 2.0 * sx
        body_w = [tw - scroll_w - 4.0 * sx, 1.0].max
        [tx, ty, tw, th_b, rad, header_h, body_x, body_y, body_w, body_h, scroll_w]
      end

      def max_scroll_y
        _tx, _ty, _tw, _th_b, _rad, _hh, _bx, _by, _bw, body_h, = table_metrics
        total_h = @rows.length * (@item_height * world_scale_y)
        [total_h - body_h, 0.0].max
      end

      def ensure_row_visible(idx)
        return if idx.nil? || idx < 0 || idx >= @rows.length
        _tx, _ty, _tw, _th_b, _rad, _hh, _bx, _by, _bw, body_h, = table_metrics
        row_h = @item_height * world_scale_y
        row_top = idx * row_h
        row_bot = row_top + row_h
        if row_top < @scroll_y
          @scroll_y = row_top
        elsif row_bot > @scroll_y + body_h
          @scroll_y = row_bot - body_h
        end
        @scroll_y = UI.clamp_f(@scroll_y, 0.0, max_scroll_y)
      end

      def row_index_at(mx, my)
        _tx, _ty, _tw, _th_b, _rad, _hh, body_x, body_y, body_w, body_h, = table_metrics
        return nil if @rows.empty? || mx < body_x || mx > body_x + body_w || my < body_y || my > body_y + body_h
        row_h = @item_height * world_scale_y
        idx = ((my - body_y + @scroll_y) / row_h).floor
        (idx >= 0 && idx < @rows.length) ? idx : nil
      end

      def resolve_columns(content_w)
        names = []
        widths = []
        fixed_total = 0.0
        flex_count = 0
        len = @columns.length
        i = 0
        while i < len
          col = @columns[i]
          if col.is_a?(Array)
            cname = col[0].to_s
            cw = col[1] ? col[1].to_f : nil
          elsif col.is_a?(Hash)
            cname = (col[:name] || col["name"]).to_s
            cw = (col[:width] || col["width"]) ? (col[:width] || col["width"]).to_f : nil
          else
            cname = col.to_s
            cw = nil
          end
          names << cname
          if cw && cw > 0.0
            widths << cw
            fixed_total += cw
          else
            widths << nil
            flex_count += 1
          end
          i += 1
        end
        flex_w = flex_count > 0 ? [((content_w - fixed_total) / flex_count.to_f), 20.0].max : 0.0
        i = 0
        while i < len
          widths[i] ||= flex_w
          i += 1
        end
        [names, widths]
      end

      def draw_header(hx, hy, hw, hh, col_names, col_widths, sy)
        ui_draw_rect(hx, hy, hw, hh, radius: 2.0, color: COL_HDR_BG)
        ui_draw_rect(hx, hy + hh - 1.0, hw, 1.0, color: COL_SEP)

        f_size = [11 * sy, 9].max.round
        cx = hx
        len = col_names.length
        i = 0
        while i < len
          cw = col_widths[i]
          txt = truncate_to_width(col_names[i], cw - 10.0, f_size)
          ui_draw_text(cx + 5.0, hy + hh * 0.5, txt, size: f_size, color: COL_HDR_TXT, valign: :center)
          ui_draw_rect(cx + cw - 1.0, hy + 2.0, 1.0, [hh - 4.0, 1.0].max, color: COL_SEP) if i < len - 1
          cx += cw
          i += 1
        end
      end

      def draw_row(th, rx, ry, rw, rh, row_data, col_widths, is_sel, is_hov, is_even, f_size)
        if is_sel
          ui_draw_rect(rx, ry, rw, rh, radius: 2.0, color: th.bg_active)
          ui_draw_rect(rx + 1.0, ry + 2.0, 2.5, [rh - 4.0, 2.0].max, radius: 1.0, color: th.accent_color)
        elsif is_hov
          ui_draw_rect(rx, ry, rw, rh, radius: 2.0, color: th.bg_hover)
        elsif is_even
          ui_draw_rect(rx, ry, rw, rh, radius: 2.0, color: COL_ROW_EVEN)
        end

        cx = rx
        len = col_widths.length
        i = 0
        while i < len
          cw = col_widths[i]
          val = row_data.is_a?(Array) ? row_data[i] : nil
          val_col = value_color(th, val, is_sel || is_hov)
          val_str = val.is_a?(String) ? val : (val.nil? ? "nil" : val.to_s)
          txt = truncate_to_width(val_str, cw - 10.0, f_size)
          ui_draw_text(cx + 6.0, ry + rh * 0.5, txt, size: f_size, color: val_col, valign: :center)
          ui_draw_rect(cx + cw - 1.0, ry + 1.0, 1.0, [rh - 2.0, 1.0].max, color: COL_SEP) if i < len - 1
          cx += cw
          i += 1
        end
      end

      def value_color(th, val, highlighted)
        return [255, 255, 255] if highlighted
        if val.is_a?(Numeric)
          COL_VAL_NUM
        elsif val == true || val == false
          COL_VAL_BOOL
        elsif val.is_a?(Symbol)
          COL_VAL_SYM
        elsif val.nil?
          COL_VAL_NIL
        else
          th.text_color
        end
      end

      def truncate_to_width(str, max_w, f_size)
        return "" if str.empty? || max_w <= 4.0
        f = ui_font
        return str if f.text_width(str, f_size) <= max_w
        ell = "..."
        ew = f.text_width(ell, f_size)
        return "" if ew > max_w
        limit = max_w - ew
        acc = 0.0
        cut = 0
        len = str.length
        while cut < len
          cw = f.text_width(str[cut], f_size)
          break if acc + cw > limit
          acc += cw
          cut += 1
        end
        "#{str[0...cut]}#{ell}"
      end
    end

    # フレーム実行時間の積み上げヒストグラム表示ウィジェット
    class ProfileGraph < Widget
      def max_ms; @max_ms; end               # グラフ縦軸の上限時間（ミリ秒、デフォルト: `33.33`）
      def max_ms=(v); @max_ms = v; end       # グラフ縦軸の上限時間（ミリ秒）を設定します
      def show_legend; @show_legend; end     # カテゴリ別凡例を表示するかどうか (`Boolean`)
      def show_legend=(v); @show_legend = v; end # 凡例表示の有無を設定します

      def initialize(x = 0.0, y = 0.0, width: 290.0, height: 80.0, max_ms: 33.33, show_legend: true, **opts)
        @max_ms      = max_ms.to_f > 0.0 ? max_ms.to_f : 33.33
        @show_legend = show_legend
        @hover_bar   = nil
        @bar_color_cache = {}
        super(x, y, width: width, height: height, **opts)
      end

      # @api private
      def on_pointer_move(mx, my)
        rx = screen_left
        ry = screen_top
        rw = screen_width
        gh = graph_height
        if mx >= rx && mx <= rx + rw && my >= ry && my <= ry + gh
          bar_w = 3.0
          max_bars = ((rw - 4.0) / bar_w).to_i
          hist = Profiler.history
          vis_len = [hist.length, max_bars].min
          dist = (rx + rw - 2.0) - mx
          if dist >= 0.0 && vis_len > 0
            idx_end = (dist / bar_w).to_i
            @hover_bar = idx_end < vis_len ? (vis_len - 1 - idx_end) : nil
          else
            @hover_bar = nil
          end
        else
          @hover_bar = nil
        end
      end

      # @api private
      def on_pointer_leave
        @hover_bar = nil
      end

      # @api private
      def draw_self
        rx = screen_left
        ry = screen_top
        rw = screen_width
        gh = graph_height
        th = theme

        ui_draw_rect(rx, ry, rw, gh, radius: th.radius, color: [24, 24, 26, 230],
                     border_width: 1.0, border_color: [55, 55, 60, 200])

        draw_guideline(rx, ry, rw, gh, 16.666, "16.6ms (60fps)", [80, 160, 180, 140])
        draw_guideline(rx, ry, rw, gh, 33.333, "33.3ms (30fps)", [180, 80, 80, 140]) if @max_ms > 33.33

        bar_w = 3.0
        max_bars = ((rw - 4.0) / bar_w).to_i
        hist = Profiler.history
        vis_start = [hist.length - max_bars, 0].max
        vis_len = max_bars > 0 ? (hist.length - vis_start) : 0

        if @hover_bar && @hover_bar >= 0 && @hover_bar < vis_len
          hbx = rx + rw - 2.0 - (vis_len - @hover_bar) * bar_w
          ui_draw_rect(hbx, ry + 1.0, bar_w, [gh - 2.0, 1.0].max, color: [255, 255, 255, 60])
        end

        draw_bars(rx, ry, rw, gh, bar_w, hist, vis_start, vis_len)
        draw_header(rx, ry, rw, hist, vis_start, vis_len)
        draw_legend(rx, ry, rw, gh) if @show_legend
      end

      private

      def graph_height
        @show_legend ? UI.clamp_f([screen_height * 0.45, 70.0].max, 40.0, [screen_height, 40.0].max) : screen_height
      end

      def draw_guideline(rx, ry, rw, gh, ms, label_text, col)
        gy = ry + gh - (ms / @max_ms) * gh
        return unless gy >= ry && gy <= ry + gh
        ui_draw_line(rx + 1.0, gy, rx + rw - 1.0, gy, color: col, width: 1.0)
        ui_draw_text(rx + 4.0, gy - 12.0, label_text, size: 10, color: col)
      end

      def draw_bars(rx, ry, rw, gh, bar_w, hist, vis_start, vis_len)
        return if vis_len <= 0
        ox = Zenoo::Window.__offset_x
        oy = Zenoo::Window.__offset_y
        bw = [bar_w - 0.5, 1.0].max
        cats = Profiler.categories
        bars_batch = []
        rect_count = 0

        vi = 0
        while vi < vis_len
          frame = hist[vis_start + vi]
          bx = rx + rw - 2.0 - (vis_len - vi) * bar_w
          if bx >= rx + 1.0
            abx  = bx + ox
            abx2 = abx + bw
            cur_y = ry + gh - 1.0
            ci = 0
            while ci < cats.length
              cat = cats[ci]
              ms = frame[cat]
              if ms && ms > 0.0001
                h_cat = (ms.to_f / @max_ms) * gh
                if h_cat >= 0.5
                  avail_h = cur_y - (ry + 1.0)
                  break if avail_h <= 0.0
                  h_cat = avail_h if h_cat > avail_h
                  top_y = cur_y - h_cat
                  col = (@bar_color_cache[cat] ||= begin
                    nc = Backend.normalize_color(Profiler.color_for(cat))
                    [nc[0].to_f, nc[1].to_f, nc[2].to_f, nc[3].to_f]
                  end)
                  cr, cg, cb, ca = col
                  atop_y = top_y + oy
                  acur_y = cur_y + oy
                  bars_batch.push(
                    abx, atop_y, cr, cg, cb, ca,
                    abx, acur_y, cr, cg, cb, ca,
                    abx2, atop_y, cr, cg, cb, ca,
                    abx2, atop_y, cr, cg, cb, ca,
                    abx, acur_y, cr, cg, cb, ca,
                    abx2, acur_y, cr, cg, cb, ca
                  )
                  rect_count += 1
                  cur_y = top_y
                end
              end
              ci += 1
            end
          end
          vi += 1
        end

        if rect_count > 0
          b_id = ui_blend.is_a?(Integer) ? ui_blend : Backend.normalize_blend_mode(ui_blend)
          Backend.enqueue_draw(
            Backend::Pipelines::TRIANGLES,
            bars_batch.pack("f*"),
            rect_count * 6,
            shader: Zenoo::Window.flat_primitive_shader,
            blend: b_id,
            z: ui_z
          )
        end
      end

      def draw_header(rx, ry, rw, hist, vis_start, vis_len)
        total_last = Profiler.last_total_ms
        n = [vis_len, 30].min
        avg_sum = 0.0
        if n > 0
          i = vis_len - n
          while i < vis_len
            hist[vis_start + i].each_value { |v| avg_sum += v }
            i += 1
          end
        end
        avg_last = n > 0 ? (avg_sum / n.to_f) : 0.0
        status = "Avg: #{avg_last.round(1)}ms | Last: #{total_last.round(1)}ms | #{Zenoo::Window.fps.round(0)} FPS"
        ui_draw_text(rx + rw - 6.0, ry + 4.0, status, size: 11, color: [200, 200, 200], align: :right)

        if @hover_bar && @hover_bar >= 0 && @hover_bar < vis_len
          tf = hist[vis_start + @hover_bar]
          tot = 0.0
          parts = []
          tf.each do |k, v|
            tot += v
            parts << "#{k}:#{v.round(1)}"
          end
          ui_draw_text(rx + 6.0, ry + 4.0, "Frame: #{tot.round(2)}ms (#{parts.join(', ')})",
                       size: 11, color: [255, 240, 100])
        end
      end

      def draw_legend(rx, ry, rw, gh)
        avg_map = Profiler.average_times(30)
        total_avg = 0.0001
        avg_map.each_value { |v| total_avg += v }
        cats = Profiler.categories.sort_by { |c| -(avg_map[c] || 0.0) }
        legend_y = ry + gh + 8.0
        max_y = screen_top + screen_height - 14.0

        i = 0
        while i < cats.length
          break if legend_y > max_y
          cat = cats[i]
          avg_ms = avg_map[cat] || 0.0
          last_ms = Profiler.last_times[cat] || 0.0
          if avg_ms >= 0.005 || last_ms >= 0.005
            pct = ((avg_ms / total_avg) * 100.0).round(0)
            cat_col = Profiler.color_for(cat)
            ui_draw_rect(rx + 4.0, legend_y + 2.0, 8.0, 8.0, color: cat_col)
            ui_draw_text(rx + 16.0, legend_y, cat.to_s, size: 11, color: [200, 205, 210])

            val_100 = (avg_ms * 100).to_i
            val_dec = val_100 % 100
            val_str = "#{val_100 / 100}.#{val_dec < 10 ? '0' : ''}#{val_dec}ms"
            ui_draw_text(rx + rw - 4.0, legend_y, "#{val_str} (#{pct}%)",
                         size: 11, color: [160, 210, 240], align: :right)
            legend_y += 15.0
          end
          i += 1
        end
      end
    end
  end
end
