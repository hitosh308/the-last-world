# UI-IMP-05-C 戦闘リザルト帰還前表示契約

基準は `8d9b59b7fceda34165ba5215b94e0bd55846e3f0`。main CI #118 の全10ジョブ成功を確認して着手した。 [main CI #118](https://github.com/hitosh308/the-last-world/actions/runs/51703025755)

## 生成と確定

`BattleAttempt.prepare()` のセッション生成口で勝利が確定した `advance()` を受け取る。`BattlePort` は戦闘開始時の育成状態・対象者とセッションの正規結果を既存の `GrowthDomain.prepare_battle_return()` に渡し、BD-BATTLE-RETURN-01 の補充を含む帰還候補を一度だけ保持する。候補作成エラーも同じ試行に保持する。

通常戦は既存の帰還操作でホストに候補を渡す。固定戦では帰還操作で候補をイベント作業状態に積み、後続演出の失敗と再試行を経ても同じ値を引き継ぐ。イベント完了、固定戦の報酬台帳、後続のイベント効果はイベント終端で一括確定する。戦闘リザルトの戦利品は当該戦闘分。保存とロードでは確定済みの状態を扱う。 [戦闘と帰還](../vsl-002b/battle.md#結果と帰還) · [イベント契約](../vsl-002b/runtime-events.md) · [BD-BATTLE-RETURN-01](../vsl-002b-03/README.md#bd-battle-return-01-前衛の自動補充)

## 公開 API

| API | 契約 |
| --- | --- |
| `BattlePort.get_result_view(identity, source) -> Dictionary` | `battle_id`、`attempt`、`run_token`、`base_revision` の全フィールドと現行画面を照合する。正常に準備された勝利の間、同じ読み取り専用の投影を返す。戦闘中、逃走、敗北、候補作成エラー、旧試行・旧所有権、画面終了後は空の辞書を返す。 |
| `attempt["get_result_view"].call(identity)` | `begin()` と再戦結果の `attempt` が返す、当該画面に送信元を固定した読み取り口。`EventRunner.battle_started(request, attempt)` の `request` をそのまま渡せる。 |
| `BattlePort.result_ready(view, source)` | 有効な勝利の投影を準備した後、現行画面に対して一度通知する。終端コマンドの再生完了より前に届くことがある。画面更新時は画面と4項目を照合し、取得に成功した投影を使う。 |
| `BattlePort.finish(exit_request, source)` | 既存の `exit_requested` と同じ要求を受け取る。`run_token` と `base_revision` を指定した場合は検証し、省略時はポートが保持する値とホストの通知契約で照合する。勝利の帰還では表示元の候補を再利用する。 |

投影の辞書と配列は入れ子も読み取り専用。表示期間中の値は `kind` が `random` または `fixed`、`outcome` が `victory`。`base_revision` は RunState の基準 revision。

| フィールド | 内容 |
| --- | --- |
| `members[]` | 戦闘開始時のロスター順。`unit_id`、`character_id`、`lynx_instance_id`、`pair_id`（`{unit_id, lynx_instance_id}`）、`standby`（開始時に前衛枠外）、`exp_gained`、`sync_gained`、`level_before`、`level_after`、`stat_changes`。 |
| `stat_changes[]` | 既存の戦闘能力項目のうち値が変わった項目を `{stat, before, after}` で返す。最大HP、最大AP、物理攻撃、物理防御、アーツ威力、アーツ耐性、速度を既存順で扱う。 |
| `lynxes[lynx_instance_id]` | 開始時の全所有個体を掲載する。`lynx_instance_id`、`species_id`、`learning_gained`、`version_before`、`version_after`。Ver. の値は既存育成の0起点の `stage`。 |
| `equipment_drops[instance_id]` | 既存帰還処理で得た装備個体。`definition_id` と実際に付いた `affixes` を含む。ドロップがない場合は空。名称・効果の表示には既存カタログの同じIDを使う。 |

増分は戦闘開始状態と候補の差。シンクロの上限で抑えられた増分と、最大Lv／Ver. でも既存ルールで加算されるEXP／学習を反映する。能力差は既存育成から導出した有効値を使う。

## UI-IMP-05 の接続例

`battle_started` で受け取った要求と読み取り口をその画面に結び付ける。BT3-R1 の演出終了時に読み、R1-R2 は同じ投影を渡して表示する。帰還ボタンは既存戦闘画面と同じ `exit_requested` を一度だけ送る。`EventRunner` が受け取り、`receive_exit_reply` への応答も担当する。固定戦の画面を閉じる時点では結果はイベント候補で、確定は `EventRunner.finished` の `completed` を待つ。 [HORIZON 共通 UI の責任分界](../ui-imp-01/README.md#接続例と責任分界)

```gdscript
# 表示画面を組み立てる側の例。再戦では新しい引数で接続し直す。
func _on_battle_started(request: Dictionary, attempt: Dictionary) -> void:
	var screen: Control = attempt["scene"]
	var read: Callable = attempt["get_result_view"]
	var render_result := func() -> void:
		var view: Dictionary = read.call(request)
		if view.is_empty():
			return
		for member: Dictionary in view["members"]:
			var lynx: Dictionary = view["lynxes"][member["lynx_instance_id"]]
			add_growth_row(member, lynx)
		show_equipment_drops(view["equipment_drops"])
	connect_result_playback_end(screen, render_result)
```

上の `connect_result_playback_end`、`add_growth_row`、`show_equipment_drops` は UI-IMP-05 側の表示処理。ボタンを再度有効にするかは既存の帰還応答を使って決める。

## 検証

```sh
./scripts/check.sh
"$GODOT_BIN" --headless --path . --script res://tests/vsl/battle/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/battle/runner_contract.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/events/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/vsl/save/run.gd
```

保存テストは空の `XDG_DATA_HOME` を指定して実行する。戦闘テストは勝利、逃走、敗北、再戦と復旧、複数人の成長、スタンバイ、最大Lv／Ver.、旧通知と二重要求、帰還コミット失敗後の候補の再利用を検証する。接続テストは固定戦後の演出失敗・再試行、戦利品と成長の一致、BD-BATTLE-RETURN-01 の補充、確定結果の保存・再ロードを検証する。

設計照合には作業指示、リポジトリの VSL 戦闘・イベント契約、UI-IMP-01 に記載された BT3-R1／R1-R2 の引継ぎを使用した。指定の設計資料4点の原本はこの環境で取得できなかったため、原本との直接照合は未実施。 [UI-IMP-01 の参照資料](../ui-imp-01/README.md#承認資料と暫定値)
