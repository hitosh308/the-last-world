# データモデルと育成

用語とJSON表記は [003Aの表現と所有権](../../battle/proto-003a/interface.md#表現と所有権) に従う。IDは大小文字を区別する。以下の表のフィールドは必須。省略可能なオプションには `null`、該当件数ゼロには空の配列・辞書を使う。数値の範囲・参照・重複を読み込み時に検証し、演算は途中でオーバーフローさせない。保存可能な累積量はJSONで整数を往復できる範囲（試作では最大 `2^53-1`）とする。未知版・不正参照は部分適用せずエラーとする。別の保存形式やデータ正本を要求しない。

## 定義バージョン1

Bは育成定義を所有し、Cは戦闘アクション本体と敵側拡張データを所有する。[試作カタログ](samples/catalog.json) はモック用に両側の定義を収録する。既存の人物・敵・アーツ・アイテム・編成IDは [戦闘カタログ](../../../data/battle/catalog.json) を参照する。

| 型またはカタログキー | 意味と型 |
| --- | --- |
| `stages:Stage[]` | インデックスは0始まり。 `{min_learning:int, inherit_capacity:int}`。学習量は0から厳密に増加、容量は段階に応じて増加。全種共通 |
| `characters:{character_id:Growth}` | `Growth={level_exp:int[], growth_per_level:StatsDelta}`。総EXPの閾値を昇順で保持（第1要素0）。最大レベルは配列長 |
| `species:{species_id:Species}` | `Species={name:String, base_job_id:Id, stage_modifiers:StatsDelta[], story_unique:bool}`。段階ごとの総補正。段階数と同じ長さ |
| `jobs:{job_id:Job}` | `Job={name:String, capabilities:Id[], native_art_ids:Id[], native_art_min_stage:{art_id:int}, link_art_candidate_ids:Id[], support_ids:Id[]}`。各配列は重複なし。 `native_art_min_stage` は同ジョブの `native_art_ids` とキーが完全一致し、全値が有効な段階番号。種と進化先からジョブを導出し、現在段階が必要段階以上の技を定義順で解放する。リンクアーツIDはCへ渡す候補一覧 |
| `evolutions:{evolution_id:Evolution}` | `Evolution={species_id:Id, job_id:Id, stage:int, min_learning:int, material_cost:{Id:int}}`。素材数は正、段階は選択進化用。種は同一系統を指す。進化候補がない種は試作では最後の自動段階まで成長する |
| `protocols:{art_id:Protocol}` | `Protocol={source_species_ids:Id[], victories_required:int, required_capabilities:Id[], capacity_cost:int}`。正の閾値・コスト。進捗は習得閾値で止める。通常アクション定義を参照。継承不可の技はエントリーなし |
| `equipment_compatibility:{equipment_id:EquipmentCompatibility}` | 試作用の読み取り専用定義。 `EquipmentCompatibility={label:String, required_capabilities:Id[]}`。条件タグすべてを現ジョブが持てば使用可 |
| `materials:Id[]` | 進化素材の定義ID。戦闘アイテムとは別在庫 |
| `link_gauge_max:int`, `sync_max:int` | 人物単位のリンクゲージ上限、ペア単位のシンクロ上限。試作は各100 |
| `StatsDelta` | v1 `Stats` の7キーのうち変更するものだけを持つ符号付き整数の辞書。省略キーの補正は0 |

能力値は `CharacterDef.stats + (level-1) × growth_per_level + species.stage_modifiers[stage]`。正式な装備補正を導入する際は有効な装備分を加算する設計とし、最大HPは1、ほかは0を下限とする。ジョブ差は種の補正・アーツ・能力タグで表現する。固有技と支援にシンクロを使う。現在HP/APは最大値と別に保存し、リンクチェンジ・進化・レベルアップ直後に新上限を超えた分だけ切り詰める試作案とする。HP=0は維持する。

## 状態バージョン1

| キー | 意味と型 |
| --- | --- |
| `version:int`, `revision:int` | 育成状態の版とローカル更新番号。開始時0、成功した状態更新にのみ1加算。復元でUIのセッションを更新する |
| `members:{unit_id:Member}` | `Member={character_id:Id, exp:int, hp:int, ap:int, link_gauge:int, equipment_ids:Id[], inherited_art_ids:Id[], protocol_wins:{art_id:int}, learned_art_ids:Id[]}`。永続する人物IDは既存の `unit_id`。装備と継承設定は希望順 |
| `roster:Id[]` | 現在の同行者の安定順。 `members` の部分集合。控えも含む |
| `active_slots:(Id?)[]` | 探索で選ぶ初期4枠。同行者の重複なし部分集合 |
| `owned_lynxes:{lynx_instance_id:Instance}` | `Instance={species_id:Id, learning:int, evolution_id:Id?}`。パーティー共有の所持個体。物語固有の種は1個体まで。同じ種の通常個体は別IDを発行 |
| `links:{unit_id:lynx_instance_id}` | 現在の対応の唯一の正本。値も重複なし。リンクした各人物・各個体は互いに1件だけ。同行者以外の登録人物のリンクも照合対象 |
| `sync:{unit_id:{lynx_instance_id:int}}` | 現在・過去のペアの履歴。未登録ペアは0。関係解消で削除しない |
| `inventory:{Id:int}`, `materials:{Id:int}` | 戦闘アイテムと進化素材の残数。0以上。別の用途・ID空間 |

`level`、段階、現ジョブ、最大HP/AP、有効な装備と継承アーツは派生値。個体のランダム個体値は保存しない。素材・装備の正式な種類や入手仕様は後続審査で扱う。

## リンクチェンジ

1. 探索ホストが編成編集の受付可否と状態リビジョンを検証する。戦闘モードでは `battle_active`。対象人物と個体は既存IDに限る。
2. 希望する個体が未リンクなら対象人物のリンクを置換する。別の人物にリンク済みなら、双方の同意に相当する明示的な交換操作で同時に入れ替える試作案とする。交換相手のIDを検証する。既リンク個体の一方的な移動や同行者の未リンク化は受け付けない。同行者の初期リンクは編成確定前に割り当てる。
3. 新しいペアのシンクロは履歴の値を読み、なければ0。人物のEXP・習得済みアーツ・ゲージ、個体の学習と進化、全ペア履歴は維持する。費用は0。
4. 新しいジョブ・段階で装備と継承の有効状態を再計算し、必要なら残HP/APを上限で切り詰める。希望設定を残し、戻したときに適格なら自動的に有効へ戻る。新旧リンクと派生値を一括で確定する。同一ペアの再選択は状態更新なし。

## 成長と報酬

- 人物EXPは既存の `rewards.character_exp[unit_id]` を勝利時に加える。EXP閾値をまたいだ分だけその人物の成長傾向を反映する。控えと戦闘不能者も既存どおり受け取る。
- 勝利報酬の学習データは、開始時に確定した所持個体の全件に同じ値を加える。戦闘中の育成・獲得による所持変更をロックする。複数閾値の到達は1回の報酬で再計算する。試作では段階0・1が自動、段階2は選択進化。条件を満たしただけなら自動段階の上限に留まる。
- シンクロ報酬は、開始時の同行者とそのリンク個体の全ペアに同じ値を加算し、上限で止める。控えや戦闘不能は対象に含める。過去のペアや同行していない人物のペアには加えない。
- 進化操作は戦闘外で対象個体、候補の種、学習量、素材在庫を検証し、選択と素材消費を一括確定する。 `evolution_id` を個体に保持するため、将来の素材による進化先変更でも個体ID・学習・ペア履歴を引き継げる。再進化の操作は試作範囲外。
- 勝利以外の成長報酬は空。リンクゲージの通常帰還時の反映と敗北時の復元は [終了結果](interface.md#終了結果と反映) に従う。

## アーツの習得と継承

1. 戦闘側が「勝利した試行で有効な自分のコマンドを1回以上解決した人物」を `experienced_unit_ids` として返す試作案。攻撃、防御、回復、アイテム、交代、リンクアーツなどの行動種は問わない。控えから出場して行動すれば対象になる。Bは開始時ペアの種が `source_species_ids` に含まれ、開始時の進化先から決まるジョブと段階で解放済みのネイティブアーツであり、プロトコル定義がある技だけを習得対象にする。継承経由で使用できる技、未解放技、プロトコル定義のないジョブ専用技は対象外。未習得かつ対象の技だけ、人物の `protocol_wins` を1進め、閾値到達時に `learned_art_ids` へ一度だけ追加する。習得済み技の進捗は閾値に固定する。リンクチェンジや進化で習得・進捗を消去しない。帰還時の成長・進化で新たに解放された技は次の対象戦闘から数える。同種別個体との実戦も同じプロトコルに蓄積する。習得のしきい値や控えの扱いは [未決事項](decisions.md) を参照。
2. `inherited_art_ids` を希望順に評価する。未習得・継承不可の新規設定は拒否。現在のジョブが既にネイティブとして持つ技は `native_art` と表示して容量を使わず、希望自体は保持する。必要タグが揃わなければ `incompatible`。揃った技は残容量以上を消費できず、不足時は `over_capacity`。後方の適格な技が収まるなら有効化する。並べ替えで優先度を選べる。設定の重複は拒否する。
3. 段階別の `inherit_capacity` を継承に使用する。ネイティブの実行領域は予約済みとみなし、表示する容量は継承に使える余剰値。アーツを設定してもAP・ゲージは変化しない。実行時の通常アーツは既存どおりAPを支払う。
4. 戦闘に渡す通常アーツは「ネイティブ順 → 有効な継承順」を重複なしで構成する。リンクアーツは別リスト。装備の実行条件も同じ変更時に再評価する。

## 装備互換性の試作契約

`equipment_ids` は外部から与えられた希望設定。Bは `evaluate_equipment` でジョブの `capabilities` と装備の `required_capabilities` を比較する。現ジョブがない場合の能力タグは空集合。未知の装備IDやジョブID、重複した希望IDは状態検証エラーとし、互換性不足は有効な状態として `enabled=false, reason="incompatible_equipment"` を返す。リンク交換・進化後に同じ希望順で再判定し、適格に戻った時点で自動的に有効となる。Dは返却ビューのラベルと無効理由を表示する。試作定義が扱うのは互換性と表示で、装備取得・変更UI・能力補正はPROTO-005の範囲。 [装備のモック](samples/equipment-compatibility.json)
