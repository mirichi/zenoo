# frozen_string_literal: true

module Zenoo
  module UI
    # UI ウィジェット基底クラス（単体 Sprite を継承し、UI 専用の親子ツリー・レイアウト・描画継承を持つ）
    class Widget < Sprite
      WorldTransform = Struct.new(
        :dirty,
        :x, :y,
        :pivot_x, :pivot_y,
        :angle,
        :scale_x, :scale_y,
        :cos, :sin
      )

      EMPTY_CHILDREN = [].freeze

      # UI 階層描画時のトップダウン継承コンテキスト（描画ツリー外では @inh_depth == 0）
      @inh_depth = 0
      @inh_parent = nil
      @inh_cr = 1.0
      @inh_cg = 1.0
      @inh_cb = 1.0
      @inh_ca = 1.0
      @inh_z = 0.0
      @inh_camera = false
      @inh_blend_id = -1
      @inh_shader = nil
      @inh_uniforms = nil

      def self.__inh_depth; @inh_depth; end
      def self.__inh_parent; @inh_parent; end
      def self.__inh_cr; @inh_cr; end
      def self.__inh_cg; @inh_cg; end
      def self.__inh_cb; @inh_cb; end
      def self.__inh_ca; @inh_ca; end
      def self.__inh_z; @inh_z; end
      def self.__inh_camera; @inh_camera; end
      def self.__inh_blend_id; @inh_blend_id; end
      def self.__inh_shader; @inh_shader; end
      def self.__inh_uniforms; @inh_uniforms; end

      def self.__set_inh(depth, parent, cr, cg, cb, ca, z, cam, blend_id, shader, uniforms)
        @inh_depth = depth
        @inh_parent = parent
        @inh_cr = cr
        @inh_cg = cg
        @inh_cb = cb
        @inh_ca = ca
        @inh_z = z
        @inh_camera = cam
        @inh_blend_id = blend_id
        @inh_shader = shader
        @inh_uniforms = uniforms
      end

      def parent; @ui_parent; end                # 親ウィジェット (`Widget | nil`)
      def interactive; @interactive; end         # ポインタ当たり判定の有効・無効 (`Boolean`)
      def enabled; @enabled; end                 # 操作の有効・無効 (`Boolean`)
      def enabled=(v); @enabled = v; end         # 操作の有効・無効を設定します
      def clip_children; @clip_children; end     # 子要素を描画領域でクリッピングするか (`Boolean`)
      def clip_children=(v); @clip_children = v; end # 子要素のクリッピング有無を設定します
      def flex; @flex; end                       # `Box` レイアウト時の伸縮ウェイト (`Float | nil`)
      def flex=(v); @flex = v; end               # `Box` レイアウト時の伸縮ウェイトを設定します

      # @api private
      def __raw_children; @ui_children; end

      # ウィジェットを初期化する
      def initialize(x = 0.0, y = 0.0, width: 100.0, height: nil,
                     anchor: :top_left, pivot: :center, z: 0.0, camera: nil, parent: nil,
                     enabled: true, visible: true, interactive: true, clip_children: false,
                     flex: nil, theme: nil, **opts)
        @ui_inherit_camera = camera.nil?
        @ui_parent = nil
        @ui_children = nil
        @ui_world_transform = nil
        super(x, y, nil, width: width, height: height, anchor: anchor, pivot: pivot, z: z, camera: (camera ? true : false), **opts)
        @enabled       = enabled
        self.visible   = !!visible
        @interactive   = !!interactive
        @clip_children = clip_children
        @flex          = flex ? flex.to_f : nil
        @theme         = theme.is_a?(Symbol) ? Theme.new(theme) : theme
        @on_draw_proc  = nil
        set_default_collider if @interactive
        self.parent = parent if parent
      end

      # 親ウィジェットを設定または解除します
      def parent=(new_parent)
        return if @ui_parent.equal?(new_parent)
        if new_parent
          cur = new_parent
          while cur
            raise ArgumentError, "Circular parent hierarchy detected" if cur.equal?(self)
            cur = cur.parent
          end
        end
        @ui_parent.__remove_child_internal(self) if @ui_parent
        @ui_parent = new_parent
        @ui_parent.__add_child_internal(self) if @ui_parent
        dirty_world_geom!
      end

      # 子ウィジェット一覧を返します
      def children
        @ui_children || EMPTY_CHILDREN
      end

      # 子ウィジェットを追加します
      def add_child(child)
        return child unless child
        child.parent = self
        child
      end

      # 子ウィジェットを削除します
      def remove_child(child)
        return nil unless child
        child.parent = nil if @ui_children && @ui_children.include?(child)
        child
      end

      # ルート親ウィジェットを返します
      def root
        cur = self
        while (p = cur.parent)
          cur = p
        end
        cur
      end

      # @api private
      def __reorder_child_to_front(child)
        ch = @ui_children
        return false unless ch && ch.include?(child)
        return true if ch.last.equal?(child)
        ch.delete(child)
        ch << child
        true
      end

      # @api private
      def world_dirty?
        wt = @ui_world_transform
        wt ? wt.dirty : true
      end

      # @api private
      def dirty_world_pos!
        if (wt = @ui_world_transform)
          wt.dirty = true
        end
        __dirty_collider!
        dirty_children_pos! if @ui_children
      end

      # @api private
      def dirty_world_geom!
        if (wt = @ui_world_transform)
          wt.dirty = true
        end
        __dirty_collider!
        if (col = __raw_collider)
          col.dirty_size!
          sync_collider_shape
        end
        dirty_children_geom! if @ui_children
      end

      # @api private
      def dirty_children_pos!
        ch = @ui_children
        return unless ch
        i = 0
        len = ch.length
        while i < len
          ch[i].dirty_world_pos!
          i += 1
        end
      end

      # @api private
      def dirty_children_geom!
        ch = @ui_children
        return unless ch
        i = 0
        len = ch.length
        while i < len
          ch[i].dirty_world_geom!
          i += 1
        end
      end

      # @api private
      def world_transform
        @ui_world_transform ||= WorldTransform.new(true, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 0.0)
      end

      # @api private
      def update_world_transform
        wt = world_transform
        wt.dirty = false
        w = width
        h = height
        sx = scale_x
        sy = scale_y
        ang = angle
        ax = anchor_x
        ay = anchor_y
        px = pivot_x
        py = pivot_y
        if (p = @ui_parent)
          p.update_world_transform if p.world_dirty?
          p_wt = p.world_transform
          p_wpv_x = p_wt.pivot_x
          p_wpv_y = p_wt.pivot_y
          p_sx = p_wt.scale_x
          p_sy = p_wt.scale_y
          p_cos = p_wt.cos
          p_sin = p_wt.sin

          pw = p.width
          ph = p.height
          lx = (p.anchor_x - p.pivot_x) * pw + x
          ly = (p.anchor_y - p.pivot_y) * ph + y

          slx = lx * p_sx
          sly = ly * p_sy
          wt.x = p_wpv_x + slx * p_cos - sly * p_sin
          wt.y = p_wpv_y + slx * p_sin + sly * p_cos

          pv_off_x = (px - ax) * w
          pv_off_y = (py - ay) * h
          if pv_off_x.abs < 0.0001 && pv_off_y.abs < 0.0001
            wt.pivot_x = wt.x
            wt.pivot_y = wt.y
          else
            spv_x = (lx + pv_off_x) * p_sx
            spv_y = (ly + pv_off_y) * p_sy
            wt.pivot_x = p_wpv_x + spv_x * p_cos - spv_y * p_sin
            wt.pivot_y = p_wpv_y + spv_x * p_sin + spv_y * p_cos
          end

          wt.scale_x = p_sx * sx
          wt.scale_y = p_sy * sy
          wt.angle = (p_sx * p_sy < 0.0) ? (p_wt.angle - ang) : (p_wt.angle + ang)
        else
          wt.pivot_x = x + (px - ax) * w
          wt.pivot_y = y + (py - ay) * h
          wt.scale_x = sx
          wt.scale_y = sy
          wt.angle = ang
        end

        if wt.angle == 0.0
          wt.cos = 1.0
          wt.sin = 0.0
        else
          rad = wt.angle * (Math::PI / 180.0)
          wt.cos = Math.cos(rad)
          wt.sin = Math.sin(rad)
        end

        unless @ui_parent
          lx = (ax - px) * w
          ly = (ay - py) * h
          if (lx.abs < 0.0001 && ly.abs < 0.0001) || (wt.angle == 0.0 && sx == 1.0 && sy == 1.0)
            wt.x = x
            wt.y = y
          else
            slx = lx * sx
            sly = ly * sy
            wt.x = wt.pivot_x + slx * wt.cos - sly * wt.sin
            wt.y = wt.pivot_y + slx * wt.sin + sly * wt.cos
          end
        end
      end

      def world_x
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.x
        elsif angle == 0.0 && scale_x == 1.0 && scale_y == 1.0
          x
        else
          wt = world_transform
          update_world_transform if wt.dirty
          wt.x
        end
      end

      def world_y
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.y
        elsif angle == 0.0 && scale_x == 1.0 && scale_y == 1.0
          y
        else
          wt = world_transform
          update_world_transform if wt.dirty
          wt.y
        end
      end

      def world_pivot_x
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.pivot_x
        else
          x + (pivot_x - anchor_x) * width
        end
      end

      def world_pivot_y
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.pivot_y
        else
          y + (pivot_y - anchor_y) * height
        end
      end

      def world_angle
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.angle
        else
          angle
        end
      end

      def world_scale_x
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.scale_x
        else
          scale_x
        end
      end

      def world_scale_y
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.scale_y
        else
          scale_y
        end
      end

      def world_cos
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.cos
        elsif angle == 0.0
          1.0
        else
          wt = world_transform
          update_world_transform if wt.dirty
          wt.cos
        end
      end

      def world_sin
        if @ui_parent
          wt = world_transform
          update_world_transform if wt.dirty
          wt.sin
        elsif angle == 0.0
          0.0
        else
          wt = world_transform
          update_world_transform if wt.dirty
          wt.sin
        end
      end

      def world_z
        @ui_parent ? (@ui_parent.world_z + z) : z
      end

      def world_alpha
        a = alpha.to_f
        return a unless @ui_parent
        pa = @ui_parent.world_alpha / 255.0
        a * pa
      end

      def world_visible?
        return false unless visible && !vanished?
        @ui_parent ? @ui_parent.world_visible? : true
      end

      def x=(v)
        old = x
        super(v)
        dirty_world_pos! if x != old
      end

      def y=(v)
        old = y
        super(v)
        dirty_world_pos! if y != old
      end

      def angle=(v)
        old = angle
        super(v)
        dirty_world_geom! if angle != old
      end

      def scale_x=(v)
        old = scale_x
        super(v)
        dirty_world_geom! if scale_x != old
      end

      def scale_y=(v)
        old = scale_y
        super(v)
        dirty_world_geom! if scale_y != old
      end

      def scale=(v)
        old_sx = scale_x
        old_sy = scale_y
        super(v)
        dirty_world_geom! if scale_x != old_sx || scale_y != old_sy
      end

      def pivot=(v)
        old_px = pivot_x
        old_py = pivot_y
        super(v)
        dirty_world_geom! if pivot_x != old_px || pivot_y != old_py
      end

      def anchor=(v)
        old_ax = anchor_x
        old_ay = anchor_y
        super(v)
        dirty_world_geom! if anchor_x != old_ax || anchor_y != old_ay
      end

      def image=(v)
        super(v)
        dirty_world_geom!
      end

      # @api private
      def __sync_collider
        pw = width
        ph = height
        wpv_x = world_pivot_x
        wpv_y = world_pivot_y
        wsx = world_scale_x
        wsy = world_scale_y
        wang = world_angle
        wcos = world_cos
        wsin = world_sin
        __sync_collider_with_pose(wpv_x, wpv_y, wsx, wsy, wang, wcos, wsin, pw, ph)
      end

      def update
        return if vanished?
        super
        if (ch = @ui_children)
          snapshot = ch.dup
          i = 0
          len = snapshot.length
          while i < len
            c = snapshot[i]
            c.update unless c.vanished?
            i += 1
          end
        end
      end

      def vanish!
        return if vanished?
        if (p = @ui_parent)
          p.__remove_child_internal(self)
          @ui_parent = nil
        end
        __vanish_recursive
      end

      # @api private
      def __vanish_recursive
        return if vanished?
        __vanish_self!
        if (ch = @ui_children)
          snapshot = ch.dup
          i = 0
          len = snapshot.length
          while i < len
            snapshot[i].__vanish_recursive
            i += 1
          end
        end
      end

      def draw_children
        ch = @ui_children
        return unless ch && !ch.empty?
        i = 0
        len = ch.length
        while i < len
          c = ch[i]
          c.draw if c && !c.vanished? && c.visible
          i += 1
        end
      end

      def camera=(val)
        @ui_inherit_camera = val.nil?
        super(val.nil? ? false : !!val)
      end

      def world_camera?
        if @ui_inherit_camera
          (p = parent) ? p.world_camera? : false
        else
          camera
        end
      end

      # 当たり判定の有効・無効を設定する
      def interactive=(v)
        @interactive = !!v
        set_default_collider if @interactive && !__raw_collider
      end

      # @api private
      def collider_radius = nil

      # 自身のサイズやテーマに合わせてコライダー形状を同期する
      # @api private
      def sync_collider_shape
        col = __raw_collider
        return unless col && col.shape_type == Collision::TYPE_RECT
        if (rad = collider_radius)
          col.radius = rad
          __dirty_collider!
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
        p = parent
        @theme || (p.is_a?(Widget) ? p.theme : UI.theme)
      end

      # このウィジェット用の個別テーマを設定する
      def theme=(val)
        @theme = val.is_a?(Symbol) ? Theme.new(val) : val
        dirty_world_geom!
        mark_layout_dirty!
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
        __raw_height || theme.control_height
      end

      # 画面上の描画矩形 (Pivot・Scale 反映)
      # @api private
      def screen_left   = world_pivot_x - pivot_x * width * world_scale_x
      # @api private
      def screen_top    = world_pivot_y - pivot_y * height * world_scale_y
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
        return if vanished? || !visible

        ensure_layout
        p = parent
        if p.nil?
          p_cr = 1.0
          p_cg = 1.0
          p_cb = 1.0
          p_ca = 1.0
          p_z = 0.0
          p_cam = false
          p_blend_id = -1
          p_shader = nil
          p_uniforms = nil
        elsif Widget.__inh_depth > 0 && Widget.__inh_parent.equal?(p)
          p_cr = Widget.__inh_cr
          p_cg = Widget.__inh_cg
          p_cb = Widget.__inh_cb
          p_ca = Widget.__inh_ca
          p_z = Widget.__inh_z
          p_cam = Widget.__inh_camera
          p_blend_id = Widget.__inh_blend_id
          p_shader = Widget.__inh_shader
          p_uniforms = Widget.__inh_uniforms
        else
          saved_depth = Widget.__inh_depth
          saved_parent = Widget.__inh_parent
          saved_cr = Widget.__inh_cr
          saved_cg = Widget.__inh_cg
          saved_cb = Widget.__inh_cb
          saved_ca = Widget.__inh_ca
          saved_z = Widget.__inh_z
          saved_cam = Widget.__inh_camera
          saved_blend_id = Widget.__inh_blend_id
          saved_shader = Widget.__inh_shader
          saved_uniforms = Widget.__inh_uniforms

          p.__populate_inherited_from_ancestors
          p_cr = Widget.__inh_cr
          p_cg = Widget.__inh_cg
          p_cb = Widget.__inh_cb
          p_ca = Widget.__inh_ca
          p_z = Widget.__inh_z
          p_cam = Widget.__inh_camera
          p_blend_id = Widget.__inh_blend_id
          p_shader = Widget.__inh_shader
          p_uniforms = Widget.__inh_uniforms

          Widget.__set_inh(saved_depth, saved_parent, saved_cr, saved_cg, saved_cb, saved_ca, saved_z, saved_cam, saved_blend_id, saved_shader, saved_uniforms)
        end

        __ensure_visual_caches

        eff_cr = p_cr * __cr
        eff_cg = p_cg * __cg
        eff_cb = p_cb * __cb
        eff_ca = p_ca * (__ca * __alpha_f)
        eff_z = p_z + z
        eff_cam = @ui_inherit_camera ? p_cam : camera
        self_bid = __blend_id
        eff_blend_id = (self_bid >= 0) ? self_bid : p_blend_id
        self_sh = shader
        eff_shader = self_sh ? self_sh : p_shader
        eff_uniforms = self_sh ? uniforms : p_uniforms

        prev_depth = Widget.__inh_depth
        prev_parent = Widget.__inh_parent
        prev_cr = Widget.__inh_cr
        prev_cg = Widget.__inh_cg
        prev_cb = Widget.__inh_cb
        prev_ca = Widget.__inh_ca
        prev_z = Widget.__inh_z
        prev_cam = Widget.__inh_camera
        prev_blend_id = Widget.__inh_blend_id
        prev_shader = Widget.__inh_shader
        prev_uniforms = Widget.__inh_uniforms

        Widget.__set_inh(prev_depth + 1, self, eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)

        if @on_draw_proc
          @on_draw_proc.call(self)
        else
          draw_self
        end

        if @ui_children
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
        Widget.__set_inh(prev_depth, prev_parent, prev_cr, prev_cg, prev_cb, prev_ca, prev_z, prev_cam, prev_blend_id, prev_shader, prev_uniforms)
      end

      # @api private
      def __populate_inherited_from_ancestors
        p = parent
        if p
          p.__populate_inherited_from_ancestors
          p_cr = Widget.__inh_cr
          p_cg = Widget.__inh_cg
          p_cb = Widget.__inh_cb
          p_ca = Widget.__inh_ca
          p_z = Widget.__inh_z
          p_cam = Widget.__inh_camera
          p_blend_id = Widget.__inh_blend_id
          p_shader = Widget.__inh_shader
          p_uniforms = Widget.__inh_uniforms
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

        __ensure_visual_caches

        eff_cr = p_cr * __cr
        eff_cg = p_cg * __cg
        eff_cb = p_cb * __cb
        eff_ca = p_ca * (__ca * __alpha_f)
        eff_z = p_z + z
        eff_cam = @ui_inherit_camera ? p_cam : camera
        self_bid = __blend_id
        eff_blend_id = (self_bid >= 0) ? self_bid : p_blend_id
        self_sh = shader
        eff_shader = self_sh ? self_sh : p_shader
        eff_uniforms = self_sh ? uniforms : p_uniforms

        Widget.__set_inh(Widget.__inh_depth, self, eff_cr, eff_cg, eff_cb, eff_ca, eff_z, eff_cam, eff_blend_id, eff_shader, eff_uniforms)
      end

      # @api private
      def __draw_popup_with_context
        prev_depth = Widget.__inh_depth
        prev_parent = Widget.__inh_parent
        prev_cr = Widget.__inh_cr
        prev_cg = Widget.__inh_cg
        prev_cb = Widget.__inh_cb
        prev_ca = Widget.__inh_ca
        prev_z = Widget.__inh_z
        prev_cam = Widget.__inh_camera
        prev_blend_id = Widget.__inh_blend_id
        prev_shader = Widget.__inh_shader
        prev_uniforms = Widget.__inh_uniforms

        __populate_inherited_from_ancestors
        Widget.__set_inh(prev_depth + 1, self,
                         Widget.__inh_cr, Widget.__inh_cg, Widget.__inh_cb, Widget.__inh_ca,
                         Widget.__inh_z, Widget.__inh_camera, Widget.__inh_blend_id,
                         Widget.__inh_shader, Widget.__inh_uniforms)
        draw_popup
        Widget.__set_inh(prev_depth, prev_parent, prev_cr, prev_cg, prev_cb, prev_ca, prev_z, prev_cam, prev_blend_id, prev_shader, prev_uniforms)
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
        Widget.__inh_depth > 0 ? Widget.__inh_z : world_z
      end

      # @api private
      def ui_camera?
        Widget.__inh_depth > 0 ? Widget.__inh_camera : world_camera?
      end

      # @api private
      def ui_blend
        bid = Widget.__inh_depth > 0 ? Widget.__inh_blend_id : __blend_id
        bid >= 0 ? bid : :alpha
      end

      # @api private
      def ui_color(col)
        return nil if col.nil?
        return col if Widget.__inh_depth <= 0
        cr = Widget.__inh_cr
        cg = Widget.__inh_cg
        cb = Widget.__inh_cb
        ca = Widget.__inh_ca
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
        img = image
        return unless img
        eff_cr = Widget.__inh_cr
        eff_cg = Widget.__inh_cg
        eff_cb = Widget.__inh_cb
        eff_ca = Widget.__inh_ca
        eff_z = Widget.__inh_z
        eff_cam = Widget.__inh_camera
        eff_blend_id = Widget.__inh_blend_id
        eff_shader = Widget.__inh_shader
        eff_uniforms = Widget.__inh_uniforms

        if @ui_parent
          dx = world_pivot_x
          dy = world_pivot_y
          wsx = world_scale_x
          wsy = world_scale_y
          w_ang = world_angle
          anc_x = pivot_x
          anc_y = pivot_y
        else
          dx = x
          dy = y
          wsx = scale_x
          wsy = scale_y
          w_ang = angle
          anc_x = anchor_x
          anc_y = anchor_y
        end

        draw_w = (__raw_width || img.width).to_f
        draw_h = (__raw_height || img.height).to_f

        if img.is_a?(Mesh)
          img.sync_to_gpu_if_dirty!
          mesh_blend = (eff_blend_id >= 0) ? eff_blend_id : nil
          Zenoo::Window.__draw_vertex_buffer_fast(
            dx, dy, img.vertex_buffer, draw_w, draw_h,
            anc_x, anc_y, pivot_x, pivot_y,
            wsx, wsy, w_ang,
            eff_cr, eff_cg, eff_cb, eff_ca,
            mesh_blend, eff_shader, eff_uniforms,
            eff_cam, eff_z, draw_offset_x, draw_offset_y
          )
        elsif img.is_a?(Zenoo::VertexBuffer)
          vbuf_blend = (eff_blend_id >= 0) ? eff_blend_id : nil
          Zenoo::Window.__draw_vertex_buffer_fast(
            dx, dy, img, draw_w, draw_h,
            anc_x, anc_y, pivot_x, pivot_y,
            wsx, wsy, w_ang,
            eff_cr, eff_cg, eff_cb, eff_ca,
            vbuf_blend, eff_shader, eff_uniforms,
            eff_cam, eff_z, draw_offset_x, draw_offset_y
          )
        else
          final_blend_id = (eff_blend_id >= 0) ? eff_blend_id : Zenoo::BlendMode::ALPHA
          Zenoo::Window.__draw_sprite_fast(
            dx, dy, draw_w, draw_h,
            anc_x, anc_y, pivot_x, pivot_y,
            wsx, wsy, w_ang,
            eff_cr, eff_cg, eff_cb, eff_ca,
            final_blend_id, img, eff_shader || Zenoo::Window.default_sprite_shader, eff_uniforms,
            eff_cam, eff_z, false, nil,
            draw_offset_x, draw_offset_y
          )
        end
      end

      # 自身への当たり判定 (Sprite の Collider による統合判定)
      # @api private
      def hit_test_self?(px, py)
        return false if vanished? || !visible || !@enabled || !@interactive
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
        return nil if vanished? || !visible || !@enabled

        ensure_layout
        if (ch_list = __raw_children)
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
          dirty_world_geom!
          sync_collider_shape
          p = parent
          p.mark_layout_dirty! if p.is_a?(Widget)
        end
      end

      def height=(v)
        old_h = height
        super(v)
        if height != old_h
          dirty_world_geom!
          sync_collider_shape
          p = parent
          p.mark_layout_dirty! if p.is_a?(Widget)
        end
      end

      def visible=(v)
        old_v = visible
        super(v)
        if visible != old_v
          mark_layout_dirty!
          p = parent
          p.mark_layout_dirty! if p.is_a?(Widget)
        end
      end

      def __add_child_internal(child)
        @ui_children ||= []
        @ui_children << child unless @ui_children.include?(child)
        mark_layout_dirty!
      end

      def __remove_child_internal(child)
        @ui_children.delete(child) if @ui_children
        mark_layout_dirty!
      end

      # 指定の子を最前面（描画配列の末尾）へ移動する
      # @api private
      def bring_child_to_front!(child)
        __reorder_child_to_front(child)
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
