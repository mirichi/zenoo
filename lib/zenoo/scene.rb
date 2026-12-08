# frozen_string_literal: true

require_relative 'ui'

module Zenoo
  # ====================================================================
  # Zenoo::Scene - メソッド 1 個で書ける、スタック型シーン管理
  # ====================================================================
  # シーン = 毎フレーム 1 回呼ばれる `call` を持つオブジェクト (更新と描画を分けない)。
  #
  #   class TitleScene < Scene
  #     def call
  #       Window.draw_text(640, 360, "PRESS ENTER", align: :center)
  #       Scene.change(PlayScene.new(world), fade: 30) if Input.key_push?(:enter)
  #     end
  #   end
  #
  #   Scene.change(TitleScene.new)
  #   Window.loop { Scene.call }
  #
  # 主な機能:
  # 1. change / push / pop だけのシンプルなスタック操作
  #    - change : 全シーンを破棄して新しいシーンへ (タイトル → 本編 など)
  #    - push   : 今のシーンの上に重ねる (ポーズ / レベルアップ / ダイアログ)
  #    - pop    : 一番上を閉じて下のシーンへ戻る
  # 2. push された下のシーンは「止まったまま見える」(below: :freeze, 既定)
  #    - 下のシーンは call されないのでゲームは完全に停止
  #    - 見た目は push 直前フレームの描画コマンドを再投入して再現 (テクスチャ不要・高解像度のまま)
  #    - below: :live なら下も動き続け、below: :hide なら下は描画しない
  # 3. fade: フレーム数 を付けるだけでフェードアウト → 切り替え → フェードイン
  # 4. シーンごとの経過フレーム `frames` (覆われている間は止まる)
  #    → 遷移直後の誤入力防止や点滅演出がタイマー変数なしで書ける
  # 5. 任意フック: enter (積まれた時) / pause (上に積まれて隠れた時) / leave (外された時) / resume(result) (上が閉じて再開した時)
  # 6. クラスを作らずブロックだけでもシーンになる: Scene.push { ... }
  #
  # シーン操作はその場では反映されず、現在のフレームの call が終わった後に適用されます
  # (フレームの途中でスタックが変わって描画が欠ける事故を防ぐため)。
  # ====================================================================
  class Scene
    NO_RESULT = Object.new.freeze

    # ------------------------------------------------------------------
    # 予約されたシーン操作
    # ------------------------------------------------------------------
    # @api private
    class Op
      def kind; @kind; end   # 操作種別 (`:change`, `:push`, `:pop`)
      def scene; @scene; end # 対象シーンインスタンス (`Scene | nil`)
      def below; @below; end # `push` 時の下層シーンの振る舞い (`:freeze`, `:live`, `:hide`)
      def fade; @fade; end   # フェード遷移に要する合計フレーム数
      def color; @color; end # フェード幕の色 (`Color`, `Symbol`, `Array<Integer>`)
      def result; @result; end           # `pop` 時に下のシーンへ渡す戻り値
      def has_result?; @has_result; end  # `pop` 時に戻り値が明示指定されたかどうか

      def initialize(kind, scene, below, fade, color = :black, result = nil, has_result = false)
        @kind = kind   # :change / :push / :pop
        @scene = scene
        @below = below
        @fade = fade.to_f
        @color = color
        @result = result
        @has_result = has_result
      end
    end

    @stack = []
    @pending = []
    @fade_ops = []
    @fade_state = :none # :none / :out / :in
    @fade_t = 0.0
    @fade_half = 0.0
    @fade_color = [0.0, 0.0, 0.0, 1.0]
    @fade_source = nil

    class << self
      # 全シーンを破棄して scene へ切り替え
      #
      # - `scene` (`Scene`, `nil`): 遷移先のシーンインスタンス（省略時は `&block` から無名シーンを生成）
      # - `fade:` (`Numeric`): フェード遷移に要する合計フレーム数（0 以下で即座に切り替え、デフォルト: 0）
      # - `color:` (`Color`, `Symbol`, `Array<Integer>`): フェード幕の色（デフォルト: `:black`）
      # - `&block`: `scene` を省略した場合に使用する更新・描画ブロック
      def change(scene = nil, fade: 0, color: :black, &block)
        __request(:change, scene || Scene.new(&block), :freeze, fade, color)
      end

      # 現在のシーンの上に scene を重ねる
      # below: :freeze (下は止めて表示) / :live (下も動かす) / :hide (下は描画しない)
      #
      # - `scene` (`Scene`, `nil`): 重ねるシーンインスタンス（省略時は `&block` から無名シーンを生成）
      # - `below:` (`Symbol`): 下層シーンの振る舞い（`:freeze` = 止めて表示、`:live` = 下も更新・描画、`:hide` = 隠す、デフォルト: `:freeze`）
      # - `fade:` (`Numeric`): フェード遷移の合計フレーム数（デフォルト: 0）
      # - `color:` (`Color`, `Symbol`, `Array<Integer>`): フェード幕の色（デフォルト: `:black`）
      # - `&block`: `scene` を省略した場合に使用する更新・描画ブロック
      def push(scene = nil, below: :freeze, fade: 0, color: :black, &block)
        __request(:push, scene || Scene.new(&block), below, fade, color)
      end

      # 一番上のシーンを閉じる
      #
      # - `result` (`Object`): 下のシーンの `resume(result)` へ渡す戻り値（省略時は引数なしで `resume` を呼び出し）
      # - `fade:` (`Numeric`): フェード遷移の合計フレーム数（デフォルト: 0）
      # - `color:` (`Color`, `Symbol`, `Array<Integer>`): フェード幕の色（デフォルト: `:black`）
      def pop(result = NO_RESULT, fade: 0, color: :black)
        if result.equal?(NO_RESULT)
          __request(:pop, nil, :freeze, fade, color)
        else
          __request(:pop, nil, :freeze, fade, color, result, true)
        end
      end

      # 1 フレーム分の実行 (Window.loop の中で毎フレーム呼ぶ)
      # スタック上の現在シーンの実行、`below:` に応じた下層シーンの再生／更新、フェード演出、予約済み遷移の適用を行います。
      def call
        # ループ開始前に予約された最初のシーンなどを反映
        if @stack.empty? && !@pending.empty? && @fade_state == :none
          ops = @pending
          @pending = []
          __apply(ops)
        end

        q = Backend.active_queue
        start = q.queue_count

        # フェードアウト中: シーンは一切動かさず、直前の画面を再投入して暗転させる
        if @fade_state == :out
          __replay_layer(@stack.length - 1) if @fade_source && !@stack.empty?
          @fade_t += 1.0
          ratio = @fade_half > 0.0 ? @fade_t / @fade_half : 1.0
          ratio = 1.0 if ratio > 1.0
          __draw_fade(ratio)
          if ratio >= 1.0
            ops = @fade_ops
            @fade_ops = []
            __apply(ops)
            @fade_source = nil
            @fade_state = :in
            @fade_t = 0.0
          end
          return
        end

        top = @stack.last
        top_start = top ? __run_layer(@stack.length - 1, start) : start

        has_pending = !@pending.empty?
        fade = 0.0
        fade_color = :black
        needs_capture = false

        if has_pending
          @pending.each do |op|
            if op.fade > 0.0 && op.fade >= fade
              fade = op.fade
              fade_color = op.color
            end
            needs_capture = true if op.kind == :push && op.below != :hide
          end
          needs_capture = true if fade > 0.0

          # 下に残る / フェードで見せるシーンの見た目を、フェードイン幕より前の描画コマンドから記録
          top.__capture(q, top_start) if needs_capture && top
        end

        # フェードイン中: 新しいシーンは動かしつつ、上に重ねた幕を薄くしていく
        if @fade_state == :in
          @fade_t += 1.0
          ratio = @fade_half > 0.0 ? @fade_t / @fade_half : 1.0
          ratio = 1.0 if ratio > 1.0
          __draw_fade(1.0 - ratio)
          @fade_state = :none if ratio >= 1.0
        end

        return unless has_pending

        if fade > 0.0 && top
          @fade_ops = @pending
          @pending = []
          @fade_source = top
          @fade_color = Backend.normalize_color(fade_color)
          @fade_state = :out
          @fade_t = 0.0
          @fade_half = fade * 0.5
          Input.cancel_touches
        else
          ops = @pending
          @pending = []
          __apply(ops)
        end
      end

      # 一番上のシーン
      #
      # - 戻り値: `Scene`, `nil`
      def current
        @stack.last
      end

      # 現在のシーンの経過フレーム数 (初回の call で 1。ブロックシーン内でもそのまま参照可能)
      #
      # - 戻り値: `Integer`
      def frames
        top = @stack.last
        top ? top.frames : 0
      end

      # 現在スタックに積まれているシーンの数を返します。
      #
      # - 戻り値: `Integer`
      def size
        @stack.length
      end

      # シーンスタックが空かどうかを返します。
      #
      # - 戻り値: `Boolean`
      def empty?
        @stack.empty?
      end

      # フェード演出中か
      #
      # - 戻り値: `Boolean` フェードアウトまたはフェードイン中なら `true`
      def transitioning?
        @fade_state != :none
      end

      # 全シーンと予約を即座に破棄 (テストやリセット用)
      def clear
        @stack.reverse_each(&:leave)
        @stack.clear
        @pending.clear
        @fade_ops.clear
        @fade_state = :none
        @fade_source = nil
      end

      # ----------------------------------------------------------------
      # 内部処理
      # ----------------------------------------------------------------
      def __request(kind, scene, below, fade, color, result = nil, has_result = false)
        @pending << Op.new(kind, scene, below, fade, color, result, has_result)
        nil
      end

      def __apply(ops)
        return if ops.empty?
        ops.each do |op|
          case op.kind
          when :change
            had_scenes = !@stack.empty?
            while (s = @stack.pop)
              s.leave
            end
            Window.camera = nil if had_scenes
            __enter(op.scene, :freeze)
          when :push
            prev_top = @stack.last
            prev_top.pause if prev_top
            __enter(op.scene, op.below)
          when :pop
            s = @stack.pop
            s.leave if s
            unless @stack.empty?
              if op.has_result?
                @stack.last.resume(op.result)
              else
                @stack.last.resume
              end
            end
          end
        end
        ops.clear
        Input.cancel_touches
      end

      def __enter(scene, below)
        scene.__attach(below)
        @stack << scene
        scene.enter
      end

      # i 番目のシーンを実行 (下のシーンは below 指定に従って表示・実行)
      def __run_layer(i, base_start)
        s = @stack[i]
        layer_start = base_start
        if i > 0
          q = Backend.active_queue
          below = s.__below
          if below == :live
            child_start = __run_layer(i - 1, base_start)
            @stack[i - 1].__capture(q, child_start)
          elsif below == :freeze
            __replay_layer(i - 1)
          end
          # 下の階層の描画と Z オーダーを論理分離（突き抜け防止・スナップショット保持）
          Window.flush
          layer_start = q.queue_count
        end
        s.__tick
        s.call
        layer_start
      end

      def __replay_layer(i)
        return if i < 0
        s = @stack[i]
        if i > 0 && s.__below != :hide
          __replay_layer(i - 1)
          Window.flush
        end
        s.__replay
      end

      def __draw_fade(ratio)
        return if ratio <= 0.0
        c = @fade_color
        Window.flush
        Window.without_camera do
          Window.draw_rect(0.0, 0.0, Window.width.to_f, Window.height.to_f,
                           color: [c[0] * 255.0, c[1] * 255.0, c[2] * 255.0, c[3] * 255.0 * ratio],
                           z: Float::INFINITY)
        end
      end
    end

    # ------------------------------------------------------------------
    # シーンインスタンス
    # ------------------------------------------------------------------

    # ブロックを渡すとクラスを作らずにシーンになる: Scene.new { ... }
    #
    # - `&block`: サブクラス化せずに利用する場合の毎フレーム実行処理
    def initialize(&block)
      @scene_block = block
    end

    # 毎フレームの処理 (サブクラスで上書き)
    def call
      @scene_block.call if @scene_block
    end

    # 任意フック (必要なものだけ上書き)
    #
    # スタックに積まれた直後に 1 回呼ばれます。
    def enter; end   # スタックに積まれた時

    # 上に別シーンが `push` されて覆われた直前に 1 回呼ばれます。
    def pause; end   # 上にシーンが積まれて停止した時

    # スタックから外された直後に 1 回呼ばれます。
    def leave; end   # スタックから外された時

    # 上に積まれていた別シーンが `pop` され、再び最前面に戻った時に呼ばれます。
    #
    # - `result` (`Object`): `Scene.pop(result)` から渡された戻り値（省略時は `nil`）
    def resume(result = nil); end  # 上のシーンが閉じて、再び一番上になった時

    # このシーンが動いた累計フレーム数 (初回の call で 1。覆われている間は増えない)
    #
    # - 戻り値: `Integer`
    def frames
      @scene_frames || 0
    end

    # このシーンが現在スタックの最前面にあるか (上に別シーンが積まれていないか)
    #
    # - 戻り値: `Boolean`
    def active?
      Scene.current == self
    end

    # --- 以下はマネージャ用の内部メソッド ---
    def __attach(below)
      @scene_below = below
      @scene_frames = 0
    end

    def __below
      @scene_below || :freeze
    end

    def __tick
      @scene_frames = frames + 1
    end

    def __capture(queue, from)
      @scene_snapshot ||= Backend::DrawSnapshot.new
      @scene_snapshot.capture(queue, from)
    end

    def __replay
      @scene_snapshot.replay if @scene_snapshot
    end
  end

  # ====================================================================
  # Zenoo::GameScene - オブジェクト管理 + 2層(Game/UI)レイヤー付きゲーム用シーン
  # ====================================================================
  # `Scene` を継承し、ゲーム制作の定石となる 1 フレームの実行パイプラインを提供します:
  # 1. `ui.update`     : UI 入力とクリック消費 (`Input.consume_mouse!`) を最優先で処理
  # 2. `update`        : ゲーム固有の更新・当たり判定 (`Sprite.check` など)
  # 3. スプライト更新  : `add` / `sprite_list` で登録した全スプライトの `update` と `clean`
  # 4. `camera.update` : カメラのターゲット追従と画面シェイク更新
  # 5. Game レイヤー   : カメラ座標系で `draw_game` と登録スプライトを描画し、Z 順を確定 (`flush`)
  # 6. UI レイヤー     : スクリーン固定座標系で `draw_ui` と `ui` (`UI::Stage`) を最前面に描画
  #
  # 使用例:
  #   class PlayScene < GameScene
  #     def enter
  #       @player  = add(Player.new(400, 300))
  #       @enemies = sprite_list
  #       @bullets = sprite_list
  #       camera.target = @player
  #
  #       ui.hbox(16, 16, gap: 12) do |bar|
  #         bar.button("PAUSE") { Scene.push(PauseScene.new) }
  #       end
  #     end
  #
  #     def update
  #       @enemies << Enemy.new if frames % 60 == 0
  #       Sprite.check(@bullets, @enemies) { |b, e| b.vanish; e.vanish }
  #     end
  #
  #     def draw_game
  #       @tilemap.draw
  #     end
  #
  #     def draw_ui
  #       Window.draw_text(16, 60, "ENEMIES: #{@enemies.length}")
  #     end
  #   end
  # ====================================================================
  class GameScene < Scene
    # ゲームレイヤー用の標準 `Camera` インスタンス
    def camera
      __ensure_camera
      @camera
    end

    # ゲームレイヤー用の `Camera` インスタンスを設定します
    def camera=(v)
      @camera_initialized = true
      @camera = v
    end

    def ui; @ui; end                     # UI レイヤー用の `UI::Stage` インスタンス
    def sprites; @sprites; end           # `add` で登録された単体スプライト配列
    def sprite_lists; @sprite_lists; end # `sprite_list` で生成された管理配列のリスト

    def initialize(&block)
      super(&block)
      @camera = nil
      @camera_initialized = false
      @ui = UI::Stage.new
      @sprites = []
      @sprite_lists = []
    end

    # 単体の `Sprite` をシーンの管理対象に追加し、そのスプライト自身を返します。
    # 追加されたスプライトは毎フレーム自動で `update` / `draw` され、`vanish` 時に自動除去されます。
    #
    # - `sprite` (`Sprite`): 追加するスプライト
    # - 戻り値: `Sprite` 引数の `sprite`
    def add(sprite)
      @sprites << sprite
      sprite
    end

    # シーンが自動管理する新しいスプライト用配列 (`Array<Sprite>`) を生成して返します。
    # 返された配列に `@enemies << Enemy.new` のように追加するだけで、毎フレーム自動で `Sprite.update` / `Sprite.clean` / `Sprite.draw` が実行され、`Sprite.check(@bullets, @enemies)` にもそのまま渡せます。
    #
    # - 戻り値: `Array<Sprite>` 新しく登録された空配列
    def sprite_list
      list = []
      @sprite_lists << list
      list
    end

    # 管理中の全スプライト（`sprites` およびすべての `sprite_list` の中身）を一括消去します。
    def clear_sprites
      @sprites.clear
      i = 0
      len = @sprite_lists.length
      while i < len
        @sprite_lists[i].clear
        i += 1
      end
      nil
    end

    # 毎フレームのゲーム進行・衝突判定ロジック（サブクラスで上書き）
    def update; end

    # Game レイヤー（カメラ座標系）の描画フック（サブクラスで上書き）
    # 背景、タイルマップ (`Tilemap`)、パーティクルなど、管理スプライトより奥に描画したいワールド要素を記述します。
    def draw_game; end

    # UI レイヤー（スクリーン固定座標系）の描画フック（サブクラスで上書き）
    # カメラの影響を受けない HUD テキストやゲージなどを記述します（`ui` ステージのウィジェットは自動でこの上に描画されます）。
    def draw_ui; end

    # 1 フレーム分の標準パイプライン実行 (`Scene#call` の実装)
    def call
      # 1. UI 更新 (最前面かつ非フェード時のみポインタ入力を受け付け、ゲーム側への誤クリック貫通を防止)
      if active? && !Scene.transitioning?
        @ui.update
      end

      # 2. ゲーム固有ロジック更新
      update

      # 3. 登録スプライトの一括更新 & 消滅オブジェクト除去
      __update_and_clean_sprites

      # 4. カメラ更新 (プレイヤー移動後の最新座標に追従)
      @camera.update if @camera

      # 5. Game レイヤー描画 (カメラ適用 + フラッシュによる Z オーダー分離)
      __run_game_layer

      # 6. UI レイヤー描画 (カメラ無効化・スクリーン固定座標)
      __run_ui_layer
    end

    # --- 以下はパイプライン内部メソッド ---
    def __ensure_camera
      return if @camera_initialized
      @camera_initialized = true
      w = Window.width > 0 ? Window.width : 1280
      h = Window.height > 0 ? Window.height : 720
      @camera = Camera.new(x: w * 0.5, y: h * 0.5)
    end

    def __init_game_scene
      @ui           ||= UI::Stage.new
      @sprites      ||= []
      @sprite_lists ||= []
      __ensure_camera
    end

    def __attach(below)
      super(below)
      __init_game_scene
    end

    def __update_and_clean_sprites
      unless @sprites.empty?
        Sprite.update(@sprites)
        Sprite.clean(@sprites)
      end

      i = 0
      len = @sprite_lists.length
      while i < len
        list = @sprite_lists[i]
        unless list.empty?
          Sprite.update(list)
          Sprite.clean(list)
        end
        i += 1
      end
    end

    def __draw_all_sprites
      Sprite.draw(@sprites) unless @sprites.empty?

      i = 0
      len = @sprite_lists.length
      while i < len
        list = @sprite_lists[i]
        Sprite.draw(list) unless list.empty?
        i += 1
      end
    end

    def __run_game_layer
      old_cam = Window.camera
      Window.camera = @camera
      draw_game
      __draw_all_sprites
      Window.camera = old_cam
      Window.flush
    end

    def __run_ui_layer
      Window.without_camera do
        draw_ui
        @ui.draw
      end
    end
  end
end

Scene     = Zenoo::Scene
GameScene = Zenoo::GameScene
