# PROTO-008 技術試作総合評価報告書

**THE LAST WORLD ― 終焉の彼方 ― の約1時間の品質検証版に向け、Godot＋GDScriptの正式採用を技術面から推奨する。** 最新版のWeb上で受注から番人撃破、報告、再読み込み後の両枠ロードまで到達した。戦闘・育成・装備・保存の境界を自動検証でき、CompatibilityのWeb releaseとWindows PowerShell検証を同じCIで再現できる。オーナーのWindows試遊評価は技術試作として十分。正式採用と次工程着手の最終判断はオーナーが行う。 [通しプレイ](playthrough.md) [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/51431026506)

Cloudのソフトウェア描画では探索約6 FPS、番人戦のFX使用後は約4 FPSだった。品質検証版の最初の区間で、Windows実機の性能と人間の試遊時間、4人編成の可読性、代表素材一式の制作速度を測る。これらは約1時間版の品質、制作規模、運用工数を決めるための未確認事項。 [性能測定](performance.md) [制作効率・引継ぎ](production.md)

## 基準と対象

- リポジトリは `hitosh308/the-last-world`。着手時のGitHub `main` と作業ブランチの基準は `8d4ae0d02cb1b05fdbed8a40e3f95f409f352436`。基準CIの初回でLinuxとWindowsの成功を確認してから `feature/proto-008` を開始した。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/8d4ae0d02cb1b05fdbed8a40e3f95f409f352436) [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/51431026506)
- 保存済みCloud環境 `the-last-world-dev` の公式Godot・テンプレートを使用した。Godot `4.8.stable.official.6b1d9928d`、GL Compatibility、Webはシングルスレッド。検証時のGodot設定・キャッシュの保存先だけを作業領域に設定した。最初のインポートでは既定パスへの書き込みが拒否されたが、この切替後にインポートと検証を完走した。 [Webプリセット](../../export_presets.cfg) [検証手順](#再現)
- オーナーの評価は依頼時の「いろいろと直したいところはあるが、プロトとしての技術確認としては十分」。個別機能を全件確認した結果、Windowsでのクリア時間、FPSは未報告。

## 最終回帰検証

| 検証 | 結果 | 根拠 |
| --- | --- | --- |
| 通常ヘッドレス | **4,020件成功** | 15ランナーの最終集計。 [内訳](evidence/native-summary.txt) |
| 007B/D戦闘専用 | **73件成功** | 007B 42件、007D 31件。同一ランナーの別集計。 [内訳](evidence/native-summary.txt) |
| 007E探索専用 | **20件成功** | 007E専用ランナー。 [内訳](evidence/native-summary.txt) |
| 007F育成・装備専用 | **52件成功** | 007F専用ランナー。 [内訳](evidence/native-summary.txt) |
| Web release | **成功** | 必須HTML/JS/PCK/Wasmを確認し、実ゲームをHTTPループバックで起動。未圧縮合計36,147,496 B、ZIP 13,394,630 B。 [内訳・SHA-256](evidence/web-manifest.txt) |
| 既存Chromium回帰 | **基準CIで成功** | D04と探索、004E、005D、006D、007C、007D。指定基準コミットの成功実績を採用。 [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/51431026506) |
| 007E専用Chromium | **1120×704成功、1024×768で既存テストの誤検出** | 旧006とのセーブ互換、歩行・会話・入坑・敗北帰還を1120×704で確認。1024×768はマラのスプライト色の判定で再現性のある失敗。HUD判定による補助検証で1024×768の会話から敗北帰還まで通過。 [初回ログ](evidence/browser-007e-first.txt) [再試行](evidence/browser-007e-retry-1024.txt) [補助検証ログ](evidence/browser-007e-prompt-1024.txt) |
| 007F専用Chromium | **両サイズ成功** | 1120×704・1024×768でリンク交換、継承順、装備比較・変更と探索復帰を確認。統合確認ブランチの007E/F組合せCIにも成功実績がある。 [007Fログ](evidence/browser-007f.txt) [組合せCI](https://github.com/hitosh308/the-last-world/actions/runs/51361874601) |
| 旧006A/Bの独立Web保存ハーネス | **隔離した検証ビルドで成功** | 006Aは生成物に既存のIndexedDBスクリプトを同梱。006Bは現行HTMLヘッドにより既存エクスポーターが置換エラーになるため、検証コピーに限り置換前提を現行設定に合わせた。実Chromiumで世代、再読み込み、異常・競合、破損復旧を確認。 [006Aログ](evidence/browser-006a.txt) [006Bエクスポートエラー](evidence/browser-006b-export-original.txt) [006Bブラウザログ](evidence/browser-006b.txt) |
| 新規プロファイルの006通しプレイ | **成功** | クエスト完了まで自動操作4分45.405秒、セーブ・両枠再ロードまで5分25.079秒。 [画面・区間時間](playthrough.md) |

ローカルの合計は**4,165件、失敗0件**。 `tests/run.gd` の001/002集計82件は最終110件に内包され、004Bの小分類とFIX01も最終579件に内包される。007C 24件は通常4,020件に内包。旧資料の4,175件は、通常4,020件＋戦闘専用73件＋途中集計82件と一致する。Windowsでの同じランナーの実行、CIの再実行、ブラウザシナリオはこの件数に加えていない。 [根拠ログ](evidence/native-summary.txt) [通常ランナーの集計](../../tests/run.gd) [旧集計](../art/proto-007f/README.md)

## 完了基準の評価

| # | 完了基準 | 評価 | 根拠 | 残課題 |
| --- | --- | --- | --- | --- |
| 1 | Codex＋IDEを中心とする開発体制 | 技術成立 | 001〜007の実装・PR履歴、テキストのGodotシーン・GDScript・データ、VS Code設定とCloudの再現作業。 [制作実績](production.md) | 最新試作用のIDE起動構成、素材更新後の導入手順を整える |
| 2 | GitHub Actionsによる自動テスト・ビルド | 合格 | 指定mainでLinuxのWeb・ChromiumとWindowsのPowerShellが成功。Cloudで4,165件成功、Web出力も生成。 [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/51431026506) | D04の実行安定性 |
| 3 | ブラウザで最初から最後までプレイ可能 | 合格 | 新規プロファイル、指定フラグでクエスト完了と両枠再ロードを実操作で確認。 [通しプレイ](playthrough.md) | 人間の操作時間と難度・導線の評価 |
| 4 | 戦闘・異界場・法則ブレイク | 合格 | 通常・番人戦を実Webで勝利。専用条件で炎の弧・法則ブレイク・入力復帰、ヘッドレスで異界場の復元を確認。 [再現根拠](playthrough.md#専用の再現検証) | 実機の演出負荷、4人編成でのUI確認 |
| 5 | リンクチェンジ・装備・ドロップ・継承 | 合格 | 通常ルートで成長・ドロップ・装備。専用保存で交換と継承順を操作し、保存後のIDを照合。 [通しプレイ](playthrough.md) [007Fログ](evidence/browser-007f.txt) | 量産時の装備・継承・編成データと説明の設計 |
| 6 | 手動・自動セーブとロード | 合格 | 実Webで自動4段階、手動保存、同プロファイルのページ再読み込み後に双方をロード。失敗・バックアップ復元は既存006D回帰。 [通しプレイ](playthrough.md) [006D CI](https://github.com/hitosh308/the-last-world/actions/runs/51431026506) | 長尺化時の保存実データ量、互換性・移行方針 |
| 7 | ドット絵・照明・戦闘演出のオーナー評価 | 技術試作として了承 | 依頼時に共有されたWindows実機の総評と007B/D/Eの画面証跡。 [ドット絵・照明](../art/proto-007e/README.md) [戦闘演出](../art/proto-007d/README.md) | 個別機能のオーナー確認、画風・可読性・演出品質の受入基準 |
| 8 | 制作工数と今後の実現可能性 | 実現性あり、工数評価は暫定 | 実装・素材取り込み・統合・CIの実績と、独立PRを重ねられる構造を確認。工程別の人時資料は見つからず、検証工程のみ実測で比較可能。 [制作効率](production.md) | 代表区間で実装・素材・手作業・再調整を時間記録し、1時間版の制作規模を見積もる |

## 再現

ルートの手順でGodot・テンプレートとPlaywrightを準備する。Cloudの設定パスが書き込めない場合は、作業領域下に `XDG_CONFIG_HOME` と `XDG_CACHE_HOME` を置く。公式テンプレートの `XDG_DATA_HOME` は保存済み環境の値を利用する。 [基本手順](../../README.md#web-ビルドと-chromium-検証)

```bash
./scripts/check.sh
./scripts/check.sh web
"$GODOT_BIN" --headless --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx --verify-battle-design
"$GODOT_BIN" --headless --path . --script res://tests/exploration_art/run.gd -- --exploration-art
"$GODOT_BIN" --headless --path . --script res://tests/lynx/design/run.gd -- --prototype=006 --design
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

別端末で実行する。通しプレイの画面・ログと性能計測のJSONは `build/proto-008/` に保存される。Web成果物は `build/web/` と作業環境内の `build/proto-008/the-last-world-proto-008-web.zip`。PRには検証資料、実画面と独立スクリプトを含める。

```bash
npm --prefix scripts/browser ci
export BROWSER_EXECUTABLE=/usr/bin/chromium
node docs/proto-008/playthrough.mjs
node scripts/browser/exploration-art.mjs
node scripts/browser/growth-design.mjs
node docs/proto-008/browser-performance.mjs
```
