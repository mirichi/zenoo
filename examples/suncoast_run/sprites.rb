# frozen_string_literal: true

module SuncoastRun
  # 外部画像アセット不要のプロシージャル・アーケードスプライト生成器
  class SpriteAtlas
    def white_tex; @white_tex; end
    def player_cars; @player_cars; end
    def player_hair; @player_hair; end
    def player_brake_glow; @player_brake_glow; end
    def traffic_cars; @traffic_cars; end
    def props; @props; end
    def gate_start; @gate_start; end
    def gate_checkpoint; @gate_checkpoint; end
    def gate_goal; @gate_goal; end
    def shadow_car; @shadow_car; end
    def smoke_puff; @smoke_puff; end
    def fork_signs; @fork_signs; end

    def initialize
      @white_tex = Zenoo::Image.new(4, 4)
      Zenoo::Image.render_to(@white_tex) { Zenoo::Window.clear([255, 255, 255, 255]) }

      @player_cars = build_player_cars
      @player_hair = build_player_hair_frames
      @player_brake_glow = build_brake_glow
      @traffic_cars = build_traffic_cars
      @props = build_props
      @gate_start = build_arch_gate("START", [225, 58, 48, 255], [250, 238, 210, 255], false)
      @gate_checkpoint = build_arch_gate("CHECKPOINT", [42, 138, 92, 255], [252, 244, 218, 255], false)
      @gate_goal = build_arch_gate("GOAL", [215, 165, 42, 255], [255, 252, 238, 255], true)
      @fork_signs = build_fork_signs
      @shadow_car = build_shadow
      @smoke_puff = build_smoke_puff
    end

    def get_prop(kind)
      @props[kind]
    end

    def get_fork_sign(stage_id)
      @fork_signs[stage_id]
    end

    private

    # 自車: 赤いクラシック・オープンカー (5段階ステア: -2, -1, 0, +1, +2)
    def build_player_cars
      steers = [-2, -1, 0, 1, 2]
      imgs = []
      i = 0
      while i < steers.length
        st = steers[i]
        img = Zenoo::Image.new(240, 128)
        Zenoo::Image.render_to(img) do
          Zenoo::Window.clear([0, 0, 0, 0])
          cx = 120.0
          shift = st * 8.0
          body_lean = 0.0

          # 前輪 (ステア時に少し内側/外側から覗く)
          if st != 0
            fw_x = (st < 0) ? (cx - 72.0 + shift * 0.4) : (cx + 46.0 + shift * 0.4)
            Zenoo::Window.draw_rect(fw_x, 56.0, 24.0, 32.0, radius: 5.0, color: [24, 24, 28, 255])
          end

          # リアタイヤ (左右)
          Zenoo::Window.draw_rect(cx - 84.0, 74.0, 34.0, 44.0, radius: 7.0, color: [22, 22, 26, 255])
          Zenoo::Window.draw_rect(cx + 50.0, 74.0, 34.0, 44.0, radius: 7.0, color: [22, 22, 26, 255])
          # タイヤハイライト
          Zenoo::Window.draw_rect(cx - 80.0, 78.0, 12.0, 20.0, radius: 3.0, color: [48, 50, 56, 255])
          Zenoo::Window.draw_rect(cx + 68.0, 78.0, 12.0, 20.0, radius: 3.0, color: [48, 50, 56, 255])

          # フロントノーズ・ボディ上部の奥行き (ステアで少しずれる)
          nx = cx + shift * 0.85
          Zenoo::Window.draw_triangle(
            nx - 58.0, 46.0 + body_lean * 0.4,
            nx + 58.0, 46.0 - body_lean * 0.4,
            cx - 72.0, 70.0,
            color: [195, 32, 28, 255]
          )
          Zenoo::Window.draw_triangle(
            nx + 58.0, 46.0 - body_lean * 0.4,
            cx + 72.0, 70.0,
            cx - 72.0, 70.0,
            color: [195, 32, 28, 255]
          )

          # コックピット内側 (落ち着いたタン革シート)
          Zenoo::Window.draw_rect(nx - 50.0, 36.0, 100.0, 30.0, radius: 8.0, color: [52, 34, 24, 255])
          # 左右ヘッドレスト (助手席・運転席)
          Zenoo::Window.draw_rect(nx - 38.0, 28.0, 26.0, 24.0, radius: 7.0, color: [204, 152, 98, 255])
          Zenoo::Window.draw_rect(nx + 12.0, 28.0, 26.0, 24.0, radius: 7.0, color: [204, 152, 98, 255])
          Zenoo::Window.draw_rect(nx - 34.0, 31.0, 18.0, 8.0, radius: 4.0, color: [226, 178, 122, 255])
          Zenoo::Window.draw_rect(nx + 16.0, 31.0, 18.0, 8.0, radius: 4.0, color: [226, 178, 122, 255])

          # ドライバーと助手席の人物シルエット (左ハンドル)
          Zenoo::Window.draw_circle(nx - 25.0, 36.0, 10.0, color: [38, 30, 28, 255]) # ドライバー肩
          Zenoo::Window.draw_circle(nx - 25.0, 23.0, 7.5, color: [236, 196, 162, 255]) # 顔
          Zenoo::Window.draw_circle(nx - 25.0, 20.0, 8.2, color: [72, 46, 28, 255]) # 髪
          Zenoo::Window.draw_circle(nx + 25.0, 37.0, 9.5, color: [242, 235, 224, 255]) # パッセンジャー白いシャツ
          Zenoo::Window.draw_circle(nx + 25.0, 24.0, 7.0, color: [240, 200, 168, 255])

          # フロントガラス (水色反射 + 銀フレーム)
          Zenoo::Window.draw_rect(nx - 52.0, 21.0, 104.0, 18.0, radius: 5.0,
                                  color: [165, 218, 242, 160],
                                  border_color: [220, 228, 235, 255], border_width: 2.5)
          Zenoo::Window.draw_line(nx - 34.0, 24.0, nx - 16.0, 35.0, color: [245, 252, 255, 190], width: 3.0)

          # リアフェンダー＆ワイドボディ (赤いクラシックカーの象徴)
          Zenoo::Window.draw_rect(cx - 82.0, 62.0, 164.0, 36.0, radius: 10.0, color: [224, 38, 32, 255])
          # トランク上面のハイライト
          Zenoo::Window.draw_rect(cx - 66.0, 56.0, 132.0, 14.0, radius: 5.0, color: [244, 72, 58, 255])
          # サイドルーバー風の彫りライン
          Zenoo::Window.draw_rect(cx - 78.0, 70.0, 18.0, 16.0, radius: 3.0, color: [152, 20, 18, 255])
          Zenoo::Window.draw_rect(cx + 60.0, 70.0, 18.0, 16.0, radius: 3.0, color: [152, 20, 18, 255])

          # テールランプパネル (黒帯)
          Zenoo::Window.draw_rect(cx - 72.0, 70.0, 144.0, 16.0, radius: 3.0, color: [34, 24, 24, 255])
          # テールランプ (オレンジ外＋赤内)
          Zenoo::Window.draw_rect(cx - 68.0, 72.0, 14.0, 12.0, radius: 2.0, color: [242, 148, 36, 255])
          Zenoo::Window.draw_rect(cx - 52.0, 72.0, 22.0, 12.0, radius: 2.0, color: [232, 34, 28, 255])
          Zenoo::Window.draw_rect(cx + 30.0, 72.0, 22.0, 12.0, radius: 2.0, color: [232, 34, 28, 255])
          Zenoo::Window.draw_rect(cx + 54.0, 72.0, 14.0, 12.0, radius: 2.0, color: [242, 148, 36, 255])

          # ナンバープレート
          Zenoo::Window.draw_rect(cx - 16.0, 73.0, 32.0, 12.0, radius: 2.0, color: [242, 238, 222, 255])
          Zenoo::Window.draw_rect(cx - 12.0, 77.0, 24.0, 4.0, color: [48, 72, 128, 255])

          # リアバンパー下回り & デュアルマフラー
          Zenoo::Window.draw_rect(cx - 76.0, 90.0, 152.0, 11.0, radius: 4.0, color: [40, 40, 44, 255])
          Zenoo::Window.draw_circle(cx - 46.0, 100.0, 5.5, color: [195, 200, 208, 255])
          Zenoo::Window.draw_circle(cx - 46.0, 100.0, 3.0, color: [24, 24, 28, 255])
          Zenoo::Window.draw_circle(cx + 46.0, 100.0, 5.5, color: [195, 200, 208, 255])
          Zenoo::Window.draw_circle(cx + 46.0, 100.0, 3.0, color: [24, 24, 28, 255])
        end
        imgs << img
        i += 1
      end
      imgs
    end

    # 走行風になびくパッセンジャーの髪 (2フレーム)
    def build_player_hair_frames
      frames = []
      f = 0
      while f < 2
        img = Zenoo::Image.new(64, 36)
        Zenoo::Image.render_to(img) do
          Zenoo::Window.clear([0, 0, 0, 0])
          dy = (f == 0) ? 0.0 : 3.5
          Zenoo::Window.draw_circle(24.0, 16.0, 9.0, color: [232, 190, 72, 255])
          Zenoo::Window.draw_circle(34.0, 15.0 + dy, 8.0, color: [218, 174, 58, 255])
          Zenoo::Window.draw_circle(44.0, 16.0 - dy * 0.6, 6.5, color: [236, 198, 82, 255])
          Zenoo::Window.draw_circle(52.0, 18.0 + dy * 0.5, 4.5, color: [208, 164, 52, 255])
        end
        frames << img
        f += 1
      end
      frames
    end

    # ブレーキ/夜間用のテールランプ発光オーバレイ
    def build_brake_glow
      img = Zenoo::Image.new(240, 128)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_circle(68.0, 78.0, 24.0, color: [255, 65, 35, 190])
        Zenoo::Window.draw_circle(172.0, 78.0, 24.0, color: [255, 65, 35, 190])
        Zenoo::Window.draw_rect(54.0, 71.0, 26.0, 14.0, radius: 4.0, color: [255, 185, 140, 255])
        Zenoo::Window.draw_rect(160.0, 71.0, 26.0, 14.0, radius: 4.0, color: [255, 185, 140, 255])
      end
      img
    end

    # 一般トラフィック車 4種
    def build_traffic_cars
      specs = [
        # 0: クリーム色セダン
        { body: [238, 224, 182, 255], top: [248, 238, 206, 255], roof: [224, 206, 162, 255], tall: false, surf: false },
        # 1: スカイブルーのワゴン (サーフボード付き)
        { body: [78, 168, 214, 255],  top: [112, 194, 234, 255], roof: [238, 238, 232, 255], tall: true,  surf: true },
        # 2: ミント＆白のレトロバン
        { body: [86, 178, 148, 255],  top: [244, 242, 232, 255], roof: [244, 242, 232, 255], tall: true,  surf: false },
        # 3: サンイエローのスポーツカー
        { body: [242, 188, 46, 255],  top: [252, 214, 88, 255],  roof: [46, 48, 56, 255],    tall: false, surf: false }
      ]

      imgs = []
      i = 0
      while i < specs.length
        sp = specs[i]
        img = Zenoo::Image.new(196, 116)
        Zenoo::Image.render_to(img) do
          Zenoo::Window.clear([0, 0, 0, 0])
          cx = 98.0

          # タイヤ
          Zenoo::Window.draw_rect(cx - 66.0, 70.0, 26.0, 38.0, radius: 6.0, color: [24, 24, 28, 255])
          Zenoo::Window.draw_rect(cx + 40.0, 70.0, 26.0, 38.0, radius: 6.0, color: [24, 24, 28, 255])

          if sp[:tall]
            # ワゴン・バン系ルーフ
            Zenoo::Window.draw_rect(cx - 56.0, 20.0, 112.0, 42.0, radius: 10.0, color: sp[:roof])
            Zenoo::Window.draw_rect(cx - 46.0, 27.0, 92.0, 22.0, radius: 4.0, color: [72, 102, 128, 255])
            Zenoo::Window.draw_line(cx - 26.0, 30.0, cx - 10.0, 46.0, color: [168, 206, 232, 170], width: 3.0)
            if sp[:surf]
              # 屋根上のサーフボード
              Zenoo::Window.draw_rect(cx - 38.0, 11.0, 44.0, 10.0, radius: 5.0, color: [245, 112, 68, 255])
              Zenoo::Window.draw_rect(cx - 28.0, 14.0, 24.0, 4.0, radius: 2.0, color: [255, 245, 220, 255])
            end
          else
            # セダン・スポーツ系キャビン
            Zenoo::Window.draw_rect(cx - 48.0, 28.0, 96.0, 34.0, radius: 10.0, color: sp[:roof])
            Zenoo::Window.draw_rect(cx - 40.0, 33.0, 80.0, 18.0, radius: 4.0, color: [68, 96, 122, 255])
            Zenoo::Window.draw_line(cx - 24.0, 35.0, cx - 12.0, 48.0, color: [168, 206, 232, 170], width: 3.0)
          end

          # メインボディ
          Zenoo::Window.draw_rect(cx - 64.0, 52.0, 128.0, 38.0, radius: 8.0, color: sp[:body])
          Zenoo::Window.draw_rect(cx - 56.0, 54.0, 112.0, 10.0, radius: 4.0, color: sp[:top])

          # リアランプ＆ガーニッシュ
          Zenoo::Window.draw_rect(cx - 56.0, 65.0, 112.0, 13.0, radius: 3.0, color: [44, 42, 46, 255])
          Zenoo::Window.draw_rect(cx - 53.0, 67.0, 22.0, 9.0, radius: 2.0, color: [238, 52, 42, 255])
          Zenoo::Window.draw_rect(cx + 31.0, 67.0, 22.0, 9.0, radius: 2.0, color: [238, 52, 42, 255])
          Zenoo::Window.draw_rect(cx - 12.0, 68.0, 24.0, 8.0, radius: 2.0, color: [236, 234, 220, 255])

          # バンパー
          Zenoo::Window.draw_rect(cx - 60.0, 84.0, 120.0, 10.0, radius: 3.0, color: [64, 66, 72, 255])
          Zenoo::Window.draw_rect(cx - 56.0, 86.0, 112.0, 3.0, radius: 1.5, color: [185, 190, 198, 255])
        end
        imgs << img
        i += 1
      end
      imgs
    end

    # 沿道オブジェクト群
    def build_props
      table = {}

      # 1. ヤシの木 (左向き・右向き)
      table[:palm_l] = build_palm(-1.0)
      table[:palm_r] = build_palm(1.0)

      # 2. 針葉樹 (高原)
      pine = Zenoo::Image.new(136, 220)
      Zenoo::Image.render_to(pine) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_rect(58.0, 166.0, 20.0, 52.0, radius: 4.0, color: [104, 68, 42, 255])
        Zenoo::Window.draw_triangle(68.0, 12.0, 22.0, 96.0, 114.0, 96.0, color: [40, 118, 58, 255])
        Zenoo::Window.draw_triangle(68.0, 48.0, 14.0, 142.0, 122.0, 142.0, color: [32, 102, 48, 255])
        Zenoo::Window.draw_triangle(68.0, 90.0, 8.0, 184.0, 128.0, 184.0, color: [26, 86, 40, 255])
        # 木漏れ日ハイライト
        Zenoo::Window.draw_triangle(68.0, 18.0, 42.0, 82.0, 68.0, 82.0, color: [68, 154, 78, 255])
        Zenoo::Window.draw_triangle(68.0, 54.0, 34.0, 126.0, 68.0, 126.0, color: [56, 138, 68, 255])
      end
      table[:pine] = pine

      # 3. 柱サボテン (赤土渓谷)
      cactus = Zenoo::Image.new(110, 190)
      Zenoo::Image.render_to(cactus) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_rect(44.0, 20.0, 22.0, 168.0, radius: 11.0, color: [54, 134, 66, 255])
        Zenoo::Window.draw_rect(48.0, 26.0, 6.0, 154.0, radius: 3.0, color: [84, 168, 90, 255])
        # 左腕
        Zenoo::Window.draw_rect(18.0, 74.0, 28.0, 16.0, radius: 8.0, color: [54, 134, 66, 255])
        Zenoo::Window.draw_rect(18.0, 42.0, 16.0, 48.0, radius: 8.0, color: [54, 134, 66, 255])
        # 右腕
        Zenoo::Window.draw_rect(64.0, 92.0, 28.0, 16.0, radius: 8.0, color: [48, 120, 58, 255])
        Zenoo::Window.draw_rect(76.0, 56.0, 16.0, 52.0, radius: 8.0, color: [48, 120, 58, 255])
      end
      table[:cactus] = cactus

      # 4. 赤岩メサ (渓谷)
      rock = Zenoo::Image.new(180, 140)
      Zenoo::Image.render_to(rock) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_triangle(18.0, 138.0, 46.0, 32.0, 102.0, 138.0, color: [176, 86, 54, 255])
        Zenoo::Window.draw_triangle(46.0, 32.0, 128.0, 38.0, 102.0, 138.0, color: [198, 104, 66, 255])
        Zenoo::Window.draw_triangle(128.0, 38.0, 166.0, 138.0, 102.0, 138.0, color: [138, 62, 42, 255])
        Zenoo::Window.draw_rect(46.0, 78.0, 92.0, 10.0, radius: 3.0, color: [148, 68, 44, 255])
      end
      table[:red_rock] = rock

      # 5. ビーチパラソル (砂浜)
      parasol = Zenoo::Image.new(120, 136)
      Zenoo::Image.render_to(parasol) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_rect(57.0, 44.0, 6.0, 90.0, color: [236, 232, 218, 255])
        Zenoo::Window.draw_triangle(60.0, 14.0, 10.0, 52.0, 110.0, 52.0, color: [228, 56, 48, 255])
        Zenoo::Window.draw_triangle(60.0, 14.0, 35.0, 52.0, 85.0, 52.0, color: [250, 246, 236, 255])
        Zenoo::Window.draw_triangle(60.0, 14.0, 52.0, 52.0, 68.0, 52.0, color: [228, 56, 48, 255])
      end
      table[:parasol] = parasol

      # 6. 風車 (牧草地)
      windmill = Zenoo::Image.new(180, 240)
      Zenoo::Image.render_to(windmill) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_triangle(90.0, 56.0, 46.0, 238.0, 134.0, 238.0, color: [222, 206, 182, 255])
        Zenoo::Window.draw_triangle(90.0, 28.0, 58.0, 74.0, 122.0, 74.0, color: [168, 68, 48, 255])
        Zenoo::Window.draw_rect(76.0, 184.0, 28.0, 54.0, radius: 4.0, color: [108, 68, 44, 255])
        # 4枚羽根 (斜めX字)
        Zenoo::Window.draw_line(34.0, 26.0, 146.0, 138.0, color: [132, 86, 52, 255], width: 12.0, cap: :round)
        Zenoo::Window.draw_line(146.0, 26.0, 34.0, 138.0, color: [132, 86, 52, 255], width: 12.0, cap: :round)
        Zenoo::Window.draw_circle(90.0, 82.0, 10.0, color: [92, 58, 36, 255])
      end
      table[:windmill] = windmill

      # 7. 灯台 (港湾トワイライト)
      lighthouse = Zenoo::Image.new(128, 250)
      Zenoo::Image.render_to(lighthouse) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_triangle(64.0, 42.0, 34.0, 248.0, 94.0, 248.0, color: [242, 240, 234, 255])
        Zenoo::Window.draw_rect(42.0, 96.0, 44.0, 32.0, color: [212, 54, 46, 255])
        Zenoo::Window.draw_rect(38.0, 162.0, 52.0, 34.0, color: [212, 54, 46, 255])
        # 灯室
        Zenoo::Window.draw_rect(48.0, 22.0, 32.0, 24.0, radius: 4.0, color: [255, 228, 130, 255])
        Zenoo::Window.draw_triangle(64.0, 6.0, 44.0, 24.0, 84.0, 24.0, color: [52, 60, 74, 255])
      end
      table[:lighthouse] = lighthouse

      # 8. 高原コテージ
      cottage = Zenoo::Image.new(170, 140)
      Zenoo::Image.render_to(cottage) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_rect(26.0, 64.0, 118.0, 74.0, radius: 4.0, color: [240, 230, 210, 255])
        Zenoo::Window.draw_triangle(85.0, 14.0, 12.0, 72.0, 158.0, 72.0, color: [164, 64, 48, 255])
        Zenoo::Window.draw_rect(72.0, 96.0, 24.0, 42.0, color: [112, 72, 46, 255])
        Zenoo::Window.draw_rect(38.0, 86.0, 22.0, 22.0, color: [255, 218, 128, 255],
                                border_color: [112, 72, 46, 255], border_width: 2.0)
        Zenoo::Window.draw_rect(110.0, 86.0, 22.0, 22.0, color: [255, 218, 128, 255],
                                border_color: [112, 72, 46, 255], border_width: 2.0)
      end
      table[:cottage] = cottage

      # 9. カーブ警告矢印看板 (左カーブ/右カーブ)
      table[:sign_left]  = build_curve_sign(-1.0)
      table[:sign_right] = build_curve_sign(1.0)

      # 10. 道路脇ガードポスト (反射板付き)
      post = Zenoo::Image.new(36, 86)
      Zenoo::Image.render_to(post) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_rect(12.0, 10.0, 12.0, 74.0, radius: 4.0, color: [238, 238, 234, 255])
        Zenoo::Window.draw_rect(12.0, 22.0, 12.0, 12.0, color: [42, 44, 50, 255])
        Zenoo::Window.draw_rect(14.0, 14.0, 8.0, 6.0, radius: 1.5, color: [248, 156, 36, 255])
      end
      table[:post] = post

      table
    end

    def build_palm(dir)
      img = Zenoo::Image.new(164, 240)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        bx = 82.0 - dir * 18.0
        tx = 82.0 + dir * 20.0
        # 曲がったヤシの幹 (7節の太さグラデーション)
        s = 0
        while s < 7
          t0 = s / 7.0
          t1 = (s + 1) / 7.0
          x0 = bx + (tx - bx) * (t0 * t0 * 0.4 + t0 * 0.6)
          y0 = 236.0 - t0 * 164.0
          x1 = bx + (tx - bx) * (t1 * t1 * 0.4 + t1 * 0.6)
          y1 = 236.0 - t1 * 164.0
          w = 18.0 - s * 1.3
          col = (s % 2 == 0) ? [136, 92, 54, 255] : [116, 76, 44, 255]
          Zenoo::Window.draw_line(x0, y0, x1, y1, color: col, width: w, cap: :round)
          s += 1
        end

        # ヤシの葉 (放射状に垂れる)
        fronds = [
          [-64.0, 22.0, [46, 148, 56, 255]],
          [-56.0, -18.0, [64, 174, 72, 255]],
          [-26.0, -44.0, [78, 188, 82, 255]],
          [26.0, -44.0, [78, 188, 82, 255]],
          [56.0, -18.0, [64, 174, 72, 255]],
          [64.0, 22.0, [46, 148, 56, 255]]
        ]
        fi = 0
        while fi < fronds.length
          fd = fronds[fi]
          ex = tx + fd[0]
          ey = 72.0 + fd[1]
          mx = tx + fd[0] * 0.52
          my = 72.0 + fd[1] * 0.35 - 14.0
          Zenoo::Window.draw_line(tx, 72.0, mx, my, color: fd[2], width: 12.0, cap: :round)
          Zenoo::Window.draw_line(mx, my, ex, ey, color: fd[2], width: 9.0, cap: :round)
          fi += 1
        end
        # ココナッツの実
        Zenoo::Window.draw_circle(tx - 6.0, 78.0, 6.0, color: [92, 56, 32, 255])
        Zenoo::Window.draw_circle(tx + 6.0, 78.0, 6.0, color: [92, 56, 32, 255])
      end
      img
    end

    def build_curve_sign(dir)
      img = Zenoo::Image.new(96, 118)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        # 2本の支柱
        Zenoo::Window.draw_rect(26.0, 56.0, 8.0, 60.0, color: [165, 172, 180, 255])
        Zenoo::Window.draw_rect(62.0, 56.0, 8.0, 60.0, color: [165, 172, 180, 255])
        # 黄色い看板プレート
        Zenoo::Window.draw_rect(8.0, 12.0, 80.0, 52.0, radius: 6.0,
                                color: [246, 198, 38, 255],
                                border_color: [36, 36, 40, 255], border_width: 4.0)
        # シェブロン矢印
        cx = 48.0
        cy = 38.0
        tip_x = cx + dir * 18.0
        back_x = cx - dir * 10.0
        Zenoo::Window.draw_line(back_x, cy - 14.0, tip_x, cy, color: [32, 32, 36, 255], width: 8.0, cap: :round)
        Zenoo::Window.draw_line(back_x, cy + 14.0, tip_x, cy, color: [32, 32, 36, 255], width: 8.0, cap: :round)
      end
      img
    end

    # 分岐手前の緑の高速道路風案内看板 (ステージ名入り)
    def build_fork_signs
      signs = {}
      i = 0
      while i < STAGES.length
        st = STAGES[i]
        if st[:left_label] && st[:right_label]
          img = Zenoo::Image.new(340, 148)
          Zenoo::Image.render_to(img) do
            Zenoo::Window.clear([0, 0, 0, 0])
            Zenoo::Window.draw_rect(68.0, 82.0, 14.0, 64.0, color: [152, 160, 170, 255])
            Zenoo::Window.draw_rect(258.0, 82.0, 14.0, 64.0, color: [152, 160, 170, 255])
            Zenoo::Window.draw_rect(10.0, 10.0, 320.0, 78.0, radius: 8.0,
                                    color: [24, 118, 66, 255],
                                    border_color: [244, 246, 240, 255], border_width: 4.0)
            Zenoo::Window.draw_line(170.0, 18.0, 170.0, 80.0, color: [244, 246, 240, 200], width: 3.0)
            Zenoo::Window.draw_text(24.0, 20.0, "<- #{st[:left_label]}", size: 15, color: [252, 252, 244, 255])
            Zenoo::Window.draw_text(182.0, 50.0, "#{st[:right_label]} ->", size: 15, color: [252, 252, 244, 255])
            Zenoo::Window.draw_text(26.0, 50.0, "LEFT ROUTE", size: 12, color: [248, 224, 110, 255])
            Zenoo::Window.draw_text(186.0, 20.0, "RIGHT ROUTE", size: 12, color: [248, 224, 110, 255])
          end
          signs[st[:id]] = img
        end
        i += 1
      end
      signs
    end

    # 横断アーチゲート (START / CHECKPOINT / GOAL)
    def build_arch_gate(label, banner_col, text_col, checkered)
      img = Zenoo::Image.new(640, 280)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        # 左右トラス柱
        Zenoo::Window.draw_rect(18.0, 32.0, 26.0, 246.0, radius: 4.0, color: [216, 222, 228, 255])
        Zenoo::Window.draw_rect(596.0, 32.0, 26.0, 246.0, radius: 4.0, color: [216, 222, 228, 255])
        Zenoo::Window.draw_rect(22.0, 54.0, 18.0, 220.0, color: [148, 156, 166, 255])
        Zenoo::Window.draw_rect(600.0, 54.0, 18.0, 220.0, color: [148, 156, 166, 255])

        # 横断看板
        Zenoo::Window.draw_rect(14.0, 18.0, 612.0, 66.0, radius: 8.0,
                                color: banner_col,
                                border_color: [248, 248, 244, 255], border_width: 4.0)
        if checkered
          ci = 0
          while ci < 24
            if (ci % 2) == 0
              Zenoo::Window.draw_rect(20.0 + ci * 25.0, 22.0, 25.0, 12.0, color: [28, 28, 32, 255])
              Zenoo::Window.draw_rect(20.0 + ci * 25.0, 68.0, 25.0, 12.0, color: [248, 248, 244, 255])
            else
              Zenoo::Window.draw_rect(20.0 + ci * 25.0, 22.0, 25.0, 12.0, color: [248, 248, 244, 255])
              Zenoo::Window.draw_rect(20.0 + ci * 25.0, 68.0, 25.0, 12.0, color: [28, 28, 32, 255])
            end
            ci += 1
          end
        end

        Zenoo::Window.draw_text(
          320.0, 50.0, label,
          size: 42, color: text_col,
          align: :center, valign: :center,
          weight: 0.25,
          outline_width: 4.0, outline_color: [16, 20, 26, 240]
        )

        # 上端の小旗・ランプ
        Zenoo::Window.draw_circle(31.0, 24.0, 8.0, color: [255, 220, 96, 255])
        Zenoo::Window.draw_circle(609.0, 24.0, 8.0, color: [255, 220, 96, 255])
      end
      img
    end

    def build_shadow
      img = Zenoo::Image.new(128, 40)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_circle(64.0, 20.0, 58.0, 14.0, color: [16, 20, 26, 130])
        Zenoo::Window.draw_circle(64.0, 20.0, 42.0, 10.0, color: [12, 16, 22, 160])
      end
      img
    end

    def build_smoke_puff
      img = Zenoo::Image.new(64, 64)
      Zenoo::Image.render_to(img) do
        Zenoo::Window.clear([0, 0, 0, 0])
        Zenoo::Window.draw_circle(32.0, 32.0, 26.0, color: [236, 236, 232, 70])
        Zenoo::Window.draw_circle(32.0, 32.0, 18.0, color: [248, 246, 242, 110])
        Zenoo::Window.draw_circle(32.0, 32.0, 10.0, color: [255, 255, 252, 140])
      end
      img
    end
  end
end
