# VSL-002B-03 戦闘・パーティ接続

基準は `cfcf692c400baced2e68ebbd717daa9993d69fb8`。着手時の main と一致し、基盤 PR #34 のマージと main CI #94 の成功を確認した。検証には既設の Godot `4.8.stable.official.6b1d9928d` と Compatibility を使用した。 [基盤 PR #34](https://github.com/hitosh308/the-last-world/pull/34) · [main CI #94](https://github.com/hitosh308/the-last-world/actions/runs/51524610306)

| ファイル | 責務 |
| --- | --- |
| `src/game/vsl/battle_port.gd` | 発番の受け取り、開始要求・画面通知の照合、戦闘の準備、再戦、帰還候補と復旧要求 |
| `src/game/vsl/party_service.gd` | 共通 PartyService、育成ビュー、RunHost による編集の確定 |
| `src/domain/vsl/party_join.gd` | 初期 growth v2 と加入候補の構築・検証 |
| `tests/vsl/battle/{run,fixture,runner_contract}.gd` | 独立テスト、追加 fixture、PR #35 接続テスト |
| 各 GDScript の `.gd.uid` | Godot のリソース識別子 |

## 初期化と探索からの接続

ContentLoader の読み取り専用 bundle を使い、各 RunHost に BattlePort と PartyService を一つずつ作る。両方にホストと同じ bundle を渡す。`BattlePort.new(host, bundle, recover_on_victory = false)` の第3引数は既存ドメインの勝利時回復を切り替える。正式データでの選択は後続で決める。

1. `PartyService.new(host, bundle)` を作成し、`host.initialize(party)` で初期配置と growth を一括確定する。`prepare_initial(preset_id, bundle)` と `prepare_join(growth, preset_id, bundle)` は `{state,error}` を返す。イベントの加入ステップは作業コピーの `growth` を加入候補で置き換える。
2. 通常戦は所有者 `battle`、固定戦は実行中の `event` の `base_revision` と `run_token` を使う。`battle.reserve_encounter(base_revision, run_token)` から `{battle_id, encounter_serial, error}` を受け取る。この呼び出しが RunHost に発番を委譲し、発番を所有トークンと対応づける。同じポートでは一つの操作で一戦を開始できる。
3. 共通の BattleRequest を作る。初回の `attempt` は1。`origin` はライブの `location`。`battle_seed` と `loot_seed` は独立した整数入力で、後者は `0..4294967295`。通常戦は出発マップの遭遇表にあり、固定戦はそのマップのイベントの未勝利 battle ステップに対応する必要がある。固定戦は `fixed_placement_id` を指定する。通常戦はこのキーを省略する。
4. `battle.begin(request, frozen_growth, bundle) → {attempt,error}` を呼ぶ。通常戦ではライブのコピー、固定戦ではイベントの作業コピーの growth を渡す。成功時の `attempt` は `{scene, battle}`。 `scene` は BattleSession を bind 済みの画面、`battle` は既存の BattleAttempt。呼び出し元が `attempt.scene` を戦闘レイヤーへ追加する。失敗時は診断を表示し、同じ操作で開始条件を修正するか、所有者がロックを解放する。

`LynxParty.prepare_start` で編成・基礎能力・開始時のアーツと報酬対象を凍結し、`BattleAttempt.prepare` から `BattleSession.create_lynx` を呼ぶ。戦闘と戦利品の抽選はそれぞれの seed を使用する。 [共通戦闘契約](../vsl-002b/battle.md) · [既存 BattleSession の契約](../../battle/proto-003a/interface.md)

## 終了、確定、復旧

EventRunner が画面の `exit_requested` を1回購読し、`battle_exit(request, source)` から `BattlePort.finish(request, source)` を1回呼ぶ。 `finish` は正規 BattleResult 由来の `outcome`（`victory`、`escaped`、`defeat`）と `status` を返し、帰還時は `candidate: {state, equipment_drops, error}`、再戦時は新しい `attempt: {scene, battle}` を返す。要求への `receive_exit_reply` は BattlePort が担当する。

| `transition.status` | 所有者の処理 |
| --- | --- |
| `victory` / `escaped`、通常戦 | `transition.candidate.state` を開始時 RunState の `growth` に、`encounter_serial` を同名フィールドに入れて RunHost で確定する。続けて `complete_exit(exit_request, source, commit_reply.error)` を呼ぶ。確定後の保存を再試行する際は同じ確定スナップショットを使う。 |
| `victory`、固定戦 | `candidate.state` をイベント候補に保持し、`complete_exit(exit_request, source)` で戦闘画面を閉じる。演出が失敗した場合は、この候補を保持して当該ステップから再開する。イベント終端で `fixed:<fixed_placement_id>`、完了 ID、報酬台帳と一緒に確定する。 |
| `escaped`、固定戦 | イベント開始時 RunState に `candidate.state` と発番値を入れて確定してから、`complete_exit` で応答する。勝利台帳とイベント完了は対象外。 |
| `retry` | 敗北した画面への応答と旧画面の無効化はポートが行う。呼び出し元は `transition.attempt.scene` に画面の購読先を付け替え、戦闘レイヤーへ追加する。初回の `begin` は再戦時に呼ばない。開始時の状態・ID・両 seed を維持し、attempt を1増やす。 |
| `restore_requested` | 所有者が復旧先を準備し、戦闘またはイベントの所有権を解放して `recovery` を取得し、RunHost で復旧候補を確定する。確定後に `complete_exit(exit_request, source)` を呼ぶ。準備失敗で旧所有権を維持した場合は同じ呼び出しにエラーを渡す。所有権の切り替え後に復旧が失敗した場合は `recovery` を解放し、元の種類の所有権を同じ base revision で取得して、`complete_exit(exit_request, source, error, new_run_token)` を呼ぶ。固定戦の実行器は保持した作業コピーを新トークンに結び直し、必要な通知を再登録する。 |

