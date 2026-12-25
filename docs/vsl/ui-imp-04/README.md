# UI-IMP-04 D2 会話・イベント CG

## 起動

`scenes/vsl/ui/dialogue/presentation.tscn` は、既存の `StatusView` を継承した会話・CG・演出の表示面です。実際の `PresentationPort` と既存の架空素材を使うレビュー用シーンを用意しました。

```sh
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --path . res://tests/vsl/ui/dialogue/demo.tscn
"$GODOT_BIN" --headless --path . --script res://tests/vsl/ui/dialogue/run.gd
```

Enter／Space、ゲームパッド A、右下のボタンで送ります。長文では、同じ操作で末尾まで表示してから次の会話ページへ進みます。本文はホイールとスクロールバーでも読めます。Esc／ゲームパッド B／「取消」は、許可された場合だけ演出を取り消します。CG は縦横比を保って中央に表示し、補助文と操作ボタンは画像の下に置きます。

## 正式ルート・素材の接続

1. 統合担当が `scenes/vsl/exploration.tscn` の `PresentationLayer/Presentation` のインスタンス元を `scenes/vsl/ui/dialogue/presentation.tscn` に変更します。ノード名・レイヤー順を保ち、探索 HUD が CG の手前に出ないことを正式 HUD でも確認します。
2. `src/game/vsl/launch.gd` の `_new_presentation()` から、従来どおり検証済み bundle と表示面、ホスト、座標変換をポートに渡します。EventRunner の起動、失敗通知、失敗時の新規ポートによる再試行、ロード・終了時の解放には既存の配線を使います。
3. `ExplorationController` と `RunHost` の所有権ロックと操作解放待ちを引き継ぎます。表示面は所有中に押下・解放を照合し、探索のポーリングと正式 HUD への入力委譲は統合側で管理します。Web の音声ゲートは既存の `set_audio_available(bool)` を使います。
4. 承認された素材を台帳と ContentBundle に登録します。仲間の胸元透過画像は CharacterDef の `portrait_asset_id`、表情差分は会話ページの `portrait_asset_id` と素材の `portrait_character_id`、CG は `show_cg` の `asset_id` と AssetDef の任意の `caption` を使用します。用途・人物対応・寸法・権利参照を照合して再インポートします。実素材で立ち絵の透過余白、CG の画角、補助文の折り返しを確認します。

[HORIZON 共通 UI](../ui-imp-01/README.md) · [表情差分のデータ契約](../ui-imp-04-c/README.md) · [会話・演出ポートの接続契約](../vsl-002b-05/README.md)

## 採用画像との比較

UI-012 §5.4、設計管理台帳 §9.2–9.3、追加レビューの D2 項目と、添付された採用画像および NPC・CG の参考画像を参照しました。画像の見出しや比較用の額縁は資料上の構成です。画面証跡はリポジトリにある検証用の地形、立ち絵と CG で取得しました。

| 比較 | 採用画像・参考画像で確認した点 | 実装画面で確認する位置 |
| --- | --- | --- |
| D2・仲間 | 下部に浮かぶアイボリーのカード、真鍮の丸角、左胸元の立ち絵、青い話者名 | `01-companion`・`02-expression`。左右6%、下4%、高さ24%。立ち絵は左端でカード上辺に重ね、話者名とネイビーの本文を右に配置 |
| NPC・語り | NPC の背景を残し、会話枠に立ち絵や顔枠を設けない | `03-npc`・`04-narration`。本文が左に広がり、名前を持たない語りでは話者名ラベルも閉じる |
| 日本語長文 | 本文を読みやすく折り返し、右下に送り案内 | `05-long`・`06-long-end`。本文領域の高さを保ち、最終行まで同じ操作で読める |
| 専用 CG | 独立した画像面、背景を覆う表示 | `07-cg`。既存の16:9素材を切り抜かず、確認と許可時の取消を画像の下に配置 |

## Web での再現

既存 Web ビルドは `./scripts/check.sh web` を使います。レビュー用 Web ビルドは、一時プロジェクトでデモを起動し、テスト用の素材台帳を梱包します。

```sh
./tests/vsl/ui/dialogue/export_demo.sh
npm --prefix scripts/browser ci
npm --prefix scripts/browser exec -- playwright install chromium
python3 -m http.server 8765 --bind 127.0.0.1 --directory build/dialogue-web
```

別のターミナルで `node tests/vsl/ui/dialogue/browser.mjs` を実行します。既存の Chromium を使う場合は `CHROMIUM_BIN` に実行ファイルのパスを渡せます。画面証跡と結果は `build/dialogue-evidence/` に出力されます。

基準は PR #44 マージ後の main `085460cc0f0b6e2e0db405441ebff132d4bd6c55`。CI #137 は初回に Chromium のダンジョン脱出テストが失敗し、再実行の全11ジョブ成功を確認して着手しました。 [main CI #137](https://github.com/hitosh308/the-last-world/actions/runs/51727333477/attempts/2)
