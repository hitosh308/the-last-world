# 戦闘インターフェース v1

## 表現と所有権

交換値はGDScriptの `Dictionary`、`Array`、`String`、`int`、`float`、`bool`、`null`。JSONと同名のキーを使い、整数として宣言した値は読み込み時に整数値か確かめてから `int` に正規化する。数値は有限、IDは空白なしの非空文字列で大文字小文字を区別する。以下の `Id` は `String`、`T?` は `T` または `null`、`T[]` は順序付き配列、`{Id: T}` はIDをキーとする辞書。表のキーは必須で、値がなければ指定どおりに `null`、`[]`、`{}` を使う。

カタログと開始データの `version` は整数 `1`。BとCは同じ版を使う。後続タスクで必須キー、型、列挙値や操作の意味を変えるときは、契約とサンプルを合意の上で先に更新する。Bは入力と出力を深くコピーし、UIは取得値を読み取り専用として扱う。Node、Resource、座標、描画パス、現在時刻は交換値に含めない。装備等の将来データを扱う場合も、003Dから戦闘へは評価済みの定義を渡せる。

## 定義カタログ

`catalog` は `{version:int, damage_defaults:DamageModifiers, characters:{Id:CharacterDef}, enemies:{Id:EnemyDef}, arts:{Id:ActionDef}, items:{Id:ActionDef}, formations:{Id:FormationDef}}`。辞書のキーは定義IDであり、行動主体・出現枠のIDとは別に管理する。編成の `(kind, encounter_id)` はカタログ内で一意とする。

| 型 | 必須フィールド |
| --- | --- |
| `Stats` | `max_hp`, `max_ap`, `physical_attack`, `physical_defense`, `art_power`, `art_resistance`, `speed` は整数。最大HPは1以上、ほかは0以上 |
| `CharacterDef` | `name:String`, `stats:Stats`, `attack:ActionDef`, `art_ids:Id[]`, `strength:int`（正、逃走用評価） |
| `EnemyDef` | `name:String`, `stats:Stats`, `attack:ActionDef`, `strength:int`（正）、`exp:int`（0以上）。試作AIはこの攻撃を使用 |
| `FormationDef` | `encounter_id:Id`, `kind:String`（`random/fixed`）、`name:String`, `escape_allowed:bool`, `enemy_slots:EnemySlot[]` |
| `EnemySlot` | `unit_id:Id`, `enemy_id:Id`。配列順が敵の表示順。同じ敵定義から複数体の生成可 |
| `ActionDef` | `name:String`, `target:TargetSpec`, `ap_cost:int`（0以上、アーツのみ正の値を指定可）、`effect:EffectDef` |
| `TargetSpec` | `side:String`（`self/ally/opponent`）、`scope:String`（`single/all`）、`condition:String`（`alive/ko`）。sideは行動者基準で、`ally` は本人を含む同陣営、`self` は本人のみ。試作の効果対象は戦闘枠内で、`self` は `single/alive` |
| `DamageEffect` | `kind:"damage"`, `channel:String`（`physical/art`）、`power:float`（正）、`hit_rate:float`（0〜1）、`modifiers:Dictionary`（下記の個別設定）。対象条件は `alive` |
| `DamageModifiers` | `variance_min:float` と `variance_max:float`（`0 < min <= max`）、`crit_enabled:bool`、`crit_rate:float`（0〜1）、`crit_multiplier:float`（1以上） |
| `RecoveryEffect` | `kind:String`（`heal/revive`）、`resource:String`（`hp/ap`）、`mode:String`（`fixed/ratio/stat`）、`amount:float`（正）、`stat:String?`（`stat` 時は `Stats` のキー、それ以外は `null`）。`heal` は `alive` の味方または本人、`revive` は `ko` の味方かつ `resource="hp"`。 `ratio` の値は1以下 |

`damage_defaults` は全キー必須。通常攻撃・アーツの各ダメージ定義は `modifiers` でキー単位に上書きし、省略キーはカタログの値を引き継ぐ。 `{}` なら全キーが共通値、`null` と未知のキーは無効。Bは共通値、個別キーの型と値、結合後の範囲を検証する。 `crit_enabled=false` の技でも率と倍率の型・範囲は同じで、判定時には適用しない。

通常攻撃は `opponent/single/alive` の物理攻撃でAP消費0。アイテムは使用時に在庫を1消費する。1行動の定義は1効果で、全体対象は同じ効果を各対象に適用する。面・列・複合対象の拡張は別版で扱う。

## 戦闘開始

