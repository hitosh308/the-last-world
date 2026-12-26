# VSL-004B-02 アステラ港の探索・進行データ

[PR #50](https://github.com/hitosh308/the-last-world/pull/50) のマージを確認し、最新 main の `b5be3ca395b30a3dd2085175ade13a560f076c9a` から `codex/vsl-004b-02-astera` を作成した。同 SHA の push CI は13ジョブ成功。着手時に GitHub 上で03のブランチとPRを確認できなかったため、03の分岐元としてもこの SHA を引き継ぐ。 [基準 CI](https://github.com/hitosh308/the-last-world/actions/runs/51864478119)

02 が [02 時点の manifest 候補](https://github.com/hitosh308/the-last-world/blob/ca7640e73892677e0149f27934b534b2314e7ea2/data/vsl/astera-manifest.json) とマップ・人物参照・進行・固定遭遇データを所有する。AssetDef と CueDef は03が担当し、候補 manifest は `data/vsl/astera-assets.json` と `data/vsl/astera-cues.json` を参照する。素材ID・フレームは #50 の [接続一覧](../vsl-004b-01/asset-connections.json) を使用する。残る正規カタログ・地点・初期編成のパスも候補 manifest に明示した。

標準 VSL 起動は `res://data/vsl/manifest.json` の存在を検出する。04 の有効化までは `astera-manifest.json` を専用入口で読み、統合時に承認済みの全テーブルと照合して標準名へ切り替える。04 では `content_version` と正式保存の互換方針も確定する。 [起動契約](../vsl-002b/runtime-events.md#起動)

## 探索の接続

| 区間 | 検証用の進行と通行 |
| --- | --- |
| VS-S00 | `astera_lab` の窓を調べると受信ランプが点灯する。扉の操作後に出口セル `[11,5]` が通行可能になり、接触で港のパン屋前へ移動する。 |
| VS-S01 | `astera_harbor` のパン屋前からカイ、ルクス、ミナの場面を経て、`astera_backstreet` を西から東へ抜ける。港の階段から灯台に上がり、同じ階段を下りて見学船へ進む。 |
| VS-S02 | 船影のキュー後、階段に柵が出て閉鎖される。避難誘導で荷車脇の固定戦が有効になる。勝利確定で橋への通路が開き、ミナが橋に移る。橋の接触イベントで破損表示と衝突を適用し、`[26,12]` から港側へ戻れる。 |
| VS-S03 | 瓦礫にいる赤帽の子の救助後に、朝に通った裏道の東口が有効になる。朝と逆向きに抜け、パン屋側で夜明けイベントに到達する。 |

衝突と表示差分は MapDef の `state_targets` に記述した。海岸は NW=1、NE=2、SW=4、SE=8 の頂点マスクで辺を揃え、水際と崖面を遮断する。港の上下段は `x=16,17` の階段でつなぎ、`y=4,5,6` に上端・段・下端を置いた。H2 の内部解像度は480×270、タイルは24px、人物セルは48px、接地アンカーは `[24,40]`。人物と建物の重なりは既存の足元 Y-sort に従う。レイアウトと操作点は02の接続案として検証し、原本照合と実画面評価で調整する。

通常遭遇表は空で、固定戦の EncounterDef は `astera_black_beast` 1件。発火配置は港 `astera_quay_beast [17,11]`、背景は `astera_bg_astella_battle_background`。EventRunner に固定戦を渡し、勝利後のマップ差分・進行を戦闘結果と同じトランザクションに積む。固定勝利キーは `fixed:astera_quay_beast`。敗北・再戦・復旧と保存確定には既存 BattlePort／EventRunner／SaveService を使う。

## 03 への引継ぎ

座標は各 MapDef の論理セル。表の表示状態は確定済みスナップショットから投影できる。表示中に差分適用前の姿や別フレームが必要な演出は、原本確認後に `play_effect`、`show_cg`、会話ステップを使う位置を合わせる。MapDef の配置指定は `asset_id`・向きまでで、map_object の個別フレーム選択は現行 H2 の既定フレーム描画からは指定できない。

| EventDef ID | 対象セル・確定する表示 | 03で接続するキュー・素材候補 |
| --- | --- | --- |
| `vs_s00_window` | 研究室 `fogged_window [3,2]`。 `receiver [6,3]` を `astera_opening_receiver_off` から `astera_opening_receiver_on` へ。 | `astera_cg01_opening_r1` の挿入位置と窓の見せ方を原本照合。 |
| `vs_s00_receiver_and_knock` | 研究室 `receiver [6,3]` と `lab_door [11,5]`。扉を `astera_opening_lab_door_closed` から `astera_opening_lab_door_open` へ。 | EventDef は `astera_receive_pulse` を受信機へ渡す。候補素材は `astera_fx_receive_pulse`。ノックの音源・同期は保留。 |
| `vs_s00_to_bakery`、`vs_s01_bakery`、`vs_s01_mina` | 港 `bakery [4,8]`、`lux [7,7]`、`mina [8,8]`。 `astera_object_bakery`、`astera_actor_lux`、`astera_npc_mina`。 | パン屋のベルは部屋退出からパン屋場面までのどこで鳴らすか、音源とともに照合。 |
| `vs_s01_lighthouse`、`vs_s01_sightseeing_boat` | 港 `lighthouse [19,3]`、`boat_view [21,15]`、`sightseeing_boat [22,17]`。 `astera_map_lighthouse_h2_r1`、`astera_event_sightseeing_boat`。 | 視線・カメラ・会話の順番を照合。 |
| `vs_s02_black_ship`、`vs_s02_evacuation` | 港 `seaward_view [24,15]` から `black_ship_water [26,15]` へ演出。 `port_worker [10,11]`、`stair_rail [17,5]`。 | EventDef は `astera_ship_appearance` を水上の発火配置へ渡す。候補は `astera_fx_ship_dark`、`astera_fx_ship_lit`。船影と避難誘導の内訳を原本照合。 |
| `vs_s02_black_beast` | 港 `cargo_cart [17,10]` を `astera_event_cart_tipped` に切替。 `mina [27,12]` は西向き、`bridge_gate [25,12]` は非表示。 | 戦闘背景とポーズは #50 の接続一覧を使用する。戦闘アクションと FX 対応を正式カタログと照合。 |
| `vs_s02_bridge` | 港 `[26,12]` で発火。 `bridge_edge [27,12]` を `astera_event_bridge_plank` から `astera_event_bridge_broken` へ。ミナと先端側の板を非表示。 | `astera_pose_soldier_abduction_r2` の `idle_*`／`carry_*`、`astera_pose_mina_rescue_reach` は候補。兵の向き・効果・ポーズ順を照合。 |
| `vs_s03_rescue_child` | 港 `child_trapped [13,15]` の `astera_pose_child_trapped` を非表示、`child_red [14,15]` の `astera_npc_npc_child_red` を表示、`upper_alley [14,8]` を有効化。 | `astera_pose_child_reach`、`astera_pose_kai_carry_rescue_r2` の `west_*`／`east_*` は候補。向きとフレーム順を照合。 |
| `vs_s03_return_alley`、`vs_s03_return_bakery`、`vs_s03_dawn` | 裏道 `east_entry [16,5]` から `west_exit [1,7]` を経て、港 `dawn [3,10]` に到達。 | 夜明けの色調・画角・CG の採否を照合。 |

`astera_receive_pulse` と `astera_ship_appearance` は02から03へ渡す CueDef ID。期間・音・クリップは03で承認資料に合わせる。検証の1msはfixture内だけで使う。個別フレーム、固定戦の表示、ベル／ノック等の同期は03でアダプターを接続する。H2 の共通仕様に手を入れる場合は、先に演出限定の対応を比較する。対象は `src/view/vsl/ui/exploration/world_canvas.gd` の map_object フレーム選択と `src/game/vsl/presentation_port.gd` の既存キュー引き渡し。現行の代替は EventRunner から Pose/FX を表示する03の演出アダプターを使い、地形・衝突・戦闘確定を MapDef／既存ポートに任せる方法。

## Library 未取得と承認待ち

Cloud から指定3件に HTTP 403 が返り、作業環境の添付領域にも原本はなかった。依頼文の場面順、#50 の素材と既存契約を実装の根拠にした。台詞や承認待ちの設定は下表のとおり。

| 資料・必要な判断 | 影響する場面と扱い |
| --- | --- |
| [シナリオ第七稿](https://chatgpt.com/library?file_id=libfile_e073013773fc8191a4c13498fb1f8a97&account_id=personal) | VS-S00〜S03 の本文、話者、場面内の順番、CG・演出の挿入位置。正式会話テーブルは空。各場面のイベントIDと操作点を用意した。 |
| [ART-009 制作引継ぎ](https://chatgpt.com/library?file_id=libfile_2a09dbb078988191a729a0029c091919&account_id=personal) | 港・階段・裏道の配置との照合、開閉・破損の見え方、CG、救助と連れ去りの向き、戦闘ポーズ・FX・SE 対応。検証では #50 で承認済みの PNG と AssetDef ID を使用。 |
| [品質検証版開発計画](https://chatgpt.com/library?file_id=libfile_2b1aada5dae881919e54919208284b15&account_id=personal) と第七稿 | VS-S02 の黒い獣の HP・行動・報酬・勝利条件・逃走可否、カイ／ルクスの初期編成と技、各カタログの正規 ID。検証は fixture の撃破勝利と敗北を使った。正式な特殊勝利条件が必要なら戦闘契約をレビューする。 |
| 品質検証版開発計画と第七稿で保存地点を確定 | 初回到着、VS-S02 の敗北復旧地点、VS-S03 の終了時の手動／自動保存。候補 manifest は承認済み `checkpoints` が必要で、正式 EventDef に保存地点更新はまだ入れていない。 |
| G1 の通し試遊 | 18〜25分は目標。本文・正式戦闘・演出を統合した後に所要時間、視覚品質、操作誘導と目的文を評価する。 |

## 検証手順

Godot 4.8 stable の `GODOT_BIN` を使う。Web の既存ビルドにはインストール済みエクスポートテンプレートを参照する `XDG_DATA_HOME` が必要。

```bash
./scripts/check-astera.sh
./scripts/check.sh
./scripts/check.sh web
./scripts/check.sh vsl-web
```

専用入口は `build/` に一時 manifest と分離プロフィールを作る。入稿済みの AssetDef 123件を使い、既存 ContentLoader で原寸リソース・素材参照・マップ・イベント・固定遭遇を横断検証する。1回目は02のマップと EventDef をそのまま読み、境界試験では保存地点・テスト報酬・障害注入用の後続演出を加えた fixture を読み込む。通常回帰と VSL fixture Web は既存入口で実行する。

| 検証 | 結果 |
| --- | --- |
| 02専用検証 | 103件成功。水際マスクの辺、階段の通行・閉鎖、扉と橋の状態、足元座標、イベント順と裏道の往復を確認。通常遭遇は抽選0回、固定戦は通しで1回。 |
| 固定戦と確定境界 | fixture で勝利・敗北・再戦・敗北復旧を確認。戦闘後の演出失敗を再開し、EXP・固定勝利台帳・fixture 報酬の一度だけの確定と、古い通知の拒否を確認。 |
| 保存 | fixture の夜明け地点で自動・手動を各1世代作成し、新規 RunHost に両方から復元。正式保存地点と18〜25分の計測は承認済みコンテンツの統合後に実施する。 |
| 既存回帰・Web | `./scripts/check.sh`、`./scripts/check.sh web`、`./scripts/check.sh vsl-web` が成功。標準 Web PCK に02の候補データを確認。 |
