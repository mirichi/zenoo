# Rally Drift オンラインランキング＆ゴーストサーバー（Cloudflare Workers + D1）

Node.js や Wrangler CLI を使わず、**Cloudflare のブラウザ管理画面だけ**で無料公開できる手順です。

- **無料枠（恒久・クレカ不要）**: Workers 10万リクエスト/日、D1 500MB/DB（合計5GB）
- **対象データ**: Free Run の「5コース × 3車種 = 15枠」ごとのベストラップ＋ゴースト（`RDG1`）

---

## ファイル構成

| ファイル | 役割 |
| :--- | :--- |
| `schema.sql` | D1（SQLite）テーブル定義（`records` / `ghosts`） |
| `worker.js` | Cloudflare Workers 本体（依存なし ES Modules） |
| `wrangler.toml` | CLI 運用する人向けの参考設定（管理画面運用では不要） |

---

## 公開手順（ブラウザのみ・約5分）

### 1. Cloudflare 無料アカウント作成
1. [Cloudflare ダッシュボード](https://dash.cloudflare.com/) で無料アカウントを作成してログインします（クレジットカード登録は不要です）。

### 2. D1 データベースを作成してテーブルを初期化
1. 左メニューから **Storage & databases → D1 SQL database** を開きます。
2. **Create** を押し、データベース名に `rally-drift-db` を入力して作成します。
3. 作成した `rally-drift-db` の **Console** タブを開きます。
4. [`schema.sql`](./schema.sql) の中身をすべて貼り付けて **Execute** を押します（1行入力欄へそのまま貼り付けて実行できるよう、コメント無し・1文1行にしています）。

### 3. Workers を作成してコードを貼り付け
1. 左メニューから **Compute (Workers) → Workers & Pages** を開きます。
2. **Create** → **Create Worker**（Hello World テンプレート）を選び、名前に `rally-drift-api` を入力して **Deploy** します。
3. 作成後に **Edit code** を開きます。
4. 左側のエディタ内容をすべて消去し、[`worker.js`](./worker.js) の中身をそのまま貼り付けます。
5. 右上の **Deploy** を押します。

### 4. Worker に D1 データベースを紐付け（必須）
1. `rally-drift-api` の画面に戻り、**Settings → Bindings** を開きます。
2. **Add** → **D1 database** を選択します。
   - **Variable name**: `DB`（大文字2文字・必須）
   - **D1 database**: `rally-drift-db`
3. 保存して反映します。
4. （任意・公開時推奨）**Settings → Variables and Secrets** で以下を追加すると、指定ドメイン以外からの CORS 通信を制限できます。
   - **Variable name**: `ALLOWED_ORIGINS`
   - **Value**: `https://あなたのユーザー名.github.io`（複数ある場合はカンマ区切り）

### 5. 疎通確認
発行された Worker URL（例: `https://rally-drift-api.xxxxx.workers.dev`）の末尾に `/api/health` を付けてブラウザで開きます。

```json
{"ok":true,"service":"rally-drift-ghost-api"}
```

が表示されればサーバー側は完成です！

### 6. ゲーム（Web 版）へ URL を設定
[`../online.rb`](../online.rb) の先頭にある定数へ、先ほどの Worker URL（末尾の `/` は無し）を記入します。

```ruby
ONLINE_API_URL = "https://rally-drift-api.xxxxx.workers.dev"
```

その後、通常通り Wasm ビルドします。

```bash
./tools/build_pages.sh rally_drift
```

> **テスト用の便利機能**  
> `ONLINE_API_URL` を書き換える前でも、公開ページの URL に `?api=https://rally-drift-api.xxxxx.workers.dev` を付けて開けば一時的に接続テストできます。

---

## API 一覧

| メソッド & パス | 内容 |
| :--- | :--- |
| `GET /api/health` | 稼働確認（JSON） |
| `GET /api/leaderboard?course_key=<key>&limit=10&client_id=<cid>&format=tsv\|json` | ランキング取得（`course_key` 例: `practice_rally`） |
| `GET /api/ghosts/:id` | 指定レコード ID の `RDG1` ゴースト文字列取得 |
| `POST /api/records?format=tsv\|json` | 自己ベスト更新＆ゴースト登録（サイズ・進捗・速度異常チェック付き） |

### 許可される `course_key`（全15枠）
- コース: `practice`, `mixed_rally`, `high_speed`, `touge_stage_v2`, `rally_ss_v2`
- 車種: `mild`, `rally`, `wild`
- 形式: `<コース>_<車種>`（例: `touge_stage_v2_wild`）

---

## 運用メモ（不正記録の手動削除）

D1 の **Console** タブから SQL を実行するだけで即削除できます。

```sql
-- ランキング上位を確認
SELECT id, course_key, player_name, lap_frames, updated_at
FROM records
ORDER BY course_key ASC, lap_frames ASC
LIMIT 30;

-- 指定レコードを削除（FOREIGN KEY のため ghosts を先に消す）
DELETE FROM ghosts WHERE record_id = 123;
DELETE FROM records WHERE id = 123;
```
