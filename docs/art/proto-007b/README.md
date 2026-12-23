# PROTO-007B 炎の弧と法則ブレイク

Gate Warden 戦の表示試作。Godot 4.8.stable.official.6b1d9928d の GL Compatibility と、現行の 1120 × 704 の戦闘レイアウトで比較した。

## 試遊

Windows 11 の PowerShell で、リポジトリ直下から実行する。Godot のセットアップは[ルート README](../../../README.md#windows-11-で起動する)を参照。

```powershell
& $env:GODOT_BIN --path . -- --prototype=006 --battle-fx
```

Web は `?prototype=006&battle_fx=1` で起動する。比較する場合は末尾の `--battle-fx` または `&battle_fx=1` を外し、同じ手動枠をロードする。

1. Ashford の Mara に話しかけて依頼を受け、東の道標から Reedmarch へ移動する。
2. Rowan と Cinder のリンクを維持し、Reedmarch の通常戦で二人を出場させて勝つ。狐戦では勝利ごとにペアの Sync が 2 上がる。Rowan の **Sync 25 以上**、**Link gauge 45 以上**を、探索の `G` → **Growth** で確認する。初期状態から狐だけで育てる場合は勝利13回が目安。防御でも Link gauge がたまる。
3. 街道を一段南に寄って東へ進み、**Mine entrance** から Hollow Mine に入る。東の **Lantern seal** の手前で手動保存し、封印を調べる。Rowan のターンで **Link Arts → 炎の弧 → Gate Warden** を選ぶ。異界場が有効で番人が着弾後も生存していれば、着弾の後に法則ブレイクも発生する。演出を続けて見たい場合は番人のHPが十分にある最初のターンで使う。
4. 選択確定の直後に Enter やクリックを繰り返し、次のコマンドが表示されるまで入力待ちにならないことを確認する。敗北時は **Retry battle**、勝利時は **Return to exploration** で、演出が残っていないことを確認する。

## 表示とタイミング

| 区間 | 演出なし | 演出あり |
| --- | --- | --- |
| 溜め | 0.22 秒の既存詠唱 | 同じ区間で火の粉が術者の手元に集まる |
| 飛翔 | なし | 0.28 秒の橙色の弧を追加 |
| 着弾 | 0.52 秒の既存ダメージ表示 | 同じ区間で橙色の火花が散る |
| 法則ブレイク | 0.52 秒の既存ブレイク表示 | 同じ区間で水色の異界場が割れ、破片が離れる |

通常のゲージ消費・場の変化などの再生フレームも順番どおり再生する。設計上の差は炎の弧1回につき **+0.28 秒**。作画は [battle_fx.gd](../../../src/view/battle/battle_fx.gd) の手続き描画で、外部素材を使用していない。図形は戦闘カードのスプライト帯に置き、上部の行動順・ダメージ吹き出し、下部のHP/AP・ゲージから離している。

## 検証の再実行

```bash
./scripts/check.sh
"$GODOT_BIN" --headless --fixed-fps 120 --path . --script res://tests/battle/fx/run.gd -- --prototype=006 --battle-fx
./scripts/check.sh web
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/web
```

HTTP サーバーを起動した状態で別の端末から実行する。

```bash
npm --prefix scripts/browser ci
BROWSER_EXECUTABLE=/usr/bin/chromium npm --prefix scripts/browser run smoke:story -- --battle-fx
```

追加の Godot 検証では隔離した試遊データを使い、同じ戦闘・戦利品シードと同じコマンドで Gate Warden の敗北、再戦、勝利、報酬受け取りを比較する。比較対象に各入力時のHP/AP・ゲージ・行動順・最終リザルト・帰還後の育成／装備を含める。

Chromium 検証では追加の Godot 検証が出力した坑道の手動枠（Rowan の Sync 30、Link gauge 52）をテスト専用のブラウザプロファイルへ読み込む。実際の Web ビルドを操作して、Ashford の保存メニューから Hollow Mine へロードし、Lantern seal から戦う。

## 描画比較

Linux の Xorg 仮想画面、Mesa llvmpipe、GL Compatibility、1120 × 704 pxで撮影した。戦闘シード、戦利品シード、開始時の育成・装備、コマンドをそろえた。行動順、両陣営のHP/APとゲージ、着弾時のダメージ表示を両条件で読み取れた。

| 区間 | 演出なし | 演出あり |
| --- | --- | --- |
| 溜め | [画像](comparison/off-charge.png) | [画像](comparison/on-charge.png) |
| 飛翔 | — | [画像](comparison/on-arc.png) |
| 着弾 | ![演出なしの着弾](comparison/off-impact.png) | ![演出ありの着弾](comparison/on-impact.png) |
| 法則ブレイク | ![演出なしの法則ブレイク](comparison/off-law_break.png) | ![演出ありの法則ブレイク](comparison/on-law_break.png) |

各区間で Godot の描画完了後に Canvas の描画コール数とプリミティブ数を取得し、それぞれの最大値を比較した。概算のGPU時間や実機性能はこの測定の対象外。

| 区間 | 描画コールなし／あり | プリミティブなし／あり |
| --- | ---: | ---: |
| 溜め | 102 / 116 | 7,951 / 9,291 |
| 飛翔 | — / 105 | — / 8,467 |
| 着弾 | 102 / 105 | 7,977 / 8,467 |
| 法則ブレイク | 102 / 122 | 7,995 / 8,153 |

戦闘画面全体の最大差は破砕中の20描画コール増。サンプルで使った既存区間のタイマーは両条件で一致し、飛翔で0.28秒増えた。
