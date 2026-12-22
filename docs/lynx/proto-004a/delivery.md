# 後続タスクの責任分界

## 基準コミットの接続点

| 現行ファイル | 接続 |
| --- | --- |
| [`src/game/exploration.gd`](../../../src/game/exploration.gd)、[`src/domain/exploration_state.gd`](../../../src/domain/exploration_state.gd) | 通常遭遇は `_physics_process` の移動距離判定、固定遭遇は `_interact` から `_begin_battle` へ。 `begin_battle/pending_battle/finish_battle` が探索の中断と帰還位置を保持。 `_prepare_exit` が勝利・逃走・リトライ・チェックポイント復元を準備 |
| [`party.gd`](../../../src/game/battle_integration/party.gd)、[`battle_attempt.gd`](../../../src/game/battle_integration/battle_attempt.gd) | `Party.initial/battle_start/apply_result/valid_checkpoint` が探索用の育成アダプターへの接続点。`BattleAttempt.prepare` が専用乱数、セッション、画面の注入を担当。開始値とシードを記録済み |
| [`battle_session.gd`](../../../src/domain/battle/battle_session.gd)、[`battle_effects.gd`](../../../src/domain/battle/battle_effects.gd)、[`battle_validation.gd`](../../../src/data/battle/battle_validation.gd)、[`battle_catalog.gd`](../../../src/data/battle/battle_catalog.gd) | 行動候補・除外理由・`_resolve`・`_finish` をCが拡張。v1ローダーと型検証、コスト・効果・敵AIの責務を再利用 |
| [`battle.gd`](../../../src/game/battle/battle.gd)、[`battle_view.gd`](../../../src/view/battle/battle_view.gd)、[`battle_playback.gd`](../../../src/view/battle/battle_playback.gd)、[`battle_unit.gd`](../../../src/view/battle/battle_unit.gd) | セッション注入・送信・演出・結果操作は既存コントローラを利用。Dが候補グループ、各ゲージ、結果ビュー、追加イベントの表示を受け持つ |
| [`data/battle/catalog.json`](../../../data/battle/catalog.json)、[`data/exploration.json`](../../../data/exploration.json) | 戦闘の編成検索は既存の遭遇キーで行う。試作用の4種に加え、Cave Wisp と4枠データを既存回帰で使用。探索のマップ・既存遭遇抽選はEが利用 |
| [`tests/run.gd`](../../../tests/run.gd)、[`scripts/check.sh`](../../../scripts/check.sh)、[`export_presets.cfg`](../../../export_presets.cfg)、[`proto-002.yml`](../../../.github/workflows/proto-002.yml) | 既存ヘッドレス、Web同梱とChromium回帰をEの結合ゲートにする。004の個別ランナーは独立起動 |

## 変更パスと完了条件

以下は004Aレビュー後の提案。各行の許可パスには対応するGodotの `.uid` を含む。記載外のパスと他タスクの全許可パスは変更禁止。共通契約の変更は004Aの文書とサンプルのレビューに戻す。

| タスク | 変更可能パス | 変更禁止の主なパス | 個別完了条件 |
| --- | --- | --- | --- |
| **004B 育成・継承** | `src/domain/lynx/**`、`src/data/lynx/**`、`data/lynx/**`、`tests/lynx/domain/**` | `src/{domain,data}/battle/**`、`src/game/battle_integration/**`、シーン・UI、共通ランナー | パーティー純粋状態、移行、成長、編成・継承の可否、戦闘用確定値、成長報酬のトランザクション候補を提供。B01〜B08を独立ランナーで通す |
| **004C 戦闘ロジック** | `src/domain/battle/**`、`src/data/battle/**`、新規 `data/battle/lynx_rules.json`、新規 `tests/battle/lynx_domain/**` | `data/battle/catalog.json`、既存の `start_*.json`、育成と探索接続、画面、既存テスト | `create_lynx`、拡張候補・ゲージ・支援・敵場・報酬提示を提供。現行カタログと004ルールを併用し、v1契約を回帰。C01〜C06を独立ランナーで通す |
| **004D 育成・編成・戦闘UI** | `scenes/lynx/**`、`src/game/lynx_ui/**`、`src/view/lynx/**`、`scenes/battle/**`、`src/game/battle/**`、`src/view/battle/**`、`tests/lynx/ui/**` | 本番探索シーン・`exploration.gd`、戦闘・育成のドメインとデータ、既存のブラウザ検証と共通ランナー | 編成・育成の `bind_growth_port` と戦闘の既存 `bind_session` を提供し、両者のモックを単独起動できる。D01〜D04と既存UI回帰を通す |
| **004E 探索接続・統合** | `src/game/battle_integration/**`、`src/game/exploration.gd`、`scenes/exploration.tscn`、`src/domain/exploration_state.gd`、`tests/lynx/integration/**`、`tests/run.gd`、`scripts/check.{sh,ps1}`、新規 `scripts/browser/lynx*.mjs`、`scripts/browser/package.json` の004起動コマンド、`export_presets.cfg`、`.github/workflows/proto-002.yml`、`README.md` の検証手順 | B/C/Dの所有パス、`data/exploration.json`、`project.godot`、既存ブラウザシナリオ、PROTO-001本体、既存テストの検証内容 | 実セッションとUIを注入し、報酬・敗北からの遷移を結合。E01〜E05、既存全チェック、Web、Chromium、CIを通す |

