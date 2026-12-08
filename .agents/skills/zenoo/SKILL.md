---
name: zenoo
description: >-
  Zenoo 2Dゲームエンジン利用者向けの自己完結型コード生成・デバッグスキル（Pure Ruby + Spinel AOT + OpenGL 3.3 / WebGL 2.0）。
  確定仕様、公開 API リファレンス（references/）、Spinel AOT 互換規約を同梱し、推測による誤実装を防いで正確な Zenoo Ruby コードを生成・修正する。
---

# Zenoo ゲーム開発支援スキル

Zenoo は DXRuby 風の直感的な API を持つ **Pure Ruby 2D マイクロエンジン**（CRuby + C拡張 / Spinel AOT + WebAssembly 対応）です。  
本スキルは **Zenoo を使ってゲーム・アプリを開発する利用者向け** に、確定仕様と公開 API リファレンスを自己完結で提供します。

---

## 🎯 1. 参照の基本方針

1. **推測で引数やメソッド名を書かない**:
   - 「DXRuby / Raylib / Gosu ではこうだったはず」という推測でコードを書かないでください。
   - 本書の「確定仕様・統一ルール」と `references/INDEX.md` / `references/<module>.md` を **一次情報** として参照し、正確なメソッド名・引数名・デフォルト値・`require` 要否を確認してください。
2. **リファレンスの鮮度維持**:
   - API リファレンスは `ruby .agents/skills/zenoo/scripts/generate_references.rb` によりソースから自動生成されています。
3. **バグ調査・詳細挙動確認時のフォールバック**:
   - Zenoo はソースコード（`lib/zenoo/*.rb`）をそのまま同梱・利用する前提のため、**例外が発生した・期待通りに動かない（エンジン側のバグが疑われる）・詳細な内部挙動を知りたい場合** は、リファレンス各行の `定義` 列（`lib/zenoo/*.rb:Lxx`）を手がかりに直接ライブラリ実装を確認してください。

---

## 📐 2. 確定仕様・統一ルール（早見表）

Zenoo 全体で一貫して適用されている仕様です。どのモジュールを使う場合も以下を前提にしてください。

### 2.1 モジュール読み込み（コア vs 拡張）
- **`require 'zenoo'`**（リポジトリ内実行なら `require_relative '../lib/zenoo'`）で自動ロード・トップレベル定数定義されるのは **コア機能のみ** です：
  - `Window`, `Sprite`, `Image`, `Input`, `Collision`, `Tilemap`, `Camera`, `Canvas`, `Mesh`, `InstanceBuffer`, `Shader`, `Color`, `Font`, `Audio`, `Sound`, `SoundEffect`, `Easing`, `Tween`, `Tweenable`, `Browser`
- **拡張モジュール 9 種** は利用時に明示的に `require` してください：
  - `require 'zenoo/ui'` (`UI`, `UI::Stage`, `UI::Window`, `UI::Builder` 等)
  - `require 'zenoo/scene'` (`Scene`, `GameScene`)
  - `require 'zenoo/physics'` (`Physics`, `PhysicsSprite`)
  - `require 'zenoo/particle'` (`ParticleEmitter`, `ParticleSystem`)
  - `require 'zenoo/bone'` (`Bone`)
  - `require 'zenoo/skinned_mesh'` (`SkinnedMesh`)
  - `require 'zenoo/virtual_pad'` (`VirtualPad`)
  - `require 'zenoo/profiler'` (`Profiler`)
  - `require 'zenoo/fm'` (`FM`, `FM::MML`, `FM::Patch`, `FM::Presets`, `FM::Chip`)

### 2.2 更新モデルと時間単位
- **原則手動更新**:
  - `Sprite`, `Tween`, `Camera`, `ParticleEmitter`, `PhysicsSprite` などのゲームオブジェクトは、ユーザー側で明示的に `update` / `draw` を呼びます（`Audio`, `Input`, `VirtualPad`, `UI.begin_frame`/`end_frame` 等の OS/入力同期のみ `Window.loop` 内で自動処理）。
  - 一括管理・自動更新/描画を使いたい場合は `GameScene`（`require 'zenoo/scene'`）を利用します。
