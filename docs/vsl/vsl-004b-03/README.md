# VSL-004B-03 正式素材の画面接続・演出実装

## 基準と分担

PR #50 のマージコミット `b5be3ca395b30a3dd2085175ade13a560f076c9a` が着手時の最新 main。main CI の全13ジョブ成功を確認し、このSHAから `codex/vsl-004b-03-presentation` を作成した。公開後の02ブランチ `ee4e3e9` とのmerge-baseも同じSHA。 [PR #50](https://github.com/hitosh308/the-last-world/pull/50) · [main CI](https://github.com/hitosh308/the-last-world/actions/runs/51864478119)

[01のパス分担・素材ID](../vsl-004b-01/README.md) と [UI-IMP-08の接続実績](../ui-imp-08/README.md) に従い、正式PNG、正式マップ・シナリオ・遭遇・起動manifest、共有起動とCI、戦闘・報酬・セーブの処理を作業対象外とした。fixtureのデータは `tests/vsl/astera-presentation/` に隔離した。

UI-012、UI設計管理台帳、H2採用画像、ART-009はCloudから取得できなかった。4件ともHTTP 403を確認した。T3・H2・D2／CG・BT3-R1・R1-R2はリポジトリ内の承認済みHORIZON UI、接続台帳、正式PNGで検証した。Library原本・H2採用画像との直接比較はG1に残る。

## 画面と接続

| 画面 | 実装と確認内容 |
| --- | --- |
| T3 | `AsteraTitle.open` が背景1672×941とロゴ1752×734を独立したTexture2Dで `Flow.open_title` に渡す。既存の背景カバーと文字側のグラデーションで描画する。 |
| H2 | 01のタイルフレーム、オブジェクトと人物を `WorldProjection → ExplorationAdapter → H2` で描画。480×270、24pxタイル、48px人物、最近傍補間と人物アンカー `[24,40]` を使用した。埠頭の水際、崖・階段の見た目、橋の素材と通行の切替を検証した。現行MapDefの通行はセル単位で、高低差と上下段の正式配置は02の地図で確認する。 |
| D2／CG | CharacterDefの既定立ち絵と会話ページの上書き、CGのAssetDefを既存PresentationPortで解決する。一般NPCと語りは立ち絵なし。CG 2枚は1672×941の原寸でロードし、既存の画角保持表示を使用する。 |
| イベント | `AsteraPresentation` が既存 `play_effect` のタイマーと完了通知を使い、専用ポーズをH2の足元Y-sortに載せる。02の `astera_receive_pulse` と `astera_ship_appearance` は既存の対象付きFXとして解決する。置換対象の通常描画はポーズキューの間だけ抑制する。失敗・取消・完了・表示面消失では既存ポートの解放と一緒にポーズを片付ける。 |
| BT3-R1 | EncounterDefのアステラ背景IDで正式表示を選ぶ。戦闘試行の編成IDとVSL定義からカイ、ルクス、黒い獣のスプライトを解決する。通常の戦闘スナップショットと確定済みの行動・対象を表示側で読み取り、予兆、構え、反動、火花と衝撃、ルクスの投影・集中を描画する。 |
| R1-R2 | 戦闘と同じ素材対応を使う。既存の4項目照合と同一の帰還候補を使用し、画面表示中は戦闘帰還を未確定のまま維持。固定イベントの終端で既存処理がコミットする。 |

### 素材で再現できる範囲

- 兵の連れ去りは南・西・東・北それぞれの idle → carry。兵とミナを含む承認キーポーズで、向きごとの歩行・持ち上げの中割りは素材にない。
- 子どもの救助はカイの西・東向き各4セル。北・南向きは素材にない。クリップは反転なし。fixtureでは東向き連れ去りと西向き救助を再生した。
- 黒い獣の予兆は確定済み行動の再生開始時の表示。現行スナップショットには行動選択前の予告と敵技の正規IDが含まれない。専用の噛みつき・退場、荷車の変形と各技を個別に同期する演出は、02の技・遭遇IDと承認資料を04で照合する。

## 004B-04への接続手順

