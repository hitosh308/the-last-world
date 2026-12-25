# UI-IMP-01 HORIZON 共通UI基盤

## 確認方法

Godot 4.8 で次を実行します。デモで使用する人物・リンクス・表示値は架空です。

```sh
"$GODOT_BIN" --path . res://scenes/vsl/ui/common/horizon_demo.tscn
"$GODOT_BIN" --headless --path . --script res://tests/vsl/ui/common/run.gd
```

- 右のアクティブカードまたはスタンバイを選ぶと、対象人物のステータスを開きます。左の機能は、人物選択を経て指定タブを開きます。どちらも同じ外枠を使います。
- タブ変更中は人物IDを保持し、「次の人物」ではタブを保持します。戻ると右カードか左機能ボタンへフォーカスが戻ります。
- 上部の確認モーダルでは、取消の初期フォーカスと背面への入力遮断を確認できます。結果メッセージは下段に表示します。人数ボタンで1〜4組を切り替え、スタンバイ、戦闘不能の例、一覧・数値比較・警告・エラーはスクロールして確認できます。

## 共通API

| 部品 | 呼び出し |
|---|---|
| Theme | `horizon_theme.gd` の `shared(compact := false)` を画面群の親Controlの `theme` に設定。各部品はこれを継承します。返されたThemeは共有リソースなので、個別画面の上書きはそのControlに適用します。 |
| パネル、ラベル、操作 | `horizon_components.gd` の `panel(style)`、`label(text, style, wrap)`、`button(text, primary)`、`row(text, selected, enabled)`、`tab(text, group)`。排他的な項目は同じ `ButtonGroup` に所属させます。長い一覧行は省略表示とツールチップを併用し、本文は折り返しラベルを使用します。 |
| ゲージ、ペアカード | `gauge(kind, current, maximum)` は `Gauge.set_value(current, maximum)` で更新。バーは描画範囲内に収め、数値は渡された値を表示します。 `pair_card(person, lynx, job, gauges, caption, interactive)` はHP/AP/LINKの順で現在値・最大値のペアを受け取ります。スタンバイなどゲージを省く場合は空配列を渡せます。 |
| 比較、警告、エラー | `comparison(caption, before, after)` は渡された整数の前後値と方向を表示。 `message(text, warning := false)` は警告またはエラーをラベル付きで描画します。無効理由は呼び出し側の表示文で指定します。 |
| 確認 | `horizon_confirmation.gd` を `configure(heading, description, confirm_label, warning)` で組み立て、`decided(accepted)` と `cancel_button`、`confirm_button` を利用します。決定後は双方のボタンを無効にし、呼び出し側がモーダルを閉じます。Escによる取消は遷移側の `route_closed(view, &"cancelled")` で受け取れます。 |
| 個人外枠 | `horizon_personal_shell.gd` を `configure(id, person, lynx, job, origin, initial_tab)` で初期化。 `tab_slot(id)` に対応Controlを追加します。IDは `status`、`equipment`、`lynx`、`arts`。 `tab_button(id)`、`header_actions`、`set_person(...)`、`select_tab(id)`、`person_id`、`selected_tab`、`origin_id`、`person_changed`、`tab_changed`、`back_requested` を提供します。 |

### 遷移と入力所有

フルサイズのControlとして `horizon_navigation.gd` をUIの親に追加します。 `push(view, initial_focus, modal, cancel_allowed, return_focus)` は親のないControlを受け取り、閉じると破棄します。呼び出し側は自分で画面を破棄せず、`pop(reason)`、`request_cancel()`、または所有権変更時の `close_all(reason)` を使います。 `top()`、`depth()`、`depth_changed(depth)`、`route_closed(view, reason)` で状態を確認できます。 `route_closed` のviewは通知の処理中に識別用途で使います。

