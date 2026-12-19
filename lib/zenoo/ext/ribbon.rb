# frozen_string_literal: true

require_relative '../mesh'

module Zenoo
  # ====================================================================
  # リボン・剣閃・軌跡（トレイル）描画拡張クラス (`require 'zenoo/ext/ribbon'`)
  #
  # 内部に格子メッシュ (`Zenoo::Mesh`) を保持し、中心線の点列に沿って法線方向へ厚みを持たせた
  # 滑らかな帯状メッシュ（剣の軌跡・ミサイル煙・レーザー・触手等）を構築・描画します。
  #
  # 使い方 1: 座標を `push(x, y)` するだけの軌跡（トレイル）モード
  #   trail = Ribbon.new(trail_img, max_points: 25, width: 36.0, fade: true, taper: true, blend: :add)
  #   trail.push(head_x, head_y)
  #   trail.draw
  #
  # 使い方 2: 任意の背骨・触手点列を毎フレーム渡すスパインモード
  #   body = Ribbon.new(skin_img, cols: 23, rows: 2, width: widths_array)
  #   body.set_points(spine_points)
  #   body.mesh.deform { |v| ... } # 内部 Mesh への追加頂点変形も併用可能
  #   body.draw
  # ====================================================================
  class Ribbon
    def mesh; @mesh; end                               # 内部の格子メッシュ (`Zenoo::Mesh`)
    def points; @points; end                           # 履歴モード (`push`) の保持点列 (`Array<Array<Float>>`)
    def max_points; @max_points; end                   # 履歴モード (`push`) の最大保持点数 (`Integer`)
    def width; @width; end                             # リボンの太さ（ピクセル数値または各節の太さ配列）
    def width=(v); @width = v; end                     # リボンの太さを設定します
    def fade; @fade; end                               # 先頭から末端へ透明度を減衰させるか (`Boolean`)
    def fade=(v); @fade = !!v; end                     # 透明度減衰の有無を設定します
    def taper; @taper; end                             # 先頭から末端へ太さを細くするか (`Boolean`)
    def taper=(v); @taper = !!v; end                   # 太さ減衰の有無を設定します
    def start_alpha; @start_alpha; end                 # 先頭の不透明度 (`0.0..255.0`)
    def start_alpha=(v); @start_alpha = v.to_f; end    # 先頭の不透明度を設定します
    def end_alpha; @end_alpha; end                     # 末端の不透明度 (`0.0..255.0`)
    def end_alpha=(v); @end_alpha = v.to_f; end        # 末端の不透明度を設定します
    def image; @mesh.image; end                        # テクスチャ画像 (`Image | nil`)
    def image=(v); @mesh.image = v; end                # テクスチャ画像を設定します
    def shader; @mesh.shader; end                      # カスタムシェーダー (`Shader | nil`)
    def shader=(v); @mesh.shader = v; end              # カスタムシェーダーを設定します
    def uniforms; @mesh.uniforms; end                  # シェーダーユニフォーム (`Hash | nil`)
    def uniforms=(v); @mesh.uniforms = v; end          # シェーダーユニフォームを設定します
    def blend; @mesh.blend; end                        # ブレンドモード (`Symbol`)
    def blend=(v); @mesh.blend = v; end                # ブレンドモードを設定します

    # リボン・軌跡オブジェクトを生成する
    #
    # - `image` (`Image`, `nil`): リボンに貼るテクスチャ（`nil` の場合は単色頂点カラーリボン）
    # - `max_points:` (`Integer`): `push` 履歴モードで保持する最大座標数（デフォルト: `24`）
    # - `cols:` (`Integer`, `nil`): メッシュの長手方向分割数（省略時は `max_points - 1`）
    # - `rows:` (`Integer`): メッシュの幅方向分割数（デフォルト: `2`）
    # - `width:` (`Numeric`, `Array<Numeric>`): リボンの太さ（px、または節ごとの太さ配列）
    # - `fade:` (`Boolean`): `true` で末端に向かって透明度を減衰
    # - `taper:` (`Boolean`): `true` で末端に向かって太さを減衰
    # - `start_alpha:` (`Numeric`): `fade: true` 時の先頭不透明度（`0〜255`）
    # - `end_alpha:` (`Numeric`): `fade: true` 時の末端不透明度（`0〜255`）
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 初期頂点カラー
    # - `shader:` (`Shader`, `nil`): カスタムシェーダー
    # - `uniforms:` (`Hash`, `nil`): シェーダーユニフォーム
    # - `blend:` (`Symbol`): ブレンドモード（`:alpha`, `:add` 等）
    def initialize(image = nil,
                   max_points: 24,
                   cols: nil,
                   rows: 2,
                   width: 24.0,
                   fade: false,
                   taper: false,
                   start_alpha: 255.0,
                   end_alpha: 0.0,
                   color: :white,
                   shader: nil,
                   uniforms: nil,
                   blend: :alpha)
      @max_points = [max_points.to_i, 2].max
      nx = [(cols ? cols.to_i : (@max_points - 1)), 1].max
      ny = [rows.to_i, 1].max
      @width = width
      @fade = !!fade
      @taper = !!taper
      @start_alpha = start_alpha.to_f
      @end_alpha = end_alpha.to_f
      @points = []
      @has_geometry = false

      if image
        @mesh = Mesh.grid(image, cols: nx, rows: ny, color: color, shader: shader, uniforms: uniforms, blend: blend)
      else
        @mesh = Mesh.grid(64, 64, cols: nx, rows: ny, color: color, shader: shader, uniforms: uniforms, blend: blend)
      end
    end

    def max_points=(v)
      @max_points = [v.to_i, 2].max
      while @points.length > @max_points
        @points.pop
      end
    end

    # 先頭（最新位置）に座標を追加し、軌跡リボンを更新する
    #
    # - `x` (`Numeric`): 先頭 X 座標
    # - `y` (`Numeric`): 先頭 Y 座標
    # - 戻り値: `self`
    def push(x, y)
      fx = x.to_f
      fy = y.to_f
      if @points.length >= @max_points
        reused = @points.pop
        reused[0] = fx
        reused[1] = fy
        @points.unshift(reused)
      else
        @points.unshift([fx, fy])
      end

      __build_geometry(@points, @width, @fade, @taper, @start_alpha, @end_alpha) if @points.length >= 2
      self
    end

    # 軌跡履歴を空にクリアする（再び 2 点以上集まるまで描画を休止）
    #
    # - 戻り値: `self`
    def clear
      @points.clear
      @has_geometry = false
      self
    end

    # ワープ移動時などに全履歴点を指定座標で初期化する（引数省略時は `clear` と同等）
    #
    # - `x` (`Numeric`, `nil`): 初期 X 座標
    # - `y` (`Numeric`, `nil`): 初期 Y 座標
    # - 戻り値: `self`
    def reset(x = nil, y = nil)
      if x.nil? || y.nil?
        return clear
      end
      fx = x.to_f
      fy = y.to_f
      @points.clear
      i = 0
      while i < @max_points
        @points << [fx, fy]
        i += 1
      end
      __build_geometry(@points, @width, @fade, @taper, @start_alpha, @end_alpha)
      self
    end

    # 中心線の点列 `[[x0, y0], [x1, y1], ...]`（2点以上）からリボン形状を直接構築する
    #
    # - `pts` (`Array<Array<Numeric>>`): 中心線の点列（2点以上）
    # - `width:` (`Numeric`, `Array<Numeric>`, `nil`): 太さの上書き（省略時は `self.width`）
    # - `fade:` (`Boolean`, `nil`): 透明度減衰の上書き（省略時は `self.fade`）
    # - `taper:` (`Boolean`, `nil`): 太さ減衰の上書き（省略時は `self.taper`）
    # - `start_alpha:` (`Numeric`, `nil`): 先頭不透明度の上書き（`0〜255`）
    # - `end_alpha:` (`Numeric`, `nil`): 末端不透明度の上書き（`0〜255`）
    # - 戻り値: `self`
    def set_points(pts, width: nil, fade: nil, taper: nil, start_alpha: nil, end_alpha: nil)
      if pts.nil? || pts.length < 2
        @has_geometry = false
        return self
      end
      eff_w = width.nil? ? @width : width
      eff_fade = fade.nil? ? @fade : !!fade
      eff_taper = taper.nil? ? @taper : !!taper
      eff_sa = start_alpha.nil? ? @start_alpha : start_alpha.to_f
      eff_ea = end_alpha.nil? ? @end_alpha : end_alpha.to_f
      __build_geometry(pts, eff_w, eff_fade, eff_taper, eff_sa, eff_ea)
      self
    end

    # リボンを描画する（2点未満の未構築時は描画しない）
    def draw(x = 0.0, y = 0.0,
             anchor: :top_left,
             pivot: :center,
             color: :white,
             angle: 0.0,
             scale: nil,
             scale_x: 1.0,
             scale_y: 1.0,
             alpha: 255,
             blend: nil,
             shader: nil,
             image: nil,
             uniforms: nil,
             camera: true,
             z: 0.0)
      return unless @has_geometry
      @mesh.draw(
        x, y,
        anchor: anchor,
        pivot: pivot,
        color: color,
        angle: angle,
        scale: scale,
        scale_x: scale_x,
        scale_y: scale_y,
        alpha: alpha,
        blend: blend,
        shader: shader,
        image: image,
        uniforms: uniforms,
        camera: camera,
        z: z
      )
    end

    private

    def __build_geometry(pts, w_spec, use_fade, use_taper, sa_255, ea_255)
      nx = @mesh.cols
      ny = @mesh.rows
      return unless nx && ny

      pts_len = pts.length
      return if pts_len < 2

      half_w_base = w_spec.is_a?(Numeric) ? (w_spec.to_f * 0.5) : 12.0
      sa = (sa_255.to_f * Mesh::INV_255).clamp(0.0, 1.0)
      ea = (ea_255.to_f * Mesh::INV_255).clamp(0.0, 1.0)

      verts = @mesh.vertices
      stride_x = nx + 1
      inv_nx = 1.0 / nx.to_f
      inv_ny = 1.0 / ny.to_f
      last_pt = pts_len - 1

      ix = 0
      while ix <= nx
        t = ix * inv_nx
        pos_f = t * last_pt
        idx0 = pos_f.floor
        idx1 = idx0 + 1
        idx1 = last_pt if idx1 > last_pt
        frac = pos_f - idx0

        p0 = pts[idx0]
        p1 = pts[idx1]
        cx = p0[0].to_f + (p1[0].to_f - p0[0].to_f) * frac
        cy = p0[1].to_f + (p1[1].to_f - p0[1].to_f) * frac

        tan_i0 = idx0 > 0 ? (idx0 - 1) : 0
        tan_i1 = idx0 + 1
        tan_i1 = last_pt if tan_i1 > last_pt
        dx = pts[tan_i1][0].to_f - pts[tan_i0][0].to_f
        dy = pts[tan_i1][1].to_f - pts[tan_i0][1].to_f
        len = Math.sqrt(dx * dx + dy * dy)
        if len > 0.0001
          nx_v = -dy / len
          ny_v = dx / len
        else
          nx_v = 0.0
          ny_v = 1.0
        end

        if w_spec.is_a?(Array)
          w0 = w_spec[idx0].to_f
          w1_raw = w_spec[idx1]
          w1 = w1_raw ? w1_raw.to_f : w0
          hw = (w0 + (w1 - w0) * frac) * 0.5
        else
          hw = half_w_base
        end
        hw *= (1.0 - t) if use_taper
        col_alpha = use_fade ? (sa + (ea - sa) * t) : -1.0

        iy = 0
        while iy <= ny
          v_ratio = (iy * inv_ny) * 2.0 - 1.0
          vi = (iy * stride_x + ix) * Mesh::VERTEX_STRIDE
          verts[vi]     = cx + nx_v * hw * v_ratio
          verts[vi + 1] = cy + ny_v * hw * v_ratio
          verts[vi + 7] = col_alpha if col_alpha >= 0.0
          iy += 1
        end
        ix += 1
      end

      @mesh.mark_dirty!
      @has_geometry = true
    end
  end
end

Ribbon = Zenoo::Ribbon
