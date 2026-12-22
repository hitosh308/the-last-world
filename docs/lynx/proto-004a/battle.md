# リンクアーツ・異界場・法則ブレイク

この文書の名称、発動条件、コスト、係数と期間は試作案。003Aの手番・対象選択・リソース処理を土台にする。004機能の判定は拡張入口から開始した戦闘だけで有効になる。

## 戦闘ルール定義

[試作カタログ](samples/catalog.json) の `rules` がCの入力。全IDを読み込み時に検証し、未知参照・重複候補・不正係数・未対応の設定は生成前に拒否する。

| フィールド・型 | 必須フィールドと制約 |
| --- | --- |
| `version:int`、`link_gauge_max:int`、`sync_max:int` | 版と両上限。上限は育成カタログと一致させる |
| `gauge_gain:GaugeGain` | `{base_by_kind:{String:int}, effective_bonus:int}`。種別に値がなければ0 |
| `art_interference:{art_id:Interference}` | v1に登録した通常アーツの干渉。 `Interference={channel:Id, power:int}`、正の `power`。敵の生存対象へのダメージ技だけに設定可 |
| `link_arts:{art_id:LinkArt}` | `LinkArt={action:ActionDef, gauge_cost:int, min_sync:int, pair_lock:PairLock?, sync_power_bonus_percent:int, interference:Interference?}`。 `ActionDef` はv1型、APコスト0。 `PairLock={unit_id:Id, lynx_instance_id:Id}`。コストは正でゲージ上限以下、シンクロ条件は範囲内。威力加算率は0〜100の整数で、ダメージ技だけ正値を設定可 |
| `supports:{support_id:Support}` | `Support={trigger:String, min_sync:int, once_per_round:bool, gauge_gain:int}`。試作は `guard_resolved`、1ラウンド1回、正のゲージ加算のみ |
| `enemies:{enemy_id:EnemyExtension}` | `EnemyExtension={learning:int, sync:int, field:FieldDef?}`。未登録敵は学習・シンクロ0、異界場なし |
| `FieldDef` | `{maximum:int, break_rounds:int, affinity_percent:{channel:int}, dependent_action_id:Id}`。最大値と期間は正、倍率は0以上。依存アクションは別辞書を参照 |
| `enemy_actions:{action_id:ActionDef}` | 敵の異界場依存技。v1効果・対象型、APコスト0。試作は生存味方単体へのダメージ技 |
| `mandatory_break_formations:Id[]` | 進行上ブレイクが必須の編成。試作は空配列。必須条件や共有ゲージを使う戦闘は契約を更新してから実装 |

## リンクゲージ

ゲージは人物単位（試作0〜100）。編成内の交代・戦闘不能・蘇生で値を再初期化せず、`unit_id` で保持する。開始時に探索の残量を読み、勝利・逃走帰還で最終値を持ち越す。

| 行動 | 試作獲得量 |
| --- | --- |
| 通常攻撃・通常アーツ・アイテム | 解決した本人に基本4、1対象以上へ実ダメージ・実HP/AP回復・蘇生・実干渉のいずれかがあれば追加4。複数対象でも追加は1回。ミスや上限回復で実変動なしなら基本分のみ |
| 防御 | 解決した本人に8。防御による役割を基本分で評価 |
| リンクアーツ、交代、逃走、敵の行動 | 基本・貢献補正とも0。再送・キャンセル・無効要求でも0 |

貢献判定のAP回復は対象効果の前後を比較し、支払いだけを貢献に数えない。加算は上限に収め、ゼロ差分の通知は省く。正式な獲得式、失敗行動、稼ぎ対策は試作結果から判断する。

## リンクアーツ

Bは現ジョブが定義するリンクアーツ候補IDを `CombatProfile.link_art_candidate_ids` に出す。Cが候補IDを自分のルール定義に照合し、`pair_lock` がある技は行動者の `unit_id` と `lynx_instance_id` の両方が一致する場合だけコマンド候補に含める。不一致は正常な開始文脈として受け付け、当該技の候補行を作らない。未知の候補IDは開始エラー。Bは `pair_lock` を参照しない。Cはシンクロ条件・ゲージ残量・対象候補を手番ごとに評価する。複数理由は `insufficient_sync`、`no_link_gauge`、`no_target` の順で表示する。

入力契約はv1と同じ。リンクアーツ選択で自身の通常行動枠を使い、`resolve` でリンクゲージだけを1回支払う。命中失敗でも支払いは確定する。発動閾値に加え、BD-L04Bの試作として、正の `sync_power_bonus_percent` を持つリンクアーツのダメージ用 `power` に `1 + (sync / sync_max) × (sync_power_bonus_percent / 100)` を掛ける。例えば「炎の弧」は上限100、加算率25%で、シンクロ25・42・100の威力倍率がそれぞれ1.0625・1.105・1.25。開始時の確定シンクロを使用し、中間値を丸めず、他の倍率とともにv1の最終ダメージ丸めを行う。通常攻撃・通常アーツ・基礎能力値、干渉量、命中、コストにはこの倍率を適用しない。対象指定・命中・ダメージ・回復はv1の評価順を共有する。スナップショット取得、拒否、UIの候補選択ではコストや行動枠の追加消費は発生しない。

