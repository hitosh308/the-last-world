# PROTO-006C 坑道調査の進行ルール

Ashford で Mara の依頼を受け、Reedmarch の坑道入口から Hollow Mine に入る。Gate Warden に勝利して探索へ戻り、Mara への報告で完了する。保存形式と進行 ID は [006A のスナップショット契約](../../save/proto-006a/README.md#スナップショット-v1) に従う。

## API

[`MineInvestigation.transition(stage, event, progress)`](../../../src/domain/story/mine_investigation.gd) は保存に使う `quest_stage`、候補イベント、現在の確定状態の `State.progress()` を受け取り、新しい辞書を返す。ロード直後は復元された探索状態の `progress()` を使う。初回入坑は Reedmarch の入口を操作した時点、勝利帰還は探索へ戻る操作を確定する時点で評価する。

| 戻り値 | 意味 |
| --- | --- |
| `changed` | 進行 ID または初回入坑の確定候補がある |
| `stage_changed` | 進行 ID が変わる。初回入坑では `false` |
| `quest_stage` | 適用後の進行 ID。確定候補がなければ入力と同じ値 |
| `autosave_requested` | 候補の適用を終えてから自動保存を要求する |
| `completed` | 適用後の進行 ID が `complete`。完了後の再評価でも `true` |
| `arrival` | 初回入坑時の `{progress, spawn_id}`。解放・到着を含む独立した辞書。それ以外は `null` |
| `reward_id` | 勝利帰還の `gate_warden_victory` または報告の `mara_report`。報酬の確定候補がなければ `null` |

`can_spawn_gate_warden(stage, progress)` は、調査中で現在地が解放済みの Hollow Mine のときに、固定遭遇を許可する。同行する通常戦の遭遇制御は探索側が担当する。

[`MineInvestigationText.load_text()`](../../../src/data/story/mine_investigation_text.gd) は[試作用テキスト](../../../data/story/mine_investigation.json)を検証し、`data` または `error` を返す。`for_progress(data, stage, progress)` で目的と Mara の台詞 `{objective, mara_lines}` を取得する。調査中の文面は解放状態で切り替わる。`investigating_after_entry` は表示データ内のキーで、保存する進行 ID は `investigating`。

## 進行表

| 現在の進行 ID | イベントの辞書 | 確定の条件 | 候補 | 自動保存 |
| --- | --- | --- | --- | --- |
| `not_started` | `{kind: "accept", event_id: "ashford_guide"}` | Ashford で Mara の依頼を受ける | `investigating` | 要求 |
| `investigating` | `{kind: "enter_mine", event_id: "mine_entrance"}` | Reedmarch の入口で `progress.unlocked` に `hollow_mine` がない | `investigating` のまま、解放と `hollow_mine/landing` 到着 | 要求 |
| `investigating` | `{kind: "battle_return", encounter_id: "gate_warden", outcome: "victory"}` | 解放済みの Hollow Mine 内で Gate Warden 勝利から探索へ戻る | `defeated` と勝利報酬 | 要求 |
| `defeated` | `{kind: "report", event_id: "ashford_guide"}` | Hollow Mine 解放済みで Ashford の Mara に報告する | `complete` と報告報酬 | 要求 |
| すべて | 上記の条件を満たさない操作 | 重複・順不同・敗北・逃走・通常戦・別の場所や相手など | 入力の進行 ID を維持 | なし |

初回入坑の候補は `progress.unlocked.hollow_mine = true`、`progress.map_id = "hollow_mine"`、`spawn_id = "landing"` をまとめて返す。ほかの解放地域と宝箱の開封状態を引き継ぐ。`State.restore(world, arrival.progress, arrival.spawn_id)` で到着先の状態を準備できる。再訪のときは通常の移動処理を使う。敗北の後は調査中のため Gate Warden に再挑戦できる。

006D では最新の確定状態から評価し、到着と解放、または進行 ID と対応する報酬を一つの処理で確定する。同じ入力には同じ候補を返すため、適用を直列化し、前の状態から計算した候補の再適用を防ぐ。`defeated` と `complete` ではボスの固定遭遇と勝利報酬が無効になる。`complete` では報告報酬も無効になる。保存失敗後の再試行は確定済みスナップショットで行う。

## 検証

起点は `main` の `75bda87579c77eef7f3e72c7986699c9ff2d256d`。ブランチ作成前に Windows と Linux の CI 成功を確認した。 [CI 51248309251](https://github.com/hitosh308/the-last-world/actions/runs/51248309251)

`the-last-world-dev` の Linux、Godot `4.8.stable.official.6b1d9928d` で実行する。Cloud の既定のエディターキャッシュ先は書き込めなかったため、検証用の XDG ディレクトリを作業フォルダーに置いた。

```bash
mkdir -p build/proto-006c/{cache,config,data}
export XDG_CACHE_HOME="$PWD/build/proto-006c/cache"
export XDG_CONFIG_HOME="$PWD/build/proto-006c/config"
export XDG_DATA_HOME="$PWD/build/proto-006c/data"
./scripts/check.sh
"$GODOT_BIN" --headless --path . --script res://tests/save/spike/run.gd
"$GODOT_BIN" --headless --path . --script res://tests/story/run.gd
```

| スイート | 結果 |
| --- | --- |
| 既存回帰 | 3,829 件成功（10 スイート） |
| 006A 保存スパイク | 91 件成功 |
| 006C 進行ルール | 81 件成功。候補の入力不変性、006A 形式の復元、初回入坑、敗北と順不同の拒否、撃破・報告の再適用防止、台詞と目的の切り替えを確認 |

## 006D で確認すること

- ゲーム画面での受注から報告までの通し試遊。006 の初回入坑判定を使うには、005 の Reedmarch 訪問時の Hollow Mine 解放を 006 の経路から外す。
- 実際のマップ遷移、戦闘結果と帰還、報酬の付与、台詞・目的の UI、自動保存の接続。撃破・報告後のロードや安全帰還、保存失敗後の再試行で固有報酬と固定遭遇が重複しないこと。
- 006 の Web エクスポートに `data/story/mine_investigation.json` を含めたうえでの通し試遊と永続化。006C の追加スイートは Linux のヘッドレス実行で検証した。
