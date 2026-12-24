# 共通データスキーマ案

スキーマとローダーは VSL-002B-01、`data/vsl/**` の正式な定義・素材台帳は VSL-004B の所有案。架空データは各先行サブタスクのテスト領域に置き、VSL-004B の対象シナリオと素材は承認済みの版に照合する。 [タスクとファイル所有](delivery.md#タスクとファイル所有)

## 格納形式と型

manifest は `res://data/vsl/manifest.json`。新規定義は UTF-8 JSON。テーブルファイルは `{schema_version:1, records:[record,...]}` で、各 record は必須 `id` を持つ。入稿時の配列から、読み込みで `id` をキーにした読み取り専用索引を作る。既存カタログには既存の形状を適用する。

- 表の「必須」は明示フィールド。任意項目は既定値があれば記載し、それ以外は未指定として扱う。明記した場合のみ `null` を許す。数値は有限、`int` は絶対値が 9,007,199,254,740,991 以下の厳密な整数。配列は宣言どおりの順序、集合として扱う配列は重複を拒否する。版1の新規レコードは未知キーをエラーにする。
- 新規定義 ID は `^[a-z][a-z0-9_]*$`、種別内で一意。スポーン、配置、差分対象はマップ内で一意。variant は対象内、フレームとクリップは素材内で一意。参照は大文字小文字を区別し、マップ外からのローカル参照は `map_id + ローカルID` の組で扱う。表示名、セル座標、素材パス、配列添字の変更で ID を変えない。
- 検証版が新規作成する既存カタログの定義キーにも同じ規則を用いる。既存の再利用カタログの ID と、装備ドロップ個体 ID や固定戦台帳キーのような生成値は、それぞれの既存／生成元契約で検証する。生成値は人が入力する定義 ID と別の型。
- `[x,y]` は左上原点、右と下が正。整数セルへの配置は足元をセル中心に置く。素材の px と物理距離は独立で、すべての距離を共通のマップ変換からセル単位へ変換する。 [先行監査の座標・互換性](../vsl-002a/data-save.md#座標と互換性)

| manifest キー | 型・解決先 |
| --- | --- |
| `schema_version, content_version` | 必須。前者は整数1、後者は正整数。 `schema_version` は入稿形式、`content_version` は保存参照を含む内容互換単位。 |
| `build_id, locale` | 必須。前者は固定 `"vsl"` で起動・保存と共通。後者は開始ロケールの文字列（日本語は `ja`）。 [起動](runtime-events.md#起動) · [保存形式](save.md#saveenvelope-v1) |
| `entry_checkpoint_id, initial_party_preset_id` | 必須。各テーブルの ID。開始ノードと初期フラグは下記フィールドから生成し、初期地点の到達条件を満たすこと。 |
| `initial_scenario_node_id` | 必須。scenario_nodes の ID。 |
| `tables` | 必須。キーは `maps, characters, npcs, lynxes, events, dialogues, enemies, encounters, encounter_tables, equipment, arts, assets, cues, checkpoints, party_presets, scenario_nodes, flag_defs, rewards`。値は各 JSON の `res://` パス。0件のテーブルも空配列を明示。 |
| `catalogs` | 必須。`battle, lynx_rules, growth, equipment` は既存形式の JSON への `res://` パス。`growth_initial` は任意で既存 `GrowthCatalog.load_initial` 用。通常の初期状態は PartyPreset が決める。設定された場合も明示的な初期化アダプターによる利用に限定する。 |

リソースパスは正規の `res://` 配下で実ファイルの大小文字と一致し、`..` を含まない。既存カタログを引用する場合も manifest に個別に明示し、外部 URL や試作のデフォルトパスへの暗黙フォールバックは扱わない。Web は既存 Web プリセットの raw JSON を個別同梱する仕様を踏まえ、ネストした検証版 JSON と使用素材を実エクスポート上でも検証する。 [現行プリセット](../../../export_presets.cfg)

## ワールド、人物、進行

| 定義 | 必須項目と型 | 任意項目・既定値 | 整合性 |
| --- | --- | --- | --- |
| `MapDef` | `id,label:String,width_cells:int>0,height_cells:int>0,terrain_layers:Layer[],collision:bool[][],spawns:Spawn[],placements:Placement[],state_targets:StateTarget[]` | `encounter_table_id`、`bgm_asset_id` | レイヤーと衝突グリッドは全行が同じマップ寸法。衝突 true は不可侵。スポーンと配置は範囲内。進行可能な全着地条件に対して衝突・接地余白・到達性を検証。 |
| `Layer, Spawn, Placement` | Layer は `id, tileset_asset_id, tiles:(frame_id\|null)[][]`。Spawn は `id,cell:[int,int],facing:Direction`。Placement は `id,cell:[int,int],kind:"npc"\|"object"\|"activation"` | Placement の `facing` は south、`npc_id` は npc の場合必須、`asset_id` は object の表示素材。 | レイヤー順が描画順。Direction は north/east/south/west。npc の素材は NpcDef から解決、activation は表示なしの発火配置。イベントの逆索引は EventDef の trigger から構築する。 |
| `StateTarget` | `id,default_variant_id,variants:VariantDef[]`。VariantDef は `id, placement_overrides:PlacementOverride[], collision_overrides:CellOverride[]` | PlacementOverride は必須 `placement_id` と任意 `enabled:bool,cell:[int,int],facing,asset_id`。CellOverride は `cell,blocked:bool` | disabled は表示／操作の両方から外す。NPC 素材差し替えは同用途。衝突は明示差分。異なる対象が同じ配置・衝突セルに書き込む定義は拒否し、既定 variant と保存差分から常に同じ投影を生成。 |
| `CharacterDef` | `id,name:String,battle_character_id,growth_character_id,sprite_asset_id` | `portrait_asset_id,battle_sprite_asset_id` | battle と growth の character キーは現行ドメイン上同一。カタログ参照を照合し、発話ページがある仲間は portrait 必須。 |
| `NpcDef` | `id,name:String,sprite_asset_id` | `character_id` | 任意の人物定義参照は加入候補などの関連付け。一般NPCとしての会話表示には適用しない。配置はマップが所有し、進行による変更は StateTarget に登録。 |
| `LynxDef` | `id,species_id` | `sprite_asset_id,battle_sprite_asset_id` | growth.species を参照。種族は定義、所有個体は PartyPreset と growth v2 で管理。 |
| `EventDef` | `id,map_id,trigger:TriggerDef,priority:int,conditions:Condition[],repeat:"once"\|"repeatable",steps:Step[]` | なし | ステップは1件以上。trigger は後述、Step は [タグと引数表](runtime-events.md#ステップと確定) の型付き和型。シナリオイベントと実行コードの接続点はこのタグに限定。 |
| `DialogueDef` | `id,locale:String,pages:Page[]`。Page は `speaker_kind:"npc"\|"companion"\|"narrator",text:String` | Page の `speaker_id` は npc／companion で必須、narrator では省略。 `se_asset_id` は任意。 | pages は1ページ以上、本文は空白のみを不可とする。speaker は npc／character の対応表を参照。仲間は人物定義の portrait、一般NPCと語りは立ち絵なし。初回は manifest locale と一致する ID を直接参照。 |
| `CheckpointDef` | `id,map_id,spawn_id,conditions:Condition[],allow_manual:bool,autosave_on_reach:bool` | なし | 投影済みの到着セル、向き、余白、条件をチェック。手動保存と自動保存の地点はデータ承認が必要。初回開始の登録時は自動保存を発生させない。 |
| `ScenarioNode, FlagDef` | Node は `id`。Flag は `id,type:"bool"\|"int"\|"enum",default`。 | Node の `label:String`。Flag の `min,max:int` は int で必須、`values:String[]` は enum で必須。 | default、条件値、書込値は bool／範囲内 int／列挙のいずれかに一致。 |
| `RewardDef` | `id,item_counts:{item_id:int>0},equipment:[{instance_id,equipment_id,affixes:[{id,value:int}]}]` | なし | 少なくとも一つの付与。item_id は battle.items、equipment_id は EquipmentDef。固定付与個体 ID を全 RewardDef と PartyPreset で重複させない。装備・付与済み報酬・個数上限を commit 前に再検証。 |

`TriggerDef` は `{kind:"interact",source_id:placement_id}`、`{kind:"enter_cell",cell:[int,int]}`、`{kind:"map_entered",source_id:spawn_id}`。対応する `MapDef` 内の配置・セル・スポーンと照合する。`Condition` は `{kind:"scenario_node_is",scenario_node_id}`、`{kind:"flag_is",flag_id,value}`、`{kind:"event_completed",event_id}`、`{kind:"reward_unclaimed",reward_id}`。`event_completed` は `once` のイベントを参照。`set_flag` の `value` と条件値は FlagDef に従う。復旧地点が塞がる差分と、進行への入口を閉じる無条件の循環（例として入場→遷移→同じ入場）は検証エラーとし、条件付き経路は fixture で網羅する。

## 遭遇、装備、カタログ

| 定義 | 必須項目と型 | 任意項目・既定値 | 整合性 |
| --- | --- | --- | --- |
| `EnemyDef` | `id,battle_enemy_id` | `battle_sprite_asset_id,fx_cue_id` | battle.enemies を参照し、リンクス用敵設定と編成から解決可能。HP や EXP は battle と lynx_rules が保持する。 |
| `EncounterDef` | `id,kind:"random"\|"fixed",formation_id` | fixed の場合 `fixed_placement_id` 必須。 `background_asset_id`、`bgm_asset_id`、`intro_cue_id` は任意。 | `BattleCatalog.find_formation(catalog,kind,id)` が formation_id と一致。編成の敵定義すべてに EnemyDef の対応を持つ。fixed は安定した配置 ID を全 fixed で一意にし、EventDef の battle ステップと1対1。random は表からのみ開始。 |
| `EncounterTable` | `id,encounter_ids:ID[],interval_cells:number>0,chance:number[0,1],entry_grace_cells:number>=0` | なし | random の重複しない非空 ID 配列。 `EncounterMeter` の `{ids,interval,chance}` へ変換し同じ単位の実移動量を入力。初版は等確率選択。 |
| `EquipmentDef` | `id,catalog_equipment_id` | `icon_asset_id` | 装備定義キー、装備可能ジョブ、付加効果、ドロップ元の map/enemy を解決する。戦利品と保存では既存 equipment の定義キーを使用。 |
| `ArtDef` | `id,kind:"normal"\|"link",catalog_art_id` | `fx_cue_id, se_asset_id` | normal は battle.arts、link は lynx_rules.link_arts のキー。native／継承・学習は対応する既存 growth テーブルを照合。素材の有無を勝敗・効果判定に使わない。 |
| `PartyPreset` | `id,kind:"initial"\|"join",members:MemberPreset[],inventory:{item_id:int>=0},equipment:[{instance_id,equipment_id,affixes:[{id,value:int}]}]` | なし | MemberPreset は `unit_id,character_id,lynx_instance_id,lynx_id,exp:int>=0,hp:int>=0,ap:int>=0,active_slot:int[0,3]\|null,equipment_slots:{weapon,armor,accessory}`。各装備枠の値は個体 ID または null。初期／加入の用途、個体 ID、枠の重複、装備適合、HP/AP 上限を検証。 |
| `AssetDef, CueDef` | [素材メタデータ](art.md#素材メタデータ) の型を適用 | 同左 | 参照元と素材 kind の整合、Resource 型・同梱を検証。 |

既存カタログのドメイン値は下記の定義を唯一の入力とする。新規テーブルの表示参照からカタログ値を上書きしない。同一用途の `battle_character_id`、`species_id`、`battle_enemy_id`、`catalog_equipment_id`、`(kind,catalog_art_id)` に複数の表示定義がある場合はエラー。既存カタログのうち編成・プレイ進行で使うエントリを横断照合する。

| カタログ | 型・必須の代表項目 | 任意と検証 |
| --- | --- | --- |
| battle v1 | `characters/enemies` の各定義は `name:String,stats:object,attack:action,strength:int>0` と、人物は `art_ids:ID[]`、敵は `exp:int>=0`。stats は `max_hp:int>0` と `max_ap,physical_attack,physical_defense,art_power,art_resistance,speed:int>=0`。 `formations` は `encounter_id,kind,name,escape_allowed:bool,enemy_slots:[{unit_id,enemy_id}]`。 | `BattleCatalog.load_catalog(path)` と `BattleValidation` を使用。枠内 unit_id は一意、既知敵のみ。味方 unit_id と戦闘内で衝突させない。 |
| battle.arts／items | アクションは `name:String,target:{side,scope,condition},ap_cost:int>=0,effect`。side は self/ally/opponent、scope は single/all、condition は alive/ko。effect は damage（channel,power,hit_rate,modifiers）、heal/revive（resource,mode,amount,stat）。items の ap_cost は 0。 | damage の modifiers は親の `damage_defaults` に対する差分。回復の `stat` は mode が stat のときだけ stat ID、他は null。対象・数値の制約は既存バリデーターで検査。 |
| lynx_rules、growth | growth の人物 `level_exp:int[],growth_per_level:stat加算表`、種族 `name,base_job_id,stage_modifiers:stat加算表[],story_unique:bool`。ジョブ、進化、学習、素材の辞書を含む。lynx_rules は `link_arts` と敵、異界場、補助・ゲージ等を定義。 | `GrowthCatalog.load_catalog(battle,path)`、`LynxBattleData.load_rules(battle,path)` を使用し、リンクゲージとシンクロ上限の一致、ジョブ→ネイティブアーツ・リンクアーツ・補助の参照を検査。 |
| equipment | `definitions` の各装備は `label:String,type:"weapon"\|"armor"\|"accessory",rarity,base_modifiers:{stat:int},job_ids:ID[],affix_ids:ID[]`。 `affixes` と `map_drops/enemy_drops:{source_id:{definition_id:int}}` を同梱。 | `EquipmentCatalog.load_catalog(jobs,enemies,path)`。武器は適合ジョブ必須、防具・装飾品は job_ids が空。抽選重みは正、各表の合計100以下。マップ参照の横断検査を追加し、ロード済み装備カタログを growth.equipment に必ず差し込む。 |

[戦闘スキーマと型](../../../src/data/battle/battle_validation.gd#L99) · [リンクス戦闘ルール](../../../src/data/battle/lynx_battle_data.gd#L59) · [育成定義](../../../src/data/lynx/growth_catalog.gd#L45) · [装備定義](../../../src/data/equipment/equipment_catalog.gd#L29) · [遭遇メーター](../../../src/domain/encounter_meter.gd)

## 検証順と合格条件

1. 読込時にファイル、文字コード、JSON 構造、版、型、数値範囲、必須・未知キー、ID の重複を検査する。新規テーブルは配列のまま重複を診断してから索引化。参照解決の前にカタログを既存ローダーで正規化する。
2. 種別付きの横断参照を検査する。マップ→地形／NPC／遭遇、進行→会話／素材／仲間／報酬／地点、カタログ→編成とアイテム、装備→敵とマップを照合。固定配置・一度限りの報酬の所属、永続キー、着地、無条件遷移ループ、キャンセル／逃走可能な構成を検査する。
3. 初期状態と代表的な変化後の状態をランナーで生成する。初期地点と前後の着地、投影された通行・発火、ユニットと装備の適合、終端に到達できることを確認する。技術接続試験では架空の経路を通す。アステラの正式な経路とその続きの品質評価には承認済みコンテンツを使う。 [品質評価](delivery.md#承認済みコンテンツによる品質評価)
4. 素材の `ResourceLoader` 検査と実 PCK の装填を実行する。エラーは `{code,path,message}` にファイル名・レコード ID・フィールド／添字を含め、異常定義は配布の合格を止める。任意素材の未指定は [素材側の既定](art.md#検出と差し替え) を適用する。