- **時間単位**:
  - **音（`Audio` / `Sound` / `SoundEffect` / `FM`）のみ実時間（秒）**。
  - それ以外のゲーム進行・演出系（`Tween`, `Camera#shake`, `Scene` の `fade:`, `ParticleEmitter`, `Input.vibrate` 等）は **すべてフレーム数**（60fps 固定ステップ基準）です。

### 2.3 座標・基準点・角度・色
- **基準点（`anchor` / `pivot` / `at`）**:
  - `Sprite`、単発描画 `Window.draw`、`Collision::Circle` / `Polygon` / `Shape` の既定 `anchor` は **`:center`**。
  - `UI::Widget`、`Window.draw_rect`、`Collision::Rect` / `Point` の既定 `anchor` は **`:top_left`**。
  - `pivot`（回転・拡大縮小の支点）の既定は **`:center`**。
  - コライダーを親スプライトのどの点に置くかは `anchor:` ではなく **`at:`**（`:center`, `:bottom_center`, `:pivot` 等）で指定します。
- **角度単位**:
  - すべての公開 Ruby API は **度数法（`deg`・時計回り）** です（ラジアンは使いません）。
- **色・不透明度**:
  - すべての公開 Ruby API は **`0..255`**（RGB / RGBA 配列、`Color`、色名シンボル `:white` 等、`"#RRGGBB"` / `"#RRGGBBAA"` 文字列）に統一されています。`0.0..1.0` の自動判別やパック済み整数カラー（`0xRRGGBBAA`）はありません（音量のみ `0.0..1.0`）。

### 2.4 カメラ・描画パス・階層スプライト・エラー方針
- **`camera:` 引数は `Boolean` のみ**:
  - 描画メソッド・描画オブジェクトの `camera:` には `true` / `false` のみを渡します。
  - 使用カメラの取得・設定・一時切替は `Window.camera` / `Window.camera=` / `Window.camera(cam) { ... }` / `Window.without_camera { ... }` を使います。
- **描画パス分離（`Window.flush`）**:
  - シーンや HUD とワールド Y ソート（`Tilemap` 等）を明確に分離したい場合は `Window.flush` で論理 Z バリアを挿入します。
- **階層 `Sprite` の自動伝搬**:
  - 親スプライトの `update` / `draw` を呼ぶと子スプライトも自動更新・再帰描画されます（`alpha`/`color` 乗算、`z` 加算、`camera` 論理積、`blend` 継承、`shader`/`uniforms` フォールバック）。配列管理には **ルート親のみ** を入れてください。
  - 部位ごとの衝突判定は `parent.hit_parts(other)` で衝突部位の配列を取得します。
- **未知シンボル・未対応プロパティは `ArgumentError`**:
  - 不正な色名、ブレンドモード、カーソル形状、スケールモード、Tween プロパティ、イージング名などはサイレント無視せず `ArgumentError` を送出します。

---

## 🗺️ 3. 機能別 API リファレンスマップ

詳細なメソッド・引数シグネチャは `references/` 配下の各ファイルを参照してください（全体目次: [references/INDEX.md](references/INDEX.md)）。