## 自律支援

試作は `guard_resolved`。本人の防御が解決した直後、現ペアがシンクロ閾値を満たす場合にゲージを追加する。同行者の順や入力待ち時間での自動発動はない。対象や防御効果を置換せず、AP・シンクロ・追加の行動枠・乱数を消費しない。本人×支援IDごとに1ラウンド1回。上限で実加算が0なら支援通知も出さない。同一行動に複数候補があるときは `support_ids` 順で評価する。

## 異界場と法則ブレイク

状態は戦闘中だけ保持する。異界場付き敵の `unit_id` を `field/<unit_id>` に対応させる。同じ `enemy_id` でも各出現枠が別の場を持つ。将来の特殊共有ゲージでは複数の `unit_id` を同一の `field_id` に結び付けられるようにする。その際の対象順・多段干渉の合算・全員戦闘不能時の廃棄は別の拡張仕様とする。

1. 開始は `active` かつ最大値。弱い敵には異界場定義を付けず、画面にメーターも対抗コマンドも要求しない。
2. 対象への通常効果の後、対象が生存しており命中したアーツに干渉設定があるときだけ、`floor(power × affinity_percent[channel] / 100)` を場から減らす。未指定チャンネルの倍率は100、免疫の倍率は0。0未満へは減らさない。クリティカルとダメージ軽減はHPに作用し、干渉量は定義値と相性で独立評価する。通常攻撃にこの試作の干渉設定はない。
3. `active` からゼロに到達した効果で `broken` に遷移する。残りの当該ラウンドと、その後の `break_rounds` 回のラウンドで場依存の特殊アクションを停止し、敵AIは従来の攻撃を選ぶ。場が有効な間は `dependent_action_id` の技を使い、既存AIと同じく生存中の先頭の味方枠を狙う。失った手番は作らず、ターン順、HP・防御、被ダメージ倍率は変更しない。将来、依存能力ごとに弱体版へ差し替えるデータを追加できる。
4. 発生ラウンドを `r`、持続を `n` とし、`round_start(r+n+1)` で、生存中の対象を `active` に戻してゲージを最大へ設定する。 `break_rounds_remaining = max(0, r+n+1-current_round)` は復元までのラウンド開始回数を表示する値。緊急参戦で次ラウンドに入るときにも同じラウンド番号を使う。 `broken` 時の再干渉は延長しない。
5. ブレイク前の自然回復は行わない。将来、敵固有の場回復が解決されたときは `active` の場を上限まで回復できるようにする。キャンセルや入力待ちの実時間では回復・復元しない。戦闘不能の敵には場効果を適用せず、追加の復元演出も出さない。

### 必須遭遇の条件

試作のGate Wardenはブレイクで特殊技を止められ、HPを削り切れば通常の勝利判定で決着する。将来必須にする編成は、進入前に確実に入手可能で、該当の敵に有効で、素材・限定装備・乱数ドロップに依存しない対抗手段を配置する。選択可能な必須ルートで必要な資源が枯渇した場合にも再準備手段を確保する。Eの受入では進行を止める構成を検出し、代替経路も含めて検証する。試作は必須指定のあるデータを読み込み時に拒否する。

## 通知イベント

各通知はv1の `Event` 構造と試行ごとの連番に従う。以下は `data` のキー。

| `type` | `actor_id` | `data` |
| --- | --- | --- |
| `link_gauge_changed` | ゲージの人物 | `{before:int, after:int, cause:String}`、causeは `cost/action/support` |
| `field_changed` | 干渉行動者、復元時はnull | `{field_id:Id, target_id:Id, before:int, after:int, cause:String}`、causeは `interference/restore` |
| `law_break_started` | 干渉行動者 | `{field_id:Id, target_id:Id, restore_round:int}` |
| `law_break_ended` | null | `{field_id:Id, target_id:Id}` |
| `lynx_support_triggered` | 支援を受けた人物 | `{support_id:Id, lynx_instance_id:Id}` |

1回の `resolve` で支払い → v1と同じ並びで主効果 → 各対象の干渉・ブレイク → 本人のゲージ獲得 → 自律支援を確定する。通知は、リンク支払い（該当時）、`action_resolved`、対象順の `field_changed` と直後の `law_break_started`、基本・貢献のゲージ差分、支援通知とそのゲージ差分の順。結果判定は次の `after_action` で既存の優先順に従う。新ラウンドで `round_started` を出した後、生存敵の編成順に `field_changed`、`law_break_ended` を通知してから次の手番へ進む。今回の拡張は新しい乱数呼び出しを追加しない。依存技やリンクアーツのダメージは既存の命中等のタグを使う。