Bの `res://src/domain/battle/battle_session.gd` は `RefCounted`。スクリプトの静的メソッド `create(start: Dictionary, catalog: Dictionary, roll: Callable) -> Dictionary` は `{session:RefCounted?, error:Error?}` を返す。成功時は `session` のみ非null。Dが実セッションを生成して渡し、Cは `RefCounted.call()` を介して下記のメソッドを呼べる。

| `BattleStart` | 型・意味 |
| --- | --- |
| `version` | `int` |
| `battle_id` | `Id`。遭遇開始ごとにDが一意に発行し、リトライで保持 |
| `attempt` | `int`。1始まり、リトライごとに単調増加 |
| `formation_id` | `Id`。カタログの編成を参照 |
| `party` | `PartyMember[]`。同行者の安定順。EXP配布と緊急参戦の順に使用 |
| `active_slots` | `(Id?)[]`。長さは常に4、インデックス0〜3が戦闘枠、未使用枠は `null` |
| `inventory` | `{Id:int}`。戦闘アイテムの開始時個数。非負、未所持は辞書にない場合も0扱い |
| `strength_overrides` | `{Id:int}`。同行者と編成内の敵の `unit_id` をキーとする逃走用戦力の確定値。値は正の整数。未指定主体は定義の `strength` を使い、全員が定義値なら `{}` |

`PartyMember = {unit_id:Id, character_id:Id, lynx_id:Id, lynx_name:String, hp:int, ap:int}`。人物の `unit_id` は探索でも安定、リンクスIDは同行者内で一意。リンクスは人物に付随し、単独の対象・行動枠を持たない。 `active_slots` のIDは同行者の重複なしの部分集合、それ以外は控え。編成の敵 `unit_id` と味方 `unit_id` は一戦内で重複しない。参加枠と編成には開始時点で生存者が各陣営1体以上必要。敵は定義の最大HP/APで開始する。味方のHP/APは開始値を使用し、HP=0を戦闘不能とする。

