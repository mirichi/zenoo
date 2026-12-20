# Zenoo (ぜぬー) - 2D Micro Engine for Ruby

**Zenoo** は、**Pure Ruby** の親しみやすい記述力と、**Spinel AOT コンパイラ** による C / WebAssembly への直接トランスパイル、そして **OpenGL 3.3 / WebGL 2.0** によるハードウェアアクセラレーションを融合させた、軽量・ハイパフォーマンスな次世代 2D ゲーム＆グラフィックスエンジンです。

DXRuby に着想を得た直感的な API を備え、デスクトップ（CRuby / ネイティブバイナリ）でも Web ブラウザ（WebAssembly）でも、同一の Ruby コードが 60fps で軽快に動作します。

※開発中なのでAPIや機能は予告/遠慮なく変わります。

---

## 🌟 主な特徴

1. **Pure Ruby 記述 $\to$ Spinel AOT による Wasm / ネイティブ超高速実行**
   - ゲームロジック、UI、衝突判定、シェーダー管理のすべてを Pure Ruby で記述。
   - Spinel AOT コンパイラにより C / WebAssembly へ直接トランスパイルされ、デスクトップ（ネイティブ）でもブラウザでも 60fps で軽快に動作します。

2. **GPU SDF & インスタンシングによる美麗・軽量グラフィックス**
   - MSAA 不要でジャギーが出ない SDF プリミティブ（角丸矩形・線・影）と、日本語対応のリアルタイム動的 SDF フォントエンジン。
   - 極小 C カーネルと OpenGL 3.3 / WebGL 2.0 による GPU Instancing で、大量のスプライトや弾幕を 1 ドローコールで一括描画。

3. **極小コア ＋ 多様な拡張 (`lib/zenoo/ext/*`)**
   - コア（`require 'zenoo'`）は DXRuby 風の軽快な単体 `Sprite`・変形同期コライダー・GJK 交差判定・`Window` / `Image` / `Mesh` / `Input` / `Audio` に絞り込み、必要な機能だけを `require 'zenoo/ext/<name>'` で読み込める構成。
   - MTV 押し出し（`ext/penetration`）、剛体物理（`ext/physics`）、2D 空間ハッシュ（`ext/spatial_hash`）、多関節 `Bone`/IK（`ext/bone`）、スキニング（`ext/skinned_mesh`）、コマアニメ（`ext/animator`）、Tween（`ext/tween`）、多層 Tilemap（`ext/tilemap`）、保持モード UI（`ext/ui`）、Canvas 2D（`ext/canvas`）、軌跡リボン（`ext/ribbon`）、GPU パーティクル（`ext/particle`）、YM2151 FM/PSG/PCM/MML 統合シンセ（`ext/synth`）などを標準同梱。

---

## 🎮 WebAssembly ショーケース (デモ一覧)

