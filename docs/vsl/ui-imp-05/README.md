# UI-IMP-05 戦闘・戦闘リザルト

基準コミットは `e9b8a99193c85763a05bca13646b2e3705982b5d`。着手前に GitHub の `main` との一致と CI #132 の全11ジョブ成功を確認した。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/e9b8a99193c85763a05bca13646b2e3705982b5d) · [CI #132](https://github.com/hitosh308/the-last-world/actions/runs/51722303793)

## 画面と設計照合

添付のUI設計管理台帳 §8・§16.1、UI-012 §5.3・§9.3–9.4、UI-IMP-00追加レビュー引継ぎ、採用画像BT3-R1・R1-R2を参照した。

- **BT3-R1**。上の行動順と必要時の紫色の異界場表示、左の敵、右の味方と各リンクス、下の1〜4人の状態カードを配置。操作人物に合わせて味方側の足元に2列×3段のコマンドを移動する。コマンドと選択一覧は戦闘描画の下に配置し、再生時に閉じる。敵・味方・リンクス・既存FXは同じステージに表示する。状態カードは共有HORIZON Themeのアイボリーを使い、操作中の人物は矢印、文言、色で示す。
- **R1-R2**。右寄せの結果パネルで戦場と味方を背景に残す。左列に最大4組の人物・リンクスと人物EXP、学習データ、シンクロ率増分を並べる。右列は戦利品と選択対象の成長詳細。スタンバイと学習を得た未編成リンクスは成長詳細内で選べる。成長4組を同時表示し、戦利品と成長詳細はそれぞれ必要に応じて内部でスクロールする。
- **成長表示**。候補の実増分を0.65秒でカウントアップし、実上昇があるときだけ金色の `LEVEL UP!` と青色の `VERSION UP!` を強調する。複数段階は前後を直接表示し、詳細欄の実効能力差は投影の前後値を使う。固定戦は「イベント完了時に確定」と明示する。帰還操作から既存の自動取得へ進む。

採用画像は配置・情報階層・強調を照合するために使用した。人物・リンクスと背景は公開済みの既存PROTO素材で表示する。戦闘ステージ、状態カード、結果パネルの幅・余白と演出時間は実装時の調整値。正式アートと最終トークンへの適用は統合後に実機で調整する。

## APIと統合手順

| 領域 | 接続 |
| --- | --- |
| 戦闘 | 既存のシーンコントローラーを使用。 `get_snapshot` から `request.options`、AP、在庫、LINKコスト、対象、操作可否、無効理由を表示。既存の `submit`、`advance`、再生フレーム、ターン・応答の判定を共用する。リンクアーツはアーツの一覧に表示する。 |
| 勝利表示 | 終端演出後に `attempt.get_result_view.call(request)` を読む。 `battle_id`、`attempt`、`run_token`、`base_revision` と、試行に登録した現行画面を照合する。帰還直前に同じ投影を読み直す。 |
| 終了 | 既存の `exit_requested` と `receive_exit_reply` を使用。処理中の再要求はシーンコントローラーが遮断する。固定戦の帰還候補はEventRunnerが後続演出と共に保持し、イベント終端で一括確定する。敗北・逃走・再戦・復旧・補充の遷移は既存ポートが担当する。 |

UI-IMP-08では、既存 `EventRunner.battle_started(request, attempt)` のマウント処理内で、`add_child(attempt["scene"])` の前に `horizon_battle_binding.gd` の `install(request, attempt, bundle["catalogs"])` を呼ぶ。戻り値を確認し、失敗時は既存の戦闘画面をマウントする。再戦で通知された新しい試行にも同じ処理を適用する。画面に紐づく既存の表示・終了・音声の購読をそのまま使用できる。 [戦闘帰還前表示契約](../ui-imp-05-c/README.md) · [イベント・復旧契約](../vsl-002b-03/README.md)

現行BattlePortは内部でPROTO画面を生成する。接続アダプターはマウント前の `View` 子ノードを差し替え、ポートが登録した親画面と再生タイマーを保持する。将来、PackedSceneを直接注入する方式に移行する場合は、統合担当でBattlePortの生成口に任意の画面ファクトリーを渡せるようにし、BattleAttemptが既に持つ `make_scene` を利用する案がある。

## 変更ファイル

| パス | 目的 |
| --- | --- |
| `scenes/vsl/ui/battle/horizon_battle.tscn` | 共通戦闘コントローラーを使う独立シーン |
| `src/game/vsl/ui/battle/horizon_battle_binding.gd` | BattlePortが登録した画面への接続 |
| `src/view/vsl/ui/battle/horizon_battle_{view,stage,result}.gd` | 戦闘HUD・選択、ステージ描画、勝利・逃走・敗北の結果表示 |
| `tests/vsl/ui/battle/` | 実ポートの独立テスト、画面条件fixture、テスト専用Webエクスポート、Chromium検証 |
| `docs/vsl/ui-imp-05/` | 接続・検証報告、画面証跡 |

## 検証手順

Godot 4.8、Node.js、Chromiumを使用。検証用Webプロジェクトは `build/` 以下の一時コピー。正式起動ルートのWeb出力は既存presetで検証した。

