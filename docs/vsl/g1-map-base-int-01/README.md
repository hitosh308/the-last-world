# G1-MAP-BASE-INT-01 アステラ港イラスト描画

統合元はR3 `157d8f2`。ベースは main `59c12453a54fd643ff0f8f1750c0870d3cdac7d6` で、作業前に同SHAの通常CI・22ジョブの成功を確認した。

## 接続範囲

- 24論理単位／96画像px・リニア補間の描画、足元の層、岸・水面4位相、灯台と閉鎖した階段の状態反映を `src/view/vsl/ui/exploration/illustrated/` に配置。独立試遊と現行HORIZONの探索画面が同じ描画部を使う。
- 本編の探索画面は `WorldProjection` が確定した配置・状態と既存カメラを描画へ渡す。操作位置、移動・衝突、イベント、戦闘、セーブの責務は既存のまま。公開登録が有効なときだけ、アステラ港の対応範囲で高精細の地形・設備を描画する。本編の人物と未差し替え対象は既存のワールド描画を使う。独立試遊ではR3の人物とF2比較を使える。
- 対応区画を外れるカメラ、橋の開放と破断、大通り封鎖、演出ポーズ・誘導灯の演出中・色調変更、他マップは既存描画に戻る。本編人物とR3前景の完全なY順統合、全港の構成、残り3マップは次工程。
- 今回の公開版ではR3素材の公開登録が0点なので、既定のゲームと試遊ルートは既存描画で動く。ローカルのエディター実行には、オーナー承認の非公開候補を使う入口がある。

## 手元で起動する

Godot 4.8と既存のVS Code設定を使う。`GODOT_BIN` はインポートに使うコンソール版、`GODOT_EDITOR` はGodot Toolsが使う通常版。候補ZIPが両方ともある場合は、Python 3.11以降とPillowを使って次を実行する。

```powershell
python -B tests/vsl/harbor-illustration/stage_private.py --candidate-pack "C:\Private\r002.zip" --delta-pack "C:\Private\r003.zip"
```

候補はインポート対象外の `build/g1-harbor-art/` に展開する。VS Code の実行とデバッグから次のプロファイルを選ぶ。

- **Godot: Astera Harbor R3 (private preview)** は代表区画から始まる。矢印キー／WASDで移動、E／Enterで設備を操作、Rでリセット、F2で描画方式を比較する。
- **Godot: Astera VSL (local R3 layer)** は従来どおりVSLを起動する。港の対応区画に入るとローカル候補を描画する。正式イベントの状態遷移を使うため、独立試遊と操作の意味は異なる。

## 公開登録

現行の候補台帳には、個別素材の権利確認記録が存在しない。正式登録は実使用の素材キー・PNG・SHA-256に紐づく公開・同梱の確認記録が確定した時点で行う。予備・未使用・原本・非公開素材・正式音源は今回の公開差分に含めない。本編の代表区画の描画で参照するキーを入力契約にまとめた。独立試遊でのみ使う人物素材も非公開の候補に含まれる。登録の一部だけが承認された場合、必要な入力がそろうまでは本編の差し替えを開始しない。

登録先は `assets/vsl/astera/harbor_illustration/`。`registry.json` は描画キー、`res_path`、`size_px`、`anchor_px`、`sha256`、`rights_ref`、`status` を管理する。`RIGHTS.json` の各レコードは `id`、`path`、`sha256`、`source`、`decision_reference` と、`github_publication`、`game_distribution` の確認結果を持つ。必要な地形配置・水面アニメーションの描画用JSONも、承認済みの構成に限り登録する。台帳とトラッキング範囲は `python3 scripts/check-harbor-public.py --base 59c12453a54fd643ff0f8f1750c0870d3cdac7d6` で確認できる。CIでは候補ZIPを用いず公開境界と既存描画への復帰を検証する。

非公開の Windows／Web 検証版は `tests/vsl/harbor-illustration/export_trial.py all` に同じ2つのZIPを渡して作る。出力はCIの公開成果物に載せない。Web版は展開先から `python -m http.server 8788 --bind 127.0.0.1` を実行し、Chromeなどでローカル接続する。
