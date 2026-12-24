# VSL-002B-03 戦闘・パーティ接続

基準は `cfcf692c400baced2e68ebbd717daa9993d69fb8`。着手時の main と一致し、基盤 PR #34 のマージと main CI #94 の成功を確認した。検証には既設の Godot `4.8.stable.official.6b1d9928d` と Compatibility を使用した。 [基盤 PR #34](https://github.com/hitosh308/the-last-world/pull/34) · [main CI #94](https://github.com/hitosh308/the-last-world/actions/runs/51524610306)

| ファイル | 責務 |
| --- | --- |
| `src/game/vsl/battle_port.gd` | 発番の受け取り、開始要求・画面通知の照合、戦闘の準備、再戦、帰還候補と復旧要求 |
| `src/game/vsl/party_service.gd` | 共通 PartyService、育成ビュー、RunHost による編集の確定 |
| `src/domain/vsl/party_join.gd` | 初期 growth v2 と加入候補の構築・検証 |
| `tests/vsl/battle/{run,fixture}.gd` | 独立テストと追加 fixture |
| 各 GDScript の `.gd.uid` | Godot のリソース識別子 |

## 初期化と探索からの接続

ContentLoader の読み取り専用 bundle を使い、各 RunHost に BattlePort と PartyService を一つずつ作る。両方にホストと同じ bundle を渡す。`BattlePort.new(host, bundle, recover_on_victory = false)` の第3引数は既存ドメインの勝利時回復を切り替える。正式データでの選択は後続で決める。

1. `PartyService.new(host, bundle)` を作成し、`host.initialize(party)` で初期配置と growth を一括確定する。`prepare_initial(preset_id, bundle)` と `prepare_join(growth, preset_id, bundle)` は `{state,error}` を返す。イベントの加入ステップは作業コピーの `growth` を加入候補で置き換える。
2. 通常戦は所有者 `battle`、固定戦は実行中の `event` の `base_revision` と `run_token` を使う。`battle.reserve_encounter(base_revision, run_token)` から `{battle_id, encounter_serial, error}` を受け取る。この呼び出しが RunHost に発番を委譲し、発番を所有トークンと対応づける。同じポートでは一つの操作で一戦を開始できる。
3. 共通の BattleRequest を作る。初回の `attempt` は1。`origin` はライブの `location`。`battle_seed` と `loot_seed` は独立した整数入力で、後者は `0..4294967295`。通常戦は出発マップの遭遇表にあり、固定戦はそのマップのイベントの未勝利 battle ステップに対応する必要がある。固定戦は `fixed_placement_id` を指定する。通常戦はこのキーを省略する。
4. `battle.begin(request, frozen_growth, bundle) → {attempt,error}` を呼ぶ。通常戦ではライブのコピー、固定戦ではイベントの作業コピーの growth を渡す。成功すると既存画面に BattleSession が bind 済み。呼び出し元が `attempt.scene` を戦闘レイヤーへ追加する。失敗時は診断を表示し、同じ操作で開始条件を修正するか、所有者がロックを解放する。

`LynxParty.prepare_start` で編成・基礎能力・開始時のアーツと報酬対象を凍結し、`BattleAttempt.prepare` から `BattleSession.create_lynx` を呼ぶ。戦闘と戦利品の抽選はそれぞれの seed を使用する。 [共通戦闘契約](../vsl-002b/battle.md) · [既存 BattleSession の契約](../../battle/proto-003a/interface.md)

## 終了、確定、復旧

既存画面の `exit_requested` は BattlePort が購読する。所有者は `battle.exit_prepared(transition, source)` を購読し、下表の処理を行う。画面を別の仕組みで駆動する場合は `finish(exit_request, source)` を直接呼び、その戻り値を処理できる。接続方式はどちらかを選ぶ。信号で受け取る `transition` には元の `exit_request` が含まれる。要求に対する失敗はポートから既存画面へ返す。

| `transition.status` | 所有者の処理 |
| --- | --- |
| `victory` / `escaped`、通常戦 | `transition.candidate.state` を開始時 RunState の `growth` に、`encounter_serial` を同名フィールドに入れて RunHost で確定する。続けて `complete_exit(exit_request, source, commit_reply.error)` を呼ぶ。確定後の保存を再試行する際は同じ確定スナップショットを使う。 |
| `victory`、固定戦 | `candidate.state` をイベント候補に保持し、`complete_exit(exit_request, source)` で戦闘画面を閉じる。演出が失敗した場合は、この候補を保持して当該ステップから再開する。イベント終端で `fixed:<fixed_placement_id>`、完了 ID、報酬台帳と一緒に確定する。 |
| `escaped`、固定戦 | イベント開始時 RunState に `candidate.state` と発番値を入れ、戦闘画面へ `complete_exit` で応答してから確定する。イベント完了と勝利の台帳は書き込まない。 |
| `retry` | 敗北した画面への応答と旧画面の無効化はポートが行う。呼び出し元は `transition.attempt.scene` を戦闘レイヤーへ追加する。開始時の状態・ID・両 seed を維持し、attempt を1増やす。 |
| `restore_requested` | 所有者が復旧先を準備し、戦闘またはイベントの所有権を解放して `recovery` を取得し、RunHost で復旧候補を確定する。確定後に `complete_exit(exit_request, source)` を呼ぶ。準備失敗で旧所有権を維持した場合は同じ呼び出しにエラーを渡す。所有権の切り替え後に復旧が失敗した場合は `recovery` を解放し、元の種類の所有権を同じ base revision で取得して、`complete_exit(exit_request, source, error, new_run_token)` を呼ぶ。固定戦の実行器は保持した作業コピーを新トークンに結び直し、必要な通知を再登録する。 |

