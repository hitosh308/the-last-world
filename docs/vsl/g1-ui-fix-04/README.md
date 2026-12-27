# G1-UI-FIX-04 戦闘画面レイアウト改善

前衛1〜4と戦闘コマンドを最下段の5等分に収めた。コマンドは右端に固定し、上から「攻撃／アーツ」「防御／アイテム」「交代／逃走」と配置した。濃紺のコマンド欄に真鍮色の縁と手番表示を合わせ、操作中の前衛には枠色と「操作中」の表示を付けた。空き枠には半透明の背景を入れた。

サブメニューは開いている間だけステージ上端に表示される。敵を選ぶときは右側、味方を選ぶときは左側に表示し、対象をステージから直接選択できる。戦闘中の配置では、広がった床面に足元と影を合わせ、前後の段差と正式デフォルメ素材を使った。

## 画面証跡

比較画像は上が変更前、下が変更後。GitHubの画像ページからiPhoneでも拡大して確認できる。

- [1920×1080の変更前後](evidence/before-after.webp)
- [1120×704の変更前後](evidence/before-after-1120.webp)
- 前衛と敵が同数の代表画像。[1人](evidence/party-1.webp) · [2人](evidence/party-2.webp) · [3人](evidence/party-3.webp) · [4人](evidence/party-4.webp)
- [1120×704でのアーツ対象選択](evidence/target-selection.webp)

前衛1人・敵1体は正式G1の敵編成と素材を使った検証シーン。前衛と敵が2以上の画像では、検証専用の枠に同じ正式素材を割り当てた。

## ステージの有効表示面積

コマンド入力待ちでサブメニューを閉じ、前衛1人・敵1体のときの `Combatants` 矩形を計測した。単位はCSSピクセル。DPR 1で変更前後の論理寸法を比較した。

| 画面 | 変更前（幅×高さ、面積） | 変更後（幅×高さ、面積） | 面積の増加 |
| --- | ---: | ---: | ---: |
| 1920×1080 | 1888×571、1,078,048 px² | 1888×734、1,385,792 px² | 307,744 px²（28.5%） |
| 1120×704 | 1088×222、241,536 px² | 1088×373、405,824 px² | 164,288 px²（68.0%） |
| 1024×768 | 992×286、283,712 px² | 992×437、433,504 px² | 149,792 px²（52.8%） |

## 変更ファイル

| ファイル | 内容 |
| --- | --- |
| `src/view/vsl/ui/battle/horizon_battle_view.gd` | 下段5等分、操作キャラクター、サブメニューの位置 |
| `src/view/vsl/ui/battle/horizon_battle_stage.gd` | 通常戦闘のイラスト表示に使う高さの上限 |
| `tests/vsl/ui/battle/run.gd` | 5枠の固定幅、交代前後の位置、コマンド入力と既存回帰 |
| `tests/vsl/ui/battle/astera_formation.gd` | 正式素材を使う編成検証とブラウザ計測 |
| `tests/vsl/ui/battle/astera_formation_browser.mjs` | 前衛1〜4人×敵1〜4体×3解像度×DPR 1／2の検証 |
| `scripts/browser/astera-battle-layout.mjs` | CIでの5等分、ゲージ描画、選択と帰還の検証 |
| `docs/vsl/g1-ui-fix-04/` | 計測値、実行手順、比較画像と代表画面 |

## 検証

基準は main の `c56d89fa1ea7125ad6f59b5ebca585ae83623fb4`。着手前に全22ジョブの成功を確認した。 [main CI #201](https://github.com/hitosh308/the-last-world/actions/runs/52034349888)

編成マトリクスは全96条件で5枠の寸法、接地と前後の配置、敵HPの表示、コマンドの2列×3段を調べる。各解像度・DPRの4対4では、アーツの選択後に4体すべての対象が一覧に収まることと、ステージ上の敵をクリックしてアーツを発動できることを確認する。

```sh
site="$(bash tests/vsl/ui/battle/build_evidence.sh astera_formation)"
node tests/vsl/ui/battle/astera_formation_browser.mjs "$site" build/g1-ui-fix-04/matrix
./scripts/check.sh vsl-test
```

通常CIと完全CIの対象SHA、各ジョブの結果、リザルトの画像比較はレビューPRの検証欄に記録する。代表画像はデスクトップ版Chromiumで取得した。iPhoneのSafariでゲーム自体を操作した結果はこの検証に含まない。
