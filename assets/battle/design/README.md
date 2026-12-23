# PROTO-007D 戦闘用の素材

添付の画面案を参照し、ImageGenで坑道、湿地、戦闘用の人物・敵・シンダーを個別に制作した。背景とスプライトは独立した WebP に切り分けた。

- `mine.webp`、`marsh.webp` は 1440 × 600。画面下部の床面に足元を合わせる。背景の参照は [battle_stage.gd](../../../src/view/battle/battle_stage.gd) にある。
- 透過スプライトの参照は [battle_stage_unit.gd](../../../src/view/battle/battle_stage_unit.gd) にある。縦横比を保ち、画像の下端を足元にそろえる。素材に余白を残すと表示上のシルエットが小さくなる。
- 溜め・飛翔・着弾・法則ブレイクは [battle_fx.gd](../../../src/view/battle/battle_fx.gd) の描画を使う。再生データは戦闘イベントを参照する。

フォントは [Noto Sans JP](https://github.com/google/fonts/tree/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/notosansjp) のウェイト400。ライセンスは [SIL Open Font License 1.1](../../fonts/OFL-NotoSansJP.txt)。表示文言を更新した場合は既存の手順と同じ方法でサブセットを作り直す。

```sh
fonttools varLib.instancer 'NotoSansJP[wght].ttf' wght=400 -o build/NotoSansJP-Regular.ttf
cat src/view/battle/*.gd data/battle/catalog.json data/battle/lynx_rules.json > build/combat-font-text.txt
pyftsubset build/NotoSansJP-Regular.ttf --text-file=build/combat-font-text.txt \
  --unicodes='U+0020-007E' --name-IDs='*' --output-file=assets/battle/design/NotoSansJP-Combat.ttf
```
