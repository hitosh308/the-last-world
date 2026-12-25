# UI-IMP-04-C 会話ページの表情差分

## データの登録

仲間ページには `portrait_asset_id` を任意で指定できます。指定する素材は、素材台帳の `kind: "portrait"` のレコードとして登録し、`portrait_character_id` に同じページの `speaker_id` と一致する CharacterDef の ID を記入します。以下は架空のナギの例です。

```json
{
  "speaker_kind": "companion",
  "speaker_id": "nagi",
  "text": "よかった！",
  "portrait_asset_id": "fixture_relief"
}
```

```json
{
  "id": "fixture_relief",
  "kind": "portrait",
  "res_path": "res://tests/vsl/presentation/fixtures/expression.tres",
  "spec_version": 1,
  "revision": 1,
  "rights_ref": "fictional UI-IMP-04-C test fixture",
  "size_px": [120, 180],
  "portrait_character_id": "nagi"
}
```

- ページで省略すると、そのページの CharacterDef の既定立ち絵を使います。差分の次のページで省略した場合も既定に戻ります。既定立ち絵だけを使う既存データは、ページや素材台帳への追記なしで読み込めます。仲間会話には既定立ち絵を登録する既存契約を適用します。
- 差分の人物対応は `portrait_character_id` で照合します。素材 ID やリソース名に含まれる名前は判定に使いません。ポートに渡す ContentBundle は ContentLoader で検証済みのものを使います。
- 不明な ID、用途不一致、人物対応の欠落や不一致には、会話 ID とページ添字を含むフィールドパスで `invalid_reference` を返します。素材に人物対応を指定する場合は `portrait` 用途と登録済みの人物が必要です。ページの空文字、`null`、NPC・語りでの指定には `invalid_record` を返します。一般 NPC は CharacterDef にひも付いている場合も立ち絵なしで表示します。

## UI-IMP-04 への接続

`PresentationPort` はページを表示するたびに使用する素材 ID を選び、AssetResolver で `Texture2D` を解決します。D2 は既存の `DialogueView.show_page(name_text, body_text, texture, last, cancellable)` を受け口にし、`texture` が `null` なら立ち絵の枠を閉じます。D2 の画面側では解決済みの画像を使用します。ページ送りと取消は既存の `advance_requested`／`cancel_requested` を経由し、ホストからの終了時は既存の `clear()` で表示を解放します。 [会話・演出ポートの接続契約](../vsl-002b-05/README.md)

旧通知の失効は既存の run token、step index、再生世代の照合を使います。取消後に同じ token と index で再生した場合も、旧コールバックは現在のページを進めません。D2 の UI 内で非同期更新を追加する場合は、共通ナビゲーションの通知チケットを使い、現在の画面への応答だけを適用します。 [UI-IMP-01 共通UI基盤](../ui-imp-01/README.md#遷移と入力所有)

## 検証

指定 main `8d9b59b7fceda34165ba5215b94e0bd55846e3f0` の CI #118 全10ジョブ成功を確認してから着手しました。 [CI #118](https://github.com/hitosh308/the-last-world/actions/runs/51703025755)

Godot 4.8 でインポート後に実行します。

```sh
./scripts/check.sh
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/presentation/run.gd
```

共通契約ランナーで旧データの読み込み、素材の存在と用途、人物対応の一致条件、NPC・語りへの指定拒否を確認します。演出ランナーで既定画像、差分への切替、指定省略での復帰、NPC・語りでの画像解除、取消後の旧通知失効を確認します。演出ランナーは既存の破損素材テストで Godot のパーサー診断を意図的に出すため、終了コードと最終集計で判定します。 [既存 VSL データスキーマ](../vsl-002b/data-schema.md) · [既存素材契約](../vsl-002b/art.md)

Cloud の Godot 4.8 で既存回帰15ランナー、VSL 独立6ランナー691件（共通契約101、演出76、イベント135、戦闘201、戦闘接続60、保存118）、VSL 起動・接続53件、共通UI91件が成功しました。
