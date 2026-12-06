# frozen_string_literal: true

require_relative 'bone'

module Zenoo
  # ====================================================================
  # 2D スキニングメッシュ (SkinnedMesh)
  # 画像を格子状メッシュに自動分割し、ボーン (Bone / Sprite) 階層と
  # ウェイトマップ (Image) を用いて頂点シェーダーで高速にスキニング変形します。
  # ====================================================================
  class SkinnedMesh
    MAX_BONES = 8

    SKINNED_VERTEX_SHADER = <<~'GLSL'
      #version 330 core
      layout (location = 0) in vec2  in_pos;
      layout (location = 1) in vec2  in_uv;
      layout (location = 2) in vec4  in_color;
      layout (location = 3) in vec4  in_inst_mat;
      layout (location = 4) in vec4  in_inst_trans;
      layout (location = 5) in vec4  in_inst_color;
      layout (location = 6) in vec4  in_inst_uv;

      uniform vec2 u_resolution;
      uniform float u_flip_y;
      uniform sampler2D u_weight_map;
      uniform vec4 u_weight_uv_rect;     // u0, v0, uw, vh (SubImage 対応)
      uniform int u_weight_mode;         // 0: 1ボーン, 1: 2ボーン輝度グラデーション, 2: RGBA 4チャンネル, 3: 8ボーン(自動折り返し等)
      uniform int u_bone_count;
      uniform vec4 u_bone_m[8];          // 各ボーンの回転・拡大縮小 2x2 行列 (m00, m01, m10, m11)
      uniform vec4 u_bone_t[8];          // 各ボーンの平行移動ベクトル (tx, ty, 0, 0)
      uniform vec2 u_bind_origin;        // バインド時の画像左上座標 (tl_x, tl_y)
      uniform vec4 u_view;               // tx, ty, zoom, 0 (カメラ・画面オフセット)
      uniform vec4 u_tint;               // 全体乗算カラー (r, g, b, a)

      out vec4 v_color;
      out vec2 v_uv;

      vec2 transform_bone(int idx, vec2 p) {
          vec4 m = u_bone_m[idx];
          vec2 t = u_bone_t[idx].xy;
          return vec2(m.x * p.x + m.y * p.y + t.x,
                      m.z * p.x + m.w * p.y + t.y);
      }

      void main() {
          vec2 norm_uv = in_uv;
          vec2 w_uv = u_weight_uv_rect.xy + norm_uv * u_weight_uv_rect.zw;
          vec4 w_tex = texture(u_weight_map, w_uv);

          vec2 bind_pos = in_pos + u_bind_origin;
          vec2 skinned_pos = bind_pos;

          if (u_bone_count <= 0) {
              skinned_pos = bind_pos;
          } else if (u_bone_count == 1 || u_weight_mode == 0) {
              skinned_pos = transform_bone(0, bind_pos);
          } else if (u_weight_mode == 1) {
              // 2ボーン 白黒(輝度/R)グラデーションモード: 黒(0.0)=Bone0, 白(1.0)=Bone1
              float t = clamp(w_tex.r, 0.0, 1.0);
              vec2 p0 = transform_bone(0, bind_pos);
              vec2 p1 = transform_bone(1, bind_pos);
              skinned_pos = mix(p0, p1, t);
          } else if (u_weight_mode == 3) {
              // 連続チェーンモード (ボーン数 2..8): Rチャンネルに正規化されたチェーン位置 (0.0 .. 1.0) が格納されている
              float pos_f = clamp(w_tex.r, 0.0, 1.0) * float(u_bone_count - 1);
              int idx0 = int(floor(pos_f));
              int idx1 = min(idx0 + 1, u_bone_count - 1);
              float frac_t = pos_f - float(idx0);
              // smoothstep 補間で関節の折れを滑らかにする
              float smooth_t = frac_t * frac_t * (3.0 - 2.0 * frac_t);
              vec2 p0 = transform_bone(idx0, bind_pos);
              vec2 p1 = transform_bone(idx1, bind_pos);
              skinned_pos = mix(p0, p1, smooth_t);
          } else {
              // RGBA 4チャンネル独立ウェイトモード (R=Bone0, G=Bone1, B=Bone2, A=Bone3)
              float w0 = w_tex.r;
              float w1 = (u_bone_count > 1) ? w_tex.g : 0.0;
              float w2 = (u_bone_count > 2) ? w_tex.b : 0.0;
              float w3 = (u_bone_count > 3) ? w_tex.a : 0.0;
              float sum = w0 + w1 + w2 + w3;
              if (sum > 0.0001) {
                  float inv_sum = 1.0 / sum;
                  w0 *= inv_sum;
                  w1 *= inv_sum;
                  w2 *= inv_sum;
                  w3 *= inv_sum;
                  skinned_pos = transform_bone(0, bind_pos) * w0;
                  if (u_bone_count > 1 && w1 > 0.0) skinned_pos += transform_bone(1, bind_pos) * w1;
                  if (u_bone_count > 2 && w2 > 0.0) skinned_pos += transform_bone(2, bind_pos) * w2;
                  if (u_bone_count > 3 && w3 > 0.0) skinned_pos += transform_bone(3, bind_pos) * w3;
              } else {
                  skinned_pos = transform_bone(0, bind_pos);
              }
          }

          float zoom = (u_view.z == 0.0) ? 1.0 : u_view.z;
          vec2 screen_pos = skinned_pos * zoom + u_view.xy;

          vec2 ndc = (screen_pos / u_resolution) * 2.0 - 1.0;
          float flip = (u_flip_y == 0.0) ? -1.0 : u_flip_y;
          ndc.y = ndc.y * flip;
          gl_Position = vec4(ndc, 0.0, 1.0);

          v_color = u_tint * in_color;
          v_uv = in_inst_uv.xy + in_uv * in_inst_uv.zw;
      }
    GLSL

    # スキニング用シェーダーを返す（初回呼び出し時にコンパイル）
    #
    # - 戻り値: `Zenoo::Shader`
    def self.shader
      @shader ||= Shader.new(SKINNED_VERTEX_SHADER, Shaders::DEFAULT_SPRITE_FRAGMENT)
    end

    # 内部用: GL コンテキスト破棄前にスキニング用シェーダーキャッシュを解放する
    def self.__release_shader
      sh = @shader
      @shader = nil
      sh.__release_native if sh
    end

    def image; @image; end             # 描画するテクスチャ画像 (`Image`)
    def bones; @bones; end             # 影響を与えるボーン配列 (`Array<Bone, Sprite>`)
    def weight_map; @weight_map; end   # 重み付け用ウェイトマップ画像 (`Image | nil`)
    def div_x; @div_x; end             # メッシュの横分割数
    def div_y; @div_y; end             # メッシュの縦分割数
    def mesh; @mesh; end               # 内部の頂点メッシュ (`Zenoo::Mesh`)
    def x; @x; end                     # バインド時の配置基準 X 座標
    def y; @y; end                     # バインド時の配置基準 Y 座標
    def anchor; @anchor; end           # 画像の配置アンカー (`:top_left`, `:center` 等)
    def z; @z; end                     # 描画深度 Z
    def z=(v); @z = v; end             # 描画深度 Z を設定します
    def blend; @blend; end             # 描画ブレンドモード (`:alpha`, `:add` 等)
    def blend=(v); @blend = v; end     # 描画ブレンドモードを設定します
    def alpha; @alpha; end             # 不透明度 (`0..255`)
    def alpha=(v); @alpha = v; end     # 不透明度 (`0..255`) を設定します
    def color; @color; end             # 乗算カラー
    def color=(v); @color = v; end     # 乗算カラーを設定します
    def visible; @visible; end         # 描画の有効・無効 (`Boolean`)
    def visible=(v); @visible = v; end # 描画の有効・無効を設定します
    def camera; @camera; end           # カメラ変換の追従有無 (`Boolean`)
    def camera=(v); @camera = v; end   # カメラ変換の追従有無を設定します
    def weight_mode; @weight_mode; end # ウェイト解釈モード (`:auto`, `:gradient`, `:rgba`, `:chain`)

    # スキニングメッシュを初期化する
    #
    # - `image` (`Image`): 描画するテクスチャ画像
    # - `bones:` (`Array<Bone, Sprite>`): 影響を与えるボーンの配列（最大 8 本）
    # - `weight_map:` (`Image`, `nil`): 重み付け用ウェイトマップ画像（省略時はボーン配置から自動生成）
    # - `weight_mode:` (`Symbol`): ウェイト解釈モード（`:auto`, `:gradient`, `:rgba`, `:chain`）
    # - `div_x:` (`Integer`): メッシュの横分割数
    # - `div_y:` (`Integer`): メッシュの縦分割数
    # - `x:` (`Float`, `nil`): バインド時の配置基準 X 座標（省略時は先頭ボーン位置または `0.0`）
    # - `y:` (`Float`, `nil`): バインド時の配置基準 Y 座標
    # - `anchor:` (`Symbol`, `Array<Float>`): 画像の配置アンカー（`:top_left`, `:center` 等）
    # - `z:` (`Float`): 描画深度 Z
    # - `blend:` (`Symbol`): ブレンドモード（`:alpha`, `:add` 等）
    # - `alpha:` (`Integer`): 不透明度（`0 〜 255`）
    # - `color:` (`Color`, `Symbol`, `Array<Integer>`): 乗算カラー
    # - `camera:` (`Boolean`): カメラ変換の追従有無
    def initialize(image,
                   bones: [],
                   weight_map: nil,
                   weight_mode: :auto,
                   div_x: 16,
                   div_y: 16,
                   x: nil,
                   y: nil,
                   anchor: :top_left,
                   z: 0.0,
                   blend: :alpha,
                   alpha: 255,
                   color: :white,
                   camera: true)
      @image = image
      @bones = Array(bones)
      @div_x = [div_x.to_i, 1].max
      @div_y = [div_y.to_i, 1].max
      @anchor = anchor
      @anchor_x, @anchor_y = Collision.parse_anchor(anchor)

      if x.nil? && y.nil? && !@bones.empty?
        @x = @bones[0].world_pivot_x
        @y = @bones[0].world_pivot_y
      else
        @x = (x || 0.0).to_f
        @y = (y || 0.0).to_f
      end

      @z = z.to_f
      @blend = blend || :alpha
      @alpha = alpha
      @color = color
      @visible = true
      @camera = camera.nil? ? true : camera
      @weight_mode = weight_mode

      @bind_poses = []
      @bone_m_data = Array.new(MAX_BONES * 4, 0.0)
      @bone_t_data = Array.new(MAX_BONES * 4, 0.0)

      build_mesh
      bind!

      if weight_map
        self.weight_map = weight_map
      else
        generate_auto_weight_map!
      end
    end

    # バインド基準 X 座標を設定する
    #
    # - `v` (`Float`): X 座標
    def x=(v)
      @x = v.to_f
    end

    # バインド基準 Y 座標を設定する
    #
    # - `v` (`Float`): Y 座標
    def y=(v)
      @y = v.to_f
    end

    # 画像の配置アンカーを設定する
    #
    # - `v` (`Symbol`, `Array<Float>`): アンカー指定（`:top_left`, `:center` 等）
    def anchor=(v)
      @anchor = v
      @anchor_x, @anchor_y = Collision.parse_anchor(v)
    end

    # ウェイトモードを設定する
    def weight_mode=(v)
      @weight_mode = v
      resolve_weight_mode
    end

    # ウェイト画像の設定
    #
    # - `img` (`Image`): ウェイトマップ画像
    def weight_map=(img)
      @weight_map = img
      if @weight_map && @weight_map.is_a?(Image)
        @weight_map.texture_filter = :linear
      end
      resolve_weight_mode
    end

    # 現在のボーン群のワールド姿勢を「初期姿勢（バインドポーズ）」として記憶します
    #
    # - 戻り値: `self`
    def bind!
      img_w = @image ? @image.width.to_f : 0.0
      img_h = @image ? @image.height.to_f : 0.0
      @bind_tl_x = @x - @anchor_x * img_w
      @bind_tl_y = @y - @anchor_y * img_h
      @bind_poses.clear
      @bones.first(MAX_BONES).each do |b|
        wx = b.world_pivot_x
        wy = b.world_pivot_y
        sx = b.world_scale_x
        sy = b.world_scale_y
        cos_v = b.world_cos
        sin_v = b.world_sin

        inv_sx = sx.abs > 0.00001 ? (1.0 / sx) : 1.0
        inv_sy = sy.abs > 0.00001 ? (1.0 / sy) : 1.0

        # ワールド座標 P からボーンローカル座標 L への逆変換:
        # Lx = ((Px - wx) * cos + (Py - wy) * sin) / sx
        # Ly = (-(Px - wx) * sin + (Py - wy) * cos) / sy
        im00 = cos_v * inv_sx
        im01 = sin_v * inv_sx
        im10 = -sin_v * inv_sy
        im11 = cos_v * inv_sy
        itx  = -(im00 * wx + im01 * wy)
        ity  = -(im10 * wx + im11 * wy)

        @bind_poses << [im00, im01, im10, im11, itx, ity, wx, wy]
      end
      self
    end

    # ボーン配置から自動で滑らかな重みマップ (Image) を生成
    #
    # - `width:` (`Integer`): 生成するウェイトマップの幅（最小 4）
    # - `height:` (`Integer`): 生成するウェイトマップの高さ（最小 4）
    # - 戻り値: `Zenoo::Image`
    def generate_auto_weight_map!(width: 64, height: 64)
      w = [width.to_i, 4].max
      h = [height.to_i, 4].max
      w_img = Image.new(w, h)

      bone_count = [@bones.length, MAX_BONES].min
      if bone_count <= 1
        w_img.clear(:white)
        @weight_map = w_img
        @resolved_weight_mode = 0
        return w_img
      end

      img_w = @image ? @image.width.to_f : 1.0
      img_h = @image ? @image.height.to_f : 1.0
      tl_x = @x - @anchor_x * img_w
      tl_y = @y - @anchor_y * img_h

      # 各ボーンの線分 [始点x, 始点y, 終点x, 終点y] を収集
      segments = @bones.first(bone_count).map do |b|
        ax = b.world_pivot_x
        ay = b.world_pivot_y
        tx, ty = b.is_a?(Bone) ? b.tip_world_pos : [ax, ay]
        [ax, ay, tx, ty]
      end

      # すべてのボーンが親子チェーンとして直列につながっているか、または2ボーンかを判定
      use_chain = (@weight_mode == :chain) ||
                  (@weight_mode == :gradient && bone_count == 2) ||
                  (@weight_mode == :auto && (bone_count == 2 || bone_count > 4 || is_serial_chain?))

      if use_chain
        # 末端ボーンが length == 0 かつ子なしの場合は単なる先端マーカなのでスキニング対象から除外
        active_bones = bone_count
        if active_bones > 2
          last_b = @bones[active_bones - 1]
          if (!last_b.is_a?(Bone) || last_b.length <= 0.0001) && last_b.children.empty?
            active_bones -= 1
          end
        end

        h.times do |py|
          v = (py + 0.5) / h.to_f
          wy = tl_y + v * img_h
          w.times do |px|
            u = (px + 0.5) / w.to_f
            wx = tl_x + u * img_w

            # 各ボーン線分への最短距離に応じた逆距離加重で、連続ボーンインデックス (0.0 .. active_bones-1) を算出
            num = 0.0
            den = 0.0
            active_bones.times do |i|
              ax, ay, bx, by = segments[i]
              dx = bx - ax
              dy = by - ay
              len_sq = dx * dx + dy * dy
              if len_sq > 0.0001
                t = (((wx - ax) * dx + (wy - ay) * dy) / len_sq).clamp(0.0, 1.0)
                proj_x = ax + t * dx
                proj_y = ay + t * dy
              else
                proj_x = ax
                proj_y = ay
              end
              dist_sq = (wx - proj_x) * (wx - proj_x) + (wy - proj_y) * (wy - proj_y)
              wt = 1.0 / (dist_sq + 36.0)**2
              num += i.to_f * wt
              den += wt
            end

            val = (den > 0.0 && active_bones > 1) ? ((num / den) / (active_bones - 1).to_f).clamp(0.0, 1.0) : 0.0
            c = (val * 255.0).round.clamp(0, 255)
            w_img.raw_set_pixel_rgba(px, py, c, c, c, 255)
          end
        end
        w_img.sync
        w_img.texture_filter = :linear
        @weight_map = w_img
        @active_bone_count = active_bones
        @resolved_weight_mode = (active_bones == 2) ? 1 : 3
      else
        # RGBA 4ボーン逆距離ウェイトマップ
        segments4 = segments.first(4)
        seg_count = segments4.length
        weights = [0.0, 0.0, 0.0, 0.0]

        h.times do |py|
          v = (py + 0.5) / h.to_f
          wy = tl_y + v * img_h
          w.times do |px|
            u = (px + 0.5) / w.to_f
            wx = tl_x + u * img_w

            weights[0] = 0.0
            weights[1] = 0.0
            weights[2] = 0.0
            weights[3] = 0.0
            sum = 0.0
            idx = 0
            while idx < seg_count
              seg = segments4[idx]
              ax = seg[0]
              ay = seg[1]
              bx = seg[2]
              by = seg[3]
              dx = bx - ax
              dy = by - ay
              len_sq = dx * dx + dy * dy
              if len_sq > 0.0001
                t = (((wx - ax) * dx + (wy - ay) * dy) / len_sq).clamp(0.0, 1.0)
                proj_x = ax + t * dx
                proj_y = ay + t * dy
              else
                proj_x = ax
                proj_y = ay
              end
              dist_sq = (wx - proj_x) * (wx - proj_x) + (wy - proj_y) * (wy - proj_y)
              wt = 1.0 / (dist_sq + 25.0)**1.5
              weights[idx] = wt
              sum += wt
              idx += 1
            end

            if sum > 0.0
              r = ((weights[0] / sum) * 255.0).round.clamp(0, 255)
              g = ((weights[1] / sum) * 255.0).round.clamp(0, 255)
              b = ((weights[2] / sum) * 255.0).round.clamp(0, 255)
              a = ((weights[3] / sum) * 255.0).round.clamp(0, 255)
            else
              r = 255; g = 0; b = 0; a = 0
            end
            w_img.raw_set_pixel_rgba(px, py, r, g, b, a)
          end
        end
        w_img.sync
        w_img.texture_filter = :linear
        @weight_map = w_img
        @active_bone_count = [bone_count, 4].min
        @resolved_weight_mode = 2
      end

      w_img
    end

    # スキニングメッシュを描画する
    #
    # - `z:` (`Float`, `nil`): 描画深度 Z の一時上書き（省略時は `@z`）
    # - `blend:` (`Symbol`, `nil`): ブレンドモードの一時上書き
    # - `shader:` (`Shader`, `nil`): シェーダーの一時上書き
    def draw(z: nil, blend: nil, shader: nil)
      return unless @visible && @image && @mesh

      update_bone_uniforms

      eff_z = z ? z.to_f : @z
      eff_blend = blend || @blend
      eff_shader = shader || self.class.shader

      img_w = @image.width.to_f
      img_h = @image.height.to_f
      cur_tl_x = @x - @anchor_x * img_w
      cur_tl_y = @y - @anchor_y * img_h
      shift_x = cur_tl_x - @bind_tl_x
      shift_y = cur_tl_y - @bind_tl_y

      # カメラ変換の取得
      cam = @camera ? Window.active_camera : nil
      if cam
        cz, cam_ox, cam_oy = cam.view
        view_vec = [cam_ox + Window.__offset_x + shift_x * cz, cam_oy + Window.__offset_y + shift_y * cz, cz, 0.0]
      else
        view_vec = [Window.__offset_x + shift_x, Window.__offset_y + shift_y, 1.0, 0.0]
      end

      # 乗算カラーとアルファ
      c_col = Backend.normalize_color(@color || :white)
      af = (@alpha ? @alpha.to_f / 255.0 : 1.0).clamp(0.0, 1.0)
      eff_blend_id = Backend.normalize_blend_mode(eff_blend)
      tint_a = c_col[3].to_f * af
      if eff_blend_id == BlendMode::PREMULTIPLIED || eff_blend_id == BlendMode::MULTIPLY
        tint_vec = [c_col[0].to_f * tint_a, c_col[1].to_f * tint_a, c_col[2].to_f * tint_a, tint_a]
      else
        tint_vec = [c_col[0].to_f, c_col[1].to_f, c_col[2].to_f, tint_a]
      end

      w_uv = @weight_map ? @weight_map.uv : [0.0, 0.0, 1.0, 1.0]
      bone_count = @active_bone_count || [@bones.length, MAX_BONES].min

      uniforms = {
        u_weight_map: @weight_map,
        u_weight_uv_rect: w_uv,
        u_weight_mode: @resolved_weight_mode || 1,
        u_bone_count: bone_count,
        u_bone_m: @bone_m_packed,
        u_bone_t: @bone_t_packed,
        u_bind_origin: [@bind_tl_x, @bind_tl_y],
        u_view: view_vec,
        u_tint: tint_vec
      }

      @mesh.draw(z: eff_z, blend: eff_blend, shader: eff_shader, image: @image, uniforms: uniforms, camera: false)
    end

    private

    def is_serial_chain?
      return true if @bones.length <= 2
      (@bones.length - 1).times do |i|
        return false unless @bones[i + 1].parent.equal?(@bones[i])
      end
      true
    end

    def resolve_weight_mode
      bone_count = [@bones.length, MAX_BONES].min
      @active_bone_count = bone_count
      case @weight_mode
      when :gradient
        @resolved_weight_mode = 1
      when :rgba
        @resolved_weight_mode = 2
      when :chain
        @resolved_weight_mode = 3
      else
        if bone_count <= 1
          @resolved_weight_mode = 0
        elsif bone_count == 2
          @resolved_weight_mode = 1
        elsif bone_count <= 4
          @resolved_weight_mode = 2
        else
          @resolved_weight_mode = 3
        end
      end
    end

    def update_bone_uniforms
      bone_count = [@bones.length, MAX_BONES].min
      i = 0
      while i < bone_count
        b = @bones[i]
        bp = @bind_poses[i]
        if bp
          im00, im01, im10, im11, itx, ity = bp
          wx = b.world_pivot_x
          wy = b.world_pivot_y
          sx = b.world_scale_x
          sy = b.world_scale_y
          cos_v = b.world_cos
          sin_v = b.world_sin

          # 現在のボーンローカル -> ワールド変換行列 W:
          # Wx = sx * cos * Lx - sy * sin * Ly + wx
          # Wy = sx * sin * Lx + sy * cos * Ly + wy
          wm00 = sx * cos_v
          wm01 = -sy * sin_v
          wm10 = sx * sin_v
          wm11 = sy * cos_v

          # 合成変換 M = W * InvBind:
          m00 = wm00 * im00 + wm01 * im10
          m01 = wm00 * im01 + wm01 * im11
          m10 = wm10 * im00 + wm11 * im10
          m11 = wm10 * im01 + wm11 * im11
          tx  = wm00 * itx  + wm01 * ity + wx
          ty  = wm10 * itx  + wm11 * ity + wy

          base = i * 4
          @bone_m_data[base]     = m00
          @bone_m_data[base + 1] = m01
          @bone_m_data[base + 2] = m10
          @bone_m_data[base + 3] = m11

          @bone_t_data[base]     = tx
          @bone_t_data[base + 1] = ty
          @bone_t_data[base + 2] = 0.0
          @bone_t_data[base + 3] = 0.0
        end
        i += 1
      end

      @bone_m_packed = @bone_m_data.pack("f*")
      @bone_t_packed = @bone_t_data.pack("f*")
    end

    # 画像を div_x × div_y のインデックス付き格子メッシュ (Mesh.grid) として VRAM 上に構築
    def build_mesh
      return unless @image

      @mesh = Mesh.grid(
        @image,
        cols: @div_x,
        rows: @div_y,
        shader: self.class.shader,
        blend: @blend
      )
    end
  end
end

SkinnedMesh = Zenoo::SkinnedMesh

Zenoo::Window.__register_native_shutdown_hook(
  -> { Zenoo::SkinnedMesh.__release_shader }
)
