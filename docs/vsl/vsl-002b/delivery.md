# 並列開発と受入計画

## タスクとファイル所有

VSL-004A/B の担当詳細は照合待ち。本案では 004A を探索・イベント、004B を戦闘・パーティ接続に割り当てる。以下のパスは後続実装の許可案。VSL-002B の追加範囲は設計ファイルだけとする。 [先行タスク分割案](../vsl-002a/delivery.md#後続タスクの分割案) · [層の配置規約](../../../AGENTS.md)

| タスク | 担当と変更可能ファイル | 前提・専有インターフェース |
| --- | --- | --- |
| **共通基盤（独立した追加タスク案）** | `src/game/vsl/{launch,run_host}.gd`、`src/domain/vsl/run_state.gd`、`src/data/vsl/{content_loader,content_validation}.gd`、`scenes/vsl/exploration.tscn`、`tests/vsl/contracts/**`。共有起動入口 `src/game/exploration.gd` の早期分岐だけ。 | 002B の承認後に着手。LaunchOptions、RunState と状態交換、ContentBundle、全ポートの形状と架空 fixture を先に提供。専用仮シーンでネイティブと Web の分岐を確認。 |
| **VSL-004A 探索・イベント** | `src/game/vsl/{event_runner,world_projection,exploration_controller}.gd`、`src/domain/vsl/event_rules.gd`、`src/view/vsl/world_view.gd`、`scenes/vsl/world/**`、`tests/vsl/events/**`。 | 共通基盤の型を使用。EventTrigger、EventRunner、WorldProjection を所有。BattlePort、PresentationPort、SavePort を mock 接続可能。 |
| **VSL-004B 戦闘・パーティ** | `src/game/vsl/{battle_port,party_service}.gd`、`src/domain/vsl/party_join.gd`、`tests/vsl/battle/**`。 | BattleRequest、GrowthCandidate、PartyService 実装を所有。架空のカタログ、終端状態、仮ホストで独立試験。戦闘数値の入力はコンテンツ担当を経由。 |
| **コンテンツ入稿・素材台帳** | `data/vsl/**` と `tests/vsl/data/**`。 | manifest、マップ・NPC・進行、パーティ、カタログ参照、素材登録の単一書き込み担当。ローダーの仕様変更は共通基盤担当と合意し、承認資料待ちは架空 fixture を使う。 |
| **会話・CG・素材組み込み** | `src/game/vsl/presentation_port.gd`、`src/view/vsl/{dialogue_view,cg_view,status_view,asset_resolver}.gd`、`scenes/vsl/presentation/**`、承認済み `assets/vsl/**`、`tests/vsl/presentation/**`。 | PresentationPort と素材種別の検証。台帳はコンテンツ担当が反映し、ローダーは AssetResolver を呼ぶ。BattlePort は FX の cue 参照を同じ規約で渡す。 |
| **専用セーブ** | `src/data/vsl/{save_codec,save_service,slot_store}.gd`、`assets/save/indexed_db_vsl.js`、`tests/vsl/save/**`。 | SaveEnvelope、スロットと I/O を所有。ホストへの採用は RunHost に委譲し、物理同梱の変更は統合・配布担当へ渡す。 |
| **実行統合・配布／受入** | 基盤担当と同一の統合所有者が `run_host.gd`、`scenes/vsl/exploration.tscn` の実配線を行う。事前承認した同梱差分だけ `export_presets.cfg` と `scripts/check.{sh,ps1}`。新規テストは `tests/vsl/integration/**`、`scripts/browser/vsl-*.mjs`。 | 専用入口、実 PCK と bridge、契約 fixture の結合テスト。VSL-003 の F5／PowerShell 入口との互換を維持。 |
| **VSL-007B 安定化候補** | 調査は既存 smoke の観測、同一 SHA の挙動、ログ・画面・fixture の比較。実装変更が必要なら対象ファイルと根拠を別 PR で承認する。 | `fixed-victory` の期待値と回帰範囲を維持し、受入前に不安定性を独立評価。 |

**書き込みの境界。** 各タスクが編集できるのは表の専有パスと、担当者からレビューを得た契約変更に限る。共有入口と dedicated scene の配線は基盤・統合所有者、manifest と定義は入稿所有者に依頼する。個別タスクは互いのパス、`project.godot`、`.vscode/**`、`scripts/vsl-003-launch.ps1`、`.github/**`、既存ドメイン、試作カタログ・素材・保存・テストを変更禁止とする。既存動作自体の変更が必要な部位拡張、リンクなし対応、CI 配線などは別スコープとし、変更先の所有者を明記してレビューする。

### 依存とマージ順

1. 002B のレビューで契約、担当者、パス、版と名前空間を決める。共通基盤で DTO、エラー、ホストの交換境界、共通 fixture を先に取り込む。素材やシナリオ資料の確定を待つ間は架空の参照だけで進める。
2. 同じ共通基盤 SHA を起点に、004A・004B・専用セーブ・プレゼンター／素材・コンテンツ入稿を並列実行。担当別 fixture を用意し、入出力が共通 fixture を通過することを単独 PR の受入とする。独立 PR の取り込み順は契約が維持される限り交換できる。台帳 PR と素材 PR が互いの参照を持つ場合は承認素材を先に登録し、その後台帳を取り込む。
3. 統合 PR で実データと各アダプターを結線する。ネイティブ・Web の代表区間と旧試作回帰、保存隔離を通してからコンテンツを章末まで拡張する。共通 DTO の修正が必要なら、基盤側で契約と fixture を先に更新し、全利用者のレビュー後に依存 PR を更新する。
4. VSL-007B の観測は基準コミット上で独立して進められる。安定化の差分は、再現証拠と既存アサーションを維持する検証を添えて別レビューする。統合受入は同じ head の全チェックと Windows 実機試遊結果を記録する。

## 統合 fixture とテスト設計

共通 fixture は架空の2マップ、NPC、仲間、通常／固定遭遇、開始地点と到達地点、1つの状態変更と一度限りの報酬で構成する。基盤を使う各タスクは、次の最小経路のうち自分のポートの入出力を再現できる fixture を持つ。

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
| 実 Web | リリース出力を HTTP(S) で配信。mode なし／専用 mode／混在エラーを確認し、サブパスで JSON・画像・フォント・bridge を解決。隔離ブラウザプロファイルでページ再読込・タブ再作成・同時タブ・IndexedDB 拒否、音声の初回操作、キーボードフォーカス、DPR と異なる画面サイズを検証。表示テストは安定フレームと入力受付を同期し、画面とログを保管。 |
| Windows 実機 | Windows 11 で Godot 4.8・Compatibility、ソース起動と承認済み配布形式、空白を含むパス、VSL-003 の F5 と PS、手動／自動保存・再起動後ロード、敗北復旧を確認。序章から第1章終了まで人間がプレイし、所要時間、区間別 FPS／フレーム時間、入力・表示・音、4人編成の可読性、制作・調整工数を記録してオーナーが判定する。Windows CI のヘッドレス成功と実機結果は別記録。 |

[既存テスト手順](../../../README.md#web-ビルドと-chromium-検証) · [CI ワークフロー](../../../.github/workflows/proto-002.yml) · [006 保存の検証](../../save/proto-006b/verification.md) · [PROTO-008 総合評価](../../proto-008/README.md)

## CI #88 と既知の不安定性

main CI #88（`b5a9a1c51d63336fd3589761274046cd11263264`）は初回の Chromium (smoke) とその集約ジョブが失敗し、同一 head の attempt 2 が成功。依頼に記録された失敗内容は、`fixed-victory` で期待 `victory` に対し実際 `defeat`。ソース上では、新規開始から固定戦に移動し、ブラウザが画面の状態を読んで操作を選び、戦闘後の画面種別を照合する。取得できた GitHub のジョブメタデータで初回失敗と再実行成功を確認した。初回ログ本文は配信先へのアクセス制限で独立照合できなかった。根本原因は未確定。 [CI #88 初回](https://github.com/hitosh308/the-last-world/actions/runs/51498161088/attempts/1) · [CI #88 再実行](https://github.com/hitosh308/the-last-world/actions/runs/51498161088/attempts/2) · [固定戦の移動と起動](../../../scripts/browser/exploration.mjs#L300) · [勝敗アサーション](../../../scripts/browser/battle.mjs#L147)

- VSL-007B では head と attempt、ブラウザ版、入力直前／直後のフレーム、遭遇 ID、HP/AP、選択操作と対象、seed を観測できる範囲で記録する。固定戦の開始状態、戦闘乱数、入力同期、結果色検出を個別に比較し、実敗北と画面分類の誤りを切り分ける。再実行成功は再現頻度の観測値として扱い、期待勝利やアサーションを維持する。
- VSL-002A はローカル story の Reedmarch `lowerRoad` の初回停止と再実行成功を記録。PROTO-008 は 007E の 1024×768 で NPC 色判定の再現性ある失敗と HUD による補助確認を記録。これらは #88 の根本原因と独立の観測事項。 [VSL-002A 検証記録](../vsl-002a/delivery.md#今回の検証記録) · [PROTO-008 回帰結果](../../proto-008/README.md#最終回帰検証)

## VSL-002B の検証記録

- 着手時の main SHA と CI #89 の全10ジョブを確認。 [CI #89](https://github.com/hitosh308/the-last-world/actions/runs/51505494668)
- 既設 Godot `4.8.stable.official.6b1d9928d` で、基準から分岐した worktree の `./scripts/check.sh` が成功。15ランナー、4,020件成功・失敗0。 `./scripts/check.sh web` も成功し、HTML・JS・PCK・Wasm・既存 IndexedDB ブリッジが生成された。Cloud のインポートは書込可能な XDG 設定／キャッシュを使用し、Web は環境にある既設テンプレートを利用した。
- 品質検証版の独立起動、専用セーブ、Windows 実機、正式コンテンツの通しプレイは、実装後に上記条件で確認する。
