# UI-IMP-03 探索画面・HUD

着手前に GitHub の `main` が `e9b8a99193c85763a05bca13646b2e3705982b5d` と一致し、CI #132 の全11ジョブが成功していることを照合した。作業ブランチは `codex/ui-imp-03`。レビュー対応中に UI-IMP-02 の PR #44 がマージされたため、新しい `main` の `085460cc0f0b6e2e0db405441ebff132d4bd6c55` を作業ブランチに取り込んだ。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/e9b8a99193c85763a05bca13646b2e3705982b5d) · [CI #132](https://github.com/hitosh308/the-last-world/actions/runs/51722303793)

添付の UI 設計管理台帳 §7.2・§7.4、UI-012 §4・§5.2・§8、UI-IMP-00 追加レビューと、リポジトリの既存契約を照合した。PR #45 のレビューでは添付 H2 採用画像と実装画面を直接比較した。 [台帳 第27版](https://chatgpt.com/library?file_id=libfile_9c6f565bb42c8191b367f58ed305389e&account_id=personal) · [UI-012 第2版](https://chatgpt.com/library?file_id=libfile_7b9faca2d59c81919f4f9fe8d458f7ea&account_id=personal) · [H2 採用画像](https://chatgpt.com/library?file_id=libfile_2cd550cd8e98819193c66d53a4d47451&account_id=personal)

## H2 採用画像との照合

| 項目 | 採用画像 | PR #45 のレビュー対応 |
| --- | --- | --- |
| 地域名とメニュー | 左上にピン付きの小さなプレート、右下にメニューアイコン。 | フィールド縁の余白を従来の16論理pxから8pxに調整し、丸いアイボリーのプレート、真鍮枠、濃紺の文字に統一。地域札の幅をフィールドの約17%に縮小。メニューのアイコンと入力案内を同じ札に収めた。 |
| 現在の目的 | 右上のミニマップ下、丸い目的マーク付きの1行。 | 目的があるときだけ右上に表示する。見出し分の高さを省き、既存の取得済みテキストをマークの横に表示。UD-02 のミニマップが未配置のため、目的札をフィールド上端に寄せた。 |
| リーダー | 左下に紋章、名前、HP・AP と緑／青のバー。数値はバー上の右端。 | 類似の記号と配色を加え、数値の位置を揃えた。フィールド幅に対する占有率を約30%から約20%に縮小し、既存の確定値と日本語の可読性を維持。 |
| 操作案内 | 採用画像の場面には表示なし。 | 既存仕様どおり操作可能な対象へ近づいたときに下中央の札を表示。メニューとリーダー欄の間に寄せた。 |
| 長文・余白 | 採用画像は短い目的文と画面いっぱいのフィールド。 | 目的文を折り返し、縦に長い場合は最大3行相当の領域でスクロールできる。追加文字や省略記号で末尾を置き換えない。フィールドは整数倍のまま中央配置し、余白にはマットを使用する。 |

アイコンは今回の HUD に合わせた図形で、採用画像の個別装飾には差がある。画面証跡の地形・人物は検証素材。正式アセットは VSL-004B で入稿し、正式マップと実機での最終視認性を確認する。UD-02 のミニマップと目的データの仕様は引き続き承認待ち。長文の全文閲覧は今回、マウスホイールで最下端まで動かし、スクロールバーと末尾の表示を確認した。

## 描画と座標変換

480×270 の SubViewport 内で、`WorldProjection` の地形レイヤーを順に描画する。配置とプレイヤーは足元の Y 順で重ねる。マップ端でカメラ原点をクランプし、480×270 より小さい軸ではマップを中央に置く。原点と描画する足元を内部ピクセルに丸め、論理位置は連続値で保持する。歩行クリップは実移動距離と既存速度から進め、静止で待機へ戻る。

世界の Sprite2D と HUD は同じ親 Viewport に置く。世界は最近傍補間で描画し、収まる最大の整数倍率をデバイス画素から選ぶ。480×270 未満でのみ収まる倍率まで縮小する。ワールド提示に Sprite2D を使用し、Control の描画用ピクセル丸めがウィンドウのストレッチ前に適用されることによる境界のずれを解消した。Web の縦余白が奇数画素のときは、GL が下から置く描画位置と上から計算される入力位置の1画素差を座標変換で補正する。DPR やサイズが変わったフレームでは、入力・演出の変換時にも描画矩形を同期する。HUD は HORIZON の Theme・パネル・ボタン・ゲージを継承し、世界より上に表示する。 [HORIZON 共通基盤](../ui-imp-01/README.md)