1. 正式bundleの `assets`・`cues` に [astera-assets.json](../../../data/vsl/astera-assets.json) と [astera-cues.json](../../../data/vsl/astera-cues.json) のレコードを登録する。元の123素材IDを保持した。戦闘ポーズ・FXには01記載のアンカーをフレームとして追加した。02の候補manifestと同じファイル名を採用し、立ち絵2種の `portrait_character_id` は02のCharacterDef `astera_kai` に揃えた。
2. `Flow.open_title` 呼び出しを `AsteraTitle.open(flow, settings, quit)` に接続する。H2は正式MapDefを既存アダプターに渡し、タイル・配置・通行の切替を既存projectionで解決する。
3. 初回と再試行の両方で `AsteraPresentation.new(bundle, surface, host, h2, replacements)` を生成する。 `replacements[cue_id][target_placement_id]` に通常表示を置換する配置IDを並べ、プレイヤーには空文字を指定する。予め公開されているポーズIDは `map_object` のまま使用できる。CueDefの型制約に合わせ、同じ承認PNGを指す `astera_cue_art_abduction` と `astera_cue_art_rescue` を `effect_texture` として追加した。 `play_effect.target_placement_id` は現在のprojectionで有効な配置を指定する。ステップ終端後も人物を隠す必要がある場合は正式イベントのマップ差分で扱う。 02の `vs_s02_bridge` で兵のポーズを追加する場合は、ミナ非表示の差分前に発火する。 `vs_s03_rescue_child` では `child_trapped` の置換と `child_red` の公開の順番を合わせる。向きと演出の挿入位置は原本照合後に決定する。
4. 固定戦の `EncounterDef.background_asset_id` を `astera_bg_astella_battle_background` とし、CharacterDefの `battle_character_id`、EnemyDefの `battle_enemy_id`、LynxDefの `species_id` と各 `battle_sprite_asset_id` を登録する。 `HorizonBattleBinding.install(request, attempt, catalogs, cancel_battle, bundle, frozen_growth)` にBattlePortへ渡した試行時点のgrowthを渡す。同一イベント中に編成が変わる場合は、コミット済みhostのgrowthと試行時のgrowthを区別する。いずれかの正式ID解決に失敗して `install` がfalseを返したら、統合側でイベントを回復可能な失敗として扱う。
5. 02の正式マップで水際・崖タイルの隣接ビット、段差と通行、橋の両状態、各方向のキュー、戦闘技の予兆とFXを照合する。正式manifestを有効にしてG1のVS-S00〜S03を通し、タイトルのトリミングと余白、CGの画角と補助文、探索・戦闘の最終画面を承認資料と比較する。BGM-001・PUB-001は別タスク。

## 検証の再現

02 `ee4e3e9` の一時コピーで、02のテスト用manifestに参照されるAssetDef・CueDefを03のファイルへ差し替え、02独立テスト103件の成功を確認した。正式データや共有の起動設定への差し替えは04で行う。

```sh
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path . --max-fps 60 res://tests/vsl/astera-presentation/fixture.tscn -- --self-test
./scripts/check.sh
./scripts/check.sh web
./scripts/check.sh vsl-web
npm ci --prefix scripts/browser
tests/vsl/astera-presentation/export_fixture.sh
node tests/vsl/astera-presentation/browser.mjs
```

fixtureでリソース解決、取消、再試行後の旧通知棄却、対象セルとポーズ位置、通常描画の抑制、橋の切替、勝利候補の同一性と帰還コミットを検証した。画面の比較は独立fixtureまで。正式ルートでのG1通し試遊と採用デザイン判定は04へ引き継ぐ。

| 検証 | 結果 |
| --- | --- |
| Godot 4.8 | 独立fixture158件、02との参照互換103件、既存の戦闘UI回帰180件成功。Linux既存全回帰も成功。 |
| Web | 通常Webビルド、VSL試遊Webビルド、独立fixtureのWebエクスポートが成功。 |
| 実Chromium 156 | 1920×1080、1120×704、1024×768で正式素材を表示。対象セルへの実クリック、汎用FX・ポーズの位置、取消・再試行、戦闘候補と帰還を確認した。 |

## 画面証跡

| 画面 | 1120×704の原寸キャプチャ |
| --- | --- |
| T3 | [タイトル](evidence/title-1120x704.png) |
| H2 | [港](evidence/harbor-1120x704.png) |
| D2／CG | [カイの表情差分](evidence/dialogue-1120x704.png) · [CG](evidence/cg-1120x704.png) |
| BT3-R1／R1-R2 | [黒い獣戦](evidence/battle-1120x704.png) · [リザルト](evidence/result-1120x704.png) |

解像度別一覧は [1920×1080](evidence/overview-1920x1080.jpg)、[1120×704](evidence/overview-1120x704.jpg)、[1024×768](evidence/overview-1024x768.jpg)。1920×1080の演出証跡は [連れ去り](evidence/abduction-1920x1080.png)、[救助](evidence/rescue-1920x1080.png)、[黒い獣の予兆](evidence/telegraph-1920x1080.png)。予兆のキャプチャだけ、fixtureの再生タイマーを該当フレームで一時停止した。

背景・ロゴ・CGを既存のUI寸法に合わせて表示し、画角維持による余白とH2整数倍率の外周余白がある。港の配置構成、D2の立ち絵が占める面積、戦闘で背景とコマンド帯が占める比率は証跡で確認できる。正式配置と採用画像の差分判定はG1で行う。fixtureの表示経路で意図しないPROTO素材へのフォールバックは確認されなかった。戦闘とリザルトの画像参照は実Chromiumでも照合した。
