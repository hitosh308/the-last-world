# UI-IMP-08 ゲーム本体・正式UI統合

基準は PR #48 マージ後の main `aeb2cd3603a619e6f856e5591dcddb9c23d2e5ff`。CI #148 の初回は Chromium (lynx) の逃走判定が `escaped` の期待に対して `defeat` で失敗した。同一コミットの再実行で全11ジョブが成功し、最新 main が基準と一致していることを確認してから着手した。 [PR #48](https://github.com/hitosh308/the-last-world/pull/48) · [main CI #148](https://github.com/hitosh308/the-last-world/actions/runs/51735935192)

Cloud のネットワーク制限により「UI設計管理台帳 第27版」「UI-012 Codex実装仕様書 第2版」「UI-IMP-00 追加レビュー引継ぎ」の3点は取得できなかった。画面の接続にはリポジトリにある既存の実装と接続契約を使った。 [VSL-002B-01-INT](../vsl-002b-01-int/README.md) · [VSL-002B-06](../vsl-002b-06/README.md) · [UI-IMP-01](../ui-imp-01/README.md) · [UI-IMP-02](../ui-imp-02/README.md) · [UI-IMP-03](../ui-imp-03/README.md) · [UI-IMP-04](../ui-imp-04/README.md) · [UI-IMP-04-C](../ui-imp-04-c/README.md) · [UI-IMP-05](../ui-imp-05/README.md) · [UI-IMP-05-C](../ui-imp-05-c/README.md) · [UI-IMP-02-FIX01](https://github.com/hitosh308/the-last-world/pull/48)

## 起動と接続

- ネイティブは `--mode=vsl`、Web は `?mode=vsl` で `scenes/vsl/exploration.tscn` へ入る。起動時のデータ検証、モードの競合検出、正式 manifest の参照先を既存契約から引き継いだ。
- T3、M2、S1-R1 は同じ StartSave Flow を使う。探索から M キー、HUD のメニュー、ゲームパッドの Start で M2 を開く。設定と後続メニュー機能は無効状態で表示する。自動保存と手動保存は同じ SaveService を経由し、表示用の照会は StartSave Ports の別の読取サービスを使う。
- H2 の探索アダプターが物理更新と入力所有を制御する。移動は方向キーまたは D-pad。操作は Enter、ゲームパッド A、近接対象へのクリック。前面から戻る際は方向・決定・取消・メニュー・ポインター操作の解放を待つ。VSL のウィンドウでは DPR を反映した論理寸法で UI を配置し、探索描画は 480×270、タイル 24px、人物セル 48px。対象クリックと対象演出は H2 の座標変換を使う。
- D2 は既存 PresentationPort の表示面として接続する。演出失敗時は共通確認画面から再試行または取消を選べる。再試行は新しい PresentationPort を EventRunner へ渡す。照合対象にならない旧ポートからの通知は EventRunner が棄却する。
- BT3-R1 は BattlePort が登録した試行画面に HORIZON の表示をマウントする。R1-R2 が読む候補と帰還時に使う候補は同一。固定戦の報酬、成長、マップ差分、チェックポイントは EventRunner がイベント終端で一括確定する。敗北時の再戦と保存地点復旧、BD-BATTLE-RETURN-01 の補充は既存ポートを通る。
- 保存枠の通知は UI-IMP-02-FIX01 のルート・通知チケット照合を経由する。ロードまたは手動保存の応答待ちは S1-R1 の操作をロックする。未確認の書き込みは元の操作を照合して確定し、同時上書きは既存の CAS を使う。VSL と PROTO の保存領域の分離は再起動と同一オリジンの複数タブで検証する。

## 再現

Linux の全回帰は `./scripts/check.sh`、Windows のヘッドレス回帰は `.\scripts\check.ps1`。両方の正式 CI で UI-IMP-01〜05 の独立テストと VSL 起動統合テストを実行する。Windows 実機の受入とは別に CI 上で実行する。

Linux で公開済み fixture をネイティブ試遊する。専用プロファイルを用意する。

```sh
mkdir -p build
export XDG_DATA_HOME="$(mktemp -d "$PWD/build/ui-imp-08-play.XXXXXX")"
"$GODOT_BIN" --headless --path . --import
"$GODOT_BIN" --path . -- --mode=vsl
```

正式 manifest のないエディター同梱バイナリではリポジトリの試遊 fixture を使う。正式配布用 Web と試遊用 Web は別の出力として生成する。試遊用ではステージに複製した fixture の manifest を実際の VSL 起動ルートから読む。

```sh
./scripts/check.sh web
./scripts/check.sh vsl-web
npm ci --prefix scripts/browser
node scripts/browser/vsl-contract.mjs
```

試遊用の `build/vsl-web/` を HTTP で配信し、`/?mode=vsl` を開く。Chromium 通し試験は 1920×1080、1120×704、1024×768 と DPR 1／2 の組み合わせを実行し、タイトル、探索、会話・CG、戦闘・リザルト、M2、S1-R1、再起動後の探索を `build/vsl-browser/` に保存する。PR の `vsl-002b-06-verification` アーティファクトから試遊ビルド、保存契約と 1120×704・DPR 1 の証跡を取得できる。残りの画面条件の証跡は `ui-imp-08-vsl-wide` と `ui-imp-08-vsl-compact` にある。

## VSL-004B 引継ぎ

| 領域 | 接続先と素材結合後の確認 |
| --- | --- |
| T3 | 承認済み背景とロゴを `Flow.open_title` に渡す。現行は既存の仮題字とグラデーション。全画面背景のトリミング、ロゴ周囲の余白、文字と背景のコントラストを確認する。 |
| H2 | 正式マップと配置に 24px タイル、48px 人物セル、接地アンカーを登録する。試遊用の4×3セルでは画面の余白が大きい。正式マップでカメラ端、接地、対象演出、HUD の配置を照合する。目的文の供給元が決まり次第、既存の `objective_for` に接続する。 |
| D2 | 立ち絵の透過余白、CG の画角と補助文の折り返しを確認する。表情差分は UI-IMP-04-C の参照契約で入稿する。 |
| BT3-R1・R1-R2 | 検証用戦場とスプライトを正式素材へ接続し、足元のコマンド、行動順、演出の前景、結果パネルと戦場の比率を照合する。現行では一部の戦闘見出しに検証用 ID が出る。 |
| M2・S1-R1 | 正式な同行ロスターとマップで、長い地名・メンバー名、最大4組、保存データ有無のフォーカスを確認する。UI-IMP-06／07、設定、ミニマップの接続は後続の承認範囲に委ねる。 |

Windows 実機、物理ゲームパッドの接続・割り当て・フォーカス挙動、正式アートとのデザイン照合は受入保留。ゲームパッドの自動入力試験は Godot の入力イベントによる。
