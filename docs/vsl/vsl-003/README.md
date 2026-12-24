# VSL-003 開発・試遊環境

基準は `bd4cc5fd353a1cdf36d3a927d12ad5d4a6ded48b`。作業開始時の `main` および VSL-002A の分岐点と一致し、既存 CI は成功していた。 [基準コミットの CI](https://github.com/hitosh308/the-last-world/actions/runs/51482225119) · [VSL-002A](https://github.com/hitosh308/the-last-world/pull/31)

## Godot Tools の仕様

調査対象は Godot Tools 2.7.1。マニフェストで `godot` の `launch` が文字列の `additional_options` を受け付ける。Godot 4 用アダプターは、引用符で囲んだ実行ファイルとプロジェクトパス、`--remote-debug`、ブレークポイント引数に続けて、この文字列を追加する。この順序で `--log-file` は Godot 側のオプションとして、区切りの `--` より後ろの3つのフラグはゲーム側の引数として処理される。 [拡張機能のマニフェスト](https://github.com/godotengine/godot-vscode-plugin/blob/7317ea204260dfa0ba9165e52c599f7fb71fa14d/package.json) · [Godot 4 用アダプター実装](https://github.com/godotengine/godot-vscode-plugin/blob/7317ea204260dfa0ba9165e52c599f7fb71fa14d/src/debugger/godot4/server_controller.ts#L193-L293)

両プロファイルは既存の `godotTools.editorPath.godot4` を参照する。Godot Tools は設定中の `${env:GODOT_EDITOR}` を拡張機能のプロセス環境から解決する。最新のプロファイルだけが VS Code の `preLaunchTask` で実行ファイルを確認し、`GODOT_BIN` でヘッドレスインポートを行う。Windows では既設の Windows PowerShell を、Linux では利用可能な場合に PowerShell 7（`pwsh`）を使う。 [環境変数の解決実装](https://github.com/godotengine/godot-vscode-plugin/blob/7317ea204260dfa0ba9165e52c599f7fb71fa14d/src/utils/godot_utils.ts#L246-L270) · [VS Code の起動設定](https://code.visualstudio.com/docs/debugtest/debugging-configuration#_launchjson-attributes)

Godot Tools 2.7.1 のランチャーは、ゲームプロセスの標準エラーと終了コードをそのままデバッグコンソールに通知しない。準備タスクのログは `build/vsl-003/import.log`、Godot が起動してからのログは `build/vsl-003/debug.log` に出る。エンジンがログ作成前に終了したときは、VS Code の **出力 → Godot Debugger** に記録された起動コマンドを確認し、README の PowerShell 起動で `build/vsl-003/launch.log` を取る。 [起動処理とプロセス出力の扱い](https://github.com/godotengine/godot-vscode-plugin/blob/7317ea204260dfa0ba9165e52c599f7fb71fa14d/src/debugger/godot4/server_controller.ts#L283-L294)

## Windows での受入確認

Windows 上の VS Code と F5 の操作は、今回の Linux クラウド環境では未検証。

1. PR ブランチを、可能であれば空白を含むフォルダー（例 `C:\Game Projects\the-last-world`）に取得する。すでに展開してある Godot 4.8 の通常版とコンソール版のパスを [README の初期設定](../../../README.md#windows-11-で起動する)に沿って設定する。Godot 側のフォルダーに空白がある場合も同じ操作で確認できる。
2. 既存の VS Code ウィンドウをすべて閉じ、環境変数を設定した PowerShell から `code .` で開く。**実行とデバッグ**で **Godot: PROTO-006 (Exploration Art + Battle FX)** を選んで **F5**。ターミナルでインポートの終了を、ゲーム画面でアッシュフォードのドット絵と日本語 HUD を確認する。
3. `src/game/exploration.gd` の `_ready()` にブレークポイントを置く。デバッグを終了して **F5** で起動し直し、該当行で停止して変数を確認できることを確かめる。**F5** で再開し、[戦闘演出の試遊手順](../../art/proto-007b/README.md#試遊)に沿って Gate Warden 戦の「炎の弧」を出し、橙色の弧が表示されることを確認する。
4. デバッグを終了し、**Godot: PROTO-002** を選んで **F5**。従来の探索表示で起動し、同じブレークポイントで停止することを確認する。その後に PowerShell から `-Mode Play` で最新試作が単独起動することも確認する。
5. 同じ PowerShell で `$savedGodot = $env:GODOT_BIN` として設定値を控え、`Remove-Item Env:GODOT_BIN` の後に README のインポートコマンドを実行する。未設定のエラーが出たら `$env:GODOT_BIN = $savedGodot` で元に戻す。試遊後のログは `build/vsl-003/` で確認する。
