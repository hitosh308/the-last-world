# 起動・進行・イベントのインターフェース案

共通基盤は VSL-002B-01、探索・イベントは VSL-002B-02 が担当する案。起動入口とルートシーンの配線は VSL-002B-01 の所有とし、VSL-002B-06 がビルドで技術接続を検証する。アステラの正式な進行データと試遊評価は VSL-004B の範囲。 [タスクとファイル所有](delivery.md#タスクとファイル所有)

## 起動

| 項目 | 契約案 |
| --- | --- |
| 固定識別子 | `mode = build_id = "vsl"`。配布互換キーをタスク番号やコンテンツ版から独立させる。manifest と保存形式で同じ build_id を確認する。 [保存領域と版](save.md#保存領域と版) |
| ネイティブ | 開発は `godot --path . -- --mode=vsl`。Windows 配布バイナリも `-- --mode=vsl` を user args として受ける。 |
| Web | 従来の Web 配布物と同じ入口に `index.html?mode=vsl`。HTTP(S) で配信し、`URLSearchParams.getAll("mode")` で判定。外付け保存ブリッジは後段で初期化する。 |
| 明示選択 | ネイティブは `OS.get_cmdline_user_args()`。単一の既知モードで専用シーンへ進む。検証版指定と `prototype`、`demo`、`design`、`exploration_art`、`battle_fx` が併記された場合や、検証版を含む複数の mode 指定は `invalid_launch_options`。引数／クエリのキーの存在で判定する。その他の mode 値・指定なしは既存の解釈に従う。 |
| 入口と遷移 | `src/game/exploration.gd::_ready` の冒頭で専用 `launch.gd` に判定を委譲し、`res://scenes/vsl/exploration.tscn` に遅延遷移して return。遷移失敗は入力を止めてエラー表示。既存の主シーン、001 直接起動、`prototype_override` に依存する回帰 fixture と VSL-003 のオプションを維持する。 |
| 専用初期化 | `LaunchOptions {mode, platform:"native"\|"web"}` を渡し、専用シーンで manifest→カタログ→参照・素材→依存ポート→タイトル画面の順に準備。タイトルは新規開始とロード。新規は初期プリセットと entry checkpoint を検証し、画面準備後に状態を確定する。タイトル表示や新規開始だけで既存枠を上書きしない。 |
| 起動障害 | manifest・必須データ・必須素材のエラー時はエラー詳細と終了／再試行を表示し、探索・保存を無効化。保存層だけの初期化失敗時は保存不可を明示して、新規開始でメモリ内のプレイを許す。 |

既存入口は `project.godot` の `scenes/exploration.tscn` と PS／VS Code の引数契約。直接シーンを指定する001は従来の起動を継続。Web の JSON と外付け JS は配布物で照合する。 [起動分岐](../../../src/game/exploration.gd#L80) · [現行引数](../../../src/game/exploration.gd#L159) · [主シーン](../../../project.godot#L8) · [VSL-003](../vsl-003/README.md)

## 状態とポート

公開境界は GDScript の検証済み Dictionary と信号で表現できる。サービス間で渡す状態は読み取り用コピーまたは読み取り専用アクセスとし、戻り値の `error` は成功時 `null`、失敗時 `{code:String,path:String,message:String}`。セーブは専用の状態コードを使う。

| 値／ポート | 呼び出しと責務 |
| --- | --- |
| `ContentBundle` | `ContentLoader.load(path) → {bundle,error}`。manifest の識別子、版、初期地点・編成、全テーブル、正規化済みカタログを ID 索引にする。1プレイ中は固定。 [入稿契約](data-schema.md) |
| `RunState` | `{revision, location:{map_id,position_cell:[number,number],facing}, checkpoint_id, scenario_node_id, flags, completed_event_ids, claimed_reward_ids, map_deltas, encounter_serial, growth}`。位置はライブ連続セル座標、永続化は保存契約の安全地点。完了・報酬 ID は集合、`growth` は既存 v2。 |
| `RunHost` | `commit(base_revision, owner_token, candidate) → Result`。状態交換はこのホストのみ。トークン、元 revision、投影先、全参照を検証し、準備済みの画面と衝突を同じ世代で切り替える。イベント、編成更新、ロードなどの意味的な更新ごとに revision を一度進める。移動中の座標更新だけで永続履歴を進めない。ロードはセッションの live revision を単調に保つ。 |
| `WorldProjection` | `project(map_id,state,bundle) → {map, terrain_layers, collision, spawns, placements, interaction_targets, error}`。配置の表示・衝突・発火の利用可否とスポーンの通行可否は同じ投影に従う。UI はマップ座標を変換して表示する。 |
| `EventRunner` | `select(trigger,state,bundle) → event_id\|null`、`run(event_id,base_revision,run_token) → EventReply`。ホストが開始直前に再評価してロックを発行。返却は `{status:"completed"\|"escaped"\|"restore_requested"\|"cancelled"\|"failed", run_token, base_revision, candidate?, error?}`。`completed/escaped` は候補必須、`failed` はエラー必須。 |
| `PresentationPort` | `play(step,run_token,step_index)` → 完了信号 `{status:"done"\|"cancelled"\|"failed",run_token,step_index,error?}`。キャンセルが許されるときだけ `cancelled`。ホストが閉じるときは `cancel(run_token)` を呼ぶ。 [演出](art.md) |
| `BattlePort` | `begin(request, frozen_growth, bundle)` と `finish(exit_request, source)`。正規結果を読み、戦闘前コピーから候補を生成。 [戦闘](battle.md) |
| `PartyService` | `prepare_initial(preset_id,bundle)`、`prepare_join(growth,preset_id,bundle)` は `{state,error}`。育成 UI の `get_view/submit` は現在の `view_id` と育成 revision を照合。 |
| `SavePort` | `save(slot,captured,expected,save_token)`、`load(slot)` は保存完了／検証済み復元候補を返す。 [永続化](save.md) |

ロックは RunHost が所有する。探索、イベント、単独遭遇、育成 UI、保存／ロード、復旧のうち一つだけが操作を受け付ける。多段イベントが演出・戦闘へ入力を委譲しても、所有トークンはイベントのまま。読み込みや画面破棄で世代を変え、旧シーンと旧コールバックを失効させる。トークンはモード付きの実行時 ID で、保存対象から除く。

## 発火と順序

`EventTrigger` の共通項目は `{kind,map_id,map_entry_token}`。操作は `interact + source_id`（配置 ID）、接触は `enter_cell + cell:[int,int]`、入場は `map_entered + source_id`（到着スポーン ID）。入場トークンは遷移確定とロードで更新する。同一フレームに複数が届く場合は、確定済みの入場 → 接触 → 明示操作 → ランダム遭遇の順で一件だけ開始する。操作候補の近傍が同距離なら配置 ID 順で選ぶ。同じ発火に一致したイベントは `priority` 降順、同順位ならイベント ID の ASCII 昇順で選ぶ。 [先行案](../vsl-002a/contracts.md#発火と進行) · [現行近傍検索](../../../src/game/exploration.gd#L403)

- 条件リストは全件一致。完了済みの `once`、現在の投影で無効な配置、古い入場トークン、ロック中の入力は候補から外す。自動発火は新規の入場トークンまたはセル進入ごとに一度。失敗後の自動ループを防ぎ、再試行は復旧画面または明示的な再入場で行う。
- 入場は初回開始と確定した移動で発火し得る。ロードと敗北復旧のスポーンは描画・衝突・入力を先に復元し、その配置に対する入場／接触は発火させない。移動後の新しい接触から有効化する。押しっぱなしの操作キーは解放を待って再開する。
- 移動と遭遇距離には実際の移動量を使う。入力ロック時に速度をゼロに設定し、接触・ランダム遭遇・育成・手動保存を止める。競合で開始できなかったランダム遭遇はそのフレームで起動せず、進行の確定後に検証済みの探索位置で猶予を再設定する。 [現行の移動と遭遇猶予](../../../src/game/exploration.gd#L260)

## ステップと確定

| ステップ `kind` | 引数と効果 |
| --- | --- |
| `dialogue` | `dialogue_id`、省略可の `allow_cancel`（既定 false）。最後のページで一度だけ完了。 |
| `show_cg` | `asset_id:CG`、省略可の `allow_cancel`（既定 false）。確認入力まで待つ。 |
| `play_effect` | `cue_id` と省略可の `target_placement_id`。登録された演出だけを実行し、終端を待つ。 |
| `battle` | `encounter_id`、`fixed_placement_id`。1イベントに最大1戦。勝利で次のステップ。逃走・敗北は [戦闘の結果契約](battle.md#結果と帰還) に従う。 |
| `set_node`、`set_flag` | 順に `scenario_node_id`、`flag_id + value`。条件判定に使う作業コピーを更新。 |
| `set_map_state` | `map_id,target_id,variant_id`。NPC の表示・接触・衝突の変化や開錠・開封に共用。指定した既定 variant へ戻すたびに保存上の差分エントリを除去。 |
| `join` | `party_preset_id`。既存個体・編成・装備を保った候補を検証して更新。 |
| `grant_reward` | `reward_id`。アイテム・装備を追加し、同じ候補に取得記録を追加。既に台帳にある ID は付与済みとして扱い、数量を変えない。 |
| `travel` | `map_id,spawn_id`。終了時に表示・衝突を準備して着地。1イベントに最大1個、最後または `set_checkpoint` の直前。 |
| `set_checkpoint` | `checkpoint_id`。最終ステップに最大1個。作業コピーの到着地点・条件を検証し、確定後に地点の設定に沿って保存を要求する。 |

1. 実行器は開始前状態から作業コピーを作り、順序どおり一段ずつ進む。演出と戦闘の応答は、所有トークン、ステップ番号、通知送信元を照合して一度だけ受理する。遅延通知や二重終了を受理しても次のステップを二度起動しないよう、受理済み番号を進めてから遷移する。
2. `once` の完了 ID、固定戦勝利キー `fixed:<fixed_placement_id>`、付与報酬 ID、進行・育成・マップ差分は同じ候補に積む。終端でこの候補を使って安全地点の条件、スポーン、投影、育成状態、報酬履歴、ID 参照を全件検証する。RunHost が元 revision と所有権を照合し、状態と投影を一括で交換する。別マップの入場発火はこの交換後に評価する。
3. イベント失敗は現在のステップ開始前の候補とカーソルを保持する。UI や読み込みだけの失敗はそのステップから再試行できる。復旧画面のキャンセルは候補を破棄して開始前に戻す。準備できないマップへの遷移や所有権の喪失は候補を採用せず、確定済みの画面と状態を復元する。コンポーネント破棄・タイムアウト・明示キャンセルは所有トークンで閉じ、すべての終了経路でロックを一度だけ解放する。編成・進行・報酬の一部だけを反映する経路を作らない。
4. 確定後の保存失敗は同じスナップショットの永続化を再試行する。プロセス中断後は最後の可読世代を復元する。すでに確定したイベントを再実行して保存を補う処理は設けない。 [保存](save.md)

`repeatable` は会話／CG／演出のみの案。固定戦・一度限りの付与を含むイベントは `once` とし、固定配置キーと報酬 ID の所属は一意にする。ランダム戦はイベントデータのステップから独立した単段進行で、ライブの戦闘 ID・attempt・要求番号で重複を防ぐ。条件とステップは型付きの既知タグだけを実行し、シナリオ定義には任意のスクリプトや式を埋め込まない。 [坑道試作の切断点](../vsl-002a/audit.md#坑道固有処理と切断点)
