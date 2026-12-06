# Spinel 向けパッチ一覧 (Patches for Spinel)

Zenoo を WebAssembly (Emscripten / ブラウザ) 環境向けにビルドする際の、Spinel 側対応状況の記録です。

> [!NOTE]
> Spinel 本体に公式の `--target=wasm32-emscripten` サポート（PR #13590）が統合されたため、以前ここに置いていたランタイム向けパッチ 2 点（`sp_slab.c` / `sp_fiber.c`）は**削除済み（適用不要）**です。
> Wasm ビルド前に Spinel 側で `make emscripten-rt` を実行して `lib/wasm32-emscripten/libspinel_rt.a` を生成しておいてください。

---

## (注意・暫定対応) `builtins/object_space.rb` の `runner_fn` コールバック型

- **対象ファイル**: `~/spinel/builtins/object_space.rb`
- **現象**: `ObjectSpace.define_finalizer` を使用している場合（Zenoo では `lib/zenoo/native.rb` で使用）、32bit Wasm (`wasm32-emscripten`) 環境で起動時に `RuntimeError: null function or function signature mismatch` が発生します。
- **原因**: `sp_fin_set_runner(void (*)(int64_t))` に対して `ffi_callback :runner_fn, [:long], :void` が指定されており、LP64 と異なり `long` が 32bit である Wasm32 環境では Wasm の間接呼び出しシグネチャが不一致になります。
- **暫定対応**: Spinel 上流で修正されるまでの間、`~/spinel/builtins/object_space.rb` の該当行を `:int64` に変更して使用してください：

```ruby
# 変更前:
ffi_callback :runner_fn, [:long], :void

# 変更後:
ffi_callback :runner_fn, [:int64], :void
```

---

## (廃止・削除済み) 過去のパッチ履歴

以下のパッチはすべて Spinel 上流に取り込まれたため削除されました：

- **0001-fix-sp_slab-emscripten-wasm-memory.patch**: `lib/sp_slab.c` の `__EMSCRIPTEN__` 向けスラブ予約分岐（Spinel PR #13590 にて統合）
- **0002-fix-sp_fiber-emscripten-stack.patch**: `lib/sp_fiber.c` の `__EMSCRIPTEN__` 向けスタックスイッチ回避（Spinel PR #13590 にて統合）
- **0003-fix-avoid-qualifying-own-native-struct-and-alias.patch**: `src/analyze*.c` の型修飾問題（Spinel `020275b35` にて解消）
