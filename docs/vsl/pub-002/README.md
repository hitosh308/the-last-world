# PUB-002 パブリッシャーロゴの受入手順

## 正式素材

オーナーが商用利用、ゲームへの同梱配布、公開 GitHub への登録を承認した LATEED GAMES 濃紺版 PNG を `assets/publisher/lateed-games-navy.png` に収録している。Godot 4.8 の初回インポートでロスレステクスチャを生成する。配布 PCK はテクスチャと素材の権利情報を収録し、Web の CI は原本のハッシュと両エントリを検査する。 [権利情報](../../../assets/publisher/RIGHTS.json)

## 自動検証

Linux のリポジトリルートで実行する。ブラウザテストは観測用 Web ビルドを起動する。画面比較に使う起動ではロゴ全表示フレームを固定し、時間計測は通常起動で行う。`PUBLISHER_RELEASE_DIR` を指定すると、素材の同梱判定を別途生成した配布用 PCK に対して行う。

```sh
./scripts/check.sh
./scripts/check.sh astera-web
./scripts/check.sh web
node scripts/browser/vsl-contract-pack.mjs
npm ci --prefix scripts/browser
PUBLISHER_IMAGE=official PUBLISHER_RELEASE_DIR="$PWD/build/web" \
  BROWSER_EXECUTABLE=/usr/bin/chromium node scripts/browser/publisher.mjs
```

- 素材欠落時のフォールバックは、別の作業コピーで PNG とインポート設定を除いた観測用 Web をエクスポートし、`PUBLISHER_IMAGE=missing PUBLISHER_WEB_DIR=<出力先>` で確認する。
- `PUBLISHER_IMAGE=fixture` は 330×200、単色 `#F1BA47` のテスト PNG 専用。背景色、幅・高さ制限、縦横比、中央配置を6通りの実ピクセルで検査する。
- 実際のタブ非表示を確認するには、Node.js 22 以上とウィンドウ環境のある Chromium で `PUBLISHER_HEADED=1` を追加する。`PUBLISHER_CASE=background` でこの確認だけを実行できる。
- サイズを絞る場合は、例として `PUBLISHER_CASE=matrix PUBLISHER_VIEWPORT=1920x1080x2` を指定する。
- ブラウザ証跡は `build/publisher-browser/` に出力される。Windows CI のヘッドレス検証では `scripts/check.ps1` が同じネイティブテストを実行する。

## Windows 実機でのオーナー確認

PR の最終コミットをチェックアウトし、Godot 4.8.stable.official.6b1d9928d を導入して PowerShell から実行する。

```powershell
$env:GODOT_BIN = 'C:\Tools\Godot 4.8\Godot_v4.8-stable_win64_console.exe'
& $env:GODOT_BIN --headless --path . --import
& $env:GODOT_BIN --path . --resolution 1120x704 -- --mode=vsl
```

1. 1920×1080、1120×704、1024×768 で起動する。承認済み表示イメージと並べて、濃紺背景、中心、余白、縦横比を確認する。操作なしの起動を録画し、0.35 秒でロゴが全表示、1.65 秒でフェードアウト開始、2.00 秒で T3 フェード開始、2.45 秒で操作可能になることを確認する。
2. 決定・取消・クリック・タップ・ゲームパッドで再起動を繰り返し、0.35 秒より前の入力と以降の入力を比較する。長押し、キーリピート、連打、押下したままタイトルまで待ってから離す操作を試す。最初の新規入力だけで「はじめから」または「つづきから」を操作できることを確認する。
3. 起動中に音が発生しないことを確認する。既存保存枠から再開し、保存とロードを確認する。
4. 配布用 Web をローカル HTTP 配信し、Windows の Chromium で `?mode=vsl` を開く。DPR 1／2、再ロード、ロゴ表示中のタブ移動と復帰、初回のユーザー操作なしでの T3 表示を確認する。
5. Windows x64 の配布版では、EXE と PCK を同じフォルダーに置いて `the-last-world.exe -- --mode=vsl` で起動する。1〜3 のロゴ表示、入力、保存確認を配布版でも行う。

## PUB-001 の例外経路

- ロゴ素材が欠落した場合、既存のタイトル起動経路へ直接進む。
- タイトルの保存枠確認が遅れてもロゴを延長しない。通常のタイトルフェード後に既存の保存枠確認表示を出す。
- Web タブを非表示にした時間は演出の経過時間から除き、復帰時にロゴまたはタイトルフェードの残りを再開する。
- 原本は 1700×1050。標準のロスレスインポートを用い、起動時には配布物内のテクスチャを読み込む。
