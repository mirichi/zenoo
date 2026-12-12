module Zenoo
  # ==============================================================================
  # Zenoo::Touch
  # 画面に指が触れてから離れるまでの 1 回のタッチセッションを具現化するクラス。
  # 指が離された後は値がフリーズし、以後は情報が更新されません。
  # ==============================================================================
  class Touch
    def id; @id; end             # OS / ブラウザが割り当てた一意のタッチ識別 ID
    def start_x; @start_x; end   # 押下開始時の論理 X 座標
    def start_y; @start_y; end   # 押下開始時の論理 Y 座標
    def x; @x; end               # 現在の論理 X 座標
    def y; @y; end               # 現在の論理 Y 座標
    def prev_x; @prev_x; end     # 前フレームの論理 X 座標
    def prev_y; @prev_y; end     # 前フレームの論理 Y 座標
    def duration; @duration; end # 押下継続フレーム数
    def vpad_stick; @vpad_stick; end         # @api private このタッチを捕捉している VirtualPad::Stick（未捕捉時は nil）
    def vpad_stick=(v); @vpad_stick = v; end # @api private このタッチを捕捉している VirtualPad::Stick を設定します

    # 新しいタッチセッションを初期化します（通常は `Input` 内部で自動生成されます）。
    #
    # - `id` (`Integer`): OS / ブラウザが割り当てた一意のタッチ識別 ID
    # - `x` (`Numeric`): 押下開始時の論理 X 座標
    # - `y` (`Numeric`): 押下開始時の論理 Y 座標
    def initialize(id, x, y)
      @id = id
      @start_x = x
      @start_y = y
      @x = x
      @y = y
      @prev_x = x
      @prev_y = y
      @active = true
      @released = false
      @cancelled = false
      @consumed = false
      @duration = 0
      @vpad_stick = nil
    end

    # 指がまだ画面に触れている状態かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def active?
      @active
    end

    # このタッチが正常に指を離して終了したかどうかを返します（離されたフレームのみ参照可）。
    #
    # - 戻り値: `Boolean`
    def released?
      @released
    end

    # システム割り込みや `Input.cancel_touches` 等で強制キャンセルされたかどうかを返します。
    #
    # - 戻り値: `Boolean`
    def cancelled?
      @cancelled
    end

    # UI・GUI等で処理済みとしてマークされているか (バーチャルパッド等への貫通防止)
    #
    # - 戻り値: `Boolean`
    def consumed?
      @consumed
    end

    # このタッチを UI 等で消費済みとしてマークし、以降の処理やバーチャルパッドが反応しないようにします。
    def consume!
      @consumed = true
    end

    # 前フレームからの移動量 (Delta)
    #
    # - 戻り値: `Float` X 方向の移動差分（px）
    def dx
      @x - @prev_x
    end

    # 前フレームからの Y 方向の移動量を返します。
    #
    # - 戻り値: `Float` Y 方向の移動差分（px）
    def dy
      @y - @prev_y
    end

    # 触れた起点からの総移動量
    #
    # - 戻り値: `Float` 開始位置 (`start_x`) からの X 方向総変位（px）
    def total_dx
      @x - @start_x
    end

    # 触れた起点 (`start_y`) からの Y 方向総変位を返します。
    #
    # - 戻り値: `Float` Y 方向総変位（px）
    def total_dy
      @y - @start_y
    end

    # 触れた起点からの直線距離
    #
    # - 戻り値: `Float` 開始座標 `(start_x, start_y)` と現在座標 `(x, y)` のユークリッド距離（px）
    def distance
      Math.hypot(@x - @start_x, @y - @start_y)
    end

    # 内部更新用: 指が動いた時 (アクティブ時のみ)
    # ※ @prev_x / @prev_y はフレーム開始時 (__step) のみ更新するため、ここでは @x / @y のみ更新
    def __update(new_x, new_y)
      return unless @active
      @x = new_x
      @y = new_y
    end

    # 内部更新用: 指が離された/キャンセルされた時 (値フリーズ)
    # ※ @prev_x / @prev_y はフレーム開始時 (__step) のみ更新するため、ここでは @x / @y のみ更新
    def __finish(released, final_x = nil, final_y = nil)
      return unless @active
      if final_x && final_y
        @x = final_x
        @y = final_y
      end
      @active = false
      if released
        @released = true
      else
        @cancelled = true
      end
    end

    # 内部更新用: フレーム進行
    def __step
      @duration += 1 if @active
      @prev_x = @x
      @prev_y = @y
    end
  end

  # キーボード・マウス・ゲームパッド・マルチタッチ・アクションマップを統合管理する入力モジュール。
  module Input
    # キーシンボルからSDL3スキャンコード(SDL_Scancode)へのマッピング
    KEY_MAP = {
      # 記号キー
      minus: 45,
      equal: 46,
      left_bracket: 47,
      right_bracket: 48,
      backslash: 49,
      semicolon: 51,
      apostrophe: 52,
      grave_accent: 53,
      comma: 54,
      period: 55,
      slash: 56,

      # 制御・移動キー
      enter: 40,
      escape: 41,
      backspace: 42,
      tab: 43,
      space: 44,
      insert: 73,
      home: 74,
      page_up: 75,
      delete: 76,
      end: 77,
      page_down: 78,
      right: 79,
      left: 80,
      down: 81,
      up: 82,

      # 特殊・ロック
      caps_lock: 57,
      print_screen: 70,
      scroll_lock: 71,
      pause: 72,
      num_lock: 83,

      # テンキー
      kp_divide: 84,
      kp_multiply: 85,
      kp_subtract: 86,
      kp_add: 87,
      kp_enter: 88,
      kp_1: 89,
      kp_2: 90,
      kp_3: 91,
      kp_4: 92,
      kp_5: 93,
      kp_6: 94,
      kp_7: 95,
      kp_8: 96,
      kp_9: 97,
      kp_0: 98,
      kp_decimal: 99,
      kp_equal: 103,

      # 修飾キー (左右別)
      left_control: 224,
      left_ctrl: 224,
      left_shift: 225,
      left_alt: 226,
      left_super: 227,
      left_win: 227,
      left_command: 227,
      right_control: 228,
      right_ctrl: 228,
      right_shift: 229,
      right_alt: 230,
      right_super: 231,
      right_win: 231,
      right_command: 231,
      menu: 101,

      # 修飾キー (左右統合エイリアス)
      control: 224,
      ctrl: 224,
      shift: 225,
      alt: 226,
      super: 227,
      win: 227,
      command: 227,

      # 数字キー 0
      "0": 39,
      num0: 39
    }

    # ファンクションキー (f1..f12)
    (1..12).each do |i|
      KEY_MAP[:"f#{i}"] = 57 + i
    end

    # アルファベットキー (a..z -> 4..29)
    (?a..?z).each do |ch|
      KEY_MAP[ch.to_sym] = ch.ord - 93
    end

    # 数字キー (1..9, num1..num9 -> 30..38)
    (1..9).each do |i|
      KEY_MAP[:"#{i}"] = 29 + i
      KEY_MAP[:"num#{i}"] = 29 + i
    end

    MOUSE_MAP = {
      left: 0,
      right: 1,
      middle: 2
    }

    # 左右両側に対応する修飾キーエイリアスのキーコードペア
    KEY_ALIASES = {
      control: [224, 228],
      ctrl:    [224, 228],
      shift:   [225, 229],
      alt:     [226, 230],
      super:   [227, 231],
      win:     [227, 231],
      command: [227, 231]
    }

    # キーシンボルまたはキーコードを内部 SDL スキャンコードへ解決します。
    #
    # - `key` (`Symbol`, `Integer`): `KEY_MAP` のキーシンボルまたはキーコード
    # - 戻り値: `Integer`
    # @api private
    def self.resolve_key(key)
      return key if key.is_a?(Integer)
      code = KEY_MAP[key]
      return code if code
      raise ArgumentError, "Unknown key: #{key.inspect}"
    end

    # マウスボタンシンボルまたはボタン ID を内部ボタンコードへ解決します。
    #
    # - `button` (`Symbol`, `Integer`): `:left`, `:right`, `:middle` またはボタン番号
    # - 戻り値: `Integer`
    # @api private
    def self.resolve_mouse(button)
      return button if button.is_a?(Integer)
      code = MOUSE_MAP[button]
      return code if code
      raise ArgumentError, "Unknown mouse button: #{button.inspect}"
    end

    @mouse_consumed    = false
    @wheel_consumed    = false
    @keyboard_consumed = false

    # 内部用: 単一 SDL スキャンコードの押下判定（Dev パッチ等からのマスク適用ポイント）
    def self.__raw_key_pressed?(code)
      Native::Input.key_pressed?(code)
    end

    # 押されている状態 (持続)
    #
    # - `key` (`Symbol`, `Integer`): 判定対象のキー（`:space`, `:a`, `:up`, `:shift`, `:ctrl` 等）
    # - 戻り値: `Boolean`
    def self.key_pressed?(key)
      return false if @keyboard_consumed
      pair = KEY_ALIASES[key]
      if pair
        __raw_key_pressed?(pair[0]) || __raw_key_pressed?(pair[1])
      else
        __raw_key_pressed?(resolve_key(key))
      end
    end

    # 押した瞬間 (トリガー)
    #
    # - `key` (`Symbol`, `Integer`): 判定対象のキー
    # - 戻り値: `Boolean`
    def self.key_push?(key)
      return false if @keyboard_consumed
      pair = KEY_ALIASES[key]
      if pair
        Native::Input.key_push?(pair[0]) || Native::Input.key_push?(pair[1])
      else
        Native::Input.key_push?(resolve_key(key))
      end
    end

    # 離した瞬間 (リリース)
    #
    # - `key` (`Symbol`, `Integer`): 判定対象のキー
    # - 戻り値: `Boolean`
    def self.key_release?(key)
      return false if @keyboard_consumed
      pair = KEY_ALIASES[key]
      if pair
        Native::Input.key_release?(pair[0]) || Native::Input.key_release?(pair[1])
      else
        Native::Input.key_release?(resolve_key(key))
      end
    end

    # 押した瞬間、または長押しによるキーリピート
    #
    # - `key` (`Symbol`, `Integer`): 判定対象のキー
    # - 戻り値: `Boolean`
    def self.key_repeat?(key)
      return false if @keyboard_consumed
      pair = KEY_ALIASES[key]
      if pair
        Native::Input.key_repeat?(pair[0]) || Native::Input.key_repeat?(pair[1])
      else
        Native::Input.key_repeat?(resolve_key(key))
      end
    end

    @frame_chars = nil

    # フレーム内で入力された文字（UTF-8文字列）の配列
    # IME 確定文字やキーボード文字入力を取得します。同一フレーム内では同じ配列（複製）を返します。
    #
    # - 戻り値: `Array<String>`
    def self.input_chars
      return [] if @keyboard_consumed
      @frame_chars ||= Native::Input.input_chars
      @frame_chars.dup
    end

    # IME変換候補ウィンドウの位置設定
    #
    # - `x` (`Integer`): ウィンドウ内の論理 X 座標
    # - `y` (`Integer`): ウィンドウ内の論理 Y 座標
    def self.set_ime_position(x, y)
      Native::Input.set_ime_position(x.to_i, y.to_i)
    end

    # 現在 IME で変換中の未確定文字列（UTF-8、変換中でない場合は空文字）を返します。
    #
    # - 戻り値: `String`
    def self.ime_text
      return "" if @keyboard_consumed
      Native::Input.ime_text
    end

    # 未確定文字列内のカーソル開始位置（文字インデックス）を返します。
    #
    # - 戻り値: `Integer`
    def self.ime_cursor
      return 0 if @keyboard_consumed
      Native::Input.ime_cursor
    end

    # 未確定文字列内の選択（強調変換文節）長（文字数）を返します。
    #
    # - 戻り値: `Integer`
    def self.ime_length
      return 0 if @keyboard_consumed
      Native::Input.ime_length
    end

    # IME で変換中（または同フレームに確定/キャンセルが発生した直後）かどうかを返します。
    #
    # - 戻り値: `Boolean`
    def self.ime_composing?
      return false if @keyboard_consumed
      Native::Input.ime_composing?
    end

    # マウス座標 (タッチ操作時は未消費のアクティブタッチ座標を透過的に反映)
    #
    # - 戻り値: `Float` 論理画面空間の X 座標
    def self.mouse_x
      if @using_touch
        t = __mouse_emulation_touch
        t ? t.x : (@last_emulated_mx || Native::Input.mouse_x)
      else
        Native::Input.mouse_x
      end
    end

    # マウスの論理 Y 座標を取得します（タッチ操作時は未消費のアクティブタッチ座標を透過的に反映）。
    #
    # - 戻り値: `Float` 論理画面空間の Y 座標
    def self.mouse_y
      if @using_touch
        t = __mouse_emulation_touch
        t ? t.y : (@last_emulated_my || Native::Input.mouse_y)
      else
        Native::Input.mouse_y
      end
    end

    # 現在のマウス座標 `[mouse_x, mouse_y]` を返します。
    #
    # - 戻り値: `Array<Float>` `[x, y]`
    def self.mouse_pos
      [mouse_x, mouse_y]
    end

    @prev_mouse_x = nil
    @prev_mouse_y = nil
    @mouse_dx = 0.0
    @mouse_dy = 0.0

    # 前フレームからのマウスの論理 X 移動量を返します。
    #
    # - 戻り値: `Float`
    def self.mouse_dx
      @mouse_dx
    end

    # 前フレームからのマウスの論理 Y 移動量を返します。
    #
    # - 戻り値: `Float`
    def self.mouse_dy
      @mouse_dy
    end

    # 現在のアクティブカメラを考慮したマウスのワールド X 座標を返します。
    #
    # - 戻り値: `Float`
    def self.mouse_world_x
      Window.to_world(mouse_x, mouse_y)[0]
    end

    # 現在のアクティブカメラを考慮したマウスのワールド Y 座標を返します。
    #
    # - 戻り値: `Float`
    def self.mouse_world_y
      Window.to_world(mouse_x, mouse_y)[1]
    end

    # 現在のアクティブカメラを考慮したマウスのワールド座標 `[x, y]` を返します。
    #
    # - 戻り値: `Array<Float>` `[world_x, world_y]`
    def self.mouse_world_pos
      Window.to_world(mouse_x, mouse_y)
    end

    def self.__release_mouse_touch!(touch)
      @mouse_touch_id = nil if touch && @mouse_touch_id == touch.id
    end

    # タッチ操作をマウス左ボタンとしてエミュレートする対象の Touch を取得
    # (同一タッチのドラッグ中は consume! されていても継続して追跡)
    def self.__mouse_emulation_touch
      return nil unless @using_touch

      # 1. 既にマウス操作として追跡中のタッチがあれば、消費済みであっても離されるまで継続追跡
      if @mouse_touch_id
        t = @active_touches[@mouse_touch_id]
        if t.nil?
          i = 0
          len = @touches.length
          while i < len
            cand = @touches[i]
            if cand && cand.id == @mouse_touch_id
              t = cand
              break
            end
            i += 1
          end
        end

        if t && (t.active? || t.released?)
          return t
        else
          @mouse_touch_id = nil
        end
      end

      # 2. 追跡対象がなければ、未消費のタッチから新たに選定（active を優先、同フレーム内 DOWN→UP も救済）
      fallback_released = nil
      i = 0
      len = @touches.length
      while i < len
        t = @touches[i]
        if t && !t.consumed?
          if t.active?
            @mouse_touch_id = t.id
            return t
          elsif t.released? && fallback_released.nil?
            fallback_released = t
          end
        end
        i += 1
      end
      if fallback_released
        @mouse_touch_id = fallback_released.id
        return fallback_released
      end
      nil
    end

    # マウスボタンが押されているかどうかを返します（`consume_mouse!` 済み時は `false`、タッチ操作時は `:left` をタッチでエミュレート）。
    #
    # - `button` (`Symbol`, `Integer`): 判定対象ボタン（`:left`, `:right`, `:middle`、デフォルト: `:left`）
    # - 戻り値: `Boolean`
    def self.__raw_mouse_pressed?(button = :left)
      b = resolve_mouse(button)
      if @using_touch
        if b == 0 # 左クリックのみタッチでエミュレート
          t = __mouse_emulation_touch
          t ? t.active? : false
        else
          false
        end
      else
        Native::Input.mouse_pressed?(b)
      end
    end

    def self.mouse_pressed?(button = :left)
      return false if @mouse_consumed
      __raw_mouse_pressed?(button)
    end

    # マウスボタンが押された瞬間（トリガー）かどうかを返します（`consume_mouse!` 済み時は `false`）。
    #
    # - `button` (`Symbol`, `Integer`): 判定対象ボタン（`:left`, `:right`, `:middle`、デフォルト: `:left`）
    # - 戻り値: `Boolean`
    def self.mouse_push?(button = :left)
      return false if @mouse_consumed
      b = resolve_mouse(button)
      if @using_touch
        if b == 0
          t = __mouse_emulation_touch
          t ? (t.duration == 0 && !t.cancelled?) : false
        else
          false
        end
      else
        Native::Input.mouse_push?(b)
      end
    end

    # マウスボタンが離された瞬間（リリース）かどうかを返します（`consume_mouse!` 済み時は `false`）。
    #
    # - `button` (`Symbol`, `Integer`): 判定対象ボタン（`:left`, `:right`, `:middle`、デフォルト: `:left`）
    # - 戻り値: `Boolean`
    def self.mouse_release?(button = :left)
      return false if @mouse_consumed
      b = resolve_mouse(button)
      if @using_touch
        if b == 0
          t = __mouse_emulation_touch
          t ? t.released? : false
        else
          false
        end
      else
        Native::Input.mouse_release?(b)
      end
    end

    # 現在のマウス操作（またはタッチ）を消費し、以降のUIやゲーム側のクリック・ホイール反応を抑止
    def self.consume_mouse!
      @mouse_consumed = true
      @wheel_consumed = true
      if @using_touch
        t = __mouse_emulation_touch
        t.consume! if t
      else
        @virtual_pad.consume_mouse_touch! if @virtual_pad
      end
    end

    # このフレームでマウス入力が消費済みかどうかを返します。
    def self.mouse_consumed?
      !!@mouse_consumed
    end

    # このフレームのマウスホイール入力を消費し、以降のホイール判定を 0.0 として扱います。
    def self.consume_mouse_wheel!
      @wheel_consumed = true
    end

    # このフレームでマウスホイール入力が消費済みかどうかを返します。
    def self.mouse_wheel_consumed?
      !!@wheel_consumed
    end

    # このフレームのキーボード入力を消費し、以降のキー判定・アクションのキーボード入力を抑止します。
    def self.consume_keyboard!
      @keyboard_consumed = true
    end

    # このフレームでキーボード入力が消費済みかどうかを返します。
    def self.keyboard_consumed?
      !!@keyboard_consumed
    end

    # マウスホイール (スクロール量)
    #
    # - 戻り値: `Float` 水平スクロール量
    def self.mouse_wheel_x
      return 0.0 if @wheel_consumed
      Native::Input.mouse_wheel_x
    end

    # マウスホイールの垂直スクロール量を取得します。
    #
    # - 戻り値: `Float` 垂直スクロール量（上回転が正）
    def self.mouse_wheel_y
      return 0.0 if @wheel_consumed
      Native::Input.mouse_wheel_y
    end

    # マウスホイールの垂直スクロール量（`mouse_wheel_y` と同値）を取得します。
    #
    # - 戻り値: `Float`
    def self.mouse_wheel
      return 0.0 if @wheel_consumed
      Native::Input.mouse_wheel
    end

    # クリップボード
    # システムのクリップボードにあるテキスト文字列を取得します。
    #
    # - 戻り値: `String`
    def self.clipboard
      Native::Input.clipboard
    end

    # システムのクリップボードに文字列を設定します。
    #
    # - `str` (`String`): コピーするテキスト文字列
    def self.clipboard=(str)
      Native::Input.clipboard = str.to_s
    end

    # このフレームでペースト操作が行われたかどうかを返します。
    # ネイティブ環境では `Ctrl+V` / `Cmd+V` 押下フレーム、Wasm 環境ではブラウザの `paste` イベント受信フレームで `true` になります。
    #
    # - 戻り値: `Boolean`
    def self.pasted?
      Native::Input.pasted?
    end

    # このフレームでウィンドウへドラッグ＆ドロップされたファイルのパス一覧を返します。
    # ドロップされていないフレームでは空配列 `[]` を返します。
    #
    # - 戻り値: `Array<String>`
    def self.dropped_files
      Native::Input.dropped_files
    end

    # ==========================================
    # ゲームパッド API
    # ==========================================

    # ゲームパッドボタンのシンボルまたは番号を内部ボタン ID へ解決します。
    #
    # - `btn` (`Symbol`, `Integer`): `:a`, `:b`, `:x`, `:y`, `:lb`, `:rb`, `:start`, `:back`, `:dpad_up` 等、またはボタン ID
    # - 戻り値: `Integer`
    # @api private
    def self.resolve_gamepad_button(btn)
      return btn.to_i if btn.is_a?(Integer)
      case btn
      when :a, :cross then 0
      when :b, :circle then 1
      when :x, :square then 2
      when :y, :triangle then 3
      when :back, :select, :share then 4
      when :guide, :home then 5
      when :start, :options, :menu then 6
      when :left_thumb, :lthumb, :l3 then 7
      when :right_thumb, :rthumb, :r3 then 8
      when :lb, :left_bumper, :l1 then 9
      when :rb, :right_bumper, :r1 then 10
      when :dpad_up, :up then 11
      when :dpad_down, :down then 12
      when :dpad_left, :left then 13
      when :dpad_right, :right then 14
      else
        raise ArgumentError, "Unknown gamepad button: #{btn.inspect}"
      end
    end

    # ゲームパッド軸のシンボルまたは番号を内部軸 ID へ解決します。
    #
    # - `axis` (`Symbol`, `Integer`): `:lx`, `:ly`, `:rx`, `:ry`, `:lt`, `:rt`（`:left_x`, `:left_trigger` 等も可）または軸 ID
    # - 戻り値: `Integer`
    # @api private
    def self.resolve_gamepad_axis(axis)
      return axis if axis.is_a?(Integer)
      case axis
      when :lx, :left_x then 0
      when :ly, :left_y then 1
      when :rx, :right_x then 2
      when :ry, :right_y then 3
      when :lt, :left_trigger, :l2 then 4
      when :rt, :right_trigger, :r2 then 5
      else
        raise ArgumentError, "Unknown gamepad axis: #{axis.inspect}"
      end
    end

    # 指定した ID のゲームパッドが接続されているかどうかを返します。
    #
    # - `id` (`Integer`): ゲームパッド番号（0 始まり、デフォルト: 0）
    # - 戻り値: `Boolean`
    def self.gamepad_connected?(id = 0)
      Native::Input.gamepad_connected?(id.to_i)
    end

    # ゲームパッドのアナログ軸入力値を取得します。
    #
    # - `axis` (`Symbol`, `Integer`): 軸指定（`:lx`, `:ly`, `:rx`, `:ry`, `:lt`, `:rt` 等）
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Float` スティックは `-1.0 〜 1.0`、トリガーは `0.0 〜 1.0`
    def self.gamepad_axis(axis, id = 0)
      Native::Input.gamepad_axis(id.to_i, resolve_gamepad_axis(axis))
    end

    # ゲームパッドのボタンが押されている状態（持続）かどうかを返します。
    #
    # - `button` (`Symbol`, `Integer`): ボタン指定（`:a`, `:b`, `:lb`, `:dpad_up` 等）
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Boolean`
    def self.gamepad_button_pressed?(button, id = 0)
      Native::Input.gamepad_button_pressed?(id.to_i, resolve_gamepad_button(button))
    end

    # ゲームパッドのボタンが押された瞬間（トリガー）かどうかを返します。
    #
    # - `button` (`Symbol`, `Integer`): ボタン指定
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Boolean`
    def self.gamepad_button_push?(button, id = 0)
      Native::Input.gamepad_button_push?(id.to_i, resolve_gamepad_button(button))
    end

    # ゲームパッドのボタンが離された瞬間（リリース）かどうかを返します。
    #
    # - `button` (`Symbol`, `Integer`): ボタン指定
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Boolean`
    def self.gamepad_button_release?(button, id = 0)
      Native::Input.gamepad_button_release?(id.to_i, resolve_gamepad_button(button))
    end

    # ゲームパッドのボタンが押された瞬間、または長押しによるリピートかどうかを返します。
    #
    # - `button` (`Symbol`, `Integer`): ボタン指定
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - `delay:` (`Integer`): 初回リピートまでの待機フレーム数（デフォルト: `DEFAULT_REPEAT_DELAY` = 24）
    # - `interval:` (`Integer`): 以降のリピート間隔フレーム数（デフォルト: `DEFAULT_REPEAT_INTERVAL` = 6）
    # - 戻り値: `Boolean`
    def self.gamepad_button_repeat?(button, id = 0, delay: DEFAULT_REPEAT_DELAY, interval: DEFAULT_REPEAT_INTERVAL)
      pad_id = id.to_i
      return false if pad_id < 0
      btn_code = resolve_gamepad_button(button)
      __track_gamepad_id(pad_id)
      return false unless Native::Input.gamepad_button_pressed?(pad_id, btn_code)

      key = (pad_id << 8) | btn_code
      held = @gamepad_hold_frames[key] || 0
      return true if held == 0

      dl = delay.to_i
      dl = 1 if dl < 1
      iv = interval.to_i
      iv = 1 if iv < 1
      held >= dl && ((held - dl) % iv) == 0
    end

    # ゲームパッドの振動 (デュアルランブル)
    #
    # - `strong` (`Numeric`): 低周波（強）モーター強度 `0.0 〜 1.0`（デフォルト: 1.0）
    # - `weak` (`Numeric`): 高周波（弱）モーター強度 `0.0 〜 1.0`（デフォルト: 1.0）
    # - `duration` (`Numeric`): 振動時間（フレーム数、デフォルト: 12）
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    def self.vibrate_gamepad(strong = 1.0, weak = 1.0, duration = 12, id = 0)
      Native::Input.vibrate_gamepad(id.to_i, strong.to_f, weak.to_f, duration.to_f / 60.0)
    end

    # スマホ/デバイス本体の振動 (Web/Android等)
    #
    # - `duration` (`Numeric`): 振動時間（フレーム数、デフォルト: 12）
    def self.vibrate(duration = 12)
      Native::Input.vibrate(duration.to_f / 60.0)
    end

    # アナログスティックの円形デッドゾーン処理 (Radial Deadzone)
    # 入力ベクトル長が `deadzone` 以下なら `[0.0, 0.0]` とし、超えた分を `0.0 〜 1.0` に再スケールします。
    #
    # - `vx` (`Numeric`): X 軸生入力値
    # - `vy` (`Numeric`): Y 軸生入力値
    # - `deadzone` (`Numeric`): 不感帯しきい値（`0.0 〜 1.0`、デフォルト: 0.2）
    # - 戻り値: `Array<Float>` `[x, y]`
    # @api private
    def self.apply_deadzone(vx, vy, deadzone = 0.2)
      len = Math.sqrt(vx * vx + vy * vy)
      if len <= deadzone
        return [0.0, 0.0]
      end
      scale = (len - deadzone) / (1.0 - deadzone)
      scale = 1.0 if scale > 1.0
      [(vx / len) * scale, (vy / len) * scale]
    end

    # 左スティックの正規化ベクトル [x, y] (-1.0 .. 1.0)
    #
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - `deadzone` (`Numeric`): 円形デッドゾーンしきい値（デフォルト: 0.2）
    # - 戻り値: `Array<Float>` `[x, y]`
    def self.left_stick(id = 0, deadzone = 0.2)
      vx = gamepad_axis(0, id)
      vy = gamepad_axis(1, id)
      apply_deadzone(vx, vy, deadzone)
    end

    # 右スティックの正規化ベクトル [x, y] (-1.0 .. 1.0)
    #
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - `deadzone` (`Numeric`): 円形デッドゾーンしきい値（デフォルト: 0.2）
    # - 戻り値: `Array<Float>` `[x, y]`
    def self.right_stick(id = 0, deadzone = 0.2)
      vx = gamepad_axis(2, id)
      vy = gamepad_axis(3, id)
      apply_deadzone(vx, vy, deadzone)
    end

    # ==========================================
    # 方向・移動 API (DXRuby 互換 & 簡易アクセス)
    # ==========================================
    # 水平方向の入力値 (-1.0 .. 1.0)
    # デフォルトでアクション :left と :right を合成
    #
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Float` `-1.0 〜 1.0`
    def self.x(id = 0)
      axis(:left, :right, id)
    end

    # 垂直方向の入力値 (-1.0 .. 1.0)
    # デフォルトでアクション :up と :down を合成
    #
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Float` `-1.0 〜 1.0`
    def self.y(id = 0)
      axis(:up, :down, id)
    end

    # 右スティック水平方向 (-1.0 .. 1.0)
    # バーチャルパッドからの照準ベクトルが入力されている場合はそちらを優先します。
    #
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Float` `-1.0 〜 1.0`
    def self.rx(id = 0)
      return @vpad_rx if @vpad_rx && @vpad_rx != 0.0
      stick = right_stick(id, 0.2)
      stick[0].to_f
    end

    # 右スティック垂直方向 (-1.0 .. 1.0)
    # バーチャルパッドからの照準ベクトルが入力されている場合はそちらを優先します。
    #
    # - `id` (`Integer`): ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Float` `-1.0 〜 1.0`
    def self.ry(id = 0)
      return @vpad_ry if @vpad_ry && @vpad_ry != 0.0
      stick = right_stick(id, 0.2)
      stick[1].to_f
    end

    # ==========================================
    # アクションマッピング API (Input Action Map)
    # ==========================================
    DEFAULT_REPEAT_DELAY    = 24
    DEFAULT_REPEAT_INTERVAL = 6
    GAMEPAD_BUTTON_COUNT    = 15

    @actions = {}
    @action_prev_masks = {}
    @action_hold_frames = {}
    @gamepad_hold_frames = {}
    @tracked_gamepad_mask = 0xF
    @tracked_gamepad_ids = [0, 1, 2, 3]
    @virtual_pad = nil
    @vpad_actions_cur = {}
    @vpad_rx = 0.0
    @vpad_ry = 0.0

    # 現在定義されているアクションマップ全体のハッシュを返します。
    #
    # - 戻り値: `Hash`
    def self.actions
      @actions
    end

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
      @vpad_actions_cur.clear
      @vpad_rx = 0.0
      @vpad_ry = 0.0
    end

    # 仮想アクション注入 (VirtualPad 等から今フレームのアクション強度を注入)
    #
    # - `name` (`Symbol`): 注入するアクション名
    # - `strength` (`Numeric`): 強度（`0.0 〜 1.0` にクランプ、デフォルト: 1.0）
    def self.inject_action(name, strength = 1.0)
      sym = name.to_sym
      val = strength.to_f.clamp(0.0, 1.0)
      cur = @vpad_actions_cur[sym] || 0.0
      @vpad_actions_cur[sym] = val if val > cur
    end

    # 仮想2次元ベクトル注入 (VirtualPad のスティックやフリック方向を移動アクションへ注入)
    #
    # - `dx` (`Numeric`): 水平成分（負で `:left`、正で `:right` へ注入）
    # - `dy` (`Numeric`): 垂直成分（負で `:up`、正で `:down` へ注入）
    def self.inject_vector(dx, dy)
      vx = dx.to_f
      vy = dy.to_f
      len = Math.hypot(vx, vy)
      if len > 1.0
        vx /= len
        vy /= len
      end
      if vx < 0.0
        inject_action(:left, -vx)
      elsif vx > 0.0
        inject_action(:right, vx)
      end
      if vy < 0.0
        inject_action(:up, -vy)
      elsif vy > 0.0
        inject_action(:down, vy)
      end
    end

    # 仮想右スティックベクトル注入 (VirtualPad の照準スティック等を Input.rx / Input.ry へ注入)
    #
    # - `dx` (`Numeric`): 右スティック水平成分（`-1.0 〜 1.0`）
    # - `dy` (`Numeric`): 右スティック垂直成分（`-1.0 〜 1.0`）
    def self.inject_right_vector(dx, dy)
      rx = dx.to_f
      ry = dy.to_f
      len = Math.hypot(rx, ry)
      if len > 1.0
        rx /= len
        ry /= len
      end
      @vpad_rx = rx
      @vpad_ry = ry
    end

    # アクションの定義・追加登録
    # キーボード・ゲームパッド・マウス・アナログスティックを統一的な論理アクション名へ紐付けます。
    # 同じ `name` に対して複数回呼び出すと、既定では既存のバインドに追記されます（`replace: true` で上書き再定義）。
    #
    # - `name` (`Symbol`): アクション名（例: `:jump`, `:ui_accept`）
    # - `keys:` (`Symbol`, `Array<Symbol>`, `nil`): キーボードのキー
    # - `gamepad:` (`Symbol`, `Integer`, `Array`, `nil`): ゲームパッドのボタン
    # - `mouse:` (`Symbol`, `Integer`, `Array`, `nil`): マウスのボタン（`:left`, `:right`, `:middle`）
    # - `stick:` (`Symbol`, `nil`): スティック方向ショートカット（`:up`, `:down`, `:left`, `:right`）
    # - `axes:` (`Array<Array>`, `nil`): アナログ軸バインド `[axis_sym, direction, threshold]`
    # - `replace:` (`Boolean`): `true` の場合、既存のバインドを破棄して新しく定義し直す（デフォルト: `false`）
    def self.define_action(name, keys: nil, gamepad: nil, mouse: nil, stick: nil, axes: nil, replace: false)
      sym = name.to_sym
      if replace
        @actions[sym] = { keys: [], gamepad: [], mouse: [], axes: [] }
        @action_prev_masks.delete(sym)
        @action_hold_frames.delete(sym)
      end
      act = (@actions[sym] ||= { keys: [], gamepad: [], mouse: [], axes: [] })
      if keys
        Array(keys).each do |k|
          pair = KEY_ALIASES[k]
          if pair
            act[:keys] << pair[0] unless act[:keys].include?(pair[0])
            act[:keys] << pair[1] unless act[:keys].include?(pair[1])
          else
            rk = resolve_key(k)
            act[:keys] << rk unless act[:keys].include?(rk)
          end
        end
      end
      if gamepad
        Array(gamepad).each do |b|
          rb = resolve_gamepad_button(b)
          act[:gamepad] << rb unless act[:gamepad].include?(rb)
        end
      end
      if mouse
        Array(mouse).each do |m|
          rm = resolve_mouse(m)
          act[:mouse] << rm unless act[:mouse].include?(rm)
        end
      end
      if stick
        case stick
        when :up    then (act[:axes] << [:ly, :negative, 0.5, 0.2]) unless act[:axes].any? { |a| a[0] == :ly && a[1] == :negative }
        when :down  then (act[:axes] << [:ly, :positive, 0.5, 0.2]) unless act[:axes].any? { |a| a[0] == :ly && a[1] == :positive }
        when :left  then (act[:axes] << [:lx, :negative, 0.5, 0.2]) unless act[:axes].any? { |a| a[0] == :lx && a[1] == :negative }
        when :right then (act[:axes] << [:lx, :positive, 0.5, 0.2]) unless act[:axes].any? { |a| a[0] == :lx && a[1] == :positive }
        end
      end
      if axes
        Array(axes).each do |ax|
          act[:axes] << ax unless act[:axes].include?(ax)
        end
      end
      act
    end

    # 指定したアクション、またはユーザー定義アクションをクリア（引数なし時はシステム既定アクションを復元）
    #
    # - `name` (`Symbol`, `nil`): 削除するアクション名（`nil` の場合は全定義を初期化しシステム既定アクションのみ残す）
    def self.clear_action(name = nil)
      if name
        sym = name.to_sym
        @actions.delete(sym)
        @action_prev_masks.delete(sym)
        @action_hold_frames.delete(sym)
      else
        @actions.clear
        @action_prev_masks.clear
        @action_hold_frames.clear
        __init_default_actions
      end
    end

    # アクションの強度 (0.0 .. 1.0)
    #
    # - `name` (`Symbol`): 判定するアクション名
    # - `id` (`Integer`): 対象ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Float` `0.0 〜 1.0`
    def self.action_strength(name, id = 0)
      sym = name.to_sym
      vpad_val = @vpad_actions_cur[sym] || 0.0
      act = @actions[sym]
      return vpad_val unless act

      max_val = vpad_val

      # 1. キーボード
      unless @keyboard_consumed
        act[:keys].each do |k|
          return 1.0 if __raw_key_pressed?(k)
        end
      end

      # 2. ゲームパッドボタン
      act[:gamepad].each do |b|
        return 1.0 if Native::Input.gamepad_button_pressed?(id.to_i, b)
      end

      # 3. マウスボタン (タッチ・consume_mouse! 経由で判定)
      act[:mouse].each do |m|
        return 1.0 if mouse_pressed?(m)
      end

      # 4. アナログ軸 (トリガーやスティック、VirtualPad 右スティック含む)
      act[:axes].each do |ax_def|
        axis_name, dir, _thresh, deadzone = ax_def
        deadzone ||= 0.2
        val = __axis_value_with_vpad(axis_name, id)
        raw = case dir
              when :positive then val > 0.0 ? val : 0.0
              when :negative then val < 0.0 ? -val : 0.0
              else val > 0.0 ? val : 0.0
              end

        strength = if raw <= deadzone
                     0.0
                   else
                     ((raw - deadzone) / (1.0 - deadzone)).clamp(0.0, 1.0)
                   end

        max_val = strength if strength > max_val
      end

      max_val
    end

    # アクションが押されているか (持続)
    #
    # - `name` (`Symbol`): 判定するアクション名
    # - `id` (`Integer`): 対象ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Boolean`
    def self.action_pressed?(name, id = 0)
      __action_pressed_impl?(name, id, true)
    end

    def self.__raw_action_pressed?(name, id = 0)
      __action_pressed_impl?(name, id, false)
    end

    def self.__action_pressed_impl?(name, id, check_consume)
      sym = name.to_sym
      vpad_val = @vpad_actions_cur[sym] || 0.0
      return true if vpad_val >= 0.5

      act = @actions[sym]
      return false unless act

      # キーボード
      unless check_consume && @keyboard_consumed
        act[:keys].each do |k|
          return true if __raw_key_pressed?(k)
        end
      end

      # ゲームパッドボタン
      act[:gamepad].each do |b|
        return true if Native::Input.gamepad_button_pressed?(id.to_i, b)
      end

      # マウスボタン (タッチ・consume_mouse! 経由で判定)
      act[:mouse].each do |m|
        if check_consume
          return true if mouse_pressed?(m)
        else
          return true if __raw_mouse_pressed?(m)
        end
      end

      # アナログ軸
      act[:axes].each do |ax_def|
        return true if __axis_active?(ax_def, id)
      end

      false
    end

    # アクションが押された瞬間か (トリガー: 論理アクション単位で OFF → ON になったフレームのみ true)
    #
    # - `name` (`Symbol`): 判定するアクション名
    # - `id` (`Integer`): 対象ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Boolean`
    def self.action_push?(name, id = 0)
      pad_id = id.to_i
      return false if pad_id < 0
      sym = name.to_sym
      bit = __track_gamepad_id(pad_id)
      cur = action_pressed?(sym, pad_id)
      prev = ((@action_prev_masks[sym] || 0) & bit) != 0
      cur && !prev
    end

    # アクションが離された瞬間か (リリース: 論理アクション単位で ON → OFF になったフレームのみ true)
    #
    # - `name` (`Symbol`): 判定するアクション名
    # - `id` (`Integer`): 対象ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Boolean`
    def self.action_release?(name, id = 0)
      pad_id = id.to_i
      return false if pad_id < 0
      sym = name.to_sym
      bit = __track_gamepad_id(pad_id)
      cur = action_pressed?(sym, pad_id)
      prev = ((@action_prev_masks[sym] || 0) & bit) != 0
      !cur && prev
    end

    # アクションが押された瞬間、または長押しによるリピートかどうかを返します。
    #
    # - `name` (`Symbol`): 判定するアクション名
    # - `id` (`Integer`): 対象ゲームパッド番号（デフォルト: 0）
    # - `delay:` (`Integer`): 初回リピートまでの待機フレーム数（デフォルト: `DEFAULT_REPEAT_DELAY` = 24）
    # - `interval:` (`Integer`): 以降のリピート間隔フレーム数（デフォルト: `DEFAULT_REPEAT_INTERVAL` = 6）
    # - 戻り値: `Boolean`
    def self.action_repeat?(name, id = 0, delay: DEFAULT_REPEAT_DELAY, interval: DEFAULT_REPEAT_INTERVAL)
      pad_id = id.to_i
      return false if pad_id < 0
      sym = name.to_sym
      __track_gamepad_id(pad_id)
      return false unless action_pressed?(sym, pad_id)

      holds = @action_hold_frames[sym]
      held = holds ? (holds[pad_id] || 0) : 0
      return true if held == 0

      dl = delay.to_i
      dl = 1 if dl < 1
      iv = interval.to_i
      iv = 1 if iv < 1
      held >= dl && ((held - dl) % iv) == 0
    end

    def self.__axis_value_with_vpad(axis_name, pad_id)
      val = gamepad_axis(axis_name, pad_id)
      vpad_val = if axis_name == :right_x
                   @vpad_rx
                 elsif axis_name == :right_y
                   @vpad_ry
                 else
                   0.0
                 end
      vpad_val.abs > val.abs ? vpad_val : val
    end

    def self.__axis_active?(ax_def, pad_id)
      axis_name, dir, thresh, _deadzone = ax_def
      thresh ||= 0.5
      val = __axis_value_with_vpad(axis_name, pad_id)
      case dir
      when :positive then val >= thresh
      when :negative then val <= -thresh
      else val >= thresh
      end
    end

    def self.__track_gamepad_id(pad_id)
      bit = 1 << pad_id
      if (@tracked_gamepad_mask & bit) == 0
        @tracked_gamepad_mask |= bit
        @tracked_gamepad_ids << pad_id
      end
      bit
    end

    # 軸の入力値 (-1.0 .. 1.0)
    # positive_action の強さ - negative_action の強さ
    #
    # - `negative_action` (`Symbol`): 負方向（左・上など）に割り当てるアクション名
    # - `positive_action` (`Symbol`): 正方向（右・下など）に割り当てるアクション名
    # - `id` (`Integer`): 対象ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Float` `-1.0 〜 1.0`
    def self.axis(negative_action, positive_action, id = 0)
      pos = action_strength(positive_action, id)
      neg = action_strength(negative_action, id)
      pos - neg
    end

    # 2次元移動ベクトル [dx, dy]
    # 4方向のアクションからベクトルを算出し、長さを 1.0 にクランプ (斜め移動速度超過を防止)
    # 引数省略時はデフォルトで (:left, :right, :up, :down) を使用
    #
    # - `negative_x` (`Symbol`): 左方向アクション名（デフォルト: `:left`）
    # - `positive_x` (`Symbol`): 右方向アクション名（デフォルト: `:right`）
    # - `negative_y` (`Symbol`): 上方向アクション名（デフォルト: `:up`）
    # - `positive_y` (`Symbol`): 下方向アクション名（デフォルト: `:down`）
    # - `id` (`Integer`): 対象ゲームパッド番号（デフォルト: 0）
    # - 戻り値: `Array<Float>` `[dx, dy]`（長さ最大 1.0）
    def self.vector(negative_x = :left, positive_x = :right, negative_y = :up, positive_y = :down, id = 0)
      dx = axis(negative_x, positive_x, id)
      dy = axis(negative_y, positive_y, id)

      len = Math.sqrt(dx * dx + dy * dy)
      if len > 1.0
        dx /= len
        dy /= len
      end
      [dx, dy]
    end

    # ==========================================================================
    # マルチタッチ API (Touch Session Lifecycle)
    # ==========================================================================
    @active_touches = {}
    @touches = []
    @using_touch = false
    @mouse_touch_id = nil
    @touch_guard_frames = 0
    @last_raw_mx = 0.0
    @last_raw_my = 0.0

    # 現在タッチ操作モード中か (ブラウザのタッチ由来マウスエミュレーションを自動排除し、物理マウス移動時にfalseへ復帰)
    #
    # - 戻り値: `Boolean`
    def self.using_touch?
      @using_touch
    end

    # 現在アクティブ、またはこのフレームで離された Touch オブジェクトの配列
    #
    # - 戻り値: `Array<Touch>`
    def self.touches
      @touches
    end

    # タッチIDから該当する Touch オブジェクトを取得 (無効/終了時は nil)
    #
    # - `id` (`Integer`): 取得するタッチの ID
    # - 戻り値: `Touch`, `nil`
    def self.touch(id)
      @active_touches[id]
    end

    # タッチ入力が利用可能・発生しているか
    #
    # - 戻り値: `Boolean`
    def self.touch_available?
      !@active_touches.empty? || !@touches.empty?
    end

    # 現在追跡中の全タッチセッションを強制キャンセルします (シーン・モーダル遷移時の誤タッチ防止)
    def self.cancel_touches
      i = 0
      len = @touches.length
      while i < len
        t = @touches[i]
        t.__finish(false) if t
        i += 1
      end
      @active_touches.clear
      @touches.clear
      @mouse_touch_id = nil
      @mouse_consumed = false
      @wheel_consumed = false
      @vpad_actions_cur.clear
      @vpad_rx = 0.0
      @vpad_ry = 0.0
      @virtual_pad.reset if @virtual_pad
      Native::Input.touch_clear_events
    end

    # フレーム開始時: 終了済みTouchの除去 & Cカーネルからの生イベント反映
    def self.__begin_frame
      @mouse_consumed = false
      @wheel_consumed = false
      @keyboard_consumed = false
      @frame_chars = nil
      @vpad_actions_cur.clear
      @vpad_rx = 0.0
      @vpad_ry = 0.0

      # 1. 前フレームで終了（離脱/キャンセル）していた Touch を一覧から除外
      i = 0
      while i < @touches.length
        t = @touches[i]
        if t.released? || t.cancelled?
          @touches.delete_at(i)
        else
          t.__step
          i += 1
        end
      end

      # 2. Cカーネルのキューから生イベントを読み出す
      count = Native::Input.touch_event_count
      if count > 0
        idx = 0
        while idx < count
          tid  = Native::Input.touch_event_id(idx)
          type = Native::Input.touch_event_type(idx)
          tx   = Native::Input.touch_event_x(idx)
          ty   = Native::Input.touch_event_y(idx)

          case type
          when 0 # DOWN
            if (old_t = @active_touches.delete(tid))
              old_t.__finish(false, tx, ty)
            end
            t = Touch.new(tid, tx, ty)
            @active_touches[tid] = t
            @touches << t
          when 1 # MOVE
            t = @active_touches[tid]
            t.__update(tx, ty) if t
          when 2 # UP
            t = @active_touches.delete(tid)
            t.__finish(true, tx, ty) if t
          when 3 # CANCEL
            t = @active_touches.delete(tid)
            t.__finish(false, tx, ty) if t
          end

          idx += 1
        end
        Native::Input.touch_clear_events
      end

      # 3. タッチ操作モードと物理マウス復帰の自動判定
      raw_mx = Native::Input.mouse_x
      raw_my = Native::Input.mouse_y
      if !@touches.empty?
        @using_touch = true
        @touch_guard_frames = 10
        t = __mouse_emulation_touch
        if t
          @last_emulated_mx = t.x
          @last_emulated_my = t.y
        end
      elsif @touch_guard_frames > 0
        @touch_guard_frames -= 1
      elsif @using_touch
        if (raw_mx - @last_raw_mx).abs > 0.5 || (raw_my - @last_raw_my).abs > 0.5 ||
           Native::Input.mouse_wheel_y != 0.0 || Native::Input.mouse_wheel_x != 0.0
          @using_touch = false
          @last_emulated_mx = nil
          @last_emulated_my = nil
        end
      end
      @last_raw_mx = raw_mx
      @last_raw_my = raw_my

      cur_mx = mouse_x.to_f
      cur_my = mouse_y.to_f
      if @prev_mouse_x.nil?
        @mouse_dx = 0.0
        @mouse_dy = 0.0
      else
        @mouse_dx = cur_mx - @prev_mouse_x
        @mouse_dy = cur_my - @prev_mouse_y
      end
      @prev_mouse_x = cur_mx
      @prev_mouse_y = cur_my
    end

    # GUI.begin_frame の直後に呼ばれ、VirtualPad の状態を今フレームの Input へ反映
    def self.__update_virtual_pad
      @virtual_pad.update if @virtual_pad && @virtual_pad.enabled
    end

    # メインループブロック終了後に呼ばれ、VirtualPad を自動描画
    def self.__draw_virtual_pad
      @virtual_pad.draw if @virtual_pad && @virtual_pad.enabled && @virtual_pad.visible && @virtual_pad.auto_draw
    end

    def self.__update_action_prev_mask(sym)
      ids = @tracked_gamepad_ids
      id_len = ids.length
      mask = 0
      holds = (@action_hold_frames[sym] ||= {})
      j = 0
      while j < id_len
        pid = ids[j]
        if __raw_action_pressed?(sym, pid)
          mask |= (1 << pid)
          holds[pid] = (holds[pid] || 0) + 1
        else
          holds.delete(pid)
        end
        j += 1
      end
      @action_prev_masks[sym] = mask
    end

    def self.__update_gamepad_hold_frames
      ids = @tracked_gamepad_ids
      id_len = ids.length
      j = 0
      while j < id_len
        pid = ids[j]
        base = pid << 8
        btn = 0
        while btn < GAMEPAD_BUTTON_COUNT
          key = base | btn
          if Native::Input.gamepad_button_pressed?(pid, btn)
            @gamepad_hold_frames[key] = (@gamepad_hold_frames[key] || 0) + 1
          else
            @gamepad_hold_frames.delete(key)
          end
          btn += 1
        end
        j += 1
      end
    end

    # 毎フレーム末尾でアクション状態を更新 (Window.__update_step から自動呼出し)
    def self.__update_step
      @actions.each_key { |sym| __update_action_prev_mask(sym) }
      @vpad_actions_cur.each_key do |sym|
        __update_action_prev_mask(sym) unless @actions.key?(sym)
      end
      @action_prev_masks.each_key do |sym|
        __update_action_prev_mask(sym) unless @actions.key?(sym) || @vpad_actions_cur.key?(sym)
      end
      __update_gamepad_hold_frames
    end

    # デフォルトの組み込みアクション初期化
    def self.__init_default_actions
      # --- UI ナビゲーション用アクション ---
      define_action(:ui_accept, keys: [:enter, :space, :z], gamepad: [:a], mouse: [:left])
      define_action(:ui_cancel, keys: [:escape, :x], gamepad: [:b], mouse: [:right])
      define_action(:ui_up,     keys: [:up, :w], gamepad: [:dpad_up], stick: :up)
      define_action(:ui_down,   keys: [:down, :s], gamepad: [:dpad_down], stick: :down)
      define_action(:ui_left,   keys: [:left, :a], gamepad: [:dpad_left], stick: :left)
      define_action(:ui_right,  keys: [:right, :d], gamepad: [:dpad_right], stick: :right)

      # --- ゲームプレイ・自機移動用アクション (プレフィックスなし) ---
      define_action(:up,        keys: [:up, :w], gamepad: [:dpad_up], stick: :up)
      define_action(:down,      keys: [:down, :s], gamepad: [:dpad_down], stick: :down)
      define_action(:left,      keys: [:left, :a], gamepad: [:dpad_left], stick: :left)
      define_action(:right,     keys: [:right, :d], gamepad: [:dpad_right], stick: :right)
    end

    __init_default_actions
  end
end
