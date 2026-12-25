# VSL-004B-01 正式素材入稿・接続準備

基準は main `6e129f50a8e38cd1a51924bba0bb273480ad16f1`。着手前に GitHub 上の main との一致と基準 CI の 13 ジョブ成功を確認した。 [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/51741962248)

## 入稿状況

Library は Cloud のアクセス制限で取得できなかったため、このタスクに添付された承認済み ZIP を使用した。125 点の PNG をバイト単位で照合して登録した。別掲の Library 参照資料 5 点は未取得。資料の照合が必要な設定値は後続の確認事項に残した。

| 照合項目 | 期待値 |
| --- | --- |
| ZIP | TLW_VSL-004A-12_正式入稿パック_承認済.zip |
| バイト数 | 10,922,389 |
| ZIP SHA-256 | `46f932b38875b5292d1596919f88e769b77f90385d32cb9317b96c09baea542c` |
| 承認済み入稿 manifest SHA-256 | `09edd8762eb861a7386096e38976887727b54b12cbf5b1b67a8f75525f3473bf` |
| 点数 | タイトル 2、人物 7、タイルセット 4、マップオブジェクト 74、戦闘スプライト 18、戦闘背景 1、エフェクト 15、立ち絵 2、イベント CG 2 |

ZIP 全体の CRC と `OWNER_APPROVAL.json` を確認し、承認済み manifest とパック内の公開用権利記録案を照合した。全 PNG の SHA-256、PNG デコード・寸法・形式、ID と配置先の一意性、パスの大小文字、既存素材との競合を検証した。公開範囲は承認済み PNG、公開用権利記録、接続・検証文書。

### 公開用権利記録

オーナー承認の範囲は正式採用、商用ゲームへの同梱・配布、公開 GitHub への登録・fork。素材単体の自由再配布・販売と包括的 OSS ライセンス適用は未承認。同梱の承認票と公開用記録案から、125 点のハッシュ、出典、承認範囲を登録した。素材ごとの `rights_ref` は JSON 内のレコード ID を指す。 [公開用権利記録](../../../assets/vsl/astera/RIGHTS.json)既存の [Noto Sans JP の OFL](../../../assets/fonts/README.md) は当該フォントに適用される。

## 現行の接続契約

