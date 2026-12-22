# PROTO-002との接続と後続タスク

## 開始と中断

1. 通常遭遇は現行の `src/game/exploration.gd::_physics_process` で、移動後の距離を `EncounterMeter.advance` に渡し、IDが返った時に `_begin_battle("random", id)` に入る。固定遭遇は `_interact` の `"fixed"` 分岐から `_begin_battle("fixed", event["encounter"])` に入る。
2. 現行の `ExplorationState.begin_battle(kind, encounter_id, position)` が重複と種別を確認し、 `{kind, encounter_id, map_id, position}` を保持する。Dはこの帰還情報を探索側に保ち、Bのカタログから `(kind, encounter_id)` が一意に一致する編成を引く。 `mire_fox`、`reed_wisp`、`shale_bat`、`cave_wisp` は通常、`gate_warden` は固定。資料のカタログは `mire_fox` と `gate_warden` の例を含み、Bの実データは5件を網羅する。
3. Dは `Mode.BATTLE` で探索の移動とイベントを止め、探索シーンを維持したまま戦闘シーンを重ねる。探索側の `_input` とHUDの `primary_pressed` は戦闘中に従来の `_advance_modal` で帰還しないようにし、戦闘UIに入力を渡す。 `_advance_modal` の会話進行は引き続き使用する。
4. Dは探索パーティーのHP/AP・参加編成・所持品から開始データを作る。試作で優先出場者が全員戦闘不能なら、生存同行者を同行者順に最大4人選んで開始枠とする。帰還情報、開始データ、戦闘用シード、探索の更新前状態を試行に紐づけて保持する。Bの `create` 成功後、Cのルートにセッションを注入し、 `exit_requested` を接続してからシーンツリーに追加する。
5. 編成の未対応、データ不正、戦闘シーンの生成失敗時はDが開始を取り消し、通知とログを出す。 `begin_battle` 後の失敗なら `finish_battle` でロックを解放し、保存座標・帰還猶予で探索に戻す。パーティーや所持品の変更は一切発生させない。

## 結果と帰還

- **勝利／逃走**。Cの結果画面で `return` が選ばれた時点で、Dが現在のシーンと `(battle_id, attempt)` を照合し、実セッションから終了結果を取得する。同行者・在庫のキーと値を確認し、HP/AP・在庫・EXPを新しい探索状態に組み立ててからまとめて1回だけ反映する。処理中・反映済みの通知は無視する。探索状態の検証に失敗した場合は未適用のまま結果画面に残して理由を表示する。試作では帰還時の自動回復やレベルアップによる能力値の更新を行わない。次の戦闘は確定した残HP/AP・在庫を開始値に使う。
- **帰還処理**。Dは通知を切断してから戦闘シーンを取り外し、 `ExplorationState.finish_battle()` を1回呼ぶ。現行の `_place_player(result["position"])`、 `_meter.reset(_map["random"], float(_world["return_grace"]))`、 `_resume_exploration()` の経路を使う。探索モードが復帰し、144 pxの実移動による猶予と、移動キーを離すまでの入力抑止が機能する。宝箱・地域解放を保持し、固定遭遇は再調査できる試作の挙動を引き継ぐ。
- **敗北からリトライ**。同じ `battle_id`、増加した `attempt`、変更前の開始データと同じ戦闘用シードでBのセッションを作り、成功後にCのシーンを交換する。出場編成、全同行者のHP/AP、アイテム、敵初期状態を復元し、ラウンド・防御・行動列も新規生成。 `finish_battle` を呼ばず帰還情報を維持する。生成の失敗時は敗北画面を保持し、同じ選択肢を再度使える。
- **敗北からセーブ地点へ再開**。Dの探索側にチェックポイント読込口を置き、試作では起動時のメモリ内チェックポイント（地域・出現地点、同行者のHP/AP・編成・EXP、在庫、宝箱、地域解放）を渡す。復元先を検証してから戦闘を閉じ、 `finish_battle` でロックを解放してチェックポイントの状態と地域を復元し、地域到着の猶予で探索を再開する。読込不能時は理由を表示して敗北画面を保持する。PROTO-006が将来の永続チェックポイントの供給を担当する。

