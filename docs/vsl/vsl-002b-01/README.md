# VSL-002B-01 共通基盤

基準は `a9a40b85af729f177a984782fe9fc3a6d9c0c22a`。着手時のリモート main と一致し、PR #33 のマージおよび main CI #92 の全10ジョブ成功を確認した。環境は既設の Godot `4.8.stable.official.6b1d9928d` と Compatibility。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/a9a40b85af729f177a984782fe9fc3a6d9c0c22a) · [PR #33](https://github.com/hitosh308/the-last-world/pull/33) · [main CI #92](https://github.com/hitosh308/the-last-world/actions/runs/51511981961)

## 起動と担当ファイル

| ファイル | 責務 |
| --- | --- |
| `src/game/exploration.gd` の早期分岐、`src/game/vsl/launch.gd`、`scenes/vsl/exploration.tscn` | user args／URL の選択判定、専用シーンへの遷移、初期化の結果表示 |
| `src/data/vsl/content_loader.gd`、`content_validation.gd` | manifest、18種のテーブル、既存形式のカタログを読み込み、データ・参照・素材を検証して読み取り専用索引を構築 |
| `src/domain/vsl/run_state.gd`、`src/game/vsl/run_host.gd` | RunState の基準、候補検証、操作ロック、検証済み状態と投影の一括交換、ポート契約 |
| `tests/vsl/contracts/{run,boot,mock_ports}.gd`、`tests/vsl/contracts/fixtures/` | 独立テスト、6ポートの mock、架空の2マップとNPC・仲間・遭遇・一度限りの報酬・2地点 |
| 上記 GDScript に付随する `.gd.uid` | Godot のリソース識別子 |

