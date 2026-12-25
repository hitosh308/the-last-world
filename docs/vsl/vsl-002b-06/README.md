# VSL-002B-06 技術統合・配布検証

基準は `e5a30245a4ea4bae9a6eba775c7217d625464e21`。リモート `main` との一致、PR #39 の取り込み、main CI #115 の全10ジョブ成功を確認して着手した。レビュー用ブランチは `feature/vsl-002b-06`。 [PR #39](https://github.com/hitosh308/the-last-world/pull/39) · [main CI #115](https://github.com/hitosh308/the-last-world/actions/runs/51700959366)

## ビルドと CI

| 出力／ジョブ | 内容 |
| --- | --- |
| `build/web/`・Web build | 既存ブリッジと `indexed_db_vsl.js` を HTML から相対パスで読み込む。`data/vsl/` 配下の JSON を Web の同梱対象に追加した。現時点の正式マニフェストの欠落は `?mode=vsl` で診断される。 |
| `build/vsl-web/`・Chromium (VSL integration) | 別の作業コピーで PR #39 の架空マニフェスト、JSON・リソースとテスト用の観測 autoload を同梱する。プロジェクトの実起動入口を通り、観測用コードは状態、画面表示、ボタン位置の取得と、Playwright が指定した場合の戦闘シード設定に使う。 |
| Linux／Windows ネイティブ | 既存回帰に VSL の独立・実ポート・起動・保存隔離ランナーを追加した。VSL の各実行は専用データディレクトリを使う。既存 `save/run.gd` は XDG のユーザーデータパスを検査するため Linux で実行する。Windows でも実ルートの保存・隔離を検証する。 |
| CI アーティファクト | 既存の `proto-002-web` に正式 Web 出力、`vsl-002b-06-verification` に検証用 Web 出力、ブラウザログと画像を保存する。Windows の VSL テストログは `vsl-002b-06-windows-tests`。Linux 集約は VSL の Chromium ジョブの成功も要求する。 |

Chromium の検証では、実 PCK のディレクトリから収録ファイルを読み、正式出力に架空 fixture と観測用コードが含まれないことを照合する。同一オリジンの複数のサブパスで検証用出力を起動し、Canvas へのクリックとキーボードで操作する。障害注入では実 IndexedDB トランザクションを完了させ、Godot に返る応答を破棄する。

### PR #41 のレビュー対応

- Linux と Windows のチェックは UI-IMP-01 の既存ランナーを実行し、`UI-IMP-01: 91 checks, 0 failures` を照合する。ログは `build/tests-vsl-ui-common.log` に出る。
- 正式 Web プリセットは `horizon_demo.*` を除外する。PCK の実収録一覧でデモのシーン・スクリプト・変換済みファイルの除外と、共通 Theme、部品、個人外枠、確認、ナビゲーション、フォントの残存を照合する。OFL は PCK 内と Web 出力の別添で、どちらもリポジトリの原本と照合する。`node scripts/browser/vsl-contract-pack.mjs` で `build/web-pck-report.json` に実測値が出る。
- 追加フォントの PCK 収録データは 4,365,797 バイト、インポート情報は 169 バイトで、合計 4,365,966 バイト（約 4.16 MiB）。この値は圧縮転送前の PCK 内の実収録ペイロードで、PCK ディレクトリの管理領域とアラインメントを除く。
- ネイティブ VSL テストは `build/vsl-native.*`（Windows は `build/vsl-native-*`）にソースと既存テストをコピーし、そこでインポートする。隔離プロジェクトの `data/vsl/` は空の状態から始まり、Godot の既存エディタ起動経路が従来の架空 fixture を選ぶ。各ランナーのユーザーデータも別ディレクトリを使う。
- Linux CI は使い捨てのソースコピーに、正式位置を占めるダミーマニフェストを置いて同じ `vsl-test` を実行する。起動・通し・保存隔離の成功、マニフェストのバイト一致、同じソースを直接起動するとダミーマニフェストの検証エラーになることを確認する。ログは `build/tests-vsl-official-present.log` と `build/tests-vsl-official-direct.log` に出る。

### Linux／Chromium での再現

Godot と 4.8.stable の Web テンプレートは既存 README の手順で用意する。Playwright 管理の Chromium を使う場合は、依存導入後に `(cd scripts/browser && npx playwright install chromium)` を実行する。

