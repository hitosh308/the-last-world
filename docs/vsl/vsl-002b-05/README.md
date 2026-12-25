# VSL-002B-05 会話・演出接続

架空の ContentBundle で、会話・CG・特殊演出を既存の EventRunner に接続する。イベント候補の確定、報酬、保存は既存ランナーとホストが担当する。

## 変更ファイルと API

| ファイル | 内容 |
| --- | --- |
| `src/game/vsl/presentation_port.gd` | `new(bundle, surface, host = null, cell_to_viewport = Callable())`、`play(step, run_token, step_index)`、`cancel(run_token)`、`finished(reply)`。Web の音声利用可否は `set_audio_available(bool)` で更新する。 |
| `src/view/vsl/asset_resolver.gd` | `new(bundle)`、`resolve(asset_id, expected_kind)`。戻り値は `{definition, resource, error}`。任意欄の省略は `null` で渡す。指定された ID の解決失敗はエラー。 |
| `src/view/vsl/{dialogue_view,cg_view,status_view}.gd`、`scenes/vsl/presentation/` | 会話ページ、CG、入力、視覚キューと SE の仮表示面。会話は日本語の折り返しと本文のスクロールに対応。Enter／確認ボタンで進み、許可された場合は Esc／取消ボタンを使える。 |
| `tests/vsl/presentation/` | 独立テスト、描画確認用デモ、既存架空カタログを参照する画像／無音 SE の fixture。 |

AssetResolver は ContentLoader が検証した ContentBundle を受け取る。素材の版・権利参照・矩形・アンカー・クリップ、参照元の用途と各 ID の関係はロード時の既存検証を使う。再生時は指定 ID、用途、Resource のパスと大小文字、読み込み、型、画像寸法をチェックする。Resource キャッシュを経由せず、実際に読み込めることを確かめる。

## EventRunner に接続する

1. ContentLoader で読み込んだ bundle をホスト、ランナー、ポートで共有する。`presentation.tscn` を探索画面のビューポート内の CanvasLayer にインスタンス化する。ポートを作る前に表示面をツリーへ追加する。
2. `PresentationPort.new(bundle, surface, host, cell_to_viewport)` を生成し、既存 `EventRunner.new` の演出引数に渡す。 `cell_to_viewport` は論理セルの中心をビューポート座標の `Vector2` に変換する。既存 WorldView では `world_view.get_global_transform_with_canvas() * (cell * world_view.pixels_per_cell)` を使う。対象付きキューはホストの確定済み投影で有効な配置を求める。対象省略時の視覚キューは画面中央に表示する。
3. `runner.step_failed` で復旧 UI を開く。再試行は新しいポートを生成して `runner.retry_step(new_port)` を呼ぶ。元のポートの通知は、RunHost の送信元・トークン・ステップ照合と EventRunner の接続解除で無効になる。共通応答への attempt ID の追加は不要。ポート内部の再生世代はタイマーや画面通知の照合に使う。
4. 所有中は既存の探索コントローラーのロックと解放待ちを使う。表示面も入力を消費し、押下と解放の組でページを送る。ホストからの `cancel(run_token)` は通知の登録を取り消した後の強制停止。ユーザー操作だけが `allow_cancel` に従って `cancelled` を通知する。表示面が先に外れた場合は `failed` を通知する。ロード前に旧ランナーを終了し、旧操作の所有権を閉じてから新しい状態・表示面を採用する。
5. Web で SE を利用できるようになったら、最初のユーザー操作を扱う起動側から `set_audio_available(true)` を呼ぶ。SE は SFX バスがあればそこへ送り、仮環境では既定バスを使う。演出終了は `duration_ms` が決める。音声が使えない場合も同じ時間で進む。 `EventRunner.presentation_timeout_ms` は確認待ちと使用するキュー長を踏まえて接続側で設定する。

`finished` の応答は `{status, run_token, step_index, error?}`。 `done` と `cancelled` は `error` を省略し、`failed` には既存形式の診断を付ける。解決・表示開始に失敗した場合も同じ応答を使う。通知前に表示物・音声・タイマーを片付けるため、次の演出を同じ表示面で開始できる。

