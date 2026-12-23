# PROTO-007F 育成・装備の日本語試遊

## Windows 11

[Godot 4.8-stable 公式リリース](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) の Windows 版を展開する。PowerShell で `GODOT_BIN` を展開先に合わせて設定する。バージョンは `4.8.stable.official.6b1d9928d`、レンダラーは GL Compatibility。

```powershell
git clone --branch feature/proto-007f https://github.com/hitosh308/the-last-world.git
Set-Location the-last-world
$env:GODOT_BIN = 'C:\tools\Godot\4.8\Godot_v4.8-stable_win64_console.exe'
& $env:GODOT_BIN --version
.\scripts\check.ps1
& $env:GODOT_BIN --path . -- --prototype=006 --design
```

## Web

同じバージョンの公式エクスポートテンプレートを導入する。Windows は `.\scripts\check.ps1 -Mode Web`、Linux は `./scripts/check.sh web` を実行する。

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

WebGL 2 対応ブラウザで [PROTO-006 デザインモード](http://127.0.0.1:8765/?prototype=006&design=1) を開く。Windows で Python Launcher を使う場合は `python3` を `py -3` に置き換える。

## 試遊

1. アッシュフォードで **G** を押す。左側で人物とリンクスの個体を選び、「状態」でレベル・経験値、HP/AP、シンクロ、リンクゲージ、学習データを確認する。
2. 「リンク・進化」でミラとのリンク交換を選び、「取消」と「決定」を試す。リンク交換の後に「装備」を見ると、現在のジョブに合わない装備の効果が無効になることを確認できる。
3. 「アーツ継承」では習得済みアーツを継承し、複数設定があるときは「上へ」「下へ」で優先順を変える。「編成」では出場枠と控えを確認する。「リンク・進化」の進化候補では必要な学習データや素材の不足を確認できる。
4. 「装備」では武器、防具、装飾品1と2の各枠を切り替えられる。共有所持品から候補を選ぶと、現在と変更後の装備、基本補正、追加効果、能力値の差が表示される。ボタンで装備または解除する。装備不可の候補も理由を確認できる。「探索へ戻る」で育成画面を閉じる。

同名のリンクスや装備には画面内の識別用番号を付けた。人物名、リンクス名、ジョブ名、アーツ名、装備名、追加効果にはカタログまたは既存の日本語表記を使用した。

| 原名・素材ID | 試用表記 |
| --- | --- |
| `warden_core` | 番人の核 |

## 再検証

Linux の保存済み Godot は `GODOT_BIN` と `XDG_DATA_HOME` で指定する。既存スイートと戦闘追加検証の合計は 4,175 件。

```sh
./scripts/check.sh
"$GODOT_BIN" --headless --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx --verify-battle-design
"$GODOT_BIN" --headless --path . --script res://tests/lynx/design/run.gd -- --prototype=006 --design
./scripts/check.sh web
```

追加のネイティブ検証は、習得済みアーツ2つと比較用装備を入れた検証専用の006保存を `build/proto-007f-growth.json` に出力する。WebのHTTP配信中に Chromium で次を実行する。テストは独立したブラウザコンテキストに保存を読み込み、両サイズで実際の描画と入力を確認する。画像は `build/browser-smoke/proto-007f/` に出力する。

```sh
npm --prefix scripts/browser ci
BROWSER_EXECUTABLE=/usr/bin/chromium node scripts/browser/growth-design.mjs
```

## 日本語フォント

専用の Noto Sans JP サブセット（ウェイト400）を使う。原版は既存素材と同じ [Google Fonts の固定リビジョン](https://github.com/google/fonts/tree/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/notosansjp) から取得した。ライセンスは [SIL Open Font License 1.1](../../../assets/fonts/OFL-NotoSansJP.txt)。

```sh
mkdir -p build
fonttools varLib.instancer 'NotoSansJP[wght].ttf' wght=400 -o build/NotoSansJP-Regular.ttf
cat src/view/lynx/*.gd src/game/lynx_ui/*.gd src/view/battle/battle_text_ja.gd \
    data/battle/*.json data/lynx/*.json data/equipment/*.json > build/growth-font-text.txt
pyftsubset build/NotoSansJP-Regular.ttf --unicodes=U+0020-007E --text-file=build/growth-font-text.txt \
    --output-file=assets/lynx/design/NotoSansJP-Growth.ttf --name-IDs='*'
```

## 実Webの画面

Godot 4.8.stable の Compatibility エクスポートを Chromium 156、DPR 1 で検証した。両サイズで確認ダイアログの決定と取消、継承順、装備の比較・交換・解除、装備不可理由と比較欄のスクロール、探索への復帰を確認した。手動保存枠の内容を読み取り、確定した4操作が元のアーツ・装備・リンクスIDとリビジョンに反映されていることを照合した。

| 場面 | 1120 × 704 | 1024 × 768 |
| --- | --- | --- |
| 人物・リンクスの状態 | [状態](screenshots/overview-1120.png) | [状態](screenshots/overview-1024.png) |
| リンク・進化 | [進化候補と不足理由](screenshots/links-1120.png) | [リンク交換の確認](screenshots/link-confirmation-1024.png) |
| 継承の並べ替え | [並べ替え後](screenshots/inheritance-1120.png) | [並べ替え後](screenshots/inheritance-1024.png) |
| 編成 | [出場枠と控え](screenshots/formation-1120.png) | [出場枠と控え](screenshots/formation-1024.png) |
| 装備比較 | [同名装備の比較](screenshots/comparison-1120.png) | [同名装備の比較](screenshots/comparison-1024.png) |
| 解除 | [解除の比較](screenshots/unequip-preview-1120.png) | [解除後](screenshots/unequipped-1024.png) |
| 装備不可 | [ジョブによる制限](screenshots/unavailable-1120.png) | [ジョブによる制限](screenshots/unavailable-1024.png) |
| 探索復帰 | [アッシュフォード](screenshots/exploration-1120.png) | [アッシュフォード](screenshots/exploration-1024.png) |