004Aの変更範囲はこのディレクトリの新規Markdown・JSON。004B〜Eのパス許可は各後続チケットの承認で有効になる。各タスクが使う共通値は [データモデル](model.md)、[戦闘と探索の契約](interface.md)、[戦闘ルールと通知](battle.md) および [サンプルJSON](README.md#サンプルの読み方)。

## 並列実装とマージの順序

1. **Aをレビュー**。キー・型、状態、エラー、結果反映の所有者、パスを合意する。B/C/D/Eは同じ契約コミットから個別ブランチに分ける。MAINT-002とはブランチと実行ディレクトリを分け、共通スクリプト・README・CI・エクスポート設定が両方の範囲に入る場合はE統合前に差分を比較する。
2. **B・C・Dは独立実装**。Bはv1カタログと [育成状態](samples/progression.json) を使い、報酬データは事前用意。Cは [拡張開始・候補・イベント例](samples/battle-flow.json) と固定乱数を使い、BのGDScriptを参照しない。Dは同じJSONの応答を再生する `RefCounted` と育成ビューのモックを注入し、他タスクのクラスや定義の `preload` を持たない。ドメインの式をUIモックで再実装する必要はない。
3. **Eは並行して接続と障害系を検証**。戦闘ファクトリー、育成ドメイン、UIファクトリーを注入できる接続テストにし、固定応答で開始失敗・反映失敗・リトライ・復元・旧要求を検証する。本番の参照は統合時につなぐ。現行 `BattleAttempt` の具体セッション型に依存する箇所はホストの `RefCounted` インターフェースに合わせる。
4. **B/C/Dを任意順で統合し、Eを最後に結合**。相互に所有パスが重ならない状態でマージする。Eはv1を既存回帰の既定経路として維持し、004は試作用入口（Webの新規プロファイル指定またはネイティブ検証用の明示的な選択）で起動できる構成を提案する。既存の `?prototype=001` は継続。実データだけをエクスポートに含め、モックや文書の同梱を依存条件にしない。試遊の既定経路はオーナー判断事項。
5. **E統合ゲート**。マージ時点のmainでB〜Eの統合・既存検証を再実行し、CIのLinux/Windowsと実ブラウザの結果をレビューに付ける。各レビューの承認を得てから次の統合に進む。

個別ランナーは `$GODOT_BIN --headless --path . --script res://<対象のrun.gd>`。Bは `tests/lynx/domain/run.gd`、Cは `tests/battle/lynx_domain/run.gd`、Dは `tests/lynx/ui/run.gd`、Eは `tests/lynx/integration/run.gd` を入口候補とする。

Bの単独検証は `growth`・v1カタログ・初期化データを使い、Cのペアロックや威力係数を読み込まない。Cは開始時プロファイルの候補IDと自身の `rules` だけで専用ペア・威力を評価する。Dは装備定義と適性判定を読み込まず、モックの `EquipmentView` を描画する。EはBの `initialize_from_v1` と `build_profiles` を使い、ネイティブ解放一覧を報酬用に固定する。6人の4枠・控え検証は [初期化サンプル](samples/initialization.json) のv1経路と、拡張経路の専用フィクスチャを区別する。ローカルブラウザの観測は [MAINT-002への引継ぎ](verification.md#maint-002への引継ぎ) を参照。
