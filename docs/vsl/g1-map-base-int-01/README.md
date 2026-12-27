# G1-MAP-BASE-INT-01 アステラ港イラスト描画

統合元はR3 `157d8f2`。ベースは main `59c12453a54fd643ff0f8f1750c0870d3cdac7d6` で、作業前に同SHAの通常CI・22ジョブの成功を確認した。

## 接続範囲

- 24論理単位／96画像px・リニア補間の描画、足元の層、岸・水面4位相、灯台と閉鎖した階段の状態反映を `src/view/vsl/ui/exploration/illustrated/` に配置。独立試遊と現行HORIZONの探索画面が同じ描画部を使う。
- 本編の探索画面は `WorldProjection` が確定した配置・状態と既存カメラを描画へ渡す。操作位置、移動・衝突、イベント、戦闘、セーブの責務は既存のまま。描画登録がそろったときに、アステラ港の対応範囲で高精細の地形・設備を描画する。本編の人物と未差し替え対象は既存のワールド描画を使う。独立試遊ではR3の人物とF2比較を使える。
- 対応区画を外れるカメラ、橋の開放と破断、大通り封鎖、演出ポーズ・誘導灯の演出中・色調変更、他マップは既存描画に戻る。本編人物とR3前景の完全なY順統合、全港の構成、残り3マップは次工程。
- 許可リストに一致した101点を配置している。公開範囲はオーナー承認済みのレビュー用PRと検証用CI成果物に限る。既存の試遊ルートと従来のR1／R2確認用の非公開候補パックの入口も使える。

## 手元で起動する

Godot 4.8を使う。既存のVS Code設定に合わせ、`GODOT_BIN` にコンソール版、`GODOT_EDITOR` に通常版のパスを設定してから、審査用作業フォルダをVS Codeで開く。

1. VS Codeの **実行とデバッグ** で最初の **Godot: Astera Harbor R3** を選び、**F5** を押す。素材のインポート後に代表区画が開く。矢印キー／WASDで移動、E／Enterで設備を操作、Rでリセット、F2で描画方式を切り替える。
2. 本編の進行に沿って試遊する場合は **Godot: Astera VSL (registered R3)** を選んで **F5** を押す。港の対応区画に入るとR3の描画に切り替わる。

## 計測の扱い

Windows実機の詳細計測とFIX01は正式製品リリース前に実施する。性能判定は保留。以下は計測を再開するときに使う。
- Windowsで続けて計測する場合は、コマンドパレットの **Tasks: Run Task** で **Godot: Measure Astera R3 on Windows** を選ぶ。インポートから始まり、1120×704の直接描画と比較を自動実行する。結果は `build/harbor-r3-measurements/<UTC時刻>/` に保存する。
- **Godot: Astera R3 (measure direct 1120x704)** と **Godot: Astera R3 (measure comparison 1120x704)** を実行とデバッグから順に選び、Ctrl+F5で計測する。操作検証後に同じ到着地点を計測し、自動終了する。`user://` に保存されるログの `MAP_RESULT` にFPS、フレーム時間中央値・p95、メモリ指標、描画呼び出し数が含まれる。

単独の計測プロファイルのログ・PNG・フレームごとのCSVはプロジェクトの `user://` に保存する。Windowsの標準設定では `%APPDATA%/Godot/app_userdata/THE LAST WORLD ― 終焉の彼方 ―/` にある。1920×1080または1024×768の計測は、該当プロファイルの `--resolution`、`--log-file`、`--map-output` の値を調整する。

過去の画風を試遊する場合は、候補ZIP2点、Python 3.11以降、Pillowを使って次を実行する。

```powershell
python -B tests/vsl/harbor-illustration/stage_private.py --candidate-pack "C:/Private/r002.zip" --delta-pack "C:/Private/r003.zip"
```

候補はインポート対象外の `build/g1-harbor-art/` に展開する。R1とR2は独立試遊の引数 `-- --map-r1` または `-- --map-r2` で切り替える。

## 公開登録

許可リストの101点を候補ID・版・原本パス・SHA-256・サイズで照合した。本編の代表区画は98点を使い、独立試遊は人物アトラス3点も使う。機能・画質確認とA4素材監査を行い、オーナーの開発レビュー公開承認を記録した。正式製品の配布承認と性能判定は正式リリース前に確認する。

登録先は `assets/vsl/astera/harbor_illustration/`。`registry.json` は描画キーと画像パス、サイズ、アンカーを管理する。`RIGHTS.json` は素材ごとの照合情報、権利決裁ID、決裁原本のSHA-256、条件付きの利用範囲を管理する。PNGの権利範囲は指定作品へのゲーム同梱および条件付きのGitHub掲載。単体素材の再配布・販売は許諾範囲外。正式素材150点の既存台帳とフォントのOFLは個別に維持する。公開CIは承認記録を検査する。開発レビューの承認範囲では検証用のビルドを扱い、正式製品向けの配布ZIPは製品公開の承認後に作成する。

非公開の Windows／Web 検証版は `tests/vsl/harbor-illustration/export_trial.py all` に同じ2つのZIPを渡して作る。出力はCIの公開成果物に載せない。Web版は展開先から `python -m http.server 8788 --bind 127.0.0.1` を実行し、Chromeなどでローカル接続する。
