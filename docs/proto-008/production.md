# 制作効率と品質検証版への引継ぎ

## PROTO-001〜007で確認できた実績

| 試作 | Gitで確認した成果 | 実装・素材作業の時間 |
| --- | --- | --- |
| 001・002 | Godotの起動・移動・入力、Windows/Linux検証とWeb出力、探索マップ・会話・遷移。 [#1](https://github.com/hitosh308/the-last-world/pull/1) [#2](https://github.com/hitosh308/the-last-world/pull/2) | 不明 |
| 003 | 戦闘契約を先に作成し、ドメイン・UI・探索接続を別々のPRで統合。 [#4](https://github.com/hitosh308/the-last-world/pull/4) [#5](https://github.com/hitosh308/the-last-world/pull/5) [#6](https://github.com/hitosh308/the-last-world/pull/6) [#7](https://github.com/hitosh308/the-last-world/pull/7) | 不明 |
| 004 | 共通契約の上で育成・継承、戦闘ロジック、UIを分け、探索接続を最後に統合。 [責任分界](../lynx/proto-004a/delivery.md) [#11](https://github.com/hitosh308/the-last-world/pull/11) [#12](https://github.com/hitosh308/the-last-world/pull/12) [#13](https://github.com/hitosh308/the-last-world/pull/13) [#15](https://github.com/hitosh308/the-last-world/pull/15) | 不明 |
| 005 | 装備・戦利品、比較画面、勝利帰還後の確定、試遊用難度調整。 [#16](https://github.com/hitosh308/the-last-world/pull/16) [#17](https://github.com/hitosh308/the-last-world/pull/17) [#18](https://github.com/hitosh308/the-last-world/pull/18) [#19](https://github.com/hitosh308/the-last-world/pull/19) | 不明 |
| 006 | Web保存の試験、ネイティブ・Webの永続化、シナリオと安全帰還の統合。 [#20](https://github.com/hitosh308/the-last-world/pull/20) [#21](https://github.com/hitosh308/the-last-world/pull/21) [#22](https://github.com/hitosh308/the-last-world/pull/22) [#23](https://github.com/hitosh308/the-last-world/pull/23) | 不明 |
| 007 | 素材規格、手続き描画による戦闘FX、街・会話・戦闘レイアウト、探索スプライト・照明、育成画面・日本語フォント。 [007A制作ガイド](../art/proto-007a/02-production-guide.md) [007B](../art/proto-007b/README.md) [007D](../art/proto-007d/README.md) [007E](../art/proto-007e/README.md) [007F](../art/proto-007f/README.md) | 作画、生成、選定、修正、取り込み、フォントの各実作業時間は不明 |

GitHubでは004 B/C/DのPRが同時に開いていた区間（2026-12-22 08:04〜08:10 UTCのB/C、08:19〜08:23 UTCのB/D）と、007E/Fが重複した区間（12-23 13:22〜14:50 UTC）を確認した。共通契約と所有範囲を先に決めることで、個別のレビューと統合順の管理ができた。007E/Fの組合せは専用CIでも検証済み。PR開設・マージ時刻は実測の履歴。並列化の短縮時間、人時、待ち時間の内訳は不明。 [#11](https://github.com/hitosh308/the-last-world/pull/11) [#12](https://github.com/hitosh308/the-last-world/pull/12) [#13](https://github.com/hitosh308/the-last-world/pull/13) [#27](https://github.com/hitosh308/the-last-world/pull/27) [#28](https://github.com/hitosh308/the-last-world/pull/28) [007E/F組合せCI](https://github.com/hitosh308/the-last-world/actions/runs/51361874601)

### 検証工程の実測

| 対象 | 時間 | 条件 |
| --- | ---: | --- |
| PROTO-008 Cloudの通常チェック | 66.950秒 | インポート、15ランナー |
| PROTO-008 CloudのWeb出力 | 23.084秒 | インポート、Web release出力、必要ファイルの確認 |
| PROTO-008 Cloudの007B/D、007E、007F専用ヘッドレス | 51.902秒 / 2.866秒 / 5.124秒 | インポート後のランナー単体 |
| PROTO-008 Cloudの007F Chromium | 165.379秒 | 2画面サイズと検証用006保存 |
| 基準CIのLinux | 12分12秒 | インポート＋通常テスト38秒、戦闘専用48秒、Web出力6秒、ブラウザ依存導入47秒 |
| 基準CIのLinux Chromium | 172 / 112 / 28 / 99 / 19 / 140秒 | D04・探索 / 004E / 005D / 006D / 007C / 007D。各HTTPサーバー起動を含む |
| 基準CIのWindows | 1分11秒 | 公式エンジンを使用したPowerShellヘッドレス工程 |
| 基準CI全体 | 12分17秒 | ワークフロー開始から完了更新まで。Linux、Windowsは並行 |

計測は各工程1回の壁時計時間。CIの各ステップ時間はGitHub APIの開始・終了差を秒単位で計算した。制作期間の推定は、代表的な新規マップ、敵、会話、アート一式の実測が揃ってから行う。 [ローカル件数ログ](evidence/native-summary.txt) [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/51431026506)

### Codexと人の作業

- テキスト形式のシーン、GDScript、データ契約と検証コードをGitで追えた。Codexは実装、テストの再現、Web出力、検証証跡とPRの作成まで担える。責任分界を決めた機能は独立してレビューでき、統合時は探索・戦闘・保存の接点を通しで確認できる。 [001 開発基盤](../proto-001.md) [004 責任分界](../lynx/proto-004a/delivery.md)
- オーナーは世界観・文章・アートの方向性、実機での読みやすさ、難度とテンポ、正式採用を判断する。素材の権利、選定、足元原点・方向・輪郭・縮尺や画風の整合は人がレビューする。新規マップや敵のセットをひとつ作り、作画・取り込み・修正・試遊の各時間を分けて記録する。 [制作ガイド](../art/proto-007a/02-production-guide.md)
- 約1時間版では、素材とイベントの量が増える。マップ・遭遇・会話・クエストのデータ追加、敵・アーツ・ドロップの調整、日本語UIと編成表示、セーブの移行と回復動線を、代表区間で先に成立させる。その区間で測った工数と実機性能から残りの制作規模を見積もる。 [追加検証候補](../art/proto-007a/04-follow-up.md)

## 既知課題と引継ぎ

| 課題 | 原因・影響 | 次工程の確認・修正案 |
| --- | --- | --- |
| D04ブラウザ回帰の不安定性 | ピクセル色・位置と実時間に依存する検出があり、ソフトウェア描画の遅れとゲームの失敗を切り分けにくい。個々の不安定要因は未確定。 | 失敗時の画面、移動差分、ブラウザ版、描画条件を収集し、再現した箇所を画面遷移・入力可能状態の待ちに置き換える。 [D04既存シナリオ](../../scripts/browser/exploration.mjs) |
| 007Eの1024×768向け既存テストの誤検出 | プレイヤーのスプライトがマラに重なった画面で、マラの完全一致色が3ピクセルに減少。しきい値は6ピクセル以上で、会話可能のHUDが出ていても進行を中断する。対象サイズで再現した。 | 会話可能位置に到達したら、HUDの案内を優先して次の入力へ進む検出を採用する。プレイヤーとマラの色・数量は、接近中の位置合わせで使用する。 [失敗画面](evidence/screenshots/007e-1024-marker-failure.png) [既存007Eテスト](../../scripts/browser/exploration-art.mjs) |
| 4人編成で一部UIが重なる | 固定キャンバス上のカード・文字・行動順の領域が増員時の情報量に制約される。重なりの箇所と対象画面の全件確認は残る。 | 2人と4人、1120×704と1024×768で再現し、カード領域・情報の優先順位・スクロールを見直す。 [戦闘ビュー](../../src/view/battle/battle_view.gd) |
| Windows実機の性能測定不足 | Windows CIはインポートとヘッドレステスト。オーナーのGUI試遊に起動時間、FPS、負荷の数値は未報告。 | 想定下限のGPU・ドライバ・解像度でネイティブとWebを測定し、場面ごとの中央値とp95、FX中の落ち込みを記録する。 |
| F5の旧PROTO-002起動設定 | VS Codeの既定プロファイルが旧試作名で、最新版確認時に起動入口を誤りやすい。 | 006相当の引数付き構成を追加し、旧入口と名称を識別できるようにする。 [VS Code起動設定](../../.vscode/launch.json) |
| Git更新後の素材インポート | Godotの素材キャッシュは管理外。素材を更新した直後はインポートの待ちや生成メタデータの扱いが必要。 | 更新後に既存のインポート手順を実行し、エンジン版、生成ファイル、参照エラーを確認する。 [インポート手順](../../scripts/check.sh) |
| 旧006B Webハーネスの再実行手順 | 独立エクスポーターは空のHTMLヘッドを置換対象とする。現行プリセットはすでにIndexedDBブリッジを含み、そのままでは検証用エクスポートが中断する。今回の検証用コピーは現行の値を置換対象にすれば成功した。 | 後続タスクでHTMLヘッドの現行値を読み、既存ブリッジを保持してハーネスだけを追加できるようにする。 [既存エクスポーター](../../tests/save/runtime/export_web.py) [ブラウザ再検証ログ](evidence/browser-006b.txt) |
| 商用品質のアート・UI・演出 | 試作のドット絵、照明、FXと日本語UIは技術評価の水準。完成版での画風統一、画面密度と視認性は別途確認が必要。 | 場面ごとの品質基準と代表素材をオーナーが承認し、HUDやFXを実プレイのテンポ、可読性、機種別の負荷と合わせて評価する。 [007A引継ぎ](../art/proto-007a/04-follow-up.md) |
