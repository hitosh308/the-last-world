# PROTO-007D 坑道の番人と日本語の戦闘画面

## Windows 11

[Godot 4.8-stable 公式リリース](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) の Windows 版を展開して、PowerShell から起動する。

```powershell
git clone --branch feature/proto-007d https://github.com/hitosh308/the-last-world.git
Set-Location the-last-world
$env:GODOT_BIN = 'C:\tools\Godot\4.8\Godot_v4.8-stable_win64_console.exe'
& $env:GODOT_BIN --version
.\scripts\check.ps1
& $env:GODOT_BIN --path . -- --prototype=006 --design --battle-fx
```

`GODOT_BIN` は手元の展開先に合わせる。バージョンは `4.8.stable.official.6b1d9928d`、レンダラーは GL Compatibility。

## Web

同じバージョンの公式エクスポートテンプレートを導入する。Windows は `.\scripts\check.ps1 -Mode Web`、Linux は `./scripts/check.sh web` を実行し、以下で Web 版を配信する。

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

WebGL 2 対応のブラウザで [デザインと戦闘演出](http://127.0.0.1:8765/?prototype=006&design=1&battle_fx=1) を開く。[デザインのみ](http://127.0.0.1:8765/?prototype=006&design=1) でも試遊できる。同じブラウザ・オリジンの006の保存枠を「セーブ・ロード」から利用できる。

## 試遊ルート

1. アッシュフォードでマラから依頼を受け、東の道標からリードマーシュへ。街道を歩くと通常戦になる。「攻撃」から敵を選び、勝利画面の「探索へ戻る」で戦利品と経験値を確定する。
2. 街道の南を通って虚ろの坑道に入り、「ランタンの封印」を調べる。番人戦ではローワンとシンダーのシンクロが25以上、リンクゲージが45以上なら「リンクアーツ → 炎の弧 → 坑道の番人」を選べる。展開中の異界場に命中し、番人が生存していれば橙の着弾に続いてシアンの法則ブレイクが起こる。育成の詳細は [007B の試遊手順](../proto-007b/README.md#試遊)。
3. 敵の絵または対象ボタンをクリックして対象を確定する。キーボードでは矢印キー・Tab で移動し、Enter で決定、Esc で戻る。着弾前後にクリックや Enter を繰り返し、演出後の入力復帰を確認する。
4. 防御を続けて敗北し、「再戦」から同じ遭遇へ戻る。再び敗北したら「街へ戻る」を選ぶ。「チェックポイントから再開」を選ぶと、最後に保存または読み込みに成功した地点から再開する。

## 自動検証

```sh
./scripts/check.sh
"$GODOT_BIN" --headless --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx --verify-battle-design
./scripts/check.sh web
```

Web 配信中に別の端末から以下を実行する。ブラウザ検証は隔離されたブラウザコンテキストで、上の Godot 検証が `build/` に生成した通常戦用と番人戦用の006保存を読み込む。既設 Chromium を使う場合は `BROWSER_EXECUTABLE` を設定する。

```sh
npm --prefix scripts/browser ci
npm --prefix scripts/browser run smoke:battle-design
```

画像は `build/browser-smoke/proto-007d/` に出力する。

## Chromium の実装画像

| 場面 | 1120 × 704 | 1024 × 768 |
| --- | --- | --- |
| 通常戦 | [戦闘画面](screenshots/normal-1120.png) | [対象選択](screenshots/normal-targets-1024.png) |
| 坑道の番人 | [戦闘画面](screenshots/warden-1120.png) | [対象選択](screenshots/warden-targets-1024.png) |

[炎の弧](screenshots/cinder-arc.png) · [法則ブレイク](screenshots/law-break.png) · [勝利](screenshots/victory.png) · [敗北](screenshots/defeat.png)
