# PROTO-007E 探索の試遊

32 px の地形セルと 832 × 576 px の固定見下ろしの描画枠を使う。アッシュフォードは石畳の縁、木造の正面、屋根、護岸、街灯を描き分けた。吹き出しは会話できる人物、矢印は行き先、感嘆符は固定遭遇の目印。近づくと目印の足元に輪が出る。リードマーシュは土色の道と草地、虚ろの坑道は青い岩床と入口・封印周辺の光で区別する。

試作プレイヤーは上下左右それぞれの待機と四コマの歩行を持つ。足元の位置は従来の衝突体の中心に揃えた。歩行コマは実際に進んだ距離に応じて切り替わり、入力を離したときや障害物に押しつけたときは向きを保って待機する。会話中は同じ位置・カメラの探索画面の下に会話欄が重なる。

## Windows 11

[公式 Godot 4.8-stable](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) の Windows 版を展開する。PowerShell で `GODOT_BIN` を展開先に合わせて設定する。リポジトリを取得済みなら、取得手順に代えて `git fetch origin` と `git switch feature/proto-007e` を実行する。

```powershell
git clone --branch feature/proto-007e https://github.com/hitosh308/the-last-world.git
Set-Location the-last-world
$env:GODOT_BIN = 'C:\tools\Godot\4.8\Godot_v4.8-stable_win64_console.exe'
& $env:GODOT_BIN --version
.\scripts\check.ps1
& $env:GODOT_BIN --path . -- --prototype=006 --exploration-art
```

使用版は `4.8.stable.official.6b1d9928d`、レンダラーは Compatibility。戦闘演出も有効にする場合は末尾に `--battle-fx` を加える。

## Web

同じ版の公式エクスポートテンプレートをインストールする。Windows では `.\scripts\check.ps1 -Mode Web`、Linux では `./scripts/check.sh web` で `build/web/` に書き出す。HTTP で配信し、WebGL 2 対応ブラウザで開く。

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

Windows では `python3` の代わりに `py -3` を使える。

- [007E の探索](http://127.0.0.1:8765/?prototype=006&exploration_art=1)
- [007E の探索と戦闘演出](http://127.0.0.1:8765/?prototype=006&exploration_art=1&battle_fx=1)
- [007C の探索](http://127.0.0.1:8765/?prototype=006&design=1)
- [006 の従来入口](http://127.0.0.1:8765/?prototype=006)

同じブラウザとオリジンでは、いずれも同じ 006 の保存枠を使う。

## 15 分試遊

1. 矢印キーまたは WASD で広場を四方向に歩く。キーを離すと待機する。初期位置の南の柵に押しつけても待機する。
2. マラに近づいて `E` で話し、`Esc` で閉じて同じ位置に戻る。移動キーを押したまま閉じたときは、いったん離してから歩く。再び話し、`E` で会話を進めて依頼を受ける。
3. 東の道標を `E` で調べて「リードマーシュ」を選ぶ。道を東に進み、坑道入口の手前で道を一段南に寄って入口を調べる。
4. 虚ろの坑道のランタンの封印から番人戦に入る。勝利画面では「探索へ戻る」、敗北画面では「街へ戻る」を選ぶ。勝利後の報告はマラに話しかける。

## 検証の再実行

```sh
./scripts/check.sh
"$GODOT_BIN" --headless --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx --verify-battle-design
"$GODOT_BIN" --headless --path . --script res://tests/exploration_art/run.gd -- --exploration-art
./scripts/check.sh web
```

Web の配信中に別の端末で実行する。既設の Chromium を使う場合は `BROWSER_EXECUTABLE` に実行ファイルを指定する。Playwright 管理の Chromium は `cd scripts/browser` のあと `npx playwright install chromium` で取得できる。

```sh
npm --prefix scripts/browser ci
node scripts/browser/exploration-art.mjs
npm --prefix scripts/browser run smoke:design
```

## アッシュフォードの比較

同じ開始地点を Chromium の 1120 × 704 で撮影した。

| 007C | 007E |
| --- | --- |
| ![007C の広場](screenshots/ashford-007c.png) | ![007E の広場](screenshots/ashford-007e.png) |

マラとの通常会話は [1120 × 704](screenshots/mara-1120.png) と [1024 × 768](screenshots/mara-1024.png) で撮影した。専用のブラウザ検証は `build/browser-smoke/proto-007e/` に画像を出力する。

## 使用資料

- 007C の探索・会話と起動条件を確認した。[PROTO-007C の試遊手順](../proto-007c/README.md)
- 既存の地形、小物、マラ、道標の 32 px 配置と配色を参照した。[探索素材](../../../assets/exploration/design/README.md)
- 方向ごとの姿勢と接地原点を参照した。[PROTO-007A の規格候補](../proto-007a/01-asset-spec-candidates.md)
- 個人ライブラリの探索画面改訂版とトレーラー v05 は、Cloud のアクセス制限により参照できなかった。改訂版と実装画面の照合は未実施。
