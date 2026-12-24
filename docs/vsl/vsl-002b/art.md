# アート・演出の接続契約案

固定見下ろし2Dと2.5頭身を承認済みの前提とする。一般NPCとの会話画面は立ち絵なし。仲間の会話画面は胸元までのイラストを使用する。寸法、フレーム数、拡大倍率、インポート調整値は ART-009 と承認済み関連資料を照合し、代表素材を比較して決める。 [PROTO-007A 規格候補](../../art/proto-007a/01-asset-spec-candidates.md) · [制作・権利管理](../../art/proto-007a/02-production-guide.md)

## 素材メタデータ

`AssetDef` の必須項目は `{id,kind,res_path,spec_version:int>0,revision:int>0,rights_ref:String}`。spec_version はメタデータと接続の互換版、revision は差し替え版。権利参照は配布時の出典・許諾・帰属の記録へ解決する。画像系は `size_px:[width:int>0,height:int>0]` 必須。`frames` は `[{id,rect_px:[x,y,w,h],anchor_px:[x,y]?}]`、`clips` は `[{id,frames:[{frame_id,duration_ms:int>0}],loop:bool}]`。矩形とアンカーはそれぞれテクスチャとフレームを原点とする。座標は整数、矩形は正の幅・高さ。化粧用のアンカーが必要な場合は素材定義の将来拡張で管理する。

| kind | Resource／接続 | 種別固有の必須・任意 |
| --- | --- | --- |
| `actor_sprite` | Texture2D。足元で Y ソート。歩行は実移動量と向きで進め、衝突・イベントはワールドの論理セルから評価。 | frames、各フレームの足元 anchor_px、clips が必須。クリップ ID は idle と walk の各 `_<north/east/south/west>`。歩行は循環、停止時は対応方向の idle に復帰する。 |
| `tileset` | Texture2D。MapDef がタイルの frame_id とレイヤーを選ぶ。 | frames 必須。発火領域と通行層はマップの別フィールドから取得。 |
| `map_object` | Texture2D。背景オブジェクト、小物、扉の画像を placement と状態投影で配置。 | frames と足元 anchor_px、および `default_frame_id` が必須。大きい画像の通行範囲は CollisionOverride で定義。 |
| `portrait`、`cg` | Texture2D。仲間の胸元までの会話イラスト、独立したイベントCG画面。 | 全体画像を表示。任意 `caption:String` は CG のテキスト補助。 |
| `battle_sprite`、`battle_background`、`equipment_icon` | Texture2D。敵・味方の表示、背景、装備 UI。 | 全体画像を表示。画面への配置・表示枠はプレゼンターが管理。 |
| `effect_texture` | Texture2D。戦闘またはイベント中の視覚演出。 | frames/clips はアニメーションを参照する場合に必須。 |
| `bgm`、`se` | AudioStream。Godot の Music／SFX 相当の別バスで再生・調整する。 | BGM は `loop:bool` 必須。SE は単発。素材割り当て省略時は無音。 |
| `font` | Font。承認済みの日本語表示素材とライセンスを同梱。 | 任意の代替 font ID を登録する場合はフォールバック循環と文字欠けを検査。 |

`CueDef` は `{id,kind:"visual"|"audio"|"combined",duration_ms:int>0}` と条件付きの `visual_asset_id`（effect_texture）、`se_asset_id`（se）、任意の `clip_id`。kind で要求する素材を1件ずつ指定し、clip_id は visual の素材内クリップを参照する。登録された再生部品だけを選択でき、シナリオ定義から任意のシーンやスクリプトを起動する経路は設けない。戦闘の FX は戦闘セッションの確定済みアクションと対象を表示に写す。演出停止や音声の自動再生制限でダメージ・報酬・イベント条件を変えない。

会話はページ単位で入力を消費し、CG は表示後の確認入力を待つ。特殊演出は cue の終端または再生失敗を通知し、入力ロックの解除とステップ進行をホストに委ねる。ロード・取消時は表示物、音、タイマーを所有トークン単位で停止する。BGM は確定したマップ／戦闘文脈の切り替え後に選び、戦闘帰還で探索の設定に戻す。Web は最初のユーザー操作から音声を有効化し、音声が利用できない場合もページ送り・演出完了を継続する。 [既存会話 HUD](../../../src/view/exploration_hud.gd#L107) · [戦闘 FX 再生](../../../src/view/battle/battle_fx.gd#L23)

## 検出と差し替え

- 欠落した必須項目、参照済み ID の不明、パスの大小文字違い、破損、Resource 型不一致、寸法・矩形・足元・クリップ異常、必要な方向や glyph の不足、権利記録の不足を検査する。ID が設定されている任意素材も検証失敗の扱いは同じ。任意項目の未指定は、役割に応じて無音、既定の簡易表示、または追加装飾なしで動作する。fixture で代替利用する素材は検証版データに明示登録する。
- `asset_id` を維持した差し替えは、用途、論理足元、参照フレーム／クリップ、衝突との整合を確認する。書き出し素材・メタデータ・権利記録は一緒にレビューし、Godot で再インポートして旧版復帰も確認する。参照を切る差し替えは、spec_version、参照元、必要に応じ content_version を同時に更新し、旧保存の ID 解決を試す。
- 原版、生成・編集の履歴、未公開資料は管理された制作ストレージに保持する。公開リポジトリには承認済みの書き出しと必要なライセンス・帰属だけを登録する。現在の Web preset は画像のインポートと raw JSON の同梱が別のため、実ビルドで使用先ごとにその場でロードして確認する。 [アセット制作ガイド](../../art/proto-007a/02-production-guide.md) · [Web プリセット](../../../export_presets.cfg)

## 代表素材の評価

同一の小マップ、NPC／仲間の会話、イベントCG、戦闘演出を使う。試作32 px の単行タイルと歩行絵を比較基準にして、PROTO-007A のタイル・歩行絵・表示枠候補から承認された候補を差し替える。論理セル、衝突、イベント条件は共通で保つ。 [座標調査](../../art/proto-007a/04-follow-up.md) · [試作歩行絵](../../../src/view/exploration_player.gd#L3) · [試作マップ描画](../../../src/view/exploration_map.gd#L36)

| 観測対象 | 比較方法 |
| --- | --- |
| 画角と見た目 | 元サイズと表示倍率を記録。歩行の足滑り、接地、斜め移動からの向き変更、透過縁、ピクセル揺れ、壁・背景オブジェクトとの前後関係を動画・静止画で比較。 |
| UI・演出 | Windows と Chromium の複数ウィンドウ寸法・DPRで日本語、会話イラスト、CG の安全領域、4人戦闘の可読性・入力復帰を確認。音量、ループの継ぎ目と Web の初回操作を比較。 |
| 費用・性能 | 候補ごとの制作／入稿／修正時間、初回ロード・シーン切替、Web 配布容量、代表区間のフレーム時間分布を記録。Cloud でのソフトウェア描画は Windows 実機の受入値から区別する。 [PROTO-008 性能測定](../../proto-008/performance.md) |

候補と試遊の証跡をオーナーへ渡し、正式ピクセル規格と素材の寸法を採用判断する。
