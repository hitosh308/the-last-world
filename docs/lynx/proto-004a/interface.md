# 共通インターフェース

## 003A v1との互換性

| 境界 | v1経路 | リンクス拡張経路 |
| --- | --- | --- |
| 生成 | `BattleSession.create(start, catalog, roll)` | `BattleSession.create_lynx(start, catalog, context, rules, roll)` |
| 戦闘データ | 現行 `BattleStart` と `catalog.version=1` | 同じv1形式に、版を持つ別引数の `context.version=1`、`rules.version=1` を組み合わせる |
| セッション | `get_snapshot/submit/advance/get_result`、既存のフェーズ・入力・エラー | 同じメソッドと入力。スナップショット・候補・終了結果に拡張値、同じイベント連番に新イベントを返す |
| 画面と帰還 | `bind_session`、`exit_requested`、`receive_exit_reply` | 同じ入口と [v1の要求・応答](../../battle/proto-003a/interface.md#結果画面からの要求と応答) |

基準実装の [`battle_validation.gd`](../../../src/data/battle/battle_validation.gd) は既知キーを組み直すため、`BattleStart`・カタログの任意キーに拡張値を混ぜると正規化で落ちる。開始データの項目と型を活用しながら、別入口で拡張の必須値を検証する。v1セッションから返る値・候補・イベント・乱数順序は従来どおり。004機能を使う戦闘には対応UIを接続する。機能なしの戦闘を同じUIで受けるときは `lynx` キーの不在で判定する。既知の拡張版で未知のイベントはスキップして最新スナップショットへ収束し、未対応の拡張版は接続時にエラーを返す。

交換値、配列の順序、コピー、`Error` の構造は003Aに準拠。以下のフィールドは必須。空と任意値の扱いも同じ。 `create_lynx` の戻り値は `{session:RefCounted?, error:Error?}`。版エラーは `unsupported_version`、開始文脈不正は `invalid_start`、拡張ルール不正は `invalid_catalog`。開始検証失敗は乱数・探索・育成状態を変更しない。

## 戦闘開始

1. Eが探索の `(kind, encounter_id)` で編成を解決する。Bの育成計算から人物ごとの確定能力、アーツ、現ペア、戦力を取得する。Eは同じスナップショットから以下の開始データを渡し、報酬受取対象のスナップショットを試行に結び付ける。
2. `BattleStart` の既存の `unit_id`、`character_id`、`lynx_id`、`lynx_name`、HP/AP、同行順、4枠、アイテム在庫、`strength_overrides` を使用する。 `lynx_id` に個体IDを写す。編成は探索の希望枠を使い、生存出場者がいなければ同行順の生存者を最大4人まで配置する。生存同行者なしなら開始を拒否する。
3. 逃走用 `strength_overrides` は人物または敵の `unit_id` をキーとする正の確定整数。試作例は `base_strength + 2 × (level-1) + stage`、未設定はv1の定義値。Cはv1どおり生存かつ出場中の値を集計し、逃走閾値・確率・逃走不可条件を保つ。
4. Cは基礎カタログをv1検証に通し、開始文脈は別途検証する。拡張経路での味方HP/AP上限と通常アーツ候補は `context.party_by_unit` の確定値を使う。既存の開始検証のID・枠・在庫・戦力規則を共用し、上限チェックと人物定義の戦闘内展開だけにこの文脈を渡す。定義IDはそのままにし、同じ `character_id` でも `unit_id` ごとの値を持てる。戦闘内の敵のHP/AP上限はv1値を使用する。
5. 解決した戦闘カタログ・拡張ルール・開始値とシードを固定する。探索進行や報酬受取名簿はEが管理し、セッションには渡さない。開始失敗時は探索ロックを解放し、保存位置と帰還猶予へ戻す。

| 拡張データ | 必須フィールド |
| --- | --- |
| `StartContext` | `{version:int, party_by_unit:{unit_id:CombatProfile}}`。全同行者と完全一致 |
| `CombatProfile` | `{lynx_instance_id:Id, job_id:Id, stats:Stats, art_ids:Id[], sync:int, link_gauge:int, link_art_candidate_ids:Id[], support_ids:Id[]}`。ペアIDは `BattleStart.party[].lynx_id` と一致。通常技と支援は確定済みの参照。リンクアーツは現ジョブの候補ID。Cが専用ペアの条件を評価 |
| `FrozenRecipients`（E内部） | `{revision:int, owned_ids:Id[], linked_pairs:{unit_id:lynx_instance_id}, native_art_ids_by_unit:{unit_id:Id[]}}`。 `linked_pairs` は開始時同行者と完全一致。ソートした所持IDと同行順を使う。`native_art_ids_by_unit` はBが開始時に解放済みのネイティブ技だけを算出した値で、継承分を含まない。キーは開始時同行者と完全一致 |
| `rules` | [戦闘ルール定義](battle.md#戦闘ルール定義) |

基準の `party.gd::initial` は `data/battle/start_two.json` からEXP=0で初期化する。004試作プロファイルはその `unit_id`、`character_id`、`lynx_id`、編成・残量・在庫・EXPを引き継ぎ、承認された初期個体、未設定の学習・シンクロ・ゲージ・習得履歴の値を明示的に補う。初期化データに個体IDと種の明示対応を持つ。正式な入力と出力は下表の `initialize_from_v1` を使う。既存のv1チェックポイントを変換する場合も同じ規則で検証し、変換できない参照は `checkpoint_restore_failed`。試作プロファイルの切替案は [責任分界](delivery.md#並列実装とマージの順序) に記載する。

## 終了結果と反映

`BattleResult.party_vitals`、`inventory`、`rewards.character_exp`、`available_actions` は既存の構造。拡張経路は結果に `lynx={version:int, link_gauge_by_unit:{unit_id:int}, learning_per_owned:int, sync_per_pair:int, experienced_unit_ids:Id[]}` を追加する。ゲージは全同行者の絶対値。敵定義ごとの勝利報酬を編成内の出現枠分だけ合計し、`learning_per_owned` と `sync_per_pair` を1受取先当たりの量として返す。経験者は同行順。逃走・敗北ではEXP・経験者が空、学習とシンクロが0。ゲージは画面用の最終値を返せる。

| 結果と操作 | 反映手順 |
| --- | --- |
| `victory/return` | 開始時の上限で最終HP/APを検証。開始時の受取名簿とネイティブ解放一覧を使い、残アイテム・ゲージ・EXP・学習・シンクロ・プロトコル進捗の候補を作る。成長後の上限で残量を切り詰める。帰還地点と全領域の候補を検証し、まとめて確定する |
| `escaped/return` | HP/AP、在庫、リンクゲージを確定。報酬が空であることを検証。探索では帰還座標と歩行猶予、移動キーの解放を待つ現行経路を使う |
| `defeat/retry` | 同じ `battle_id`、`attempt+1`、同じ初期値・確定文脈・ルール・乱数シードで準備。味方ゲージも開始時点、敵の異界場も初期値へ。学習・シンクロ・EXP・消費品・進化素材は試行前の状態。新セッションとシーンが揃ってから試行番号を確定し、帰還情報は保持 |
| `defeat/load_checkpoint` | 保存地点・宝箱・地域解放と、編成・在庫・育成状態全体を一つのスナップショットから復元。未リンク個体、進化素材、全ペア履歴、習得と継承希望、人物ゲージも含める。敵の戦闘内状態と旧試行を破棄し、次の遭遇は新 `battle_id` で始める。試作は現行の起動時メモリ内チェックポイント |

Eは現在シーン、`battle_id`、`attempt`、受付番号、許可操作を検証し、既存の終了要求ロック内で処理する。開始時の育成リビジョン・受取先、結果のキー集合・値域・EXP額の均等性、在庫が開始時を超えないこと、帰還先を検証してから、候補と反映済み `(battle_id, attempt)` を同時に確定する。結果は実セッションから読む。UIの再送では加算しない。確定前に失敗したら `result_apply_failed` 等で待ち状態へ戻り、次の受付番号で再選択できる。遅延通知と重複受付は状態を変更しない。確定後の成功応答を元シーンに返してから通知を切断し、画面を交換する。チェックポイント復元後も遭遇ID発行器を巻き戻さず、UIの編成セッションを更新する。永続セーブが導入される場合は状態と反映済み記録の保存単位を揃える。

## 編成・育成UI

Eが探索ホストのアダプターを用意し、Dは同じインターフェースのモックを使用する。Bはドメイン処理で各候補の成否と理由を導出する。UIは生の所持辞書や戦闘カタログを変更しない。

| メソッド・型 | 契約 |
| --- | --- |
| `bind_growth_port(port:RefCounted)` | 育成・編成シーンの注入口。ホストが入力モードとポートの寿命を管理 |
| `port.get_view() -> GrowthView` | `{version:int, view_id:Id, revision:int, editable:bool, members:MemberView[], lynxes:LynxView[], slots:(Id?)[], choices:GrowthChoice[]}`。人物と個体は安定順。編集中に戦闘を開始しない |
| `MemberView` | `{unit_id:Id, name:String, level:int, exp:int, next_level_exp:int?, hp:int, ap:int, stats:Stats, lynx_instance_id:Id?, job_name:String?, sync:int?, link_gauge:int, link_gauge_max:int, capacity_used:int, capacity_max:int, arts:ArtView[], equipment:EquipmentView[]}` |
| `LynxView` | `{lynx_instance_id:Id, species_name:String, stage:int, learning:int, next_stage_learning:int?, linked_unit_id:Id?, evolution_id:Id?}` |
| `ArtView` | `{art_id:Id, label:String, learned:bool, progress:int?, required:int?, origin:String, capacity_cost:int?, configured:bool, enabled:bool, reason:String?}`。originは `native/inherited/protocol`。無効理由は `not_learned/not_inheritable/native_art/incompatible/over_capacity` 等 |
| `EquipmentView` | `{equipment_id:Id, label:String, enabled:bool, reason:String?}`。適格なら `reason=null`、不適格なら `incompatible_equipment` |
| `GrowthChoice` | `{option_id:Id, kind:String, label:String, enabled:bool, reason:String?, unit_id:Id?, lynx_instance_id:Id?, other_unit_id:Id?, evolution_id:Id?, slot_index:int?, material_cost:{Id:int}}`。kindは `change_link/swap_link/evolve/set_slot/clear_slot`。必要素材と無効理由はホスト側から表示用に渡す |
| `port.submit(command) -> GrowthReply` | `command={view_id:Id, revision:int, action:String, option_id:Id?, unit_id:Id?, inherited_art_ids:Id[]}`。 `action=choose` は現候補のID（人物指定null、配列空）、`action=set_inherited` は人物IDと希望順（候補null）。戻り値は `{ok:bool, view:GrowthView, error:Error?}` |

`view_id` は画面接続ごと・チェックポイント復元後に新しくし、閉じた画面からの操作は `stale_view`。版とリビジョンの照合後に状態と候補を再検証する。失敗時は現ビューを返し、副作用を起こさない（例 `battle_active`、`invalid_growth_command`、`growth_option_disabled`、`insufficient_materials`）。確定後の再送は古いリビジョンになる。同じ値への変更は副作用なし。UIは `reason` を文言に変換し、確定済み編成・装備や互換性の変化を返却ビューで描画する。

## 戦闘UI

| 交換箇所 | 追加される値 |
| --- | --- |
| `Snapshot.lynx` | `{version:int, party:{unit_id:PartyLynxView}, field_id_by_enemy:{unit_id:Id}, fields:{field_id:FieldView}}`。全同行者のゲージを掲載。異界場を持たない敵はマップの対象外 |
| `PartyLynxView` | `{link_gauge:int, link_gauge_max:int, sync:int, job_id:Id}` |
| `FieldView` | `{current:int, maximum:int, state:String, break_rounds_remaining:int}`。 `state=active/broken`。非ブレイク時の残ラウンドは0 |
| `CommandOption` | 004のみ `link_gauge_cost:int?` を追加。リンクアーツの `kind=link_art` では正の値、`ap_cost=0`、`item_count=null`。通常候補の追加値はnull。理由 `no_link_gauge`、`insufficient_sync` を追加 |
| `Event` | [戦闘の通知](battle.md#通知イベント)。既存の `action_resolved` でリンクアーツのAP差は0。 `data.kind=link_art` を表示できるようにする |

UIはHP/AP、人物ゲージ、敵の異界場を別に描画する。異界場のない敵カードには追加ゲージがない。フィールド効果、ブレイク、復元、支援にはテキストを使い、色だけで区別しない。リンクアーツは手番のコマンド候補から既存の対象選択・キャンセル・決定へ入り、可否・対象・コストをセッションの候補から取得する。結果画面の報酬欄は結果の提示値を使い、控え・未リンク所持個体への反映先は帰還側の確定状態で表示できる。演出中の入力抑止、重複イベント判定 `(battle_id, attempt, seq)`、最終スナップショットへの収束は既存経路を使う。

## 育成ドメインと探索ホスト

育成ルールはBが提供する値変換で、探索の現在状態の所有者はE。エラーはv1の `Error` 形式。正常応答は `error=null`、異常応答では他の戻り値を `null` にする。型と状態はコピーで受け渡す。

| Bの提供口 | Eが渡す値と受け取る値 |
| --- | --- |
| `initialize_from_v1(party, initial, growth_catalog, battle_catalog)` | `party` は正規化済みv1のパーティー状態（`party`・`active_slots`・`inventory`・`exp`）。`initial={species_by_instance:{lynx_instance_id:Id}, unlinked_instances:{lynx_instance_id:Instance}, materials:{Id:int}}`。現リンクはv1行から作り、人物のゲージ・習得・設定・プロトコル進捗とペア履歴、リンク済み個体の学習と進化は0・空・nullの該当値を初期値とする。指定外・不足・重複の対応、未定義人物、上限違反を拒否し、`{state:Dictionary?, error:Error?}` を返す。新規開始はEがv1開始データからEXP=0を付けて呼ぶ。移行時は保存EXPを使う。 |
| `validate_state(state, growth_catalog, battle_catalog)` | 版・参照・ID・整合性・残量を検証し `{state:Dictionary?, error:Error?}`。旧v1の編成を復元可能な場合は専用の初期化データで事前に変換する |
| `build_profiles(state, growth_catalog, battle_catalog)` | `{context:StartContext?, strength_overrides:Dictionary?, native_art_ids_by_unit:Dictionary?, error:Error?}`。人物のみの戦力を返し、Eが必要に応じて敵個体の値を合わせる |
| `evaluate_equipment(equipment_ids, job_id, growth_catalog)` | `{equipment:EquipmentView[]?, error:Error?}`。希望ID順にラベル・可否・理由を返す純粋判定。Bが `build_growth_view` と状態変更の準備に用いる。Dは同じ `EquipmentView` のモックを読み、ポートだけに接続する。 |
| `build_growth_view(state, growth_catalog, battle_catalog, view_id, editable)` | `{view:GrowthView?, error:Error?}`。探索ホストがモードから編集可否を指定 |
| `prepare_growth_change(state, growth_catalog, battle_catalog, view, command)` | `{state:Dictionary?, error:Error?}`。Bが現状態と照合して変更候補を作る。Eが現在の画面・モードを再確認してから確定 |
| `prepare_battle_return(state, growth_catalog, battle_catalog, start, context, recipients, result)` | `{state:Dictionary?, error:Error?}`。開始文脈と結果のバリデーション、報酬と育成済み残量の候補を作る。帰還の成功応答・再送照合・探索状態確定はEが担当 |

Eは、Bが返した育成候補、Cが返す戦闘結果、Dの表示を上のインターフェースで結び付ける。Eの単独テストでは固定の成功・拒否・障害応答を注入できる。

`initialize_from_v1` はリビジョン0で現在のリンクおよび所持を構成し、予備個体の初期値を検証する。 `start_two.json` の初回例と `start_four.json` のv1回帰の期待値は [初期化サンプル](samples/initialization.json) を参照。004試作の移行元は育成定義を持つ2人用状態。4枠回帰データの6人は既存 `BattleSession.create` へ渡す。4枠と控えを拡張経路で検証する後続の独立モックでは、6人全員の育成・種・所持・リンク・戦闘プロファイルを明示した専用フィクスチャを用意する。