| API | 座標・結果 |
| --- | --- |
| `WorldCoordinates.logical_to_world(point)` | 論理位置を24倍して、カメラ適用前の世界ピクセルに変換。整数位置はセル左上。配置 `(x, y)` の接地・演出位置は `(x + 0.5, y + 0.5)`。 |
| `ExplorationH2.cell_to_viewport(point)` | 論理位置からカメラ原点を引き、拡大率・余白・Control の変換を適用。親 Viewport 座標を返すので、そのまま既存 `PresentationPort` のコールバックに渡せる。画面外の点にも投影座標を返す。 |
| `ExplorationH2.viewport_to_cell(point)` | `InputEventMouseButton.position` と同じ親 Viewport 座標から逆変換してセルを得る。ワールド表示矩形外と小マップ内の余白は `null`。 |
| `ExplorationH2.viewport_raster_transform()` | 親 Viewport 座標から実描画のデバイス画素への変換。Web GL の上下の余白が非対称な場合の描画位置を反映する。 |
| `ExplorationH2.coordinates.fitted_rect` | 画面ローカルのワールド提示矩形。前面の統合ルートで演出の収まりを検証する際に参照できる。 |

クリックは現在案内中の配置セルとの一致を確認する。実行フレームでマップ入場トークンと `EventRunner.select` を再照合し、既存コントローラーの操作エッジへ渡す。操作条件、最近傍の競合順、衝突、移動量、接触、通常遭遇を決めるのは既存コントローラーとランナー。 [探索・イベント契約](../vsl-002b-02/README.md)

## 素材参照契約

| 入力 | 参照方法 |
| --- | --- |
| タイル | 投影の `terrain_layers[].tileset_asset_id` とセルごとのフレームID。各 `rect_px` は24×24。タイル矩形の左上を論理セル左上に合わせ、`null` は透過。 |
| NPC・プレイヤー | NPC は投影の `placements[].asset_id`、プレイヤーは確定済み成長状態と対応する CharacterDef の `sprite_asset_id`。各 `rect_px` は48×48。既存の `anchor_px`、方向別 `idle_*`／`walk_*`、フレーム長を使用。 |
| オブジェクト | 投影の `asset_id` から `map_object` の `default_frame_id`・`anchor_px` を解決し、ネイティブ寸法で接地する。操作可能な配置には対象マーカーを出す。 |
| 診断 | `AssetResolver` で検証済みのテーブルを使用し、用途・リソース・寸法を照合。異常は `asset_issue(issue)` で通知し、同一原因をキャッシュする。欠落時は簡易表示で調査を続けられる。 |

フレーム寸法は描画層が照合し、データ形式の追加変更は不要。素材の mipmap・圧縮などの正式インポート条件はアート担当の実素材で確認する。テストの PNG は矩形と1画素の模様から作成した診断パターン。テストの JSON・PNG・シーンは `tests/vsl/ui/exploration/` に置き、正式 Web preset の既存テスト除外を使用する。 [既存素材契約](../vsl-002b/art.md)

## UI-IMP-08 接続手順

1. 既存の `RunHost.initialize()` の成功後に `exploration_h2.tscn` を親 Viewport に追加する。画面と同じライフサイクルで `ExplorationController` と `exploration_adapter.gd` をツリーに追加し、`adapter.bind(h2, controller, host, runner, bundle, objective_for, leader_for)` をコントローラーの `configure` 前に実行する。アダプターは `automatic_input=false` としてコントローラーの自動物理処理を止め、操作可能なときだけ `tick` を駆動する。
2. `controller.configure(host, runner, bundle, restored)` を既存の復元条件で呼ぶ。`world_changed` と `position_changed` で描画を更新する。マップ入場トークンが変わると歩行表示をリセットし、確定済みの着地点に直ちに追従する。
3. 既存 `PresentationPort.new(bundle, surface, host, h2.cell_to_viewport)` を同じ親 Viewport の演出面につなぐ。会話・CG・戦闘・M2 などの前面切り替え時に `adapter.set_input_owner(...)` を同期して呼ぶ。後続の前面があればその所有者へ切り替える。RunHost がロック中はランナーの `poll()` のみを継続する。復帰時は方向・決定・取消・左クリック・メニュー操作の解放を待つ。
4. M2 が利用可能になったら `adapter.menu_requested` を接続して `set_menu_available(true, menu_action)` を呼ぶ。`menu_action` は統合側の既存 InputMap アクションを渡す。会話・操作のヒントは既存 `ui_accept` の先頭のキーボード割り当てから生成する。検証環境のメニューは M、移動は矢印キー、操作は Enter／近接配置へのクリック。
5. 現在目的は `objective_for(snapshot)` が返す取得済みの表示文字列だけを描画する。データが後から届いたときは `refresh_status()` を呼べる。地域名には MapDef の `label` を使用する。既存状態に専用の探索リーダーIDがないため、`leader_for(growth)` の指定がないときは最初の非空アクティブ枠を使う。HP/AP の上限は既存 `GrowthRules.member_facts` から取得する。正式ルートの地域名、リーダー決定、入力割り当ては UI-IMP-08 で照合する。

正式ルートと CI 登録は UI-IMP-08 へ引き継ぐ。ストレージ読込と戦闘画面は既存ポートの担当。ミニマップの生成・開示・目的の正式データは UD-02 の判断を待つ。画面外の演出をフィールド枠でクリップする必要がある場合は、演出面側の範囲指定を統合時に照合する。 [既存起動・統合配線](../vsl-002b-01-int/README.md)

## 検証と画面証跡

