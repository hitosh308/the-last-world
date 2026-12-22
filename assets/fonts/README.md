# Noto Sans JP

`NotoSansJP-Prototype.ttf` は Noto Sans JP の日本語副題用サブセット。原版のライセンスは [SIL Open Font License 1.1](OFL-NotoSansJP.txt)。

原版とライセンスは Google Fonts の [Noto Sans JP](https://github.com/google/fonts/tree/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/notosansjp) から取得した。副題を変更した場合は原版の可変 TTF からサブセットを再生成する。

```bash
pyftsubset 'NotoSansJP[wght].ttf' --text='― 終焉の彼方 ―' --output-file=NotoSansJP-Prototype.ttf --name-IDs='*'
```
