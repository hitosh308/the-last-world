# VSL-002B-01-INT 起動・統合配線

`the-last-world-dev` で、リモート `main` が指定の `19e6d901a9affe1d272090032a55b8f15e750dfc` と一致することを着手時に照合した。PR #34〜38 はマージ済みで、main CI #112 は全10ジョブ成功。作業ブランチは `feature/vsl-002b-01-int`。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/19e6d901a9affe1d272090032a55b8f15e750dfc) · [main CI #112](https://github.com/hitosh308/the-last-world/actions/runs/51695847015)

## 配線

| ファイル | 責務 |
| --- | --- |
| `src/game/vsl/launch.gd` | ContentLoader で manifest を読み、同じ ContentBundle から RunHost、WorldProjection、PartyService、EventRunner、BattlePort、SaveService、PresentationPort、AssetResolver を構成。タイトルで新規／ロードを選び、確定した状態を ExplorationController と WorldView に渡す。 |
| `scenes/vsl/exploration.tscn` | 技術検証用のタイトル、探索と保存の操作、既存の戦闘画面と演出表示面を載せる CanvasLayer。戦闘結果は EventRunner が画面の信号を受けて処理する。 |
| `src/game/vsl/launch_storage.gd` | 手動保存のキャプチャ、上書き確認、保存トークン、未確認応答の再照合。SaveService の書き込みと CAS を使用する。 |
| `tests/vsl/contracts/launch_integration.gd` | 実ルートの通しプレイと障害検証。通常戦、敗北・再戦、前衛補充は既存の架空戦闘 fixture を使う。 |
| `tests/vsl/contracts/fixtures/launch/manifest.json` | 既存の架空の2マップ・会話・CG・キュー・戦闘・保存定義を一つに束ねる。コンテンツ互換版は fixture 用の `999001`。 |

