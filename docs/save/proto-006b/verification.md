# PROTO-006B 検証

起点は `main` の `75bda87579c77eef7f3e72c7986699c9ff2d256d`。対象 SHA に対する Windows と Linux の CI 成功を確認してから `feature/proto-006b` を作成した。実行環境は `the-last-world-dev` の Linux、Godot `4.8.stable.official.6b1d9928d`、Chromium `156.0.8078.79`。 [起点の CI](https://github.com/hitosh308/the-last-world/actions/runs/51248309251)

## Godot on Linux

| 実行 | 結果 |
| --- | --- |
| 既存回帰 `./scripts/check.sh` | 3,829 件成功。82 / 110 / 2,212 / 89 / 579 / 425 / 56 / 69 / 143 / 30 / 34 件 |
| 006A 保存スパイク | 91 件成功 |
| 006B ネイティブ保存サービス | 37 件成功。006A の既存ファイルとの互換性、枠の独立採番、通常ロード、街から再開、ステージ失敗後の保持、復旧後の保存を確認 |

リポジトリのルートで実行する。インポート用の XDG 設定・キャッシュが書き込み可能な環境で `GODOT_BIN` を設定しておく。

```bash
./scripts/check.sh
mkdir -p build/proto-006b/xdg-data
XDG_DATA_HOME="$PWD/build/proto-006b/xdg-data" \
  "$GODOT_BIN" --headless --path . --script res://tests/save/spike/run.gd
XDG_DATA_HOME="$PWD/build/proto-006b/xdg-data" \
  "$GODOT_BIN" --headless --path . --script res://tests/save/runtime/run.gd
```

## Chromium

Godot の Web スパイクをエクスポートし、Playwright が起動した単一の永続ブラウザプロファイル・コンテキストと `http://127.0.0.1:8767/` を全ケースで使用した。タブの再作成では保存に使用したタブを閉じ、同じコンテキスト内で新しいタブを開いた。

| 実行 | 結果 |
| --- | --- |
| 保存通知 | `strict` の IndexedDB `complete` 発火後に GDScript の `saved` が届いた |
| 両枠を保存して再読み込み | 手動と自動の両方で独立した世代 1 とスナップショット全体が一致 |
| 世代 2 を保存してタブ再作成 | 手動枠のスナップショット全体が一致し、世代 1 のバックアップも残存 |
| 街から再開 | Ashford の広場、戦闘不能からの復帰、現行遭遇番号の維持、移動入力解放フラグと遭遇猶予を確認。両枠の保存内容はバイト単位で一致 |
| 保存中の非同期エラー | 一次・バックアップをまとめた既存キーにテストから `add()` を実行して IndexedDB の `ConstraintError` を発生させた。保存不可となり、両世代は同じタブでも再読み込み後でも変更されず、直前の保存を復元できた |
| 同じ枠へ同時保存 | 二つのタブで同じ世代 2 の読み取り結果を保持し、両方を解放。片方が世代 3 を確定し、もう片方は `concurrent_write`。世代 2 はバックアップに残り、失敗したタブの明示的な再試行は世代 4 を確定した |
| 異なる枠へ同時保存 | 両方が成功し、各枠の前世代をその枠のバックアップへ移した |
| 破損と未知の版 | 壊れた一次はバックアップから復旧。復旧読み取りは保存内容を維持し、次回保存も有効バックアップを保持。未知の版を含む枠のロードと上書きは拒否 |
| ストレージ拒否とブリッジ欠落 | IndexedDB の `SecurityError` とブリッジ欠落で保存ストレージを利用不可として報告し、確定データを保持 |

起点の固定テンプレート版も 006A の手順で再実行した。同一プロファイルで再読み込みとタブ再作成から復元し、IndexedDB の実トランザクション中断後に両世代を維持した。二つ目のタブは `storage_lock_unavailable` を返した。 [006A の再現手順](../proto-006a/verification.md#chromium)

Web テンプレートをインストールした状態で実行する。テンプレートを探す `XDG_DATA_HOME` にはインストール先を使う。

```bash
python3 tests/save/runtime/export_web.py
python3 -m http.server 8767 --bind 127.0.0.1 --directory build/proto-006b/web
```

別端末で実行する。Playwright 管理の Chromium を使用する場合は `BROWSER_EXECUTABLE` を省略する。

```bash
npm --prefix scripts/browser ci
BROWSER_EXECUTABLE=/usr/bin/chromium node tests/save/runtime/browser.mjs
```

## 未確認事項

- Windows ネイティブの 006A 保存スパイクと 006B 保存サービスは未確認。選択された Cloud 環境は Linux のため、上記の Windows CI 成功は既存回帰の確認に限る。Windows での再現コマンドを下に示す。
- 他ブラウザ、ブラウザプロセスの終了後の復元、実容量超過、ブラウザによるストレージ消去、OS 強制終了は未確認。検証済みの書き込み失敗は IndexedDB トランザクション中断。
- ゲーム画面への接続、自動セーブの発火、実際の移動入力ロックと遭遇猶予、本番 Web エクスポートと共通 CI への接続は 006D の範囲。

```powershell
.\scripts\check.ps1
& $env:GODOT_BIN --headless --path . --script res://tests/save/spike/run.gd
& $env:GODOT_BIN --headless --path . --script res://tests/save/runtime/run.gd
```
