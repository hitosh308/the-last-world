# 並列開発と受入計画

## タスクとファイル所有

既存計画の VSL-004A は「代表アートの仕様・制作」、VSL-004B は「アステラ代表区間の実装」。VSL-005 は既存計画の名称と対象範囲を引き継ぐ。以下の `VSL-002B-01`〜`VSL-002B-06` は先行実装のための新規サブタスク ID 案。ID、担当者、変更先、着手順は未承認で、表は後続実装の責任分界案を示す。 [先行タスク分割案](../vsl-002a/delivery.md#後続タスクの分割案) · [層の配置規約](../../../AGENTS.md)

| タスク | ファイル所有案 | 直接の依存と成果 |
| --- | --- | --- |
| **VSL-002B-01 共通基盤** | `src/game/vsl/{launch,run_host}.gd`、`src/domain/vsl/run_state.gd`、`src/data/vsl/{content_loader,content_validation}.gd`、`scenes/vsl/exploration.tscn`、`tests/vsl/contracts/**`。共有起動入口 `src/game/exploration.gd` は早期分岐部のみ。 | VSL-002B の契約承認後。初回は起動、RunHost、ContentBundle、ポートの形状と共通 fixture を提供。技術統合時は同じ担当がルートシーンを実配線する。 |
| **VSL-002B-02 探索・イベント** | `src/game/vsl/{event_runner,world_projection,exploration_controller}.gd`、`src/domain/vsl/event_rules.gd`、`src/view/vsl/world_view.gd`、`scenes/vsl/world/**`、`tests/vsl/events/**`。 | VSL-002B-01。EventTrigger、EventRunner、WorldProjection を担当。戦闘・演出・保存はポートの mock で試験可能。 |
| **VSL-002B-03 戦闘・パーティ接続** | `src/game/vsl/{battle_port,party_service}.gd`、`src/domain/vsl/party_join.gd`、`tests/vsl/battle/**`。 | VSL-002B-01。BattleRequest、GrowthCandidate、PartyService を担当。架空のカタログと仮ホストで試験可能。 |
| **VSL-002B-04 専用セーブ** | `src/data/vsl/{save_codec,save_service,slot_store}.gd`、`assets/save/indexed_db_vsl.js`、`tests/vsl/save/**`。 | VSL-002B-01。SaveEnvelope、SavePort、Web bridge を担当。状態の採用は RunHost、配布物への同梱は VSL-002B-06。 |
| **VSL-002B-05 会話・演出接続** | `src/game/vsl/presentation_port.gd`、`src/view/vsl/{dialogue_view,cg_view,status_view,asset_resolver}.gd`、`scenes/vsl/presentation/**`、`tests/vsl/presentation/**`。 | VSL-002B-01。PresentationPort と素材解決を担当。VSL-002B-01 に解決器との実配線、VSL-004B に正式な素材台帳への登録を引き渡す。 |
| **VSL-002B-06 技術統合・配布** | `tests/vsl/integration/**`、`scripts/browser/vsl-contract*.mjs`。承認済みの同梱差分に限り `export_presets.cfg` と `scripts/check.{sh,ps1}`。 | VSL-002B-01、VSL-002B-02、VSL-002B-03、VSL-002B-04、VSL-002B-05 の成果を統合。実 PCK、既存入口の回帰と保存隔離を検証。共有入口とルートシーンの実配線は VSL-002B-01 に依頼する。 |
| **VSL-004A 代表アートの仕様・制作** | 公開承認済みの代表素材を `assets/vsl/astera/**` に入稿する案。元資料と制作途中の成果は管理された制作ストレージを使用。 | ART-009 と関連承認資料を照合し、仕様・代表素材・採用版・権利情報を VSL-004B に渡す。契約レビュー後、先行実装と並行して制作可能。 |
| **VSL-004B アステラ代表区間の実装** | `data/vsl/**`、`tests/vsl/data/**`、`tests/vsl/astera/**`、`scripts/browser/vsl-astera*.mjs`。 | VSL-004A の承認済み素材、第七稿と承認済み追加設計、VSL-002B-06 の技術統合。manifest・素材台帳とアステラの実データを所有し、代表区間を実装して試遊評価する。 |
| **VSL-005** | 既存計画の担当範囲。品質評価の範囲、担当者、証跡の格納先は既存計画と照合する。 | VSL-004B の評価結果を引き継ぎ、VSL-005 の対象範囲を承認済みシナリオ・アートで評価する。 |
| **VSL-007B 安定化候補** | 調査は既存 smoke の観測と同一 SHA の挙動・ログ・画面の比較。実装変更が必要なら対象ファイルと根拠を別 PR で承認する。 | `fixed-victory` の期待値と回帰範囲を維持し、不安定性を独立評価。 |

**共有ファイルの窓口。** 起動入口・ルートシーン・共通 DTO は VSL-002B-01、配布設定と起動検証スクリプトの同梱処理は VSL-002B-06、代表素材の書き出しは VSL-004A、manifest と正式な定義・素材台帳は VSL-004B が更新する。各タスクの変更範囲は表の担当パス。既存のプロジェクト設定、VS Code 起動設定、VSL-003 のランチャー、CI、試作用のドメイン・カタログ・素材・保存・テストは個別実装の変更範囲外とする。部位拡張、リンクなし対応、CI 配線など、既存動作へ影響する変更は別途レビューする。

### 依存とマージ順

1. VSL-002B の契約レビュー後、VSL-002B-01 が起動、DTO、状態交換、共通 fixture を先に取り込む。VSL-004A は同時期に承認資料の照合と代表アートの仕様・制作を進められる。
2. 同じ VSL-002B-01 の SHA から VSL-002B-02、VSL-002B-03、VSL-002B-04、VSL-002B-05 を並列実装する。各 PR の受入は自分のポートの入出力と異常系。共有 DTO の修正は VSL-002B-01 が契約と fixture を先に更新し、利用者レビューの後に各 PR を追随させる。
3. VSL-002B-06 は各実装を架空 fixture で結合し、ネイティブ・実 Web で接続、既存回帰、保存隔離の結果を記録する。VSL-004B はこれを土台として、第七稿と承認済み追加設計、VSL-004A の承認済み素材を使ってアステラ代表区間を完成させる。
4. VSL-005 は VSL-004B の評価結果を引き継ぐ。VSL-007B の観測は基準コミット上で並行可能で、安定化の差分は再現証拠と既存アサーションを維持する検証を添えてレビューする。

## 架空 fixture による技術接続検証

共通 fixture は架空の2マップ、NPC、仲間、通常／固定遭遇、開始地点と到達地点、1つの状態変更と一度限りの報酬で構成する。VSL-002B-01 の共通 fixture と、先行サブタスクごとの fixture は表のテスト領域に置く。VSL-002B-06 の実 Web 接続試験で必要な場合は、専用の検証ビルドにだけ架空データを同梱し、正式な `data/vsl/**` と品質評価用の配布物から分離する。各タスクは次の最小経路のうち自分のポートの入出力を検証する。

1. 新規開始→NPC 会話→CG／特殊演出→固定戦→仲間加入とアイテム付与→NPC と扉の投影更新→マップ遷移→安全地点確定→自動保存。
2. 帰還または再起動後にロード→目的地の表示・衝突・編成・在庫が一致→再訪して固定戦や報酬が重複しない。別のランダム戦では個々の遭遇の結果を反映する。
3. 同じ起点の派生 fixture で勝利・逃走・敗北・再戦、保存エラー、演出エラー、遅延通知、失敗時の未確定候補の破棄を実行する。

| 種別 | 合格条件 |
| --- | --- |
| 単体・データ | manifest 独立読込み、ID・数値・enum・参照・素材型／寸法の妥当と不正を対で確認。重複定義、誤ったデータ種別、未知版、範囲外／通行不可の着地、無条件の入場遷移循環を source path と ID 付きで報告。 |
| イベント | 入場・接触・明示操作・ランダムが同時成立する試験、priority 同値とキー押下継続、旧トークンと二重通知を検証。異常終了→再試行／取消で対象ステップ、候補の破棄、ロック復帰が正しい。ロード直後の復旧スポーンで入場・接触の自動発火が発生しない。 |
| 戦闘連携 | 同一 seed で戦闘と loot 候補を照合。2人・4人・控え・KO、加入、装備・アーツ・ゲージの継続、勝利／逃走／敗北／再戦を実施。古い attempt、結果再送、戦闘後演出の失敗、勝利確定直後の保存失敗で付与回数を突合する。 |
| 保存 | エンベロープ往復と旧版拒否。正常、空、サイズ超過、JSON破損、未知版、別 build、参照切れ、破損 primary と健全 backup、世代逆順を両スロットで確認。ステージ／commit の各中断点、書込不可、応答消失、容量不足、2タブ CAS を注入し、復旧先と書込回数を照合する。 |
| 旧試作 | README の Linux／Windows 検証、Web build、現行 Chromium の smoke・lynx・story・equipment-design・battle-design が成功。VSL-003 の PROTO-002 と最新 006 の起動オプション、001直接起動、004・005・006と各フラグを検証。旧 manual/auto の primary/backup を隔離プロファイルに用意し、新旧モードの書込前後で双方のペアを比較する。 |
| 実 Web | リリース出力を HTTP(S) で配信。mode なし／`?mode=vsl`／既存試作フラグとの混在エラーを確認し、サブパスで JSON・画像・フォント・bridge を解決。隔離ブラウザプロファイルでページ再読込・タブ再作成・同時タブ・IndexedDB 拒否、音声の初回操作、キーボードフォーカス、DPR と異なる画面サイズを検証。表示テストは安定フレームと入力受付を同期し、画面とログを保管。 |
| Windows 実機の接続 | Windows 11 で Godot 4.8・Compatibility、`--mode=vsl`、空白を含むパス、VSL-003 の F5 と PowerShell、手動／自動保存と再起動後ロード、敗北復旧を確認。Windows CI のヘッドレス結果とは分けて記録する。 |

[既存テスト手順](../../../README.md#web-ビルドと-chromium-検証) · [CI ワークフロー](../../../.github/workflows/proto-002.yml) · [006 保存の検証](../../save/proto-006b/verification.md) · [PROTO-008 総合評価](../../proto-008/README.md)

## 承認済みコンテンツによる品質評価

| タスク | 評価の入力 | 完了に必要な証跡 |
| --- | --- | --- |
| VSL-004A | ART-009 と関連承認資料、比較対象の代表アート | 採用する仕様、代表素材と版、制作・入稿時の差し替え条件、公開・利用許諾の確認。 [代表素材の評価](art.md#代表素材の評価) |
| VSL-004B | 第七稿と承認済み追加設計、VSL-004A で採用した素材、アステラ代表区間の実装を含むビルド | オーナーがアステラの承認済み経路を対象環境で通し試遊し、進行・演出、画面・操作の品質、定めた地点での保存再開を評価する。ビルド SHA、資料／素材の版、実行環境、結果と残課題を記録。 |
| VSL-005 | 既存計画で定める評価対象と、その範囲の承認済みシナリオ・アートを含むビルド | その範囲での通し試遊と品質レビューの記録、オーナーの受入判断。品質検証版全体では序章から第1章終了までを対象とし、所要時間、区間別フレーム時間、入力・表示・音、編成の可読性、制作・調整工数を記録する。 |

架空 fixture の合格と CI 成功は技術接続の証跡。VSL-004B と VSL-005 はそれぞれの対象ビルドで品質評価を記録し、オーナーの受入判断を得た時点で完了とする。未承認の素材寸法、アステラの経路・保存地点、戦闘設定、実機性能の合格値は承認資料と照合する。

## CI #88 と既知の不安定性

main CI #88（`b5a9a1c51d63336fd3589761274046cd11263264`）は初回の Chromium (smoke) とその集約ジョブが失敗し、同一 head の attempt 2 が成功。依頼に記録された失敗内容は、`fixed-victory` で期待 `victory` に対し実際 `defeat`。ソース上では、新規開始から固定戦に移動し、ブラウザが画面の状態を読んで操作を選び、戦闘後の画面種別を照合する。取得できた GitHub のジョブメタデータで初回失敗と再実行成功を確認した。初回ログ本文は配信先へのアクセス制限で独立照合できなかった。根本原因は未確定。 [CI #88 初回](https://github.com/hitosh308/the-last-world/actions/runs/51498161088/attempts/1) · [CI #88 再実行](https://github.com/hitosh308/the-last-world/actions/runs/51498161088/attempts/2) · [固定戦の移動と起動](../../../scripts/browser/exploration.mjs#L300) · [勝敗アサーション](../../../scripts/browser/battle.mjs#L147)

- VSL-007B では head と attempt、ブラウザ版、入力直前／直後のフレーム、遭遇 ID、HP/AP、選択操作と対象、seed を観測できる範囲で記録する。固定戦の開始状態、戦闘乱数、入力同期、結果色検出を個別に比較し、実敗北と画面分類の誤りを切り分ける。再実行成功は再現頻度の観測値として扱い、期待勝利やアサーションを維持する。
- VSL-002A はローカル story の Reedmarch `lowerRoad` の初回停止と再実行成功を記録。PROTO-008 は 007E の 1024×768 で NPC 色判定の再現性ある失敗と HUD による補助確認を記録。これらは #88 の根本原因と独立の観測事項。 [VSL-002A 検証記録](../vsl-002a/delivery.md#今回の検証記録) · [PROTO-008 回帰結果](../../proto-008/README.md#最終回帰検証)

## VSL-002B の検証記録

- 着手時の main SHA と CI #89 の全10ジョブを確認。 [CI #89](https://github.com/hitosh308/the-last-world/actions/runs/51505494668)
- 既設 Godot `4.8.stable.official.6b1d9928d` で、基準から分岐した worktree の `./scripts/check.sh` が成功。15ランナー、4,020件成功・失敗0。 `./scripts/check.sh web` も成功し、HTML・JS・PCK・Wasm・既存 IndexedDB ブリッジが生成された。Cloud のインポートは書込可能な XDG 設定／キャッシュを使用し、Web は環境にある既設テンプレートを利用した。
- 品質検証版の独立起動、専用セーブ、Windows 実機、正式コンテンツの通しプレイは、実装後に技術接続と品質評価それぞれの条件で確認する。
