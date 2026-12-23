# PROTO-006A 検証

起点は `main` の `4eb8a177c615f756355dd1c66b5ded8229a57e7f`。作業環境は `the-last-world-dev`、Godot は `4.8.stable.official.6b1d9928d`、Chromium は Linux 版 `156.0.8078.79`。起点の Windows と Linux の CI は成功。 [CI 51241863434](https://github.com/hitosh308/the-last-world/actions/runs/51241863434)

## Godot

リポジトリのルートで実行する。Godot のパスを `GODOT_BIN` に設定済みとする。画面付きで起動するコマンドでは検証専用のデータディレクトリを使う。

```bash
./scripts/check.sh
mkdir -p build/proto-006a/desktop-data
XDG_DATA_HOME="$PWD/build/proto-006a/desktop-data" \
  "$GODOT_BIN" --headless --path . --script res://tests/save/spike/run.gd
XDG_DATA_HOME="$PWD/build/proto-006a/desktop-data" \
  "$GODOT_BIN" --path . res://tests/save/spike/spike.tscn
```

独立シーンの `1` は調査中、`2` は撃破済みの固定データを手動枠へ保存する。`L` で通常ロード、`T` で Ashford への復元候補を表示する。保存・ロード後に世代、地域と到着地点、依頼進行、装備、HP/AP を確認できる。

| 実行 | 結果 |
| --- | --- |
| 保存スパイク | 91 件成功。探索・依頼・育成 v2 全体の往復、地域の安全な到着地点、枠分離、遭遇採番の維持を確認 |
| 書き込み失敗 | 一次用またはバックアップ用の `.stage` と同名のディレクトリを置くとファイルを作れない。保存不可となり、直前の有効データからロードできた |
| 破損と世代 | 一次の JSON 破損から旧世代へ復旧。復旧理由を返し、読み込み時はファイルを保持。両世代破損と将来版を拒否し、上書きも拒否 |
| 安全帰還 | Ashford の開始地点、育成・所持品・進行の維持、戦闘不能を含む全快、移動入力解放フラグ、遭遇猶予の値、両枠のバイト同一を確認 |
| 既存回帰 | Linux で `./scripts/check.sh` を実行し、10 スイートの 3,829 件が成功。内訳は 82 / 110 / 2,212 / 89 / 579 / 425 / 56 / 69 / 143 / 30 / 34 のうち、最初のスクリプトが 82 と 110 の二つの集計を出す |

Web エクスポートおよび Chromium 検証と並行した回帰の再実行では、既存 E03 の再戦開始状態と再現結果の 2 チェックが一度失敗した。その実行での失敗原因は未確認。

## Chromium

シングルスレッド Web エクスポートテンプレートをインストールしてから実行する。既存の `project.godot` と `export_presets.cfg` を検証用コピーへ取り込み、起動シーン、アプリ名、テストのエクスポート除外をコピー側で変更する。

```bash
python3 tests/save/spike/export_web.py
python3 -m http.server 8766 --bind 127.0.0.1 --directory build/proto-006a/web
```

別端末で実行する。Cloud で既設 Chromium を使う例を示す。Playwright 管理の Chromium を使う場合は既存 README に従ってインストールし、`BROWSER_EXECUTABLE` を省略する。

```bash
npm --prefix scripts/browser ci
BROWSER_EXECUTABLE=/usr/bin/chromium node tests/save/spike/browser.mjs
```

Playwright が起動した単一の永続プロファイルとコンテキストを全ケースで維持した。URL は `http://127.0.0.1:8766/`。タブの開き直しでは、保存に使ったタブを閉じて同じコンテキスト内で新しいタブを開いた。

| 実行 | 結果 |
| --- | --- |
| A を保存 → ページ再読み込み → 復元 | 世代 1。読み戻した探索・依頼・装備を含むスナップショット全体が一致 |
| B を保存 → タブを閉じる → 同じ URL を新しいタブで開く → 復元 | 世代 2。スナップショット全体が一致し、IndexedDB には世代 1 のバックアップも残存 |
| 街から再開 | Ashford の開始地点からの候補を表示。戦闘不能者が復帰し、元の一次・バックアップの内容はバイト単位で一致 |
| 同時タブ | 保存を保持しているタブを開いたまま、別タブを起動すると `storage_lock_unavailable` |
| 書き込み中のトランザクション中断 | テストから一次ファイルの既存キーに `add()` して `ConstraintError` を起こす。トランザクションが中断し `save_unavailable` を表示。成功表示は出ず、再読み込み後も両世代が一致 |
| 起動時の IndexedDB 拒否 | ページ初期化時に `indexedDB` へのアクセスを `SecurityError` にする。同じプロファイルで `indexeddb_unavailable` を表示し、成功表示は出ない |

Godot は通常の IDBFS ローダーで復元する。検証コピーの生成済み `index.js` に限定して IDBFS へ直接書くアダプターを追加する。二つの世代を同じ IndexedDB トランザクションに入れ、完了後に成功を表示する。エンジンの自動同期は検証コピーで置き換え、失敗後は同じページでの操作を止める。検証では IndexedDB に入った実データを照合し、ページを再読み込み、または開き直した後の Godot の復元結果を確認した。

## 未確認事項

- 依頼からボス再挑戦までのゲーム画面上の経路、二重報酬防止、実際の移動入力ロックと遭遇猶予は [後続の統合受入](README.md#次の統合タスク) で確認する。
- 006A スパイクの Windows ネイティブ実行、Chromium のプロセス自体を終了した後の再起動、他ブラウザ、ストレージ消去・実容量超過・OS 強制終了は未実施。単一プロセスを前提としたネイティブの保存と、Web の単一書き込みタブを対象とする。
- Web アダプターは固定した Godot 4.8 テンプレートの IDBFS 内部を参照する。統合前に採用可否と更新時の互換性を確認する。
