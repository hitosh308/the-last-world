# 品質検証版の構成と共通インターフェース

## 起動経路

| 呼び出し | 品質検証版の提案 |
| --- | --- |
| ネイティブ | 開発時は `godot --path . -- --mode=vsl-002a`。後続で用意する配布バイナリでも `-- --mode=vsl-002a` を渡す。 |
| Web | 既存プリセットを拡張した配布物を HTTP(S) でホストし、`index.html?mode=vsl-002a` |
| 振り分け | `scenes/exploration.tscn` の現行ホストの `_ready` 冒頭で明示的なモードを検出し、専用の `res://scenes/vsl/exploration.tscn` に遅延遷移。共有する変更箇所は後続の起動・統合担当が所有する。 |
| パラメーター | ネイティブは user args、Web は `URLSearchParams`。モード未指定と未知モードは従来どおり。検証版モードに既存の試作・デモ・演出引数を併記したときは起動エラーを表示する。専用モードだけが専用マニフェストと保存サービスを初期化する。 |
| 起動異常 | マニフェスト欠落・必須素材不足は入力ロック付きエラー画面。保存機能の初期化失敗は保存不可を明示して、プレイ継続や終了を選べるようにする。 |

既存の `run/main_scene`・001 の直接シーン指定・引数なしの v1 ルートは現在の起動契約として回帰対象に含める。新モードの初期画面には「新規開始」「ロード」を用意し、新規開始の初期地点と編成はマニフェストから解決する。開始選択だけでスロットの消去や上書きは行わない。 [現行起動経路](audit.md#proto-001006-の実際の入口)

## 状態の所有と接続

`src/game/vsl/` の進行ホストだけがランタイムの確定状態 `RunState` を交換する。ロード、育成、戦闘、イベントは候補を返し、ホストが元の `revision` と入力ロックの所有権を確認して採用する。データローダーは起動時にバリデート済みの `ContentBundle` を提供し、プレイ中は読み取り専用とする。UI は読み取りモデルとコマンドを使う。操作ひとつにつき状態リビジョンを一度増やし、既存 `growth.revision` は育成ドメインの契約に従う。

```mermaid
flowchart LR
    Launch["起動モード"] -->|試作| Legacy["既存探索・試作シーン"]
    Launch -->|品質検証版| Host["進行ホスト"]
    Data["検証済みの定義"] --> Host
    Host --> Runner["イベント実行器"]
    Runner --> Presentation["会話・CG"]
    Runner --> Battle["戦闘アダプター"]
    Battle --> Domain["既存戦闘・育成・装備"]
    Runner -->|完了候補| Host
    Host -->|確定状態| World["マップ・衝突・表示"]
    Host -->|到達済みチェックポイント| Save["専用セーブ"]
    Save -->|検証済み復元候補| Host
```

| 契約 | 交換する値と結果 |
| --- | --- |
| `LaunchOptions` | `{mode, platform}`。起動経路だけを選択し、品質検証版を選んだ場合は専用マニフェストと保存先を決定する。試作のフラグ解釈には既存関数を使う。 |
| `ContentBundle` | `build_id, content_version, entry_checkpoint_id, catalog_ids, maps, events, encounters, dialogues, assets, checkpoints, party_presets, scenario_nodes, flag_defs, rewards`。各参照は起動時に解決し、ロードエラーは `code, path, message`。 |
| `RunState` | `revision, location, checkpoint_id, scenario_node_id, flags, completed_event_ids, claimed_reward_ids, map_deltas, encounter_serial, growth`。`location` は `map_id + position_cell` で表すライブ位置。永続化時には登録済みの `checkpoint_id` の到着位置で置き換える。 |
| `EventTrigger` | `kind, map_id, source_id, cell, map_entry_token`。kind は `interact`、`enter_cell`、`map_entered`。`interact` は `source_id` に配置 ID、`map_entered` は入口スポーン ID を指定する。`enter_cell` は `cell` を発火判定に使い、`source_id` は省略する。 |
| `EventRunner.select(trigger, state, bundle)` | 対象マップ・配置、条件、実行済み、入力ロックを検査し、最大1件のイベント ID を返す。同じ入力が複数候補に一致すれば整数 `priority` の降順、同順位ではイベント ID のコードポイント順。候補判定と開始の間に状態が変わったら再評価する。 |
| `EventRunner.run(event_id, base_revision)` | `run_token` を発行し、順序付きステップをひとつずつ実行。 `completed` は採用候補と次の安全地点、`cancelled` は確定状態から復帰、`failed` は `code/path/message` と安全な再試行手段を返す。勝利が必要なイベントでの逃走は `escaped` と消耗反映の候補を返す。 |
| `WorldView.project(map_id, state, bundle)` | 地形、衝突、スポーン、有効な配置・イベントを含むスナップショット。読み込み、再訪、イベント完了、ロードで再計算し、描画・衝突・発火の入力を同じ世代にそろえる。 |
| `PresentationPort.play(step, run_token, step_index)` | `dialogue_id` または `asset_id` を解決し、`done`、許可されている `cancelled`、または `failed` を通知。完了通知はトークンとステップ番号を照合し、一度だけ受理する。 |
| `BattlePort.begin / finish` | 下節の `BattleRequest` から試作互換のセッションを生成し、正規の `BattleResult` と終了操作を検証して候補を返す。 |
| `SavePort.save / load` | 安全地点の `SaveEnvelope` をスロットに書き、ロードは検証済みの復元候補を返す。成功と失敗の契約は [保存設計](data-save.md#保存プロトコル)。 |

署名は所有境界を示す。初回は信号と検証済みの Dictionary で接続できる。ステップごとに新しい基底クラスや汎用スクリプト実行系を導入する必要はない。

## イベント実行規則

### 発火と進行

- `EventDef` は `id, map_id, trigger, priority, conditions[], repeat, steps[]` を持つ。条件は `scenario_node_is`、`flag_is`、`event_completed`、`reward_unclaimed` の全件一致から始める。キーと値の組を型検証し、文字列の式評価は使わない。
- `repeat` は `once` または `repeatable`。完了した `once` は `completed_event_ids` を参照して除外。再実行可能な会話も同一実行中は一件のみ。自動発火は同じセルへの進入、またはマップ入場につき一回。セルから出るか新しい入場トークンを得たときに再判定し、ロード直後の接触判定は一度移動してから有効にする。保留イベントは `map_entry_token` で照合しマップ変更時に破棄する。
- 同一フレームでは確定済みの遷移直後のマップ入場イベント、接触、明示操作、ランダム遭遇の順で最大一件を開始する。入力中の優先順位はホストが一元管理する。次フレームへ持ち越すのは発行済みの入場トークンに対応する入場イベントだけ。データ検証で自己ループや無条件の入場遷移の循環を拒否する。
- ステップは順序付き。`dialogue(dialogue_id)`、`show_cg(asset_id)`、`battle(encounter_id)`、`set_node(scenario_node_id)`、`set_flag(flag_id, value)`、`set_map_state(map_id, target_id, variant_id)`、`grant_reward(reward_id)`、`join(party_preset_id)`、`travel(map_id, spawn_id)`、`set_checkpoint(checkpoint_id)` に限定する案。 `travel` と安全地点変更は終端で検証し、検証済みの状態が確定した後に地域を表示する。
- 開始時に探索移動・接触・ランダム遭遇・育成・手動保存をロックし、速度をゼロにする。会話／CG／戦闘に入力を渡す。終了時に対象画面を閉じ、移動キーの解放とセルトリガーの再入場を待つ。開始失敗・画面破棄・遅延通知でもロック解除は所有トークンで一度だけ行う。

### 確定境界と二重反映防止

1. 開始前の確定状態から実行中の作業コピーを作り、すべての効果を候補に積む。次のステップは作業コピーを参照できる。
2. 戦闘中の再戦・結果の再送は同じ遭遇を使う。勝利に必要なイベントで逃走を許す場合、逃走は完了と報酬を付けない。前段の演出と効果候補を破棄し、既存の逃走結果から HP/AP・消費品・ゲージだけを開始前状態へ適用できる構成に限定する。編成変更など戦闘結果の適用先を変える効果は、逃走可能な戦闘より前に置かない。敗北時は効果候補を保持したまま再戦するか、破棄してチェックポイントを検証・復元する。
3. 終端で報酬と消費の出入り、編成、遷移先・チェックポイント、投影後のスポーンを全件検証し、`run_token` と元の `revision` に照合して一括交換する。 `once` の完了 ID と一度限りの報酬 ID を同じ交換・同じ保存イメージに含める。`grant_reward` のキーは内容に紐づく安定 ID、固定戦の勝利報酬キーは安定した遭遇配置 ID に紐づける。一度限りの報酬の所属イベントはデータ検証で一意にする。
4. ランダム戦の報酬は遭遇ごとに得られる設計とし、グローバル台帳に繰り返し種別を積み続けない。ライブの `battle_id/attempt/request_id` とイベント所有トークンで適用を一度に限定する。固定戦とランダム戦とも、現セッションで発番済みの最大 `encounter_serial` をロード後も下回らない。ロードしたスナップショットより後の未保存の戦果は状態ごと巻き戻るため、報酬と履歴の片方だけが残ることはない。
5. 最終ステップや保存が失敗したときは区別して扱う。終端検証または戦闘後の表示ステップに失敗したら、作業コピーを保持して失敗ステップから再試行するか、開始前の確定状態に戻る。保存失敗では確定済みの報酬・進行を保ち、同じ保存候補の永続化だけを再試行する。プロセス中断後は最後の可読世代から復元する。イベント途中の作業コピーや battle UI を復元対象に含めない。

ランダム遭遇は同じ戦闘ポートを使う単段の進行として扱える。戦闘に進行イベント固有の ID 群を渡すのはアダプターまで。戦闘ドメインの判定にチャプターやマップ名を渡す必要はない。

## 戦闘、加入、育成・装備の契約

| 操作 | 接続と不変条件 |
| --- | --- |
| 開始要求 | `BattleRequest = {encounter_id, formation_id, origin:{map_id, position_cell}, run_token, growth_revision, battle_id, attempt, battle_seed, loot_seed}`。ホストが `(kind, encounter_id)` と formation を解決して照合する。 `LynxParty.prepare_start` で `BattleStart` v1 と `context/recipients` を生成し、`BattleAttempt.prepare` に rules、開始時点のカタログ、`{map_id, loot_seed}` を渡す。 `BattleStart` v1 は `version,battle_id,attempt,formation_id,party,active_slots,inventory,strength_overrides`。 |
| 戦闘・再戦 | UI とセッション間は既存契約。再戦で `attempt` を増やし、同じ開始値・編成・シード・受取人を使う。 `battle_id` は `encounter-<serial>` の一意値。UI の古い送信元、attempt、追い越された request ID を拒否。敗北の結果を育成に適用しない。 |
| 終了・報酬 | セッションの `get_result()` は `battle_id,attempt,outcome,party_vitals,inventory,rewards,available_actions,lynx`。勝利・逃走の `return` を受け、`GrowthDomain.prepare_battle_return` に凍結した開始コンテキストと結果を渡す。候補の採用タイミングは進行ホストが管理。現行 EXP は控えも含むロスター全員、学習は所持個体、シンクロは開始時リンクを使う。装備ドロップはマップと編成内の敵定義の種類ごとに抽選し、同一敵定義の重複枠は一回。勝利後の全快は既存引数で切替可能なため仕様承認後に設定する。 |
| 初期編成・加入 | 検証版専用の `PartyPreset` から人物定義 ID、安定した個体 ID、リンクス、HP/AP・初期装備、在庫、4枠（空きは `null`）を構成する。 `prepare_join(growth, preset_id, bundle)` はコピーに既存ロスター・所持品を保って追加し、人物／リンクス／装備個体 ID の競合を検査後、`GrowthDomain.validate_state` を通す。加入の自動配置と控えはコンテンツ側が明示し、戦闘開始時には生存者を最低1人選べるようにする。現行 v2 モデルではロスターの各人に専有のリンクスが必要。リンクなし期間を採用する場合はモデルとUIへの影響を別途評価する。 |
| 育成・装備画面 | `get_view()/submit(command)` と `close_requested`。専用ホストで `view_id` と `revision` を照合し、最新画面へ差し替える。保存・イベント・戦闘中は更新を受け付けない。 |

[戦闘開始検証](../../../src/data/battle/battle_validation.gd#L337) [開始アダプター](../../../src/game/battle_integration/lynx_party.gd#L48) [報酬適用](../../../src/domain/lynx/battle_return.gd#L11) [戦利品抽選](../../../src/domain/equipment/loot.gd#L9) [編成とリンク制約](../../../src/data/lynx/growth_state.gd#L187)

### 部位・特殊勝利条件

`enemy_slots[]` の枠ごとに `unit_id` と敵定義があり、独立して行動する複数標的として本体・部位相当を表現できる。各枠は独立 HP／行動順を持ち、現行は敵枠全滅で勝利、EXP は編成の全敵枠の合計。異界場・法則ブレイクはすでにあり、勝ち方を増やせるが勝利条件自体は敵全滅のまま。共有 HP、行動しない破壊対象、部位連動、一定ターン生存・本体のみ撃破などを採用する場合は、編成スキーマ、ターゲット、終了判定、報酬の算定元、UI と回帰 fixture を一緒に設計する。この判断までは既存の全滅型で接続検証できる。 [編成スキーマ](../../../src/data/battle/battle_validation.gd#L200) [標的選択](../../../src/domain/battle/battle_session.gd#L300) [終了と報酬](../../../src/domain/battle/battle_session.gd#L392) [異界場](../../../src/domain/battle/lynx_battle.gd#L161)