`GrowthDomain.prepare_battle_return` が HP/AP・在庫・ゲージと勝利報酬を生成する。既存の Loot が出発マップと相異なる敵定義を抽選し、同じ遭遇 ID と seed から同じ戦利品個体を返す。逃走時の候補に EXP、学習、シンクロ、装備ドロップは含まれない。戦闘の描画・入力・再生は既存の技術検証画面を使用する。

戦闘中は RunHost の `battle` 通知チャネルをポートが所有する。ポートが画面・戦闘 ID・attempt・単調な要求番号を照合し、RunHost が操作トークンを照合する。同じ要求は一度だけ受理する。帰還候補または復旧要求を処理中の画面は応答まで待機する。破棄・タイムアウト時は `battle.cancel(run_token)` とホストの `release` を使う。マウント中の画面が外部から外された場合は `interrupted(run_token)` を受けて、所有者がイベントの復旧またはロック解放を行う。 [操作所有権](../vsl-002b-01/README.md#進行ホストの使い方) · [復旧契約](../vsl-002b/save.md#書き込み競合復元)

## 育成と編成

既存の Growth UI に接続する場合は `bind_growth_port(party)` を使う。`get_view()` は既存 GrowthView、`submit(command)` は `{ok,view,error}`。編成・リンクス・装備・アーツの操作は既存 GrowthDomain のコマンドを渡す。自分の編集で現在のビューの育成 revision を更新し、他の操作が RunState を確定すると次のビュー取得で `view_id` を更新する。UI を閉じるときに `party.close_view()` を呼ぶ。戦闘、イベント、保存などのロック中はビューが読み取り専用になり、`submit` は `operation_locked` を返す。

PartyPreset の変換は共通基盤と同じ growth v2 形式を使う。加入は既存メンバー・所有リンクス・装備個体・在庫・育成履歴をコピーし、プリセットの個体と在庫を追加する。占有済みの枠、重複 ID、装備の所有、リンクの専有、HP/AP と生存戦闘枠を検証する。 [PartyPreset スキーマ](../vsl-002b/data-schema.md#遭遇装備カタログ)

## PR #35 に必要な変更

比較対象は PR #35 の `5e0bd5a34fff351ecf8a8efca033d4e9a5dd573a` と、レビュー前の PR #36 の `773beb2d74d3d68d94d8708ac1839a873da7192c`。PR #35 はホストから直接発番し、`battle` チャネルの通知を登録・受理して、画面へ応答してからイベントを終端処理していた。PR #36 はポート内に発番レシートを持ち、同じチャネルと画面信号を処理していた。直接発番では `begin` が拒否し、発番だけを変更しても通知登録が衝突する。さらに初回の attempt の形、再戦の作成主体、帰還時の画面応答時点に違いがあった。 [PR #35](https://github.com/hitosh308/the-last-world/pull/35) · [PR #36](https://github.com/hitosh308/the-last-world/pull/36)

1. `_prepare_battle` は実ポートの `reserve_encounter` を呼び、返された `battle_id` を共通 BattleRequest に入れる。レシートはポート内部の `base_revision + run_token + battle_id` の対応で、RunHost を直接呼んで得た ID だけでは代用できない。
2. `_begin_attempt` は `attempt.scene` を送信元にし、`_battle_exit_signal` から `battle_exit` を呼ぶ。実ポート利用時の `battle` チャネルの登録・受理・取消は BattlePort に委譲する。EventRunner は `event` と `presentation` の各チャネルを管理する。
3. `battle_exit` は `finish` の `outcome` と `candidate` を読む。再戦は応答の `attempt` を `battle_started` で公開する。固定勝利はイベント候補更新後に `complete_exit` して次のステップへ進む。通常戦の帰還と固定戦の逃走は、`_settle` の RunHost 確定後に `complete_exit` する。
4. 復旧の事前検証エラーは同じ所有権で `complete_exit` に返す。実際の復旧コミットが失敗した場合は元と同じ種別・revision でロックを取り直し、EventRunner の `event` 通知を登録してから、新トークンを渡して敗北画面を再開する。取消・タイムアウトでは `battle.cancel(token)` を呼び、`interrupted` を画面消失として処理する。

[PR #35 の接続差分](pr35-event-runner.patch) は担当者が確認できる提案で、検証では PR #35 のソースを展開した一時プロジェクトに適用した。現行の共通 mock の契約を維持するため、実ポートの拡張メソッドを持つ場合に上記の経路を使う。共通基盤で型付きの発番レシートと戦闘終了 API を定義できれば、この検出と所有者種別のトークン文字列判定を置き換えられる。

## BD-BATTLE-RETURN-01 前衛の自動補充

勝利・逃走の帰還時に、帰還候補の前衛が全員 KO の場合は生存控えを1人補充する。戦闘結果の確定後、BattlePort が `GrowthDomain.prepare_battle_return` で従来どおり帰還候補を生成し、勝利時回復も反映された候補に対して判定する。生存前衛がいれば編成を維持する。

補充は、候補の `roster` 順で最初に見つかる「`active_slots` にいない生存者」を、最小番号の KO 済み前衛枠に入れる。空き枠とその他の編成枠、ロスター順はそのまま維持し、交代した KO メンバーは控えになる。生存控えがいない場合は `result_apply_failed` を返し、確定済み状態を保持する。

補充は候補の `active_slots` だけに適用し、育成 revision と HP/AP、EXP、リンクス、在庫、装備、戦利品、報酬対象者は既存の候補値を使用する。逃走は経験値と戦利品を付与しない。BattlePort は補充後の候補を `GrowthDomain.validate_state` で検証する。RunHost の既存検証と一括確定で帰還状態に反映される。固定戦では EventRunner が補充済み候補を保持し、後続演出の再試行後も同じ候補を確定する。戦闘中の増援・交代と保存上の growth v2 の形は従来どおり。

VSL-002B-06 には、共通 `docs/vsl/vsl-002b/battle.md` の「結果と帰還」と、必要に応じて `runtime-events.md` の戦闘帰還の説明へ、この決定を反映する作業を引き継ぐ。専用セーブとの統合では、補充済みの編成を保存・再読込して次戦で使用できることを確認する。 [共通戦闘契約](../vsl-002b/battle.md#結果と帰還) · [保存形式](../vsl-002b/save.md#saveenvelope-v1)

共有起動ルートへの配線、実際の専用セーブ／復旧、正式素材・能力値・UI の実機確認は後続統合の範囲。VSL-002B-06 は独立テストの CI 組み込みと、VSL データを同梱した配布物での統合確認を引き継ぐ。 [責任分界](../vsl-002b/delivery.md#タスクとファイル所有)

## 検証

```sh
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path . --script res://tests/vsl/battle/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx --verify-battle-design
./scripts/check.sh
./scripts/check.sh web
```

- 独立テスト201件（従来161件に40件追加）、共通契約85件、既存回帰15ランナーの4,020件が成功。PROTO-007B は42件、PROTO-007D は31件成功。Web release は HTML・JS・PCK・Wasm・既存 IndexedDB ブリッジを生成した。
- 独立テストは共通 fixture と mock をそのまま使う。拡張 fixture は共通 JSON から派生させて `build/vsl-battle/` で ContentLoader に読み込ませる。復旧失敗・確定後の保存失敗・戦闘後の演出失敗は mock を使用し、確定境界は実際の RunHost で検証する。専用セーブを使った復旧、正式コンテンツでの試遊、Windows 実機は統合確認の範囲。


PR #35 の接続を検証する場合は、双方の PR ブランチを編集せずに、一時プロジェクトへ展開する。PR #36 のルートで、次の手順を実行する。

```sh
git fetch origin refs/pull/35/head
reference=5e0bd5a34fff351ecf8a8efca033d4e9a5dd573a
mkdir -p build
touch build/.gdignore
project=$(mktemp -d "$PWD/build/pr35-contract.XXXXXX")
git archive "$reference" | tar -x -C "$project"
patch --directory="$project" -p1 --input="$PWD/docs/vsl/vsl-002b-03/pr35-event-runner.patch"
cp -a src/game/vsl/battle_port.gd* src/game/vsl/party_service.gd* "$project/src/game/vsl/"
cp -a src/domain/vsl/party_join.gd* "$project/src/domain/vsl/"
cp -a tests/vsl/battle "$project/tests/vsl/"
"$GODOT_BIN" --headless --path "$project" --import
"$GODOT_BIN" --headless --path "$project" --script res://tests/vsl/battle/runner_contract.gd
"$GODOT_BIN" --headless --path "$project" --script res://tests/vsl/events/run.gd
```

PR #35 の検証時点の HEAD は `5e0bd5a34fff351ecf8a8efca033d4e9a5dd573a`。同 HEAD の一時プロジェクトに前回の接続差分を適用し、実 EventRunner・RunHost・BattlePort の接続60件（従来45件に15件追加）とイベント回帰135件が成功した。通常戦の勝利・逃走、固定戦後の演出失敗と継続、再戦と旧通知、復旧コミット失敗後の再試行、取消と画面消失を確認した。控えが勝った固定戦の演出再試行でも、補充と報酬は一括で1回だけ確定した。
