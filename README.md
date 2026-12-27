# THE LAST WORLD ― 終焉の彼方 ―

PROTO-003D は PROTO-002 の見下ろし型探索と、サイドビューのコマンド戦闘をつないだ技術試作です。起動すると街 **Ashford** から探索を始めます。Godot の正式採用は PROTO-008 で判断します。

## Windows 11 で起動する

1. Godot 4.8 をすでに展開している場合は、そのフォルダーを使います。初めて用意する場合は [Godot 4.8-stable 公式リリース](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable) の `Godot_v4.8-stable_win64.exe.zip` を取得し、通常版とコンソール版を同じフォルダーに展開します。配布物の SHA-512 は [scripts/godot-4.8.sha512](scripts/godot-4.8.sha512) で確認できます。
2. PowerShell で、`project.godot` があるリポジトリのフォルダーを開きます。取得済みのフォルダーがあれば、そこに移動して使用するブランチを選びます。初めて取得する場合は `git clone https://github.com/hitosh308/the-last-world.git` の後に `Set-Location the-last-world` を実行します。
3. 下の `$godotDir` を実際の展開先に合わせます。フォルダー名に空白があっても、そのまま一重引用符で囲みます。

   ```powershell
   $godotDir = 'C:\Tools\Godot 4.8'
   $env:GODOT_BIN = Join-Path $godotDir 'Godot_v4.8-stable_win64_console.exe'
   $env:GODOT_EDITOR = Join-Path $godotDir 'Godot_v4.8-stable_win64.exe'
   & $env:GODOT_BIN --version
   ```

   バージョンは `4.8.stable.official.6b1d9928d` です。環境変数はこの PowerShell と、ここから起動するアプリケーションで利用できます。

### PowerShell から試遊する

初回やアセット更新後は、プロジェクトをインポートします。

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\vsl-003-launch.ps1 -Mode Import
```

最新試作（PROTO-006、探索グラフィック、戦闘エフェクト）を起動します。ウィンドウを閉じると PowerShell に戻ります。

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\vsl-003-launch.ps1 -Mode Play
```

Godot を直接起動する場合は、最新試作に `& $env:GODOT_BIN --path . -- --prototype=006 --exploration-art --battle-fx`、従来の PROTO-002（探索と v1 戦闘）に `& $env:GODOT_BIN --path .` を使います。PROTO-005、004、001 は、それぞれ末尾に `-- --prototype=005`、`-- --prototype=004`、`-- --prototype=001` を付けます。

回帰テストは `.\scripts\check.ps1` で実行できます。PowerShell の実行ポリシーで止まる場合は `powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\check.ps1` を使います。

## 操作と試遊ルート

### PROTO-006の坑道調査