## 正式 UI と素材への差し替え

- 正式 UI は `scenes/vsl/presentation/` の各シーンを起点に差し替える。会話面の `show_page`、CG 面の `show_picture`、両者の `advance_requested`、`cancel_requested` と `clear` を保つ。入力所有は表示面、表示データの解決と応答はポートに残す。仮寸法・文字・フォントは当該シーンで管理している。
- VSL-004B で承認済み素材の AssetDef と権利記録を登録する。画像と宣言寸法、素材 ID の用途、必要なフレーム ID とクリップ ID をそろえて再インポートする。仲間の胸元までの画像は CharacterDef の `portrait_asset_id`、CG の補助文は AssetDef の `caption`、ページの SE は `se_asset_id` を使う。一般 NPC と語りは立ち絵の枠を閉じる。
- BGM の選択・ループ・停止は確定したマップ／戦闘文脈を受け取る統合側が担当する。マップは RunHost の確定投影、戦闘は有効化済みの戦闘セッションと EncounterDef の `bgm_asset_id` に従い、帰還・復元後は採用されたマップへ戻す。素材解決には同じ AssetResolver を使える。Music と SFX のバス設定、Web 初回ジェスチャー、共有起動ルートの実配線を統合時に検証する。

## 検証

Godot 4.8.stable.official.6b1d9928d。着手時に main `dd0683618daa270cd4bd8512be65bb1141656740` と [main CI #107 の10ジョブ](https://github.com/hitosh308/the-last-world/actions/runs/51546900316) の成功を照合した。

| ヘッドレス | 成功 |
| --- | ---: |
| 新規演出独立テスト `res://tests/vsl/presentation/run.gd` | 67 |
| 共通契約 `res://tests/vsl/contracts/run.gd` | 85 |
| イベント `res://tests/vsl/events/run.gd` | 135 |
| 戦闘 `res://tests/vsl/battle/run.gd` | 201 |
| 戦闘と実 EventRunner の契約 `res://tests/vsl/battle/runner_contract.gd` | 60 |
| 既存回帰 `./scripts/check.sh` | 4,020 |

新規テストは実 EventRunner と探索コントローラーで入力ロック、取消、ロードを確認する。実戦闘の勝利後に投影変換の失敗を起こし、確定状態の維持、旧ポートからの遅延通知の拒否、再試行後の報酬の一度限りの確定も検証する。破損素材のテストでは Godot のパーサー診断を意図的に発生させるため、独立ランナーの終了コードと最終集計で判定する。正式 CI 登録は VSL-002B-06 の引き継ぎ。

既存 Web release は `./scripts/check.sh web` で出力を確認した。仮表示の描画証跡は Linux ネイティブの OpenGL 互換描画（Mesa llvmpipe）で採取した。ウィンドウは 1120×704 と 800×600。後者のゲーム領域は縦横比を保持した 800×502。音声の試聴、正式素材の入稿、正式 UI の受入検証は各担当への引き継ぎとする。

| 表示 | 1120×704 | 800×600 ウィンドウ |
| --- | --- | --- |
| 一般 NPC の立ち絵なし・日本語の折り返し | [画像](evidence/1120x704-01-npc.png) | [画像](evidence/800x600-01-npc.png) |
| 仲間の立ち絵枠と話者名 | [画像](evidence/1120x704-02-companion.png) | [画像](evidence/800x600-02-companion.png) |
| 16:9 の CG と caption | [画像](evidence/1120x704-03-cg.png) | [画像](evidence/800x600-03-cg.png) |
| 配置のセルに重なる視覚キュー | [画像](evidence/1120x704-04-cue.png) | [画像](evidence/800x600-04-cue.png) |

```bash
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path . --script res://tests/vsl/presentation/run.gd
"$GODOT_BIN" --path . --script res://tests/vsl/presentation/demo.gd
"$GODOT_BIN" --path . --resolution 800x600 --script res://tests/vsl/presentation/demo.gd -- --capture
```

デモでは Enter またはクリックで会話2ページ、CG、配置付き演出を順に表示する。 `--capture` は描画結果を `build/vsl-presentation/` に保存する。