| 機能カテゴリ | 必要な `require` | 主なクラス / モジュール | リファレンス |
|---|---|---|---|
| **メインループ・図形・テキスト・クリップ** | `zenoo` (コア) | `Window`, `Window::CharContext` | [references/window.md](references/window.md) |
| **スプライト・アニメ・階層制御** | `zenoo` (コア) | `Sprite` (`add_child`, `add_animation`, `play`, `hit_parts`) | [references/sprite.md](references/sprite.md) |
| **入力・アクション・IME・タッチ** | `zenoo` (コア) | `Input`, `Touch` (`define_action`, `vector`, `key_pressed?`) | [references/input.md](references/input.md) |
| **衝突判定・MTV (壁ずり)** | `zenoo` (コア) | `Collision`, `Collision::Shape` (`Circle`, `Rect`, `Point`, `Polygon`, `Hit`) | [references/collision.md](references/collision.md) |
| **剛体物理・拘束 (SAT)** | `zenoo/physics` | `Physics`, `PhysicsSprite`, `Physics::Response` | [references/physics.md](references/physics.md) |
| **カメラ・座標変換・シェイク** | `zenoo` (コア) | `Camera` (`target=`, `zoom`, `shake`, `screen_to_world`) | [references/camera.md](references/camera.md) |
| **画像・切り出し・オフスクリーン描画** | `zenoo` (コア) | `Image` (`load`, `load_tiles`, `slice_tiles`, `render_to`, `get_pixel`) | [references/image.md](references/image.md) |
| **サウンド・BGM/SE・波形合成** | `zenoo` (コア) | `Audio`, `Sound`, `SoundEffect` | [references/sound.md](references/sound.md) |
| **FM 音源 (YM2151) / MML** | `zenoo/fm` | `FM`, `FM::MML`, `FM::Patch`, `FM::Presets`, `FM::Chip` | [references/fm.md](references/fm.md) |
| **Tween・イージング** | `zenoo` (コア) | `Tween`, `Tweenable`, `Easing` | [references/tween.md](references/tween.md) |
| **タイルマップ・Yソート・段差** | `zenoo` (コア) | `Tilemap`, `Tilemap::Layer`, `Tilemap::Animation` | [references/tilemap.md](references/tilemap.md) |
| **GPU パーティクル** | `zenoo/particle` | `ParticleEmitter`, `ParticleSystem` | [references/particle.md](references/particle.md) |
| **ベクターグラフィックス** | `zenoo` (コア) | `Canvas`, `Canvas::LinearGradient`, `Canvas::RadialGradient` | [references/canvas.md](references/canvas.md) |
| **メッシュ・インスタンス・ボーン・スキニング** | コア + `zenoo/bone`, `zenoo/skinned_mesh` | `Mesh`, `InstanceBuffer`, `Bone`, `SkinnedMesh` | [references/mesh.md](references/mesh.md) |
| **フォント (TTF / SDF)** | `zenoo` (コア) | `Font` (`default`, `mplus`, `sinclair`, `text_width`) | [references/font.md](references/font.md) |
| **カラー** | `zenoo` (コア) | `Color` (`rgb`, `rgba`, `hsv`, `hex`, `lerp`) | [references/color.md](references/color.md) |
| **シーン管理・ゲームフレームワーク** | `zenoo/scene` | `Scene`, `GameScene` (`change`, `push`, `pop`) | [references/scene.md](references/scene.md) |
| **カスタムシェーダー** | `zenoo` (コア) | `Shader` (`set_int`, `set_float`, `set_vec2..4`, `set_mat4`, `set_texture`) | [references/shader.md](references/shader.md) |
| **バーチャルパッド (スマホ/Web)** | `zenoo/virtual_pad` | `VirtualPad` (`gamepad`, `split_gesture`, `one_hand`, `twin_stick`) | [references/virtual_pad.md](references/virtual_pad.md) |
| **保持モード UI (Spriteベース)** | `zenoo/ui` | `UI`, `UI::Stage`, `UI::Window`, `UI::Builder`, `UI::Theme`, 各種 Widget | [references/ui.md](references/ui.md) |
| **プロファイラ・ブラウザ連携** | コア(`Browser`) + `zenoo/profiler` | `Browser` (`storage_*`, `sync_fs`, `download`), `Profiler` | [references/profiler.md](references/profiler.md) |

---

## ⚡ 4. Spinel AOT / WebAssembly 互換コーディング規約

Zenoo スクリプトを Spinel AOT でネイティブバイナリや WebAssembly へコンパイルする場合、CRuby 的な過度に動的な記述はエラーやコンパイル時間爆発の原因になります。ユーザーコード側でも以下を守ってください。

1. **`ensure` の使用禁止**:
   - `ensure` 節は C コード変換時の制御フローが複雑化し Clang のコンパイル時間が極端に遅くなるため使わないでください。クリーンアップは明示的なメソッド呼び出しで行います。
2. **`attr_accessor` / `attr_reader` / `attr_writer` の使用禁止**:
   - Spinel の型推論ミスを避けるため、`attr_*` 系ではなく明示的な 1 行 `def`（`def foo; @foo; end` / `def foo=(v); @foo = v; end`）で定義してください。
