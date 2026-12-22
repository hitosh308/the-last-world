# PROTO-004D 育成・編成・戦闘 UI

Godot 4.8.stable.official.6b1d9928d の Compatibility で実行する。

```bash
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --path . res://tests/lynx/ui/mock.tscn
"$GODOT_BIN" --headless --path . --script res://tests/lynx/ui/run.gd
```

Tab または矢印で移動、Enter で確定、Esc で確認ダイアログまたは戦闘中の選択を取り消す。ボタンはマウスでも操作できる。Close または戦闘結果の Return to exploration で試遊メニューに戻る。育成モックの状態はメニューへ戻っても保持される。

## 試遊手順

| 画面 | 操作 |
| --- | --- |
| Overview・装備 | Rowan の装備とシンクロを確認する。Link & evolve で **Link with Dew** を選び、Mira との交換を確認する。Overview で耐熱バンドの無効理由を確認する。Rowan を元の Cinder に戻すと耐熱バンドが有効になる。 |
| Inheritance | Rowan の希望順、容量不足の技、習得進捗を確認する。Earlier / Later で優先順位を変え、Remove / Inherit で設定を更新する。 |
| Link & evolve | 所持一覧で **Cinder (spare)** を選ぶ。素材を確認して進化を実行する。その後、Rowan の元の Cinder を選ぶと素材不足が表示される。 |
| Formation | Mira を空き枠へ入れ、Clear slot で控えへ戻す。 |
| Gate Warden battle | **Show reserves** で控えを表示する。**Link Arts** から「炎の弧」の消費量と「双炎」の発動不可理由を確認する。「炎の弧」を選び、Esc で一度取り消す。もう一度選び、敵の右矢印で第2ページを開いて **Gate Warden** を指定する。 |
| 法則ブレイク・復元 | Gate Warden の場がブレイクする。**Guard** を2回選ぶと支援通知とラウンド経過による復元が表示される。 |
| 勝利結果 | 復元後に **Attack → Gate Warden** を選ぶ。EXP、所持個体ごとの学習データ、同行ペアごとのシンクロ、プロトコル経験者、人物ごとの最終リンクゲージを確認する。 |

戦闘モックは4出場枠・2控え・2敵ページの固定シナリオ。育成モックと戦闘モックはそれぞれ独立した試作状態で起動する。

## 検証

| 受入 | ランナーの検証内容 |
| --- | --- |
| D01 | 人物と所持個体の表示、控え、交換確認と取消、継承順・容量不足・進捗、リンク復帰、進化と素材不足、編成、古いリビジョンと画面ID、編集ロック |
| D02 | v1表示、APとリンクゲージの区別、候補・理由・対象、取消、連打、AP差0、支援、結果追加報酬、遅延応答と結果の二重送信防止 |
| D03 | 通常敵の追加ゲージなし、4枠と控え、敵ページと対象選択、場の状態・残りラウンド・復元、未知・重複・遅延イベント、未対応版 |
| D04 | 004A の装備応答と同形式で、装備の有効・無効・再有効を表示し、希望装備を残す |

実画面から PNG を取得する場合は既存の出力先を指定する。

```bash
"$GODOT_BIN" --path . --script res://tests/lynx/ui/run.gd -- --capture-dir=/absolute/output/path
```

標準の Web プリセットではモックを除外する。Web のモックを確認するときは一時コピーでメインシーンを `res://tests/lynx/ui/mock.tscn` に設定し、同コピーの Web プリセットで `tests/*` を除外対象から外してエクスポートする。HTTP で配信して Chromium から開く。

## 004Eへの接続

- `res://scenes/lynx/growth.tscn` を生成し、`add_child` の前に `bind_growth_port(port)` を呼ぶ。ポートの `get_view()` と `submit(command)` は004Aの `GrowthView` と `GrowthReply` を返す。004B が返す `GrowthView` をそのまま渡す。ホストの編集可否を同期するときは `refresh_growth_view()` を呼ぶ。Close は `close_requested` を通知するので、画面破棄と探索への入力復帰はホストで行う。
- `res://scenes/battle/battle.tscn` の `bind_session(session)`、`exit_requested`、`receive_exit_reply(reply)` を使用する。v1 セッションと004拡張版1は同じ入口を通り、接続成功時は `null` が返る。未対応拡張版では `unsupported_version` の Error が返り、画面をツリーに追加した場合はエラー文言を表示する。選択肢・対象・コスト・状態・報酬はCから取得する。
- 結果確定は探索ホストが行う。成功後は元の戦闘画面へ対応する応答を返してから画面を交換する。育成画面の再接続・復元時は新しい `view_id` を発行する。

### 004B/C 実装との照合

main `02630f02c75e7f89f11aa4e8e6821927726a30f5` を取り込んだうえで、004B の育成応答を育成画面へ渡し、004B が組み立てた戦闘プロファイルで 004C の実セッションを生成して戦闘画面へ接続した。

PR #14 で設定済みアーツ行は保存された継承希望順で返るようになった。Rowan の希望順を `[pulse, mend]` に変更し、Dew とのリンク交換で両技がネイティブになった後も画面が同じ順序を維持することを確認した。ネイティブ状態で順番を変更し、Mend の継承設定を削除してもジョブの技として使用できる。Cinder に戻すと Pulse の継承が有効になり、Mend は習得済みのまま未設定になる。継承容量は Cinder で2/2、Dew で0/4となり、耐熱バンドは希望装備として保持され、Cinder に戻ると再有効化された。**004E 側で設定済みのアーツ行を並べ替える補正は不要。**

実戦闘ではリンクアーツの取消・発動、APとリンクゲージの個別更新、支援、法則ブレイクと復元、勝利報酬、重複する帰還操作の抑止と要求に対応する応答を確認した。
