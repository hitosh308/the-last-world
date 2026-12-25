# UI-IMP-02 タイトル・メインメニュー・セーブ画面

着手時の `main` は指定の `e9b8a99193c85763a05bca13646b2e3705982b5d` と一致し、CI #132 は全11ジョブ成功。ブランチは `codex/ui-imp-02`。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/e9b8a99193c85763a05bca13646b2e3705982b5d) · [CI #132](https://github.com/hitosh308/the-last-world/actions/runs/51722303793)

## 変更ファイル

| パス | 内容 |
|---|---|
| `scenes/vsl/ui/start_save/{flow,title,menu,slots}.tscn` | 独立したフローとT3、M2保存入口、S1-R1 |
| `src/game/vsl/ui/start_save/{flow,ports}.gd` とUID | 画面遷移、確認、入出力の制御、既存ポートへの接続 |
| `src/view/vsl/ui/start_save/{title,menu,slots}.gd` とUID | HORIZON Themeと共通部品で描画 |
| `tests/vsl/ui/start_save/` | Godot独立ランナー、検証シーン、Web検証ビルドとChromiumスクリプト |
| `docs/vsl/ui-imp-02/README.md` | 接続、試験、証跡、統合引継ぎ |

## UI-IMP-08への接続

1. 起動側でContentBundle、RunHost、PartyService、EventRunner、SaveServiceを準備する。EventRunnerと手動保存には同じSaveServiceを渡す。共有ルート既存の技術画面と並行して保存操作を発行しない。
2. `flow.tscn` を全面のUIレイヤーに追加し、`bind(Ports.new(bundle, host, party, runner, save_service))` をホストごとに一度呼ぶ。`open_title(art, settings, quit, logo)` で承認済みテクスチャと利用可能なコールバックを渡す。設定コールバックは入口ボタンを引数に受け取る。設定画面を接続する場合は共通ナビゲーションの `return_focus` にそのボタンを渡す。終了はネイティブの既存終了処理を渡せる。
3. 安定した探索から `open_menu(entry_control)` を呼ぶ。UI所有中は探索のGUI操作、移動・操作のポーリングを停止し、入力所有元から `flow.consume_input(event)` を先に呼ぶ。真のイベントは処理済みにする。既存のイベントポーリングと所有権管理は継続する。
4. `run_ready(restored)` で初期化済みまたは採用済みRunHostの投影を使って探索を準備する。既存ExplorationControllerと同じRunHostを共有する。ロード成功時はM2を含むUIルートを閉じる。ロードや新規開始の処理中にはホストごと画面所有権を切り替えない。探索の入力復帰前に `navigation.input_is_released()` と探索側の既存解放条件を確認する。
5. `navigation.depth_changed`、`route_closed` とエントリーControlで表示・復帰を管理する。S1-R1の取消はM2のセーブ／ロード、またはT3の「つづきから」に戻る。確認取消はS1-R1の実行ボタンに戻る。

### 依存契約

- **SaveService / RunHost**。表示専用の読取サービスで2枠を読み、表示中の `expected` 全体を保持する。手動書込は `capture_manual` と `save` に委譲する。上書き確認中に変わったペアはCASで競合になる。明示ロードも再読取で選択時のペアと照合した後、`RunHost.acquire("load", …)`／`commit` で採用する。既存セッションでのロードには未保存進行の消失確認を挟む。
- **未確認書込**。元のトークン、キャプチャ、期待値をホストの寿命内で保持する。別の読取サービスを使うことで、保存枠の更新表示で書込試行が消えるのを防ぐ。再照合で `saved` が返るまで成功表示や復旧先更新を行わない。`retryable` は元の画像・期待値とのCASを新トークンで再実行する。
- **自動保存**。新規開始時に既存手動・自動データへ書き込まず、自動枠は空の場合のみ有効にする。既存の自動枠は明示ロードで有効化し、手動ロードでは直前に許可された自動枠と期待値が同一の場合に許可を維持する。新規開始・確定ロード・確認済み保存では既存 `EventRunner.remember_recovery` を使う。
- **編成表示とUI**。PartyServiceの投影をRunHostの同行ロスターで絞り、実スロット順のアクティブと、同行順のスタンバイを表示する。HORIZON共通のパネル、ペアカード、ゲージ、行、確認画面、フォーカス復元、通知チケットを使う。
- **保存の境界**。日時・プレイ時間は現在の保存契約で供給されないので省略する。保存地点は確定済みのマップラベルを使う。破損・非互換データの置換は現行SaveServiceが許可していないため、理由を表示して操作を無効にする。リカバリ用のバックアップ選択と書込検証はSaveServiceに委譲する。

