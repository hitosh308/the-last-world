# THE LAST WORLD ― 終焉の彼方 ―

PROTO-001 は、Godot と GDScript を使い、Codex と VS Code で 2D RPG の開発・テスト・Web ビルドを回せるか確かめる技術試作です。画面上のマーカーを矢印キーまたは WASD で移動すると、右側の座標と移動状態が更新されます。フィールド名、説明、初期座標、移動速度は JSON から読み込みます。Godot の正式採用は PROTO-008 で判断します。

## Windows 11 で起動する

1. [Godot 4.8-stable 公式リリース](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) から `Godot_v4.8-stable_win64.exe.zip` を取得し、通常版とコンソール版を同じディレクトリに展開します。公式配布物の SHA-512 は [scripts/godot-4.8.sha512](scripts/godot-4.8.sha512) に記録しています。
2. PowerShell で以下を実行します。すでにクローン済みの場合はリポジトリを開き、対象ブランチに切り替えてください。`$godotDir` は手元の展開先に合わせます。

   ```powershell
   git clone --branch feature/proto-001 https://github.com/hitosh308/the-last-world.git
   Set-Location the-last-world
   $godotDir = 'C:\tools\Godot\4.8'
   $env:GODOT_BIN = Join-Path $godotDir 'Godot_v4.8-stable_win64_console.exe'
   $env:GODOT_EDITOR = Join-Path $godotDir 'Godot_v4.8-stable_win64.exe'
   & $env:GODOT_BIN --version
   .\scripts\check.ps1
   & $env:GODOT_BIN --path .
   ```

   バージョンは `4.8.stable.official.6b1d9928d` です。スクリプトはインポートに続いて自動テストを実行します。起動後は、マーカーの初期座標 `X 359 / Y 206` と、キー操作に伴う座標・状態の変化を確認できます。

PowerShell の既定ポリシーでローカルスクリプトが止まる場合は、`powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\check.ps1` でこの実行に限ってポリシーを指定できます。

## VS Code で編集・デバッグする

1. VS Code の拡張機能 `geequlim.godot-tools` をインストールします。
2. 上記と同じ PowerShell で `code .` を実行し、リポジトリのルートを開きます。既に起動している VS Code に環境変数が反映されていない場合は、VS Code を一度閉じて同じ PowerShell から起動し直します。
3. 補完が必要な場合は、別の PowerShell で `& $env:GODOT_EDITOR --editor --path .` を実行して Godot エディタを開きます。その PowerShell にも環境変数を設定してください。拡張機能は起動中の Godot エディタの LSP に接続します。
4. VS Code の「実行とデバッグ」で **Godot: PROTO-001** を選び、F5 で起動します。移動の確認には `src/game/prototype.gd` の `_physics_process` にブレークポイントを置けます。ファイルを編集したら統合ターミナルから `.\scripts\check.ps1` を再実行します。

Godot エディタのパスは `GODOT_EDITOR`、コマンド実行用のパスは `GODOT_BIN` で切り替えられます。シーンは `scenes/prototype.tscn` をコードとして編集できます。

## Web ビルドをローカルで試す

Web プリセットは Compatibility のシングルスレッド版です。ブラウザでの試遊には WebGL 2 とローカル HTTP サーバーが必要です。

### Windows PowerShell

Godot エディタの **Editor → Manage Export Templates** から 4.8.stable のテンプレートをインストールします。手動で取得する場合は公式リリースの `Godot_v4.8-stable_export_templates.tpz` を使用し、`Get-FileHash -Algorithm SHA512 <ファイルのパス>` の結果を [固定済みチェックサム](scripts/godot-4.8.sha512) と照合できます。

```powershell
.\scripts\check.ps1 -Mode Web
py -3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

[http://127.0.0.1:8765/](http://127.0.0.1:8765/) をブラウザで開きます。必要に応じて画面をクリックしてから、矢印キーと WASD の両方で移動し、フィールド名、説明、座標と移動状態の変化を確認します。

### Linux と CI

Linux x86-64 では Bash、curl、unzip、sha512sum を使用します。ローカル配信には Python 3、ブラウザテストには Node.js 20 以上が必要です。

```bash
./scripts/install-godot-linux.sh
export GODOT_BIN="$PWD/.godot-toolchain/Godot_v4.8-stable_linux.x86_64"
./scripts/check.sh
./scripts/check.sh web
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

インストーラは公式リリースの Godot とテンプレートを SHA-512 で検証します。Linux では Web 用のシングルスレッドテンプレートのみを `${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/4.8.stable/` に展開します。ダウンロード先は `GODOT_TOOLCHAIN_DIR` で変更できます。

HTTP サーバーを起動した状態で、別の端末から以下を実行すると Chromium で再現できます。

```bash
npm --prefix scripts/browser ci
(cd scripts/browser && npx playwright install chromium)
npm --prefix scripts/browser run smoke
```

描画環境に Chromium が既にある場合は、`BROWSER_EXECUTABLE` に実行ファイルを指定して Playwright のダウンロードを省略できます。スモークテストの起動 URL は `PROTO_WEB_URL` で変更でき、スクリーンショットは `build/browser-smoke/` に保存されます。

GitHub Actions は Linux のインポート・テスト・Web ビルド・ブラウザ検証と、Windows PowerShell のインポート・テストを実行します。Web ビルドと画面キャプチャは Actions の `proto-001-web` アーティファクトから取得できます。

## ディレクトリ

| パス | 役割 |
| --- | --- |
| `project.godot`, `export_presets.cfg` | プロジェクト、入力、Web エクスポート設定 |
| `scenes/` | テキスト形式のシーン |
| `src/domain/`, `src/data/` | 移動ルール、JSON の読み込みと検証 |
| `src/game/`, `src/view/` | シーン進行、2D 描画、HUD |
| `data/`, `assets/` | JSON、アイコン、フォントとライセンス |
| `tests/`, `scripts/` | 自動テスト、セットアップ・ビルド・ブラウザ検証用スクリプト |
| `docs/`, `.vscode/`, `.github/workflows/` | 設計、IDE 設定、CI |

[PROTO-001 の設計と検証範囲](docs/proto-001.md)
