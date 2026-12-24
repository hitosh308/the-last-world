# データ・素材・セーブ管理

## コンテンツの入稿と検証

検証版のルートは `res://data/vsl/manifest.json`、画像と付随素材は `res://assets/vsl/`。登録するのは入稿・公開が承認されたファイル。初回の接続テストでは架空データと既存の利用可能な試作素材を参照できる。カタログの値が試作と一致する場合も、検証版マニフェストで参照先を明示してレビューできるようにする。

| 定義 | 必須フィールドと検証 |
| --- | --- |
| `manifest.json` | 整数 `schema_version, content_version`、固定 `build_id`、`entry_checkpoint_id`、 各定義テーブルへのパス、battle/lynx rules/growth/initial/equipment のカタログパス、初期 `party_preset_id`。試作起動のデフォルトパスへの暗黙フォールバックを禁止。 |
| `MapDef` | `map_id, width_cells, height_cells, terrain, collision, spawns, placements`、任意の `encounter_table_id`。terrain はセル→タイル参照、collision は通行可否の層。配置はマップ内一意の `placement_id`、整数セル、`event_id` と必要に応じ `asset_id`。spawns はローカルな `spawn_id`、セルと向き。地形と衝突の寸法一致、既知の矩形範囲と安全な着地を確認。 |
| `EventDef` と進行 | [発火と進行](contracts.md#発火と進行)の契約を使う。ノード、フラグと値の型、報酬、会話・CG、優先順位、固定遭遇、着地先を解決する。 `once` の ID と一度限りの報酬 ID は永続キーとして固定。ランダム表は定義済みの random のみ、固定イベントは fixed のみを参照。 |
| `EncounterDef` | `encounter_id, kind, formation_id`。 `BattleCatalog.find_formation` の検索結果と一意に一致すること。固定戦の配置はイベント ID とステップ番号に依存しない安定した配置 ID で識別し、戦果の ID として使う。戦闘背景・FXを指定する場合は別の `asset_id` にする。 |
| `CheckpointDef` | `checkpoint_id, map_id, spawn_id,` 到達条件と任意の回復地点 ID。初期／章境界の配置、投影後の接地・通行・画面復帰を検証。ロードだけで一度限りの入場・接触効果が再発火しない地点にする。 |
| `DialogueDef / AssetDef` | 会話は `dialogue_id, locale, pages[]` と各ページの話者・本文、任意の表示素材 ID。素材は `asset_id, kind, res_path,` 素材仕様バージョン、画像寸法、必要な場合のみ `frame_rects, anchor, clips`、権利根拠。 `Texture2D` など用途に合う型で読み込めること、画像内に矩形が収まり必須方向・フレームが揃うことを確認。 |
| `PartyPreset / RewardDef` | 人物／リンクスの個体 ID、所属カタログへの参照、編成方針、初期値。報酬は `reward_id`、付与するアイテム／装備定義 ID と管理可能な個数。正数上限、リンクと装備の適合、予備枠や重複個体 ID を検査。 |

試作の `ExplorationLoader.parse` は単一データ内の ID 重複・遷移・スポーンとアトラス検証を担う。検証版ローダーは、明示的に指定したファイルの読込、各ドメインの既存バリデーター、マップ・戦闘・報酬・素材間の横断参照の順で診断する。参照先の大文字小文字、未収録ファイル、重複 ID、マップ外座標、安全地点をふさぐ状態差分、到達前提の循環をチェック対象とする。装備カタログは既存の敵 ID 検証に加え、`map_drops` のキーを検証版マップに照合する。エラーにはデータパスと ID を付ける。初回は組み込みの headless 検証から始め、コンテンツを量産する前に代表区間を両プラットフォームで通す。 [探索パーサー](../../../src/data/exploration_loader.gd#L16) [戦闘の検索](../../../src/data/battle/battle_catalog.gd#L26)

`map_id, event_id, asset_id, checkpoint_id` は種別内で一意。例えばテスト用 `vsl_map_fixture` のような ASCII の安定 ID を使い、表示文言、座標、ファイル名をキーにしない。外部参照はマップ ID とローカルな配置／スポーン ID の組で解決。カタログの種別ごとに ID を正規化し、現行の戦闘・育成バリデーターに渡す表では同種の重複を拒否する。開封・扉などの永続差分は `map_deltas[map_id][target_id] = variant_id`。候補の意味はマップ側で定義し、保存には既知の差分キーだけを残す。再訪では不変の定義に差分を適用し、開封済みの表示や扉の通行可否を再構成する。

## 座標と互換性

現行の座標は左上原点、右と下が正。セル中心は `(cell + (0.5, 0.5)) × 32`、タイル左上は `cell × 32`。アトラスは高さ32 pxの1行、矩形地形は縦横3〜96セル、外周は solid。衝突は solid の横連続区間を高さ32 pxの矩形にし、プレイヤー半径10 pxの円と `move_and_slide` で解決する。カメラ限界にも32が入る。探索 SubViewport は832×576、UI を含む主ビューポートは1120×704。 [ローダー](../../../src/data/exploration_loader.gd#L128) [衝突生成](../../../src/game/exploration.gd#L379) [シーン](../../../scenes/exploration.tscn#L136) [画面設定](../../../project.godot#L18)

| 層 | 検証版での扱い |
| --- | --- |
| 論理座標 | イベント・移動先は整数セル、ライブの移動位置はセル単位の連続値。選択されたマップ変換が物理座標へ写し、近傍半径と遭遇距離も同じ単位に換算する。セーブは位置の代わりに安全なチェックポイント ID を保存する。 |
| 表示座標 | 画像のピクセル寸法・フレーム・足元アンカーを素材定義から求め、ワールドの足元へ合わせる。カメラと HUD の座標は独立。Z/Y ソート、整数拡大、重ね絵やはみ出しは描画側で比較する。 |
| 衝突判定 | 論理座標上の専用衝突層と地形状態から生成。素材の透明幅や表示サイズは通行可否に影響させない。イベント完了時に投影を切り替え、スポーンが塞がる場合は候補を拒否する。 |

| 候補 | 適用条件 |
| --- | --- |
| 32 px地形・既存アトラス | 単行の32 px素材なら試作レンダラーの比較基準にできる。多層や動的扉には専用の差分投影が必要。 |
| 16 px／24 px地形 | 論理セルを保って別の元画像矩形として取り込める。32 pxの表示枠へ拡大すると16→32は整数比、24→32は非整数比。論理セルの表示寸法自体を変える案では、衝突・カメラ・速度・距離・イベント半径を揃え、視野とクリック位置を検証する。 |
| 32／48／64 pxの歩行絵 | セル幅と接地の寸法を分離すれば地形寸法に拘束されない。現行 `exploration_player.gd` の32 px 固定フレーム読み出しにはアダプターが必要。足元、壁へのはみ出し、前後関係、フレームコスト、装備パーツの合成を比較する。 |
| 320×180／480×270／640×360の表示候補 | 同じ代表地形で表示セル数、整数拡大と余白、DPR、HUDに残せる領域、フォント・CGの可読性と画素の揺れを測る。 |

候補と評価条件は PROTO-007A にある。正式寸法や画像規格の選定は代表素材の比較後。 [規格候補](../../art/proto-007a/01-asset-spec-candidates.md) [現行座標との照合](../../art/proto-007a/04-follow-up.md) [歩行スプライト](../../../src/view/exploration_player.gd#L3)

## ネイティブ／Web 同梱

- ソース実行では定義を `res://data/vsl/`、画像を `res://assets/vsl/` から読む。配布用パックではインポートした Godot リソースと JSON の包摂を分けて検証する。Web は現行の `export_filter=all_resources` でインポート画像を取り込む一方、任意のネストした JSON や権利文書は `include_filter` で明示する必要がある。基準では `data/battle/start_four.json` を除外しているため、それを検証版の実行時必須ファイルに指定しない。ネイティブ配布プリセットは基準に存在しない。後続で設定する際は同じマニフェストと実ファイルの照合を行う。 [エクスポート設定](../../../export_presets.cfg)
- 現行 Web HTML は `indexed_db.js` を読む。`scripts/check.sh web`、`check.ps1 -Mode Web` ともに外付けファイルをビルド先へコピーする。検証版用のブリッジを新設する場合も HTML・貼り付け先をそろえ、テストはエディター内の `FileAccess` に加えて実 PCK の起動後に必須マニフェスト、CG、フォント、多層画像、外付けJSを読む。オリジン配下のサブパスに配置して相対 URL も確認する。 [Linux 出力](../../../scripts/check.sh#L50) [PowerShell 出力](../../../scripts/check.ps1)

## 既存 PROTO-006 の保存実装

| 事項 | 基準で確認した挙動 |
| --- | --- |
| ペイロード | `Snapshot.FORMAT_VERSION = 1`。`format_version, generation, progress{map_id,unlocked, opened}, spawn_id, quest_stage, growth, encounter_number`。 `growth.version = 2` が必須。既定スポーンは Ashford / square、Reedmarch / road、Hollow Mine / landing。待機中の戦闘をキャプチャできない。座標と戦闘途中、モーダルは保存しない。 [Snapshot](../../../src/data/save/snapshot.gd#L9) |
| ネイティブ | `user://proto-006`。`manual.json, auto.json` と `manual.bak.json, auto.bak.json`。各 JSON は最大1 MiB。 `SlotStore` はステージファイルへの書き込み・再読込検証後、健全な primary を backup に保ってから新 primary を rename。実 OS ディレクトリは Godot のプロジェクトの user data に依存する。 [SlotStore](../../../src/data/save/slot_store.gd#L5) |
| Web | `JavaScriptBridge.get_interface("theLastWorldSave")`、`version=1`、`request(action, slot, expected_json, replacement_json, callback)`。DB `the-last-world-save`、IndexedDB DB バージョン `1`、store `slots`、キーは `manual` と `auto`、値は `{primary,backup}` の JSON 文字列ペアまたは null。ディレクトリ注入はこの名前空間に効かない。同一オリジン内では別 URL パスでも同じ DB を参照する。 [GDScript 接続](../../../src/data/save/save_service.gd#L59) [IndexedDB](../../../assets/save/indexed_db.js#L4) |
| Web の完了と競合 | `read` で両世代を取得し GDScript で候補を検証。 `commit` は strict durability の readwrite transaction 中に現在のペアを照合して put、`oncomplete` 後に成功を返す。ペア不一致は `concurrent_write`、厳密耐久性未対応やブリッジ欠落等は `save_unavailable`。 [書込手順](../../../src/data/save/save_service.gd#L22) [ブラウザ取引](../../../assets/save/indexed_db.js#L39) |
| ロード・敗北・再試行 | `SlotStore._select` は未知版と I/O 不可を先に分ける。健全 primary を優先し、破損・欠落なら健全 backup を read-only で読める。世代逆順・同世代内容違いは破損扱い。 `Proto006` は起動時と保存／ロード成功時のチェックポイントを持ち、失敗した保存候補を保持して再試行。敗北の街帰還は確定状態を全快で Ashford に移す。 [世代選択](../../../src/data/save/slot_store.gd#L157) [チェックポイント](../../../src/game/proto_006.gd#L22) [復旧先](../../../src/data/save/snapshot.gd#L37) |

## 品質検証版の保存領域と形式

| 層 | 提案する namespace |
| --- | --- |
| ネイティブ | `user://vsl-002a/`。専用 `manual.json/auto.json` と各 `.bak.json`。設定された固定 root 配下で許可済みスロット名だけを解決する。 |
| Web | DB `the-last-world-vsl-002a-save`、スキーマ版 `1`、store `vsl_slots`、キー `vsl-002a:manual` と `vsl-002a:auto`。値は primary/backup の UTF-8 JSON 文字列ペア。 `window.theLastWorldVslSave` v1 を専用 `indexed_db_vsl.js` で公開し、論理スロットを上記キーへ内部変換する。公開 API に DB 名やキーの任意指定を与えない。IndexedDB を開くのは専用モードでの操作時だけ。 |
| ペイロード | `build_id:"vsl-002a", format_version:1, content_version, generation, state_revision, checkpoint_id, scenario_node_id, flags, completed_event_ids, claimed_reward_ids, map_deltas, encounter_serial, growth`。チェックポイントが map/spawn を一意に解決する。 `growth` は既存 v2 形式。保存用コピーからライブの座標、イベント実行トークン、UI、戦闘途中、試作用クエスト段階を除外する。 |

DB 版はスキーマ変更、`format_version` は JSON の構造・意味変更、`content_version` は保存が参照する定義の互換性を管理する。世代はスロット単位の単調増加で、GDScript/JS 間を正確に往復できる整数上限を使う。未対応版・別ビルド・非互換コンテンツは読み込みと上書きを拒否。移行を行う場合は承認済みの変換でコピーを生成し、再検証に成功した新世代だけを発行する。PROTO セーブは別ディレクトリ／DBにあり、検証版からアクセス・作成・移行しない。Web の利用者には保存がオリジンとブラウザプロファイルに紐づくことを表示し、IndexedDB 不可の場合は明示エラーを出す。

## 保存プロトコル

- 一つの安全地点に解決できる確定済み探索状態でキャプチャする。初回の開始地点をメモリ内の復旧先とし、承認済み区間到達・固定戦帰還など、データが指定する安定境界で自動保存を要求する。手動保存 UI は安全地点で有効化し、画面に実際の再開地点を示す。イベント・会話・CG・戦闘・遷移・ロード中は禁止。
- `save(slot, envelope)` は採用済みのコピーを型・整合性・サイズ検証し、保存先の既知世代と照合して書く。 `saved` はネイティブの publish または IndexedDB の strict transaction 完了後のみ。Web の CAS は既存方式を移植し、さらに前回確認したスロット世代を保存要求に含める。別タブがすでに更新したスロットを読み直しただけで上書き許可を与えない。初回は各スロットの世代を読み、既存スロットへ保存する新規ゲームには明示選択が必要。競合は再ロードまたはユーザーが確認した保存先の選択へ戻す。ネイティブで複数プロセスを許す場合は同一スロットの読取・照合・publish を OS 側も含めて排他できるまでは単一ライターで運用する。各プロセス内は保存要求を直列化する。
- Web の応答待ちは期限を設ける。期限超過は永続化の成否が未確定な状態とし、両世代を再読込して書こうとしたペアと一致するか確認してから成功表示／再試行に進む。再読込不能なら失敗を通知して、最後に確認できた復旧先を保つ。保存開始時のトークンで遅延した callback を退ける。既存 `SaveService._browser_request` の応答待ちに期限がない点を検証版で補う。 [既存 callback](../../../src/data/save/save_service.gd#L59)
- 結果は `saved(generation)`、`ok/recovered(candidate,generation)`、`empty`、`corrupt`、`unsupported_version`、`incompatible_content`、`wrong_build`、`invalid_slot`、`save_unavailable(reason)`。ロードは JSON、バージョン、上限、世代関係を検査し、定義・安全な再開位置、イベントと報酬の整合、育成 v2・個体・装備・在庫等も検証する。欠落・破損 primary から健全 backup を選ぶ場合は通知し、読み込みだけで修復書き込みをしない。未知版・別ビルド・互換性不明は破損と区別し、既存世代を保護する。
- `load` は候補を生成し、マップ投影と UI を準備してからライブ状態を一括交換する。キャプチャ後の保存失敗は進行を保ったまま通知し、最後の成功チェックポイントを更新しない。保留候補は同じ run と有効な保存世代に限り再試行できる。明示ロード・新規開始・より新しい同スロットへの保存を行ったら古い候補を捨てる。
- 敗北時は同じ戦闘の再戦、または最後に保存／ロードが成功したチェックポイントへ状態ごと復帰する。保存成功履歴がない新規ゲームは開始地点へ戻す。復元が失敗した場合は敗北画面で結果を明示して安全な再試行手段を保つ。検証版独自の回復地点への帰還を提供する場合は、その地点のデータと回復方針を承認後に追加する。

現行 `Snapshot` は具体型が `SlotStore` と `SaveService` に伝播しており、ディレクトリ差し替えだけでは流用できない。最初は専用コーデック／アダプターで上記の世代選択・stage・CAS の境界を再現する。共通化が必要になった場合は、旧パス・旧ブリッジ・旧結果コードを既存テストで固定したうえで、機械的な read/write 部分の抽出を独立レビューする。 [型結合](../../../src/data/save/slot_store.gd#L9) [接続](../../../src/data/save/save_service.gd#L14)