モーダルの背面は表示を維持し、入力とフォーカスを停止します。通常の遷移は背面画面を隠します。戻ると入口Controlへフォーカスを復元し、入口が消失・無効なら初期または最初の有効なControlを選びます。タブ切替は遷移スタックに追加しません。

```gdscript
# 既存の入力所有者が振り分ける側の例
func _input(event: InputEvent) -> void:
	if ui_has_input and navigation.consume_input(event):
		get_viewport().set_input_as_handled()
```

- 所有者がUIへ入力を委譲している間は、背面ゲームの入力コールバック・GUI・ポーリング操作を停止します。例えば探索では進行元が方向／操作のポーリングを停止し、イベントのポーリングとホストの所有権確認は既存契約の担当に委ねます。各route内の入力を処理するノードは既定の継承設定で配置します。
- `consume_input` は既存の `ui_*`、マウス、UIの遷移境界を扱います。真の場合はGUIにも渡さず、偽の場合は最前面のGUIに渡せます。UIが握っていた操作の解放が必要な場合は `input_is_released()` を確認してからゲームへ戻します。ゲーム側固有アクションの解放条件は既存の所有者が管理します。
- 非同期の表示更新には `expect_notice(view, channel)` でチケットを発行し、応答時に `consume_notice(view, channel, ticket)` が真のときだけ表示へ反映します。同一チャネルの再発行・遷移・消費で旧チケットは失効します。ゲーム処理のrevision・操作／所有トークン検証は既存ポートが引き続き担当します。

## 接続例と責任分界