| 確認 | 結果 |
| --- | --- |
| Godot 4.8 の独立ランナー | 57件成功。座標の往復、大小マップの余白、素材寸法・クリップ、移動・衝突、会話・CG・メニューの入力所有、マップ遷移、対象セル演出、戦闘帰還、既存ホスト契約によるロード後の HUD を検証。 |
| 既存回帰 | `./scripts/check.sh` 成功。PROTO 15ランナー、HORIZON 91件、VSL 契約・イベント・戦闘・演出・保存と起動・統合。通常 Web 版の `npm --prefix scripts/browser run smoke` も実 Chromium で成功。 |
| Web ビルド | `./scripts/check.sh web` とテスト専用 Web エクスポートで成功。 |
| Chromium 156 | 1920×1080、1120×704、1024×768 のすべてで DPR 1／2 が成功。6条件で整数画素ブロック、描画端、端の内外の実ポインターを確認。実行中のウィンドウサイズ／DPR切替、セル境界を挟んだクリック、同一演出の中心位置、長文の末尾までのスクロール、会話と戦闘帰還を確認。 |

| Chromium の表示条件 | デバイス画素倍率 | ワールド描画矩形の計算値 `x, y, 幅, 高さ` |
| --- | ---: | --- |
| 1920×1080 / DPR 1 | 3× | 240, 135, 1440, 810 |
| 1920×1080 / DPR 2 | 7× | 240, 135, 3360, 1890 |
| 1120×704 / DPR 1 | 2× | 80, 82, 960, 540 |
| 1120×704 / DPR 2 | 4× | 160, 164, 1920, 1080 |
| 1024×768 / DPR 1 | 2× | 32, 113, 960, 540 |
| 1024×768 / DPR 2 | 4× | 64, 227, 1920, 1080 |

1920×1080 / DPR 1 では既存アスペクト維持による有効幅に合わせて3×となり、フィールドがウィンドウ面積の約56%を占める。整数倍の余白は採用画像の全面フィールドとの主な違い。画面を拡大する際は範囲全体が収まることと、画素の大きさが均一であることを優先した。描画の四辺と計算矩形は6条件で画素単位に照合した。見張り台の対象セルで隣接側からのクリックを拒否し、対象側から発火。稼働中の同一演出はウィンドウサイズと DPR を切り替えても対象中心との誤差が0.5デバイス画素未満だった。

戦闘はテスト用ポートから既存 EventRunner へ応答し、会話・CG・対象セル演出は実 PresentationPort を通した。演出中のリサイズ用に、テスト専用の演出時間を4秒に設定した。テスト上のロードは確保済みのスナップショットを既存 RunHost の `load` 所有権で採用する。実保存の検証は既存の VSL 回帰にて実施。H2 の最終受入には正式素材・正式区間での通し試遊、Windows と物理ゲームパッドでの確認が残る。

[1920×1080](evidence/field-1920x1080-dpr1.png) · [1120×704](evidence/field-1120x704-dpr1.png) · [1024×768](evidence/field-1024x768-dpr1.png) · [1920×1080 DPR 2](evidence/field-1920x1080-dpr2.png) · [1120×704 DPR 2](evidence/field-1120x704-dpr2.png) · [1024×768 DPR 2](evidence/field-1024x768-dpr2.png) · [長文の先頭](evidence/long-objective.png) · [長文の末尾](evidence/long-objective-end.png) · [リサイズ後のセル演出](evidence/cue-after-resize-dpr2.png) · [メニュー](evidence/menu-modal.png) · [会話](evidence/dialogue-dpr2.png) · [戦闘帰還](evidence/battle-return-dpr2.png)

### 再現方法

```bash
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --headless --path . --script res://tests/vsl/ui/exploration/run.gd
"$GODOT_BIN" --path . res://tests/vsl/ui/exploration/fixture.tscn
./scripts/check.sh
./scripts/check.sh web
npm --prefix scripts/browser ci
tests/vsl/ui/exploration/export_fixture.sh
python3 -m http.server 8793 --bind 127.0.0.1 --directory build/h2-preview/site
```

別端末から `BROWSER_EXECUTABLE=/usr/bin/chromium node tests/vsl/ui/exploration/browser.mjs`。証跡は `build/h2-evidence` に出力する。独立シーンでは F2 で目的の表示を切り替え、L で検証用スナップショットをロードできる。

### 変更ファイル

| パス | 役割 |
| --- | --- |
| `scenes/vsl/ui/exploration/exploration_h2.tscn` | H2、SubViewport、親 Viewport HUD |
| `src/view/vsl/ui/exploration/{exploration_h2,world_coordinates,world_canvas,world_art}.gd` | HUD、往復変換、投影描画、素材解決 |
| `src/game/vsl/ui/exploration/exploration_adapter.gd` | ホスト・コントローラーと表示への配線、入力所有 |
| `tests/vsl/ui/exploration/` | 独立シーン、検証ランナー、診断素材、Web エクスポートと Chromium 検証 |
| `docs/vsl/ui-imp-03/` | 接続手順、結果、画面証跡 |
