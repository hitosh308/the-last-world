# PROTO-002 探索とマップ

## 範囲と操作

BD-E01A に従い、地域内は自由に歩き、広域の行き先は各地域の道標から選ぶ。BD-B01D に従い、通常の遭遇はフィールドとダンジョンで歩行距離に応じて発生し、固定遭遇は専用の目印を調べると発生する。BD-P01A・P02A の範囲で仮戦闘画面に種別、遭遇 ID、地域、帰還座標を表示し、操作を戻す。

| 地域 | 出現地点と接続 | イベント |
| --- | --- | --- |
| 街 Ashford | 広場から東の道標で広域選択 | Mara との会話。通常遭遇なし |
| フィールド Reedmarch | 広域選択で街道に出現。東の入口から Hollow Mine へ | 西の道標、街道の宝箱、通常遭遇 |
| ダンジョン Hollow Mine | 広域選択または直接移動で通路に出現。青い階段で Reedmarch の坑道前へ | 西の道標、ランタンの固定遭遇、通常遭遇 |

最初から Ashford と Reedmarch を選べる。Reedmarch を初めて訪れると Hollow Mine が解放される。宝箱の取得状態と行き先の解放は起動中のセッションに保持する。固定遭遇は入口の検証用なので、帰還後に `E` で再び調べれば入り直せる。画面の英語表記、名称、会話文、地形、数値、アイテムは試作設定。

キー操作、Windows 11 の起動手順、Linux と Chromium の検証手順は [README](../README.md) を参照。

## 実装

| 責務 | 配置 | 処理 |
| --- | --- | --- |
| domain | `src/domain/exploration_state.gd`、`encounter_meter.gd` | 解放済み地域、取得済みの宝箱、戦闘と帰還の状態、歩行距離と遭遇判定 |
| data | `src/data/exploration_loader.gd`、`data/exploration.json` | JSON の読み込み、地域・出現地点・イベント・遭遇の定義と参照の検証 |
| game | `scenes/exploration.tscn`、`src/game/exploration.gd` | シーン初期化、キーボード入力、衝突形状、移動とモーダルの切り替え |
| view | `src/view/exploration_map.gd`、`exploration_hud.gd`、`assets/exploration/` | 地形、イベントの見た目、地域情報、会話、広域選択、仮戦闘表示 |

- 地形は 32 px のセルを使う。JSON で地形記号に画像スロットと通行可否を割り当て、縦横のレイアウトと出現セルを定義する。起動時に矩形の地形、外周の壁、テクスチャ、通行できる出現地点とイベント位置、イベント ID の重複、広域・直接移動の参照先、遭遇種別の整合性を検証する。不正データで起動すると理由を画面とログに表示する。
- Godot の `CharacterBody2D` で壁・障害物に衝突し、入力ベクトルを正規化して斜め移動の最大速度を揃える。`Camera2D` はプレイヤーを追従し、地形の端で止まる。
- 会話、広域選択、仮戦闘中は移動と別イベントへの入力を止める。閉じるときに方向キーが押されたままなら、すべて離してから移動を再開する。
- 通常遭遇は衝突を解決したあとの実移動距離を加算し、64 px ごとに Reedmarch は 18%、Hollow Mine は 24% で抽選する。各チェックで選ばれる遭遇 ID は該当地域の一覧内で均等。地域への到着時と戦闘からの帰還時は、先に 144 px の実移動を消化する。乱数は `EncounterMeter` に渡す Callable でテストから制御できる。
- 仮戦闘を開くと種別、遭遇 ID、地域 ID、座標を記録する。戦闘中は新しい戦闘を作らず、復帰は記録した座標で行う。
- 仮素材はこの試作用のオリジナル PNG。地形は 1 行の 32 × 32 px アトラスで、JSON の `atlas` と `tiles` を合わせれば地域ごとに差し替えられる。`actors.png` は左からプレイヤー、NPC、閉じた宝箱、開いた宝箱、広域道標、直接移動入口、固定遭遇の順に並ぶ。

本編の戦闘仕様、育成、装備、報酬、セーブ・ロード、ストーリー、正式素材、オンライン機能、Godot の正式採用は後続の検討範囲。

## 検証

- `scripts/check.sh` と `scripts/check.ps1` で PROTO-001 の既存検証と PROTO-002 の自動テストを実行する。正常な読み込みと不正データ、地形衝突、斜め移動、カメラ、会話中の停止、宝箱の再訪、解放と遷移、抽選と戦闘復帰を検証する。
- Chromium では Web リリースで矢印キーと WASD、会話、広域選択、宝箱、坑道への直接移動を検証する。PROTO-001 は同じ Web リリースの `?prototype=001` で起動する。
- D04の戦闘経路は同一コミットから生成した検証用Webでプレイする。歩行距離で坑道のウィスプと街道の狐に遭遇し、初期編成からの勝利、HP/APを引き継いだ逃走、固定戦の勝利と帰還、敗北と再戦、チェックポイント復元を確認する。各開始時に陣形、シード、試行番号、編成をログに残す。固定戦再戦は初回と同じシードで開始する。
- 検証用Webはブラウザ操作から距離抽選に使う値と戦闘シードの入力を受け取る。製品リリースではこの入力が無効であることを検証する。距離の猶予や乱数の境界条件はネイティブテストで確認する。手元でD04を再現する場合は `./scripts/check.sh astera-web` で `build/astera-browser-web` を作成してHTTP配信し、`PROTO_WEB_URL` を指定して `npm --prefix scripts/browser run smoke:seeded` を実行する。
- CI は Windows と Linux のヘッドレステスト、および Linux での Web ビルドと Chromium の操作検証を実行する。オーナー PC ではネイティブの GUI と VS Code のデバッグ起動を試遊手順で確認できる。

## Chromium の画面

| Ashford | Reedmarch |
| --- | --- |
| ![Ashford の広場、Mara、道標](screenshots/proto-002/town.png) | ![Reedmarch の街道と宝箱](screenshots/proto-002/field.png) |

| Hollow Mine | 広域選択 |
| --- | --- |
| ![Hollow Mine の入口とランタン](screenshots/proto-002/dungeon.png) | ![広域選択。初回は Hollow Mine がロックされている](screenshots/proto-002/world.png) |
