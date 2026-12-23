# PROTO-006B 保存サービス

保存形式 v1、枠ごとの世代、復旧の選択、探索・育成の復元候補には 006A の契約を使う。ネイティブの既存保存は `user://proto-006/` の同じファイルから読める。 [006A 共通仕様](../proto-006a/README.md)

## ゲーム側 API

[SaveService](../../../src/data/save/save_service.gd) の生成に、検証済みの定義データで作った `Snapshot` を渡す。次は探索状態の確定直後に呼ぶ例。

```gdscript
var service := SaveService.new(snapshots)
var captured := snapshots.capture(state, growth, quest_stage, encounter_number)
if captured["status"] == "ok":
    var written := await service.save("manual", captured["snapshot"])
    # written["status"] == "saved" を確認して成功を表示する。

var loaded := await service.load("manual", encounter_number)
var from_town := await service.load("manual", encounter_number, true)
```

| 呼び出し | 結果 |
| --- | --- |
| `await save(slot, captured)` | 成功時は `{"status": "saved", "generation": …}`。Web は IndexedDB の書き込みトランザクションの完了後に返す |
| `await load(slot, live_encounter_number, to_town = false)` | `ok` または `recovered` と `generation`、`candidate`、`recovery_reason`。通常ロードは保存した地域の安全な地点、街から再開は Ashford の広場からの候補を返す |
| 共通の失敗結果 | 006A の `empty`、`corrupt`、`unsupported_version`、`save_unavailable`、`invalid_slot` と付随する理由・版などを引き継ぐ |

枠は `manual` と `auto`。両枠は一次と一世代分のバックアップを個別に持つ。通常ロードと街から再開は読み取り専用で、呼び出し側が復元候補を一つのシーン遷移として適用する。街から再開では所持品と進行を保存世代から復元し、戦闘不能のメンバーを含めて HP/AP を全快する。遭遇番号は保存値と現行値の大きい方を使う。探索中・敗北時の「街へ戻る」は、006A の `Snapshot.prepare_restore` にメモリ内の確定スナップショットを渡す。

自動セーブの発火、操作の許可、成功・失敗の表示、現行状態の差し替えは呼び出し側が担う。ネイティブはメインスレッドの単一プロセスから直列で呼ぶ。

## Web 方式の比較

| 方式 | 完了・競合の扱い | 制約 |
| --- | --- | --- |
| 006A の固定テンプレートによるスパイク | 検証用ビルドの生成済み `index.js` にアダプターを挿入し、Godot の IDBFS に直接書いて完了を確認。書き込みタブを一つに制限し、保存失敗後は再読み込みを要求 | 生成コードの挿入位置、IDBFS 内部構造、Godot の自動同期の置き換えに依存 |
| 006B の公開 API 方式 **採用** | Godot の `JavaScriptBridge` から IndexedDB の専用 DB を操作する。一次・バックアップを一つのレコードとし、`strict` の書き込みトランザクションで確定。読み取った組と現在の組を同じ書き込みトランザクション内で比較する | 同一オリジン・ブラウザプロファイル・ストレージ区画で共有。IndexedDB と `strict` 耐久性を要求。公開ページからブリッジを読み込む必要がある |

[006A の固定方式と検証](../proto-006a/verification.md) · [Godot JavaScriptBridge](https://docs.godotengine.org/en/stable/classes/class_javascriptbridge.html) · [IndexedDB の耐久性](https://developer.mozilla.org/en-US/docs/Web/API/IDBDatabase/transaction)

Godot の自動ファイル同期と公開 `force_fs_sync()` では呼び出し側がブラウザでの書き込み完了結果を受け取れないため、006B は専用 DB `the-last-world-save` の `slots` ストアを使う。各値には `primary`、`backup` の 006A JSON 文字列を保持する。Godot 側の `SlotStore` がファイルと同じ上限・検証・世代選択を適用する。006A の検証専用 IDBFS データは別領域にある。試作データの移行は対象外。

同じ枠を複数の呼び出しが同じ世代から保存しようとした場合、先に確定した一件が成功する。後続には `save_unavailable` と `reason: "concurrent_write"` が返り、直前に確定した一次とバックアップが使える。呼び出し側は現在のゲーム状態を確認した上で明示的に再試行できる。異なる枠への保存はそれぞれ完了できる。

経路の不備、ストレージ拒否、トランザクション失敗では `save_unavailable` を返す。書き込み失敗時は一次とバックアップをセットで保持する。未知の保存形式や有効な世代がない破損は 006A と同様に読み取り・上書きを拒む。サイトデータの削除、ブラウザによるストレージの解放、別プロファイルや別オリジンへの移行はブラウザの保存範囲に従う。

006D では本番エクスポートのページから [indexed_db.js](../../../assets/save/indexed_db.js) を読み込み、`window.theLastWorldSave` を Godot の起動前に用意する。006B の接続先は独立した保存スパイク。

[検証結果と再現手順](verification.md)