```bash
./scripts/check.sh
./scripts/check.sh web
node scripts/browser/vsl-contract-pack.mjs
./scripts/check.sh vsl-web
npm ci --prefix scripts/browser
node scripts/browser/vsl-contract.mjs
```

VSL のネイティブ検証だけを実行する場合は `./scripts/check.sh vsl-test`、PowerShell では `.\scripts\check.ps1 -Mode VslTest` を使う。

既設 Chromium を使う場合は `BROWSER_EXECUTABLE` を設定する。検証スクリプトはループバックの一時ポートで両出力を配信し、一時ブラウザコンテキストを使う。結果は `build/vsl-browser/`、ビルドログは `build/vsl-web-import.log` と `build/vsl-web-export.log`、ネイティブログは `build/tests-vsl-*.log` に出る。検証用 Web の手動操作には `python3 -m http.server 8766 --bind 127.0.0.1 --directory build/vsl-web` を実行し、専用ブラウザプロファイルで `http://127.0.0.1:8766/?mode=vsl` を開く。正式配布と試遊用のオリジンは分ける。

## Windows 11 実機受入

対象は Godot `4.8.stable.official.6b1d9928d` の Compatibility。空白のあるフォルダーにリポジトリと Godot を置き、リポジトリ直下で PowerShell を開く。次の `$vslProfile` は再起動後の復元で再利用する。

```powershell
$godotDir = 'C:\Tools\Godot 4.8'
$env:GODOT_BIN = Join-Path $godotDir 'Godot_v4.8-stable_win64_console.exe'
$env:GODOT_EDITOR = Join-Path $godotDir 'Godot_v4.8-stable_win64.exe'
$repo = (Get-Location).Path
$vslProfile = Join-Path $repo 'build\VSL Windows acceptance'
New-Item -ItemType Directory -Force -Path $vslProfile | Out-Null
.\scripts\check.ps1
$originalAppData = $env:APPDATA
try {
    $env:APPDATA = $vslProfile
    & $env:GODOT_BIN --path $repo --log-file (Join-Path $vslProfile 'vsl-launch.log') -- --mode=vsl
}
finally {
    $env:APPDATA = $originalAppData
}
```

