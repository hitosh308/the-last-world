# PROTO-003C 戦闘UIの試遊と検証

Godot 4.8.stable.official.6b1d9928d の Compatibility を使用する。既存プロジェクトの 1120 × 704 ビューポートで動作する。

```bash
./scripts/check.sh
"$GODOT_BIN" --path . res://tests/battle/ui/mock_battle.tscn
"$GODOT_BIN" --headless --path . --script res://tests/battle/ui/run.gd
```

## 操作

矢印キーまたは Tab でフォーカスを移動し、Enter で決定する。Esc または **Back** で選択を1段戻す。マウスではリストの行や、対象選択中に強調された戦闘枠をクリックできる。全体・自己対象は対象を表示してから **Confirm** で確定する。ログの履歴は右パネルでスクロールできる。

モック画面の右下でシナリオを切り替えられる。

| シナリオ | 確認手順 |
| --- | --- |
| **2-person patrol** | 2人と空き枠を確認する。**Attack** から敵を選ぶとクリティカルで勝利する。**Escape** を選ぶと逃走する。**Return to exploration** は最初の要求で失敗し、次の要求でモックの帰還先に切り替わる。 |
| **4-person formation** | Mira の **Arts** → **集中** → **Confirm** で AP が 9 → 6 → 16 と表示される。別の試行で **波動** を使うと複数の敵とミスを確認できる。続く Rowan の手番で **Swap** を選ぶと控え2人が表示される。**Guard**、**Items**、禁止された **Escape** も確認できる。 |
| **Last stand** | 出場者の戦闘不能、Sera の緊急参戦、敗北まで自動で進む。**Retry battle** は失敗を1回返してから同じシナリオの新しい試行に切り替わる。**Load checkpoint** は取得失敗と復元失敗を1回ずつ返し、3回目にモックの復元先へ切り替わる。 |

## 検証

| ID | スタンドアロンランナーの確認範囲 |
| --- | --- |
| C01 | 2人・4人、リンクス、空き枠、同じ敵名の表示順、現在の行動者、防御、控えの選択 |
| C02 | 矢印・Enter・Esc・マウス、単体・全体・自己・無対象、取消、無効理由、古い要求からの再選択、決定の連打とキーリピート |
| C03 | APの支払いと回復、HP回復、クリティカル、ミス、KO、交代、緊急参戦、3種類の終了結果、保留中の二重入力、失敗と再選択、要求番号と旧試行・遅延応答、モックホストの画面交換 |

描画可能な環境では、事前に作成した任意の出力先を渡すと検証中のフレームを PNG で保存できる。

```bash
"$GODOT_BIN" --path . --script res://tests/battle/ui/run.gd -- --capture-dir=/absolute/path/to/output
```

## PROTO-003Dからの接続

`res://scenes/battle/battle.tscn` を生成し、シーンツリーへ追加する前に `bind_session(session)` を呼び、`exit_requested` を探索ホストに接続する。

戦闘画面は `get_snapshot`、`submit`、`advance`、`get_result` をセッションに呼び出す。終了時は探索ホストが要求を受け取り、戦闘ID・試行・要求番号・アクションを含めた応答を、通知元の `receive_exit_reply(reply)` に返す。失敗時は戦闘画面を保持する。成功時は応答を渡してから探索へ戻るか、新しい戦闘シーンと試行に交換する。

## 試作用素材

背景、人物、敵、リンクスは本タスクで作成した仮素材。日本語ラベル用の `NotoSansJP-Battle.ttf` は、既存の [フォント出典](../../../assets/fonts/README.md) と同じ Noto Sans JP 原版を Regular で固定し、かなと JIS 第1水準などを収録したサブセット。ライセンスは [SIL Open Font License 1.1](../../../assets/battle/OFL-NotoSansJP.txt)。