現行 [AssetDef](../vsl-002b/art.md#素材メタデータ) は `id, kind, res_path, spec_version, revision, rights_ref` と画像の `size_px` を受け取る。接続一覧の `asset_defs` は既存スキーマで検証した 123 点、`title_flow_textures` は Flow 用の 2 点。承認済みの素材 ID を採用し、`spec_version=1`、`revision=1` を現行契約への初回登録として付与した。フレーム、足元アンカー、クリップは入稿データを現行フィールドへ転記した。立ち絵の `portrait_character_id` は正式 CharacterDef の ID 確認後に設定する。 [接続一覧](asset-connections.json) · [AssetResolver](../../../src/view/vsl/asset_resolver.gd)

入稿 manifest は照合用に保管する。接続一覧は文書配下に置き、起動ルートから読み込む `res://data/vsl/manifest.json` は作成しない。

| 用途 | 使用する現行契約 |
| --- | --- |
| タイトル背景・ロゴ | [Flow.open_title](../../../src/game/vsl/ui/start_save/flow.gd) の独立した `art` と `logo` の Texture2D 引数。両素材とも接続一覧と権利記録に載せる。1672×941 の背景は G1 でトリミング、余白、コントラストを評価する。 |
| 探索 | MapDef の地形レイヤーは tileset の frame ID、配置は map_object または actor_sprite の ID を参照する。H2 の論理描画は 480×270、タイル 24px、人物セル 48px。最近傍補間と承認済み接地アンカーを使用し、足元基準の Y-sort と論理セルの通行判定を照合する。 |
| 立ち絵・イベント CG | CharacterDef の `portrait_asset_id`、承認済み会話ページの参照、イベントの CG 参照を [PresentationPort](../../../src/game/vsl/presentation_port.gd) 経由で D2 に渡す。CG の 1672×941 は原寸を維持して G1 で画角を評価する。 |
| 戦闘 | 通常の PROTO 参照を保持し、VSL の [HORIZON Battle Binding](../../../src/game/vsl/ui/battle/horizon_battle_binding.gd) と [Stage](../../../src/view/vsl/ui/battle/horizon_battle_stage.gd) で、確定済みのキャラクター／敵 ID に正式スプライトを対応付ける。既存 Stage は PROTO アトラス等と FX を使用する。正式背景は EncounterDef の `background_asset_id`、演出は確定済みアクション・対象と承認された FX 対応から選ぶ。リザルト側も同じ素材対応を使用する。 |

### 画面別の接続検証

- 水際と崖は 24px の四隅マスクで、NW=1、NE=2、SW=4、SE=8。接する辺のビットを一致させ、斜めの 6・9 は通行が曖昧な配置を避ける。階段は上端・段・下端を北／南向きで使用する。通行、上下段への遷移、重なり順はマップ側と描画側で同じ配置を使って検証する。
- 人物の 48×48 セルの接地は `[24, 40]`。カイ救助姿勢は西／東の2方向で、兵の連れ去りは idle／carry の4方向キーポーズ。左右反転と歩行クリップへの流用は避ける。イベント小物、人物、エフェクトは独立して配置・描画する。
- 固定戦の背景は `astera_bg_astella_battle_background`。黒い獣 7、カイ 6、ルクス 3、荷車 2 で戦闘スプライトは計18点。戦闘用の視覚素材は、ルクス投影、対象／集中リング、カッター起動、火花、金属衝撃、粉塵、刃の直／上げの9点。後続03では、既存の確定スナップショット／effect／fx から対応を選び、承認された方向と足元を維持する。カイの衣装の左右反転は避ける。正規の技・敵・編成 ID とポーズ遷移・タイミングの割り当ては後続で確認する。

## 02／03 の実装契約

下表はリポジトリの既存構成を基にしたパス分担。AssetDef ID は接続一覧に従う。ゲーム内のシナリオ、人物、敵、技などの正規 ID は承認済み仕様と照合する。

| 工程 | 変更可能パス | 変更禁止パス |
| --- | --- | --- |
| 02 アステラ港のマップ・探索・シナリオ・イベント | `data/vsl/` 内の正式マップ、配置・通行、シナリオ、イベント、会話本文、固定遭遇の各データ。テストは `tests/vsl/` に 02 専用ファイルを追加。 | `assets/**`、`src/view/**`、`scenes/**`、戦闘エンジン、03 所有の AssetDef・CueDef、正式起動 manifest。 |
| 03 素材・UI 接続 | `src/view/vsl/**`、`src/game/vsl/ui/**`、`src/game/vsl/launch.gd` の素材引き渡し箇所、`scenes/vsl/ui/**`・`scenes/vsl/presentation/**`、`data/vsl/` 内の AssetDef・CueDef。テストは `tests/vsl/` に 03 専用ファイルを追加。 | 02 所有のマップ・本文・イベント・遭遇データ、承認済み PNG、PROTO のデータと素材、共通戦闘エンジン、HORIZON 共通デザイン、正式起動 manifest、起動モード・フォールバック・保存分離の制御。 |
| 04 統合と受入 | 02／03 の成果を単一の正式 bundle に統合し、既存起動契約で正式 manifest を検証・有効化する。 | 無承認のゲーム仕様・シナリオ・戦闘規則・キャラクターデザイン変更。 |

03 は `launch.gd` の `Flow.open_title` 呼び出しで背景・ロゴを渡し、`_show_battle` から Battle Binding に正式背景と描画用素材解決を渡す。戦闘処理の確定タイミングは既存の BattlePort に従う。

共通インターフェースは [ContentBundle と既存のデータ定義](../vsl-002b/data-schema.md)、H2 の座標変換、PresentationPort、BattlePort。02 は素材・フレーム・キューを ID で参照し、03 は同じ ID を検証済み Resource に解決する。目的文の供給元が承認されたら UI-IMP-08 の `objective_for` に接続する。双方が正式 ID、フレーム／アンカー、固定戦・FX 参照とファイル所有を確認した後は、データ制作と描画接続を並行実施できる。共有スキーマの変更が必要な場合は先に契約レビューを行い、結合検証は 04 に集約する。 [UI-IMP-08](../ui-imp-08/README.md#vsl-004b-引継ぎ)

## G1 と未確定事項

- VS-S00〜S03 の約 18〜25 分を通し、通常遭遇 0 回、黒い獣との固定戦 1 回を確認する。HORIZON の承認済み UI を維持し、探索の品質目標は採用済み H2 とする。
- 水際・崖・階段の接続、足元の前後関係、通行・高低差、人物・イベントポーズの方向、戦闘スプライトとエフェクトの組み合わせは承認資料と実素材で確認する。1672×941 のタイトル背景・CG は G1 の評価対象として保持する。
- 承認資料との照合で決まらないタイルの接続・通行／高低差ルール、アンカー・フレーム・向き、固定戦・FX 対応、目的文の供給元は、対象の ID と必要な判断を明記してオーナーに確認する。

## 検証結果

| 検証 | 結果 |
| --- | --- |
| 承認済み入稿パック | ZIP のバイト数、SHA-256 と CRC、入稿 manifest の SHA-256、承認票、125 点の ID・配置先・個別ハッシュ・寸法・PNG 形式を照合。既存追跡素材とのパス・同一PNGの競合なし。 |
| Godot 4.8 インポート | 125 点を Texture2D としてロードし、寸法と権利記録を照合。現行のレコード・素材検証で AssetDef 123 件を検証。 |
| Linux 全回帰 | `./scripts/check.sh` が成功。既存 PROTO・HORIZON UI・VSL の各スイートとネイティブ起動／保存分離を検証。 |
| 通常・VSL Web ビルド | `./scripts/check.sh web` と `./scripts/check.sh vsl-web` が成功。両 PCK に125点のインポート先リソースを確認し、通常配布 PCK の既存検証にも合格。 |
| GitHub Actions | 基準 main の 13 ジョブは成功。入稿差分の CI はレビュー PR の Checks を参照。 |

正式素材を使ったマップ接続・固定戦・通し試遊による視覚品質の判定は G1 の統合工程で行う。
