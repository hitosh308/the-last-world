# 既存機能の技術監査

根拠リンクはすべて監査基準の実装を参照する。再利用判定は接続箇所ごとに示す。同一機能でもドメイン、画面、試作用の初期化で判定が異なる。以下の「改修」は後続工程で変更すべき責務を示し、専用モード側の実装や差し替えを含む。

| 領域 | 区分 | 根拠と後続の判断 |
| --- | --- | --- |
| 探索 | そのまま／アダプター／改修 | 距離を受ける `EncounterMeter.reset/advance` はそのまま利用できる。`_physics_process` の実移動量、入力解放待ち、探索復帰時の猶予は専用シーンに接続可能。現行 `_input/_interact` はモードとイベント種別を直接分岐するため、検証版では移動→接触→ランダム遭遇の仲裁を専用ホストに置く。 [遭遇メーター](../../../src/domain/encounter_meter.gd#L12) [探索入力](../../../src/game/exploration.gd#L260) |
| マップ | そのまま／アダプター／改修 | `ExplorationState.visit/restore` の訪問・開錠・開封は同じデータ形状なら再利用できる。現行の地形・アクター描画は32 pxの単行アトラス用アダプターで利用。地形差分や動的オブジェクトを導入する検証版では `_load_region/_replace_colliders` 相当の投影を分離する。 [探索状態](../../../src/domain/exploration_state.gd#L27) [マップ描画](../../../src/view/exploration_map.gd#L18) [地域読込](../../../src/game/exploration.gd#L351) |
| イベント | アダプター／新規 | `_nearest_event` の近傍検索、既存の宝箱・遷移・固定遭遇の操作モデルを再利用可能。現行は半径46 px、距離同値時は配列で先に見つかった要素。条件付きの発火、順序、操作ロック、永続済みの実行履歴は検証版で新設。 `open_chest` は開封フラグのみ。`_interact` は表示を更新するが、宝箱によるアイテム在庫加算は行っていない。 [イベント入口](../../../src/game/exploration.gd#L304) [近傍検索](../../../src/game/exploration.gd#L403) [開封](../../../src/domain/exploration_state.gd#L36) |
| 会話 | アダプター／新規 | `exploration_hud.gd::show_dialogue` と `primary_pressed/back_pressed` でテキストの表示・送りを接続できる。現行の最終ページの受注／報告は `_mara_event` に依存。複数段の選択、CG表示と終了通知は必要になった範囲で専用プレゼンターを追加。 [HUD](../../../src/view/exploration_hud.gd#L107) [会話進行](../../../src/game/exploration.gd#L426) |
| 戦闘 | そのまま／アダプター／改修条件あり | `BattleSession.create_lynx/get_snapshot/submit/advance/get_result`、`BattleAttempt.prepare`、`battle.gd::bind_session/receive_exit_reply` を使える。遭遇選定、出入口、背景と FX の固定 ID をアダプターで吸収。共有 HP・部位連携・全滅以外を勝利にする仕様が採用された場合は、カタログ、セッション、報酬、UI の改修が必要。 [セッション](../../../src/domain/battle/battle_session.gd#L31) [戦闘生成](../../../src/game/battle_integration/battle_attempt.gd#L16) [UI 出口](../../../src/game/battle/battle.gd#L213) |
| リンクス | そのまま／アダプター | `LynxBattle` のゲージ、リンクアーツ、異界場・法則ブレイクと `GrowthDomain.build_profiles` を再利用。試作デフォルトのルールファイルを引く `LynxParty.load_trial` の代わりに検証版の組合せを供給する。 [リンクス戦闘](../../../src/domain/battle/lynx_battle.gd#L51) [プロファイル](../../../src/domain/lynx/growth_domain.gd#L29) [試作初期化](../../../src/game/battle_integration/lynx_party.gd#L9) |
| 育成 | そのまま／新規 | `GrowthDomain.validate_state/build_growth_view/prepare_growth_change/prepare_battle_return` で状態検証と差分計算。加入は検証済みの候補を作る操作として新設する。 `GrowthState._initial_state` は新規作成用で、進行中の状態を保った加入操作には使えない。 [育成ドメイン](../../../src/domain/lynx/growth_domain.gd#L18) [初期化](../../../src/data/lynx/growth_state.gd#L71) |
| 装備 | そのまま／アダプター | `Loadout` の適合判定と補正、`Loot.generate` のシード付き抽選、`BattleReturn.prepare` の帰還候補生成を再利用する。装備定義と初期装備は検証版から供給。`LynxParty._initialize_equipment` は Rowan と試作用アイテムの ID に依存する。 [装備補正](../../../src/domain/equipment/loadout.gd#L26) [戦利品](../../../src/domain/equipment/loot.gd#L9) [帰還候補](../../../src/domain/lynx/battle_return.gd#L11) [初期装備](../../../src/game/battle_integration/lynx_party.gd#L34) |
| セーブ／ロード | アダプター／新規 | `SlotStore.write_slot/_select` と JavaScript の比較付きトランザクションは実績のある方式。現行 `SlotStore` と `SaveService` の型は具体的な `Snapshot` に結合し、Web のグローバルも固定。検証版の状態コーデック・名前空間・チェックポイントは専用実装が必要。 [スロット](../../../src/data/save/slot_store.gd#L54) [サービス](../../../src/data/save/save_service.gd#L17) [Web ブリッジ](../../../assets/save/indexed_db.js#L4) |
| UI | そのまま／アダプター／新規 | `growth.gd::bind_growth_port`、戦闘シーンは既存の信号・ポートで利用可能。 `GrowthPort` のホスト呼び出しと `view_id` 検証を専用ホストで受ける。探索 HUD と戦闘表示は坑道ラベル、地域・敵の演出、帰還アクションを確認して接続し、CG と失敗時の再試行・復旧導線を追加する。 [育成UI](../../../src/game/lynx_ui/growth.gd#L27) [ポート](../../../src/game/battle_integration/growth_port.gd#L7) [戦闘表示の設定](../../../src/game/exploration.gd#L516) |
| データローダー | そのまま／アダプター／新規 | `BattleCatalog.load_catalog`、`LynxBattleData.load_rules`、`GrowthCatalog.load_catalog/load_initial`、`EquipmentCatalog.load_catalog` はパス指定で再利用。 `ExplorationLoader.load_world/parse` は32 px試作スキーマ向け。検証版のマニフェスト、ID 横断参照、素材・イベント・チェックポイントの検証を追加する。 [戦闘](../../../src/data/battle/battle_catalog.gd#L7) [ルール](../../../src/data/battle/lynx_battle_data.gd#L10) [育成](../../../src/data/lynx/growth_catalog.gd#L11) [装備](../../../src/data/equipment/equipment_catalog.gd) [探索](../../../src/data/exploration_loader.gd#L9) |

ここでいう「そのまま」は型・入力契約を満たした既存関数単位の判定。試作シーン全体の継承を前提としない。

## PROTO-001〜006 の実際の入口

| 試作 | ネイティブ | Web |
| --- | --- | --- |
| 001 | `godot --path . res://scenes/prototype.tscn`、または `godot --path . -- --prototype=001` | `?prototype=001` |
| 002／003 系 | 引数なしで探索、通常・固定遭遇で v1 戦闘へ。002単独と003の別プロファイルは実装上存在しない | クエリなしで同経路 |
| 004 | `-- --prototype=004` | `?prototype=004` |
| 005 | `-- --prototype=005`、追加 `--demo` | `?prototype=005`、追加 `&demo=1` |
| 006 | `-- --prototype=006`、追加 `--design`、`--exploration-art`、`--battle-fx` | `?prototype=006`、追加 `&design=1`、`&exploration_art=1`、`&battle_fx=1` |

`project.godot` の主シーンは `scenes/exploration.tscn`。 `_requested_prototype` は試験用 `prototype_override` を優先し、ネイティブでは `OS.get_cmdline_user_args()` の既知値、Web では `JavaScriptBridge.eval` と URL クエリを読む。未知の試作値は現状、通常ルート相当。005/006 にある敵攻撃補正や005デモの固定シードは試作の初期化に属する。 [プロジェクト](../../../project.godot#L12) [起動分岐](../../../src/game/exploration.gd#L80) [引数](../../../src/game/exploration.gd#L159) [デモ](../../../src/game/exploration.gd#L478)

## 坑道固有処理と切断点

| 現行の責務 | 実装根拠と検証版での接続 |
| --- | --- |
| 受注・進入・番人勝利・報告 | `mine_investigation.gd::transition` は `ashford_guide`、`mine_entrance`、`gate_warden` と地名に固定した四段階の判定。 `mine_investigation_text.gd` と `exploration.gd::_mara_event/_enter_mine/_commit_quest` が会話と進行をつなぐ。検証版はデータ定義の条件と効果へ接続する。 [状態遷移](../../../src/domain/story/mine_investigation.gd#L21) [会話データ](../../../src/data/story/mine_investigation_text.gd) [坑道進入](../../../src/game/exploration.gd#L740) |
| 地域・固定戦の出現 | 006 の `_ready` が Reedmarch 訪問による開放を消し、最初の入坑で開放と着地を一緒に反映。 `_refresh_map_events` と `_begin_battle` は `can_spawn_gate_warden` を描画と開始でそれぞれ確認する。検証版の表示、衝突、発火は同一の投影結果から導く。 [開放](../../../src/game/exploration.gd#L98) [表示](../../../src/game/exploration.gd#L370) [開始](../../../src/game/exploration.gd#L460) |
| 勝利確定と二重反映 | `_exit_battle` は送信元・`battle_id/attempt/request_id`・処理中・適用済みを検査。 `_prepare_exit` で番人用遷移と育成候補を準備し、帰還でまとめて適用。 `_applied_attempts` はメモリ内。`transition` の `reward_id` 単体に汎用の報酬台帳機能はなく、検証版では進行と報酬の永続ガードを新設する。 [帰還](../../../src/game/exploration.gd#L530) [候補](../../../src/game/exploration.gd#L583) |
| 自動保存と敗北帰還 | `proto_006.gd::commit/save/load_slot` と `Snapshot` は坑道の段階・既定スポーン・Ashford 帰還に結合する。受注、初回入坑、固定戦勝利帰還、報告で自動保存。検証版は独自の安全地点と復旧条件を定義する。 [006 オーケストレーション](../../../src/game/proto_006.gd#L17) [保存契約](../../../src/data/save/snapshot.gd#L9) [呼び出し](../../../src/game/exploration.gd#L652) |
