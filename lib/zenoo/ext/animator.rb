# frozen_string_literal: true

module Zenoo
  class Sprite
    # アニメーション管理コンポーネント (アニメーション使用時のみ遅延生成)
    # @api private
    class Animator
      def current_name; @current_name; end # 現在再生中のアニメーション名（未再生時は `nil`）
      def frame_index; @frame_index; end   # 現在のコマ番号（0始まり）
      def finished; @finished; end         # 非ループ再生が完了したかどうか (`Boolean`)
      def tick; @tick; end                 # 現在コマ内の経過フレーム数カウンタ
      def applied_ox; @applied_ox; end     # 現在スプライトへ適用済みの描画オフセット X
      def applied_oy; @applied_oy; end     # 現在スプライトへ適用済みの描画オフセット Y

      def initialize
        @animations = {}
        @current_name = nil
        @current_data = nil
        @frame_index = 0
        @tick = 0
        @finished = false
        @applied_ox = 0.0
        @applied_oy = 0.0
      end

      def add(name, images, wait: 4, loop: true, offset_x: 0.0, offset_y: 0.0)
        imgs = images.is_a?(Array) ? images : [images]

        final_ox = offset_x.is_a?(Array) ? offset_x.map(&:to_f) : (offset_x || 0.0).to_f
        final_oy = offset_y.is_a?(Array) ? offset_y.map(&:to_f) : (offset_y || 0.0).to_f

        @animations[name.to_sym] = {
          images: imgs,
          wait: wait,
          loop: loop,
          offset_x: final_ox,
          offset_y: final_oy
        }
      end

      def offset_x
        return 0.0 unless @current_data
        ox = @current_data[:offset_x]
        if ox.is_a?(Array)
          return 0.0 if ox.empty?
          (ox[@frame_index] || ox[-1] || 0.0).to_f
        else
          ox.to_f
        end
      end

      def offset_y
        return 0.0 unless @current_data
        oy = @current_data[:offset_y]
        if oy.is_a?(Array)
          return 0.0 if oy.empty?
          (oy[@frame_index] || oy[-1] || 0.0).to_f
        else
          oy.to_f
        end
      end

      def apply_offset_diff(sprite)
        new_ox = offset_x
        new_oy = offset_y
        dox = new_ox - @applied_ox
        doy = new_oy - @applied_oy
        sprite.draw_offset_x += dox if dox != 0.0
        sprite.draw_offset_y += doy if doy != 0.0
        @applied_ox = new_ox
        @applied_oy = new_oy
      end

      def apply_offset_full(sprite)
        ox = offset_x
        oy = offset_y
        sprite.draw_offset_x += ox if ox != 0.0
        sprite.draw_offset_y += oy if oy != 0.0
        @applied_ox = ox
        @applied_oy = oy
      end

      def play(sprite, name, reset: false, keep_frame: false)
        sym = name&.to_sym
        data = sym ? @animations[sym] : nil
        raise ArgumentError, "Unknown animation: #{name.inspect}" unless data

        if !reset && @current_name == sym && !@finished && @current_data.equal?(data)
          return
        end

        @current_name = sym
        @current_data = data
        @finished = false

        images = data[:images]
        new_len = images ? images.length : 0

        if keep_frame && new_len > 0
          @frame_index = @frame_index % new_len
        else
          @frame_index = 0
          @tick = 0
        end

        if new_len > 0
          sprite.image = images[@frame_index]
        end

        apply_offset_diff(sprite)
      end

      def stop(sprite)
        @current_name = nil
        @current_data = nil
        @frame_index = 0
        @tick = 0
        @finished = false
        apply_offset_diff(sprite)
      end

      def update(sprite)
        return unless @current_data

        images = @current_data[:images]
        return if !images || images.empty?
        return if @finished

        len = images.length
        wait_spec = @current_data[:wait]
        cur_wait = if wait_spec.is_a?(Array)
          wait_spec[@frame_index] || wait_spec[-1] || 1
        else
          wait_spec || 4
        end
        cur_wait = 1 if cur_wait < 1

        @tick += 1
        if @tick >= cur_wait
          @tick = 0
          next_idx = @frame_index + 1

          if next_idx >= len
            if @current_data[:loop]
              @frame_index = 0
              sprite.image = images[0]
            else
              @frame_index = len - 1
              @finished = true
              sprite.image = images[@frame_index]
            end
          else
            @frame_index = next_idx
            sprite.image = images[next_idx]
          end
        end
      end
    end

    # ====================================================
    # アニメーション制御 (Animator コンポーネントへ委譲)
    # ====================================================

    # アニメーションを登録
    #
    # - `name` (`Symbol`, `String`): アニメーション名
    # - `images` (`Array<Image>`, `Image`): 画像配列
    # - `wait:` (`Integer`, `Array<Integer>`): 1コマあたりの表示フレーム数（配列でコマごと指定可、足りない場合は最後の値を使用、デフォルト: 4）
    # - `loop:` (`Boolean`): ループ再生するかどうか（デフォルト: `true`）
    # - `offset_x:` (`Numeric`, `Array<Numeric>`): 描画位置オフセット X（コマごと配列指定可、デフォルト: 0.0）
    # - `offset_y:` (`Numeric`, `Array<Numeric>`): 描画位置オフセット Y（コマごと配列指定可、デフォルト: 0.0）
    # - 戻り値: `Sprite` (`self`)
    def add_animation(name, images, wait: 4, loop: true, offset_x: 0.0, offset_y: 0.0)
      __zen_animator.add(name, images, wait: wait, loop: loop, offset_x: offset_x, offset_y: offset_y)
      self
    end

    # 現在のアニメーションの描画オフセット X
    #
    # - 戻り値: `Float`
    def animation_offset_x
      @__zen_animator ? @__zen_animator.offset_x : 0.0
    end

    # 現在のアニメーションの描画オフセット Y
    #
    # - 戻り値: `Float`
    def animation_offset_y
      @__zen_animator ? @__zen_animator.offset_y : 0.0
    end

    # アニメーションを再生
    # 同一アニメーション再生中の場合は巻き戻さず継続します。
    # 異なるアニメーションに切り替わった場合、または reset: true の場合は先頭から再生します。
    #
    # - `name` (`Symbol`, `String`): 再生するアニメーション名
    # - `reset:` (`Boolean`): 同名アニメーションであっても強制的に先頭から巻き戻すか（デフォルト: `false`）
    # - `keep_frame:` (`Boolean`): 切り替え時に現在のコマ番号と経過フレーム数を引き継ぐか（デフォルト: `false`）
    # - 戻り値: `Sprite` (`self`)
    def play_animation(name, reset: false, keep_frame: false)
      __zen_animator.play(self, name, reset: reset, keep_frame: keep_frame)
      self
    end

    # アニメーションを停止し、アニメーション状態を解除
    #
    # - 戻り値: `Sprite` (`self`)
    def stop_animation
      @__zen_animator.stop(self) if @__zen_animator
      self
    end

    # 現在再生中のアニメーション名 (再生されていない場合は nil)
    #
    # - 戻り値: `Symbol`, `nil`
    def animation
      @__zen_animator&.current_name
    end

    # アニメーションが再生中かどうか判定 (name を指定した場合はそのアニメーションか判定)
    #
    # - `name` (`Symbol`, `String`, `nil`): 確認したいアニメーション名（省略時は何らかのアニメーションが再生中かを判定）
    # - 戻り値: `Boolean`
    def playing_animation?(name = nil)
      return false unless @__zen_animator && !@__zen_animator.finished
      if name
        @__zen_animator.current_name == name.to_sym
      else
        !@__zen_animator.current_name.nil?
      end
    end

    # loop: false のアニメーションが最後のコマまで再生完了したかどうか
    #
    # - 戻り値: `Boolean`
    def animation_finished?
      @__zen_animator ? @__zen_animator.finished : false
    end

    # 現在のコマ番号 (0 オリジン)
    #
    # - 戻り値: `Integer`
    def animation_frame_index
      @__zen_animator ? @__zen_animator.frame_index : 0
    end

    # 1フレーム分のアニメーション更新処理（手動呼び出し時）
    def update_animation
      return unless @__zen_animator
      @__zen_animator.update(self)
      @__zen_animator.apply_offset_diff(self)
    end

    # @api private
    # `Sprite#update` 先頭で `draw_offset_x/y` が `0.0` クリアされた後にフックから呼ばれます
    def __update_animation_from_hook
      return unless @__zen_animator
      @__zen_animator.update(self)
      @__zen_animator.apply_offset_full(self)
    end

    private

    def __zen_animator
      @__zen_animator ||= Animator.new
    end
  end
end

Zenoo::Sprite.on_update { |sprite| sprite.__update_animation_from_hook }