```sh
./scripts/check.sh
"${GODOT_BIN:-godot}" --headless --path . --script res://tests/vsl/ui/battle/run.gd
./scripts/check.sh web
./scripts/check.sh vsl-web
npm --prefix scripts/browser ci
BROWSER_EXECUTABLE=/usr/bin/chromium node scripts/browser/vsl-contract.mjs

# build_evidence.sh が最後の行に出力した web ディレクトリを HTTP で配信する。
tests/vsl/ui/battle/build_evidence.sh
python3 -m http.server 8765 --directory /path/to/evidence/web
# 別のシェルで実行する。
BROWSER_EXECUTABLE=/usr/bin/chromium node tests/vsl/ui/battle/browser.mjs
```

## 検証結果と残件

| ID | 確認した範囲 |
| --- | --- |
| UI-T08 | 1〜4人、4体リンクス、複数敵、KO、異界場、FX。実セッションでアーツ・アイテム選択、APと在庫、対象選択、取消、スタンバイ交代、ターン進行。 |
| UI-T09 | 実EventRunnerで敗北ボタンから再戦・復旧、復旧失敗後の再試行、旧画面・旧要求の拒否。 |
| UI-T13〜T14 | 1920×1080、1120×704、1024×768。コマンド・状態カード・4組の結果・帰還ボタンの画面内配置。Chromiumでマウス・キーボード・取消からのフォーカス復元を確認。独立テストで再生中の連打とゲームパッドの方向・決定・取消入力を確認。 |
| UI-T15〜T16 | Web release、検証sceneの実Chromium、DPR 1／2、既存VSL Web経路の保存再読込、別タブ、IndexedDB拒否、Linuxの既存回帰。 |
| UI-T20〜T21 | 敵撃破後の投影、スタンバイ選択、戦利品20件の一覧内スクロール、成長なし・Lvのみ・Ver.のみ・同時複数段階・上限での実増分。スキップ前後で帰還候補とホスト状態が同一。 |
| UI-T22 | 勝利と逃走、連打、4項目が古い結果の拒否、固定戦の後続演出失敗・再試行、前衛補充、終端一括確定と保存再ロード。 |

- HORIZON独立テストは150件成功。既存回帰は `./scripts/check.sh` が成功。VSL戦闘228件、BattlePort／EventRunner接続72件、保存118件を含む。
- 製品Web出力とVSL検証Web出力を作成し、実Chromiumで既存VSLの固定戦・保存回帰を確認。HORIZON専用fixtureでは21画面を採取し、入力・スクロールを確認した。

## 画面証跡

| 画面 | 証跡 |
| --- | --- |
| BT3-R1 4組・複数敵 | [1920×1080](evidence/battle-4-1920x1080-dpr1.png) · [1120×704](evidence/battle-4-1120x704-dpr1.png) · [1024×768](evidence/battle-4-1024x768-dpr1.png) |
| 異界場の法則ブレイク | [FX再生](evidence/fx-4-1120x704-dpr1.png) |
| R1-R2 4組・同時複数段階上昇・20件戦利品 | [1920×1080](evidence/both-4-1920x1080-dpr1.png) · [1024×768](evidence/both-4-1024x768-dpr1.png) · [1120×704・DPR 2](evidence/both-4-1120x704-dpr2.png) |
| 成長の各条件 | [成長なし](evidence/none-1-1120x704-dpr1.png) · [Lvのみ](evidence/level-2-1120x704-dpr1.png) · [Ver.のみ](evidence/version-3-1120x704-dpr1.png) · [上限](evidence/capped-4-1120x704-dpr1.png) |
| 個別詳細 | [スタンバイと戦利品スクロール](evidence/standby-growth-and-loot-1120x704-dpr1.png) · [未編成リンクス](evidence/unpaired-3-1120x704-dpr1.png) |
| 結果分岐 | [固定戦の未確定表示](evidence/fixed-4-1120x704-dpr1.png) · [逃走](evidence/escaped-2-1120x704-dpr1.png) · [敗北](evidence/defeat-4-1120x704-dpr1.png) |

## 統合で確認する項目

今回の画面証跡は架空の検証fixture。正式ルートの差し替えとCI登録、WindowsでのF5・対話検証、物理ゲームパッド、正式コンテンツの通し試遊と最終アートはUI-IMP-08以降の受入に残る。戦闘snapshotで独立表示できる状態は現在のKO・防御。追加の状態異常が導入される場合は、表示名・残り時間・画面への開示可否をsnapshotの専用フィールドとして提供する案がある。UI-IMP-05-Cの能力差は人物・リンクスの影響を含む実効値で、差分の内訳が必要になった場合は投影の追加契約が必要。

正式接続時の戦場背景は、既存コントローラーの `in_mine` をマップ情報から指定できる。採用画像に合わせた右寄せの結果画面は小画面では戦場側の幅を縮め、結果行と戦利品を優先した。ポートが空の勝利投影を返した場合は取得失敗を表示する。候補生成エラーと所有権失効を画面で区別するには、読み取り口の診断結果を追加する必要がある。
