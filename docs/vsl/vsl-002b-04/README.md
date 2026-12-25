# VSL-002B-04 専用セーブ・ロード

基準は `dd0683618daa270cd4bd8512be65bb1141656740`。着手時のリモート `main` と一致し、push CI #107 の全10ジョブが成功していることを確認した。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/dd0683618daa270cd4bd8512be65bb1141656740) · [main CI #107](https://github.com/hitosh308/the-last-world/actions/runs/51546900316)

| ファイル | 責務 |
| --- | --- |
| `src/data/vsl/save_codec.gd` | SaveEnvelope v1 と復元候補の変換、UTF-8 JSON 1 MiB 制限、整数・版・参照・報酬台帳・育成 v2 の検証、世代選択 |
| `src/data/vsl/slot_store.gd` | `user://vsl/` の実ファイル、期待ペア照合、stage の再検証、backup／primary の公開と書き込み失敗時のロールバック |
| `src/data/vsl/save_service.gd` | 既存の `RunHost.SavePort`、手動キャプチャ、保存・ロードの直列化、Web の応答期限とトークンごとの再照合 |
| `assets/save/indexed_db_vsl.js` | 専用 IndexedDB のペア読み取り、strict 書き込み、比較と置換を同一トランザクションで処理 |
| `tests/vsl/save/` | Linux 実ファイル、障害注入、EventRunner・実 BattlePort 連携、Chromium 実 IndexedDB、検証用 Godot Web ビルド |

## 呼び出し契約

`SaveService.new(bundle, host, timeout_ms = 10000)` はホストの寿命に合わせて1個作成する。Web の期限はリクエスト単位で、現行 EventRunner の既定は15秒。公開スロットは `manual` と `auto`。以下の戻り値は Dictionary で、失敗時は `status`、`reason`、`error` を扱う。 [保存契約](../vsl-002b/save.md) · [EventRunner 接続](../vsl-002b-02/README.md)

| API | 呼び出し側の処理 |
| --- | --- |
| `await load(slot)` | `ok` または `recovered` は `candidate`、`generation`、`expected` を返す。 `empty` も `expected` を返す。 `recovered` の `recovery_reason` は primary 障害の理由。既存スロットを上書きする新規ゲームでは、確認後に `expected` を使う。明示ロードの採用は `RunHost.acquire("load", ...)` と `commit` で投影と一括交換する。 |
| `capture_manual()` | ホストの操作ロックがなく、現チェックポイントの足元セル・条件・`allow_manual` を満たす場合に `candidate` を返す。候補の位置は画面に示せる再開地点。 |
| `await save(slot, captured, expected, save_token)` | `expected` は上記の読み取り結果または直前の保存結果の値。`{generation, primary, backup}` 全体をそのまま渡す。`null` で空ペアを指定できる。トークンは試行ごとに一意にする。手動はサービスがライブ画像と照合し `save` ロックを取得する。自動は EventRunner がロックを保持して、確定時に捕捉した `autosave_on_reach` 地点の画像を渡す。 `saved` は `generation`、次の `expected`、復旧用 `candidate` を返す。 |
| `await reconcile(slot, write_token)` | 元の書き込みトークンを渡す。置換ペアなら `saved(generation, expected)`、元ペアなら `retryable`、別ペアなら `concurrent_write`、読取不能などは `unconfirmed`。 `retryable` 後は同じ画像と元の期待値を新トークンで再送し、再度 CAS を行う。先の遅延書き込みが成立した場合は、CAS 競合後に置換ペアの完全一致を再確認できたときだけ成功扱いにする。 |
| `invalidate_pending()` | 新規開始または破棄時に、トークンと待機中の応答を失効させる。既にブラウザへ送ったトランザクションの反映はあり得るため、次の操作は新しい読み取り結果を起点にする。 |

EventRunner には実 SavePort を渡し、`configure_autosave("auto", slot_read.expected, saves.reconcile)` で接続する。初回開始時の `remember_recovery(host.snapshot())` と、手動保存の確定・明示ロードの採用後の `remember_recovery` はルートが呼ぶ。手動保存が未確認ならトークンとキャプチャを保持し、照合で `saved` が返ったときにキャプチャを復旧先へ渡す。試行の期待値は秘密情報ではないが、ペア全体のログ出力は避ける。 [ホスト API](../vsl-002b-01/README.md#進行ホストの使い方)

## 保存領域と制約

- ネイティブの正規ファイルは `user://vsl/{manual,auto}.json` と `user://vsl/{manual,auto}.bak.json`。 `.stage` は flush・close 後に同一バイト列を再読込して検証する。Windows で既存宛先を伴う rename を避けるため、`.rollback` への退避を挟んで backup、primary の順に公開する。最初の保存が完了するまでは空スロットで、以後は各公開段階で直前の可読世代が primary または backup に残る。中断で残った補助ファイルは読み取り候補に含めず、次の書き込み時に掃除する。
- ネイティブは単一ライター運用。Godot API を使用しており、OS レベルの排他、ファイル・ディレクトリの fsync、電源断時のディスク持続性保証は対象外。制限超過のネイティブ破損ファイルは、固定サイズで読み進めたバイト長と SHA-256 を期待値に含める。復元候補の辞書や世代番号だけで CAS を済ませることはない。
- Web は DB `the-last-world-vsl-save` v1、store `vsl_slots`、キー `vsl:manual`／`vsl:auto`。 `window.theLastWorldVslSave` v1 の `request(action, slot, expected_json, replacement_json, callback)` を呼ぶ。 `read`／`commit` とも transaction の完了後に応答し、書き込みは strict が有効な場合に実行する。保存はオリジンとブラウザプロファイルに紐づく。
- 既存 PROTO-006 からの検索・移行は行わない。手動1枠と自動1枠は品質検証版の既存契約。Windows 実機での新規保存・再起動後の読取、正式コンテンツと正式UIの試遊は統合段階の確認項目。

## 検証と統合

```sh
"$GODOT_BIN" --headless --path . --import
mkdir -p build
profile=$(mktemp -d "$PWD/build/vsl-save-test.XXXXXX")
XDG_DATA_HOME="$profile" "$GODOT_BIN" --headless --path . --script res://tests/vsl/save/run.gd
node tests/vsl/save/chromium.mjs
probe=$(bash tests/vsl/save/build_web_probe.sh)
VSL_SAVE_WEB_DIR="$probe" node tests/vsl/save/chromium.mjs
./scripts/check.sh
./scripts/check.sh web
```

Linux 用ランナーは空の隔離プロファイルを要求し、現行プロファイルの保存に触れない。実ファイルの書き込み・読み戻し、ディレクトリ衝突、破損・容量超過、世代選択を使い、stage／rename 各点の中断と Web 応答消失は障害注入で検証する。Chromium は実 IndexedDB の2タブ競合、strict の `oncomplete`、容量制限、DB 隔離を確認する。strict 未対応・open／blocked は注入し、abort は実トランザクションに対して発生させる。検証用 Web ビルドは `build/` 内の作業コピーにだけ起動シーンとブリッジを追加し、Godot Web からの保存、遅延応答の失効、再照合、復元までを実ブラウザで検証する。

VSL-002B-06 は専用 JS を配布 HTML から読み込ませ、配布先へコピーする。VSL 起動シーンに実 SavePort を接続し、スロット選択、明示上書き、未確認／競合表示と復旧先の更新を結線する。独立ランナーを正式 CI に組み込み、Windows 実機と配布 Web の再起動後ロードを追加確認する。 [担当と配布](../vsl-002b/delivery.md)
