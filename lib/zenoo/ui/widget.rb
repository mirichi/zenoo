# frozen_string_literal: true

module Zenoo
  module UI
    # Sprite ベースの軽量 UI 基底クラス
    class Widget < Sprite
      def interactive; @interactive; end         # ポインタ当たり判定の有効・無効 (`Boolean`)
      def enabled; @enabled; end                 # 操作の有効・無効 (`Boolean`)
      def enabled=(v); @enabled = v; end         # 操作の有効・無効を設定します
      def clip_children; @clip_children; end     # 子要素を描画領域でクリッピングするか (`Boolean`)
      def clip_children=(v); @clip_children = v; end # 子要素のクリッピング有無を設定します
      def flex; @flex; end                       # `Box` レイアウト時の伸縮ウェイト (`Float | nil`)
      def flex=(v); @flex = v; end               # `Box` レイアウト時の伸縮ウェイトを設定します

      # ウィジェットを初期化する
      def initialize(x = 0.0, y = 0.0, width: 100.0, height: nil,
                     anchor: :top_left, pivot: :center, z: 0.0, camera: nil,
                     enabled: true, visible: true, interactive: true, clip_children: false,
                     flex: nil, theme: nil, **opts)
        @ui_inherit_camera = camera.nil?
        super(x, y, nil, width: width, height: height, anchor: anchor, pivot: pivot, z: z, camera: (camera ? true : false), **opts)
        @enabled       = enabled
        @visible       = !!visible
        @interactive   = !!interactive
        @clip_children = clip_children
        @flex          = flex ? flex.to_f : nil
        @theme         = theme.is_a?(Symbol) ? Theme.new(theme) : theme
        @on_draw_proc  = nil
        set_default_collider if @interactive
      end

      def camera=(val)
        @ui_inherit_camera = val.nil?
        @camera = val.nil? ? false : !!val
      end

      def world_camera?
        if @ui_inherit_camera
          @parent ? @parent.world_camera? : false
        else
          @camera
        end
      end

      # 当たり判定の有効・無効を設定する
      def interactive=(v)
        @interactive = !!v
        set_default_collider if @interactive && !@collider_shape
      end

      # @api private
      def collider_radius = nil

      # 自身のサイズやテーマに合わせてコライダー形状を同期する
      # @api private
      def sync_collider_shape
        col = @collider_shape
        return unless col && col.shape_type == Collision::TYPE_RECT
        if (rad = collider_radius)
          col.radius = rad
        end
      end

      # 既定コライダーを設定する
      # @api private
      def set_default_collider
        rad = collider_radius
        if rad && rad > 0.0
          set_collider(:rect, radius: rad)
        else
          set_collider(:default)
        end
      end

      # 適用されるテーマを取得する（親からの継承または UI グローバルテーマ）
      def theme
        @theme || (@parent.is_a?(Widget) ? @parent.theme : UI.theme)
      end

      # このウィジェット用の個別テーマを設定する
      def theme=(val)
        @theme = val.is_a?(Symbol) ? Theme.new(val) : val
        dirty_world_geom!
        mark_layout_dirty!
      end

      # @api private
      def dirty_world_geom!
        super
        if (col = @collider_shape)
          col.dirty_size!
          sync_collider_shape
        end
      end

      # 祖先を含めてツリーが有効（表示・enabled・未消滅）かを返す
      def tree_active?
        cur = self
        while cur
          return false if cur.vanished? || !cur.visible
          return false if cur.is_a?(Widget) && !cur.enabled
          cur = cur.parent
        end
        true
      end

      # @api private
      def popup_open?  = (st = stage) ? st.popup_open?(self) : false
      # @api private
      def open_popup!  = (stage&.open_popup(self); self)
      # @api private
      def close_popup! = (stage&.close_popup(self); self)

      # 所属している最寄りの Stage を辿る
      def stage
        cur = self
        while cur
          return cur if cur.is_a?(Stage)
          cur = cur.parent
        end
        nil
      end

      def hovered?
        st = stage
        st ? st.hovered?(self) : false
      end

      def focused?
        st = stage
        st ? st.focused?(self) : false
      end

      # カスタム描画ブロックを設定する
      def on_draw(&block)
        @on_draw_proc = block
        self
      end

      # 明示 height 未指定時はテーマ基準の標準高さを返す
      def height
        @height || theme.control_height
      end

      # 画面上の描画矩形 (Pivot・Scale 反映)
      # @api private
      def screen_left   = world_pivot_x - @pivot_x * width * world_scale_x
      # @api private
      def screen_top    = world_pivot_y - @pivot_y * height * world_scale_y
      # @api private
      def screen_width  = width * world_scale_x
      # @api private
      def screen_height = height * world_scale_y

      # @api private
      def clip_bounds
        [screen_left, screen_top, screen_width, screen_height]
      end

      # 子ウィジェットを追加する
      def add(child)
        return nil unless child
        child.parent = self
        child
      end

      def <<(child)
        add(child)
        self
      end

      def draw
        return if @vanished || !@visible

        ensure_layout
        if @parent.nil?
          p_cr = 1.0
          p_cg = 1.0
          p_cb = 1.0
          p_ca = 1.0
          p_z = 0.0
          p_cam = false
          p_blend_id = -1
          p_shader = nil
          p_uniforms = nil
        elsif Sprite.__inh_depth > 0 && Sprite.__inh_parent.equal?(@parent)
          p_cr = Sprite.__inh_cr
          p_cg = Sprite.__inh_cg
          p_cb = Sprite.__inh_cb
          p_ca = Sprite.__inh_ca
          p_z = Sprite.__inh_z
          p_cam = Sprite.__inh_camera
          p_blend_id = Sprite.__inh_blend_id
          p_shader = Sprite.__inh_shader
          p_uniforms = Sprite.__inh_uniforms
        else
          saved_depth = Sprite.__inh_depth
          saved_parent = Sprite.__inh_parent
          saved_cr = Sprite.__inh_cr
          saved_cg = Sprite.__inh_cg
          saved_cb = Sprite.__inh_cb
          saved_ca = Sprite.__inh_ca
          saved_z = Sprite.__inh_z
          saved_cam = Sprite.__inh_camera
          saved_blend_id = Sprite.__inh_blend_id
          saved_shader = Sprite.__inh_shader
          saved_uniforms = Sprite.__inh_uniforms

          @parent.__populate_inherited_from_ancestors
          p_cr = Sprite.__inh_cr
          p_cg = Sprite.__inh_cg
          p_cb = Sprite.__inh_cb
          p_ca = Sprite.__inh_ca
          p_z = Sprite.__inh_z
          p_cam = Sprite.__inh_camera
          p_blend_id = Sprite.__inh_blend_id
          p_shader = Sprite.__inh_shader
          p_uniforms = Sprite.__inh_uniforms

          Sprite.__set_inh(saved_depth, saved_parent, saved_cr, saved_cg, saved_cb, saved_ca, saved_z, saved_cam, saved_blend_id, saved_shader, saved_uniforms)
        end

        __sync_color_cache(@color) unless @cached_color.equal?(@color)
        __sync_alpha_cache(@alpha) unless @cached_alpha == @alpha
        __sync_blend_cache(@blend) unless @cached_blend.equal?(@blend)

        eff_cr = p_cr * @cr
        eff_cg = p_cg * @cg
        eff_cb = p_cb * @cb
        eff_ca = p_ca * (@ca * @alpha_f)
        eff_z = p_z + @z
        eff_cam = @ui_inherit_camera ? p_cam : @camera
        eff_blend_id = (@blend_id >= 0) ? @blend_id : p_blend_id
        eff_shader = @shader ? @shader : p_shader
        eff_uniforms = @shader ? @uniforms : p_uniforms

        prev_depth = Sprite.__inh_depth
        prev_parent = Sprite.__inh_parent
        prev_cr = Sprite.__inh_cr
        prev_cg = Sprite.__inh_cg
        prev_cb = Sprite.__inh_cb
        prev_ca = Sprite.__inh_ca
        prev_z = Sprite.__inh_z
        prev_cam = Sprite.__inh_camera
        prev_blend_id = Sprite.__inh_blend_id
        prev_shader = Sprite.__inh_shader
        prev_uniforms = Sprite.__inh_uniforms

        Sprite.__set_inh(prev_depth + 1, self, eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)

        if @on_draw_proc
          @on_draw_proc.call(self)
        else
          draw_self
        end

        if @children
          if @clip_children
            cx, cy, cw, ch = clip_bounds
            if cw > 0.0 && ch > 0.0
              prev_ox, prev_oy = ui_push_clip(cx, cy, cw, ch, z: eff_z)
              draw_children
              Zenoo::Window.pop_clip_scope(prev_ox, prev_oy)
            end
          else
            draw_children
          end
        end

        draw_overlay
        Sprite.__set_inh(prev_depth, prev_parent, prev_cr, prev_cg, prev_cb, prev_ca, prev_z, prev_cam, prev_blend_id, prev_shader, prev_uniforms)
      end

      # @api private
      def __populate_inherited_from_ancestors
        if @parent
          @parent.__populate_inherited_from_ancestors
          p_cr = Sprite.__inh_cr
          p_cg = Sprite.__inh_cg
          p_cb = Sprite.__inh_cb
          p_ca = Sprite.__inh_ca
          p_z = Sprite.__inh_z
          p_cam = Sprite.__inh_camera
          p_blend_id = Sprite.__inh_blend_id
          p_shader = Sprite.__inh_shader
          p_uniforms = Sprite.__inh_uniforms
        else
          p_cr = 1.0
          p_cg = 1.0
          p_cb = 1.0
          p_ca = 1.0
          p_z = 0.0
          p_cam = false
          p_blend_id = -1
          p_shader = nil
          p_uniforms = nil
        end

        __sync_color_cache(@color) unless @cached_color.equal?(@color)
        __sync_alpha_cache(@alpha) unless @cached_alpha == @alpha
        __sync_blend_cache(@blend) unless @cached_blend.equal?(@blend)

        eff_cr = p_cr * @cr
        eff_cg = p_cg * @cg
        eff_cb = p_cb * @cb
        eff_ca = p_ca * (@ca * @alpha_f)
        eff_z = p_z + @z
        eff_cam = @ui_inherit_camera ? p_cam : @camera
        eff_blend_id = (@blend_id >= 0) ? @blend_id : p_blend_id
        eff_shader = @shader ? @shader : p_shader
        eff_uniforms = @shader ? @uniforms : p_uniforms

        Sprite.__set_inh(Sprite.__inh_depth, self, eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)
      end

      # @api private
      def __draw_popup_with_context
        prev_depth = Sprite.__inh_depth
        prev_parent = Sprite.__inh_parent
        prev_cr = Sprite.__inh_cr
        prev_cg = Sprite.__inh_cg
        prev_cb = Sprite.__inh_cb
        prev_ca = Sprite.__inh_ca
        prev_z = Sprite.__inh_z
        prev_cam = Sprite.__inh_camera
        prev_blend_id = Sprite.__inh_blend_id
        prev_shader = Sprite.__inh_shader
        prev_uniforms = Sprite.__inh_uniforms

        __populate_inherited_from_ancestors
        Sprite.__set_inh(prev_depth + 1, self,
                         Sprite.__inh_cr, Sprite.__inh_cg, Sprite.__inh_cb, Sprite.__inh_ca,
                         Sprite.__inh_z, Sprite.__inh_camera, Sprite.__inh_blend_id,
                         Sprite.__inh_shader, Sprite.__inh_uniforms)
        draw_popup
        Sprite.__set_inh(prev_depth, prev_parent, prev_cr, prev_cg, prev_cb, prev_ca, prev_z, prev_cam, prev_blend_id, prev_shader, prev_uniforms)
      end

      # @api private
      def draw_overlay
      end

      # @api private
      def ui_font
        theme.font || Font.default
      end

      # @api private
      def ui_z
        Sprite.__inh_depth > 0 ? Sprite.__inh_z : world_z
      end

      # @api private
      def ui_camera?
        Sprite.__inh_depth > 0 ? Sprite.__inh_camera : world_camera?
      end

      # @api private
      def ui_blend
        bid = Sprite.__inh_depth > 0 ? Sprite.__inh_blend_id : @blend_id
        bid >= 0 ? bid : :alpha
      end

      # @api private
      def ui_color(col)
        return nil if col.nil?
        return col if Sprite.__inh_depth <= 0
        cr = Sprite.__inh_cr
        cg = Sprite.__inh_cg
        cb = Sprite.__inh_cb
        ca = Sprite.__inh_ca
        return col if cr == 1.0 && cg == 1.0 && cb == 1.0 && ca == 1.0
        c4 = Backend.normalize_color(col)
        [(c4[0] * cr * 255.0).round, (c4[1] * cg * 255.0).round, (c4[2] * cb * 255.0).round, (c4[3] * ca * 255.0).round]
      end

      # @api private
      def ui_push_clip(cx, cy, cw, ch, z: nil)
        actual_z = z.nil? ? ui_z : z.to_f
        if ui_camera?
          x0, y0 = Zenoo::Window.to_screen(cx, cy)
          x1, y1 = Zenoo::Window.to_screen(cx + cw, cy + ch)
          sx = x0 < x1 ? x0 : x1
          sy = y0 < y1 ? y0 : y1
          sw = (x1 - x0).abs
          sh = (y1 - y0).abs
          Zenoo::Window.push_clip_scope(sx, sy, sw, sh, local: false, z: actual_z)
        else
          Zenoo::Window.push_clip_scope(cx, cy, cw, ch, local: false, z: actual_z)
        end
      end

      # @api private
      def ui_draw_rect(x, y, w, h, color: nil, radius: 0.0, border_color: nil, border_width: nil,
                       shadow_blur: 0.0, shadow_color: nil, angle: 0.0, pivot: nil, image: nil, z: nil)
        eff_col = color ? ui_color(color) : (image ? ui_color(:white) : nil)
        eff_bd  = border_color ? ui_color(border_color) : nil
        eff_sh  = shadow_color ? ui_color(shadow_color) : nil
        Zenoo::Window.draw_rect(
          x, y, w, h,
          color: eff_col, radius: radius,
          border_color: eff_bd, border_width: border_width,
          shadow_blur: shadow_blur, shadow_color: eff_sh,
          angle: angle, pivot: pivot, image: image,
          blend: ui_blend, camera: ui_camera?, z: (z.nil? ? ui_z : z.to_f)
        )
      end

      # @api private
      def ui_draw_circle(x, y, r, ry = nil, color: nil, border_color: nil, border_width: nil, z: nil)
        eff_col = color ? ui_color(color) : nil
        eff_bd  = border_color ? ui_color(border_color) : nil
        Zenoo::Window.draw_circle(
          x, y, r, ry,
          color: eff_col, border_color: eff_bd, border_width: border_width,
          blend: ui_blend, camera: ui_camera?, z: (z.nil? ? ui_z : z.to_f)
        )
      end

      # @api private
      def ui_draw_triangle(x1, y1, x2, y2, x3, y3, color: :white, z: nil)
        Zenoo::Window.draw_triangle(
          x1, y1, x2, y2, x3, y3,
          color: ui_color(color), blend: ui_blend, camera: ui_camera?, z: (z.nil? ? ui_z : z.to_f)
        )
      end

      # @api private
      def ui_draw_line(x1, y1, x2, y2, color: :white, width: 1.0, z: nil)
        Zenoo::Window.draw_line(
          x1, y1, x2, y2,
          color: ui_color(color), width: width,
          blend: ui_blend, camera: ui_camera?, z: (z.nil? ? ui_z : z.to_f)
        )
      end

      # @api private
      def ui_draw_text(x, y, text, size: 14, color: :white, align: :left, valign: :top, font: nil, z: nil)
        Zenoo::Window.draw_text(
          x, y, text,
          font: font || ui_font, size: size, color: ui_color(color),
          align: align, valign: valign,
          blend: ui_blend, camera: ui_camera?, z: (z.nil? ? ui_z : z.to_f)
        )
      end

      # @api private
      def draw_focus_ring(x, y, w, h, radius: 4.0, z: nil)
        ui_draw_rect(
          x - 1.5, y - 1.5, w + 3.0, h + 3.0,
          radius: radius + 1.5, color: nil,
          border_width: 1.5, border_color: theme.accent_hover, z: z
        )
      end

      # @api private
      def draw_self
        if @image
          __draw_self_with(
            Sprite.__inh_cr, Sprite.__inh_cg, Sprite.__inh_cb, Sprite.__inh_ca,
            Sprite.__inh_z, Sprite.__inh_camera, Sprite.__inh_blend_id,
            Sprite.__inh_shader, Sprite.__inh_uniforms
          )
        end
      end

      # 自身への当たり判定 (Sprite の Collider による統合判定)
      # @api private
      def hit_test_self?(px, py)
        return false if @vanished || !@visible || !@enabled || !@interactive
        col = self.collider
        return false unless col
        if world_camera?
          wx, wy = Zenoo::Window.to_world(px, py)
          Collision.check(UI.point_collider(wx, wy), col)
        else
          Collision.check(UI.point_collider(px, py), col)
        end
      end

      # Z順優先・同Z時は配列末尾（手前）優先で最前面のヒット対象を探索
      # @api private
      def find_hit(px, py)
        return nil if @vanished || !@visible || !@enabled

        ensure_layout
        if (ch_list = @children)
          can_enter_children = true
          if @clip_children
            cx, cy, cw, ch = clip_bounds
            if world_camera?
              wx, wy = Zenoo::Window.to_world(px, py)
              can_enter_children = wx >= cx && wx <= (cx + cw) && wy >= cy && wy <= (cy + ch)
            else
              can_enter_children = px >= cx && px <= (cx + cw) && py >= cy && py <= (cy + ch)
            end
          end

          if can_enter_children
            n = ch_list.length
            if n == 1
              c = ch_list[0]
              if c.is_a?(Widget) && !c.vanished?
                hit = c.find_hit(px, py)
                return hit if hit
              end
            elsif n > 1
              first_z = ch_list[0].z
              has_diff_z = false
              k = 1
              while k < n
                if ch_list[k].z != first_z
                  has_diff_z = true
                  break
                end
                k += 1
              end

              if has_diff_z
                order = []
                k = n - 1
                while k >= 0
                  ins = order.length
                  cz = ch_list[k].z
                  while ins > 0 && ch_list[order[ins - 1]].z < cz
                    ins -= 1
                  end
                  order.insert(ins, k)
                  k -= 1
                end
                k = 0
                while k < n
                  c = ch_list[order[k]]
                  if c.is_a?(Widget) && !c.vanished?
                    hit = c.find_hit(px, py)
                    return hit if hit
                  end
                  k += 1
                end
              else
                i = n - 1
                while i >= 0
                  c = ch_list[i]
                  if c.is_a?(Widget) && !c.vanished?
                    hit = c.find_hit(px, py)
                    return hit if hit
                  end
                  i -= 1
                end
              end
            end
          end
        end

        hit_test_self?(px, py) ? self : nil
      end

      def width=(v)
        old_w = width
        super(v)
        if width != old_w
          sync_collider_shape
          @parent.mark_layout_dirty! if @parent.is_a?(Widget)
        end
      end

      def height=(v)
        old_h = height
        super(v)
        if height != old_h
          sync_collider_shape
          @parent.mark_layout_dirty! if @parent.is_a?(Widget)
        end
      end

      def visible=(v)
        old_v = @visible
        super(v)
        if @visible != old_v
          mark_layout_dirty!
          @parent.mark_layout_dirty! if @parent.is_a?(Widget)
        end
      end

      def __add_child_internal(child)
        super(child)
        mark_layout_dirty!
      end

      def __remove_child_internal(child)
        super(child)
        mark_layout_dirty!
      end

      # 指定の子を最前面（描画配列の末尾）へ移動する
      # @api private
      def bring_child_to_front!(child)
        return false unless @children && @children.include?(child)
        return true if @children.last.equal?(child)
        @children.delete(child)
        @children << child
        true
      end

      # --- イベント受け口 (Module / サブクラス向けフック) ---
      def ensure_layout;                end # @api private
      def mark_layout_dirty!;           end # @api private
      def cursor_shape                 = :arrow # @api private
      def can_focus?                   = false  # @api private
      def captures_text_input?         = false  # @api private
      def on_ui_accept                 = false  # @api private
      def on_ui_cancel                 = false  # @api private
      def on_ui_step(_dx, _dy)         = false  # @api private
      def bring_to_front_on_click?     = false  # @api private
      def on_pointer_enter;            end # @api private
      def on_pointer_move(_mx, _my);   end # @api private
      def on_pointer_leave;            end # @api private
      def on_pointer_down(_mx, _my);   end # @api private
      def on_pointer_drag(_mx, _my);   end # @api private
      def on_pointer_up(_mx, _my, _in); end # @api private
      def on_wheel(_dy)                = false # @api private
      def on_focus;                    end # @api private
      def on_blur;                     end # @api private
      def on_focused_update;           end # @api private
      def hit_test_popup?(_mx, _my)    = false # @api private
      def popup_cursor_shape           = :arrow # @api private
      def on_popup_open;               end # @api private
      def on_popup_close;              end # @api private
      def on_popup_move(_mx, _my);     end # @api private
      def on_popup_down(_mx, _my);     end # @api private
      def on_popup_wheel(_dy)          = false # @api private
      def draw_popup;                  end # @api private
    end

    # クリック操作を提供するミックスイン
    module Clickable
      def pressed? = !!@pressed
      def clicked? = @clicked_frame == UI.frame
      def cursor_shape = :hand # @api private

      def on_click(&block)
        @on_click_proc = block
        self
      end

      # @api private
      def on_pointer_down(mx, my)
        @pressed = true
        super
      end

      # @api private
      def on_pointer_up(mx, my, inside)
        was_pressed = @pressed
        @pressed = false
        trigger_click! if was_pressed && inside && @enabled
        super
      end

      # @api private
      def trigger_click!
        @clicked_frame = UI.frame
        @on_click_proc&.call(self)
      end
    end

    # ドラッグ操作を提供するミックスイン
    module Draggable
      def drag_target
        @drag_target_initialized ? @drag_target : self
      end

      def drag_target=(target)
        @drag_target_initialized = true
        @drag_target = target
      end

      def dragging?    = !!@dragging
      def on_drag_start(_mx, _my); end
      def on_drag(_dx, _dy);       end
      def on_drag_end;             end

      # @api private
      def on_pointer_down(mx, my)
        @dragging = true
        @drag_start_mx = mx
        @drag_start_my = my
        @drag_offset_x = 0.0
        @drag_offset_y = 0.0
        if (tgt = drag_target)
          @drag_origin_x = tgt.x
          @drag_origin_y = tgt.y
        end
        on_drag_start(mx, my)
        super
      end

      # @api private
      def on_pointer_drag(mx, my)
        if @dragging
          dx = mx - @drag_start_mx
          dy = my - @drag_start_my
          @drag_offset_x = dx
          @drag_offset_y = dy
          if (tgt = drag_target)
            tgt.x = @drag_origin_x + dx
            tgt.y = @drag_origin_y + dy
          end
          on_drag(dx, dy)
        end
        super
      end

      # @api private
      def on_pointer_up(mx, my, inside)
        if @dragging
          @dragging = false
          on_drag_end
        end
        super
      end
    end

    # キーボードフォーカス対象を表すミックスイン
    module Focusable
      def can_focus? = @enabled # @api private
      def focus!     = (stage&.set_focus(self); self)
      def blur!      = (stage&.set_focus(nil) if focused?; self)
    end

    # 縦スクロール操作を提供するミックスイン
    module Scrollable
      def scroll_y; @scroll_y; end # 現在の縦スクロール量（ピクセル）

      # @api private
      def init_scrollable
        @scroll_y = 0.0
        @clip_children = true
      end

      def scroll_y=(val)
        max_s = max_scroll_y
        v = val.to_f
        v = 0.0 if v < 0.0
        v = max_s if v > max_s
        if @scroll_y != v
          @scroll_y = v
          mark_layout_dirty!
        end
      end

      def max_scroll_y
        [content_height - height, 0.0].max
      end

      # @api private
      def scroll_offset_y
        @scroll_y || 0.0
      end

      # @api private
      def on_wheel(dy)
        return false if max_scroll_y <= 0.0
        self.scroll_y = (@scroll_y || 0.0) - dy * 28.0
        true
      end
    end
  end
end
