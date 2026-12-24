# VSL-002B-02 探索とイベント

基準 SHA は `cfcf692c400baced2e68ebbd717daa9993d69fb8`。着手時のリモート main と一致し、PR #34 のマージと main CI #94 の成功を確認した。開発と検証は既設の Godot `4.8.stable.official.6b1d9928d`、GDScript、Compatibility を使用した。 [PR #34](https://github.com/hitosh308/the-last-world/pull/34) · [main CI #94](https://github.com/hitosh308/the-last-world/actions/runs/51524610306)

## 担当ファイル

| ファイル | 責務 |
| --- | --- |
| `src/game/vsl/world_projection.gd` | マップと差分から地形、衝突、スポーン、配置、操作対象を投影。着地検証を提供。 |
| `src/game/vsl/exploration_controller.gd` | 実移動と衝突、近傍操作、発火の競合、入場とロードの抑制、遭遇距離。 |
| `src/domain/vsl/event_rules.gd` | イベントの並び順、近傍の同距離判定、差分、報酬とチェックポイントの規則。 |
| `src/game/vsl/event_runner.gd` | ステップ、作業コピー、ポート連携、戦闘帰還、イベント確定と自動保存要求。 |
| `src/view/vsl/world_view.gd` と `scenes/vsl/world/technical_world.{gd,tscn}` | 描画とカメラ追従。共通 mock を用いた技術検証用シーン。 |
| `tests/vsl/events/{run,fixture}.gd` と `fixtures/*.json` | 独立テストと CG・演出の追加データ。元の共通 manifest でも NPC イベントを実行する。 |
| 本資料と各 GDScript の `.gd.uid` | 接続手順と Godot リソース識別子。 |

## 接続手順

