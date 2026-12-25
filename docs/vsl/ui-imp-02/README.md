# UI-IMP-02 タイトル・メインメニュー・セーブ画面

着手時の `main` は指定の `e9b8a99193c85763a05bca13646b2e3705982b5d` と一致し、CI #132 は全11ジョブ成功。ブランチは `codex/ui-imp-02`。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/e9b8a99193c85763a05bca13646b2e3705982b5d) · [CI #132](https://github.com/hitosh308/the-last-world/actions/runs/51722303793)

## 変更ファイル

| パス | 内容 |
|---|---|
| `scenes/vsl/ui/start_save/{flow,title,menu,slots}.tscn` | 独立したフローとT3、M2保存入口、S1-R1 |
| `src/game/vsl/ui/start_save/{flow,ports}.gd` とUID | 画面遷移、確認、入出力の制御、既存ポートへの接続 |
| `src/view/vsl/ui/start_save/{layout,title,menu,slots}.gd` とUID | HORIZON Themeと共通部品で描画 |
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
- **自動保存**。新規開始時に既存手動・自動データへ書き込まず、自動枠は空の場合のみ有効にする。既存の自動枠は明示ロードで有効化し、手動ロードでは直前に許可された自動枠と期待値が同一の場合に許可を維持する。S1-R1とM2には有効／保護中／利用不可／未確認／失敗／競合を表示し、S1-R1の再試行は `EventRunner.retry_autosave` に委譲する。競合では再試行を提示せず、CASの期待値を更新しない。
- **時系列の整合**。アダプターは手動書き込みを捕捉した時点と、その後にEventRunnerが通知した自動保存結果の順序を記録する。古い手動書込を再照合して保存済みと分かっても、後発の確定自動保存があれば `remember_recovery` を呼ばない。後発の自動保存に再試行対象が残っている場合も、この呼び出しによる試行破棄を避ける。手動枠の保存済み表示はそのまま返す。
- **編成表示とUI**。PartyServiceの投影をRunHostの同行ロスターで絞り、実スロット順のアクティブと、同行順のスタンバイを表示する。HORIZON共通のパネル、HP/APゲージ、行、確認画面、フォーカス復元、通知チケットを使う。
- **保存の境界**。日時・プレイ時間は現在の保存契約で供給されないので省略する。保存地点は確定済みのマップラベルを使う。破損・非互換データの置換は現行SaveServiceが許可していないため、理由を表示して操作を無効にする。リカバリ用のバックアップ選択と書込検証はSaveServiceに委譲する。

[HORIZON共通UI](../ui-imp-01/README.md) · [専用セーブ・ロード](../vsl-002b-04/README.md) · [起動・統合配線](../vsl-002b-01-int/README.md)

## デザイン照合と保留

レビューで添付されたT3、M2-R1、S1-R1の採用画像を修正前後の画面と直接比較した。UI設計管理台帳 §6.3／§10.3–10.4／§14.4、UI-012 §3／§5.1／§5.5／§5.11、UI-IMP-00追加レビューを併用した。採用画像の人物・港・装飾は比較に使い、ゲーム素材には含めていない。 [T3採用画像](https://chatgpt.com/library?file_id=libfile_62bc6722a3f08191924e40f7fa338e81&account_id=personal) · [M2採用画像](https://chatgpt.com/library?file_id=libfile_78bd1afe88b4819198baa0822d4016b7&account_id=personal) · [S1-R1採用画像](https://chatgpt.com/library?file_id=libfile_a00c5296c7ac8191a5db1c7d79fa621d&account_id=personal)

| 画面 | 直接照合して反映した点 |
|---|---|
| T3 | 画面全体を背景面にし、左側をアイボリーの連続した明度差で読みやすくした。左の題字を大きくし、その下に幅をそろえた縦メニューを配置。操作フォーカスをオーシャンブルーで示し、保存枠の確認が終わるまで開始操作を待機させる。 |
| M2 | 左ナビを約17%、右領域を約83%とし、真鍮罫で区切った。右の上部に人数と最大4組の2×2カード、下部にコンパクトなスタンバイ。ペア名、レベル、ジョブを階層化し、HP/APを太めの共通ゲージと実数で表示する。用語は承認済みのアクティブ／スタンバイを使う。 |
| S1-R1 | 左右約48／52に分け、左上の固定オート枠と手動01枠の区切りを付けた。選択行は濃い青、右に枠名、状態、実際の再開地点と世代、下端に決定と戻る。画像例の複数枠や日時・プレイ時間・場所絵はVSLの供給範囲に合わせて省いた。 |

- **暫定寸法と素材**。1400 px未満は共通compactテーマを使う。T3の仮題字は42〜76 px、ボタンは最低49 px。S1-R1の枠ボタンは最低70 px。共通HORIZONのアイボリー、真鍮、インクネイビーとオーシャンブルーを維持した。正式背景、ロゴ、ペア画像、場所絵の実データ接続と、その素材を入れた状態での最終確認は後続とする。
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
| UI-T11 / 独立Godot | 59件成功。実ファイルで未確認手動→探索→報酬イベント→後発オート失敗・再試行→後発オート確定→旧手動照合→復旧を確認。復旧地点、イベント・報酬台帳、所持品を保持し、元の地点に戻っても報酬イベントを再実行しない。自動枠の保護、利用不可、競合も実ストレージで確認。 |
| UI-T13 / Chromium | 1920×1080、1120×704、1024×768、1120×704 @ DPR 2 で通過。T3・M2・保存・ロードを各条件で確認し、3解像度で4アクティブ＋1スタンバイの証跡も採取。 |
| UI-T14 / 入力 | Chromiumのクリック・Enter・Escで決定・取消・入口復元を確認。Godotで二重確定と失効済み画面への通知を確認。物理パッドは未検証。 |
| UI-T15 / Chromium 156 | 実HTTP・実IndexedDBで新規開始、保存、ロード、ページ再読込、同一プロファイル内の新規タブからロードを確認。Webの手動・自動書込失敗をブリッジで注入し、自動保存の再試行と新規開始後の既存枠保護を確認。 |
| UI-T16 / 既存回帰 | `./scripts/check.sh` と `./scripts/check.sh web` が成功。独立デモのWebエクスポートも成功。Windows F5・正式ルートの初見通し試遊は未実施。 |
