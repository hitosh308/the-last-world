# G1-UI-FIX-03 戦闘リザルト画面

基準は main `cb7a4ea0b9b65ac68ac2cc291691dd1a0205edf7`。実装着手前に、同じ SHA の main CI #195 が全22ジョブ成功したことを確認した。 [main CI #195](https://github.com/hitosh308/the-last-world/actions/runs/52022916844)

レビュー後の配置と比較画像は [PR #59の配置修正](placement-review.md) を参照。

## 画面証跡

| 場面 | キャプチャ |
| --- | --- |
| 1920×1080、前衛4組、同時上昇、戦利品20件 | [変更前・変更後](evidence/before-after.webp) |
| 前衛1組、Lv／Ver.上昇なし | [1120×704](evidence/victory-1.webp) |
| 前衛2組、人物Lv上昇 | [1120×704](evidence/victory-2.webp) |
| 前衛3組、リンクスVer.上昇 | [1120×704](evidence/victory-3.webp) |
| 前衛4組、同時上昇 | [1920×1080](evidence/victory-4.webp) |
| 敗北、再戦・保存地点から再開 | [1120×704](evidence/defeat.webp) |

前衛1〜4組のキャプチャは、比較条件を揃えるため既存の検証用fixtureで採取した。正式G1経路では登録済みのカイとルクスの戦闘イラストを使用する。

### 寸法

1920×1080・DPR 1の同一fixtureを比較。パネルとボタンはコントロールの実矩形、字面はボタンの中央部分の文字ピクセルを測定する。字面高はボタン外周を除いた領域で、RGBがそれぞれ239・224・204以上の画素の上下端から算出した。

| 項目 | 採用画像の概測（依頼本文） | 変更前 | 変更後 |
| --- | ---: | ---: | ---: |
| 結果パネルの幅×高さ | 約1390×885 | 1426×1052 | 1390×884 |
| 主ボタンの幅×高さ | 約520×75 | 152×51 | 520×75 |
| 主ボタンの字面高 | 約35 | 22 | 38 |

### 確定仕様との照合

[照合表](review.md) に依頼本文に基づく対応内容と参照資料の未照合事項を記録した。

## 変更ファイル

| ファイル | 変更 |
| --- | --- |
| `horizon_battle_result.gd` | 見出し、前衛のペアと増分列、戦利品、成長詳細、上昇バッジ、主操作を再構成。 |
| `horizon_result_scroll.gd` | スクロールバー用の幅を確保して折り返し位置を安定化。 |
| `horizon_battle_view.gd` | 従来の戦闘背景を表示し、結果画面の領域をビューポートに応じて確保。 |
| `horizon_battle_stage.gd` | 結果表示時の立ち絵の配置と、カードの人物・リンクス画像を調整。 |
| `tests/vsl/ui/battle/evidence.gd`、`browser.mjs` | DPR 1／2の同一論理サイズ、長文、スキップ、寸法の検証を追加。 |

## 検証の再現

[ローカル検証ログ](verification.md)

```sh
./scripts/check.sh
./scripts/check.sh vsl-test
./scripts/check.sh astera-web
BROWSER_EXECUTABLE=/usr/bin/chromium ASTERA_ROUTE=full-with-layout ASTERA_DEFEAT=1 node scripts/browser/astera-route.mjs

# fixture Webの出力先をHTTPで配信
tests/vsl/ui/battle/build_evidence.sh
python3 -m http.server 8765 --directory /path/to/fixture/web
# 別の端末から実行
BROWSER_EXECUTABLE=/usr/bin/chromium node tests/vsl/ui/battle/browser.mjs
```
