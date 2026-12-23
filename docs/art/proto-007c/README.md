# PROTO-007C アッシュフォードとマラの会話

## Windows 11

[Godot 4.8-stable 公式リリース](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) の Windows 版を展開する。PowerShell で実行する。Godot のバージョンは `4.8.stable.official.6b1d9928d`。

```powershell
git clone --branch feature/proto-007c https://github.com/hitosh308/the-last-world.git
Set-Location the-last-world
$env:GODOT_BIN = 'C:\tools\Godot\4.8\Godot_v4.8-stable_win64_console.exe'
& $env:GODOT_BIN --version
.\scripts\check.ps1
& $env:GODOT_BIN --path . -- --prototype=006 --design
```

展開先に合わせて `GODOT_BIN` を設定する。戦闘演出も試す場合は末尾に `--battle-fx` を加える。

## Web

公式 4.8-stable のエクスポートテンプレートを Godot にインストールする。Windows は `.\scripts\check.ps1 -Mode Web`、Linux は `./scripts/check.sh web` で、シングルスレッドの Compatibility 版を `build/web/` に出力する。

```sh
python -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

[探索と会話](http://127.0.0.1:8765/?prototype=006&design=1) を WebGL 2 対応ブラウザで開く。[戦闘演出も有効にする入口](http://127.0.0.1:8765/?prototype=006&design=1&battle_fx=1) も使える。同じブラウザとオリジンで開くと既存の006の保存枠を読み込める。

## 試遊

1. 矢印キーまたは WASD で広場のマラに近づき、`E` で話しかける。画面下の会話欄を `Esc` で閉じるとその場に戻る。移動キーを押したまま閉じた場合は、一度離してから歩き出す。
2. 再び話しかけ、`E` または画面の「依頼を受ける」で受注する。自動保存の結果は画面下に表示される。
3. 東の道標を `E` で調べ、「リードマーシュ」を選ぶ。街道の南側から東へ進み、坑道の入口を調べる。戦闘から帰還し、門番を倒したあとでマラに「討伐を報告する」。
4. 「セーブ・ロード」から手動保存、自動保存の読み込み、街からの再開を選べる。

## 検証

- `./scripts/check.sh` または `.\scripts\check.ps1` で既存4,078件と007C追加24件を検証する。追加検証では旧入口の保存、会話中の位置とカメラ、移動キー保持、キャンセル前後の進行と保存、受注・報告の保存世代、坑道への到達、日本語フォントと表示枠を確認する。
- 007B専用42件は `"$GODOT_BIN" --headless --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx` で検証する。
- Web配信中に `npm --prefix scripts/browser ci`、`npm --prefix scripts/browser run smoke:design` を実行する。PlaywrightのChromiumは `cd scripts/browser` のあと `npx playwright install chromium` で導入できる。既設のChromiumは `BROWSER_EXECUTABLE` で指定できる。比較画像は `build/browser-smoke/proto-007c/` に出力する。

## 探索中と会話中

| 探索中 | マラとの会話中 |
| --- | --- |
| [探索中の画面](exploration.png) | [会話中の画面](dialogue.png) |

[地域選択](regions.png)、[セーブ・ロード](save-menu.png)、[1024 × 768 の会話欄](dialogue-1024x768.png)。