- **UI-IMP-06 M2／E1／L3**。右カードから `configure(..., &"pair_card", &"status")` で開きます。左機能では人物選択後に `configure(..., &"function_menu", requested_tab)` を使い、元ボタンを `return_focus` に渡します。タブと人物の変更を受けて未確定候補を破棄し、既存ポートの確定状態からヘッダーと必要なタブを再投影します。
- **UI-IMP-02 S1-R1**。確認を `modal=true` で開き、`decided(true)` から既存所有者に一度だけ要求します。永続化の結果とUIチケットを照合した後で成功・失敗を表示します。保存・読込結果の採用はホスト側の担当です。
- **UI-IMP-03 H2／UI-IMP-04 D2・CG**。既存探索・演出の入力所有に応じて前面を開閉します。D2の承認済み表情契約はUI-IMP-04-Cで扱います。仲間ページの任意差分を同一人物・承認素材に限定し、解決済みTexture2Dを既存ビューへ渡す担当はPresentation側です。
- **UI-IMP-05 BT3-R1／R1-R2**。表示部品に読み取り専用投影を渡します。UI-IMP-05-Cで、勝利時に一度生成した帰還候補をbattle ID／attempt／所有トークン／基準revisionにひも付け、表示・帰還で同じ候補を使います。固定戦は後続演出を経てイベント終端に確定するまで候補として表示します。
- **UI-IMP-07／08、VSL-002B-01-INT**。共通Theme・部品・入力通知を各担当パスで利用します。起動および正式画面の差し替え、ゲームポートの所有権配線は統合担当の接続作業です。 [統合PR #39](https://github.com/hitosh308/the-last-world/pull/39)

## 承認資料と暫定値

台帳 §3.2／§4.4、UI-012 §3〜4、台帳 §15.1、UI-IMP-00初回・追加レビュー、リポジトリのVSL-002B契約を照合しました。HORIZONのマットアイボリー、インクネイビー、オーシャンブルー、控えめな真鍮と、人物画面への2導線を採用しています。原本のHEX値は候補としてThemeへ転記し、ホバー・無効・警告・スクリーンの色はデモ検証用に補っています。 [UI設計管理台帳 第27版](https://chatgpt.com/library?file_id=libfile_9c6f565bb42c8191b367f58ed305389e&account_id=personal) · [UI-012 第2版](https://chatgpt.com/library?file_id=libfile_7b9faca2d59c81919f4f9fe8d458f7ea&account_id=personal) · [初回レビュー](https://chatgpt.com/library?file_id=libfile_4df1ec4a9e2c8191a1730a78738c37f2&account_id=personal)

- **UD-01**。1920幅の本文24・補助22・見出し36 px、デモの1400 px未満で本文18・補助16・見出し32 px、余白8／16／24 px、ボタン最小高44 pxは調整用です。現在の既定キーによる方向・Tab・決定・取消は独立デモの入力設定です。正式な書体、寸法、列の切替、物理キー／パッドの運用は実機で判断します。
- **フォント**。Noto Sans JPはリポジトリと同じGoogle Fonts固定リビジョンの可変フォントを、glyph・ウェイトを保ったままWOFF2で格納しました。SIL Open Font License 1.1と予約名「Source」を確認しました。既存リポジトリの同一ライセンスを参照し、既存Web出力では `OFL-NotoSansJP.txt` が同梱されます。独立配布でも同ファイルを添付してください。WOFF2は約4.2 MiBで、現行Web presetの全リソース出力にも含まれます。 [固定リビジョンの原版](https://github.com/google/fonts/tree/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/notosansjp) · [OFL 1.1](../../../assets/fonts/OFL-NotoSansJP.txt)
- **後続の受入**。共有ホストと正式画面の結線、実ゲームの状態／所有者を含む通し受入、Windowsの対話操作と物理ゲームパッドは統合段階で確認します。今回の証跡は架空fixture、Cloud上のGodotおよびChromiumによるものです。

## 検証と画面証跡

基準main `19e6d901a9affe1d272090032a55b8f15e750dfc`、着手時のmain CI #112全10ジョブ成功。 [main CI #112](https://github.com/hitosh308/the-last-world/actions/runs/51695847015)

再開時にVSL-002B-01-INTのPR #39が反映された `e5a30245a4ea4bae9a6eba775c7217d625464e21` を確認。UI-IMP-01の担当パスに重複がないため、そのコミットをPRの基点に使用しました。 [統合後のmain](https://github.com/hitosh308/the-last-world/commit/e5a30245a4ea4bae9a6eba775c7217d625464e21) · [main CI #115](https://github.com/hitosh308/the-last-world/actions/runs/51700959366)

| 検証 | 確認内容 |
|---|---|
| 共通UI Godotテスト | 89件成功。状態、1〜4組とスタンバイ、3解像度のレイアウト、長文と数値、両入口、タブと人物、キーボード・マウス、スクロール、モーダル、フォーカス復元、押下解放と旧通知を確認。 |
| 独立Webデモ | Chromium 156、1920×1080・1120×704・1024×768、1120×704のDPR 2で成功。画面描画、個人画面の導線、モーダルとキーボードフォーカスを確認。 |
| 既存回帰とWebビルド | `./scripts/check.sh` の15ランナー、VSLの既存3ランナー421件、PROTO-007B 42件・007D 31件、`./scripts/check.sh web` が成功。 |

[1920×1080](evidence/overview-1920x1080.png) · [1120×704](evidence/overview-1120x704.png) · [1024×768](evidence/overview-1024x768.png) · [個人画面](evidence/personal-1024x768.png) · [確認モーダル](evidence/modal-1120x704.png) · [比較・警告・エラー](evidence/components-1120x704.png)

### Chromiumでの再現

既存のGodot 4.8 Webテンプレートと `npm --prefix scripts/browser ci` で導入した依存を使用します。デモのエクスポートは `build/horizon-preview` の一時プロジェクトを使います。

```sh
tests/vsl/ui/common/export_demo.sh
python3 -m http.server 8766 --bind 127.0.0.1 --directory build/horizon-preview/site
```

別端末で次を実行します。証跡の出力先は `build/horizon-evidence` です。

```sh
BROWSER_EXECUTABLE=/usr/bin/chromium node tests/vsl/ui/common/browser.mjs
```