ネイティブのソース起動は `"$GODOT_BIN" --path . -- --mode=vsl`。`--` より後ろがゲームの引数。Web は `index.html?mode=vsl`。VSL を含む複数の `mode`、試作の指定キーとの併用は `invalid_launch_options`。値が空でも試作の指定キーは検出する。未知の mode は従来の解釈に委譲する。 [起動契約](../vsl-002b/runtime-events.md#起動)

専用シーンは `res://data/vsl/manifest.json` を参照する。Godot エディタバイナリによるネイティブのソース実行に限り、正式 manifest が未入稿のときに `tests/vsl/contracts/fixtures/manifest.json` と mock を使い、開始地点と revision を表示する。正式 manifest がある場合、検証結果を表示する。必須データの欠落や不正時は診断、再試行、終了を表示する。

## ContentBundle と RunState

- `ContentLoader.load(path)` は `{bundle,error}` を返す。成功時は `error == null`。bundle には manifest の識別子・版・開始定義、`tables[kind][id]`、`catalogs[kind]` がある。bundle の辞書と配列は再帰的に読み取り専用。参照するカタログを manifest に列挙し、`catalogs.growth.equipment` へ指定した装備定義を組み込む。Godot の JSON が返す数値はスキーマの整数条件を満たす場合に受理する。manifest の版と確定状態のカウンターは整数に正規化する。 [データスキーマ](../vsl-002b/data-schema.md)
- RunState のフィールドは設計どおり。完了・取得の集合は `{id: true}`。固定戦勝利は `fixed:<fixed_placement_id>`。既定 variant に戻した差分は保存用状態から除去する。ライブ座標の原点は左上のセル境界。スポーン `[x,y]` の足元は `[x+0.5,y+0.5]`、接触セルは各座標の floor。装備カタログ付きの growth v2 を既存 GrowthState バリデーターで検証する。 [進行契約](../vsl-002b/runtime-events.md#状態とポート) · [保存形式](../vsl-002b/save.md#saveenvelope-v1)
- エラーは `{code: String, path: String, message: String}`。起動の `invalid_launch_options`、読み込みの `invalid_manifest`、`invalid_record`、`unsupported_schema_version`、`wrong_build`、`duplicate_id`、`invalid_reference`、`invalid_resource`、ホストの `operation_locked`、`revision_mismatch`、`owner_token_mismatch`、`stale_notification`、`invalid_state` などを呼び出し元で扱う。読み込み診断には対象ファイルとフィールドを含める。

## 進行ホストの使い方

1. `RunHost.new(bundle, projector)` を作り、`initialize(party_service)` で開始プリセットと投影をいっしょに確定する。以降は `snapshot()` と `projection()` が渡す独立したコピーを使う。
2. 安定した探索位置の更新は `move(location, map_entry_token)`。意味的な操作は `acquire(owner, base_revision, source)` でロックを取得する。`owner` は `exploration|event|battle|growth|save|load|recovery`。任意の `source` を指定すると、解放済みオブジェクトの所有権をホストへ次にアクセスした時点で回収する。タイムアウト・取消・シーン破棄を処理する側は `release(base_revision, run_token)` で終了させる。
3. 演出開始前に `expect_notification(base_revision, run_token, "presentation", step_index, source)` を呼び、完了信号を `accept_presentation_reply(base_revision, reply, source)` に渡す。終端イベントは `"event"` の index 0 を登録し、`accept_event_reply(reply, source)` で照合する。その他のコールバックには個別の channel と単調な通知番号を使える。送信元を差し替えるときは `cancel_notification` で古い登録を失効させる。同じステップを再試行するときは新しい送信元を登録する。
4. `commit(base_revision, run_token, candidate, entered_map=false)` を呼ぶ。候補はライブの `revision` を持つ作業コピー。ロード・復旧の候補では保存された revision とチェックポイントのスポーン・向きを使う。ホストが参照と投影を確かめて状態を交換し、`committed(revision, map_entry_token)` を発行する。同じマップのスポーンに再入場する際は `entered_map=true` を渡す。候補や投影の準備に失敗した場合はその操作で再試行または `release` が可能。確定済みの状態と投影は保持する。
5. 遭遇の初回に `reserve_encounter(base_revision, run_token)` で `battle_id` と発番値を受け取る。中断・過去セーブのロード後も発番値を再利用しない。回復地点を保存できるかは `RunState.at_checkpoint`、地点条件、保存オプションを呼び出し元で確認する。保存キャプチャが発番の最高値を必要とするときは `encounter_high_water()` を使う。

```gdscript
var loaded := ContentLoader.load(manifest_path)
# error を表示して失敗時は初期化を終了する。
var host := RunHost.new(loaded["bundle"], projector)
var started := host.initialize(party_service)
# started.error を確認後、イベント開始時の確定済みコピーを取得する。
var candidate := host.snapshot()
var op := host.acquire("event", candidate["revision"], runner)
# op.error を確認後、op.run_token で実行し、候補を受け取る。
var result := host.commit(op["base_revision"], op["run_token"], candidate)
```

## ポートと交換する値

各担当は `run_host.gd` の対応する内側の抽象クラスを継承できる。実装例と応答の注入方法は `tests/vsl/contracts/mock_ports.gd` を参照。

| ポート | 入出力と接続箇所 |
| --- | --- |
| `WorldProjection.project(map_id,state,bundle)` | `{map,terrain_layers,collision,spawns,placements,interaction_targets,error}`。map ID と衝突をホストが照合。入力は検証済み候補の読み取り専用コピー。描画側は確定通知後に同じ投影を採用する。 |
| `EventRunner.select(trigger,state,bundle)`、`run(event_id,base_revision,run_token)` | trigger は `{kind,map_id,map_entry_token,source_id?,cell?}`。終端応答は `{status,run_token,base_revision,candidate?,error?}`。`completed/escaped` は候補必須、`failed` はエラー必須。発火の再評価・優先順位・ステップの実行・入場抑制は VSL-002B-02 が接続する。 |
| `BattlePort.begin(request,frozen_growth,bundle)`、`finish(exit_request,source)` | 開始の `{attempt,error}` と既存 exit request を使用。BattleRequest は `{run_token,base_revision,growth_revision,kind,encounter_id,formation_id,fixed_placement_id?,origin,battle_id,attempt,battle_seed,loot_seed}`。リトライは ID と seed を保持して attempt を増やす。帰還側は正規 BattleResult から GrowthCandidate `{state,equipment_drops,error}` を作る。 |
| `PartyService.prepare_initial(preset_id,bundle)`、`prepare_join(growth,preset_id,bundle)` | 各応答は `{state,error}`。`get_view()/submit(command)` は `view_id` と育成 revision の契約を引き継ぐ。 |
| `SavePort.save(slot,captured,expected,save_token)`、`load(slot)` | `{status,generation?,candidate?,error?}`。`saved`、`ok`、`recovered`、`empty` など `RunHost.SAVE_STATUSES` の値を使用。ロード候補は専用コーデックで RunState に変換し、ホストのロード所有権で採用する。 |
| `PresentationPort.play(step,run_token,step_index)`、`cancel(run_token)` | `finished(reply)` を購読。応答は `{status,run_token,step_index,error?}`。status は `done/cancelled/failed`。 |

[イベントとポート](../vsl-002b/runtime-events.md#状態とポート) · [戦闘・編成](../vsl-002b/battle.md) · [保存と復旧](../vsl-002b/save.md) · [演出](../vsl-002b/art.md)

## 検証と引継ぎ

```sh
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/boot.gd -- --probe=vsl --mode=vsl
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/boot.gd -- --probe=invalid --mode=vsl --prototype=006
```

`boot.gd` の他の probe は `001-direct`、`001 --prototype=001`、`default --mode=future`、`004 --prototype=004`、`005 --prototype=005 --demo`、`006 --prototype=006 --exploration-art --battle-fx`。 `invalid` では起動診断が意図的に出る。

- 共通契約85件、ネイティブ起動8経路が成功。既存 `scripts/check.sh` の15ランナーおよび戦闘 fixture の PROTO-007B／007D が成功。既存プリセットの Web release build に HTML・JS・PCK・Wasm・既存 IndexedDB ブリッジが出力された。
- 現行の実 Web 出力を Chromium で確認。VSL 指定は正式 manifest の欠落を通知し、混在・重複指定は `invalid_launch_options` を通知した。正式データを同梱した VSL の成功起動と保存隔離は VSL-002B-06 で検証する。既存 CI への独立テスト組み込みと Web 配布プリセットへの VSL JSON の同梱も VSL-002B-06 の範囲。
- 設計上の専用タイトル、新規開始／ロードの選択と正式ポートの配線は後続の統合時に接続する。今回のルートは初期化結果を示す仮シーン。ロード後の接触抑制、移動の物理余白・実経路の到達性、実素材の glyph・権利記録との照合は、探索・演出・配布の実装および承認済みコンテンツで確認する。基盤では論理セルの着地、衝突差分、参照、無条件遷移ループを検証し、fixture の開始から勝利・報酬・到達地点までの状態交換を通す。
- Windows 実機の VS Code F5 操作と正式コンテンツの試遊は未検証。Windows CI の PowerShell インポート／テストは PR チェックで確認する。 [VSL-003 の実機受入](../vsl-003/README.md#windows-での受入確認) · [責任分界](../vsl-002b/delivery.md#タスクとファイル所有)
