# アッシュフォードの探索素材

PROTO-007C向けのオリジナルのドット絵。各PNGは左から32 × 32 pxのセルを横一列に並べる。透明の小物・人物はセル原点に重ねる。差し替え時はセル寸法と順序を保つ。

| PNG | 左からの順序 |
| --- | --- |
| terrain.png | 草地A/B、石畳A/B、外周の石垣、赤屋根、青屋根、木造正面、水面 |
| props.png | 木、柵、花壇、窓、戸、街灯、煙突、露店、陳列箱 |
| actors.png | プレイヤー、マラ、道標 |

地形の描画先は既存のマップセルを参照する。`ashford_design.gd` が外壁の縁、屋根の陰、護岸、街灯の位置を描画する。原点は従来どおりイベント・プレイヤーのセル中心で、カメラ範囲は832 × 576 px。

## フォント

`NotoSansJP-Exploration.ttf` は [Noto Sans JP](https://github.com/google/fonts/tree/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/notosansjp) のウェイト400のサブセット。[SIL Open Font License 1.1](../../fonts/OFL-NotoSansJP.txt) が適用される。文言を更新するときはリポジトリルートで次を実行する。

```sh
fonttools varLib.instancer 'NotoSansJP[wght].ttf' wght=400 -o NotoSansJP-Regular.ttf
cat data/story/mine_investigation_ja.json src/data/exploration_text_ja.gd \
    src/view/exploration_hud.gd scenes/exploration.tscn src/game/exploration.gd > build/exploration-font-text.txt
pyftsubset NotoSansJP-Regular.ttf --text-file=build/exploration-font-text.txt \
    --unicodes='U+0020-007E' --name-IDs='*' \
    --output-file=assets/exploration/design/NotoSansJP-Exploration.ttf
```

## PROTO-007E

007E の追加素材は既存の試作探索素材をもとに制作したオリジナルの PNG。

| PNG | 内容 |
| --- | --- |
| `cobbles.png` | 32 × 32 px の石畳を横に 4 種 |
| `light.png` | 64 × 64 px の光の透過マスク。色と強さは地域の描画側で指定 |
| `player_walk.png` | 32 × 32 px の 5 列 × 4 行。上から下向き・左向き・右向き・上向き。各行の先頭は待機、続く 4 枚は歩行。全コマで足元はセル内 `(16, 26)` |