1. VSL-002B-01 のルートで `ContentLoader.load(manifest_path)` を呼び、結果の bundle から `var world := WorldProjection.new()`、`var host := RunHost.new(bundle, world)` を作る。 `host.initialize(party)` の成功後に `EventRunner.new(host, bundle, party, presentation, battle, save, world)` と探索コンポーネントを作る。
2. `runner.remember_recovery(host.snapshot())` で初回の復旧画像を保持する。ロードや別経路の手動保存が成功した場合も、コミット後の確認済み画像を渡す。事前に確認したスロットと期待値を `runner.configure_autosave(slot, expected)` に渡す。
3. `controller.world_changed(frame)` を `WorldView.show_world`、`controller.position_changed(location, nearby_id)` を `WorldView.show_position` につなぎ、`controller.configure(host, runner, bundle, restored)` を呼ぶ。新規開始は `restored=false`、構成時点ですでにロード済みなら `true`。以後はホストの確定通知を監視する。ボタン割り当てを独自に行う場合は `automatic_input=false` にし、毎フレーム `tick(cardinal_direction, distance_cells, interaction_down)` を呼ぶ。
4. `runner.start(trigger)` で発火選択、開始直前の再評価、ロック取得、契約の `run(event_id, base_revision, run_token)` と終端応答の検証を実行する。戻り値はそのフレームでの開始可否。 `runner.finished(reply)` はホストでの採否が確定した時点で発行する。NPC などの配置座標は `host.projection()`、プレイヤー位置は `host.snapshot().location` を参照する。
5. `runner.step_failed(error)` に復旧操作を接続する。 `retry_step(replacement)` は失敗したステップから進める。演出の再試行では新しい `PresentationPort` インスタンスを渡す。 `cancel()` で候補を破棄する。コントローラーがシーンから外れると `shutdown()` が呼ばれる。コントローラーを使わない場合は同等の周期で `poll()` を呼び、破棄前に `shutdown()` を呼ぶ。
6. 実 BattlePort を渡すと、発番・ホストの `battle` 通知・画面への応答をポートが担当する。 `battle_started(request, attempt)` を購読するルートが `attempt.scene` を表示し、再戦時はポートが返す新しい画面を表示する。ランナーが `exit_requested` を購読し、独自の画面で明示的に通知する場合は `runner.battle_exit(request, screen)` を使う。固定勝利はイベント候補に記録してから、通常戦と固定戦の逃走・復旧は RunHost で確定してから `complete_exit` を呼ぶ。復旧コミットが失敗した場合は元の種類のロックを取り直し、同じ敗北画面から再試行できる。既存の共通 mock は従来の `begin/finish` で接続する。 [戦闘・パーティ接続](https://github.com/hitosh308/the-last-world/blob/b360139440a4efdc2af48b9083014911a64bcc02/docs/vsl/vsl-002b-03/README.md)
7. `runner.save_finished(reply)` で保存結果を表示する。 `retry_autosave()` は書き込み失敗が確定している場合に同じ画像を再送し、結果が未確認なら再読込だけを要求する。照合で `retryable` が返った後の明示操作で、元の CAS 期待値と同じ画像を再送する。保存成功後の CAS 期待値は次回の確定前に `configure_autosave` で更新するか、アダプターの保存・照合応答の `expected` で更新する。

## 自動保存が未確認のとき

`configure_autosave(slot, expected, reconcile)` の任意の `reconcile` に、VSL-002B-04 の読み取り専用処理を渡す。引数は `(slot, write_token)`。 `write_token` は応答を確認できなかった `SavePort.save` に渡した値と同じ。アダプターは保存開始時に、トークンに対応する CAS 期待ペアと試行した置換ペアを保持する。保存先を再読込し、`primary` と `backup` の生の組を完全一致で比較する。情報や再読込結果が不確定なら `unconfirmed` を返す。通常ロードで得る復元候補や世代だけではこの照合に必要な情報を取得できない。 [保存契約](../vsl-002b/save.md#書き込み競合復元)

| アダプターの照合結果 | `save_finished` と EventRunner の処理 |
| --- | --- |
| 試行した置換ペアと一致 | `{status: "saved", generation, expected?, error: null}`。捕捉済み画像を復旧先へ採用する。 |
| 元の CAS 期待ペアと一致 | `{status: "retryable", error: null}`。次の明示操作で同じ画像・期待値を新しいトークンで再送できる。 |
| どちらとも異なる | `{status: "concurrent_write", error}`。当該要求を終了する。 |
| 読込失敗・期限切れ・照合不能 | `{status: "unconfirmed", error}`。確定済み進行と最後の成功画像を保持し、明示操作で照合だけを再試行できる。 |

書き込み期限切れや `SavePort.save` からの `unconfirmed` は、アダプターがあれば一度自動で照合する。照合にも期限があり、直列化・期限後の応答の失効・復旧画像の採用は VSL-002B-02 が担当する。アダプターが未接続のときは未確認のまま書き込みを止める。 `retryable` は EventRunner の通知状態で、共通 SavePort のステータス一覧はそのまま使用する。

実ストレージの元ペア・置換ペアの保持、再読込と比較、続く書き込み時の CAS は VSL-002B-04 の担当。後続統合で、旧要求の応答消失後のトークン保持、再読込と再送の間の他タブ更新、再送時にすでに置換ペアが反映されている場合、ネイティブと Web の期限処理を照合する。このタスクでは生のペアを模した mock で検証する。

## 設計との差異と統合時の確認

- 全距離は論理セル単位。検証画面は可変の表示セルサイズと仮図形を使う。出口・スポーンの接地は、足元をセル中心に置き、投影済みグリッドに収まることを確認する。プレイヤー半径、正式素材、最終表示倍率は VSL-004 系の実測で決める。
- 遭遇確率は区間ごとの独立試行と同じ分布を使い、フレーム内で跨いだ区間をまとめて抽選する。基盤が許容する極小の正の区間でも処理時間が区間数に比例しない。既存試作の乱数の消費順とは一致しない。
- 自動遷移の連鎖中は訪問済みのマップ／スポーンへの同じ連鎖からの再自動発火を抑制する。実移動または明示操作で連鎖を解除する。外部ロードおよび敗北復旧では、そのスポーンでの入場・接触発火を抑える。
- チェックポイントの条件と着地点はイベントの作業コピーで評価する。自動保存には、コミットで採用した revision・位置・状態と遭遇の高水位を使用する。保存失敗後も進行を維持し、保存の再試行にイベントを使わない。
- 敗北復旧では、同じ投影器で事前確認してから復旧用の所有権に移す。事前確認の失敗は現在の所有権で応答する。移し替え後のコミット失敗では新しいトークンで敗北画面の通知を再登録する。前回成功画像の取得元は実セーブとの統合時に照合する。

### 共通契約への変更提案

- 演出の同じステップを同一ポートで再試行し、初回の遅延通知が到着すると、現行の `run_token + step_index + source` は再試行の完了と区別できない。 `play` と `finished` に試行ごとの識別子を追加する案を VSL-002B-01／05 へ引き継ぐ。現行実装では再試行ごとに別インスタンスを要求する。
- 実 BattlePort の発番・終了 API は PR #36 の契約を使用する。将来これらを共通インターフェースに追加するときは、既存 mock の互換経路とあわせて見直す。
- VSL-002B-04 と確認済みの CAS 期待値および照合アダプターの接続を確認する。VSL-002B-06 が新規ランナーを CI に登録し、実ポート、実 Web の起動・入力、正式入稿前の PCK 同梱範囲を検証する。

## 検証コマンド

```sh
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path . --script res://tests/vsl/events/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/run.gd
"$GODOT_BIN" --path . res://scenes/vsl/world/technical_world.tscn
./scripts/check.sh
./scripts/check.sh web
```

技術検証シーンは矢印キーで移動、Enter で操作と演出完了、Esc で中断。戦闘 mock は V で勝利、E で逃走（許可された編成）、R で再戦、L で復旧。演出の失敗時に R で該当ステップを再試行する。起動用のデータと mock はテスト領域のリソースを使う。

PR #36 の実ポートとの接続検証は、PR #35 のソースと PR #36 の担当ファイルを一時プロジェクトに展開し、`tests/vsl/battle/runner_contract.gd` を実行する。PR #35 のソースには接続修正が含まれるため、提案パッチの再適用は不要。 [一時プロジェクトの作成手順](https://github.com/hitosh308/the-last-world/blob/b360139440a4efdc2af48b9083014911a64bcc02/docs/vsl/vsl-002b-03/README.md#検証)