Spinel AOT コンパイラにより WebAssembly 出力に対応しており、ブラウザ上で動作するインタラクティブデモを GitHub Pages にて公開しています。
👉 **[Zenoo WebAssembly Showcase (GitHub Pages)](https://mirichi.github.io/zenoo/)**

`./tools/build_pages.sh` を実行すると、隣接ディレクトリ `../zenoo-pages/examples/` に WebAssembly 向けにビルドされた **全 25 種類のデモ・ツール** とポータルハブ（`index.html`）が生成されます（また `./tools/build_samples.sh` により `samples/` 配下の基礎サンプル群が `../zenoo-pages/samples/` に出力されます）。

| デモ名 | 出力パス (`../zenoo-pages/examples/`) | 内容 |
|---|---|---|
| **Zenoo Portal** | `index.html` | 全デモを一覧・起動できるポータルハブ |
| **Survival Shooting** | `game/` | 群がる敵を倒しオーブで強化する 2D サバイバルアクション |
| **Retained Mode GUI & Windows** | `gui/` | Pure Ruby Sprite ベースの保持モード UI・リサイズ可能ウィンドウ・各種ウィジェット |
| **SDF Font & Sinclair** | `font/` | ハイブリッドSDF/ビットマップ動的アトラス、高品質日本語・袋文字・8x8 レトロ文字 |
| **Vector Graphics** | `vector/` | Canvas 2D 互換 API、ベジエ曲線、多角形分割、グラデーション |
| **Sprite & Blend Modes** | `image/` | GPU Instanced な回転・拡縮・反転・ピボット・加算/乗算ブレンド合成 |
| **Texture Atlas & sub_image** | `atlas/` | FBO への動的ベイク、sub_image ゼロアロケーション切り出し、1ドローコール描画 |
| **Hardware Clipping** | `clip/` | glScissor ハードウェアクリッピング、画面全体マスクとローカルビューポート |
| **Audio & Sound Synthesis** | `sound/` | miniaudio & Ogg Vorbis、DXRuby風動的波形合成 (SoundEffect) |
| **2D Collision Playground** | `collision/` | GJK 2D 凸図形衝突判定、円・カプセル・OBB・凸多角形リアルタイム交差 |
| **Tween & Easing Animation** | `tween/` | 10種以上のイージング関数、メソッドチェーン (.to/.delay/.call/.yoyo)、時間軸イベント発火 |
| **Sprite Coords Visualizer** | `coords/` | スプライト配置基準(Anchor)・支点(Pivot)・コライダーOffset相互作用可視化 |
| **Billiards & 3D Rolling Shader** | `billiards/` | めり込み解消 (MTV) 2D 剛体物理＆フラグメントシェーダーによる 3D クオータニオン転がり球体レンダリング |
| **Zero-Gravity Physics** | `zero_gravity/` | 即時モード 2D 剛体物理 (PhysicsSprite / SAT / MTV) による無重力反発・投擲・摩擦スピン |
| **GPU Particle Storm** | `particles/` | GPU Instancing による 10万〜20万パーティクル・リアルタイム引力＆衝撃波ストーム |
| **GPU Danmaku Storm** | `danmaku/` | GPU Instancing による 75,000発 弾幕 &amp; 円環セクター（Annular Sector）階層衝突判定 |
| **Articulated Sprite & Bone Hierarchy** | `articulated/` | `Bone` 階層・多関節キャラクター＆`Sprite`/コライダー同期・MTV 押し出し |
| **2D SkinnedMesh & Bone** | `skinned_mesh/` | GPU 頂点スキニング、ボーン連動、ウェイトマップによるリアルタイムメッシュ変形 |
| **Canvas to Mesh & Vector Sprites** | `canvas_mesh/` | Canvas ベクターパスの VBO メッシュ化＆120個のベクター弾幕 1 ドローコール一括描画 |
| **2D Mesh Deformation** | `mesh_deform/` | 2ストリーム VBO パイプライン、旗の波打ち・`Ribbon` 軌跡剣閃・4隅バイリニア自由変形 |
| **Scene & Transition** | `scene/` | スタック型シーン管理（描画キュー保持によるフリーズ・ポーズ・トランジション演出） |
| **Diagonal Sprite & Tilemap** | `sprite_animation/` | 斜め4方向スプライト反転アニメ &amp; 行単位 Mesh による多層 Yソート Tilemap |
| **Procedural Runner & Sword IK** | `procedural_runner/` | 2D ボーン・楕円接地 IK によるプロシージャル歩行＆腕 IK 剣撃デモ |
| **NEON ABYSS: Luminous Leviathan & 2D GI** | `neon_abyss/` | 2D グローバルイルミネーション・発光リヴァイアサン（`Bone` / `Ribbon` / `Particle` 複合演出） |
| **Retro Sound Generator** | `sound_generator/` | 8-bit / アーケード風 動的波形シンセサイザ &amp; リアルタイム波形スコープツール |
| **GPU Particle Editor** | `particle_editor/` | マルチレイヤー GPU パーティクル・インタラクティブ設計エディタツール |

---

## 🚀 クイックスタート (サンプルコード)

### 1. 最小ゲームループと SDF プリミティブ描画

```ruby
require 'zenoo'

# 1280x720 仮想解像度でメインループ開始
frame = 0
Window.loop(1280, 720, "Zenoo Quickstart") do
  frame += 1
  t = frame / 60.0

  # 画面クリア (デフォルトは黒クリア)
  Window.clear([15, 23, 42, 255])

  # SDF 角丸カード (枠線・外光彩ドロップシャドウ付き、MSAA不要)
  Window.draw_rect(100, 100, 320, 180, radius: 16, color: [30, 41, 59, 255], border_width: 2, border_color: :cyan, shadow_blur: 20)

  # SDF 丸端ネオンライン
  Window.draw_line(120, 220, 380, 220, width: 4.0, cap: :round, color: [255, 200, 50, 255], shadow_blur: 8)

  # SDF 日本語テキスト描画 (動的アトラス生成)
  Window.draw_text(130, 130, "こんにちは、Zenoo！", size: 24, color: :white)
  Window.draw_text(130, 170, "Time: #{t.round(2)}s", font: Font.sinclair, size: 16, color: :green)
end
```

### 2. アクションマップ入力 & スプライト

キーボード、マウス、ゲームパッド（Xbox / PS）を透過的に統合します。

```ruby
# アクションマップの登録
Input.define_action(:attack, keys: [:j, :z], mouse: :left, gamepad: [:x, :a])
Input.define_action(:dash,   keys: [:space, :left_shift], gamepad: [:b, :rb])

# 毎フレームの移動ベクトル取得 (WASD・矢印・パッドスティック統合、斜め移動正規化済み)
dx, dy = Input.vector

# アクション判定
if Input.action_pressed?(:attack)
  # 攻撃処理
end
```

### 3. 2D 幾何コライダー & MTV めり込み解消 (壁ずり)

```ruby
require 'zenoo/ext/penetration'

# 幾何コライダーの作成 (円、OBB、カプセル、多角形に対応)
player_box = Collision.rect(player_x, player_y, 40, 40)
wall_box   = Collision.rect(200, 200, 80, 80)

# GJK アルゴリズムによる交差判定 (コア)
if Collision.check(player_box, wall_box)
  # 衝突検知
end

# めり込み量・押し出しベクトル (MTV) を取得してスムーズに壁ずり (ext/penetration)
if (hit = Collision.penetration(player_box, wall_box))
  player_x += hit.push_x
  player_y += hit.push_y
end
```

### 4. サウンド再生 & 動的効果音生成 (DXRuby スタイル)

```ruby
require 'zenoo/ext/sound_effect'

# 音声ファイルの再生 (WAV, MP3, Ogg Vorbis 対応・コア)
bgm = Sound.load("assets/sounds/sample.ogg")
bgm.looping = true
bgm.play

# 動的波形生成 (DXRuby 風 SoundEffect / ext/sound_effect)
jump_sound = SoundEffect.sweep(250, 700, 0.2, type: :square) # ピープ音
boom_sound = SoundEffect.noise(0.4, volume: 0.8)             # 爆発ノイズ

jump_sound.play
```

---

## 🛠️ ビルドと実行

### ユーザー向け CLI (`bin/zenoo` / `bin/zenoo.bat`)

プロジェクト作成・実行・ビルド・配信を 1 つの CLI から行えます（Windows では `bin\zenoo.bat` を使用し、`build` は自動的に WSL 上で実行されます）。

```bash
# CRuby C 拡張のセットアップ (初回のみ)
bin/zenoo setup

# 最小ゲームプロジェクトの雛形を作成
bin/zenoo new my_game

# CRuby で実行 (C 拡張が古い場合のみ自動ビルド)
bin/zenoo run my_game/main.rb

# Spinel ネイティブバイナリ AOT ビルド (出力: build/<name>)
bin/zenoo build my_game/main.rb

# 単体 Wasm ビルド (出力: build/wasm/index.html)
bin/zenoo build --web --mode dev my_game/main.rb
```

### ローカル開発サーバーの起動

```bash
# ../zenoo-pages (examples/ & samples/) をポート 8088 で配信
bin/zenoo serve

# サブディレクトリ指定 (examples / samples は 8088、build/wasm は 8089、任意ディレクトリ指定も可)
bin/zenoo serve examples
bin/zenoo serve samples
bin/zenoo serve wasm

# ブラウザでアクセス:
# PC: http://localhost:8088/examples/ (または /samples/)
# スマホ (同LAN内): http://<PCのローカルIP>:8088/examples/
```

### 全デモ・サンプルの一括 Wasm ビルド (GitHub Pages 配信用)

WSL2 または Linux 環境で以下を実行します：

```bash
# ショーケース全 25 デモ＆ツールを ../zenoo-pages/examples/ に出力
./tools/build_pages.sh

# 基礎サンプル集 (samples/*.rb) を ../zenoo-pages/samples/ に出力
./tools/build_samples.sh
```
特定ターゲットのみビルドする場合は `./tools/build_pages.sh game` のように引数を指定できます（出力先ルートは環境変数 `PAGES_ROOT` で変更可能、デフォルト `../zenoo-pages`）。

#### Wasm ビルドモードの指定 (速度優先 / 開発イテレーション)

環境変数 `BUILD_MODE` または `--mode` を指定することで、ビルド速度（開発イテレーション）と実行速度を切り替えることができます：

| モード | 指定例 | 最適化 | 特徴・用途 |
|---|---|---|---|
| **`dev`** / `fast` | `BUILD_MODE=dev ./tools/build_pages.sh game` | `-O1` | **ビルド速度最優先**。試行錯誤・デバッグ用（`tools/build_samples.sh` のデフォルト） |
| **`release`** | `BUILD_MODE=release ./tools/build_pages.sh game` | `-O2` | **標準リリース最適化**。速度と安定性のバランス重視（`tools/build_pages.sh` / `bin/zenoo build --web` のデフォルト） |
| **`max`** / `o3` | `BUILD_MODE=max ./tools/build_pages.sh game` | `-O3` | **最高実行速度** |

> **Note (Spinel Emscripten ランタイムの準備)**:
> Spinel の `--target=wasm32-emscripten` を使用するため、事前に Spinel ディレクトリで `make emscripten-rt` を実行しておく必要があります（`lib/sp_slab.c` / `lib/sp_fiber.c` のパッチは上流統合により不要になりました。なお `ObjectSpace.define_finalizer` 用の 32bit Wasm 注意点は [patches/README.md](./patches/README.md) を参照してください）。

### 任意の Ruby スクリプトを単体 Wasm ビルド

```bash
# 開発モード (ビルド最速)
bin/zenoo build --web --mode dev examples/game_zenoo.rb

# リリースモード (デフォルト -O2)
bin/zenoo build --web examples/game_zenoo.rb

# 実行確認 (ポート 8089 で build/wasm を配信)
bin/zenoo serve wasm
```

### CRuby ネイティブ C 拡張のビルド (デスクトップ版)

通常の CRuby（MRI）環境で実行するための C 拡張（`zenoo.so`）をビルドします。

- **Windows (MSYS2 / ucrt64)**:
  ```cmd
  bin\zenoo.bat setup
  bin\zenoo.bat run examples\game_zenoo.rb
  ```

- **Linux / macOS / 共通 CLI**:
  ```bash
  bin/zenoo setup
  bin/zenoo run examples/game_zenoo.rb
  ```

### Spinel ネイティブバイナリ AOT ビルド (Linux / WSL2)

Spinel を用いてスタンドアロンの ELF ネイティブバイナリを生成します（Windows から実行した場合は自動で WSL に委譲されます）：

```bash
# 単一スクリプトのコンパイル
bin/zenoo build examples/game_zenoo.rb
./build/game_zenoo
```

---

## 📂 プロジェクト構成

```
zenoo/
├── bin/                       # ユーザー向け CLI (zenoo / zenoo.bat)
├── examples/                  # 各種ショーケースデモ & Web シェルテンプレート (examples/web/)
├── samples/                   # API ごとの基礎サンプル集
├── tools/                     # エンジン付属ツール & ビルド・配信・生成スクリプト
│   ├── build_common.sh        # 共通ビルド定義 (C ソース一覧・キャッシュ・Emscripten フラグ)
│   ├── build_app.sh           # 単体アプリビルド (native / web)
│   ├── build_pages.sh         # GitHub Pages 全デモ一括ビルド (出力先: ../zenoo-pages/examples/)
│   ├── build_samples.sh       # サンプル集一括 Wasm ビルド (出力先: ../zenoo-pages/samples/)
│   ├── server.rb              # 統合開発サーバー (../zenoo-pages / build/wasm / 任意ディレクトリ配信)
│   ├── particle_editor.rb     # GPU パーティクルエディタ
│   ├── sound_generator.rb     # レトロ効果音ジェネレータ
│   ├── generate_shells.rb     # デモ用 Wasm シェル HTML 生成
│   └── generate_sample_pages.rb # サンプル一覧・Wasm シェル HTML 生成
├── include/                   # C 言語ヘッダー & サードパーティライブラリ
│   ├── zenoo.h                # マイクロカーネル C API
│   ├── zenoo_audio_host.h     # オーディオホスト拡張ブリッジ定義 (zenoo_synth 用)
│   ├── miniaudio.h            # miniaudio オーディオエンジン
│   ├── stb_image.h            # stb_image 画像デコーダー
│   ├── stb_image_write.h      # stb_image_write 画像エンコーダー
│   ├── stb_truetype.h         # stb_truetype フォントパーサー
│   ├── stb_vorbis.c           # stb_vorbis Ogg Vorbis デコーダー
│   └── glad/ GLFW/ KHR/       # OpenGL / GLFW ヘッダー
├── src/                       # C 言語マイクロカーネル実装 (OpenGL 3.3 / WebGL 2.0)
│   ├── glad.c                 # OpenGL 3.3 ローダー
│   ├── zenoo_core.c           # コア共通ヘルパ
│   ├── zenoo_window.c         # ウィンドウ・ライフサイクル・フレーム制御
│   ├── zenoo_input.c          # 入力 (キー・マウス・ゲームパッド・マルチタッチ)
│   ├── zenoo_vibration.c      # 振動 (XInput / Linux FF / Web Gamepad)
│   ├── zenoo_image.c          # テクスチャ・画像・FBO
│   ├── zenoo_gfx.c            # 描画状態・GLSL・動的頂点バッファ
│   ├── zenoo_font.c           # SDF アトラス・stb_truetype 統合
│   ├── zenoo_audio.c          # miniaudio オーディオブリッジ
│   ├── zenoo_batch.c          # コマンドキュー・論理パス Z ソート・バッチ描画
│   └── zenoo_ffi_shim.c       # Spinel AOT FFI シム層
├── lib/                       # Pure Ruby クラスライブラリ
│   ├── zenoo.rb               # コアエントリポイント (13 定数をトップレベル公開)
│   └── zenoo/
│       ├── window.rb          # メインループ & 描画 DSL
│       ├── sprite.rb          # 単体スプライト & 変形同期コライダー
│       ├── collision.rb       # 基本 4 形状 & GJK 交差判定 / SAP
│       ├── input.rb           # アクションマップ・入力統合
│       ├── browser.rb         # Web ブラウザ連携ユーティリティ
│       ├── camera.rb          # 2D カメラ & ビューポート制御
│       ├── mesh.rb            # 2D メッシュ・頂点変形
│       ├── vertex_buffer.rb   # 内部/拡張基盤用 低レベル頂点バッファ (Zenoo::VertexBuffer)
│       ├── font.rb            # 動的 SDF フォント & テキスト配置 API
│       ├── color.rb           # 色操作 & プリセット
│       ├── image.rb           # テクスチャ、sub_image & オフスクリーン FBO
│       ├── shader.rb / shaders/ # カスタム＆組み込みシェーダー管理
│       ├── sound.rb           # サウンド再生 (Audio / Sound)
│       ├── backend.rb         # CRuby / Spinel 抽象化バックエンド
│       ├── native.rb          # C ネイティブ呼び出しラッパー
│       └── ext/               # オプション拡張モジュール群 (`require 'zenoo/ext/<name>'`)
│           ├── animator.rb        # Sprite コマアニメーション拡張
│           ├── penetration.rb     # MTV 押し出し・SAT・Collision::Hit 拡張
│           ├── spatial_hash.rb    # 2D グリッド空間ハッシュ拡張
│           ├── physics.rb         # 即時モード 2D 剛体物理応答 (Physics / PhysicsSprite)
│           ├── bone.rb            # 独立 2D 関節ツリー / IK (apply_to 同期)
│           ├── skinned_mesh.rb    # 2D スキニングメッシュ
│           ├── particle.rb        # GPU パーティクルシステム
│           ├── instance_buffer.rb # GPU インスタンスバッファ
│           ├── canvas.rb          # HTML5 Canvas 互換ベクター API & Mesh.canvas
│           ├── mesh_shapes.rb     # 応用形状ビルダー (Mesh.ring / Mesh.polygon)
│           ├── ribbon.rb          # 剣閃・軌跡リボンメッシュ
│           ├── tilemap.rb         # 多層タイルマップ描画 & Yソート
│           ├── easing.rb          # イージング関数
│           ├── tween.rb           # Tween アニメーション (Tween / Tweenable)
│           ├── sound_effect.rb    # 動的波形合成 (SoundEffect)
│           ├── synth.rb / synth/  # YM2151 FM / PSG / PCM / MML 統合シンセサイザ
│           ├── scene.rb           # スタック型シーン管理 (Scene / GameScene)
│           ├── virtual_pad.rb     # タッチ用仮想ゲームパッド
│           ├── ui.rb / ui/        # 保持モード UI システム (UI::Widget 階層)
│           ├── profiler.rb        # パフォーマンス・プロファイラ
│           └── dev.rb / dev/      # CRuby 向けホットリロード＆開発デバッガ
├── ext/                       # バインディング & オプション C 拡張
│   ├── zenoo/                 # コア CRuby C 拡張 (mkmf)
│   ├── zenoo_synth/           # 統合シンセサイザ独立 C 拡張 (mkmf / Spinel 連携)
│   └── spinel/                # Spinel AOT コンパイル用 FFI 定義 (zenoo_ffi.rb / zenoo_synth_ffi.rb)
├── patches/                   # 外部依存 (Spinel 等) の対応メモ
│   └── README.md              # Emscripten 対応状況・暫定注意点メモ
├── test/                      # テストコード
└── README.md                  # 本ドキュメント
```

※ `tools/build_pages.sh` / `tools/build_samples.sh` の Web 成果物は隣接する配布リポジトリ `../zenoo-pages/`（`examples/`・`samples/`）に出力されます。

---

## 📜 ライセンス

MIT License