Windows PowerShell で `& $env:GODOT_BIN --path . -- --prototype=006` を実行するか、Web の [`?prototype=006`](http://127.0.0.1:8765/?prototype=006) を開きます。Godot は `4.8.stable.official.6b1d9928d` を使います。

1. Ashford の Mara に `E` で話し、**Accept request** を選びます。東の道標から Reedmarch へ移動し、宝箱の東で街道を一段南に寄って **Mine entrance** を調べます。
2. Hollow Mine で東の **Lantern seal** に近づき、**Save / Load → Save to manual slot** を選びます。保存完了の表示を確認して終了し、同じ枠から通常ロードすると坑道の着地点に戻ります。
3. **Lantern seal** から Gate Warden に挑み、敗北画面の **街へ戻る** で Ashford に帰還します。所持品・装備・EXP・依頼進行を引き継ぎ、全員が全快します。**Retry battle** で同じ戦闘に再挑戦でき、**Load checkpoint** で現在のプレイで最後に保存またはロードに成功したチェックポイントへ戻れます。
4. Reedmarch で通常戦に勝って育成し、`G` → **Equipment** で Rowan の武器に **葦原の剣** を装備します。Gate Warden 戦では同行する狐を先に倒し、通常攻撃と回復で番人を倒せます。**Return to exploration** で勝利報酬を確定し、Ashford の Mara に **Report victory** を選びます。

自動枠には受注、初回入坑、固定戦の勝利帰還、報告を保存します。**Save / Load** の **街から再開** は選んだ枠から全快して Ashford に到着します。探索中の **街へ戻る** は現在の確定状態を使います。どちらも保存枠を読み取り専用で扱います。保存できなかった場合はメニューの **Retry manual save** または **Retry autosave** から確定済みの状態を再試行できます。

Linux は `./scripts/check.sh`、Windows は `.\scripts\check.ps1` で既存4,038件と006Dの40件を検証します。Web の実出力を HTTP で配信した状態で `npm --prefix scripts/browser run smoke:story` を実行すると、Chromiumの同一オリジン・永続プロファイルでページ再読み込みとタブ再作成を含む試遊を検証できます。画像は `build/browser-smoke/proto-006/` に保存されます。

### PROTO-007Cの街と会話

ネイティブは `-- --prototype=006 --design`、Web は [`?prototype=006&design=1`](http://127.0.0.1:8765/?prototype=006&design=1) で、アッシュフォードのドット絵と日本語の探索・会話表示を試遊できます。比較画像と操作は [PROTO-007Cの試遊手順](docs/art/proto-007c/README.md) を参照してください。

### PROTO-007Bの戦闘演出

Gate Warden 戦の演出を試すには、ネイティブで `-- --prototype=006 --battle-fx`、Web で [`?prototype=006&battle_fx=1`](http://127.0.0.1:8765/?prototype=006&battle_fx=1) を指定します。炎の弧と法則ブレイクを出す操作、比較画像、追加検証は [PROTO-007Bの試遊手順](docs/art/proto-007b/README.md) を参照してください。

### PROTO-005の装備デモ

1. `-- --prototype=005 --demo` または Web の `?prototype=005&demo=1` で起動します。Ashford の東の緑の道標で `E` を押し、**Reedmarch** を選びます。街道を一段南に下り、東に進むと狐に遭遇します。
2. **Attack** で狐を倒し、**Return to exploration** を選びます。HUD に **Equipment acquired** と **葦織りの上着** が表示されます。デモの初戦は `encounter-1`、戦闘シード17、戦利品シード9です。
3. `G` を押して **Equipment** の **Armor** を開き、所持品から `encounter-1:equipment:map:reedmarch` を選びます。同名の初期装備は守備+1、新しい個体は守備+3です。比較に **Physical defense** の **(+2)** が表示されます。**Equip selected item** で装備し、**Close** で探索に戻って歩くと、次の戦闘の開始能力に反映されます。
4. 武器を試すには、**Equipment → Weapon** で Rowan に **葦原の剣** を装備し、**Link & evolve** で Mira とリンクを交換します。Dew とリンクすると武器枠に **Inactive** が表示され、Cinder に戻すと効果が復帰します。
5. Reedmarch の道標で **Hollow Mine** を選び、**Lantern seal** から Gate Warden に挑みます。狐を先に倒し、必要に応じて Mend やアイテムで回復しながら番人を攻撃します。勝利帰還で固有装備 **番人の大槌** を取得できます。

005（デモを含む）は試遊用に敵の物理攻撃力・アーツ威力を基準の約70%に調整しています。勝利して探索へ戻ると全員のHP・APが全快し、戦闘不能の仲間も復帰します。逃走ではHP・APを引き継ぎます。005では装備と育成報酬を勝利帰還時に確定します。敗北後の再戦では同じ遭遇の戦利品条件を使い、チェックポイント復元では探索・育成と一緒に装備の所持品と装備枠が開始時点に戻ります。

### PROTO-004と共通の探索操作

PROTO-004を選んだ場合は探索中の **Lynxes [G]** から育成・編成画面を開きます。**Link & evolve** でリンク交換と進化、**Inheritance** で習得済みアーツの継承、**Formation** で出場枠を操作できます。**Close** で探索に戻ります。勝利帰還後に育成画面を開くと、人物EXP、所持個体の学習データ、ペアのシンクロ、リンクゲージ、習得進捗を確認できます。逃走帰還ではHP/AP、在庫、リンクゲージを引き継ぎます。

Gate Wardenの異界場にはCinderの通常アーツ「火花」で干渉できます。法則ブレイクで場に依存する技が一時停止します。通常攻撃と回復でHPを削り切るルートでも勝利できます。敗北時は **Retry battle** で同じ戦闘開始状態へ戻り、**Load checkpoint** で起動時の探索と育成状態を復元します。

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

勝利時は Rowan と Mira の両方が EXP を獲得します。勝利・逃走後は遭遇した位置から再開し、アイテム在庫を引き継ぎます。従来版と004はHP/APも引き継ぎ、005では勝利帰還時に全員のHP/APが全快します。移動キーをいったん離してから歩き出せます。敗北時の **Retry battle** は戦闘開始時点、**Load checkpoint** は起動時の Ashford とその時点の所持品・探索状態に戻ります。

## VS Code で編集・デバッグする

1. VS Code の拡張機能で **Godot Tools**（`geequlim.godot-tools`、確認済みバージョンは 2.7.1）を入れます。
2. VS Code が開いている場合はウィンドウをすべて閉じます。上で環境変数を設定した PowerShell から `code .` を実行し、`project.godot` があるフォルダーを開きます。
3. 左側の **実行とデバッグ**（`Ctrl+Shift+D`）を開き、上部の一覧から **Godot: PROTO-006 (Exploration Art + Battle FX)** を選んで **F5** を押します。起動前タスクが `GODOT_BIN` でインポートし、Godot Tools が `GODOT_EDITOR` でゲームをデバッガ付きで起動します。準備が失敗した場合は端末で原因を解消してから F5 を押し直します。
4. 従来の試作は同じ一覧から **Godot: PROTO-002** を選び、**F5** を押します。初回やアセット更新後は、先に上記のインポート手順を実行します。

ブレークポイントは、たとえば `src/game/exploration.gd` の `_physics_process` の実行行を開き、行番号の左側をクリックして設定します。停止中の再開は **F5**、デバッグの終了は **Shift+F5** です。入力補完などの LSP を使う場合は、設定済みの PowerShell から `& $env:GODOT_EDITOR --editor --path .` を実行します。

新しいアステラ港は、一覧の最初にある **Godot: Astera Harbor R3** を選んで **F5** を押すと、代表区画から試遊できます。ゲームの進行に沿って確認するときは **Godot: Astera VSL (registered R3)** を選びます。[素材の準備と本編の描画接続範囲](docs/vsl/g1-map-base-int-01/README.md)

### 起動できないとき

| 症状 | 確認する場所 |
| --- | --- |
| `GODOT_BIN is not set` / `GODOT_EDITOR is not set` | PowerShell で上の環境変数を設定し、そこから VS Code を開き直します。`GODOT_BIN` はコンソール版、`GODOT_EDITOR` は通常版です。 |
| `points to a missing Godot executable` | エラーに表示されたファイルを確認し、展開先とファイル名を直します。 |
| `Godot import failed` | VS Code の **ターミナル** と `build/vsl-003/import.log` で、最初の `ERROR:` や終了コードを確認します。 |
| F5 の準備は通るがゲームが開かない | VS Code の **出力 → Godot Debugger** と **デバッグ コンソール**、`build/vsl-003/debug.log` を確認します。ログが `Waiting for Godot Tools to launch the game.` のままなら、Godot がログを書き始める前の状態です。 |
| PowerShell からの起動が失敗する | 端末と `build/vsl-003/launch.log` を確認します。F5 の起動に失敗した場合も、PowerShell から同じ試作を起動すると Godot 本体の出力を確認できます。 |

Windows 実機での確認方法は [VSL-003 の受入手順](docs/vsl/vsl-003/README.md#windows-での受入確認)を参照してください。

## Web ビルドと Chromium 検証

Web プリセットは Compatibility のシングルスレッド版です。試遊には WebGL 2 対応のブラウザと HTTP サーバーを使います。

### Windows PowerShell

4.8.stable のエクスポートテンプレートを Godot エディタの **Editor → Manage Export Templates** からインストールできます。手動で取得する場合、公式の `Godot_v4.8-stable_export_templates.tpz` を使用し、`Get-FileHash -Algorithm SHA512 <ファイルのパス>` を [固定済みチェックサム](scripts/godot-4.8.sha512) と照合します。

```powershell
.\scripts\check.ps1 -Mode Web
py -3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

Chromium または Chrome で試遊プロファイルを開きます。必要に応じて画面をクリックしてから操作します。 [従来の探索とv1戦闘](http://127.0.0.1:8765/) · [PROTO-004](http://127.0.0.1:8765/?prototype=004) · [PROTO-005](http://127.0.0.1:8765/?prototype=005) · [PROTO-005 装備デモ](http://127.0.0.1:8765/?prototype=005&demo=1)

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
BROWSER_EXECUTABLE=/usr/bin/chromium npm --prefix scripts/browser run smoke:equipment
# Playwright 管理の Chromium を使う場合
(cd scripts/browser && npx playwright install chromium)
npm --prefix scripts/browser run smoke
npm --prefix scripts/browser run smoke:lynx
npm --prefix scripts/browser run smoke:equipment
```

`PROTO_WEB_URL` でテストの URL を変更できます。スクリーンショットは `build/browser-smoke/` に保存されます。GitHub Actions の Linux ジョブは Web 出力とブラウザ検証結果を `proto-002-web` アーティファクトに保存します。Windows ジョブでは、Windows PowerShell で同じ自動テストを実行します。Chromium では実際の Web 版で通常・固定遭遇、戦闘結果、HP/AP の引き継ぎ、敗北からの再戦と復元、既存探索と PROTO-001 を検証します。 `smoke:lynx` は `?prototype=004` を開き、育成・編成、通常戦からの成長とゲージ継続、逃走、固定戦の異界場、敗北・再戦・復元を確認します。スクリーンショットは `build/browser-smoke/proto-004/` に保存されます。既設ブラウザで実行するときはこのコマンドにも `BROWSER_EXECUTABLE` を設定します。

Reedmarch の宝箱から坑道までを連続検証するときは、同じ Web ビルドに対して `npm --prefix scripts/browser run smoke:road` を実行します。位置合わせの各補正量をログに出し、画面を `build/browser-smoke/reedmarch/` に保存します。

`smoke:equipment` は `?prototype=005&demo=1` を開き、同梱の装備カタログを使う実際の Web 版で、狐戦から勝利帰還、HUD の取得表示、装備比較と確定、次の遭遇までを確認します。スクリーンショットは `build/browser-smoke/proto-005/` に保存されます。

PROTO-001 を単体で試すには、Godot に `--path . res://scenes/prototype.tscn` を渡すか、[Web の PROTO-001](http://127.0.0.1:8765/?prototype=001) を開きます。

- [PROTO-004の共通契約とE01〜E05の受入条件](docs/lynx/proto-004a/README.md)
- [PROTO-003 の承認済み戦闘契約と検証計画](docs/battle/proto-003a/README.md)
- [PROTO-002 の設計・検証範囲・スクリーンショット](docs/proto-002.md)
- [PROTO-001 の設計と検証範囲](docs/proto-001.md)
- [PROTO-007D の日本語戦闘画面と試遊手順](docs/art/proto-007d/README.md)