- 新規開始は自動枠の実ペアを読み取ってから探索を有効にする。空の自動枠は利用できる。既存の自動枠は初期状態で保護される。タイトルの確認欄で次のチェックポイントでの置換を許可するか、その自動枠を明示的にロードすると自動保存が使える。読み取り不能でも新規プレイを開始できる。
- 手動保存は現チェックポイントの安定した探索時に利用できる。既存枠がある場合は確認画面に入った時点のペアを保持し、同じペアに対して書き込みを試みる。保存未確認時は元のトークンで再照合し、置換と一致した場合に復旧先を更新する。元のペアに一致したときは明示再試行、別のペアなら競合、再読込にも失敗した場合は未確認を表示する。
- 明示ロードは旧イベントの失敗ステップを取り消し、保存の旧試行を失効させ、ロード所有権で候補・投影・着地点を採用する。採用済みロードと確認済み保存が敗北時の復旧先になる。ロード中や保存中の二重操作はロックで拒否する。
- 戦闘、加入、報酬、マップ差分、チェックポイントの確定は既存ポートが処理する。戦闘画面を交換した後の旧通知、演出を再試行した後の旧送信元を照合で拒否する。BD-BATTLE-RETURN-01 の補充済み編成は既存の自動保存・復元経路を通る。 [戦闘帰還の承認済み規則](../vsl-002b-03/README.md#bd-battle-return-01-前衛の自動補充)
- MapDef と EncounterDef の BGM 指定は AssetResolver に渡す。戦闘画面の終了後に確定マップの指定を採用する。架空 fixture では音源を指定していない。

## 接続・試遊手順

Linux のネイティブソース起動には、プロジェクトの Godot 4.8 と試遊用の XDG プロファイルを使う。二回目は同じ `profile` を指定すると保存をロードできる。正式 manifest が存在するソース環境ではそちらを優先する。

```bash
"$GODOT_BIN" --headless --path . --import
mkdir -p build
profile=$(mktemp -d "$PWD/build/vsl-int-play.XXXXXX")
XDG_DATA_HOME="$profile" "$GODOT_BIN" --path . -- --mode=vsl
```

1. **New game** を選ぶ。開始地点では **Save manual** が使える。既存の手動枠の置換は **Confirm manual overwrite** で確定する。
2. `glade` の開始位置から Enter で案内人と話す。Enter で会話2ページと CG を順に確認するとイトが加入する。CG で Esc を押すと、加入前の探索に戻る。
3. 右へ歩き、表示が `Enter: gate` に変わったら Enter で `lookout` へ移る。右へ少し歩き、`Enter: guard` で Enter を押す。戦闘では Attack と対象を選び、勝利したら **Return to exploration**。敗北した場合は **Retry battle** または **Load checkpoint** を選べる。
4. 勝利帰還後は演出、報酬、ガード配置と衝突の更新、チェックポイント到着、自動保存が順に進む。移動後や再起動後に **Load autosave** を押して復元する。通常戦を試す場合は、広場を歩いて遭遇し、勝利または Escape で探索に帰還する。

## 検証結果

Godot `4.8.stable.official.6b1d9928d`、Compatibility。

| 検証 | 結果 |
| --- | --- |
| 専用ルート通しプレイ | 34件成功。タイトル、手動保存・競合、ロード時の旧通知、会話・CG、加入・移動、固定戦、演出失敗・再試行、自動保存失敗・再照合、再ロードと重複防止。 |
| 通常戦・敗北・補充の派生検証 | 19件成功。通常戦の勝利と逃走、敗北・再戦と復旧、前衛補充の保存・復元。 |
| 既存 VSL 独立 Godot ランナー | 6本、666件成功。共通85、イベント135、戦闘201、戦闘実接続60、演出67、保存118。 |
| Chromium の VSL 保存検証 | 実 IndexedDB 29件、既存の Godot Web 保存プローブ9件成功。 |
| ネイティブ起動 | 起動プローブ8経路成功。Mesa llvmpipe の画面付き試遊で会話・CG・加入、固定戦からの勝利帰還、手動／自動枠のロードを確認。 |
| 既存 PROTO | `./scripts/check.sh` の15ランナー成功。PROTO-007B の42件、PROTO-007D の31件成功。 |
| 既存 Web | `./scripts/check.sh web` で HTML、JS、PCK、Wasm、既存 IndexedDB ブリッジの生成に成功。実 Chromium で VSL の manifest 欠落と混在・重複指定の診断を確認。 |

通しプレイでは通常のルートシーンと実ポートを使う。移動は ExplorationController の入力境界、会話と CG はビューポート入力、戦闘はテストで乱数シードを固定し、同じ BattleSession のコマンドと戦闘結果画面を使う。応答喪失は実ファイルの公開後に応答だけを遮断して注入し、保存障害は stage パスのディレクトリ衝突で起こした。

```bash
for variant in base random defeat reinforcement; do
  check_profile=$(mktemp -d "$PWD/build/vsl-int-check.XXXXXX")
  XDG_DATA_HOME="$check_profile" "$GODOT_BIN" --headless --path . \
    --script res://tests/vsl/contracts/launch_integration.gd -- --variant="$variant"
done
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/boot.gd -- --probe=vsl --mode=vsl
./scripts/check.sh
./scripts/check.sh web
```

## VSL-002B-06 への引き継ぎ

- 正式配布の Web PCK に承認済み manifest と参照ファイルを含め、`indexed_db_vsl.js` を配布 HTML から読み込む。既存の Web リリースで `?mode=vsl` を指定した場合は正式 manifest 欠落の診断に到達する。架空データ入りの実 Web 起動は検証用ビルドで扱う。
- 新規の起動・接続テストを CI に登録する。実 Web の通し試遊では、VSL の新規選択と上書き確認、ページ再読込、同時タブと音声初回操作を確認する。
- Windows 11 実機のウィンドウ・入力、F5／PowerShell、空白のあるパス、再起動後ロード、物理デバイスでの音声は未確認。ネイティブ保存は既存契約の単一ライターで運用する。
- 技術画面は WorldView と既存戦闘画面の表示を使う。正式素材を接続する段階で、`background_asset_id`、戦闘用スプライト、`intro_cue_id` の描画が必要になる。差分案は BattlePort の試行準備で検証済みの演出参照を解決し、戦闘ビューの bind 時に表示専用データとして渡す。既存セッションの開始データと結果契約で育成・報酬を確定する。
