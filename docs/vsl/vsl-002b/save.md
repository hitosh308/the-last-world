# セーブ／ロード契約案

専用セーブのコーデック、SavePort、Web bridge は VSL-002B-04、配布への同梱と保存隔離の技術検証は VSL-002B-06 が担当する案。VSL-004B では承認済みシナリオに定めるアステラの地点で保存と再開を評価する。 [タスクとファイル所有](delivery.md#タスクとファイル所有)

## 保存領域と版

| 層 | 品質検証版 | 既存 PROTO-006 |
| --- | --- | --- |
| ネイティブ | `user://vsl/` の `manual.json`・`auto.json` と `manual.bak.json`・`auto.bak.json`。`ProjectSettings.globalize_path("user://vsl/")` で実パスを解決。既定設定では Windows の `%APPDATA%/Godot/app_userdata/<プロジェクト名>/vsl/`、Linux は `$XDG_DATA_HOME/godot/app_userdata/<プロジェクト名>/vsl/`（未設定時は `~/.local/share` 下）。 | `user://proto-006/`、既存の manual/auto と backup。 |
| Web | DB `the-last-world-vsl-save`、DB 版 1、store `vsl_slots`、キー `vsl:manual` と `vsl:auto`。`assets/save/indexed_db_vsl.js` が `window.theLastWorldVslSave` bridge v1 を公開する。 | DB `the-last-world-save`、DB 版 1、store `slots`、キー `manual` と `auto`、`window.theLastWorldSave`。 |

起動 mode と manifest の build_id に共通の `vsl` を保存形式と名前空間の基準にする。DB 名・store・キー・bridge 名は配布互換契約として扱い、版は個別に管理する。 [起動](runtime-events.md#起動) · [manifest](data-schema.md#格納形式と型)

公開入力は論理スロット `manual|auto`。固定名へ内部変換し、任意の DB 名やパスを受け付けない。Web DB は利用時に開く。同一オリジン内の別 URL パスでも同じ DB に到達するため、DB 名・store・キーを契約に含める。画面に保存がブラウザプロファイルとオリジンに紐づくことを提示する。既存試作は旧領域で従来どおりロード・保存でき、品質検証版には旧保存の検索・変換・移行処理を置かない。 [現行 root](../../../src/data/save/slot_store.gd#L5) · [現行 Web bridge](../../../assets/save/indexed_db.js) · [VSL-002A 保存案](../vsl-002a/data-save.md#品質検証版の保存領域と形式)

## SaveEnvelope v1

すべて下表の必須項目。UTF-8 の JSON で1世代当たり1 MiB を初版の検証上限とし、代表区間の実データで妥当性を確認する。整数上限は [データスキーマ](data-schema.md#格納形式と型) に従う。書き込み前に新しい generation を付与し、`primary` と `backup` をそれぞれ JSON 文字列または未存在の null として取り扱う。

| フィールド | 型と検証 |
| --- | --- |
| `build_id,format_version,content_version` | 固定 `"vsl"`、構造版の整数1、正整数のコンテンツ互換版。IndexedDB の構造版、bridge API 版とは別に管理。 |
| `generation,state_revision,encounter_serial` | スロットごとの正整数世代、確定状態の非負 revision、発番済み遭遇の非負上限。ロード後に live revision と遭遇番号の高水位を維持。 |
| `checkpoint_id,scenario_node_id` | 安全地点、進行ノードの既知 ID。map と spawn・向きは地点定義で解決。 |
| `flags,completed_event_ids,claimed_reward_ids` | フラグ ID から型付き値。完了した once の ID 集合、シナリオ報酬 ID または `fixed:<fixed_placement_id>` の取得集合。JSON では集合を重複なしの ID 配列に変換し、安定順で出力する。 |
| `map_deltas` | `{map_id:{target_id:variant_id}}`。不変のマップ定義に適用し、状態変化、NPC、扉、宝箱、衝突を復元。 |
| `growth` | 既存 v2。メンバー・ロスター、4枠、所持リンクス・割当・シンクロ、ゲージと学習、EXP・HP/AP、消費品・素材在庫、装備個体と付加効果・割当。 `GrowthDomain.validate_state` で専用カタログに対して検証。 |

保存画像はチェックポイントで再開できる確定状態から生成する。ライブ座標と戦闘途中、操作ロック、UI、作業コピー、試作固有の坑道段階は永続形式に含めない。固定戦と報酬を含む once イベントは完了 ID と対象報酬の取得記録が対応することを検査する。同内容の再セーブで slot generation は進む。内容の一致は妥当性検査後の構造比較を用い、Web CAS の一致判定には読み取った元の文字列ペアを用いる。 [比較元の Snapshot](../../../src/data/save/snapshot.gd#L79) · [育成 v2 の検証](../../../src/data/lynx/growth_state.gd#L128)

## 保存できる境界

- 手動は安定した探索状態で、現在のマップと足元セルが地点の map と spawn セルに一致し、地点条件と `allow_manual` を満たすことを確認する。キャプチャには実際に再開する地点を表示する。固定戦帰還・章境界などでは、承認された `set_checkpoint` を終了時に取り込み、`autosave_on_reach` の地点だけ自動保存する。
- 探索に復帰する前に確定済みのコピーを捕捉し、会話・戦闘・遷移・育成編集・ロード中の手動保存を止める。保存中は保存・ロード要求を直列化する。初回開始状態をメモリ内の復旧先とし、以後は保存またはロードの成功時に確定したスナップショットで更新する。自動保存に失敗した現在地点と、復旧に使う最後の成功地点を区別する。
- 書き込み失敗時は進行を保持。再試行するコピーとスロット期待値を表示中の run に関連付ける。新規開始、明示ロード、同じスロットへのより新しい保存要求で古い要求を失効させる。終了・中断後は永続済み世代から再開する。

チェックポイントの位置、プレイ上の許可条件と頻度、敗北復帰時の回復方針はシナリオ照合事項。前回の保存／ロード成功状態への復元という境界は、承認前も架空の安全地点で検証できる。 [試作の確定点](../../../src/game/proto_006.gd#L17)

## 書き込み、競合、復元

| 操作 | 契約 |
| --- | --- |
| `save(slot,captured,expected,save_token)` | expected は直近に明示確認したスロットの世代（空なら null）と元のペア。型・版・地点・サイズ・参照を検証し、確認済みの世代から更新。同一プロセスで直列化。既存枠を新規プレイで選ぶ場合、上書きを明示選択してから expected を確定。 |
| ネイティブ publish | 同一ディレクトリの stage に書き、flush／close 後に再読込して新世代を検証。妥当な旧世代を backup に残す。stage の検証前に既存 primary を破棄せず、backup の置き換えと primary の置き換えの各中断点で少なくとも一つの可読世代を維持する。安全な同一スロット排他の採用前は単一ライター運用とし、二重起動で同時保存をサポートする場合は読取・照合・publish の OS レベル排他を別途実装する。 |
| Web commit | bridge の `request(action, slot, expected_json, replacement_json, callback)`。 `read` でペアを取得し、 `commit` は strict durability の readwrite transaction 内で同じペアを照合し更新。`oncomplete` が成功の境界。別タブが先に変更した場合に自動上書きしない。欠落 bridge、open/blocked、strict 未対応、容量不足、transaction abort は保存不可。 |
| Web 期限と応答消失 | 保存開始トークンを照合し、タイムアウト時は成否未確定として再読込する。試行した置換ペアと一致なら成功、期待ペアと一致なら同じ CAS の再試行が可能、どちらとも一致しなければ競合。再読込も失敗したら保存未確認を表示し、復旧先を進めない。遅延 callback は失効。期限値はブラウザ実測に基づいて調整し、テストでは注入可能にする。 |
| `load(slot)` | 版と build、世代、内容、参照を検証し、健全 primary があれば使用。欠落／破損 primary は健全 backup を読み取り専用で復元可。同世代で内容が異なるペアと世代逆順を破損として扱う。版違い、別 build、非互換、I/O が不確定な場合は破損と区別し、古い世代への自動降格も上書きも止める。 |
| 復元の採用 | ホストが候補から投影と着地、育成、描画を準備して一括交換。画面準備の失敗はライブ状態を保ち、敗北中なら敗北画面に戻す。移行が承認された場合のみ対応版からコピーを変換・再検証し、新世代を公開する。 |

`SavePort` は `saved(generation)`、`ok(candidate,generation)`、`recovered(candidate,generation)`、`empty`、`corrupt`、`unsupported_version`、`incompatible_content`、`wrong_build`、`invalid_slot`、`concurrent_write`、`save_unavailable(reason)`、`unconfirmed(reason)` を返す。ログはスロット・世代・コードに限定する。修復、再試行、破損データの扱いは通知と明示操作で選べるようにする。現行の `SaveService`、`SlotStore` は試作用 `Snapshot` に型結合しているため、実績のある世代選択と CAS の方式を専用アダプターに適用する。 [現行ネイティブ処理](../../../src/data/save/slot_store.gd#L56) · [現行ペア選択](../../../src/data/save/slot_store.gd#L157) · [現行 Web 呼出](../../../src/data/save/save_service.gd#L59)