[HORIZON共通UI](../ui-imp-01/README.md) · [専用セーブ・ロード](../vsl-002b-04/README.md) · [起動・統合配線](../vsl-002b-01-int/README.md)

## デザイン照合と保留

添付のUI設計管理台帳 §6.3／§10.3–10.4／§14.4、UI-012 §3／§5.1／§5.5／§5.11、および2026-12-25付のUI-IMP-00追加レビュー引継ぎの記述を照合した。添付Markdownの表題は v0.1 で、ライブラリ上の第27版・第2版としての版番号とリンク先採用画像の実体は確認できていない。正式なT3港背景、ロゴ、M2/S1-R1の画像照合と素材接続は保留。デザイン適合の完了判定は保留する。 [T3採用画像](https://chatgpt.com/library?file_id=libfile_62bc6722a3f08191924e40f7fa338e81&account_id=personal) · [M2採用画像](https://chatgpt.com/library?file_id=libfile_78bd1afe88b4819198baa0822d4016b7&account_id=personal) · [S1-R1採用画像](https://chatgpt.com/library?file_id=libfile_a00c5296c7ac8191a5db1c7d79fa621d&account_id=personal)

- **暫定寸法**。T3 40／60、M2 22／78、S1-R1 45／55を初期値とした。T3のテキストロゴは36 px、S1-R1の枠行は64 px、1400 px未満は共通compactテーマ。4組は2×2、1組は1列、スタンバイはスクロール内の簡潔な行。
- **G1範囲**。M2の個人画面やその他の入口は後続。設定は呼び出し先がある場合に有効。Web終了は無効。正式ルートの差し替え、独立ランナーのCI登録、正式素材での受入、Windows F5、物理ゲームパッドは統合で確認する。
- **検証素材**。港の形と星空は `tests/` 内で生成した配置確認用の図形。検証シーンでは明記し、通常のWebプリセットでは `tests/` が除外される。採用画像や添付原本はGitに含めていない。

## 再現と画面証跡

Godot 4.8 stable。ネイティブは必ず空のXDGプロファイルを使用する。Webは検証用の一時プロジェクトからエクスポートし、HTMLと保存ブリッジを同じオリジンで配信する。

```bash
"$GODOT_BIN" --headless --path . --import
mkdir -p build
profile=$(mktemp -d "$PWD/build/ui-imp-02-native.XXXXXX")
XDG_DATA_HOME="$profile" "$GODOT_BIN" --headless --path . \
  --script res://tests/vsl/ui/start_save/run.gd
XDG_DATA_HOME="$profile" "$GODOT_BIN" --path . res://tests/vsl/ui/start_save/demo.tscn

./scripts/check.sh
./scripts/check.sh web
npm --prefix scripts/browser ci
site=$(tests/vsl/ui/start_save/export_demo.sh)
python3 -m http.server 8766 --bind 127.0.0.1 --directory "$site"
```

別端末で以下を実行するとPNGを `build/ui-imp-02-evidence/` に保存する。仮背景を含む採取済みPNGはCloudワークスペースで共有する。

```bash
BROWSER_EXECUTABLE=/usr/bin/chromium node tests/vsl/ui/start_save/browser.mjs
```

| 項目 | 結果 |
|---|---|
| UI-T11 / 独立Godot | 38件成功。2枠、初回保存、両枠の保全、確認取消、実ファイルCAS競合、破損・バックアップ・非互換、stage失敗、確定候補・状態の再ロード。応答欠落を注入し、実ファイルの再照合で確定した。 |
| UI-T13 / Chromium | 1920×1080、1120×704、1024×768、1120×704 @ DPR 2 で通過。T3・M2・保存・ロードの16枚と、1120×704の確認・失敗を含む計18枚を採取。4アクティブ＋1スタンバイは独立Godotで確認。 |
| UI-T14 / 入力 | Chromiumのクリック・Enter・Escで決定・取消・入口復元を確認。Godotで二重確定と失効済み画面への通知を確認。物理パッドは未検証。 |
| UI-T15 / Chromium 156 | 実HTTP・実IndexedDBで新規開始、保存、ロード、ページ再読込、同一プロファイル内の新規タブからロードを確認。Web書込失敗はブリッジで注入。 |
| UI-T16 / 既存回帰 | `./scripts/check.sh` と `./scripts/check.sh web` が成功。独立デモのWebエクスポートも成功。Windows F5・正式ルートの初見通し試遊は未実施。 |
