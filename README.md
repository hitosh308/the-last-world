# THE LAST WORLD ― 終焉の彼方 ―

PROTO-003D は PROTO-002 の見下ろし型探索と、サイドビューのコマンド戦闘をつないだ技術試作です。起動すると街 **Ashford** から探索を始めます。Godot の正式採用は PROTO-008 で判断します。

## Windows 11 で起動する

1. Godot を持っていない場合は [Godot 4.8-stable 公式リリース](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) の `Godot_v4.8-stable_win64.exe.zip` を取得し、通常版とコンソール版を同じフォルダーに展開します。配布物の SHA-512 は [scripts/godot-4.8.sha512](scripts/godot-4.8.sha512) に記録しています。
2. PowerShell で以下を実行します。取得済みのリポジトリでは `git fetch origin` と `git switch feature/proto-003d` で作業ブランチに切り替えます。`$godotDir` は手元の展開先に合わせます。

   ```powershell
   git clone --branch feature/proto-003d https://github.com/hitosh308/the-last-world.git
   Set-Location the-last-world
   $godotDir = 'C:\tools\Godot\4.8'
   $env:GODOT_BIN = Join-Path $godotDir 'Godot_v4.8-stable_win64_console.exe'
   $env:GODOT_EDITOR = Join-Path $godotDir 'Godot_v4.8-stable_win64.exe'
   & $env:GODOT_BIN --version
   .\scripts\check.ps1
   & $env:GODOT_BIN --path .
   ```

   バージョンは `4.8.stable.official.6b1d9928d` です。検証スクリプトはインポート後に PROTO-001/002 の回帰、003B の戦闘ドメイン、003C の戦闘 UI、003D の探索統合テストを実行します。

PowerShell の実行ポリシーで止まる場合は、`powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\check.ps1` で、この実行に限ってポリシーを指定できます。

## 操作と試遊ルート

| 操作 | キー |
| --- | --- |
| 移動 | 矢印キー、WASD |
| 話す、調べる、会話を進める | E |
| 広域画面の選択 | ↑ / ↓ と Enter、またはクリック |
| 会話や広域画面を閉じる | Esc |
| 戦闘コマンド・対象・結果を選ぶ | 矢印キーまたは Tab で移動し、Enter で決定。クリックでも操作可 |
| 戦闘コマンド・対象選択を戻す | Esc |
| 勝利・逃走から探索に戻る | **Return to exploration** |
| 敗北した戦闘を再戦する | **Retry battle** |
| 敗北から起動時点に戻る | **Load checkpoint** |

1. **Ashford** の広場で、右上の NPC **Mara** の近くまで進み、`E` で話します。出発地点の南の柵に向かうと衝突を確認できます。
2. 広場の東にある緑の道標 **Town waystone** を調べ、**Reedmarch** を選びます。
3. **Reedmarch** の街道で東側の宝箱を調べます。さらに東の青い **Mine entrance** へは、街道を一段南に寄ってから東に進みます。**Hollow Mine** は Reedmarch を訪れると広域画面からも選べます。
4. **Hollow Mine** で東に進み、赤い **Lantern seal** を調べて固定遭遇を始めます。Reedmarch と Hollow Mine では、歩き続けると通常遭遇も発生します。固定遭遇の Gate Warden 戦では逃走できません。
5. 洞窟の西側の青い階段 **Steps to Reedmarch** か **Mine waystone** を使って Reedmarch を再訪し、宝箱が空のままであることを確認します。

勝利時は Rowan と Mira の両方が EXP を獲得します。勝利・逃走後は HP/AP とアイテム在庫を引き継ぎ、遭遇した位置から再開します。帰還時の自動回復はありません。移動キーをいったん離してから歩き出せます。敗北時の **Retry battle** は戦闘開始時点、**Load checkpoint** は起動時の Ashford とその時点の所持品・探索状態に戻ります。

## VS Code で編集・デバッグする

VS Code の拡張機能 `geequlim.godot-tools` を入れ、環境変数を設定した PowerShell から `code .` を実行します。LSP を使う場合は、同じ設定の PowerShell から `& $env:GODOT_EDITOR --editor --path .` を実行します。VS Code の「実行とデバッグ」で **Godot: PROTO-002** を選び、F5 で起動します。移動の入口は `src/game/exploration.gd` の `_physics_process` です。

## Web ビルドと Chromium 検証

Web プリセットは Compatibility のシングルスレッド版です。試遊には WebGL 2 対応のブラウザと HTTP サーバーを使います。

### Windows PowerShell

4.8.stable のエクスポートテンプレートを Godot エディタの **Editor → Manage Export Templates** からインストールできます。手動で取得する場合、公式の `Godot_v4.8-stable_export_templates.tpz` を使用し、`Get-FileHash -Algorithm SHA512 <ファイルのパス>` を [固定済みチェックサム](scripts/godot-4.8.sha512) と照合します。

```powershell
.\scripts\check.ps1 -Mode Web
py -3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

[http://127.0.0.1:8765/](http://127.0.0.1:8765/) を Chromium または Chrome で開き、必要に応じて画面をクリックしてから操作します。

### Linux

保存済みの Godot とテンプレートを使う場合は、`GODOT_BIN` と、テンプレートを配置した `XDG_DATA_HOME` を反映します。未セットアップの場合は `./scripts/install-godot-linux.sh` が SHA-512 を検証して公式 Godot とテンプレートを配置します。既定の Godot 本体は `$PWD/.godot-toolchain/Godot_v4.8-stable_linux.x86_64`、Web テンプレートは `${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/4.8.stable/` です。

```bash
"$GODOT_BIN" --version
./scripts/check.sh
./scripts/check.sh web
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

HTTP サーバーの実行中に、別端末から以下を実行します。ブラウザテストには Node.js 20 以上を使います。既設の Chromium を使う場合は `BROWSER_EXECUTABLE` を設定すると、Playwright のブラウザ取得を省略できます。

```bash
npm --prefix scripts/browser ci
# 既設 Chromium を使う例
BROWSER_EXECUTABLE=/usr/bin/chromium npm --prefix scripts/browser run smoke
# Playwright 管理の Chromium を使う場合
(cd scripts/browser && npx playwright install chromium)
npm --prefix scripts/browser run smoke
```

`PROTO_WEB_URL` でテストの URL を変更できます。スクリーンショットは `build/browser-smoke/` に保存されます。GitHub Actions の Linux ジョブは Web 出力とブラウザ検証結果を `proto-002-web` アーティファクトに保存します。Windows ジョブでは、Windows PowerShell で同じ自動テストを実行します。Chromium では実際の Web 版で通常・固定遭遇、戦闘結果、HP/AP の引き継ぎ、敗北からの再戦と復元、既存探索と PROTO-001 を検証します。

Reedmarch の宝箱から坑道までを連続検証するときは、同じ Web ビルドに対して `npm --prefix scripts/browser run smoke:road` を実行します。位置合わせの各補正量をログに出し、画面を `build/browser-smoke/reedmarch/` に保存します。

PROTO-001 を単体で試すには、Godot に `--path . res://scenes/prototype.tscn` を渡すか、[Web の PROTO-001](http://127.0.0.1:8765/?prototype=001) を開きます。

- [PROTO-003 の承認済み戦闘契約と検証計画](docs/battle/proto-003a/README.md)
- [PROTO-002 の設計・検証範囲・スクリーンショット](docs/proto-002.md)
- [PROTO-001 の設計と検証範囲](docs/proto-001.md)
