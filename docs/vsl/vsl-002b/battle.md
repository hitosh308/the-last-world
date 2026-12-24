# 戦闘・編成のインターフェース案

戦闘・パーティ接続は VSL-002B-03 が担当する案。先行実装の受入は架空カタログによる接続試験。VSL-004B のアステラ代表区間では承認済みの戦闘条件・数値・素材を使い、入稿は VSL-004B が所有する。 [タスクとファイル所有](delivery.md#タスクとファイル所有) · [品質評価](delivery.md#承認済みコンテンツによる品質評価)

## 開始要求と既存ドメインの利用

`BattlePort.begin(request, frozen_growth, bundle) → {attempt, error}`。探索からのランダム遭遇とイベント内固定戦で入口を共有する。検証版ホストが必要な ID を解決し、試作戦闘のドメインにシナリオ条件を持ち込まずに接続する。

| BattleRequest フィールド | 型と責務 |
| --- | --- |
| `run_token, base_revision, growth_revision` | 所有トークン、RunState の元 revision、開始時の growth revision。開始・終了時に発行元と照合。 |
| `kind, encounter_id, formation_id` | `random\|fixed` と各定義 ID。kind/id の検索結果と編成 ID を照合する。固定戦のみ `fixed_placement_id` を必須とし、イベントと勝利台帳を検査する。 |
| `origin` | `{map_id,position_cell:[number,number],facing}`。戦闘直前の投影と帰還位置を保持。 |
| `battle_id, attempt` | ホストが単調な `encounter_serial` を払い出し、`battle_id = "encounter-" + serial`、初回 attempt は1。設定不良やキャンセル後も発番済みの番号は同じプロセスで再使用しない。 |
| `battle_seed, loot_seed` | 初回に確定する別々の整数シード。loot_seed は既存 Loot の `0..4294967295`。再戦は battle_id と両シードを維持し attempt だけを増やす。 |

1. 照合済みのコンテンツから battle、lynx_rules、growth（専用 equipment を含む）を渡し、`LynxParty.prepare_start` を再利用する。生成される凍結 `BattleStart` v1 は `version,battle_id,attempt,formation_id,party,active_slots,inventory,strength_overrides`。同時に `context` と `recipients`（開始時 revision、所有リンクス、人物とリンクスの組、開始時のネイティブアーツ）を保管する。
2. `BattleAttempt.prepare(start,battle_catalog,battle_seed,{context,rules},... ,{map_id,loot_seed})` が `BattleSession.create_lynx` と戦闘シーンの bind を行う。既存戦闘画面とセッションの `get_snapshot/submit/advance/get_result` を使う。背景・イラスト・効果音は専用アダプターで組み合わせる。開始時に試作専用の攻撃倍率、固定 seed、試作ローダーに含まれる装備初期化を使わない。
3. 通常戦は探索ホスト所有の操作として扱い、固定戦はイベントの作業コピーを開始スナップショットにする。再戦は開始時のコピーから画面とセッションを再作成。発番済みの上限値は `max(既発番, 復元値)` とし、過去セーブを同じプロセスでロードしても新しい遭遇 ID を再利用しない。

[編成アダプター](../../../src/game/battle_integration/lynx_party.gd#L48) · [セッション準備](../../../src/game/battle_integration/battle_attempt.gd#L16) · [入力と結果](../../../src/domain/battle/battle_session.gd) · [先行の戦闘インターフェース](../../battle/proto-003a/interface.md)

## 結果と帰還

`finish(exit_request, source)` の exit_request は現行 `exit_requested` の `{battle_id,attempt,request_id,action}`。source は現在の戦闘画面。ホスト／BattlePort は画面、所有トークン、battle_id、attempt、単調な request_id、同時処理の有無を照合し、採用済みの attempt は拒否する。結果と許可された操作はセッションの `get_result()` から取得する。UI が示した勝敗・報酬を入力として採用しない。

| 結果・操作 | BattlePort の応答と RunHost の適用 |
| --- | --- |
| `victory` + `return` | `GrowthDomain.prepare_battle_return` で消耗・育成・ドロップを含む `GrowthCandidate {state,equipment_drops,error}` を生成。ランダム戦は有効な探索復帰を準備してホストが一括採用。固定戦はイベント候補に積み、`fixed:<fixed_placement_id>` の記録とともにイベント終端で採用。 |
| `escaped` + `return` | セッションが許可する編成だけ逃走可。HP/AP・リンクゲージ・消費品の候補を適用し、EXP・戦利品を付与しない。通常戦は探索へ、固定戦は開始前のイベント状態へ戻す。逃走可能な固定戦は、戦闘より前に編成・装備・在庫・進行・マップを変更する効果を置かない。固定戦完了と報酬台帳は更新しない。 |
| `defeat` + `retry` | その attempt の結果を破棄して再戦。イベントの戦闘前コピーは保持。新しい戦闘画面に切り替えた時点で旧画面の通知を無効化。 |
| `defeat` + `load_checkpoint` | 現行の UI の復旧操作を検証版復旧ポートへ接続し、敗北の結果を成長へ適用せず、セーブ契約の最後の成功地点を状態ごと復元する。復元失敗時は敗北画面で再試行可能。 |
| 古い要求・不正結果・候補生成失敗 | 対応するエラーを画面に reply。現行 UI の `receive_exit_reply` と同じく、表示中の要求 ID だけに応答を適用する。失敗後の確定済み状態の整合を保つ。表示が破棄された場合はイベントの復旧へ返す。 |

`BattleResult` は既存の `{battle_id,attempt,outcome,party_vitals,inventory,rewards,available_actions,lynx}`。返却候補の採用を UI が再送しても、同じ要求を二重に反映しないよう result 採用と適用済み記録を同じホスト更新で処理する。イベント戦の「戦闘画面を閉じる」と「イベント終端で勝利を確定する」は別の時点。後段の演出失敗時は戦闘結果済みの候補を持ち越せる。 [既存の exit 要求](../../../src/game/battle/battle.gd#L213) · [既存の送信元検証](../../../src/game/exploration.gd#L530) · [既存の結果検証](../../../src/domain/lynx/battle_return.gd#L11)

現行の勝利 EXP は控えを含むロスター全員に同額。リンクス学習は開始時の所有個体、シンクロは開始時の組を使う。Loot は出発マップごとに一回と、編成内の異なる敵定義ごとに一回抽選し、装備に安定した個体 ID を付ける。ドメインの回復スイッチは fixture で両方を試し、正式コンテンツの方針を承認後に指定する。装備比較表示・編成操作は既存 Growth UI を `view_id`・育成 revision 付きポートで接続し、他の所有者がロックしている間は変更不可。 [戦利品](../../../src/domain/equipment/loot.gd#L9) · [育成ポート](../../../src/game/battle_integration/growth_port.gd)

## 新規編成と加入

専用の PartyPreset から growth v2 の入力を作る。新規は初期メンバー、在庫、装備、リンクス、4つのスロットを一緒に構成する。加入は既存状態のコピーに加入候補だけを追加し、HP/AP 初期値、空きスロット・控え指定、装備所有、リンクと個体 ID の整合、`GrowthDomain.validate_state` を通す。初期リンクゲージ・学習は0、初期の進化は null、新規組のシンクロは0、習得・継承履歴は空を fixture の開始値とし、正式初期値の追加は承認後にデータへ反映する。

現行制約はメンバーごとに専有するリンクス、4枠（空きは null）、有効な生存戦闘メンバー最低1人。加入候補が既存の使用中スロットや既存人物・リンクス・装備個体 ID と競合する場合はエラーを返す。加入候補の途中で台帳を進めず、イベントの完了時に全体を確定する。リンクなし期間の採用時は既存の戦闘、成長、UI、保存 v2 を一緒に検討する。 [現行の編成とリンク制約](../../../src/data/lynx/growth_state.gd#L187) · [育成の準備処理](../../../src/domain/lynx/growth_domain.gd)

## 部位と特殊ギミック

接続用 fixture では `formations.enemy_slots[]` の `unit_id` ごとに独立する標的を使う。既存ルールで各枠が独立 HP と行動順を持ち、全敵枠撃破で勝利する。異界場・法則ブレイクは既存 lynx_rules と LynxBattle で接続可能。共有 HP、非行動部位、特定標的撃破、ターン生存などが承認された場合は、追加タスクで以下を一緒にレビューする。

- 編成の部位 ID・所属・自動行動・部位連動のデータと、ターゲットへの可視化。
- ドメイン内の終了条件・勝利報酬算定・特殊ギミック。シナリオイベントはセッションから正規化した勝敗を受け取る。
- 戦闘 UI の目標表示と入力、決定論的 fixture と失敗系、既存全滅条件の回帰。

正式ボスの条件・部位の意味・能力値・難度は制作基準の確認待ち。 [編成検証](../../../src/data/battle/battle_validation.gd#L200) · [終了と報酬](../../../src/domain/battle/battle_session.gd#L392) · [異界場](../../../src/domain/battle/lynx_battle.gd#L161)