1. タイトルから **New game** を選ぶ。開始地点で **Save manual** を使い、二回目は **Confirm manual overwrite** が出ることと **Cancel** で前の保存が残ることを確認する。
2. Enter で案内人に話しかける。Enter で会話2ページと CG を進め、イトの加入を確認する。右へ移動し、`Enter: gate` で Enter。見張り台でさらに右を押し、`Enter: guard` で Enter。
3. **Attack** と石像を選び、勝利後に **Return to exploration**。報酬と到達地点を確認し、`Autosave: saved` を待つ。別の試行では Guard を選んで敗北し、再戦と **Load checkpoint** を確認する。
4. ウィンドウを閉じ、同じ `$vslProfile` で PowerShell 起動を再実行する。**Load autosave** で見張り台、**Load manual** で開始地点を復元する。自動枠の保護を確認し、必要な場合だけタイトルで置換を許可する。両領域の `manual.json`、`auto.json`、`*.bak.json` はプロファイル内の `Godot\app_userdata\<プロジェクト名>\{vsl,proto-006}` にある。ネイティブは単一ライターで実行する。
5. 既存の VSL-003 の手順で VS Code F5 の PROTO-002 と PROTO-006、および PowerShell からの従来起動を確認する。Web も試す場合は公式 4.8.stable テンプレートをインストールし、`.\scripts\check.ps1 -Mode VslWeb` で検証用出力を作る。ブラウザは試遊専用プロファイルを使う。 [VSL-003 の Windows 受入](../vsl-003/README.md#windows-での受入確認)
6. Windows と Godot の版、DPI・画面サイズ、入力、上書き確認、再起動後ロード、敗北からの復旧結果、ログを記録する。架空 fixture の SE は無音なので実機の音声出力は音源を含む承認済みのビルドで確認する。

Windows 11 実機のウィンドウ表示とキーボード、空白のあるパス、VS Code F5、物理音声、手動操作での再起動後ロードと敗北復旧は未確認。Windows の GitHub Actions はヘッドレス検証を行う。


## 検証結果

- Cloud Linux の `./scripts/check.sh vsl-test` は独立666件、実ルート通し53件、起動9経路、ネイティブ隔離19件が成功した。
- PR CI の Chromium では、既存の実 IndexedDB 29件と Godot Web 保存プローブ9件を実行した。通し試遊の画面・ログは `vsl-002b-06-verification`、最終コミットの各ジョブの結果は PR の Checks に掲載される。 [PR #41](https://github.com/hitosh308/the-last-world/pull/41)

## 検証中に記録した失敗

| 環境 | 条件とログ | 状態 |
| --- | --- | --- |
| Cloud Linux、Godot 4.8 headless | `./scripts/check.sh` の既存 Lynx 統合 E03 で、同じシードによる再戦時のスナップショット一致と、操作結果・イベント列の一致が失敗。空の XDG プロファイルでも再現し、基準 SHA の別 worktree の `tests/lynx/integration/run.gd` でも同じ2件を再現した。 | PR CI #119 の Linux／Windows は成功。Cloud での不一致の原因は未確定。 |
| Cloud Chromium `156.0.8078.79` | VSL 保存 Web プローブの実 IndexedDB 29件は成功。`VSL_SAVE_WEB_DIR` を設定した実 Godot プローブで `window.vslSaveProbe` の15秒待機がタイムアウトした。ログは `build/local-vsl-save-browser.log`。 | PR CI #119 の Chromium `161.0.8219.4` では同プローブ9件が成功。ローカルでの起動時間超過の原因は未確定。 |
| PR CI #119、ローカル Chromium | 新規 VSL 試遊の PROTO-006 保存メニューで、Playwright の待機が非同期読み取りを完了する前にボタン座標を渡し、`Input.dispatchMouseEvent: Invalid parameters`。 | 読み取り結果を受け取ってから画面を操作するよう検証コードを修正。 [CI ジョブログ](https://github.com/hitosh308/the-last-world/actions/runs/51703071102/job/159829084638) |
| PR CI #120、Chromium `161.0.8219.4` | 固定戦の石像に Attack を5回選択し、石像の HP 12/64 の場面から敗北した。Cloud Chromium 156 では PROTO-006 の動的メニューを表示直後にクリックすると保存枠が空のままだった。 | CI の固定戦は既存ネイティブ通し検証と同じシード 17 を、検証ビルドの自動操作時に指定する。手動試遊の乱数は通常どおり。既存メニューの既定フォーカスには Enter を送る。 [CI ジョブログ](https://github.com/hitosh308/the-last-world/actions/runs/51703492874/job/159830461741) |
| Cloud Chromium `156.0.8078.79` | VSL の開始地点で手動保存直後に Enter を80 ms押すと、`Timed out: guide dialogue page 1`。最終フレームは `Enter: guide` で探索を続けていた。ログは `build/local-browser-vsl-input.log`。 | 探索では、移動または操作結果を観測するまでキーを押し続けるようにした。 |
| PR CI #121、Chromium `161.0.8219.4` | 固定戦から保存、応答消失後の照合、2タブでの競合、ページ再ロードと保存隔離まで成功。800×600・DPR 2 では、座標をゲーム内の表示領域の比率で換算したため、画面の余白の分だけずれ、New game を押せなかった。 | 検証コードは Godot の最終ビューポート変換を通してクリック座標を求める。 [CI ジョブログ](https://github.com/hitosh308/the-last-world/actions/runs/51704006172/job/159832186722) |
| PR CI #124、Chromium `161.0.8219.4` | DPR 2 の画面で VSL の IndexedDB を拒否し、探索開始と会話まで成功した後、検証側の DB 一覧が Godot の `/userfs` を検出した。 | 拒否時に VSL 専用 DB が作成されていないことを名前で確認する。 [VSL ジョブログ](https://github.com/hitosh308/the-last-world/actions/runs/51704778366/job/159834722753) |
| PR CI #124 初回、既存 Chromium smoke | Hollow Mine 進入後の初回逃走は成功。次の遭遇で `escape-dungeon reaches the escaped screen` が失敗し、期待値 `escaped` に対して実値は `defeat`。 `scripts/browser/battle.mjs:148`。 | 根本原因未確定。 [smoke ジョブログ](https://github.com/hitosh308/the-last-world/actions/runs/51704778366/job/159834722812) |

過去の Chromium では、main CI #88 の初回 `fixed-victory` が期待した勝利に対し敗北。PR #39 の Cloud Chromium 156 では「炎の弧」の演出表示待ち、Reedmarch の下側の道で移動待ちが発生した。各事象は、同一コミットの再実行が成功した場合も根本原因未確定として扱う。 [VSL-002B の障害記録](../vsl-002b/delivery.md) · [PR #39 の検証記録](https://github.com/hitosh308/the-last-world/pull/39)