3. **初期化は `Window.loop` の前（外側）で行う**:
   - 画像ロードやオブジェクト生成はループの外で行い、毎フレーム `@initialized ||= ...` のような遅延初期化ガードを書かないでください。
4. **配列走査は `for` / `while` または `each(&:method)` / `Array#each`**:
   - 不要な Proc や中間配列（`select` / `map` の毎フレーム連発）による GC 圧迫を避けてください。
5. **`yield` を含むメソッドを肥大化させない・二重ネストしない**:
   - `yield` は呼び出し元へインライン展開されます。重い前処理・後処理は別メソッドに分け、`&block` / `yield` を持つメソッド内で別の `&block` / `yield` 付きメソッドをブロック無しで呼ばないでください（ブロック誤捕捉による2重実行防止）。
6. **不要な防御的チェックを書かない**:
   - `defined?(Window)` や `respond_to?` のような過剰な防御分岐は静的最適化を妨げるため書かないでください。

---

## ⚠️ 5. よくある誤用・ハマりどころ & 実行確認

### 陥りやすい誤用パターン
- ❌ **色やアルファ（`alpha:` 等）を `0.0..1.0` で渡す**:
  - すべて **`0..255`** です。`alpha: 1.0` はほぼ完全透明（`1/255`）になるため、完全不透明は `255` を指定してください。
- ❌ **コライダー配置に `anchor:` を使う**:
  - `anchor:` はスプライト自身の基準点。親スプライト上のどの点にコライダー中心を置くかは **`at:`** を使います。
- ❌ **階層スプライトの子パーツまで配列に入れて `Sprite.draw` / `update` を呼ぶ**:
  - 親を呼ぶだけで子も再帰処理されるため、管理配列にはルート親のみを入れます。
- ❌ **斜め移動で `Input.x` / `Input.y` をそのまま足して √2 倍速になる**:
  - 斜め入力を自動正規化したい場合は **`dx, dy = Input.vector`** を使います。
- ❌ **`Input.key_down?` / `mouse_down?` や `Image#[]` / `Mesh#[]` を使う**:
  - 押し続け判定は **`Input.key_pressed?` / `mouse_pressed?` / `gamepad_button_pressed?` / `action_pressed?`** に統一されています。ピクセル・頂点アクセスは **`Image#get_pixel` / `set_pixel`**、**`Mesh#get_point` / `set_point`** を使います。
- ❌ **`camera:` に `Camera` インスタンスを直接渡す**:
  - `camera:` は `true` / `false` のみ。カメラの切替は `Window.camera = cam` または `Window.camera(cam) { ... }` を使います。
- ❌ **`win.add UI::Button.new(...)` を毎回手動インスタンス化して並べる**:
  - `UI::Builder` のビルダー DSL（`win.vbox do |box| box.button("OK") { ... } end` 等）を使うと簡潔にツリーを構築できます。
- ❌ **UI クリック時に背後のゲーム側クリックも反応してしまう**:
  - ゲーム側入力を処理する前に `UI.mouse_captured?` を確認してください。
- ❌ **`ruby -c` の構文チェックだけで完了とみなす**:
  - `ruby -c` では未定義キーワード引数（`ArgumentError`）や `NoMethodError` を検出できません。

### 実行確認・切り分け手順
- **CRuby での実コード通過確認**:
  ```bash
  # Windows (PowerShell)
  $env:ZENOO_TEST_FRAMES="3"; ruby your_game.rb
  # Linux / WSL
  ZENOO_TEST_FRAMES=3 ruby your_game.rb
  ```
- **Wasm / Spinel 特有の不具合切り分け**:
  - ブラウザ（Wasm）で停止・クラッシュした場合は、まず WSL 上のネイティブ Spinel ビルドで再現確認し、標準エラー出力の例外トレースを確認してください。
  - Spinel 生成 C コードで原因箇所を追う場合は、`~/spinel/bin/spinel -c --no-inline-hot -Ilib <target.rb> -o build/app.c` で C 出力し、`sp_raise_nomethod` 等を検索してください。
