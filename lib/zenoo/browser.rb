# frozen_string_literal: true

module Zenoo
  # ==============================================================================
  # Zenoo::Browser
  # Webブラウザ / スマホ環境との相互運用ブリッジ。
  # Wasm環境ではブラウザのJSエンジンを直接評価し、DOM/環境情報を取得・制御します。
  # 非Wasm環境（CRuby / Win32等）では安全にフォールバック（ダミー動作）します。
  # ==============================================================================
  module Browser
    # ブラウザ上で任意の JavaScript コードを評価・実行します（戻り値は取得しない副作用用）。
    # 非 Wasm 環境では何も行いません。
    #
    # - `code` (`String`): 実行する JavaScript コード文字列
    def self.eval(code)
      Native::Browser.raw_eval(code.to_s)
    end

    # ブラウザ上で JavaScript 式を評価し、数値として結果を取得します。
    # 非 Wasm 環境では `0.0` 等のフォールバック値を返します。
    #
    # - `code` (`String`): 評価する JavaScript 式文字列
    # - 戻り値: `Float`
    def self.eval_num(code)
      Native::Browser.raw_eval_num(code.to_s)
    end

    # ブラウザ上で JavaScript 式を評価し、文字列として結果を取得します。
    # 非 Wasm 環境では空文字列を返します。
    #
    # - `code` (`String`): 評価する JavaScript 式文字列
    # - 戻り値: `String`
    def self.eval_str(code)
      Native::Browser.raw_eval_str(code.to_s)
    end

    # タブ/ページが表示されているか (document.visibilityState === 'visible')
    #
    # - 戻り値: `Boolean` 表示中なら `true`、バックグラウンドタブ等なら `false`
    def self.visible?
      Native::Browser.visible?
    end

    # セーフエリアインセット [left, top, right, bottom] (仮想解像度px)
    # スマホのノッチやホームバー等を避けるための余白幅を論理ピクセル単位で返します。
    #
    # - 戻り値: `Array<Float>` `[left, top, right, bottom]`
    def self.safe_area
      [
        Native::Browser.raw_safe_area_left.to_f,
        Native::Browser.raw_safe_area_top.to_f,
        Native::Browser.raw_safe_area_right.to_f,
        Native::Browser.raw_safe_area_bottom.to_f
      ]
    end

    # 安全表示領域の矩形 [x, y, w, h] (仮想解像度px)
    # セーフエリアインセットを除いた、UI を安全に配置できる領域の矩形を返します。
    #
    # - 戻り値: `Array<Float>` `[x, y, width, height]`
    def self.safe_area_rect
      l, t, r, b = safe_area
      win_w = Window.width.to_f
      win_h = Window.height.to_f
      [l, t, win_w - l - r, win_h - t - b]
    end

    # Emscripten の `/save`（IDBFS）内容をブラウザの IndexedDB へ永続化同期します。
    # セーブファイル書き込み後などに呼び出してください（非 Wasm 環境では何も行いません）。
    #
    # - 戻り値: `nil`
    def self.sync_fs
      Native::Browser.sync_fs
    end

    # ブラウザの `localStorage` から指定キーの文字列を取得します。
    # キーが存在しない場合、または非 Wasm 環境では `nil` を返します。
    #
    # - `key` (`String`): 取得するキー名
    # - 戻り値: `String | nil`
    def self.storage_get(key)
      k = key.to_s
      return nil unless Native::Browser.storage_has?(k)
      Native::Browser.storage_get(k)
    end

    # ブラウザの `localStorage` へキーと文字列値を保存します。
    # 非 Wasm 環境や容量超過・無効化環境では `false` を返します。
    #
    # - `key` (`String`): 保存するキー名
    # - `value` (`String`): 保存する文字列値
    # - 戻り値: `Boolean`
    def self.storage_set(key, value)
      Native::Browser.storage_set(key.to_s, value.to_s)
    end

    # ブラウザの `localStorage` から指定キーを削除します。
    # 非 Wasm 環境では何も行いません。
    #
    # - `key` (`String`): 削除するキー名
    # - 戻り値: `nil`
    def self.storage_remove(key)
      Native::Browser.storage_remove(key.to_s)
    end

    # ブラウザの `localStorage` の内容をすべて削除します。
    # 非 Wasm 環境では何も行いません。
    #
    # - 戻り値: `nil`
    def self.storage_clear
      Native::Browser.storage_clear
    end

    # バイト列／文字列データをブラウザ上でファイルダウンロードとして保存させます。
    # 非 Wasm 環境では `false` を返します。
    #
    # - `data` (`String`): ダウンロードさせるバイト列または文字列
    # - `filename:` (`String`): ブラウザへ提示する保存ファイル名
    # - `mime:` (`String`, `nil`): MIME タイプ（省略時は `filename:` の拡張子から自動推定）
    # - 戻り値: `Boolean`
    def self.download(data, filename:, mime: nil)
      Native::Browser.download_bytes(data.to_s, filename.to_s, mime)
    end

    # 仮想ファイルシステム上のファイルをブラウザ上でダウンロード保存させます。
    # 非 Wasm 環境やファイル未存在時は `false` を返します。
    #
    # - `filepath` (`String`): 読み込むファイルパス
    # - `filename:` (`String`, `nil`): ダウンロード時のファイル名（省略時は `filepath` のファイル名部分）
    # - `mime:` (`String`, `nil`): MIME タイプ（省略時は拡張子から自動推定）
    # - 戻り値: `Boolean`
    def self.download_file(filepath, filename: nil, mime: nil)
      Native::Browser.download_file(filepath.to_s, filename, mime)
    end
  end
end