## 変更パスと完了条件

各行の許可範囲に新規の `.uid` や素材のインポート設定を含める。明記された範囲外は各タスクの変更対象外。共通仕様は本ディレクトリでレビューし、後続チケットで単独変更しない。

| タスク | 変更できるパス | 変更対象外の主なパス・機能 | 依存と個別の完了条件 |
| --- | --- | --- | --- |
| 003B 戦闘ドメイン | `src/domain/battle/**`、`src/data/battle/**`、`data/battle/**`、`tests/battle/domain/**` | C/Dの全パス、探索シーン・データ、既存ランナー、project・Web・CI設定 | Aの契約から独立実装。v1の実セッションと定義ローダー、試遊2人、5遭遇と4枠用テスト、単体テスト用エントリー `res://tests/battle/domain/run.gd` を提供。B01〜B09合格 |
| 003C 戦闘シーン・UI | `scenes/battle/**`、`src/game/battle/**`、`src/view/battle/**`、`assets/battle/**`、`tests/battle/ui/**` | B/Dの全パス、PROTO-002の入力・HUD・探索シーン、既存ランナー、project・Web・CI設定 | Aの契約から独立実装。v1の型に沿う表示・入力・イベント再生、本番シーンの注入口、モック試遊シーン `res://tests/battle/ui/mock_battle.tscn` とC01〜C03の確認手順を提供 |
| 003D 探索接続・検証 | `src/game/battle_integration/**`、`src/game/exploration.gd`、`src/domain/exploration_state.gd`、`scenes/exploration.tscn`、`tests/battle/integration/**`、`tests/run.gd`、`tests/exploration.gd`、`scripts/check.sh`、`scripts/check.ps1`、`scripts/browser/**`、`export_presets.cfg`、`.github/workflows/proto-002.yml`、`README.md` | B/Cの全パス、`project.godot`、`data/exploration.json`、PROTO-001のゲーム本体。既存検証の削除・弱体化 | Aで接続と共通基盤の設計を進め、実結合はB/C成果物に依存。自動テスト起動とWebパックに実データを接続し、D01〜D04と既存回帰に合格 |

Cで仮素材を追加するときは公開可能なオリジナル素材を基本とし、第三者素材を使用した場合はライセンスを `assets/battle/` に記録する。

## 実装とマージの順序

- Aのレビューで交換形式、キー、状態、ファイル所有を固定する。B/Cは同じAのコミットから別ブランチで開始する。Bの単体ランナーは共通ランナーを編集せず `--headless --path . --script res://tests/battle/domain/run.gd` で実行する。
- Cはドメインスクリプト・データ・クラス名の `preload` を持たない `RefCounted` のモックを使う。試遊シーンから本番シーンをインスタンス化し、 `bind_session` で差し込む。 `--path . res://tests/battle/ui/mock_battle.tscn` で起動する。 `advance` と `submit` は [サンプル](samples/session.json) と同じ交換値で、入力一致・拒否時の状態保持を確認し、事前に用意した次の応答を返す。Bの計算式をモックに再実装する必要はない。
- Cのモックシナリオでは2人編成と4枠、単体・全体・無対象選択、AP不足、空在庫、交代、待機、ミス・戦闘不能・緊急参戦、勝利・逃走・敗北、古い要求への再描画を用意する。リトライとチェックポイントはモックのホストで通知と画面の交換を検証する。
- B/Cは任意順で統合できる。Dは両方の実装が揃った時点で生成・注入・通知を結合する。既存の `export_presets.cfg` のJSON同梱設定で `data/battle/*.json` がWebパックに含まれることを確認し、必要な設定をDで調整する。Webパックは本番戦闘を探索から起動し、テスト用モックやドキュメントには依存しない。