Bは定義の係数・型・範囲、全参照、定義内の重複、開始枠、HP/AP上限を検証してからセッションを作る。 `strength_overrides` の未知IDや不正値は `invalid_start`。失敗時は乱数を消費せず、戦闘セッションを返さない。カタログ読込・参照エラーの検出はBの `src/data/battle/` が担い、Dは呼び出し側の安全な復帰を担う。乱数の呼び出し規約は [試作ルール](rules.md#乱数契約) を参照。

## セッションと進行

| メソッド | 呼び出し側と戻り値 |
| --- | --- |
| `get_snapshot() -> Dictionary` | C/D。現在の `Snapshot`。繰り返し呼び出しても状態・乱数は変わらない |
| `submit(intent: Dictionary) -> Dictionary` | C。現在の入力要求に `Intent` を送る。 `StepReply` |
| `advance() -> Dictionary` | Cのシーン進行スクリプト、またはヘッドレスのテスト駆動。自動進行を1ステップ行う。 `StepReply` |
| `get_result() -> Variant` | C/D。終了時の `BattleResult`、終了前は `null`。何度取得しても同じ値 |

`StepReply = {ok:bool, snapshot:Snapshot, events:Event[], error:Error?}`。成功した `submit/advance` ごとに `revision` が1増加し、応答は操作後の状態とその操作で発生したイベントを返す。失敗時は現在のスナップショットとエラー、空のイベント配列を返し、状態・連番・乱数・消費量を変更しない。初期状態は `revision=0`、イベントなし。 `advance` の呼び出しはアニメーション完了後など、Cの進行スクリプトが直列化する。 `awaiting_command` では `advance` を拒否し、経過時間で進行しない。

## UIスナップショット

| `Snapshot` | 型・意味 |
| --- | --- |
| `battle_id`, `attempt`, `revision` | `Id`, `int`, `int`。表示とイベントの照合用 |
| `encounter_name`, `encounter_kind` | `String`, `String`（`random/fixed`） |
| `phase`, `round` | `String`（[状態 ID](rules.md#状態遷移)）、`int`（最初の `round_start` 実行前は0） |
| `actor_id` | `Id?`。現在の行動者。 `awaiting_command/resolve/after_action` で設定、ほかはnull |
| `units` | `{Id:UnitView}`。控え・戦闘不能者も含む |
| `active_slots`, `enemy_order`, `reserve_ids` | `(Id?)[]`（4枠）、`Id[]`（編成順）、`Id[]`（同行者順） |
| `turn_order` | `Id[]`。現在の行動者と消費済み・無効になった枠を除いた、現ラウンドの残り |
| `request` | `InputRequest?`。`awaiting_command` の時だけ値あり |
| `outcome` | `String?`。終了時 `victory/defeat/escaped`、それまではnull |

`UnitView = {name:String, side:String, lynx_name:String?, hp:int, max_hp:int, ap:int, max_ap:int, ko:bool, guarding:bool}`。 `side` は `party/enemy`、敵の `lynx_name` はnull。UIの配置は `active_slots` と `enemy_order` に従い、数値・状態・候補はセッションから取得する。

## UIからの入力

`InputRequest = {request_id:Id, actor_id:Id, options:CommandOption[]}`。 `request_id` はセッション内で一意。Bは例として `battle_id:attempt:revision` を使える。UIは値を解析せず返す。

`CommandOption = {option_id:Id, kind:String, label:String, ap_cost:int, item_count:int?, enabled:bool, reason:String?, target_mode:String, target_ids:Id[]}`。 `kind` は `attack/art/guard/item/swap/escape`。各アーツ・アイテムは個別の候補行。 `option_id` は要求内で一意で、 `item_count` はアイテム候補以外ではnull。 `enabled=true` なら `reason=null`。無効理由は `no_ap/out_of_stock/no_target/no_reserve/escape_forbidden`。複数該当時は資源不足を先に返す。攻撃・防御・交代・逃走は各1行、アーツは習得済み定義を人物の `art_ids` 順、アイテムはカタログ全件をID昇順で返す。

| `target_mode` | 候補と送信値 |
| --- | --- |
| `choose_one` | `target_ids` から正確に1つを選ぶ。単体攻撃・回復・蘇生・交代先。交代だけは生存控えが候補 |
| `automatic` | `target_ids` をプレビューできる。全体効果、自己対象はBが確定する。 `selected_target_id=null` |
| `none` | `target_ids=[]`。防御・逃走。 `selected_target_id=null` |

`Intent = {battle_id:Id, attempt:int, request_id:Id, actor_id:Id, option_id:Id, selected_target_id:Id?}`。UIはメニューの開閉や対象選択のキャンセルをローカルで扱い、決定時だけ送る。選択可能な対象をUIで再計算しない。成功した `submit` は入力要求を閉じて `resolve` に移る。効果・資源の反映は次の `advance` で1回行う。要求・候補・対象を再検証し、キーの不一致、古い入力、二重送信を拒否する。

## 行動結果とイベント

`Event = {seq:int, round:int, type:String, actor_id:Id?, data:Dictionary}`。 `seq` は試行中1始まりで連続し、応答間で昇順。イベントは再取得型のログを持たず、進行スクリプトが受領順に描画へ渡す。イベントの重複判定キーは `battle_id, attempt, seq`。 `data` の必須キーは次の通り。

| `type` | `actor_id` | `data` |
| --- | --- | --- |
| `round_started` | null | `order:Id[]` |
| `guard_expired` | 対象本人 | `{}` |
| `turn_started` | 行動者 | `{}` |
| `action_resolved` | 行動者 | 下記 `ActionResult` |
| `reinforcements` | null | `active_slots:(Id?)[]`（更新後の全4枠） |
| `battle_ended` | null | `outcome:String` |

`ActionResult = {kind:String, label:String, ap_spent:int, actor_ap_before:int, actor_ap_after_cost:int, item_id:Id?, item_spent:int, targets:TargetResult[], guard_applied:bool, swap_in_id:Id?, escape_succeeded:bool?}`。 `actor_ap_before` は支払い前、 `actor_ap_after_cost` は支払い直後で、差は `ap_spent`。コスト0でも行動者のその時点のAPを両方に入れる。未使用の消費量は0、配列は空、任意IDや逃走判定はnull。交代元はイベントの `actor_id`。逃走失敗も消費された1行動として `escape_succeeded=false` で通知する。

`TargetResult = {target_id:Id, hit:bool, critical:bool, hp_before:int, hp_after:int, ap_before:int, ap_after:int}`。対象ごとに効果の適用直前・直後の値を返す。 `ap_before` は行動コスト支払い後の値なので、自己AP回復でも支払いと回復を区別できる。回復・蘇生は `hit=true, critical=false`。ミスは `false,false` でHP/APは同値。回復対象外の資源や上限に達した資源も前後同値で示す。戦闘不能と蘇生の演出はHPの0境界の変化から判定できる。Bは支払いと全対象への適用を1ステップで確定し、Cは支払い、各対象の効果の順にイベントを再生する。表示の最終値は応答のスナップショットに合わせる。

## エラー

`Error = {code:String, message:String, path:String?}`。 `message` はログ・デバッグ用、UIの文言はコードを参照し、未知のコードは汎用表示にする。 `path` は入力キー等の位置（例 `active_slots[2]`）、該当しない場合null。

| `code` | 条件 |
| --- | --- |
| `unsupported_version`, `invalid_catalog`, `invalid_start` | 開始失敗。入力の版、定義、開始値のいずれかが不正 |
| `invalid_intent` | 入力の必須キー・型が不正 |
| `stale_request` | 戦闘ID・試行・要求ID・行動者が現要求と一致しない、または現在の要求がない |
| `unknown_option`, `option_disabled`, `invalid_target` | それぞれ未定義候補、無効候補、不正な対象指定 |
| `invalid_phase` | `awaiting_command/finished` での `advance` |

`submit` の検査順は構造、現在要求、候補存在、有効性、対象。拒否からは返却スナップショットで再描画できる。開始失敗の復旧は [探索接続](integration.md#開始と中断) に従う。

## 終了結果

`BattleResult = {battle_id:Id, attempt:int, outcome:String, party_vitals:{Id:Vitals}, inventory:{Id:int}, rewards:Rewards, available_actions:String[]}`。
`Vitals = {hp:int, ap:int}`、 `Rewards = {character_exp:{Id:int}}`。全同行者の最終HP/AP、戦闘アイテムの最終在庫を絶対値で返す。在庫は開始時に存在したキーだけを保持し、消費し切ったキーは0。勝利時は控え・戦闘不能を含む各同行者に同量のEXPを提示し、逃走・敗北時は空辞書。EXP自体のレベル反映やリンクスの成長は戦闘外の責務。

| `outcome` | `available_actions` | Dにおける扱い |
| --- | --- | --- |
| `victory` | `["return"]` | HP/AP・在庫・EXPを反映して探索へ |
| `escaped` | `["return"]` | HP/AP・在庫を反映して探索へ |
| `defeat` | `["retry","load_checkpoint"]` | 最終状態は画面表示に使用。探索には反映せず、開始時点またはチェックポイントへ |

### 結果画面からの要求と応答

Cの本番シーン `res://scenes/battle/battle.tscn` のルートは、入場前に `bind_session(session: RefCounted) -> void` でセッションを受け取る。結果画面からは `signal exit_requested(request: Dictionary)` を送る。Dは通知元のシーンに `receive_exit_reply(reply: Dictionary) -> void` を呼ぶ。この往復は探索ホストと結果画面の間で行い、戦闘セッションのイベント連番や結果には影響しない。

| 型 | 必須フィールド |
| --- | --- |
| `ExitRequest` | `battle_id:Id`, `attempt:int`, `request_id:int`（試行内で1から増加）、`action:String`（`return/retry/load_checkpoint`） |
| `ExitReply` | 要求と同じ4キーおよび `ok:bool`, `error:Error?`。成功は `ok=true, error=null`。失敗は `ok=false` でエラーを返す |

1. Cはボタン選択を受理すると、送信前に要求を保留状態にし、結果画面の選択肢を無効化する。同時に保留する要求は1件。
2. Dは現在のシーン、戦闘ID、試行、要求番号を検証する。受付済みの番号以下、処理中の追加要求、旧シーンや旧試行からの要求は無視する。照合可能な現試行の新規要求を受理したら、その番号を消費し、実セッションの `BattleResult.available_actions` で選択を検証して1回だけ応答する。
3. 失敗時はDが処理ロックを解放してから応答し、終了済みセッション・結果画面と探索中断状態を維持する。Cは保留中の4キーと一致する応答のみ処理し、失敗理由を表示して選択肢を戻す。再選択は同じ試行で新しい要求番号を使う。処理済みの応答や旧試行の遅延応答は無視する。
4. 成功時はDが反映または遷移を確定し、元のシーンが有効な間に成功応答を渡してから通知を切断し画面を交換・終了する。Cは成功後に選択肢を再有効化しない。リトライ成功時は新しいセッションとシーンが増加した `attempt` を使用し、要求番号は1から始まる。

| 失敗コード | 意味 |
| --- | --- |
| `invalid_exit_action` | 現試行で選択が終了結果から許可されていない |
| `retry_failed` | 開始データ・新規セッション・戦闘シーンを準備できない |
| `checkpoint_unavailable` | 復元に使えるチェックポイントを取得できない |
| `checkpoint_restore_failed` | チェックポイントの内容または復元先を準備できない |
| `result_apply_failed` | HP/AP・在庫・報酬・帰還先を検証し、反映を確定できない |

Cは失敗コードを表示文言に対応させる。 `Error.message` と `path` はDのログに使える。失敗通知と再選択の例は [結果画面のサンプル](samples/result-exit.json)、反映と復元の確定条件は [結果と帰還](integration.md#結果と帰還) を参照。