`GrowthDomain.prepare_battle_return` が HP/AP・在庫・ゲージと勝利報酬を生成する。既存の Loot が出発マップと相異なる敵定義を抽選し、同じ遭遇 ID と seed から同じ戦利品個体を返す。逃走時の候補に EXP、学習、シンクロ、装備ドロップは含まれない。戦闘の描画・入力・再生は既存の技術検証画面を使用する。

戦闘中は RunHost の `battle` 通知チャネルをポートが所有する。ポートが画面・戦闘 ID・attempt・単調な要求番号を照合し、RunHost が操作トークンを照合する。同じ要求は一度だけ受理する。帰還候補または復旧要求を処理中の画面は応答まで待機する。破棄・タイムアウト時は `battle.cancel(run_token)` とホストの `release` を使う。マウント中の画面が外部から外された場合は `interrupted(run_token)` を受けて、所有者がイベントの復旧またはロック解放を行う。 [操作所有権](../vsl-002b-01/README.md#進行ホストの使い方) · [復旧契約](../vsl-002b/save.md#書き込み競合復元)

## 育成と編成

既存の Growth UI に接続する場合は `bind_growth_port(party)` を使う。`get_view()` は既存 GrowthView、`submit(command)` は `{ok,view,error}`。編成・リンクス・装備・アーツの操作は既存 GrowthDomain のコマンドを渡す。自分の編集で現在のビューの育成 revision を更新し、他の操作が RunState を確定すると次のビュー取得で `view_id` を更新する。UI を閉じるときに `party.close_view()` を呼ぶ。戦闘、イベント、保存などのロック中はビューが読み取り専用になり、`submit` は `operation_locked` を返す。

PartyPreset の変換は共通基盤と同じ growth v2 形式を使う。加入は既存メンバー・所有リンクス・装備個体・在庫・育成履歴をコピーし、プリセットの個体と在庫を追加する。占有済みの枠、重複 ID、装備の所有、リンクの専有、HP/AP と生存戦闘枠を検証する。 [PartyPreset スキーマ](../vsl-002b/data-schema.md#遭遇装備カタログ)

## 既存ドメインの制約と統合時の確認

- 開始時の全戦闘枠が KO になり、控えの自動増援が勝つと、既存 BattleResult に終了時の編成枠がなく、回復スイッチがオフの候補は RunState の生存戦闘枠の条件を満たせない。追加 fixture では HP 1 のナギだけを戦闘枠、イトを控えにし、ナギが防御後に KO、増援のイトがアーツで勝利する。BattlePort は `result_apply_failed` を返すため、ランダム戦では所有者が操作を中断できる。自動増援後の編成を永続化するか、帰還専用の補充規則を設けるかは戦闘・育成・保存の共通レビューで決める。
- RunHost の現行 API には発番と所有権の対応を後から検証する手段がないため、本実装は BattlePort の `reserve_encounter` を経由する。共通基盤に型付きの所有権照会または発番レシート検証を追加すると、トークン文字列の種類判定を置き換えられる。所有権を移したあとの復旧失敗には、現行 API のまま新トークンで画面を再開できる。
- 共有起動ルートへの配線、探索／イベント実行器、実際の専用セーブ、正式素材・能力値・UI は各担当で接続する。VSL-002B-06 は独立テストの CI 組み込み、実 Web ビルドへの VSL データ同梱、実際の復旧・保存との統合を引き継ぐ。 [責任分界](../vsl-002b/delivery.md#タスクとファイル所有)

## 検証

```sh
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path . --script res://tests/vsl/battle/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx --verify-battle-design
./scripts/check.sh
./scripts/check.sh web
```

- 独立テスト157件、共通契約85件、既存回帰15ランナーの4,020件が成功。PROTO-007B は42件、PROTO-007D は31件成功。Web release は HTML・JS・PCK・Wasm・既存 IndexedDB ブリッジを生成した。
- 独立テストは共通 fixture と mock をそのまま使う。拡張 fixture は共通 JSON から派生させて `build/vsl-battle/` で ContentLoader に読み込ませる。復旧失敗・確定後の保存失敗・戦闘後の演出失敗は mock を使用し、確定境界は実際の RunHost で検証する。専用セーブを使った復旧、正式コンテンツでの試遊、Windows 実機は統合確認の範囲。
